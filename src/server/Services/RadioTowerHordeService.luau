--!strict

local RoundClock = require(script.Parent.Parent.Util.RoundClock)
local CombatGeometry = require(script.Parent.Parent.Util.CombatGeometry)

local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Tuning = require(ReplicatedStorage.Shared.Config.RadioTowerTuning)

local MonsterAnimHelper = require(script.Parent.Parent.Util.MonsterAnimHelper)
local ReviveService = require(script.Parent.ReviveService)

export type MonsterArchetype = "StationWatcher" | "CabinMonster" | "ArchiveMonster"

export type SabotageTarget = {
	Kind: "Wire" | "Antenna",
	Id: string,
	Pos: Vector3,
	Part: BasePart,
}

export type HordeHooks = {
	IsSolo: (() -> boolean)?,
	TargetFilter: ((Player) -> boolean)?,
	GetCartCFrame: (() -> CFrame?)?,
	GetSabotageTarget: ((fromPos: Vector3) -> SabotageTarget?)?,
	OnWireCut: ((socketId: string) -> ())?,
	OnAntennaDetuned: ((antennaId: string) -> ())?,
	OnMonsterKilled: ((pos: Vector3) -> ())?,
	OnWatcherFrozen: (() -> ())?,
	OnPlayerDamaged: ((player: Player, damage: number) -> ())?,
}

type HordeAgent = {
	Id: number,
	Archetype: MonsterArchetype,
	Model: Model,
	Humanoid: Humanoid,
	Root: BasePart,
	Health: number,
	MaxHealth: number,
	BaseSpeed: number,
	AnimHandle: MonsterAnimHelper.AnimHandle?,
	Telegraph: Highlight?,
	StunUntil: number,
	LastAttackAt: number,
	-- CabinMonster dash state
	DashState: "Chase" | "Windup" | "Dash" | "Recover",
	DashStateUntil: number,
	DashAimLocked: boolean,
	DashDir: Vector3,
	DashCooldownUntil: number,
	DashHitPlayers: { [Player]: boolean },
	DashParams: RaycastParams?,
	-- ArchiveMonster sabotage state
	SabotageId: string?,
	SabotageKind: ("Wire" | "Antenna")?,
	SabotageProgress: number,
	SabotageDamageTaken: number,
	-- Pathfinding & stuck recovery
	LastPos: Vector3,
	StuckSince: number,
	NextPathAt: number,
	PathTrove: any,
	PathPending: boolean,
	CachedWaypoints: { { Pos: Vector3, Jump: boolean } }?,
	WpIndex: number,
	StuckStrikes: number,
}

local RadioTowerHordeService = {}

local ARCHETYPE_ANIM: {
	[MonsterArchetype]: {
		AnimFolder: string,
		AttackTrack: string,
		HasIdle: boolean,
		HasStun: boolean,
	},
} =
	{
		StationWatcher = {
			AnimFolder = "MonsterAnimations",
			AttackTrack = "Attack",
			HasIdle = false,
			HasStun = false,
		},
		CabinMonster = {
			AnimFolder = "CabinMonsterAnimations",
			AttackTrack = "Attack",
			HasIdle = true,
			HasStun = true,
		},
		ArchiveMonster = {
			AnimFolder = "ArchiveMonsterAnimations",
			AttackTrack = "Kill",
			HasIdle = true,
			HasStun = true,
		},
	}

local _serviceTrove = Trove.new()
local _activeTrove: any = nil
local _initialized = false
local _active = false

local _agents: { HordeAgent } = {}
local _nextAgentId = 0
local _hooks: HordeHooks = {}
local _nextSoloHit = 0

local function distXZ(a: Vector3, b: Vector3): number
	local dx = a.X - b.X
	local dz = a.Z - b.Z
	return math.sqrt(dx * dx + dz * dz)
end

local function computeHorizontalDir(fromPos: Vector3, toPos: Vector3): Vector3
	local flat = Vector3.new(toPos.X - fromPos.X, 0, toPos.Z - fromPos.Z)
	if flat.Magnitude < 0.05 then
		return Vector3.new(0, 0, 1)
	end
	return flat.Unit
end

local function getSpeedScale(): number
	local pAttr = Workspace:GetAttribute("Bal_Pressure")
	local s4Attr = Workspace:GetAttribute("Bal_S4_HordeSpeed")
	local p = if typeof(pAttr) == "number" then pAttr else 1.0
	local s4 = if typeof(s4Attr) == "number" then s4Attr else 1.0
	return math.clamp(p * s4, 0.45, 2.0)
end

local function broadcastCombat(payload: { [string]: any })
	local evt = RemoteNames.GetEvent(RemoteNames.Events.MonsterCombatEvent)
	if evt ~= nil then
		evt:FireAllClients(payload)
	end
