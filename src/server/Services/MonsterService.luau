--!strict

local Drive = require(script.Parent.Parent.Util.MonsterDrive)
local RoundClock = require(script.Parent.Parent.Util.RoundClock)
local CombatGeometry = require(script.Parent.Parent.Util.CombatGeometry)

local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local SafeWait = require(ReplicatedStorage.Shared.Util.SafeWait)
local Signal = require(ReplicatedStorage.Packages.Signal)
local Trove = require(ReplicatedStorage.Packages.Trove)

local GameStateService = require(script.Parent.GameStateService)
local MonsterAnimHelper = require(script.Parent.Parent.Util.MonsterAnimHelper)
local NoiseService = require(script.Parent.NoiseService)
local RagdollService = require(script.Parent.RagdollService)
local ReviveService = require(script.Parent.ReviveService)
local WarehouseLives = require(script.Parent.Parent.Util.WarehouseLives)
local ZoneService = require(script.Parent.ZoneService)

export type MonsterState = "Patrol" | "Investigate" | "Chase" | "Attacking" | "Finisher" | "Stunned"

local MonsterService = {}
MonsterService.Stunned = Signal.new()

local STUCK_TIME_LIMIT = 1.25
local DIRECT_CHASE_MAX_DIST = 26
local DIRECT_BLOCK_AFTER_STUCK = 2.4
local HEARING_RANGE = 48
local HEARING_MIN_SPEED = 9.2

local _trove = Trove.new()
local _initialized = false
local _state: MonsterState = "Patrol"
local _warehouseMode = true

local function isOnDuty(): boolean
	return not Workspace:GetAttribute("FinaleActive")
		and (not _warehouseMode or Workspace:GetAttribute("ActiveRound") == "Warehouse")
end
-- The identity of the action survives a pause, but never a stun, reset or role swap.
type Action = { target: Player?, held: BasePart?, gate: BasePart? }
local _action: Action? = nil
local _combatLock = false
local _preRagdollWalkSpeed: { [Player]: number } = {}
local _monsterModel: Model? = nil
local _monsterHumanoid: Humanoid? = nil
local _monsterRoot: BasePart? = nil
local _waypoints: { BasePart } = {}
local _investigateTarget: Vector3? = nil
local _chaseTarget: Player? = nil
local _lastKnownTargetPos: Vector3? = nil
local _lastSeenTime = 0
local _directMoveBlockedUntil = 0
local _stunUntil = 0
local _lastAttackTime = 0
local _animHandle: MonsterAnimHelper.AnimHandle? = nil
local _warehouseBreachUntil = 0
local _warehouseBreachTargetPos: Vector3? = nil
local _patrolVisit = 0

local function isWarehouseBreachActive(): boolean
	return _warehouseBreachUntil > 0 and RoundClock.Now() < _warehouseBreachUntil
end

local function broadcastCombat(payload: { [string]: any })
	local evt = RemoteNames.GetEvent(RemoteNames.Events.MonsterCombatEvent)
	if evt ~= nil then
		evt:FireAllClients(payload)
	end
end

-- Replicate event times, not poses. Rebase the timestamps after a technical pause.
local stateTime = 0
local breachTime: number? = nil
local function syncMotion()
	local model = _monsterModel
	if not model then
		return
	end
	model:SetAttribute("MotionStart", RoundClock.ToServerTime(stateTime))
	model:SetAttribute(
		"BreachStart",
		if breachTime then RoundClock.ToServerTime(breachTime) else nil
	)
end

local function setState(nextState: MonsterState)
	if _monsterModel then
		_monsterModel:SetAttribute(
			"HeardPoint",
			if nextState == "Investigate" then _investigateTarget else nil
		)
	end
	if _state == nextState then
		return
	end
	_state = nextState
	stateTime = RoundClock.Now()
	syncMotion()
	if _monsterModel ~= nil then
		_monsterModel:SetAttribute("State", nextState)
	end
end

local function releaseGrip(action: Action)
	local root, target = action.held, action.target
	action.held = nil
	if not root or not root.Parent or not target then
		return
	end
	-- A locker or the last-life freeze may already own this anchor.
	local role = target:GetAttribute("WarehouseRole")
	if
		target.Character == root.Parent
		and (
			target:GetAttribute("IsHiding")
			or (
				_warehouseMode
				and (WarehouseLives.IsBreached() or role == "Dispatcher" or role == "Coordinator")
			)
		)
	then
		return
	end
	root.Anchored = false
end

local function clearAction()
	local action = _action
	if not action then
		return
	end
	_action = nil
	if action.held and action.target then
		releaseGrip(action)
		broadcastCombat({
			Kind = "FinisherCancel",
			TargetUserId = action.target.UserId,
			Listener = _warehouseMode,
		})
	end
	breachTime = nil
	if _monsterModel then
		_monsterModel:SetAttribute("BreachStart", nil)
		_monsterModel:SetAttribute("BreachPoint", nil)
		_monsterModel:SetAttribute("BreachGate", nil)
		_monsterModel:SetAttribute("ContactRange", nil)
		_monsterModel:SetAttribute("StrikeDirection", nil)
	end
end

local function loadMonsterAnimations(model: Model, hum: Humanoid)
	local ids = GameConfig.MONSTER_ANIMATION_IDS :: { [string]: string }
	_animHandle = MonsterAnimHelper.Create(model, hum, "MonsterAnimations", {
		{
			Name = "Walk",
			Loop = true,
			Priority = Enum.AnimationPriority.Movement,
			PublishedId = ids.Walk,
		},
		{
			Name = "Run",
			Loop = true,
			Priority = Enum.AnimationPriority.Movement,
			PublishedId = ids.Run,
		},
		{
			Name = "Attack",
			Loop = false,
			Priority = Enum.AnimationPriority.Action2,
			PublishedId = ids.Attack,
		},
		{
			Name = "Recover",
			Loop = false,
			Priority = Enum.AnimationPriority.Action2,
			PublishedId = ids.Recover,
		},
		{
			Name = "Finisher",
			Loop = false,
			Priority = Enum.AnimationPriority.Action4,
			PublishedId = ids.Finisher,
		},
	})
end

local function setLocomotionTrack(trackName: string?, speed: number?)
	if _animHandle ~= nil then
		_animHandle:SetLocomotion(trackName, speed)
	end
end

local function playActionTrack(trackName: string, speed: number?): boolean
	if _animHandle == nil then
		return false
	end
	return _animHandle:PlayAction(trackName, speed)
end

local function collectWaypoints(): { BasePart }
	local folder = Workspace:FindFirstChild("MonsterWaypoints")
	if folder == nil then
		return {}
	end
	local list: { BasePart } = {}
	local act = GameStateService.GetCurrentAct()
	for _, child in ipairs(folder:GetChildren()) do
		if child:IsA("BasePart") then
			local name = child.Name
			local include = if _warehouseMode or act == 1
				then string.sub(name, 1, 13) == "Warehouse_WP_"
				else (act >= 2 and string.sub(name, 1, 9) == "Wing2_WP_")
					or (
						act >= 3
						and (
							string.sub(name, 1, 9) == "Wing3_WP_"
							or string.sub(name, 1, 7) == "Hub_WP_"
						)
					)
			if include then
				table.insert(list, child)
			end
		end
	end
	table.sort(list, function(a: BasePart, b: BasePart): boolean
		local na = tonumber(string.match(a.Name, "%d+$"))
		local nb = tonumber(string.match(b.Name, "%d+$"))
		if na ~= nil and nb ~= nil and na ~= nb then
			return na < nb
		end
		return a.Name < b.Name
	end)
	return list
