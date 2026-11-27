--!strict

local KeyframeSequenceProvider = game:GetService("KeyframeSequenceProvider")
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
local NoiseService = require(script.Parent.NoiseService)
local RagdollService = require(script.Parent.RagdollService)
local ReviveService = require(script.Parent.ReviveService)
local ZoneService = require(script.Parent.ZoneService)

export type MonsterState = "Patrol" | "Investigate" | "Chase" | "Attacking" | "Finisher" | "Stunned"

local MonsterService = {}
MonsterService.Stunned = Signal.new()

local STUCK_TIME_LIMIT = 1.25
local DIRECT_CHASE_MAX_DIST = 26
local DIRECT_BLOCK_AFTER_STUCK = 2.4
local GATE_BREACH_RANGE = 15
local GATE_BREACH_SECONDS = 2.0
local HEARING_RANGE = 34
local HEARING_MIN_SPEED = 10.5

local _trove = Trove.new()
local _initialized = false
local _state: MonsterState = "Patrol"
local _warehouseMode = true
local _breachingGate = false
local _combatLock = false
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
local _tracks: { [string]: AnimationTrack } = {}
local _activeLocomotion: string? = nil

local function broadcastCombat(payload: { [string]: any })
	local evt = RemoteNames.GetEvent(RemoteNames.Events.MonsterCombatEvent)
	if evt ~= nil then
		evt:FireAllClients(payload)
	end
end

local function setState(nextState: MonsterState)
	if _state == nextState then
		return
	end
	_state = nextState
	if _monsterModel ~= nil then
		_monsterModel:SetAttribute("State", nextState)
	end
end

local function loadMonsterAnimations(hum: Humanoid)
	table.clear(_tracks)
	_activeLocomotion = nil

	local animator = hum:FindFirstChildOfClass("Animator")
	if animator == nil then
		animator = Instance.new("Animator")
		animator.Parent = hum
	end

	local animFolder = ReplicatedStorage:FindFirstChild("MonsterAnimations")
	local fallbackSaves = ServerStorage:FindFirstChild("RBX_ANIMSAVES")
	local scarySaves = if fallbackSaves ~= nil
		then fallbackSaves:FindFirstChild("Scary guy 2")
		else nil

	local fallbackNames: { [string]: string } = {
		Walk = "Scene_Walk Large",
		Run = "Scene_Run Anime",
		Attack = "Scene_Melee Hook",
		Recover = "Scene_Melee Hook Recover",
		Finisher = "Scene_Finisher",
	}

	local specs = {
		{ Name = "Walk", Loop = true, Priority = Enum.AnimationPriority.Movement },
		{ Name = "Run", Loop = true, Priority = Enum.AnimationPriority.Movement },
		{ Name = "Attack", Loop = false, Priority = Enum.AnimationPriority.Action2 },
		{ Name = "Recover", Loop = false, Priority = Enum.AnimationPriority.Action2 },
		{ Name = "Finisher", Loop = false, Priority = Enum.AnimationPriority.Action4 },
	}

	for _, spec in ipairs(specs) do
		local animId = (GameConfig.MONSTER_ANIMATION_IDS :: { [string]: string })[spec.Name] or ""
		if animId == "" then
			local kfs: Instance? = if animFolder ~= nil
				then animFolder:FindFirstChild(spec.Name)
				else nil
			if kfs == nil and scarySaves ~= nil then
				kfs = scarySaves:FindFirstChild(fallbackNames[spec.Name])
			end
			if kfs ~= nil and kfs:IsA("KeyframeSequence") then
				local ok, hashId = pcall(function()
					return KeyframeSequenceProvider:RegisterKeyframeSequence(
						kfs :: KeyframeSequence
					)
				end)
				if ok and type(hashId) == "string" and hashId ~= "" then
					animId = hashId
				end
			end
		end

		if animId ~= "" then
			local anim = Instance.new("Animation")
			anim.Name = "MonsterAnim_" .. spec.Name
			anim.AnimationId = animId
			local ok, track = pcall(function()
				return (animator :: Animator):LoadAnimation(anim)
			end)
			if ok and track ~= nil then
				track.Looped = spec.Loop
				track.Priority = spec.Priority
				_tracks[spec.Name] = track
			end
			anim:Destroy()
		end
	end
end

