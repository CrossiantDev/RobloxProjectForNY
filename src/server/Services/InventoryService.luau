--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local ShopCatalog = require(ReplicatedStorage.Shared.Config.ShopCatalog)
local StoryConfig = require(ReplicatedStorage.Shared.Config.StoryConfig)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Signal = require(ReplicatedStorage.Packages.Signal)
local Trove = require(ReplicatedStorage.Packages.Trove)

local GameStateService = require(script.Parent.GameStateService)

local InventoryService = {}
InventoryService.ItemGranted = Signal.new()

local _trove = Trove.new()
local _initialized = false
local _inventories: { [Player]: { [string]: number } } = {}
local _equippedMask: { [Player]: string } = {}

local function copyInventory(inv: { [string]: number }): { [string]: number }
	return table.clone(inv)
end

local function updateObjectiveBoard(actId: GameTypes.ActId, isFinale: boolean)
	local interactables = Workspace:FindFirstChild("Interactables")
	if interactables == nil then
		return
	end
	local board = interactables:FindFirstChild("ObjectiveBoard")
	if board == nil then
		return
	end
	local sg = board:FindFirstChildOfClass("SurfaceGui")
	if sg == nil then
		return
	end
	local label = sg:FindFirstChildOfClass("TextLabel")
	if label == nil then
		return
	end

	if isFinale then
		label.Text =
			"ЦЕЛЬ СМЕНЫ\nВорота гаража открыты!\nВперёд к выходу"
	else
		local actMeta = StoryConfig.Acts[actId]
		if actMeta ~= nil then
			label.Text = string.format(
				"ЦЕЛЬ СМЕНЫ\n%s\n%s",
				actMeta.Title,
				StoryConfig.GetObjective(actId)
			)
		end
	end
end

local function unlockDoorsForItem(itemId: string)
	local interactables = Workspace:FindFirstChild("Interactables")
	if interactables == nil then
		return
	end

	Workspace:SetAttribute("Access_" .. itemId, true)
	local unlockedDoorIds: { [string]: boolean } = {}

	for _, child in ipairs(interactables:GetChildren()) do
		if child:IsA("BasePart") then
			local reqId = child:GetAttribute("RequiredItemId")
			local isLocked = child:GetAttribute("IsLocked")
			if reqId == itemId and isLocked == true then
				child:SetAttribute("IsLocked", false)
				child.CanCollide = false
				child.Transparency = 1
				local sign = child:FindFirstChild("StationPrint")
				if sign and sign:IsA("SurfaceGui") then
					sign.Enabled = false
				end
				local doorId = child:GetAttribute("DoorId")
				if typeof(doorId) == "string" then
					unlockedDoorIds[doorId] = true
				end
			end
		end
	end

	for _, child in ipairs(interactables:GetChildren()) do
		if child:IsA("BasePart") and string.sub(child.Name, 1, 5) == "Lamp_" then
			local doorId = child:GetAttribute("DoorId")
			if typeof(doorId) == "string" and unlockedDoorIds[doorId] == true then
				child.Color = Color3.fromRGB(60, 255, 110)
			end
		end
	end
end

function InventoryService.SetGarageOpen(open: boolean)
	local inter = Workspace:FindFirstChild("Interactables")
	local door = inter and inter:FindFirstChild("Door_Garage")
	if not door or not door:IsA("BasePart") then
		return
	end
	Workspace:SetAttribute("Access_GarageCode", open)
	door:SetAttribute("IsLocked", not open)
	door.CanCollide = not open
	door.Transparency = if open then 1 else 0
	for _, part in ipairs(door:GetChildren()) do
		if part:IsA("BasePart") and (part.Name == "GateRib" or part.Name == "GateStripe") then
			part.CanCollide = false
			part.Transparency = door.Transparency
		end
	end
	local lamp = inter and inter:FindFirstChild("Lamp_Garage_Exit")
	if lamp and lamp:IsA("BasePart") then
		lamp.Color = if open then Color3.fromRGB(60, 255, 110) else Color3.fromRGB(255, 50, 50)
	end
	updateObjectiveBoard(GameStateService.GetCurrentAct(), open)
end

