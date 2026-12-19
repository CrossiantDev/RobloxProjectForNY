--!strict

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local ShopCatalog = require(ReplicatedStorage.Shared.Config.ShopCatalog)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local SafeWait = require(ReplicatedStorage.Shared.Util.SafeWait)

local Lucide = require(ReplicatedStorage.Packages.Lucide)
local Trove = require(ReplicatedStorage.Packages.Trove)

local AudioController = require(script.Parent.AudioController)
local LightingController = require(script.Parent.LightingController)

local ShopController = {}

local MAX_OPEN_DISTANCE = GameConfig.PROMPT_MAX_DISTANCE + 7

local _trove = Trove.new()
local _initialized = false

local _shopGui: ScreenGui? = nil
local _balanceLabel: TextLabel? = nil
local _feedbackLabel: TextLabel? = nil
local _cardsById: { [string]: { Item: ShopCatalog.ShopItem, Card: Frame, Button: TextButton } } = {}
local _activeShopAnchor: BasePart? = nil

local _currentBalance = GameConfig.STARTING_TOKENS
local _currentAct: GameTypes.ActId = 1
local _completedStages: { [number]: boolean } = {}
local _inventory: { [string]: number } = {}
local _purchaseInFlight = false

local function setFeedback(text: string, isSuccess: boolean)
	if _feedbackLabel == nil then
		return
	end
	_feedbackLabel.Text = text
	_feedbackLabel.TextColor3 = if isSuccess
		then Color3.fromRGB(130, 235, 175)
		else Color3.fromRGB(255, 145, 145)
end

local function refreshCards()
	if _balanceLabel ~= nil then
		local isUnlimited = Players.LocalPlayer:GetAttribute("UnlimitedTokens") == true
		_balanceLabel.Text = if isUnlimited
			then "КАССА: ∞"
			else string.format("КАССА: %d", _currentBalance)
	end

	local isUnlimited = Players.LocalPlayer:GetAttribute("UnlimitedTokens") == true
	local isStationTerminal = _activeShopAnchor ~= nil
		and string.sub(_activeShopAnchor.Name, 1, 14) == "SupplyTerminal"
	for itemId, entry in pairs(_cardsById) do
		local item = entry.Item
		local card = entry.Card
		local button = entry.Button
		local owned = _inventory[itemId] or 0

		if card ~= nil then
			card.Visible = not (isStationTerminal and item.Category == "Progress")
		end

		if item.Category == "Progress" and Workspace:GetAttribute("Access_" .. itemId) == true then
			button.Text = "ОТКРЫТО"
			button.BackgroundColor3 = Color3.fromRGB(36, 95, 83)
			button.Active = false
		elseif _currentAct < item.RequiredAct then
			button.Text = string.format("АКТ %d", item.RequiredAct)
			button.BackgroundColor3 = Color3.fromRGB(92, 84, 73)
			button.Active = false
		elseif
			item.RequiredCompletedStage ~= nil
			and _completedStages[item.RequiredCompletedStage] ~= true
		then
			button.Text = string.format("ПРОЙДИ ЭТАП %d", item.RequiredCompletedStage)
			button.BackgroundColor3 = Color3.fromRGB(92, 84, 73)
			button.Active = false
		elseif item.MaxOwned ~= nil and owned >= item.MaxOwned then
			button.Text = if item.MaxOwned == 1
				then "ПОЛУЧЕНО"
				else string.format("МАКС (%d)", owned)
			button.BackgroundColor3 = Color3.fromRGB(27, 58, 107)
			button.Active = false
		elseif not isUnlimited and _currentBalance < item.Price then
			button.Text = string.format("НУЖНО %d ТАЛ.", item.Price)
			button.BackgroundColor3 = Color3.fromRGB(98, 72, 66)
			button.Active = true
		else
			button.Text = string.format("ВЫДАТЬ • %d", item.Price)
			button.BackgroundColor3 = Color3.fromRGB(179, 38, 30)
			button.Active = true
		end
	end
end

local function setShopOpen(isOpen: boolean)
	if _shopGui == nil then
		return
	end
	_shopGui.Enabled = isOpen
	if isOpen then
		setFeedback("", true)
		refreshCards()
	end
end

local function requestPurchase(itemId: string)
	if _purchaseInFlight then
		return
	end
	_purchaseInFlight = true

	task.spawn(function()
		local purchaseFn = RemoteNames.GetFunction(RemoteNames.Functions.PurchaseItem)
		if purchaseFn == nil then
			setFeedback("Магазин недоступен", false)
			_purchaseInFlight = false
			return
		end

		local ok, response = pcall(function()
			return purchaseFn:InvokeServer(itemId)
		end)

		if ok and typeof(response) == "table" then
			local res = response :: { Success: boolean?, Message: string?, NewBalance: number? }
			if res.NewBalance ~= nil then
				_currentBalance = res.NewBalance
			end
			setFeedback(res.Message or "", res.Success == true)
		else
			setFeedback("Ошибка связи с Киоском", false)
		end

		refreshCards()
		_purchaseInFlight = false
	end)
