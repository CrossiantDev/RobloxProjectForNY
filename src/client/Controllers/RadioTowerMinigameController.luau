--!strict

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local SafeWait = require(ReplicatedStorage.Shared.Util.SafeWait)
local Trove = require(ReplicatedStorage.Packages.Trove)

local AudioController = require(script.Parent.AudioController)

local RadioTowerMinigameController = {}

local PALETTE = {
	Paper = Color3.fromRGB(237, 228, 205),
	DarkWood = Color3.fromRGB(46, 34, 26),
	SovietRed = Color3.fromRGB(179, 38, 30),
	PineGreen = Color3.fromRGB(46, 125, 70),
	Amber = Color3.fromRGB(214, 152, 42),
	EmpCyan = Color3.fromRGB(58, 196, 238),
	EmpBright = Color3.fromRGB(165, 245, 255),
	Ink = Color3.fromRGB(28, 22, 18),
	CreamText = Color3.fromRGB(244, 236, 214),
}

local EMP_ACTION = "RadioTowerTriggerEmp"

local _trove = Trove.new()
local _initialized = false
local _isActive = false
local _empReady = false
local _empPct = 100
local _nearEmp = false
local _empBound = false
local _lastEmpTap = 0
local _coilPhase = 0

local _gui: ScreenGui? = nil
local _panel: Frame? = nil
local _phaseLabel: TextLabel? = nil
local _routeTrack: Frame? = nil
local _routeFill: Frame? = nil
local _routeLabel: TextLabel? = nil
local _empFill: Frame? = nil
local _empBarLabel: TextLabel? = nil
local _hordeLabel: TextLabel? = nil
local _empBtn: TextButton? = nil
local _noticeLabel: TextLabel? = nil
local _noticeSeq = 0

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

local function showNotice(text: string, isAlert: boolean)
	if _noticeLabel == nil then
		return
	end
	_noticeSeq += 1
	local seq = _noticeSeq
	_noticeLabel.Text = text
	_noticeLabel.BackgroundColor3 = if isAlert then PALETTE.SovietRed else PALETTE.DarkWood
	_noticeLabel.Visible = true
	task.delay(4.0, function()
		if _noticeSeq == seq and _noticeLabel ~= nil then
			_noticeLabel.Visible = false
		end
	end)
end

local function trySendEmp()
	if not _isActive or not _empReady or not _nearEmp then
		return
	end
	local now = os.clock()
	if now - _lastEmpTap < 0.3 then
		return
	end
	_lastEmpTap = now
	local evt = RemoteNames.GetEvent(RemoteNames.Events.RadioTowerAction)
	if evt ~= nil then
		evt:FireServer({ Kind = "TriggerEmp" })
	end
end

local function bindEmpKey(shouldBind: boolean)
	if shouldBind == _empBound then
		return
	end
	_empBound = shouldBind
	if shouldBind then
		ContextActionService:BindAction(EMP_ACTION, function(_name, inputState)
			if inputState == Enum.UserInputState.Begin then
				trySendEmp()
			end
			return Enum.ContextActionResult.Pass
		end, false, Enum.KeyCode.Q)
	else
		ContextActionService:UnbindAction(EMP_ACTION)
	end
end

