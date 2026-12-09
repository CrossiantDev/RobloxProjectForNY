--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local SafeWait = require(ReplicatedStorage.Shared.Util.SafeWait)
local Trove = require(ReplicatedStorage.Packages.Trove)

local GameStateService = require(script.Parent.GameStateService)

local DialogueService = {}

local _trove = Trove.new()
local _initialized = false
local _kioskAnchor: BasePart? = nil

local function pickKioskTreeId(): string
	local phase = GameStateService.GetCurrentPhase()
	if phase == "Finale" then
		return "KioskFinale"
	end
	if GameStateService.IsStageCompleted(2) or GameStateService.GetCurrentAct() >= 3 then
		return "KioskAct3"
	end
	if GameStateService.IsStageCompleted(1) or GameStateService.GetCurrentAct() >= 2 then
		return "KioskAct2"
	end
	return "KioskIntro"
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
					DialogueService.TriggerForPlayer(player, treeId, _kioskAnchor, false)
				end)
			end
		end
	end

	_trove:Connect(GameStateService.StageCompleted, function(stage: number)
		if stage == 1 then
			DialogueService.BroadcastBanner("KioskAct2")
		elseif stage == 2 then
			DialogueService.BroadcastBanner("KioskAct3")
		end
	end)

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
