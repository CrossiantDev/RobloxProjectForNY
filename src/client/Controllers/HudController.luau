--!strict

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local StoryConfig = require(ReplicatedStorage.Shared.Config.StoryConfig)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local SafeWait = require(ReplicatedStorage.Shared.Util.SafeWait)

local Lucide = require(ReplicatedStorage.Packages.Lucide)
local TopbarPlus = require(ReplicatedStorage.Packages.TopbarPlus)
local Trove = require(ReplicatedStorage.Packages.Trove)

local HudController = {}

local _trove = Trove.new()
local _initialized = false

local _objectiveCard: Frame? = nil
local _actLabel: TextLabel? = nil
local _objectiveLabel: TextLabel? = nil
local _tokensLabel: TextLabel? = nil
local _zoneLabel: TextLabel? = nil

local function applyLucideToImage(imageLabel: ImageLabel, iconName: string)
	local ok, asset = pcall(Lucide.GetAsset, iconName, 48)
	if ok and asset ~= nil then
		imageLabel.Image = asset.Url
		imageLabel.ImageRectSize = asset.ImageRectSize
		imageLabel.ImageRectOffset = asset.ImageRectOffset
	end
end

local function setTokens(amount: number)
	if _tokensLabel ~= nil then
		local isUnlimited = Players.LocalPlayer:GetAttribute("UnlimitedTokens") == true
		_tokensLabel.Text = if isUnlimited then "∞" else tostring(amount)
	end
end

local _actId: GameTypes.ActId = 1
local _phase = "Lobby"

local function setMatchState(actId: GameTypes.ActId, phase: string)
	_actId, _phase = actId, phase
	if _actLabel == nil or _objectiveLabel == nil then
		return
	end

	if phase == "Finale" then
		_actLabel.Text = StoryConfig.Finale.Title
		_objectiveLabel.Text = StoryConfig.FormatText(StoryConfig.Finale.SummaryBanner)
		return
	end

	local actMeta = StoryConfig.Acts[actId]
	if actMeta ~= nil then
		_actLabel.Text = actMeta.Title
		_objectiveLabel.Text = StoryConfig.GetObjective(actId)
	end
end

local ZONE_LABELS: { [string]: string } = {
	Zone_HubLobby = "ВЕСТИБЮЛЬ",
	Zone_Wing1_Sorting = "СКЛАД",
	Zone_Wing2_Boiler = "КОТЕЛЬНАЯ",
	Zone_Wing3_Archive = "АРХИВ",
	Zone_Garage = "ГАРАЖ",
	Zone_Finale = "ФИНАЛ",
	Zone_Warehouse = "СКЛАД #66",
	Zone_Cabin = "ДОМ #66",
	Zone_ArchiveArena = "АРХИВ #66",
	Zone_RadioTower = "РАДИОВЫШКА",
}

local function updateZoneBadge(zoneName: unknown, inHub: unknown)
	if _zoneLabel == nil then
		return
	end
	if typeof(zoneName) == "string" and ZONE_LABELS[zoneName] ~= nil then
		_zoneLabel.Text = ZONE_LABELS[zoneName]
		_zoneLabel.TextColor3 = if zoneName == "Zone_HubLobby"
			then Color3.fromRGB(27, 58, 107)
			else Color3.fromRGB(179, 38, 30)
		return
	end
	if inHub == false then
		_zoneLabel.Text = "ЗА ПОРОГОМ"
		_zoneLabel.TextColor3 = Color3.fromRGB(179, 38, 30)
	else
		_zoneLabel.Text = "ВЕСТИБЮЛЬ"
		_zoneLabel.TextColor3 = Color3.fromRGB(27, 58, 107)
	end
end

local function setupTopbar(playerGui: PlayerGui)
	local objectiveIcon = TopbarPlus.new()
	objectiveIcon:setName("ObjectiveToggle")
	objectiveIcon:setLabel("Цель")
	objectiveIcon:setLeft()

	local starOk, starAsset = pcall(Lucide.GetAsset, "star", 48)
	if starOk and starAsset ~= nil then
		objectiveIcon:modifyTheme({ "IconImage", "Image", starAsset.Url })
		objectiveIcon:modifyTheme({ "IconImage", "ImageRectSize", starAsset.ImageRectSize })
		objectiveIcon:modifyTheme({ "IconImage", "ImageRectOffset", starAsset.ImageRectOffset })
	end

	-- Give the scenery back after a short briefing. Tapping "Цель" pins the card.
	local preview = _trove:Extend()
	local pin = false
	local function render(active: boolean)
		if _objectiveCard then
			_objectiveCard.Visible = active and not Workspace:GetAttribute("ActiveRound")
		end
	end
	local function showBriefly()
		local inRound = Workspace:GetAttribute("ActiveRound") ~= nil
		objectiveIcon:setEnabled(not inRound)
		preview:Clean()
		if inRound or playerGui:FindFirstChild("IntroCreditsUI") then
			render(false)
			return
		end
		objectiveIcon:select("StationBriefing")
		render(true)
		if not pin then
			preview:Add(task.delay(7, function()
				objectiveIcon:deselect()
				render(false)
			end))
		end
	end
	objectiveIcon:bindEvent("selected", function(_, source)
		if source ~= "StationBriefing" then
			pin = true
			preview:Clean()
		end
		render(true)
	end)
	objectiveIcon:bindEvent("deselected", function()
		pin = false
		render(false)
	end)
	_trove:Connect(Workspace:GetAttributeChangedSignal("ActiveRound"), showBriefly)
	_trove:Connect(playerGui.ChildRemoved, function(child)
		if child.Name == "IntroCreditsUI" then
			showBriefly()
		end
	end)
	_trove:Connect(playerGui.ChildAdded, function(child)
		if child.Name == "IntroCreditsUI" then
			render(false)
		end
	end)
	if _objectiveLabel then
		_trove:Connect(_objectiveLabel:GetPropertyChangedSignal("Text"), showBriefly)
	end
	for _, attr in StoryConfig.ObjectiveAttributes do
		_trove:Connect(Workspace:GetAttributeChangedSignal(attr), function()
			setMatchState(_actId, _phase)
		end)
	end
	showBriefly()
	_trove:Add(objectiveIcon, "destroy")
