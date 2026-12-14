--!strict

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local SafeWait = require(ReplicatedStorage.Shared.Util.SafeWait)
local Trove = require(ReplicatedStorage.Packages.Trove)

local WarehouseMinigameController = {}

local PALETTE = {
	Paper = Color3.fromRGB(237, 228, 205),
	DarkWood = Color3.fromRGB(46, 34, 26),
	PanelBg = Color3.fromRGB(28, 24, 21),
	SovietRed = Color3.fromRGB(179, 38, 30),
	PineGreen = Color3.fromRGB(46, 125, 70),
	Amber = Color3.fromRGB(214, 152, 42),
	RadarBg = Color3.fromRGB(14, 26, 22),
	RadarGrid = Color3.fromRGB(36, 74, 58),
	RunnerCyan = Color3.fromRGB(72, 232, 210),
	Ink = Color3.fromRGB(28, 22, 18),
	CreamText = Color3.fromRGB(244, 236, 214),
}

local ROLE_TITLES: { [string]: string } = {
	Runner = "РОЛЬ: БЕГУН (СКЛАД)",
	Dispatcher = "РОЛЬ: ДИСПЕТЧЕР ВОРОТ",
	Coordinator = "РОЛЬ: КООРДИНАТОР",
	Spectator = "НАБЛЮДАТЕЛЬ",
}

local GATE_POS_ON_MAP: { { X: number, Y: number, Label: string, Desc: string } } = {
	[1] = { X = 0.501, Y = 0.750, Label = "В1", Desc = "Ворота 1 (А ↔ Б)" },
	[2] = { X = 0.254, Y = 0.500, Label = "В2", Desc = "Ворота 2 (А ↔ В)" },
	[3] = { X = 0.748, Y = 0.500, Label = "В3", Desc = "Ворота 3 (Б ↔ Г)" },
	[4] = { X = 0.501, Y = 0.251, Label = "В4", Desc = "Ворота 4 (В ↔ Г)" },
}

local CAMERA_SPECS: { { Id: number, Short: string, Title: string, Pos: Vector3, Look: Vector3 } } =
	{
		[1] = {
			Id = 1,
			Short = "К1",
			Title = "КАМ-1 • Сектор А (Лифт)",
			Pos = Vector3.new(-178, 23, -288.5),
			Look = Vector3.new(-176, 9, -490),
		},
		[2] = {
			Id = 2,
			Short = "К2",
			Title = "КАМ-2 • Ворота 1 (А ↔ Б)",
			Pos = Vector3.new(-95, 21, -476),
			Look = Vector3.new(40, 10, -476),
		},
		[3] = {
			Id = 3,
			Short = "К3",
			Title = "КАМ-3 • Сектор Б",
			Pos = Vector3.new(48, 23, -288.5),
			Look = Vector3.new(48, 10, -610),
		},
		[4] = {
			Id = 4,
			Short = "К4",
			Title = "КАМ-4 • Сектор В",
			Pos = Vector3.new(-180, 23, -1041.5),
			Look = Vector3.new(-180, 10, -730),
		},
		[5] = {
			Id = 5,
			Short = "К5",
			Title = "КАМ-5 • Ворота 4 (В ↔ Г)",
			Pos = Vector3.new(-105, 21, -855),
			Look = Vector3.new(45, 10, -855),
		},
		[6] = {
			Id = 6,
			Short = "К6",
			Title = "КАМ-6 • Сектор Г",
			Pos = Vector3.new(48, 23, -1041.5),
			Look = Vector3.new(48, 10, -720),
		},
	}

local _trove = Trove.new()
local _initialized = false

local _gui: ScreenGui? = nil
local _rolePanel: Frame? = nil
local _roleHeader: TextLabel? = nil
local _roleBody: TextLabel? = nil
local _toggleTabletBtn: TextButton? = nil
local _openCctvBtn: TextButton? = nil
local _openDecryptBtn: TextButton? = nil
local _debugRolesRow: Frame? = nil
local _noticeLabel: TextLabel? = nil

-- Кинематографичный переход смены ролей на чёрном экране
local _transitionGui: ScreenGui? = nil
local _transitionCurtain: Frame? = nil
local _transitionTextBox: Frame? = nil
local _transitionCountLabel: TextLabel? = nil
local _transitionNextLabel: TextLabel? = nil
local _transitionRoleLabel: TextLabel? = nil
local _transitionTween: Tween? = nil

-- Миниигра дешифровки кода Координатора
local _decryptOverlay: Frame? = nil
local _decryptProgressLabel: TextLabel? = nil
local _decryptChannelButtons: { TextButton } = {}

-- Камеры видеонаблюдения Диспетчера
local _cctvOverlay: Frame? = nil
local _cctvHeaderLabel: TextLabel? = nil
local _cctvStatusLabel: TextLabel? = nil
local _cctvCamButtons: { TextButton } = {}
local _cctvGateButtons: { TextButton } = {}
local _cctvIrPart: Part? = nil
local _cctvIrLight: SpotLight? = nil
local _cctvColorFx: ColorCorrectionEffect? = nil
local _activeCameraIdx = 0
local _cctvPanTime = 0
local _hiddenCamParts: { BasePart } = {}
local _hiddenExternalGuiEnabled: { [string]: boolean } = {}

-- Тактический планшет (карта Координатора / пульт Диспетчера)
local _tacticalPanel: Frame? = nil
local _tacticalTitle: TextLabel? = nil
local _mapGates: { Frame } = {}
local _runnerMarker: Frame? = nil
local _crateMarker: Frame? = nil
local _crateMarkerLabel: TextLabel? = nil
local _tacticalInfoLabel: TextLabel? = nil
local _tacticalCodeLabel: TextLabel? = nil
local _tacticalButtonsBox: Frame? = nil

-- Окно вскрытия пломбы Бегуна
local _lockpickOverlay: Frame? = nil
local _lockpickTitle: TextLabel? = nil
local _codeSection: Frame? = nil
local _codeDisplay: TextLabel? = nil
local _clampSection: Frame? = nil
local _clampTitle: TextLabel? = nil
local _clampZone: Frame? = nil
local _clampCursor: Frame? = nil
local _clampBtn: TextButton? = nil

local _enteredDigits = ""
local _cursorPos = 0.5
local _cursorDir = 1
local _zoneStart = 0.38
local _zoneWidth = 0.24
local _lockpickVisible = false
local _codeSolved = false
local _noticeSeq = 0
local _inRoleTransition = false
local _tacticalExpanded = true
local _lastRole = ""
local _lastState: { [string]: any }? = nil

local function sendAction(payload: { [string]: any })
	local evt = RemoteNames.GetEvent(RemoteNames.Events.MinigameAction)
	if evt ~= nil then
		evt:FireServer(payload)
	end
end

local function addCorner(parent: Instance, radius: number)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = parent
end

local function addStroke(parent: Instance, color: Color3, thickness: number)
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = color
	stroke.Thickness = thickness
	stroke.Parent = parent
end

local function addTextConstraint(label: TextLabel | TextButton, minSize: number, maxSize: number)
	local c = Instance.new("UITextSizeConstraint")
	c.MinTextSize = minSize
	c.MaxTextSize = maxSize
	c.Parent = label
end

local function randomizeClampZone()
	_zoneWidth = 0.24
	_zoneStart = 0.14 + math.random() * (0.86 - _zoneWidth - 0.14)
	if _clampZone ~= nil then
		_clampZone.Position = UDim2.fromScale(_zoneStart, 0)
		_clampZone.Size = UDim2.fromScale(_zoneWidth, 1)
	end
end

local function showNotice(text: string, isAlert: boolean?)
	if _noticeLabel == nil then
		return
	end
	_noticeSeq += 1
	local seq = _noticeSeq
	_noticeLabel.Text = text
	_noticeLabel.BackgroundColor3 = if isAlert then PALETTE.SovietRed else PALETTE.DarkWood
	_noticeLabel.Visible = true
	task.delay(3.5, function()
		if _noticeSeq == seq and _noticeLabel ~= nil then
			_noticeLabel.Visible = false
		end
	end)
end

local function stopTransitionTween()
	if _transitionTween ~= nil then
		_transitionTween:Cancel()
		_transitionTween = nil
	end
end

local function setTransitionTextAlpha(alpha: number)
	if _transitionCountLabel ~= nil then
		_transitionCountLabel.TextTransparency = alpha
	end
	if _transitionNextLabel ~= nil then
		_transitionNextLabel.TextTransparency = alpha
	end
	if _transitionRoleLabel ~= nil then
		_transitionRoleLabel.TextTransparency = alpha
	end
end

local function tweenTransitionLabels(targetAlpha: number, duration: number)
	local info = TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	for _, lbl in ipairs({ _transitionCountLabel, _transitionNextLabel, _transitionRoleLabel }) do
		if lbl ~= nil then
			TweenService:Create(lbl, info, { TextTransparency = targetAlpha }):Play()
		end
	end
end

local function playTransitionPhase(phase: string, data: { [string]: any })
	stopTransitionTween()
	if _transitionGui == nil or _transitionCurtain == nil or _transitionTextBox == nil then
		return
	end

	if phase == "FadeIn" then
		_inRoleTransition = true
		_transitionGui.Enabled = true
		_transitionTextBox.Visible = false
		setTransitionTextAlpha(1)
		_transitionCurtain.Visible = true
		local tween = TweenService:Create(
			_transitionCurtain,
			TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ BackgroundTransparency = 0 }
		)
		_transitionTween = tween
		tween:Play()
	elseif phase == "ShowText" then
		_inRoleTransition = true
		_transitionGui.Enabled = true
		_transitionCurtain.Visible = true
		_transitionCurtain.BackgroundTransparency = 0

		local banner = data.TransitionBanner :: {
			Delivered: number?,
			Total: number?,
			NextRunner: string?,
		}?
		local delivered = if banner ~= nil
			then (tonumber(banner.Delivered) or 1)
			else (tonumber(data.Delivered) or 1)
		local total = if banner ~= nil
			then (tonumber(banner.Total) or 3)
			else (tonumber(data.TargetDeliveries) or 3)
		local nextRunner = if banner ~= nil then tostring(banner.NextRunner or "?") else "?"

		local role = tostring(data.Role or "Spectator")
		local roleText = if role == "Runner"
			then "Твоя роль: БЕГУН"
			elseif role == "Dispatcher" then "Твоя роль: ДИСПЕТЧЕР"
			elseif role == "Coordinator" then "Твоя роль: КООРДИНАТОР"
			else "НАБЛЮДАТЕЛЬ"

		if _transitionCountLabel ~= nil then
			_transitionCountLabel.Text = string.format("%d / %d", delivered, total)
		end
		if _transitionNextLabel ~= nil then
			_transitionNextLabel.Text =
				string.format("Следующий бегун: %s", nextRunner)
		end
		if _transitionRoleLabel ~= nil then
			_transitionRoleLabel.Text = roleText
		end

		setTransitionTextAlpha(1)
		_transitionTextBox.Visible = true
		tweenTransitionLabels(0, 0.35)
	elseif phase == "FadeOut" then
		_inRoleTransition = false
		_transitionGui.Enabled = true
		_transitionCurtain.Visible = true
		tweenTransitionLabels(1, 0.25)

		local tween = TweenService:Create(
			_transitionCurtain,
			TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut),
			{ BackgroundTransparency = 1 }
		)
		_transitionTween = tween
		tween.Completed:Connect(function()
			if _transitionTween == tween and not _inRoleTransition then
				_transitionTween = nil
				if _transitionTextBox ~= nil then
					_transitionTextBox.Visible = false
				end
				if _transitionCurtain ~= nil then
					_transitionCurtain.Visible = false
				end
				if _transitionGui ~= nil then
					_transitionGui.Enabled = false
				end
			end
		end)
		tween:Play()
	elseif phase == "Reset" then
		_inRoleTransition = false
		_transitionTextBox.Visible = false
		setTransitionTextAlpha(1)
		_transitionCurtain.BackgroundTransparency = 1
		_transitionCurtain.Visible = false
		_transitionGui.Enabled = false
	end
