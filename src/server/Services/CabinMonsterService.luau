--!strict

local Drive = require(script.Parent.Parent.Util.MonsterDrive)
local RoundClock = require(script.Parent.Parent.Util.RoundClock)
local CombatGeometry = require(script.Parent.Parent.Util.CombatGeometry)
local CabinArchiveGrab = require(script.Parent.Parent.Util.CabinArchiveGrab)

local PathfindingService = game:GetService("PathfindingService")
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local AudioConfig = require(ReplicatedStorage.Shared.Config.AudioConfig)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local SafeWait = require(ReplicatedStorage.Shared.Util.SafeWait)
local Signal = require(ReplicatedStorage.Packages.Signal)
local Trove = require(ReplicatedStorage.Packages.Trove)

local MonsterAnimHelper = require(script.Parent.Parent.Util.MonsterAnimHelper)
local RagdollService = require(script.Parent.RagdollService)
local ReviveService = require(script.Parent.ReviveService)

export type CabinMonsterState = "Patrol" | "Chase" | "Attacking" | "Finisher" | "Stunned"

local CabinMonsterService = {}
CabinMonsterService.Stunned = Signal.new()

local STUCK_TIME_LIMIT = 1.4
local DIRECT_BLOCK_AFTER_STUCK = 1.8
local HEARING_RANGE = 22
local HEARING_MIN_SPEED = 11.5
local RIG_CANDIDATES = { "Linekeeper66", "CabinMonster", "FrostStalker", "StationWatcher" }
local CG_MONSTER = "CabinMonster"
local CG_DOOR_BLOCK = "CabinDoorBlock"
local CABIN_CENTER = Vector3.new(40, 6.5, 920)

-- Локальные скорости CabinMonster (не затрагивают StationWatcher из MonsterService)
local ROOT_CLEARANCE = 4.9
local YARD_OFFSET = ROOT_CLEARANCE - 0.5
local CABIN_PATROL_SPEED = 9.5
local CABIN_APPROACH_SPEED = 11.8
local CABIN_CHASE_SPEED = 13.5
local CABIN_ATTACK_COOLDOWN = 2.8
local CHASE_BLOCKED_TIMEOUT = 0.8

local _serviceTrove = Trove.new()
local _activeTrove: any = nil
local _initialized = false
local _active = false

local _state: CabinMonsterState = "Patrol"
local _combatLock = false
local _monsterModel: Model? = nil
local _monsterHumanoid: Humanoid? = nil
local _monsterRoot: BasePart? = nil
local _waypoints: { BasePart } = {}
local _targetFilter: ((Player) -> boolean)? = nil
local _onPlayerKilled: ((Player) -> ())? = nil
local _moveGoal: Vector3? = nil
local _moveLookTarget: Vector3? = nil
local _allowDoors = false
local _teleportYardOnUnstun = false
local _chaseTarget: Player? = nil
local _lastKnownTargetPos: Vector3? = nil
local _lastSeenTime = 0
local _chaseBlockedSince = 0
local _stunUntil = 0
local _holdMoveUntil = 0
local _lastAttackTime = 0
local _directMoveBlockedUntil = 0
local _animHandle: MonsterAnimHelper.AnimHandle? = nil
local _isLinekeeper = false
local _crawlActive = false
local _crawlSeq = 0
local _crawlRoot: BasePart? = nil

local function ensureCollisionGroups()
	pcall(function()
		PhysicsService:RegisterCollisionGroup(CG_MONSTER)
	end)
	pcall(function()
		PhysicsService:RegisterCollisionGroup(CG_DOOR_BLOCK)
	end)
	pcall(function()
		PhysicsService:CollisionGroupSetCollidable("Default", CG_DOOR_BLOCK, false)
		PhysicsService:CollisionGroupSetCollidable(CG_MONSTER, CG_DOOR_BLOCK, true)
	end)
end

local function applyDoorCollisionState(allowDoors: boolean)
	pcall(function()
		PhysicsService:CollisionGroupSetCollidable(CG_MONSTER, CG_DOOR_BLOCK, not allowDoors)
	end)
end

local function syncDoorBlockerParts()
	local map = Workspace:FindFirstChild("Map")
	local arena = if map ~= nil then map:FindFirstChild("CabinArena") else nil
	local navFolder = if arena ~= nil then arena:FindFirstChild("NavModifiers") else nil
	if navFolder == nil then
		return
	end
	for _, child in ipairs(navFolder:GetChildren()) do
		if child:IsA("BasePart") and string.sub(child.Name, 1, 12) == "DoorNavBlock" then
			child.CollisionGroup = CG_DOOR_BLOCK
			child.CanCollide = true
			child.CanQuery = false
		end
	end
end

