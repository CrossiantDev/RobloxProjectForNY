--!strict

local ContextActionService = game:GetService("ContextActionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Layout = require(ReplicatedStorage.Shared.Config.RadioTowerLayout)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local SafeWait = require(ReplicatedStorage.Shared.Util.SafeWait)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Tuning = require(ReplicatedStorage.Shared.Config.RadioTowerTuning)

local AudioController = require(script.Parent.AudioController)

type AntennaInfo = {
	Name: string,
	Title: string,
	ColorHex: string,
	Tuned: boolean,
	HoldLeft: number,
	TuneProgress: number,
	TargetFreq: number,
	ActiveTunerId: number,
}

local RadioTowerMinigameController = {}

local Field = require(script.Parent.Parent.Util.DangerHud).Palette
local PALETTE = {
	Paper = Color3.fromRGB(237, 228, 205),
	DarkWood = Color3.fromRGB(46, 34, 26),
	SovietRed = Color3.fromRGB(179, 38, 30),
	PineGreen = Color3.fromRGB(46, 125, 70),
	BrightGreen = Color3.fromRGB(82, 214, 118),
	Amber = Color3.fromRGB(214, 152, 42),
	EmpCyan = Color3.fromRGB(58, 196, 238),
	EmpBright = Color3.fromRGB(165, 245, 255),
	OverheatOrange = Color3.fromRGB(235, 115, 38),
	Ink = Color3.fromRGB(28, 22, 18),
	CreamText = Color3.fromRGB(244, 236, 214),
	Slate = Color3.fromRGB(54, 62, 72),
	Glass = Field.Glass,
	GlassRaised = Field.GlassRaised,
	Etch = Field.Etch,
	PaleText = Field.Pale,
}

local EMP_ACTION = "RadioTowerTriggerEmp"
local PUMP_ACTION = "RadioTowerPumpBeat"
local TUNE_ACTION = "RadioTowerTune"
local FREQ_SLIDE_SPEED = 6.8 -- МГц в секунду при удержании кнопки

local _trove = Trove.new()
local _initialized = false
local _isActive = false
local _keysBound = false

-- Текущее состояние с сервера
local _phase = "RideMain"
local _zone = "Depot"
local _empPct = 35
local _empOverheat = 0
local _wireCut = false
local _repairSocket: string? = nil
local _repairPrompt: ProximityPrompt? = nil
local _repairInput: InputObject? = nil
local _repairStarted = 0
local _nearCart = false
local _onPump = false
local _blackout = false
local _pressure = 0
local _stinger = false
local _lastAudioPressure: number? = nil
local _lastAudioStinger = false

-- Ритм-качалка
local _beatInterval = Tuning.Pump.BeatInterval
local _beatOrigin = 0
local _goodZone: Frame? = nil
local _perfectZone: Frame? = nil
local _lastPumpTap = 0
local _lastEmpTap = 0
local _coilPhase = 0
local _fadedCart: Instance? = nil
local _fadedParts: { [BasePart]: number } = {}
local _nearLever: BasePart? = nil
local _previousLeverFade = 0

-- Настройка частоты антенны
local _tuningAntennaName: string? = nil
local _tuningAntennaInfo: AntennaInfo? = nil
local _localFreq = 98.0
local _freqHoldDir = 0 -- -1 ниже, +1 выше
local _freqSendAcc = 0
local _lastSentFreq = -1

-- Локальный фонарик в тоннеле, снегопад и цветокоррекция зимнего этапа
local _tunnelLight: SpotLight? = nil
local _snowPart: Part? = nil
local _winterCC: ColorCorrectionEffect? = nil
local _signalPct = 0

-- Ссылки на UI
local _gui: ScreenGui? = nil
local _panel: Frame? = nil
local _phaseLabel: TextLabel? = nil
local _routeFill: Frame? = nil
local _routeLabel: TextLabel? = nil
local _empFill: Frame? = nil
local _empBarLabel: TextLabel? = nil
local _fuseDots: { Frame } = {}
local _statusBadge: TextLabel? = nil
local _pressureLabel: TextLabel? = nil
local _antennaRow: Frame? = nil
local _antennaPills: { TextLabel } = {}

local _empBtn: TextButton? = nil
local _pumpPanel: Frame? = nil
local _beatCursor: Frame? = nil
local _pumpBtn: TextButton? = nil
local _leavePumpBtn: TextButton? = nil
local _pumpGradeLabel: TextLabel? = nil
local _pumpGradeSeq = 0

local _antennaModal: Frame? = nil
local _antTitleLabel: TextLabel? = nil
local _antFreqLabel: TextLabel? = nil
local _antBandFrame: Frame? = nil
local _antNeedleFrame: Frame? = nil
local _antProgFill: Frame? = nil
local _antProgLabel: TextLabel? = nil

local _noticeLabel: TextLabel? = nil
local _noticeSeq = 0
local _noticePending = false

local _briefingModal: Frame? = nil
local _briefingTitle: TextLabel? = nil
local _briefingImg: ImageLabel? = nil
local _briefingPage = 1
local _briefingAutoShown = false

local function addCorner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function addStroke(parent: Instance, color: Color3, thickness: number)
	local s = Instance.new("UIStroke")
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Color = color
	s.Thickness = thickness
	s.Parent = parent
end

local function addTextConstraint(obj: TextLabel | TextButton, minSize: number, maxSize: number)
	local c = Instance.new("UITextSizeConstraint")
	c.MinTextSize = minSize
	c.MaxTextSize = maxSize
	c.Parent = obj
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
	_noticeLabel.BackgroundColor3 = if isAlert then PALETTE.SovietRed else PALETTE.DarkWood
	_noticePending = true
	_noticeLabel.Visible = Players.LocalPlayer.PlayerGui:GetAttribute("CornerQuipVisible") ~= true
	task.delay(4.2, function()
		if _noticeSeq == seq and _noticeLabel ~= nil then
			_noticePending = false
			_noticeLabel.Visible = false
		end
	end)
end

local function showPumpGrade(grade: string)
	if _pumpGradeLabel == nil then
		return
	end
	_pumpGradeSeq += 1
	local seq = _pumpGradeSeq
	if grade == "Perfect" then
		_pumpGradeLabel.Text = if _wireCut or _empPct >= 100
			then "ИДЕАЛЬНО!"
			else "ИДЕАЛЬНО! +ЭМП"
		_pumpGradeLabel.TextColor3 = PALETTE.EmpBright
		AudioController.PlaySfx("RadarBeep", { PlaybackSpeed = 1.35, VolumeScale = 0.65 })
	elseif grade == "Good" then
		_pumpGradeLabel.Text = "ХОРОШО!"
		_pumpGradeLabel.TextColor3 = PALETTE.BrightGreen
		AudioController.PlaySfx("FlashlightClick", { PlaybackSpeed = 1.15, VolumeScale = 0.55 })
	else
		_pumpGradeLabel.Text = "МИМО — ЛОВИ ЦЕНТР"
		_pumpGradeLabel.TextColor3 = Color3.fromRGB(255, 110, 95)
		AudioController.PlaySfx("ShopError", { PlaybackSpeed = 0.9, VolumeScale = 0.4 })
	end
	_pumpGradeLabel.Visible = true
	task.delay(0.75, function()
		if _pumpGradeSeq == seq and _pumpGradeLabel ~= nil then
			_pumpGradeLabel.Visible = false
		end
	end)
end

local function canUseEmp(): boolean
	return _isActive
		and not Workspace:GetAttribute("Paused")
		and _empPct >= 25
		and _empOverheat <= 0
		and not _wireCut
		and (_nearCart or _phase == "FinalAntennas")
		and _tuningAntennaName == nil
end

local function trySendEmp()
	if not canUseEmp() then
		return
	end
	local now = os.clock()
	if now - _lastEmpTap < 0.35 then
		return
	end
	_lastEmpTap = now
	sendAction({ Action = "RadioTower_Emp" })
end

local function availableRepair(): ProximityPrompt?
	if
		not _wireCut
		or not _repairSocket
		or not _nearCart
		or Workspace:GetAttribute("Paused")
		or Players.LocalPlayer:GetAttribute("IsDowned")
		or _tuningAntennaName
	then
		return nil
	end
	local char = Players.LocalPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local stage = Workspace:FindFirstChild("RadioTowerStage")
	local cart = stage and stage:FindFirstChild("RailCart")
	local wire = cart and cart:FindFirstChild(_repairSocket)
	if
		root
		and root:IsA("BasePart")
		and wire
		and wire:IsA("BasePart")
		and (root.Position - wire.Position).Magnitude <= Tuning.Wire.RepairDistance
	then
		local prompt = wire:FindFirstChildOfClass("ProximityPrompt")
		return if prompt and prompt.Enabled then prompt else nil
	end
	return nil
end

local function endRepair()
	local prompt = _repairPrompt
	_repairInput = nil
	_repairPrompt = nil
	if prompt and prompt.Parent then
		prompt:InputHoldEnd()
	end
end

local function beginRepair(input: InputObject)
	if _repairInput then
		return
	end
	local prompt = availableRepair()
	if not prompt then
		return
	end
	_repairInput = input
	_repairPrompt = prompt
	_repairStarted = os.clock()
	prompt:InputHoldBegin()
end

local function canPumpNow(): boolean
	return _isActive
		and not Workspace:GetAttribute("Paused")
		and _onPump
		and _tuningAntennaName == nil
		and _empOverheat <= 0
end

local function trySendPumpBeat()
	if not canPumpNow() then
		return
	end
	local now = os.clock()
	if now - _lastPumpTap < 0.16 then
		return
	end
	_lastPumpTap = now
	sendAction({ Action = "RadioTower_PumpBeat" })

	if _pumpBtn ~= nil then
		_pumpBtn.BackgroundColor3 = PALETTE.EmpBright
		task.delay(0.11, function()
			if _pumpBtn ~= nil then
				_pumpBtn.BackgroundColor3 = PALETTE.PineGreen
			end
		end)
	end
end

local function bindKeys(shouldBind: boolean)
	if shouldBind == _keysBound then
		return
	end
	_keysBound = shouldBind
	if shouldBind then
		ContextActionService:BindAction(EMP_ACTION, function(_name, inputState)
			if inputState == Enum.UserInputState.Begin then
				trySendEmp()
			end
			return Enum.ContextActionResult.Pass
		end, false, Enum.KeyCode.Q, Enum.KeyCode.ButtonR1)

		ContextActionService:BindAction(PUMP_ACTION, function(_name, inputState)
			if inputState == Enum.UserInputState.Begin then
				trySendPumpBeat()
			end
			return Enum.ContextActionResult.Pass
		end, false, Enum.KeyCode.R)

		ContextActionService:BindActionAtPriority(
			TUNE_ACTION,
			function()
				return if _tuningAntennaName
					then Enum.ContextActionResult.Sink
					else Enum.ContextActionResult.Pass
			end,
			false,
			Enum.ContextActionPriority.High.Value,
			Enum.KeyCode.A,
			Enum.KeyCode.D,
			Enum.KeyCode.Left,
			Enum.KeyCode.Right
		)
	else
		ContextActionService:UnbindAction(TUNE_ACTION)
		ContextActionService:UnbindAction(EMP_ACTION)
		ContextActionService:UnbindAction(PUMP_ACTION)
	end
end

local function setTunnelFlashlight(enabled: boolean)
	if not enabled then
		if _tunnelLight ~= nil then
			_tunnelLight:Destroy()
			_tunnelLight = nil
		end
		return
	end
	local char = Players.LocalPlayer.Character
	local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
	if root == nil or not root:IsA("BasePart") then
		return
	end
	if _tunnelLight ~= nil and _tunnelLight.Parent == root then
		_tunnelLight.Enabled = true
		return
	end
	if _tunnelLight ~= nil then
		_tunnelLight:Destroy()
	end
	local light = Instance.new("SpotLight")
	light.Name = "TunnelAutoFlashlight"
	light.Face = Enum.NormalId.Front
	light.Color = Color3.fromRGB(255, 240, 210)
	light.Brightness = 3.2
	light.Range = 50
	light.Angle = 66
	light.Shadows = false
	light.Parent = root
	_tunnelLight = light
end

local function setWinterAtmosphere(active: boolean)
	if not active then
		if _snowPart ~= nil then
			_snowPart:Destroy()
			_snowPart = nil
		end
		if _winterCC ~= nil then
			_winterCC:Destroy()
			_winterCC = nil
		end
		return
	end

	if _winterCC == nil or _winterCC.Parent == nil then
		local cc = Instance.new("ColorCorrectionEffect")
		cc.Name = "RadioTowerWinterCC"
		cc.Brightness = 0.02
		cc.Contrast = 0.14
		cc.Saturation = 0.08
		cc.TintColor = Color3.fromRGB(224, 238, 255)
		cc.Parent = Lighting
		_winterCC = cc
	end

	if _snowPart == nil or _snowPart.Parent == nil then
		local p = Instance.new("Part")
		p.Name = "RadioTowerSnowEmitter"
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Transparency = 1
		p.Size = Vector3.new(90, 2, 90)
		p.Parent = Workspace

		local emitter = Instance.new("ParticleEmitter")
		emitter.Name = "Snowflakes"
		emitter.Color = ColorSequence.new(Color3.fromRGB(235, 244, 255))
		emitter.LightEmission = 0.35
		emitter.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.22),
			NumberSequenceKeypoint.new(0.8, 0.26),
			NumberSequenceKeypoint.new(1, 0),
		})
		emitter.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.35),
			NumberSequenceKeypoint.new(0.85, 0.25),
			NumberSequenceKeypoint.new(1, 1),
		})
		emitter.Lifetime = NumberRange.new(3.5, 5.5)
		emitter.Rate = 55
		emitter.Speed = NumberRange.new(10, 18)
		emitter.Acceleration = Vector3.new(4, -3, -2)
		emitter.EmissionDirection = Enum.NormalId.Bottom
		emitter.SpreadAngle = Vector2.new(18, 18)
		emitter.Parent = p
		_snowPart = p
	end