end

local function loadAgentAnimations(agent: HordeAgent, folderName: string)
	agent.AnimHandle = MonsterAnimHelper.Create(agent.Model, agent.Humanoid, folderName, {
		{ Name = "Idle", Loop = true, Priority = Enum.AnimationPriority.Idle },
		{ Name = "Walk", Loop = true, Priority = Enum.AnimationPriority.Movement },
		{ Name = "Run", Loop = true, Priority = Enum.AnimationPriority.Movement },
		{ Name = "Attack", Loop = false, Priority = Enum.AnimationPriority.Action2 },
		{ Name = "Kill", Loop = false, Priority = Enum.AnimationPriority.Action3 },
		{ Name = "Stun", Loop = true, Priority = Enum.AnimationPriority.Action4 },
	})
end

local function setAgentLoco(agent: HordeAgent, track: string?, speed: number?)
	if agent.AnimHandle == nil then
		return
	end
	agent.AnimHandle:SetLocomotion(track, speed or 1.0)
end

local function playAgentAction(agent: HordeAgent, track: string, speed: number?)
	if agent.AnimHandle ~= nil then
		agent.AnimHandle:PlayAction(track, speed or 1.0)
	end
end

local function isTargetable(player: Player): boolean
	if player.Parent ~= Players or player:GetAttribute("IsSpectatorHost") == true then
		return false
	end
	if _hooks.TargetFilter ~= nil and not _hooks.TargetFilter(player) then
		return false
	end
	if
		ReviveService.IsDowned(player)
		or ReviveService.IsImmune(player)
		or player:GetAttribute("IsHiding") == true
	then
		return false
	end
	local char = player.Character
	if char == nil then
		return false
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local root = char:FindFirstChild("HumanoidRootPart")
	return hum ~= nil and hum.Health > 0 and root ~= nil and root:IsA("BasePart")
end

local function findNearestTarget(fromPos: Vector3): (Player?, BasePart?, number)
	local bestPlayer: Player? = nil
	local bestRoot: BasePart? = nil
	local bestDist = math.huge
	for _, player in ipairs(Players:GetPlayers()) do
		if isTargetable(player) then
			local char = player.Character :: Model
			local root = char:FindFirstChild("HumanoidRootPart") :: BasePart
			local d = (root.Position - fromPos).Magnitude
			if d < bestDist then
				bestDist = d
				bestPlayer = player
				bestRoot = root
			end
		end
	end
	return bestPlayer, bestRoot, bestDist
end

-- Проверка: смотрит ли хотя бы один живой игрок или фара дрезины на StationWatcher
local function isWatchedByPlayerOrLamp(agent: HordeAgent): boolean
	local monsterPos = agent.Root.Position
	local cfg = Tuning.Monsters.StationWatcher
	for _, player in ipairs(Players:GetPlayers()) do
		if isTargetable(player) then
			local char = player.Character :: Model
			local root = char:FindFirstChild("HumanoidRootPart") :: BasePart
			local toMonster = monsterPos - root.Position
			local dist = toMonster.Magnitude
			if dist <= cfg.ViewDistance and dist > 0.1 then
				local flatDir = Vector3.new(toMonster.X, 0, toMonster.Z)
				if flatDir.Magnitude > 0.05 then
					local look = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
					if
						look.Magnitude > 0.05
						and look.Unit:Dot(flatDir.Unit) >= cfg.ViewDot
						and CombatGeometry.Clear(
							root.Position + Vector3.yAxis,
							monsterPos,
							char,
							agent.Model
						)
					then
						return true
					end
				end
			end
		end
	end

	-- Проверяем конус фары дрезины
	if _hooks.GetCartCFrame ~= nil then
		local cartCF = _hooks.GetCartCFrame()
		if cartCF ~= nil then
			-- Локальный -Z платформы дрезины = вперёд (LookVector)
			local lampPos = cartCF:PointToWorldSpace(Vector3.new(0, 1.5, -6.9))
			local toMonster = monsterPos - lampPos
			local dist = toMonster.Magnitude
			if dist <= cfg.LampCone.Range and dist > 0.1 then
				local cosLim = math.cos(math.rad(cfg.LampCone.Angle))
				if
					cartCF.LookVector:Dot(toMonster.Unit) >= cosLim
					and CombatGeometry.Clear(lampPos, monsterPos, agent.Model, nil)
				then
					return true
				end
			end
		end
	end

	return false
end