end

local function restoreHiddenCameraParts()
	for _, part in ipairs(_hiddenCamParts) do
		if part.Parent ~= nil then
			part.LocalTransparencyModifier = 0
		end
	end
	table.clear(_hiddenCamParts)
end

local function hideCameraAssembly(camIdx: number)
	restoreHiddenCameraParts()
	local map = Workspace:FindFirstChild("Map")
	local wh = if map ~= nil then map:FindFirstChild("Warehouse") else nil
	local cams = if wh ~= nil then wh:FindFirstChild("SecurityCameras") else nil
	local camPart = if cams ~= nil then cams:FindFirstChild("SecurityCam_" .. camIdx) else nil
	if camPart == nil then
		return
	end
	if camPart:IsA("BasePart") then
		camPart.LocalTransparencyModifier = 1
		table.insert(_hiddenCamParts, camPart)
	end
	for _, desc in ipairs(camPart:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.LocalTransparencyModifier = 1
			table.insert(_hiddenCamParts, desc)
		end
	end
end

local function setExternalHudsSuppressed(suppress: boolean)
	local playerGui = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
	if playerGui == nil then
		return
	end
	if suppress then
		for _, guiName in ipairs({ "HUD_Mobile", "ItemsHudUI" }) do
			local sg = playerGui:FindFirstChild(guiName)
			if sg ~= nil and sg:IsA("ScreenGui") then
				if _hiddenExternalGuiEnabled[guiName] == nil then
					_hiddenExternalGuiEnabled[guiName] = sg.Enabled
				end
				sg.Enabled = false
			end
		end
	else
		for guiName, wasEnabled in pairs(_hiddenExternalGuiEnabled) do
			local sg = playerGui:FindFirstChild(guiName)
			if sg ~= nil and sg:IsA("ScreenGui") then
				sg.Enabled = wasEnabled
			end
		end
		table.clear(_hiddenExternalGuiEnabled)
	end
end

local function getCameraTargetCFrame(camIdx: number, panTime: number?): CFrame
	local spec = CAMERA_SPECS[camIdx]
	local yaw = math.sin((panTime or 0) * 0.45) * math.rad(26)
	local map = Workspace:FindFirstChild("Map")
	local wh = if map ~= nil then map:FindFirstChild("Warehouse") else nil
	local cams = if wh ~= nil then wh:FindFirstChild("SecurityCameras") else nil
	local camPart = if cams ~= nil then cams:FindFirstChild("SecurityCam_" .. camIdx) else nil
	if camPart ~= nil and camPart:IsA("BasePart") then
		-- Поворачиваем камеру влево-вправо и выносим точку обзора вперёд за козырёк и линзу
		return (camPart.CFrame * CFrame.Angles(0, yaw, 0)) * CFrame.new(0, 0, -2.5)
	end
	if spec ~= nil then
		return (CFrame.lookAt(spec.Pos, spec.Look) * CFrame.Angles(0, yaw, 0))
			* CFrame.new(0, 0, -2.5)
	end
	return CFrame.new(0, 22, -450)
end

local function ensureCctvEffects()
	if _cctvIrPart == nil or _cctvIrPart.Parent == nil then
		local emitter = Instance.new("Part")
		emitter.Name = "WarehouseCctvIrEmitter"
		emitter.Size = Vector3.new(0.2, 0.2, 0.2)
		emitter.Transparency = 1
		emitter.Anchored = true
		emitter.CanCollide = false
		emitter.CanQuery = false
		emitter.CanTouch = false
		emitter.CastShadow = false
		emitter.Parent = Workspace.CurrentCamera or Workspace
		_trove:Add(emitter)
		_cctvIrPart = emitter

		local spot = Instance.new("SpotLight")
		spot.Name = "CctvNightVisionLight"
		spot.Face = Enum.NormalId.Front
		spot.Color = Color3.fromRGB(190, 240, 205)
		spot.Range = 175
		spot.Angle = 96
		spot.Brightness = 2.2
		spot.Shadows = false
		spot.Enabled = false
		spot.Parent = emitter
		_cctvIrLight = spot
	end

	if _cctvColorFx == nil or _cctvColorFx.Parent == nil then
		local cc = Instance.new("ColorCorrectionEffect")
		cc.Name = "WarehouseCctvFilter"
		cc.Brightness = 0.08
		cc.Contrast = 0.14
		cc.Saturation = -0.38
		cc.TintColor = Color3.fromRGB(205, 250, 215)
		cc.Enabled = false
		cc.Parent = Lighting
		_trove:Add(cc)
		_cctvColorFx = cc
	end
end

local function disableCctvView()
	restoreHiddenCameraParts()
	setExternalHudsSuppressed(false)
	_cctvPanTime = 0
	if _activeCameraIdx == 0 and (_cctvOverlay == nil or not _cctvOverlay.Visible) then
		return
	end
	_activeCameraIdx = 0
	if _cctvIrLight ~= nil then
		_cctvIrLight.Enabled = false
	end
	if _cctvColorFx ~= nil then
		_cctvColorFx.Enabled = false
	end
	if _cctvOverlay ~= nil then
		_cctvOverlay.Visible = false
	end
	local cam = Workspace.CurrentCamera
	if cam ~= nil then
		if cam.CameraType ~= Enum.CameraType.Custom then
			cam.CameraType = Enum.CameraType.Custom
		end
		cam.FieldOfView = 70
	end
end

local function applyCctvView(camIndex: number)
	if camIndex < 1 or camIndex > #CAMERA_SPECS then
		disableCctvView()
		return
	end
	ensureCctvEffects()
	local cameraChanged = _activeCameraIdx ~= camIndex
	_activeCameraIdx = camIndex
	if cameraChanged then
		_cctvPanTime = 0
		hideCameraAssembly(camIndex)
	end
	setExternalHudsSuppressed(true)

	if _cctvIrLight ~= nil then
		_cctvIrLight.Enabled = true
	end
	if _cctvColorFx ~= nil then
		_cctvColorFx.Enabled = true
	end
	if _cctvOverlay ~= nil then
		_cctvOverlay.Visible = true
	end
	if _cctvHeaderLabel ~= nil then
		local spec = CAMERA_SPECS[camIndex]
		_cctvHeaderLabel.Text = string.format("%s  •  ● REC", spec.Title)
	end
	for idx, btn in ipairs(_cctvCamButtons) do
		local selected = idx == camIndex
		btn.BackgroundColor3 = if selected then PALETTE.Amber else PALETTE.DarkWood
		btn.TextColor3 = if selected then PALETTE.Ink else PALETTE.CreamText
	end
end

local function selectCctvCamera(camIndex: number)
	sendAction({ Action = "SelectCamera", CameraIndex = camIndex })
end

local function refreshCodeDisplay()
	if _codeDisplay == nil then
		return
	end
	local chars = {}
	for i = 1, 3 do
		local ch = string.sub(_enteredDigits, i, i)
		table.insert(chars, if ch ~= "" then ch else "_")
	end
	_codeDisplay.Text = table.concat(chars, "   ")
end

local function makeMapLabel(
	parent: Instance,
	name: string,
	text: string,
	pos: UDim2,
	size: UDim2,
	color: Color3,
	font: Enum.Font?
)
	local lbl = Instance.new("TextLabel")
	lbl.Name = name
	lbl.Size = size
	lbl.Position = pos
	lbl.BackgroundTransparency = 1
	lbl.TextColor3 = color
	lbl.Font = font or Enum.Font.GothamBold
	lbl.TextScaled = true
	lbl.Text = text
	lbl.Parent = parent
	addTextConstraint(lbl, 7, 16)
	return lbl
end

local function buildTacticalPanel(gui: ScreenGui)
	local panel = Instance.new("Frame")
	panel.Name = "TacticalPanel"
	panel.Visible = false
	panel.Size = UDim2.fromScale(0.62, 0.72)
	panel.Position = UDim2.fromScale(0.36, 0.17)
	panel.BackgroundColor3 = PALETTE.PanelBg
	panel.BackgroundTransparency = 0.04
	panel.Parent = gui
	addCorner(panel, 12)
	addStroke(panel, PALETTE.Amber, 2)
	_tacticalPanel = panel

	local title = Instance.new("TextLabel")
	title.Name = "Header"
	title.Size = UDim2.fromScale(0.84, 0.11)
	title.Position = UDim2.fromScale(0.015, 0.015)
	title.BackgroundColor3 = PALETTE.SovietRed
	title.TextColor3 = PALETTE.CreamText
	title.Font = Enum.Font.GothamBold
	title.TextScaled = true
	title.Text = "ПЛАНШЕТ СМЕНЫ #66"
	title.Parent = panel
	addCorner(title, 8)
	addTextConstraint(title, 12, 22)
	_tacticalTitle = title

	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "CloseTabletBtn"
	closeBtn.Size = UDim2.fromScale(0.125, 0.11)
	closeBtn.Position = UDim2.fromScale(0.865, 0.015)
	closeBtn.BackgroundColor3 = PALETTE.DarkWood
	closeBtn.TextColor3 = PALETTE.CreamText
	closeBtn.Font = Enum.Font.GothamBold
	closeBtn.TextScaled = true
	closeBtn.Modal = true
	closeBtn.Text = "Свернуть"
	closeBtn.Parent = panel
	addCorner(closeBtn, 8)
	addStroke(closeBtn, PALETTE.Paper, 1)
	addTextConstraint(closeBtn, 10, 16)
	closeBtn.Activated:Connect(function()
		_tacticalExpanded = false
		panel.Visible = false
	end)

	-- Левая половина: 2D схема склада (пропорции 461:760)
	local mapContainer = Instance.new("Frame")
	mapContainer.Name = "MapContainer"
	mapContainer.Size = UDim2.fromScale(0.46, 0.83)
	mapContainer.Position = UDim2.fromScale(0.02, 0.145)
	mapContainer.BackgroundColor3 = PALETTE.RadarBg
	mapContainer.Parent = panel
	addCorner(mapContainer, 8)
	addStroke(mapContainer, PALETTE.PineGreen, 2)

	local mapFrame = Instance.new("Frame")
	mapFrame.Name = "WarehouseMap"
	mapFrame.AnchorPoint = Vector2.new(0.5, 0.5)
	mapFrame.Position = UDim2.fromScale(0.5, 0.5)
	mapFrame.Size = UDim2.fromScale(0.92, 0.94)
	mapFrame.BackgroundColor3 = Color3.fromRGB(16, 30, 25)
	mapFrame.ClipsDescendants = true
	mapFrame.Parent = mapContainer
	addStroke(mapFrame, PALETTE.RadarGrid, 1.5)

	local mapRatio = Instance.new("UIAspectRatioConstraint")
	mapRatio.AspectRatio = 461 / 760
	mapRatio.AspectType = Enum.AspectType.FitWithinMaxSize
	mapRatio.Parent = mapFrame

	-- Перегородки между 4 секторами
	local divV = Instance.new("Frame")
	divV.Name = "DividerNS"
	divV.Size = UDim2.fromScale(0.015, 1)
	divV.Position = UDim2.fromScale(0.494, 0)
	divV.BackgroundColor3 = Color3.fromRGB(115, 145, 130)
	divV.BorderSizePixel = 0
	divV.Parent = mapFrame

	local divH = Instance.new("Frame")
	divH.Name = "DividerEW"
	divH.Size = UDim2.fromScale(1, 0.01)
	divH.Position = UDim2.fromScale(0, 0.495)
	divH.BackgroundColor3 = Color3.fromRGB(115, 145, 130)
	divH.BorderSizePixel = 0
	divH.Parent = mapFrame

	-- Подписи секторов (отступ от угловых комнат, чтобы не наезжали на РАДИО/ДИСП)
	makeMapLabel(
		mapFrame,
		"SecV",
		"СЕКТОР В",
		UDim2.fromScale(0.06, 0.11),
		UDim2.fromScale(0.38, 0.065),
		Color3.fromRGB(110, 165, 140)
	)
	makeMapLabel(
		mapFrame,
		"SecG",
		"СЕКТОР Г",
		UDim2.fromScale(0.56, 0.11),
		UDim2.fromScale(0.38, 0.065),
		Color3.fromRGB(110, 165, 140)
	)
	makeMapLabel(
		mapFrame,
		"SecA",
		"СЕКТОР А",
		UDim2.fromScale(0.06, 0.56),
		UDim2.fromScale(0.38, 0.065),
		Color3.fromRGB(110, 165, 140)
	)
	makeMapLabel(
		mapFrame,
		"SecB",
		"СЕКТОР Б",
		UDim2.fromScale(0.56, 0.56),
		UDim2.fromScale(0.38, 0.065),
		Color3.fromRGB(110, 165, 140)
	)

	-- Постоянные комнаты: Диспетчер (ЮЗ), Координатор (СВ), Лифт (низ А)
	local dispBox = Instance.new("Frame")
	dispBox.Name = "RoomDisp"
	dispBox.Size = UDim2.fromScale(0.14, 0.09)
	dispBox.Position = UDim2.fromScale(0.01, 0.90)
	dispBox.BackgroundColor3 = Color3.fromRGB(54, 64, 72)
	dispBox.BorderSizePixel = 0
	dispBox.Parent = mapFrame
	makeMapLabel(
		dispBox,
		"Lbl",
		"ДИСП.",
		UDim2.fromScale(0, 0),
		UDim2.fromScale(1, 1),
		PALETTE.CreamText
	)

	local coordBox = Instance.new("Frame")
	coordBox.Name = "RoomCoord"
	coordBox.Size = UDim2.fromScale(0.14, 0.09)
	coordBox.Position = UDim2.fromScale(0.85, 0.01)
	coordBox.BackgroundColor3 = Color3.fromRGB(48, 66, 84)
	coordBox.BorderSizePixel = 0
	coordBox.Parent = mapFrame
	makeMapLabel(
		coordBox,
		"Lbl",
		"РАДИО",
		UDim2.fromScale(0, 0),
		UDim2.fromScale(1, 1),
		PALETTE.CreamText
	)

	local liftBox = Instance.new("Frame")
	liftBox.Name = "DropoffLift"
	liftBox.AnchorPoint = Vector2.new(0.5, 1)
	liftBox.Size = UDim2.fromScale(0.18, 0.06)
	liftBox.Position = UDim2.fromScale(0.275, 0.99)
	liftBox.BackgroundColor3 = PALETTE.PineGreen
	liftBox.BorderSizePixel = 0
	liftBox.Parent = mapFrame
	makeMapLabel(
		liftBox,
		"Lbl",
		"ЛИФТ",
		UDim2.fromScale(0, 0),
		UDim2.fromScale(1, 1),
		PALETTE.CreamText
	)

	-- 4 индикатора ворот прямо на перегородках
	table.clear(_mapGates)
	for i, spec in ipairs(GATE_POS_ON_MAP) do
		local gFrame = Instance.new("Frame")
		gFrame.Name = "MapGate_" .. i
		gFrame.AnchorPoint = Vector2.new(0.5, 0.5)
		gFrame.Position = UDim2.fromScale(spec.X, spec.Y)
		gFrame.Size = UDim2.fromScale(0.14, 0.055)
		gFrame.BackgroundColor3 = PALETTE.PineGreen
		gFrame.Parent = mapFrame
		addCorner(gFrame, 4)
		addStroke(gFrame, PALETTE.CreamText, 1)
		makeMapLabel(
			gFrame,
			"Lbl",
			spec.Label,
			UDim2.fromScale(0, 0),
			UDim2.fromScale(1, 1),
			PALETTE.CreamText
		)
		_mapGates[i] = gFrame
	end

	-- Маркер активного ящика на карте
	local crateMark = Instance.new("Frame")
	crateMark.Name = "CrateMarker"
	crateMark.Visible = false
	crateMark.AnchorPoint = Vector2.new(0.5, 0.5)
	crateMark.Size = UDim2.fromScale(0.10, 0.06)
	crateMark.BackgroundColor3 = PALETTE.Amber
	crateMark.Parent = mapFrame
	addCorner(crateMark, 5)
	addStroke(crateMark, PALETTE.CreamText, 1.5)
	_crateMarker = crateMark
	_crateMarkerLabel = makeMapLabel(
		crateMark,
		"Tag",
		"ЯЩ",
		UDim2.fromScale(0, 0),
		UDim2.fromScale(1, 1),
		PALETTE.Ink
	)

	-- Маркер Бегуна на карте (только для Координатора, БЕЗ маркера монстра!)
	local runnerMark = Instance.new("Frame")
	runnerMark.Name = "RunnerMarker"
	runnerMark.Visible = false
	runnerMark.AnchorPoint = Vector2.new(0.5, 0.5)
	runnerMark.Size = UDim2.fromScale(0.12, 0.075)
	runnerMark.BackgroundColor3 = PALETTE.RunnerCyan
	runnerMark.Parent = mapFrame
	addCorner(runnerMark, 20)
	addStroke(runnerMark, PALETTE.Ink, 2)
	makeMapLabel(
		runnerMark,
		"Tag",
		"БЕГ",
		UDim2.fromScale(0, 0),
		UDim2.fromScale(1, 1),
		PALETTE.Ink
	)
	_runnerMarker = runnerMark

	-- Правая половина планшета: табло кода/статуса + кнопки управления (сирены / ворота)
	local rightCol = Instance.new("Frame")
	rightCol.Name = "RightColumn"
	rightCol.Size = UDim2.fromScale(0.48, 0.83)
	rightCol.Position = UDim2.fromScale(0.50, 0.145)
	rightCol.BackgroundTransparency = 1
	rightCol.Parent = panel

	local codeBox = Instance.new("TextLabel")
	codeBox.Name = "CodeBox"
	codeBox.Size = UDim2.fromScale(1, 0.18)
	codeBox.BackgroundColor3 = PALETTE.RadarBg
	codeBox.TextColor3 = Color3.fromRGB(130, 255, 165)
	codeBox.Font = Enum.Font.Code
	codeBox.TextScaled = true
	codeBox.Text = "КОД ПЛОМБЫ: ---"
	codeBox.Parent = rightCol
	addCorner(codeBox, 8)
	addStroke(codeBox, PALETTE.PineGreen, 2)
	addTextConstraint(codeBox, 9, 22)
	_tacticalCodeLabel = codeBox

	local infoBox = Instance.new("TextLabel")
	infoBox.Name = "InfoBox"
	infoBox.Size = UDim2.fromScale(1, 0.24)
	infoBox.Position = UDim2.fromScale(0, 0.20)
	infoBox.BackgroundColor3 = PALETTE.Paper
	infoBox.TextColor3 = PALETTE.Ink
	infoBox.Font = Enum.Font.GothamMedium
	infoBox.TextXAlignment = Enum.TextXAlignment.Left
	infoBox.TextYAlignment = Enum.TextYAlignment.Top
	infoBox.TextWrapped = true
	infoBox.TextScaled = true
	infoBox.Text = ""
	infoBox.Parent = rightCol
	addCorner(infoBox, 8)
	addStroke(infoBox, PALETTE.DarkWood, 2)
	addTextConstraint(infoBox, 8, 16)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0.03, 0)
	pad.PaddingRight = UDim.new(0.03, 0)
	pad.PaddingTop = UDim.new(0.05, 0)
	pad.PaddingBottom = UDim.new(0.05, 0)
	pad.Parent = infoBox
	_tacticalInfoLabel = infoBox

	local btnBox = Instance.new("Frame")
	btnBox.Name = "ActionButtons"
	btnBox.Size = UDim2.fromScale(1, 0.52)
	btnBox.Position = UDim2.fromScale(0, 0.47)
	btnBox.BackgroundTransparency = 1
	btnBox.Parent = rightCol
	_tacticalButtonsBox = btnBox
