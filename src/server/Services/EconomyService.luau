--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local ShopCatalog = require(ReplicatedStorage.Shared.Config.ShopCatalog)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Trove = require(ReplicatedStorage.Packages.Trove)

local DialogueService = require(script.Parent.DialogueService)
local GameStateService = require(script.Parent.GameStateService)
local InventoryService = require(script.Parent.InventoryService)

local EconomyService = {}

local PURCHASE_COOLDOWN_SECONDS = 0.35
local KIOSK_MAX_DISTANCE = GameConfig.PROMPT_MAX_DISTANCE + 7

local _trove = Trove.new()
local _initialized = false
local _balances: { [Player]: number } = {}
local _lastPurchaseTime: { [Player]: number } = {}

local function syncBalance(player: Player)
	local currencyEvent = RemoteNames.GetEvent(RemoteNames.Events.CurrencyChanged)
	if currencyEvent ~= nil then
		currencyEvent:FireClient(player, _balances[player] or 0)
	end
end

local function hasUnlimitedTokens(player: Player): boolean
	local lowerName = string.lower(player.Name)
	for _, allowed in ipairs(GameConfig.TESTER_UNLIMITED_TOKEN_USERS) do
		if lowerName == string.lower(allowed) then
			return true
		end
	end
	return false
end

local function isNearKiosk(player: Player): (boolean, boolean)
	local character = player.Character
	if character == nil then
		return false, false
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if root == nil or not root:IsA("BasePart") then
		return false, false
	end
	local interactables = Workspace:FindFirstChild("Interactables")
	local kioskAnchor = if interactables ~= nil
		then interactables:FindFirstChild("Kiosk_Shop")
		else nil
	if
		kioskAnchor ~= nil
		and kioskAnchor:IsA("BasePart")
		and (root.Position - kioskAnchor.Position).Magnitude <= KIOSK_MAX_DISTANCE
	then
		return true, false
	end

	-- Поддержка терминалов снабжения на промежуточных станциях 4-й миниигры («Радиовышка»)
	local map = Workspace:FindFirstChild("Map")
	local rtArena = if map ~= nil then map:FindFirstChild("RadioTowerArena") else nil
	local terminals = if rtArena ~= nil then rtArena:FindFirstChild("SupplyTerminals") else nil
	if terminals ~= nil then
		for _, child in ipairs(terminals:GetChildren()) do
			local part: BasePart? = if child:IsA("BasePart")
				then child
				elseif child:IsA("Model") then child.PrimaryPart or child:FindFirstChildWhichIsA(
					"BasePart"
				)
				else nil
			if
				part ~= nil
				and (root.Position - part.Position).Magnitude <= KIOSK_MAX_DISTANCE + 4
			then
				return true, true
			end
		end
	end
	return false, false
end

local function sendShopFeedback(player: Player, success: boolean, itemId: string, message: string)
	local feedbackEvent = RemoteNames.GetEvent(RemoteNames.Events.ShopFeedback)
	if feedbackEvent ~= nil then
		feedbackEvent:FireClient(player, {
			Success = success,
			ItemId = itemId,
			Message = message,
		})
	end
end

function EconomyService.GetBalance(player: Player): number
	if hasUnlimitedTokens(player) then
		return GameConfig.TESTER_UNLIMITED_TOKENS_BALANCE
	end
	return _balances[player] or 0
end

function EconomyService.AddTokens(player: Player, amount: number)
	if hasUnlimitedTokens(player) then
		_balances[player] = GameConfig.TESTER_UNLIMITED_TOKENS_BALANCE
		syncBalance(player)
		return
	end
	if amount <= 0 then
		return
	end
	_balances[player] = (_balances[player] or 0) + math.floor(amount)
	syncBalance(player)
end

function EconomyService.SpendTokens(player: Player, amount: number): boolean
	if hasUnlimitedTokens(player) then
		_balances[player] = GameConfig.TESTER_UNLIMITED_TOKENS_BALANCE
		syncBalance(player)
		return true
	end
	if amount <= 0 then
		return false
	end
	local current = _balances[player] or 0
	if current < amount then
		return false
	end
	_balances[player] = current - amount
	syncBalance(player)
	return true
end

