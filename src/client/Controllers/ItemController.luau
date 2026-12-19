--!strict

local ContextActionService = game:GetService("ContextActionService")
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local SafeWait = require(ReplicatedStorage.Shared.Util.SafeWait)

local Lucide = require(ReplicatedStorage.Packages.Lucide)
local Trove = require(ReplicatedStorage.Packages.Trove)

local AudioController = require(script.Parent.AudioController)
local LightingController = require(script.Parent.LightingController)

local ItemController = {}

local PALETTE = {
	Paper = Color3.fromRGB(237, 228, 205),
	DarkWood = Color3.fromRGB(46, 34, 26),
	PanelBg = Color3.fromRGB(28, 24, 21),
	SovietRed = Color3.fromRGB(179, 38, 30),
	PineGreen = Color3.fromRGB(46, 125, 70),
	Amber = Color3.fromRGB(214, 152, 42),
	IceBlue = Color3.fromRGB(115, 200, 245),
	Ink = Color3.fromRGB(28, 22, 18),
	CreamText = Color3.fromRGB(244, 236, 214),
}

type HotbarSlotSpec = {
	Id: string,
	ShortTitle: string,
	Icon: string,
	KeyCode: Enum.KeyCode,
	KeyLabel: string,
	AccentColor: Color3,
}

local HOTBAR_SPECS: { HotbarSlotSpec } = {
	{
		Id = "Firecracker",
		ShortTitle = "Петарда",
		Icon = "sparkles",
		KeyCode = Enum.KeyCode.One,
		KeyLabel = "1",
		AccentColor = PALETTE.SovietRed,
	},
	{
		Id = "HotThermos",
		ShortTitle = "Термос",
		Icon = "cup-soda",
		KeyCode = Enum.KeyCode.Two,
		KeyLabel = "2",
		AccentColor = PALETTE.Amber,
	},
	{
		Id = "BatteryPack",
		ShortTitle = "Заряд",
		Icon = "battery-charging",
		KeyCode = Enum.KeyCode.Three,
		KeyLabel = "3",
		AccentColor = PALETTE.PineGreen,
	},
}

local _trove = Trove.new()
local _initialized = false
local _inventory: { [string]: number } = {}
local _useInFlight = false
local _toastSeq = 0
local _lastMonsterDist = -1

local _gui: ScreenGui? = nil
local _batteryFill: Frame? = nil
local _batteryLabel: TextLabel? = nil
local _radarCard: Frame? = nil
local _radarDistLabel: TextLabel? = nil
local _radarStatusLabel: TextLabel? = nil
local _radarBars: { Frame } = {}
local _statusCard: Frame? = nil
local _statusLabel: TextLabel? = nil
local _coldBorder: Frame? = nil
local _hotbarFrame: Frame? = nil
local _toastLabel: TextLabel? = nil

local _slotButtons: {
	[string]: {
		Button: TextButton,
		CountLabel: TextLabel,
	},
} = {}

local function addCorner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function addStroke(parent: Instance, color: Color3, thickness: number): UIStroke
	local s = Instance.new("UIStroke")
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Color = color
	s.Thickness = thickness
	s.Parent = parent
	return s
end

local function addTextConstraint(obj: TextLabel | TextButton, minSize: number, maxSize: number)
	local c = Instance.new("UITextSizeConstraint")
	c.MinTextSize = minSize
	c.MaxTextSize = maxSize
	c.Parent = obj
end

local function applyLucide(imageLabel: ImageLabel, iconName: string)
	local ok, asset = pcall(Lucide.GetAsset, iconName, 48)
	if ok and asset ~= nil then
		imageLabel.Image = asset.Url
		imageLabel.ImageRectSize = asset.ImageRectSize
		imageLabel.ImageRectOffset = asset.ImageRectOffset
	end
end

local function showToast(text: string, isSuccess: boolean)
	if _toastLabel == nil then
		return
	end
	_toastSeq += 1
	local seq = _toastSeq
	_toastLabel.Text = text
	_toastLabel.BackgroundColor3 = if isSuccess then PALETTE.DarkWood else PALETTE.SovietRed
	_toastLabel.Visible = true
	task.delay(2.6, function()
		if _toastSeq == seq and _toastLabel ~= nil then
			_toastLabel.Visible = false
		end
	end)
