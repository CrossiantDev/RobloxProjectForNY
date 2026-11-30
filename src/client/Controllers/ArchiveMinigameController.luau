--!strict

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local SafeWait = require(ReplicatedStorage.Shared.Util.SafeWait)
local Trove = require(ReplicatedStorage.Packages.Trove)

local AudioController = require(script.Parent.AudioController)

local ArchiveMinigameController = {}

local PALETTE = {
	Paper = Color3.fromRGB(237, 228, 205),
	DarkWood = Color3.fromRGB(46, 34, 26),
	SovietRed = Color3.fromRGB(179, 38, 30),
	PineGreen = Color3.fromRGB(46, 125, 70),
	Amber = Color3.fromRGB(214, 152, 42),
	IceBlue = Color3.fromRGB(64, 132, 196),
	Ink = Color3.fromRGB(28, 22, 18),
	CreamText = Color3.fromRGB(244, 236, 214),
}

local CROUCH_ACTION = "ArchiveToggleCrouch"

local _trove = Trove.new()
local _initialized = false
local _isActive = false
local _isCrouching = false
local _isHiding = false
local _isDead = false
local _hasAllyBot = false
local _crouchBound = false
local _crouchPoseApplied = false
local _lastCrouchToggleAt = 0
local _aliveUserIds: { number } = {}
local _spectateIndex = 1
local _origC0: { [Motor6D]: CFrame } = {}
local _crouchTracksChar: Model? = nil
local _crouchIdleTrack: AnimationTrack? = nil
local _crouchWalkTrack: AnimationTrack? = nil
local _crouchMoveConn: RBXScriptConnection? = nil

local _gui: ScreenGui? = nil
local _panel: Frame? = nil
local _slotLabels: { TextLabel } = {}
local _statusLabel: TextLabel? = nil
local _crouchBtn: TextButton? = nil
local _exitLockerBtn: TextButton? = nil
local _spectateBar: Frame? = nil
local _spectateLabel: TextLabel? = nil
local _noticeLabel: TextLabel? = nil
local _noticeSeq = 0

local _keypadModal: Frame? = nil
local _keypadDisplay: TextLabel? = nil
local _keypadHint: TextLabel? = nil
local _keypadError: TextLabel? = nil
local _enteredCode = ""
local _foundSlots: { number } = { -1, -1, -1, -1 }
local _radioHintCode: string? = nil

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
	local evt = RemoteNames.GetEvent(RemoteNames.Events.ArchiveAction)
	if evt ~= nil then
		evt:FireServer(payload)
	end
end

local function restoreOriginalC0()
	for motor, orig in pairs(_origC0) do
		if motor.Parent ~= nil then
			motor.C0 = orig
		end
	end
	table.clear(_origC0)
end

local function stopCrouchTracks()
	if _crouchMoveConn ~= nil then
		_crouchMoveConn:Disconnect()
		_crouchMoveConn = nil
	end
	if _crouchIdleTrack ~= nil and _crouchIdleTrack.IsPlaying then
		_crouchIdleTrack:Stop(0.15)
	end
	if _crouchWalkTrack ~= nil and _crouchWalkTrack.IsPlaying then
		_crouchWalkTrack:Stop(0.15)
	end
end

local function ensureCrouchTracks(char: Model, hum: Humanoid)
	if _crouchTracksChar == char and (_crouchIdleTrack ~= nil or _crouchWalkTrack ~= nil) then
		return
	end
	stopCrouchTracks()
	_crouchTracksChar = char
	_crouchIdleTrack = nil
	_crouchWalkTrack = nil

	local animator = hum:FindFirstChildOfClass("Animator")
	if animator == nil then
		animator = Instance.new("Animator")
		animator.Parent = hum
	end

	local folder = ReplicatedStorage:FindFirstChild("ArchivePlayerAnimations")
	if folder == nil then
		return
	end

	local idleAnim = folder:FindFirstChild("CrouchIdle")
	if idleAnim ~= nil and idleAnim:IsA("Animation") and idleAnim.AnimationId ~= "" then
		local ok, tr = pcall(function()
			return (animator :: Animator):LoadAnimation(idleAnim)
		end)
		if ok and tr ~= nil then
			tr.Looped = true
			tr.Priority = Enum.AnimationPriority.Action2
			_crouchIdleTrack = tr
		end
	end

	local walkAnim = folder:FindFirstChild("CrouchWalk")
	if walkAnim ~= nil and walkAnim:IsA("Animation") and walkAnim.AnimationId ~= "" then
		local ok, tr = pcall(function()
			return (animator :: Animator):LoadAnimation(walkAnim)
		end)
		if ok and tr ~= nil then
			tr.Looped = true
			tr.Priority = Enum.AnimationPriority.Action2
			_crouchWalkTrack = tr
		end
	end
