--!strict
-- Клиентский контроллер Этапа 4: Реакторный блок №66 (HUD, подводное плавание, тактильные миниигры вентилей/рычагов).

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local UserInputService = game:GetService("UserInputService")

local AudioConfig = require(ReplicatedStorage.Shared.Config.AudioConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Trove = require(ReplicatedStorage.Packages.Trove)

local RadioTowerMinigameController = {}

local PALETTE = {
	Glass = Color3.fromRGB(16, 18, 20),
	Panel = Color3.fromRGB(24, 27, 30),
	Amber = Color3.fromRGB(242, 178, 86),
	Green = Color3.fromRGB(108, 226, 148),
	Red = Color3.fromRGB(238, 84, 72),
	Cyan = Color3.fromRGB(92, 214, 224),
	Cream = Color3.fromRGB(242, 238, 226),
	Muted = Color3.fromRGB(154, 162, 168),
}

local ZONE_TITLES: { [string]: string } = {
	Zone0_Hub = "ЗОНА 0 • РЕАКТОРНЫЙ ЗАЛ",
	Zone1_Cooling = "ЗОНА 1 • БАССЕЙН ОХЛАЖДЕНИЯ",
	Zone2_Boiler = "ЗОНА 2 • КОТЕЛЬНАЯ",
	Zone3_Switchgear = "ЗОНА 3 • ЭЛЕКТРОЩИТОВАЯ",
}

local _trove = Trove.new()
local _initialized = false
local _active = false
local _underwater = false
local _swimDir = 0 -- +1 вверх, -1 вниз

local _gui: ScreenGui? = nil
local _panel: Frame? = nil
local _heatBarFill: Frame? = nil
local _heatLabel: TextLabel? = nil
local _zoneLabel: TextLabel? = nil
local _faultsLabel: TextLabel? = nil
local _fuseBadge: TextLabel? = nil
local _noticeLabel: TextLabel? = nil
local _noticeSeq = 0

local _oxyBox: Frame? = nil
local _oxyFill: Frame? = nil
local _oxyText: TextLabel? = nil
local _swimUpBtn: TextButton? = nil
local _swimDownBtn: TextButton? = nil
local _waterBlur: BlurEffect? = nil

-- Тактильная миниигра (вентиль / рычаг)
local _repairModal: Frame? = nil
local _repairTitle: TextLabel? = nil
local _repairHint: TextLabel? = nil
local _repairFill: Frame? = nil
local _wheelFrame: Frame? = nil
local _leverFrame: Frame? = nil
local _leverKnob: TextButton? = nil
local _repairActive: { Zone: string, Index: number, Kind: string, Label: string }? = nil
local _repairProgress = 0.0
local _leverExpectDown = true
local _lastDragAngle: number? = nil
local _draggingWheel = false
local _lastValveSfxAt = 0.0
local _zoneAmbSounds: { [string]: Sound } = {}
local _activeAmbKey: string? = nil
local _prevUnderwater = false
local _prevOxygen = 100

local function addCorner(inst: Instance, r: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = inst
end

local function addStroke(inst: Instance, col: Color3, thick: number): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = col
	s.Thickness = thick
	s.Transparency = 0.2
	s.Parent = inst
	return s
end

local function addMinSize(inst: Instance, w: number, h: number)
	local c = Instance.new("UISizeConstraint")
	c.MinSize = Vector2.new(w, h)
	c.Parent = inst
end

local function sendAction(payload: { [string]: any })
	local evt = RemoteNames.GetEvent(RemoteNames.Events.RadioTowerAction)
	if evt ~= nil then
		evt:FireServer(payload)
	end
end

local function showNotice(text: string, isAlert: boolean)
	if _noticeLabel == nil then
		return
	end
	_noticeSeq += 1
	local seq = _noticeSeq
	_noticeLabel.Text = text
	_noticeLabel.BackgroundColor3 = if isAlert then Color3.fromRGB(68, 22, 20) else PALETTE.Glass
	_noticeLabel.Visible = true
	task.delay(4.2, function()
		if _noticeSeq == seq and _noticeLabel ~= nil then
			_noticeLabel.Visible = false
		end
	end)
end

local function closeRepairModal(notifyServer: boolean)
	_repairActive = nil
	_repairProgress = 0
	_draggingWheel = false
	_lastDragAngle = nil
	if _repairModal ~= nil then
		_repairModal.Visible = false
	end
	if notifyServer then
		sendAction({ Kind = "CancelValve" })
	end
end

local function playLocalSfx(sfxKey: string, volMult: number?, pitchMin: number?, pitchMax: number?)
	local spec = AudioConfig.Sfx[sfxKey]
	if spec == nil then
		return
	end
	local s = Instance.new("Sound")
	s.SoundId = spec.SoundId
	s.Volume = spec.Volume * (volMult or 1)
	local pMin = pitchMin or 0.96
	local pMax = pitchMax or 1.04
	s.PlaybackSpeed = pMin + math.random() * (pMax - pMin)
	s.Parent = SoundService
	s:Play()
	task.delay(4.5, function()
		if s.Parent ~= nil then
			s:Destroy()
		end
	end)
end

local function setActiveZoneAmbient(key: string?)
	if _activeAmbKey == key then
		return
	end
	_activeAmbKey = key
	for k, snd in pairs(_zoneAmbSounds) do
		if k == key then
			if not snd.IsPlaying then
				snd:Play()
			end
		elseif snd.IsPlaying then
			snd:Stop()
		end
	end
end

local function advanceRepair(delta: number)
	if _repairActive == nil then
		return
	end
	local now = os.clock()
	if now - _lastValveSfxAt >= 0.45 then
		_lastValveSfxAt = now
		local isLever = _repairActive.Kind == "Lever"
		playLocalSfx(if isLever then "LeverPull" else "ValveTurn", 0.85, 0.94, 1.08)
	end
	_repairProgress = math.clamp(_repairProgress + delta, 0, 1)
	if _repairFill ~= nil then
		_repairFill.Size = UDim2.fromScale(_repairProgress, 1)
	end
	if _repairProgress >= 1 then
		local done = _repairActive
		closeRepairModal(false)
		if done ~= nil then
			sendAction({
				Kind = "CompleteValve",
				Zone = done.Zone,
				Index = done.Index,
			})
		end
	end
end

local function openRepairModal(info: { Zone: string, Index: number, Kind: string, Label: string })
	if
		_repairActive ~= nil
		and _repairActive.Zone == info.Zone
		and _repairActive.Index == info.Index
	then
		return
	end
	_repairActive = info
	_repairProgress = 0
	_leverExpectDown = true
	_lastDragAngle = nil
	_draggingWheel = false

	if _repairFill ~= nil then
		_repairFill.Size = UDim2.fromScale(0, 1)
	end
	if _repairTitle ~= nil then
		_repairTitle.Text = info.Label
	end
	local isLever = info.Kind == "Lever"
	if _repairHint ~= nil then
		_repairHint.Text = if isLever
			then "ДЁРГАЙ РЫЧАГ ВНИЗ-ВВЕРХ!"
			else "КРУТИ ВЕНТИЛЬ ПАЛЬЦЕМ ИЛИ ЖМИ ↻"
	end
	if _wheelFrame ~= nil then
		_wheelFrame.Visible = not isLever
		_wheelFrame.Rotation = 0
	end
	if _leverFrame ~= nil then
		_leverFrame.Visible = isLever
	end
	if _leverKnob ~= nil then
		_leverKnob.Position = UDim2.fromScale(0.1, 0.08)
	end
	if _repairModal ~= nil then
		_repairModal.Visible = true
	end
end

local function buildGui(playerGui: PlayerGui)
	local old = playerGui:FindFirstChild("RadioTowerMinigameUI")
	if old ~= nil then
		old:Destroy()
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "RadioTowerMinigameUI"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 14
	gui.Parent = playerGui
	_trove:Add(gui)
	_gui = gui

	-- Главная карточка реактора слева сверху
	local panel = Instance.new("Frame")
	panel.Name = "ReactorPanel"
	panel.Visible = false
	panel.Position = UDim2.fromScale(0.015, 0.21)
	panel.Size = UDim2.fromScale(0.28, 0.26)
	panel.BackgroundColor3 = PALETTE.Glass
	panel.BackgroundTransparency = 0.12
	panel.BorderSizePixel = 0
	panel.Parent = gui
	addCorner(panel, 6)
	addStroke(panel, PALETTE.Amber, 1.5)
	_panel = panel

	local hdr = Instance.new("TextLabel")
	hdr.Name = "HeaderLabel"
	hdr.Position = UDim2.fromScale(0.05, 0.05)
	hdr.Size = UDim2.fromScale(0.9, 0.16)
	hdr.BackgroundTransparency = 1
	hdr.Font = Enum.Font.GothamBold
	hdr.TextScaled = true
	hdr.TextXAlignment = Enum.TextXAlignment.Left
	hdr.TextColor3 = PALETTE.Amber
	hdr.Text = "РЕАКТОРНЫЙ БЛОК №66"
	hdr.Parent = panel

	local heatLabel = Instance.new("TextLabel")
	heatLabel.Name = "HeatLabel"
	heatLabel.Position = UDim2.fromScale(0.05, 0.23)
	heatLabel.Size = UDim2.fromScale(0.9, 0.14)
	heatLabel.BackgroundTransparency = 1
	heatLabel.Font = Enum.Font.Code
	heatLabel.TextScaled = true
	heatLabel.TextXAlignment = Enum.TextXAlignment.Left
	heatLabel.TextColor3 = PALETTE.Cream
	heatLabel.Text = "РАЗОГРЕВ: 0%"
	heatLabel.Parent = panel
	_heatLabel = heatLabel

	local barBg = Instance.new("Frame")
	barBg.Position = UDim2.fromScale(0.05, 0.39)
	barBg.Size = UDim2.fromScale(0.9, 0.08)
	barBg.BackgroundColor3 = Color3.fromRGB(36, 38, 42)
	barBg.BorderSizePixel = 0
	barBg.Parent = panel
	addCorner(barBg, 3)

	local barFill = Instance.new("Frame")
	barFill.Size = UDim2.fromScale(0, 1)
	barFill.BackgroundColor3 = PALETTE.Amber
	barFill.BorderSizePixel = 0
	barFill.Parent = barBg
	addCorner(barFill, 3)
	_heatBarFill = barFill

	local zoneLbl = Instance.new("TextLabel")
	zoneLbl.Name = "ZoneLabel"
	zoneLbl.Position = UDim2.fromScale(0.05, 0.51)
	zoneLbl.Size = UDim2.fromScale(0.9, 0.14)
	zoneLbl.BackgroundTransparency = 1
	zoneLbl.Font = Enum.Font.GothamMedium
	zoneLbl.TextScaled = true
	zoneLbl.TextXAlignment = Enum.TextXAlignment.Left
	zoneLbl.TextColor3 = PALETTE.Cyan
	zoneLbl.Text = "ЗОНА 0 • РЕАКТОРНЫЙ ЗАЛ"
	zoneLbl.Parent = panel
	_zoneLabel = zoneLbl

	local faultsLbl = Instance.new("TextLabel")
	faultsLbl.Name = "FaultsLabel"
	faultsLbl.Position = UDim2.fromScale(0.05, 0.67)
	faultsLbl.Size = UDim2.fromScale(0.9, 0.28)
	faultsLbl.BackgroundTransparency = 1
	faultsLbl.Font = Enum.Font.Gotham
	faultsLbl.TextScaled = true
	faultsLbl.TextWrapped = true
	faultsLbl.TextXAlignment = Enum.TextXAlignment.Left
	faultsLbl.TextColor3 = PALETTE.Green
	faultsLbl.Text = "Все контуры в норме"
	faultsLbl.Parent = panel
	_faultsLabel = faultsLbl

	-- Плашка предохранителя
	local fuseBadge = Instance.new("TextLabel")
	fuseBadge.Name = "FuseBadge"
	fuseBadge.Visible = false
	fuseBadge.AnchorPoint = Vector2.new(0.5, 0)
	fuseBadge.Position = UDim2.fromScale(0.5, 0.04)
	fuseBadge.Size = UDim2.fromScale(0.42, 0.06)
	fuseBadge.BackgroundColor3 = Color3.fromRGB(64, 48, 16)
	fuseBadge.BackgroundTransparency = 0.08
	fuseBadge.Font = Enum.Font.GothamBold
	fuseBadge.TextScaled = true
	fuseBadge.TextColor3 = PALETTE.Amber
	fuseBadge.Text = "ПРЕДОХРАНИТЕЛЬ В РУКАХ • ИЩИ ЩИТОК!"
	fuseBadge.Parent = gui
	addCorner(fuseBadge, 6)
	addStroke(fuseBadge, PALETTE.Amber, 1.5)
	_fuseBadge = fuseBadge

	-- Уведомления
	local notice = Instance.new("TextLabel")
	notice.Name = "NoticeLabel"
	notice.Visible = false
	notice.AnchorPoint = Vector2.new(0.5, 0)
	notice.Position = UDim2.fromScale(0.5, 0.12)
	notice.Size = UDim2.fromScale(0.56, 0.065)
	notice.BackgroundColor3 = PALETTE.Glass
	notice.BackgroundTransparency = 0.08
	notice.Font = Enum.Font.GothamBold
	notice.TextScaled = true
	notice.TextWrapped = true
	notice.TextColor3 = PALETTE.Cream
	notice.Text = ""
	notice.Parent = gui
	addCorner(notice, 6)
	addStroke(notice, PALETTE.Amber, 1.2)
	_noticeLabel = notice

	-- Подводный блок кислорода + сенсорные кнопки всплытия/нырка
	local oxyBox = Instance.new("Frame")
	oxyBox.Name = "OxygenPanel"
	oxyBox.Visible = false
	oxyBox.AnchorPoint = Vector2.new(0.5, 1)
	oxyBox.Position = UDim2.fromScale(0.5, 0.94)
	oxyBox.Size = UDim2.fromScale(0.36, 0.085)
	oxyBox.BackgroundColor3 = PALETTE.Glass
	oxyBox.BackgroundTransparency = 0.12
	oxyBox.BorderSizePixel = 0
	oxyBox.Parent = gui
	addCorner(oxyBox, 6)
	addStroke(oxyBox, PALETTE.Cyan, 1.5)
	_oxyBox = oxyBox

	local oxyTxt = Instance.new("TextLabel")
	oxyTxt.Position = UDim2.fromScale(0.05, 0.08)
	oxyTxt.Size = UDim2.fromScale(0.9, 0.44)
	oxyTxt.BackgroundTransparency = 1
	oxyTxt.Font = Enum.Font.GothamBold
	oxyTxt.TextScaled = true
	oxyTxt.TextColor3 = PALETTE.Cyan
	oxyTxt.Text = "КИСЛОРОД: 100%"
	oxyTxt.Parent = oxyBox
	_oxyText = oxyTxt

	local oxyBg = Instance.new("Frame")
	oxyBg.Position = UDim2.fromScale(0.05, 0.58)
	oxyBg.Size = UDim2.fromScale(0.9, 0.28)
	oxyBg.BackgroundColor3 = Color3.fromRGB(24, 34, 38)
	oxyBg.BorderSizePixel = 0
	oxyBg.Parent = oxyBox
	addCorner(oxyBg, 3)

	local oxyFill = Instance.new("Frame")
	oxyFill.Size = UDim2.fromScale(1, 1)
	oxyFill.BackgroundColor3 = PALETTE.Cyan
	oxyFill.BorderSizePixel = 0
	oxyFill.Parent = oxyBg
	addCorner(oxyFill, 3)
	_oxyFill = oxyFill

	local function makeSwimBtn(name: string, yScale: number, text: string, dir: number): TextButton
		local b = Instance.new("TextButton")
		b.Name = name
		b.Visible = false
		b.AnchorPoint = Vector2.new(1, 0.5)
		b.Position = UDim2.fromScale(0.97, yScale)
		b.Size = UDim2.fromScale(0.16, 0.10)
		b.BackgroundColor3 = PALETTE.Panel
		b.BackgroundTransparency = 0.1
		b.Font = Enum.Font.GothamBold
		b.TextScaled = true
		b.TextColor3 = PALETTE.Cream
		b.Text = text
		b.Parent = gui
		addCorner(b, 8)
		addStroke(b, PALETTE.Cyan, 1.6)
		addMinSize(b, 116, 52)
		_trove:Connect(b.MouseButton1Down, function()
			_swimDir = dir
		end)
		_trove:Connect(b.MouseButton1Up, function()
			if _swimDir == dir then
				_swimDir = 0
			end
		end)
		_trove:Connect(b.MouseLeave, function()
			if _swimDir == dir then
				_swimDir = 0
			end
		end)
		return b
	end
	_swimUpBtn = makeSwimBtn("SwimUpButton", 0.52, "ВСПЛЫТЬ ▲", 1)
	_swimDownBtn = makeSwimBtn("SwimDownButton", 0.66, "НЫРНУТЬ ▼", -1)

	-- Тактильная миниигра ремонта (вентиль / рычаг)
	local modal = Instance.new("Frame")
	modal.Name = "RepairMinigameModal"
	modal.Visible = false
	modal.AnchorPoint = Vector2.new(0.5, 0.5)
	modal.Position = UDim2.fromScale(0.5, 0.52)
	modal.Size = UDim2.fromScale(0.42, 0.56)
	modal.BackgroundColor3 = PALETTE.Glass
	modal.BackgroundTransparency = 0.06
	modal.BorderSizePixel = 0
	modal.Parent = gui
	addCorner(modal, 10)
	addStroke(modal, PALETTE.Amber, 2)
	_repairModal = modal

	local rTitle = Instance.new("TextLabel")
	rTitle.Position = UDim2.fromScale(0.06, 0.04)
	rTitle.Size = UDim2.fromScale(0.88, 0.10)
	rTitle.BackgroundTransparency = 1
	rTitle.Font = Enum.Font.GothamBold
	rTitle.TextScaled = true
	rTitle.TextColor3 = PALETTE.Amber
	rTitle.Text = "ВЕНТИЛЬ"
	rTitle.Parent = modal
	_repairTitle = rTitle

	local rHint = Instance.new("TextLabel")
	rHint.Position = UDim2.fromScale(0.06, 0.14)
	rHint.Size = UDim2.fromScale(0.88, 0.08)
	rHint.BackgroundTransparency = 1
	rHint.Font = Enum.Font.GothamMedium
	rHint.TextScaled = true
	rHint.TextColor3 = PALETTE.Cream
	rHint.Text = "КРУТИ ПАЛЬЦЕМ ПО КРУГУ"
	rHint.Parent = modal
	_repairHint = rHint

	local rBarBg = Instance.new("Frame")
	rBarBg.Position = UDim2.fromScale(0.08, 0.24)
	rBarBg.Size = UDim2.fromScale(0.84, 0.06)
	rBarBg.BackgroundColor3 = Color3.fromRGB(36, 38, 42)
	rBarBg.BorderSizePixel = 0
	rBarBg.Parent = modal
	addCorner(rBarBg, 4)

	local rFill = Instance.new("Frame")
	rFill.Size = UDim2.fromScale(0, 1)
	rFill.BackgroundColor3 = PALETTE.Green
	rFill.BorderSizePixel = 0
	rFill.Parent = rBarBg
	addCorner(rFill, 4)
	_repairFill = rFill

	-- Колесо вентиля (круговое вращение пальцем + кнопка быстрого оборота)
	local wheel = Instance.new("Frame")
	wheel.Name = "WheelControl"
	wheel.AnchorPoint = Vector2.new(0.5, 0.5)
	wheel.Position = UDim2.fromScale(0.5, 0.56)
	wheel.Size = UDim2.fromScale(0.46, 0.46)
	wheel.BackgroundColor3 = Color3.fromRGB(112, 34, 28)
	wheel.BorderSizePixel = 0
	wheel.Parent = modal
	local wAspect = Instance.new("UIAspectRatioConstraint")
	wAspect.Parent = wheel
	addCorner(wheel, 999)
	addStroke(wheel, PALETTE.Amber, 4)
	_wheelFrame = wheel

	local spokeH = Instance.new("Frame")
	spokeH.AnchorPoint = Vector2.new(0.5, 0.5)
	spokeH.Position = UDim2.fromScale(0.5, 0.5)
	spokeH.Size = UDim2.fromScale(0.88, 0.14)
	spokeH.BackgroundColor3 = PALETTE.Amber
	spokeH.BorderSizePixel = 0
	spokeH.Parent = wheel

	local spokeV = Instance.new("Frame")
	spokeV.AnchorPoint = Vector2.new(0.5, 0.5)
	spokeV.Position = UDim2.fromScale(0.5, 0.5)
	spokeV.Size = UDim2.fromScale(0.14, 0.88)
	spokeV.BackgroundColor3 = PALETTE.Amber
	spokeV.BorderSizePixel = 0
	spokeV.Parent = wheel

	local spinTap = Instance.new("TextButton")
	spinTap.Size = UDim2.fromScale(1, 1)
	spinTap.BackgroundTransparency = 1
	spinTap.Text = "↻"
	spinTap.Font = Enum.Font.GothamBlack
	spinTap.TextScaled = true
	spinTap.TextColor3 = PALETTE.Cream
	spinTap.Parent = wheel
	_trove:Connect(spinTap.InputBegan, function(input: InputObject)
		if
			input.UserInputType == Enum.UserInputType.Touch
			or input.UserInputType == Enum.UserInputType.MouseButton1
		then
			_draggingWheel = true
			local center = wheel.AbsolutePosition + wheel.AbsoluteSize * 0.5
			_lastDragAngle = math.atan2(input.Position.Y - center.Y, input.Position.X - center.X)
		end
	end)
	_trove:Connect(spinTap.Activated, function()
		if _wheelFrame ~= nil then
			_wheelFrame.Rotation += 38
		end
		advanceRepair(0.14)
	end)

	-- Рычаг давления (дёргать вверх-вниз)
	local lever = Instance.new("Frame")
	lever.Name = "LeverControl"
	lever.Visible = false
	lever.AnchorPoint = Vector2.new(0.5, 0.5)
	lever.Position = UDim2.fromScale(0.5, 0.56)
	lever.Size = UDim2.fromScale(0.32, 0.46)
	lever.BackgroundColor3 = Color3.fromRGB(32, 34, 38)
	lever.BorderSizePixel = 0
	lever.Parent = modal
	addCorner(lever, 8)
	addStroke(lever, PALETTE.Amber, 2)
	_leverFrame = lever

	local knob = Instance.new("TextButton")
	knob.Name = "LeverKnob"
	knob.Position = UDim2.fromScale(0.1, 0.08)
	knob.Size = UDim2.fromScale(0.8, 0.34)
	knob.BackgroundColor3 = PALETTE.Red
	knob.Font = Enum.Font.GothamBold
	knob.TextScaled = true
	knob.TextColor3 = PALETTE.Cream
	knob.Text = "ДЁРНУТЬ ▼"
	knob.Parent = lever
	addCorner(knob, 8)
	addMinSize(knob, 88, 52)
	_leverKnob = knob
	_trove:Connect(knob.Activated, function()
		_leverExpectDown = not _leverExpectDown
		knob.Position = if _leverExpectDown
			then UDim2.fromScale(0.1, 0.08)
			else UDim2.fromScale(0.1, 0.58)
		knob.Text = if _leverExpectDown then "ДЁРНУТЬ ▼" else "ПОДНЯТЬ ▲"
		advanceRepair(0.25)
	end)

	-- Кнопка экстренного выхода
	local cancelBtn = Instance.new("TextButton")
	cancelBtn.Name = "CancelRepairButton"
	cancelBtn.AnchorPoint = Vector2.new(0.5, 1)
	cancelBtn.Position = UDim2.fromScale(0.5, 0.96)
	cancelBtn.Size = UDim2.fromScale(0.56, 0.13)
	cancelBtn.BackgroundColor3 = Color3.fromRGB(88, 28, 24)
	cancelBtn.Font = Enum.Font.GothamBold
	cancelBtn.TextScaled = true
	cancelBtn.TextColor3 = PALETTE.Cream
	cancelBtn.Text = "УБЕЖАТЬ (ОТМЕНА)"
	cancelBtn.Parent = modal
	addCorner(cancelBtn, 6)
	addStroke(cancelBtn, PALETTE.Red, 1.5)
	addMinSize(cancelBtn, 160, 48)
	_trove:Connect(cancelBtn.Activated, function()
		closeRepairModal(true)
	end)
end

local function applyState(data: any)
	if typeof(data) ~= "table" then
		return
	end
	_active = data.Active == true
	if _panel ~= nil then
		_panel.Visible = _active
	end

	if not _active then
		_underwater = false
		_prevUnderwater = false
		_prevOxygen = 100
		_swimDir = 0
		setActiveZoneAmbient(nil)
		closeRepairModal(false)
		if _oxyBox ~= nil then
			_oxyBox.Visible = false
		end
		if _swimUpBtn ~= nil then
			_swimUpBtn.Visible = false
		end
		if _swimDownBtn ~= nil then
			_swimDownBtn.Visible = false
		end
		if _fuseBadge ~= nil then
			_fuseBadge.Visible = false
		end
		if _waterBlur ~= nil then
			_waterBlur.Enabled = false
		end
		if typeof(data.Notice) == "string" and data.Notice ~= "" then
			showNotice(data.Notice, data.Result ~= "Victory")
		end
		return
	end

	local heat = tonumber(data.HeatPercent) or 0
	if _heatLabel ~= nil then
		_heatLabel.Text = string.format("РАЗОГРЕВ: %d%%", heat)
	end
	if _heatBarFill ~= nil then
		_heatBarFill.Size = UDim2.fromScale(math.clamp(heat / 100, 0, 1), 1)
	end

	local sub = tostring(data.SubZone or "Zone0_Hub")
	if _zoneLabel ~= nil then
		_zoneLabel.Text = ZONE_TITLES[sub] or sub
	end

	local lines: { string } = {}
	if typeof(data.FaultZ1) == "string" then
		table.insert(lines, "01 Охлаждение: " .. data.FaultZ1)
	end
	if typeof(data.FaultZ2) == "string" then
		table.insert(lines, "02 Котельная: " .. data.FaultZ2)
	end
	if data.FaultZ3 == true then
		local numTxt = if typeof(data.TargetPanelNumber) == "number"
			then ("Щиток №" .. tostring(data.TargetPanelNumber))
			else "смотри табло Зоны 0"
		table.insert(lines, "03 Щитовая: " .. numTxt)
	end
	if _faultsLabel ~= nil then
		if #lines > 0 then
			_faultsLabel.Text = table.concat(lines, "\n")
			_faultsLabel.TextColor3 = PALETTE.Red
		else
			_faultsLabel.Text = "Все контуры в норме"
			_faultsLabel.TextColor3 = PALETTE.Green
		end
	end

	if _fuseBadge ~= nil then
		_fuseBadge.Visible = data.CarryingFuse == true
	end

	_underwater = data.Underwater == true
	local oxy = math.clamp(tonumber(data.Oxygen) or 100, 0, 100)
	if _underwater and not _prevUnderwater then
		playLocalSfx("WaterSplash", 0.9, 0.95, 1.05)
	elseif (not _underwater and _prevUnderwater) or (_underwater and oxy - _prevOxygen >= 15) then
		playLocalSfx("AirGasp", 0.9, 0.96, 1.05)
	end
	_prevUnderwater = _underwater
	_prevOxygen = oxy

	-- Локальные эмбиенты подзон Реакторного блока (вода / 50 Гц в Зоне 3 / гул реактора в Зоне 0)
	if _underwater then
		setActiveZoneAmbient("AmbUnderwater")
	elseif sub == "Zone3_Switchgear" then
		setActiveZoneAmbient("AmbZone3Hum50")
	elseif sub == "Zone0_Hub" then
		setActiveZoneAmbient("AmbReactorHum")
	else
		setActiveZoneAmbient(nil)
	end

	if _oxyBox ~= nil then
		_oxyBox.Visible = _underwater
	end
	if _swimUpBtn ~= nil then
		_swimUpBtn.Visible = _underwater
	end
	if _swimDownBtn ~= nil then
		_swimDownBtn.Visible = _underwater
	end
	if _waterBlur ~= nil then
		_waterBlur.Enabled = _underwater
	end
	if _oxyText ~= nil then
		_oxyText.Text = if oxy <= 30
			then string.format("КИСЛОРОД: %d%% • ВСПЛЫВАЙ В КАРМАН!", oxy)
			else string.format("КИСЛОРОД: %d%%", oxy)
		_oxyText.TextColor3 = if oxy <= 30 then PALETTE.Red else PALETTE.Cyan
	end
	if _oxyFill ~= nil then
		_oxyFill.Size = UDim2.fromScale(oxy / 100, 1)
		_oxyFill.BackgroundColor3 = if oxy <= 30 then PALETTE.Red else PALETTE.Cyan
	end

	if typeof(data.ActiveRepair) == "table" then
		openRepairModal(data.ActiveRepair)
	elseif _repairActive ~= nil then
		closeRepairModal(false)
	end

	if typeof(data.Notice) == "string" and data.Notice ~= "" then
		showNotice(data.Notice, data.Alert == true)
	end
end

function RadioTowerMinigameController.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function RadioTowerMinigameController.Start()
	local lp = Players.LocalPlayer
	local pg = lp:WaitForChild("PlayerGui") :: PlayerGui
	buildGui(pg)

	local blur = Instance.new("BlurEffect")
	blur.Name = "ReactorUnderwaterBlur"
	blur.Size = 7
	blur.Enabled = false
	blur.Parent = Lighting
	_trove:Add(blur)
	_waterBlur = blur

	for _, ambKey in ipairs({ "AmbReactorHum", "AmbUnderwater", "AmbZone3Hum50" }) do
		local spec = AudioConfig.Sfx[ambKey]
		if spec ~= nil then
			local s = Instance.new("Sound")
			s.Name = "Reactor_" .. ambKey
			s.SoundId = spec.SoundId
			s.Volume = spec.Volume
			s.Looped = true
			s.Parent = SoundService
			_trove:Add(s)
			_zoneAmbSounds[ambKey] = s
		end
	end

	local stateEvt = RemoteNames.GetEvent(RemoteNames.Events.RadioTowerStateChanged)
	if stateEvt ~= nil then
		_trove:Connect(stateEvt.OnClientEvent, applyState)
	end

	-- Круговое вращение вентиля пальцем/мышью
	_trove:Connect(UserInputService.InputChanged, function(input: InputObject)
		if
			not _draggingWheel
			or _wheelFrame == nil
			or _repairActive == nil
			or (
				input.UserInputType ~= Enum.UserInputType.Touch
				and input.UserInputType ~= Enum.UserInputType.MouseMovement
			)
		then
			return
		end
		local center = _wheelFrame.AbsolutePosition + _wheelFrame.AbsoluteSize * 0.5
		local angle = math.atan2(input.Position.Y - center.Y, input.Position.X - center.X)
		if _lastDragAngle ~= nil then
			local delta = angle - _lastDragAngle
			if delta > math.pi then
				delta -= math.pi * 2
			elseif delta < -math.pi then
				delta += math.pi * 2
			end
			_wheelFrame.Rotation += math.deg(delta)
			advanceRepair(math.abs(delta) / (math.pi * 5.2))
		end
		_lastDragAngle = angle
	end)

	_trove:Connect(UserInputService.InputEnded, function(input: InputObject)
		if
			input.UserInputType == Enum.UserInputType.Touch
			or input.UserInputType == Enum.UserInputType.MouseButton1
		then
			_draggingWheel = false
			_lastDragAngle = nil
		end
	end)

	-- Плавное подводное плавание (антигравитация + кнопки ВСПЛЫТЬ/НЫРНУТЬ или Space/C)
	_trove:Connect(RunService.Heartbeat, function()
		if not _active or not _underwater then
			return
		end
		local char = lp.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hrp == nil or not hrp:IsA("BasePart") or hum == nil then
			return
		end
		local vy = 0.0
		if _swimDir ~= 0 then
			vy = _swimDir * 15
		elseif UserInputService:IsKeyDown(Enum.KeyCode.Space) then
			vy = 15
		elseif
			UserInputService:IsKeyDown(Enum.KeyCode.C)
			or UserInputService:IsKeyDown(Enum.KeyCode.LeftControl)
		then
			vy = -15
		else
			vy = 0.8 -- лёгкая нейтральная плавучесть
		end
		local cur = hrp.AssemblyLinearVelocity
		hrp.AssemblyLinearVelocity = Vector3.new(cur.X * 0.92, vy, cur.Z * 0.92)
	end)
end

function RadioTowerMinigameController.Destroy()
	_trove:Clean()
end

return RadioTowerMinigameController