end

local function refreshBatteryCard()
	local localPlayer = Players.LocalPlayer
	local rawBat = localPlayer:GetAttribute("FlashlightBattery")
	local bat = if typeof(rawBat) == "number" then math.clamp(rawBat, 0, 100) else 100
	local hasPro = (_inventory["ProFlashlight"] or 0) > 0

	if _batteryFill ~= nil then
		_batteryFill.Size = UDim2.fromScale(math.clamp(bat / 100, 0, 1), 1)
		if bat <= 20 then
			_batteryFill.BackgroundColor3 = PALETTE.SovietRed
		elseif hasPro then
			_batteryFill.BackgroundColor3 = Color3.fromRGB(92, 188, 255)
		else
			_batteryFill.BackgroundColor3 = PALETTE.Amber
		end
	end

	if _batteryLabel ~= nil then
		local prefix = if hasPro then "УЛУЧШ. " else "ФОНАРЬ "
		_batteryLabel.Text = string.format("%s%d%%", prefix, math.floor(bat + 0.5))
	end
end

local function refreshRadarCard()
	if _radarCard == nil then
		return
	end
	local hasRadar = (_inventory["DetectorRadio"] or 0) > 0
	_radarCard.Visible = hasRadar
	if not hasRadar then
		return
	end

	local dist = _lastMonsterDist
	local level = 0
	local color = PALETTE.PineGreen
	local status = "СПОКОЙНО"
	local distText = "--- м"

	if dist >= 0 then
		distText = string.format("~%d м", dist)
		if dist <= 26 then
			level = 4
			color = PALETTE.SovietRed
			status = "ОПАСНО!"
		elseif dist <= 52 then
			level = 3
			color = Color3.fromRGB(235, 118, 42)
			status = "БЛИЗКО"
		elseif dist <= 88 then
			level = 2
			color = PALETTE.Amber
			status = "РЯДОМ"
		elseif dist <= GameConfig.DETECTOR_RADIO_MAX_RANGE then
			level = 1
			color = PALETTE.PineGreen
			status = "СЛАБЫЙ"
		else
			level = 0
			color = PALETTE.PineGreen
			status = "ДАЛЕКО"
		end
	end

	if _radarDistLabel ~= nil then
		_radarDistLabel.Text = distText
		_radarDistLabel.TextColor3 = color
	end
	if _radarStatusLabel ~= nil then
		_radarStatusLabel.Text = "РАЦИЯ • " .. status
	end
	for idx, bar in ipairs(_radarBars) do
		bar.BackgroundColor3 = if idx <= level then color else Color3.fromRGB(52, 54, 58)
	end
end

local function refreshStatusCard()
	if Workspace:GetAttribute("Paused") then
		return
	end
	local localPlayer = Players.LocalPlayer
	local rawThermosUntil = localPlayer:GetAttribute("ThermosUntil")
	local thermosLeft = if typeof(rawThermosUntil) == "number"
		then math.max(0, rawThermosUntil - Workspace:GetServerTimeNow())
		else 0
	local rawCold = localPlayer:GetAttribute("ColdLevel")
	local cold = if typeof(rawCold) == "number" then math.clamp(rawCold, 0, 100) else 0

	if _coldBorder ~= nil then
		local stroke = _coldBorder:FindFirstChildOfClass("UIStroke")
		if stroke ~= nil then
			stroke.Transparency = if cold >= 35
				then math.clamp(1 - ((cold - 35) / 65) * 0.72, 0.25, 1)
				else 1
		end
	end

	if _statusCard == nil or _statusLabel == nil then
		return
	end

	if thermosLeft > 0.2 then
		_statusCard.Visible = true
		_statusCard.BackgroundColor3 = Color3.fromRGB(162, 92, 26)
		_statusLabel.Text = string.format("ЧАЙ +25%% • %dс", math.ceil(thermosLeft))
	elseif cold >= 85 then
		_statusCard.Visible = true
		_statusCard.BackgroundColor3 = Color3.fromRGB(168, 36, 44)
		_statusLabel.Text = string.format("ОБМОРОЖЕНИЕ • %d%%", math.floor(cold + 0.5))
	elseif cold >= 5 then
		_statusCard.Visible = true
		_statusCard.BackgroundColor3 = Color3.fromRGB(38, 86, 132)
		_statusLabel.Text = string.format("ХОЛОД • %d%%", math.floor(cold + 0.5))
	else
		_statusCard.Visible = false
	end
