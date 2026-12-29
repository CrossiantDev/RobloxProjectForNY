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
local DialogueService = require(script.Parent.DialogueService)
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
local _introLocked = false
local _wipeRecovering = false
local _completed = false
local _victoryRun = 0
local _attackEpoch = 0
local _phase = 0
local _hp = Boss66Config.Phases[1].HpStart
local _slamMountCounter = 0
local _leverReadyAnnounced = false
local _phase3AllNodesSynced = false
local _phase2QuietPlayed = false
local _activeTelegraphCount = 0

local _participants: { Player } = {}
local _nodes: { [number]: boolean } = { [1] = false, [2] = false, [3] = false }
local _relays: { [number]: boolean } = { [1] = false, [2] = false, [3] = false }
local _phase3WindowEndsAt: number? = nil

local _actionCooldown: { [Player]: number } = {}
local _nodeCooldown: { [Player]: number } = {}
local _relayDebounce: { [Player]: { [number]: number } } = {}
local _trapCooldown: { [Player]: number } = {}
local _attackDelayUntil = 0
local _nextAttackAt = 0
local _requestedAttack: string? = nil
local _activeAttackName = ""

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

local function isInsideArena(position: Vector3): boolean
	local coords = Boss66Config.Coordinates
	local center = coords.BossArena
	local radius = coords.BossArenaDiameter * 0.5 + 4
	local dx = position.X - center.X
	local dz = position.Z - center.Z
	if dx * dx + dz * dz > radius * radius then
		return false
	end
	local minY = coords.BossArenaFloorY - 10
	local maxY = coords.BossArenaCeilingY + 10
	return position.Y >= minY and position.Y <= maxY
end

local function isParticipantAlive(player: Player): boolean
	if player.Parent ~= Players or Carry.Has(player) or ReviveService.IsDowned(player) then
		return false
	end
	local char = player.Character
	if char == nil then
		return false
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum == nil or hum.Health <= 0 then
		return false
	end
	local root = char:FindFirstChild("HumanoidRootPart")
	if root == nil or not root:IsA("BasePart") then
		return false
	end
	return isInsideArena(root.Position)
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

local function pruneParticipants(): number
	local team = getTeamPlayers()
	for index = #_participants, 1, -1 do
		local player = _participants[index]
		if player.Parent ~= Players or table.find(team, player) == nil then
			table.remove(_participants, index)
			Carry.Cancel(player)
		end
	end
	return #_participants
end

local function getPhaseNodesRequired(phaseDef: Boss66Config.PhaseDef?): number
	if phaseDef == nil then
		return 0
	end
	if phaseDef.Index == 3 then
		local aliveCount = #getAliveParticipants()
		if aliveCount > 0 and aliveCount < phaseDef.NodesRequired then
			return aliveCount
		end
	end
	return phaseDef.NodesRequired
end