local function ensureLinekeeperAnimationsReplicated()
	if ReplicatedStorage:FindFirstChild("Linekeeper66Animations") ~= nil then
		return
	end
	local assets = ServerStorage:FindFirstChild("Assets")
	local src = if assets ~= nil then assets:FindFirstChild("Linekeeper66Animations") else nil
	if src ~= nil then
		local copy = src:Clone()
		copy:SetAttribute("ExpectedInstances", #copy:GetDescendants())
		copy.Parent = ReplicatedStorage
	end
end

local function loadCabinAnimations(model: Model, hum: Humanoid)
	if _isLinekeeper then
		ensureLinekeeperAnimationsReplicated()
		_animHandle = MonsterAnimHelper.Create(model, hum, "Linekeeper66Animations", {
			{ Name = "Walk", Loop = true, Priority = Enum.AnimationPriority.Movement },
			{ Name = "Run", Loop = true, Priority = Enum.AnimationPriority.Movement },
			{ Name = "Stunned", Loop = true, Priority = Enum.AnimationPriority.Action3 },
			{ Name = "BreakWindow", Loop = false, Priority = Enum.AnimationPriority.Action2 },
			{ Name = "CrawlWindow", Loop = false, Priority = Enum.AnimationPriority.Action3 },
			{ Name = "Kill", Loop = false, Priority = Enum.AnimationPriority.Action4 },
		})
	else
		_animHandle = MonsterAnimHelper.Create(model, hum, "CabinMonsterAnimations", {
			{ Name = "Idle", Loop = true, Priority = Enum.AnimationPriority.Idle },
			{ Name = "Walk", Loop = true, Priority = Enum.AnimationPriority.Movement },
			{ Name = "Run", Loop = true, Priority = Enum.AnimationPriority.Movement },
			{ Name = "Attack", Loop = false, Priority = Enum.AnimationPriority.Action2 },
			{ Name = "Stun", Loop = true, Priority = Enum.AnimationPriority.Action3 },
		})
	end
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
	local handle = _animHandle
	local played = handle:PlayAction(trackName, speed)
	-- Streamed-in clients must not replay completed one-shots.
	if played and _isLinekeeper and (trackName == "BreakWindow" or trackName == "Kill") then
		local model = _monsterModel
		local seq = if model then model:GetAttribute("KfsActionSeq") else nil
		RoundClock.Delay(if trackName == "Kill" then 1.8 else 0.8, function()
			if
				model
				and model == _monsterModel
				and handle == _animHandle
				and model:GetAttribute("KfsActionSeq") == seq
			then
				handle:StopAction(trackName)
			end
		end)
	end
	return played
end

local function stopActionTrack(trackName: string)
	if _animHandle ~= nil then
		_animHandle:StopAction(trackName)
	end
end

local function cancelCrawl()
	if not _crawlActive then
		return
	end
	_crawlActive = false
	_crawlSeq += 1
	local mRoot = _crawlRoot or _monsterRoot
	_crawlRoot = nil
	stopActionTrack("CrawlWindow")
	if mRoot ~= nil and mRoot.Parent ~= nil then
		mRoot.AssemblyLinearVelocity = Vector3.zero
		mRoot.AssemblyAngularVelocity = Vector3.zero
		mRoot.Anchored = false
		pcall(function()
			mRoot:SetNetworkOwner(nil)
		end)
	end
	_holdMoveUntil = 0
	_combatLock = false
end

local function broadcastCombat(payload: { [string]: any })
	local evt = RemoteNames.GetEvent(RemoteNames.Events.MonsterCombatEvent)
	if evt ~= nil then
		evt:FireAllClients(payload)
	end
end

local function setState(nextState: CabinMonsterState)
	if _state == nextState then
		return
	end
	_state = nextState
	if _monsterModel ~= nil then
		_monsterModel:SetAttribute("State", nextState)
	end
end

local function distXZ(a: Vector3, b: Vector3): number
	local dx = a.X - b.X
	local dz = a.Z - b.Z
	return math.sqrt(dx * dx + dz * dz)
end

local function getRigScale(): number
	local model = _monsterModel
	if model == nil then
		return 1
	end
	local ok, scale = pcall(function()
		return model:GetScale()
	end)
	if ok and typeof(scale) == "number" and scale > 0 then
		return scale
	end
	return 1
end

local function isPlayerTargetable(player: Player): boolean
	if
		player:GetAttribute("IsSpectatorHost") == true
		or player:GetAttribute("IsHiding") == true
		or player:GetAttribute("CabinDead") == true
		or ReviveService.IsDowned(player)
		or ReviveService.IsImmune(player)
	then
		return false
	end
	if _targetFilter ~= nil and not _targetFilter(player) then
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
	return true
end

local function isPointInStairwell(pos: Vector3): boolean
	return pos.X >= 92.5 and pos.X <= 107.0 and pos.Z >= 934.0 and pos.Z <= 971.0
end

local function isPointDeepInsideCabin(pos: Vector3): boolean
	return pos.X > -23.0 and pos.X < 103.0 and pos.Z > 862.0 and pos.Z < 978.0
end

local function segmentCrossesCabin(a: Vector3, b: Vector3): boolean
	if isPointDeepInsideCabin(b) then
		return true
	end
	for _, t in ipairs({ 0.2, 0.4, 0.6, 0.8 }) do
		if isPointDeepInsideCabin(a:Lerp(b, t)) then
			return true
		end
	end
	return false
end

local function buildObstacleRaycastParams(extraExclude: Instance?): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	local excludes: { Instance } = {}
	if _monsterModel ~= nil then
		table.insert(excludes, _monsterModel)
	end
	if extraExclude ~= nil then
		table.insert(excludes, extraExclude)
	end
	local zonesFolder = Workspace:FindFirstChild("Zones")
	if zonesFolder ~= nil then
		table.insert(excludes, zonesFolder)
	end
	local map = Workspace:FindFirstChild("Map")
	local arena = if map ~= nil then map:FindFirstChild("CabinArena") else nil
	if arena ~= nil then
		local navFolder = arena:FindFirstChild("NavModifiers")
		if navFolder ~= nil then
			table.insert(excludes, navFolder)
		end
		local indoorZone = arena:FindFirstChild("IndoorZone")
		if indoorZone ~= nil then
			table.insert(excludes, indoorZone)
		end
	end
	params.FilterDescendantsInstances = excludes
	return params
end

local function canSeeTarget(origin: Vector3, targetChar: Model, targetPos: Vector3): boolean
	local eye = origin + Vector3.new(0, 2.2, 0)
	local direction = targetPos + Vector3.new(0, 0.8, 0) - eye
	if direction.Magnitude > GameConfig.MONSTER_VISION_RANGE then
		return false
	end
	local params = buildObstacleRaycastParams(targetChar)
	local result = Workspace:Raycast(eye, direction, params)
	return result == nil
end

local function canWalkDirect(origin: Vector3, targetChar: Model, targetPos: Vector3): boolean
	if math.abs(targetPos.Y - origin.Y) > 4.5 then
		return false
	end
	if isPointInStairwell(origin) or isPointInStairwell(targetPos) then
		return false
	end
	if not _allowDoors and segmentCrossesCabin(origin, targetPos) then
		return false
	end
	local direction = targetPos - origin
	if direction.Magnitude > GameConfig.MONSTER_VISION_RANGE then
		return false
	end
	local params = buildObstacleRaycastParams(targetChar)

	local flat = Vector3.new(direction.X, 0, direction.Z)
	local right = if flat.Magnitude > 0.05
		then flat.Unit:Cross(Vector3.yAxis).Unit
		else Vector3.xAxis
	local sideOffset = 1.35

	local origins = {
		origin + Vector3.new(0, 2.0, 0),
		origin + Vector3.new(0, -1.8, 0),
		origin + right * sideOffset + Vector3.new(0, 0.4, 0),
		origin - right * sideOffset + Vector3.new(0, 0.4, 0),
		origin + right * sideOffset + Vector3.new(0, -1.6, 0),
		origin - right * sideOffset + Vector3.new(0, -1.6, 0),
	}
	for _, rayOrigin in ipairs(origins) do
		if Workspace:Raycast(rayOrigin, direction, params) ~= nil then
			return false
		end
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

local function findAudibleRunningTarget(): Player?
	local mRoot = _monsterRoot
	if mRoot == nil then
		return nil
	end
	local bestPlayer: Player? = nil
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
				bestPlayer = player
			end
		end
	end
	return bestPlayer
end

local function pickSmartPatrolWaypoint(fromPos: Vector3, lastVisited: BasePart?): BasePart?
	if #_waypoints == 0 then
		return nil
	end
	if #_waypoints == 1 then
		return _waypoints[1]
	end
	local candidates: { BasePart } = {}
	for _, wp in ipairs(_waypoints) do
		local d = distXZ(wp.Position, fromPos)
		local dy = math.abs(wp.Position.Y - fromPos.Y)
		if wp ~= lastVisited and (d > 14 or dy > 6) then
			table.insert(candidates, wp)
		end
	end
	if #candidates == 0 then
		return _waypoints[math.random(1, #_waypoints)]
	end
	return candidates[math.random(1, #candidates)]
end

local function getFarthestWaypointPos(fromPos: Vector3): Vector3?
	if #_waypoints == 0 then
		return nil
	end
	local best: BasePart = _waypoints[1]
	local bestDist = 0
	for _, wp in ipairs(_waypoints) do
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
	_lastAttackTime = RoundClock.Now()
	local attackTime = _lastAttackTime
	setState("Attacking")
	hum.WalkSpeed = 0
	hum:MoveTo(mRoot.Position)
	setLocomotionTrack("Idle", 1.0)
	facePositionXZ(mRoot, tRoot.Position)
	playActionTrack("Attack", 1.25)

	RoundClock.Wait(0.32)

	if mRoot ~= _monsterRoot or attackTime ~= _lastAttackTime then
		return
	end
	if
		_active
		and _state == "Attacking"
		and target.Character == char
		and isPlayerTargetable(target)
	then
		local curChar = target.Character
		local curRoot = if curChar ~= nil then curChar:FindFirstChild("HumanoidRootPart") else nil
		local curHum = if curChar ~= nil then curChar:FindFirstChildOfClass("Humanoid") else nil
		if curRoot ~= nil and curRoot:IsA("BasePart") and curHum ~= nil then
			local dist = (curRoot.Position - mRoot.Position).Magnitude
			if
				dist <= (GameConfig.MONSTER_ATTACK_RANGE + 3.2) * getRigScale()
				and CombatGeometry.Clear(mRoot.Position, curRoot.Position, mRoot.Parent, curChar)
			then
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

	RoundClock.Wait(0.75)

	if mRoot ~= _monsterRoot or attackTime ~= _lastAttackTime then
		return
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

local function performLinekeeperFinisher(target: Player)
	local mRoot = _monsterRoot
	local hum = _monsterHumanoid
	local mModel = _monsterModel
	if mRoot == nil or hum == nil or mModel == nil then
		return
	end
	if not isPlayerTargetable(target) then
		return
	end
	local char = target.Character
	if char == nil then
		return
	end
	local tRoot = char:FindFirstChild("HumanoidRootPart")
	local tHum = char:FindFirstChildOfClass("Humanoid")
	if tRoot == nil or not tRoot:IsA("BasePart") or tHum == nil then
		return
	end
	local timeline = CabinArchiveGrab.Linekeeper

	_combatLock = true
	_lastAttackTime = RoundClock.Now()
	local attackTime = _lastAttackTime
	setState("Finisher")
	hum.WalkSpeed = 0
	hum:MoveTo(mRoot.Position)
	setLocomotionTrack("Idle", 1.0)
	playActionTrack("Kill", 1.0)

	local dirToVictim = computeHorizontalDir(mRoot.Position, tRoot.Position)
	local monsterPos = mRoot.Position
	local victimPos =
		CombatGeometry.FinisherPosition(mRoot, tRoot, dirToVictim, timeline.StartSpacing)
	local startCf = CFrame.lookAt(victimPos, victimPos - dirToVictim)
	mModel:PivotTo(CFrame.lookAt(monsterPos, monsterPos + dirToVictim))

	RagdollService.Unragdoll(target)
	tHum.WalkSpeed = 0
	tHum.JumpPower = 0
	tRoot.Anchored = true
	char:PivotTo(startCf)
	startCf = tRoot.CFrame

	local startSim = RoundClock.Now()
	local impactAt = startSim + timeline.ImpactTime
	local releaseAt = startSim + timeline.ReleaseTime
	local endAt = startSim + timeline.Duration

	broadcastCombat(CabinArchiveGrab.BuildStartPayload(timeline, target, mRoot, mModel))

	local impactApplied = false
	local released = false
	local cancelled = false

	local function restoreWalkSpeed(): number
		local speedMult = target:GetAttribute("SpeedMultiplier")
		local mult = if typeof(speedMult) == "number" then speedMult else 1
		return 16 * mult
	end

	local function isActiveFinisher(): boolean
		return _active
			and _state == "Finisher"
			and mRoot == _monsterRoot
			and attackTime == _lastAttackTime
			and target.Parent ~= nil
			and target.Character == char
			and char.Parent ~= nil
			and tRoot.Parent == char
	end

	local function restoreVictim()
		if tRoot.Parent ~= char then
			return
		end
		if char.Parent ~= nil then
			char:PivotTo(startCf)
		end
		tRoot.Anchored = false
		if
			tHum.Parent ~= nil
			and not ReviveService.IsDowned(target)
			and target:GetAttribute("IsRagdolled") ~= true
		then
			tHum.WalkSpeed = restoreWalkSpeed()
			tHum.JumpPower = 50
		end
	end

	local function cancelFinisher()
		if cancelled then
			return
		end
		cancelled = true
		if not impactApplied then
			restoreVictim()
		elseif tRoot.Parent == char and tRoot.Anchored then
			tRoot.Anchored = false
			if ReviveService.IsDowned(target) and not RagdollService.IsRagdolled(target) then
				RagdollService.ApplyKnockbackRagdoll(target, Vector3.zero, nil, true)
			end
		end
		stopActionTrack("Kill")
		setLocomotionTrack("Idle", 1.0)
		broadcastCombat(CabinArchiveGrab.BuildCancelPayload(target))
	end

	while true do
		local now = RoundClock.Now()
		if not isActiveFinisher() then
			cancelFinisher()
			break
		end
		if now >= endAt then
			break
		end
		if not released then
			local elapsed = math.min(now - startSim, timeline.ReleaseTime)
			if elapsed > timeline.GrabTime then
				char:PivotTo(CabinArchiveGrab.ComputeVictimCF(timeline, mRoot, startCf, elapsed))
			end
		end
		if not impactApplied and now >= impactAt then
			char:PivotTo(
				CabinArchiveGrab.ComputeVictimCF(timeline, mRoot, startCf, timeline.ImpactTime)
			)
			if
				isPlayerTargetable(target)
				and CabinArchiveGrab.ContactClear(mModel, mRoot, char, tRoot)
			then
				impactApplied = true
				broadcastCombat({
					Kind = "FinisherImpact",
					TargetUserId = target.UserId,
					AttackerPos = mRoot.Position,
					KnockbackVelocity = Vector3.zero,
					Instakill = true,
					ShowDeathScreen = true,
				})
				if _onPlayerKilled ~= nil then
					_onPlayerKilled(target)
				end
			else
				cancelFinisher()
				break
			end
		end
		if impactApplied and not released and now >= releaseAt then
			char:PivotTo(
				CabinArchiveGrab.ComputeVictimCF(timeline, mRoot, startCf, timeline.ReleaseTime)
			)
			released = true
			if tRoot.Parent == char then
				tRoot.Anchored = false
				if target:GetAttribute("CabinDead") ~= true and tHum.Parent ~= nil then
					tHum.WalkSpeed = restoreWalkSpeed()
					tHum.JumpPower = 50
				end
			end
		end
		RoundClock.Wait(0.03)
	end

	if impactApplied and not released and not cancelled then
		released = true
		if tRoot.Parent == char then
			tRoot.Anchored = false
			if target:GetAttribute("CabinDead") ~= true and ReviveService.IsDowned(target) then
				RagdollService.ApplyKnockbackRagdoll(target, Vector3.zero, nil, true)
			end
		end
	end

	if mRoot ~= _monsterRoot or attackTime ~= _lastAttackTime then
		return
	end
	_combatLock = false
	if _state == "Finisher" then
		_chaseTarget = nil
		_lastKnownTargetPos = nil
		setLocomotionTrack("Idle", 1.0)
		setState("Patrol")
	end
end

local function performFinisher(target: Player)
	if _isLinekeeper then
		performLinekeeperFinisher(target)
		return
	end
	local mRoot = _monsterRoot
	local hum = _monsterHumanoid
	local mModel = _monsterModel
	if mRoot == nil or hum == nil or mModel == nil then
		return
	end
	if not isPlayerTargetable(target) then
		return
	end
	local char = target.Character
	if char == nil then
		return
	end
	local tRoot = char:FindFirstChild("HumanoidRootPart")
	local tHum = char:FindFirstChildOfClass("Humanoid")
	if tRoot == nil or not tRoot:IsA("BasePart") or tHum == nil then
		return
	end

	_combatLock = true
	_lastAttackTime = RoundClock.Now()
	local attackTime = _lastAttackTime
	setState("Finisher")
	hum.WalkSpeed = 0
	hum:MoveTo(mRoot.Position)
	setLocomotionTrack("Idle", 1.0)
	local finisherDur = GameConfig.MONSTER_FINISHER_DURATION
	local impactDelay = GameConfig.MONSTER_FINISHER_IMPACT_DELAY
	playActionTrack("Attack", 0.85)

	local dirToVictim = computeHorizontalDir(mRoot.Position, tRoot.Position)
	local monsterPos = mRoot.Position
	local victimPos = CombatGeometry.FinisherPosition(mRoot, tRoot, dirToVictim, 4.8)
	mModel:PivotTo(CFrame.lookAt(monsterPos, monsterPos + dirToVictim))

	RagdollService.Unragdoll(target)
	tHum.WalkSpeed = 0
	tHum.JumpPower = 0
	tRoot.Anchored = true
	char:PivotTo(CFrame.lookAt(victimPos, victimPos - dirToVictim))

	broadcastCombat({
		Kind = "FinisherStart",
		TargetUserId = target.UserId,
		MonsterRoot = mRoot,
		Duration = finisherDur,
		ImpactDelay = impactDelay,
	})

	local impactAt = RoundClock.Now() + impactDelay
	while RoundClock.Now() < impactAt do
		if
			not _active
			or _state ~= "Finisher"
			or mRoot ~= _monsterRoot
			or attackTime ~= _lastAttackTime
			or target.Parent == nil
			or target.Character ~= char
		then
			break
		end
		RoundClock.Wait(0.05)
	end

	if tRoot.Parent ~= nil then
		tRoot.Anchored = false
	end

	if
		_active
		and _state == "Finisher"
		and target.Parent ~= nil
		and target.Character == char
		and mRoot == _monsterRoot
		and attackTime == _lastAttackTime
		and isPlayerTargetable(target)
		and (mRoot.Position - tRoot.Position).Magnitude <= (GameConfig.MONSTER_ATTACK_RANGE + 3.2) * getRigScale()
		and CombatGeometry.Clear(mRoot.Position, tRoot.Position, mModel, char)
	then
		broadcastCombat({
			Kind = "FinisherImpact",
			TargetUserId = target.UserId,
			AttackerPos = mRoot.Position,
			KnockbackVelocity = Vector3.zero,
			Instakill = true,
			ShowDeathScreen = true,
		})
		if _onPlayerKilled ~= nil then
			_onPlayerKilled(target)
		end

		local remainingAnim = math.max(0.1, finisherDur - impactDelay)
		RoundClock.Wait(remainingAnim)
	else
		broadcastCombat(CabinArchiveGrab.BuildCancelPayload(target))
		if tHum.Parent ~= nil and not ReviveService.IsDowned(target) then
			local speedMult = target:GetAttribute("SpeedMultiplier")
			local mult = if typeof(speedMult) == "number" then speedMult else 1
			tHum.WalkSpeed = 16 * mult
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
		setLocomotionTrack("Idle", 1.0)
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
	local map = Workspace:FindFirstChild("Map")
	local arena = if map ~= nil then map:FindFirstChild("CabinArena") else nil
	if arena ~= nil then
		local navFolder = arena:FindFirstChild("NavModifiers")
		if navFolder ~= nil then
			table.insert(excludes, navFolder)
		end
	end
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Character ~= nil then
			table.insert(excludes, p.Character)
		end
	end
	ovParams.FilterDescendantsInstances = excludes

	local hits = Workspace:GetPartBoundsInBox(
		CFrame.new(pos.X, pos.Y + 0.3, pos.Z),
		Vector3.new(2.8, 4.4, 2.8),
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
				if floorY <= baseFloorY + 2.5 and floorY >= baseFloorY - 12.0 then
					local rootCand = Vector3.new(probe.X, floorY + 4.9, probe.Z)
					if
						(not _allowDoors and isPointDeepInsideCabin(rootCand))
						or not isSpaceClearAt(rootCand, floorHit.Instance)
					then
						continue
					end
					local hitSize = floorHit.Instance.Size
					local isWideFloor = hitSize.X >= 10 and hitSize.Z >= 10
					local heightCost = if preferredFloorY ~= nil
						then math.abs(floorY - preferredFloorY) * 2.0
						else math.abs(floorY - baseFloorY) * 2.0
					local score = heightCost + radius * 0.25 + (if isWideFloor then -30 else 0)
					if score < bestScore then
						bestScore = score
						bestCandidate = rootCand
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
	local escapePos = findFreeNearbyFloorPos(startPos, 4.5, 10.0, prefFloorY)
	if escapePos == nil then
		return
	end

	hum:MoveTo(escapePos)
	RoundClock.Wait(0.22)

	if not _active or _state == "Stunned" or _combatLock or mRoot.Parent == nil then
		return
	end

	local stuckOnProp = distXZ(mRoot.Position, startPos) < 0.75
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

local function isOutdoorPathValid(startPos: Vector3, points: { Vector3 }): boolean
	if _allowDoors then
		return true
	end
	local prev = startPos
	for _, pt in ipairs(points) do
		if segmentCrossesCabin(prev, pt) then
			return false
		end
		prev = pt
	end
	return true
end

local function tryComputePath(path: Path, startPos: Vector3, goalPos: Vector3): { Vector3 }?
	local ok = pcall(function()
		path:ComputeAsync(startPos, goalPos)
	end)
	if ok and path.Status == Enum.PathStatus.Success then
		local rawWps = path:GetWaypoints()
		local points: { Vector3 } = {}
		for idx = 2, #rawWps do
			table.insert(points, rawWps[idx].Position)
		end
		if #points > 0 and isOutdoorPathValid(startPos, points) then
			return points
		end
	end
	return nil
end

local function computeResilientWaypoints(startPos: Vector3, destination: Vector3): { Vector3 }
	local function makePath(radius: number): Path
		return PathfindingService:CreatePath({
			AgentRadius = radius,
			AgentHeight = 9.5,
			AgentCanJump = false,
			WaypointSpacing = 4,
			Costs = if _allowDoors then nil else { CabinDoor = math.huge },
		})
	end

	local path = makePath(2.2)

	local directPts = tryComputePath(path, startPos, destination)
	if directPts ~= nil then
		return directPts
	end

	-- Если снаружи прямой путь заблокирован дверью/домом, идём через ближайший уличный вейпоинт к цели или вокруг угла
	if not _allowDoors and #_waypoints > 0 then
		local candidates: { { wp: BasePart, score: number } } = {}
		for _, wp in ipairs(_waypoints) do
			local dStart = distXZ(startPos, wp.Position)
			local dDest = distXZ(wp.Position, destination)
			if dStart > 4.0 then
				table.insert(candidates, { wp = wp, score = dStart * 0.65 + dDest })
			end
		end
		table.sort(candidates, function(a, b)
			return a.score < b.score
		end)
		for i = 1, math.min(4, #candidates) do
			local pts = tryComputePath(path, startPos, candidates[i].wp.Position)
			if pts ~= nil then
				return pts
			end
		end
	end

	-- Игрок мог встать на стол/кровать/вплотную к стене: пробуем точки рядом на полу
	local floorDrop = Vector3.new(0, -3.0, 0)
	local offsets = {
		floorDrop,
		Vector3.new(5.5, -3.0, 0),
		Vector3.new(-5.5, -3.0, 0),
		Vector3.new(0, -3.0, 5.5),
		Vector3.new(0, -3.0, -5.5),
		Vector3.new(5.5, 0, 0),
		Vector3.new(-5.5, 0, 0),
		Vector3.new(0, 0, 5.5),
		Vector3.new(0, 0, -5.5),
	}
	for _, off in ipairs(offsets) do
		local pts = tryComputePath(path, startPos, destination + off)
		if pts ~= nil then
			return pts
		end
	end

	-- Попытка с чуть меньшим радиусом для узких проходов
	local narrowPath = makePath(1.9)
	local narrowPts = tryComputePath(narrowPath, startPos, destination)
	if narrowPts ~= nil then
		return narrowPts
	end

	-- Последний резерв: ближайший к цели доступный вейпоинт (проводит на 2-й этаж по лестнице)
	if #_waypoints > 0 then
		local sorted = table.clone(_waypoints)
		table.sort(sorted, function(a: BasePart, b: BasePart): boolean
			return (a.Position - destination).Magnitude < (b.Position - destination).Magnitude
		end)
		for i = 1, math.min(3, #sorted) do
			local pts = tryComputePath(narrowPath, startPos, sorted[i].Position)
			if pts ~= nil then
				return pts
			end
		end
	end

	if
		math.abs(destination.Y - startPos.Y) <= 4.5
		and distXZ(startPos, destination) > 3.5
		and (_allowDoors or not segmentCrossesCabin(startPos, destination))
	then
		return { destination }
	end
	return {}
end

local function moveAlongPath(
	destination: Vector3,
	maxStepSeconds: number,
	breakOnDirectSight: boolean,
	expectedGoal: Vector3?,
	expectedState: CabinMonsterState?
): boolean
	local mRoot = _monsterRoot
	local hum = _monsterHumanoid
	if mRoot == nil or hum == nil then
		return false
	end

	local goalBeforePath = _moveGoal
	local points = computeResilientWaypoints(mRoot.Position, destination)
	if Drive.matches(mRoot) then
		return false
	end
	if
		_combatLock
		or _monsterRoot ~= mRoot
		or goalBeforePath ~= _moveGoal
		or (expectedState and _state ~= expectedState)
	then
		return false
	end
	if #points == 0 then
		if
			distXZ(mRoot.Position, destination) <= 3.5
			and math.abs(mRoot.Position.Y - destination.Y) <= 4.5
		then
			return true
		end
		recoverFromStuck(hum, mRoot, destination)
		RoundClock.Wait(0.2)
		return false
	end

	local startTime = RoundClock.Now()
	local totalPoints = #points
	for wpIdx, pt in ipairs(points) do
		if
			not _active
			or _state == "Stunned"
			or _combatLock
			or Drive.matches(mRoot)
			or RoundClock.Now() - startTime > maxStepSeconds
			or (expectedGoal ~= nil and _moveGoal ~= expectedGoal)
			or _moveGoal ~= goalBeforePath
			or RoundClock.Now() < _holdMoveUntil
			or (expectedState ~= nil and _state ~= expectedState)
		then
			return false
		end
		hum:MoveTo(pt)
		local lastMoveToAt = RoundClock.Now()
		local lastPos = mRoot.Position
		local lastMoveTime = RoundClock.Now()
		local reachRadius = if wpIdx < totalPoints then 3.2 else 2.6
		while distXZ(mRoot.Position, pt) > reachRadius or math.abs(mRoot.Position.Y - pt.Y) > 7.5 do
			if
				not _active
				or _state == "Stunned"
				or _combatLock
				or Drive.matches(mRoot)
				or RoundClock.Now() - startTime > maxStepSeconds
				or (expectedGoal ~= nil and _moveGoal ~= expectedGoal)
				or _moveGoal ~= goalBeforePath
				or RoundClock.Now() < _holdMoveUntil
				or (expectedState ~= nil and _state ~= expectedState)
			then
				return false
			end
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
						local rigScale = getRigScale()
						if
							(
								distXZ(tRoot.Position, mRoot.Position)
									<= GameConfig.MONSTER_ATTACK_RANGE * rigScale
								and dy <= 7.0 * rigScale
							)
							or (
								RoundClock.Now() >= _directMoveBlockedUntil
								and canWalkDirect(mRoot.Position, char :: Model, tRoot.Position)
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

-- Позволяет загрузить как готовый R6-риг, так и сырую Tripo AI модель (оборачивает в HumanoidRootPart + Humanoid)
local function prepareRigFromTemplate(template: Model): (Model, Humanoid, BasePart)
	local clone = template:Clone()
	local hum = clone:FindFirstChildOfClass("Humanoid")
	local hrp = clone:FindFirstChild("HumanoidRootPart")
	if hrp ~= nil and hrp:IsA("BasePart") and hum ~= nil then
		clone.PrimaryPart = hrp
		return clone, hum, hrp
	end

	local _, bboxSize = clone:GetBoundingBox()
	-- The imported pivot is between the hooves. Capture it before replacing PrimaryPart.
	local feet = clone:GetPivot()
	local clearance = ROOT_CLEARANCE
	local rootPart = Instance.new("Part")
	rootPart.Name = "HumanoidRootPart"
	rootPart.Size = Vector3.new(2.4, 5.6, 2.4)
	rootPart.Transparency = 1
	rootPart.CanCollide = true
	rootPart.Anchored = false
	rootPart.Parent = clone
	clone.PrimaryPart = rootPart

	local centerCf = if _isLinekeeper then feet + Vector3.yAxis * clearance else clone:GetPivot()
	rootPart.CFrame = centerCf

	for _, desc in ipairs(clone:GetDescendants()) do
		if desc:IsA("BasePart") and desc ~= rootPart then
			desc.Anchored = false
			desc.CanCollide = false
			desc.Massless = true
			local wc = Instance.new("WeldConstraint")
			wc.Part0 = rootPart
			wc.Part1 = desc
			wc.Parent = desc
		end
	end

	local newHum = hum or Instance.new("Humanoid")
	newHum.RigType = Enum.HumanoidRigType.R6
	newHum.HipHeight = math.max(1.5, bboxSize.Y * 0.25)
	if _isLinekeeper then
		clone.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
		newHum.RequiresNeck = false
		newHum.RigType = Enum.HumanoidRigType.R15
		newHum.HipHeight = clearance - rootPart.Size.Y / 2
	end
	newHum.MaxHealth = 1000
	newHum.Health = 1000
	newHum.Parent = clone

	return clone, newHum, rootPart
end

function CabinMonsterService.IsActive(): boolean
	return _active
end

function CabinMonsterService.GetState(): CabinMonsterState
	return _state
end

function CabinMonsterService.GetPosition(): Vector3?
	if _active and _monsterRoot ~= nil then
		return _monsterRoot.Position
	end
	return nil
end

function CabinMonsterService.SetWaypoints(waypoints: { BasePart })
	_waypoints = waypoints
end

function CabinMonsterService.SetAllowDoors(allow: boolean)
	_allowDoors = allow
	applyDoorCollisionState(allow)
end

function CabinMonsterService.SetTeleportYardOnUnstun(enabled: boolean)
	_teleportYardOnUnstun = enabled
end

function CabinMonsterService.SetScriptedMoveGoal(goalPos: Vector3?, lookTargetPos: Vector3?)
	_moveGoal = goalPos
	_moveLookTarget = lookTargetPos
end

function CabinMonsterService.WindowReach(default: number): number
	return if _isLinekeeper then 1.6 else default
end

function CabinMonsterService.PlayWindowStrike(lookTargetPos: Vector3)
	if Drive.matches(_monsterRoot) then
		return
	end
	if
		_active
		and _monsterModel ~= nil
		and _monsterRoot ~= nil
		and _state ~= "Stunned"
		and not _combatLock
	then
		_holdMoveUntil = RoundClock.Now() + (if _isLinekeeper then 0.82 else 0.65)
		if _monsterHumanoid ~= nil then
			_monsterHumanoid.WalkSpeed = 0
			_monsterHumanoid:MoveTo(_monsterRoot.Position)
		end
		local strikeClip = if _isLinekeeper then "BreakWindow" else "Attack"
		local strikeSpeed = if _isLinekeeper then 1.0 else 1.2
		if _isLinekeeper then
			local plankSpec = AudioConfig.Sfx.PlankBreak
			if plankSpec ~= nil then
				local targetRoot = _monsterRoot
				RoundClock.Delay(0.32, function()
					if _active and targetRoot ~= nil and targetRoot.Parent ~= nil then
						local ps = Instance.new("Sound")
						ps.SoundId = plankSpec.SoundId
						ps.Volume = plankSpec.Volume
						ps.PlaybackSpeed = 0.95 + math.random() * 0.1
						ps.RollOffMaxDistance = plankSpec.RollOffMaxDistance or 100
						ps.Parent = targetRoot
						ps:Play()
						task.delay(3.5, function()
							if ps.Parent ~= nil then
								ps:Destroy()
							end
						end)
					end
				end)
			end
		end
		local mPos = _monsterRoot.Position
		if _isLinekeeper and _moveGoal then
			mPos = Vector3.new(_moveGoal.X, _moveGoal.Y + YARD_OFFSET, _moveGoal.Z)
			_monsterRoot.AssemblyLinearVelocity = Vector3.zero
			setLocomotionTrack("Idle", 1.0)
		end
		local flatTarget = Vector3.new(lookTargetPos.X, mPos.Y, lookTargetPos.Z)
		if (flatTarget - mPos).Magnitude > 0.2 then
			local lookCf = CFrame.lookAt(mPos, flatTarget)
			_monsterModel:PivotTo(lookCf)
			if _isLinekeeper and _monsterHumanoid then
				_monsterHumanoid:MoveTo(mPos)
			end
			if not playActionTrack(strikeClip, strikeSpeed) then
				_monsterModel:PivotTo(lookCf * CFrame.Angles(math.rad(-14), 0, 0))
				RoundClock.Delay(0.18, function()
					if
						_active
						and _monsterModel ~= nil
						and _monsterRoot ~= nil
						and _state ~= "Stunned"
					then
						_monsterModel:PivotTo(
							CFrame.lookAt(
								_monsterRoot.Position,
								Vector3.new(
									lookTargetPos.X,
									_monsterRoot.Position.Y,
									lookTargetPos.Z
								)
							)
						)
					end
				end)
			end
		else
			playActionTrack(strikeClip, strikeSpeed)
		end
	end
end

function CabinMonsterService.PlayWindowCrawl(
	outsidePos: Vector3,
	insidePos: Vector3,
	onComplete: (() -> ())?
)
	if Drive.matches(_monsterRoot) then
		return
	end
	if not _active or _monsterModel == nil or _monsterRoot == nil then
		return
	end
	local mModel = _monsterModel
	local mRoot = _monsterRoot
	local hum = _monsterHumanoid
	local flatDir = Vector3.new(insidePos.X - outsidePos.X, 0, insidePos.Z - outsidePos.Z)
	local dir = if flatDir.Magnitude > 0.05 then flatDir.Unit else Vector3.new(0, 0, -1)
	local insideTargetCf =
		CFrame.lookAt(insidePos + Vector3.new(0, 4.3, 0), insidePos + Vector3.new(0, 4.3, 0) + dir)

	if not _isLinekeeper then
		CabinMonsterService.TeleportTo(insideTargetCf)
		if onComplete ~= nil then
			onComplete()
		end
		return
	end

	cancelCrawl()
	_combatLock = true
	_holdMoveUntil = RoundClock.Now() + 2.1
	_crawlActive = true
	_crawlSeq += 1
	local crawlSeq = _crawlSeq
	_crawlRoot = mRoot
	if hum ~= nil then
		hum.WalkSpeed = 0
		hum:MoveTo(mRoot.Position)
	end
	setLocomotionTrack("Idle", 1.0)

	-- OutsidePoint is 0.5 above snow. The clip ends one stud higher.
	local startPos = outsidePos + Vector3.yAxis * YARD_OFFSET
	local landing = Vector3.new(insidePos.X, startPos.Y + 1, insidePos.Z)
	insideTargetCf = CFrame.lookAt(landing, landing + dir)
	mRoot.AssemblyLinearVelocity = Vector3.zero
	mRoot.AssemblyAngularVelocity = Vector3.zero
	mRoot.Anchored = true
	mModel:PivotTo(CFrame.lookAt(startPos, startPos + dir))
	playActionTrack("CrawlWindow", 1.0)
	local crawlSpec = AudioConfig.Sfx.WindowCrawl
	if crawlSpec ~= nil then
		local cs = Instance.new("Sound")
		cs.SoundId = crawlSpec.SoundId
		cs.Volume = crawlSpec.Volume
		cs.RollOffMaxDistance = crawlSpec.RollOffMaxDistance or 90
		cs.Parent = mRoot
		cs:Play()
		task.delay(4.5, function()
			if cs.Parent ~= nil then
				cs:Destroy()
			end
		end)
	end

	local crawlThread = task.spawn(function()
		RoundClock.Wait(2.0)
		if not _crawlActive or _crawlSeq ~= crawlSeq or _crawlRoot ~= mRoot then
			return
		end
		-- Отмена проверяется до PivotTo: оглушение/деактивация не должны переносить монстра внутрь.
		if
			not _active
			or _state == "Stunned"
			or _monsterModel ~= mModel
			or _monsterRoot ~= mRoot
			or mModel.Parent == nil
			or mRoot.Parent == nil
		then
			cancelCrawl()
			return
		end
		_crawlActive = false
		_crawlRoot = nil
		stopActionTrack("CrawlWindow")
		mModel:PivotTo(insideTargetCf)
		if mRoot.Parent ~= nil then
			mRoot.AssemblyLinearVelocity = Vector3.zero
			mRoot.AssemblyAngularVelocity = Vector3.zero
			mRoot.Anchored = false
			pcall(function()
				mRoot:SetNetworkOwner(nil)
			end)
		end
		_holdMoveUntil = 0
		_combatLock = false
		if _active and _state ~= "Stunned" and onComplete ~= nil then
			onComplete()
		end
	end)
	if _activeTrove ~= nil then
		_activeTrove:Add(crawlThread)
	end
end

function CabinMonsterService.TeleportTo(targetCFrame: CFrame)
	if _active and _monsterModel ~= nil then
		_holdMoveUntil = 0
		_monsterModel:PivotTo(targetCFrame)
	end
end

function CabinMonsterService.ForceChase(player: Player)
	if not _active or not isPlayerTargetable(player) then
		return
	end
	if _isLinekeeper and _monsterRoot ~= nil then
		local gSpec = AudioConfig.Sfx.LinekeeperGrowl
		if gSpec ~= nil then
			local gs = Instance.new("Sound")
			gs.SoundId = gSpec.SoundId
			gs.Volume = gSpec.Volume
			gs.RollOffMaxDistance = gSpec.RollOffMaxDistance or 115
			gs.Parent = _monsterRoot
			gs:Play()
			task.delay(4.0, function()
				if gs.Parent ~= nil then
					gs:Destroy()
				end
			end)
		end
	end
	local char = player.Character
	local tRoot = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
	if tRoot ~= nil and tRoot:IsA("BasePart") then
		_chaseTarget = player
		_lastKnownTargetPos = tRoot.Position
		_lastSeenTime = RoundClock.Now()
		_chaseBlockedSince = 0
		if not _combatLock and _state ~= "Stunned" then
			setState("Chase")
		end
	end
end

function CabinMonsterService.HasBlockedChase(): boolean
	return _chaseBlockedSince ~= 0
end

function CabinMonsterService.ReleaseChase()
	_chaseBlockedSince = 0
	_chaseTarget = nil
	_lastKnownTargetPos = nil
	if _active and not _combatLock and _state ~= "Stunned" then
		setState("Patrol")
	end
end

function CabinMonsterService.Stun(durationSeconds: number?)
	if not _active then
		return
	end
	cancelCrawl()
	local dur = durationSeconds or GameConfig.PETARD_STUN_DURATION
	setState("Stunned")
	_stunUntil = RoundClock.Now() + dur
	_chaseTarget = nil
	_lastKnownTargetPos = nil
	_chaseBlockedSince = 0
	if _monsterHumanoid ~= nil then
		_monsterHumanoid.WalkSpeed = 0
	end
	setLocomotionTrack("Idle", 1.0)
	playActionTrack(if _isLinekeeper then "Stunned" else "Stun", 1.0)
	CabinMonsterService.Stunned:Fire()
end

function CabinMonsterService.ResetToFarWaypoint()
	local mModel = _monsterModel
	if mModel == nil then
		return
	end
	cancelCrawl()
	_combatLock = false
	setState("Patrol")
	_chaseTarget = nil
	_lastKnownTargetPos = nil
	_chaseBlockedSince = 0
	if #_waypoints == 0 then
		return
	end
	local sorted = table.clone(_waypoints)
	table.sort(sorted, function(a: BasePart, b: BasePart): boolean
		return distXZ(a.Position, CABIN_CENTER) > distXZ(b.Position, CABIN_CENTER)
	end)
	local poolSize = math.max(1, math.ceil(#sorted * 0.6))
	local chosen = sorted[math.random(1, poolSize)]
	mModel:PivotTo(
		CFrame.new(chosen.Position + Vector3.yAxis * (if _isLinekeeper then YARD_OFFSET else 4.3))
	)
end

function CabinMonsterService.Activate(
	waypoints: { BasePart },
	targetFilter: ((Player) -> boolean)?,
	onPlayerKilled: ((Player) -> ())?
): boolean
	CabinMonsterService.Deactivate()

	local assets = SafeWait.WaitForChildWarn(ServerStorage, "Assets")
	local rigFolder = if assets ~= nil then SafeWait.WaitForChildWarn(assets, "MonsterRig") else nil
	if rigFolder == nil then
		return false
	end

	local template: Model? = nil
	for _, rigName in ipairs(RIG_CANDIDATES) do
		local found = rigFolder:FindFirstChild(rigName)
		if found ~= nil and found:IsA("Model") then
			template = found
			break
		end
	end
	if template == nil then
		warn(
			"[CabinMonsterService] Нет модели монстра (CabinMonster / FrostStalker) в MonsterRig"
		)
		return false
	end

	_isLinekeeper = template.Name == "Linekeeper66"
	local clone, hum, root = prepareRigFromTemplate(template)
	clone.Name = "CabinMonsterActive"
	ensureCollisionGroups()
	syncDoorBlockerParts()
	for _, desc in ipairs(clone:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.CollisionGroup = CG_MONSTER
		end
	end
	clone.Parent = Workspace

	_activeTrove = Trove.new()
	_activeTrove:Add(clone)

	_active = true
	_state = "Patrol"
	_combatLock = false
	clone:AddTag("StationEnemy")
	_monsterModel = clone
	_monsterHumanoid = hum
	_monsterRoot = root
	_waypoints = waypoints
	_targetFilter = targetFilter
	_onPlayerKilled = onPlayerKilled
	_moveGoal = nil
	_moveLookTarget = nil
	_allowDoors = false
	applyDoorCollisionState(false)
	_teleportYardOnUnstun = false
	_chaseTarget = nil
	_lastKnownTargetPos = nil
	_chaseBlockedSince = 0
	_stunUntil = 0
	_holdMoveUntil = 0
	_lastAttackTime = 0
	_directMoveBlockedUntil = 0

	clone:SetAttribute("State", _state)
	pcall(function()
		root:SetNetworkOwner(nil)
	end)
	local defaultHip = clone:GetAttribute("DefaultHipHeight")
	if type(defaultHip) == "number" then
		hum.HipHeight = defaultHip
	end
	loadCabinAnimations(clone, hum)
	setLocomotionTrack("Idle", 1.0)

	CabinMonsterService.ResetToFarWaypoint()

	-- Perception & Combat loop
	_activeTrove:Add(task.spawn(function()
		while _active do
			RoundClock.Wait(0.18)
			if not _active then
				break
			end
			local mRoot = _monsterRoot
			if mRoot == nil then
				continue
			end

			if _state == "Stunned" then
				if RoundClock.Now() >= _stunUntil then
					stopActionTrack(if _isLinekeeper then "Stunned" else "Stun")
					if _teleportYardOnUnstun then
						_teleportYardOnUnstun = false
						local farPos = getFarthestWaypointPos(mRoot.Position)
						if farPos ~= nil and _monsterModel ~= nil then
							_monsterModel:PivotTo(
								CFrame.new(
									farPos
										+ Vector3.yAxis
											* (if _isLinekeeper then YARD_OFFSET else 3.5)
								)
							)
						end
					end
					setState("Patrol")
				end
				continue
			end

			if _combatLock then
				continue
			end

			local seen = findNearestVisibleTarget()
			if seen == nil and _state == "Patrol" then
				seen = findAudibleRunningTarget()
			end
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
			end

			if _state == "Chase" and _chaseTarget ~= nil then
				local target = _chaseTarget
				local char = target.Character
				local tRoot = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
				local tHum = if char ~= nil then char:FindFirstChildOfClass("Humanoid") else nil
				if tRoot ~= nil and tRoot:IsA("BasePart") and tHum ~= nil then
					local now = RoundClock.Now()
					local rigScale = getRigScale()
					local reach = GameConfig.MONSTER_ATTACK_RANGE * rigScale
					local verticalReach = 7.0 * rigScale
					local dist = (tRoot.Position - mRoot.Position).Magnitude
					local dy = math.abs(tRoot.Position.Y - mRoot.Position.Y)
					local inReach = dist <= reach and dy <= verticalReach
					local canStrike = inReach
						and isPlayerTargetable(target)
						and CombatGeometry.Clear(mRoot.Position, tRoot.Position, mRoot.Parent, char)
					if
						canStrike
						and Drive.allowAttack(mRoot)
						and now - _lastAttackTime >= CABIN_ATTACK_COOLDOWN
					then
						_chaseBlockedSince = 0
						if
							_isLinekeeper
							or tHum.Health <= GameConfig.MONSTER_FINISHER_HP_THRESHOLD
						then
							task.spawn(performFinisher, target)
						else
							task.spawn(performRegularAttack, target)
						end
					elseif canStrike then
						_chaseBlockedSince = 0
					else
						-- Цель в досягаемости, но между нами геометрия (стена/окно), либо
						-- монстр упёрся в точку последней видимости: не паркуемся в Run,
						-- короткий таймаут возвращает Patrol, где включается ветка окна.
						local parked = inReach
							or (
								seen == nil
								and _lastKnownTargetPos ~= nil
								and distXZ(mRoot.Position, _lastKnownTargetPos) <= 5.0
							)
						if parked then
							if _chaseBlockedSince == 0 then
								_chaseBlockedSince = now
							elseif now - _chaseBlockedSince >= CHASE_BLOCKED_TIMEOUT then
								_chaseBlockedSince = 0
								_chaseTarget = nil
								_lastKnownTargetPos = nil
								setState("Patrol")
							end
						else
							_chaseBlockedSince = 0
						end
					end
					if _state == "Chase" and dist > GameConfig.MONSTER_VISION_RANGE * 1.45 then
						_chaseBlockedSince = 0
						_chaseTarget = nil
						_lastKnownTargetPos = nil
						setState("Patrol")
					end
				end
			end
		end
	end))

	-- Movement & Window Siege loop
	_activeTrove:Add(task.spawn(function()
		local lastVisitedWp: BasePart? = nil
		local lastChasePos = Vector3.zero
		local chaseStuckSince = RoundClock.Now()

		while _active do
			local humLoop = _monsterHumanoid
			local mRoot = _monsterRoot
			if humLoop == nil or mRoot == nil then
				RoundClock.Wait(0.3)
				continue
			end

			if _state == "Stunned" or _combatLock then
				humLoop.WalkSpeed = 0
				setLocomotionTrack("Idle", 1.0)
				RoundClock.Wait(0.15)
			elseif Drive.matches(mRoot) then
				if RoundClock.Now() >= _holdMoveUntil then
					local clip = Drive.walk(humLoop, CABIN_PATROL_SPEED, CABIN_CHASE_SPEED, 1)
					setLocomotionTrack(clip or "Idle", 1)
				end
				chaseStuckSince = RoundClock.Now()
				RoundClock.Wait(0.05)
			elseif _state == "Chase" and _chaseTarget ~= nil then
				humLoop.WalkSpeed = CABIN_CHASE_SPEED
				setLocomotionTrack("Run", if _isLinekeeper then 1.0 else 1.15)
				local target = _chaseTarget
				local char = if target ~= nil then target.Character else nil
				local tRoot = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
				if tRoot ~= nil and tRoot:IsA("BasePart") and char ~= nil then
					local directSight = canWalkDirect(mRoot.Position, char, tRoot.Position)
					local stuck = false
					if (mRoot.Position - lastChasePos).Magnitude > 0.9 then
						lastChasePos = mRoot.Position
						chaseStuckSince = RoundClock.Now()
					elseif RoundClock.Now() - chaseStuckSince > 0.75 then
						stuck = true
						chaseStuckSince = RoundClock.Now()
					end

					if
						directSight
						and not stuck
						and RoundClock.Now() >= _directMoveBlockedUntil
					then
						_lastKnownTargetPos = tRoot.Position
						humLoop:MoveTo(tRoot.Position)
						RoundClock.Wait(0.2)
					else
						local goal = _lastKnownTargetPos or tRoot.Position
						moveAlongPath(goal, 6.5, true, nil, "Chase")
						lastChasePos = mRoot.Position
						chaseStuckSince = RoundClock.Now()
					end
				else
					RoundClock.Wait(0.2)
				end
			elseif _moveGoal ~= nil then
				local goalSnap = _moveGoal
				if RoundClock.Now() < _holdMoveUntil then
					humLoop.WalkSpeed = 0
					humLoop:MoveTo(mRoot.Position)
					if _moveLookTarget ~= nil then
						facePositionXZ(mRoot, _moveLookTarget)
					end
					RoundClock.Wait(0.15)
				elseif
					distXZ(mRoot.Position, goalSnap) <= (if _isLinekeeper then 1.1 else 4.5)
					and math.abs(mRoot.Position.Y - goalSnap.Y) <= 8.0
				then
					humLoop.WalkSpeed = 0
					humLoop:MoveTo(mRoot.Position)
					if _moveLookTarget ~= nil then
						facePositionXZ(mRoot, _moveLookTarget)
					end
					setLocomotionTrack("Idle", 1.0)
					RoundClock.Wait(0.25)
				else
					humLoop.WalkSpeed = CABIN_APPROACH_SPEED
					setLocomotionTrack(
						"Walk",
						if _isLinekeeper then CABIN_APPROACH_SPEED / CABIN_PATROL_SPEED else 1.15
					)
					if _isLinekeeper and distXZ(mRoot.Position, goalSnap) <= 6.5 then
						humLoop:MoveTo(goalSnap)
						RoundClock.Wait(0.08)
					else
						moveAlongPath(goalSnap, 5.0, true, goalSnap, "Patrol")
					end
				end
			else
				humLoop.WalkSpeed = CABIN_PATROL_SPEED
				setLocomotionTrack("Walk", 1.0)
				local targetWp = pickSmartPatrolWaypoint(mRoot.Position, lastVisitedWp)
				if targetWp ~= nil then
					lastVisitedWp = targetWp
					moveAlongPath(targetWp.Position, 9, true, nil, "Patrol")
				else
					setLocomotionTrack("Idle", 1.0)
					RoundClock.Wait(1)
				end
			end
		end
	end))

	return true
end

function CabinMonsterService.Deactivate()
	cancelCrawl()
	_active = false
	_combatLock = false
	_chaseTarget = nil
	_lastKnownTargetPos = nil
	_chaseBlockedSince = 0
	_moveGoal = nil
	_moveLookTarget = nil
	_allowDoors = false
	_teleportYardOnUnstun = false
	_targetFilter = nil
	_animHandle = nil
	_monsterModel = nil
	_monsterHumanoid = nil
	_monsterRoot = nil
	if _activeTrove ~= nil then
		_activeTrove:Clean()
		_activeTrove = nil
	end
end

function CabinMonsterService.Init()
	if _initialized then
		return
	end
	_initialized = true
	ensureCollisionGroups()
end

function CabinMonsterService.Start()
	_serviceTrove:Add(CabinMonsterService.Stunned)
end

function CabinMonsterService.Destroy()
	CabinMonsterService.Deactivate()
	_serviceTrove:Clean()
end

function CabinMonsterService.DriveStatus(): (string, number)
	local now = RoundClock.Now()
	if _state == "Stunned" then
		return "Stun", math.max(0, _stunUntil - now)
	end
	return if _combatLock then "Busy" else "Move",
		math.max(0, _lastAttackTime + CABIN_ATTACK_COOLDOWN - now)
end

function CabinMonsterService.DriveRoot(): BasePart?
	return if _active then _monsterRoot else nil
end

function CabinMonsterService.IsDriven(): boolean
	return Drive.matches(_monsterRoot)
end

return CabinMonsterService