local function setLocomotionTrack(trackName: string?, speed: number?)
	if _activeLocomotion == trackName then
		if trackName ~= nil and speed ~= nil and _tracks[trackName] ~= nil then
			_tracks[trackName]:AdjustSpeed(speed)
		end
		return
	end

	if _activeLocomotion ~= nil and _tracks[_activeLocomotion] ~= nil then
		_tracks[_activeLocomotion]:Stop(0.2)
	end
	_activeLocomotion = trackName

	if trackName ~= nil and _tracks[trackName] ~= nil then
		local track = _tracks[trackName]
		track:Play(0.2)
		if speed ~= nil then
			track:AdjustSpeed(speed)
		end
	end
end

local function playActionTrack(trackName: string, speed: number?): AnimationTrack?
	local track = _tracks[trackName]
	if track == nil then
		return nil
	end
	track:Play(0.1)
	if speed ~= nil then
		track:AdjustSpeed(speed)
	end
	return track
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
	if char == nil then
		return false
	end
	local root = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	if root == nil or not root:IsA("BasePart") or hum == nil or hum.Health <= 0 then
		return false
	end
	if _warehouseMode and root.Position.Z > -280 then
		return false
	end
	return true
end

local function tryBreachClosedWarehouseGate()
	if not _warehouseMode or _breachingGate or _state == "Stunned" or _combatLock then
		return
	end
	local mRoot = _monsterRoot
	local hum = _monsterHumanoid
	if mRoot == nil or hum == nil then
		return
	end
	local map = Workspace:FindFirstChild("Map")
	local wh = if map ~= nil then map:FindFirstChild("Warehouse") else nil
	local gates = if wh ~= nil then wh:FindFirstChild("Gates") else nil
	if gates == nil then
		return
	end

	for _, gate in ipairs(gates:GetChildren()) do
		if gate:IsA("BasePart") and gate:GetAttribute("IsOpen") == false then
			if distXZ(gate.Position, mRoot.Position) <= GATE_BREACH_RANGE then
				_breachingGate = true
				local prevSpeed = hum.WalkSpeed
				local prevTrack = _activeLocomotion
				local origColor = gate.Color
				hum.WalkSpeed = 0
				hum:MoveTo(mRoot.Position)
				setLocomotionTrack(nil)
				playActionTrack("Attack", 0.85)
				gate.Color = Color3.fromRGB(220, 45, 45)
				task.wait(GATE_BREACH_SECONDS)
				if _state ~= "Stunned" then
					gate:SetAttribute("IsOpen", true)
					gate.CanCollide = false
					gate.Transparency = 0.78
				end
				gate.Color = origColor
				_breachingGate = false
				if _state ~= "Stunned" and not _combatLock then
					hum.WalkSpeed = prevSpeed
					if prevTrack ~= nil then
						setLocomotionTrack(prevTrack)
					end
				end
				return
			end
		end
	end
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