end
local function playEmpBlastVfx(
	origin: Vector3,
	groundCenter: Vector3,
	radius: number,
	hitTargets: { Vector3 },
	tierName: string
)
	local folder = Instance.new("Folder")
	folder.Name = "EmpBlastVFX"
	folder.Parent = Workspace

	local scaleMul = if tierName == "Full" then 1.2 else if tierName == "Mid" then 1.0 else 0.72
	local primaryColor = if tierName == "Full" then PALETTE.EmpBright else PALETTE.EmpCyan

	-- 1. Расширяющаяся плазменная сфера
	local sphere = Instance.new("Part")
	sphere.Shape = Enum.PartType.Ball
	sphere.Anchored = true
	sphere.CanCollide = false
	sphere.CanQuery = false
	sphere.CanTouch = false
	sphere.CastShadow = false
	sphere.Material = Enum.Material.Neon
	sphere.Color = primaryColor
	sphere.Transparency = 0.25
	sphere.Size = Vector3.new(3, 3, 3)
	sphere.Position = origin
	sphere.Parent = folder

	TweenService:Create(
		sphere,
		TweenInfo.new(0.55 * scaleMul, Enum.EasingStyle.Exponential, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(radius * 2, radius * 2, radius * 2),
			Transparency = 1,
		}
	):Play()

	-- 2. Ядро вспышки + динамический свет
	local flashCore = Instance.new("Part")
	flashCore.Shape = Enum.PartType.Ball
	flashCore.Anchored = true
	flashCore.CanCollide = false
	flashCore.CanQuery = false
	flashCore.CanTouch = false
	flashCore.CastShadow = false
	flashCore.Material = Enum.Material.Neon
	flashCore.Color = PALETTE.EmpBright
	flashCore.Transparency = 0.05
	flashCore.Size = Vector3.new(5 * scaleMul, 5 * scaleMul, 5 * scaleMul)
	flashCore.Position = origin
	flashCore.Parent = folder

	local light = Instance.new("PointLight")
	light.Color = PALETTE.EmpBright
	light.Range = radius * 1.4
	light.Brightness = 7 * scaleMul
	light.Shadows = false
	light.Parent = flashCore

	TweenService:Create(
		flashCore,
		TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Size = Vector3.new(11 * scaleMul, 11 * scaleMul, 11 * scaleMul), Transparency = 1 }
	):Play()
	TweenService:Create(
		light,
		TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Brightness = 0 }
	):Play()

	-- 3. Ударные кольца по земле
	local rings = if tierName == "Weak"
		then { { delay = 0, color = PALETTE.EmpCyan, dur = 0.45, thick = 0.35 } }
		else {
			{ delay = 0, color = PALETTE.EmpBright, dur = 0.55, thick = 0.45 },
			{ delay = 0.08, color = PALETTE.EmpCyan, dur = 0.72, thick = 0.3 },
		}
	for idx, spec in ipairs(rings) do
		task.delay(spec.delay, function()
			if folder.Parent == nil then
				return
			end
			local ring = Instance.new("Part")
			ring.Name = "ShockRing_" .. idx
			ring.Shape = Enum.PartType.Cylinder
			ring.Anchored = true
			ring.CanCollide = false
			ring.CanQuery = false
			ring.CanTouch = false
			ring.CastShadow = false
			ring.Material = Enum.Material.Neon
			ring.Color = spec.color
			ring.Transparency = 0.15
			ring.Size = Vector3.new(spec.thick, 4, 4)
			ring.CFrame = CFrame.new(groundCenter) * CFrame.Angles(0, 0, math.rad(90))
			ring.Parent = folder

			TweenService:Create(
				ring,
				TweenInfo.new(spec.dur, Enum.EasingStyle.Exponential, Enum.EasingDirection.Out),
				{
					Size = Vector3.new(spec.thick * 0.5, radius * 2.1, radius * 2.1),
					Transparency = 1,
				}
			):Play()
		end)
	end

	-- 4. Искры от катушки
	local sparks = Instance.new("ParticleEmitter")
	sparks.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
		ColorSequenceKeypoint.new(0.35, PALETTE.EmpBright),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(35, 115, 235)),
	})
	sparks.LightEmission = 1
	sparks.Size = NumberSequence.new(0.85, 0.05)
	sparks.Lifetime = NumberRange.new(0.35, 0.75)
	sparks.Speed = NumberRange.new(26, 54)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Drag = 3.5
	sparks.Rate = 0
	sparks.Parent = flashCore
	sparks:Emit(math.floor(45 * scaleMul))

	-- 5. Дуги молний к поражённым монстрам
	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.zero
	a0.Parent = flashCore
	for _, targetPos in ipairs(hitTargets) do
		local endPart = Instance.new("Part")
		endPart.Anchored = true
		endPart.CanCollide = false
		endPart.CanQuery = false
		endPart.CanTouch = false
		endPart.Transparency = 1
		endPart.Size = Vector3.new(1, 1, 1)
		endPart.Position = targetPos
		endPart.Parent = folder

		local a1 = Instance.new("Attachment")
		a1.Parent = endPart

		local beam = Instance.new("Beam")
		beam.Attachment0 = a0
		beam.Attachment1 = a1
		beam.Color = ColorSequence.new(PALETTE.EmpBright, PALETTE.EmpCyan)
		beam.LightEmission = 1
		beam.Width0 = 0.85 * scaleMul
		beam.Width1 = 1.5 * scaleMul
		beam.Segments = 10
		beam.CurveSize0 = math.random(-5, 5)
		beam.CurveSize1 = math.random(-5, 5)
		beam.FaceCamera = true
		beam.Parent = folder

		task.delay(0.36, function()
			if beam.Parent ~= nil then
				beam.Enabled = false
			end
		end)
	end

	-- 6. Мягкая тряска камеры рядом с разрядом
	local cam = Workspace.CurrentCamera
	local char = Players.LocalPlayer.Character
	local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
	if cam ~= nil and root ~= nil and root:IsA("BasePart") then
		if (root.Position - groundCenter).Magnitude <= radius + 24 then
			local startAt = os.clock()
			local conn: RBXScriptConnection? = nil
			conn = RunService.RenderStepped:Connect(function()
				local elapsed = os.clock() - startAt
				if elapsed >= 0.42 then
					if conn ~= nil then
						conn:Disconnect()
					end
					return
				end
				local mag = (1 - elapsed / 0.42) * 0.55 * scaleMul
				cam.CFrame = cam.CFrame
					* CFrame.new((math.random() - 0.5) * mag, (math.random() - 0.5) * mag, 0)
			end)
		end
	end

	task.delay(1.1, function()
		if folder.Parent ~= nil then
			folder:Destroy()
		end
	end)
end

local function updateAntennaModalVisuals()
	if _antennaModal == nil then
		return
	end
	local info = _tuningAntennaInfo
	local visible = _isActive and _tuningAntennaName ~= nil and info ~= nil
	_antennaModal.Visible = visible
	if not visible or info == nil then
		return
	end

	local freqMin = Tuning.Final.FreqMin
	local freqSpan = math.max(1, Tuning.Final.FreqMax - freqMin)
	local bandW = Tuning.Final.BandWidth

	if _antTitleLabel ~= nil then
		_antTitleLabel.Text = "Антенна • " .. info.Title
		local ok, col = pcall(Color3.fromHex, info.ColorHex)
		if ok and typeof(col) == "Color3" then
			_antTitleLabel.BackgroundColor3 = col
			_antTitleLabel.TextColor3 = PALETTE.Ink
		end
	end

	if _antBandFrame ~= nil then
		local centerFrac = math.clamp((info.TargetFreq - freqMin) / freqSpan, 0, 1)
		local widthFrac = math.clamp(bandW / freqSpan, 0.05, 0.4)
		_antBandFrame.Position = UDim2.fromScale(centerFrac, 0.5)
		_antBandFrame.Size = UDim2.fromScale(widthFrac, 0.86)
	end

	local inBand = math.abs(_localFreq - info.TargetFreq) <= bandW * 0.5
	if _antNeedleFrame ~= nil then
		local needleFrac = math.clamp((_localFreq - freqMin) / freqSpan, 0, 1)
		_antNeedleFrame.Position = UDim2.fromScale(needleFrac, 0.5)
		_antNeedleFrame.BackgroundColor3 = if inBand then PALETTE.BrightGreen else PALETTE.Amber
	end

	if _antFreqLabel ~= nil then
		_antFreqLabel.Text = string.format(
			"ЧАСТОТА: %.1f МГц  |  ВОЛНА: %.1f МГц%s",
			_localFreq,
			info.TargetFreq,
			if inBand then "  [ЗАХВАТ!]" else ""
		)
		_antFreqLabel.TextColor3 = if inBand then PALETTE.PineGreen else PALETTE.Ink
	end

	if _antProgFill ~= nil and _antProgLabel ~= nil then
		_antProgFill.Size = UDim2.fromScale(math.clamp(info.TuneProgress / 100, 0, 1), 1)
		_antProgFill.BackgroundColor3 = if info.Tuned or inBand
			then PALETTE.PineGreen
			else PALETTE.Amber
		_antProgLabel.Text = string.format("СИНХРОНИЗАЦИЯ: %d%%", info.TuneProgress)
	end