local function damagePlayer(
	agent: HordeAgent,
	player: Player,
	damage: number,
	knockDir: Vector3?,
	knockForce: number?
)
	if not isTargetable(player) then
		return
	end
	local char = player.Character :: Model
	local hum = char:FindFirstChildOfClass("Humanoid")
	local root = char:FindFirstChild("HumanoidRootPart") :: BasePart
	if hum == nil then
		return
	end

	if _hooks.IsSolo and _hooks.IsSolo() then
		local now = RoundClock.Now()
		if now < _nextSoloHit then
			return
		end
		_nextSoloHit = now + Tuning.Solo.HordeHitInterval
		damage = math.min(damage, Tuning.Solo.HordeDamageCap)
	end

	if _hooks.OnPlayerDamaged ~= nil then
		_hooks.OnPlayerDamaged(player, damage)
	end

	if knockDir ~= nil and knockForce ~= nil and knockForce > 0 then
		root.AssemblyLinearVelocity = knockDir * knockForce + Vector3.new(0, 14, 0)
	end

	broadcastCombat({
		Kind = "Hit",
		TargetUserId = player.UserId,
		AttackerPos = agent.Root.Position,
		MonsterPosition = agent.Root.Position,
	})

	if hum.Health - damage <= 1 then
		ReviveService.DownPlayer(player)
	else
		hum:TakeDamage(damage)
	end
end

local function destroyAgentAt(idx: number, creditKill: boolean)
	local agent = _agents[idx]
	if agent == nil then
		return
	end
	local mPos = if agent.Root.Parent ~= nil then agent.Root.Position else agent.LastPos
	agent.PathTrove:Destroy()
	if agent.AnimHandle ~= nil then
		agent.AnimHandle:SetLocomotion(nil)
	end
	if agent.Model.Parent ~= nil then
		agent.Model:Destroy()
	end
	table.remove(_agents, idx)
	if creditKill and _hooks.OnMonsterKilled ~= nil then
		_hooks.OnMonsterKilled(mPos)
	end
end

local function hasClearWalkLine(agent: HordeAgent, targetPos: Vector3): boolean
	local mPos = agent.Root.Position
	local flat = Vector3.new(targetPos.X - mPos.X, 0, targetPos.Z - mPos.Z)
	local dist = flat.Magnitude
	if dist < 1 then
		return true
	end
	local params = CombatGeometry.SolidParams(agent.Model, nil, true)

	local dir = flat.Unit * math.min(dist, 24)
	for _, hOff in ipairs({ 0.5, 2.5 }) do
		local hit = Workspace:Raycast(Vector3.new(mPos.X, mPos.Y + hOff, mPos.Z), dir, params)
		if hit ~= nil then
			return false
		end
	end
	return true
end

local function moveAgentToward(agent: HordeAgent, targetPos: Vector3, now: number)
	local mPos = agent.Root.Position
	local d = distXZ(mPos, targetPos)
	if d <= 18 and hasClearWalkLine(agent, targetPos) then
		agent.CachedWaypoints = nil
		agent.Humanoid:MoveTo(targetPos)
		return
	end

	-- ComputeAsync уступает поток. Медленный расчёт одного пути не должен
	-- останавливать всю орду или менять индексы посреди её обхода.
	if not agent.PathPending and now >= agent.NextPathAt then
		agent.NextPathAt = now + 0.9
		agent.PathPending = true
		agent.PathTrove:Clean()
		agent.PathTrove:Add(task.defer(function()
			local path = PathfindingService:CreatePath({
				AgentRadius = 1.8,
				AgentHeight = 6.5,
				AgentCanJump = true,
				WaypointSpacing = 5,
			})
			local ok = pcall(function()
				path:ComputeAsync(mPos, targetPos)
			end)
			agent.PathPending = false
			if agent.Model.Parent == nil then
				return
			end
			if ok and path.Status == Enum.PathStatus.Success then
				local rawWps = path:GetWaypoints()
				local pts: { { Pos: Vector3, Jump: boolean } } = {}
				for w = 2, #rawWps do
					table.insert(pts, {
						Pos = rawWps[w].Position,
						Jump = rawWps[w].Action == Enum.PathWaypointAction.Jump,
					})
				end
				if #pts > 0 then
					agent.CachedWaypoints = pts
					agent.WpIndex = 1
				else
					agent.CachedWaypoints = nil
				end
			else
				agent.CachedWaypoints = nil
			end
		end))
	end

	local wps = agent.CachedWaypoints
	if wps ~= nil and agent.WpIndex <= #wps then
		local wp = wps[agent.WpIndex]
		if wp.Jump then
			agent.Humanoid.Jump = true
		end
		agent.Humanoid:MoveTo(wp.Pos)
		if distXZ(mPos, wp.Pos) <= 4.0 then
			agent.WpIndex += 1
		end
	else
		agent.Humanoid:MoveTo(targetPos)
	end
end