end

local function refreshHotbar()
	local visibleCount = 0
	for _, spec in ipairs(HOTBAR_SPECS) do
		local entry = _slotButtons[spec.Id]
		if entry ~= nil then
			local count = _inventory[spec.Id] or 0
			entry.Button.Visible = count > 0
			entry.CountLabel.Text = string.format("x%d", count)
			if count > 0 then
				visibleCount += 1
			end
		end
	end
	if _hotbarFrame ~= nil then
		_hotbarFrame.Visible = visibleCount > 0
	end
end

local function requestUseItem(itemId: string)
	if _useInFlight or (_inventory[itemId] or 0) <= 0 then
		return
	end
	_useInFlight = true

	task.spawn(function()
		local useFn = RemoteNames.GetFunction(RemoteNames.Functions.UseItem)
		if useFn == nil then
			showToast("Предметы временно недоступны", false)
			_useInFlight = false
			return
		end

		local ok, response = pcall(function()
			return useFn:InvokeServer(itemId)
		end)

		if ok and typeof(response) == "table" then
			local res = response :: { Success: boolean?, Message: string? }
			if res.Message ~= nil and res.Message ~= "" then
				showToast(res.Message, res.Success == true)
			end
		else
			showToast("Не удалось использовать предмет", false)
		end

		_useInFlight = false
	end)
end

local function playFirecrackerBlastVfx(position: Vector3, stunned: boolean)
	local holder = Instance.new("Part")
	holder.Name = "FirecrackerBlastVFX"
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.CanTouch = false
	holder.Transparency = 1
	holder.Size = Vector3.new(1, 1, 1)
	holder.Position = position
	holder.Parent = Workspace

	local light = Instance.new("PointLight")
	light.Color = if stunned then Color3.fromRGB(255, 225, 110) else Color3.fromRGB(255, 145, 70)
	light.Range = if stunned then 36 else 22
	light.Brightness = if stunned then 6 else 4
	light.Shadows = false
	light.Parent = holder
	TweenService:Create(
		light,
		TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Brightness = 0 }
	):Play()

	local sparks = Instance.new("ParticleEmitter")
	sparks.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 240, 120)),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(230, 58, 48)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(95, 225, 140)),
	})
	sparks.Size = NumberSequence.new(0.45, 0.05)
	sparks.Lifetime = NumberRange.new(0.45, 0.9)
	sparks.Speed = NumberRange.new(14, 28)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Drag = 3
	sparks.LightEmission = 1
	sparks.Rate = 0
	sparks.Parent = holder
	sparks:Emit(48)

	Debris:AddItem(holder, 1.4)
end

local function playThermosVfx(userId: number)
	for _, player in ipairs(Players:GetPlayers()) do
		if player.UserId == userId then
			local char = player.Character
			local head = if char ~= nil then char:FindFirstChild("Head") else nil
			if head ~= nil and head:IsA("BasePart") then
				local steam = Instance.new("ParticleEmitter")
				steam.Name = "TeaSteam"
				steam.Color = ColorSequence.new(Color3.fromRGB(255, 232, 185))
				steam.Transparency = NumberSequence.new(0.35, 1)
				steam.Size = NumberSequence.new(0.35, 0.9)
				steam.Lifetime = NumberRange.new(0.7, 1.2)
				steam.Speed = NumberRange.new(1.5, 3)
				steam.Rate = 18
				steam.Parent = head
				Debris:AddItem(steam, 2.5)
				task.delay(1.8, function()
					if steam.Parent ~= nil then
						steam.Enabled = false
					end
				end)
			end
			break
		end
	end
end