end

local function rebuildTacticalControls(role: string, data: { [string]: any })
	if _tacticalButtonsBox == nil then
		return
	end
	for _, child in ipairs(_tacticalButtonsBox:GetChildren()) do
		if child:IsA("TextButton") then
			child:Destroy()
		end
	end

	if role == "Coordinator" then
		local canSeeCode = data.CanSeeCode == true
		local codeSolved = data.CodeSolved == true
		local codeLeft = tonumber(data.CodeTimeLeft) or 0
		local decryptBtn = Instance.new("TextButton")
		decryptBtn.Name = "TacticalDecryptBtn"
		decryptBtn.Size = UDim2.fromScale(1, 0.23)
		decryptBtn.Position = UDim2.fromScale(0, 0)
		decryptBtn.Font = Enum.Font.GothamBold
		decryptBtn.TextScaled = true
		decryptBtn.Modal = true
		if codeSolved then
			decryptBtn.BackgroundColor3 = Color3.fromRGB(78, 72, 66)
			decryptBtn.TextColor3 = PALETTE.CreamText
			decryptBtn.Text = "ПЛОМБА ЯЩИКА УЖЕ СНЯТА"
		elseif canSeeCode and codeLeft > 0 then
			decryptBtn.BackgroundColor3 = PALETTE.PineGreen
			decryptBtn.TextColor3 = PALETTE.CreamText
			decryptBtn.Text = string.format(
				"КОД %s АКТИВЕН (%dс)",
				tostring(data.CrateCode or "---"),
				codeLeft
			)
		else
			decryptBtn.BackgroundColor3 = PALETTE.Amber
			decryptBtn.TextColor3 = PALETTE.Ink
			decryptBtn.Text = "РАСШИФРОВАТЬ КОД (10с)"
		end
		decryptBtn.Parent = _tacticalButtonsBox
		addCorner(decryptBtn, 8)
		addStroke(decryptBtn, PALETTE.Paper, 1.5)
		addTextConstraint(decryptBtn, 9, 18)
		decryptBtn.Activated:Connect(function()
			if not codeSolved then
				sendAction({ Action = "OpenDecrypt" })
			end
		end)

		local cds = data.DecoyCooldowns :: { number }?
		local sectors = {
			{ Id = 1, Title = "ВКЛЮЧИТЬ СИРЕНУ В СЕКТОРЕ Б" },
			{ Id = 2, Title = "ВКЛЮЧИТЬ СИРЕНУ В СЕКТОРЕ В" },
			{ Id = 3, Title = "ВКЛЮЧИТЬ СИРЕНУ В СЕКТОРЕ Г" },
		}
		for idx, spec in ipairs(sectors) do
			local cd = if cds ~= nil then (cds[spec.Id] or 0) else 0
			local btn = Instance.new("TextButton")
			btn.Name = "TacticalDecoy_" .. spec.Id
			btn.Size = UDim2.fromScale(1, 0.22)
			btn.Position = UDim2.fromScale(0, 0.26 + (idx - 1) * 0.25)
			btn.BackgroundColor3 = if cd <= 0 then PALETTE.Amber else Color3.fromRGB(78, 72, 66)
			btn.TextColor3 = if cd <= 0 then PALETTE.Ink else PALETTE.CreamText
			btn.Font = Enum.Font.GothamBold
			btn.TextScaled = true
			btn.Modal = true
			btn.Text = if cd <= 0 then spec.Title else string.format("%s (%dс)", spec.Title, cd)
			btn.Parent = _tacticalButtonsBox
			addCorner(btn, 8)
			addStroke(btn, PALETTE.Paper, 1.5)
			addTextConstraint(btn, 9, 17)
			btn.Activated:Connect(function()
				if cd <= 0 then
					sendAction({ Action = "TriggerDecoy", DecoyIndex = spec.Id })
				end
			end)
		end
	elseif role == "Dispatcher" then
		local gates = data.Gates :: { boolean }?
		for i = 1, 4 do
			local isOpen = gates == nil or gates[i] ~= false
			local btn = Instance.new("TextButton")
			btn.Name = "TacticalGate_" .. i
			btn.Size = UDim2.fromScale(1, 0.22)
			btn.Position = UDim2.fromScale(0, (i - 1) * 0.255)
			btn.BackgroundColor3 = if isOpen then PALETTE.PineGreen else PALETTE.SovietRed
			btn.TextColor3 = PALETTE.CreamText
			btn.Font = Enum.Font.GothamBold
			btn.TextScaled = true
			btn.Modal = true
			btn.Text = string.format(
				"%s — %s",
				GATE_POS_ON_MAP[i].Desc,
				if isOpen then "ОТКРЫТЫ" else "ЗАКРЫТЫ"
			)
			btn.Parent = _tacticalButtonsBox
			addCorner(btn, 8)
			addStroke(btn, PALETTE.Paper, 1.5)
			addTextConstraint(btn, 9, 18)
			btn.Activated:Connect(function()
				sendAction({ Action = "ToggleGate", GateIndex = i })
			end)
		end
	end
