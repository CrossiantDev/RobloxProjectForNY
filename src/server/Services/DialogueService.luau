--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local DialogueConfig = require(ReplicatedStorage.Shared.Config.DialogueConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local SafeWait = require(ReplicatedStorage.Shared.Util.SafeWait)
local Trove = require(ReplicatedStorage.Packages.Trove)
local VoiceAtlasConfig = require(ReplicatedStorage.Shared.Config.VoiceAtlasConfig)

local GameStateService = require(script.Parent.GameStateService)

export type PlayVoiceOptions = {
	Targets: { Player }?,
	Priority: number?,
	QueueIfBusy: boolean?,
	MaxDelaySec: number?,
	SpeakerOverride: string?,
	Portrait: string?,
	Large: boolean?,
	CooldownKey: string?,
	CooldownSec: number?,
	DurationOverride: number?,
	CutStaticAtEnd: boolean?,
	KeepAcrossTransition: boolean?,
	Force: boolean?,
	TextOverride: string?,
	IsManual: boolean?,
}

export type TextCueOptions = {
	Targets: { Player }?,
	Duration: number?,
	SfxId: string?,
	Color: Color3?,
}

export type ActiveVoiceInfo = {
	Id: string,
	Text: string,
	Actor: string,
	Priority: number,
	EndsAt: number,
	StartedAt: number?,
	IsManual: boolean?,
}

local DialogueService = {}

DialogueService.Priority = {
	Ambient = 1,
	Reaction = 2,
	Hint = 3,
	Story = 4,
	Danger = 5,
	Cutscene = 6,
}

local GLOBAL_CORNER_COOLDOWN = 10.5
local DEFAULT_HINT_COOLDOWN = 42.0
local DEFAULT_MOMENT_COOLDOWN = 16.0
local LOBBY_IDLE_DELAY_SECONDS = 70.0

local _trove = Trove.new()
local _initialized = false
local _kioskAnchor: BasePart? = nil
local _seenTrees: { [Player]: { [string]: boolean } } = {}
local _lastPokeIndex: { [Player]: number } = {}

local _lastGlobalCornerAt = 0
local _cooldownByKey: { [string]: number } = {}
local _lastListIndex: { [string]: number } = {}
local _activeVoice: ActiveVoiceInfo? = nil
local _lobbyIdlePlayed = false
local _downedOverride: ((Player) -> boolean)? = nil
local _revivedOverride: (() -> boolean)? = nil

local function pickKioskTreeId(): string?
	local phase = GameStateService.GetCurrentPhase()
	if phase == "Finale" then
		-- Prevent premature KioskFinale in the fake New Year room before Boss66 defeat.
		if
			Workspace:GetAttribute("Boss66Defeated") == true
			or Workspace:GetAttribute("TrueFinaleActive") == true
		then
			return "KioskFinale"
		end
		return nil
	end
	if GameStateService.IsArchiveCompleted() then
		return "KioskAct3_Code"
	end
	if GameStateService.IsStageCompleted(2) or GameStateService.GetCurrentAct() >= 3 then
		return "KioskAct3"
	end
	if GameStateService.IsStageCompleted(1) or GameStateService.GetCurrentAct() >= 2 then
		return "KioskAct2"
	end
	return "KioskIntro"
end

local function isVoiceActive(): boolean
	return _activeVoice ~= nil and os.clock() < (_activeVoice :: ActiveVoiceInfo).EndsAt
end

function DialogueService.GetActiveVoiceInfo(): ActiveVoiceInfo?
	if not isVoiceActive() then
		_activeVoice = nil
		return nil
	end
	return _activeVoice
end

function DialogueService.IsStoryOrAlertBusy(): boolean
	local info = DialogueService.GetActiveVoiceInfo()
	if info ~= nil and info.Priority >= DialogueService.Priority.Story then
		return true
	end
	return Workspace:GetAttribute("Boss66CutsceneActive") == true
end

function DialogueService.SetDownedOverride(handler: ((Player) -> boolean)?)
	_downedOverride = handler
end

function DialogueService.SetRevivedOverride(handler: (() -> boolean)?)
	_revivedOverride = handler
end

local function fireToTargets(evt: RemoteEvent, payload: { [string]: any }, targets: { Player }?)
	if targets ~= nil then
		for _, plr in ipairs(targets) do
			if plr.Parent == Players then
				evt:FireClient(plr, payload)
			end
		end
	else
		evt:FireAllClients(payload)
	end
end

local function pickNonRepeating(
	listKey: string,
	list: { DialogueConfig.QuipEntry }
): DialogueConfig.QuipEntry?
	if #list == 0 then
		return nil
	end
	if #list == 1 then
		return list[1]
	end
	local last = _lastListIndex[listKey] or 0
	local idx = math.random(1, #list)
	if idx == last then
		idx = (idx % #list) + 1
	end
	_lastListIndex[listKey] = idx
	return list[idx]
end

local function pickRandomPoke(player: Player): DialogueConfig.PokeEntry
	local pokes = DialogueConfig.RandomPokes
	if #pokes == 0 then
		return {
			Text = "Нажатие засчитано. Пользы от него не обнаружено.",
			Portrait = "Kiosk",
		}
	end
	if #pokes == 1 then
		return pokes[1]
	end
	local lastIdx = _lastPokeIndex[player] or 0
	local idx = math.random(1, #pokes)
	if idx == lastIdx then
		idx = (idx % #pokes) + 1
	end
	_lastPokeIndex[player] = idx
	return pokes[idx]
end

local function inferPortraitForClip(voiceId: string, actor: string, override: string?): string
	if override ~= nil and override ~= "" then
		return override
	end
	if actor == "Joe" then
		return "KioskGlitch"
	end
	if string.sub(voiceId, 1, 5) == "F_FK0" then
		return if voiceId == "F_FK06" then "KioskCreepy" else "KioskSmug"
	end
	if string.sub(voiceId, 1, 5) == "F_BS0" or string.sub(voiceId, 1, 5) == "F_BS1" then
		return "Kiosk"
	end
	return "Kiosk"
end

function DialogueService.PlayVoice(voiceId: string, opts: PlayVoiceOptions?): boolean
	local spec = VoiceAtlasConfig.GetClip(voiceId)
	if spec == nil then
		warn("[DialogueService] Unknown voiceId: " .. tostring(voiceId))
		return false
	end
	local evt = RemoteNames.GetEvent(RemoteNames.Events.DialogueTrigger)
	if evt == nil then
		return false
	end

	local priority = if opts ~= nil and opts.Priority ~= nil
		then opts.Priority
		else DialogueService.Priority.Reaction
	local force = opts ~= nil and opts.Force == true
	local targets = if opts ~= nil then opts.Targets else nil
	local now = os.clock()

	if not force and priority <= DialogueService.Priority.Reaction then
		if Workspace:GetAttribute("KioskAutoReply") == false then
			return false
		end
	end

	if opts ~= nil and opts.CooldownKey ~= nil and not force then
		local lastAt = _cooldownByKey[opts.CooldownKey] or 0
		local cd = opts.CooldownSec or DEFAULT_MOMENT_COOLDOWN
		if now - lastAt < cd then
			return false
		end
	end

	if not force and isVoiceActive() then
		local cur = _activeVoice :: ActiveVoiceInfo
		local canQueue = opts ~= nil and opts.QueueIfBusy == true
		if priority < cur.Priority and not canQueue then
			return false
		end
	end

	if opts ~= nil and opts.CooldownKey ~= nil then
		_cooldownByKey[opts.CooldownKey] = now
	end

	local text = if opts ~= nil
			and typeof(opts.TextOverride) == "string"
			and opts.TextOverride ~= ""
		then opts.TextOverride
		else spec.Subtitle
	local duration = if opts ~= nil and opts.DurationOverride ~= nil
		then opts.DurationOverride
		else math.max(spec.Duration + 0.65, 2.5)
	local portrait =
		inferPortraitForClip(voiceId, spec.Actor, if opts ~= nil then opts.Portrait else nil)
	local large = opts ~= nil and opts.Large == true

	local queueIfBusy = opts ~= nil and opts.QueueIfBusy == true
	local endsAt = if queueIfBusy and isVoiceActive()
		then (_activeVoice :: ActiveVoiceInfo).EndsAt + spec.Duration + 0.25
		else now + spec.Duration + 0.25

	if targets == nil or #targets >= math.max(1, #Players:GetPlayers() - 1) then
		_activeVoice = {
			Id = voiceId,
			Text = text,
			Actor = spec.Actor,
			Priority = priority,
			EndsAt = endsAt,
			StartedAt = now,
			IsManual = if opts ~= nil and opts.IsManual == true then true else false,
		}
	end

	fireToTargets(evt, {
		Mode = if large then "LargeVoice" else "Voice",
		VoiceId = voiceId,
		Text = text,
		Actor = spec.Actor,
		Speaker = if opts ~= nil then opts.SpeakerOverride else nil,
		Portrait = portrait,
		Priority = priority,
		QueueIfBusy = queueIfBusy,
		MaxDelaySec = if opts ~= nil then opts.MaxDelaySec else nil,
		Duration = duration,
		CutStaticAtEnd = opts ~= nil and opts.CutStaticAtEnd == true,
		KeepAcrossTransition = opts ~= nil and opts.KeepAcrossTransition == true,
		SentAt = Workspace:GetServerTimeNow(),
	}, targets)
	return true
end

function DialogueService.ShowTextCue(text: string, opts: TextCueOptions?)
	local evt = RemoteNames.GetEvent(RemoteNames.Events.DialogueTrigger)
	if evt == nil then
		return
	end
	fireToTargets(evt, {
		Mode = "TextCue",
		Text = text,
		Duration = if opts ~= nil and opts.Duration ~= nil then opts.Duration else 2.8,
		SfxId = if opts ~= nil then opts.SfxId else nil,
		Color = if opts ~= nil then opts.Color else nil,
	}, if opts ~= nil then opts.Targets else nil)
end

function DialogueService.CancelAll(_reason: string?)
	_activeVoice = nil
	local evt = RemoteNames.GetEvent(RemoteNames.Events.DialogueTrigger)
	if evt == nil then
		return
	end
	evt:FireAllClients({
		Mode = "Mute",
		ClearQueue = true,
	})
end

function DialogueService.CancelForTargets(targets: { Player }?)
	if targets == nil then
		DialogueService.CancelAll()
		return
	end
	local evt = RemoteNames.GetEvent(RemoteNames.Events.DialogueTrigger)
	if evt == nil then
		return
	end
	fireToTargets(evt, {
		Mode = "Mute",
		ClearQueue = true,
	}, targets)
end

local function sendCornerToTargets(
	entry: DialogueConfig.QuipEntry,
	targets: { Player }?,
	durationSec: number?,
	priority: number?,
	keepAcrossTransition: boolean?
)
	local evt = RemoteNames.GetEvent(RemoteNames.Events.DialogueTrigger)
	if evt == nil then
		return
	end
	local prio = priority or DialogueService.Priority.Reaction
	local clipSpec = if entry.VoiceId ~= nil then VoiceAtlasConfig.GetClip(entry.VoiceId) else nil
	local voiceDur = if clipSpec ~= nil then clipSpec.Duration else 0
	local dur = math.max(durationSec or 0, if voiceDur > 0 then (voiceDur + 0.6) else 4.6)
	local payload = {
		Mode = "Corner",
		Text = entry.Text,
		Portrait = entry.Portrait,
		VoiceId = entry.VoiceId,
		Actor = if clipSpec ~= nil then clipSpec.Actor else "Joker",
		Priority = prio,
		Duration = dur,
		KeepAcrossTransition = keepAcrossTransition == true,
		SentAt = Workspace:GetServerTimeNow(),
	}
	if targets == nil or #targets >= math.max(1, #Players:GetPlayers() - 1) then
		_activeVoice = {
			Id = entry.VoiceId or "CORNER",
			Text = entry.Text,
			Actor = "Joker",
			Priority = prio,
			EndsAt = os.clock() + math.max(voiceDur, 2.5),
		}
	end
	fireToTargets(evt, payload, targets)
end

local function trySendCorner(
	entry: DialogueConfig.QuipEntry?,
	targets: { Player }?,
	cooldownKey: string?,
	cooldownSec: number?,
	priority: boolean?,
	durationSec: number?,
	explicitPriority: number?,
	keepAcrossTransition: boolean?
): boolean
	if entry == nil then
		return false
	end
	if not priority and Workspace:GetAttribute("KioskAutoReply") == false then
		return false
	end
	local now = os.clock()
	local prio = explicitPriority
		or (if priority then DialogueService.Priority.Story else DialogueService.Priority.Reaction)
	if not priority then
		if isVoiceActive() and (_activeVoice :: ActiveVoiceInfo).Priority > prio then
			return false
		end
		if now - _lastGlobalCornerAt < GLOBAL_CORNER_COOLDOWN then
			return false
		end
		if cooldownKey ~= nil then
			local lastKeyAt = _cooldownByKey[cooldownKey] or 0
			if now - lastKeyAt < (cooldownSec or DEFAULT_MOMENT_COOLDOWN) then
				return false
			end
		end
	end

	_lastGlobalCornerAt = now
	if cooldownKey ~= nil then
		_cooldownByKey[cooldownKey] = now
	end
	sendCornerToTargets(entry, targets, durationSec, prio, keepAcrossTransition)
	return true
end

function DialogueService.TriggerForPlayer(
	player: Player,
	treeId: string,
	anchor: BasePart?,
	toastOnly: boolean?
)
	local evt = RemoteNames.GetEvent(RemoteNames.Events.DialogueTrigger)
	if evt == nil then
		return
	end
	evt:FireClient(player, {
		TreeId = treeId,
		Anchor = anchor,
		ToastOnly = toastOnly == true,
	})
end

function DialogueService.TriggerPurchaseQuip(player: Player, itemId: string)
	local entry = DialogueConfig.PurchaseQuips[itemId]
	if entry == nil then
		return
	end
	if
		isVoiceActive()
		and (_activeVoice :: ActiveVoiceInfo).Priority >= DialogueService.Priority.Story
	then
		return
	end
	sendCornerToTargets(entry, { player }, 4.6, DialogueService.Priority.Reaction, false)
end

function DialogueService.TriggerDefeatTaunt(stageKey: string, targets: { Player }?)
	local list = DialogueConfig.Reactions.Defeat[stageKey]
	if list == nil then
		return
	end
	local entry = pickNonRepeating("Defeat_" .. stageKey, list)
	trySendCorner(
		entry,
		targets,
		"Defeat_" .. stageKey,
		5,
		true,
		6.0,
		DialogueService.Priority.Story,
		true
	)
end

function DialogueService.TriggerVictoryQuip(stageKey: string, targets: { Player }?)
	local entry = DialogueConfig.Reactions.Victory[stageKey]
	trySendCorner(
		entry,
		targets,
		"Victory_" .. stageKey,
		5,
		true,
		6.0,
		DialogueService.Priority.Story,
		true
	)
end

function DialogueService.TriggerPlayerDowned(player: Player, targets: { Player }?)
	if Workspace:GetAttribute("Boss66Active") == true then
		return
	end
	if _downedOverride ~= nil and _downedOverride(player) then
		return
	end
	local storyRole = player:GetAttribute("StoryRole")
	local nameLower = string.lower(player.DisplayName .. " " .. player.Name)
	local namedEntry: DialogueConfig.QuipEntry? = nil
	if
		storyRole == "Alisa"
		or string.find(nameLower, "алис", 1, true) ~= nil
		or string.find(nameLower, "alis", 1, true) ~= nil
	then
		namedEntry = DialogueConfig.Reactions.PlayerDownedNamed.alisa
	elseif
		storyRole == "Liza"
		or string.find(nameLower, "лиз", 1, true) ~= nil
		or string.find(nameLower, "liz", 1, true) ~= nil
	then
		namedEntry = DialogueConfig.Reactions.PlayerDownedNamed.liza
	elseif
		storyRole == "Max"
		or string.find(nameLower, "макс", 1, true) ~= nil
		or string.find(nameLower, "max", 1, true) ~= nil
	then
		namedEntry = DialogueConfig.Reactions.PlayerDownedNamed.max
	end

	local entry = if namedEntry ~= nil and math.random() < 0.7
		then namedEntry
		else pickNonRepeating("PlayerDowned", DialogueConfig.Reactions.PlayerDowned)

	trySendCorner(
		entry,
		targets,
		"PlayerDowned",
		12,
		false,
		4.8,
		DialogueService.Priority.Reaction,
		false
	)
end

function DialogueService.TriggerPlayerRevived(targets: { Player }?)
	if Workspace:GetAttribute("Boss66Active") == true then
		return
	end
	if _revivedOverride ~= nil and _revivedOverride() then
		return
	end
	local entry = pickNonRepeating("PlayerRevived", DialogueConfig.Reactions.PlayerRevived)
	trySendCorner(
		entry,
		targets,
		"PlayerRevived",
		14,
		false,
		4.6,
		DialogueService.Priority.Reaction,
		false
	)
end

function DialogueService.TriggerMoment(momentKey: string, targets: { Player }?, priority: boolean?)
	local entry = DialogueConfig.Reactions.Moments[momentKey]
	trySendCorner(
		entry,
		targets,
		"Moment_" .. momentKey,
		DEFAULT_MOMENT_COOLDOWN,
		priority == true,
		4.8,
		if priority then DialogueService.Priority.Danger else DialogueService.Priority.Reaction,
		false
	)
end

function DialogueService.TriggerHint(
	hintKey: string,
	targets: { Player }?,
	cooldownSec: number?,
	priority: boolean?
)
	local entry = DialogueConfig.Reactions.Hints[hintKey]
	trySendCorner(
		entry,
		targets,
		"Hint_" .. hintKey,
		cooldownSec or DEFAULT_HINT_COOLDOWN,
		priority == true,
		5.2,
		DialogueService.Priority.Hint,
		false
	)
end

function DialogueService.BroadcastBanner(treeId: string)
	local evt = RemoteNames.GetEvent(RemoteNames.Events.DialogueTrigger)
	if evt == nil then
		return
	end
	evt:FireAllClients({
		TreeId = treeId,
		ToastOnly = true,
	})
end

function DialogueService.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function DialogueService.Start()
	_trove:Connect(Players.PlayerRemoving, function(player: Player)
		_seenTrees[player] = nil
		_lastPokeIndex[player] = nil
	end)

	local interactables = SafeWait.WaitForChildWarn(Workspace, "Interactables", 10)
	if interactables ~= nil then
		local kioskObj = interactables:FindFirstChild("Kiosk_Talk")
		if kioskObj ~= nil then
			local prompt = kioskObj:FindFirstChildWhichIsA("ProximityPrompt", true)
			local anchor = if kioskObj:IsA("BasePart")
				then kioskObj
				else kioskObj:FindFirstChildWhichIsA("BasePart", true)
			_kioskAnchor = anchor

			if prompt ~= nil then
				_trove:Connect(prompt.Triggered, function(player: Player)
					local treeId = pickKioskTreeId()
					if treeId == nil then
						return
					end
					local seen = _seenTrees[player]
					if seen == nil then
						seen = {}
						_seenTrees[player] = seen
					end

					if seen[treeId] == true then
						local evt = RemoteNames.GetEvent(RemoteNames.Events.DialogueTrigger)
						if evt ~= nil then
							local poke = pickRandomPoke(player)
							evt:FireClient(player, {
								Mode = "Poke",
								Text = poke.Text,
								Portrait = poke.Portrait,
								VoiceId = poke.VoiceId,
								RepeatTreeId = treeId,
								Anchor = _kioskAnchor,
							})
						end
					else
						seen[treeId] = true
						DialogueService.TriggerForPlayer(player, treeId, _kioskAnchor, false)
					end
				end)
			end
		end
	end

	-- One-shot lobby idle nudge (F_LB03) if shift started and team stayed in lobby >70s before Stage 1.
	_trove:Add(task.spawn(function()
		while not _lobbyIdlePlayed do
			if Workspace:GetAttribute("ShiftStarted") == true then
				local startedAt = os.clock()
				while os.clock() - startedAt < LOBBY_IDLE_DELAY_SECONDS do
					if
						Workspace:GetAttribute("ActiveRound") ~= nil
						or GameStateService.IsStageCompleted(1)
						or GameStateService.GetCurrentPhase() == "Finale"
					then
						_lobbyIdlePlayed = true
						return
					end
					task.wait(1.0)
				end
				if
					not _lobbyIdlePlayed
					and Workspace:GetAttribute("ActiveRound") == nil
					and not GameStateService.IsStageCompleted(1)
					and GameStateService.GetCurrentPhase() ~= "Finale"
					and not DialogueService.IsStoryOrAlertBusy()
				then
					_lobbyIdlePlayed = true
					DialogueService.PlayVoice("F_LB03", {
						Priority = DialogueService.Priority.Ambient,
						Portrait = "KioskSmug",
					})
				end
				return
			end
			task.wait(1.0)
		end
	end))
end

function DialogueService.Destroy()
	_activeVoice = nil
	_trove:Clean()
end

return DialogueService