-- Host skips and ordinary purchases must lead to the same physical station.
local function syncStation()
	local act = GameStateService.GetCurrentAct()
	if act >= 2 then
		unlockDoorsForItem("BoilerPass")
	end
	if act >= 3 then
		unlockDoorsForItem("ArchiveKey")
	end
	updateObjectiveBoard(act, Workspace:GetAttribute("Access_GarageCode") == true)
	local map = Workspace:FindFirstChild("Map")
	local hub = map and map:FindFirstChild("Hub_Lobby")
	local clock = hub and hub:FindFirstChild("WallClockFace", true)
	local midnight = GameStateService.GetCurrentPhase() == "Finale"
	local minutes = if midnight then 0 elseif act == 3 then 1435 elseif act == 2 then 1395 else 1360
	if clock and clock:IsA("BasePart") then
		local center = CFrame.new(clock.Position) * CFrame.Angles(0, math.pi, 0)
		for name, degrees in pairs({ HourHand = minutes / 2, MinuteHand = minutes * 6 }) do
			local hand = hub and hub:FindFirstChild(name, true)
			if hand and hand:IsA("BasePart") then
				hand.CFrame = center
					* CFrame.Angles(0, 0, math.rad(degrees))
					* CFrame.new(0, hand.Size.Y * 0.36, if name == "HourHand" then -0.31 else -0.37)
			end
		end
	end
	local kiosk = map and map:FindFirstChild("Shop_Kiosk")
	local screen = kiosk and kiosk:FindFirstChild("CRTScreen", true)
	local label = screen and screen:FindFirstChildWhichIsA("TextLabel", true)
	if label then
		label.Text = string.format(
			"ДЕЖУРНЫЙ\nСМЕНА №66\n%02d:%02d\nКАССА: ОК",
			math.floor(minutes / 60),
			minutes % 60
		)
	end
end

local function advanceStoryForProgressItem(itemId: string)
	if GameStateService.GetCurrentPhase() == "Finale" then
		return
	end
	if itemId == "BoilerPass" and GameStateService.GetCurrentAct() < 2 then
		GameStateService.SetPhase("Act2")
	elseif itemId == "ArchiveKey" and GameStateService.GetCurrentAct() < 3 then
		GameStateService.SetPhase("Act3")
	end
end

local MASK_VARIANTS = { "FriendHat", "FriendHat_Alt" }