end

local function syncCrouchTrackMotion(speed: number)
	if not _crouchPoseApplied then
		return
	end
	local moving = speed > 0.6
	if moving then
		if _crouchIdleTrack ~= nil and _crouchIdleTrack.IsPlaying then
			_crouchIdleTrack:Stop(0.12)
		end
		if _crouchWalkTrack ~= nil and not _crouchWalkTrack.IsPlaying then
			_crouchWalkTrack:Play(0.12)
		end
	else
		if _crouchWalkTrack ~= nil and _crouchWalkTrack.IsPlaying then
			_crouchWalkTrack:Stop(0.12)
		end
		if _crouchIdleTrack ~= nil and not _crouchIdleTrack.IsPlaying then
			_crouchIdleTrack:Play(0.12)
		end
	end
end

local function applyCrouchPose(crouching: boolean)
	local char = Players.LocalPlayer.Character
	local hum = if char ~= nil then char:FindFirstChildOfClass("Humanoid") else nil
	if hum ~= nil then
		hum.CameraOffset = if crouching then Vector3.new(0, -1.4, 0) else Vector3.zero
	end

	if not crouching then
		if _crouchPoseApplied then
			_crouchPoseApplied = false
			stopCrouchTracks()
			restoreOriginalC0()
		end
		return
	end

	if char == nil or hum == nil then
		return
	end

	if _crouchPoseApplied then
		return
	end
	_crouchPoseApplied = true

	if hum.RigType == Enum.HumanoidRigType.R15 then
		ensureCrouchTracks(char, hum)
		if _crouchIdleTrack ~= nil or _crouchWalkTrack ~= nil then
			local root = char:FindFirstChild("HumanoidRootPart")
			local curSpeed = if root ~= nil and root:IsA("BasePart")
				then Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z).Magnitude
				else 0
			syncCrouchTrackMotion(curSpeed)
			if _crouchMoveConn ~= nil then
				_crouchMoveConn:Disconnect()
			end
			_crouchMoveConn = hum.Running:Connect(function(speed: number)
				syncCrouchTrackMotion(speed)
			end)
			return
		end
	end

	-- Фолбэк для классического R6
	local offsets: { [string]: CFrame } = {
		RootJoint = CFrame.new(0, -1.2, 0) * CFrame.Angles(math.rad(-22), 0, 0),
		["Left Hip"] = CFrame.new(0, 0.9, -0.5) * CFrame.Angles(math.rad(55), 0, 0),
		["Right Hip"] = CFrame.new(0, 0.9, -0.5) * CFrame.Angles(math.rad(55), 0, 0),
		Neck = CFrame.Angles(math.rad(18), 0, 0),
	}
	for _, desc in ipairs(char:GetDescendants()) do
		if desc:IsA("Motor6D") then
			local delta = offsets[desc.Name]
			if delta ~= nil then
				if _origC0[desc] == nil then
					_origC0[desc] = desc.C0
				end
				desc.C0 = delta * _origC0[desc]
			end
		end
	end
end

local function toggleCrouchLocal()
	if not _isActive or _isHiding or _isDead then
		return
	end
	local now = os.clock()
	if now - _lastCrouchToggleAt < 0.18 then
		return
	end
	_lastCrouchToggleAt = now
	sendAction({ Kind = "ToggleCrouch" })
end

