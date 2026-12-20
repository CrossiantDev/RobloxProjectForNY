--!strict

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local InputController = require(script.Parent.InputController)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local ClampTiming = require(ReplicatedStorage.Shared.Util.ClampTiming)
local WH_CFG = require(ReplicatedStorage.Shared.Config.MinigameConfig).Warehouse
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
	Runner = "БЕГУН",
	Dispatcher = "ДИСПЕТЧЕР",
	Coordinator = "КООРДИНАТОР",
	Spectator = "НАБЛЮДАТЕЛЬ",
}
local PATROL_NAMES: { [string]: string } = {
	Patrol = "патруль",
	Investigate = "идёт на шум",
	Chase = "погоня",
	Attacking = "атака",
	Finisher = "захват",
	Stunned = "оглушён",
}

local GATE_POS_ON_MAP: { { X: number, Y: number, Label: string, Desc: string } } = {
	[1] = { X = 0.501, Y = 0.750, Label = "В1", Desc = "В1  ·  А ↔ Б" },
	[2] = { X = 0.254, Y = 0.500, Label = "В2", Desc = "В2  ·  А ↔ В" },
	[3] = { X = 0.748, Y = 0.500, Label = "В3", Desc = "В3  ·  Б ↔ Г" },
	[4] = { X = 0.501, Y = 0.251, Label = "В4", Desc = "В4  ·  В ↔ Г" },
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

-- Тактический планшет (карта Координатора / пульт Диспетчера)
local _tacticalPanel: Frame? = nil
local _tacticalTitle: TextLabel? = nil
local _mapGates: { Frame } = {}
local _runnerMarker: Frame? = nil
local _crateMarker: Frame? = nil
local _crateMarkerLabel: TextLabel? = nil
local _tacticalInfoLabel: TextLabel? = nil
local _tacticalCodeLabel: TextLabel? = nil
local _gateButtons: { TextButton } = {}
local _sirenButtons: { TextButton } = {}
local _decryptButton: TextButton? = nil
local _routeBar: Frame? = nil
local _routeArrow: TextLabel? = nil
local _routeLabel: TextLabel? = nil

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
local _clampOrigin = 0
local _clampId: number? = nil
local _lastClampSent = 0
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

local function attemptClamp()
	if
		not _lockpickVisible
		or not _codeSolved
		or _clampId == nil
		or Workspace:GetAttribute("Paused")
		or os.clock() - _lastClampSent < 0.14
	then
		return
	end
	_lastClampSent = os.clock()
	sendAction({ Action = "ClampAttempt", ClampId = _clampId })
end

local function showNotice(text: string, isAlert: boolean?)
	if _noticeLabel == nil then
		return
	end
	_noticeSeq += 1
	local seq = _noticeSeq
	_noticeLabel.Text = text
	_noticeLabel.BackgroundColor3 = if isAlert then PALETTE.SovietRed else PALETTE.DarkWood
	_noticeLabel:SetAttribute("Current", true)
	_noticeLabel.Visible = Players.LocalPlayer.PlayerGui:GetAttribute("CornerQuipVisible") ~= true
	task.delay(3.5, function()
		if _noticeSeq == seq and _noticeLabel ~= nil then
			_noticeLabel:SetAttribute("Current", false)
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

local function tacticalButton(
	parent: Frame,
	name: string,
	slot: number,
	payload: { [string]: any }
): TextButton
	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.Size = UDim2.fromScale(0.485, 0.47)
	btn.Position = UDim2.fromScale((slot - 1) % 2 * 0.515, math.floor((slot - 1) / 2) * 0.53)
	btn.Font = Enum.Font.GothamBold
	btn.TextScaled = true
	btn.TextWrapped = true
	btn.Modal = true
	btn.Parent = parent
	addCorner(btn, 8)
	addStroke(btn, PALETTE.Paper, 1.3)
	addTextConstraint(btn, 10, 18)
	_trove:Connect(btn.Activated, function()
		if btn.Interactable then
			sendAction(payload)
		end
	end)
	return btn
end

local function buildTacticalPanel(gui: ScreenGui)
	local panel = Instance.new("Frame")
	panel.Name = "TacticalPanel"
	panel.Visible = false
	panel.Size = UDim2.fromScale(0.638, 0.762)
	panel.Position = UDim2.fromScale(0.347, 0.215)
	panel.Active = true
	local bounds = Instance.new("UISizeConstraint")
	bounds.MinSize = Vector2.new(345, 210)
	bounds.MaxSize = Vector2.new(880, 570)
	bounds.Parent = panel
	panel.BackgroundColor3 = PALETTE.PanelBg
	panel.BackgroundTransparency = 0.04
	panel.Parent = gui
	addCorner(panel, 12)
	addStroke(panel, PALETTE.Amber, 2)
	_tacticalPanel = panel
	_trove:Add(InputController.BindModal(panel))

	local title = Instance.new("TextLabel")
	title.Name = "Header"
	title.Size = UDim2.fromScale(0.96, 0.112)
	title.Position = UDim2.fromScale(0.02, 0.018)
	title.BackgroundColor3 = PALETTE.SovietRed
	title.TextColor3 = PALETTE.CreamText
	title.Font = Enum.Font.GothamBold
	title.TextScaled = true
	title.Text = "ПЛАНШЕТ СМЕНЫ #66"
	title.Parent = panel
	addCorner(title, 8)
	addTextConstraint(title, 12, 22)
	_tacticalTitle = title

	-- Левая половина: 2D схема склада (пропорции 461:760)
	local mapContainer = Instance.new("Frame")
	mapContainer.Name = "MapContainer"
	mapContainer.Size = UDim2.fromScale(0.34, 0.815)
	mapContainer.Position = UDim2.fromScale(0.02, 0.157)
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
		"В",
		UDim2.fromScale(0.06, 0.11),
		UDim2.fromScale(0.38, 0.065),
		Color3.fromRGB(110, 165, 140)
	)
	makeMapLabel(
		mapFrame,
		"SecG",
		"Г",
		UDim2.fromScale(0.56, 0.11),
		UDim2.fromScale(0.38, 0.065),
		Color3.fromRGB(110, 165, 140)
	)
	makeMapLabel(
		mapFrame,
		"SecA",
		"А",
		UDim2.fromScale(0.06, 0.56),
		UDim2.fromScale(0.38, 0.065),
		Color3.fromRGB(110, 165, 140)
	)
	makeMapLabel(
		mapFrame,
		"SecB",
		"Б",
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
		"Д",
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
		"К",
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
	runnerMark.Size = UDim2.fromScale(0.14, 0.085)
	runnerMark.BackgroundColor3 = PALETTE.RunnerCyan
	runnerMark.Parent = mapFrame
	addCorner(runnerMark, 20)
	addStroke(runnerMark, PALETTE.Ink, 2)
	makeMapLabel(runnerMark, "Tag", "Б", UDim2.fromScale(0, 0), UDim2.fromScale(1, 1), PALETTE.Ink)
	_runnerMarker = runnerMark

	-- Правая половина планшета: табло кода/статуса + кнопки управления (сирены / ворота)
	local rightCol = Instance.new("Frame")
	rightCol.Name = "RightColumn"
	rightCol.Size = UDim2.fromScale(0.60, 0.815)
	rightCol.Position = UDim2.fromScale(0.38, 0.157)
	rightCol.BackgroundTransparency = 1
	rightCol.Parent = panel

	local codeBox = Instance.new("TextLabel")
	codeBox.Name = "CodeBox"
	codeBox.Size = UDim2.fromScale(1, 0.14)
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
	btnBox.Size = UDim2.fromScale(1, 0.64)
	btnBox.Position = UDim2.fromScale(0, 0.36)
	btnBox.BackgroundTransparency = 1
	btnBox.Parent = rightCol
	-- Оставляем кнопки на месте при обновлении радара, в том числе между
	-- касанием и отпусканием пальца на медленном соединении.
	for i = 1, 4 do
		_gateButtons[i] = tacticalButton(
			btnBox,
			"TacticalGate_" .. i,
			i,
			{ Action = "ToggleGate", GateIndex = i }
		)
	end
	_decryptButton = tacticalButton(btnBox, "TacticalDecryptBtn", 1, { Action = "OpenDecrypt" })
	for i = 1, 3 do
		_sirenButtons[i] = tacticalButton(
			btnBox,
			"TacticalDecoy_" .. i,
			i + 1,
			{ Action = "TriggerDecoy", DecoyIndex = i }
		)
	end
end

local function refreshTacticalControls(role: string, data: { [string]: any })
	local coordinator = role == "Coordinator"
	local gates = data.Gates :: { boolean }?
	for i, btn in ipairs(_gateButtons) do
		local isOpen = gates == nil or gates[i] ~= false
		btn.Visible = not coordinator
		btn.BackgroundColor3 = if isOpen then PALETTE.PineGreen else PALETTE.SovietRed
		btn.TextColor3 = PALETTE.CreamText
		btn.Text = GATE_POS_ON_MAP[i].Desc
			.. (if isOpen then "\nОТКРЫТЫ" else "\nЗАКРЫТЫ")
	end
	local disabled = Color3.fromRGB(78, 72, 66)
	local decrypt = _decryptButton
	if decrypt then
		decrypt.Visible = coordinator
		decrypt.Interactable = not (data.DecryptBusy or data.CodeSolved or data.CanSeeCode)
		decrypt.BackgroundColor3 = if decrypt.Interactable then PALETTE.PineGreen else disabled
		decrypt.TextColor3 = PALETTE.CreamText
		decrypt.Text = if data.DecryptBusy
			then "НАПАРНИК\nРАСШИФРОВЫВАЕТ"
			elseif data.CodeSolved then "КОД ПРИНЯТ"
			elseif data.CanSeeCode then "ПЕРЕДАЙ КОД"
			else "ПОЛУЧИТЬ\nКОД"
	end
	local sectors = { "Б", "В", "Г" }
	for i, btn in ipairs(_sirenButtons) do
		btn.Visible = coordinator
		local cd = if data.DecoyCooldowns then data.DecoyCooldowns[i] or 0 else 0
		btn.Interactable = cd <= 0
		btn.BackgroundColor3 = if cd <= 0 then PALETTE.Amber else disabled
		btn.TextColor3 = if cd <= 0 then PALETTE.Ink else PALETTE.CreamText
		btn.Text = "СИРЕНА "
			.. sectors[i]
			.. (if cd > 0 then string.format("\n%d с", cd) else "")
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
	rolePanel.Size = UDim2.fromScale(0.311, 0.44)
	rolePanel.Position = UDim2.fromScale(0.016, 0.215)
	local roleBounds = Instance.new("UISizeConstraint")
	roleBounds.MinSize = Vector2.new(161, 120)
	roleBounds.MaxSize = Vector2.new(385, 210)
	roleBounds.Parent = rolePanel
	rolePanel.BackgroundColor3 = PALETTE.Paper
	rolePanel.BackgroundTransparency = 0.05
	rolePanel.Parent = gui
	addCorner(rolePanel, 10)
	addStroke(rolePanel, PALETTE.DarkWood, 2)
	_rolePanel = rolePanel

	local roleHeader = Instance.new("TextLabel")
	roleHeader.Name = "Header"
	roleHeader.Size = UDim2.fromScale(1, 0.185)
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
	roleBody.Size = UDim2.fromScale(0.94, 0.335)
	roleBody.Position = UDim2.fromScale(0.03, 0.205)
	roleBody.BackgroundTransparency = 1
	roleBody.TextColor3 = PALETTE.Ink
	roleBody.Font = Enum.Font.GothamMedium
	roleBody.TextXAlignment = Enum.TextXAlignment.Left
	roleBody.TextYAlignment = Enum.TextYAlignment.Center
	roleBody.TextWrapped = true
	roleBody.TextScaled = true
	roleBody.Text = ""
	roleBody.Parent = rolePanel
	addTextConstraint(roleBody, 9, 17)
	_roleBody = roleBody

	local route = Instance.new("Frame")
	route.Name = "Route"
	route.Size = UDim2.fromScale(0.94, 0.295)
	route.Position = UDim2.fromScale(0.03, 0.655)
	route.BackgroundColor3 = PALETTE.RadarBg
	route.Visible = false
	route.Parent = rolePanel
	addCorner(route, 7)
	_routeBar = route
	local arrow = Instance.new("TextLabel")
	arrow.Name = "Direction"
	arrow.BackgroundTransparency = 1
	arrow.AnchorPoint = Vector2.new(0.5, 0.5)
	arrow.Position = UDim2.fromScale(0.105, 0.5)
	arrow.Size = UDim2.fromScale(0.165, 0.88)
	arrow.Font = Enum.Font.GothamBlack
	arrow.TextScaled = true
	arrow.Text = "↑"
	arrow.TextColor3 = PALETTE.RunnerCyan
	arrow.Parent = route
	addTextConstraint(arrow, 12, 30)
	_routeArrow = arrow
	local routeLabel = Instance.new("TextLabel")
	routeLabel.Name = "Distance"
	routeLabel.BackgroundTransparency = 1
	routeLabel.Size = UDim2.fromScale(0.77, 0.79)
	routeLabel.Position = UDim2.fromScale(0.2, 0.105)
	routeLabel.Font = Enum.Font.GothamBold
	routeLabel.TextColor3 = PALETTE.CreamText
	routeLabel.TextScaled = true
	routeLabel.Text = ""
	routeLabel.Parent = route
	addTextConstraint(routeLabel, 10, 18)
	_routeLabel = routeLabel

	-- Кнопки планшета и камер
	local toggleTablet = Instance.new("TextButton")
	toggleTablet.Name = "ToggleTabletBtn"
	toggleTablet.Visible = false
	toggleTablet.Size = UDim2.fromScale(0.45, 0.405)
	toggleTablet.Position = UDim2.fromScale(0.03, 0.55)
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
	openCctvBtn.Size = UDim2.fromScale(0.45, 0.405)
	openCctvBtn.Position = UDim2.fromScale(0.52, 0.55)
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
	openDecryptBtn.Size = UDim2.fromScale(0.45, 0.405)
	openDecryptBtn.Position = UDim2.fromScale(0.52, 0.55)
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
	debugRow.Size = UDim2.fromScale(1, 0.165)
	debugRow.Position = UDim2.fromScale(0, 1.045)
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
	notice.Size = UDim2.fromScale(0.50, 0.142)
	notice.AnchorPoint = Vector2.new(0.5, 0)
	notice.Position = UDim2.fromScale(0.522, 0.022)
	notice.ZIndex = 6
	notice.TextWrapped = true
	local noticePad = Instance.new("UIPadding")
	noticePad.PaddingLeft = UDim.new(0.02, 0)
	noticePad.PaddingRight = UDim.new(0.02, 0)
	noticePad.Parent = notice
	notice.BackgroundColor3 = PALETTE.DarkWood
	notice.BackgroundTransparency = 0.1
	notice.TextColor3 = PALETTE.CreamText
	notice.Font = Enum.Font.GothamBold
	notice.TextScaled = true
	notice.Parent = gui
	addCorner(notice, 8)
	addStroke(notice, PALETTE.Amber, 2)
	addTextConstraint(notice, 10, 20)
	_trove:Connect(playerGui:GetAttributeChangedSignal("CornerQuipVisible"), function()
		notice.Visible = playerGui:GetAttribute("CornerQuipVisible") ~= true
			and notice:GetAttribute("Current") == true
	end)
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
	_trove:Add(InputController.BindModal(cctv))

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
	cctvGates.Position = UDim2.fromScale(0.755, 0.205)
	cctvGates.Size = UDim2.fromScale(0.225, 0.395)
	local gateBounds = Instance.new("UISizeConstraint")
	gateBounds.MinSize = Vector2.new(122, 104)
	gateBounds.MaxSize = Vector2.new(310, 198)
	gateBounds.Parent = cctvGates
	cctvGates.BackgroundTransparency = 1
	cctvGates.Parent = cctv

	table.clear(_cctvGateButtons)
	for i = 1, 4 do
		local gBtn = Instance.new("TextButton")
		gBtn.Name = "CctvGate_" .. i
		gBtn.Size = UDim2.fromScale(0.472, 0.465)
		gBtn.Position = UDim2.fromScale((i - 1) % 2 * 0.528, math.floor((i - 1) / 2) * 0.535)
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

	-- Прямой выбор любой камеры и возврат к планшету
	local cctvBar = Instance.new("Frame")
	cctvBar.Name = "CameraBar"
	cctvBar.AnchorPoint = Vector2.new(0.5, 1)
	cctvBar.Position = UDim2.fromScale(0.5, 0.975)
	cctvBar.Size = UDim2.fromScale(0.685, 0.207)
	local barBounds = Instance.new("UISizeConstraint")
	barBounds.MinSize = Vector2.new(403, 56)
	barBounds.MaxSize = Vector2.new(835, 86)
	barBounds.Parent = cctvBar
	cctvBar.BackgroundColor3 = Color3.fromRGB(16, 24, 20)
	cctvBar.BackgroundTransparency = 0.1
	cctvBar.Parent = cctv
	addCorner(cctvBar, 10)
	addStroke(cctvBar, Color3.fromRGB(90, 210, 125), 2)

	table.clear(_cctvCamButtons)
	for i, spec in ipairs(CAMERA_SPECS) do
		local cBtn = Instance.new("TextButton")
		cBtn.Name = "Cam_" .. i
		cBtn.Size = UDim2.fromScale(0.12, 0.87)
		cBtn.Position = UDim2.fromScale(0.009 + (i - 1) * 0.135, 0.065)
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

	local exitCctv = Instance.new("TextButton")
	exitCctv.Name = "ExitCamBtn"
	exitCctv.Size = UDim2.fromScale(0.17, 0.87)
	exitCctv.Position = UDim2.fromScale(0.819, 0.065)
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
	overlay.AnchorPoint = Vector2.new(0.5, 0.5)
	overlay.Size = UDim2.fromScale(0.59, 0.79)
	overlay.Position = UDim2.fromScale(0.5, 0.59)
	overlay.Active = true
	local sealBounds = Instance.new("UISizeConstraint")
	sealBounds.MinSize = Vector2.new(320, 220)
	sealBounds.MaxSize = Vector2.new(680, 395)
	sealBounds.Parent = overlay
	overlay.BackgroundColor3 = PALETTE.PanelBg
	overlay.BackgroundTransparency = 0.04
	overlay.Parent = gui
	addCorner(overlay, 12)
	addStroke(overlay, PALETTE.Amber, 3)
	_lockpickOverlay = overlay
	_trove:Add(InputController.BindModal(overlay))

	local lpTitle = Instance.new("TextLabel")
	lpTitle.Name = "Title"
	lpTitle.Size = UDim2.fromScale(1, 0.15)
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
	codeSection.Size = UDim2.fromScale(0.94, 0.75)
	codeSection.Position = UDim2.fromScale(0.03, 0.20)
	codeSection.BackgroundTransparency = 1
	codeSection.Parent = overlay
	_codeSection = codeSection

	local codeDisp = Instance.new("TextLabel")
	codeDisp.Name = "CodeDisplay"
	codeDisp.Size = UDim2.fromScale(0.34, 0.30)
	codeDisp.Position = UDim2.fromScale(0.66, 0)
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

	local undo = Instance.new("TextButton")
	undo.Name = "Backspace"
	undo.Position = UDim2.fromScale(0.66, 0.345)
	undo.Size = UDim2.fromScale(0.34, 0.30)
	undo.BackgroundColor3 = PALETTE.Amber
	undo.TextColor3 = PALETTE.Ink
	undo.Font = Enum.Font.GothamBold
	undo.Text = "СТЕРЕТЬ"
	undo.TextScaled = true
	undo.Parent = codeSection
	addCorner(undo, 8)
	addTextConstraint(undo, 12, 20)
	_trove:Connect(undo.Activated, function()
		_enteredDigits = string.sub(_enteredDigits, 1, -2)
		refreshCodeDisplay()
	end)

	local keypad = Instance.new("Frame")
	keypad.Name = "Keypad"
	keypad.Size = UDim2.fromScale(0.62, 1)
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

		_trove:Connect(btn.Activated, function()
			if #_enteredDigits >= WH_CFG.CodeLength or Workspace:GetAttribute("Paused") then
				return
			end
			_enteredDigits ..= tostring(digit)
			refreshCodeDisplay()
			if #_enteredDigits == WH_CFG.CodeLength then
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
	clampSection.Size = UDim2.fromScale(0.94, 0.75)
	clampSection.Position = UDim2.fromScale(0.03, 0.20)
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
	barTrack.Size = UDim2.fromScale(1, 0.26)
	barTrack.Position = UDim2.fromScale(0, 0.27)
	barTrack.BackgroundColor3 = Color3.fromRGB(20, 18, 16)
	barTrack.ClipsDescendants = true
	barTrack.Parent = clampSection
	addCorner(barTrack, 8)
	addStroke(barTrack, PALETTE.Paper, 2)

	local zone = Instance.new("Frame")
	zone.Name = "GreenZone"
	zone.Size = UDim2.fromScale(WH_CFG.ClampZoneWidth, 1)
	zone.BackgroundColor3 = Color3.fromRGB(47, 176, 101)
	zone.BorderSizePixel = 0
	zone.Parent = barTrack
	_clampZone = zone

	local cursor = Instance.new("Frame")
	cursor.Name = "Cursor"
	cursor.AnchorPoint = Vector2.new(0.5, 0)
	cursor.Size = UDim2.fromScale(WH_CFG.ClampCursorWidth, 1)
	cursor.Position = UDim2.fromScale(0.5, 0)
	cursor.BackgroundColor3 = PALETTE.Paper
	cursor.BorderSizePixel = 0
	cursor.Parent = barTrack
	_clampCursor = cursor

	local clampBtn = Instance.new("TextButton")
	clampBtn.Name = "ClampActionBtn"
	clampBtn.Size = UDim2.fromScale(0.62, 0.30)
	clampBtn.Position = UDim2.fromScale(0, 0.69)
	clampBtn.BackgroundColor3 = PALETTE.Amber
	clampBtn.TextColor3 = PALETTE.Ink
	clampBtn.Font = Enum.Font.GothamBold
	clampBtn.TextScaled = true
	clampBtn.Modal = true
	clampBtn.Text = "СНЯТЬ ЗАЖИМ"
	clampBtn.Parent = clampSection
	addCorner(clampBtn, 10)
	addStroke(clampBtn, PALETTE.Paper, 2)
	addTextConstraint(clampBtn, 12, 26)
	_clampBtn = clampBtn

	_trove:Connect(clampBtn.InputBegan, function(input: InputObject)
		if
			input.UserInputType == Enum.UserInputType.Touch
			or input.UserInputType == Enum.UserInputType.MouseButton1
		then
			attemptClamp()
		end
	end)
	_trove:Connect(clampBtn.Activated, function(input: InputObject)
		if input.KeyCode == Enum.KeyCode.ButtonA then
			attemptClamp()
		end
	end)

	-- Кнопка экстренного закрытия (убежать от монстра!)
	local cancelBtn = Instance.new("TextButton")
	cancelBtn.Name = "CancelBtn"
	cancelBtn.Size = UDim2.fromScale(0.3196, 0.225)
	cancelBtn.Position = UDim2.fromScale(0.6504, 0.7175)
	cancelBtn.BackgroundColor3 = PALETTE.SovietRed
	cancelBtn.TextColor3 = PALETTE.CreamText
	cancelBtn.Font = Enum.Font.GothamBold
	cancelBtn.TextScaled = true
	cancelBtn.Modal = true
	cancelBtn.Text = "ОТОЙТИ"
	cancelBtn.Parent = overlay
	addCorner(cancelBtn, 8)
	addTextConstraint(cancelBtn, 13, 22)

	_trove:Connect(cancelBtn.Activated, function()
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
	decrypt.AnchorPoint = overlay.AnchorPoint
	decrypt.Size = overlay.Size
	decrypt.Position = overlay.Position
	decrypt.Active = true
	sealBounds:Clone().Parent = decrypt
	decrypt.BackgroundColor3 = PALETTE.PanelBg
	decrypt.BackgroundTransparency = 0.04
	decrypt.Parent = gui
	addCorner(decrypt, 12)
	addStroke(decrypt, PALETTE.Amber, 3)
	_decryptOverlay = decrypt
	_trove:Add(InputController.BindModal(decrypt))

	local decTitle = Instance.new("TextLabel")
	decTitle.Name = "Title"
	decTitle.Size = UDim2.fromScale(1, 0.15)
	decTitle.BackgroundColor3 = PALETTE.SovietRed
	decTitle.TextColor3 = PALETTE.CreamText
	decTitle.Font = Enum.Font.GothamBold
	decTitle.TextScaled = true
	decTitle.Text = "ПЕРЕХВАТ КОДА"
	decTitle.Parent = decrypt
	addCorner(decTitle, 10)
	addTextConstraint(decTitle, 13, 22)

	local decHint = Instance.new("TextLabel")
	decHint.Name = "HintLabel"
	decHint.Size = UDim2.fromScale(0.32, 0.21)
	decHint.Position = UDim2.fromScale(0.65, 0.20)
	decHint.BackgroundTransparency = 1
	decHint.TextColor3 = PALETTE.CreamText
	decHint.Font = Enum.Font.GothamBold
	decHint.TextWrapped = true
	decHint.TextScaled = true
	decHint.Text = "Жми плюс. Крестик сбросит счёт."
	decHint.Parent = decrypt
	addTextConstraint(decHint, 10, 17)

	local decProg = Instance.new("TextLabel")
	decProg.Name = "ProgressLabel"
	decProg.Size = UDim2.fromScale(0.32, 0.16)
	decProg.Position = UDim2.fromScale(0.65, 0.455)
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
	channelsBox.Size = UDim2.fromScale(0.583, 0.75)
	channelsBox.Position = UDim2.fromScale(0.03, 0.20)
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
		chBtn.TextScaled = true
		chBtn.Font = Enum.Font.GothamBlack
		chBtn.TextColor3 = PALETTE.Ink
		addTextConstraint(chBtn, 18, 38)
		chBtn.Modal = true
		chBtn.Parent = channelsBox
		addCorner(chBtn, 10)
		addStroke(chBtn, PALETTE.DarkWood, 2)
		_trove:Connect(chBtn.Activated, function()
			sendAction({ Action = "DecryptTap", Channel = ch })
		end)
		_decryptChannelButtons[ch] = chBtn
	end

	local closeDecBtn = Instance.new("TextButton")
	closeDecBtn.Name = "CloseDecryptBtn"
	closeDecBtn.Size = cancelBtn.Size
	closeDecBtn.Position = cancelBtn.Position
	closeDecBtn.BackgroundColor3 = PALETTE.SovietRed
	closeDecBtn.TextColor3 = PALETTE.CreamText
	closeDecBtn.Font = Enum.Font.GothamBold
	closeDecBtn.TextScaled = true
	closeDecBtn.Modal = true
	closeDecBtn.Text = "ЗАКРЫТЬ"
	closeDecBtn.Parent = decrypt
	addCorner(closeDecBtn, 8)
	addTextConstraint(closeDecBtn, 13, 20)
	_trove:Connect(closeDecBtn.Activated, function()
		if _decryptOverlay ~= nil then
			_decryptOverlay.Visible = false
		end
		sendAction({ Action = "CloseDecrypt" })
	end)
end

local function updateRoute()
	local data = _lastState
	local arrow, label, bar = _routeArrow, _routeLabel, _routeBar
	if
		not (data and bar and bar.Visible and arrow and label)
		or typeof(data.RouteTarget) ~= "Vector3"
	then
		return
	end
	local cam = Workspace.CurrentCamera
	local char = Players.LocalPlayer.Character
	local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if not cam or not root or not root:IsA("BasePart") then
		return
	end
	local diff = data.RouteTarget - root.Position
	local delta = Vector3.new(diff.X, 0, diff.Z)
	local distance = math.floor(delta.Magnitude + 0.5)
	local right = cam.CFrame.RightVector
	local forward = Vector3.new(right.Z, 0, -right.X)
	local close = distance <= 7 and not data.RouteGate
	arrow.Visible = not close and not data.RouteBlocked
	if arrow.Visible then
		arrow.Rotation = math.deg(math.atan2(delta:Dot(right), delta:Dot(forward)))
	end
	local target = if data.RouteGate
		then "ШЛЮЗ " .. data.RouteGate
		elseif data.Carrying then "ЛИФТ"
		else "ЯЩИК №" .. data.CrateIndex
	local line = if data.RouteBlocked
		then "ПУТЬ ЗАКРЫТ"
		elseif close then "ЦЕЛЬ РЯДОМ"
		else string.format("%s · %d м", target, distance)
	if label.Text ~= line then
		label.Text = line
		label.TextColor3 = if data.RouteBlocked
			then PALETTE.Amber
			elseif close then PALETTE.RunnerCyan
			else PALETTE.CreamText
		label.AnchorPoint = Vector2.new(0.5, 0)
		label.Position = UDim2.fromScale(if arrow.Visible then 0.585 else 0.5, 0.105)
	end
end

local function applyState(data: { [string]: any })
	if data.MinigameId ~= "Warehouse" then
		return
	end
	_lastState = data
	if _routeBar and (not data.Active or _inRoleTransition) then
		_routeBar.Visible = false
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
			_noticeLabel:SetAttribute("Current", false)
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

	local hasTablet = role == "Coordinator" or role == "Dispatcher"
	local decryptOpen = data.DecryptOpen == true and role == "Coordinator" and not codeSolved
	local hasRoute = role == "Runner" and typeof(data.RouteTarget) == "Vector3"
	if _rolePanel then
		_rolePanel.Size = UDim2.fromScale(0.311, if hasTablet then 0.44 else 0.36)
		local limit = _rolePanel:FindFirstChildOfClass("UISizeConstraint")
		if limit then
			limit.MinSize = Vector2.new(161, if hasTablet then 120 else 86)
		end
	end
	if _roleBody then
		_roleBody.Size =
			UDim2.fromScale(0.94, if hasTablet then 0.325 elseif hasRoute then 0.43 else 0.72)
		if role == "Runner" then
			local taskLine = if data.Carrying
				then "Отнеси посылку к лифту А"
				elseif codeSolved then string.format(
					"Сектор %s · Ящик №%d\nЗажимы %d / %d",
					crateSector,
					crateIndex,
					clampsDone,
					clampsReq
				)
				else string.format(
					"Сектор %s · Ящик №%d\nЗапроси код у координатора",
					crateSector,
					crateIndex
				)
			_roleBody.Text = taskLine
			if _roleHeader then
				_roleHeader.Text = string.format("БЕГУН  ·  %d / %d", delivered, targetDel)
			end
		elseif role == "Coordinator" then
			local code = if codeSolved
				then "Пломба открыта"
				elseif canSeeCode then string.format(
					"Код %s · %d с",
					crateCode,
					codeTimeLeft
				)
				else "Передай код бегуну"
			_roleBody.Text = string.format(
				"Сектор %s · Ящик №%d\n%s",
				crateSector,
				crateIndex,
				code
			)
		elseif role == "Dispatcher" then
			_roleBody.Text = string.format(
				"Груз в секторе %s\nБегун %s  ·  Монстр %s",
				crateSector,
				runnerSector,
				monsterSector
			)
		else
			_roleBody.Text = string.format(
				"Посылки %d / %d · Бегун %s",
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
		local speaking = Players.LocalPlayer.PlayerGui:GetAttribute("CornerQuipVisible") == true
		if _cctvHeaderLabel then
			_cctvHeaderLabel.Visible = not speaking
		end
		if _cctvStatusLabel ~= nil then
			_cctvStatusLabel.Visible = not speaking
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
				gBtn.Text = string.format("В%d\n%s", i, if isOpen then "ОТКР" else "ЗАКР")
			end
		end
	else
		disableCctvView()
	end

	if _rolePanel ~= nil then
		_rolePanel.Visible = _activeCameraIdx == 0 and not isDowned
	end
	if _routeBar then
		_routeBar.Visible = hasRoute
			and not isDowned
			and not data.LockpickOpen
			and not Players.LocalPlayer:GetAttribute("IsHiding")
		updateRoute()
	end
	if _noticeLabel then
		_noticeLabel.Position = if _activeCameraIdx > 0
			then UDim2.fromScale(0.47, 0.572)
			else UDim2.fromScale(0.522, 0.022)
	end
	if _openCctvBtn ~= nil then
		_openCctvBtn.Visible = role == "Dispatcher"
		_openCctvBtn.Text = if _activeCameraIdx > 0 then "ЗАКР. КАМ" else "КАМЕРЫ"
	end
	if _openDecryptBtn ~= nil then
		_openDecryptBtn.Visible = role == "Coordinator"
		_openDecryptBtn.Interactable = not (data.DecryptBusy or codeSolved or canSeeCode)
		if data.DecryptBusy then
			_openDecryptBtn.Text = "ЗАНЯТО"
			_openDecryptBtn.BackgroundColor3 = PALETTE.DarkWood
			_openDecryptBtn.TextColor3 = PALETTE.CreamText
		elseif codeSolved then
			_openDecryptBtn.Text = "КОД ПРИНЯТ"
			_openDecryptBtn.BackgroundColor3 = Color3.fromRGB(78, 72, 66)
			_openDecryptBtn.TextColor3 = PALETTE.CreamText
		elseif canSeeCode and codeTimeLeft > 0 then
			_openDecryptBtn.Text = string.format("КОД %dс", codeTimeLeft)
			_openDecryptBtn.BackgroundColor3 = PALETTE.PineGreen
			_openDecryptBtn.TextColor3 = PALETTE.CreamText
		else
			_openDecryptBtn.Text = "ПОЛУЧИТЬ\nКОД"
			_openDecryptBtn.BackgroundColor3 = PALETTE.Amber
			_openDecryptBtn.TextColor3 = PALETTE.Ink
		end
	end
	if _toggleTabletBtn ~= nil then
		_toggleTabletBtn.Visible = hasTablet

		_toggleTabletBtn.Text = if _tacticalExpanded and _activeCameraIdx == 0
			then "СКРЫТЬ"
			else "ПЛАНШЕТ"
	end
	if _tacticalPanel ~= nil then
		_tacticalPanel.Visible = hasTablet
			and not decryptOpen
			and _tacticalExpanded
			and _activeCameraIdx == 0
			and not isDowned
	end

	if hasTablet then
		if _tacticalTitle ~= nil then
			local title = if role == "Coordinator"
				then "КАРТА СКЛАДА"
				else "УПРАВЛЕНИЕ ШЛЮЗАМИ"
			_tacticalTitle.Text =
				string.format("%s  ·  ПОСЫЛКИ  %d / %d", title, delivered, targetDel)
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
				_runnerMarker.Position =
					UDim2.fromScale(math.clamp(rx, 0.08, 0.92), math.clamp(ry, 0.05, 0.95))
			end
		end

		if _tacticalCodeLabel ~= nil then
			local showCodeBox = role == "Coordinator"
			_tacticalCodeLabel.Visible = showCodeBox
			if showCodeBox then
				if codeSolved then
					_tacticalCodeLabel.Text = "ПЛОМБА ОТКРЫТА"
					_tacticalCodeLabel.TextColor3 = Color3.fromRGB(130, 255, 165)
				elseif canSeeCode and codeTimeLeft > 0 then
					_tacticalCodeLabel.Text =
						string.format("КОД ПЛОМБЫ: %s (%dс)", crateCode, codeTimeLeft)
					_tacticalCodeLabel.TextColor3 = Color3.fromRGB(130, 255, 165)
				else
					_tacticalCodeLabel.Text = "КОД СКРЫТ"
					_tacticalCodeLabel.TextColor3 = PALETTE.Amber
				end
			end
		end

		if _tacticalInfoLabel ~= nil then
			if role == "Coordinator" then
				_tacticalInfoLabel.Position = UDim2.fromScale(0, 0.17)
				_tacticalInfoLabel.Size = UDim2.fromScale(1, 0.15)
				_tacticalInfoLabel.Text =
					string.format("Бегун %s · %s", runnerSector, runnerStatus)
			else
				_tacticalInfoLabel.Position = UDim2.fromScale(0, 0)
				_tacticalInfoLabel.Size = UDim2.fromScale(1, 0.32)
				_tacticalInfoLabel.Text = string.format(
					"Бегун %s · %s\nМонстр %s · %s",
					runnerSector,
					runnerStatus,
					monsterSector,
					PATROL_NAMES[data.MonsterState] or "—"
				)
			end
		end

		refreshTacticalControls(role, data)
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
			_decryptProgressLabel.Text = string.format("%d / %d", decProgress, decReq)
		end
		for ch = 1, #_decryptChannelButtons do
			local btn = _decryptChannelButtons[ch]
			if btn ~= nil then
				btn.Text = ""
				if greenCell > 0 and ch == greenCell then
					btn.Text = "+"
					btn.TextColor3 = PALETTE.Ink
					btn.BackgroundColor3 = Color3.fromRGB(46, 185, 78)
				elseif redSet[ch] then
					btn.Text = "×"
					btn.TextColor3 = PALETTE.CreamText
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
	_clampId = if shouldOpen and codeSolved then data.ClampId else nil
	if _clampId and typeof(data.ClampOrigin) == "number" and typeof(data.ZoneStart) == "number" then
		_clampOrigin = data.ClampOrigin
		if _clampZone then
			_clampZone.Position = UDim2.fromScale(data.ZoneStart, 0)
		end
	end
	if shouldOpen or decryptOpen then
		if _tacticalPanel then
			_tacticalPanel.Visible = false
		end
		if _rolePanel then
			_rolePanel.Visible = false
		end
		if _debugRolesRow then
			_debugRolesRow.Visible = false
		end
	end

	if _lockpickOverlay ~= nil then
		_lockpickOverlay.Visible = shouldOpen
	end
	if shouldOpen then
		if not wasOpen then
			_enteredDigits = ""
			refreshCodeDisplay()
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
			_clampBtn.Text = "СНЯТЬ ЗАЖИМ"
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
		updateRoute()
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

		if
			not _lockpickVisible
			or not _codeSolved
			or not _clampId
			or _clampCursor == nil
			or Workspace:GetAttribute("Paused")
		then
			return
		end
		_clampCursor.Position =
			UDim2.fromScale(ClampTiming.Center(Workspace:GetServerTimeNow() - _clampOrigin), 0)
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