end

local function distXZ(a: Vector3, b: Vector3): number
	local dx = a.X - b.X
	local dz = a.Z - b.Z
	return math.sqrt(dx * dx + dz * dz)
end

local function isPlayerTargetable(player: Player): boolean
	if player.Parent ~= Players or not isOnDuty() then
		return false
	end
	if
		player:GetAttribute("IsSpectatorHost") == true
		or player:GetAttribute("IsHiding") == true
		or ReviveService.IsDowned(player)
		or ReviveService.IsImmune(player)
	then
		return false
	end
	if
		not _warehouseMode
		and GameStateService.GetCurrentAct() < 3
		and ZoneService.IsPlayerInHub(player)
	then
		return false
	end
	local char = player.Character
	if char == nil or not char:IsDescendantOf(Workspace) then
		return false
	end
	local root = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	if root == nil or not root:IsA("BasePart") or hum == nil or hum.Health <= 0 then
		return false
	end
	if _warehouseMode then
		if root.Position.Z > -280 then
			return false
		end
		if
			player:GetAttribute("WarehouseRole") ~= "Runner"
			or Workspace:GetAttribute("WarehouseBriefingUntil") ~= nil
			or WarehouseLives.IsBreached()
			or WarehouseLives.IsSafe(player)
		then
			return false
		end
	end
	return true
end

local function buildObstacleRaycastParams(extraExclude: Instance?): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	local excludes: { Instance } = {}
	if _monsterModel ~= nil then
		table.insert(excludes, _monsterModel)
	end
	local zonesFolder = Workspace:FindFirstChild("Zones")
	if zonesFolder ~= nil then
		table.insert(excludes, zonesFolder)
	end
	local wpFolder = Workspace:FindFirstChild("MonsterWaypoints")
	if wpFolder ~= nil then
		table.insert(excludes, wpFolder)
	end
	if extraExclude ~= nil then
		table.insert(excludes, extraExclude)
	end
	params.FilterDescendantsInstances = excludes
	return params
end

local function canSeeTarget(origin: Vector3, targetChar: Model, targetPos: Vector3): boolean
	local eyeOrigin = origin + Vector3.new(0, 1.8, 0)
	local targetAim = targetPos + Vector3.new(0, 0.8, 0)
	local direction = targetAim - eyeOrigin
	if direction.Magnitude > GameConfig.MONSTER_VISION_RANGE then
		return false
	end
	local params = buildObstacleRaycastParams(targetChar)
	local result = Workspace:Raycast(eyeOrigin, direction, params)
	return result == nil
end

local function hasClearWalkCorridor(origin: Vector3, targetChar: Model, targetPos: Vector3): boolean
	local flatDelta = Vector3.new(targetPos.X - origin.X, 0, targetPos.Z - origin.Z)
	local flatDist = flatDelta.Magnitude
	if flatDist < 1.2 then
		return true
	end
	if flatDist > DIRECT_CHASE_MAX_DIST or math.abs(targetPos.Y - origin.Y) > 4.2 then
		return false
	end

	local dir = flatDelta.Unit
	local side = dir:Cross(Vector3.yAxis)
	local params = buildObstacleRaycastParams(targetChar)
	local sweepDist = math.max(0.5, flatDist - 1.2)
	local sweepVec = dir * sweepDist

	-- Проверяем корпус монстра (ширина ±1.45) на уровне бочек/паллет и груди, чтобы он не бежал в них лбом
	for _, yOffset in ipairs({ -2.3, -0.2 }) do
		for _, lateral in ipairs({ -1.45, 0, 1.45 }) do
			local rayStart = Vector3.new(origin.X, origin.Y + yOffset, origin.Z) + side * lateral
			if Workspace:Raycast(rayStart, sweepVec, params) ~= nil then
				return false
			end
		end
	end

	-- Проверяем, что на середине прямого отрезка под ногами есть пол
	local midAbove = Vector3.new(origin.X, origin.Y + 1.0, origin.Z) + dir * (flatDist * 0.5)
	if Workspace:Raycast(midAbove, Vector3.new(0, -8.5, 0), params) == nil then
		return false
	end

	return true
end

local function findNearestVisibleTarget(): Player?
	local mRoot = _monsterRoot
	if mRoot == nil then
		return nil
	end
	local bestPlayer: Player? = nil
	local bestDist = GameConfig.MONSTER_VISION_RANGE

	for _, player in ipairs(Players:GetPlayers()) do
		if isPlayerTargetable(player) then
			local char = player.Character :: Model
			local pRoot = char:FindFirstChild("HumanoidRootPart") :: BasePart
			local dist = (pRoot.Position - mRoot.Position).Magnitude
			if dist < bestDist and canSeeTarget(mRoot.Position, char, pRoot.Position) then
				bestDist = dist
				bestPlayer = player
			end
		end
	end
	return bestPlayer
end

local function findAudibleRunningPos(): Vector3?
	local mRoot = _monsterRoot
	if mRoot == nil then
		return nil
	end
	local bestPos: Vector3? = nil
	local bestDist = HEARING_RANGE
	for _, player in ipairs(Players:GetPlayers()) do
		if isPlayerTargetable(player) then
			local char = player.Character :: Model
			local pRoot = char:FindFirstChild("HumanoidRootPart") :: BasePart
			local d = distXZ(pRoot.Position, mRoot.Position)
			local flatVel = Vector3.new(
				pRoot.AssemblyLinearVelocity.X,
				0,
				pRoot.AssemblyLinearVelocity.Z
			).Magnitude
			if d < bestDist and flatVel >= HEARING_MIN_SPEED then
				bestDist = d
				bestPos = pRoot.Position
			end
		end
	end
	return bestPos
end

local waypointNearAnyTarget: (Vector3, number) -> boolean

