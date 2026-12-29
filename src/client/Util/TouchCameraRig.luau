--!strict

-- Reusable multitouch camera / flight control rig for mobile Admin FreeCam.
-- Intentionally decoupled from PultController so future monster control can
-- reuse GetMoveVector / ConsumeLookDelta / speed / zoom primitives cleanly.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local PultConfig = require(ReplicatedStorage.Shared.Config.PultConfig)
local Trove = require(ReplicatedStorage.Packages.Trove)

export type PlayerChip = {
	UserId: number,
	Label: string,
	Color: Color3,
}

export type Callbacks = {
	OnExit: () -> (),
	OnStrike: () -> (),
	OnSelectPlayer: (userId: number) -> (),
	OnSelectLocation: (locId: string) -> (),
	OnToggleMute: () -> (),
	OnOpenPult: () -> (),
}

export type Rig = {
	SetVisible: (visible: boolean) -> (),
	SetHunter: (active: boolean, swim: boolean) -> (),
	SetAttack: (text: string, ready: boolean) -> (),
	GetHuntZoom: () -> number,
	IsVisible: () -> boolean,
	UpdateState: (
		players: { PlayerChip },
		activeUserId: number?,
		locations: { PultConfig.LocationCameraDef },
		activeLocId: string?,
		statusText: string,
		audioMode: string
	) -> (),
	GetMoveVector: () -> Vector3,
	ConsumeLookDelta: () -> Vector2,
	GetSpeedMultiplier: () -> number,
	GetFov: () -> number,
	Destroy: () -> (),
}

local TouchCameraRig = {}

local C_BG = Color3.fromRGB(20, 23, 25)
local C_PANEL = Color3.fromRGB(33, 37, 41)
local C_CARD = Color3.fromRGB(43, 49, 56)
local C_BORDER = Color3.fromRGB(78, 86, 96)
local C_AMBER = Color3.fromRGB(229, 169, 60)
local C_AMBER_DIM = Color3.fromRGB(115, 86, 36)
local C_CREAM = Color3.fromRGB(237, 230, 214)
local C_MUTED = Color3.fromRGB(160, 170, 180)
local C_RED_DARK = Color3.fromRGB(116, 34, 30)

local FONT_HEAD = Enum.Font.GothamBold
local FONT_MONO = Enum.Font.Code

local SPEED_STEPS = { 0.5, 1.0, 2.0 }
local JOY_DEADZONE = 0.12
local JOY_RADIUS = 50
local DEFAULT_FOV = 70
local MIN_FOV = 46
local MAX_FOV = 94
local FOV_STEP = 8