end

local function buildGui(playerGui: PlayerGui)
	local existing = playerGui:FindFirstChild("RadioTowerMinigameUI")
	if existing ~= nil then
		existing:Destroy()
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

	-- 1. Верхняя левая панель статуса (масштабная, не пересекается с джойстиком)
	local panel = Instance.new("Frame")
	panel.Name = "RadioTowerPanel"
	panel.Visible = false
	panel.Position = UDim2.fromScale(0.015, 0.21)
	panel.Size = UDim2.fromScale(0.31, 0.34)
	panel.BackgroundColor3 = PALETTE.Glass
	panel.BackgroundTransparency = 0.12
	panel.BorderSizePixel = 0
	panel.Parent = gui
	addCorner(panel, 3)
	addStroke(panel, PALETTE.Etch, 1)
	_panel = panel

	local phaseLbl = Instance.new("TextLabel")
	phaseLbl.Name = "PhaseLabel"
	phaseLbl.Position = UDim2.fromScale(0.035, 0.04)
	phaseLbl.Size = UDim2.fromScale(0.93, 0.18)
	phaseLbl.BackgroundColor3 = PALETTE.GlassRaised
	phaseLbl.Font = Enum.Font.Code
	phaseLbl.TextScaled = true
	phaseLbl.TextColor3 = PALETTE.Amber
	phaseLbl.Text = "ДЕПО • КАЧАЙТЕ ДРЕЗИНУ"
	phaseLbl.Parent = panel
	addCorner(phaseLbl, 3)
	addTextConstraint(phaseLbl, 9, 15)
	_phaseLabel = phaseLbl

	local helpBtn = Instance.new("TextButton")
	helpBtn.Name = "BriefingButton"
	helpBtn.Position = UDim2.new(1, 6, 0, 0)
	helpBtn.Size = UDim2.fromOffset(48, 48)
	helpBtn.BackgroundColor3 = PALETTE.SovietRed
	helpBtn.Font = Enum.Font.GothamBlack
	helpBtn.TextScaled = true
	helpBtn.Modal = true
	helpBtn.TextColor3 = PALETTE.CreamText
	helpBtn.Text = "?"
	helpBtn.Parent = panel
	addCorner(helpBtn, 6)
	addTextConstraint(helpBtn, 10, 16)

	_trove:Connect(helpBtn.Activated, function()
		if _briefingModal ~= nil then
			_briefingModal.Visible = not _briefingModal.Visible
		end
	end)

	-- Шкала маршрута / сигнала
	local routeTrack = Instance.new("Frame")
	routeTrack.Name = "RouteTrack"
	routeTrack.Position = UDim2.fromScale(0.035, 0.25)
	routeTrack.Size = UDim2.fromScale(0.93, 0.16)
	routeTrack.BackgroundColor3 = PALETTE.GlassRaised
	routeTrack.BorderSizePixel = 0
	routeTrack.Parent = panel
	addCorner(routeTrack, 6)

	local routeFill = Instance.new("Frame")
	routeFill.Name = "RouteFill"
	routeFill.Size = UDim2.fromScale(0, 1)
	routeFill.BackgroundColor3 = PALETTE.PineGreen
	routeFill.BorderSizePixel = 0
	routeFill.Parent = routeTrack
	addCorner(routeFill, 6)
	_routeFill = routeFill

	local routeLbl = Instance.new("TextLabel")
	routeLbl.Name = "RouteLabel"
	routeLbl.Size = UDim2.fromScale(1, 1)
	routeLbl.ZIndex = 3
	routeLbl.BackgroundTransparency = 1
	routeLbl.Font = Enum.Font.GothamBold
	routeLbl.TextScaled = true
	routeLbl.TextColor3 = PALETTE.CreamText
	routeLbl.TextStrokeTransparency = 0.25
	routeLbl.Text = "ПУТЬ: 0%"
	routeLbl.Parent = routeTrack
	addTextConstraint(routeLbl, 9, 14)
	_routeLabel = routeLbl

	-- Шкала ЭМП с отметками 25% и 60%
	local empTrack = Instance.new("Frame")
	empTrack.Name = "EmpTrack"
	empTrack.Position = UDim2.fromScale(0.035, 0.44)
	empTrack.Size = UDim2.fromScale(0.93, 0.16)
	empTrack.BackgroundColor3 = Color3.fromRGB(44, 52, 62)
	empTrack.BorderSizePixel = 0
	empTrack.Parent = panel
	addCorner(empTrack, 6)

	local empFill = Instance.new("Frame")
	empFill.Name = "EmpFill"
	empFill.Size = UDim2.fromScale(0.35, 1)
	empFill.BackgroundColor3 = PALETTE.EmpCyan
	empFill.BorderSizePixel = 0
	empFill.Parent = empTrack
	addCorner(empFill, 6)
	_empFill = empFill

	for _, tierX in ipairs({ 0.25, 0.60 }) do
		local mark = Instance.new("Frame")
		mark.Position = UDim2.fromScale(tierX, 0)
		mark.Size = UDim2.fromScale(0.012, 1)
		mark.BackgroundColor3 = PALETTE.Paper
		mark.BackgroundTransparency = 0.35
		mark.BorderSizePixel = 0
		mark.ZIndex = 2
		mark.Parent = empTrack
	end

	local empLbl = Instance.new("TextLabel")
	empLbl.Name = "EmpLabel"
	empLbl.Size = UDim2.fromScale(1, 1)
	empLbl.ZIndex = 3
	empLbl.BackgroundTransparency = 1
	empLbl.Font = Enum.Font.GothamBold
	empLbl.TextScaled = true
	empLbl.TextColor3 = PALETTE.CreamText
	empLbl.TextStrokeTransparency = 0.2
	empLbl.Text = "ЭМП: 35%"
	empLbl.Parent = empTrack
	addTextConstraint(empLbl, 9, 14)
	_empBarLabel = empLbl

	-- Строка предохранителей + статус-бейдж
	local fuseRow = Instance.new("Frame")
	fuseRow.Name = "FuseRow"
	fuseRow.Position = UDim2.fromScale(0.035, 0.63)
	fuseRow.Size = UDim2.fromScale(0.93, 0.15)
	fuseRow.BackgroundTransparency = 1
	fuseRow.Parent = panel

	table.clear(_fuseDots)
	for i = 1, Tuning.Fuse.Slots do
		local dot = Instance.new("Frame")
		dot.Name = "Fuse_" .. i
		dot.Position = UDim2.fromScale((i - 1) * 0.125, 0.08)
		dot.Size = UDim2.fromScale(0.105, 0.84)
		dot.BackgroundColor3 = PALETTE.EmpCyan
		dot.BorderSizePixel = 0
		dot.Parent = fuseRow
		addCorner(dot, 5)
		addStroke(dot, PALETTE.DarkWood, 1.5)

		local dl = Instance.new("TextLabel")
		dl.Size = UDim2.fromScale(1, 1)
		dl.BackgroundTransparency = 1
		dl.Font = Enum.Font.GothamBold
		dl.TextScaled = true
		dl.TextColor3 = PALETTE.Ink
		dl.Text = "П" .. i
		dl.Parent = dot
		addTextConstraint(dl, 8, 12)
		table.insert(_fuseDots, dot)
	end

	local statusBadge = Instance.new("TextLabel")
	statusBadge.Name = "StatusBadge"
	statusBadge.Position = UDim2.fromScale(0.40, 0.06)
	statusBadge.Size = UDim2.fromScale(0.60, 0.88)
	statusBadge.BackgroundColor3 = PALETTE.GlassRaised
	statusBadge.Font = Enum.Font.GothamBold
	statusBadge.TextScaled = true
	statusBadge.TextColor3 = PALETTE.PaleText
	statusBadge.Text = "ПРЕДОХРАНИТЕЛИ: 2/3"
	statusBadge.Parent = fuseRow
	addCorner(statusBadge, 3)
	addTextConstraint(statusBadge, 8, 13)
	_statusBadge = statusBadge

	-- Строка давления и угроз
	local pressLbl = Instance.new("TextLabel")
	pressLbl.Name = "PressureLabel"
	pressLbl.Position = UDim2.fromScale(0.035, 0.81)
	pressLbl.Size = UDim2.fromScale(0.93, 0.15)
	pressLbl.BackgroundColor3 = Color3.fromRGB(220, 208, 182)
	pressLbl.Font = Enum.Font.GothamBold
	pressLbl.TextScaled = true
	pressLbl.TextColor3 = PALETTE.Ink
	pressLbl.Text = "ДАВЛЕНИЕ: ТИХО | Угроз: 0"
	pressLbl.Parent = panel
	addCorner(pressLbl, 6)
	addTextConstraint(pressLbl, 8, 13)
	_pressureLabel = pressLbl

	-- Ряд 3 антенн (виден только в финале под основной панелью)
	local antRow = Instance.new("Frame")
	antRow.Name = "AntennaStatusRow"
	antRow.Visible = false
	antRow.Position = UDim2.fromScale(0.015, 0.565)
	antRow.Size = UDim2.fromScale(0.31, 0.085)
	antRow.BackgroundColor3 = PALETTE.DarkWood
	antRow.BorderSizePixel = 0
	antRow.Parent = gui
	addCorner(antRow, 8)
	addStroke(antRow, PALETTE.Paper, 1.5)
	_antennaRow = antRow

	table.clear(_antennaPills)
	for i = 1, 3 do
		local pill = Instance.new("TextLabel")
		pill.Name = "AntPill_" .. i
		pill.Position = UDim2.fromScale(0.02 + (i - 1) * 0.325, 0.12)
		pill.Size = UDim2.fromScale(0.31, 0.76)
		pill.BackgroundColor3 = PALETTE.Slate
		pill.Font = Enum.Font.GothamBold
		pill.TextScaled = true
		pill.TextColor3 = PALETTE.CreamText
		pill.Text = "А" .. i .. ": 0%"
		pill.Parent = antRow
		addCorner(pill, 6)
		addTextConstraint(pill, 8, 13)
		table.insert(_antennaPills, pill)
	end

	-- 2. Сенсорная кнопка ЭМП-разряда справа выше кнопки прыжка
	local empBtn = Instance.new("TextButton")
	empBtn.Name = "EmpButton"
	empBtn.Visible = false
	empBtn.ZIndex = 30
	empBtn.Position = UDim2.fromScale(0.765, 0.35)
	empBtn.Size = UDim2.fromScale(0.215, 0.175)
	local empBounds = Instance.new("UISizeConstraint")
	empBounds.MinSize = Vector2.new(0, 48)
	empBounds.MaxSize = Vector2.new(320, 78)
	empBounds.Parent = empBtn
	empBtn.BackgroundColor3 = PALETTE.EmpCyan
	empBtn.Font = Enum.Font.GothamBold
	empBtn.TextScaled = true
	empBtn.TextColor3 = PALETTE.Ink
	empBtn.Text = "ЭМП (Q)"
	empBtn.Parent = gui
	addCorner(empBtn, 10)
	addStroke(empBtn, PALETTE.Paper, 2)
	addTextConstraint(empBtn, 10, 16)
	_empBtn = empBtn

	_trove:Connect(empBtn.InputBegan, function(input: InputObject)
		if
			input.UserInputType ~= Enum.UserInputType.Touch
			and input.UserInputType ~= Enum.UserInputType.MouseButton1
		then
			return
		end
		if _wireCut then
			beginRepair(input)
		else
			trySendEmp()
		end
	end)
	_trove:Connect(UserInputService.InputEnded, function(input: InputObject)
		if input == _repairInput then
			endRepair()
		end
	end)
	_trove:Connect(UserInputService.WindowFocusReleased, endRepair)
	_trove:Connect(Workspace:GetAttributeChangedSignal("Paused"), function()
		if Workspace:GetAttribute("Paused") then
			endRepair()
			_freqHoldDir = 0
		end
	end)

	-- 3. Нижняя панель ритм-качалки (между джойстиком и прыжком)
	local pumpPanel = Instance.new("Frame")
	pumpPanel.Name = "PumpPanel"
	pumpPanel.Visible = false
	pumpPanel.ZIndex = 24
	pumpPanel.AnchorPoint = Vector2.new(0.5, 1)
	pumpPanel.Position = UDim2.fromScale(0.50, 0.985)
	pumpPanel.Size = UDim2.fromScale(0.42, 0.31)
	local pumpBounds = Instance.new("UISizeConstraint")
	pumpBounds.MinSize = Vector2.new(245, 86)
	pumpBounds.MaxSize = Vector2.new(620, 140)
	pumpBounds.Parent = pumpPanel
	pumpPanel.BackgroundColor3 = PALETTE.DarkWood
	pumpPanel.BackgroundTransparency = 0.08
	pumpPanel.BorderSizePixel = 0
	pumpPanel.Parent = gui
	addCorner(pumpPanel, 12)
	addStroke(pumpPanel, PALETTE.Paper, 2)
	_pumpPanel = pumpPanel

	local gradeLbl = Instance.new("TextLabel")
	gradeLbl.Name = "PumpGradeLabel"
	gradeLbl.Visible = false
	gradeLbl.AnchorPoint = Vector2.new(0.5, 1)
	gradeLbl.Position = UDim2.fromScale(0.5, -0.06)
	gradeLbl.Size = UDim2.fromScale(0.9, 0.24)
	gradeLbl.BackgroundTransparency = 1
	gradeLbl.Font = Enum.Font.GothamBlack
	gradeLbl.TextScaled = true
	gradeLbl.TextStrokeTransparency = 0.25
	gradeLbl.TextColor3 = PALETTE.EmpBright
	gradeLbl.Text = "ИДЕАЛЬНО!"
	gradeLbl.Parent = pumpPanel
	addTextConstraint(gradeLbl, 11, 20)
	_pumpGradeLabel = gradeLbl

	local beatTrack = Instance.new("Frame")
	beatTrack.Name = "BeatTrack"
	beatTrack.Position = UDim2.fromScale(0.04, 0.07)
	beatTrack.Size = UDim2.fromScale(0.92, 0.21)
	beatTrack.BackgroundColor3 = Color3.fromRGB(30, 34, 42)
	beatTrack.BorderSizePixel = 0
	beatTrack.Parent = pumpPanel
	addCorner(beatTrack, 7)
	addStroke(beatTrack, PALETTE.Slate, 1.5)

	-- Зелёная зона GOOD по центру
	local goodZone = Instance.new("Frame")
	goodZone.Name = "GoodZone"
	goodZone.AnchorPoint = Vector2.new(0.5, 0.5)
	goodZone.Position = UDim2.fromScale(0.5, 0.5)
	_goodZone = goodZone
	goodZone.BackgroundColor3 = PALETTE.PineGreen
	goodZone.BackgroundTransparency = 0.25
	goodZone.BorderSizePixel = 0
	goodZone.Parent = beatTrack
	addCorner(goodZone, 5)

	-- Яркая центральная зона PERFECT
	local perfZone = Instance.new("Frame")
	perfZone.Name = "PerfectZone"
	perfZone.AnchorPoint = Vector2.new(0.5, 0.5)
	perfZone.Position = UDim2.fromScale(0.5, 0.5)
	_perfectZone = perfZone
	perfZone.BackgroundColor3 = PALETTE.EmpCyan
	perfZone.BackgroundTransparency = 0.15
	perfZone.BorderSizePixel = 0
	perfZone.ZIndex = 2
	perfZone.Parent = beatTrack
	addCorner(perfZone, 4)

	-- Бегунок такта
	local beatCursor = Instance.new("Frame")
	beatCursor.Name = "BeatCursor"
	beatCursor.AnchorPoint = Vector2.new(0.5, 0.5)
	beatCursor.Position = UDim2.fromScale(0.5, 0.5)
	beatCursor.Size = UDim2.fromScale(0.04, 1.15)
	beatCursor.BackgroundColor3 = PALETTE.Paper
	beatCursor.BorderSizePixel = 0
	beatCursor.ZIndex = 4
	beatCursor.Parent = beatTrack
	addCorner(beatCursor, 3)
	addStroke(beatCursor, PALETTE.Ink, 1.5)
	_beatCursor = beatCursor

	-- Крупная сенсорная кнопка КАЧАТЬ В ТАКТ
	local pumpBtn = Instance.new("TextButton")
	pumpBtn.Name = "PumpTapButton"
	pumpBtn.Position = UDim2.fromScale(0.04, 0.36)
	pumpBtn.Size = UDim2.fromScale(0.66, 0.57)
	pumpBtn.BackgroundColor3 = PALETTE.PineGreen
	pumpBtn.Font = Enum.Font.GothamBlack
	pumpBtn.TextScaled = true
	pumpBtn.TextColor3 = PALETTE.CreamText
	pumpBtn.Text = "КАЧАТЬ В ТАКТ (R)"
	pumpBtn.Parent = pumpPanel
	addCorner(pumpBtn, 10)
	addStroke(pumpBtn, PALETTE.Paper, 2)
	addTextConstraint(pumpBtn, 11, 20)
	_pumpBtn = pumpBtn

	_trove:Connect(pumpBtn.InputBegan, function(input: InputObject)
		if
			input.UserInputType == Enum.UserInputType.Touch
			or input.UserInputType == Enum.UserInputType.MouseButton1
		then
			trySendPumpBeat()
		end
	end)
	_trove:Connect(pumpBtn.Activated, function(input: InputObject)
		if input.KeyCode == Enum.KeyCode.ButtonA then
			trySendPumpBeat()
		end
	end)

	local leavePumpBtn = Instance.new("TextButton")
	leavePumpBtn.Name = "LeavePumpButton"
	leavePumpBtn.Position = UDim2.fromScale(0.73, 0.36)
	leavePumpBtn.Size = UDim2.fromScale(0.23, 0.57)
	leavePumpBtn.BackgroundColor3 = PALETTE.SovietRed
	leavePumpBtn.Font = Enum.Font.GothamBold
	leavePumpBtn.TextScaled = true
	leavePumpBtn.TextColor3 = PALETTE.CreamText
	leavePumpBtn.Text = "СЛЕЗТЬ"
	leavePumpBtn.Parent = pumpPanel
	addCorner(leavePumpBtn, 10)
	addStroke(leavePumpBtn, PALETTE.Paper, 1.5)
	addTextConstraint(leavePumpBtn, 9, 15)
	_leavePumpBtn = leavePumpBtn

	_trove:Connect(leavePumpBtn.Activated, function()
		sendAction({ Action = "RadioTower_LeavePump" })
	end)

	-- 4. Модальное окно настройки частоты антенны (Финал)
	local antModal = Instance.new("Frame")
	antModal.Name = "AntennaModal"
	antModal.Visible = false
	antModal.ZIndex = 40
	antModal.AnchorPoint = Vector2.new(0.5, 0.5)
	antModal.Position = UDim2.fromScale(0.5, 0.59)
	antModal.Size = UDim2.fromScale(0.61, 0.70)
	antModal.Active = true
	local antBounds = Instance.new("UISizeConstraint")
	antBounds.MinSize = Vector2.new(0, 196)
	antBounds.MaxSize = Vector2.new(720, 330)
	antBounds.Parent = antModal
	antModal.BackgroundColor3 = PALETTE.Paper
	antModal.BorderSizePixel = 0
	antModal.Parent = gui
	addCorner(antModal, 14)
	addStroke(antModal, PALETTE.DarkWood, 3)
	_antennaModal = antModal

	local antTitle = Instance.new("TextLabel")
	antTitle.Name = "AntTitle"
	antTitle.Position = UDim2.fromScale(0.04, 0.05)
	antTitle.Size = UDim2.fromScale(0.70, 0.15)
	antTitle.BackgroundColor3 = PALETTE.SovietRed
	antTitle.Font = Enum.Font.Code
	antTitle.TextScaled = true
	antTitle.TextColor3 = PALETTE.CreamText
	antTitle.Text = "НАСТРОЙКА АНТЕННЫ"
	antTitle.Parent = antModal
	addCorner(antTitle, 8)
	addTextConstraint(antTitle, 11, 20)
	_antTitleLabel = antTitle

	local antClose = Instance.new("TextButton")
	antClose.Name = "AntClose"
	antClose.Position = UDim2.fromScale(0.765, 0.05)
	antClose.Size = UDim2.fromScale(0.195, 0.25)
	antClose.BackgroundColor3 = PALETTE.DarkWood
	antClose.Font = Enum.Font.GothamBold
	antClose.TextScaled = true
	antClose.Modal = true
	antClose.TextColor3 = PALETTE.CreamText
	antClose.Text = "ОТОЙТИ"
	antClose.Parent = antModal
	addCorner(antClose, 8)
	addTextConstraint(antClose, 9, 16)

	_trove:Connect(antClose.Activated, function()
		_freqHoldDir = 0
		sendAction({ Action = "RadioTower_LeaveAntenna" })
	end)

	local antFreqLbl = Instance.new("TextLabel")
	antFreqLbl.Name = "AntFreqLabel"
	antFreqLbl.Position = UDim2.fromScale(0.04, 0.21)
	antFreqLbl.Size = UDim2.fromScale(0.70, 0.11)
	antFreqLbl.BackgroundTransparency = 1
	antFreqLbl.Font = Enum.Font.GothamBold
	antFreqLbl.TextScaled = true
	antFreqLbl.TextColor3 = PALETTE.Ink
	antFreqLbl.Text = "ЧАСТОТА: 98.0 МГц"
	antFreqLbl.Parent = antModal
	addTextConstraint(antFreqLbl, 11, 19)
	_antFreqLabel = antFreqLbl

	-- Шкала радиочастоты 88..108 МГц
	local dialTrack = Instance.new("Frame")
	dialTrack.Name = "DialTrack"
	dialTrack.Position = UDim2.fromScale(0.04, 0.36)
	dialTrack.Size = UDim2.fromScale(0.92, 0.14)
	dialTrack.BackgroundColor3 = Color3.fromRGB(32, 38, 46)
	dialTrack.BorderSizePixel = 0
	dialTrack.Parent = antModal
	addCorner(dialTrack, 8)
	addStroke(dialTrack, PALETTE.DarkWood, 2)

	local antBand = Instance.new("Frame")
	antBand.Name = "TargetBand"
	antBand.AnchorPoint = Vector2.new(0.5, 0.5)
	antBand.Position = UDim2.fromScale(0.5, 0.5)
	antBand.Size = UDim2.fromScale(0.10, 0.86)
	antBand.BackgroundColor3 = PALETTE.EmpCyan
	antBand.BackgroundTransparency = 0.25
	antBand.BorderSizePixel = 0
	antBand.Parent = dialTrack
	addCorner(antBand, 5)
	_antBandFrame = antBand

	local antNeedle = Instance.new("Frame")
	antNeedle.Name = "PlayerNeedle"
	antNeedle.AnchorPoint = Vector2.new(0.5, 0.5)
	antNeedle.Position = UDim2.fromScale(0.5, 0.5)
	antNeedle.Size = UDim2.fromScale(0.025, 1.15)
	antNeedle.BackgroundColor3 = PALETTE.Amber
	antNeedle.BorderSizePixel = 0
	antNeedle.ZIndex = 4
	antNeedle.Parent = dialTrack
	addCorner(antNeedle, 3)
	addStroke(antNeedle, PALETTE.Paper, 1.5)
	_antNeedleFrame = antNeedle

	-- Прогресс захвата волны
	local progTrack = Instance.new("Frame")
	progTrack.Name = "AntProgTrack"
	progTrack.Position = UDim2.fromScale(0.04, 0.54)
	progTrack.Size = UDim2.fromScale(0.92, 0.115)
	progTrack.BackgroundColor3 = Color3.fromRGB(64, 54, 46)
	progTrack.BorderSizePixel = 0
	progTrack.Parent = antModal
	addCorner(progTrack, 6)

	local progFill = Instance.new("Frame")
	progFill.Name = "AntProgFill"
	progFill.Size = UDim2.fromScale(0, 1)
	progFill.BackgroundColor3 = PALETTE.PineGreen
	progFill.BorderSizePixel = 0
	progFill.Parent = progTrack
	addCorner(progFill, 6)
	_antProgFill = progFill

	local progLbl = Instance.new("TextLabel")
	progLbl.Name = "AntProgLabel"
	progLbl.Size = UDim2.fromScale(1, 1)
	progLbl.ZIndex = 2
	progLbl.BackgroundTransparency = 1
	progLbl.Font = Enum.Font.GothamBold
	progLbl.TextScaled = true
	progLbl.TextColor3 = PALETTE.CreamText
	progLbl.Text = "СИНХРОНИЗАЦИЯ: 0%"
	progLbl.Parent = progTrack
	addTextConstraint(progLbl, 10, 16)
	_antProgLabel = progLbl

	-- Две крупные сенсорные кнопки удержания частоты
	local leftBtn = Instance.new("TextButton")
	leftBtn.Name = "FreqDownButton"
	leftBtn.Position = UDim2.fromScale(0.04, 0.70)
	leftBtn.Size = UDim2.fromScale(0.44, 0.25)
	leftBtn.BackgroundColor3 = PALETTE.DarkWood
	leftBtn.Font = Enum.Font.GothamBlack
	leftBtn.TextScaled = true
	leftBtn.Modal = true
	leftBtn.TextColor3 = PALETTE.CreamText
	leftBtn.Text = if UserInputService.PreferredInput == Enum.PreferredInput.Touch
		then "◀ НИЖЕ"
		else "◀ НИЖЕ (A)"
	leftBtn.Parent = antModal
	addCorner(leftBtn, 10)
	addStroke(leftBtn, PALETTE.Amber, 2)
	addTextConstraint(leftBtn, 11, 20)

	local rightBtn = Instance.new("TextButton")
	rightBtn.Name = "FreqUpButton"
	rightBtn.Position = UDim2.fromScale(0.52, 0.70)
	rightBtn.Size = UDim2.fromScale(0.44, 0.25)
	rightBtn.BackgroundColor3 = PALETTE.DarkWood
	rightBtn.Font = Enum.Font.GothamBlack
	rightBtn.TextScaled = true
	rightBtn.Modal = true
	rightBtn.TextColor3 = PALETTE.CreamText
	rightBtn.Text = if UserInputService.PreferredInput == Enum.PreferredInput.Touch
		then "ВЫШЕ ▶"
		else "ВЫШЕ (D) ▶"
	rightBtn.Parent = antModal
	addCorner(rightBtn, 10)
	addStroke(rightBtn, PALETTE.Amber, 2)
	addTextConstraint(rightBtn, 11, 20)

	local function wireHold(btn: TextButton, dir: number)
		_trove:Connect(btn.MouseButton1Down, function()
			_freqHoldDir = dir
		end)
		_trove:Connect(btn.MouseButton1Up, function()
			if _freqHoldDir == dir then
				_freqHoldDir = 0
			end
		end)
		_trove:Connect(btn.MouseLeave, function()
			if _freqHoldDir == dir then
				_freqHoldDir = 0
			end
		end)
		_trove:Connect(btn.InputBegan, function(inp: InputObject)
			if inp.UserInputType == Enum.UserInputType.Touch then
				_freqHoldDir = dir
			end
		end)
		_trove:Connect(btn.InputEnded, function(inp: InputObject)
			if inp.UserInputType == Enum.UserInputType.Touch and _freqHoldDir == dir then
				_freqHoldDir = 0
			end
		end)
	end
	wireHold(leftBtn, -1)
	wireHold(rightBtn, 1)

	-- 5. Баннер уведомлений сверху по центру (не конфликтует с панелью качалки внизу)
	local notice = Instance.new("TextLabel")
	notice.Name = "RadioNotice"
	notice.Visible = false
	notice.ZIndex = 35
	notice.AnchorPoint = Vector2.new(0.5, 0)
	notice.Position = UDim2.fromScale(0.525, 0.018)
	notice.Size = UDim2.fromScale(0.50, 0.15)
	notice.BackgroundColor3 = PALETTE.DarkWood
	notice.Font = Enum.Font.GothamBold
	notice.TextScaled = true
	notice.TextWrapped = true
	notice.TextColor3 = PALETTE.CreamText
	notice.Text = ""
	notice.Parent = gui
	addCorner(notice, 8)
	addStroke(notice, PALETTE.Paper, 1.5)
	addTextConstraint(notice, 9, 16)
	local noticePad = Instance.new("UIPadding")
	noticePad.PaddingLeft = UDim.new(0, 10)
	noticePad.PaddingRight = UDim.new(0, 10)
	noticePad.PaddingTop = UDim.new(0, 4)
	noticePad.PaddingBottom = UDim.new(0, 4)
	noticePad.Parent = notice
	_noticeLabel = notice

	-- 6. Листаемая памятка с 3 плакатами правил перед стартом и по кнопке «?»
	local briefingGui = Instance.new("ScreenGui")
	briefingGui.Name = "RadioTowerBriefingUI"
	briefingGui.ResetOnSpawn = false
	briefingGui.ScreenInsets = gui.ScreenInsets
	briefingGui.DisplayOrder = 36
	briefingGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	briefingGui.Parent = playerGui
	_trove:Add(briefingGui)
	local bModal = Instance.new("Frame")
	bModal.Active = true
	bModal.Name = "BriefingModal"
	bModal.Visible = false
	bModal.ZIndex = 50
	bModal.AnchorPoint = Vector2.new(0.5, 0.5)
	bModal.Position = UDim2.fromScale(0.5, 0.5)
	bModal.Size = UDim2.fromScale(0.76, 0.80)
	bModal.BackgroundColor3 = PALETTE.Paper
	bModal.BorderSizePixel = 0
	bModal.Parent = briefingGui
	addCorner(bModal, 14)
	addStroke(bModal, PALETTE.DarkWood, 3)
	_briefingModal = bModal

	local bTitle = Instance.new("TextLabel")
	bTitle.Name = "BriefingTitle"
	bTitle.Position = UDim2.fromScale(0.025, 0.03)
	bTitle.Size = UDim2.fromScale(0.95, 0.10)
	bTitle.BackgroundColor3 = PALETTE.SovietRed
	bTitle.Font = Enum.Font.Code
	bTitle.TextScaled = true
	bTitle.TextColor3 = PALETTE.CreamText
	bTitle.Text = "1/3 • Дрезина, предохранители и ЭМП"
	bTitle.Parent = bModal
	addCorner(bTitle, 8)
	addTextConstraint(bTitle, 11, 20)
	_briefingTitle = bTitle

	local bImg = Instance.new("ImageLabel")
	bImg.Name = "BriefingImage"
	bImg.Position = UDim2.fromScale(0.025, 0.15)
	bImg.Size = UDim2.new(0.95, 0, 0.85, -64)
	bImg.BackgroundColor3 = PALETTE.DarkWood
	bImg.ScaleType = Enum.ScaleType.Fit
	bImg.Image = if Layout.BriefingPosters[1] ~= nil then Layout.BriefingPosters[1].ImageId else ""
	bImg.Parent = bModal
	addCorner(bImg, 8)
	addStroke(bImg, PALETTE.DarkWood, 2)
	_briefingImg = bImg

	local function refreshBriefingPage()
		local total = #Layout.BriefingPosters
		if total == 0 then
			return
		end
		_briefingPage = ((_briefingPage - 1) % total) + 1
		local poster = Layout.BriefingPosters[_briefingPage]
		if _briefingTitle ~= nil then
			_briefingTitle.Text = poster.Title
		end
		if _briefingImg ~= nil then
			_briefingImg.Image = poster.ImageId
		end
	end

	local prevBtn = Instance.new("TextButton")
	prevBtn.Name = "PrevPoster"
	prevBtn.Position = UDim2.new(0.025, 0, 1, -55)
	prevBtn.Size = UDim2.new(0.24, 0, 0, 48)
	prevBtn.BackgroundColor3 = PALETTE.DarkWood
	prevBtn.Font = Enum.Font.GothamBold
	prevBtn.TextScaled = true
	prevBtn.Modal = true
	prevBtn.TextColor3 = PALETTE.CreamText
	prevBtn.Text = "◀ НАЗАД"
	prevBtn.Parent = bModal
	addCorner(prevBtn, 8)
	addTextConstraint(prevBtn, 10, 17)
	_trove:Connect(prevBtn.Activated, function()
		_briefingPage -= 1
		refreshBriefingPage()
	end)

	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "CloseBriefing"
	closeBtn.Position = UDim2.new(0.285, 0, 1, -55)
	closeBtn.Size = UDim2.new(0.43, 0, 0, 48)
	closeBtn.BackgroundColor3 = PALETTE.PineGreen
	closeBtn.Font = Enum.Font.GothamBlack
	closeBtn.TextScaled = true
	closeBtn.Modal = true
	closeBtn.TextColor3 = PALETTE.CreamText
	closeBtn.Text = "ПОНЯТНО, В ДЕЛО!"
	closeBtn.Parent = bModal
	addCorner(closeBtn, 8)
	addStroke(closeBtn, PALETTE.DarkWood, 2)
	addTextConstraint(closeBtn, 11, 18)
	_trove:Connect(closeBtn.Activated, function()
		bModal.Visible = false
	end)

	local nextBtn = Instance.new("TextButton")
	nextBtn.Name = "NextPoster"
	nextBtn.Position = UDim2.new(0.735, 0, 1, -55)
	nextBtn.Size = UDim2.new(0.24, 0, 0, 48)
	nextBtn.BackgroundColor3 = PALETTE.DarkWood
	nextBtn.Font = Enum.Font.GothamBold
	nextBtn.TextScaled = true
	nextBtn.Modal = true
	nextBtn.TextColor3 = PALETTE.CreamText
	nextBtn.Text = "ДАЛЕЕ ▶"
	nextBtn.Parent = bModal
	addCorner(nextBtn, 8)
	addTextConstraint(nextBtn, 10, 17)
	_trove:Connect(nextBtn.Activated, function()
		_briefingPage += 1
		refreshBriefingPage()
	end)