local function tryUnstickAgent(agent: HordeAgent, targetPos: Vector3?): boolean
	local mPos = agent.Root.Position
	agent.CachedWaypoints = nil
	agent.NextPathAt = 0

	local params = CombatGeometry.SolidParams(agent.Model, nil, true)

	-- Сначала пробуем прыжок и отход в чистую от стен сторону по лучу
	agent.Humanoid.Jump = true
	local goalDir = if targetPos ~= nil
		then computeHorizontalDir(mPos, targetPos)
		else Vector3.new(0, 0, 1)
	local right = Vector3.new(-goalDir.Z, 0, goalDir.X)
	local candidates = {
		right,
		-right,
		(goalDir + right).Unit,
		(goalDir - right).Unit,
		goalDir,
		-goalDir,
	}
	for _, dir in ipairs(candidates) do
		local hit =
			Workspace:Blockcast(CFrame.new(mPos), Vector3.new(2.0, 3.6, 2.0), dir * 4.5, params)
		if hit == nil then
			-- Проверяем, что под новой точкой есть пол (не овраг)
			local testPos = mPos + dir * 4.5 + Vector3.new(0, 2.5, 0)
			local floorHit = Workspace:Raycast(testPos, Vector3.new(0, -10, 0), params)
			if floorHit ~= nil then
				agent.Model:PivotTo(CFrame.new(floorHit.Position + Vector3.new(0, 3.8, 0)))
				agent.LastPos = agent.Root.Position
				return true
			end
		end
	end
	return false
end

function RadioTowerHordeService.IsActive(): boolean
	return _active
end

function RadioTowerHordeService.GetAliveCount(): number
	local count = 0
	for _, agent in ipairs(_agents) do
		if agent.Model.Parent ~= nil and agent.Health > 0 then
			count += 1
		end
	end
	return count
end

function RadioTowerHordeService.GetNearestMonsterPosition(fromPos: Vector3): Vector3?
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

-- 3-тировый ЭМП-разряд с уроном, прерыванием резки провода и бонусом по Recover
function RadioTowerHordeService.ApplyEmpBlast(
	center: Vector3,
	radius: number,
	damage: number,
	stunSeconds: number,
	pushOutSpeed: number?
): ({ Vector3 }, number)
	local hitPositions: { Vector3 } = {}
	local killedCount = 0
	if not _active then
		return hitPositions, 0
	end

	local now = RoundClock.Now()
	for idx = #_agents, 1, -1 do
		local agent = _agents[idx]
		if agent.Model.Parent ~= nil and agent.Root.Parent ~= nil then
			local mPos = agent.Root.Position
			local d = distXZ(mPos, center)
			if d <= radius then
				table.insert(hitPositions, mPos)

				local effDamage = damage
				if agent.Archetype == "CabinMonster" and agent.DashState == "Recover" then
					effDamage *= Tuning.Monsters.CabinMonster.RecoverDamageMul
				end
				agent.Health -= effDamage

				-- Прерывание резки провода ArchiveMonster при уроне >= InterruptDamage
				if agent.Archetype == "ArchiveMonster" and agent.SabotageProgress > 0 then
					agent.SabotageDamageTaken += effDamage
					if agent.SabotageDamageTaken >= Tuning.Wire.InterruptDamage then
						agent.SabotageProgress = 0
						agent.SabotageDamageTaken = 0
						agent.SabotageId = nil
					end
				end

				if agent.Health <= 0 then
					killedCount += 1
					destroyAgentAt(idx, true)
				else
					agent.StunUntil = math.max(agent.StunUntil, now + stunSeconds)
					agent.DashState = "Chase"
					agent.DashParams = nil
					if agent.Telegraph ~= nil then
						agent.Telegraph.Enabled = false
					end
					agent.Humanoid.WalkSpeed = 0
					agent.Humanoid:MoveTo(mPos)
					setAgentLoco(agent, nil)
					if ARCHETYPE_ANIM[agent.Archetype].HasStun then
						playAgentAction(agent, "Stun", 1.0)
					end
					if pushOutSpeed ~= nil and pushOutSpeed > 0 then
						local dir = computeHorizontalDir(center, mPos)
						agent.Root.AssemblyLinearVelocity = dir * pushOutSpeed
							+ Vector3.new(0, 14, 0)
					end
				end
			end
		end
	end

	return hitPositions, killedCount
end

-- Совместимый метод для петард / внешнего стана
function RadioTowerHordeService.StunInRange(
	center: Vector3,
	radius: number,
	durationSeconds: number,
	pushOutSpeed: number?
): { Vector3 }
	local hits =
		RadioTowerHordeService.ApplyEmpBlast(center, radius, 25, durationSeconds, pushOutSpeed)
	return hits
end

function RadioTowerHordeService.DespawnAll()
	for idx = #_agents, 1, -1 do
		destroyAgentAt(idx, false)
	end
	table.clear(_agents)
