--!strict

local KeyframeSequenceProvider = game:GetService("KeyframeSequenceProvider")
local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local MinigameConfig = require(ReplicatedStorage.Shared.Config.MinigameConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Signal = require(ReplicatedStorage.Packages.Signal)
local Trove = require(ReplicatedStorage.Packages.Trove)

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
local RIG_CANDIDATES = { "ArchiveMonster", "CabinMonster", "StationWatcher" }

local _serviceTrove = Trove.new()
local _activeTrove: any = nil
local _initialized = false
local _active = false

local _state: ArchiveMonsterState = "Patrol"
local _combatLock = false
local _monsterModel: Model? = nil
local _monsterHumanoid: Humanoid? = nil
local _monsterRoot: BasePart? = nil
local _waypoints: { BasePart } = {}
local _targetFilter: ((Player) -> boolean)? = nil

local _heardPos: Vector3? = nil
local _heardAt = 0
local _heardPriorityUntil = 0
local _heardSeq = 0
local _stunUntil = 0
local _lastAttackTime = 0
local _directMoveBlockedUntil = 0
local _tracks: { [string]: AnimationTrack } = {}
local _activeLocomotion: string? = nil

local function loadArchiveAnimations(hum: Humanoid)
	table.clear(_tracks)
	_activeLocomotion = nil

	local animator = hum:FindFirstChildOfClass("Animator")
	if animator == nil then
		animator = Instance.new("Animator")
		animator.Parent = hum
	end

	local animFolder = ReplicatedStorage:FindFirstChild("CabinMonsterAnimations")
		or ReplicatedStorage:FindFirstChild("MonsterAnimations")
	if animFolder == nil then
		return
	end

	local specs = {
		{ Name = "Idle", Loop = true, Priority = Enum.AnimationPriority.Idle },
		{ Name = "Walk", Loop = true, Priority = Enum.AnimationPriority.Movement },
		{ Name = "Run", Loop = true, Priority = Enum.AnimationPriority.Movement },
		{ Name = "Attack", Loop = false, Priority = Enum.AnimationPriority.Action2 },
		{ Name = "Stun", Loop = true, Priority = Enum.AnimationPriority.Action3 },
	}

	for _, spec in ipairs(specs) do
		local kfs = animFolder:FindFirstChild(spec.Name)
		if kfs ~= nil and kfs:IsA("KeyframeSequence") then
			local okHash, hashId = pcall(function()
				return KeyframeSequenceProvider:RegisterKeyframeSequence(kfs :: KeyframeSequence)
			end)
			if okHash and type(hashId) == "string" and hashId ~= "" then
				local anim = Instance.new("Animation")
				anim.Name = "ArchiveAnim_" .. spec.Name
				anim.AnimationId = hashId
				local okLoad, track = pcall(function()
					return (animator :: Animator):LoadAnimation(anim)
				end)
				if okLoad and track ~= nil then
					track.Looped = spec.Loop
					track.Priority = spec.Priority
					_tracks[spec.Name] = track
				end
				anim:Destroy()
			end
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

local function stopActionTrack(trackName: string)
	local track = _tracks[trackName]
	if track ~= nil and track.IsPlaying then
		track:Stop(0.15)
	end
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

local function setState(nextState: ArchiveMonsterState)
	if _state == nextState then
		return
	end
	_state = nextState
	if _monsterModel ~= nil then
		_monsterModel:SetAttribute("State", nextState)
	end
	updateAcousticVisuals(nextState == "Investigate" or nextState == "Hunt")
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

local function facePositionXZ(mRoot: BasePart, targetPos: Vector3)
	local flatTarget = Vector3.new(targetPos.X, mRoot.Position.Y, targetPos.Z)
	if (flatTarget - mRoot.Position).Magnitude > 0.1 and _monsterModel ~= nil then
		_monsterModel:PivotTo(CFrame.lookAt(mRoot.Position, flatTarget))
	end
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
			if d <= bestDist and dy <= 6.5 then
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
	playActionTrack("Attack", 1.25)

	task.wait(0.32)

	if _active and _state == "Attacking" and isPlayerTargetable(target) then
		local curChar = target.Character
		local curRoot = if curChar ~= nil then curChar:FindFirstChild("HumanoidRootPart") else nil
		local curHum = if curChar ~= nil then curChar:FindFirstChildOfClass("Humanoid") else nil
		if curRoot ~= nil and curRoot:IsA("BasePart") and curHum ~= nil then
			local dist = (curRoot.Position - mRoot.Position).Magnitude
			if dist <= GameConfig.MONSTER_ATTACK_RANGE + 3.0 then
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

	task.wait(0.75)

	_combatLock = false
	if _state == "Attacking" then
		_heardPos = nil
		setState("Patrol")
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
	playActionTrack("Attack", 0.85)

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

	local impactAt = os.clock() + GameConfig.MONSTER_FINISHER_IMPACT_DELAY
	while os.clock() < impactAt do
		if
			not _active
			or _state == "Stunned"
			or target.Parent == nil
			or target.Character ~= char
		then
			break
		end
		task.wait(0.05)
	end

	if tRoot.Parent ~= nil then
		tRoot.Anchored = false
	end

	if _active and _state == "Finisher" and target.Parent ~= nil and target.Character == char then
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
	elseif tHum.Parent ~= nil and not ReviveService.IsDowned(target) then
		local speedMult = target:GetAttribute("SpeedMultiplier")
		local mult = if typeof(speedMult) == "number" then speedMult else 1
		tHum.WalkSpeed = ARCH_CFG.NormalWalkSpeed * mult
		tHum.JumpPower = 50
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

	-- Поддержка сырой модели из Tripo AI: оборачиваем в HumanoidRootPart + Humanoid
	local _, bboxSize = clone:GetBoundingBox()
	local rootPart = Instance.new("Part")
	rootPart.Name = "HumanoidRootPart"
	rootPart.Size = Vector3.new(2.4, 5.6, 2.4)
	rootPart.Transparency = 1
	rootPart.CanCollide = true
	rootPart.Anchored = false
	rootPart.CFrame = clone:GetPivot()
	rootPart.Parent = clone
	clone.PrimaryPart = rootPart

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

local function recoverFromStuck(hum: Humanoid, mRoot: BasePart, avoidGoalPos: Vector3?)
	_directMoveBlockedUntil = os.clock() + DIRECT_BLOCK_AFTER_STUCK
	local startPos = mRoot.Position
	local escapePos = findFreeNearbyFloorPos(startPos, 4.5, 9.5)
	if escapePos == nil then
		return
	end

	hum:MoveTo(escapePos)
	task.wait(0.22)

	if not _active or _state == "Stunned" or _combatLock or mRoot.Parent == nil then
		return
	end

	if distXZ(mRoot.Position, startPos) < 0.75 and _monsterModel ~= nil then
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
	if #points == 0 then
		if distXZ(mRoot.Position, destination) <= 3.5 then
			return true
		end
		recoverFromStuck(hum, mRoot, destination)
		task.wait(0.2)
		return false
	end

	local startTime = os.clock()
	local totalPoints = #points
	for wpIdx, pt in ipairs(points) do
		if
			not _active
			or _state ~= expectedState
			or _combatLock
			or os.clock() - startTime > maxStepSeconds
			or (expectedHeardSeq ~= nil and _heardSeq ~= expectedHeardSeq)
		then
			return false
		end
		hum:MoveTo(pt)
		local lastMoveToAt = os.clock()
		local lastPos = mRoot.Position
		local lastMoveTime = os.clock()
		local reachRadius = if wpIdx < totalPoints then 3.2 else 2.6

		while distXZ(mRoot.Position, pt) > reachRadius or math.abs(mRoot.Position.Y - pt.Y) > 8.5 do
			if
				not _active
				or _state ~= expectedState
				or _combatLock
				or os.clock() - startTime > maxStepSeconds
				or (expectedHeardSeq ~= nil and _heardSeq ~= expectedHeardSeq)
			then
				return false
			end
			if os.clock() - lastMoveToAt >= 1.0 then
				hum:MoveTo(pt)
				lastMoveToAt = os.clock()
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
	local now = os.clock()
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
	_stunUntil = os.clock() + dur
	_heardPos = nil
	if _monsterHumanoid ~= nil then
		_monsterHumanoid.WalkSpeed = 0
	end
	setLocomotionTrack(nil)
	playActionTrack("Stun", 1.0)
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
	local pool = math.max(1, math.min(8, #sorted))
	local chosen = sorted[math.random(1, pool)]
	mModel:PivotTo(CFrame.new(chosen.Position + Vector3.new(0, 4.3, 0)))
end

function ArchiveMonsterService.Activate(
	waypoints: { BasePart },
	targetFilter: ((Player) -> boolean)?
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

	local clone, hum, root = prepareRigFromTemplate(template)
	clone.Name = "ArchiveMonsterActive"
	clone.Parent = Workspace

	_activeTrove = Trove.new()
	_activeTrove:Add(clone)

	_active = true
	_state = "Patrol"
	_combatLock = false
	_monsterModel = clone
	_monsterHumanoid = hum
	_monsterRoot = root
	_waypoints = waypoints
	_targetFilter = targetFilter
	_heardPos = nil
	_heardAt = 0
	_heardPriorityUntil = 0
	_heardSeq = 0
	_stunUntil = 0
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
	loadArchiveAnimations(hum)
	setLocomotionTrack("Idle", 1.0)
	updateAcousticVisuals(false)

	ArchiveMonsterService.ResetToFarWaypoint()

	-- Цикл слуха, контакта и атак (без зрения)
	_activeTrove:Add(task.spawn(function()
		while _active do
			task.wait(0.18)
			if not _active then
				break
			end
			local mRoot = _monsterRoot
			if mRoot == nil then
				continue
			end

			if _state == "Stunned" then
				if os.clock() >= _stunUntil then
					stopActionTrack("Stun")
					setState("Patrol")
				end
				continue
			end

			if _combatLock then
				continue
			end

			local now = os.clock()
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

			if now - _lastAttackTime >= ATTACK_COOLDOWN then
				local victim = findStrikeTargetInRange()
				if victim ~= nil then
					local vChar = victim.Character
					local vHum = if vChar ~= nil
						then vChar:FindFirstChildOfClass("Humanoid")
						else nil
					if vHum ~= nil then
						if vHum.Health <= GameConfig.MONSTER_FINISHER_HP_THRESHOLD then
							task.spawn(performFinisher, victim)
						else
							task.spawn(performRegularAttack, victim)
						end
					end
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
				task.wait(0.25)
				continue
			end

			if _state == "Stunned" or _combatLock then
				humLoop.WalkSpeed = 0
				if _state ~= "Stunned" then
					setLocomotionTrack(nil)
				end
				task.wait(0.15)
			elseif (_state == "Hunt" or _state == "Investigate") and _heardPos ~= nil then
				local goalSnap = _heardPos
				local seqSnap = _heardSeq
				local stateSnap = _state
				humLoop.WalkSpeed = if stateSnap == "Hunt"
					then ARCH_CFG.MonsterHuntSpeed
					else ARCH_CFG.MonsterInvestigateSpeed
				setLocomotionTrack("Run", if stateSnap == "Hunt" then 1.25 else 1.05)

				local arrived = false
				if
					os.clock() >= _directMoveBlockedUntil
					and distXZ(mRoot.Position, goalSnap) <= 18
					and canWalkDirect(mRoot.Position, goalSnap)
				then
					humLoop:MoveTo(goalSnap)
					task.wait(0.22)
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
					and (arrived or os.clock() - _heardAt > 7.5)
				then
					-- Дошёл до места звука: прислушивается и возвращается в патруль, если тихо
					humLoop.WalkSpeed = 0
					humLoop:MoveTo(mRoot.Position)
					setLocomotionTrack("Idle", 1.0)
					local listenUntil = os.clock() + 1.8
					while
						_active
						and os.clock() < listenUntil
						and _heardSeq == seqSnap
						and _state == stateSnap
						and not _combatLock
					do
						task.wait(0.15)
					end
					if
						_active
						and _heardSeq == seqSnap
						and _state == stateSnap
						and not _combatLock
					then
						_heardPos = nil
						setState("Patrol")
					end
				end
			else
				humLoop.WalkSpeed = ARCH_CFG.MonsterPatrolSpeed
				setLocomotionTrack("Walk", 0.95)
				local targetWp = pickPatrolWaypoint(mRoot.Position, lastVisitedWp)
				if targetWp ~= nil then
					lastVisitedWp = targetWp
					local reached = moveAlongPath(targetWp.Position, 9.0, "Patrol", nil)
					if reached and _active and _state == "Patrol" and not _combatLock then
						humLoop.WalkSpeed = 0
						setLocomotionTrack("Idle", 1.0)
						task.wait(0.9)
					end
				else
					setLocomotionTrack("Idle", 1.0)
					task.wait(0.8)
				end
			end
		end
	end))

	return true
end

function ArchiveMonsterService.Deactivate()
	_active = false
	_combatLock = false
	_heardPos = nil
	_targetFilter = nil
	_activeLocomotion = nil
	table.clear(_tracks)
	_monsterModel = nil
	_monsterHumanoid = nil
	_monsterRoot = nil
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

return ArchiveMonsterService