function EconomyService.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function EconomyService.Start()
	local function onPlayerAdded(player: Player)
		if hasUnlimitedTokens(player) then
			_balances[player] = GameConfig.TESTER_UNLIMITED_TOKENS_BALANCE
			player:SetAttribute("UnlimitedTokens", true)
		elseif _balances[player] == nil then
			_balances[player] = GameConfig.STARTING_TOKENS
		end
		syncBalance(player)
	end

	_trove:Connect(Players.PlayerAdded, onPlayerAdded)
	_trove:Connect(Players.PlayerRemoving, function(player: Player)
		_balances[player] = nil
		_lastPurchaseTime[player] = nil
	end)

	for _, player in ipairs(Players:GetPlayers()) do
		onPlayerAdded(player)
	end

	local purchaseFn = RemoteNames.GetFunction(RemoteNames.Functions.PurchaseItem)
	if purchaseFn ~= nil then
		purchaseFn.OnServerInvoke = function(player: Player, rawItemId: unknown)
			local now = os.clock()
			local last = _lastPurchaseTime[player] or 0
			if now - last < PURCHASE_COOLDOWN_SECONDS then
				return {
					Success = false,
					Message = "Слишком частые нажатия",
					NewBalance = EconomyService.GetBalance(player),
				}
			end
			_lastPurchaseTime[player] = now

			if typeof(rawItemId) ~= "string" then
				return {
					Success = false,
					Message = "Некорректный товар",
					NewBalance = EconomyService.GetBalance(player),
				}
			end

			local item = ShopCatalog.GetItem(rawItemId)
			if item == nil then
				return {
					Success = false,
					Message = "Товар не найден",
					NewBalance = EconomyService.GetBalance(player),
				}
			end

			local nearShop, isStationTerminal = isNearKiosk(player)
			if not nearShop then
				sendShopFeedback(
					player,
					false,
					item.Id,
					"Подойди ближе к Киоску"
				)
				return {
					Success = false,
					Message = "Подойди ближе к Киоску",
					NewBalance = EconomyService.GetBalance(player),
				}
			end

			if isStationTerminal and item.Category == "Progress" then
				local msg =
					"Ключи продаются только в Киоске вестибюля"
				sendShopFeedback(player, false, item.Id, msg)
				return {
					Success = false,
					Message = msg,
					NewBalance = EconomyService.GetBalance(player),
				}
			end

			if GameStateService.GetCurrentAct() < item.RequiredAct then
				local msg = string.format("Откроется в Акте %d", item.RequiredAct)
				sendShopFeedback(player, false, item.Id, msg)
				return {
					Success = false,
					Message = msg,
					NewBalance = EconomyService.GetBalance(player),
				}
			end

			if
				item.RequiredCompletedStage ~= nil
				and not GameStateService.IsStageCompleted(item.RequiredCompletedStage)
			then
				local msg = string.format(
					"Сначала пройди Этап %d",
					item.RequiredCompletedStage
				)
				sendShopFeedback(player, false, item.Id, msg)
				return {
					Success = false,
					Message = msg,
					NewBalance = EconomyService.GetBalance(player),
				}
			end

			local canAdd, limitReason = InventoryService.CanAddItem(player, item)
			if not canAdd then
				local msg = limitReason or "Уже куплено"
				sendShopFeedback(player, false, item.Id, msg)
				return {
					Success = false,
					Message = msg,
					NewBalance = EconomyService.GetBalance(player),
				}
			end

			if not EconomyService.SpendTokens(player, item.Price) then
				sendShopFeedback(player, false, item.Id, "Недостаточно талонов")
				return {
					Success = false,
					Message = "Недостаточно талонов",
					NewBalance = EconomyService.GetBalance(player),
				}
			end

			local granted = InventoryService.GrantItem(player, item)
			if not granted then
				EconomyService.AddTokens(player, item.Price)
				sendShopFeedback(
					player,
					false,
					item.Id,
					"Не удалось выдать предмет"
				)
				return {
					Success = false,
					Message = "Не удалось выдать предмет",
					NewBalance = EconomyService.GetBalance(player),
				}
			end

			local okMsg = string.format("Куплено: %s", item.Title)
			sendShopFeedback(player, true, item.Id, okMsg)
			DialogueService.TriggerPurchaseQuip(player, item.Id)
			return {
				Success = true,
				Message = okMsg,
				NewBalance = EconomyService.GetBalance(player),
			}
		end
	end

	local initStateFn = RemoteNames.GetFunction(RemoteNames.Functions.GetInitialState)
	if initStateFn ~= nil then
		initStateFn.OnServerInvoke = function(player: Player)
			if _balances[player] == nil then
				_balances[player] = GameConfig.STARTING_TOKENS
			end
			return {
				Act = GameStateService.GetCurrentAct(),
				Phase = GameStateService.GetCurrentPhase(),
				CompletedStages = GameStateService.GetCompletedStages(),
				Tokens = EconomyService.GetBalance(player),
				Inventory = InventoryService.GetInventory(player),
			}
		end
	end
end

function EconomyService.Destroy()
	_trove:Clean()
end

return EconomyService