end

local function populateCards(scroll: ScrollingFrame, template: Frame)
	for index, item in ipairs(ShopCatalog.Items) do
		local card = template:Clone()
		card.Name = "Card_" .. item.Id
		card.LayoutOrder = index
		card.Visible = true

		local iconImg = card:FindFirstChild("IconImage")
		if iconImg ~= nil and iconImg:IsA("ImageLabel") then
			local ok, asset = pcall(Lucide.GetAsset, item.Icon, 48)
			if ok and asset ~= nil then
				iconImg.Image = asset.Url
				iconImg.ImageRectSize = asset.ImageRectSize
				iconImg.ImageRectOffset = asset.ImageRectOffset
			end
		end

		local titleLbl = card:FindFirstChild("ItemTitle")
		if titleLbl ~= nil and titleLbl:IsA("TextLabel") then
			titleLbl.Text = item.Title
		end

		local descLbl = card:FindFirstChild("ItemDesc")
		if descLbl ~= nil and descLbl:IsA("TextLabel") then
			descLbl.Text = item.Description
		end

		local buyBtn = card:FindFirstChild("BuyButton")
		if buyBtn ~= nil and buyBtn:IsA("TextButton") then
			buyBtn.Position = UDim2.new(0.04, 0, 1, -54)
			buyBtn.Size = UDim2.new(0.92, 0, 0, 48)
			_trove:Connect(buyBtn.Activated, function()
				requestPurchase(item.Id)
			end)
			_cardsById[item.Id] = {
				Item = item,
				Card = card,
				Button = buyBtn,
			}
		end

		card.Parent = scroll
	end
end