-- Многослойный ЭМП VFX: плазменная сфера, два ударных кольца, дуги молний к монстрам, искры и свет
local function playEmpBlastVfx(
	origin: Vector3,
	groundCenter: Vector3,
	radius: number,
	hitTargets: { Vector3 }
)
	local folder = Instance.new("Folder")
	folder.Name = "EmpBlastVFX"
	folder.Parent = Workspace

	-- 1. Расширяющаяся плазменная сфера от катушки
	local sphere = Instance.new("Part")
	sphere.Shape = Enum.PartType.Ball
	sphere.Anchored = true
	sphere.CanCollide = false
	sphere.CanQuery = false
	sphere.CanTouch = false
	sphere.CastShadow = false
	sphere.Material = Enum.Material.Neon
	sphere.Color = PALETTE.EmpCyan
	sphere.Transparency = 0.25
	sphere.Size = Vector3.new(3, 3, 3)
	sphere.Position = origin
	sphere.Parent = folder

	TweenService
		:Create(
			sphere,
			TweenInfo.new(0.55, Enum.EasingStyle.Exponential, Enum.EasingDirection.Out),
			{
				Size = Vector3.new(radius * 2, radius * 2, radius * 2),
				Transparency = 1,
			}
		)
		:Play()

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
	flashCore.Size = Vector3.new(6, 6, 6)
	flashCore.Position = origin
	flashCore.Parent = folder

	local light = Instance.new("PointLight")
	light.Color = PALETTE.EmpBright
	light.Range = radius * 1.4
	light.Brightness = 8
	light.Shadows = false
	light.Parent = flashCore

	TweenService:Create(
		flashCore,
		TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Size = Vector3.new(12, 12, 12), Transparency = 1 }
	):Play()
	TweenService:Create(
		light,
		TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Brightness = 0 }
	):Play()

	-- 3. Две плоские ударные волны по земле/рельсам
	for idx, spec in ipairs({
		{ delay = 0, color = PALETTE.EmpBright, dur = 0.55, thick = 0.45 },
		{ delay = 0.08, color = PALETTE.EmpCyan, dur = 0.72, thick = 0.3 },
	}) do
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

	-- 4. Поток электрических искр от катушки
	local sparks = Instance.new("ParticleEmitter")
	sparks.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
		ColorSequenceKeypoint.new(0.35, PALETTE.EmpBright),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(35, 115, 235)),
	})
	sparks.LightEmission = 1
	sparks.Size = NumberSequence.new(0.85, 0.05)
	sparks.Lifetime = NumberRange.new(0.35, 0.75)
	sparks.Speed = NumberRange.new(28, 56)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Drag = 3.5
	sparks.Rate = 0
	sparks.Parent = flashCore
	sparks:Emit(55)

	-- 5. Ветвящиеся дуги молний (Beam) от катушки к каждому задетому монстру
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
		beam.Width0 = 0.9
		beam.Width1 = 1.6
		beam.Segments = 12
		beam.CurveSize0 = math.random(-5, 5)
		beam.CurveSize1 = math.random(-5, 5)
		beam.FaceCamera = true
		beam.Parent = folder

		task.delay(0.38, function()
			if beam.Parent ~= nil then
				beam.Enabled = false
			end
		end)
	end

	-- 6. Мягкая тряска камеры у игроков рядом с генератором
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
				local mag = (1 - elapsed / 0.42) * 0.65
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

	local panel = Instance.new("Frame")
	panel.Name = "RadioTowerPanel"
	panel.Visible = false
	panel.Position = UDim2.fromScale(0.015, 0.21)
	panel.Size = UDim2.fromScale(0.28, 0.28)
	panel.BackgroundColor3 = PALETTE.Paper
	panel.BorderSizePixel = 0
	panel.Parent = gui
	addCorner(panel, 10)
	addStroke(panel, PALETTE.DarkWood, 2.5)
	_panel = panel

	local phaseLbl = Instance.new("TextLabel")
	phaseLbl.Name = "PhaseLabel"
	phaseLbl.Position = UDim2.fromScale(0.04, 0.05)
	phaseLbl.Size = UDim2.fromScale(0.92, 0.21)
	phaseLbl.BackgroundColor3 = PALETTE.DarkWood
	phaseLbl.Font = Enum.Font.Code
	phaseLbl.TextScaled = true
	phaseLbl.TextColor3 = PALETTE.CreamText
	phaseLbl.Text = "ПОЕЗД -> СТАНЦИЯ 1"
	phaseLbl.Parent = panel
	addCorner(phaseLbl, 6)
	addTextConstraint(phaseLbl, 9, 16)
	_phaseLabel = phaseLbl

	local routeTrack = Instance.new("Frame")
	routeTrack.Name = "RouteTrack"
	routeTrack.Position = UDim2.fromScale(0.04, 0.30)
	routeTrack.Size = UDim2.fromScale(0.92, 0.20)
	routeTrack.BackgroundColor3 = Color3.fromRGB(64, 54, 46)
	routeTrack.BorderSizePixel = 0
	routeTrack.Parent = panel
	addCorner(routeTrack, 6)
	_routeTrack = routeTrack

	local routeFill = Instance.new("Frame")
	routeFill.Name = "RouteFill"
	routeFill.Size = UDim2.fromScale(0, 1)
	routeFill.BackgroundColor3 = PALETTE.PineGreen
	routeFill.BorderSizePixel = 0
	routeFill.Parent = routeTrack
	addCorner(routeFill, 6)
	_routeFill = routeFill

	-- Засечки станций на 35% и 70% пути
	for _, markX in ipairs({ 0.35, 0.70 }) do
		local tickMark = Instance.new("Frame")
		tickMark.Size = UDim2.fromScale(0.015, 1)
		tickMark.Position = UDim2.fromScale(markX, 0)
		tickMark.BackgroundColor3 = PALETTE.Paper
		tickMark.BackgroundTransparency = 0.45
		tickMark.BorderSizePixel = 0
		tickMark.ZIndex = 2
		tickMark.Parent = routeTrack
	end

	local routeLbl = Instance.new("TextLabel")
	routeLbl.Name = "RouteLabel"
	routeLbl.Size = UDim2.fromScale(1, 1)
	routeLbl.ZIndex = 3
	routeLbl.BackgroundTransparency = 1
	routeLbl.Font = Enum.Font.GothamBold
	routeLbl.TextScaled = true
	routeLbl.TextColor3 = PALETTE.CreamText
	routeLbl.Text = "ПУТЬ: 0%"
	routeLbl.Parent = routeTrack
	addTextConstraint(routeLbl, 9, 15)
	_routeLabel = routeLbl

	local empTrack = Instance.new("Frame")
	empTrack.Name = "EmpTrack"
	empTrack.Position = UDim2.fromScale(0.04, 0.54)
	empTrack.Size = UDim2.fromScale(0.92, 0.18)
	empTrack.BackgroundColor3 = Color3.fromRGB(44, 52, 62)
	empTrack.BorderSizePixel = 0
	empTrack.Parent = panel
	addCorner(empTrack, 6)

	local empFill = Instance.new("Frame")
	empFill.Name = "EmpFill"
	empFill.Size = UDim2.fromScale(1, 1)
	empFill.BackgroundColor3 = PALETTE.EmpCyan
	empFill.BorderSizePixel = 0
	empFill.Parent = empTrack
	addCorner(empFill, 6)
	_empFill = empFill

	local empLbl = Instance.new("TextLabel")
	empLbl.Name = "EmpLabel"
	empLbl.Size = UDim2.fromScale(1, 1)
	empLbl.ZIndex = 2
	empLbl.BackgroundTransparency = 1
	empLbl.Font = Enum.Font.GothamBold
	empLbl.TextScaled = true
	empLbl.TextColor3 = PALETTE.CreamText
	empLbl.Text = "ЭМП: 100%"
	empLbl.Parent = empTrack
	addTextConstraint(empLbl, 9, 14)
	_empBarLabel = empLbl

	local hordeLbl = Instance.new("TextLabel")
	hordeLbl.Name = "HordeLabel"
	hordeLbl.Position = UDim2.fromScale(0.04, 0.76)
	hordeLbl.Size = UDim2.fromScale(0.92, 0.18)
	hordeLbl.BackgroundColor3 = Color3.fromRGB(220, 208, 182)
	hordeLbl.Font = Enum.Font.GothamBold
	hordeLbl.TextScaled = true
	hordeLbl.TextColor3 = PALETTE.Ink
	hordeLbl.Text = "Толкающих: 0 | Угроз: 0"
	hordeLbl.Parent = panel
	addCorner(hordeLbl, 6)
	addTextConstraint(hordeLbl, 8, 14)
	_hordeLabel = hordeLbl

	-- Сенсорная кнопка ЭМП-разряда справа выше кнопки прыжка
	local empBtn = Instance.new("TextButton")
	empBtn.Name = "EmpButton"
	empBtn.Visible = false
	empBtn.ZIndex = 30
	empBtn.Position = UDim2.fromScale(0.79, 0.44)
	empBtn.Size = UDim2.fromScale(0.18, 0.12)
	empBtn.BackgroundColor3 = PALETTE.EmpCyan
	empBtn.Font = Enum.Font.GothamBold
	empBtn.TextScaled = true
	empBtn.TextColor3 = PALETTE.Ink
	empBtn.Text = "ЭМП-РАЗРЯД (Q)"
	empBtn.Parent = gui
	addCorner(empBtn, 10)
	addStroke(empBtn, PALETTE.Paper, 2)
	addTextConstraint(empBtn, 10, 17)
	_empBtn = empBtn

	_trove:Connect(empBtn.Activated, function()
		trySendEmp()
	end)

	local notice = Instance.new("TextLabel")
	notice.Name = "RadioNotice"
	notice.Visible = false
	notice.AnchorPoint = Vector2.new(0.5, 1)
	notice.Position = UDim2.fromScale(0.5, 0.95)
	notice.Size = UDim2.fromScale(0.68, 0.085)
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
end

