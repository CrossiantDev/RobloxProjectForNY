--!strict

local Drive = require(script.Parent.Parent.Util.MonsterDrive)
local RoundClock = require(script.Parent.Parent.Util.RoundClock)
local CombatGeometry = require(script.Parent.Parent.Util.CombatGeometry)
local CabinArchiveGrab = require(script.Parent.Parent.Util.CabinArchiveGrab)

local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local AudioConfig = require(ReplicatedStorage.Shared.Config.AudioConfig)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local MinigameConfig = require(ReplicatedStorage.Shared.Config.MinigameConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Signal = require(ReplicatedStorage.Packages.Signal)
local Trove = require(ReplicatedStorage.Packages.Trove)

local MonsterAnimHelper = require(script.Parent.Parent.Util.MonsterAnimHelper)
local RagdollService = require(script.Parent.RagdollService)
local ReviveService = require(script.Parent.ReviveService)

export type ArchiveMonsterState =
	"Patrol"
	| "Investigate"
	| "Hunt"
	| "Attacking"
	| "Finisher"
	| "Stunned"

local ArchiveMonsterService = {}
ArchiveMonsterService.Stunned = Signal.new()

local ARCH_CFG = MinigameConfig.Archive

local STUCK_TIME_LIMIT = 1.4
local DIRECT_BLOCK_AFTER_STUCK = 1.8
local ATTACK_COOLDOWN = 2.4
local WALK_SPEED_SOUND_THRESHOLD = 10.2
local SPRINT_SPEED_THRESHOLD = 17.5
local RIG_CANDIDATES = { "Archivist66", "ArchiveMonster", "CabinMonster", "StationWatcher" }
local ARCHIVIST_WALK_ANIM_REF_SPEED = 5.6
local ARCHIVIST_RUN_ANIM_REF_SPEED = 15.0
local ARCHIVIST_LISTEN_INTERVAL = 22
local ARCHIVIST_LISTEN_DURATION = 1.6
local ARCHIVIST_LISTEN_CHECK_DELAY = 0.7
local ARCHIVIST_LISTEN_RADIUS = 85
local ARCHIVIST_LISTEN_MOVE_SPEED = 3.5
local ARCHIVIST_HISS_COOLDOWN = 4.5

local _serviceTrove = Trove.new()
local _activeTrove: any = nil
local _initialized = false
local _active = false
local _isArchivist66 = false

local _state: ArchiveMonsterState = "Patrol"
local _combatLock = false
local _monsterModel: Model? = nil
local _monsterHumanoid: Humanoid? = nil
local _monsterRoot: BasePart? = nil
local _waypoints: { BasePart } = {}
local _targetFilter: ((Player) -> boolean)? = nil
local _onPlayerKilled: ((Player) -> ())? = nil

local _heardPos: Vector3? = nil
local _heardAt = 0
local _heardPriorityUntil = 0
local _heardSeq = 0
local _stunUntil = 0
local _lastAttackTime = 0
local _lastHissAt = 0
local _directMoveBlockedUntil = 0
local _animHandle: MonsterAnimHelper.AnimHandle? = nil
local _manualTurnSeq = 0
local _faceTargetPos: Vector3? = nil
local _listenPoseActive = false
local _listenSeq = 0
local MANUAL_TURN_DEGREES_PER_SECOND = 720
local ARCHIVIST_YAW_DEGREES_PER_SECOND = 540
local ARCHIVIST_YAW_RADIANS_PER_SECOND = math.rad(ARCHIVIST_YAW_DEGREES_PER_SECOND)

local function rotationAngleBetween(a: CFrame, b: CFrame): number
	local dot = a.XVector:Dot(b.XVector) + a.YVector:Dot(b.YVector) + a.ZVector:Dot(b.ZVector)
	return math.acos(math.clamp((dot - 1) * 0.5, -1, 1))
end

local function pivotWithLimitedTurn(mModel: Model, targetCf: CFrame)
	_manualTurnSeq += 1
	local seq = _manualTurnSeq
	local startCf = mModel:GetPivot()
	local angle = rotationAngleBetween(startCf, targetCf)
	if angle <= math.rad(1) then
		mModel:PivotTo(targetCf)
		return
	end
	local duration = math.max(0.05, angle / math.rad(MANUAL_TURN_DEGREES_PER_SECOND))
	task.spawn(function()
		local startedAt = os.clock()
		while true do
			if
				_manualTurnSeq ~= seq
				or _monsterModel ~= mModel
				or not _active
				or _state ~= "Finisher"
				or (_isArchivist66 and _faceTargetPos ~= nil)
				or mModel.Parent == nil
			then
				return
			end
			local alpha = math.clamp((os.clock() - startedAt) / duration, 0, 1)
			mModel:PivotTo(startCf:Lerp(targetCf, alpha))
			if alpha >= 1 then
				return
			end
			task.wait()
		end
	end)
end

-- Archivist66: AutoRotate отключён, yaw корня ведётся вручную не быстрее 540°/с
-- (запас на дискретизацию/репликацию, чтобы фактически укладываться в 720°/с).
-- Работает только на время активности монстра (_activeTrove очищается в Deactivate).
local function updateArchivistYaw(dt: number)
	if not _active or not _isArchivist66 or RoundClock.IsPaused() then
		return
	end
	local mModel = _monsterModel
	local mRoot = _monsterRoot
	local hum = _monsterHumanoid
	if mModel == nil or mRoot == nil or hum == nil or mRoot.Parent == nil then
		return
	end
	local dir: Vector3? = nil
	if _state == "Finisher" then
		if _faceTargetPos ~= nil then
			dir = Vector3.new(
				_faceTargetPos.X - mRoot.Position.X,
				0,
				_faceTargetPos.Z - mRoot.Position.Z
			)
		end
	elseif _state ~= "Stunned" then
		local moveDir = hum.MoveDirection
		local flatMove = Vector3.new(moveDir.X, 0, moveDir.Z)
		local linearVelocity = mRoot.AssemblyLinearVelocity
		local flatVelocity = Vector3.new(linearVelocity.X, 0, linearVelocity.Z)
		if hum.WalkSpeed > 0 and flatMove.Magnitude > 0.05 then
			dir = flatMove
		elseif flatMove.Magnitude < 0.05 and flatVelocity.Magnitude > 0.5 then
			dir = flatVelocity
		elseif
			_heardPos ~= nil
			and (_state == "Patrol" or _state == "Investigate" or _state == "Hunt")
		then
			dir = Vector3.new(_heardPos.X - mRoot.Position.X, 0, _heardPos.Z - mRoot.Position.Z)
		end
	end
	if dir == nil or dir.Magnitude < 0.05 then
		return
	end
	local pivot = mModel:GetPivot()
	local look = pivot.LookVector
	local currentYaw = math.atan2(-look.X, -look.Z)
	local targetYaw = math.atan2(-dir.X, -dir.Z)
	local delta = (targetYaw - currentYaw + math.pi) % (2 * math.pi) - math.pi
	if math.abs(delta) < 1e-4 then
		return
	end
	local maxStep = ARCHIVIST_YAW_RADIANS_PER_SECOND * math.clamp(dt, 0, 0.1)
	local step = math.clamp(delta, -maxStep, maxStep)
	mModel:PivotTo(CFrame.new(pivot.Position) * CFrame.Angles(0, currentYaw + step, 0))
end

local function ensureArchivistAnimationsReplicated()
	if ReplicatedStorage:FindFirstChild("Archivist66Animations") ~= nil then
		return
	end
	local assets = ServerStorage:FindFirstChild("Assets")
	local src = if assets ~= nil then assets:FindFirstChild("Archivist66Animations") else nil
	if src ~= nil then
		local copy = src:Clone()
		copy:SetAttribute("ExpectedInstances", #copy:GetDescendants())
		copy.Parent = ReplicatedStorage
	end
end

local function loadArchiveAnimations(model: Model, hum: Humanoid)
	if _isArchivist66 then
		ensureArchivistAnimationsReplicated()
		_animHandle = MonsterAnimHelper.Create(model, hum, "Archivist66Animations", {
			{ Name = "Walk", Loop = true, Priority = Enum.AnimationPriority.Movement },
			{ Name = "Run", Loop = true, Priority = Enum.AnimationPriority.Movement },
			{ Name = "Listen", Loop = false, Priority = Enum.AnimationPriority.Action2 },
			{ Name = "Stunned", Loop = true, Priority = Enum.AnimationPriority.Action3 },
			{ Name = "Kill", Loop = false, Priority = Enum.AnimationPriority.Action4 },
		})
		return
	end
	local folderName = if ReplicatedStorage:FindFirstChild("ArchiveMonsterAnimations") ~= nil
		then "ArchiveMonsterAnimations"
		elseif
			ReplicatedStorage:FindFirstChild("CabinMonsterAnimations") ~= nil
		then "CabinMonsterAnimations"
		else "MonsterAnimations"
	_animHandle = MonsterAnimHelper.Create(model, hum, folderName, {
		{ Name = "Idle", Loop = true, Priority = Enum.AnimationPriority.Idle },
		{ Name = "Walk", Loop = true, Priority = Enum.AnimationPriority.Movement },
		{ Name = "Run", Loop = true, Priority = Enum.AnimationPriority.Movement },
		{ Name = "Kill", Loop = false, Priority = Enum.AnimationPriority.Action4 },
		{ Name = "Stun", Loop = true, Priority = Enum.AnimationPriority.Action3 },
	})
end

local function walkAnimSpeed(moveSpeed: number): number
	if _isArchivist66 then
		return moveSpeed / ARCHIVIST_WALK_ANIM_REF_SPEED
	end
	return 0.95
end

local function runAnimSpeed(stateName: string, moveSpeed: number): number
	if _isArchivist66 then
		return moveSpeed / ARCHIVIST_RUN_ANIM_REF_SPEED
	end
	return if stateName == "Hunt" then 1.25 else 1.05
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

local function stopActionTrack(trackName: string)
	if _animHandle ~= nil then
		_animHandle:StopAction(trackName)
	end
end

local function stopListenPose()
	if not _listenPoseActive then
		return
	end
	_listenPoseActive = false
	_listenSeq += 1
	stopActionTrack("Listen")
	Workspace:SetAttribute("ArchiveListenPulse", false)
end

local function broadcastCombat(payload: { [string]: any })
	local evt = RemoteNames.GetEvent(RemoteNames.Events.MonsterCombatEvent)
	if evt ~= nil then
		evt:FireAllClients(payload)
	end
end

local function updateAcousticVisuals(alerted: boolean)
	local mModel = _monsterModel
	if mModel == nil then
		return
	end
	for _, earName in ipairs({ "AcousticEar_L", "AcousticEar_R" }) do
		local ear = mModel:FindFirstChild(earName)
		if ear ~= nil and ear:IsA("BasePart") then
			ear.Color = if alerted then Color3.fromRGB(255, 45, 35) else Color3.fromRGB(160, 70, 55)
		end
	end
end

local function playArchivistHiss()
	local mRoot = _monsterRoot
	if not _active or mRoot == nil or mRoot.Parent == nil then
		return
	end
	local now = RoundClock.Now()
	if _lastHissAt > 0 and now - _lastHissAt < ARCHIVIST_HISS_COOLDOWN then
		return
	end
	local spec = AudioConfig.Sfx.ArchivistHiss
	if spec == nil then
		return
	end
	_lastHissAt = now
	local s = Instance.new("Sound")
	s.SoundId = spec.SoundId
	s.Volume = spec.Volume
	s.PlaybackSpeed = spec.PlaybackSpeed or 1
	s.RollOffMaxDistance = spec.RollOffMaxDistance or 110
	s.Parent = mRoot
	s:Play()
	task.delay(5, function()
		if s.Parent ~= nil then
			s:Destroy()
		end
	end)
end

local function setState(nextState: ArchiveMonsterState)
	if _state == nextState then
		return
	end
	if nextState ~= "Patrol" and _listenPoseActive then
		stopListenPose()
	end
	_state = nextState
	if nextState ~= "Finisher" then
		_faceTargetPos = nil
	end
	if _monsterModel ~= nil then
		_monsterModel:SetAttribute("State", nextState)
	end
	updateAcousticVisuals(nextState == "Investigate" or nextState == "Hunt")
	if nextState == "Hunt" then
		playArchivistHiss()
	end
end

local function distXZ(a: Vector3, b: Vector3): number
	local dx = a.X - b.X
	local dz = a.Z - b.Z
	return math.sqrt(dx * dx + dz * dz)
end

local function computeHorizontalDir(fromPos: Vector3, toPos: Vector3): Vector3
	local flat = Vector3.new(toPos.X - fromPos.X, 0, toPos.Z - fromPos.Z)
	if flat.Magnitude < 0.05 then
		return Vector3.new(0, 0, -1)
	end
	return flat.Unit
end

local function isPlayerTargetable(player: Player): boolean
	if
		player:GetAttribute("IsSpectatorHost") == true
		or player:GetAttribute("IsHiding") == true
		or player:GetAttribute("ArchiveDead") == true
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

local function findListenPulseTarget(origin: Vector3): Vector3?
	local bestPos: Vector3? = nil
	local bestDist = ARCHIVIST_LISTEN_RADIUS
	for _, player in ipairs(Players:GetPlayers()) do
		if isPlayerTargetable(player) and player:GetAttribute("IsCrouching") ~= true then
			local char = player.Character
			local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
			if root ~= nil and root:IsA("BasePart") then
				local vel = root.AssemblyLinearVelocity
				local flatSpeed = Vector3.new(vel.X, 0, vel.Z).Magnitude
				local d = distXZ(root.Position, origin)
				if flatSpeed > ARCHIVIST_LISTEN_MOVE_SPEED and d <= bestDist then
					bestDist = d
					bestPos = root.Position
				end
			end
		end
	end
	return bestPos
end

local function runListenPose(
	modelRef: Model,
	stateSnap: ArchiveMonsterState,
	heardSeqSnap: number,
	checkMoving: boolean
): (boolean, Vector3?)
	local hum = _monsterHumanoid
	local mRoot = _monsterRoot
	if
		not _active
		or hum == nil
		or mRoot == nil
		or _monsterModel ~= modelRef
		or _listenPoseActive
	then
		return false, nil
	end
	_listenPoseActive = true
	_listenSeq += 1
	local seq = _listenSeq
	hum.WalkSpeed = 0
	hum:MoveTo(mRoot.Position)
	Workspace:SetAttribute("ArchiveListenPulse", true)
	playActionTrack("Listen", 1.0)
	local listenSpec = AudioConfig.Sfx.ArchivistListen
	if listenSpec ~= nil then
		local ls = Instance.new("Sound")
		ls.SoundId = listenSpec.SoundId
		ls.Volume = listenSpec.Volume
		ls.RollOffMaxDistance = listenSpec.RollOffMaxDistance or 120
		ls.Parent = mRoot
		ls:Play()
		task.delay(4.5, function()
			if ls.Parent ~= nil then
				ls:Destroy()
			end
		end)
	end
	local startedAt = RoundClock.Now()
	local checked = false
	local foundPos: Vector3? = nil
	local completed = false
	while true do
		local elapsed = RoundClock.Now() - startedAt
		local interrupted = not _active
			or _monsterModel ~= modelRef
			or _state ~= stateSnap
			or _combatLock
			or _heardSeq ~= heardSeqSnap
			or not _listenPoseActive
			or _listenSeq ~= seq
		if interrupted then
			break
		end
		if checkMoving and not checked and elapsed >= ARCHIVIST_LISTEN_CHECK_DELAY then
			checked = true
			foundPos = findListenPulseTarget(mRoot.Position)
		end
		if elapsed >= ARCHIVIST_LISTEN_DURATION then
			completed = true
			break
		end
		RoundClock.Wait(0.03)
	end
	if _listenPoseActive and _listenSeq == seq then
		stopListenPose()
	end
	return completed, foundPos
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
	params.FilterDescendantsInstances = excludes
	return params
end

local function canWalkDirect(origin: Vector3, targetPos: Vector3): boolean
	if math.abs(targetPos.Y - origin.Y) > 4.5 then
		return false
	end
	local direction = targetPos - origin
	if direction.Magnitude > 55 then
		return false
	end
	local params = buildObstacleRaycastParams(nil)
	local flat = Vector3.new(direction.X, 0, direction.Z)
	local right = if flat.Magnitude > 0.05
		then flat.Unit:Cross(Vector3.yAxis).Unit
		else Vector3.xAxis
	local sideOffset = 1.35

	local origins = {
		origin + Vector3.new(0, 1.5, 0),
		origin + Vector3.new(0, -1.6, 0),
		origin + right * sideOffset + Vector3.new(0, 0.4, 0),
		origin - right * sideOffset + Vector3.new(0, 0.4, 0),
	}
	for _, rayOrigin in ipairs(origins) do
		if Workspace:Raycast(rayOrigin, direction, params) ~= nil then
			return false
		end
	end
	return true
end

-- Слепой монстр реагирует только на прямой контакт (столкновение) или на шум шагов
local function findBumpedTarget(): (Player?, Vector3?)
	local mRoot = _monsterRoot
	if mRoot == nil then
		return nil, nil
	end
	local bestPlayer: Player? = nil
	local bestPos: Vector3? = nil
	local bestDist = ARCH_CFG.BumpDetectRange
	for _, player in ipairs(Players:GetPlayers()) do
		if isPlayerTargetable(player) then
			local char = player.Character :: Model
			local pRoot = char:FindFirstChild("HumanoidRootPart") :: BasePart
			local d = distXZ(pRoot.Position, mRoot.Position)
			if d <= bestDist and math.abs(pRoot.Position.Y - mRoot.Position.Y) <= 6.0 then
				bestDist = d
				bestPlayer = player
				bestPos = pRoot.Position
			end
		end
	end
	return bestPlayer, bestPos
end

local function findAudibleMovingTarget(): (Player?, Vector3?, number)
	local mRoot = _monsterRoot
	if mRoot == nil then
		return nil, nil, math.huge
	end
	local bestPlayer: Player? = nil
	local bestPos: Vector3? = nil
	local bestDist = math.huge

	for _, player in ipairs(Players:GetPlayers()) do
		if isPlayerTargetable(player) and player:GetAttribute("IsCrouching") ~= true then
			local char = player.Character :: Model
			local pRoot = char:FindFirstChild("HumanoidRootPart") :: BasePart
			local flatVel = Vector3.new(
				pRoot.AssemblyLinearVelocity.X,
				0,
				pRoot.AssemblyLinearVelocity.Z
			).Magnitude
			if flatVel >= WALK_SPEED_SOUND_THRESHOLD then
				local hearRadius = if flatVel >= SPRINT_SPEED_THRESHOLD
					then ARCH_CFG.SprintHearRange
					else ARCH_CFG.WalkHearRange
				local d = distXZ(pRoot.Position, mRoot.Position)
				if d <= hearRadius and d < bestDist then
					bestDist = d
					bestPlayer = player
					bestPos = pRoot.Position
				end
			end
		end
	end

	return bestPlayer, bestPos, bestDist
end

local function findStrikeTargetInRange(): Player?
	local mRoot = _monsterRoot
	if mRoot == nil then
		return nil
	end
	local bestPlayer: Player? = nil
	local bestDist = GameConfig.MONSTER_ATTACK_RANGE
	for _, player in ipairs(Players:GetPlayers()) do
		if isPlayerTargetable(player) then
			local char = player.Character :: Model
			local pRoot = char:FindFirstChild("HumanoidRootPart") :: BasePart
			local d = distXZ(pRoot.Position, mRoot.Position)
			local dy = math.abs(pRoot.Position.Y - mRoot.Position.Y)
			if
				d <= bestDist
				and dy <= 6.5
				and CombatGeometry.Clear(mRoot.Position, pRoot.Position, _monsterModel, char)
			then
				local flatVel = Vector3.new(
					pRoot.AssemblyLinearVelocity.X,
					0,
					pRoot.AssemblyLinearVelocity.Z
				).Magnitude
				local isNoisy = player:GetAttribute("IsCrouching") ~= true
					and flatVel >= WALK_SPEED_SOUND_THRESHOLD
				local bumped = d <= ARCH_CFG.BumpDetectRange
				local nearHeardSpot = _heardPos ~= nil
					and (_state == "Hunt" or _state == "Investigate")
					and distXZ(pRoot.Position, _heardPos :: Vector3) <= 6.5
				if bumped or isNoisy or nearHeardSpot then
					bestDist = d
					bestPlayer = player
				end
			end
		end
	end
	return bestPlayer
end

local function performArchivistFinisher(target: Player)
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
	local timeline = CabinArchiveGrab.Archivist

	_combatLock = true
	_lastAttackTime = RoundClock.Now()
	local attackTime = _lastAttackTime
	setState("Finisher")
	hum.WalkSpeed = 0
	hum:MoveTo(mRoot.Position)
	setLocomotionTrack(nil)

	local killPlayed = playActionTrack("Kill", 1.0)
	local dirToVictim = computeHorizontalDir(mRoot.Position, tRoot.Position)
	local monsterPos = mRoot.Position
	local victimPos =
		CombatGeometry.FinisherPosition(mRoot, tRoot, dirToVictim, timeline.StartSpacing)
	local startCf = CFrame.lookAt(victimPos, victimPos - dirToVictim)
	_manualTurnSeq += 1
	_faceTargetPos = nil
	if killPlayed then
		_faceTargetPos = victimPos
	else
		pivotWithLimitedTurn(
			mModel,
			CFrame.lookAt(
				monsterPos + dirToVictim * 1.4,
				Vector3.new(victimPos.X, monsterPos.Y, victimPos.Z)
			) * CFrame.Angles(math.rad(-16), 0, 0)
		)
	end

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
			and target:GetAttribute("ArchiveDead") ~= true
			and not ReviveService.IsDowned(target)
		then
			local speedMult = target:GetAttribute("SpeedMultiplier")
			local mult = if typeof(speedMult) == "number" then speedMult else 1
			tHum.WalkSpeed = ARCH_CFG.NormalWalkSpeed * mult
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
		elseif tRoot.Parent == char then
			tRoot.Anchored = false
		end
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
			end
		end
		RoundClock.Wait(0.03)
	end

	if impactApplied and not released and not cancelled then
		released = true
		if tRoot.Parent == char then
			tRoot.Anchored = false
		end
	end

	if mRoot ~= _monsterRoot or attackTime ~= _lastAttackTime then
		return
	end
	_combatLock = false
	if _state == "Finisher" then
		_heardPos = nil
		setState("Patrol")
	end
end

local function performInstakill(target: Player)
	if _isArchivist66 then
		performArchivistFinisher(target)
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
	setLocomotionTrack(nil)

	local killPlayed = playActionTrack("Kill", 1.0)

	local finisherDur = GameConfig.MONSTER_FINISHER_DURATION
	local impactDelay = GameConfig.MONSTER_FINISHER_IMPACT_DELAY

	local dirToVictim = computeHorizontalDir(mRoot.Position, tRoot.Position)
	local monsterPos = mRoot.Position
	local victimPos = CombatGeometry.FinisherPosition(mRoot, tRoot, dirToVictim, 4.6)
	local targetCf = CFrame.lookAt(monsterPos, monsterPos + dirToVictim)

	-- Если у модели (например, сырого меша Tripo AI) нет костной анимации, делаем резкий выпад корпусом
	if not killPlayed then
		targetCf = CFrame.lookAt(
			monsterPos + dirToVictim * 1.4,
			Vector3.new(victimPos.X, monsterPos.Y, victimPos.Z)
		) * CFrame.Angles(math.rad(-16), 0, 0)
	end
	_manualTurnSeq += 1
	_faceTargetPos = nil
	pivotWithLimitedTurn(mModel, targetCf)

	RagdollService.Unragdoll(target)
	tHum.WalkSpeed = 0
	tHum.JumpPower = 0
	tRoot.Anchored = true
	local startCf = CFrame.lookAt(victimPos, victimPos - dirToVictim)
	char:PivotTo(startCf)
	startCf = tRoot.CFrame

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
		and (mRoot.Position - tRoot.Position).Magnitude <= GameConfig.MONSTER_ATTACK_RANGE + 3.2
		and CombatGeometry.Clear(mRoot.Position, tRoot.Position, mModel, char)
	then
		broadcastCombat({
			Kind = "FinisherImpact",
			TargetUserId = target.UserId,
			AttackerPos = mRoot.Position,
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
		if
			tRoot.Parent == char
			and char.Parent ~= nil
			and target:GetAttribute("ArchiveDead") ~= true
			and not ReviveService.IsDowned(target)
		then
			char:PivotTo(startCf)
			tRoot.Anchored = false
		end
		if
			tHum.Parent ~= nil
			and target:GetAttribute("ArchiveDead") ~= true
			and not ReviveService.IsDowned(target)
		then
			local speedMult = target:GetAttribute("SpeedMultiplier")
			local mult = if typeof(speedMult) == "number" then speedMult else 1
			tHum.WalkSpeed = ARCH_CFG.NormalWalkSpeed * mult
			tHum.JumpPower = 50
		end
	end

	if mRoot ~= _monsterRoot or attackTime ~= _lastAttackTime then
		return
	end
	_combatLock = false
	if _state == "Finisher" then
		_heardPos = nil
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

local function prepareRigFromTemplate(template: Model): (Model, Humanoid, BasePart)
	local clone = template:Clone()
	local hum = clone:FindFirstChildOfClass("Humanoid")
	local hrp = clone:FindFirstChild("HumanoidRootPart")
	if hrp ~= nil and hrp:IsA("BasePart") and hum ~= nil then
		clone.PrimaryPart = hrp
		return clone, hum, hrp
	end

	-- Поддержка сырой модели из Tripo AI: убираем AnimationController и оборачиваем в HumanoidRootPart + Humanoid
	for _, desc in ipairs(clone:GetDescendants()) do
		if desc:IsA("AnimationController") then
			desc:Destroy()
		end
	end
	local _, bboxSize = clone:GetBoundingBox()
	-- The imported pivot is between the soles. Capture it before replacing PrimaryPart.
	local feet = clone:GetPivot()
	local clearance = if _isArchivist66 then 4.5 else 4.9
	local rootPart = Instance.new("Part")
	rootPart.Name = "HumanoidRootPart"
	rootPart.Size = Vector3.new(2.4, 5.6, 2.4)
	rootPart.Transparency = 1
	rootPart.CanCollide = true
	rootPart.Anchored = false
	rootPart.Parent = clone
	clone.PrimaryPart = rootPart

	local centerCf = if _isArchivist66 then feet + Vector3.yAxis * clearance else feet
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
	newHum.HipHeight = math.max(1.8, bboxSize.Y * 0.25)
	if _isArchivist66 then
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

local function findFreeNearbyFloorPos(
	centerPos: Vector3,
	minRadius: number,
	maxRadius: number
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
			local floorHit = Workspace:Raycast(probe, Vector3.new(0, -18.0, 0), params)
			if floorHit ~= nil then
				local floorY = floorHit.Position.Y
				if math.abs(floorY - baseFloorY) <= 3.0 then
					local rootCand = Vector3.new(probe.X, floorY + 4.9, probe.Z)
					if isSpaceClearAt(rootCand, floorHit.Instance) then
						local score = radius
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

local function recoverFromStuck(hum: Humanoid, mRoot: BasePart, _avoidGoalPos: Vector3?)
	if _listenPoseActive then
		return
	end
	_directMoveBlockedUntil = RoundClock.Now() + DIRECT_BLOCK_AFTER_STUCK
	local startPos = mRoot.Position
	local escapePos = findFreeNearbyFloorPos(startPos, 4.5, 9.5)
	if escapePos == nil then
		return
	end

	hum:MoveTo(escapePos)
	RoundClock.Wait(0.22)

	if
		not _active
		or _state == "Stunned"
		or _combatLock
		or _listenPoseActive
		or mRoot.Parent == nil
	then
		return
	end

	if distXZ(mRoot.Position, startPos) < 0.75 and _monsterModel ~= nil then
		mRoot.AssemblyLinearVelocity = Vector3.zero
		local keepRotation = _monsterModel:GetPivot().Rotation
		_monsterModel:PivotTo(CFrame.new(escapePos) * keepRotation)
		hum:MoveTo(escapePos)
	end
end

local function computePath(startPos: Vector3, destination: Vector3): { Vector3 }
	local function run(radius: number, goal: Vector3): { Vector3 }?
		local path = PathfindingService:CreatePath({
			AgentRadius = radius,
			AgentHeight = 9.5,
			AgentCanJump = false,
			WaypointSpacing = 4,
		})
		local ok = pcall(function()
			path:ComputeAsync(startPos, goal)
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

	local pts = run(2.2, destination)
	if pts ~= nil then
		return pts
	end

	local altGoal = findFreeNearbyFloorPos(destination, 3.0, 6.5)
	if altGoal ~= nil then
		local altPts = run(2.2, altGoal)
		if altPts ~= nil then
			return altPts
		end
	end

	local narrowPts = run(1.9, altGoal or destination)
	if narrowPts ~= nil then
		return narrowPts
	end

	if canWalkDirect(startPos, destination) then
		return { destination }
	end
	return {}
end

local function moveAlongPath(
	destination: Vector3,
	maxStepSeconds: number,
	expectedState: ArchiveMonsterState,
	expectedHeardSeq: number?
): boolean
	local mRoot = _monsterRoot
	local hum = _monsterHumanoid
	if mRoot == nil or hum == nil then
		return false
	end

	local points = computePath(mRoot.Position, destination)
	if Drive.matches(mRoot) then
		return false
	end
	if #points == 0 then
		if distXZ(mRoot.Position, destination) <= 3.5 then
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
			or _state ~= expectedState
			or _combatLock
			or _listenPoseActive
			or Drive.matches(mRoot)
			or RoundClock.Now() - startTime > maxStepSeconds
			or (expectedHeardSeq ~= nil and _heardSeq ~= expectedHeardSeq)
		then
			return false
		end
		hum:MoveTo(pt)
		local lastMoveToAt = RoundClock.Now()
		local lastPos = mRoot.Position
		local lastMoveTime = RoundClock.Now()
		local reachRadius = if wpIdx < totalPoints then 3.2 else 2.6

		while distXZ(mRoot.Position, pt) > reachRadius or math.abs(mRoot.Position.Y - pt.Y) > 8.5 do
			if
				not _active
				or _state ~= expectedState
				or _combatLock
				or _listenPoseActive
				or Drive.matches(mRoot)
				or RoundClock.Now() - startTime > maxStepSeconds
				or (expectedHeardSeq ~= nil and _heardSeq ~= expectedHeardSeq)
			then
				return false
			end
			if RoundClock.Now() - lastMoveToAt >= 1.0 then
				hum:MoveTo(pt)
				lastMoveToAt = RoundClock.Now()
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

local function pickPatrolWaypoint(fromPos: Vector3, lastVisited: BasePart?): BasePart?
	if #_waypoints == 0 then
		return nil
	end
	if #_waypoints == 1 then
		return _waypoints[1]
	end
	local candidates: { BasePart } = {}
	for _, wp in ipairs(_waypoints) do
		if wp ~= lastVisited and distXZ(wp.Position, fromPos) > 16 then
			table.insert(candidates, wp)
		end
	end
	if #candidates == 0 then
		return _waypoints[math.random(1, #_waypoints)]
	end
	return candidates[math.random(1, #candidates)]
end

function ArchiveMonsterService.IsActive(): boolean
	return _active
end

function ArchiveMonsterService.GetState(): ArchiveMonsterState
	return _state
end

function ArchiveMonsterService.GetPosition(): Vector3?
	if _active and _monsterRoot ~= nil then
		return _monsterRoot.Position
	end
	return nil
end

function ArchiveMonsterService.ReportSound(origin: Vector3, radius: number, loud: boolean?)
	if not _active or _state == "Stunned" or _combatLock or _monsterRoot == nil then
		return
	end
	local d = distXZ(_monsterRoot.Position, origin)
	if loud ~= true and d > radius then
		return
	end
	local now = RoundClock.Now()
	if loud ~= true and now < _heardPriorityUntil and d > 18 then
		return
	end

	_heardPos = origin
	_heardAt = now
	_heardSeq += 1
	if loud == true then
		_heardPriorityUntil = now + 4.5
		setState("Hunt")
	elseif d <= 22 then
		setState("Hunt")
	else
		setState("Investigate")
	end
end

function ArchiveMonsterService.Stun(durationSeconds: number?)
	if not _active then
		return
	end
	local dur = durationSeconds or GameConfig.PETARD_STUN_DURATION
	setState("Stunned")
	_stunUntil = RoundClock.Now() + dur
	_heardPos = nil
	if _monsterHumanoid ~= nil then
		_monsterHumanoid.WalkSpeed = 0
	end
	setLocomotionTrack(nil)
	playActionTrack(if _isArchivist66 then "Stunned" else "Stun", 1.0)
	ArchiveMonsterService.Stunned:Fire()
end

function ArchiveMonsterService.ResetToFarWaypoint()
	local mModel = _monsterModel
	if mModel == nil or #_waypoints == 0 then
		return
	end
	_combatLock = false
	setState("Patrol")
	_heardPos = nil

	-- Ставим слепого монстра в северной части большого Архива, подальше от входа на юге (Z=84)
	local northRef = Vector3.new(620, 7, -80)
	local sorted = table.clone(_waypoints)
	table.sort(sorted, function(a: BasePart, b: BasePart): boolean
		return distXZ(a.Position, northRef) < distXZ(b.Position, northRef)
	end)
	_manualTurnSeq += 1
	local pool = math.max(1, math.min(8, #sorted))
	local chosen = sorted[math.random(1, pool)]
	local keepRotation = mModel:GetPivot().Rotation
	mModel:PivotTo(CFrame.new(chosen.Position + Vector3.new(0, 4.3, 0)) * keepRotation)
end

function ArchiveMonsterService.Activate(
	waypoints: { BasePart },
	targetFilter: ((Player) -> boolean)?,
	onPlayerKilled: ((Player) -> ())?
): boolean
	ArchiveMonsterService.Deactivate()

	local assets = ServerStorage:FindFirstChild("Assets")
	local rigFolder = if assets ~= nil then assets:FindFirstChild("MonsterRig") else nil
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
			"[ArchiveMonsterService] Нет модели монстра (ArchiveMonster) в MonsterRig"
		)
		return false
	end

	_isArchivist66 = template.Name == "Archivist66"
	local clone, hum, root = prepareRigFromTemplate(template)
	clone.Name = "ArchiveMonsterActive"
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
	_heardPos = nil
	_heardAt = 0
	_heardPriorityUntil = 0
	_heardSeq = 0
	_stunUntil = 0
	_lastAttackTime = 0
	_lastHissAt = 0
	_directMoveBlockedUntil = 0
	_faceTargetPos = nil
	_listenPoseActive = false
	_listenSeq += 1

	clone:SetAttribute("State", _state)
	pcall(function()
		root:SetNetworkOwner(nil)
	end)
	local defaultHip = clone:GetAttribute("DefaultHipHeight")
	if type(defaultHip) == "number" then
		hum.HipHeight = defaultHip
	end
	loadArchiveAnimations(clone, hum)
	setLocomotionTrack(if _isArchivist66 then nil else "Idle", 1.0)
	updateAcousticVisuals(false)
	if _isArchivist66 then
		hum.AutoRotate = false
		_activeTrove:Connect(RunService.Heartbeat, updateArchivistYaw)
	end

	ArchiveMonsterService.ResetToFarWaypoint()

	-- Цикл слуха, контакта и атак (без зрения)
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
					stopActionTrack(if _isArchivist66 then "Stunned" else "Stun")
					setState("Patrol")
				end
				continue
			end

			if _combatLock then
				continue
			end

			local now = RoundClock.Now()
			local bumpedPlayer, bumpedPos = findBumpedTarget()
			if bumpedPlayer ~= nil and bumpedPos ~= nil then
				_heardPos = bumpedPos
				_heardAt = now
				_heardSeq += 1
				setState("Hunt")
			else
				local audiblePlayer, audiblePos, audibleDist = findAudibleMovingTarget()
				if audiblePlayer ~= nil and audiblePos ~= nil then
					if now >= _heardPriorityUntil or audibleDist <= 20 then
						_heardPos = audiblePos
						_heardAt = now
						_heardSeq += 1
						if audibleDist <= 22 or _state == "Hunt" then
							setState("Hunt")
						else
							setState("Investigate")
						end
					end
				end
			end

			if Drive.allowAttack(mRoot) and now - _lastAttackTime >= ATTACK_COOLDOWN then
				local victim = findStrikeTargetInRange()
				if victim ~= nil then
					task.spawn(performInstakill, victim)
				end
			end
		end
	end))

	-- Цикл движения и проверки услышанной точки
	_activeTrove:Add(task.spawn(function()
		local lastVisitedWp: BasePart? = nil
		while _active do
			local humLoop = _monsterHumanoid
			local mRoot = _monsterRoot
			if humLoop == nil or mRoot == nil then
				RoundClock.Wait(0.25)
				continue
			end

			if _listenPoseActive then
				humLoop.WalkSpeed = 0
				humLoop:MoveTo(mRoot.Position)
				RoundClock.Wait(0.1)
			elseif _state == "Stunned" or _combatLock then
				humLoop.WalkSpeed = 0
				if _state ~= "Stunned" then
					setLocomotionTrack(nil)
				end
				RoundClock.Wait(0.15)
			elseif Drive.matches(mRoot) then
				local scale = math.clamp(
					(tonumber(Workspace:GetAttribute("Bal_Pressure")) or 1)
						* (tonumber(Workspace:GetAttribute("Bal_S3_MonsterSpeed")) or 1),
					0.45,
					2
				)
				local clip = Drive.walk(
					humLoop,
					ARCH_CFG.MonsterPatrolSpeed,
					ARCH_CFG.MonsterHuntSpeed,
					scale
				)
				setLocomotionTrack(
					clip,
					if clip == "Run"
						then runAnimSpeed("Hunt", humLoop.WalkSpeed)
						else walkAnimSpeed(humLoop.WalkSpeed)
				)
				RoundClock.Wait(0.05)
			elseif (_state == "Hunt" or _state == "Investigate") and _heardPos ~= nil then
				local goalSnap = _heardPos
				local seqSnap = _heardSeq
				local stateSnap = _state
				local pAttr = Workspace:GetAttribute("Bal_Pressure")
				local s3Attr = Workspace:GetAttribute("Bal_S3_MonsterSpeed")
				local spdScale = math.clamp(
					(if typeof(pAttr) == "number" then pAttr else 1.0)
						* (if typeof(s3Attr) == "number" then s3Attr else 1.0),
					0.45,
					2.0
				)
				local moveSpeed = (
					if stateSnap == "Hunt"
						then ARCH_CFG.MonsterHuntSpeed
						else ARCH_CFG.MonsterInvestigateSpeed
				) * spdScale
				humLoop.WalkSpeed = moveSpeed
				setLocomotionTrack("Run", runAnimSpeed(stateSnap, moveSpeed))

				local arrived = false
				if
					RoundClock.Now() >= _directMoveBlockedUntil
					and distXZ(mRoot.Position, goalSnap) <= 18
					and canWalkDirect(mRoot.Position, goalSnap)
				then
					humLoop:MoveTo(goalSnap)
					RoundClock.Wait(0.22)
					if distXZ(mRoot.Position, goalSnap) <= 4.2 then
						arrived = true
					end
				else
					arrived = moveAlongPath(goalSnap, 7.0, stateSnap, seqSnap)
				end

				if
					_active
					and not _combatLock
					and _state == stateSnap
					and _heardSeq == seqSnap
					and not Drive.matches(mRoot)
					and (arrived or RoundClock.Now() - _heardAt > 7.5)
				then
					-- Дошёл до места звука: прислушивается и возвращается в патруль, если тихо
					humLoop.WalkSpeed = 0
					humLoop:MoveTo(mRoot.Position)
					setLocomotionTrack(if _isArchivist66 then nil else "Idle", 1.0)
					local completed = false
					if _isArchivist66 and _monsterModel ~= nil then
						completed = runListenPose(_monsterModel, stateSnap, seqSnap, false)
					else
						local listenUntil = RoundClock.Now() + ARCHIVIST_LISTEN_DURATION
						while
							_active
							and RoundClock.Now() < listenUntil
							and _heardSeq == seqSnap
							and _state == stateSnap
							and not _combatLock
						do
							RoundClock.Wait(0.15)
						end
						completed = _active
							and _heardSeq == seqSnap
							and _state == stateSnap
							and not _combatLock
					end
					if
						completed
						and _active
						and _heardSeq == seqSnap
						and _state == stateSnap
						and not _combatLock
					then
						_heardPos = nil
						setState("Patrol")
					end
				end
			else
				local pAttr = Workspace:GetAttribute("Bal_Pressure")
				local s3Attr = Workspace:GetAttribute("Bal_S3_MonsterSpeed")
				local spdScale = math.clamp(
					(if typeof(pAttr) == "number" then pAttr else 1.0)
						* (if typeof(s3Attr) == "number" then s3Attr else 1.0),
					0.45,
					2.0
				)
				local patrolSpeed = ARCH_CFG.MonsterPatrolSpeed * spdScale
				humLoop.WalkSpeed = patrolSpeed
				setLocomotionTrack("Walk", walkAnimSpeed(patrolSpeed))
				local targetWp = pickPatrolWaypoint(mRoot.Position, lastVisitedWp)
				if targetWp ~= nil then
					lastVisitedWp = targetWp
					local reached = moveAlongPath(targetWp.Position, 9.0, "Patrol", nil)
					if reached and _active and _state == "Patrol" and not _combatLock then
						humLoop.WalkSpeed = 0
						setLocomotionTrack(if _isArchivist66 then nil else "Idle", 1.0)
						RoundClock.Wait(0.9)
					end
				else
					setLocomotionTrack(if _isArchivist66 then nil else "Idle", 1.0)
					RoundClock.Wait(0.8)
				end
			end
		end
	end))

	if _isArchivist66 then
		local modelRef = _monsterModel
		_activeTrove:Add(task.spawn(function()
			while _active and _monsterModel == modelRef do
				RoundClock.Wait(ARCHIVIST_LISTEN_INTERVAL)
				if not _active or _monsterModel ~= modelRef then
					break
				end
				local humLoop = _monsterHumanoid
				local mRoot = _monsterRoot
				if
					humLoop == nil
					or mRoot == nil
					or Drive.matches(mRoot)
					or _state ~= "Patrol"
					or _combatLock
					or _listenPoseActive
				then
					continue
				end
				local stateSnap = _state
				local seqSnap = _heardSeq
				local completed, heardPos = runListenPose(modelRef, stateSnap, seqSnap, true)
				if
					completed
					and heardPos ~= nil
					and _active
					and _monsterModel == modelRef
					and _state == stateSnap
					and not _combatLock
					and _heardSeq == seqSnap
				then
					-- Дослушал Locate до конца клипа 1.6 с и только потом переходит в рывок.
					_heardPos = heardPos
					_heardAt = RoundClock.Now()
					_heardSeq += 1
					setState("Hunt")
				end
			end
		end))
	end

	return true
end

function ArchiveMonsterService.Deactivate()
	stopListenPose()
	_listenPoseActive = false
	_listenSeq += 1
	_manualTurnSeq += 1
	_active = false
	_combatLock = false
	_isArchivist66 = false
	_faceTargetPos = nil
	_heardPos = nil
	_targetFilter = nil
	_onPlayerKilled = nil
	_animHandle = nil
	_monsterModel = nil
	_monsterHumanoid = nil
	_monsterRoot = nil
	Workspace:SetAttribute("ArchiveListenPulse", false)
	if _activeTrove ~= nil then
		_activeTrove:Clean()
		_activeTrove = nil
	end
end

function ArchiveMonsterService.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function ArchiveMonsterService.Start()
	_serviceTrove:Add(ArchiveMonsterService.Stunned)
end

function ArchiveMonsterService.Destroy()
	ArchiveMonsterService.Deactivate()
	_serviceTrove:Clean()
end

function ArchiveMonsterService.DriveStatus(): (string, number)
	local now = RoundClock.Now()
	if _state == "Stunned" then
		return "Stun", math.max(0, _stunUntil - now)
	end
	return if _combatLock then "Busy" else "Move",
		math.max(0, _lastAttackTime + ATTACK_COOLDOWN - now)
end

function ArchiveMonsterService.DriveRoot(): BasePart?
	return if _active then _monsterRoot else nil
end

return ArchiveMonsterService