end

local function updatePhaseBanner(
	phase: string,
	zone: string,
	gateLeft: number,
	switchLeft: number,
	switchBranch: string,
	rubbleLeft: number,
	stowaway: boolean,
	antennasTuned: number
)
	if _phaseLabel == nil then
		return
	end
	if phase == "RideMain" then
		if zone == "Tunnel" then
			_phaseLabel.Text = "ТОННЕЛЬ • СМОТРИ НА СМОТРИТЕЛЯ!"
			_phaseLabel.BackgroundColor3 = PALETTE.SovietRed
			_phaseLabel.TextColor3 = PALETTE.CreamText
		else
			local area = if zone == "Depot" then "ДЕПО" else "НАСЫПЬ"
			_phaseLabel.Text = area
				.. (
					if _onPump
						then " • КАЧАЙТЕ В ТАКТ"
						else " • ЗАЙМИТЕ РЫЧАГ"
				)
			_phaseLabel.BackgroundColor3 = PALETTE.GlassRaised
			_phaseLabel.TextColor3 = PALETTE.Amber
		end
	elseif phase == "WaitTunnelBreaker" then
		_phaseLabel.Text = "ТОННЕЛЬ • ПРЕДОХРАНИТЕЛЬ В ЩИТОК!"
		_phaseLabel.BackgroundColor3 = PALETTE.Amber
		_phaseLabel.TextColor3 = PALETTE.Ink
	elseif phase == "OpenTunnelGate" then
		_phaseLabel.Text =
			string.format("ВОРОТА ТОННЕЛЯ • %dс — ДЕРЖИСЬ!", gateLeft)
		_phaseLabel.BackgroundColor3 = PALETTE.SovietRed
		_phaseLabel.TextColor3 = PALETTE.CreamText
	elseif phase == "WaitSwitch" then
		local branchText = if switchBranch == "Short"
			then "МОСТ (КОРОТКО)"
			else "ДАЧИ (ТИШЕ)"
		_phaseLabel.Text = string.format("СТРЕЛКА (%dс): %s", switchLeft, branchText)
		_phaseLabel.BackgroundColor3 = PALETTE.Amber
		_phaseLabel.TextColor3 = PALETTE.Ink
	elseif phase == "RideBranch" then
		if switchBranch == "Short" then
			_phaseLabel.Text = "МОСТ • ЗАСАДА ИЗ ОВРАГА!"
			_phaseLabel.BackgroundColor3 = PALETTE.SovietRed
			_phaseLabel.TextColor3 = PALETTE.CreamText
		else
			_phaseLabel.Text = "ДАЧИ • ПОПОЛНИ ПРЕДОХРАНИТЕЛИ"
			_phaseLabel.BackgroundColor3 = PALETTE.GlassRaised
			_phaseLabel.TextColor3 = PALETTE.Amber
		end
	elseif phase == "WaitRubble" then
		_phaseLabel.Text = string.format(
			"ЗАВАЛ (%d) • РАЗБЕРИ ИЛИ ПОЛНЫЙ ЭМП!",
			rubbleLeft
		)
		_phaseLabel.BackgroundColor3 = PALETTE.SovietRed
		_phaseLabel.TextColor3 = PALETTE.CreamText
	elseif phase == "RideClimb" then
		if stowaway then
			_phaseLabel.Text = "ПОДЪЁМ • СБРОСЬ БЕЗБИЛЕТНИКА!"
			_phaseLabel.BackgroundColor3 = PALETTE.SovietRed
			_phaseLabel.TextColor3 = PALETTE.CreamText
		else
			_phaseLabel.Text = "ПОДЪЁМ К ПЛАТО РАДИОВЫШКИ"
			_phaseLabel.BackgroundColor3 = PALETTE.GlassRaised
			_phaseLabel.TextColor3 = PALETTE.Amber
		end
	else
		_phaseLabel.Text = string.format(
			"ФИНАЛ • АНТЕННЫ %d/3 — ДЕРЖИ ВОЛНУ!",
			antennasTuned
		)
		_phaseLabel.BackgroundColor3 = if antennasTuned >= 3
			then PALETTE.PineGreen
			else PALETTE.SovietRed
		_phaseLabel.TextColor3 = PALETTE.CreamText
	end