function ShopController.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function ShopController.Start()
	local localPlayer = Players.LocalPlayer
	local playerGui = SafeWait.WaitForChildWarn(localPlayer, "PlayerGui")
	if playerGui == nil then
		return
	end

	local shopGui = SafeWait.WaitForChildWarn(playerGui, "ShopUI")
	if shopGui == nil or not shopGui:IsA("ScreenGui") then
		return
	end
	_shopGui = shopGui
	shopGui.DisplayOrder = 37
	shopGui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets

	local backdrop = SafeWait.WaitForChildWarn(shopGui, "Backdrop")
	local panel = if backdrop ~= nil then SafeWait.WaitForChildWarn(backdrop, "Panel") else nil
	if panel == nil then
		return
	end

	local header = SafeWait.WaitForChildWarn(panel, "Header")
	if header ~= nil and header:IsA("Frame") then
		header.Size = UDim2.new(0.97, 0, 0, 52)
		local balLbl = header:FindFirstChild("BalanceLabel")
		if balLbl ~= nil and balLbl:IsA("TextLabel") then
			_balanceLabel = balLbl
			balLbl.Size = UDim2.new(0.42, -60, 0.7, 0)
		end
		local closeBtn = header:FindFirstChild("CloseButton")
		if closeBtn ~= nil and closeBtn:IsA("TextButton") then
			closeBtn.Size = UDim2.fromOffset(48, 48)
			_trove:Connect(closeBtn.Activated, function()
				setShopOpen(false)
			end)
		end
	end

	local fbLbl = panel:FindFirstChild("FeedbackLabel")
	if fbLbl ~= nil and fbLbl:IsA("TextLabel") then
		_feedbackLabel = fbLbl
	end

	local scroll = SafeWait.WaitForChildWarn(panel, "ItemsScroll")
	local template = if scroll ~= nil
		then SafeWait.WaitForChildWarn(scroll, "ItemTemplate")
		else nil
	if
		scroll ~= nil
		and scroll:IsA("ScrollingFrame")
		and template ~= nil
		and template:IsA("Frame")
	then
		scroll.Position = UDim2.new(0.025, 0, 0.02, 58)
		scroll.Size = UDim2.new(0.95, 0, 0.87, -58)
		scroll.CanvasSize = UDim2.fromScale(0, 0)
		scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
		local grid = scroll:FindFirstChildOfClass("UIGridLayout")
		if grid then
			grid.CellSize = UDim2.new(0.482, 0, 0, 140)
			grid.CellPadding = UDim2.new(0.025, 0, 0, 8)
		end
		populateCards(scroll, template)
	end

	_trove:Connect(
		ProximityPromptService.PromptTriggered,
		function(prompt: ProximityPrompt, playerWhoTriggered: Player)
			if playerWhoTriggered ~= localPlayer then
				return
			end
			local anchor = prompt.Parent
			if
				anchor ~= nil
				and (
					anchor.Name == "Kiosk_Shop"
					or string.sub(anchor.Name, 1, 14) == "SupplyTerminal"
				)
			then
				_activeShopAnchor = if anchor:IsA("BasePart") then anchor else nil
				setShopOpen(true)
			end
		end
	)

	-- Автоматически закрываем магазин, если игрок отошёл далеко от киоска или терминала станции
	_trove:Connect(RunService.Heartbeat, function()
		if _shopGui == nil or not _shopGui.Enabled then
			return
		end
		local character = localPlayer.Character
		local root = if character ~= nil then character:FindFirstChild("HumanoidRootPart") else nil
		local anchor = _activeShopAnchor
		if anchor == nil or anchor.Parent == nil then
			local interactables = Workspace:FindFirstChild("Interactables")
			local kioskAnchor = if interactables ~= nil
				then interactables:FindFirstChild("Kiosk_Shop")
				else nil
			if kioskAnchor ~= nil and kioskAnchor:IsA("BasePart") then
				anchor = kioskAnchor
			end
		end
		if root ~= nil and root:IsA("BasePart") and anchor ~= nil and anchor:IsA("BasePart") then
			if (root.Position - anchor.Position).Magnitude > MAX_OPEN_DISTANCE + 4 then
				_activeShopAnchor = nil
				setShopOpen(false)
			end
		end
	end)

	local currencyEvent = RemoteNames.GetEvent(RemoteNames.Events.CurrencyChanged)
	if currencyEvent ~= nil then
		_trove:Connect(currencyEvent.OnClientEvent, function(balance: unknown)
			if typeof(balance) == "number" then
				_currentBalance = balance
				refreshCards()
			end
		end)
	end

	for _, item in ipairs(ShopCatalog.Items) do
		if item.Category == "Progress" then
			_trove:Connect(Workspace:GetAttributeChangedSignal("Access_" .. item.Id), refreshCards)
		end
	end

	_trove:Connect(localPlayer:GetAttributeChangedSignal("UnlimitedTokens"), function()
		refreshCards()
	end)

	local invEvent = RemoteNames.GetEvent(RemoteNames.Events.InventoryChanged)
	if invEvent ~= nil then
		_trove:Connect(invEvent.OnClientEvent, function(inv: unknown)
			if typeof(inv) == "table" then
				_inventory = inv :: { [string]: number }
				local hasPro = (_inventory["ProFlashlight"] or 0) > 0
				LightingController.SetUpgraded(hasPro)
				refreshCards()
			end
		end)
	end

	local matchEvent = RemoteNames.GetEvent(RemoteNames.Events.MatchStateChanged)
	if matchEvent ~= nil then
		_trove:Connect(matchEvent.OnClientEvent, function(payload: unknown)
			if typeof(payload) == "table" then
				local data = payload :: { Act: number?, CompletedStages: { [number]: boolean }? }
				if data.Act ~= nil then
					_currentAct = data.Act
				end
				if typeof(data.CompletedStages) == "table" then
					_completedStages = data.CompletedStages
				end
				refreshCards()
			end
		end)
	end

	local feedbackEvent = RemoteNames.GetEvent(RemoteNames.Events.ShopFeedback)
	if feedbackEvent ~= nil then
		_trove:Connect(feedbackEvent.OnClientEvent, function(payload: unknown)
			if typeof(payload) == "table" then
				local data = payload :: { Success: boolean?, Message: string? }
				if data.Message ~= nil then
					setFeedback(data.Message, data.Success == true)
				end
				AudioController.PlaySfx(if data.Success == true then "ShopBuy" else "ShopError")
			end
		end)
	end

	task.spawn(function()
		local initFn = RemoteNames.GetFunction(RemoteNames.Functions.GetInitialState)
		if initFn == nil then
			return
		end
		local ok, state = pcall(function()
			return initFn:InvokeServer()
		end)
		if ok and typeof(state) == "table" then
			local data = state :: {
				Act: number?,
				CompletedStages: { [number]: boolean }?,
				Tokens: number?,
				Inventory: { [string]: number }?,
			}
			if data.Act ~= nil then
				_currentAct = data.Act
			end
			if typeof(data.CompletedStages) == "table" then
				_completedStages = data.CompletedStages
			end
			if data.Tokens ~= nil then
				_currentBalance = data.Tokens
			end
			if data.Inventory ~= nil then
				_inventory = data.Inventory
				LightingController.SetUpgraded((_inventory["ProFlashlight"] or 0) > 0)
			end
			refreshCards()
		end
	end)

	refreshCards()
end

function ShopController.Destroy()
	_trove:Clean()
end

return ShopController