local function getSpectateTargets(): { { Name: string, Humanoid: Humanoid } }
	local targets: { { Name: string, Humanoid: Humanoid } } = {}
	for _, uid in ipairs(_aliveUserIds) do
		local p = Players:GetPlayerByUserId(uid)
		if p ~= nil and p.Character ~= nil then
			local hum = p.Character:FindFirstChildOfClass("Humanoid")
			if hum ~= nil then
				table.insert(targets, { Name = p.DisplayName, Humanoid = hum })
			end
		end
	end
	if #targets == 0 and _hasAllyBot then
		local props = Workspace:FindFirstChild("ActiveMinigameProps")
		local bot = if props ~= nil then props:FindFirstChild("ArchiveAllyBot") else nil
		local bHum = if bot ~= nil then bot:FindFirstChildOfClass("Humanoid") else nil
		if bHum ~= nil then
			table.insert(targets, { Name = "Напарник (Бот)", Humanoid = bHum })
		end
	end
	return targets
end

local function updateSpectatorCamera()
	local cam = Workspace.CurrentCamera
	if cam == nil then
		return
	end
	local targets = if _isDead and _isActive then getSpectateTargets() else {}
	if #targets == 0 then
		if cam.CameraType == Enum.CameraType.Custom then
			local localChar = Players.LocalPlayer.Character
			local localHum = if localChar ~= nil
				then localChar:FindFirstChildOfClass("Humanoid")
				else nil
			if localHum ~= nil and cam.CameraSubject ~= localHum then
				cam.CameraSubject = localHum
			end
		end
		return
	end

	if _spectateIndex > #targets or _spectateIndex < 1 then
		_spectateIndex = 1
	end
	local chosen = targets[_spectateIndex]
	if _spectateLabel ~= nil then
		_spectateLabel.Text =
			string.format("ВЫ ПОГИБЛИ • НАБЛЮДЕНИЕ: %s", chosen.Name)
	end
	if cam.CameraType == Enum.CameraType.Custom and cam.CameraSubject ~= chosen.Humanoid then
		cam.CameraSubject = chosen.Humanoid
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
	_noticeLabel.Visible = true
	task.delay(4.0, function()
		if _noticeSeq == seq and _noticeLabel ~= nil then
			_noticeLabel.Visible = false
		end
	end)
end

local function refreshKeypadDisplay()
	if _keypadDisplay ~= nil then
		local chars: { string } = {}
		for i = 1, 4 do
			local ch = string.sub(_enteredCode, i, i)
			table.insert(chars, if ch ~= "" then ch else "_")
		end
		_keypadDisplay.Text = table.concat(chars, "  ")
	end
	if _keypadHint ~= nil then
		if _radioHintCode ~= nil and _radioHintCode ~= "" then
			_keypadHint.Text = "Код из Архива: " .. _radioHintCode
		else
			_keypadHint.Text = "Собери 4 цифры в Архиве"
		end
	end
end

local function setKeypadOpen(open: boolean)
	if _keypadModal == nil then
		return
	end
	_keypadModal.Visible = open
	if open then
		_enteredCode = ""
		if _keypadError ~= nil then
			_keypadError.Text = ""
		end
		refreshKeypadDisplay()
	end
end

local function bindCrouchKey(shouldBind: boolean)
	if shouldBind == _crouchBound then
		return
	end
	_crouchBound = shouldBind
	if shouldBind then
		ContextActionService:BindAction(CROUCH_ACTION, function(_name, inputState)
			if inputState == Enum.UserInputState.Begin and _isActive and not _isHiding then
				toggleCrouchLocal()
				return Enum.ContextActionResult.Sink
			end
			return Enum.ContextActionResult.Pass
		end, false, Enum.KeyCode.C, Enum.KeyCode.LeftShift, Enum.KeyCode.LeftControl)
	else
		ContextActionService:UnbindAction(CROUCH_ACTION)
	end
end

