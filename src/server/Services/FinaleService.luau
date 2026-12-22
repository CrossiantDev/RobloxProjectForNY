--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local PultConfig = require(ReplicatedStorage.Shared.Config.PultConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local StoryConfig = require(ReplicatedStorage.Shared.Config.StoryConfig)
local Trove = require(ReplicatedStorage.Packages.Trove)

local GameStateService = require(script.Parent.GameStateService)

type FriendKey = GameTypes.FriendKey

local FinaleService = {}

local ROLE_KEYS: { FriendKey } = { "Host", "Friend1", "Friend2", "Friend3" }
-- The panel assigns named story roles, but the four boxes keep their stable
-- profile keys. Use the same mapping for name plates and access checks.
local ROLE_BY_PROFILE: { [FriendKey]: PultConfig.StoryRoleId } = {
	Host = "Host",
	Friend1 = PultConfig.RoleOrder[1],
	Friend2 = PultConfig.RoleOrder[2],
	Friend3 = PultConfig.RoleOrder[3],
}
local BOX_TO_ROLE: { [string]: FriendKey } = {
	GiftBox_Host = "Host",
	GiftBox_Friend1 = "Friend1",
	GiftBox_Friend2 = "Friend2",
	GiftBox_Friend3 = "Friend3",
}

local FIREWORK_COLORS = {
	Color3.fromRGB(255, 86, 78),
	Color3.fromRGB(255, 212, 74),
	Color3.fromRGB(72, 224, 255),
	Color3.fromRGB(112, 245, 142),
	Color3.fromRGB(255, 118, 218),
}

local _serviceTrove = Trove.new()
local _finaleTrove: any = nil
local _initialized = false
local _openedGifts: { [FriendKey]: boolean } = {}
local _giftBillboards: { [FriendKey]: TextLabel } = {}

local function getRoleDisplayName(roleKey: FriendKey): string
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr:GetAttribute("StoryRole") == ROLE_BY_PROFILE[roleKey] then
			return plr.DisplayName
		end
	end
	local profile = StoryConfig.Friends[roleKey]
	if profile ~= nil and profile.DisplayName ~= "" then
		return profile.DisplayName
	end
	return tostring(roleKey)
end

local function countOpenedGifts(): number
	local n = 0
	for _, key in ipairs(ROLE_KEYS) do
		if _openedGifts[key] == true then
			n += 1
		end
	end
	return n
end

local function updateSummaryBoard()
	local map = Workspace:FindFirstChild("Map")
	local room = if map ~= nil then map:FindFirstChild("Finale_NewYearRoom") else nil
	local props = if room ~= nil then room:FindFirstChild("Props") else nil
	local board = if props ~= nil then props:FindFirstChild("SummaryBoard") else nil
	if board == nil or not board:IsA("BasePart") then
		return
	end

	local gui = board:FindFirstChildOfClass("SurfaceGui")
	if gui == nil then
		local sg = Instance.new("SurfaceGui")
		sg.Name = "SummaryGui"
		sg.Face = Enum.NormalId.Front
		sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		sg.PixelsPerStud = 42
		sg.LightInfluence = 0.15
		sg.Parent = board
		gui = sg
	else
		gui.Face = Enum.NormalId.Front
	end

	local lbl = gui:FindFirstChildOfClass("TextLabel")
	if lbl == nil then
		local tl = Instance.new("TextLabel")
		tl.Size = UDim2.fromScale(1, 1)
		tl.BackgroundColor3 = Color3.fromRGB(38, 28, 22)
		tl.TextColor3 = Color3.fromRGB(255, 238, 198)
		tl.Font = Enum.Font.Code
		tl.TextScaled = true
		tl.TextWrapped = true
		tl.Parent = gui
		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0, 14)
		pad.PaddingRight = UDim.new(0, 14)
		pad.PaddingTop = UDim.new(0, 10)
		pad.PaddingBottom = UDim.new(0, 10)
		pad.Parent = tl
		lbl = tl
	end

	local stages = GameStateService.GetCompletedStages()
	local completedCount = 0
	for s = 1, 3 do
		if stages[s] == true then
			completedCount += 1
		end
	end
	if GameStateService.IsArchiveCompleted() then
		completedCount += 1
	end

	local names: { string } = {}
	for _, key in ipairs(ROLE_KEYS) do
		table.insert(names, getRoleDisplayName(key))
	end

	lbl.Text = string.format(
		"СМЕНА №66 ЗАКРЫТА! С НОВЫМ 2027 ГОДОМ!\n\nКоманда: %s\nЭтапов пройдено: %d/4  •  Подарков открыто: %d/4\n\nПодойди к своей коробке под ёлкой!",
		table.concat(names, ", "),
		completedCount,
		countOpenedGifts()
	)