end

-- The opposite handle fills the viewport at low camera angles. Keep the
-- working handle visible, and use a small dead band while the bars swing.
local function updateLeverFade(cart: Instance?)
	local camera = Workspace.CurrentCamera
	local selected: BasePart? = nil
	if _onPump and camera and cart then
		for _, name in { "PumpHandle_Front", "PumpHandle_Back" } do
			local mesh = cart:FindFirstChild(name .. "_Mesh")
			local part = if mesh
				then mesh:FindFirstChildWhichIsA("BasePart", true)
				else cart:FindFirstChild(name)
			if part and part:IsA("BasePart") then
				local limit = if part == _nearLever then 4.5 else 4
				if (camera.CFrame.Position - part.Position).Magnitude < limit then
					selected = part
					break
				end
			end
		end
	end
	if selected == _nearLever then
		return
	end
	if _nearLever and _nearLever.Parent then
		_nearLever.LocalTransparencyModifier = _previousLeverFade
	end
	_nearLever = selected
	if selected then
		_previousLeverFade = selected.LocalTransparencyModifier
		selected.LocalTransparencyModifier = 1
	end
end

-- Hide only the six coil pieces between this camera and its character.
-- Never change server transparency, collisions or another rider's view.
local function fadeCoil(cart: Instance?)
	if cart == _fadedCart then
		return
	end
	for part, previous in pairs(_fadedParts) do
		if part.Parent then
			part.LocalTransparencyModifier = previous
		end
	end
	table.clear(_fadedParts)
	_fadedCart = cart
	if cart then
		for _, name in ipairs({
			"CoilBase",
			"CoilMast",
			"CoilRing_1",
			"CoilRing_2",
			"CoilRing_3",
			"EmpEmitter",
		}) do
			local part = cart:FindFirstChild(name)
			if part and part:IsA("BasePart") then
				_fadedParts[part] = part.LocalTransparencyModifier
				part.LocalTransparencyModifier = 1
			end
		end
	end