local function applyState(data: { [string]: any })
	if data.Kind == "EmpBlast" then
		local origin = data.Origin
		local center = data.GroundCenter
		local radius = if typeof(data.Radius) == "number" then data.Radius else 38
		local hits = if typeof(data.HitTargets) == "table" then data.HitTargets else {}
		if typeof(origin) == "Vector3" and typeof(center) == "Vector3" then
			playEmpBlastVfx(origin, center, radius, hits)
			AudioController.PlaySfx("EmpBlast", { Position = origin })
		end
	end

	if data.Result == "Victory" then
		AudioController.PlaySfx("Victory")
	elseif data.Result == "Defeat" then
		AudioController.PlaySfx("Defeat")
	end

	local active = data.Active == true
	_isActive = active
	bindEmpKey(active)

	if _panel ~= nil then
		_panel.Visible = active
	end

	if typeof(data.Notice) == "string" and data.Notice ~= "" then
		local alert = data.Result == "Defeat" or string.find(data.Notice, "пала") ~= nil
		showNotice(data.Notice, alert)
	end

	if not active then
		_empReady = false
		_empPct = 0
		_nearEmp = false
		if _empBtn ~= nil then
			_empBtn.Visible = false
		end
		return
	end

	local phase = if typeof(data.Phase) == "string" then data.Phase else "PushToStation1"
	local routePct = if typeof(data.RouteProgress) == "number" then data.RouteProgress else 0
	local towerPct = if typeof(data.TowerCharge) == "number" then data.TowerCharge else 0
	local empPct = if typeof(data.EmpCharge) == "number" then data.EmpCharge else 0
	local holdRem = if typeof(data.StationHoldRemaining) == "number"
		then data.StationHoldRemaining
		else 0
	local pushers = if typeof(data.PushersCount) == "number" then data.PushersCount else 0
	local horde = if typeof(data.HordeAlive) == "number" then data.HordeAlive else 0

	_empPct = empPct
	_empReady = empPct >= 100
	_nearEmp = data.NearEmp == true

	if _phaseLabel ~= nil then
		if phase == "PushToStation1" then
			_phaseLabel.Text = "ЭТАП 1: ТОЛКАЙ К СТАНЦИИ №1"
			_phaseLabel.BackgroundColor3 = PALETTE.DarkWood
			_phaseLabel.TextColor3 = PALETTE.CreamText
		elseif phase == "WaitStation1" then
			_phaseLabel.Text = "СТАНЦИЯ №1 • ОТКРОЙ СЕМАФОР!"
			_phaseLabel.BackgroundColor3 = PALETTE.Amber
			_phaseLabel.TextColor3 = PALETTE.Ink
		elseif phase == "HoldStation1" then
			_phaseLabel.Text =
				string.format("ВОРОТА №1 ОТКРЫВАЮТСЯ • %dс!", holdRem)
			_phaseLabel.BackgroundColor3 = PALETTE.SovietRed
			_phaseLabel.TextColor3 = PALETTE.CreamText
		elseif phase == "PushToStation2" then
			_phaseLabel.Text = "ЭТАП 2: ТОЛКАЙ К СТАНЦИИ №2"
			_phaseLabel.BackgroundColor3 = PALETTE.DarkWood
			_phaseLabel.TextColor3 = PALETTE.CreamText
		elseif phase == "WaitStation2" then
			_phaseLabel.Text = "СТАНЦИЯ №2 • ОТКРОЙ СЕМАФОР!"
			_phaseLabel.BackgroundColor3 = PALETTE.Amber
			_phaseLabel.TextColor3 = PALETTE.Ink
		elseif phase == "HoldStation2" then
			_phaseLabel.Text =
				string.format("ВОРОТА №2 ОТКРЫВАЮТСЯ • %dс!", holdRem)
			_phaseLabel.BackgroundColor3 = PALETTE.SovietRed
			_phaseLabel.TextColor3 = PALETTE.CreamText
		elseif phase == "PushToTower" then
			_phaseLabel.Text = "ЭТАП 3: ДОТЯНИ К РАДИОВЫШКЕ"
			_phaseLabel.BackgroundColor3 = PALETTE.DarkWood
			_phaseLabel.TextColor3 = PALETTE.CreamText
		else
			_phaseLabel.Text = "ФИНАЛ: ЗАЩИТА РАДИОВЫШКИ!"
			_phaseLabel.BackgroundColor3 = PALETTE.SovietRed
			_phaseLabel.TextColor3 = PALETTE.CreamText
		end
	end

	if _routeFill ~= nil and _routeLabel ~= nil then
		if phase == "ChargeTower" then
			_routeFill.Size = UDim2.fromScale(math.clamp(towerPct / 100, 0, 1), 1)
			_routeFill.BackgroundColor3 = PALETTE.EmpCyan
			_routeLabel.Text = string.format("ЗАРЯД ВЫШКИ: %d%%", towerPct)
		else
			_routeFill.Size = UDim2.fromScale(math.clamp(routePct / 100, 0, 1), 1)
			_routeFill.BackgroundColor3 = if pushers > 0 then PALETTE.PineGreen else PALETTE.Amber
			_routeLabel.Text = string.format("ПУТЬ ПОЕЗДА: %d%%", routePct)
		end
	end

	if _empFill ~= nil and _empBarLabel ~= nil then
		_empFill.Size = UDim2.fromScale(math.clamp(empPct / 100, 0, 1), 1)
		_empFill.BackgroundColor3 = if _empReady
			then PALETTE.EmpCyan
			else Color3.fromRGB(78, 125, 165)
		_empBarLabel.Text = if _empReady
			then "ЭМП-РАЗРЯД: ГОТОВ!"
			else string.format("ЗАРЯД ЭМП: %d%%", empPct)
	end

	if _hordeLabel ~= nil then
		if pushers > 0 then
			_hordeLabel.Text =
				string.format("У поезда: %d чел. | Монстров: %d", pushers, horde)
			_hordeLabel.BackgroundColor3 = Color3.fromRGB(190, 224, 185)
		else
			_hordeLabel.Text = string.format(
				"ПОДОЙДИ К ГЕНЕРАТОРУ! | Монстров: %d",
				horde
			)
			_hordeLabel.BackgroundColor3 = Color3.fromRGB(238, 195, 175)
		end
	end

	if _empBtn ~= nil then
		_empBtn.Visible = _nearEmp
		if _empReady then
			_empBtn.BackgroundColor3 = PALETTE.EmpCyan
			_empBtn.TextColor3 = PALETTE.Ink
			_empBtn.Text = "ЭМП-РАЗРЯД!"
		else
			_empBtn.BackgroundColor3 = Color3.fromRGB(64, 72, 84)
			_empBtn.TextColor3 = PALETTE.CreamText
			_empBtn.Text = string.format("ЭМП %d%%", empPct)
		end
	end