end

local function buildUi()
	local playerGui = SafeWait.WaitForChildWarn(Players.LocalPlayer, "PlayerGui")
	if playerGui == nil then
		return
	end

	local existing = playerGui:FindFirstChild("WarehouseMinigameUI")
	if existing ~= nil then
		existing:Destroy()
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "WarehouseMinigameUI"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 15
	gui.Parent = playerGui
	_trove:Add(gui)
	_gui = gui

	-- 1. Компактная панель роли (верх-лево под кнопками TopbarPlus)
	local rolePanel = Instance.new("Frame")
	rolePanel.Name = "RolePanel"
	rolePanel.Visible = false
	rolePanel.Size = UDim2.fromScale(0.32, 0.25)
	rolePanel.Position = UDim2.new(0.02, 0, 0.01, 56)
	rolePanel.BackgroundColor3 = PALETTE.Paper
	rolePanel.BackgroundTransparency = 0.05
	rolePanel.Parent = gui
	addCorner(rolePanel, 10)
	addStroke(rolePanel, PALETTE.DarkWood, 2)
	_rolePanel = rolePanel

	local roleHeader = Instance.new("TextLabel")
	roleHeader.Name = "Header"
	roleHeader.Size = UDim2.fromScale(1, 0.24)
	roleHeader.BackgroundColor3 = PALETTE.SovietRed
	roleHeader.TextColor3 = PALETTE.CreamText
	roleHeader.Font = Enum.Font.GothamBold
	roleHeader.TextScaled = true
	roleHeader.Text = "СКЛАД #66"
	roleHeader.Parent = rolePanel
	addCorner(roleHeader, 8)
	addTextConstraint(roleHeader, 12, 20)
	_roleHeader = roleHeader

	local roleBody = Instance.new("TextLabel")
	roleBody.Name = "Body"
	roleBody.Size = UDim2.fromScale(0.94, 0.44)
	roleBody.Position = UDim2.fromScale(0.03, 0.26)
	roleBody.BackgroundTransparency = 1
	roleBody.TextColor3 = PALETTE.Ink
	roleBody.Font = Enum.Font.Code
	roleBody.TextXAlignment = Enum.TextXAlignment.Left
	roleBody.TextYAlignment = Enum.TextYAlignment.Top
	roleBody.TextWrapped = true
	roleBody.TextScaled = true
	roleBody.Text = ""
	roleBody.Parent = rolePanel
	addTextConstraint(roleBody, 9, 17)
	_roleBody = roleBody

	-- Кнопки открытия/сворачивания тактического планшета и камер видеонаблюдения
	local toggleTablet = Instance.new("TextButton")
	toggleTablet.Name = "ToggleTabletBtn"
	toggleTablet.Visible = false
	toggleTablet.Size = UDim2.fromScale(0.45, 0.24)
	toggleTablet.Position = UDim2.fromScale(0.03, 0.72)
	toggleTablet.BackgroundColor3 = PALETTE.PineGreen
	toggleTablet.TextColor3 = PALETTE.CreamText
	toggleTablet.Font = Enum.Font.GothamBold
	toggleTablet.TextScaled = true
	toggleTablet.Modal = true
	toggleTablet.Text = "ПЛАНШЕТ"
	toggleTablet.Parent = rolePanel
	addCorner(toggleTablet, 6)
	addStroke(toggleTablet, PALETTE.DarkWood, 1.5)
	addTextConstraint(toggleTablet, 9, 16)
	_toggleTabletBtn = toggleTablet

	toggleTablet.Activated:Connect(function()
		if _activeCameraIdx > 0 then
			_tacticalExpanded = true
			selectCctvCamera(0)
		else
			_tacticalExpanded = not _tacticalExpanded
		end
		if _tacticalPanel ~= nil then
			_tacticalPanel.Visible = _tacticalExpanded and _activeCameraIdx == 0
		end
		toggleTablet.Text = if _tacticalExpanded and _activeCameraIdx == 0
			then "СКРЫТЬ"
			else "ПЛАНШЕТ"
	end)

	local openCctvBtn = Instance.new("TextButton")
	openCctvBtn.Name = "OpenCctvBtn"
	openCctvBtn.Visible = false
	openCctvBtn.Size = UDim2.fromScale(0.45, 0.24)
	openCctvBtn.Position = UDim2.fromScale(0.52, 0.72)
	openCctvBtn.BackgroundColor3 = PALETTE.Amber
	openCctvBtn.TextColor3 = PALETTE.Ink
	openCctvBtn.Font = Enum.Font.GothamBold
	openCctvBtn.TextScaled = true
	openCctvBtn.Modal = true
	openCctvBtn.Text = "КАМЕРЫ"
	openCctvBtn.Parent = rolePanel
	addCorner(openCctvBtn, 6)
	addStroke(openCctvBtn, PALETTE.DarkWood, 1.5)
	addTextConstraint(openCctvBtn, 9, 16)
	_openCctvBtn = openCctvBtn

	openCctvBtn.Activated:Connect(function()
		if _activeCameraIdx > 0 then
			selectCctvCamera(0)
		else
			selectCctvCamera(1)
		end
	end)

	local openDecryptBtn = Instance.new("TextButton")
	openDecryptBtn.Name = "OpenDecryptBtn"
	openDecryptBtn.Visible = false
	openDecryptBtn.Size = UDim2.fromScale(0.45, 0.24)
	openDecryptBtn.Position = UDim2.fromScale(0.52, 0.72)
	openDecryptBtn.BackgroundColor3 = PALETTE.Amber
	openDecryptBtn.TextColor3 = PALETTE.Ink
	openDecryptBtn.Font = Enum.Font.GothamBold
	openDecryptBtn.TextScaled = true
	openDecryptBtn.Modal = true
	openDecryptBtn.Text = "КОД (10с)"
	openDecryptBtn.Parent = rolePanel
	addCorner(openDecryptBtn, 6)
	addStroke(openDecryptBtn, PALETTE.DarkWood, 1.5)
	addTextConstraint(openDecryptBtn, 10, 16)
	_openDecryptBtn = openDecryptBtn

	openDecryptBtn.Activated:Connect(function()
		sendAction({ Action = "OpenDecrypt" })
	end)

	-- Кнопки быстрого переключения ролей для соло-теста в Studio
	local debugRow = Instance.new("Frame")
	debugRow.Name = "DebugRolesRow"
	debugRow.Visible = false
	debugRow.Size = UDim2.fromScale(1, 0.20)
	debugRow.Position = UDim2.fromScale(0, 1.04)
	debugRow.BackgroundTransparency = 1
	debugRow.Parent = rolePanel
	_debugRolesRow = debugRow

	local roleSpecs = {
		{ Id = "Runner", Title = "Бегун" },
		{ Id = "Dispatcher", Title = "Дисп." },
		{ Id = "Coordinator", Title = "Коорд." },
	}
	for idx, spec in ipairs(roleSpecs) do
		local rBtn = Instance.new("TextButton")
		rBtn.Name = "Switch_" .. spec.Id
		rBtn.Size = UDim2.fromScale(0.32, 1)
		rBtn.Position = UDim2.fromScale((idx - 1) * 0.34, 0)
		rBtn.BackgroundColor3 = PALETTE.DarkWood
		rBtn.TextColor3 = PALETTE.CreamText
		rBtn.Font = Enum.Font.GothamBold
		rBtn.TextScaled = true
		rBtn.Modal = true
		rBtn.Text = spec.Title
		rBtn.Parent = debugRow
		addCorner(rBtn, 6)
		addStroke(rBtn, PALETTE.Amber, 1)
		addTextConstraint(rBtn, 9, 15)
		rBtn.Activated:Connect(function()
			sendAction({ Action = "DebugSwitchRole", Role = spec.Id })
		end)
	end

	-- 2. Баннер уведомлений
	local notice = Instance.new("TextLabel")
	notice.Name = "NoticeBanner"
	notice.Visible = false
	notice.Size = UDim2.fromScale(0.56, 0.08)
	notice.Position = UDim2.fromScale(0.22, 0.89)
	notice.BackgroundColor3 = PALETTE.DarkWood
	notice.BackgroundTransparency = 0.1
	notice.TextColor3 = PALETTE.CreamText
	notice.Font = Enum.Font.GothamBold
	notice.TextScaled = true
	notice.Parent = gui
	addCorner(notice, 8)
	addStroke(notice, PALETTE.Amber, 2)
	addTextConstraint(notice, 13, 22)
	_noticeLabel = notice

	-- 2б. Полноэкранная чёрная шторка смены ролей после доставки коробки
	local oldTrans = playerGui:FindFirstChild("WarehouseTransitionUI")
	if oldTrans ~= nil then
		oldTrans:Destroy()
	end
	local transitionGui = Instance.new("ScreenGui")
	transitionGui.Name = "WarehouseTransitionUI"
	transitionGui.ResetOnSpawn = false
	transitionGui.ScreenInsets = Enum.ScreenInsets.None
	transitionGui.IgnoreGuiInset = true
	transitionGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	transitionGui.DisplayOrder = 50
	transitionGui.Enabled = false
	transitionGui.Parent = playerGui
	_trove:Add(transitionGui)
	_transitionGui = transitionGui

	local curtain = Instance.new("Frame")
	curtain.Name = "Curtain"
	curtain.Visible = false
	curtain.Size = UDim2.fromScale(1, 1)
	curtain.BackgroundColor3 = Color3.new(0, 0, 0)
	curtain.BackgroundTransparency = 1
	curtain.BorderSizePixel = 0
	curtain.Parent = transitionGui
	_transitionCurtain = curtain

	local centerBox = Instance.new("Frame")
	centerBox.Name = "CenterBox"
	centerBox.Visible = false
	centerBox.Size = UDim2.fromScale(0.76, 0.34)
	centerBox.Position = UDim2.fromScale(0.12, 0.33)
	centerBox.BackgroundTransparency = 1
	centerBox.Parent = curtain
	_transitionTextBox = centerBox

	local tCount = Instance.new("TextLabel")
	tCount.Name = "CountLabel"
	tCount.Size = UDim2.fromScale(1, 0.44)
	tCount.Position = UDim2.fromScale(0, 0)
	tCount.BackgroundTransparency = 1
	tCount.TextColor3 = PALETTE.Amber
	tCount.TextTransparency = 1
	tCount.Font = Enum.Font.Code
	tCount.TextScaled = true
	tCount.Text = "1 / 3"
	tCount.Parent = centerBox
	addTextConstraint(tCount, 32, 68)
	_transitionCountLabel = tCount

	local tNext = Instance.new("TextLabel")
	tNext.Name = "NextRunnerLabel"
	tNext.Size = UDim2.fromScale(1, 0.28)
	tNext.Position = UDim2.fromScale(0, 0.48)
	tNext.BackgroundTransparency = 1
	tNext.TextColor3 = PALETTE.CreamText
	tNext.TextTransparency = 1
	tNext.Font = Enum.Font.GothamBold
	tNext.TextScaled = true
	tNext.Text = "Следующий бегун: —"
	tNext.Parent = centerBox
	addTextConstraint(tNext, 18, 34)
	_transitionNextLabel = tNext

	local tRole = Instance.new("TextLabel")
	tRole.Name = "RoleLabel"
	tRole.Size = UDim2.fromScale(1, 0.20)
	tRole.Position = UDim2.fromScale(0, 0.80)
	tRole.BackgroundTransparency = 1
	tRole.TextColor3 = PALETTE.Paper
	tRole.TextTransparency = 1
	tRole.Font = Enum.Font.GothamMedium
	tRole.TextScaled = true
	tRole.Text = "Твоя роль: —"
	tRole.Parent = centerBox
	addTextConstraint(tRole, 14, 24)
	_transitionRoleLabel = tRole

	-- 2в. Полноэкранный режим CCTV-камер Диспетчера
	local cctv = Instance.new("Frame")
	cctv.Name = "CctvOverlay"
	cctv.Visible = false
	cctv.Size = UDim2.fromScale(1, 1)
	cctv.BackgroundTransparency = 1
	cctv.Parent = gui
	_cctvOverlay = cctv

	local cctvBorder = Instance.new("Frame")
	cctvBorder.Name = "MonitorBorder"
	cctvBorder.Size = UDim2.fromScale(0.98, 0.96)
	cctvBorder.Position = UDim2.fromScale(0.01, 0.02)
	cctvBorder.BackgroundTransparency = 1
	cctvBorder.Parent = cctv
	local borderStroke = Instance.new("UIStroke")
	borderStroke.Color = Color3.fromRGB(90, 210, 125)
	borderStroke.Transparency = 0.45
	borderStroke.Thickness = 3
	borderStroke.Parent = cctvBorder

	local cctvHdr = Instance.new("TextLabel")
	cctvHdr.Name = "CameraHeader"
	cctvHdr.AnchorPoint = Vector2.new(0.5, 0)
	cctvHdr.Position = UDim2.fromScale(0.5, 0.035)
	cctvHdr.Size = UDim2.fromScale(0.48, 0.075)
	cctvHdr.BackgroundColor3 = Color3.fromRGB(16, 28, 22)
	cctvHdr.BackgroundTransparency = 0.15
	cctvHdr.TextColor3 = Color3.fromRGB(130, 255, 165)
	cctvHdr.Font = Enum.Font.Code
	cctvHdr.TextScaled = true
	cctvHdr.Text = "КАМ-1 • ● REC"
	cctvHdr.Parent = cctv
	addCorner(cctvHdr, 8)
	addStroke(cctvHdr, Color3.fromRGB(90, 210, 125), 1.5)
	addTextConstraint(cctvHdr, 12, 22)
	_cctvHeaderLabel = cctvHdr

	local cctvStat = Instance.new("TextLabel")
	cctvStat.Name = "CameraStatus"
	cctvStat.AnchorPoint = Vector2.new(0.5, 0)
	cctvStat.Position = UDim2.fromScale(0.5, 0.12)
	cctvStat.Size = UDim2.fromScale(0.48, 0.05)
	cctvStat.BackgroundColor3 = Color3.fromRGB(20, 22, 20)
	cctvStat.BackgroundTransparency = 0.2
	cctvStat.TextColor3 = PALETTE.CreamText
	cctvStat.Font = Enum.Font.GothamBold
	cctvStat.TextScaled = true
	cctvStat.Text = ""
	cctvStat.Parent = cctv
	addCorner(cctvStat, 6)
	addTextConstraint(cctvStat, 10, 16)
	_cctvStatusLabel = cctvStat

	-- Панель переключения ворот прямо с камер (справа)
	local cctvGates = Instance.new("Frame")
	cctvGates.Name = "CctvGates"
	cctvGates.Position = UDim2.fromScale(0.84, 0.33)
	cctvGates.Size = UDim2.fromScale(0.14, 0.40)
	cctvGates.BackgroundTransparency = 1
	cctvGates.Parent = cctv

	table.clear(_cctvGateButtons)
	for i = 1, 4 do
		local gBtn = Instance.new("TextButton")
		gBtn.Name = "CctvGate_" .. i
		gBtn.Size = UDim2.fromScale(1, 0.21)
		gBtn.Position = UDim2.fromScale(0, (i - 1) * 0.25)
		gBtn.BackgroundColor3 = PALETTE.PineGreen
		gBtn.TextColor3 = PALETTE.CreamText
		gBtn.Font = Enum.Font.GothamBold
		gBtn.TextScaled = true
		gBtn.Modal = true
		gBtn.Text = string.format("В%d: ОТКР", i)
		gBtn.Parent = cctvGates
		addCorner(gBtn, 8)
		addStroke(gBtn, PALETTE.Paper, 1.5)
		addTextConstraint(gBtn, 11, 18)
		gBtn.Activated:Connect(function()
			sendAction({ Action = "ToggleGate", GateIndex = i })
		end)
		_cctvGateButtons[i] = gBtn
	end

	-- Нижняя панель выбора камер (К1..К6, Предыдущая/Следующая, Выход)
	local cctvBar = Instance.new("Frame")
	cctvBar.Name = "CameraBar"
	cctvBar.AnchorPoint = Vector2.new(0.5, 1)
	cctvBar.Position = UDim2.fromScale(0.5, 0.97)
	cctvBar.Size = UDim2.fromScale(0.84, 0.105)
	cctvBar.BackgroundColor3 = Color3.fromRGB(16, 24, 20)
	cctvBar.BackgroundTransparency = 0.1
	cctvBar.Parent = cctv
	addCorner(cctvBar, 10)
	addStroke(cctvBar, Color3.fromRGB(90, 210, 125), 2)

	local prevBtn = Instance.new("TextButton")
	prevBtn.Name = "PrevCamBtn"
	prevBtn.Size = UDim2.fromScale(0.08, 0.80)
	prevBtn.Position = UDim2.fromScale(0.015, 0.10)
	prevBtn.BackgroundColor3 = PALETTE.DarkWood
	prevBtn.TextColor3 = PALETTE.CreamText
	prevBtn.Font = Enum.Font.GothamBold
	prevBtn.TextScaled = true
	prevBtn.Modal = true
	prevBtn.Text = "<"
	prevBtn.Parent = cctvBar
	addCorner(prevBtn, 6)
	addStroke(prevBtn, PALETTE.Paper, 1)
	addTextConstraint(prevBtn, 14, 24)
	prevBtn.Activated:Connect(function()
		local cur = if _activeCameraIdx > 0 then _activeCameraIdx else 1
		local prevIdx = if cur <= 1 then #CAMERA_SPECS else cur - 1
		selectCctvCamera(prevIdx)
	end)

	table.clear(_cctvCamButtons)
	for i, spec in ipairs(CAMERA_SPECS) do
		local cBtn = Instance.new("TextButton")
		cBtn.Name = "Cam_" .. i
		cBtn.Size = UDim2.fromScale(0.092, 0.80)
		cBtn.Position = UDim2.fromScale(0.105 + (i - 1) * 0.102, 0.10)
		cBtn.BackgroundColor3 = PALETTE.DarkWood
		cBtn.TextColor3 = PALETTE.CreamText
		cBtn.Font = Enum.Font.Code
		cBtn.TextScaled = true
		cBtn.Modal = true
		cBtn.Text = spec.Short
		cBtn.Parent = cctvBar
		addCorner(cBtn, 6)
		addStroke(cBtn, PALETTE.Paper, 1)
		addTextConstraint(cBtn, 12, 20)
		cBtn.Activated:Connect(function()
			selectCctvCamera(i)
		end)
		_cctvCamButtons[i] = cBtn
	end

	local nextBtn = Instance.new("TextButton")
	nextBtn.Name = "NextCamBtn"
	nextBtn.Size = UDim2.fromScale(0.08, 0.80)
	nextBtn.Position = UDim2.fromScale(0.72, 0.10)
	nextBtn.BackgroundColor3 = PALETTE.DarkWood
	nextBtn.TextColor3 = PALETTE.CreamText
	nextBtn.Font = Enum.Font.GothamBold
	nextBtn.TextScaled = true
	nextBtn.Modal = true
	nextBtn.Text = ">"
	nextBtn.Parent = cctvBar
	addCorner(nextBtn, 6)
	addStroke(nextBtn, PALETTE.Paper, 1)
	addTextConstraint(nextBtn, 14, 24)
	nextBtn.Activated:Connect(function()
		local cur = if _activeCameraIdx > 0 then _activeCameraIdx else 1
		local nextIdx = if cur >= #CAMERA_SPECS then 1 else cur + 1
		selectCctvCamera(nextIdx)
	end)

	local exitCctv = Instance.new("TextButton")
	exitCctv.Name = "ExitCamBtn"
	exitCctv.Size = UDim2.fromScale(0.175, 0.80)
	exitCctv.Position = UDim2.fromScale(0.81, 0.10)
	exitCctv.BackgroundColor3 = PALETTE.SovietRed
	exitCctv.TextColor3 = PALETTE.CreamText
	exitCctv.Font = Enum.Font.GothamBold
	exitCctv.TextScaled = true
	exitCctv.Modal = true
	exitCctv.Text = "ВЫЙТИ"
	exitCctv.Parent = cctvBar
	addCorner(exitCctv, 6)
	addStroke(exitCctv, PALETTE.Paper, 1.5)
	addTextConstraint(exitCctv, 11, 20)
	exitCctv.Activated:Connect(function()
		selectCctvCamera(0)
	end)

	-- 3. Тактический планшет (карта Координатора / пульт Диспетчера)
	buildTacticalPanel(gui)

	-- 4. Мобильное окно взлома пломбы посылки (центр экрана для Бегуна)
	local overlay = Instance.new("Frame")
	overlay.Name = "LockpickPanel"
	overlay.Visible = false
	overlay.Size = UDim2.fromScale(0.46, 0.68)
	overlay.Position = UDim2.fromScale(0.27, 0.16)
	overlay.BackgroundColor3 = PALETTE.PanelBg
	overlay.BackgroundTransparency = 0.04
	overlay.Parent = gui
	addCorner(overlay, 12)
	addStroke(overlay, PALETTE.Amber, 3)
	_lockpickOverlay = overlay

	local lpTitle = Instance.new("TextLabel")
	lpTitle.Name = "Title"
	lpTitle.Size = UDim2.fromScale(1, 0.13)
	lpTitle.BackgroundColor3 = PALETTE.SovietRed
	lpTitle.TextColor3 = PALETTE.CreamText
	lpTitle.Font = Enum.Font.GothamBold
	lpTitle.TextScaled = true
	lpTitle.Text = "ВСКРЫТИЕ ПЛОМБЫ"
	lpTitle.Parent = overlay
	addCorner(lpTitle, 10)
	addTextConstraint(lpTitle, 14, 24)
	_lockpickTitle = lpTitle

	-- Фаза 1: Ввод 3-значного кода
	local codeSection = Instance.new("Frame")
	codeSection.Name = "CodeSection"
	codeSection.Size = UDim2.fromScale(0.92, 0.68)
	codeSection.Position = UDim2.fromScale(0.04, 0.15)
	codeSection.BackgroundTransparency = 1
	codeSection.Parent = overlay
	_codeSection = codeSection

	local codeDisp = Instance.new("TextLabel")
	codeDisp.Name = "CodeDisplay"
	codeDisp.Size = UDim2.fromScale(1, 0.18)
	codeDisp.BackgroundColor3 = Color3.fromRGB(18, 34, 22)
	codeDisp.TextColor3 = Color3.fromRGB(130, 255, 160)
	codeDisp.Font = Enum.Font.Code
	codeDisp.TextScaled = true
	codeDisp.Text = "_   _   _"
	codeDisp.Parent = codeSection
	addCorner(codeDisp, 8)
	addStroke(codeDisp, PALETTE.PineGreen, 2)
	addTextConstraint(codeDisp, 18, 34)
	_codeDisplay = codeDisp

	local keypad = Instance.new("Frame")
	keypad.Name = "Keypad"
	keypad.Size = UDim2.fromScale(1, 0.78)
	keypad.Position = UDim2.fromScale(0, 0.22)
	keypad.BackgroundTransparency = 1
	keypad.Parent = codeSection

	for digit = 1, 9 do
		local row = math.floor((digit - 1) / 3)
		local col = (digit - 1) % 3
		local btn = Instance.new("TextButton")
		btn.Name = "Key_" .. digit
		btn.Size = UDim2.fromScale(0.31, 0.30)
		btn.Position = UDim2.fromScale(col * 0.345, row * 0.34)
		btn.BackgroundColor3 = PALETTE.Paper
		btn.TextColor3 = PALETTE.Ink
		btn.Font = Enum.Font.GothamBold
		btn.TextScaled = true
		btn.Modal = true
		btn.Text = tostring(digit)
		btn.Parent = keypad
		addCorner(btn, 8)
		addStroke(btn, PALETTE.DarkWood, 2)
		addTextConstraint(btn, 18, 32)

		btn.Activated:Connect(function()
			if #_enteredDigits >= 3 then
				return
			end
			_enteredDigits ..= tostring(digit)
			refreshCodeDisplay()
			if #_enteredDigits == 3 then
				local submitted = _enteredDigits
				sendAction({ Action = "SubmitCode", Code = submitted })
				_enteredDigits = ""
				task.delay(0.25, refreshCodeDisplay)
			end
		end)
	end

	-- Фаза 2: Снятие 3 зажимов (Timing Bar)
	local clampSection = Instance.new("Frame")
	clampSection.Name = "ClampSection"
	clampSection.Visible = false
	clampSection.Size = UDim2.fromScale(0.92, 0.68)
	clampSection.Position = UDim2.fromScale(0.04, 0.15)
	clampSection.BackgroundTransparency = 1
	clampSection.Parent = overlay
	_clampSection = clampSection

	local clampTitle = Instance.new("TextLabel")
	clampTitle.Name = "ClampTitle"
	clampTitle.Size = UDim2.fromScale(1, 0.18)
	clampTitle.BackgroundTransparency = 1
	clampTitle.TextColor3 = PALETTE.CreamText
	clampTitle.Font = Enum.Font.GothamBold
	clampTitle.TextScaled = true
	clampTitle.Text = "ПОЙМАЙ ЗЕЛЁНУЮ ЗОНУ (0/3)"
	clampTitle.Parent = clampSection
	addTextConstraint(clampTitle, 14, 24)
	_clampTitle = clampTitle

	local barTrack = Instance.new("Frame")
	barTrack.Name = "BarTrack"
	barTrack.Size = UDim2.fromScale(1, 0.22)
	barTrack.Position = UDim2.fromScale(0, 0.24)
	barTrack.BackgroundColor3 = Color3.fromRGB(20, 18, 16)
	barTrack.ClipsDescendants = true
	barTrack.Parent = clampSection
	addCorner(barTrack, 8)
	addStroke(barTrack, PALETTE.Paper, 2)

	local zone = Instance.new("Frame")
	zone.Name = "GreenZone"
	zone.Size = UDim2.fromScale(_zoneWidth, 1)
	zone.Position = UDim2.fromScale(_zoneStart, 0)
	zone.BackgroundColor3 = PALETTE.PineGreen
	zone.BorderSizePixel = 0
	zone.Parent = barTrack
	_clampZone = zone

	local cursor = Instance.new("Frame")
	cursor.Name = "Cursor"
	cursor.Size = UDim2.fromScale(0.035, 1)
	cursor.Position = UDim2.fromScale(0.5, 0)
	cursor.BackgroundColor3 = PALETTE.Paper
	cursor.BorderSizePixel = 0
	cursor.Parent = barTrack
	_clampCursor = cursor

	local clampBtn = Instance.new("TextButton")
	clampBtn.Name = "ClampActionBtn"
	clampBtn.Size = UDim2.fromScale(1, 0.36)
	clampBtn.Position = UDim2.fromScale(0, 0.56)
	clampBtn.BackgroundColor3 = PALETTE.Amber
	clampBtn.TextColor3 = PALETTE.Ink
	clampBtn.Font = Enum.Font.GothamBold
	clampBtn.TextScaled = true
	clampBtn.Modal = true
	clampBtn.Text = "СНЯТЬ ЗАЖИМ"
	clampBtn.Parent = clampSection
	addCorner(clampBtn, 10)
	addStroke(clampBtn, PALETTE.Paper, 2)
	addTextConstraint(clampBtn, 18, 30)
	_clampBtn = clampBtn

	clampBtn.Activated:Connect(function()
		local center = _cursorPos + 0.0175
		local hit = center >= _zoneStart and center <= (_zoneStart + _zoneWidth)
		sendAction({ Action = "ClampAttempt", Hit = hit })
		randomizeClampZone()
	end)

	-- Кнопка экстренного закрытия (убежать от монстра!)
	local cancelBtn = Instance.new("TextButton")
	cancelBtn.Name = "CancelBtn"
	cancelBtn.Size = UDim2.fromScale(0.92, 0.12)
	cancelBtn.Position = UDim2.fromScale(0.04, 0.85)
	cancelBtn.BackgroundColor3 = PALETTE.SovietRed
	cancelBtn.TextColor3 = PALETTE.CreamText
	cancelBtn.Font = Enum.Font.GothamBold
	cancelBtn.TextScaled = true
	cancelBtn.Modal = true
	cancelBtn.Text = "ОТМЕНА / БЕЖАТЬ"
	cancelBtn.Parent = overlay
	addCorner(cancelBtn, 8)
	addTextConstraint(cancelBtn, 13, 22)

	cancelBtn.Activated:Connect(function()
		if _lockpickOverlay ~= nil then
			_lockpickOverlay.Visible = false
		end
		_lockpickVisible = false
		sendAction({ Action = "CloseLockpick" })
	end)

	-- 5. Миниигра «Поймай крота» для Координатора (белые/зелёная/красная ловушка -> код на 10с)
	local decrypt = Instance.new("Frame")
	decrypt.Name = "DecryptPanel"
	decrypt.Visible = false
	decrypt.Size = UDim2.fromScale(0.42, 0.68)
	decrypt.Position = UDim2.fromScale(0.29, 0.16)
	decrypt.BackgroundColor3 = PALETTE.PanelBg
	decrypt.BackgroundTransparency = 0.04
	decrypt.Parent = gui
	addCorner(decrypt, 12)
	addStroke(decrypt, PALETTE.Amber, 3)
	_decryptOverlay = decrypt

	local decTitle = Instance.new("TextLabel")
	decTitle.Name = "Title"
	decTitle.Size = UDim2.fromScale(1, 0.12)
	decTitle.BackgroundColor3 = PALETTE.SovietRed
	decTitle.TextColor3 = PALETTE.CreamText
	decTitle.Font = Enum.Font.GothamBold
	decTitle.TextScaled = true
	decTitle.Text = "ПЕРЕХВАТ КОДА (10с)"
	decTitle.Parent = decrypt
	addCorner(decTitle, 10)
	addTextConstraint(decTitle, 13, 22)

	local decHint = Instance.new("TextLabel")
	decHint.Name = "HintLabel"
	decHint.Size = UDim2.fromScale(0.92, 0.09)
	decHint.Position = UDim2.fromScale(0.04, 0.13)
	decHint.BackgroundTransparency = 1
	decHint.TextColor3 = PALETTE.CreamText
	decHint.Font = Enum.Font.GothamBold
	decHint.TextWrapped = true
	decHint.TextScaled = true
	decHint.Text =
		"Жми только на ЗЕЛЁНУЮ, пока горит! Красная сбрасывает."
	decHint.Parent = decrypt
	addTextConstraint(decHint, 10, 17)

	local decProg = Instance.new("TextLabel")
	decProg.Name = "ProgressLabel"
	decProg.Size = UDim2.fromScale(0.92, 0.08)
	decProg.Position = UDim2.fromScale(0.04, 0.22)
	decProg.BackgroundTransparency = 1
	decProg.TextColor3 = PALETTE.Amber
	decProg.Font = Enum.Font.Code
	decProg.TextScaled = true
	decProg.Text = "ПОЙМАНО: 0 / 5"
	decProg.Parent = decrypt
	addTextConstraint(decProg, 14, 24)
	_decryptProgressLabel = decProg

	local channelsBox = Instance.new("Frame")
	channelsBox.Name = "ChannelsBox"
	channelsBox.Size = UDim2.fromScale(0.92, 0.54)
	channelsBox.Position = UDim2.fromScale(0.04, 0.31)
	channelsBox.BackgroundTransparency = 1
	channelsBox.Parent = decrypt

	table.clear(_decryptChannelButtons)
	for ch = 1, 9 do
		local col = (ch - 1) % 3
		local row = math.floor((ch - 1) / 3)
		local chBtn = Instance.new("TextButton")
		chBtn.Name = "Cell_" .. ch
		chBtn.Size = UDim2.fromScale(0.31, 0.30)
		chBtn.Position = UDim2.fromScale(col * 0.345, row * 0.34)
		chBtn.BackgroundColor3 = Color3.fromRGB(246, 246, 246)
		chBtn.AutoButtonColor = false
		chBtn.Text = ""
		chBtn.Modal = true
		chBtn.Parent = channelsBox
		addCorner(chBtn, 10)
		addStroke(chBtn, PALETTE.DarkWood, 2)
		chBtn.Activated:Connect(function()
			sendAction({ Action = "DecryptTap", Channel = ch })
		end)
		_decryptChannelButtons[ch] = chBtn
	end

	local closeDecBtn = Instance.new("TextButton")
	closeDecBtn.Name = "CloseDecryptBtn"
	closeDecBtn.Size = UDim2.fromScale(0.92, 0.10)
	closeDecBtn.Position = UDim2.fromScale(0.04, 0.87)
	closeDecBtn.BackgroundColor3 = PALETTE.SovietRed
	closeDecBtn.TextColor3 = PALETTE.CreamText
	closeDecBtn.Font = Enum.Font.GothamBold
	closeDecBtn.TextScaled = true
	closeDecBtn.Modal = true
	closeDecBtn.Text = "ЗАКРЫТЬ"
	closeDecBtn.Parent = decrypt
	addCorner(closeDecBtn, 8)
	addTextConstraint(closeDecBtn, 13, 20)
	closeDecBtn.Activated:Connect(function()
		if _decryptOverlay ~= nil then
			_decryptOverlay.Visible = false
		end
		sendAction({ Action = "CloseDecrypt" })
	end)