local function buildGui(playerGui: PlayerGui)
	local existing = playerGui:FindFirstChild("ArchiveMinigameUI")
	if existing ~= nil then
		existing:Destroy()
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "ArchiveMinigameUI"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 15
	gui.Parent = playerGui
	_trove:Add(gui)
	_gui = gui

	-- Компактная панель шифра и скрытности слева сверху
	local panel = Instance.new("Frame")
	panel.Name = "ArchivePanel"
	panel.Visible = false
	panel.Position = UDim2.fromScale(0.015, 0.21)
	panel.Size = UDim2.fromScale(0.27, 0.24)
	panel.BackgroundColor3 = PALETTE.Paper
	panel.BorderSizePixel = 0
	panel.Parent = gui
	addCorner(panel, 10)
	addStroke(panel, PALETTE.DarkWood, 2.5)
	_panel = panel

	local header = Instance.new("TextLabel")
	header.Name = "HeaderLabel"
	header.Position = UDim2.fromScale(0.04, 0.05)
	header.Size = UDim2.fromScale(0.92, 0.21)
	header.BackgroundColor3 = PALETTE.DarkWood
	header.Font = Enum.Font.Code
	header.TextScaled = true
	header.TextColor3 = PALETTE.CreamText
	header.Text = "АРХИВ • КОД ВЫШКИ"
	header.Parent = panel
	addCorner(header, 6)
	addTextConstraint(header, 10, 17)

	local slotsRow = Instance.new("Frame")
	slotsRow.Name = "SlotsRow"
	slotsRow.Position = UDim2.fromScale(0.04, 0.30)
	slotsRow.Size = UDim2.fromScale(0.92, 0.38)
	slotsRow.BackgroundTransparency = 1
	slotsRow.Parent = panel

	local grid = Instance.new("UIGridLayout")
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.HorizontalAlignment = Enum.HorizontalAlignment.Center
	grid.VerticalAlignment = Enum.VerticalAlignment.Center
	grid.CellSize = UDim2.fromScale(0.22, 0.90)
	grid.CellPadding = UDim2.fromScale(0.03, 0)
	grid.Parent = slotsRow

	table.clear(_slotLabels)
	for i = 1, 4 do
		local slot = Instance.new("TextLabel")
		slot.Name = "Slot_" .. i
		slot.LayoutOrder = i
		slot.BackgroundColor3 = Color3.fromRGB(64, 54, 46)
		slot.Font = Enum.Font.Code
		slot.TextScaled = true
		slot.TextColor3 = PALETTE.CreamText
		slot.Text = "?"
		slot.Parent = slotsRow
		addCorner(slot, 6)
		addStroke(slot, PALETTE.DarkWood, 1.5)
		addTextConstraint(slot, 12, 22)
		table.insert(_slotLabels, slot)
	end

	local statusLbl = Instance.new("TextLabel")
	statusLbl.Name = "StatusLabel"
	statusLbl.Position = UDim2.fromScale(0.04, 0.72)
	statusLbl.Size = UDim2.fromScale(0.92, 0.22)
	statusLbl.BackgroundColor3 = PALETTE.Amber
	statusLbl.Font = Enum.Font.GothamBold
	statusLbl.TextScaled = true
	statusLbl.TextColor3 = PALETTE.CreamText
	statusLbl.Text = "ШУМНО • ПРИСЯДЬ"
	statusLbl.Parent = panel
	addCorner(statusLbl, 6)
	addTextConstraint(statusLbl, 9, 15)
	_statusLabel = statusLbl

	-- Крупная сенсорная кнопка приседания справа выше кнопки прыжка
	local crouchBtn = Instance.new("TextButton")
	crouchBtn.Name = "CrouchButton"
	crouchBtn.Visible = false
	crouchBtn.ZIndex = 30
	crouchBtn.Position = UDim2.fromScale(0.79, 0.44)
	crouchBtn.Size = UDim2.fromScale(0.18, 0.11)
	crouchBtn.BackgroundColor3 = PALETTE.DarkWood
	crouchBtn.Font = Enum.Font.GothamBold
	crouchBtn.TextScaled = true
	crouchBtn.TextColor3 = PALETTE.CreamText
	crouchBtn.Text = "ПРИСЕСТЬ (ТИХО)"
	crouchBtn.Parent = gui
	addCorner(crouchBtn, 10)
	addStroke(crouchBtn, PALETTE.Paper, 2)
	addTextConstraint(crouchBtn, 10, 17)
	_crouchBtn = crouchBtn

	_trove:Connect(crouchBtn.Activated, function()
		toggleCrouchLocal()
	end)

	-- Кнопка выхода из шкафа
	local exitLockerBtn = Instance.new("TextButton")
	exitLockerBtn.Name = "ExitLockerButton"
	exitLockerBtn.Visible = false
	exitLockerBtn.AnchorPoint = Vector2.new(0.5, 1)
	exitLockerBtn.Position = UDim2.fromScale(0.5, 0.84)
	exitLockerBtn.Size = UDim2.fromScale(0.28, 0.09)
	exitLockerBtn.BackgroundColor3 = PALETTE.IceBlue
	exitLockerBtn.Font = Enum.Font.GothamBold
	exitLockerBtn.TextScaled = true
	exitLockerBtn.TextColor3 = PALETTE.CreamText
	exitLockerBtn.Text = "ВЫЙТИ ИЗ ШКАФА"
	exitLockerBtn.Parent = gui
	addCorner(exitLockerBtn, 10)
	addStroke(exitLockerBtn, PALETTE.Paper, 2)
	addTextConstraint(exitLockerBtn, 11, 20)
	_exitLockerBtn = exitLockerBtn

	_trove:Connect(exitLockerBtn.Activated, function()
		if _isActive and _isHiding then
			sendAction({ Kind = "ExitLocker" })
		end
	end)

	-- Панель наблюдателя для погибших игроков
	local specBar = Instance.new("Frame")
	specBar.Name = "SpectateBar"
	specBar.Visible = false
	specBar.AnchorPoint = Vector2.new(0.5, 1)
	specBar.Position = UDim2.fromScale(0.5, 0.86)
	specBar.Size = UDim2.fromScale(0.56, 0.085)
	specBar.BackgroundColor3 = PALETTE.DarkWood
	specBar.BorderSizePixel = 0
	specBar.Parent = gui
	addCorner(specBar, 10)
	addStroke(specBar, PALETTE.SovietRed, 2)
	_spectateBar = specBar

	local specLbl = Instance.new("TextLabel")
	specLbl.Name = "SpectateLabel"
	specLbl.Position = UDim2.fromScale(0.03, 0.1)
	specLbl.Size = UDim2.fromScale(0.66, 0.8)
	specLbl.BackgroundTransparency = 1
	specLbl.Font = Enum.Font.GothamBold
	specLbl.TextScaled = true
	specLbl.TextColor3 = PALETTE.CreamText
	specLbl.TextXAlignment = Enum.TextXAlignment.Left
	specLbl.Text = "ВЫ ПОГИБЛИ • НАБЛЮДЕНИЕ"
	specLbl.Parent = specBar
	addTextConstraint(specLbl, 9, 17)
	_spectateLabel = specLbl

	local nextBtn = Instance.new("TextButton")
	nextBtn.Name = "NextTargetButton"
	nextBtn.Position = UDim2.fromScale(0.71, 0.12)
	nextBtn.Size = UDim2.fromScale(0.26, 0.76)
	nextBtn.BackgroundColor3 = PALETTE.IceBlue
	nextBtn.Font = Enum.Font.GothamBold
	nextBtn.TextScaled = true
	nextBtn.TextColor3 = PALETTE.CreamText
	nextBtn.Text = "СЛЕД. ИГРОК"
	nextBtn.Parent = specBar
	addCorner(nextBtn, 8)
	addTextConstraint(nextBtn, 9, 15)

	_trove:Connect(nextBtn.Activated, function()
		local targets = getSpectateTargets()
		if _isDead and #targets > 0 then
			_spectateIndex = (_spectateIndex % #targets) + 1
			updateSpectatorCamera()
		end
	end)

	-- Модальное окно кодового телепорта к 4-й игре (Радиовышка)
	local modal = Instance.new("Frame")
	modal.Name = "KeypadModal"
	modal.Visible = false
	modal.AnchorPoint = Vector2.new(0.5, 0.5)
	modal.Position = UDim2.fromScale(0.5, 0.5)
	modal.Size = UDim2.fromScale(0.34, 0.62)
	modal.BackgroundColor3 = PALETTE.DarkWood
	modal.BorderSizePixel = 0
	modal.Parent = gui
	addCorner(modal, 12)
	addStroke(modal, PALETTE.Paper, 2.5)
	local aspect = Instance.new("UIAspectRatioConstraint")
	aspect.AspectRatio = 0.78
	aspect.Parent = modal
	_keypadModal = modal

	local kpTitle = Instance.new("TextLabel")
	kpTitle.Position = UDim2.fromScale(0.05, 0.03)
	kpTitle.Size = UDim2.fromScale(0.72, 0.09)
	kpTitle.BackgroundTransparency = 1
	kpTitle.Font = Enum.Font.GothamBold
	kpTitle.TextScaled = true
	kpTitle.TextColor3 = PALETTE.CreamText
	kpTitle.TextXAlignment = Enum.TextXAlignment.Left
	kpTitle.Text = "КОД РАДИОВЫШКИ"
	kpTitle.Parent = modal
	addTextConstraint(kpTitle, 11, 18)

	local closeBtn = Instance.new("TextButton")
	closeBtn.Position = UDim2.fromScale(0.80, 0.03)
	closeBtn.Size = UDim2.fromScale(0.15, 0.09)
	closeBtn.BackgroundColor3 = PALETTE.SovietRed
	closeBtn.Font = Enum.Font.GothamBold
	closeBtn.TextScaled = true
	closeBtn.TextColor3 = PALETTE.CreamText
	closeBtn.Text = "X"
	closeBtn.Parent = modal
	addCorner(closeBtn, 6)
	addTextConstraint(closeBtn, 11, 18)
	_trove:Connect(closeBtn.Activated, function()
		setKeypadOpen(false)
	end)

	local display = Instance.new("TextLabel")
	display.Name = "CodeDisplay"
	display.Position = UDim2.fromScale(0.06, 0.14)
	display.Size = UDim2.fromScale(0.88, 0.13)
	display.BackgroundColor3 = Color3.fromRGB(22, 30, 24)
	display.Font = Enum.Font.Code
	display.TextScaled = true
	display.TextColor3 = Color3.fromRGB(130, 240, 155)
	display.Text = "_  _  _  _"
	display.Parent = modal
	addCorner(display, 8)
	addStroke(display, Color3.fromRGB(80, 140, 95), 1.5)
	addTextConstraint(display, 14, 26)
	_keypadDisplay = display

	local hint = Instance.new("TextLabel")
	hint.Name = "HintLabel"
	hint.Position = UDim2.fromScale(0.06, 0.28)
	hint.Size = UDim2.fromScale(0.88, 0.07)
	hint.BackgroundTransparency = 1
	hint.Font = Enum.Font.Code
	hint.TextScaled = true
	hint.TextColor3 = PALETTE.Paper
	hint.Text = "Найдено: ? ? ? ?"
	hint.Parent = modal
	addTextConstraint(hint, 9, 15)
	_keypadHint = hint

	local errLbl = Instance.new("TextLabel")
	errLbl.Name = "ErrorLabel"
	errLbl.Position = UDim2.fromScale(0.06, 0.35)
	errLbl.Size = UDim2.fromScale(0.88, 0.07)
	errLbl.BackgroundTransparency = 1
	errLbl.Font = Enum.Font.GothamBold
	errLbl.TextScaled = true
	errLbl.TextColor3 = Color3.fromRGB(255, 110, 100)
	errLbl.Text = ""
	errLbl.Parent = modal
	addTextConstraint(errLbl, 8, 14)
	_keypadError = errLbl

	local padFrame = Instance.new("Frame")
	padFrame.Position = UDim2.fromScale(0.06, 0.43)
	padFrame.Size = UDim2.fromScale(0.88, 0.53)
	padFrame.BackgroundTransparency = 1
	padFrame.Parent = modal

	local padGrid = Instance.new("UIGridLayout")
	padGrid.SortOrder = Enum.SortOrder.LayoutOrder
	padGrid.HorizontalAlignment = Enum.HorizontalAlignment.Center
	padGrid.VerticalAlignment = Enum.VerticalAlignment.Center
	padGrid.CellSize = UDim2.fromScale(0.30, 0.22)
	padGrid.CellPadding = UDim2.fromScale(0.04, 0.03)
	padGrid.Parent = padFrame

	local keys = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "СБР", "0", "ОК" }
	for idx, keyLabel in ipairs(keys) do
		local btn = Instance.new("TextButton")
		btn.Name = "Key_" .. keyLabel
		btn.LayoutOrder = idx
		btn.Font = Enum.Font.GothamBold
		btn.TextScaled = true
		btn.TextColor3 = PALETTE.CreamText
		btn.Text = keyLabel
		if keyLabel == "СБР" then
			btn.BackgroundColor3 = PALETTE.SovietRed
		elseif keyLabel == "ОК" then
			btn.BackgroundColor3 = PALETTE.PineGreen
		else
			btn.BackgroundColor3 = Color3.fromRGB(78, 64, 52)
		end
		btn.Parent = padFrame
		addCorner(btn, 8)
		addTextConstraint(btn, 11, 22)

		_trove:Connect(btn.Activated, function()
			if keyLabel == "СБР" then
				_enteredCode = ""
				if _keypadError ~= nil then
					_keypadError.Text = ""
				end
				refreshKeypadDisplay()
			elseif keyLabel == "ОК" then
				if #_enteredCode == 4 then
					sendAction({ Kind = "SubmitRadioCode", Code = _enteredCode })
				elseif _keypadError ~= nil then
					_keypadError.Text = "Введите все 4 цифры!"
				end
			else
				if #_enteredCode < 4 then
					_enteredCode ..= keyLabel
					refreshKeypadDisplay()
				end
			end
		end)
	end

	-- Нижний тост (не перекрывает ObjectiveCard сверху)
	local notice = Instance.new("TextLabel")
	notice.Name = "ArchiveNotice"
	notice.Visible = false
	notice.AnchorPoint = Vector2.new(0.5, 1)
	notice.Position = UDim2.fromScale(0.5, 0.95)
	notice.Size = UDim2.fromScale(0.52, 0.06)
	notice.BackgroundColor3 = PALETTE.DarkWood
	notice.Font = Enum.Font.GothamBold
	notice.TextScaled = true
	notice.TextColor3 = PALETTE.CreamText
	notice.Text = ""
	notice.Parent = gui
	addCorner(notice, 8)
	addStroke(notice, PALETTE.Paper, 1.5)
	addTextConstraint(notice, 10, 18)
	_noticeLabel = notice
