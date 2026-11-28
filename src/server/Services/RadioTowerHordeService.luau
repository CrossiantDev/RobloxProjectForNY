--!strict

local KeyframeSequenceProvider = game:GetService("KeyframeSequenceProvider")
local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Trove = require(ReplicatedStorage.Packages.Trove)

local RagdollService = require(script.Parent.RagdollService)
local ReviveService = require(script.Parent.ReviveService)

export type MonsterArchetype = "StationWatcher" | "CabinMonster" | "ArchiveMonster"

type HordeAgent = {
	Id: number,
	Archetype: MonsterArchetype,
	Model: Model,
	Humanoid: Humanoid,
	Root: BasePart,
	BaseSpeed: number,
	Tracks: { [string]: AnimationTrack },
	ActiveLoco: string?,
	CombatLock: boolean,
	StunUntil: number,
	LastAttackAt: number,
	LastPos: Vector3,
	StuckSince: number,
	NextPathAt: number,
	CachedWaypoints: { Vector3 }?,
	WpIndex: number,
}

local RadioTowerHordeService = {}

local ARCHETYPE_SPECS: {
	[MonsterArchetype]: {
		AnimFolder: string,
		Speed: number,
		AttackTrack: string,
		HasIdle: boolean,
		HasStun: boolean,
	},
} =
	{
		StationWatcher = {
			AnimFolder = "MonsterAnimations",
			Speed = 12.6,
			AttackTrack = "Attack",
			HasIdle = false,
			HasStun = false,
		},
		CabinMonster = {
			AnimFolder = "CabinMonsterAnimations",
			Speed = 14.2,
			AttackTrack = "Attack",
			HasIdle = true,
			HasStun = true,
		},
		ArchiveMonster = {
			AnimFolder = "ArchiveMonsterAnimations",
			Speed = 13.6,
			AttackTrack = "Kill",
			HasIdle = true,
			HasStun = true,
		},
	}

local ARCHETYPE_ORDER: { MonsterArchetype } = {
	"StationWatcher",
	"CabinMonster",
	"ArchiveMonster",
}

local _serviceTrove = Trove.new()
local _activeTrove: any = nil
local _initialized = false
local _active = false

local _agents: { HordeAgent } = {}
local _nextAgentId = 0
local _spawnIndex = 0
local _targetFilter: ((Player) -> boolean)? = nil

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

local function broadcastCombat(payload: { [string]: any })
	local evt = RemoteNames.GetEvent(RemoteNames.Events.MonsterCombatEvent)
	if evt ~= nil then
		evt:FireAllClients(payload)
	end
end

local function loadAgentAnimations(agent: HordeAgent, folderName: string)
	local hum = agent.Humanoid
	local animator = hum:FindFirstChildOfClass("Animator")
	if animator == nil then
		animator = Instance.new("Animator")
		animator.Parent = hum
	end

	local animFolder = ReplicatedStorage:FindFirstChild(folderName)
	if animFolder == nil then
		return
	end

	local specs = {
		{ Name = "Idle", Loop = true, Priority = Enum.AnimationPriority.Idle },
		{ Name = "Walk", Loop = true, Priority = Enum.AnimationPriority.Movement },
		{ Name = "Run", Loop = true, Priority = Enum.AnimationPriority.Movement },
		{ Name = "Attack", Loop = false, Priority = Enum.AnimationPriority.Action2 },
		{ Name = "Kill", Loop = false, Priority = Enum.AnimationPriority.Action3 },
		{ Name = "Finisher", Loop = false, Priority = Enum.AnimationPriority.Action3 },
		{ Name = "Stun", Loop = true, Priority = Enum.AnimationPriority.Action4 },
	}

	for _, spec in ipairs(specs) do
		local entry = animFolder:FindFirstChild(spec.Name)
		if entry ~= nil and entry:IsA("Animation") and entry.AnimationId ~= "" then
			local okLoad, track = pcall(function()
				return (animator :: Animator):LoadAnimation(entry :: Animation)
			end)
			if okLoad and track ~= nil then
				track.Looped = spec.Loop
				track.Priority = spec.Priority
				agent.Tracks[spec.Name] = track
			end
		elseif entry ~= nil and entry:IsA("KeyframeSequence") then
			local okHash, hashId = pcall(function()
				return KeyframeSequenceProvider:RegisterKeyframeSequence(entry :: KeyframeSequence)
			end)
			if okHash and type(hashId) == "string" and hashId ~= "" then
				local anim = Instance.new("Animation")
				anim.Name = "RTAnim_" .. spec.Name
				anim.AnimationId = hashId
				local okLoad, track = pcall(function()
					return (animator :: Animator):LoadAnimation(anim)
				end)
				if okLoad and track ~= nil then
					track.Looped = spec.Loop
					track.Priority = spec.Priority
					agent.Tracks[spec.Name] = track
				end
				anim:Destroy()
			end
		end
	end