end

local function applyState(data: { [string]: any })
	_lastState = data
	if data.MinigameId ~= "Warehouse" then
		return
	end

	local active = data.Active == true
	if typeof(data.TransitionPhase) == "string" then
		playTransitionPhase(data.TransitionPhase, data)
	end

	if
		data.TransitionPhase ~= "FadeOut"
		and data.TransitionPhase ~= "Reset"
		and (
			data.RoleTransitionHold == true
			or data.TransitionPhase == "FadeIn"
			or data.TransitionPhase == "ShowText"
		)
	then
		_inRoleTransition = true
	elseif
		data.TransitionPhase == "FadeOut"
		or data.TransitionPhase == "Reset"
		or data.RoleTransitionHold == false
	then
		_inRoleTransition = false
	end

	if not active then
		playTransitionPhase("Reset", data)
		disableCctvView()
		if _rolePanel ~= nil then
			_rolePanel.Visible = false
		end
		if _lockpickOverlay ~= nil then
			_lockpickOverlay.Visible = false
		end
		if _decryptOverlay ~= nil then
			_decryptOverlay.Visible = false
		end
		if _tacticalPanel ~= nil then
			_tacticalPanel.Visible = false
		end
		if typeof(data.Notice) == "string" and data.Notice ~= "" then
			showNotice(data.Notice, false)
		end
		_lockpickVisible = false
		_enteredDigits = ""
		_lastRole = ""
		return
	end

	if _inRoleTransition then
		disableCctvView()
		if _rolePanel ~= nil then
			_rolePanel.Visible = false
		end
		if _tacticalPanel ~= nil then
			_tacticalPanel.Visible = false
		end
		if _lockpickOverlay ~= nil then
			_lockpickOverlay.Visible = false
		end
		if _decryptOverlay ~= nil then
			_decryptOverlay.Visible = false
		end
		if _noticeLabel ~= nil then
			_noticeLabel.Visible = false
		end
		_lockpickVisible = false
		return
	end

	if typeof(data.Notice) == "string" and data.Notice ~= "" then
		local isAlert = data.Feedback == "CodeFail"
			or data.Feedback == "ClampFail"
			or data.Feedback == "DecryptFail"
		showNotice(data.Notice, isAlert)
	end

	local role = tostring(data.Role or "Spectator")
	if role ~= _lastRole then
		_lastRole = role
		_tacticalExpanded = role == "Coordinator" or role == "Dispatcher"
	end
	if data.OpenTactical == true and (role == "Coordinator" or role == "Dispatcher") then
		_tacticalExpanded = true
	end

	if _roleHeader ~= nil then
		_roleHeader.Text = ROLE_TITLES[role] or "СКЛАД #66"
	end

	local delivered = tonumber(data.Delivered) or 0
	local targetDel = tonumber(data.TargetDeliveries) or 3
	local crateSector = tostring(data.CrateSector or "?")
	local crateIndex = tonumber(data.CrateIndex) or 0
	local crateCode = tostring(data.CrateCode or "???")
	local canSeeCode = data.CanSeeCode == true and role == "Coordinator"
	local codeTimeLeft = tonumber(data.CodeTimeLeft) or 0
	local codeSolved = data.CodeSolved == true
	local clampsDone = tonumber(data.ClampsDone) or 0
	local clampsReq = tonumber(data.ClampsRequired) or 3
	local runnerSector = tostring(data.RunnerSector or "?")
	local runnerStatus = tostring(data.RunnerStatus or "")
	local monsterSector = tostring(data.MonsterSector or "?")

	if _roleBody ~= nil then
		if role == "Runner" then
			local taskLine = if data.Carrying == true
				then "НЕСИ ПОСЫЛКУ К ЛИФТУ (Сектор А)!"
				elseif codeSolved then string.format(
					"Сектор %s • Ящик №%d\nСними зажимы: %d/%d",
					crateSector,
					crateIndex,
					clampsDone,
					clampsReq
				)
				else string.format(
					"Цель: Сектор %s • Ящик №%d\nУзнай 3-значный код у Координатора!",
					crateSector,
					crateIndex
				)
			_roleBody.Text =
				string.format("Посылки: %d/%d\n%s", delivered, targetDel, taskLine)
		elseif role == "Coordinator" then
			local codeDisplay = if codeSolved
				then "СНЯТ"
				elseif canSeeCode and codeTimeLeft > 0 then string.format(
					"%s (%dс)",
					crateCode,
					codeTimeLeft
				)
				else "СКРЫТ (ДЕШИФРУЙ)"
			_roleBody.Text = string.format(
				"Посылки: %d/%d | КОД: %s\nЯщик №%d (Сектор %s) • Зажимы %d/%d\nБегун: Сектор %s (%s)",
				delivered,
				targetDel,
				codeDisplay,
				crateIndex,
				crateSector,
				clampsDone,
				clampsReq,
				runnerSector,
				runnerStatus
			)
		elseif role == "Dispatcher" then
			_roleBody.Text = string.format(
				"Посылки: %d/%d | Груз: Сектор %s\nБегун: Сектор %s (%s)\nМонстр: Сектор %s",
				delivered,
				targetDel,
				crateSector,
				runnerSector,
				runnerStatus,
				monsterSector
			)
		else
			_roleBody.Text = string.format(
				"Посылки: %d/%d | Бегун: %s",
				delivered,
				targetDel,
				runnerSector
			)
		end
	end

	-- Камеры Диспетчера и тактический планшет Координатора / Диспетчера
	local gates = data.Gates :: { boolean }?
	local isDowned = Players.LocalPlayer:GetAttribute("IsDowned") == true
	local camIdx = if role == "Dispatcher" and not isDowned
		then (tonumber(data.ActiveCamera) or 0)
		else 0
	if camIdx >= 1 and camIdx <= #CAMERA_SPECS then
		applyCctvView(camIdx)
		if _cctvStatusLabel ~= nil then
			_cctvStatusLabel.Text = string.format(
				"Посылки: %d/%d  |  Бегун: Сектор %s  |  Монстр: Сектор %s",
				delivered,
				targetDel,
				runnerSector,
				monsterSector
			)
		end
		for i = 1, 4 do
			local gBtn = _cctvGateButtons[i]
			if gBtn ~= nil then
				local isOpen = gates == nil or gates[i] ~= false
				gBtn.BackgroundColor3 = if isOpen then PALETTE.PineGreen else PALETTE.SovietRed
				gBtn.Text = string.format("В%d: %s", i, if isOpen then "ОТКР" else "ЗАКР")
			end
		end
	else
		disableCctvView()
	end

	if _rolePanel ~= nil then
		_rolePanel.Visible = _activeCameraIdx == 0
	end

	local hasTablet = role == "Coordinator" or role == "Dispatcher"
	if _openCctvBtn ~= nil then
		_openCctvBtn.Visible = role == "Dispatcher"
		_openCctvBtn.Text = if _activeCameraIdx > 0 then "ЗАКР. КАМ" else "КАМЕРЫ"
	end
	if _openDecryptBtn ~= nil then
		_openDecryptBtn.Visible = role == "Coordinator"
		if codeSolved then
			_openDecryptBtn.Text = "ПЛОМБА СНЯТА"
			_openDecryptBtn.BackgroundColor3 = Color3.fromRGB(78, 72, 66)
			_openDecryptBtn.TextColor3 = PALETTE.CreamText
		elseif canSeeCode and codeTimeLeft > 0 then
			_openDecryptBtn.Text = string.format("КОД %dс", codeTimeLeft)
			_openDecryptBtn.BackgroundColor3 = PALETTE.PineGreen
			_openDecryptBtn.TextColor3 = PALETTE.CreamText
		else
			_openDecryptBtn.Text = "КОД (10с)"
			_openDecryptBtn.BackgroundColor3 = PALETTE.Amber
			_openDecryptBtn.TextColor3 = PALETTE.Ink
		end
	end
	if _toggleTabletBtn ~= nil then
		_toggleTabletBtn.Visible = hasTablet
		_toggleTabletBtn.Size = if hasTablet
			then UDim2.fromScale(0.45, 0.24)
			else UDim2.fromScale(0.94, 0.24)
		_toggleTabletBtn.Text = if _tacticalExpanded and _activeCameraIdx == 0
			then "СКРЫТЬ"
			else "ПЛАНШЕТ"
	end
	if _tacticalPanel ~= nil then
		_tacticalPanel.Visible = hasTablet and _tacticalExpanded and _activeCameraIdx == 0
	end

	if hasTablet then
		if _tacticalTitle ~= nil then
			_tacticalTitle.Text = if role == "Coordinator"
				then "РАДАР КООРДИНАТОРА • КАРТА СКЛАДА #66"
				else "ПУЛЬТ ДИСПЕТЧЕРА • УПРАВЛЕНИЕ ВОРОТАМИ"
		end

		for i = 1, 4 do
			local gFrame = _mapGates[i]
			if gFrame ~= nil then
				local isOpen = gates == nil or gates[i] ~= false
				gFrame.BackgroundColor3 = if isOpen then PALETTE.PineGreen else PALETTE.SovietRed
			end
		end

		-- Маркер груза на карте (скрывается, когда Бегун уже несёт коробку)
		if _crateMarker ~= nil then
			local cx = tonumber(data.CrateNormX)
			local cy = tonumber(data.CrateNormY)
			local showCrate = data.SomeoneCarrying ~= true and cx ~= nil and cy ~= nil
			_crateMarker.Visible = showCrate
			if showCrate and cx ~= nil and cy ~= nil then
				_crateMarker.Position = UDim2.fromScale(cx, cy)
				if _crateMarkerLabel ~= nil then
					_crateMarkerLabel.Text = "Я" .. tostring(crateIndex)
				end
			end
		end

		-- Маркер Бегуна на карте (ТОЛЬКО для Координатора, монстра на карте НЕТ)
		if _runnerMarker ~= nil then
			local rx = tonumber(data.RunnerNormX)
			local ry = tonumber(data.RunnerNormY)
			local showRunner = role == "Coordinator" and rx ~= nil and ry ~= nil
			_runnerMarker.Visible = showRunner
			if showRunner and rx ~= nil and ry ~= nil then
				_runnerMarker.Position = UDim2.fromScale(rx, ry)
			end
		end

		if _tacticalCodeLabel ~= nil then
			local showCodeBox = role == "Coordinator"
			_tacticalCodeLabel.Visible = showCodeBox
			if showCodeBox then
				if codeSolved then
					_tacticalCodeLabel.Text = "ПЛОМБА ЯЩИКА ВСКРЫТА"
					_tacticalCodeLabel.TextColor3 = Color3.fromRGB(130, 255, 165)
				elseif canSeeCode and codeTimeLeft > 0 then
					_tacticalCodeLabel.Text =
						string.format("КОД ПЛОМБЫ: %s (%dс)", crateCode, codeTimeLeft)
					_tacticalCodeLabel.TextColor3 = Color3.fromRGB(130, 255, 165)
				else
					_tacticalCodeLabel.Text = "КОД СКРЫТ — РАСШИФРУЙ НИЖЕ"
					_tacticalCodeLabel.TextColor3 = PALETTE.Amber
				end
			end
		end

		if _tacticalInfoLabel ~= nil then
			if role == "Coordinator" then
				_tacticalInfoLabel.Position = UDim2.fromScale(0, 0.20)
				_tacticalInfoLabel.Size = UDim2.fromScale(1, 0.24)
				_tacticalInfoLabel.Text = string.format(
					"Доставлено: %d / %d\nЦель: Ящик №%d (Сектор %s) • Зажимы: %d/%d\nБегун: Сектор %s — %s",
					delivered,
					targetDel,
					crateIndex,
					crateSector,
					clampsDone,
					clampsReq,
					runnerSector,
					runnerStatus
				)
			else
				_tacticalInfoLabel.Position = UDim2.fromScale(0, 0)
				_tacticalInfoLabel.Size = UDim2.fromScale(1, 0.44)
				_tacticalInfoLabel.Text = string.format(
					"Доставлено: %d / %d\nБегун: Сектор %s (%s)\nМонстр: Сектор %s (%s)",
					delivered,
					targetDel,
					runnerSector,
					runnerStatus,
					monsterSector,
					tostring(data.MonsterState or "Patrol")
				)
			end
		end

		rebuildTacticalControls(role, data)
	end

	-- Кнопки переключения ролей для соло-теста в Studio
	if _debugRolesRow ~= nil then
		local showDebug = data.CanDebugSwitchRoles == true
		_debugRolesRow.Visible = showDebug
		if showDebug then
			for _, specId in ipairs({ "Runner", "Dispatcher", "Coordinator" }) do
				local btn = _debugRolesRow:FindFirstChild("Switch_" .. specId)
				if btn ~= nil and btn:IsA("TextButton") then
					btn.BackgroundColor3 = if role == specId
						then PALETTE.PineGreen
						else PALETTE.DarkWood
				end
			end
		end
	end

	-- Окно миниигры «Поймай крота» для Координатора
	local decryptOpen = data.DecryptOpen == true and role == "Coordinator" and not codeSolved
	if _decryptOverlay ~= nil then
		_decryptOverlay.Visible = decryptOpen
	end
	if decryptOpen then
		local decProgress = tonumber(data.DecryptProgress) or 0
		local decReq = tonumber(data.DecryptRequired) or 5
		local greenCell = tonumber(data.DecryptGreen) or 0
		local redSet: { [number]: boolean } = {}
		if typeof(data.DecryptReds) == "table" then
			for _, cellIdx in ipairs(data.DecryptReds :: { number }) do
				if typeof(cellIdx) == "number" then
					redSet[cellIdx] = true
				end
			end
		end
		if _decryptProgressLabel ~= nil then
			_decryptProgressLabel.Text =
				string.format("ПОЙМАНО: %d / %d", decProgress, decReq)
		end
		for ch = 1, #_decryptChannelButtons do
			local btn = _decryptChannelButtons[ch]
			if btn ~= nil then
				btn.Text = ""
				if greenCell > 0 and ch == greenCell then
					btn.BackgroundColor3 = Color3.fromRGB(46, 185, 78)
				elseif redSet[ch] then
					btn.BackgroundColor3 = Color3.fromRGB(210, 42, 38)
				else
					btn.BackgroundColor3 = Color3.fromRGB(246, 246, 246)
				end
			end
		end
	end

	-- Состояние окна взлома пломбы Бегуна
	local shouldOpen = data.LockpickOpen == true and role == "Runner"
	local wasOpen = _lockpickVisible
	_lockpickVisible = shouldOpen
	_codeSolved = codeSolved

	if _lockpickOverlay ~= nil then
		_lockpickOverlay.Visible = shouldOpen
	end
	if shouldOpen then
		if not wasOpen then
			_enteredDigits = ""
			refreshCodeDisplay()
			randomizeClampZone()
		end
		if _lockpickTitle ~= nil then
			_lockpickTitle.Text = string.format(
				"ПЛОМБА ЯЩИКА №%d (СЕКТОР %s)",
				crateIndex,
				crateSector
			)
		end
		if _codeSection ~= nil then
			_codeSection.Visible = not _codeSolved
		end
		if _clampSection ~= nil then
			_clampSection.Visible = _codeSolved
		end
		if _clampTitle ~= nil then
			_clampTitle.Text =
				string.format("ПОЙМАЙ ЗЕЛЁНУЮ ЗОНУ (%d/%d)", clampsDone, clampsReq)
		end
		if _clampBtn ~= nil then
			_clampBtn.Text = string.format("СНЯТЬ ЗАЖИМ (%d/%d)", clampsDone, clampsReq)
		end
	end