local function buildGui(playerGui: PlayerGui)
	local existing = playerGui:FindFirstChild("ItemsHudUI")
	if existing ~= nil then
		existing:Destroy()
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "ItemsHudUI"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 5
	gui.Parent = playerGui
	_trove:Add(gui)
	_gui = gui

	-- Тонкая морозная рамка по периметру при сильном холоде в Котельной
	local coldBorder = Instance.new("Frame")
	coldBorder.Name = "ColdVignette"
	coldBorder.Size = UDim2.fromScale(1, 1)
	coldBorder.BackgroundTransparency = 1
	coldBorder.BorderSizePixel = 0
	coldBorder.ZIndex = 1
	coldBorder.Parent = gui
	local coldStroke = addStroke(coldBorder, PALETTE.IceBlue, 8)
	coldStroke.Transparency = 1
	_coldBorder = coldBorder

	-- 1. Заряд фонарика (под ZoneLabel справа)
	local batCard = Instance.new("Frame")
	batCard.Name = "FlashlightCard"
	batCard.AnchorPoint = Vector2.new(1, 0)
	batCard.Position = UDim2.fromScale(0.985, 0.195)
	batCard.Size = UDim2.fromScale(0.18, 0.052)
	batCard.BackgroundColor3 = PALETTE.Paper
	batCard.BorderSizePixel = 0
	batCard.Parent = gui
	addCorner(batCard, 8)
	addStroke(batCard, PALETTE.DarkWood, 2)

	local batTrack = Instance.new("Frame")
	batTrack.Name = "BarTrack"
	batTrack.Position = UDim2.fromScale(0.06, 0.65)
	batTrack.Size = UDim2.fromScale(0.88, 0.22)
	batTrack.BackgroundColor3 = Color3.fromRGB(66, 56, 48)
	batTrack.BorderSizePixel = 0
	batTrack.Parent = batCard
	addCorner(batTrack, 4)

	local batFill = Instance.new("Frame")
	batFill.Name = "BarFill"
	batFill.Size = UDim2.fromScale(1, 1)
	batFill.BackgroundColor3 = PALETTE.Amber
	batFill.BorderSizePixel = 0
	batFill.Parent = batTrack
	addCorner(batFill, 4)
	_batteryFill = batFill

	local batLabel = Instance.new("TextLabel")
	batLabel.Name = "BatteryLabel"
	batLabel.Position = UDim2.fromScale(0.06, 0.08)
	batLabel.Size = UDim2.fromScale(0.88, 0.52)
	batLabel.BackgroundTransparency = 1
	batLabel.Font = Enum.Font.Code
	batLabel.TextScaled = true
	batLabel.TextColor3 = PALETTE.Ink
	batLabel.Text = "ФОНАРЬ 100%"
	batLabel.Parent = batCard
	addTextConstraint(batLabel, 9, 16)
	_batteryLabel = batLabel

	-- 2. Рация-детектор (появляется после покупки в Акте 2)
	local radarCard = Instance.new("Frame")
	radarCard.Name = "RadarCard"
	radarCard.Visible = false
	radarCard.AnchorPoint = Vector2.new(1, 0)
	radarCard.Position = UDim2.fromScale(0.985, 0.257)
	radarCard.Size = UDim2.fromScale(0.18, 0.068)
	radarCard.BackgroundColor3 = PALETTE.PanelBg
	radarCard.BorderSizePixel = 0
	radarCard.Parent = gui
	addCorner(radarCard, 8)
	addStroke(radarCard, PALETTE.PineGreen, 2)
	_radarCard = radarCard

	local radIcon = Instance.new("ImageLabel")
	radIcon.Name = "Icon"
	radIcon.Position = UDim2.fromScale(0.06, 0.14)
	radIcon.Size = UDim2.fromScale(0.22, 0.68)
	radIcon.BackgroundTransparency = 1
	radIcon.ImageColor3 = PALETTE.CreamText
	radIcon.Parent = radarCard
	local radRatio = Instance.new("UIAspectRatioConstraint")
	radRatio.Parent = radIcon
	applyLucide(radIcon, "radio")

	local radStatus = Instance.new("TextLabel")
	radStatus.Name = "Status"
	radStatus.Position = UDim2.fromScale(0.30, 0.10)
	radStatus.Size = UDim2.fromScale(0.65, 0.38)
	radStatus.BackgroundTransparency = 1
	radStatus.Font = Enum.Font.Code
	radStatus.TextScaled = true
	radStatus.TextXAlignment = Enum.TextXAlignment.Left
	radStatus.TextColor3 = PALETTE.CreamText
	radStatus.Text = "РАЦИЯ • СПОКОЙНО"
	radStatus.Parent = radarCard
	addTextConstraint(radStatus, 8, 13)
	_radarStatusLabel = radStatus

	local radDist = Instance.new("TextLabel")
	radDist.Name = "Distance"
	radDist.Position = UDim2.fromScale(0.30, 0.48)
	radDist.Size = UDim2.fromScale(0.34, 0.42)
	radDist.BackgroundTransparency = 1
	radDist.Font = Enum.Font.GothamBold
	radDist.TextScaled = true
	radDist.TextXAlignment = Enum.TextXAlignment.Left
	radDist.TextColor3 = PALETTE.PineGreen
	radDist.Text = "--- м"
	radDist.Parent = radarCard
	addTextConstraint(radDist, 10, 17)
	_radarDistLabel = radDist

	table.clear(_radarBars)
	for i = 1, 4 do
		local bar = Instance.new("Frame")
		bar.Name = "SignalBar_" .. i
		bar.AnchorPoint = Vector2.new(0, 1)
		bar.Position = UDim2.fromScale(0.64 + (i - 1) * 0.08, 0.86)
		bar.Size = UDim2.fromScale(0.06, 0.12 + i * 0.07)
		bar.BackgroundColor3 = Color3.fromRGB(52, 54, 58)
		bar.BorderSizePixel = 0
		bar.Parent = radarCard
		addCorner(bar, 2)
		table.insert(_radarBars, bar)
	end

	-- 3. Статус термоса / холода
	local statusCard = Instance.new("Frame")
	statusCard.Name = "StatusCard"
	statusCard.Visible = false
	statusCard.AnchorPoint = Vector2.new(1, 0)
	statusCard.Position = UDim2.fromScale(0.985, 0.335)
	statusCard.Size = UDim2.fromScale(0.18, 0.046)
	statusCard.BackgroundColor3 = PALETTE.Amber
	statusCard.BorderSizePixel = 0
	statusCard.Parent = gui
	addCorner(statusCard, 8)
	addStroke(statusCard, PALETTE.Paper, 1.5)
	_statusCard = statusCard

	local statusLbl = Instance.new("TextLabel")
	statusLbl.Name = "StatusText"
	statusLbl.Size = UDim2.fromScale(0.92, 0.86)
	statusLbl.Position = UDim2.fromScale(0.04, 0.07)
	statusLbl.BackgroundTransparency = 1
	statusLbl.Font = Enum.Font.GothamBold
	statusLbl.TextScaled = true
	statusLbl.TextColor3 = PALETTE.CreamText
	statusLbl.Text = ""
	statusLbl.Parent = statusCard
	addTextConstraint(statusLbl, 9, 16)
	_statusLabel = statusLbl

	-- 4. Тост-уведомление над хотбаром
	local toast = Instance.new("TextLabel")
	toast.Name = "ItemToast"
	toast.Visible = false
	toast.AnchorPoint = Vector2.new(0.5, 1)
	toast.Position = UDim2.fromScale(0.5, 0.84)
	toast.Size = UDim2.fromScale(0.42, 0.05)
	toast.BackgroundColor3 = PALETTE.DarkWood
	toast.TextColor3 = PALETTE.CreamText
	toast.Font = Enum.Font.GothamBold
	toast.TextScaled = true
	toast.Text = ""
	toast.Parent = gui
	addCorner(toast, 8)
	addStroke(toast, PALETTE.Paper, 1.5)
	addTextConstraint(toast, 10, 18)
	_toastLabel = toast

	-- 5. Нижний мобильный хотбар (Петарда / Термос / Батарея)
	local hotbar = Instance.new("Frame")
	hotbar.Name = "ItemsHotbar"
	hotbar.Visible = false
	hotbar.AnchorPoint = Vector2.new(0.5, 1)
	hotbar.Position = UDim2.fromScale(0.5, 0.968)
	hotbar.Size = UDim2.fromScale(0.42, 0.112)
	hotbar.BackgroundTransparency = 1
	hotbar.Parent = gui
	_hotbarFrame = hotbar

	local listLayout = Instance.new("UIListLayout")
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.FillDirection = Enum.FillDirection.Horizontal
	listLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	listLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	listLayout.Padding = UDim.new(0.025, 0)
	listLayout.Parent = hotbar

	table.clear(_slotButtons)
	for index, spec in ipairs(HOTBAR_SPECS) do
		local btn = Instance.new("TextButton")
		btn.Name = "Slot_" .. spec.Id
		btn.LayoutOrder = index
		btn.Visible = false
		btn.Size = UDim2.fromScale(0.28, 1)
		btn.BackgroundColor3 = PALETTE.Paper
		btn.Text = ""
		btn.AutoButtonColor = true
		btn.Parent = hotbar
		addCorner(btn, 10)
		addStroke(btn, spec.AccentColor, 2.5)

		local icon = Instance.new("ImageLabel")
		icon.Name = "Icon"
		icon.AnchorPoint = Vector2.new(0.5, 0)
		icon.Position = UDim2.fromScale(0.5, 0.10)
		icon.Size = UDim2.fromScale(0.44, 0.46)
		icon.BackgroundTransparency = 1
		icon.ImageColor3 = spec.AccentColor
		icon.Parent = btn
		local ratio = Instance.new("UIAspectRatioConstraint")
		ratio.Parent = icon
		applyLucide(icon, spec.Icon)

		local titleLbl = Instance.new("TextLabel")
		titleLbl.Name = "Title"
		titleLbl.Position = UDim2.fromScale(0.06, 0.62)
		titleLbl.Size = UDim2.fromScale(0.88, 0.30)
		titleLbl.BackgroundTransparency = 1
		titleLbl.Font = Enum.Font.GothamBold
		titleLbl.TextScaled = true
		titleLbl.TextColor3 = PALETTE.Ink
		titleLbl.Text = spec.ShortTitle
		titleLbl.Parent = btn
		addTextConstraint(titleLbl, 9, 15)

		local countBadge = Instance.new("TextLabel")
		countBadge.Name = "CountBadge"
		countBadge.AnchorPoint = Vector2.new(1, 0)
		countBadge.Position = UDim2.fromScale(0.96, 0.06)
		countBadge.Size = UDim2.fromScale(0.32, 0.30)
		countBadge.BackgroundColor3 = spec.AccentColor
		countBadge.Font = Enum.Font.Code
		countBadge.TextScaled = true
		countBadge.TextColor3 = PALETTE.CreamText
		countBadge.Text = "x1"
		countBadge.Parent = btn
		addCorner(countBadge, 6)
		addTextConstraint(countBadge, 9, 14)

		local keyHint = Instance.new("TextLabel")
		keyHint.Name = "KeyHint"
		keyHint.Position = UDim2.fromScale(0.05, 0.06)
		keyHint.Size = UDim2.fromScale(0.22, 0.26)
		keyHint.BackgroundColor3 = PALETTE.DarkWood
		keyHint.Font = Enum.Font.Code
		keyHint.TextScaled = true
		keyHint.TextColor3 = PALETTE.CreamText
		keyHint.Text = spec.KeyLabel
		keyHint.Parent = btn
		addCorner(keyHint, 5)
		addTextConstraint(keyHint, 8, 12)

		_trove:Connect(btn.Activated, function()
			requestUseItem(spec.Id)
		end)

		_slotButtons[spec.Id] = {
			Button = btn,
			CountLabel = countBadge,
		}
	end