end

local function setAgentLoco(agent: HordeAgent, trackName: string?, speed: number?)
	if agent.ActiveLoco == trackName then
		if trackName ~= nil and speed ~= nil and agent.Tracks[trackName] ~= nil then
			agent.Tracks[trackName]:AdjustSpeed(speed)
		end
		return
	end
	if agent.ActiveLoco ~= nil and agent.Tracks[agent.ActiveLoco] ~= nil then
		agent.Tracks[agent.ActiveLoco]:Stop(0.18)
	end
	agent.ActiveLoco = trackName
	if trackName ~= nil and agent.Tracks[trackName] ~= nil then
		local tr = agent.Tracks[trackName]
		tr:Play(0.18)
		if speed ~= nil then
			tr:AdjustSpeed(speed)
		end
	end
end

local function playAgentAction(agent: HordeAgent, trackName: string, speed: number?)
	local tr = agent.Tracks[trackName] or agent.Tracks.Attack
	if tr ~= nil then
		tr:Play(0.1)
		if speed ~= nil then
			tr:AdjustSpeed(speed)
		end
	end
end

local function stopAgentAction(agent: HordeAgent, trackName: string)
	local tr = agent.Tracks[trackName]
	if tr ~= nil and tr.IsPlaying then
		tr:Stop(0.15)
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
	local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
	local hum = if char ~= nil then char:FindFirstChildOfClass("Humanoid") else nil
	if root == nil or not root:IsA("BasePart") or hum == nil or hum.Health <= 0 then
		return false
	end
	return true
end

local function findNearestTarget(fromPos: Vector3): (Player?, BasePart?)
	local bestP: Player? = nil
	local bestR: BasePart? = nil
	local bestDist = math.huge
	for _, p in ipairs(Players:GetPlayers()) do
		if isPlayerTargetable(p) then
			local char = p.Character :: Model
			local root = char:FindFirstChild("HumanoidRootPart") :: BasePart
			local d = (root.Position - fromPos).Magnitude
			if d < bestDist then
				bestDist = d
				bestP = p
				bestR = root
			end
		end
	end
	return bestP, bestR
end

local function canWalkDirect(agent: HordeAgent, targetPos: Vector3): boolean
	local origin = agent.Root.Position
	local direction = targetPos - origin
	if direction.Magnitude > 140 then
		return false
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	local excludes: { Instance } = { agent.Model }
	local zones = Workspace:FindFirstChild("Zones")
	if zones ~= nil then
		table.insert(excludes, zones)
	end
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Character ~= nil then
			table.insert(excludes, p.Character)
		end
	end
	params.FilterDescendantsInstances = excludes

	local flat = Vector3.new(direction.X, 0, direction.Z)
	local right = if flat.Magnitude > 0.05
		then flat.Unit:Cross(Vector3.yAxis).Unit
		else Vector3.xAxis
	for _, offset in ipairs({ Vector3.zero, right * 1.4, -right * 1.4 }) do
		if
			Workspace:Raycast(origin + offset + Vector3.new(0, 0.5, 0), direction, params) ~= nil
		then
			return false
		end
	end
	return true
end

