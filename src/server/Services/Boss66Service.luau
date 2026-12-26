--!strict
-- Boss "Дежурный №66": fake New Year trap in Finale_NewYearRoom -> fall shaft ->
-- three-phase boss fight in BossArena66. Everything is optional-scene safe: if
-- the arena is not imported yet, the state machine still runs via remotes.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Boss66Config = require(ReplicatedStorage.Shared.Config.Boss66Config)
local Motion = require(ReplicatedStorage.Shared.Util.Boss66Motion)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Trove = require(ReplicatedStorage.Packages.Trove)
local RoundClock = require(script.Parent.Parent.Util.RoundClock)
local Carry = require(script.Parent.Parent.Util.Boss66Carry)
local Claw = require(script.Parent.Parent.Util.Boss66Claw)
local GameStateService = require(script.Parent.GameStateService)
local FinaleService = require(script.Parent.FinaleService)
local ReviveService = require(script.Parent.ReviveService)

local Boss66Service = {}

local _serviceTrove = Trove.new()
local _cycleTrove: any = nil
local _initialized = false
local _started = false

local _trapTriggered = false
local _active = false
local _stunned = false
local _completed = false
local _victoryRun = 0
local _attackEpoch = 0
local _phase = 0
local _hp = Boss66Config.Phases[1].HpStart
local _slamMountCounter = 0

local _participants: { Player } = {}
local _nodes: { [number]: boolean } = { [1] = false, [2] = false, [3] = false }
local _relays: { [number]: boolean } = { [1] = false, [2] = false, [3] = false }
local _phase3WindowEndsAt: number? = nil

local _actionCooldown: { [Player]: number } = {}
local _nodeCooldown: { [Player]: number } = {}
local _relayDebounce: { [Player]: { [number]: number } } = {}
local _trapCooldown: { [Player]: number } = {}

local _promptNodes: { [number]: ProximityPrompt } = {}
local _promptRelays: { [number]: ProximityPrompt } = {}
local _promptLever: ProximityPrompt? = nil
local _connectedPrompts: { [ProximityPrompt]: boolean } = {}
type TrapPartState = {
	CFrame: CFrame,
	CanCollide: boolean,
}

local _trapRestore: { [BasePart]: TrapPartState } = {}
local _giftPromptRestore: { [ProximityPrompt]: boolean } = {}

local _onVictory: (() -> ())? = nil

-- ---------------------------------------------------------------------------
-- Scene helpers (all optional; missing parts never error)
-- ---------------------------------------------------------------------------

local function findFirst(name: string): Instance?
	return Workspace:FindFirstChild(name, true)
end

local function findBasePart(name: string): BasePart?
	local instance = findFirst(name)
	if instance == nil then
		return nil
	end
	if instance:IsA("BasePart") then
		return instance
	end
	if instance:IsA("Model") then
		if instance.PrimaryPart ~= nil then
			return instance.PrimaryPart
		end
		for _, descendant in ipairs(instance:GetDescendants()) do
			if descendant:IsA("BasePart") then
				return descendant
			end
		end
	end
	return nil
end

local function getCoverInstances(): { Instance }
	local covers: { Instance } = {}
	for _, name in ipairs(Boss66Config.Scene.CoverNames) do
		local instance = findFirst(name)
		if instance ~= nil then
			table.insert(covers, instance)
		end
	end
	return covers
end

local function getCoverBases(): { BasePart }
	local bases: { BasePart } = {}
	for _, cover in ipairs(getCoverInstances()) do
		if cover:IsA("BasePart") then
			table.insert(bases, cover)
		else
			for _, descendant in ipairs(cover:GetDescendants()) do
				if descendant:IsA("BasePart") then
					table.insert(bases, descendant)
					break
				end
			end
		end
	end
	return bases
end

local function getTeamPlayers(): { Player }
	local team: { Player } = {}
	for _, player in ipairs(Players:GetPlayers()) do
		if
			player.Parent == Players
			and player:GetAttribute("IsSpectatorHost") ~= true
			and player:GetAttribute("ArchiveDead") ~= true
		then
			table.insert(team, player)
		end
	end
	return team
end

local function isParticipantAlive(player: Player): boolean
	if player.Parent ~= Players or ReviveService.IsDowned(player) then
		return false
	end
	local char = player.Character
	if char == nil then
		return false
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	return hum ~= nil and hum.Health > 0
end

local function getAliveParticipants(): { Player }
	local alive: { Player } = {}
	for _, player in ipairs(_participants) do
		if isParticipantAlive(player) then
			table.insert(alive, player)
		end
	end
	return alive
end

local function allParticipantsDowned(): boolean
	local any = false
	for _, player in ipairs(_participants) do
		if player.Parent == Players then
			any = true
			if not ReviveService.IsDowned(player) then
				return false
			end
		end
	end
	return any
end

local function getBossOrigin(): Vector3
	local screen = findBasePart(Boss66Config.Scene.BossScreenPart)
	if screen ~= nil then
		return screen.Position
	end
	local boss = findBasePart(Boss66Config.Scene.BossRig)
	if boss ~= nil then
		return boss.Position
	end
	local center = Boss66Config.Coordinates.BossArena
	return Vector3.new(center.X, Boss66Config.Coordinates.BossArenaFloorY + 18, center.Z - 30)
end

local function randomArenaPoint(): Vector3
	local center = Boss66Config.Coordinates.BossArena
	local angle = math.random() * math.pi * 2
	local radius = math.random(6, 26)
	return Vector3.new(
		center.X + math.cos(angle) * radius,
		Boss66Config.Coordinates.BossArenaFloorY + 2,
		center.Z + math.sin(angle) * radius
	)
end

-- ---------------------------------------------------------------------------
-- State sync
-- ---------------------------------------------------------------------------

local function buildState(): { [string]: any }
	local phaseDef: Boss66Config.PhaseDef? = nil
	if _phase >= 1 and _phase <= #Boss66Config.Phases then
		phaseDef = Boss66Config.Phases[_phase]
	end
	return {
		Kind = "State",
		Active = _active,
		Stunned = _stunned,
		Completed = _completed,
		Phase = _phase,
		PhaseTitle = if phaseDef ~= nil then phaseDef.Title else "",
		Hp = _hp,
		MaxHp = Boss66Config.Phases[1].HpStart,
		Nodes = { _nodes[1] == true, _nodes[2] == true, _nodes[3] == true },
		Relays = { _relays[1] == true, _relays[2] == true, _relays[3] == true },
		NodesRequired = if phaseDef ~= nil then phaseDef.NodesRequired else 0,
		Phase3WindowEndsAt = if _phase3WindowEndsAt
			then RoundClock.ToServerTime(_phase3WindowEndsAt)
			else nil,
		PauseBase = Workspace:GetAttribute("RoundPausedSeconds") or 0,
		FinalButtonText = Boss66Config.Texts.FinalButton,
	}
end

local function sendState(extra: { [string]: any }?)
	local evt = RemoteNames.GetEvent(RemoteNames.Events.Boss66StateChanged)
	if evt == nil then
		return
	end
	local payload = buildState()
	payload.StartedAt = Workspace:GetServerTimeNow()
	if extra ~= nil then
		for key, value in pairs(extra) do
			payload[key] = value
		end
	end
	evt:FireAllClients(payload)