end

local function coilBlocksView(emitter: BasePart): boolean
	local camera = Workspace.CurrentCamera
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not (_nearCart or _onPump) or not camera or not root or not root:IsA("BasePart") then
		return false
	end
	local eye = camera.CFrame.Position
	local target = root.Position + Vector3.new(0, 1.4, 0)
	local ray = (target - eye) * Vector3.new(1, 0, 1)
	local alpha = (emitter.Position - eye):Dot(ray) / math.max(0.01, ray:Dot(ray))
	if alpha < -0.15 or alpha > 1 then
		return false
	end
	local closest = eye:Lerp(target, math.max(0, alpha)) - emitter.Position
	return closest.Y < 2.2 and closest.Y > -7 and closest.X ^ 2 + closest.Z ^ 2 < 2.8 ^ 2
end

local function applyState(data: { [string]: any })
	-- Специальные событийные пакеты без полного снапшота
	if data.Kind == "PumpFeedback" then
		if typeof(data.EmpCharge) == "number" then
			_empPct = data.EmpCharge
		end
		if typeof(data.Grade) == "string" then
			showPumpGrade(data.Grade)
		end
		return
	end

	if data.Kind == "StingerLead" then
		_stinger = true
		AudioController.SetRadioTowerMix(_pressure, true)
		AudioController.PlaySfx("StaticGlitch", { VolumeScale = 0.85 })
		showNotice("ПОМЕХИ В ЭФИРЕ — ИДЁТ ШТУРМОВАЯ ВОЛНА!", true)
	end

	if data.Kind == "EmpBlast" then
		local origin = data.Origin
		local center = data.GroundCenter
		local radius = if typeof(data.Radius) == "number" then data.Radius else 32
		local hits = if typeof(data.HitTargets) == "table" then data.HitTargets else {}
		local tierName = if typeof(data.EmpTier) == "string" then data.EmpTier else "Mid"
		if typeof(origin) == "Vector3" and typeof(center) == "Vector3" then
			playEmpBlastVfx(origin, center, radius, hits, tierName)
			local vol = if tierName == "Full" then 1.1 else if tierName == "Mid" then 0.95 else 0.7
			AudioController.PlaySfx("EmpBlast", { Position = origin, VolumeScale = vol })
		end
	end

	if data.Result == "Victory" then
		AudioController.PlaySfx("Victory")
	elseif data.Result == "Defeat" then
		AudioController.PlaySfx("Defeat")
	end

	local active = data.Active == true
	_isActive = active
	bindKeys(active)
	setWinterAtmosphere(active)

	if active and not _briefingAutoShown and data.Phase == "RideMain" and data.Zone == "Depot" then
		_briefingAutoShown = true
		_briefingPage = 1
		if _briefingTitle ~= nil and Layout.BriefingPosters[1] ~= nil then
			_briefingTitle.Text = Layout.BriefingPosters[1].Title
		end
		if _briefingImg ~= nil and Layout.BriefingPosters[1] ~= nil then
			_briefingImg.Image = Layout.BriefingPosters[1].ImageId
		end
		if _briefingModal ~= nil then
			_briefingModal.Visible = true
		end
	end

	if _panel ~= nil then
		_panel.Visible = active
	end

	if typeof(data.Notice) == "string" and data.Notice ~= "" then
		local isAlert = data.Result == "Defeat"
			or string.find(data.Notice, "пала") ~= nil
			or string.find(data.Notice, "перекусил") ~= nil
			or string.find(data.Notice, "Безбилетник") ~= nil
			or string.find(data.Notice, "сбита") ~= nil
		showNotice(data.Notice, isAlert)
	end

	if not active then
		fadeCoil(nil)
		updateLeverFade(nil)
		_empPct = 0
		_empOverheat = 0
		_wireCut = false
		_repairSocket = nil
		endRepair()
		_nearCart = false
		_onPump = false
		_tuningAntennaName = nil
		_tuningAntennaInfo = nil
		_freqHoldDir = 0
		_briefingAutoShown = false
		if _briefingModal ~= nil then
			_briefingModal.Visible = false
		end
		if _blackout then
			_blackout = false
			setTunnelFlashlight(false)
		end
		if _lastAudioPressure ~= nil then
			_lastAudioPressure = nil
			_lastAudioStinger = false
			AudioController.SetRadioTowerMix(nil, false)
		end
		if _empBtn ~= nil then
			_empBtn.Visible = false
		end
		if _pumpPanel ~= nil then
			_pumpPanel.Visible = false
		end
		if _antennaRow ~= nil then
			_antennaRow.Visible = false
		end
		if _antennaModal ~= nil then
			_antennaModal.Visible = false
		end
		return
	end

	-- Распаковываем снапшот состояния
	local phase = if typeof(data.Phase) == "string" then data.Phase else _phase
	local zone = if typeof(data.Zone) == "string" then data.Zone else _zone
	local routePct = if typeof(data.RouteProgress) == "number" then data.RouteProgress else 0
	local cartSpeed = if typeof(data.CartSpeed) == "number" then data.CartSpeed else 0
	local fuses = if typeof(data.Fuses) == "number" then data.Fuses else 0
	local maxFuses = if typeof(data.MaxFuses) == "number" then data.MaxFuses else Tuning.Fuse.Slots
	local empPct = if typeof(data.EmpCharge) == "number" then data.EmpCharge else _empPct
	local empOverheat = if typeof(data.EmpOverheat) == "number" then data.EmpOverheat else 0
	local wireCut = data.WireCut == true
	local stowaway = data.Stowaway == true
	local blackout = data.Blackout == true
	local pressure = if typeof(data.Pressure) == "number" then data.Pressure else _pressure
	local stinger = data.Stinger == true
	local gateLeft = if typeof(data.TunnelGateLeft) == "number" then data.TunnelGateLeft else 0
	local switchLeft = if typeof(data.SwitchLeft) == "number" then data.SwitchLeft else 0
	local switchBranch = if typeof(data.SwitchBranch) == "string" then data.SwitchBranch else "Long"
	local rubbleLeft = if typeof(data.RubbleLeft) == "number" then data.RubbleLeft else 0
	local signalPct = if typeof(data.SignalProgress) == "number" then data.SignalProgress else 0
	local antennasTuned = if typeof(data.AntennasTuned) == "number" then data.AntennasTuned else 0
	local hordeAlive = if typeof(data.HordeAlive) == "number" then data.HordeAlive else 0
	local carryingFuse = data.CarryingFuse == true

	if typeof(data.BeatInterval) == "number" and data.BeatInterval > 0.1 then
		_beatInterval = data.BeatInterval
	end
	if typeof(data.BeatOrigin) == "number" then
		_beatOrigin = data.BeatOrigin
	end
	if _goodZone and _perfectZone then
		_goodZone.Size = UDim2.fromScale(
			math.min(1, 2 * (data.GoodWindow or Tuning.Pump.GoodWindow) / _beatInterval),
			0.85
		)
		_perfectZone.Size = UDim2.fromScale(
			math.min(1, 2 * (data.PerfectWindow or Tuning.Pump.PerfectWindow) / _beatInterval),
			0.92
		)
	end

	_phase = phase
	_zone = zone
	_empPct = empPct
	_empOverheat = empOverheat
	_wireCut = wireCut
	_repairSocket = if typeof(data.RepairSocket) == "string" then data.RepairSocket else nil
	if _repairPrompt and availableRepair() ~= _repairPrompt then
		endRepair()
	end
	_nearCart = data.NearCart == true
	_onPump = data.OnPump == true
	_pressure = pressure
	_stinger = stinger
	_signalPct = signalPct

	-- Фонарик тоннеля
	if blackout ~= _blackout then
		_blackout = blackout
		setTunnelFlashlight(blackout)
		AudioController.PlaySfx("FlashlightClick", { VolumeScale = 0.85 })
	end

	-- Адаптивная музыка по давлению (0..3) и стингеру
	if _lastAudioPressure ~= pressure or _lastAudioStinger ~= stinger then
		_lastAudioPressure = pressure
		_lastAudioStinger = stinger
		AudioController.SetRadioTowerMix(pressure, stinger)
	end

	-- Верхний баннер фазы
	updatePhaseBanner(
		phase,
		zone,
		gateLeft,
		switchLeft,
		switchBranch,
		rubbleLeft,
		stowaway,
		antennasTuned
	)

	-- Шкала маршрута или сигнала вышки
	if _routeFill ~= nil and _routeLabel ~= nil then
		if phase == "FinalAntennas" then
			_routeFill.Size = UDim2.fromScale(math.clamp(signalPct / 100, 0, 1), 1)
			_routeFill.BackgroundColor3 = if antennasTuned >= 3
				then PALETTE.EmpCyan
				else PALETTE.Amber
			_routeLabel.Text = string.format("СИГНАЛ ВЫШКИ: %d%%", signalPct)
		else
			_routeFill.Size = UDim2.fromScale(math.clamp(routePct / 100, 0, 1), 1)
			_routeFill.BackgroundColor3 = if cartSpeed > 0.5
				then PALETTE.PineGreen
				else PALETTE.Amber
			_routeLabel.Text = string.format("ПУТЬ: %d%%  (%.1f ст/с)", routePct, cartSpeed)
		end
	end

	-- Шкала ЭМП
	if _empFill ~= nil and _empBarLabel ~= nil then
		_empFill.Size = UDim2.fromScale(math.clamp(empPct / 100, 0, 1), 1)
		if wireCut then
			_empFill.BackgroundColor3 = PALETTE.SovietRed
			_empBarLabel.Text = "ПРОВОД ПЕРЕКУШЕН!"
		elseif empOverheat > 0 then
			_empFill.BackgroundColor3 = PALETTE.OverheatOrange
			_empBarLabel.Text = string.format("ПЕРЕГРЕВ КАТУШКИ: %dс", empOverheat)
		elseif empPct >= 100 then
			_empFill.BackgroundColor3 = PALETTE.EmpBright
			_empBarLabel.Text = "ЭМП 100% • ПОЛНЫЙ РАЗРЯД!"
		elseif empPct >= 60 then
			_empFill.BackgroundColor3 = PALETTE.EmpCyan
			_empBarLabel.Text = string.format("ЭМП %d%% • СРЕДНИЙ", empPct)
		elseif empPct >= 25 then
			_empFill.BackgroundColor3 = Color3.fromRGB(68, 155, 190)
			_empBarLabel.Text = string.format("ЭМП %d%% • СЛАБЫЙ", empPct)
		else
			_empFill.BackgroundColor3 = PALETTE.Slate
			_empBarLabel.Text = string.format("ЗАРЯД ЭМП: %d%%", empPct)
		end
	end

	-- Индикаторы предохранителей и статусы
	for idx, dot in ipairs(_fuseDots) do
		dot.BackgroundColor3 = if idx <= fuses then PALETTE.EmpCyan else Color3.fromRGB(70, 74, 82)
	end
	if _statusBadge ~= nil then
		if wireCut then
			_statusBadge.Text = "НУЖЕН РЕМОНТ"
			_statusBadge.BackgroundColor3 = PALETTE.SovietRed
			_statusBadge.TextColor3 = PALETTE.CreamText
		elseif stowaway then
			_statusBadge.Text = "БЕЗБИЛЕТНИК!"
			_statusBadge.BackgroundColor3 = PALETTE.SovietRed
			_statusBadge.TextColor3 = PALETTE.CreamText
		elseif carryingFuse then
			_statusBadge.Text = "НЕСУ ПРЕДОХР."
			_statusBadge.BackgroundColor3 = PALETTE.EmpBright
			_statusBadge.TextColor3 = PALETTE.Ink
		elseif fuses <= 0 then
			_statusBadge.Text = "НЕТ ПРЕДОХРАНИТЕЛЕЙ"
			_statusBadge.BackgroundColor3 = PALETTE.Amber
			_statusBadge.TextColor3 = PALETTE.Ink
		else
			_statusBadge.Text =
				string.format("ПРЕДОХРАНИТЕЛИ: %d/%d", fuses, maxFuses)
			_statusBadge.BackgroundColor3 = PALETTE.GlassRaised
			_statusBadge.TextColor3 = PALETTE.PaleText
		end
	end

	-- Давление волн и угроз
	if _pressureLabel ~= nil then
		local pressText = if stinger
			then "ШУМ ЭФИРА..."
			elseif pressure <= 0 then "ТИХО"
			elseif pressure == 1 then "НАТИСК"
			elseif pressure == 2 then "ШТУРМ"
			else "ПИК ВОЛНЫ!"
		_pressureLabel.Text = string.format("ЭФИР: %s | Угроз: %d", pressText, hordeAlive)
		if stinger or pressure >= 3 then
			_pressureLabel.BackgroundColor3 = Color3.fromRGB(238, 175, 165)
		elseif pressure == 2 then
			_pressureLabel.BackgroundColor3 = Color3.fromRGB(240, 214, 162)
		else
			_pressureLabel.BackgroundColor3 = Color3.fromRGB(212, 226, 204)
		end
	end

	-- Статус 3 антенн и модальное окно настройки
	local prevTuning = _tuningAntennaName
	_tuningAntennaName = if typeof(data.TuningAntenna) == "string" then data.TuningAntenna else nil
	_tuningAntennaInfo = nil

	local antennasList = if typeof(data.Antennas) == "table"
		then data.Antennas :: { AntennaInfo }
		else {}
	if _antennaRow ~= nil then
		_antennaRow.Visible = phase == "FinalAntennas" and #antennasList > 0
		for idx, pill in ipairs(_antennaPills) do
			local ant = antennasList[idx]
			if ant ~= nil then
				pill.TextColor3 = PALETTE.CreamText
				if ant.Tuned then
					pill.Text = string.format("А%d: ОК %dс", idx, ant.HoldLeft)
					pill.BackgroundColor3 = PALETTE.PineGreen
				elseif
					ant.ActiveTunerId ~= 0 and ant.ActiveTunerId ~= Players.LocalPlayer.UserId
				then
					pill.Text = string.format("А%d · занята", idx)
					pill.BackgroundColor3 = PALETTE.Slate
				else
					pill.Text = string.format("А%d: %d%%", idx, ant.TuneProgress)
					pill.TextColor3 = PALETTE.Ink
					local ok, col = pcall(Color3.fromHex, ant.ColorHex)
					pill.BackgroundColor3 = if ok and typeof(col) == "Color3"
						then col
						else PALETTE.Slate
				end
				if ant.Name == _tuningAntennaName then
					_tuningAntennaInfo = ant
				end
			end
		end
	end

	if
		_tuningAntennaName ~= nil
		and _tuningAntennaName ~= prevTuning
		and _tuningAntennaInfo ~= nil
	then
		_localFreq = math.clamp(
			_tuningAntennaInfo.TargetFreq - 3.0,
			Tuning.Final.FreqMin,
			Tuning.Final.FreqMax
		)
		_lastSentFreq = -1
		_freqHoldDir = 0
	elseif _tuningAntennaName == nil then
		_freqHoldDir = 0
	end
	updateAntennaModalVisuals()
	if _panel then
		_panel.Visible = _tuningAntennaName == nil
	end
	if _antennaRow then
		_antennaRow.Visible = _antennaRow.Visible and _tuningAntennaName == nil
	end

	-- Видимость нижней панели качалки: ТОЛЬКО когда игрок встал на рычаг!
	if _pumpPanel ~= nil then
		local showPump = _onPump and _tuningAntennaName == nil
		_pumpPanel.Visible = showPump
		if _leavePumpBtn ~= nil then
			_leavePumpBtn.Visible = true
		end
		if _pumpBtn ~= nil then
			if empOverheat > 0 then
				_pumpBtn.BackgroundColor3 = PALETTE.OverheatOrange
				_pumpBtn.Text = string.format("ПЕРЕГРЕВ (%dс)", empOverheat)
			else
				_pumpBtn.BackgroundColor3 = PALETTE.PineGreen
				_pumpBtn.Text = if UserInputService.PreferredInput == Enum.PreferredInput.Touch
					then "КАЧАТЬ В ТАКТ"
					else "КАЧАТЬ В ТАКТ (R)"
			end
		end
	end

	-- Видимость и подпись кнопки ЭМП
	if _empBtn ~= nil then
		local showEmp = (_nearCart or phase == "FinalAntennas") and _tuningAntennaName == nil
		_empBtn.Visible = showEmp
		if wireCut then
			_empBtn.BackgroundColor3 = PALETTE.SovietRed
			_empBtn.TextColor3 = PALETTE.CreamText
			if _repairPrompt then
				local progress =
					math.clamp((os.clock() - _repairStarted) / Tuning.Wire.RepairHold, 0, 1)
				_empBtn.Text = string.format("РЕМОНТ %d%%", math.floor(progress * 100))
			elseif availableRepair() then
				_empBtn.Text = if UserInputService.PreferredInput == Enum.PreferredInput.Touch
					then "ЗАЖМИ • РЕМОНТ"
					else "РЕМОНТ • УДЕРЖИВАЙ T"
			else
				_empBtn.Text = "ПОДОЙДИ К ИСКРАМ"
			end
		elseif empOverheat > 0 then
			_empBtn.BackgroundColor3 = PALETTE.OverheatOrange
			_empBtn.TextColor3 = PALETTE.CreamText
			_empBtn.Text = string.format("ПЕРЕГРЕВ %dс", empOverheat)
		elseif empPct >= 100 then
			_empBtn.BackgroundColor3 = PALETTE.EmpBright
			_empBtn.TextColor3 = PALETTE.Ink
			_empBtn.Text = if UserInputService.PreferredInput == Enum.PreferredInput.Touch
				then "ПОЛНЫЙ ЭМП!"
				else "ПОЛНЫЙ ЭМП! (Q)"
		elseif empPct >= 60 then
			_empBtn.BackgroundColor3 = PALETTE.EmpCyan
			_empBtn.TextColor3 = PALETTE.Ink
			_empBtn.Text = string.format("СРЕДНИЙ ЭМП %d%%", empPct)
		elseif empPct >= 25 then
			_empBtn.BackgroundColor3 = Color3.fromRGB(75, 165, 200)
			_empBtn.TextColor3 = PALETTE.CreamText
			_empBtn.Text = string.format("СЛАБЫЙ ЭМП %d%%", empPct)
		else
			_empBtn.BackgroundColor3 = PALETTE.Slate
			_empBtn.TextColor3 = PALETTE.CreamText
			_empBtn.Text = string.format("ЭМП %d%%", empPct)
		end
	end