end

local function refreshGiftLabels()
	for _, key in ipairs(ROLE_KEYS) do
		local lbl = _giftBillboards[key]
		if lbl ~= nil and lbl.Parent ~= nil then
			local status = if _openedGifts[key] then " ✓" else ""
			lbl.Text = getRoleDisplayName(key) .. status
		end
	end
	updateSummaryBoard()
end

local function fireFinaleEventAll(payload: { [string]: any })
	local evt = RemoteNames.GetEvent(RemoteNames.Events.FinaleEvent)
	if evt ~= nil then
		evt:FireAllClients(payload)
	end
end

local function fireFinaleEventPlayer(player: Player, payload: { [string]: any })
	local evt = RemoteNames.GetEvent(RemoteNames.Events.FinaleEvent)
	if evt ~= nil then
		evt:FireClient(player, payload)
	end
end

local function canOpenGift(player: Player, roleKey: FriendKey): boolean
	if PultConfig.IsAdminPlayer(player) or #Players:GetPlayers() < 4 then
		return true
	end
	local assigned = player:GetAttribute("StoryRole")
	if typeof(assigned) ~= "string" or assigned == "" then
		return true
	end
	return assigned == ROLE_BY_PROFILE[roleKey]
end

local function onGiftTriggered(player: Player, box: BasePart, roleKey: FriendKey)
	local recipient = getRoleDisplayName(roleKey)
	if not canOpenGift(player, roleKey) then
		fireFinaleEventPlayer(player, {
			Kind = "Toast",
			Text = "Это подарок для "
				.. recipient
				.. "! Найди коробку со своим именем.",
		})
		return
	end

	_openedGifts[roleKey] = true
	local bow = box:FindFirstChild("Bow")
	if bow ~= nil and bow:IsA("BasePart") then
		bow.Color = Color3.fromRGB(255, 240, 140)
	end

	refreshGiftLabels()

	local profile = StoryConfig.Friends[roleKey]
	local title = if profile ~= nil and profile.GiftTitle ~= ""
		then profile.GiftTitle
		else ("Подарок для " .. recipient)
	local message = if profile ~= nil and profile.GiftMessage ~= ""
		then profile.GiftMessage
		else "С Новым 2027 годом! Спасибо за смену на Станции #66!"
	local imageId = if profile ~= nil and typeof(profile.GiftImageId) == "string"
		then profile.GiftImageId
		else ""

	fireFinaleEventPlayer(player, {
		Kind = "OpenGift",
		RoleKey = roleKey,
		RecipientName = recipient,
		GiftTitle = title,
		GiftMessage = message,
		GiftImageId = imageId,
	})

	fireFinaleEventAll({
		Kind = "Firework",
		Position = box.Position + Vector3.new(0, 4.5, 0),
		Color = FIREWORK_COLORS[math.random(1, #FIREWORK_COLORS)],
		Small = true,
	})

	if countOpenedGifts() >= 4 then
		fireFinaleEventAll({
			Kind = "Toast",
			Text = "Все 4 подарка открыты! С Новым 2027 годом!",
		})
	end
end

local function startFinaleCelebration()
	if _finaleTrove ~= nil then
		_finaleTrove:Clean()
	end
	_finaleTrove = Trove.new()
	refreshGiftLabels()

	-- Праздничный салют в Новогодней комнате (останавливается при выходе из Finale)
	_finaleTrove:Add(task.spawn(function()
		while GameStateService.GetCurrentPhase() == "Finale" do
			local burstPos = Vector3.new(
				-17 + math.random(-10, 10),
				15 + math.random(0, 4),
				-76 + math.random(-10, 10)
			)
			fireFinaleEventAll({
				Kind = "Firework",
				Position = burstPos,
				Color = FIREWORK_COLORS[math.random(1, #FIREWORK_COLORS)],
				Small = false,
			})
			task.wait(3.2)
		end
	end))
end

local function stopFinaleCelebration()
	if _finaleTrove ~= nil then
		_finaleTrove:Clean()
		_finaleTrove = nil
	end
end

local function wireGiftBoxes()
	local inter = Workspace:FindFirstChild("Interactables")
	if inter == nil then
		return
	end
	for boxName, roleKey in pairs(BOX_TO_ROLE) do
		local box = inter:FindFirstChild(boxName)
		if box ~= nil and box:IsA("BasePart") then
			local prompt = box:FindFirstChildOfClass("ProximityPrompt")
			if prompt == nil then
				local p = Instance.new("ProximityPrompt")
				p.ActionText = "Открыть подарок"
				p.ObjectText = getRoleDisplayName(roleKey)
				p.HoldDuration = 0
				p.MaxActivationDistance = 9
				p.ClickablePrompt = true
				p.RequiresLineOfSight = false
				p.Parent = box
				prompt = p
			else
				prompt.ClickablePrompt = true
				prompt.RequiresLineOfSight = false
			end

			local oldBb = box:FindFirstChild("GiftNameBillboard")
			if oldBb ~= nil then
				oldBb:Destroy()
			end
			local bb = Instance.new("BillboardGui")
			bb.Name = "GiftNameBillboard"
			bb.Size = UDim2.fromScale(3.1, 0.85)
			bb.StudsOffset = Vector3.new(0, 1.65, 0)
			bb.MaxDistance = 30
			bb.AlwaysOnTop = true
			bb.Parent = box

			local lbl = Instance.new("TextLabel")
			lbl.Size = UDim2.fromScale(1, 1)
			lbl.BackgroundColor3 = Color3.fromRGB(38, 28, 22)
			lbl.BackgroundTransparency = 0.2
			lbl.Font = Enum.Font.GothamBold
			lbl.TextScaled = true
			lbl.TextColor3 = Color3.fromRGB(255, 236, 180)
			lbl.Text = getRoleDisplayName(roleKey)
			lbl.Parent = bb
			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(0, 6)
			corner.Parent = lbl
			_giftBillboards[roleKey] = lbl

			if prompt ~= nil then
				_serviceTrove:Connect(prompt.Triggered, function(plr: Player)
					onGiftTriggered(plr, box, roleKey)
				end)
			end
		end
	end
end

function FinaleService.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function FinaleService.Start()
	wireGiftBoxes()
	refreshGiftLabels()

	_serviceTrove:Connect(GameStateService.PhaseChanged, function(phase: string)
		if phase == "Finale" then
			startFinaleCelebration()
		else
			stopFinaleCelebration()
		end
	end)

	local function bindPlayerRole(player: Player)
		_serviceTrove:Connect(player:GetAttributeChangedSignal("StoryRole"), function()
			refreshGiftLabels()
		end)
		refreshGiftLabels()
	end

	for _, p in ipairs(Players:GetPlayers()) do
		bindPlayerRole(p)
	end
	_serviceTrove:Connect(Players.PlayerAdded, bindPlayerRole)
	_serviceTrove:Connect(Players.PlayerRemoving, function()
		task.defer(refreshGiftLabels)
	end)

	if GameStateService.GetCurrentPhase() == "Finale" then
		startFinaleCelebration()
	end
end

function FinaleService.Destroy()
	stopFinaleCelebration()
	_serviceTrove:Clean()
end

return FinaleService