local function getPhase3WindowSeconds(aliveCount: number): number
	local cfg = Boss66Config.Overload
	if aliveCount >= Boss66Config.TeamSize then
		return cfg.Phase3TeamSyncSeconds
	end
	local perNode = Boss66Config.Prompts.PowerNodeHold + cfg.NodeCooldownSeconds
	local scaled = aliveCount * perNode
		+ cfg.Phase3AliveMarginSeconds
		+ cfg.Phase3SoloBaseMarginSeconds
	return math.min(scaled, cfg.Phase3HoldWindowSeconds)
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
		NodesRequired = getPhaseNodesRequired(phaseDef),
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
	_phase3AllNodesSynced = false
	_leverReadyAnnounced = false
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
	local phaseActive = _active
		and not _stunned
		and not _introLocked
		and not _wipeRecovering
		and phaseDef ~= nil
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
	local nodesRequired = getPhaseNodesRequired(phaseDef)
	local activeNodes = countActiveNodes()
	if _phase == 3 then
		local aliveCount = math.max(1, #getAliveParticipants())
		local windowSeconds = getPhase3WindowSeconds(aliveCount)
		if _phase3WindowEndsAt == nil or now > _phase3WindowEndsAt then
			_phase3WindowEndsAt = now + windowSeconds
		end
		if activeNodes >= nodesRequired then
			_phase3AllNodesSynced = true
			_phase3WindowEndsAt = math.max(
				_phase3WindowEndsAt or 0,
				now + Boss66Config.Overload.Phase3PostSyncHoldSeconds
			)
		end
	end
	refreshPrompts()
	local payload: { [string]: any } = {
		Event = "NodeActivated",
		NodeIndex = index,
		ByName = player.DisplayName,
		NodesActive = activeNodes,
		NodesRequired = nodesRequired,
		Phase = _phase,
	}
	if _phase == 3 and activeNodes >= nodesRequired then
		payload.Line = Boss66Config.Texts.FinalButtonHint
	end
	sendState(payload)
	if not _leverReadyAnnounced then
		if _phase == 2 and activeNodes >= nodesRequired and countActiveRelays() >= 3 then
			_leverReadyAnnounced = true
			DialogueService.PlayVoice("F_BS16", {
				Targets = _participants,
				Priority = DialogueService.Priority.Story,
				Portrait = "Kiosk",
			})
		elseif _phase == 3 and activeNodes >= nodesRequired then
			_leverReadyAnnounced = true
			DialogueService.PlayVoice("F_BS15", {
				Targets = _participants,
				Priority = DialogueService.Priority.Danger,
				Portrait = "KioskHappy",
			})
		end
	end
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
	local phaseDef = Boss66Config.Phases[_phase]
	if
		not _leverReadyAnnounced
		and _phase == 2
		and phaseDef ~= nil
		and countActiveNodes() >= getPhaseNodesRequired(phaseDef)
		and countActiveRelays() >= 3
	then
		_leverReadyAnnounced = true
		DialogueService.PlayVoice("F_BS16", {
			Targets = _participants,
			Priority = DialogueService.Priority.Story,
			Portrait = "Kiosk",
		})
	end
	return true
end

local function finishVictory()
	local trove = _cycleTrove
	if not _active then
		return
	end
	_active = false
	_stunned = false
	_introLocked = false
	_wipeRecovering = false
	_completed = true
	_hp = 0
	DialogueService.CancelAll("BossDefeated")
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
		-- Omit contradictory legacy RebootApology; TrueFinale room starts F_FN01 -> FIN_01.
		sendState({
			Event = "Reboot2027",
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

local startAttackLoop: (number, number?) -> ()

local function advanceToPhase(nextPhase: number, firstAttackDelayOverride: number?)
	local phaseDef = Boss66Config.Phases[nextPhase]
	if phaseDef == nil then
		finishVictory()
		return
	end
	_requestedAttack = nil
	_phase = nextPhase
	_hp = phaseDef.HpStart
	resetPhaseProgress()
	Workspace:SetAttribute("Boss66Phase", nextPhase)
	refreshPrompts()
	local screenMode = if nextPhase == 1
		then Boss66Config.Texts.ScreenModes.Angry
		elseif nextPhase == 2 then Boss66Config.Texts.ScreenModes.Dezhurny
		else Boss66Config.Texts.ScreenModes.Dezhurny
	sendState({
		Event = "PhaseChanged",
		Phase = nextPhase,
		PhaseTitle = phaseDef.Title,
		Hp = _hp,
		Line = phaseDef.IntroLine,
		NodesRequired = getPhaseNodesRequired(phaseDef),
		ScreenMode = screenMode,
	})
	startAttackLoop(nextPhase, firstAttackDelayOverride)
	if nextPhase == 2 and not _phase2QuietPlayed then
		local trove = _cycleTrove
		if trove ~= nil then
			trove:Add(task.spawn(function()
				RoundClock.Wait(Boss66Config.VoiceTiming.Phase2QuietLineDelay)
				if
					trove ~= _cycleTrove
					or not _active
					or _phase ~= 2
					or _stunned
					or _phase2QuietPlayed
				then
					return
				end
				if _activeTelegraphCount == 0 and not DialogueService.IsStoryOrAlertBusy() then
					_phase2QuietPlayed = true
					DialogueService.PlayVoice("F_BS08", {
						Targets = _participants,
						Priority = DialogueService.Priority.Reaction,
						Portrait = "KioskGlitch",
					})
				end
			end))
		end
	end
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
	local vt = Boss66Config.VoiceTiming
	if phaseDef.Index == 3 then
		-- Immediately interrupt F_BS15 when antivirus is triggered.
		DialogueService.CancelAll("AntivirusPressed")
	end
	local stunDuration = if phaseDef.Index == 2
		then vt.Phase2To3UnlockAt
		else Boss66Config.Overload.StunSeconds
	sendState({
		Event = "OverloadStunStart",
		Duration = stunDuration,
		Line = Boss66Config.Texts.OverloadLine,
		Hp = _hp,
		Phase = phaseDef.Index,
		ByUserId = player.UserId,
		ByName = player.DisplayName,
		ScreenMode = if phaseDef.Index == 2
			then Boss66Config.Texts.ScreenModes.Dezhurny
			else Boss66Config.Texts.ScreenModes.Overloaded,
	})
	if phaseDef.Index == 1 then
		-- Problem 3: F_BS04 (2.56s) -> Dezhurny breakthrough + short F_BS06 (3.83s).
		DialogueService.PlayVoice("F_BS04", {
			Targets = _participants,
			Priority = DialogueService.Priority.Cutscene,
			Portrait = "KioskGlitch",
			Force = true,
		})
		trove:Add(task.spawn(function()
			RoundClock.Wait(vt.Phase1To2DezhurnyAt)
			if trove ~= _cycleTrove or not _active or _phase ~= 1 then
				return
			end
			sendState({
				Event = "DezhurnyBreakthrough",
				ScreenMode = Boss66Config.Texts.ScreenModes.Dezhurny,
			})
			DialogueService.PlayVoice("F_BS06", {
				Targets = _participants,
				Priority = DialogueService.Priority.Cutscene,
				Portrait = "KioskHappy",
				Force = true,
			})
		end))
		trove:Add(task.spawn(function()
			RoundClock.Wait(Boss66Config.Overload.StunSeconds)
			if trove ~= _cycleTrove or not _active or _phase ~= 1 then
				return
			end
			_stunned = false
			advanceToPhase(2, vt.Phase1To2FirstAttackDelay)
		end))
	elseif phaseDef.Index == 2 then
		-- Problem 4: Dual-voice battle over one kiosk (F_BS10 5.44s -> F_BS11 6.24s -> F_BS12 2.88s).
		DialogueService.PlayVoice("F_BS10", {
			Targets = _participants,
			Priority = DialogueService.Priority.Cutscene,
			Portrait = "KioskSmug",
			Force = true,
		})
		trove:Add(task.spawn(function()
			RoundClock.Wait(vt.Phase2To3VirusHijackAt)
			if trove ~= _cycleTrove or not _active or _phase ~= 2 then
				return
			end
			sendState({
				Event = "VirusCounterHijack",
				ScreenMode = Boss66Config.Texts.ScreenModes.Virus,
			})
			DialogueService.PlayVoice("F_BS11", {
				Targets = _participants,
				Priority = DialogueService.Priority.Cutscene,
				Portrait = "KioskGlitch",
				Force = true,
			})
			RoundClock.Wait(math.max(0.2, vt.Phase2To3UnlockAt - vt.Phase2To3VirusHijackAt))
			if trove ~= _cycleTrove or not _active or _phase ~= 2 then
				return
			end
			_stunned = false
			advanceToPhase(3, vt.Phase2To3FirstAttackDelay)
			DialogueService.PlayVoice("F_BS12", {
				Targets = _participants,
				Priority = DialogueService.Priority.Cutscene,
				Portrait = "KioskHappy",
				Force = true,
			})
		end))
	else
		trove:Add(task.spawn(function()
			RoundClock.Wait(Boss66Config.Overload.StunSeconds)
			if trove ~= _cycleTrove or not _active or _phase ~= phaseDef.Index then
				return
			end
			_stunned = false
			if nextPhase > #Boss66Config.Phases then
				finishVictory()
			else
				advanceToPhase(nextPhase, nil)
			end
		end))
	end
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
	local nodesRequired = getPhaseNodesRequired(phaseDef)
	if activeNodes < nodesRequired then
		local reason =
			string.format("Нужно энергоузлов: %d/%d", activeNodes, nodesRequired)
		sendState({ Event = "ActionDenied", Reason = reason })
		if _phase == 1 then
			-- Phase 1 before Dezhurny breakthrough: text-only cue, no Dezhurny voice!
			DialogueService.ShowTextCue(
				"Не все узлы! Включайте остальные!",
				{
					Targets = { player },
					SfxId = "ShopError",
					Duration = 2.6,
				}
			)
		else
			DialogueService.PlayVoice("F_BS03", {
				Targets = _participants,
				Priority = DialogueService.Priority.Hint,
				CooldownKey = "Boss_BS03",
				CooldownSec = 8,
			})
		end
		return false
	end
	if phaseDef.RequiresRelayReset and countActiveRelays() < 3 then
		sendState({
			Event = "ActionDenied",
			Reason = "Сначала сбросьте все 3 реле!",
		})
		DialogueService.PlayVoice("F_BS07", {
			Targets = _participants,
			Priority = DialogueService.Priority.Hint,
			CooldownKey = "Boss_BS07",
			CooldownSec = 8,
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
	local simStart = RoundClock.Now()
	local startedAt = RoundClock.ToServerTime(simStart)
	local turrets = Boss66Config.AttackMounts.TurretMounts
	local turretNames: { string } = {}
	local sourcePositions: { Vector3 } = { bossPos }
	local rayOrigins: { Vector3 } = { bossPos }
	local function addTurret(def: Boss66Config.AttackMountDef?)
		if def == nil then
			return
		end
		local mountPos = resolveMountPos(def)
		table.insert(turretNames, def.Name)
		table.insert(sourcePositions, mountPos)
		-- Cover is evaluated from the actual lens front at SweepEnd (frame 96).
		local origin = Motion.OpticRay(Motion.Turret(mountPos), cfg.SweepEnd)
		table.insert(rayOrigins, origin)
	end
	if phaseIndex == 1 then
		addTurret(turrets[1])
	elseif phaseIndex >= 3 then
		addTurret(turrets[1])
		addTurret(turrets[3])
	end
	sendState({
		Event = "Telegraph",
		Attack = "ScanSweep",
		Duration = cfg.TelegraphSeconds,
		TelegraphSeconds = cfg.TelegraphSeconds,
		ClipDuration = cfg.DurationSeconds,
		SweepStart = cfg.TelegraphSeconds,
		SweepEnd = cfg.SweepEnd,
		Retract = cfg.Retract,
		StartedAt = startedAt,
		Phase = phaseIndex,
		TurretNames = turretNames,
		SourcePositions = sourcePositions,
	})
	RoundClock.Wait(math.max(0, simStart + cfg.SweepEnd - RoundClock.Now()))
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
		for _, origin in ipairs(rayOrigins) do
			if not isPlayerCovered(player, origin) then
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
		StartedAt = RoundClock.ToServerTime(simStart + cfg.SweepEnd),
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

local function makeFallbackClawPath(cfg: any): (number) -> Vector3
	local base = CFrame.new(cfg.FallbackPivot)
	local grab = base:PointToWorldSpace(cfg.FallbackGrab)
	local release = base:PointToWorldSpace(cfg.FallbackRelease)
	return function(t: number): Vector3
		local u =
			math.clamp((t - cfg.TelegraphSeconds) / (cfg.ThrowAt - cfg.TelegraphSeconds), 0, 1)
		u = u * u * (3 - 2 * u)
		return grab:Lerp(release, u)
	end
end

local function doClawGrabThrow(phaseIndex: number, trove: any, targetPos: Vector3)
	local cfg = Boss66Config.Attacks.ClawGrabThrow
	local epoch = _attackEpoch
	local bossOrigin = getBossOrigin()
	local preWarn = cfg.PreTelegraphSeconds or 0
	local simStart = RoundClock.Now() + preWarn
	local startedAt = RoundClock.ToServerTime(simStart)
	sendState({
		Event = "Telegraph",
		Attack = "ClawGrabThrow",
		Position = targetPos,
		Radius = cfg.GrabRadius,
		Duration = preWarn + cfg.TelegraphSeconds,
		PreTelegraphSeconds = preWarn,
		TelegraphSeconds = cfg.TelegraphSeconds,
		ClipDuration = cfg.DurationSeconds,
		GrabAt = cfg.TelegraphSeconds,
		ThrowAt = cfg.ThrowAt,
		StartedAt = startedAt,
		Phase = phaseIndex,
		SourceType = "BossArms",
		SourceName = Boss66Config.Scene.BossRig,
		SourcePosition = bossOrigin,
	})
	RoundClock.Wait(math.max(0, simStart + cfg.TelegraphSeconds - RoundClock.Now()))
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
		RoundClock.Wait(math.max(0, simStart + cfg.ThrowAt - RoundClock.Now()))
		if trove ~= _cycleTrove or epoch ~= _attackEpoch or not _active then
			return
		end
		sendState({
			Event = "ClawThrown",
			Position = targetPos,
			Hits = {},
			Phase = phaseIndex,
			StartedAt = RoundClock.ToServerTime(simStart + cfg.ThrowAt),
		})
		return
	end
	local victim = grabbed
	local rig = findFirst(Boss66Config.Scene.BossRig)
	local path = Claw.GetPath(rig) or makeFallbackClawPath(cfg)
	local hold = Carry.Begin(victim)
	if hold == nil then
		return
	end
	local function clawTime(): number
		return math.clamp(RoundClock.Now() - simStart, cfg.TelegraphSeconds, cfg.ThrowAt)
	end
	hold.Root.CFrame = CFrame.new(path(clawTime())) * hold.Start.Rotation
	sendState({
		Event = "ClawGrabbed",
		VictimName = victim.DisplayName,
		VictimUserId = victim.UserId,
		Position = targetPos,
		Duration = cfg.ThrowAt - cfg.TelegraphSeconds,
		StartedAt = startedAt,
		Phase = phaseIndex,
	})
	while true do
		local nowSim = RoundClock.Now()
		local t = math.min(nowSim - simStart, cfg.ThrowAt)
		if
			not _active
			or _phase ~= phaseIndex
			or _stunned
			or epoch ~= _attackEpoch
			or trove ~= _cycleTrove
			or not Carry.Valid(hold)
		then
			Carry.Release(hold, true)
			return
		end
		hold.Root.CFrame = CFrame.new(path(t)) * hold.Start.Rotation
		if t >= cfg.ThrowAt - 1e-4 then
			break
		end
		RoundClock.Wait(math.min(0.02, math.max(0, simStart + cfg.ThrowAt - nowSim)))
	end
	if not Carry.Valid(hold) then
		Carry.Release(hold, true)
		return
	end
	local releasePos = path(cfg.ThrowAt)
	local previousPos = path(cfg.ThrowAt - 1 / 30)
	hold.Root.CFrame = CFrame.new(releasePos) * hold.Start.Rotation
	local center = Boss66Config.Coordinates.BossArena
	local inward = Vector3.new(center.X - releasePos.X, 0, center.Z - releasePos.Z)
	inward = if inward.Magnitude > 0.1 then inward.Unit else Vector3.new(0, 0, 1)
	local tangent = releasePos - previousPos
	local direction = Vector3.new(tangent.X, 0, tangent.Z)
	direction = if direction.Magnitude > 0.05 then direction.Unit else inward
	if direction:Dot(inward) < cfg.InwardBias then
		local blended = direction * 0.25 + inward * 0.75
		direction = if blended.Magnitude > 0.05 then blended.Unit else inward
	end
	Carry.Release(hold, false)
	applyImpulseToPlayer(
		victim,
		Vector3.new(
			direction.X * cfg.ThrowHorizontal,
			cfg.ThrowUp,
			direction.Z * cfg.ThrowHorizontal
		)
	)
	ReviveService.DownPlayer(victim)
	sendState({
		Event = "ClawThrown",
		VictimName = victim.DisplayName,
		Position = releasePos,
		Direction = direction,
		Hits = { victim.DisplayName },
		Phase = phaseIndex,
		StartedAt = RoundClock.ToServerTime(simStart + cfg.ThrowAt),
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
	local simStart = RoundClock.Now()
	local startedAt = RoundClock.ToServerTime(simStart)
	local mountCF, impactPos = Motion.Hammer(sourcePos, targetPos)
	sendState({
		Event = "Telegraph",
		Attack = "FloorHammer",
		Position = impactPos,
		Facing = mountCF.LookVector,
		Radius = cfg.Radius,
		Duration = cfg.TelegraphSeconds,
		TelegraphSeconds = cfg.TelegraphSeconds,
		ClipDuration = cfg.DurationSeconds,
		StartedAt = startedAt,
		Phase = phaseIndex,
		SourceType = "FloorHatch",
		SourceName = mount.Name,
		SourcePosition = sourcePos,
	})
	RoundClock.Wait(math.max(0, simStart + cfg.TelegraphSeconds - RoundClock.Now()))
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
			local delta = root.Position - impactPos
			local flat = Vector3.new(delta.X, 0, delta.Z)
			if flat.Magnitude <= cfg.Radius then
				local dir = if flat.Magnitude > 0.2 then flat.Unit else mountCF.LookVector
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
		Position = impactPos,
		Facing = mountCF.LookVector,
		Radius = cfg.Radius,
		Hits = hits,
		Phase = phaseIndex,
		StartedAt = RoundClock.ToServerTime(simStart + cfg.TelegraphSeconds),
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
	local simStart = RoundClock.Now()
	local startedAt = RoundClock.ToServerTime(simStart)
	-- At Impact (1.4 s) the carriage has lowered to floor+4.5 (-45.5), while
	-- the warning uses the same origin, forward and sector projected on the floor.
	local workingCF = Motion.BladeMount(sourcePos, cfg.TelegraphSeconds)
	local forward = Vector3.new(workingCF.LookVector.X, 0, workingCF.LookVector.Z)
	forward = if forward.Magnitude > 0.01 then forward.Unit else Vector3.new(0, 0, 1)
	sendState({
		Event = "Telegraph",
		Attack = "WallBlade",
		Position = targetPos,
		Radius = cfg.Range,
		Forward = forward,
		ArcHalfAngleDeg = cfg.ArcHalfAngleDeg,
		WorkingPosition = workingCF.Position,
		Duration = cfg.TelegraphSeconds,
		TelegraphSeconds = cfg.TelegraphSeconds,
		ClipDuration = cfg.DurationSeconds,
		StartedAt = startedAt,
		Phase = phaseIndex,
		SourceType = "WallHatch",
		SourceName = mount.Name,
		SourcePosition = sourcePos,
	})
	RoundClock.Wait(math.max(0, simStart + cfg.TelegraphSeconds - RoundClock.Now()))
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
		if root ~= nil and root:IsA("BasePart") and Motion.InBlade(workingCF, root.Position) then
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
	sendState({
		Event = "WallBladeSwipe",
		Position = targetPos,
		Radius = cfg.Range,
		Forward = forward,
		ArcHalfAngleDeg = cfg.ArcHalfAngleDeg,
		WorkingPosition = workingCF.Position,
		Hits = hits,
		Phase = phaseIndex,
		StartedAt = RoundClock.ToServerTime(simStart + cfg.TelegraphSeconds),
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
	_slamMountCounter += 1
	if
		targetPos.Z <= Boss66Config.AttackMounts.BossCloseZThreshold
		and (_slamMountCounter % 2 == 1)
	then
		doClawGrabThrow(phaseIndex, trove, targetPos)
		return
	end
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
	local socketDef = Boss66Config.AttackMounts.SurgeSockets[segmentIndex]
	local socketName = if socketDef ~= nil
		then socketDef.Name
		else ("SurgeSocket_" .. tostring(segmentIndex))
	local socketPos = if socketDef ~= nil
		then resolveMountPos(socketDef)
		else Boss66Config.Coordinates.BossArena
	local simStart = RoundClock.Now()
	local startedAt = RoundClock.ToServerTime(simStart)
	local frame = Motion.SurgeFrame(segmentIndex)
	sendState({
		Event = "Telegraph",
		Attack = "SectorSurge",
		SegmentIndex = segmentIndex,
		SegmentName = segmentName,
		SocketName = socketName,
		SocketPosition = socketPos,
		Duration = cfg.TelegraphSeconds,
		TelegraphSeconds = cfg.TelegraphSeconds,
		ClipDuration = cfg.DurationSeconds,
		PylonDuration = cfg.PylonDuration,
		Peak = cfg.Peak,
		StartedAt = startedAt,
		Phase = phaseIndex,
	})
	RoundClock.Wait(math.max(0, simStart + cfg.TelegraphSeconds - RoundClock.Now()))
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
		if root ~= nil and root:IsA("BasePart") and Motion.InSurge(frame, root.Position) then
			table.insert(hits, player.DisplayName)
			ReviveService.DownPlayer(player)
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
		StartedAt = RoundClock.ToServerTime(simStart + cfg.TelegraphSeconds),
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

startAttackLoop = function(phaseIndex: number, firstAttackDelayOverride: number?)
	local trove = _cycleTrove
	if trove == nil then
		return
	end
	local phaseDef = Boss66Config.Phases[phaseIndex]
	if phaseDef == nil then
		return
	end
	trove:Add(task.spawn(function()
		local step = 0
		while _active and _phase == phaseIndex and trove == _cycleTrove do
			local intervalMult = math.clamp(
				tonumber(Workspace:GetAttribute("Bal_S5_AttackInterval")) or 1.0,
				0.5,
				2.0
			)
			local delaySec = if step == 0
				then (firstAttackDelayOverride or Boss66Config.Overload.FirstAttackDelaySeconds or 1.2)
				else phaseDef.AttackInterval * intervalMult
			_nextAttackAt = RoundClock.Now() + delaySec
			RoundClock.Wait(delaySec)
			if not _active or _phase ~= phaseIndex or trove ~= _cycleTrove then
				break
			end
			if RoundClock.Now() < _attackDelayUntil then
				local waitLeft = math.max(0.2, _attackDelayUntil - RoundClock.Now())
				_nextAttackAt = _attackDelayUntil
				RoundClock.Wait(waitLeft)
				if not _active or _phase ~= phaseIndex or trove ~= _cycleTrove then
					break
				end
			end
			if _stunned or _introLocked or _wipeRecovering then
				continue
			end
			local pattern = phaseDef.AttackPattern
			step += 1
			local attackName = _requestedAttack or pattern[((step - 1) % #pattern) + 1]
			_requestedAttack = nil
			_activeAttackName = attackName
			_activeTelegraphCount += 1
			task.delay(2.5, function()
				_activeTelegraphCount = math.max(0, _activeTelegraphCount - 1)
				if _activeTelegraphCount == 0 then
					_activeAttackName = ""
				end
			end)
			runAttack(attackName, phaseIndex)
		end
	end))
end

local function resetTeamAfterWipe(wipePhase: number)
	if not _active or _phase ~= wipePhase then
		return
	end
	DialogueService.CancelAll("BossWipe")
	_requestedAttack = nil
	_wipeRecovering = true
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
	DialogueService.PlayVoice(if _phase == 1 then "F_BS05" else "F_BS14", {
		Targets = _participants,
		Priority = DialogueService.Priority.Cutscene,
		Portrait = if _phase == 1 then "KioskGlitch" else "KioskCreepy",
		Force = true,
	})
	local trove = _cycleTrove
	if trove ~= nil then
		trove:Add(task.delay(Boss66Config.VoiceTiming.WipeRecoverDelay, function()
			if trove == _cycleTrove and _active then
				_wipeRecovering = false
				refreshPrompts()
			end
		end))
	else
		_wipeRecovering = false
	end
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
			if pruneParticipants() == 0 then
				Boss66Service.Abort()
				break
			end
			local now = RoundClock.Now()
			if _phase3WindowEndsAt ~= nil and now >= _phase3WindowEndsAt then
				local wasSynced = _phase3AllNodesSynced
				_phase3WindowEndsAt = nil
				_phase3AllNodesSynced = false
				_leverReadyAnnounced = false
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
				if not wasSynced then
					DialogueService.PlayVoice("F_BS13", {
						Targets = _participants,
						Priority = DialogueService.Priority.Story,
						CooldownKey = "Boss_BS13",
						CooldownSec = 6,
					})
				end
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
	local trap = Boss66Config.Trap
	local landingY = Boss66Config.Coordinates.BossArenaFloorY + trap.MatHeight + trap.RootHeight
	local positions: { Vector3 } = {}
	for index = 1, count do
		local angle = ((index - 1) / math.max(1, count)) * math.pi * 2
		table.insert(
			positions,
			Vector3.new(
				center.X + math.cos(angle) * trap.LandingRadius,
				landingY,
				center.Z + math.sin(angle) * trap.LandingRadius
			)
		)
	end
	return positions
end

local function getShaftSlots(count: number): { Vector3 }
	local center = Boss66Config.Coordinates.BossArena
	local offset = Boss66Config.Trap.ShaftSlotOffset
	local quadrants = {
		Vector2.new(1, 1),
		Vector2.new(-1, 1),
		Vector2.new(-1, -1),
		Vector2.new(1, -1),
	}
	local slots: { Vector3 } = {}
	for index = 1, count do
		local q = quadrants[((index - 1) % #quadrants) + 1]
		table.insert(slots, Vector3.new(center.X + q.X * offset, 0, center.Z + q.Y * offset))
	end
	return slots
end

local function getCutsceneTeam(initiator: Player): { Player }
	local team = getTeamPlayers()
	local ordered: { Player } = {}
	if table.find(team, initiator) ~= nil then
		table.insert(ordered, initiator)
	end
	for _, player in ipairs(team) do
		if #ordered >= Boss66Config.TeamSize then
			break
		end
		if player ~= initiator then
			table.insert(ordered, player)
		end
	end
	return ordered
end

local function getCutsceneSlotCFrame(slotIndex: number): CFrame?
	local slot = Boss66Config.Cutscene.Slots[slotIndex]
	if slot == nil then
		return nil
	end
	return slot.CFrame * CFrame.new(0, Boss66Config.Cutscene.RootHeight, 0)
end

local function placeCutsceneParticipants(initiator: Player): ({ [number]: number }, { any })
	local cfg = Boss66Config.Cutscene
	local team = getCutsceneTeam(initiator)
	_participants = team
	local slots: { [number]: number } = {}
	local holds: { any } = {}
	for index, player in ipairs(team) do
		if player:GetAttribute("IsSpectatorHost") == true then
			continue
		end
		local slotIndex = math.min(index, #cfg.Slots)
		slots[player.UserId] = slotIndex
		local char = player.Character
		local slotCF = getCutsceneSlotCFrame(slotIndex)
		if char ~= nil and slotCF ~= nil then
			local root = char:FindFirstChild("HumanoidRootPart")
			if root ~= nil and root:IsA("BasePart") then
				root.Anchored = false
				root.AssemblyLinearVelocity = Vector3.zero
				root.AssemblyAngularVelocity = Vector3.zero
			end
			char:PivotTo(slotCF)
			local hold = Carry.Begin(player)
			if hold ~= nil then
				hold.Root.CFrame = slotCF
				table.insert(holds, hold)
			elseif root ~= nil and root:IsA("BasePart") then
				root.Anchored = true
				root.CFrame = slotCF
				local hum = char:FindFirstChildOfClass("Humanoid")
				if hum ~= nil then
					hum.AutoRotate = false
					hum.PlatformStand = true
				end
				-- Track fallback anchor so release/abort always frees the player.
				table.insert(holds, { FallbackRoot = root, FallbackHum = hum })
			end
		end
	end
	return slots, holds
end

local function releaseCutsceneHolds(holds: { any })
	for _, hold in ipairs(holds) do
		if hold.FallbackRoot ~= nil then
			local r = hold.FallbackRoot :: BasePart
			if r.Parent ~= nil then
				r.Anchored = false
			end
			local h = hold.FallbackHum :: Humanoid?
			if h ~= nil and h.Parent ~= nil then
				h.AutoRotate = true
				h.PlatformStand = false
			end
		else
			Carry.Release(hold, false)
		end
	end
	table.clear(holds)
end

local function startTeamFall(): (any, number)
	local team = getTeamPlayers()
	local participants: { Player } = {}
	for _, player in ipairs(_participants) do
		if player:GetAttribute("IsSpectatorHost") ~= true and table.find(team, player) ~= nil then
			table.insert(participants, player)
		end
	end
	if #participants == 0 then
		for _, player in ipairs(team) do
			if #participants >= Boss66Config.TeamSize then
				break
			end
			if player:GetAttribute("IsSpectatorHost") ~= true then
				table.insert(participants, player)
			end
		end
	end
	_participants = participants
	local positions = getArenaLandingPositions(#_participants)
	local slots = getShaftSlots(#_participants)
	local falls = {}
	local simStart = RoundClock.Now()
	for index, player in ipairs(_participants) do
		local hold = Carry.Begin(player)
		if hold ~= nil then
			table.insert(falls, {
				Hold = hold,
				Start = hold.Start.Position,
				Rotation = hold.Start.Rotation,
				Landing = positions[index],
				Slot = slots[index],
			})
		end
	end
	Workspace:SetAttribute("Boss66ArenaActive", true)
	sendState({
		Event = "PlayersFalling",
		Duration = Boss66Config.Trap.FallSeconds,
		StartedAt = RoundClock.ToServerTime(simStart),
	})
	return falls, simStart
end

local function runTeamFall(trove: any, falls: { any }, simStart: number): boolean
	local duration = Boss66Config.Trap.FallSeconds
	while true do
		if trove ~= _cycleTrove or not _trapTriggered then
			return false
		end
		local elapsed = RoundClock.Now() - simStart
		local fraction = math.clamp(elapsed / duration, 0, 1)
		for _, fall in ipairs(falls) do
			if Carry.Valid(fall.Hold) then
				local pos = Motion.Fall(fall.Start, fall.Landing, fraction, fall.Slot)
				fall.Hold.Root.CFrame = CFrame.new(pos) * fall.Rotation
			else
				Carry.Release(fall.Hold, false)
			end
		end
		if elapsed >= duration then
			break
		end
		RoundClock.Wait(math.min(0.016, math.max(0, simStart + duration - RoundClock.Now())))
	end
	if trove ~= _cycleTrove or not _trapTriggered then
		return false
	end
	for _, fall in ipairs(falls) do
		if Carry.Valid(fall.Hold) then
			local root = fall.Hold.Root
			root.CFrame = CFrame.new(fall.Landing) * fall.Rotation
			Carry.Release(fall.Hold, false)
			root.AssemblyLinearVelocity = Vector3.zero
			root.AssemblyAngularVelocity = Vector3.zero
			local hum = fall.Hold.Humanoid
			if hum.Parent == fall.Hold.Character then
				hum.Health = hum.MaxHealth
			end
		else
			Carry.Release(fall.Hold, false)
		end
	end
	return true
end

local function evacuateParticipantsToRoom(participants: { Player })
	if Workspace:GetAttribute("Boss66ArenaActive") ~= true then
		return
	end
	local center = Boss66Config.Coordinates.FinaleNewYearRoom
	for index, player in ipairs(participants) do
		if player:GetAttribute("IsSpectatorHost") ~= true then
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
	end
	Workspace:SetAttribute("Boss66ArenaActive", false)
end

local function returnParticipantToArena(player: Player)
	if not _active or table.find(_participants, player) == nil then
		return
	end
	local char = player.Character
	if char == nil then
		return
	end
	ReviveService.RevivePlayer(player)
	Carry.Cancel(player)
	local landing = getArenaLandingPositions(1)[1]
	char:PivotTo(CFrame.new(landing))
	local root = char:FindFirstChild("HumanoidRootPart")
	if root ~= nil and root:IsA("BasePart") then
		root.Anchored = false
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
	end
	_nodeCooldown[player] = nil
	_relayDebounce[player] = nil
end

local function beginFight()
	if not _trapTriggered then
		return
	end
	if pruneParticipants() == 0 then
		Boss66Service.Abort()
		return
	end
	wireScenePrompts()
	_active = true
	_completed = false
	_introLocked = true
	_wipeRecovering = false
	_phase2QuietPlayed = false
	_phase = 1
	_hp = Boss66Config.Phases[1].HpStart
	resetPhaseProgress()
	Workspace:SetAttribute("Boss66Active", true)
	Workspace:SetAttribute("Boss66Defeated", false)
	Workspace:SetAttribute("Boss66Phase", 1)
	refreshPrompts()
	local phaseDef = Boss66Config.Phases[1]
	local vt = Boss66Config.VoiceTiming
	sendState({
		Event = "FightStart",
		Phase = 1,
		PhaseTitle = phaseDef.Title,
		Hp = _hp,
		Line = phaseDef.IntroLine,
		NodesRequired = getPhaseNodesRequired(phaseDef),
		ScreenMode = Boss66Config.Texts.ScreenModes.Virus,
		IntroDuration = vt.IntroUnlockAt,
	})
	DialogueService.PlayVoice("F_BS01", {
		Targets = _participants,
		Priority = DialogueService.Priority.Cutscene,
		Portrait = "KioskGlitch",
		Force = true,
	})
	local trove = _cycleTrove
	if trove ~= nil then
		trove:Add(task.spawn(function()
			RoundClock.Wait(vt.IntroLine2At)
			if trove ~= _cycleTrove or not _active or _phase ~= 1 then
				return
			end
			sendState({
				Event = "BossIntroReady",
				ScreenMode = Boss66Config.Texts.ScreenModes.Angry,
			})
			DialogueService.PlayVoice("F_BS02", {
				Targets = _participants,
				Priority = DialogueService.Priority.Cutscene,
				Portrait = "KioskGlitch",
				Force = true,
			})
			RoundClock.Wait(math.max(0.2, vt.IntroUnlockAt - vt.IntroLine2At))
			if trove ~= _cycleTrove or not _active or _phase ~= 1 then
				return
			end
			_introLocked = false
			refreshPrompts()
			startAttackLoop(1, Boss66Config.Overload.FirstAttackDelaySeconds)
		end))
	else
		_introLocked = false
		refreshPrompts()
		startAttackLoop(1, Boss66Config.Overload.FirstAttackDelaySeconds)
	end
	startMonitorLoop()
end

function Boss66Service.SetVictoryCallback(callback: (() -> ())?)
	_onVictory = callback
end

local function canTriggerTrap(player: Player): boolean
	if player.Parent ~= Players or player:GetAttribute("IsSpectatorHost") == true then
		return false
	end
	local team = getTeamPlayers()
	if #team == 0 or table.find(team, player) == nil then
		return false
	end
	-- Studio and explicit OwnerRehearsalPlay keep the QA entry point outside Finale.
	if
		not RunService:IsStudio()
		and player:GetAttribute("OwnerRehearsalPlay") ~= true
		and GameStateService.GetCurrentPhase() ~= "Finale"
	then
		return false
	end
	return true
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
	if not canTriggerTrap(player) then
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
	local team = getTeamPlayers()
	if #team == 0 then
		return false
	end
	_trapCooldown[player] = now
	_actionCooldown[player] = now
	_trapTriggered = true
	_completed = false
	-- Cancel fake-room lines (F_FK01, F_FK02, F_FK04) cleanly before trap cutscene.
	FinaleService.CancelFakeRoomLines()
	DialogueService.CancelAll("TrapTriggered")
	if _cycleTrove ~= nil then
		_cycleTrove:Clean()
	end
	_requestedAttack = nil
	_cycleTrove = Trove.new()
	local trove = _cycleTrove
	wireScenePrompts()
	local cutscene = Boss66Config.Cutscene
	local markers = cutscene.Markers
	local cutsceneSimStart = RoundClock.Now()
	Workspace:SetAttribute("Boss66CutsceneActive", true)
	local cutsceneSlots, cutsceneHolds = placeCutsceneParticipants(player)
	sendState({
		Event = "TrapCutsceneStart",
		Slots = cutsceneSlots,
		Duration = cutscene.TotalDuration,
		TrapOpenAt = markers.TrapOpen,
	})
	sendState({
		Event = "TrapReveal",
		ByUserId = player.UserId,
		ByName = player.DisplayName,
	})
	DialogueService.PlayVoice("F_FK05", {
		Targets = _participants,
		Priority = DialogueService.Priority.Cutscene,
		Portrait = "KioskSmug",
		Force = true,
	})
	trove:Add(task.spawn(function()
		RoundClock.Wait(math.max(0, cutsceneSimStart + markers.RedGlitch - RoundClock.Now()))
		if trove ~= _cycleTrove or not _trapTriggered then
			return
		end
		sendState({ Event = "VirusReveal" })
		DialogueService.PlayVoice("F_FK06", {
			Targets = _participants,
			Priority = DialogueService.Priority.Cutscene,
			Portrait = "KioskCreepy",
			Force = true,
		})
		RoundClock.Wait(math.max(0, cutsceneSimStart + markers.LockClank - RoundClock.Now()))
		if trove ~= _cycleTrove or not _trapTriggered then
			return
		end
		sendState({ Event = "TrapLockClank" })
		-- Pre-stream BossArena66 for all falling participants before trapdoor opens.
		for _, p in ipairs(_participants) do
			if p.Parent == Players and p:GetAttribute("IsSpectatorHost") ~= true then
				task.spawn(function()
					pcall(function()
						p:RequestStreamAroundAsync(Boss66Config.Coordinates.BossArena)
					end)
				end)
			end
		end
		RoundClock.Wait(math.max(0, cutsceneSimStart + markers.TrapOpen - RoundClock.Now()))
		if trove ~= _cycleTrove or not _trapTriggered then
			return
		end
		releaseCutsceneHolds(cutsceneHolds)
		openTrapdoors(trove)
		sendState({ Event = "TrapDoorsOpened" })
		local falls, fallStart = startTeamFall()
		if not runTeamFall(trove, falls, fallStart) then
			return
		end
		sendState({ Event = "PlayersLanded" })
		-- Let the landing camera tail finish cleanly until TotalDuration (10.5s).
		local rem = cutsceneSimStart + cutscene.TotalDuration - RoundClock.Now()
		if rem > 0 then
			RoundClock.Wait(rem)
		end
		if trove ~= _cycleTrove or not _trapTriggered then
			return
		end
		Workspace:SetAttribute("Boss66CutsceneActive", false)
		sendState({ Event = "TrapCutsceneEnd" })
		beginFight()
	end))
	return true
end

function Boss66Service.GetState(): { [string]: any }
	return buildState()
end

function Boss66Service.GetAdminState(): { [string]: any }
	local now = RoundClock.Now()
	local phaseDef = if _phase >= 1 and _phase <= #Boss66Config.Phases
		then Boss66Config.Phases[_phase]
		else nil
	local syncLeft = if _phase3WindowEndsAt ~= nil and _phase3WindowEndsAt > now
		then math.ceil(_phase3WindowEndsAt - now)
		else 0
	return {
		Active = _active,
		Completed = _completed,
		TrapTriggered = _trapTriggered,
		CutsceneActive = Workspace:GetAttribute("Boss66CutsceneActive") == true,
		Phase = _phase,
		PhaseTitle = if phaseDef ~= nil then phaseDef.Title else "",
		Hp = _hp,
		MaxHp = Boss66Config.Phases[1].HpStart,
		Stunned = _stunned,
		IntroLocked = _introLocked,
		WipeRecovering = _wipeRecovering,
		NodesDone = countActiveNodes(),
		NodesNeeded = getPhaseNodesRequired(phaseDef),
		RelaysDone = countActiveRelays(),
		RelaysNeeded = if phaseDef ~= nil and phaseDef.RequiresRelayReset then 3 else 0,
		SyncRemaining = syncLeft,
		QueuedAttack = _requestedAttack,
		ActiveAttack = _activeAttackName,
		NextAttackIn = if _active and _nextAttackAt > now
			then math.ceil(_nextAttackAt - now)
			else 0,
	}
end

-- Override one scheduled slot; keep telegraph, interval and phase restrictions.
function Boss66Service.QueueAttack(name: string, phase: number): boolean
	local def = Boss66Config.Phases[_phase]
	if
		not _active
		or not def
		or _phase ~= phase
		or _wipeRecovering
		or _stunned
		or _introLocked
		or RoundClock.IsPaused()
	then
		return false
	end
	if name ~= "" and not table.find(def.AttackPattern, name) then
		return false
	end
	_requestedAttack = if name == "" then nil else name
	return true
end

function Boss66Service.DelayNextAttack(seconds: number): boolean
	if not _active then
		return false
	end
	local now = RoundClock.Now()
	_attackDelayUntil = math.max(_attackDelayUntil, now) + math.clamp(seconds, 3, 25)
	_nextAttackAt = math.max(_nextAttackAt, _attackDelayUntil)
	return true
end

function Boss66Service.RestartCurrentPhase(): boolean
	if not _active or _phase < 1 or _phase > #Boss66Config.Phases then
		return false
	end
	_attackEpoch += 1
	_stunned = false
	_introLocked = false
	_wipeRecovering = false
	_attackDelayUntil = RoundClock.Now() + 2.0
	local phaseDef = Boss66Config.Phases[_phase]
	_hp = phaseDef.HpStart
	local covers = getCoverBases()
	local center = Boss66Config.Coordinates.BossArena
	local floorY = Boss66Config.Coordinates.BossArenaFloorY
	for index, player in ipairs(_participants) do
		if player.Parent == Players then
			ReviveService.RevivePlayer(player)
			local char = player.Character
			if char ~= nil then
				local targetPos = if #covers > 0
					then covers[((index - 1) % #covers) + 1].Position + Vector3.new(0, 4, 4)
					else Vector3.new(center.X, floorY + 5, center.Z + 12 + (index - 1) * 3)
				char:PivotTo(CFrame.new(targetPos))
			end
		end
	end
	resetPhaseProgress()
	refreshPrompts()
	sendState({
		Event = "PhaseReset",
		Phase = _phase,
		PhaseTitle = phaseDef.Title,
		Hp = _hp,
		Line = phaseDef.IntroLine,
		NodesRequired = getPhaseNodesRequired(phaseDef),
	})
	startAttackLoop(_phase, 2.5)
	return true
end

function Boss66Service.AdminStartFightDirect(initiator: Player): boolean
	if initiator.Parent ~= Players then
		return false
	end
	if _active then
		return false
	end
	if _cycleTrove ~= nil then
		_cycleTrove:Clean()
	end
	_requestedAttack = nil
	_cycleTrove = Trove.new()
	_trapTriggered = true
	_completed = false
	_participants = getTeamPlayers()
	if #_participants == 0 and initiator:GetAttribute("IsSpectatorHost") ~= true then
		_participants = { initiator }
	end
	if #_participants == 0 then
		return false
	end
	Workspace:SetAttribute("Boss66CutsceneActive", false)
	Workspace:SetAttribute("Boss66ArenaActive", true)
	GameStateService.SetPhase("Finale")
	local landings = getArenaLandingPositions(#_participants)
	for i, p in ipairs(_participants) do
		if p.Parent == Players and p.Character ~= nil then
			ReviveService.RevivePlayer(p)
			p.Character:PivotTo(CFrame.new(landings[i] or landings[1]))
			local root = p.Character:FindFirstChild("HumanoidRootPart")
			if root ~= nil and root:IsA("BasePart") then
				root.Anchored = false
			end
		end
	end
	wireScenePrompts()
	beginFight()
	return true
end

function Boss66Service.AdminReplayTrapCutscene(initiator: Player): boolean
	if _active then
		Boss66Service.Abort()
	end
	_trapTriggered = false
	_completed = false
	table.clear(_trapCooldown)
	local target = initiator
	if target:GetAttribute("IsSpectatorHost") == true then
		local team = getTeamPlayers()
		if #team == 0 then
			return false
		end
		target = team[1]
	end
	GameStateService.SetPhase("Finale")
	return Boss66Service.TriggerTrap(target)
end

function Boss66Service.AdminSimulateCoopNode(player: Player): (boolean, string)
	if not _active then
		return false, "Бой с Боссом не активен"
	end
	local phaseDef = Boss66Config.Phases[_phase]
	if phaseDef == nil then
		return false, "Неизвестная фаза"
	end
	if phaseDef.RequiresRelayReset then
		for i = 1, 3 do
			if not _relays[i] then
				_relays[i] = true
				local rp = findBasePart(Boss66Config.Scene.RelayNames[i])
				if rp ~= nil then
					rp:SetAttribute("Activated", true)
				end
				refreshPrompts()
				sendState({
					Event = "RelayToggled",
					RelayIndex = i,
					ByName = player.DisplayName,
					RelaysActive = countActiveRelays(),
					Phase = _phase,
				})
				return true,
					"Кооп-симуляция: реле #" .. tostring(i) .. " включено"
			end
		end
	end
	local needed = getPhaseNodesRequired(phaseDef)
	for i = 1, 3 do
		if not _nodes[i] and countActiveNodes() < needed then
			_nodes[i] = true
			local np = findBasePart(Boss66Config.Scene.PowerNodes[i])
			if np ~= nil then
				np:SetAttribute("Activated", true)
			end
			if _phase == 3 then
				_phase3WindowEndsAt = RoundClock.Now() + 18
				if countActiveNodes() >= needed then
					_phase3AllNodesSynced = true
				end
			end
			refreshPrompts()
			sendState({
				Event = "NodeActivated",
				NodeIndex = i,
				ByName = player.DisplayName,
				NodesActive = countActiveNodes(),
				NodesRequired = needed,
				Phase = _phase,
			})
			return true,
				"Кооп-симуляция: узел #"
					.. tostring(i)
					.. " активирован"
		end
	end
	return true,
		"Все узлы/реле готовы — жмите рычаг перегрузки!"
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
	_introLocked = false
	_wipeRecovering = false
	_trapTriggered = false
	_completed = false
	_requestedAttack = nil

	_phase = 0
	_hp = Boss66Config.Phases[1].HpStart
	DialogueService.CancelAll("BossAborted")
	Workspace:SetAttribute("Boss66CutsceneActive", false)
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
	for _, player in ipairs(participants) do
		if player.Parent == Players then
			local char = player.Character
			if char ~= nil then
				local root = char:FindFirstChild("HumanoidRootPart")
				if root ~= nil and root:IsA("BasePart") then
					root.Anchored = false
					root.AssemblyLinearVelocity = Vector3.zero
					root.AssemblyAngularVelocity = Vector3.zero
				end
				local hum = char:FindFirstChildOfClass("Humanoid")
				if hum ~= nil then
					hum.PlatformStand = false
					hum.AutoRotate = true
				end
			end
			ReviveService.RevivePlayer(player)
		end
	end
	evacuateParticipantsToRoom(participants)
	refreshPrompts()
	if FinaleService.CancelTrueCelebration ~= nil then
		FinaleService.CancelTrueCelebration()
	end
	sendState({
		Event = "Aborted",
		Active = false,
		ScreenMode = Boss66Config.Texts.ScreenModes.Smug,
	})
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
	Workspace:SetAttribute("Boss66CutsceneActive", false)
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
	local function bindParticipantLifecycle(player: Player)
		_serviceTrove:Connect(player.CharacterAdded, function(character: Model)
			if not _active or table.find(_participants, player) == nil then
				return
			end
			task.defer(function()
				if not _active or table.find(_participants, player) == nil then
					return
				end
				if player.Character ~= character then
					return
				end
				returnParticipantToArena(player)
			end)
		end)
		_serviceTrove:Connect(player:GetAttributeChangedSignal("IsDowned"), function()
			if
				_active
				and not _stunned
				and not _wipeRecovering
				and _phase >= 2
				and player:GetAttribute("IsDowned") == true
				and table.find(_participants, player) ~= nil
			then
				local trove = _cycleTrove
				task.delay(0.35, function()
					if
						trove == _cycleTrove
						and _active
						and not _wipeRecovering
						and _phase >= 2
						and not allParticipantsDowned()
						and player:GetAttribute("IsDowned") == true
					then
						DialogueService.PlayVoice("F_BS09", {
							Targets = _participants,
							Priority = DialogueService.Priority.Story,
							CooldownKey = "Boss_BS09",
							CooldownSec = 14,
						})
					end
				end)
			end
		end)
		_serviceTrove:Connect(player.CharacterRemoving, function()
			if _active and table.find(_participants, player) ~= nil then
				Carry.Cancel(player)
			end
		end)
	end
	for _, player in ipairs(Players:GetPlayers()) do
		bindParticipantLifecycle(player)
	end
	_serviceTrove:Connect(Players.PlayerAdded, function(player: Player)
		bindParticipantLifecycle(player)
	end)
	_serviceTrove:Connect(Players.PlayerRemoving, function(player: Player)
		Carry.Cancel(player)
		_actionCooldown[player] = nil
		_nodeCooldown[player] = nil
		_relayDebounce[player] = nil
		_trapCooldown[player] = nil
		local phaseDef = if _phase >= 1 and _phase <= #Boss66Config.Phases
			then Boss66Config.Phases[_phase]
			else nil
		local oldReq = if _active and phaseDef ~= nil then getPhaseNodesRequired(phaseDef) else 0
		for index = #_participants, 1, -1 do
			if _participants[index] == player then
				table.remove(_participants, index)
			end
		end
		if _active and #_participants == 0 then
			Boss66Service.Abort()
		elseif _active and phaseDef ~= nil then
			local newReq = getPhaseNodesRequired(phaseDef)
			if newReq ~= oldReq then
				-- Text-only cue F_QA12 when roster change alters required node count.
				DialogueService.ShowTextCue(
					"Состав изменился. Сверьтесь со счётчиком узлов.",
					{
						Targets = _participants,
						SfxId = "ShopError",
						Duration = 4.0,
					}
				)
				refreshPrompts()
				sendState({ Event = "RosterChanged", NodesRequired = newReq })
			end
		end
	end)
	_serviceTrove:Connect(GameStateService.PhaseChanged, function(phase: string)
		if phase ~= "Finale" and (_trapTriggered or _active or _completed) then
			Boss66Service.Abort()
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
