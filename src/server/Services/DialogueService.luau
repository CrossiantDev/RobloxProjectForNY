--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local DialogueConfig = require(ReplicatedStorage.Shared.Config.DialogueConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local SafeWait = require(ReplicatedStorage.Shared.Util.SafeWait)
local Trove = require(ReplicatedStorage.Packages.Trove)

local GameStateService = require(script.Parent.GameStateService)

local DialogueService = {}

local GLOBAL_CORNER_COOLDOWN = 10.5
local DEFAULT_HINT_COOLDOWN = 42.0
local DEFAULT_MOMENT_COOLDOWN = 16.0

local _trove = Trove.new()
local _initialized = false
local _kioskAnchor: BasePart? = nil
local _seenTrees: { [Player]: { [string]: boolean } } = {}
local _lastPokeIndex: { [Player]: number } = {}

local _lastGlobalCornerAt = 0
local _cooldownByKey: { [string]: number } = {}
local _lastListIndex: { [string]: number } = {}

local function pickKioskTreeId(): string
	local phase = GameStateService.GetCurrentPhase()
	if phase == "Finale" then
		return "KioskFinale"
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

local function sendCornerToTargets(
	entry: DialogueConfig.QuipEntry,
	targets: { Player }?,
	durationSec: number?
)
	local evt = RemoteNames.GetEvent(RemoteNames.Events.DialogueTrigger)
	if evt == nil then
		return
	end
	local payload = {
		Mode = "Corner",
		Text = entry.Text,
		Portrait = entry.Portrait,
		VoiceId = entry.VoiceId,
		Duration = durationSec,
	}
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

local function trySendCorner(
	entry: DialogueConfig.QuipEntry?,
	targets: { Player }?,
	cooldownKey: string?,
	cooldownSec: number?,
	priority: boolean?,
	durationSec: number?
): boolean
	if entry == nil then
		return false
	end
	if not priority and Workspace:GetAttribute("KioskAutoReply") == false then
		return false
	end
	local now = os.clock()
	if not priority then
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
	sendCornerToTargets(entry, targets, durationSec)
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
	sendCornerToTargets(entry, { player }, 4.6)
end

function DialogueService.TriggerDefeatTaunt(stageKey: string, targets: { Player }?)
	local list = DialogueConfig.Reactions.Defeat[stageKey]
	if list == nil then
		return
	end
	local entry = pickNonRepeating("Defeat_" .. stageKey, list)
	trySendCorner(entry, targets, "Defeat_" .. stageKey, 5, true, 6.0)
end

function DialogueService.TriggerVictoryQuip(stageKey: string, targets: { Player }?)
	local entry = DialogueConfig.Reactions.Victory[stageKey]
	trySendCorner(entry, targets, "Victory_" .. stageKey, 5, true, 6.0)
end

function DialogueService.TriggerPlayerDowned(player: Player, targets: { Player }?)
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

	trySendCorner(entry, targets, "PlayerDowned", 12, false, 4.8)
end

function DialogueService.TriggerPlayerRevived(targets: { Player }?)
	local entry = pickNonRepeating("PlayerRevived", DialogueConfig.Reactions.PlayerRevived)
	trySendCorner(entry, targets, "PlayerRevived", 14, false, 4.6)
end

function DialogueService.TriggerMoment(momentKey: string, targets: { Player }?, priority: boolean?)
	local entry = DialogueConfig.Reactions.Moments[momentKey]
	trySendCorner(
		entry,
		targets,
		"Moment_" .. momentKey,
		DEFAULT_MOMENT_COOLDOWN,
		priority == true,
		4.8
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
		5.2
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

	_trove:Connect(GameStateService.PhaseChanged, function(phase: string)
		if phase == "Finale" then
			DialogueService.BroadcastBanner("KioskFinale")
		end
	end)
end

function DialogueService.Destroy()
	_trove:Clean()
end

return DialogueService