end

local function countActiveNodes(): number
	local count = 0
	for index = 1, 3 do
		if _nodes[index] == true then
			count += 1
		end
	end
	return count
end

local function countActiveRelays(): number
	local count = 0
	for index = 1, 3 do
		if _relays[index] == true then
			count += 1
		end
	end
	return count
end

local function clearSceneIndicators()
	for index = 1, 3 do
		local nodePart = findBasePart(Boss66Config.Scene.PowerNodes[index])
		if nodePart ~= nil then
			nodePart:SetAttribute("Activated", false)
		end
		local relayPart = findBasePart(Boss66Config.Scene.RelayNames[index])
		if relayPart ~= nil then
			relayPart:SetAttribute("Activated", false)
		end
	end
end

local function resetPhaseProgress()
	Carry.Cancel()
	_nodes = { [1] = false, [2] = false, [3] = false }
	_relays = { [1] = false, [2] = false, [3] = false }
	_phase3WindowEndsAt = nil
	_stunned = false
	_attackEpoch += 1
	table.clear(_relayDebounce)
	clearSceneIndicators()
end

-- ---------------------------------------------------------------------------
-- Validation and prompts
-- ---------------------------------------------------------------------------

local function consumeActionCooldown(player: Player): boolean
	local now = RoundClock.Now()
	local last = _actionCooldown[player]
	if last ~= nil and now - last < Boss66Config.Overload.ActionCooldownSeconds then
		return false
	end
	_actionCooldown[player] = now
	return true
end

local function validateActorState(player: Player, anchorPos: Vector3?): boolean
	if
		not table.find(_participants, player)
		or Carry.Has(player)
		or not isParticipantAlive(player)
	then
		return false
	end
	local char = player.Character
	if char == nil then
		return false
	end
	if anchorPos ~= nil then
		local root = char:FindFirstChild("HumanoidRootPart")
		if root == nil or not root:IsA("BasePart") then
			return false
		end
		if (root.Position - anchorPos).Magnitude > Boss66Config.Overload.PromptReach then
			return false
		end
	end
	return true
end

local function ensurePromptOn(host: Instance?, promptName: string): ProximityPrompt?
	if host == nil or host.Parent == nil then
		return nil
	end
	local existing = host:FindFirstChildWhichIsA("ProximityPrompt", true)
	if existing ~= nil then
		return existing
	end
	local base: BasePart? = nil
	if host:IsA("BasePart") then
		base = host
	elseif host:IsA("Model") then
		if host.PrimaryPart ~= nil then
			base = host.PrimaryPart
		else
			for _, descendant in ipairs(host:GetDescendants()) do
				if descendant:IsA("BasePart") then
					base = descendant
					break
				end
			end
		end
	end
	if base == nil then
		return nil
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = promptName
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 10
	prompt.ClickablePrompt = true
	prompt.RequiresLineOfSight = false
	prompt.Enabled = false
	prompt.Parent = base
	_serviceTrove:Add(prompt)
	return prompt
end

local function refreshPrompts()
	local phaseDef: Boss66Config.PhaseDef? = nil
	if _phase >= 1 and _phase <= #Boss66Config.Phases then
		phaseDef = Boss66Config.Phases[_phase]
	end
	local phaseActive = _active and not _stunned and phaseDef ~= nil
	for index = 1, 3 do
		local nodePrompt = _promptNodes[index]
		if nodePrompt ~= nil and nodePrompt.Parent ~= nil then
			nodePrompt.Enabled = phaseActive and _nodes[index] ~= true
			nodePrompt.ActionText = Boss66Config.Prompts.PowerNodeAction
			nodePrompt.ObjectText =
				string.format("%s %d", Boss66Config.Prompts.PowerNodeObject, index)
			nodePrompt.HoldDuration = Boss66Config.Prompts.PowerNodeHold
		end
		local relayPrompt = _promptRelays[index]
		if relayPrompt ~= nil and relayPrompt.Parent ~= nil then
			relayPrompt.Enabled = phaseActive and _phase == 2 and _relays[index] ~= true
			relayPrompt.ActionText = Boss66Config.Prompts.RelayAction
			relayPrompt.ObjectText = string.format("%s %d", Boss66Config.Prompts.RelayObject, index)
			relayPrompt.HoldDuration = Boss66Config.Prompts.RelayHold
		end
	end
	local leverPrompt = _promptLever
	if leverPrompt ~= nil and leverPrompt.Parent ~= nil then
		local isFinal = _phase == 3
		leverPrompt.Enabled = phaseActive
		leverPrompt.ActionText = if isFinal
			then Boss66Config.Texts.FinalButton
			else Boss66Config.Prompts.OverloadAction
		leverPrompt.ObjectText = if isFinal
			then Boss66Config.Prompts.FinalButtonObject
			else Boss66Config.Prompts.OverloadObject
		leverPrompt.HoldDuration = if isFinal
			then Boss66Config.Prompts.FinalButtonHold
			else Boss66Config.Prompts.OverloadHold
	end
end

-- ---------------------------------------------------------------------------
-- Player actions (nodes, relays, overload)
-- ---------------------------------------------------------------------------