local function addCorner(inst: GuiObject, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = inst
end

local function addStroke(inst: GuiObject, color: Color3, thickness: number?)
	local s = Instance.new("UIStroke")
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Color = color
	s.Thickness = thickness or 1
	s.Parent = inst
end

local function makePill(
	parent: Instance,
	text: string,
	size: UDim2,
	bg: Color3,
	fg: Color3,
	textSize: number
): TextButton
	local btn = Instance.new("TextButton")
	btn.Size = size
	btn.BackgroundColor3 = bg
	btn.BackgroundTransparency = 0.08
	btn.BorderSizePixel = 0
	btn.Active = true
	btn.AutoButtonColor = true
	btn.Text = text
	btn.TextSize = textSize
	btn.TextColor3 = fg
	btn.Font = FONT_HEAD
	btn.TextWrapped = true
	btn.Parent = parent
	addCorner(btn, 8)
	addStroke(btn, C_BORDER, 1)
	return btn
end

function TouchCameraRig.new(parent: Instance, callbacks: Callbacks): Rig
	local trove = Trove.new()
	local chipTrove = Trove.new()
	local locTrove = Trove.new()
	trove:Add(chipTrove)
	trove:Add(locTrove)

	local _visible = false
	local hunting = false
	local walkOnly = false
	local closeView = false
	local _locOpen = false
	local _speedIdx = 2
	local _fov = DEFAULT_FOV
	local _joyTouch: InputObject? = nil
	local _lookTouch: InputObject? = nil
	local _joyCenter = Vector2.zero
	local _joyVec = Vector2.zero -- x: strafe (-1..1), y: forward/back (-1=forward, 1=back)
	local _lookDelta = Vector2.zero
	local _upHeld = false
	local _downHeld = false
	local _lastChipSig = ""
	local _lastLocSig = ""

	local root = Instance.new("Frame")
	root.Name = "TouchCameraRig"
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundTransparency = 1
	root.Active = false
	root.Visible = false
	root.ZIndex = 45
	root.Parent = parent
	trove:Add(root)

	-- Top observation bar
	local topScroll = Instance.new("ScrollingFrame")
	topScroll.Name = "TopBar"
	topScroll.Size = UDim2.new(1, -16, 0, 50)
	topScroll.Position = UDim2.fromOffset(8, 6)
	topScroll.BackgroundColor3 = C_BG
	topScroll.BackgroundTransparency = 0.2
	topScroll.BorderSizePixel = 0
	topScroll.Active = true
	topScroll.ScrollBarThickness = 0
	topScroll.ScrollingDirection = Enum.ScrollingDirection.X
	topScroll.AutomaticCanvasSize = Enum.AutomaticSize.X
	topScroll.CanvasSize = UDim2.fromOffset(0, 0)
	topScroll.ZIndex = 48
	topScroll.Parent = root
	addCorner(topScroll, 10)
	addStroke(topScroll, C_AMBER_DIM, 1)

	local topPad = Instance.new("UIPadding")
	topPad.PaddingLeft = UDim.new(0, 6)
	topPad.PaddingRight = UDim.new(0, 6)
	topPad.PaddingTop = UDim.new(0, 3)
	topPad.PaddingBottom = UDim.new(0, 3)
	topPad.Parent = topScroll

	local topList = Instance.new("UIListLayout")
	topList.FillDirection = Enum.FillDirection.Horizontal
	topList.VerticalAlignment = Enum.VerticalAlignment.Center
	topList.SortOrder = Enum.SortOrder.LayoutOrder
	topList.Padding = UDim.new(0, 6)
	topList.Parent = topScroll

	local playersHost = Instance.new("Frame")
	playersHost.Name = "PlayerChips"
	playersHost.Size = UDim2.fromOffset(0, 44)
	playersHost.AutomaticSize = Enum.AutomaticSize.X
	playersHost.BackgroundTransparency = 1
	playersHost.LayoutOrder = 1
	playersHost.ZIndex = 49
	playersHost.Parent = topScroll

	local pList = Instance.new("UIListLayout")
	pList.FillDirection = Enum.FillDirection.Horizontal
	pList.VerticalAlignment = Enum.VerticalAlignment.Center
	pList.SortOrder = Enum.SortOrder.LayoutOrder
	pList.Padding = UDim.new(0, 5)
	pList.Parent = playersHost

	local locToggleBtn =
		makePill(topScroll, "Лок.", UDim2.fromOffset(60, 42), C_CARD, C_CREAM, 12)
	locToggleBtn.LayoutOrder = 2
	locToggleBtn.ZIndex = 49

	local muteBtn = makePill(topScroll, "🔊", UDim2.fromOffset(46, 42), C_CARD, C_CREAM, 15)
	muteBtn.LayoutOrder = 3
	muteBtn.ZIndex = 49

	local pultBtn = makePill(topScroll, "ПУЛЬТ", UDim2.fromOffset(72, 42), C_AMBER, C_BG, 12)
	pultBtn.LayoutOrder = 4
	pultBtn.ZIndex = 49

	local exitBtn =
		makePill(topScroll, "X Выход", UDim2.fromOffset(82, 42), C_RED_DARK, C_CREAM, 12)
	exitBtn.LayoutOrder = 5
	exitBtn.ZIndex = 49

	-- Collapsible horizontal location camera strip
	local locStrip = Instance.new("ScrollingFrame")
	locStrip.Name = "LocationStrip"
	locStrip.Size = UDim2.new(1, -16, 0, 50)
	locStrip.Position = UDim2.fromOffset(8, 62)
	locStrip.BackgroundColor3 = C_BG
	locStrip.BackgroundTransparency = 0.16
	locStrip.BorderSizePixel = 0
	locStrip.Active = true
	locStrip.Visible = false
	locStrip.ScrollBarThickness = 0
	locStrip.ScrollingDirection = Enum.ScrollingDirection.X
	locStrip.AutomaticCanvasSize = Enum.AutomaticSize.X
	locStrip.CanvasSize = UDim2.fromOffset(0, 0)
	locStrip.ZIndex = 48
	locStrip.Parent = root
	addCorner(locStrip, 10)
	addStroke(locStrip, C_BORDER, 1)

	local locPad = Instance.new("UIPadding")
	locPad.PaddingLeft = UDim.new(0, 6)
	locPad.PaddingRight = UDim.new(0, 6)
	locPad.PaddingTop = UDim.new(0, 4)
	locPad.PaddingBottom = UDim.new(0, 4)
	locPad.Parent = locStrip

	local locList = Instance.new("UIListLayout")
	locList.FillDirection = Enum.FillDirection.Horizontal
	locList.VerticalAlignment = Enum.VerticalAlignment.Center
	locList.Padding = UDim.new(0, 6)
	locList.Parent = locStrip

	-- Status badge (top-center under TopBar, never overlaps joystick ring)
	local statusLbl = Instance.new("TextLabel")
	statusLbl.Name = "StatusBadge"
	statusLbl.Size = UDim2.fromOffset(220, 26)
	statusLbl.Position = UDim2.new(0.5, 0, 0, 62)
	statusLbl.AnchorPoint = Vector2.new(0.5, 0)
	statusLbl.BackgroundColor3 = C_BG
	statusLbl.BackgroundTransparency = 0.28
	statusLbl.BorderSizePixel = 0
	statusLbl.Text = "Свободная камера"
	statusLbl.TextColor3 = C_CREAM
	statusLbl.TextSize = 11
	statusLbl.Font = FONT_MONO
	statusLbl.ZIndex = 47
	statusLbl.Parent = root
	local identity = Instance.new("TextLabel")
	identity.Name = "Hunter"
	identity.BackgroundTransparency = 1
	identity.TextColor3 = Color3.fromHex("FFC061")
	identity.TextSize = 13
	identity.Font = FONT_HEAD
	identity.TextWrapped = true
	identity.Text = ""
	identity.Visible = false
	identity.LayoutOrder = 1
	identity.ZIndex = 49
	identity.Parent = topScroll
	local function fitTitle()
		identity.Size = UDim2.fromOffset(math.clamp(root.AbsoluteSize.X - 246, 76, 208), 44)
	end
	trove:Connect(root:GetPropertyChangedSignal("AbsoluteSize"), fitTitle)
	fitTitle()
	addCorner(statusLbl, 6)
	addStroke(statusLbl, C_AMBER_DIM, 1)

	-- Left-bottom virtual thumbstick
	local joyPad = Instance.new("Frame")
	joyPad.Name = "JoystickPad"
	joyPad.Size = UDim2.fromOffset(138, 138)
	joyPad.Position = UDim2.new(0, 18, 1, -22)
	joyPad.AnchorPoint = Vector2.new(0, 1)
	joyPad.BackgroundColor3 = C_BG
	joyPad.BackgroundTransparency = 0.36
	joyPad.BorderSizePixel = 0
	joyPad.Active = true
	joyPad.ZIndex = 48
	joyPad.Parent = root
	addCorner(joyPad, 69)
	addStroke(joyPad, C_AMBER_DIM, 2)

	local joyCrossH = Instance.new("Frame")
	joyCrossH.Size = UDim2.new(0.66, 0, 0, 1)
	joyCrossH.Position = UDim2.fromScale(0.5, 0.5)
	joyCrossH.AnchorPoint = Vector2.new(0.5, 0.5)
	joyCrossH.BackgroundColor3 = C_BORDER
	joyCrossH.BackgroundTransparency = 0.5
	joyCrossH.BorderSizePixel = 0
	joyCrossH.Parent = joyPad

	local joyCrossV = Instance.new("Frame")
	joyCrossV.Size = UDim2.new(0, 1, 0.66, 0)
	joyCrossV.Position = UDim2.fromScale(0.5, 0.5)
	joyCrossV.AnchorPoint = Vector2.new(0.5, 0.5)
	joyCrossV.BackgroundColor3 = C_BORDER
	joyCrossV.BackgroundTransparency = 0.5
	joyCrossV.BorderSizePixel = 0
	joyCrossV.Parent = joyPad

	local joyKnob = Instance.new("Frame")
	joyKnob.Name = "Knob"
	joyKnob.Size = UDim2.fromOffset(56, 56)
	joyKnob.Position = UDim2.fromScale(0.5, 0.5)
	joyKnob.AnchorPoint = Vector2.new(0.5, 0.5)
	joyKnob.BackgroundColor3 = C_AMBER
	joyKnob.BackgroundTransparency = 0.2
	joyKnob.BorderSizePixel = 0
	joyKnob.ZIndex = 49
	joyKnob.Parent = joyPad
	addCorner(joyKnob, 28)
	addStroke(joyKnob, C_CREAM, 1.5)

	-- Right-bottom thumb cluster (vertical flight, speed, zoom)
	local rightCluster = Instance.new("Frame")
	rightCluster.Name = "RightCluster"
	rightCluster.Size = UDim2.fromOffset(116, 174)
	rightCluster.Position = UDim2.new(1, -16, 1, -20)
	rightCluster.AnchorPoint = Vector2.new(1, 1)
	rightCluster.BackgroundTransparency = 1
	rightCluster.ZIndex = 48
	rightCluster.Parent = root

	local strike =
		makePill(rightCluster, "АТАКА", UDim2.fromOffset(116, 58), C_RED_DARK, C_CREAM, 14)
	strike.Position = UDim2.fromOffset(0, 116)
	strike.ZIndex = 49
	strike.Visible = false
	strike.Name = "Strike"
	strike.Size = UDim2.fromOffset(116, 60)
	strike.Position = UDim2.fromOffset(0, 114)
	strike.TextSize = 15
	local accent = Instance.new("Frame")
	accent.Position = UDim2.new(0.5, 0, 1, -8)
	accent.AnchorPoint = Vector2.new(0.5, 0.5)
	accent.Size = UDim2.fromOffset(48, 3)
	accent.BorderSizePixel = 0
	accent.BackgroundColor3 = C_AMBER
	accent.ZIndex = 50
	accent.Parent = strike
	addCorner(accent, 2)
	local walk = makePill(rightCluster, "ШАГ", UDim2.fromOffset(54, 48), C_PANEL, C_CREAM, 11)
	walk.Name = "WalkOnly"
	walk.Position = UDim2.fromOffset(0, 58)
	walk.ZIndex = 49
	walk.Visible = false
	local view = makePill(rightCluster, "ВИД", UDim2.fromOffset(54, 48), C_PANEL, C_CREAM, 11)
	view.Name = "Perspective"
	view.Position = UDim2.fromOffset(62, 58)
	view.ZIndex = 49
	view.Visible = false
	trove:Connect(walk.Activated, function()
		walkOnly = not walkOnly
		walk.BackgroundColor3 = if walkOnly then C_AMBER else C_PANEL
		walk.TextColor3 = if walkOnly then C_BG else C_CREAM
	end)
	trove:Connect(view.Activated, function()
		closeView = not closeView
		view.BackgroundColor3 = if closeView then C_AMBER else C_PANEL
		view.TextColor3 = if closeView then C_BG else C_CREAM
	end)
	trove:Connect(strike.Activated, callbacks.OnStrike)
	trove:Connect(strike.InputBegan, function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.Touch then
			callbacks.OnStrike()
		end
	end)

	local upBtn =
		makePill(rightCluster, "▲\nВВЕРХ", UDim2.fromOffset(54, 54), C_PANEL, C_CREAM, 10)
	upBtn.Position = UDim2.fromOffset(62, 0)
	upBtn.ZIndex = 49

	local downBtn =
		makePill(rightCluster, "▼\nВНИЗ", UDim2.fromOffset(54, 54), C_PANEL, C_CREAM, 10)
	downBtn.Position = UDim2.fromOffset(62, 60)
	downBtn.ZIndex = 49

	local speedBtn =
		makePill(rightCluster, "1.0×", UDim2.fromOffset(56, 48), C_AMBER_DIM, C_CREAM, 13)
	speedBtn.Position = UDim2.fromOffset(0, 120)
	speedBtn.ZIndex = 49

	local zoomInBtn = makePill(rightCluster, "+", UDim2.fromOffset(54, 48), C_PANEL, C_CREAM, 20)
	zoomInBtn.Position = UDim2.fromOffset(0, 0)
	zoomInBtn.ZIndex = 49

	local zoomOutBtn = makePill(rightCluster, "−", UDim2.fromOffset(54, 48), C_PANEL, C_CREAM, 20)
	zoomOutBtn.Position = UDim2.fromOffset(0, 60)
	zoomOutBtn.ZIndex = 49

	local fovLbl = Instance.new("TextLabel")
	fovLbl.Size = UDim2.fromOffset(54, 48)
	fovLbl.Position = UDim2.fromOffset(62, 120)
	fovLbl.BackgroundColor3 = C_BG
	fovLbl.BackgroundTransparency = 0.25
	fovLbl.BorderSizePixel = 0
	fovLbl.Text = "FOV\n70"
	fovLbl.TextColor3 = C_MUTED
	fovLbl.TextSize = 11
	fovLbl.Font = FONT_MONO
	fovLbl.ZIndex = 49
	fovLbl.Parent = rightCluster
	addCorner(fovLbl, 8)
	addStroke(fovLbl, C_BORDER, 1)

	local function resetInputs()
		_joyTouch = nil
		_lookTouch = nil
		_joyVec = Vector2.zero
		_lookDelta = Vector2.zero
		_upHeld = false
		_downHeld = false
		joyKnob.Position = UDim2.fromScale(0.5, 0.5)
		upBtn.BackgroundColor3 = C_PANEL
		downBtn.BackgroundColor3 = C_PANEL
	end

	local function updateJoystickFromPosition(pos: Vector2)
		local delta = pos - _joyCenter
		local dist = delta.Magnitude
		local clampedDist = math.min(dist, JOY_RADIUS)
		local dir = if dist > 0.001 then delta / dist else Vector2.zero
		local offset = dir * clampedDist
		joyKnob.Position = UDim2.new(0.5, offset.X, 0.5, offset.Y)
		local norm = offset / JOY_RADIUS
		if norm.Magnitude < JOY_DEADZONE then
			_joyVec = Vector2.zero
		else
			_joyVec = norm
		end
	end

	-- Button actions
	trove:Connect(locToggleBtn.Activated, function()
		_locOpen = not _locOpen
		locStrip.Visible = _locOpen
		statusLbl.Visible = not _locOpen
		locToggleBtn.BackgroundColor3 = if _locOpen then C_AMBER_DIM else C_CARD
	end)
	trove:Connect(muteBtn.Activated, callbacks.OnToggleMute)
	trove:Connect(pultBtn.Activated, callbacks.OnOpenPult)
	trove:Connect(exitBtn.Activated, callbacks.OnExit)

	trove:Connect(speedBtn.Activated, function()
		_speedIdx = (_speedIdx % #SPEED_STEPS) + 1
		speedBtn.Text = string.format("%.1f×", SPEED_STEPS[_speedIdx])
	end)
	trove:Connect(zoomInBtn.Activated, function()
		_fov = math.clamp(_fov - FOV_STEP, MIN_FOV, MAX_FOV)
		fovLbl.Text = string.format("FOV\n%d", _fov)
	end)
	trove:Connect(zoomOutBtn.Activated, function()
		_fov = math.clamp(_fov + FOV_STEP, MIN_FOV, MAX_FOV)
		fovLbl.Text = string.format("FOV\n%d", _fov)
	end)

	local function bindHold(btn: TextButton, onChanged: (held: boolean) -> ())
		local activeInput: InputObject? = nil
		trove:Connect(btn.InputBegan, function(input: InputObject)
			if
				input.UserInputType == Enum.UserInputType.Touch
				or input.UserInputType == Enum.UserInputType.MouseButton1
			then
				activeInput = input
				onChanged(true)
				btn.BackgroundColor3 = C_AMBER_DIM
			end
		end)
		trove:Connect(UserInputService.InputEnded, function(input: InputObject)
			if activeInput ~= nil and input == activeInput then
				activeInput = nil
				onChanged(false)
				btn.BackgroundColor3 = C_PANEL
			end
		end)
	end
	bindHold(upBtn, function(held: boolean)
		_upHeld = held
	end)
	bindHold(downBtn, function(held: boolean)
		_downHeld = held
	end)

	-- Left thumbstick capture
	trove:Connect(joyPad.InputBegan, function(input: InputObject)
		if not _visible or _joyTouch ~= nil then
			return
		end
		if
			input.UserInputType == Enum.UserInputType.Touch
			or input.UserInputType == Enum.UserInputType.MouseButton1
		then
			_joyTouch = input
			_joyCenter = joyPad.AbsolutePosition + joyPad.AbsoluteSize * 0.5
			updateJoystickFromPosition(Vector2.new(input.Position.X, input.Position.Y))
		end
	end)

	-- Right-side drag look (ignores UI/scroll touches and joystick touch)
	trove:Connect(
		UserInputService.TouchStarted,
		function(input: InputObject, gameProcessed: boolean)
			if not _visible or gameProcessed or input == _joyTouch or _lookTouch ~= nil then
				return
			end
			_lookTouch = input
		end
	)

	trove:Connect(UserInputService.InputChanged, function(input: InputObject)
		if not _visible then
			return
		end
		if _joyTouch ~= nil and input == _joyTouch then
			updateJoystickFromPosition(Vector2.new(input.Position.X, input.Position.Y))
		elseif _lookTouch ~= nil and input == _lookTouch then
			_lookDelta += Vector2.new(input.Delta.X, input.Delta.Y)
		end
	end)

	trove:Connect(UserInputService.InputEnded, function(input: InputObject)
		if _joyTouch ~= nil and input == _joyTouch then
			_joyTouch = nil
			_joyVec = Vector2.zero
			joyKnob.Position = UDim2.fromScale(0.5, 0.5)
		elseif _lookTouch ~= nil and input == _lookTouch then
			_lookTouch = nil
		end
	end)
	trove:Connect(UserInputService.WindowFocusReleased, resetInputs)

	local rig: Rig = {
		SetAttack = function(text: string, ready: boolean)
			if strike.Text == text and accent.Visible == ready then
				return
			end
			strike.Text = text
			strike.BackgroundColor3 = if ready
				then Color3.fromHex("912F29")
				else Color3.fromHex("24343F")
			strike.TextColor3 = if ready then C_CREAM else Color3.fromHex("FFD08A")
			accent.Visible = ready
		end,
		GetHuntZoom = function()
			return if closeView then 0.70 else 1
		end,
		SetHunter = function(active: boolean, swim: boolean)
			hunting = active
			walkOnly = false
			closeView = false
			resetInputs()
			walk.Visible = active
			view.Visible = active
			walk.TextColor3 = C_CREAM
			view.TextColor3 = C_CREAM
			walk.BackgroundColor3 = C_PANEL
			view.BackgroundColor3 = C_PANEL
			upBtn.Position = if active then UDim2.fromOffset(0, 0) else UDim2.fromOffset(62, 0)
			downBtn.Position = if active then UDim2.fromOffset(62, 0) else UDim2.fromOffset(62, 60)
			zoomInBtn.Visible = not active
			zoomOutBtn.Visible = not active
			identity.Visible = active
			statusLbl.Visible = not active
			topScroll.CanvasPosition = Vector2.zero
			exitBtn.Text = if active then "Вернуть ИИ" else "X Выход"
			pultBtn.Text = if active then "В пульт" else "ПУЛЬТ"
			topScroll.BackgroundColor3 = if active then Color3.fromHex("0C141B") else C_BG
			if active then
				_fov = DEFAULT_FOV
				identity.Text = "ОХОТА"
				topScroll.Size = UDim2.new(1, -16, 0, 52)
			else
				topScroll.Size = UDim2.new(1, -16, 0, 50)
			end
			playersHost.Visible = not active
			locToggleBtn.Visible = not active
			speedBtn.Visible = not active
			fovLbl.Visible = not active
			strike.Visible = active
			upBtn.Visible = not active or swim
			downBtn.Visible = not active or swim
			if active then
				_locOpen = false
				locStrip.Visible = false
				statusLbl.Visible = false
			end
		end,
		SetVisible = function(visible: boolean)
			_visible = visible
			root.Visible = visible
			if not visible then
				_locOpen = false
				locStrip.Visible = false
				statusLbl.Visible = not hunting
				locToggleBtn.BackgroundColor3 = C_CARD
				_fov = DEFAULT_FOV
				fovLbl.Text = "FOV\n70"
				resetInputs()
			end
		end,

		IsVisible = function(): boolean
			return _visible
		end,

		UpdateState = function(
			players: { PlayerChip },
			activeUserId: number?,
			locations: { PultConfig.LocationCameraDef },
			activeLocId: string?,
			statusText: string,
			audioMode: string
		)
			statusLbl.Text = statusText
			if hunting then
				identity.Text = statusText
			end
			if audioMode == "Silent" then
				muteBtn.Text = "🔇"
				muteBtn.BackgroundColor3 = C_RED_DARK
			elseif audioMode == "VoiceOnly" then
				muteBtn.Text = "🎙"
				muteBtn.BackgroundColor3 = C_AMBER_DIM
			else
				muteBtn.Text = "🔊"
				muteBtn.BackgroundColor3 = C_CARD
			end

			local chipSigParts = { tostring(activeUserId or 0) }
			for _, p in ipairs(players) do
				table.insert(chipSigParts, tostring(p.UserId) .. ":" .. p.Label)
			end
			local chipSig = table.concat(chipSigParts, "|")
			if chipSig ~= _lastChipSig then
				_lastChipSig = chipSig
				chipTrove:Clean()
				for _, child in ipairs(playersHost:GetChildren()) do
					if child:IsA("GuiObject") then
						child:Destroy()
					end
				end
				for idx, p in ipairs(players) do
					local isAct = activeUserId == p.UserId
					local btn = makePill(
						playersHost,
						p.Label,
						UDim2.fromOffset(72, 42),
						if isAct then C_AMBER_DIM else C_CARD,
						p.Color,
						12
					)
					btn.LayoutOrder = idx
					btn.ZIndex = 49
					local uid = p.UserId
					chipTrove:Connect(btn.Activated, function()
						callbacks.OnSelectPlayer(uid)
					end)
				end
			end

			local locSigParts = { tostring(activeLocId or "") }
			for _, loc in ipairs(locations) do
				table.insert(locSigParts, loc.Id)
			end
			local locSig = table.concat(locSigParts, "|")
			if locSig ~= _lastLocSig then
				_lastLocSig = locSig
				locTrove:Clean()
				for _, child in ipairs(locStrip:GetChildren()) do
					if child:IsA("GuiObject") then
						child:Destroy()
					end
				end
				for idx, loc in ipairs(locations) do
					local isAct = activeLocId == loc.Id
					local btn = makePill(
						locStrip,
						loc.Label,
						UDim2.fromOffset(128, 40),
						if isAct then C_AMBER_DIM else C_PANEL,
						C_CREAM,
						11
					)
					btn.LayoutOrder = idx
					btn.ZIndex = 49
					local lid = loc.Id
					locTrove:Connect(btn.Activated, function()
						_locOpen = false
						locStrip.Visible = false
						statusLbl.Visible = true
						locToggleBtn.BackgroundColor3 = C_CARD
						callbacks.OnSelectLocation(lid)
					end)
				end
			end
		end,

		GetMoveVector = function(): Vector3
			local y = (if _upHeld then 1 else 0) - (if _downHeld then 1 else 0)
			local move = Vector3.new(_joyVec.X, y, _joyVec.Y)
			return if hunting and walkOnly then move / math.max(1, move.Magnitude) * 0.55 else move
		end,

		ConsumeLookDelta = function(): Vector2
			local d = _lookDelta
			_lookDelta = Vector2.zero
			return d
		end,

		GetSpeedMultiplier = function(): number
			return SPEED_STEPS[_speedIdx]
		end,

		GetFov = function(): number
			return _fov
		end,

		Destroy = function()
			resetInputs()
			trove:Clean()
		end,
	}

	return rig
end

return TouchCameraRig