local function performAgentAttack(agent: HordeAgent, target: Player)
	local mRoot = agent.Root
	local hum = agent.Humanoid
	local char = target.Character
	local tRoot = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
	local tHum = if char ~= nil then char:FindFirstChildOfClass("Humanoid") else nil
	if tRoot == nil or not tRoot:IsA("BasePart") or tHum == nil then
		return
	end

	agent.CombatLock = true
	agent.LastAttackAt = os.clock()
	hum.WalkSpeed = 0
	hum:MoveTo(mRoot.Position)
	setAgentLoco(agent, nil)

	local flatTarget = Vector3.new(tRoot.Position.X, mRoot.Position.Y, tRoot.Position.Z)
	if (flatTarget - mRoot.Position).Magnitude > 0.1 then
		agent.Model:PivotTo(CFrame.lookAt(mRoot.Position, flatTarget))
	end

	local spec = ARCHETYPE_SPECS[agent.Archetype]
	playAgentAction(agent, spec.AttackTrack, 1.2)

	task.wait(0.32)

	if
		_active
		and agent.Model.Parent ~= nil
		and os.clock() >= agent.StunUntil
		and isPlayerTargetable(target)
	then
		local curChar = target.Character
		local curRoot = if curChar ~= nil then curChar:FindFirstChild("HumanoidRootPart") else nil
		local curHum = if curChar ~= nil then curChar:FindFirstChildOfClass("Humanoid") else nil
		if curRoot ~= nil and curRoot:IsA("BasePart") and curHum ~= nil then
			local dist = (curRoot.Position - mRoot.Position).Magnitude
			if dist <= GameConfig.MONSTER_ATTACK_RANGE + 3.0 then
				-- Все три типа монстров на 4-м этапе бьют единым уроном с падением в обморожение и возможностью подъёма
				local dir = computeHorizontalDir(mRoot.Position, curRoot.Position)
				local knockbackVel = dir * GameConfig.MONSTER_KNOCKBACK_SPEED
					+ Vector3.new(0, GameConfig.MONSTER_KNOCKBACK_UP, 0)

				if curHum.Health <= GameConfig.MONSTER_FINISHER_HP_THRESHOLD then
					curHum.Health = 1
					RagdollService.ApplyKnockbackRagdoll(target, knockbackVel, nil, true)
					ReviveService.DownPlayer(target)
					broadcastCombat({
						Kind = "FinisherImpact",
						TargetUserId = target.UserId,
						AttackerPos = mRoot.Position,
						KnockbackVelocity = knockbackVel,
					})
				else
					local newHealth = math.max(1, curHum.Health - GameConfig.MONSTER_ATTACK_DAMAGE)
					curHum.Health = newHealth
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
	end

	task.wait(0.65)
	agent.CombatLock = false
end

function RadioTowerHordeService.IsActive(): boolean
	return _active
end

function RadioTowerHordeService.GetAliveCount(): number
	local n = 0
	for _, agent in ipairs(_agents) do
		if agent.Model.Parent ~= nil then
			n += 1
		end
	end
	return n
end

function RadioTowerHordeService.GetNearestMonsterPosition(fromPos: Vector3): Vector3?
	if not _active then
		return nil
	end
	local bestPos: Vector3? = nil
	local bestDist = math.huge
	for _, agent in ipairs(_agents) do
		if agent.Model.Parent ~= nil then
			local d = (agent.Root.Position - fromPos).Magnitude
			if d < bestDist then
				bestDist = d
				bestPos = agent.Root.Position
			end
		end
	end
	return bestPos
end

function RadioTowerHordeService.StunInRange(
	center: Vector3,
	radius: number,
	durationSeconds: number,
	pushOutSpeed: number?
): { Vector3 }
	local hitPositions: { Vector3 } = {}
	if not _active then
		return hitPositions
	end

	local now = os.clock()
	for _, agent in ipairs(_agents) do
		if agent.Model.Parent ~= nil then
			local mPos = agent.Root.Position
			if distXZ(mPos, center) <= radius then
				agent.StunUntil = math.max(agent.StunUntil, now + durationSeconds)
				agent.CombatLock = false
				agent.Humanoid.WalkSpeed = 0
				agent.Humanoid:MoveTo(mPos)
				setAgentLoco(agent, nil)
				if agent.Tracks.Stun ~= nil then
					playAgentAction(agent, "Stun", 1.0)
				end
				if pushOutSpeed ~= nil and pushOutSpeed > 0 then
					local dir = computeHorizontalDir(center, mPos)
					agent.Root.AssemblyLinearVelocity = dir * pushOutSpeed + Vector3.new(0, 14, 0)
				end
				table.insert(hitPositions, mPos)
			end
		end
	end
	return hitPositions