local function handleNodeRequest(player: Player, index: number): boolean
	if RoundClock.IsPaused() or not _active or _stunned or _completed then
		return false
	end
	local phaseDef: Boss66Config.PhaseDef? = nil
	if _phase >= 1 and _phase <= #Boss66Config.Phases then
		phaseDef = Boss66Config.Phases[_phase]
	end
	if phaseDef == nil or index < 1 or index > 3 or _nodes[index] == true then
		return false
	end
	local now = RoundClock.Now()
	local lastNode = _nodeCooldown[player]
	if lastNode ~= nil and now - lastNode < Boss66Config.Overload.NodeCooldownSeconds then
		return false
	end
	local nodePart = findBasePart(Boss66Config.Scene.PowerNodes[index])
	local anchor: Vector3? = nil
	if nodePart ~= nil then
		anchor = nodePart.Position
	end
	if not validateActorState(player, anchor) then
		return false
	end
	_nodeCooldown[player] = now
	_nodes[index] = true
	if nodePart ~= nil then
		nodePart:SetAttribute("Activated", true)
	end
	if _phase == 3 then
		local teamSize = math.min(#getTeamPlayers(), Boss66Config.TeamSize)
		local windowSeconds = if teamSize >= Boss66Config.TeamSize
			then Boss66Config.Overload.Phase3TeamSyncSeconds
			else Boss66Config.Overload.Phase3HoldWindowSeconds
		if _phase3WindowEndsAt == nil or now > _phase3WindowEndsAt then
			_phase3WindowEndsAt = now + windowSeconds
		end
	end
	refreshPrompts()
	local payload: { [string]: any } = {
		Event = "NodeActivated",
		NodeIndex = index,
		ByName = player.DisplayName,
		NodesActive = countActiveNodes(),
		NodesRequired = phaseDef.NodesRequired,
		Phase = _phase,
	}
	if _phase == 3 and countActiveNodes() >= 3 then
		payload.Line = Boss66Config.Texts.FinalButtonHint
	end
	sendState(payload)
	return true
end

local function handleRelayRequest(player: Player, index: number): boolean
	if RoundClock.IsPaused() or not _active or _stunned or _completed or _phase ~= 2 then
		return false
	end
	if index < 1 or index > 3 or _relays[index] == true then
		return false
	end
	local now = RoundClock.Now()
	local debounce = _relayDebounce[player]
	if debounce == nil then
		debounce = {}
		_relayDebounce[player] = debounce
	end
	local lastRelay = debounce[index]
	if lastRelay ~= nil and now - lastRelay < Boss66Config.Overload.RelayDebounceSeconds then
		return false
	end
	local relayPart = findBasePart(Boss66Config.Scene.RelayNames[index])
	local anchor: Vector3? = nil
	if relayPart ~= nil then
		anchor = relayPart.Position
	end
	if not validateActorState(player, anchor) then
		return false
	end
	debounce[index] = now
	_relays[index] = true
	if relayPart ~= nil then
		relayPart:SetAttribute("Activated", true)
	end
	refreshPrompts()
	sendState({
		Event = "RelayToggled",
		RelayIndex = index,
		ByName = player.DisplayName,
		RelaysActive = countActiveRelays(),
		Phase = _phase,
	})
	return true
end

local function finishVictory()
	local trove = _cycleTrove
	if not _active then
		return
	end
	_active = false
	_stunned = false
	_completed = true
	_hp = 0
	Workspace:SetAttribute("Boss66Active", false)
	Workspace:SetAttribute("Boss66Phase", 0)
	Workspace:SetAttribute("Boss66Defeated", true)
	refreshPrompts()
	local cfg = Boss66Config.Victory
	sendState({
		Event = "DefeatShutdown",
		Duration = cfg.DefeatShutdownSeconds,
		Reboot2027At = cfg.Reboot2027Seconds,
		Hp = _hp,
		ScreenMode = Boss66Config.Texts.ScreenModes.Overloaded,
	})
	if trove == nil then
		return
	end
	_victoryRun += 1
	local runId = _victoryRun
	trove:Add(task.spawn(function()
		RoundClock.Wait(cfg.Reboot2027Seconds)
		if trove ~= _cycleTrove or runId ~= _victoryRun then
			return
		end
		sendState({
			Event = "Reboot2027",
			Line = Boss66Config.Texts.RebootApology,
			ScreenMode = Boss66Config.Texts.ScreenModes.Happy2027,
			Reboot2027At = cfg.Reboot2027Seconds,
			Duration = cfg.DefeatShutdownSeconds,
			Hp = _hp,
		})
		RoundClock.Wait(cfg.DefeatShutdownSeconds - cfg.Reboot2027Seconds + cfg.SilenceSeconds)
		if trove ~= _cycleTrove or runId ~= _victoryRun then
			return
		end
		local callback = _onVictory
		if callback ~= nil then
			local ok, err = pcall(callback)
			if not ok then
				warn("[Boss66Service] onVictory callback failed: " .. tostring(err))
			end
		end
	end))
end

local startAttackLoop: (number) -> ()

local function advanceToPhase(nextPhase: number)
	local phaseDef = Boss66Config.Phases[nextPhase]
	if phaseDef == nil then
		finishVictory()
		return
	end
	_phase = nextPhase
	_hp = phaseDef.HpStart
	resetPhaseProgress()
	Workspace:SetAttribute("Boss66Phase", nextPhase)
	refreshPrompts()
	sendState({
		Event = "PhaseChanged",
		Phase = nextPhase,
		PhaseTitle = phaseDef.Title,
		Hp = _hp,
		Line = phaseDef.IntroLine,
		NodesRequired = phaseDef.NodesRequired,
	})
	startAttackLoop(nextPhase)
end

local function beginOverload(player: Player, phaseDef: Boss66Config.PhaseDef): boolean
	local trove = _cycleTrove
	if trove == nil or not _active or _stunned then
		return false
	end
	_stunned = true
	_attackEpoch += 1
	Carry.Cancel()
	_phase3WindowEndsAt = nil
	_hp = math.max(phaseDef.HpEnd, _hp - Boss66Config.Overload.HpDamage)
	refreshPrompts()
	local nextPhase = phaseDef.Index + 1
	sendState({
		Event = "OverloadStunStart",
		Duration = Boss66Config.Overload.StunSeconds,
		Line = Boss66Config.Texts.OverloadLine,
		Hp = _hp,
		Phase = phaseDef.Index,
		ByUserId = player.UserId,
		ByName = player.DisplayName,
		ScreenMode = Boss66Config.Texts.ScreenModes.Overloaded,
	})
	trove:Add(task.spawn(function()
		RoundClock.Wait(Boss66Config.Overload.StunSeconds)
		if trove ~= _cycleTrove or not _active or _phase ~= phaseDef.Index then
			return
		end
		_stunned = false
		if nextPhase > #Boss66Config.Phases then
			finishVictory()
		else
			advanceToPhase(nextPhase)
		end
	end))
	return true
end

local function handleOverloadRequest(player: Player): boolean
	if RoundClock.IsPaused() or not _active or _stunned or _completed then
		return false
	end
	local phaseDef: Boss66Config.PhaseDef? = nil
	if _phase >= 1 and _phase <= #Boss66Config.Phases then
		phaseDef = Boss66Config.Phases[_phase]
	end
	if phaseDef == nil then
		return false
	end
	local leverPart = findBasePart(Boss66Config.Scene.OverloadLever)
	local anchor: Vector3? = nil
	if leverPart ~= nil then
		anchor = leverPart.Position
	end
	if not validateActorState(player, anchor) then
		return false
	end
	local activeNodes = countActiveNodes()
	if activeNodes < phaseDef.NodesRequired then
		sendState({
			Event = "ActionDenied",
			Reason = string.format(
				"Нужно энергоузлов: %d/%d",
				activeNodes,
				phaseDef.NodesRequired
			),
		})
		return false
	end
	if phaseDef.RequiresRelayReset and countActiveRelays() < 3 then
		sendState({
			Event = "ActionDenied",
			Reason = "Сначала сбросьте все 3 реле!",
		})
		return false
	end
	if _phase == 3 then
		local now = RoundClock.Now()
		if _phase3WindowEndsAt == nil or now > _phase3WindowEndsAt then
			sendState({ Event = "ActionDenied", Reason = Boss66Config.Texts.Phase3WindowExpired })
			return false
		end
	end
	return beginOverload(player, phaseDef)
end

local function wireScenePrompts()
	for index = 1, 3 do
		local currentNodePrompt = _promptNodes[index]
		if currentNodePrompt == nil or currentNodePrompt.Parent == nil then
			local nodeHost = findFirst(Boss66Config.Scene.PowerNodes[index])
			local nodePrompt = ensurePromptOn(nodeHost, "PowerNodePrompt_" .. tostring(index))
			if nodePrompt ~= nil then
				nodePrompt.HoldDuration = Boss66Config.Prompts.PowerNodeHold
				nodePrompt.MaxActivationDistance = Boss66Config.Prompts.PowerNodeRange
				nodePrompt.ClickablePrompt = true
				nodePrompt.RequiresLineOfSight = false
				_promptNodes[index] = nodePrompt
				if not _connectedPrompts[nodePrompt] then
					_connectedPrompts[nodePrompt] = true
					local nodeIndex = index
					_serviceTrove:Connect(nodePrompt.Triggered, function(player: Player)
						if RoundClock.IsPaused() or not consumeActionCooldown(player) then
							return
						end
						handleNodeRequest(player, nodeIndex)
					end)
				end
			end
		end
		local currentRelayPrompt = _promptRelays[index]
		if currentRelayPrompt == nil or currentRelayPrompt.Parent == nil then
			local relayHost = findFirst(Boss66Config.Scene.RelayNames[index])
			local relayPrompt = ensurePromptOn(relayHost, "RelayPrompt_" .. tostring(index))
			if relayPrompt ~= nil then
				relayPrompt.HoldDuration = Boss66Config.Prompts.RelayHold
				relayPrompt.MaxActivationDistance = Boss66Config.Prompts.RelayRange
				relayPrompt.ClickablePrompt = true
				relayPrompt.RequiresLineOfSight = false
				_promptRelays[index] = relayPrompt
				if not _connectedPrompts[relayPrompt] then
					_connectedPrompts[relayPrompt] = true
					local relayIndex = index
					_serviceTrove:Connect(relayPrompt.Triggered, function(player: Player)
						if RoundClock.IsPaused() or not consumeActionCooldown(player) then
							return
						end
						handleRelayRequest(player, relayIndex)
					end)
				end
			end
		end
	end
	local currentLever = _promptLever
	if currentLever == nil or currentLever.Parent == nil then
		local leverHost = findFirst(Boss66Config.Scene.OverloadLever)
		local leverPrompt = ensurePromptOn(leverHost, "OverloadLeverPrompt")
		if leverPrompt ~= nil then
			leverPrompt.MaxActivationDistance = Boss66Config.Prompts.LeverRange
			leverPrompt.ClickablePrompt = true
			leverPrompt.RequiresLineOfSight = false
			_promptLever = leverPrompt
			if not _connectedPrompts[leverPrompt] then
				_connectedPrompts[leverPrompt] = true
				_serviceTrove:Connect(leverPrompt.Triggered, function(player: Player)
					if RoundClock.IsPaused() or not consumeActionCooldown(player) then
						return
					end
					handleOverloadRequest(player)
				end)
			end
		end
	end
	refreshPrompts()
end

-- ---------------------------------------------------------------------------
-- Boss attacks
-- ---------------------------------------------------------------------------

local function isPlayerCovered(player: Player, bossPos: Vector3): boolean
	local char = player.Character
	if char == nil then
		return false
	end
	local root = char:FindFirstChild("HumanoidRootPart")
	if root == nil or not root:IsA("BasePart") then
		return false
	end
	local covers = getCoverInstances()
	if #covers == 0 then
		return false
	end
	local filter: { Instance } = {}
	for _, cover in ipairs(covers) do
		table.insert(filter, cover)
	end
	table.insert(filter, char)
	local direction = root.Position - bossPos
	if direction.Magnitude < 0.5 then
		return false
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = filter
	params.IgnoreWater = true
	local result = Workspace:Raycast(bossPos, direction, params)
	if result == nil then
		return false
	end
	for _, cover in ipairs(covers) do
		if result.Instance == cover or result.Instance:IsDescendantOf(cover) then
			return true
		end
	end
	return false
end

local function getArenaSector(position: Vector3): number
	local center = Boss66Config.Coordinates.BossArena
	local angle = math.atan2(position.Z - center.Z, position.X - center.X)
	if angle < 0 then
		angle += math.pi * 2
	end
	local sector = math.floor(angle / (math.pi * 2 / 3)) + 1
	return math.clamp(sector, 1, 3)
end

local function isOnFloorSegment(position: Vector3, segment: BasePart): boolean
	local relative = segment.CFrame:PointToObjectSpace(position)
	local half = segment.Size * 0.5
	return math.abs(relative.X) <= half.X + 2
		and math.abs(relative.Z) <= half.Z + 2
		and math.abs(relative.Y) <= 8
end

local function resolveMountPos(def: Boss66Config.AttackMountDef): Vector3
	local inst = findBasePart(def.Name)
	if inst ~= nil then
		return inst.Position
	end
	return def.FallbackPosition
end

local function pickNearestMount(
	list: { Boss66Config.AttackMountDef },
	targetPos: Vector3
): Boss66Config.AttackMountDef
	local best = list[1]
	local bestDist = math.huge
	for _, def in ipairs(list) do
		local pos = resolveMountPos(def)
		local d = (pos - targetPos).Magnitude
		if d < bestDist then
			bestDist = d
			best = def
		end
	end
	return best
end

local function doScanSweep(phaseIndex: number, trove: any)
	local cfg = Boss66Config.Attacks.ScanSweep
	local bossPos = getBossOrigin()
	local epoch = _attackEpoch
	local turrets = Boss66Config.AttackMounts.TurretMounts
	local turretNames: { string } = {}
	local sourcePositions: { Vector3 } = { bossPos }
	if phaseIndex == 1 then
		local t1 = turrets[1]
		if t1 ~= nil then
			table.insert(turretNames, t1.Name)
			table.insert(sourcePositions, resolveMountPos(t1))
		end
	elseif phaseIndex >= 3 then
		for _, idx in ipairs({ 1, 3 }) do
			local t = turrets[idx]
			if t ~= nil then
				table.insert(turretNames, t.Name)
				table.insert(sourcePositions, resolveMountPos(t))
			end
		end
	end
	sendState({
		Event = "Telegraph",
		Attack = "ScanSweep",
		Duration = cfg.TelegraphSeconds,
		TelegraphSeconds = cfg.TelegraphSeconds,
		Phase = phaseIndex,
		TurretNames = turretNames,
		SourcePositions = sourcePositions,
	})
	RoundClock.Wait(cfg.TelegraphSeconds)
	if
		not _active
		or _phase ~= phaseIndex
		or _stunned
		or epoch ~= _attackEpoch
		or trove ~= _cycleTrove
	then
		return
	end
	local exposed: { string } = {}
	for _, player in ipairs(getAliveParticipants()) do
		local coveredFromAll = true
		for _, srcPos in ipairs(sourcePositions) do
			if not isPlayerCovered(player, srcPos) then
				coveredFromAll = false
				break
			end
		end
		if not coveredFromAll then
			table.insert(exposed, player.DisplayName)
			ReviveService.DownPlayer(player)
		end
	end
	sendState({
		Event = "ScanSweepEnd",
		Exposed = exposed,
		ExposedCount = #exposed,
		Phase = phaseIndex,
		TurretNames = turretNames,
	})
end

local function applyImpulseToPlayer(player: Player, velocity: Vector3)
	local char = player.Character
	local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
	if root ~= nil and root:IsA("BasePart") then
		root.Anchored = false
		root.AssemblyLinearVelocity = velocity
	end
end

local function doClawGrabThrow(phaseIndex: number, trove: any, targetPos: Vector3)
	local cfg = Boss66Config.Attacks.ClawGrabThrow
	local epoch = _attackEpoch
	local bossOrigin = getBossOrigin()
	sendState({
		Event = "Telegraph",
		Attack = "ClawGrabThrow",
		Position = targetPos,
		Radius = cfg.GrabRadius,
		Duration = cfg.TelegraphSeconds,
		TelegraphSeconds = cfg.TelegraphSeconds,
		Phase = phaseIndex,
		SourceType = "BossArms",
		SourceName = Boss66Config.Scene.BossRig,
		SourcePosition = bossOrigin,
	})
	RoundClock.Wait(cfg.TelegraphSeconds)
	if
		not _active
		or _phase ~= phaseIndex
		or _stunned
		or epoch ~= _attackEpoch
		or trove ~= _cycleTrove
	then
		return
	end
	local grabbed: Player? = nil
	local bestDist = cfg.GrabRadius
	for _, player in ipairs(getAliveParticipants()) do
		local char = player.Character
		local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
		if root ~= nil and root:IsA("BasePart") then
			local flat =
				Vector3.new(root.Position.X - targetPos.X, 0, root.Position.Z - targetPos.Z)
			if flat.Magnitude <= bestDist then
				bestDist = flat.Magnitude
				grabbed = player
			end
		end
	end
	if grabbed == nil then
		sendState({
			Event = "ClawThrown",
			Position = targetPos,
			Hits = {},
			Phase = phaseIndex,
		})
		return
	end
	local victim = grabbed
	local vChar = victim.Character
	local vRoot = if vChar ~= nil then vChar:FindFirstChild("HumanoidRootPart") else nil
	local vHum = if vChar ~= nil then vChar:FindFirstChildOfClass("Humanoid") else nil
	if vRoot ~= nil and vRoot:IsA("BasePart") then
		vRoot.Anchored = true
		local liftPos = Vector3.new(
			bossOrigin.X + (if math.random() > 0.5 then 8 else -8),
			Boss66Config.Coordinates.BossArenaFloorY + 14,
			bossOrigin.Z + 12
		)
		vRoot.CFrame = CFrame.new(liftPos)
	end
	if vHum ~= nil then
		vHum.PlatformStand = true
	end
	sendState({
		Event = "ClawGrabbed",
		VictimName = victim.DisplayName,
		VictimUserId = victim.UserId,
		Position = targetPos,
		Duration = cfg.HoldSeconds,
		Phase = phaseIndex,
	})
	RoundClock.Wait(cfg.HoldSeconds)
	-- Always unanchor victim cleanly even if phase changed or stunned
	if vRoot ~= nil and vRoot.Parent ~= nil and vRoot:IsA("BasePart") then
		vRoot.Anchored = false
	end
	if vHum ~= nil and vHum.Parent ~= nil then
		vHum.PlatformStand = false
	end
	if victim.Parent ~= Players then
		return
	end
	local center = Boss66Config.Coordinates.BossArena
	local throwDir = Vector3.new((if math.random() > 0.5 then 1 else -1) * 0.65, 0, 1).Unit
	local launchPos = if vRoot ~= nil and vRoot.Parent ~= nil then vRoot.Position else center
	applyImpulseToPlayer(
		victim,
		Vector3.new(throwDir.X * cfg.ThrowHorizontal, cfg.ThrowUp, throwDir.Z * cfg.ThrowHorizontal)
	)
	ReviveService.DownPlayer(victim)
	sendState({
		Event = "ClawThrown",
		VictimName = victim.DisplayName,
		Position = launchPos,
		Hits = { victim.DisplayName },
		Phase = phaseIndex,
	})
end

local function doFloorHammer(
	phaseIndex: number,
	trove: any,
	mount: Boss66Config.AttackMountDef,
	targetPos: Vector3
)
	local cfg = Boss66Config.Attacks.FloorHammer
	local epoch = _attackEpoch
	local sourcePos = resolveMountPos(mount)
	sendState({
		Event = "Telegraph",
		Attack = "FloorHammer",
		Position = targetPos,
		Radius = cfg.Radius,
		Duration = cfg.TelegraphSeconds,
		TelegraphSeconds = cfg.TelegraphSeconds,
		Phase = phaseIndex,
		SourceType = "FloorHatch",
		SourceName = mount.Name,
		SourcePosition = sourcePos,
	})
	RoundClock.Wait(cfg.TelegraphSeconds)
	if
		not _active
		or _phase ~= phaseIndex
		or _stunned
		or epoch ~= _attackEpoch
		or trove ~= _cycleTrove
	then
		return
	end
	local hits: { string } = {}
	for _, player in ipairs(getAliveParticipants()) do
		local char = player.Character
		local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
		if root ~= nil and root:IsA("BasePart") then
			local delta = root.Position - targetPos
			local flat = Vector3.new(delta.X, 0, delta.Z)
			if flat.Magnitude <= cfg.Radius then
				local dir = if flat.Magnitude > 0.2 then flat.Unit else Vector3.new(1, 0, 0)
				applyImpulseToPlayer(
					player,
					Vector3.new(
						dir.X * cfg.KnockbackHorizontal,
						cfg.KnockbackUp,
						dir.Z * cfg.KnockbackHorizontal
					)
				)
				table.insert(hits, player.DisplayName)
				ReviveService.DownPlayer(player)
			end
		end
	end
	sendState({
		Event = "FloorHammerImpact",
		Position = targetPos,
		Radius = cfg.Radius,
		Hits = hits,
		Phase = phaseIndex,
		SourceType = "FloorHatch",
		SourceName = mount.Name,
		SourcePosition = sourcePos,
	})
end

local function doWallBlade(
	phaseIndex: number,
	trove: any,
	mount: Boss66Config.AttackMountDef,
	targetPos: Vector3
)
	local cfg = Boss66Config.Attacks.WallBlade
	local epoch = _attackEpoch
	local sourcePos = resolveMountPos(mount)
	local center = Boss66Config.Coordinates.BossArena
	local rawFwd = Vector3.new(center.X - sourcePos.X, 0, center.Z - sourcePos.Z)
	local forward = if rawFwd.Magnitude > 0.1 then rawFwd.Unit else Vector3.new(0, 0, 1)
	local cosHalf = math.cos(math.rad(cfg.ArcHalfAngleDeg))
	sendState({
		Event = "Telegraph",
		Attack = "WallBlade",
		Position = targetPos,
		Radius = cfg.Range,
		Forward = forward,
		ArcHalfAngleDeg = cfg.ArcHalfAngleDeg,
		Duration = cfg.TelegraphSeconds,
		TelegraphSeconds = cfg.TelegraphSeconds,
		Phase = phaseIndex,
		SourceType = "WallHatch",
		SourceName = mount.Name,
		SourcePosition = sourcePos,
	})
	RoundClock.Wait(cfg.TelegraphSeconds)
	if
		not _active
		or _phase ~= phaseIndex
		or _stunned
		or epoch ~= _attackEpoch
		or trove ~= _cycleTrove
	then
		return
	end
	local swipeDir = Vector3.new(-forward.Z, 0, forward.X)
	local hits: { string } = {}
	for _, player in ipairs(getAliveParticipants()) do
		local char = player.Character
		local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
		if root ~= nil and root:IsA("BasePart") then
			local flat =
				Vector3.new(root.Position.X - sourcePos.X, 0, root.Position.Z - sourcePos.Z)
			if flat.Magnitude <= cfg.Range and flat.Magnitude > 0.1 then
				if flat.Unit:Dot(forward) >= cosHalf then
					applyImpulseToPlayer(
						player,
						Vector3.new(
							swipeDir.X * cfg.SwipeKnockback + forward.X * 18,
							cfg.SwipeUp,
							swipeDir.Z * cfg.SwipeKnockback + forward.Z * 18
						)
					)
					table.insert(hits, player.DisplayName)
					ReviveService.DownPlayer(player)
				end
			end
		end
	end
	sendState({
		Event = "WallBladeSwipe",
		Position = targetPos,
		Radius = cfg.Range,
		Forward = forward,
		ArcHalfAngleDeg = cfg.ArcHalfAngleDeg,
		Hits = hits,
		Phase = phaseIndex,
		SourceType = "WallHatch",
		SourceName = mount.Name,
		SourcePosition = sourcePos,
	})
end

local function doTentacleSlam(phaseIndex: number, trove: any)
	local floorY = Boss66Config.Coordinates.BossArenaFloorY + 2
	local targetPos = randomArenaPoint()
	local alive = getAliveParticipants()
	if #alive > 0 then
		local pick = alive[math.random(1, #alive)]
		local char = pick.Character
		local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
		if root ~= nil and root:IsA("BasePart") then
			targetPos = Vector3.new(root.Position.X, floorY, root.Position.Z)
		end
	end
	if targetPos.Z <= Boss66Config.AttackMounts.BossCloseZThreshold then
		doClawGrabThrow(phaseIndex, trove, targetPos)
		return
	end
	_slamMountCounter += 1
	local useWall = (_slamMountCounter % 2 == 0)
	if useWall then
		local chosen = pickNearestMount(Boss66Config.AttackMounts.WallHatches, targetPos)
		doWallBlade(phaseIndex, trove, chosen, targetPos)
	else
		local chosen = pickNearestMount(Boss66Config.AttackMounts.FloorHatches, targetPos)
		doFloorHammer(phaseIndex, trove, chosen, targetPos)
	end
end

local function doSectorSurge(phaseIndex: number, trove: any)
	local cfg = Boss66Config.Attacks.SectorSurge
	local epoch = _attackEpoch
	local segmentIndex = math.random(1, 3)
	local segmentName = Boss66Config.Scene.FloorSegments[segmentIndex]
	local segment = findBasePart(segmentName)
	local socketDef = Boss66Config.AttackMounts.SurgeSockets[segmentIndex]
	local socketName = if socketDef ~= nil
		then socketDef.Name
		else ("SurgeSocket_" .. tostring(segmentIndex))
	local socketPos = if socketDef ~= nil
		then resolveMountPos(socketDef)
		else Boss66Config.Coordinates.BossArena
	sendState({
		Event = "Telegraph",
		Attack = "SectorSurge",
		SegmentIndex = segmentIndex,
		SegmentName = segmentName,
		SocketName = socketName,
		SocketPosition = socketPos,
		Duration = cfg.TelegraphSeconds,
		TelegraphSeconds = cfg.TelegraphSeconds,
		Phase = phaseIndex,
	})
	RoundClock.Wait(cfg.TelegraphSeconds)
	if
		not _active
		or _phase ~= phaseIndex
		or _stunned
		or epoch ~= _attackEpoch
		or trove ~= _cycleTrove
	then
		return
	end
	local hits: { string } = {}
	for _, player in ipairs(getAliveParticipants()) do
		local char = player.Character
		local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
		if root ~= nil and root:IsA("BasePart") then
			local onSegment = false
			if segment ~= nil then
				onSegment = isOnFloorSegment(root.Position, segment)
			else
				onSegment = getArenaSector(root.Position) == segmentIndex
			end
			if onSegment then
				table.insert(hits, player.DisplayName)
				ReviveService.DownPlayer(player)
			end
		end
	end
	sendState({
		Event = "SectorSurgeDischarge",
		SegmentIndex = segmentIndex,
		SegmentName = segmentName,
		SocketName = socketName,
		SocketPosition = socketPos,
		Hits = hits,
		Phase = phaseIndex,
	})
end

local function runAttack(attackName: string, phaseIndex: number)
	local trove = _cycleTrove
	if trove == nil then
		return
	end
	trove:Add(task.spawn(function()
		if attackName == "ScanSweep" then
			doScanSweep(phaseIndex, trove)
		elseif attackName == "TentacleSlam" then
			doTentacleSlam(phaseIndex, trove)
		elseif attackName == "SectorSurge" then
			doSectorSurge(phaseIndex, trove)
		end
	end))
end

startAttackLoop = function(phaseIndex: number)
	local trove = _cycleTrove
	if trove == nil then
		return
	end
	local phaseDef = Boss66Config.Phases[phaseIndex]
	if phaseDef == nil then
		return
	end
	trove:Add(task.spawn(function()
		while _active and _phase == phaseIndex and trove == _cycleTrove do
			RoundClock.Wait(phaseDef.AttackInterval)
			if not _active or _phase ~= phaseIndex or trove ~= _cycleTrove then
				break
			end
			if _stunned then
				continue
			end
			local pattern = phaseDef.AttackPattern
			local attackName = pattern[math.random(1, #pattern)]
			runAttack(attackName, phaseIndex)
		end
	end))
end

local function resetTeamAfterWipe(wipePhase: number)
	if not _active or _phase ~= wipePhase then
		return
	end
	local covers = getCoverBases()
	local center = Boss66Config.Coordinates.BossArena
	local floorY = Boss66Config.Coordinates.BossArenaFloorY
	for index, player in ipairs(_participants) do
		if player.Parent == Players then
			ReviveService.RevivePlayer(player)
			local char = player.Character
			if char ~= nil then
				local targetPos: Vector3
				if #covers > 0 then
					local cover = covers[((index - 1) % #covers) + 1]
					local away = center - cover.Position
					local flatAway = Vector3.new(away.X, 0, away.Z)
					local dir = if flatAway.Magnitude > 0.1
						then flatAway.Unit
						else Vector3.new(0, 0, 1)
					targetPos = cover.Position + dir * 4 + Vector3.new(0, 4, 0)
				else
					targetPos = Vector3.new(center.X, floorY + 5, center.Z + 12 + (index - 1) * 3)
				end
				char:PivotTo(CFrame.new(targetPos))
			end
		end
	end
	resetPhaseProgress()
	refreshPrompts()
	local phaseDef = Boss66Config.Phases[_phase]
	sendState({
		Event = "PhaseReset",
		Phase = _phase,
		PhaseTitle = if phaseDef ~= nil then phaseDef.Title else "",
		Line = Boss66Config.Texts.PhaseReset,
	})
end

local function startMonitorLoop()
	local trove = _cycleTrove
	if trove == nil then
		return
	end
	trove:Add(task.spawn(function()
		local wipePending = false
		while _active and trove == _cycleTrove do
			RoundClock.Wait(0.25)
			if not _active or trove ~= _cycleTrove then
				break
			end
			local now = RoundClock.Now()
			if _phase3WindowEndsAt ~= nil and now >= _phase3WindowEndsAt then
				_phase3WindowEndsAt = nil
				_nodes = { [1] = false, [2] = false, [3] = false }
				for index = 1, 3 do
					local nodePart = findBasePart(Boss66Config.Scene.PowerNodes[index])
					if nodePart ~= nil then
						nodePart:SetAttribute("Activated", false)
					end
				end
				refreshPrompts()
				sendState({
					Event = "Phase3WindowExpired",
					Line = Boss66Config.Texts.Phase3WindowExpired,
				})
			end
			if _stunned or wipePending then
				continue
			end
			if allParticipantsDowned() then
				wipePending = true
				local wipePhase = _phase
				trove:Add(task.spawn(function()
					RoundClock.Wait(Boss66Config.Progress.TeamWipeResetDelaySeconds)
					wipePending = false
					if trove ~= _cycleTrove or not _active or _phase ~= wipePhase then
						return
					end
					if not allParticipantsDowned() then
						return
					end
					resetTeamAfterWipe(wipePhase)
				end))
			end
		end
	end))
end

-- ---------------------------------------------------------------------------
-- Trap -> fall -> fight
-- ---------------------------------------------------------------------------

local function moveTrapPart(trove: any, part: BasePart, info: TweenInfo, offset: Vector3)
	if _trapRestore[part] then
		return
	end
	local origin = part.CFrame
	_trapRestore[part] = { CFrame = origin, CanCollide = part.CanCollide }
	part.CanCollide = false
	local tween = TweenService:Create(part, info, { CFrame = origin + offset })
	-- Trove cancels synchronously, including during DelayTime, before restoreTrapdoors.
	trove:Add(tween, "Cancel")
	tween:Play()
end

local function dropFakeGift(trove: any)
	local scene = Boss66Config.Scene
	local map = Workspace:FindFirstChild(scene.MapName)
	local room = map and map:FindFirstChild(scene.FinaleRoomName)
	local gift = room and room:FindFirstChild(scene.FakeGiftName)
	if not gift or not gift:IsA("Model") then
		return
	end
	local primary = gift.PrimaryPart
	if not primary or _trapRestore[primary] then
		return
	end
	local prompt = primary:FindFirstChild(scene.FakeGiftPromptName)
	if prompt and prompt:IsA("ProximityPrompt") then
		_giftPromptRestore[prompt] = prompt.Enabled
		prompt.Enabled = false
	end

	-- At 15% of Quart.Out the opening is ~5.7 studs wide; the gift is 3.05.
	-- Translate all four anchored parts together, finishing below the arena floor.
	local seconds = Boss66Config.Trap.DoorsOpenSeconds
	local info = TweenInfo.new(
		seconds,
		Enum.EasingStyle.Quad,
		Enum.EasingDirection.In,
		0,
		false,
		seconds * 0.15
	)
	local endY = Boss66Config.Coordinates.BossArenaFloorY - primary.Size.Y
	local offset = Vector3.new(0, endY - primary.Position.Y, 0)
	for _, part in gift:GetDescendants() do
		if part:IsA("BasePart") then
			moveTrapPart(trove, part, info, offset)
		end
	end
end

local function openTrapdoors(trove: any)
	local slide = Boss66Config.Scene.TrapdoorSlide
	local doorsMoving = 0
	local tweenInfo = TweenInfo.new(
		Boss66Config.Trap.DoorsOpenSeconds,
		Enum.EasingStyle.Quart,
		Enum.EasingDirection.Out
	)
	for _, name in ipairs(Boss66Config.Scene.Trapdoors) do
		local host = findFirst(name)
		if host ~= nil then
			local offset = if name == "TrapdoorLeft"
				then Vector3.new(-slide, 0, 0)
				else Vector3.new(slide, 0, 0)
			local parts: { BasePart } = {}
			if host:IsA("BasePart") then
				table.insert(parts, host)
			else
				for _, desc in ipairs(host:GetDescendants()) do
					if desc:IsA("BasePart") then
						table.insert(parts, desc)
					end
				end
			end
			for _, part in ipairs(parts) do
				moveTrapPart(trove, part, tweenInfo, offset)
			end
			if #parts > 0 then
				doorsMoving += 1
			end
		end
	end
	if doorsMoving == #Boss66Config.Scene.Trapdoors then
		dropFakeGift(trove)
	end
end

local function restoreTrapdoors()
	for part, saved in pairs(_trapRestore) do
		if part.Parent ~= nil then
			part.CFrame = saved.CFrame
			part.CanCollide = saved.CanCollide
		end
	end
	table.clear(_trapRestore)
	for prompt, enabled in pairs(_giftPromptRestore) do
		if prompt.Parent ~= nil then
			prompt.Enabled = enabled
		end
	end
	table.clear(_giftPromptRestore)
end

local function getArenaLandingPositions(count: number): { Vector3 }
	local center = Boss66Config.Coordinates.BossArena
	local landingY = Boss66Config.Coordinates.BossArenaFloorY
		+ Boss66Config.Trap.LandedHeightAboveFloor
	local positions: { Vector3 } = {}
	local radius = 8
	for index = 1, count do
		local angle = ((index - 1) / math.max(1, count)) * math.pi * 2
		table.insert(
			positions,
			Vector3.new(
				center.X + math.cos(angle) * radius,
				landingY,
				center.Z + math.sin(angle) * radius
			)
		)
	end
	return positions
end

local function transferPlayersToArena()
	_participants = getTeamPlayers()
	local positions = getArenaLandingPositions(#_participants)
	for index, player in ipairs(_participants) do
		local char = player.Character
		if char ~= nil then
			local root = char:FindFirstChild("HumanoidRootPart")
			if root ~= nil and root:IsA("BasePart") then
				root.Anchored = false
				root.AssemblyLinearVelocity = Vector3.zero
				root.AssemblyAngularVelocity = Vector3.zero
			end
			local hum = char:FindFirstChildOfClass("Humanoid")
			char:PivotTo(CFrame.new(positions[index]))
			if hum ~= nil then
				hum.PlatformStand = false
				hum.Health = hum.MaxHealth
			end
		end
	end
	Workspace:SetAttribute("Boss66ArenaActive", true)
end

local function evacuateParticipantsToRoom(participants: { Player })
	if Workspace:GetAttribute("Boss66ArenaActive") ~= true then
		return
	end
	local center = Boss66Config.Coordinates.FinaleNewYearRoom
	for index, player in ipairs(participants) do
		local char = player.Character
		if char ~= nil then
			local root = char:FindFirstChild("HumanoidRootPart")
			if root ~= nil and root:IsA("BasePart") then
				root.Anchored = false
			end
			local offsetX = ((index - 1) % 3 - 1) * 5
			char:PivotTo(CFrame.new(center.X + offsetX, center.Y + 4, center.Z + 6))
		end
	end
	Workspace:SetAttribute("Boss66ArenaActive", false)
end

local function beginFight()
	if not _trapTriggered then
		return
	end
	wireScenePrompts()
	_active = true
	_completed = false
	_phase = 1
	_hp = Boss66Config.Phases[1].HpStart
	resetPhaseProgress()
	Workspace:SetAttribute("Boss66Active", true)
	Workspace:SetAttribute("Boss66Defeated", false)
	Workspace:SetAttribute("Boss66Phase", 1)
	refreshPrompts()
	local phaseDef = Boss66Config.Phases[1]
	sendState({
		Event = "FightStart",
		Phase = 1,
		PhaseTitle = phaseDef.Title,
		Hp = _hp,
		Line = phaseDef.IntroLine,
		NodesRequired = phaseDef.NodesRequired,
	})
	startAttackLoop(1)
	startMonitorLoop()
end

function Boss66Service.SetVictoryCallback(callback: (() -> ())?)
	_onVictory = callback
end

function Boss66Service.TriggerTrap(player: Player): boolean
	if RoundClock.IsPaused() then
		return false
	end
	if _trapTriggered or _active or _completed then
		return false
	end
	if player == nil or player.Parent ~= Players then
		return false
	end
	if ReviveService.IsDowned(player) then
		return false
	end
	local now = RoundClock.Now()
	local last = _trapCooldown[player]
	if last ~= nil and now - last < Boss66Config.Trap.PromptCooldownSeconds then
		return false
	end
	_trapCooldown[player] = now
	_actionCooldown[player] = now
	_trapTriggered = true
	_completed = false
	if _cycleTrove ~= nil then
		_cycleTrove:Clean()
	end
	_cycleTrove = Trove.new()
	local trove = _cycleTrove
	_participants = getTeamPlayers()
	wireScenePrompts()
	sendState({
		Event = "TrapReveal",
		Line = Boss66Config.Texts.TrapReveal,
		ByUserId = player.UserId,
		ByName = player.DisplayName,
	})
	trove:Add(task.spawn(function()
		RoundClock.Wait(Boss66Config.Trap.LineDelaySeconds)
		if trove ~= _cycleTrove or not _trapTriggered then
			return
		end
		sendState({ Event = "VirusReveal", Line = Boss66Config.Texts.VirusReveal })
		openTrapdoors(trove)
		RoundClock.Wait(Boss66Config.Trap.DoorsOpenSeconds)
		if trove ~= _cycleTrove or not _trapTriggered then
			return
		end
		transferPlayersToArena()
		sendState({ Event = "PlayersFalling", Duration = Boss66Config.Trap.FallSeconds })
		RoundClock.Wait(Boss66Config.Trap.FallSeconds)
		if trove ~= _cycleTrove or not _trapTriggered then
			return
		end
		sendState({ Event = "PlayersLanded" })
		beginFight()
	end))
	return true
end

function Boss66Service.GetState(): { [string]: any }
	return buildState()
end

function Boss66Service.IsActive(): boolean
	return _active
end

function Boss66Service.IsCompleted(): boolean
	return _completed
end

function Boss66Service.Abort()
	_victoryRun += 1
	_active = false
	_stunned = false
	_trapTriggered = false
	_completed = false
	_phase = 0
	_hp = Boss66Config.Phases[1].HpStart
	Workspace:SetAttribute("Boss66Active", false)
	Workspace:SetAttribute("Boss66Phase", 0)
	Workspace:SetAttribute("Boss66Defeated", false)
	Workspace:SetAttribute("TrueFinaleActive", false)
	local participants = table.clone(_participants)
	_participants = {}
	resetPhaseProgress()
	table.clear(_nodeCooldown)
	table.clear(_actionCooldown)
	table.clear(_trapCooldown)
	if _cycleTrove ~= nil then
		_cycleTrove:Clean()
		_cycleTrove = nil
	end
	restoreTrapdoors()
	evacuateParticipantsToRoom(participants)
	refreshPrompts()
	sendState({ Event = "Aborted", Active = false })
end

local function handleClientAction(player: Player, payload: unknown)
	if RoundClock.IsPaused() then
		return
	end
	if typeof(payload) ~= "table" then
		return
	end
	local data = payload :: { [string]: any }
	local kind = data.Kind
	if typeof(kind) ~= "string" then
		return
	end
	if kind == "FireFakeGift" then
		Boss66Service.TriggerTrap(player)
		return
	end
	if not consumeActionCooldown(player) then
		return
	end
	if kind == "ActivateNode" then
		local index = data.Index
		if typeof(index) == "number" then
			handleNodeRequest(player, index)
		end
	elseif kind == "ToggleRelay" then
		local index = data.Index
		if typeof(index) == "number" then
			handleRelayRequest(player, index)
		end
	elseif kind == "OverloadLever" or kind == "FinalButton" or kind == "PressAntivirus" then
		handleOverloadRequest(player)
	elseif kind == "RequestState" then
		local evt = RemoteNames.GetEvent(RemoteNames.Events.Boss66StateChanged)
		if evt ~= nil then
			evt:FireClient(player, buildState())
		end
	end
end

local BOSS66_ANIM_FOLDERS = {
	"DezhurnyBoss66Animations",
	"FloorHammer66Animations",
	"WallBlade66Animations",
	"CeilingTurret66Animations",
	"SurgePylon66Animations",
}

local function ensureBoss66AnimFolders()
	local ssAssets = ServerStorage:FindFirstChild("Assets")
	for _, folderName in ipairs(BOSS66_ANIM_FOLDERS) do
		if ReplicatedStorage:FindFirstChild(folderName) == nil and ssAssets ~= nil then
			local src = ssAssets:FindFirstChild(folderName)
			if src ~= nil then
				local clone = src:Clone()
				clone.Parent = ReplicatedStorage
			end
		end
	end
	local map = Workspace:FindFirstChild(Boss66Config.Scene.MapName)
	local arena = if map ~= nil then map:FindFirstChild(Boss66Config.Scene.ArenaName) else nil
	local rig = if arena ~= nil then arena:FindFirstChild(Boss66Config.Scene.BossRig) else nil
	if rig ~= nil and rig:IsA("Model") then
		rig:SetAttribute("KfsAnimFolder", "DezhurnyBoss66Animations")
		rig:SetAttribute("KfsLocoClip", "Idle")
		rig:SetAttribute("KfsLocoSpeed", 1)
	end
end

function Boss66Service.Init()
	if _initialized then
		return
	end
	_initialized = true
	Workspace:SetAttribute("Boss66Active", false)
	Workspace:SetAttribute("Boss66Defeated", false)
	Workspace:SetAttribute("Boss66Phase", 0)
	Workspace:SetAttribute("Boss66ArenaActive", false)
	Workspace:SetAttribute("TrueFinaleActive", false)
	ensureBoss66AnimFolders()
end

function Boss66Service.Start()
	if _started then
		return
	end
	_started = true
	FinaleService.SetBossTrapHandler(function(player: Player)
		Boss66Service.TriggerTrap(player)
	end)
	Boss66Service.SetVictoryCallback(function()
		FinaleService.StartTrueCelebration()
	end)
	local actionEvt = RemoteNames.GetEvent(RemoteNames.Events.Boss66Action)
	if actionEvt ~= nil then
		_serviceTrove:Connect(actionEvt.OnServerEvent, handleClientAction)
	end
	_serviceTrove:Connect(Players.PlayerRemoving, function(player: Player)
		_actionCooldown[player] = nil
		_nodeCooldown[player] = nil
		_relayDebounce[player] = nil
		_trapCooldown[player] = nil
		for index = #_participants, 1, -1 do
			if _participants[index] == player then
				table.remove(_participants, index)
			end
		end
	end)
	wireScenePrompts()
end

function Boss66Service.Destroy()
	Boss66Service.Abort()
	_serviceTrove:Clean()
	table.clear(_connectedPrompts)
	_promptNodes = {}
	_promptRelays = {}
	_promptLever = nil
	_started = false
end

return Boss66Service