end

function WarehouseMinigameController.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function WarehouseMinigameController.Start()
	buildUi()

	local stateEvt = RemoteNames.GetEvent(RemoteNames.Events.MinigameStateChanged)
	if stateEvt ~= nil then
		_trove:Connect(stateEvt.OnClientEvent, function(payload: unknown)
			if typeof(payload) == "table" then
				applyState(payload :: { [string]: any })
			end
		end)
	end

	-- Движение бегунка калибровки зажимов и фиксация камеры Диспетчера
	_trove:Connect(RunService.RenderStepped, function(dt: number)
		if _activeCameraIdx > 0 then
			if Players.LocalPlayer:GetAttribute("IsDowned") == true then
				disableCctvView()
			else
				local cam = Workspace.CurrentCamera
				if cam ~= nil then
					if cam.CameraType ~= Enum.CameraType.Scriptable then
						cam.CameraType = Enum.CameraType.Scriptable
					end
					cam.FieldOfView = 78
					_cctvPanTime += dt
					local targetCf = getCameraTargetCFrame(_activeCameraIdx, _cctvPanTime)
					cam.CFrame = targetCf
					if _cctvIrPart ~= nil then
						_cctvIrPart.CFrame = targetCf
					end
					if #_hiddenCamParts == 0 then
						hideCameraAssembly(_activeCameraIdx)
					end
				end
			end
		end

		if not _lockpickVisible or not _codeSolved or _clampCursor == nil then
			return
		end
		local speed = 0.85
		_cursorPos += _cursorDir * speed * dt
		if _cursorPos >= 0.965 then
			_cursorPos = 0.965
			_cursorDir = -1
		elseif _cursorPos <= 0 then
			_cursorPos = 0
			_cursorDir = 1
		end
		_clampCursor.Position = UDim2.fromScale(_cursorPos, 0)
	end)
end

function WarehouseMinigameController.GetLastState(): { [string]: any }?
	return _lastState
end

function WarehouseMinigameController.Destroy()
	stopTransitionTween()
	disableCctvView()
	_trove:Clean()
end

return WarehouseMinigameController