end

local function applyState(data: { [string]: any })
	local active = data.Active == true
	_isActive = active
	bindCrouchKey(active)

	if _panel ~= nil then
		_panel.Visible = active
	end

	if typeof(data.Notice) == "string" and data.Notice ~= "" then
		local alert = data.Result == "Defeat"
			or string.find(data.Notice, "ТРЕВОГА") ~= nil
			or string.find(data.Notice, "воздух") ~= nil
		showNotice(data.Notice, alert)
	end

	if typeof(data.RadioHintCode) == "string" then
		_radioHintCode = data.RadioHintCode
	elseif typeof(data.RadioTowerCode) == "string" then
		_radioHintCode = data.RadioTowerCode
	end

	if data.CloseKeypad == true then
		setKeypadOpen(false)
	elseif data.OpenRadioKeypad == true then
		setKeypadOpen(true)
	end

	if typeof(data.KeypadError) == "string" and _keypadError ~= nil then
		_keypadError.Text = data.KeypadError
		_enteredCode = ""
		refreshKeypadDisplay()
		AudioController.PlaySfx("ShopError")
	end

	if data.Result == "Victory" then
		AudioController.PlaySfx("Victory")
	elseif data.Result == "Defeat" then
		AudioController.PlaySfx("Defeat")
	end

	if not active then
		_isCrouching = false
		_isHiding = false
		_isDead = false
		_hasAllyBot = false
		table.clear(_aliveUserIds)
		applyCrouchPose(false)
		updateSpectatorCamera()
		if _crouchBtn ~= nil then
			_crouchBtn.Visible = false
		end
		if _exitLockerBtn ~= nil then
			_exitLockerBtn.Visible = false
		end
		if _spectateBar ~= nil then
			_spectateBar.Visible = false
		end
		return
	end

	_isCrouching = data.IsCrouching == true
	_isHiding = data.IsHiding == true
	_isDead = data.IsDead == true
	_hasAllyBot = data.HasAllyBot == true
	if typeof(data.AliveUserIds) == "table" then
		_aliveUserIds = data.AliveUserIds :: { number }
	end
	applyCrouchPose(_isCrouching and not _isHiding and not _isDead)
	updateSpectatorCamera()

	if _crouchBtn ~= nil then
		_crouchBtn.Visible = not _isHiding and not _isDead
		if _isCrouching then
			_crouchBtn.Text = "ВСТАТЬ"
			_crouchBtn.BackgroundColor3 = PALETTE.PineGreen
		else
			_crouchBtn.Text = "ПРИСЕСТЬ (ТИХО)"
			_crouchBtn.BackgroundColor3 = PALETTE.DarkWood
		end
	end

	if _exitLockerBtn ~= nil then
		_exitLockerBtn.Visible = _isHiding and not _isDead
	end

	if _spectateBar ~= nil then
		_spectateBar.Visible = _isDead
	end

	if typeof(data.FoundSlots) == "table" then
		local slots = data.FoundSlots :: { number }
		for i = 1, 4 do
			local val = slots[i] or -1
			_foundSlots[i] = val
			local lbl = _slotLabels[i]
			if lbl ~= nil then
				if val >= 0 then
					lbl.Text = tostring(val)
					lbl.BackgroundColor3 = PALETTE.PineGreen
				else
					lbl.Text = "?"
					lbl.BackgroundColor3 = Color3.fromRGB(64, 54, 46)
				end
			end
		end
		refreshKeypadDisplay()
	end

	if _statusLabel ~= nil then
		local monsterAlert = data.MonsterAlert == true
		local hideRem = if typeof(data.HideRemaining) == "number" then data.HideRemaining else 0
		if _isDead then
			_statusLabel.Text = "ПОГИБ • НАБЛЮДЕНИЕ"
			_statusLabel.BackgroundColor3 = PALETTE.SovietRed
		elseif _isHiding then
			_statusLabel.Text = string.format("В ШКАФУ • %dс", math.ceil(hideRem))
			_statusLabel.BackgroundColor3 = if hideRem <= 4
				then PALETTE.SovietRed
				else PALETTE.IceBlue
		elseif monsterAlert then
			_statusLabel.Text = "МОНСТР УСЛЫШАЛ!"
			_statusLabel.BackgroundColor3 = PALETTE.SovietRed
		elseif _isCrouching then
			_statusLabel.Text = "ТИХО • ПРИСЕД"
			_statusLabel.BackgroundColor3 = PALETTE.PineGreen
		else
			_statusLabel.Text = "ШУМНО • ХОДЬБА"
			_statusLabel.BackgroundColor3 = PALETTE.Amber
		end
	end
end

function ArchiveMinigameController.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function ArchiveMinigameController.Start()
	local localPlayer = Players.LocalPlayer
	local playerGui = SafeWait.WaitForChildWarn(localPlayer, "PlayerGui")
	if playerGui == nil or not playerGui:IsA("PlayerGui") then
		return
	end

	buildGui(playerGui)

	local evt = RemoteNames.GetEvent(RemoteNames.Events.ArchiveStateChanged)
	if evt ~= nil then
		_trove:Connect(evt.OnClientEvent, function(payload: unknown)
			if typeof(payload) == "table" then
				applyState(payload :: { [string]: any })
			end
		end)
	end

	_trove:Add(function()
		bindCrouchKey(false)
		applyCrouchPose(false)
	end)
end

function ArchiveMinigameController.Destroy()
	_trove:Clean()
end

return ArchiveMinigameController