end

local function updateTeslaCoilFx(dt: number)
	if not _isActive then
		return
	end
	local map = Workspace:FindFirstChild("Map")
	local arena = if map ~= nil then map:FindFirstChild("RadioTowerArena") else nil
	local inter = if arena ~= nil then arena:FindFirstChild("Interactables") else nil
	local cart = if inter ~= nil then inter:FindFirstChild("RailCart") else nil
	local emp = if cart ~= nil then cart:FindFirstChild("EmpEmitter") else nil
	if emp == nil or not emp:IsA("BasePart") then
		return
	end

	local chargeFrac = math.clamp(_empPct / 100, 0, 1)
	local speed = if _empReady then 5.2 else 1.8 + chargeFrac * 2.4
	_coilPhase = (_coilPhase + dt * speed) % (math.pi * 20)

	for idx = 1, 3 do
		local ringAtt = emp:FindFirstChild("TeslaRingAtt_" .. idx)
		if ringAtt ~= nil and ringAtt:IsA("Attachment") then
			local ang = _coilPhase + (idx - 1) * ((math.pi * 2) / 3)
			local yWave = -2.1 + math.sin(_coilPhase * 1.7 + idx * 2.1) * 0.65
			local rad = 1.28 + math.cos(_coilPhase * 2.3 + idx) * 0.14
			ringAtt.Position = Vector3.new(math.cos(ang) * rad, yWave, math.sin(ang) * rad)
		end

		local arc = emp:FindFirstChild("TeslaArc_" .. idx)
		if arc ~= nil and arc:IsA("Beam") and arc.Enabled then
			local crackle = math.sin(_coilPhase * 4.5 + idx * 1.9)
			arc.CurveSize0 = 1.35 * crackle
			arc.CurveSize1 = -1.35 * math.cos(_coilPhase * 3.8 + idx)
		end
	end

	local light = emp:FindFirstChildOfClass("PointLight")
	if light ~= nil then
		local baseB = if _empReady then 3.0 else 0.5 + chargeFrac * 1.8
		local pulse = if _empReady then math.sin(_coilPhase * 2.5) * 0.65 else 0.15
		light.Brightness = math.max(0.3, baseB + pulse)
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

	local evt = RemoteNames.GetEvent(RemoteNames.Events.RadioTowerStateChanged)
	if evt ~= nil then
		_trove:Connect(evt.OnClientEvent, function(payload: unknown)
			if typeof(payload) == "table" then
				applyState(payload :: { [string]: any })
			end
		end)
	end

	_trove:Connect(RunService.RenderStepped, updateTeslaCoilFx)

	_trove:Add(function()
		bindEmpKey(false)
	end)
end

function RadioTowerMinigameController.Destroy()
	_trove:Clean()
end

return RadioTowerMinigameController