local function pickSmartPatrolWaypoint(fromPos: Vector3, lastVisited: BasePart?): BasePart?
	local wps = collectWaypoints()
	if #wps == 0 then
		return nil
	end
	if #wps == 1 then
		return wps[1]
	end

	local targetPlayerPos: Vector3? = nil
	for _, player in ipairs(Players:GetPlayers()) do
		if isPlayerTargetable(player) and player.Character ~= nil then
			local pRoot = player.Character:FindFirstChild("HumanoidRootPart")
			if pRoot ~= nil and pRoot:IsA("BasePart") then
				targetPlayerPos = pRoot.Position
				break
			end
		end
	end

	local candidates: { BasePart } = {}
	local safeCandidates: { BasePart } = {}
	for _, wp in ipairs(wps) do
		local d = distXZ(wp.Position, fromPos)
		local dy = math.abs(wp.Position.Y - fromPos.Y)
		if wp ~= lastVisited and (d > 14 or dy > 6) then
			table.insert(candidates, wp)
			if not waypointNearAnyTarget(wp.Position, 22) then
				table.insert(safeCandidates, wp)
			end
		end
	end
	if #candidates == 0 then
		return wps[math.random(1, #wps)]
	end
	local pool = if #safeCandidates > 0 then safeCandidates else candidates

	-- На складе ведём монстра по активному сектору бегуна, периодически
	-- срезая через соседние точки маршрута, но не вставая игроку в упор.
	if _warehouseMode and targetPlayerPos ~= nil then
		_patrolVisit += 1
		if _patrolVisit % 3 == 0 then
			local sweep: { BasePart } = {}
			for _, wp in ipairs(pool) do
				local dt = distXZ(wp.Position, targetPlayerPos)
				if dt >= 60 and dt <= 340 then
					table.insert(sweep, wp)
				end
			end
			if #sweep > 0 then
				pool = sweep
			end
		else
			local ranked: { { Part: BasePart, Score: number } } = {}
			for _, wp in ipairs(pool) do
				local dt = distXZ(wp.Position, targetPlayerPos)
				local df = distXZ(wp.Position, fromPos)
				local score = math.abs(dt - 48) + math.max(0, df - 230) * 0.4
				table.insert(ranked, { Part = wp, Score = score })
			end
			table.sort(
				ranked,
				function(
					a: { Part: BasePart, Score: number },
					b: { Part: BasePart, Score: number }
				): boolean
					return a.Score < b.Score
				end
			)
			local topCount = math.min(3, #ranked)
			if topCount > 0 then
				return ranked[math.random(1, topCount)].Part
			end
		end
	end

	local huntBias = if _warehouseMode then 0.78 else 0.42
	if targetPlayerPos ~= nil and math.random() < huntBias then
		table.sort(pool, function(a: BasePart, b: BasePart): boolean
			return distXZ(a.Position, targetPlayerPos :: Vector3)
				< distXZ(b.Position, targetPlayerPos :: Vector3)
		end)
		local topCount = math.min(3, #pool)
		return pool[math.random(1, topCount)]
	end

	local nearby: { BasePart } = {}
	for _, wp in ipairs(pool) do
		if distXZ(wp.Position, fromPos) <= 280 then
			table.insert(nearby, wp)
		end
	end
	local finalPool = if #nearby > 0 then nearby else pool
	return finalPool[math.random(1, #finalPool)]
end

waypointNearAnyTarget = function(pos: Vector3, minDist: number): boolean
	for _, player in ipairs(Players:GetPlayers()) do
		local char = player.Character
		local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
		if root ~= nil and root:IsA("BasePart") and distXZ(root.Position, pos) < minDist then
			return true
		end
	end
	return false
end

-- Repositioning must not drop the monster right next to a player.
local function getSafeRelocateWaypoint(fromPos: Vector3, minPlayerDist: number): Vector3?
	local wps = collectWaypoints()
	if #wps == 0 then
		return nil
	end
	local best: BasePart = wps[1]
	local bestScore = -math.huge
	for _, wp in ipairs(wps) do
		local nearestPlayer = 80
		local anyPlayer = false
		for _, player in ipairs(Players:GetPlayers()) do
			local char = player.Character
			local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
			if root ~= nil and root:IsA("BasePart") then
				anyPlayer = true
				nearestPlayer = math.min(nearestPlayer, distXZ(root.Position, wp.Position))
			end
		end
		if not anyPlayer then
			nearestPlayer = 80
		end
		local fromDist = math.min(distXZ(wp.Position, fromPos), 420)
		local score = nearestPlayer * 2.5 + fromDist * 0.35
		if nearestPlayer < minPlayerDist then
			score -= 300
		end
		if score > bestScore then
			bestScore = score
			best = wp
		end
	end
	return best.Position
end

local function computeHorizontalDir(fromPos: Vector3, toPos: Vector3): Vector3
	local flat = Vector3.new(toPos.X - fromPos.X, 0, toPos.Z - fromPos.Z)
	if flat.Magnitude < 0.05 then
		return Vector3.new(0, 0, -1)
	end
	return flat.Unit
end

local function facePositionXZ(mRoot: BasePart, targetPos: Vector3)
	local flatTarget = Vector3.new(targetPos.X, mRoot.Position.Y, targetPos.Z)
	if (flatTarget - mRoot.Position).Magnitude > 0.1 and _monsterModel ~= nil then
		_monsterModel:PivotTo(CFrame.lookAt(mRoot.Position, flatTarget))
	end
end

local function inStrikeArea(mRoot: BasePart, point: Vector3, direction: Vector3): boolean
	local delta = point - mRoot.Position
	local forward = delta:Dot(direction)
	local lateral = math.abs(delta:Dot(direction:Cross(Vector3.yAxis)))
	-- A narrow strip at full extension and a cone up close. Turning during
	-- wind-up cannot sweep the strip around to catch a dodge.
	return delta.Magnitude <= GameConfig.MONSTER_ATTACK_RANGE
		and math.abs(delta.Y) <= GameConfig.LISTENER_HIT_MAX_HEIGHT
		and forward > 0.05
		and lateral <= math.min(forward, GameConfig.LISTENER_HIT_HALF_WIDTH)
end

local function canStrike(mRoot: BasePart, char: Model, point: Vector3, direction: Vector3): boolean
	local facing = mRoot.CFrame.LookVector * Vector3.new(1, 0, 1)
	if not inStrikeArea(mRoot, point, direction) or not inStrikeArea(mRoot, point, facing) then
		return false
	end
	local delta = point - mRoot.Position
	local contact = mRoot.Position + direction * delta:Dot(direction) + Vector3.yAxis * delta.Y
	return CombatGeometry.Clear(mRoot.Position, point, mRoot.Parent, char)
		and CombatGeometry.Clear(mRoot.Position, contact, mRoot.Parent, char)
end

-- Aim at the near face, even when the watcher is near the end of a wide gate.
-- The first solid hit must be that gate, both now and on the breaking blow.
local function gateContact(mRoot: BasePart, gate: BasePart): Vector3?
	if gate:GetAttribute("IsOpen") ~= false or not gate.CanCollide then
		return nil
	end
	local origin = mRoot.Position - Vector3.yAxis * 0.46
	local half = gate.Size * 0.5
	local localPos = gate.CFrame:PointToObjectSpace(origin)
	local near = gate.CFrame:PointToWorldSpace(localPos:Max(-half):Min(half))
	local ray = near - origin
	if
		ray.Magnitude < 0.05
		or ray.Magnitude > GameConfig.MONSTER_ATTACK_RANGE
		or math.abs(ray.Y) > 0.5
	then
		return nil
	end
	local hit = Workspace:Raycast(
		origin,
		ray + ray.Unit * 0.15,
		CombatGeometry.SolidParams(mRoot.Parent, nil, true)
	)
	return if hit and hit.Instance == gate then hit.Position else nil
end

local function tryBreachClosedWarehouseGate(): boolean
	if
		not _warehouseMode
		or _action
		or _combatLock
		or _state == "Stunned"
		or not isOnDuty()
		or isWarehouseBreachActive()
	then
		return false
	end
	local mRoot, hum, model = _monsterRoot, _monsterHumanoid, _monsterModel
	local map = Workspace:FindFirstChild("Map")
	local wh = map and map:FindFirstChild("Warehouse")
	local gates = wh and wh:FindFirstChild("Gates")
	if not mRoot or not hum or not model or not gates then
		return false
	end
	for _, gate in gates:GetChildren() do
		if not gate:IsA("BasePart") then
			continue
		end
		local point = gateContact(mRoot, gate)
		if not point or distXZ(point, mRoot.Position) < 0.1 then
			continue
		end
		local action: Action = { gate = gate }
		_action = action
		hum.WalkSpeed = 0
		hum:MoveTo(mRoot.Position)
		setLocomotionTrack(nil)
		facePositionXZ(mRoot, point)
		local started = RoundClock.Now()
		breachTime = started
		model:SetAttribute("BreachGate", gate.Name)
		model:SetAttribute("BreachPoint", point)
		syncMotion()
		playActionTrack("Attack", 0.85)
		local impactAt = started + GameConfig.LISTENER_BREACH_IMPACT
		while _action == action and RoundClock.Now() < impactAt do
			if gate.Parent ~= gates or gate:GetAttribute("IsOpen") ~= false or not isOnDuty() then
				clearAction()
				return true
			end
			RoundClock.Wait(math.min(0.05, impactAt - RoundClock.Now()))
		end
		if _action ~= action then
			return true
		end
		local hit = if gate.Parent == gates
				and gate:IsDescendantOf(Workspace)
				and isOnDuty()
			then gateContact(mRoot, gate)
			else nil
		if
			hit
			and (hit - point).Magnitude <= 1
			and inStrikeArea(mRoot, point, mRoot.CFrame.LookVector)
		then
			gate:SetAttribute("IsOpen", true)
			gate.CanCollide = false
			gate.Transparency = 0.78
			RoundClock.Wait(
				math.max(0, started + GameConfig.LISTENER_BREACH_DURATION - RoundClock.Now())
			)
		end
		if _action == action then
			clearAction()
		end
		-- Always leave the old path: a stun or a reset may have moved its owner.
		return true
	end
	return false
end

local function performRegularAttack(target: Player)
	local mRoot = _monsterRoot
	local hum = _monsterHumanoid
	if mRoot == nil or hum == nil then
		return
	end
	local char = target.Character
	local tRoot = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
	local tHum = if char ~= nil then char:FindFirstChildOfClass("Humanoid") else nil
	if tRoot == nil or not tRoot:IsA("BasePart") or tHum == nil then
		return
	end

	_combatLock = true
	_lastAttackTime = RoundClock.Now()
	local attackTime = _lastAttackTime
	local attackDir = computeHorizontalDir(mRoot.Position, tRoot.Position)
	if _monsterModel then
		_monsterModel:SetAttribute("ContactRange", distXZ(mRoot.Position, tRoot.Position))
		_monsterModel:SetAttribute("StrikeDirection", attackDir)
	end
	setState("Attacking")
	hum.WalkSpeed = 0
	hum:MoveTo(mRoot.Position)
	setLocomotionTrack(nil)
	facePositionXZ(mRoot, tRoot.Position)

	playActionTrack("Attack", 1.0)
	RoundClock.Wait(GameConfig.LISTENER_HIT_DELAY)

	if mRoot ~= _monsterRoot or attackTime ~= _lastAttackTime then
		return
	end
	if _state == "Attacking" and target.Character == char and isPlayerTargetable(target) then
		local curChar = target.Character
		local curRoot = if curChar ~= nil then curChar:FindFirstChild("HumanoidRootPart") else nil
		local curHum = if curChar ~= nil then curChar:FindFirstChildOfClass("Humanoid") else nil
		if curRoot ~= nil and curRoot:IsA("BasePart") and curHum ~= nil then
			if curChar and canStrike(mRoot, curChar, curRoot.Position, attackDir) then
				local newHealth = math.max(1, curHum.Health - GameConfig.MONSTER_ATTACK_DAMAGE)
				curHum.Health = newHealth
				local preRagdollWalkSpeed = curHum.WalkSpeed
				if preRagdollWalkSpeed <= 0 then
					preRagdollWalkSpeed = _preRagdollWalkSpeed[target] or 0
				end

				local dir = computeHorizontalDir(mRoot.Position, curRoot.Position)
				local knockbackVel = dir * GameConfig.MONSTER_KNOCKBACK_SPEED
					+ Vector3.new(0, GameConfig.MONSTER_KNOCKBACK_UP, 0)

				RagdollService.ApplyKnockbackRagdoll(
					target,
					knockbackVel,
					GameConfig.MONSTER_RAGDOLL_DURATION,
					false
				)
				if preRagdollWalkSpeed > 0 and RagdollService.IsRagdolled(target) then
					_preRagdollWalkSpeed[target] = preRagdollWalkSpeed
				end

				broadcastCombat({
					Kind = "Hit",
					TargetUserId = target.UserId,
					AttackerPos = mRoot.Position,
					KnockbackVelocity = knockbackVel,
					Damage = GameConfig.MONSTER_ATTACK_DAMAGE,
					RemainingHealth = newHealth,
					RagdollDuration = GameConfig.MONSTER_RAGDOLL_DURATION,
				})
			end
		end
	end

	RoundClock.Wait(0.26)
	if mRoot ~= _monsterRoot or attackTime ~= _lastAttackTime then
		return
	end
	if _state == "Attacking" then
		playActionTrack("Recover", 1.0)
		RoundClock.Wait(0.57)
	end

	if mRoot ~= _monsterRoot or attackTime ~= _lastAttackTime then
		return
	end
	_combatLock = false
	if _monsterModel then
		_monsterModel:SetAttribute("StrikeDirection", nil)
	end
	if _state == "Attacking" then
		if isPlayerTargetable(target) then
			_chaseTarget = target
			setState("Chase")
		else
			_chaseTarget = nil
			setState("Patrol")
		end
	end
end

local function resolveRestoreWalkSpeed(player: Player, hum: Humanoid): number
	local preRagdoll = _preRagdollWalkSpeed[player]
	if RagdollService.IsRagdolled(player) and preRagdoll ~= nil and preRagdoll > 0 then
		return preRagdoll
	end
	if hum.WalkSpeed > 0 then
		return hum.WalkSpeed
	end
	local speedMult = player:GetAttribute("SpeedMultiplier")
	local mult = if typeof(speedMult) == "number" then speedMult else 1
	return if mult > 0 then 16 * mult else 16
end

local function performFinisher(target: Player)
	local mRoot = _monsterRoot
	local hum = _monsterHumanoid
	local mModel = _monsterModel
	if mRoot == nil or hum == nil or mModel == nil then
		return
	end
	local char = target.Character
	local tRoot = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
	local tHum = if char ~= nil then char:FindFirstChildOfClass("Humanoid") else nil
	if tRoot == nil or not tRoot:IsA("BasePart") or tHum == nil then
		return
	end

	_combatLock = true
	_lastAttackTime = RoundClock.Now()
	local attackTime = _lastAttackTime
	setState("Finisher")
	hum.WalkSpeed = 0
	hum:MoveTo(mRoot.Position)
	setLocomotionTrack(nil)

	-- Выстраиваем монстра и жертву лицом друг к другу для сцены добивания
	local dirToVictim = computeHorizontalDir(mRoot.Position, tRoot.Position)
	local monsterPos = mRoot.Position
	local victimPos = CombatGeometry.FinisherPosition(mRoot, tRoot, dirToVictim, 4.8)
	mModel:SetAttribute("ContactRange", distXZ(monsterPos, victimPos))
	mModel:PivotTo(CFrame.lookAt(monsterPos, monsterPos + dirToVictim))

	local restoreWalkSpeed = resolveRestoreWalkSpeed(target, tHum)
	_preRagdollWalkSpeed[target] = nil
	RagdollService.Unragdoll(target)
	tHum.WalkSpeed = 0
	tHum.JumpPower = 0
	tRoot.Anchored = true
	char:PivotTo(CFrame.lookAt(victimPos, victimPos - dirToVictim))

	broadcastCombat({
		Kind = "FinisherStart",
		TargetUserId = target.UserId,
		MonsterRoot = mRoot,
		Listener = _warehouseMode,
		-- Fixed before the grab: clients may still be receiving the two pivots.
		ListenerFrame = if _warehouseMode
			then CFrame.lookAt(monsterPos, monsterPos + dirToVictim)
			else nil,
		VictimFrame = tRoot.CFrame,
		StartedAt = RoundClock.ToServerTime(stateTime),
		Duration = GameConfig.MONSTER_FINISHER_DURATION,
		ImpactDelay = GameConfig.MONSTER_FINISHER_IMPACT_DELAY,
	})

	playActionTrack("Finisher", 1.0)

	local impactAt = RoundClock.Now() + GameConfig.MONSTER_FINISHER_IMPACT_DELAY
	while RoundClock.Now() < impactAt do
		if
			_state ~= "Finisher"
			or target.Parent == nil
			or target.Character ~= char
			or attackTime ~= _lastAttackTime
		then
			break
		end
		RoundClock.Wait(0.05)
	end

	-- Отпускаем якорь жертвы
	if tRoot.Parent ~= nil then
		tRoot.Anchored = false
	end

	if
		_state == "Finisher"
		and target.Parent ~= nil
		and target.Character == char
		and mRoot == _monsterRoot
		and attackTime == _lastAttackTime
		and isPlayerTargetable(target)
		and (mRoot.Position - tRoot.Position).Magnitude <= GameConfig.MONSTER_ATTACK_RANGE + 3.2
		and CombatGeometry.Clear(mRoot.Position, tRoot.Position, mModel, char)
	then
		tHum.Health = 1
		local finisherKnockback = dirToVictim * (GameConfig.MONSTER_KNOCKBACK_SPEED * 1.45)
			+ Vector3.new(0, GameConfig.MONSTER_KNOCKBACK_UP * 1.25, 0)

		RagdollService.ApplyKnockbackRagdoll(target, finisherKnockback, nil, true)
		local lethalImpact: boolean
		if _warehouseMode then
			-- Warehouse lives are team-wide; no frostbite/revive state here.
			-- ReportLethal is the contract: false means the hit was rejected
			-- (round inactive, input blocked or target is not the Runner).
			lethalImpact = WarehouseLives.ReportLethal(target, char)
		else
			ReviveService.DownPlayer(target)
			lethalImpact = target:GetAttribute("IsDowned") == true
		end

		broadcastCombat({
			Kind = "FinisherImpact",
			TargetUserId = target.UserId,
			AttackerPos = mRoot.Position,
			KnockbackVelocity = finisherKnockback,
			Listener = _warehouseMode,
			Lethal = lethalImpact,
		})

		local remainingAnim = math.max(
			0.1,
			GameConfig.MONSTER_FINISHER_DURATION - GameConfig.MONSTER_FINISHER_IMPACT_DELAY
		)
		RoundClock.Wait(remainingAnim)
	else
		-- Прервано петардой: жертва спасена из захвата
		broadcastCombat({ Kind = "FinisherCancel", TargetUserId = target.UserId })
		if tHum.Parent ~= nil and not ReviveService.IsDowned(target) then
			tHum.WalkSpeed = restoreWalkSpeed
			tHum.JumpPower = 50
		end
	end

	if mRoot ~= _monsterRoot or attackTime ~= _lastAttackTime then
		return
	end
	_combatLock = false
	if _state == "Finisher" then
		_chaseTarget = nil
		_lastKnownTargetPos = nil
		setState("Patrol")
	end
end

local function isSpaceClearAt(pos: Vector3, ignoreFloor: BasePart?): boolean
	local ovParams = OverlapParams.new()
	ovParams.FilterType = Enum.RaycastFilterType.Exclude
	ovParams.RespectCanCollide = true
	local excludes: { Instance } = {}
	if _monsterModel ~= nil then
		table.insert(excludes, _monsterModel)
	end
	if ignoreFloor ~= nil then
		table.insert(excludes, ignoreFloor)
	end
	local zonesFolder = Workspace:FindFirstChild("Zones")
	if zonesFolder ~= nil then
		table.insert(excludes, zonesFolder)
	end
	local wpFolder = Workspace:FindFirstChild("MonsterWaypoints")
	if wpFolder ~= nil then
		table.insert(excludes, wpFolder)
	end
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Character ~= nil then
			table.insert(excludes, p.Character)
		end
	end
	ovParams.FilterDescendantsInstances = excludes

	local hits = Workspace:GetPartBoundsInBox(
		CFrame.new(pos.X, pos.Y + 0.3, pos.Z),
		Vector3.new(3.0, 4.2, 3.0),
		ovParams
	)
	return #hits == 0
end

local function findFreeNearbyFloorPos(
	centerPos: Vector3,
	minRadius: number,
	maxRadius: number,
	preferredFloorY: number?
): Vector3?
	local params = buildObstacleRaycastParams(nil)
	local baseFloorY = centerPos.Y - 4.9
	local bestCandidate: Vector3? = nil
	local bestScore = math.huge
	local midRadius = (minRadius + maxRadius) * 0.5

	for _, radius in ipairs({ minRadius, midRadius, maxRadius }) do
		for step = 0, 7 do
			local angle = (step / 8) * math.pi * 2
			local offset = Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
			local probe =
				Vector3.new(centerPos.X + offset.X, centerPos.Y + 4.0, centerPos.Z + offset.Z)
			local floorHit = Workspace:Raycast(probe, Vector3.new(0, -22.0, 0), params)
			if floorHit ~= nil then
				local floorY = floorHit.Position.Y
				if floorY <= baseFloorY + 2.5 and floorY >= baseFloorY - 16.0 then
					local rootCand = Vector3.new(probe.X, floorY + 4.9, probe.Z)
					if isSpaceClearAt(rootCand, floorHit.Instance) then
						local hitSize = floorHit.Instance.Size
						local isWideFloor = hitSize.X >= 10 and hitSize.Z >= 10
						local heightCost = if preferredFloorY ~= nil
							then math.abs(floorY - preferredFloorY) * 2.0
							else floorY * 2.0
						local score = heightCost + radius * 0.25 + (if isWideFloor then -30 else 0)
						if score < bestScore then
							bestScore = score
							bestCandidate = rootCand
						end
					end
				end
			end
		end
	end

	return bestCandidate
end

local function recoverFromStuck(hum: Humanoid, mRoot: BasePart, avoidGoalPos: Vector3?)
	_directMoveBlockedUntil = RoundClock.Now() + DIRECT_BLOCK_AFTER_STUCK
	local startPos = mRoot.Position
	local prefFloorY = if avoidGoalPos ~= nil then avoidGoalPos.Y - 3.0 else nil
	local escapePos = findFreeNearbyFloorPos(startPos, 5.0, 10.5, prefFloorY)
	if escapePos == nil then
		return
	end

	hum:MoveTo(escapePos)
	RoundClock.Wait(0.22)

	if _state == "Stunned" or _combatLock or mRoot.Parent == nil then
		return
	end

	local stuckOnProp = distXZ(mRoot.Position, startPos) < 0.8
		or (mRoot.Position.Y - escapePos.Y) > 1.8
	if stuckOnProp and _monsterModel ~= nil then
		mRoot.AssemblyLinearVelocity = Vector3.zero
		local lookTarget = if avoidGoalPos ~= nil
			then Vector3.new(avoidGoalPos.X, escapePos.Y, avoidGoalPos.Z)
			else escapePos + mRoot.CFrame.LookVector
		if (lookTarget - escapePos).Magnitude > 0.1 then
			_monsterModel:PivotTo(CFrame.lookAt(escapePos, lookTarget))
		else
			_monsterModel:PivotTo(CFrame.new(escapePos))
		end
		hum:MoveTo(escapePos)
	end
end

local function computePathWaypoints(startPos: Vector3, destination: Vector3): { Vector3 }?
	local function runCompute(fromPos: Vector3, toPos: Vector3, radius: number): { Vector3 }?
		local path = PathfindingService:CreatePath({
			AgentRadius = radius,
			AgentHeight = 8.0,
			AgentCanJump = false,
			WaypointSpacing = 4,
			Costs = {
				WarehouseGate = 4.0,
			},
		})
		local ok = pcall(function()
			path:ComputeAsync(fromPos, toPos)
		end)
		if ok and path.Status == Enum.PathStatus.Success then
			local rawWps = path:GetWaypoints()
			local pts: { Vector3 } = {}
			for idx = 2, #rawWps do
				table.insert(pts, rawWps[idx].Position)
			end
			if #pts > 0 then
				return pts
			end
		end
		return nil
	end

	local directPts = runCompute(startPos, destination, 2.5)
	if directPts ~= nil then
		return directPts
	end

	-- Если цель или старт прижаты к бочкам/стеллажу и NavMesh не зацепился — сдвигаем точку на ближайший чистый пол
	local prefFloorY = destination.Y - 3.0
	local altGoal = findFreeNearbyFloorPos(destination, 3.5, 6.5, prefFloorY)
	if altGoal ~= nil then
		local pts = runCompute(startPos, altGoal, 2.5)
		if pts ~= nil then
			return pts
		end
	end

	local altStart = findFreeNearbyFloorPos(startPos, 4.0, 8.5, prefFloorY)
	if altStart ~= nil then
		local targetPt = altGoal or destination
		local pts = runCompute(altStart, targetPt, 2.3)
		if pts ~= nil then
			table.insert(pts, 1, altStart)
			return pts
		end
	end

	return runCompute(startPos, altGoal or destination, 2.1)
end

local function moveAlongPath(
	destination: Vector3,
	maxStepSeconds: number,
	breakOnDirectSight: boolean,
	expectedState: MonsterState?
): boolean
	local mRoot = _monsterRoot
	local hum = _monsterHumanoid
	if mRoot == nil or hum == nil then
		return false
	end

	if
		distXZ(mRoot.Position, destination) <= 3.2
		and math.abs(mRoot.Position.Y - destination.Y) <= 5.0
	then
		return true
	end

	local points = computePathWaypoints(mRoot.Position, destination)
	if Drive.matches(mRoot) then
		return false
	end
	if not isOnDuty() then
		return false
	end
	if points == nil then
		recoverFromStuck(hum, mRoot, destination)
		return false
	end

	local startTime = RoundClock.Now()
	local totalPoints = #points
	for wpIdx, pt in ipairs(points) do
		if
			_state == "Stunned"
			or not isOnDuty()
			or _combatLock
			or Drive.matches(mRoot)
			or RoundClock.Now() - startTime > maxStepSeconds
			or (expectedState ~= nil and _state ~= expectedState)
		then
			return false
		end
		tryBreachClosedWarehouseGate()
		hum:MoveTo(pt)
		local lastMoveToAt = RoundClock.Now()
		local lastPos = mRoot.Position
		local lastMoveTime = RoundClock.Now()
		local reachRadius = if wpIdx < totalPoints then 3.2 else 2.6

		-- ВАЖНО: проверяем плоскую XZ-дистанцию и порог по Y для многоэтажных лестниц
		while distXZ(mRoot.Position, pt) > reachRadius or math.abs(mRoot.Position.Y - pt.Y) > 7.5 do
			if
				_state == "Stunned"
				or not isOnDuty()
				or _combatLock
				or Drive.matches(mRoot)
				or RoundClock.Now() - startTime > maxStepSeconds
				or (expectedState ~= nil and _state ~= expectedState)
			then
				return false
			end
			tryBreachClosedWarehouseGate()
			if RoundClock.Now() - lastMoveToAt >= 1.0 then
				hum:MoveTo(pt)
				lastMoveToAt = RoundClock.Now()
			end
			if breakOnDirectSight then
				if _state ~= "Chase" and findNearestVisibleTarget() ~= nil then
					return false
				end
				if _state == "Chase" and _chaseTarget ~= nil then
					local char = _chaseTarget.Character
					local tRoot = if char ~= nil
						then char:FindFirstChild("HumanoidRootPart")
						else nil
					if tRoot ~= nil and tRoot:IsA("BasePart") then
						local dy = math.abs(tRoot.Position.Y - mRoot.Position.Y)
						local inStrikeRange = distXZ(tRoot.Position, mRoot.Position)
								<= GameConfig.MONSTER_ATTACK_RANGE
							and dy <= 7.0
						if
							inStrikeRange
							or (
								RoundClock.Now() >= _directMoveBlockedUntil
								and hasClearWalkCorridor(
									mRoot.Position,
									char :: Model,
									tRoot.Position
								)
							)
						then
							return false
						end
					end
				end
			end
			RoundClock.Wait(0.16)
			if distXZ(mRoot.Position, lastPos) > 0.75 then
				lastPos = mRoot.Position
				lastMoveTime = RoundClock.Now()
			elseif RoundClock.Now() - lastMoveTime > STUCK_TIME_LIMIT then
				recoverFromStuck(hum, mRoot, pt)
				return false
			end
		end
	end
	return true
end

function MonsterService.GetState(): MonsterState
	return _state
end

function MonsterService.GetModel(): Model?
	return _monsterModel
end

function MonsterService.GetPosition(): Vector3?
	if _monsterRoot ~= nil then
		return _monsterRoot.Position
	end
	return nil
end

function MonsterService.LureTo(position: Vector3): boolean
	if _state == "Stunned" or _combatLock then
		return false
	end
	-- Если монстр прямо сейчас видит цель в упор, не прерываем прямой контакт,
	-- но если цель скрылась или монстр в патруле/поиске — приманка уводит его в сектор сирены
	if _state == "Chase" and _chaseTarget ~= nil then
		local char = _chaseTarget.Character
		local tRoot = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
		if
			_monsterRoot ~= nil
			and char ~= nil
			and tRoot ~= nil
			and tRoot:IsA("BasePart")
			and canSeeTarget(_monsterRoot.Position, char, tRoot.Position)
		then
			return false
		end
	end
	_chaseTarget = nil
	_lastKnownTargetPos = nil
	_investigateTarget = position
	setState("Investigate")
	return true
end

function MonsterService.Investigate(position: Vector3)
	if _state == "Stunned" or _state == "Chase" or _combatLock then
		return
	end
	_investigateTarget = position
	setState("Investigate")
end

function MonsterService.Stun(durationSeconds: number?)
	if _monsterModel == nil or _monsterRoot == nil then
		return
	end
	clearAction()
	_combatLock = false
	local dur = durationSeconds or GameConfig.PETARD_STUN_DURATION
	if _monsterModel then
		_monsterModel:SetAttribute("StunDuration", dur)
	end
	if _state == "Stunned" then
		-- A second blast has its own recoil, even though the state name hasn't changed.
		stateTime = RoundClock.Now()
		syncMotion()
	end
	setState("Stunned")
	_stunUntil = RoundClock.Now() + dur
	_chaseTarget = nil
	_investigateTarget = nil
	_lastKnownTargetPos = nil
	if _monsterHumanoid ~= nil then
		_monsterHumanoid.WalkSpeed = 0
	end
	setLocomotionTrack(nil)
	playActionTrack("Recover", 0.5)
	MonsterService.Stunned:Fire()
end

function MonsterService.ResetToFarWaypoint()
	local mModel = _monsterModel
	local mRoot = _monsterRoot
	if mModel == nil or mRoot == nil then
		return
	end
	clearAction()
	_combatLock = false
	_directMoveBlockedUntil = 0
	setState("Patrol")
	_chaseTarget = nil
	_investigateTarget = nil
	_lastKnownTargetPos = nil
	_warehouseBreachUntil = 0
	_warehouseBreachTargetPos = nil
	mRoot.AssemblyLinearVelocity = Vector3.zero
	mModel:SetAttribute("WarehouseBreach", nil)
	local farPos = getSafeRelocateWaypoint(mRoot.Position, 45)
	if farPos ~= nil then
		mModel:PivotTo(CFrame.new(farPos + Vector3.new(0, 3.5, 0)))
	end
end

function MonsterService.StartWarehouseBreach(durationSeconds: number?)
	local duration = durationSeconds or WarehouseLives.BreachDuration
	_warehouseBreachUntil = RoundClock.Now() + duration
	_warehouseBreachTargetPos = nil
	clearAction()
	_combatLock = false
	_stunUntil = 0
	_chaseTarget = nil
	_investigateTarget = nil
	_lastKnownTargetPos = nil
	if _monsterHumanoid ~= nil then
		_monsterHumanoid.WalkSpeed = 0
		if _monsterRoot ~= nil then
			_monsterHumanoid:MoveTo(_monsterRoot.Position)
		end
	end
	setLocomotionTrack(nil)
	if _monsterModel ~= nil then
		_monsterModel:SetAttribute("WarehouseBreach", true)
	end
end

function MonsterService.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function MonsterService.Start()
	_trove:Add(MonsterService.Stunned)
	local assets = SafeWait.WaitForChildWarn(ServerStorage, "Assets")
	local rigFolder = if assets ~= nil then SafeWait.WaitForChildWarn(assets, "MonsterRig") else nil
	local template = if rigFolder ~= nil then rigFolder:FindFirstChild("StationWatcher") else nil
	if template == nil or not template:IsA("Model") then
		warn(
			"[MonsterService] Модель ServerStorage.Assets.MonsterRig.StationWatcher не найдена"
		)
		return
	end

	local existing = Workspace:FindFirstChild("StationWatcher")
	if existing ~= nil then
		existing:Destroy()
	end

	local clone = template:Clone()
	clone.Parent = Workspace
	_trove:Add(clone)

	clone:AddTag("StationEnemy")
	_monsterModel = clone
	_monsterHumanoid = clone:FindFirstChildOfClass("Humanoid")
	_monsterRoot = clone.PrimaryPart
	clone:SetAttribute("State", _state)
	stateTime = RoundClock.Now()
	syncMotion()
	_trove:Connect(Workspace:GetAttributeChangedSignal("Paused"), function()
		if not RoundClock.IsPaused() then
			syncMotion()
		end
	end)
	local function hookPlayer(player: Player)
		_trove:Connect(player.CharacterAdded, function()
			_preRagdollWalkSpeed[player] = nil
		end)
		_trove:Connect(player:GetAttributeChangedSignal("IsRagdolled"), function()
			if player:GetAttribute("IsRagdolled") ~= true then
				_preRagdollWalkSpeed[player] = nil
			end
		end)
	end
	_trove:Connect(Players.PlayerAdded, hookPlayer)
	for _, player in ipairs(Players:GetPlayers()) do
		hookPlayer(player)
	end
	_trove:Connect(Players.PlayerRemoving, function(player: Player)
		_preRagdollWalkSpeed[player] = nil
	end)
	if _monsterRoot ~= nil then
		pcall(function()
			(_monsterRoot :: BasePart):SetNetworkOwner(nil)
		end)
	end
	if _monsterHumanoid ~= nil then
		local defaultHip = clone:GetAttribute("DefaultHipHeight")
		if type(defaultHip) == "number" then
			_monsterHumanoid.HipHeight = defaultHip
		end
		loadMonsterAnimations(clone, _monsterHumanoid)
	end

	_waypoints = collectWaypoints()
	MonsterService.ResetToFarWaypoint()

	_trove:Connect(NoiseService.AlertTriggered, function(originPos: Vector3)
		if isOnDuty() then
			MonsterService.Investigate(originPos)
		end
	end)

	_trove:Connect(ReviveService.AllPlayersDowned, function()
		NoiseService.Reset()
		MonsterService.ResetToFarWaypoint()
	end)

	-- Perception & Combat loop
	_trove:Add(task.spawn(function()
		while true do
			RoundClock.Wait(0.18)
			if not isOnDuty() then
				continue
			end
			if isWarehouseBreachActive() then
				continue
			end
			local mRoot = _monsterRoot
			local hum = _monsterHumanoid
			if mRoot == nil or hum == nil then
				continue
			end

			if _state == "Stunned" then
				if RoundClock.Now() >= _stunUntil then
					local farPos = getSafeRelocateWaypoint(mRoot.Position, 40)
					if farPos ~= nil and _monsterModel ~= nil then
						_monsterModel:PivotTo(CFrame.new(farPos + Vector3.new(0, 3.5, 0)))
					end
					setState("Patrol")
				end
				continue
			end

			if _combatLock then
				continue
			end

			local seen = findNearestVisibleTarget()
			if seen ~= nil then
				_chaseTarget = seen
				local seenChar = seen.Character
				local seenRoot = if seenChar ~= nil
					then seenChar:FindFirstChild("HumanoidRootPart")
					else nil
				if seenRoot ~= nil and seenRoot:IsA("BasePart") then
					_lastKnownTargetPos = seenRoot.Position
				end
				_lastSeenTime = RoundClock.Now()
				setState("Chase")
			elseif _state == "Chase" then
				local target = _chaseTarget
				if
					target == nil
					or not isPlayerTargetable(target)
					or RoundClock.Now() - _lastSeenTime > GameConfig.MONSTER_MEMORY_SECONDS
				then
					_chaseTarget = nil
					_lastKnownTargetPos = nil
					setState("Patrol")
				end
			elseif _state == "Patrol" then
				local heardPos = findAudibleRunningPos()
				if heardPos ~= nil then
					_investigateTarget = heardPos
					setState("Investigate")
				end
			end

			if _state == "Chase" and _chaseTarget ~= nil then
				local target = _chaseTarget
				local char = target.Character
				local tRoot = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
				local tHum = if char ~= nil then char:FindFirstChildOfClass("Humanoid") else nil
				if tRoot ~= nil and tRoot:IsA("BasePart") and tHum ~= nil then
					local dist = (tRoot.Position - mRoot.Position).Magnitude
					local dy = math.abs(tRoot.Position.Y - mRoot.Position.Y)
					if
						dist <= GameConfig.MONSTER_ATTACK_RANGE
						and dy <= 7.0
						and Drive.allowAttack(mRoot)
						and RoundClock.Now() - _lastAttackTime >= GameConfig.MONSTER_ATTACK_COOLDOWN
						and isPlayerTargetable(target)
						and CombatGeometry.Clear(mRoot.Position, tRoot.Position, mRoot.Parent, char)
					then
						if tHum.Health <= GameConfig.MONSTER_FINISHER_HP_THRESHOLD then
							task.spawn(performFinisher, target)
						else
							task.spawn(performRegularAttack, target)
						end
					elseif dist > GameConfig.MONSTER_VISION_RANGE * 1.45 then
						_chaseTarget = nil
						_lastKnownTargetPos = nil
						setState("Patrol")
					end
				end
			end
		end
	end))

	-- Movement & Locomotion FSM loop
	_trove:Add(task.spawn(function()
		local lastVisitedWp: BasePart? = nil
		local lastChasePos = Vector3.zero
		local chaseStuckSince = RoundClock.Now()

		while true do
			local hum = _monsterHumanoid
			local mRoot = _monsterRoot
			if not isOnDuty() then
				if hum and mRoot then
					hum:MoveTo(mRoot.Position)
					setLocomotionTrack(nil)
				end
				RoundClock.Wait(0.4)
				continue
			end
			if hum == nil or mRoot == nil then
				RoundClock.Wait(0.4)
				continue
			end

			if isWarehouseBreachActive() then
				-- The breach visual is local; the server only holds the monster still.
				hum.WalkSpeed = 0
				hum:MoveTo(mRoot.Position)
				setLocomotionTrack(nil)
				RoundClock.Wait(0.15)
				continue
			end

			if _state == "Stunned" or _combatLock then
				hum.WalkSpeed = 0
				setLocomotionTrack(nil)
				RoundClock.Wait(0.15)
			elseif Drive.matches(mRoot) then
				local scale = math.clamp(
					(tonumber(Workspace:GetAttribute("Bal_Pressure")) or 1)
						* (tonumber(Workspace:GetAttribute("Bal_S1_MonsterSpeed")) or 1),
					0.45,
					2
				)
				local clip = Drive.walk(
					hum,
					GameConfig.MONSTER_PATROL_SPEED,
					GameConfig.MONSTER_CHASE_SPEED,
					scale
				)
				setLocomotionTrack(clip, if clip == "Run" then 1.1 else 1)
				chaseStuckSince = RoundClock.Now()
				RoundClock.Wait(0.05)
			elseif _state == "Chase" and _chaseTarget ~= nil then
				tryBreachClosedWarehouseGate()
				local pAttr = Workspace:GetAttribute("Bal_Pressure")
				local s1Attr = Workspace:GetAttribute("Bal_S1_MonsterSpeed")
				local spdScale = math.clamp(
					(if typeof(pAttr) == "number" then pAttr else 1.0)
						* (if typeof(s1Attr) == "number" then s1Attr else 1.0),
					0.45,
					2.0
				)
				hum.WalkSpeed = GameConfig.MONSTER_CHASE_SPEED * spdScale
				setLocomotionTrack("Run", 1.1)

				local target = _chaseTarget
				local char = if target ~= nil then target.Character else nil
				local tRoot = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
				if tRoot ~= nil and tRoot:IsA("BasePart") and char ~= nil then
					local stuck = false
					if (mRoot.Position - lastChasePos).Magnitude > 0.85 then
						lastChasePos = mRoot.Position
						chaseStuckSince = RoundClock.Now()
					elseif RoundClock.Now() - chaseStuckSince > 0.75 then
						stuck = true
						chaseStuckSince = RoundClock.Now()
					end

					if stuck then
						recoverFromStuck(hum, mRoot, tRoot.Position)
					end

					if canSeeTarget(mRoot.Position, char, tRoot.Position) then
						_lastKnownTargetPos = tRoot.Position
					end

					local canDirectWalk = not stuck
						and RoundClock.Now() >= _directMoveBlockedUntil
						and hasClearWalkCorridor(mRoot.Position, char, tRoot.Position)

					if canDirectWalk then
						hum:MoveTo(tRoot.Position)
						RoundClock.Wait(0.2)
					else
						local goal = _lastKnownTargetPos or tRoot.Position
						moveAlongPath(goal, 2.2, true, "Chase")
					end
				else
					RoundClock.Wait(0.2)
				end
			elseif _state == "Investigate" and _investigateTarget ~= nil then
				tryBreachClosedWarehouseGate()
				local pAttr = Workspace:GetAttribute("Bal_Pressure")
				local s1Attr = Workspace:GetAttribute("Bal_S1_MonsterSpeed")
				local spdScale = math.clamp(
					(if typeof(pAttr) == "number" then pAttr else 1.0)
						* (if typeof(s1Attr) == "number" then s1Attr else 1.0),
					0.45,
					2.0
				)
				hum.WalkSpeed = GameConfig.MONSTER_INVESTIGATE_SPEED * spdScale
				setLocomotionTrack("Walk", 1.25)
				local targetPos = _investigateTarget
				_investigateTarget = nil
				local investigateMaxSeconds = if _warehouseMode then 18 else 8
				moveAlongPath(targetPos, investigateMaxSeconds, true, "Investigate")
				if _state == "Investigate" then
					setState("Patrol")
				end
			else
				tryBreachClosedWarehouseGate()
				local pAttr = Workspace:GetAttribute("Bal_Pressure")
				local s1Attr = Workspace:GetAttribute("Bal_S1_MonsterSpeed")
				local spdScale = math.clamp(
					(if typeof(pAttr) == "number" then pAttr else 1.0)
						* (if typeof(s1Attr) == "number" then s1Attr else 1.0),
					0.45,
					2.0
				)
				hum.WalkSpeed = GameConfig.MONSTER_PATROL_SPEED * spdScale
				setLocomotionTrack("Walk", 1.0)
				local targetWp = pickSmartPatrolWaypoint(mRoot.Position, lastVisitedWp)
				if targetWp ~= nil then
					lastVisitedWp = targetWp
					local patrolMaxSeconds = if _warehouseMode then 24 else 9
					moveAlongPath(targetWp.Position, patrolMaxSeconds, true, "Patrol")
				else
					setLocomotionTrack(nil)
					RoundClock.Wait(1)
				end
			end
		end
	end))
end

function MonsterService.SetWarehouseMode(enabled: boolean)
	if _warehouseMode == enabled then
		return
	end
	_warehouseMode = enabled
	_waypoints = collectWaypoints()
	MonsterService.ResetToFarWaypoint()
end

function MonsterService.Destroy()
	table.clear(_preRagdollWalkSpeed)
	_action = nil
	_trove:Clean()
end

function MonsterService.DriveStatus(): (string, number)
	local now = RoundClock.Now()
	if _state == "Stunned" then
		return "Stun", math.max(0, _stunUntil - now)
	end
	return if _combatLock then "Busy" else "Move",
		math.max(0, _lastAttackTime + GameConfig.MONSTER_ATTACK_COOLDOWN - now)
end

function MonsterService.DriveRoot(): BasePart?
	return if isOnDuty() and not isWarehouseBreachActive() then _monsterRoot else nil
end

return MonsterService
