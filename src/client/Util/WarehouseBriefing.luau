--!strict
-- Бланк брифинга перед высадкой на склад: три короткие карточки о своей роли
-- и компактная панель бегуна (HP + заряд фонарика) после высадки.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local DangerHud = require(script.Parent.DangerHud)

local WarehouseBriefing = {}

export type BriefingInfo = {
	Sector: string?,
	Index: number?,
	Taps: number?,
}

type Card = { Number: string, Title: string, Text: string }

local PALETTE = {
	Paper = Color3.fromRGB(232, 224, 205),
	PaperEdge = Color3.fromRGB(190, 180, 156),
	Ink = Color3.fromRGB(26, 28, 31),
	InkMuted = Color3.fromRGB(104, 98, 86),
	Stamp = Color3.fromRGB(164, 40, 32),
	Backdrop = Color3.fromRGB(6, 8, 10),
	HpOk = Color3.fromRGB(126, 200, 152),
	HpLow = Color3.fromRGB(196, 62, 52),
}

local ROLE_TITLES: { [string]: string } = {
	Runner = "БЕГУН",
	Coordinator = "КООРДИНАТОР",
	Dispatcher = "ДИСПЕТЧЕР",
}

local ROLE_POSTERS: { [string]: string } = {
	Runner = "rbxassetid://78251200451874",
	Dispatcher = "rbxassetid://115485269016328",
	Coordinator = "rbxassetid://117458376015669",
}

local CARD_TOP = 0.46
local CARD_STEP = 0.18
local CARD_HEIGHT = 0.165

local _attached = false
local _gui: ScreenGui? = nil
local _roleLabel: TextLabel? = nil
local _timerLabel: TextLabel? = nil
local _timerFill: Frame? = nil
local _posterImage: ImageLabel? = nil
local _cardSlots: { { Number: TextLabel, Title: TextLabel, Text: TextLabel } } = {}

local _runnerGui: ScreenGui? = nil
local _hpFill: Frame? = nil
local _hpValue: TextLabel? = nil
local _batteryFill: Frame? = nil
local _batteryValue: TextLabel? = nil

local _role = ""
local _until = 0
local _duration = 1
local _info: BriefingInfo = {}
local _timerConnection: RBXScriptConnection? = nil
local _humanoidConnection: RBXScriptConnection? = nil

-- ---------------------------------------------------------------- карточки

local function runnerCards(): { Card }
	local sector, index = _info.Sector, _info.Index
	local where = if typeof(sector) == "string"
			and sector ~= ""
			and typeof(index) == "number"
			and index > 0
		then string.format("Груз: сектор %s, ящик №%d.", sector, math.floor(index))
		else "Сектор и номер ящика — на терминале накладной."
	return {
		{ Number = "01", Title = "Найди ящик", Text = where },
		{
			Number = "02",
			Title = "Сними пломбу",
			Text = "Введи код от координатора, затем сними зажимы.",
		},
		{
			Number = "03",
			Title = "Отнеси посылку",
			Text = "Донеси посылку до грузового лифта.",
		},
	}
end

local function coordinatorCards(): { Card }
	local taps = if typeof(_info.Taps) == "number" and _info.Taps > 0
		then math.floor(_info.Taps)
		else 5
	return {
		{
			Number = "01",
			Title = "Расшифруй код",
			Text = string.format(
				"Нажми зелёную кнопку %d раз — красная сбрасывает.",
				taps
			),
		},
		{
			Number = "02",
			Title = "Передай бегуну",
			Text = "Код виден недолго — скажи его бегуну.",
		},
		{
			Number = "03",
			Title = "Отвлеки монстра",
			Text = "Включи сирену-приманку, чтобы увести монстра.",
		},
	}
end

local function dispatcherCards(): { Card }
	return {
		{
			Number = "01",
			Title = "Смотри камеры",
			Text = "Камеры 1–6 показывают, где монстр.",
		},
		{
			Number = "02",
			Title = "Управляй воротами",
			Text = "Открывай и закрывай 4 ворота для бегуна.",
		},
		{
			Number = "03",
			Title = "Закрывай лишнее",
			Text = "Все ворота открыты — закрывай те, что не нужны.",
		},
	}
end

local function cardsFor(role: string): { Card }
	if role == "Runner" then
		return runnerCards()
	elseif role == "Coordinator" then
		return coordinatorCards()
	end
	return dispatcherCards()
end

-- ---------------------------------------------------------------- сборка