end

function ItemController.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function ItemController.Start()
	local localPlayer = Players.LocalPlayer
	local playerGui = SafeWait.WaitForChildWarn(localPlayer, "PlayerGui")
	if playerGui == nil or not playerGui:IsA("PlayerGui") then
		return
	end

	buildGui(playerGui)

	for _, spec in ipairs(HOTBAR_SPECS) do
		local actionName = "UseItem_" .. spec.Id
		ContextActionService:BindAction(actionName, function(_name, inputState, _inputObj)
			if inputState ~= Enum.UserInputState.Begin then
				return Enum.ContextActionResult.Pass
			end
			if (_inventory[spec.Id] or 0) > 0 then
				requestUseItem(spec.Id)
				return Enum.ContextActionResult.Sink
			end
			return Enum.ContextActionResult.Pass
		end, false, spec.KeyCode)
		_trove:Add(function()
			ContextActionService:UnbindAction(actionName)
		end)
	end

	_trove:Connect(localPlayer:GetAttributeChangedSignal("FlashlightBattery"), refreshBatteryCard)
	_trove:Connect(localPlayer:GetAttributeChangedSignal("ColdLevel"), refreshStatusCard)
	_trove:Connect(localPlayer:GetAttributeChangedSignal("ThermosUntil"), refreshStatusCard)
	_trove:Connect(Workspace:GetAttributeChangedSignal("Paused"), refreshStatusCard)

	_trove:Connect(LightingController.BatteryEmpty, function()
		showToast("Фонарик разряжен! Нужны батарейки", false)
	end)

	local invEvent = RemoteNames.GetEvent(RemoteNames.Events.InventoryChanged)
	if invEvent ~= nil then
		_trove:Connect(invEvent.OnClientEvent, function(inv: unknown)
			if typeof(inv) == "table" then
				_inventory = inv :: { [string]: number }
				refreshHotbar()
				refreshBatteryCard()
				refreshRadarCard()
			end
		end)
	end

	local radarEvent = RemoteNames.GetEvent(RemoteNames.Events.MonsterRadarUpdate)
	if radarEvent ~= nil then
		_trove:Connect(radarEvent.OnClientEvent, function(dist: unknown)
			if typeof(dist) == "number" then
				_lastMonsterDist = dist
				refreshRadarCard()
				if (_inventory["DetectorRadio"] or 0) > 0 and dist > 0 and dist < 130 then
					AudioController.PlayRadarPulse(dist)
				end
			end
		end)
	end

	local effectEvent = RemoteNames.GetEvent(RemoteNames.Events.ItemEffect)
	if effectEvent ~= nil then
		_trove:Connect(effectEvent.OnClientEvent, function(payload: unknown)
			if typeof(payload) ~= "table" then
				return
			end
			local data = payload :: { [string]: any }
			if data.Kind == "FirecrackerBlast" and typeof(data.Position) == "Vector3" then
				playFirecrackerBlastVfx(data.Position, data.Stunned == true)
				AudioController.PlaySfx("FirecrackerBlast", { Position = data.Position })
			elseif data.Kind == "HotThermos" and typeof(data.UserId) == "number" then
				playThermosVfx(data.UserId)
				if data.UserId == localPlayer.UserId then
					AudioController.PlaySfx("ThermosDrink")
				end
			end
		end)
	end

	-- Обновляем таймер термоса раз в 0.3с, пока бафф активен
	_trove:Add(task.spawn(function()
		while true do
			task.wait(0.3)
			local untilTime = localPlayer:GetAttribute("ThermosUntil")
			if typeof(untilTime) == "number" and untilTime > Workspace:GetServerTimeNow() then
				refreshStatusCard()
			end
		end
	end))

	-- Подтягиваем начальный инвентарь
	task.spawn(function()
		local initFn = RemoteNames.GetFunction(RemoteNames.Functions.GetInitialState)
		if initFn == nil then
			return
		end
		local ok, state = pcall(function()
			return initFn:InvokeServer()
		end)
		if ok and typeof(state) == "table" then
			local data = state :: { Inventory: { [string]: number }? }
			if data.Inventory ~= nil then
				_inventory = data.Inventory
				refreshHotbar()
				refreshBatteryCard()
				refreshRadarCard()
			end
		end
	end)

	refreshBatteryCard()
	refreshRadarCard()
	refreshStatusCard()
	refreshHotbar()
end

function ItemController.Destroy()
	_trove:Clean()
end

return ItemController