end

local function setupFrostCard(playerGui: PlayerGui)
	local player = Players.LocalPlayer
	local overlay = Instance.new("ScreenGui")
	overlay.Name = "FrostbiteUI"
	overlay.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	overlay.ResetOnSpawn = false
	overlay.DisplayOrder = 25
	overlay.Parent = playerGui
	_trove:Add(overlay)

	local card = Instance.new("Frame")
	card.Name = "Recovery"
	card.AnchorPoint = Vector2.new(0.5, 1)
	card.Position = UDim2.fromScale(0.5, 0.963)
	card.Size = UDim2.fromScale(0.43, 0.195)
	card.BackgroundColor3 = Color3.fromRGB(17, 35, 51)
	card.BackgroundTransparency = 0.05
	card.BorderSizePixel = 0
	card.Visible = false
	card.Parent = overlay
	local bounds = Instance.new("UISizeConstraint")
	bounds.MinSize = Vector2.new(196, 56)
	bounds.MaxSize = Vector2.new(470, 82)
	bounds.Parent = card
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = card
	local outline = Instance.new("UIStroke")
	outline.Thickness = 2
	outline.Color = Color3.fromRGB(141, 211, 248)
	outline.Parent = card

	local function label(
		name: string,
		top: number,
		height: number,
		font: Enum.Font,
		maxSize: number
	): TextLabel
		local text = Instance.new("TextLabel")
		text.Name = name
		text.Position = UDim2.fromScale(0.04, top)
		text.Size = UDim2.fromScale(0.92, height)
		text.BackgroundTransparency = 1
		text.TextColor3 = Color3.fromRGB(231, 246, 255)
		text.Font = font
		text.TextScaled = true
		text.Text = ""
		text.Parent = card
		local size = Instance.new("UITextSizeConstraint")
		size.MinTextSize = 9
		size.MaxTextSize = maxSize
		size.Parent = text
		return text
	end
	local title = label("Timer", 0.085, 0.35, Enum.Font.GothamBold, 21)
	local help = label("Help", 0.47, 0.25, Enum.Font.GothamMedium, 15)
	local track = Instance.new("Frame")
	track.Name = "Countdown"
	track.Position = UDim2.fromScale(0.065, 0.815)
	track.Size = UDim2.fromScale(0.87, 0.065)
	track.BackgroundColor3 = Color3.fromRGB(54, 80, 100)
	track.BorderSizePixel = 0
	track.Parent = card
	local fill = Instance.new("Frame")
	fill.Name = "TimeLeft"
	fill.BackgroundColor3 = outline.Color
	fill.BorderSizePixel = 0
	fill.Parent = track

	local function update()
		local seconds = player:GetAttribute("FrostSeconds")
		card.Visible = player:GetAttribute("IsDowned") == true and typeof(seconds) == "number"
		if typeof(seconds) ~= "number" then
			return
		end
		title.Text = if seconds > 0
			then string.format("ОБМОРОЖЕНИЕ  •  %d с", seconds)
			else "ВСЯ СМЕНА ЗАМЁРЗЛА"
		help.Text = if seconds > 0
			then string.format(
				"Напарник может поднять за %d с",
				GameConfig.REVIVE_HOLD_DURATION
			)
			else "Возвращаемся в вестибюль"
		track.Visible = seconds > 0
		fill.Size = UDim2.fromScale(math.clamp(seconds / GameConfig.FROSTBITE_DURATION, 0, 1), 1)
	end
	_trove:Connect(player:GetAttributeChangedSignal("FrostSeconds"), update)
	_trove:Connect(player:GetAttributeChangedSignal("IsDowned"), update)
	_trove:Connect(ProximityPromptService.PromptShown, function(prompt: ProximityPrompt)
		local char = player.Character
		if char and prompt.Name == "RevivePrompt" and prompt:IsDescendantOf(char) then
			prompt.Enabled = false
		end
	end)
	update()
end