end

local function onRenderStep(dt: number)
	if not _isActive or Workspace:GetAttribute("Paused") then
		return
	end

	-- Server time keeps the cursor independent of frame rate and packet arrival.
	if _beatCursor and _pumpPanel and _pumpPanel.Visible then
		local elapsed = Workspace:GetServerTimeNow() - _beatOrigin
		_beatCursor.Position = UDim2.fromScale((elapsed / _beatInterval + 0.5) % 1, 0.5)
	end

	-- 2. Плавный сдвиг частоты антенны при удержании кнопки или клавиш A/D
	if _tuningAntennaName ~= nil and _tuningAntennaInfo ~= nil then
		local dir = _freqHoldDir
		if dir == 0 and not UserInputService:GetFocusedTextBox() then
			if
				UserInputService:IsKeyDown(Enum.KeyCode.A)
				or UserInputService:IsKeyDown(Enum.KeyCode.Left)
			then
				dir = -1
			elseif
				UserInputService:IsKeyDown(Enum.KeyCode.D)
				or UserInputService:IsKeyDown(Enum.KeyCode.Right)
			then
				dir = 1
			end
		end

		if dir ~= 0 then
			_localFreq = math.clamp(
				_localFreq + dir * FREQ_SLIDE_SPEED * dt,
				Tuning.Final.FreqMin,
				Tuning.Final.FreqMax
			)
			updateAntennaModalVisuals()
		end

		_freqSendAcc += dt
		if _freqSendAcc >= 0.10 then
			_freqSendAcc = 0
			local rounded = math.floor(_localFreq * 10 + 0.5) / 10
			if rounded ~= _lastSentFreq then
				_lastSentFreq = rounded
				sendAction({ Action = "RadioTower_AntennaFreq", Freq = rounded })
			end
		end
	end

	-- 3. Следование эмиттера снегопада над игроком (выключаем внутри тоннеля)
	if _snowPart ~= nil and _snowPart.Parent ~= nil then
		local char = Players.LocalPlayer.Character
		local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
		if root ~= nil and root:IsA("BasePart") then
			_snowPart.CFrame = CFrame.new(root.Position + Vector3.new(0, 32, 0))
		end
		local emitter = _snowPart:FindFirstChildOfClass("ParticleEmitter")
		if emitter ~= nil then
			emitter.Enabled = _zone ~= "Tunnel"
		end
	end

	-- 4. Анимация дуг молний катушки Тесла и маяка вышки на RadioTowerStage
	local stage = Workspace:FindFirstChild("RadioTowerStage")
	local cart = if stage ~= nil then stage:FindFirstChild("RailCart") else nil
	local emp = if cart ~= nil then cart:FindFirstChild("EmpEmitter") else nil
	updateLeverFade(cart)
	if emp ~= nil and emp:IsA("BasePart") then
		local blocked = coilBlocksView(emp)
		fadeCoil(if blocked then cart else nil)
		local chargeFrac = math.clamp(_empPct / 100, 0, 1)
		local isFull = _empPct >= 100
		local speed = if isFull then 5.2 else 1.8 + chargeFrac * 2.4
		_coilPhase = (_coilPhase + dt * speed) % (math.pi * 20)

		for idx = 1, 3 do
			local ringAtt = emp:FindFirstChild("TeslaRingAtt_" .. idx)
			if ringAtt ~= nil and ringAtt:IsA("Attachment") then
				local ang = _coilPhase + (idx - 1) * ((math.pi * 2) / 3)
				local yWave = -2.0 + math.sin(_coilPhase * 1.7 + idx * 2.1) * 0.65
				local rad = 1.35 + math.cos(_coilPhase * 2.3 + idx) * 0.16
				ringAtt.Position = Vector3.new(math.cos(ang) * rad, yWave, math.sin(ang) * rad)
			end

			local arc = emp:FindFirstChild("TeslaArc_" .. idx)
			if arc ~= nil and arc:IsA("Beam") then
				arc.Enabled = not blocked and not _wireCut and _empPct >= 25
				if arc.Enabled then
					local crackle = math.sin(_coilPhase * 4.5 + idx * 1.9)
					arc.CurveSize0 = 1.35 * crackle
					arc.CurveSize1 = -1.35 * math.cos(_coilPhase * 3.8 + idx)
				end
			end
		end

		local light = emp:FindFirstChildOfClass("PointLight")
		if light ~= nil then
			local baseB = if isFull then 1.4 else 0.45 + chargeFrac * 0.7
			local pulse = if isFull then math.sin(_coilPhase * 2.5) * 0.24 else 0.05
			light.Brightness = math.max(0.3, baseB + pulse)
		end
	elseif _fadedCart then
		fadeCoil(nil)
	end

	-- Маяк на Радиовышке разгорается по мере роста сигнала
	local towerFolder = if stage ~= nil then stage:FindFirstChild("Tower") else nil
	local beacon = if towerFolder ~= nil then towerFolder:FindFirstChild("TowerBeaconCore") else nil
	if beacon ~= nil and beacon:IsA("BasePart") then
		local skyBeam = beacon:FindFirstChild("SkySignalBeam")
		if skyBeam ~= nil and skyBeam:IsA("Beam") then
			skyBeam.Enabled = _phase == "FinalAntennas" and _signalPct > 0
			local w = 1.2 + (_signalPct / 100) * 5.0
			skyBeam.Width0 = w
			skyBeam.Width1 = w * 1.8
		end
	end