local function makeLabel(
	parent: Instance,
	name: string,
	font: Enum.Font,
	color: Color3,
	maxSize: number
): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.BorderSizePixel = 0
	label.Font = font
	label.TextColor3 = color
	label.TextScaled = true
	label.TextWrapped = true
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Top
	label.Text = ""
	label.Parent = parent

	local constraint = Instance.new("UITextSizeConstraint")
	constraint.MinTextSize = 9
	constraint.MaxTextSize = maxSize
	constraint.Parent = label
	return label
end

local function makeSheet(parent: Instance, name: string): Frame
	local sheet = Instance.new("Frame")
	sheet.Name = name
	sheet.BackgroundColor3 = PALETTE.Paper
	sheet.BorderSizePixel = 0
	sheet.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 2)
	corner.Parent = sheet

	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = PALETTE.PaperEdge
	stroke.Thickness = 1
	stroke.Parent = sheet
	return sheet
end

local function buildBriefingGui(playerGui: PlayerGui)
	local gui = Instance.new("ScreenGui")
	gui.Name = "WarehouseBriefingUI"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 40
	gui.Enabled = false
	gui.Parent = playerGui

	local backdrop = Instance.new("Frame")
	backdrop.Name = "Backdrop"
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.BackgroundColor3 = PALETTE.Backdrop
	backdrop.BackgroundTransparency = 0.28
	backdrop.BorderSizePixel = 0
	backdrop.Active = false
	backdrop.Parent = gui

	local container = Instance.new("Frame")
	container.Name = "Sheet"
	container.AnchorPoint = Vector2.new(0.5, 0.5)
	container.Position = UDim2.fromScale(0.5, 0.5)
	container.Size = UDim2.fromScale(0.92, 0.88)
	container.BackgroundTransparency = 1
	container.BorderSizePixel = 0
	container.Parent = gui

	local bounds = Instance.new("UISizeConstraint")
	bounds.MinSize = Vector2.new(280, 380)
	bounds.MaxSize = Vector2.new(620, 660)
	bounds.Parent = container

	local form = makeLabel(container, "FormNumber", Enum.Font.Code, PALETTE.Paper, 14)
	form.Position = UDim2.fromScale(0, 0)
	form.Size = UDim2.fromScale(1, 0.075)
	form.Text = "СКЛАД №66 · БЛАНК БРИФИНГА"

	_roleLabel = makeLabel(container, "Role", Enum.Font.GothamBold, PALETTE.Paper, 30)
	_roleLabel.Position = UDim2.fromScale(0, 0.075)
	_roleLabel.Size = UDim2.fromScale(0.6, 0.07)
	_roleLabel.TextYAlignment = Enum.TextYAlignment.Center

	_timerLabel = makeLabel(container, "Timer", Enum.Font.Code, PALETTE.Paper, 18)
	_timerLabel.Position = UDim2.fromScale(0.6, 0.075)
	_timerLabel.Size = UDim2.fromScale(0.4, 0.07)
	_timerLabel.TextXAlignment = Enum.TextXAlignment.Right
	_timerLabel.TextYAlignment = Enum.TextYAlignment.Center

	local track = Instance.new("Frame")
	track.Name = "TimerTrack"
	track.Position = UDim2.fromScale(0, 0.165)
	track.Size = UDim2.fromScale(1, 0.012)
	track.BackgroundColor3 = PALETTE.InkMuted
	track.BackgroundTransparency = 0.55
	track.BorderSizePixel = 0
	track.Parent = container

	_timerFill = Instance.new("Frame")
	_timerFill.Name = "TimerFill"
	_timerFill.Size = UDim2.fromScale(1, 1)
	_timerFill.BackgroundColor3 = PALETTE.Stamp
	_timerFill.BorderSizePixel = 0
	_timerFill.Parent = track

	local posterFrame = makeSheet(container, "RolePoster")
	posterFrame.Position = UDim2.fromScale(0, 0.19)
	posterFrame.Size = UDim2.fromScale(1, 0.25)
	posterFrame.BackgroundColor3 = Color3.fromRGB(16, 22, 24)
	posterFrame.ClipsDescendants = true

	local posterImg = Instance.new("ImageLabel")
	posterImg.Name = "Art"
	posterImg.Size = UDim2.fromScale(1, 1)
	posterImg.BackgroundTransparency = 1
	posterImg.ScaleType = Enum.ScaleType.Crop
	posterImg.Image = ROLE_POSTERS.Runner
	posterImg.Parent = posterFrame
	_posterImage = posterImg

	for index = 1, 3 do
		local card = makeSheet(container, "Card" .. index)
		card.Position = UDim2.fromScale(0, CARD_TOP + (index - 1) * CARD_STEP)
		card.Size = UDim2.fromScale(1, CARD_HEIGHT)

		local number = makeLabel(card, "Number", Enum.Font.Code, PALETTE.Stamp, 26)
		number.Position = UDim2.fromScale(0.035, 0.12)
		number.Size = UDim2.fromScale(0.13, 0.5)
		number.TextYAlignment = Enum.TextYAlignment.Center

		local title = makeLabel(card, "Title", Enum.Font.GothamBold, PALETTE.Ink, 20)
		title.Position = UDim2.fromScale(0.19, 0.12)
		title.Size = UDim2.fromScale(0.77, 0.3)

		local text = makeLabel(card, "Text", Enum.Font.GothamMedium, PALETTE.Ink, 16)
		text.Position = UDim2.fromScale(0.19, 0.47)
		text.Size = UDim2.fromScale(0.77, 0.41)

		table.insert(_cardSlots, { Number = number, Title = title, Text = text })
	end

	_gui = gui