local function equipFriendHat(player: Player, hatId: string?)
	local char = player.Character
	if char == nil then
		return
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum == nil then
		return
	end

	local chosenId = hatId
	if chosenId == nil then
		local prev = _equippedMask[player]
		if prev == "FriendHat" then
			chosenId = "FriendHat_Alt"
		elseif prev == "FriendHat_Alt" then
			chosenId = "FriendHat"
		else
			chosenId = MASK_VARIANTS[math.random(1, #MASK_VARIANTS)]
		end
	end

	local assets = ServerStorage:FindFirstChild("Assets")
	local shopProps = if assets ~= nil then assets:FindFirstChild("ShopProps") else nil
	local template = if shopProps ~= nil then shopProps:FindFirstChild(chosenId :: string) else nil
	if template == nil or not template:IsA("Accessory") then
		return
	end

	for _, oldName in ipairs(MASK_VARIANTS) do
		local existing = char:FindFirstChild(oldName)
		if existing ~= nil then
			existing:Destroy()
		end
	end

	_equippedMask[player] = chosenId :: string
	local clone = template:Clone()
	local texId = if chosenId == "FriendHat_Alt"
		then GameConfig.FRIEND_MASK_ALT_TEXTURE_ID
		else GameConfig.FRIEND_MASK_TEXTURE_ID
	if texId ~= "" then
		local decal = clone:FindFirstChild("MaskDecal", true)
		if decal ~= nil and decal:IsA("Decal") then
			decal.Texture = texId
		end
		local fallbackGui = clone:FindFirstChild("FallbackFaceGui", true)
		if fallbackGui ~= nil and fallbackGui:IsA("SurfaceGui") then
			fallbackGui.Enabled = false
		end
	else
		local decal = clone:FindFirstChild("MaskDecal", true)
		local hasManualDecal = decal ~= nil and decal:IsA("Decal") and decal.Texture ~= ""
		local fallbackGui = clone:FindFirstChild("FallbackFaceGui", true)
		if fallbackGui ~= nil and fallbackGui:IsA("SurfaceGui") then
			fallbackGui.Enabled = not hasManualDecal
		end
	end
	hum:AddAccessory(clone)
end

function InventoryService.GetInventory(player: Player): { [string]: number }
	local inv = _inventories[player]
	if inv == nil then
		return {}
	end
	return copyInventory(inv)
end

function InventoryService.GetCount(player: Player, itemId: string): number
	local inv = _inventories[player]
	if inv == nil then
		return 0
	end
	return inv[itemId] or 0
end

function InventoryService.HasItem(player: Player, itemId: string): boolean
	return InventoryService.GetCount(player, itemId) > 0
end

function InventoryService.CanAddItem(player: Player, item: ShopCatalog.ShopItem): (boolean, string?)
	if item.Category == "Progress" and GameStateService.GetCurrentPhase() == "Finale" then
		return false, "Во время финала доступ уже открыт"
	end
	if item.Category == "Progress" and Workspace:GetAttribute("Access_" .. item.Id) == true then
		return false, "Уже открыто для всей смены"
	end
	local currentCount = InventoryService.GetCount(player, item.Id)
	if item.MaxOwned ~= nil and currentCount >= item.MaxOwned then
		return false, "Достигнут лимит предмета"
	end
	return true, nil
end

function InventoryService.GrantItem(player: Player, item: ShopCatalog.ShopItem): boolean
	local canAdd = InventoryService.CanAddItem(player, item)
	if not canAdd then
		return false
	end

	local inv = _inventories[player]
	if inv == nil then
		inv = {}
		_inventories[player] = inv
	end

	inv[item.Id] = (inv[item.Id] or 0) + 1

	local invEvent = RemoteNames.GetEvent(RemoteNames.Events.InventoryChanged)
	if invEvent ~= nil then
		invEvent:FireClient(player, copyInventory(inv))
	end

	if item.Category == "Progress" then
		if item.Id == "GarageCode" then
			InventoryService.SetGarageOpen(true)
		else
			unlockDoorsForItem(item.Id)
			advanceStoryForProgressItem(item.Id)
		end
	elseif item.Id == "FriendHat" then
		equipFriendHat(player, nil)
	end

	InventoryService.ItemGranted:Fire(player, item.Id)
	return true
end

function InventoryService.ConsumeItem(player: Player, itemId: string): boolean
	local inv = _inventories[player]
	if inv == nil then
		return false
	end
	local count = inv[itemId] or 0
	if count <= 0 then
		return false
	end
	inv[itemId] = count - 1
	if inv[itemId] == 0 then
		inv[itemId] = nil
	end

	local invEvent = RemoteNames.GetEvent(RemoteNames.Events.InventoryChanged)
	if invEvent ~= nil then
		invEvent:FireClient(player, copyInventory(inv))
	end
	return true
end

function InventoryService.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function InventoryService.Start()
	_trove:Add(InventoryService.ItemGranted)
	_trove:Connect(GameStateService.PhaseChanged, syncStation)
	for _, attr in StoryConfig.ObjectiveAttributes do
		_trove:Connect(Workspace:GetAttributeChangedSignal(attr), function()
			updateObjectiveBoard(
				GameStateService.GetCurrentAct(),
				Workspace:GetAttribute("Access_GarageCode") == true
			)
		end)
	end
	syncStation()

	local function onPlayerAdded(player: Player)
		if _inventories[player] == nil then
			_inventories[player] = {}
		end
		local invEvent = RemoteNames.GetEvent(RemoteNames.Events.InventoryChanged)
		if invEvent ~= nil then
			invEvent:FireClient(player, copyInventory(_inventories[player]))
		end

		_trove:Connect(player.CharacterAdded, function()
			task.wait(0.25)
			local maskId = _equippedMask[player]
			if maskId ~= nil then
				equipFriendHat(player, maskId)
			elseif InventoryService.HasItem(player, "FriendHat") then
				equipFriendHat(player, nil)
			end
		end)
		if player.Character ~= nil and InventoryService.HasItem(player, "FriendHat") then
			task.spawn(equipFriendHat, player, _equippedMask[player])
		end
	end

	_trove:Connect(Players.PlayerAdded, onPlayerAdded)
	_trove:Connect(Players.PlayerRemoving, function(player: Player)
		_inventories[player] = nil
		_equippedMask[player] = nil
	end)

	for _, player in ipairs(Players:GetPlayers()) do
		onPlayerAdded(player)
	end
end

function InventoryService.Destroy()
	_trove:Clean()
end

return InventoryService