end

function RadioTowerHordeService.DespawnAll()
	for _, agent in ipairs(_agents) do
		if agent.Model.Parent ~= nil then
			agent.Model:Destroy()
		end
	end
	table.clear(_agents)
end

function RadioTowerHordeService.SpawnWaveMember(
	spawnPos: Vector3,
	archetype: MonsterArchetype?
): boolean
	if not _active then
		return false
	end

	local assets = ServerStorage:FindFirstChild("Assets")
	local rigFolder = if assets ~= nil then assets:FindFirstChild("MonsterRig") else nil
	if rigFolder == nil then
		return false
	end

	local chosenType: MonsterArchetype = archetype
		or ARCHETYPE_ORDER[(_spawnIndex % #ARCHETYPE_ORDER) + 1]
	_spawnIndex += 1

	local template = rigFolder:FindFirstChild(chosenType)
	if template == nil or not template:IsA("Model") then
		template = rigFolder:FindFirstChild("CabinMonster")
			or rigFolder:FindFirstChild("StationWatcher")
	end
	if template == nil or not template:IsA("Model") then
		return false
	end

	local clone = template:Clone()
	local hum = clone:FindFirstChildOfClass("Humanoid")
	local root = clone:FindFirstChild("HumanoidRootPart")
	if hum == nil or root == nil or not root:IsA("BasePart") then
		clone:Destroy()
		return false
	end

	clone.PrimaryPart = root
	_nextAgentId += 1
	clone.Name = string.format("RTHorde_%s_%d", chosenType, _nextAgentId)

	for _, desc in ipairs(clone:GetDescendants()) do
		if desc:IsA("LuaSourceContainer") then
			desc:Destroy()
		elseif desc:IsA("BasePart") then
			desc.Anchored = false
			if desc == root then
				desc.CanCollide = true
				desc.Massless = false
			else
				desc.CanCollide = false
				desc.Massless = true
			end
		end
	end

	local defaultHip = clone:GetAttribute("DefaultHipHeight")
	if type(defaultHip) == "number" then
		hum.HipHeight = defaultHip
	end

	clone:PivotTo(CFrame.new(spawnPos + Vector3.new(0, 4.2, 0)))
	clone.Parent = Workspace
	pcall(function()
		root:SetNetworkOwner(nil)
	end)

	if _activeTrove ~= nil then
		_activeTrove:Add(clone)
	end

	local spec = ARCHETYPE_SPECS[chosenType]
	local agent: HordeAgent = {
		Id = _nextAgentId,
		Archetype = chosenType,
		Model = clone,
		Humanoid = hum,
		Root = root,
		BaseSpeed = spec.Speed,
		Tracks = {},
		ActiveLoco = nil,
		CombatLock = false,
		StunUntil = 0,
		LastAttackAt = 0,
		LastPos = root.Position,
		StuckSince = os.clock(),
		NextPathAt = 0,
		CachedWaypoints = nil,
		WpIndex = 1,
	}
	loadAgentAnimations(agent, spec.AnimFolder)
	setAgentLoco(agent, "Run", 1.1)
	table.insert(_agents, agent)
	return true
end

function RadioTowerHordeService.Activate(targetFilter: ((Player) -> boolean)?): boolean
	RadioTowerHordeService.Deactivate()

	_activeTrove = Trove.new()
	_active = true
	_targetFilter = targetFilter
	_nextAgentId = 0
	_spawnIndex = 0
	table.clear(_agents)

	-- Общий ИИ-цикл всей орды
	_activeTrove:Add(task.spawn(function()
		while _active do
			task.wait(0.2)
			if not _active then
				break
			end
			local now = os.clock()

			for idx = #_agents, 1, -1 do
				local agent = _agents[idx]
				if agent.Model.Parent == nil or agent.Root.Parent == nil then
					table.remove(_agents, idx)
					continue
				end

				if now < agent.StunUntil then
					agent.Humanoid.WalkSpeed = 0
					agent.Humanoid:MoveTo(agent.Root.Position)
					setAgentLoco(agent, nil)
					continue
				else
					stopAgentAction(agent, "Stun")
				end

				if agent.CombatLock then
					agent.Humanoid.WalkSpeed = 0
					continue
				end

				local target, tRoot = findNearestTarget(agent.Root.Position)
				if target == nil or tRoot == nil then
					agent.Humanoid.WalkSpeed = 0
					setAgentLoco(
						agent,
						if ARCHETYPE_SPECS[agent.Archetype].HasIdle then "Idle" else nil
					)
					continue
				end

				local mPos = agent.Root.Position
				local dTarget = (tRoot.Position - mPos).Magnitude
				if
					dTarget <= GameConfig.MONSTER_ATTACK_RANGE
					and math.abs(tRoot.Position.Y - mPos.Y) <= 7.0
					and now - agent.LastAttackAt >= 2.2
				then
					task.spawn(performAgentAttack, agent, target)
					continue
				end

				agent.Humanoid.WalkSpeed = agent.BaseSpeed
				setAgentLoco(agent, "Run", 1.15)

				if canWalkDirect(agent, tRoot.Position) then
					agent.CachedWaypoints = nil
					agent.Humanoid:MoveTo(tRoot.Position)
				else
					if agent.CachedWaypoints == nil or now >= agent.NextPathAt then
						agent.NextPathAt = now + 1.0
						local path = PathfindingService:CreatePath({
							AgentRadius = 2.2,
							AgentHeight = 9.5,
							AgentCanJump = false,
							WaypointSpacing = 6,
						})
						local ok = pcall(function()
							path:ComputeAsync(mPos, tRoot.Position)
						end)
						if ok and path.Status == Enum.PathStatus.Success then
							local rawWps = path:GetWaypoints()
							local pts: { Vector3 } = {}
							for w = 2, #rawWps do
								table.insert(pts, rawWps[w].Position)
							end
							if #pts > 0 then
								agent.CachedWaypoints = pts
								agent.WpIndex = 1
							end
						end
					end

					local wps = agent.CachedWaypoints
					if wps ~= nil and agent.WpIndex <= #wps then
						local wp = wps[agent.WpIndex]
						agent.Humanoid:MoveTo(wp)
						if distXZ(mPos, wp) <= 4.0 then
							agent.WpIndex += 1
						end
					else
						agent.Humanoid:MoveTo(tRoot.Position)
					end
				end

				-- Защита от застревания
				if distXZ(mPos, agent.LastPos) > 0.8 then
					agent.LastPos = mPos
					agent.StuckSince = now
				elseif now - agent.StuckSince > 1.8 then
					agent.StuckSince = now
					agent.CachedWaypoints = nil
					local dir = computeHorizontalDir(mPos, tRoot.Position)
					local side = Vector3.new(-dir.Z, 0, dir.X)
						* (if math.random() < 0.5 then 4 else -4)
					agent.Model:PivotTo(CFrame.new(mPos + side + Vector3.new(0, 1.5, 0)))
				end
			end
		end
	end))

	return true
end

function RadioTowerHordeService.Deactivate()
	_active = false
	_targetFilter = nil
	RadioTowerHordeService.DespawnAll()
	if _activeTrove ~= nil then
		_activeTrove:Clean()
		_activeTrove = nil
	end
end

function RadioTowerHordeService.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function RadioTowerHordeService.Start() end

function RadioTowerHordeService.Destroy()
	RadioTowerHordeService.Deactivate()
	_serviceTrove:Clean()
end

return RadioTowerHordeService