end

local function makeMeter(
	parent: Instance,
	name: string,
	caption: string,
	top: number,
	color: Color3
): (Frame, TextLabel)
	local label = makeLabel(parent, name .. "Caption", Enum.Font.Code, DangerHud.Palette.Pale, 14)
	label.Position = UDim2.fromScale(0.05, top)
	label.Size = UDim2.fromScale(0.26, 0.36)
	label.TextYAlignment = Enum.TextYAlignment.Center
	label.Text = caption

	local track = Instance.new("Frame")
	track.Name = name .. "Track"
	track.Position = UDim2.fromScale(0.32, top + 0.11)
	track.Size = UDim2.fromScale(0.42, 0.14)
	track.BackgroundColor3 = DangerHud.Palette.GlassRaised
	track.BorderSizePixel = 0
	track.Parent = parent

	local fill = Instance.new("Frame")
	fill.Name = name .. "Fill"
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = color
	fill.BorderSizePixel = 0
	fill.Parent = track

	local value = makeLabel(parent, name .. "Value", Enum.Font.Code, DangerHud.Palette.Pale, 14)
	value.Position = UDim2.fromScale(0.76, top)
	value.Size = UDim2.fromScale(0.2, 0.36)
	value.TextXAlignment = Enum.TextXAlignment.Right
	value.TextYAlignment = Enum.TextYAlignment.Center

	return fill, value
end

local function buildRunnerGui(playerGui: PlayerGui)
	local gui = Instance.new("ScreenGui")
	gui.Name = "WarehouseRunnerHud"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 30
	gui.Enabled = false
	gui.Parent = playerGui

	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.Position = UDim2.fromScale(0.015, 0.02)
	panel.Size = UDim2.fromScale(0.27, 0.105)
	panel.BackgroundColor3 = DangerHud.Palette.Glass
	panel.BackgroundTransparency = 0.12
	panel.BorderSizePixel = 0
	panel.Parent = gui

	local bounds = Instance.new("UISizeConstraint")
	bounds.MinSize = Vector2.new(168, 56)
	bounds.MaxSize = Vector2.new(300, 84)
	bounds.Parent = panel

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 3)
	corner.Parent = panel

	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = DangerHud.Palette.Etch
	stroke.Thickness = 1
	stroke.Transparency = 0.35
	stroke.Parent = panel

	_hpFill, _hpValue = makeMeter(panel, "Hp", "HP", 0.08, PALETTE.HpOk)
	_batteryFill, _batteryValue =
		makeMeter(panel, "Battery", "ФОНАРЬ", 0.56, DangerHud.Palette.Amber)

	_runnerGui = gui
end

-- ---------------------------------------------------------------- значения

local function updateHealth()
	local char = Players.LocalPlayer.Character
	local humanoid = if char ~= nil then char:FindFirstChildOfClass("Humanoid") else nil
	local health = if humanoid ~= nil then humanoid.Health else 0
	local maxHealth = if humanoid ~= nil and humanoid.MaxHealth > 0 then humanoid.MaxHealth else 100
	local ratio = math.clamp(health / maxHealth, 0, 1)
	if _hpFill ~= nil then
		_hpFill.Size = UDim2.fromScale(ratio, 1)
		_hpFill.BackgroundColor3 = if ratio <= 0.35 then PALETTE.HpLow else PALETTE.HpOk
	end
	if _hpValue ~= nil then
		_hpValue.Text = tostring(math.ceil(health))
	end