function HudController.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function HudController.Start()
	local localPlayer = Players.LocalPlayer
	local playerGui = SafeWait.WaitForChildWarn(localPlayer, "PlayerGui")
	if playerGui == nil then
		return
	end

	local hudGui = SafeWait.WaitForChildWarn(playerGui, "HUD_Mobile")
	if hudGui == nil or not hudGui:IsA("ScreenGui") then
		return
	end

	local objCard = SafeWait.WaitForChildWarn(hudGui, "ObjectiveCard")
	if objCard ~= nil and objCard:IsA("Frame") then
		_objectiveCard = objCard
		objCard.Size = UDim2.fromScale(0.46, 0.173)
		local bounds = Instance.new("UISizeConstraint")
		bounds.MaxSize = Vector2.new(510, 82)
		bounds.Parent = objCard
		_trove:Add(bounds)
		local pad = objCard:FindFirstChildOfClass("UIPadding")
		if pad then
			pad.PaddingTop = UDim.new(0.095, 0)
			pad.PaddingBottom = UDim.new(0.04, 0)
		end
		local actLbl = objCard:FindFirstChild("ActLabel")
		local objLbl = objCard:FindFirstChild("ObjectiveLabel")
		if actLbl ~= nil and actLbl:IsA("TextLabel") then
			_actLabel = actLbl
		end
		if objLbl ~= nil and objLbl:IsA("TextLabel") then
			_objectiveLabel = objLbl
		end
	end

	local tokCard = SafeWait.WaitForChildWarn(hudGui, "TokensCard")
	if tokCard ~= nil and tokCard:IsA("Frame") then
		local tokIcon = tokCard:FindFirstChild("TokenIcon")
		if tokIcon ~= nil and tokIcon:IsA("ImageLabel") then
			applyLucideToImage(tokIcon, "coins")
		end
		local tokLbl = tokCard:FindFirstChild("TokensLabel")
		if tokLbl ~= nil and tokLbl:IsA("TextLabel") then
			_tokensLabel = tokLbl
		end
	end

	local zoneLbl = hudGui:FindFirstChild("ZoneLabel")
	if zoneLbl ~= nil and zoneLbl:IsA("TextLabel") then
		_zoneLabel = zoneLbl
		local zStroke = zoneLbl:FindFirstChildOfClass("UIStroke")
		if zStroke ~= nil and zStroke.ApplyStrokeMode == Enum.ApplyStrokeMode.Contextual then
			zStroke.Transparency = 0.72
		end
		if zoneLbl:FindFirstChildOfClass("UIPadding") == nil then
			local zPad = Instance.new("UIPadding")
			zPad.PaddingLeft = UDim.new(0, 6)
			zPad.PaddingRight = UDim.new(0, 6)
			zPad.Parent = zoneLbl
		end
	end

	setupTopbar(playerGui :: PlayerGui)
	setupFrostCard(playerGui :: PlayerGui)

	local currencyEvent = RemoteNames.GetEvent(RemoteNames.Events.CurrencyChanged)
	if currencyEvent ~= nil then
		_trove:Connect(currencyEvent.OnClientEvent, function(balance: unknown)
			if typeof(balance) == "number" then
				setTokens(balance)
			end
		end)
	end

	local matchEvent = RemoteNames.GetEvent(RemoteNames.Events.MatchStateChanged)
	if matchEvent ~= nil then
		_trove:Connect(matchEvent.OnClientEvent, function(payload: unknown)
			if typeof(payload) == "table" then
				local data = payload :: { Act: number?, Phase: string? }
				if data.Act ~= nil and data.Phase ~= nil then
					setMatchState(data.Act, data.Phase)
				end
			end
		end)
	end

	_trove:Connect(localPlayer:GetAttributeChangedSignal("CurrentZone"), function()
		updateZoneBadge(localPlayer:GetAttribute("CurrentZone"), localPlayer:GetAttribute("InHub"))
	end)
	_trove:Connect(localPlayer:GetAttributeChangedSignal("InHub"), function()
		updateZoneBadge(localPlayer:GetAttribute("CurrentZone"), localPlayer:GetAttribute("InHub"))
	end)
	_trove:Connect(localPlayer:GetAttributeChangedSignal("UnlimitedTokens"), function()
		if localPlayer:GetAttribute("UnlimitedTokens") == true then
			setTokens(0)
		end
	end)
	updateZoneBadge(localPlayer:GetAttribute("CurrentZone"), localPlayer:GetAttribute("InHub"))

	task.spawn(function()
		local initFn = RemoteNames.GetFunction(RemoteNames.Functions.GetInitialState)
		if initFn == nil then
			return
		end
		local ok, state = pcall(function()
			return initFn:InvokeServer()
		end)
		if ok and typeof(state) == "table" then
			local data = state :: { Act: number?, Phase: string?, Tokens: number? }
			if data.Tokens ~= nil then
				setTokens(data.Tokens)
			end
			if data.Act ~= nil and data.Phase ~= nil then
				setMatchState(data.Act, data.Phase)
			end
		end
	end)
end

function HudController.Destroy()
	_trove:Clean()
end

return HudController
