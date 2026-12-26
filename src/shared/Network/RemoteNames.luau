--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SafeWait = require(script.Parent.Parent.Util.SafeWait)

local REMOTES_FOLDER_NAME = "Remotes"

local RemoteNames = {}

RemoteNames.Events = {
	Elevator = "Elevator",
	MatchStateChanged = "MatchStateChanged",
	CurrencyChanged = "CurrencyChanged",
	InventoryChanged = "InventoryChanged",
	NoiseChanged = "NoiseChanged",
	MinigameStateChanged = "MinigameStateChanged",
	MinigameAction = "MinigameAction",
	CabinStateChanged = "CabinStateChanged",
	FuseBox = "FuseBox",
	ArchiveStateChanged = "ArchiveStateChanged",
	ArchiveAction = "ArchiveAction",
	RadioTowerStateChanged = "RadioTowerStateChanged",
	RadioTowerAction = "RadioTowerAction",
	DialogueTrigger = "DialogueTrigger",
	NoteCollected = "NoteCollected",
	PlayerDownedChanged = "PlayerDownedChanged",
	ShopFeedback = "ShopFeedback",
	MonsterCombatEvent = "MonsterCombatEvent",
	FlashlightState = "FlashlightState",
	ItemEffect = "ItemEffect",
	MonsterRadarUpdate = "MonsterRadarUpdate",
	PultCommand = "PultCommand",
	PultState = "PultState",
	FinaleEvent = "FinaleEvent",
	Boss66StateChanged = "Boss66StateChanged",
	Boss66Action = "Boss66Action",
}

RemoteNames.Functions = {
	PurchaseItem = "PurchaseItem",
	UseItem = "UseItem",
	RequestMinigameStart = "RequestMinigameStart",
	GetInitialState = "GetInitialState",
}

function RemoteNames.EnsureRemotes(): Folder
	local existingFolder = ReplicatedStorage:FindFirstChild(REMOTES_FOLDER_NAME)
	local folder: Folder
	if existingFolder ~= nil and existingFolder:IsA("Folder") then
		folder = existingFolder
	else
		folder = Instance.new("Folder")
		folder.Name = REMOTES_FOLDER_NAME
		folder.Parent = ReplicatedStorage
	end

	for _, eventName in pairs(RemoteNames.Events) do
		if folder:FindFirstChild(eventName) == nil then
			local remoteEvent = Instance.new("RemoteEvent")
			remoteEvent.Name = eventName
			remoteEvent.Parent = folder
		end
	end

	for _, functionName in pairs(RemoteNames.Functions) do
		if folder:FindFirstChild(functionName) == nil then
			local remoteFunction = Instance.new("RemoteFunction")
			remoteFunction.Name = functionName
			remoteFunction.Parent = folder
		end
	end

	return folder
end

function RemoteNames.WaitForRemotes(timeoutSeconds: number?): Folder?
	local folder = SafeWait.WaitForChildWarn(ReplicatedStorage, REMOTES_FOLDER_NAME, timeoutSeconds)
	if folder ~= nil and folder:IsA("Folder") then
		return folder
	end
	return nil
end

function RemoteNames.GetEvent(eventName: string): RemoteEvent?
	local folder = RemoteNames.WaitForRemotes()
	if folder == nil then
		return nil
	end
	local remote = SafeWait.WaitForChildWarn(folder, eventName)
	if remote ~= nil and remote:IsA("RemoteEvent") then
		return remote
	end
	return nil
end

function RemoteNames.GetFunction(functionName: string): RemoteFunction?
	local folder = RemoteNames.WaitForRemotes()
	if folder == nil then
		return nil
	end
	local remote = SafeWait.WaitForChildWarn(folder, functionName)
	if remote ~= nil and remote:IsA("RemoteFunction") then
		return remote
	end
	return nil
end

return RemoteNames