end

local function bindHumanoid()
	if _humanoidConnection ~= nil then
		_humanoidConnection:Disconnect()
		_humanoidConnection = nil
	end
	local char = Players.LocalPlayer.Character
	local humanoid = if char ~= nil then char:FindFirstChildOfClass("Humanoid") else nil
	if humanoid == nil then
		updateHealth()
		return
	end
	_humanoidConnection = humanoid.HealthChanged:Connect(updateHealth)
	updateHealth()
end

local function updateBattery()
	local raw = Players.LocalPlayer:GetAttribute("FlashlightBattery")
	local battery = if typeof(raw) == "number" then math.clamp(raw, 0, 100) else 100
	if _batteryFill ~= nil then
		_batteryFill.Size = UDim2.fromScale(battery / 100, 1)
		_batteryFill.BackgroundColor3 = if battery <= 20
			then PALETTE.HpLow
			else DangerHud.Palette.Amber
	end
	if _batteryValue ~= nil then
		_batteryValue.Text = string.format("%d%%", math.floor(battery + 0.5))
	end
end

-- ---------------------------------------------------------------- API

function WarehouseBriefing.Attach(playerGui: PlayerGui, scope: any)
	if _attached then
		return
	end
	_attached = true

	buildBriefingGui(playerGui)
	buildRunnerGui(playerGui)
	if _gui ~= nil then
		scope:Add(_gui)
	end
	if _runnerGui ~= nil then
		scope:Add(_runnerGui)
	end

	local player = Players.LocalPlayer
	scope:Connect(player.CharacterAdded, function()
		task.defer(bindHumanoid)
	end)
	scope:Connect(player:GetAttributeChangedSignal("FlashlightBattery"), updateBattery)
	bindHumanoid()
	updateBattery()
end

local function renderCards()
	if _roleLabel ~= nil then
		_roleLabel.Text = "ТВОЯ РОЛЬ: " .. (ROLE_TITLES[_role] or "")
	end
	if _posterImage ~= nil then
		_posterImage.Image = ROLE_POSTERS[_role] or ROLE_POSTERS.Runner
	end
	local cards = cardsFor(_role)
	for index, slot in ipairs(_cardSlots) do
		local card = cards[index]
		if card ~= nil then
			slot.Number.Text = card.Number
			slot.Title.Text = card.Title
			slot.Text.Text = card.Text
		end
	end
end

local function updateTimer()
	local left = _until - Workspace:GetServerTimeNow()
	if left <= 0 then
		WarehouseBriefing.Hide()
		return
	end
	if _timerLabel ~= nil then
		_timerLabel.Text = string.format("ВЫСАДКА ЧЕРЕЗ %d с", math.ceil(left))
	end
	if _timerFill ~= nil then
		_timerFill.Size = UDim2.fromScale(math.clamp(left / _duration, 0, 1), 1)
	end
end

function WarehouseBriefing.Show(role: string, untilTime: number, info: BriefingInfo?)
	if not _attached then
		return
	end
	if ROLE_TITLES[role] == nil then
		WarehouseBriefing.Hide()
		return
	end
	if info ~= nil then
		_info = info
	end

	_role = role
	_until = untilTime
	_duration = math.max(untilTime - Workspace:GetServerTimeNow(), 1)
	renderCards()
	if _gui ~= nil then
		_gui.Enabled = true
	end
	if _timerConnection == nil then
		_timerConnection = RunService.Heartbeat:Connect(updateTimer)
	end
	updateTimer()
end

function WarehouseBriefing.SetInfo(info: BriefingInfo)
	_info = info
	if _gui ~= nil and _gui.Enabled then
		renderCards()
	end
end

function WarehouseBriefing.Hide()
	if _timerConnection ~= nil then
		_timerConnection:Disconnect()
		_timerConnection = nil
	end
	_role = ""
	if _gui ~= nil then
		_gui.Enabled = false
	end
end

function WarehouseBriefing.SetRunnerHud(visible: boolean)
	if _runnerGui == nil then
		return
	end
	if visible then
		bindHumanoid()
		updateBattery()
	end
	_runnerGui.Enabled = visible
end

function WarehouseBriefing.Destroy()
	WarehouseBriefing.Hide()
	if _humanoidConnection ~= nil then
		_humanoidConnection:Disconnect()
		_humanoidConnection = nil
	end
	if _runnerGui ~= nil then
		_runnerGui.Enabled = false
	end
	_attached = false
end

return WarehouseBriefing