end

function RadioTowerMinigameController.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function RadioTowerMinigameController.Start()
	local localPlayer = Players.LocalPlayer
	local playerGui = SafeWait.WaitForChildWarn(localPlayer, "PlayerGui")
	if playerGui == nil or not playerGui:IsA("PlayerGui") then
		return
	end

	buildGui(playerGui)
	_trove:Connect(playerGui:GetAttributeChangedSignal("CornerQuipVisible"), function()
		if _noticeLabel then
			_noticeLabel.Visible = _noticePending
				and playerGui:GetAttribute("CornerQuipVisible") ~= true
		end
	end)

	local evt = RemoteNames.GetEvent(RemoteNames.Events.RadioTowerStateChanged)
	if evt ~= nil then
		_trove:Connect(evt.OnClientEvent, function(payload: unknown)
			if typeof(payload) == "table" then
				applyState(payload :: { [string]: any })
			end
		end)
	end

	_trove:Connect(localPlayer.CharacterAdded, function()
		if _blackout and _isActive then
			task.delay(0.3, function()
				if _blackout and _isActive then
					setTunnelFlashlight(true)
				end
			end)
		end
	end)

	_trove:Connect(RunService.RenderStepped, onRenderStep)

	_trove:Add(function()
		endRepair()
		fadeCoil(nil)
		updateLeverFade(nil)
		bindKeys(false)
		setTunnelFlashlight(false)
		setWinterAtmosphere(false)
		AudioController.SetRadioTowerMix(nil, false)
	end)
end

function RadioTowerMinigameController.Destroy()
	_trove:Clean()
end

return RadioTowerMinigameController