local function pickSmartPatrolWaypoint(fromPos: Vector3, lastVisited: BasePart?): BasePart?
	local wps = collectWaypoints()
	if #wps == 0 then
		return nil
	end
	if #wps == 1 then
		return wps[1]
	end

	-- Иногда смещаем патруль ближе к сектору активного игрока, чтобы на большом складе было напряжение
	local targetPlayerPos: Vector3? = nil
	local huntBias = if _warehouseMode then 0.60 else 0.42
	if math.random() < huntBias then
		for _, player in ipairs(Players:GetPlayers()) do
			if isPlayerTargetable(player) and player.Character ~= nil then
				local pRoot = player.Character:FindFirstChild("HumanoidRootPart")
				if pRoot ~= nil and pRoot:IsA("BasePart") then
					targetPlayerPos = pRoot.Position
					break
				end
			end
		end
	end

	local candidates: { BasePart } = {}
	for _, wp in ipairs(wps) do
		local d = distXZ(wp.Position, fromPos)
		local dy = math.abs(wp.Position.Y - fromPos.Y)
		if wp ~= lastVisited and (d > 14 or dy > 6) then
			table.insert(candidates, wp)
		end
	end
	if #candidates == 0 then
		return wps[math.random(1, #wps)]
	end

	if targetPlayerPos ~= nil then
		table.sort(candidates, function(a: BasePart, b: BasePart): boolean
			return distXZ(a.Position, targetPlayerPos :: Vector3)
				< distXZ(b.Position, targetPlayerPos :: Vector3)
		end)
		local topCount = math.min(3, #candidates)
		return candidates[math.random(1, topCount)]
	end

	-- Предпочитаем соседние/средние точки (60..280 стадов), чтобы патруль шёл связно между секторами
	local nearby: { BasePart } = {}
	for _, wp in ipairs(candidates) do
		local d = distXZ(wp.Position, fromPos)
		if d <= 280 then
			table.insert(nearby, wp)
		end
	end
	local pool = if #nearby > 0 then nearby else candidates
	return pool[math.random(1, #pool)]
end

local function getFarthestWaypointPos(fromPos: Vector3): Vector3?
	local wps = collectWaypoints()
	if #wps == 0 then
		return nil
	end
	local best: BasePart = wps[1]
	local bestDist = 0
	for _, wp in ipairs(wps) do
		local d = (wp.Position - fromPos).Magnitude
		if d > bestDist then
			bestDist = d
			best = wp
		end
	end
	return best.Position
end

local function facePositionXZ(mRoot: BasePart, targetPos: Vector3)
	local flatTarget = Vector3.new(targetPos.X, mRoot.Position.Y, targetPos.Z)
	if (flatTarget - mRoot.Position).Magnitude > 0.1 and _monsterModel ~= nil then
		_monsterModel:PivotTo(CFrame.lookAt(mRoot.Position, flatTarget))
	end
end

local function computeHorizontalDir(fromPos: Vector3, toPos: Vector3): Vector3
	local flat = Vector3.new(toPos.X - fromPos.X, 0, toPos.Z - fromPos.Z)
	if flat.Magnitude < 0.05 then
		return Vector3.new(0, 0, -1)
	end
	return flat.Unit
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
	_lastAttackTime = os.clock()
	setState("Attacking")
	hum.WalkSpeed = 0
	hum:MoveTo(mRoot.Position)
	setLocomotionTrack(nil)
	facePositionXZ(mRoot, tRoot.Position)

	playActionTrack("Attack", 1.0)
	task.wait(0.20)

	if _state == "Attacking" and isPlayerTargetable(target) then
		local curChar = target.Character
		local curRoot = if curChar ~= nil then curChar:FindFirstChild("HumanoidRootPart") else nil
		local curHum = if curChar ~= nil then curChar:FindFirstChildOfClass("Humanoid") else nil
		if curRoot ~= nil and curRoot:IsA("BasePart") and curHum ~= nil then
			local dist = (curRoot.Position - mRoot.Position).Magnitude
			if dist <= GameConfig.MONSTER_ATTACK_RANGE + 3.2 then
				local newHealth = math.max(1, curHum.Health - GameConfig.MONSTER_ATTACK_DAMAGE)
				curHum.Health = newHealth

				local dir = computeHorizontalDir(mRoot.Position, curRoot.Position)
				local knockbackVel = dir * GameConfig.MONSTER_KNOCKBACK_SPEED
					+ Vector3.new(0, GameConfig.MONSTER_KNOCKBACK_UP, 0)

				RagdollService.ApplyKnockbackRagdoll(
					target,
					knockbackVel,
					GameConfig.MONSTER_RAGDOLL_DURATION,
					false
				)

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

	task.wait(0.26)
	if _state == "Attacking" then
		playActionTrack("Recover", 1.0)
		task.wait(0.57)
	end

	_combatLock = false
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
	_lastAttackTime = os.clock()
	setState("Finisher")
	hum.WalkSpeed = 0
	hum:MoveTo(mRoot.Position)
	setLocomotionTrack(nil)

	-- Выстраиваем монстра и жертву лицом друг к другу для сцены добивания
	local dirToVictim = computeHorizontalDir(mRoot.Position, tRoot.Position)
	local monsterPos = mRoot.Position
	local victimPos = Vector3.new(
		monsterPos.X + dirToVictim.X * 4.8,
		tRoot.Position.Y,
		monsterPos.Z + dirToVictim.Z * 4.8
	)
	mModel:PivotTo(CFrame.lookAt(monsterPos, Vector3.new(victimPos.X, monsterPos.Y, victimPos.Z)))

	RagdollService.Unragdoll(target)
	tHum.WalkSpeed = 0
	tHum.JumpPower = 0
	tRoot.Anchored = true
	char:PivotTo(CFrame.lookAt(victimPos, Vector3.new(monsterPos.X, victimPos.Y, monsterPos.Z)))

	broadcastCombat({
		Kind = "FinisherStart",
		TargetUserId = target.UserId,
		MonsterRoot = mRoot,
		Duration = GameConfig.MONSTER_FINISHER_DURATION,
		ImpactDelay = GameConfig.MONSTER_FINISHER_IMPACT_DELAY,
	})

	playActionTrack("Finisher", 1.0)

	local impactAt = os.clock() + GameConfig.MONSTER_FINISHER_IMPACT_DELAY
	while os.clock() < impactAt do
		if _state == "Stunned" or target.Parent == nil or target.Character ~= char then
			break
		end
		task.wait(0.05)
	end

	-- Отпускаем якорь жертвы
	if tRoot.Parent ~= nil then
		tRoot.Anchored = false
	end

	if _state == "Finisher" and target.Parent ~= nil and target.Character == char then
		tHum.Health = 1
		local finisherKnockback = dirToVictim * (GameConfig.MONSTER_KNOCKBACK_SPEED * 1.45)
			+ Vector3.new(0, GameConfig.MONSTER_KNOCKBACK_UP * 1.25, 0)

		RagdollService.ApplyKnockbackRagdoll(target, finisherKnockback, nil, true)
		ReviveService.DownPlayer(target)

		broadcastCombat({
			Kind = "FinisherImpact",
			TargetUserId = target.UserId,
			AttackerPos = mRoot.Position,
			KnockbackVelocity = finisherKnockback,
		})

		local remainingAnim = math.max(
			0.1,
			GameConfig.MONSTER_FINISHER_DURATION - GameConfig.MONSTER_FINISHER_IMPACT_DELAY
		)
		task.wait(remainingAnim)
	else
		-- Прервано петардой: жертва спасена из захвата
		if tHum.Parent ~= nil and not ReviveService.IsDowned(target) then
			local speedMult = target:GetAttribute("SpeedMultiplier")
			local mult = if typeof(speedMult) == "number" then speedMult else 1
			tHum.WalkSpeed = 16 * mult
			tHum.JumpPower = 50
		end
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
	_directMoveBlockedUntil = os.clock() + DIRECT_BLOCK_AFTER_STUCK
	local startPos = mRoot.Position
	local prefFloorY = if avoidGoalPos ~= nil then avoidGoalPos.Y - 3.0 else nil
	local escapePos = findFreeNearbyFloorPos(startPos, 5.0, 10.5, prefFloorY)
	if escapePos == nil then
		return
	end

	hum:MoveTo(escapePos)
	task.wait(0.22)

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
	if points == nil then
		recoverFromStuck(hum, mRoot, destination)
		return false
	end

	local startTime = os.clock()
	local totalPoints = #points
	for wpIdx, pt in ipairs(points) do
		if
			_state == "Stunned"
			or _combatLock
			or os.clock() - startTime > maxStepSeconds
			or (expectedState ~= nil and _state ~= expectedState)
		then
			return false
		end
		tryBreachClosedWarehouseGate()
		hum:MoveTo(pt)
		local lastMoveToAt = os.clock()
		local lastPos = mRoot.Position
		local lastMoveTime = os.clock()
		local reachRadius = if wpIdx < totalPoints then 3.2 else 2.6

		-- ВАЖНО: проверяем плоскую XZ-дистанцию и порог по Y для многоэтажных лестниц
		while distXZ(mRoot.Position, pt) > reachRadius or math.abs(mRoot.Position.Y - pt.Y) > 7.5 do
			if
				_state == "Stunned"
				or _combatLock
				or os.clock() - startTime > maxStepSeconds
				or (expectedState ~= nil and _state ~= expectedState)
			then
				return false
			end
			tryBreachClosedWarehouseGate()
			if os.clock() - lastMoveToAt >= 1.0 then
				hum:MoveTo(pt)
				lastMoveToAt = os.clock()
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
								os.clock() >= _directMoveBlockedUntil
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
			task.wait(0.16)
			if distXZ(mRoot.Position, lastPos) > 0.75 then
				lastPos = mRoot.Position
				lastMoveTime = os.clock()
			elseif os.clock() - lastMoveTime > STUCK_TIME_LIMIT then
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
	local dur = durationSeconds or GameConfig.PETARD_STUN_DURATION
	setState("Stunned")
	_stunUntil = os.clock() + dur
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
	_combatLock = false
	_directMoveBlockedUntil = 0
	setState("Patrol")
	_chaseTarget = nil
	_investigateTarget = nil
	_lastKnownTargetPos = nil
	mRoot.AssemblyLinearVelocity = Vector3.zero
	local farPos = getFarthestWaypointPos(Vector3.zero)
	if farPos ~= nil then
		mModel:PivotTo(CFrame.new(farPos + Vector3.new(0, 3.5, 0)))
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

	_monsterModel = clone
	_monsterHumanoid = clone:FindFirstChildOfClass("Humanoid")
	_monsterRoot = clone.PrimaryPart
	clone:SetAttribute("State", _state)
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
		loadMonsterAnimations(_monsterHumanoid)
	end

	_waypoints = collectWaypoints()
	MonsterService.ResetToFarWaypoint()

	_trove:Connect(NoiseService.AlertTriggered, function(originPos: Vector3)
		MonsterService.Investigate(originPos)
	end)

	_trove:Connect(ReviveService.AllPlayersDowned, function()
		NoiseService.Reset()
		MonsterService.ResetToFarWaypoint()
	end)

	-- Perception & Combat loop
	_trove:Add(task.spawn(function()
		while true do
			task.wait(0.18)
			local mRoot = _monsterRoot
			local hum = _monsterHumanoid
			if mRoot == nil or hum == nil then
				continue
			end

			if _state == "Stunned" then
				if os.clock() >= _stunUntil then
					local farPos = getFarthestWaypointPos(mRoot.Position)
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
				_lastSeenTime = os.clock()
				setState("Chase")
			elseif _state == "Chase" then
				local target = _chaseTarget
				if
					target == nil
					or not isPlayerTargetable(target)
					or os.clock() - _lastSeenTime > GameConfig.MONSTER_MEMORY_SECONDS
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
						and os.clock() - _lastAttackTime >= GameConfig.MONSTER_ATTACK_COOLDOWN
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
		local chaseStuckSince = os.clock()

		while true do
			local hum = _monsterHumanoid
			local mRoot = _monsterRoot
			if hum == nil or mRoot == nil then
				task.wait(0.4)
				continue
			end

			if _state == "Stunned" or _combatLock then
				hum.WalkSpeed = 0
				setLocomotionTrack(nil)
				task.wait(0.15)
			elseif _state == "Chase" and _chaseTarget ~= nil then
				tryBreachClosedWarehouseGate()
				hum.WalkSpeed = GameConfig.MONSTER_CHASE_SPEED
				setLocomotionTrack("Run", 1.1)

				local target = _chaseTarget
				local char = if target ~= nil then target.Character else nil
				local tRoot = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
				if tRoot ~= nil and tRoot:IsA("BasePart") and char ~= nil then
					local stuck = false
					if (mRoot.Position - lastChasePos).Magnitude > 0.85 then
						lastChasePos = mRoot.Position
						chaseStuckSince = os.clock()
					elseif os.clock() - chaseStuckSince > 0.75 then
						stuck = true
						chaseStuckSince = os.clock()
					end

					if stuck then
						recoverFromStuck(hum, mRoot, tRoot.Position)
					end

					if canSeeTarget(mRoot.Position, char, tRoot.Position) then
						_lastKnownTargetPos = tRoot.Position
					end

					local canDirectWalk = not stuck
						and os.clock() >= _directMoveBlockedUntil
						and hasClearWalkCorridor(mRoot.Position, char, tRoot.Position)

					if canDirectWalk then
						hum:MoveTo(tRoot.Position)
						task.wait(0.2)
					else
						local goal = _lastKnownTargetPos or tRoot.Position
						moveAlongPath(goal, 2.2, true, "Chase")
					end
				else
					task.wait(0.2)
				end
			elseif _state == "Investigate" and _investigateTarget ~= nil then
				tryBreachClosedWarehouseGate()
				hum.WalkSpeed = GameConfig.MONSTER_INVESTIGATE_SPEED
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
				hum.WalkSpeed = GameConfig.MONSTER_PATROL_SPEED
				setLocomotionTrack("Walk", 1.0)
				local targetWp = pickSmartPatrolWaypoint(mRoot.Position, lastVisitedWp)
				if targetWp ~= nil then
					lastVisitedWp = targetWp
					local patrolMaxSeconds = if _warehouseMode then 24 else 9
					moveAlongPath(targetWp.Position, patrolMaxSeconds, true, "Patrol")
				else
					setLocomotionTrack(nil)
					task.wait(1)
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
	_trove:Clean()
end

return MonsterService