end

local function findMonsterTemplate(archetype: MonsterArchetype): (Model?, MonsterArchetype)
	local assets = ServerStorage:FindFirstChild("Assets")
	local rigFolder = if assets ~= nil then assets:FindFirstChild("MonsterRig") else nil

	local function lookup(name: string): Model?
		if rigFolder ~= nil then
			local m = rigFolder:FindFirstChild(name)
			if m ~= nil and m:IsA("Model") then
				return m
			end
		end
		local direct = ServerStorage:FindFirstChild(name)
		if direct ~= nil and direct:IsA("Model") then
			return direct
		end
		return nil
	end

	local chosen = lookup(archetype)
	if chosen ~= nil then
		return chosen, archetype
	end

	for _, fallback in
		ipairs({ "CabinMonster", "StationWatcher", "ArchiveMonster" } :: { MonsterArchetype })
	do
		local fb = lookup(fallback)
		if fb ~= nil then
			return fb, fallback
		end
	end
	return nil, archetype
end

function RadioTowerHordeService.SpawnWaveMember(
	spawnPos: Vector3,
	archetype: MonsterArchetype?
): boolean
	if not _active then
		return false
	end

	local requestedType: MonsterArchetype = archetype or "CabinMonster"
	local template, chosenType = findMonsterTemplate(requestedType)
	if template == nil then
		warn(
			"[RadioTowerHordeService] Не найдены модели монстров в ServerStorage.Assets.MonsterRig!"
		)
		return false
	end

	_nextAgentId += 1
	local clone = template:Clone()
	clone.Name = string.format("RT_%s_%d", chosenType, _nextAgentId)
	clone:AddTag("StationEnemy")
	clone:SetAttribute("IsMonster", true)
	clone:SetAttribute("MonsterArchetype", chosenType)

	local hum = clone:FindFirstChildOfClass("Humanoid")
	local root = clone:FindFirstChild("HumanoidRootPart")
	if hum == nil or root == nil or not root:IsA("BasePart") then
		clone:Destroy()
		return false
	end

	local mCfg = Tuning.Monsters[chosenType]
	hum.MaxHealth = mCfg.Health
	hum.Health = mCfg.Health
	hum.WalkSpeed = mCfg.Speed
	hum.JumpPower = 42
	hum.AutoRotate = true
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	clone.PrimaryPart = root

	for _, desc in ipairs(clone:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.Anchored = false
			if desc ~= root then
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

	-- Подсветка-телеграф для рывка CabinMonster и саботажа ArchiveMonster
	local hl = Instance.new("Highlight")
	hl.Name = "TelegraphHighlight"
	hl.FillColor = if chosenType == "CabinMonster"
		then Color3.fromRGB(255, 55, 45)
		elseif chosenType == "ArchiveMonster" then Color3.fromRGB(255, 195, 50)
		else Color3.fromRGB(140, 210, 255)
	hl.FillTransparency = 0.35
	hl.OutlineColor = Color3.fromRGB(255, 255, 255)
	hl.Enabled = false
	hl.Parent = clone

	if _activeTrove ~= nil then
		_activeTrove:Add(clone)
	end

	local agent: HordeAgent = {
		Id = _nextAgentId,
		Archetype = chosenType,
		Model = clone,
		Humanoid = hum,
		Root = root,
		Health = mCfg.Health,
		MaxHealth = mCfg.Health,
		BaseSpeed = mCfg.Speed,
		AnimHandle = nil,
		Telegraph = hl,
		StunUntil = 0,
		LastAttackAt = 0,
		DashState = "Chase",
		DashStateUntil = 0,
		DashAimLocked = false,
		DashDir = Vector3.new(0, 0, 1),
		DashCooldownUntil = 0,
		DashHitPlayers = {},
		DashParams = nil,
		SabotageId = nil,
		SabotageKind = nil,
		SabotageProgress = 0,
		SabotageDamageTaken = 0,
		LastPos = root.Position,
		StuckSince = RoundClock.Now(),
		NextPathAt = 0,
		PathTrove = Trove.new(),
		PathPending = false,
		CachedWaypoints = nil,
		WpIndex = 1,
		StuckStrikes = 0,
	}

	loadAgentAnimations(agent, ARCHETYPE_ANIM[chosenType].AnimFolder)
	setAgentLoco(agent, "Run", 1.1)
	table.insert(_agents, agent)
	return true
end

local function stepDash(agent: HordeAgent, now: number, dt: number)
	local cfg = Tuning.Monsters.CabinMonster
	local root = agent.Root
	local pos = root.Position
	for _, player in Players:GetPlayers() do
		if agent.DashHitPlayers[player] or not isTargetable(player) then
			continue
		end
		local target = (player.Character :: Model):FindFirstChild("HumanoidRootPart") :: BasePart
		if
			(pos - target.Position).Magnitude <= cfg.DashHitRadius + 1.2
			and CombatGeometry.Clear(pos, target.Position, agent.Model, target.Parent)
		then
			agent.DashHitPlayers[player] = true
			damagePlayer(agent, player, cfg.DashDamage, agent.DashDir, cfg.DashKnockback)
		end
	end

	local travel = cfg.DashSpeed * math.clamp(dt, 1 / 60, 0.12)
	if
		now >= agent.DashStateUntil
		or Workspace:Blockcast(
			CFrame.lookAt(pos, pos + agent.DashDir),
			Vector3.new(2.0, 3.5, 1.8),
			agent.DashDir * (travel + 0.4),
			agent.DashParams
		)
	then
		agent.DashState = "Recover"
		agent.DashStateUntil = now + cfg.RecoverStun
		agent.DashCooldownUntil = agent.DashStateUntil + cfg.Cooldown
		agent.DashParams = nil
		agent.Humanoid.WalkSpeed = 0
		agent.Humanoid:Move(Vector3.zero)
		root.AssemblyLinearVelocity = Vector3.yAxis * root.AssemblyLinearVelocity.Y
		if agent.Telegraph then
			agent.Telegraph.Enabled = false
		end
		return
	end
	agent.Humanoid.WalkSpeed = cfg.DashSpeed
	agent.Humanoid:Move(agent.DashDir)
	root.AssemblyLinearVelocity = agent.DashDir * cfg.DashSpeed
		+ Vector3.yAxis * root.AssemblyLinearVelocity.Y
	setAgentLoco(agent, "Run", 1.9)
end

function RadioTowerHordeService.Activate(hooksOrFilter: any): boolean
	RadioTowerHordeService.Deactivate()

	_activeTrove = Trove.new()
	_active = true
	if typeof(hooksOrFilter) == "function" then
		_hooks = { TargetFilter = hooksOrFilter }
	elseif typeof(hooksOrFilter) == "table" then
		_hooks = hooksOrFilter :: HordeHooks
	else
		_hooks = {}
	end
	_nextAgentId = 0
	table.clear(_agents)

	-- За один такт ИИ рывок проходит почти 6 стад. Проверяем стену до шага физики.
	_activeTrove:Connect(RunService.PreSimulation, function(dt: number)
		if not _active or RoundClock.IsPaused() then
			return
		end
		local now = RoundClock.Now()
		for _, agent in _agents do
			if
				agent.DashState == "Dash"
				and agent.Root.Parent ~= nil
				and agent.Model.Parent ~= nil
			then
				stepDash(agent, now, dt)
			end
		end
	end)

	-- Основной ИИ-цикл 3 архетипов
	_activeTrove:Add(task.spawn(function()
		local step = 0.12
		while _active do
			RoundClock.Wait(step)
			if not _active then
				break
			end
			if Workspace:GetAttribute("Paused") == true then
				continue
			end
			local now = RoundClock.Now()
			local spdScale = getSpeedScale()
			local cartCF = if _hooks.GetCartCFrame ~= nil then _hooks.GetCartCFrame() else nil
			local cartPos = if cartCF ~= nil then cartCF.Position else nil

			for idx = #_agents, 1, -1 do
				local agent = _agents[idx]
				if agent.Model.Parent == nil or agent.Root.Parent == nil then
					destroyAgentAt(idx, false)
					continue
				end

				local mPos = agent.Root.Position
				local wantsToMove = false
				local moveTargetPos: Vector3? = nil

				-- Деспавн слишком отставших или провалившихся в овраг монстров
				if
					(cartPos ~= nil and distXZ(mPos, cartPos) > Tuning.Director.DespawnDist)
					or mPos.Y < -20
				then
					destroyAgentAt(idx, false)
					continue
				end

				-- Оглушение
				if now < agent.StunUntil then
					agent.Humanoid.WalkSpeed = 0
					agent.Humanoid:MoveTo(mPos)
					setAgentLoco(agent, nil)
					continue
				elseif agent.StunUntil > 0 then
					agent.StunUntil = 0
					agent.StuckSince = now
					if agent.AnimHandle ~= nil then
						agent.AnimHandle:StopAction("Stun")
					end
				end

				----------------------------------------------------------------
				-- 1. StationWatcher: замирает на взгляде / фаре, быстр в темноте
				----------------------------------------------------------------
				if agent.Archetype == "StationWatcher" then
					local watched = isWatchedByPlayerOrLamp(agent)
					if watched then
						agent.Humanoid.WalkSpeed = 0
						agent.Humanoid:MoveTo(mPos)
						setAgentLoco(agent, nil)
						if _hooks.OnWatcherFrozen ~= nil then
							_hooks.OnWatcherFrozen()
						end
						continue
					end

					local target, tRoot, dTarget = findNearestTarget(mPos)
					if target == nil or tRoot == nil then
						agent.Humanoid.WalkSpeed = 0
						setAgentLoco(agent, nil)
						continue
					end

					local cfg = Tuning.Monsters.StationWatcher
					if
						dTarget <= cfg.AttackRange
						and now - agent.LastAttackAt >= cfg.AttackCooldown
						and CombatGeometry.Clear(mPos, tRoot.Position, agent.Model, tRoot.Parent)
					then
						agent.LastAttackAt = now
						playAgentAction(agent, "Attack", 1.2)
						damagePlayer(
							agent,
							target,
							cfg.Damage,
							computeHorizontalDir(mPos, tRoot.Position),
							22
						)
					else
						agent.Humanoid.WalkSpeed = agent.BaseSpeed * spdScale
						setAgentLoco(agent, "Run", 1.35)
						wantsToMove = true
						moveTargetPos = tRoot.Position
						moveAgentToward(agent, tRoot.Position, now)
					end

				----------------------------------------------------------------
				-- 2. CabinMonster: телеграф-замах -> стремительный рывок -> откат
				----------------------------------------------------------------
				elseif agent.Archetype == "CabinMonster" then
					local cfg = Tuning.Monsters.CabinMonster
					local target, tRoot, dTarget = findNearestTarget(mPos)

					if agent.DashState == "Windup" then
						agent.Humanoid.WalkSpeed = 0
						agent.Humanoid:MoveTo(mPos)
						setAgentLoco(agent, "Idle", 1.0)
						if agent.Telegraph ~= nil then
							agent.Telegraph.Enabled = true
						end
						local windupElapsed = cfg.Windup - (agent.DashStateUntil - now)
						if
							not agent.DashAimLocked
							and tRoot ~= nil
							and CombatGeometry.Clear(
								mPos,
								tRoot.Position,
								agent.Model,
								tRoot.Parent
							)
						then
							agent.DashDir = computeHorizontalDir(mPos, tRoot.Position)
							agent.Root.CFrame = CFrame.lookAt(mPos, mPos + agent.DashDir)
							if windupElapsed >= cfg.AimLockAt then
								agent.DashAimLocked = true
							end
						end
						if now >= agent.DashStateUntil then
							agent.DashState = "Dash"
							agent.DashStateUntil = now + cfg.DashTime
							agent.DashParams = CombatGeometry.SolidParams(agent.Model, nil, true)
							table.clear(agent.DashHitPlayers)
							playAgentAction(agent, "Attack", 1.4)
						end
						continue
					elseif agent.DashState == "Dash" then
						continue
					elseif agent.DashState == "Recover" then
						agent.Humanoid.WalkSpeed = 0
						agent.Humanoid:MoveTo(mPos)
						setAgentLoco(agent, "Idle", 0.6)
						if now >= agent.DashStateUntil then
							agent.DashState = "Chase"
						end
						continue
					end

					-- Фаза преследования CabinMonster
					if target == nil or tRoot == nil then
						agent.Humanoid.WalkSpeed = 0
						setAgentLoco(agent, "Idle", 1.0)
						continue
					end

					local reachable = dTarget <= cfg.WindupRange
						and CombatGeometry.Clear(mPos, tRoot.Position, agent.Model, tRoot.Parent)
					if reachable and now >= agent.DashCooldownUntil then
						agent.DashState = "Windup"
						agent.DashStateUntil = now + cfg.Windup
						agent.DashAimLocked = false
						agent.DashDir = computeHorizontalDir(mPos, tRoot.Position)
					elseif
						dTarget <= GameConfig.MONSTER_ATTACK_RANGE
						and now - agent.LastAttackAt >= 1.8
						and reachable
					then
						agent.LastAttackAt = now
						playAgentAction(agent, "Attack", 1.15)
						damagePlayer(
							agent,
							target,
							18,
							computeHorizontalDir(mPos, tRoot.Position),
							20
						)
					else
						agent.Humanoid.WalkSpeed = agent.BaseSpeed * spdScale
						setAgentLoco(agent, "Run", 1.15)
						wantsToMove = true
						moveTargetPos = tRoot.Position
						moveAgentToward(agent, tRoot.Position, now)
					end

				----------------------------------------------------------------
				-- 3. ArchiveMonster: диверсант — режет провод дрезины / сбивает антенны
				----------------------------------------------------------------
				else
					local cfg = Tuning.Monsters.ArchiveMonster

					-- Самооборона, если игрок подошёл вплотную
					local nearPlr, nearRoot, dNear = findNearestTarget(mPos)
					if
						nearPlr ~= nil
						and nearRoot ~= nil
						and dNear <= cfg.SelfDefenseRange
						and now - agent.LastAttackAt >= 2.0
						and CombatGeometry.Clear(
							mPos,
							nearRoot.Position,
							agent.Model,
							nearRoot.Parent
						)
					then
						agent.LastAttackAt = now
						playAgentAction(agent, "Kill", 1.1)
						damagePlayer(
							agent,
							nearPlr,
							cfg.SwipeDamage,
							computeHorizontalDir(mPos, nearRoot.Position),
							18
						)
					end

					local sabTarget = if _hooks.GetSabotageTarget ~= nil
						then _hooks.GetSabotageTarget(mPos)
						else nil

					if sabTarget ~= nil then
						local dSab = (mPos - sabTarget.Pos).Magnitude
						if
							dSab <= 7.8
							and CombatGeometry.Clear(
								mPos,
								sabTarget.Pos,
								agent.Model,
								sabTarget.Part
							)
						then
							agent.Humanoid.WalkSpeed = 0
							agent.Humanoid:MoveTo(mPos)
							setAgentLoco(agent, "Idle", 1.0)
							if agent.Telegraph ~= nil then
								agent.Telegraph.Enabled = true
							end
							if agent.SabotageId ~= sabTarget.Id then
								agent.SabotageId = sabTarget.Id
								agent.SabotageKind = sabTarget.Kind
								agent.SabotageProgress = 0
								agent.SabotageDamageTaken = 0
							end
							agent.SabotageProgress += step
							local needed = if sabTarget.Kind == "Wire"
								then Tuning.Wire.CutTime
								else Tuning.Final.ArchiveDetuneTime
							if agent.SabotageProgress >= needed then
								agent.SabotageProgress = 0
								agent.SabotageDamageTaken = 0
								agent.SabotageId = nil
								if agent.Telegraph ~= nil then
									agent.Telegraph.Enabled = false
								end
								playAgentAction(agent, "Kill", 1.3)
								if sabTarget.Kind == "Wire" and _hooks.OnWireCut ~= nil then
									_hooks.OnWireCut(sabTarget.Id)
								elseif
									sabTarget.Kind == "Antenna"
									and _hooks.OnAntennaDetuned ~= nil
								then
									_hooks.OnAntennaDetuned(sabTarget.Id)
								end
							end
						else
							if agent.Telegraph ~= nil then
								agent.Telegraph.Enabled = false
							end
							agent.SabotageProgress = 0
							agent.Humanoid.WalkSpeed = agent.BaseSpeed * spdScale
							setAgentLoco(agent, "Run", 1.15)
							wantsToMove = true
							-- Для провода на борту идём к точке чуть сбоку от дрезины, чтобы Pathfinding не упирался в Deck
							local navGoal = sabTarget.Pos
							if sabTarget.Kind == "Wire" and cartPos ~= nil then
								local sideDir = computeHorizontalDir(cartPos, sabTarget.Pos)
								navGoal = sabTarget.Pos + sideDir * 2.5
							end
							moveTargetPos = navGoal
							moveAgentToward(agent, navGoal, now)
						end
					elseif nearPlr ~= nil and nearRoot ~= nil then
						if agent.Telegraph ~= nil then
							agent.Telegraph.Enabled = false
						end
						agent.Humanoid.WalkSpeed = agent.BaseSpeed * spdScale
						setAgentLoco(agent, "Run", 1.1)
						wantsToMove = true
						moveTargetPos = nearRoot.Position
						moveAgentToward(agent, nearRoot.Position, now)
					end
				end

				-- Умная защита от застревания: сдвигаем только в чистую от стен сторону и никогда в пустоту
				if not wantsToMove or distXZ(mPos, agent.LastPos) > 0.8 then
					agent.LastPos = mPos
					agent.StuckSince = now
					agent.StuckStrikes = 0
				elseif now - agent.StuckSince > 1.8 and agent.DashState == "Chase" then
					agent.StuckSince = now
					agent.StuckStrikes += 1
					if agent.StuckStrikes >= 3 then
						-- Если безнадёжно застрял в геометрии, освобождаем слот под нового монстра
						destroyAgentAt(idx, false)
					else
						tryUnstickAgent(agent, moveTargetPos)
					end
				end
			end
		end
	end))

	return true
end

function RadioTowerHordeService.Deactivate()
	_active = false
	_hooks = {}
	_nextSoloHit = 0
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

function RadioTowerHordeService.Start()
	-- Активируется из RadioTowerMinigameService
end

function RadioTowerHordeService.Destroy()
	RadioTowerHordeService.Deactivate()
	_serviceTrove:Clean()
end

return RadioTowerHordeService
