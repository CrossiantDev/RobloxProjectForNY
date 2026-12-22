--!strict
-- Склад #66. Операторы сидят в кабинете: вся рабочая информация и реальные действия
-- лежат на трёх физических мониторах (WarehouseMonitors). У Бегуна остаётся только
-- обязательный ввод кода и снятие зажимов, без подсказок, маршрута и панелей.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local InputController = require(script.Parent.InputController)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local ClampTiming = require(ReplicatedStorage.Shared.Util.ClampTiming)
local WH_CFG = require(ReplicatedStorage.Shared.Config.MinigameConfig).Warehouse
local SafeWait = require(ReplicatedStorage.Shared.Util.SafeWait)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Office = require(script.Parent.Parent.Util.WarehouseOffice)
local Monitors = require(script.Parent.Parent.Util.WarehouseMonitors)
local LockerView = require(script.Parent.Parent.Util.WarehouseLockerView)

local WarehouseMinigameController = {}

local PALETTE = {
	Paper = Color3.fromRGB(237, 228, 205),
	DarkWood = Color3.fromRGB(46, 34, 26),
	PanelBg = Color3.fromRGB(28, 24, 21),
	SovietRed = Color3.fromRGB(179, 38, 30),
	PineGreen = Color3.fromRGB(46, 125, 70),
	Amber = Color3.fromRGB(214, 152, 42),
	RadarBg = Color3.fromRGB(14, 26, 22),
	Ink = Color3.fromRGB(28, 22, 18),
	CreamText = Color3.fromRGB(244, 236, 214),
}

local _trove = Trove.new()
local _initialized = false

local _debugRolesRow: Frame? = nil

-- Временный отладочный переключатель свободного курсора (только вместе с DebugRolesRow)
local _cursorToggleBtn: TextButton? = nil
local _cursorFree = false
local _savedMouse: { Behavior: Enum.MouseBehavior, Icon: boolean }? = nil

local function applyCursorFree()
	if UserInputService.MouseBehavior ~= Enum.MouseBehavior.Default then
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	end
	if not UserInputService.MouseIconEnabled then
		UserInputService.MouseIconEnabled = true
	end
end

local function refreshCursorToggle()
	local btn = _cursorToggleBtn
	if btn == nil then
		return
	end
	btn.Text = if _cursorFree
		then "M · Курсор: СВОБОДЕН"
		else "M · Курсор: ЗАХВАТ"
	btn.BackgroundColor3 = if _cursorFree then PALETTE.PineGreen else PALETTE.DarkWood
end

-- Повторное нажатие возвращает тот захват, который был до освобождения.
local function setCursorFree(free: boolean)
	if free == _cursorFree then
		return
	end
	if free then
		_savedMouse = {
			Behavior = UserInputService.MouseBehavior,
			Icon = UserInputService.MouseIconEnabled,
		}
		_cursorFree = true
		applyCursorFree()
	else
		_cursorFree = false
		local saved = _savedMouse
		_savedMouse = nil
		if saved ~= nil then
			UserInputService.MouseBehavior = saved.Behavior
			UserInputService.MouseIconEnabled = saved.Icon
		end
	end
	refreshCursorToggle()
end

local function toggleCursorFree()
	if _debugRolesRow == nil or not _debugRolesRow.Visible then
		return
	end
	setCursorFree(not _cursorFree)
end

-- Кинематографичный переход смены ролей на чёрном экране
local _transitionGui: ScreenGui? = nil
local _transitionCurtain: Frame? = nil
local _transitionTextBox: Frame? = nil
local _transitionCountLabel: TextLabel? = nil
local _transitionNextLabel: TextLabel? = nil
local _transitionRoleLabel: TextLabel? = nil
local _transitionTween: Tween? = nil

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
local _clampArmed = false
local _inRoleTransition = false
local _lastRole = ""
local _lastState: { [string]: any }? = nil

-- Кабинет оператора: Office держит комнату и камеру, Monitors держит стекло.
local _officeRole = ""
local _monitors: Monitors.Kit? = nil
local _monitorsBuilding = false
local _breachShown = false

local function sendAction(payload: { [string]: any })
	local evt = RemoteNames.GetEvent(RemoteNames.Events.MinigameAction)
	if evt ~= nil then
		evt:FireServer(payload)
	end
end

-- Скрывает оверлей взлома и синхронно снимает его модальный захват touch,
-- чтобы отложенный сигнал Visible не сработал уже после Office.Start.
local function closeLockpickOverlay()
	if _lockpickOverlay ~= nil then
		_lockpickOverlay.Visible = false
		InputController.SyncModal(_lockpickOverlay, false)
	end
	_lockpickVisible = false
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
		or not _clampArmed
		or _clampId == nil
		or Workspace:GetAttribute("Paused")
		or os.clock() - _lastClampSent < 0.14
	then
		return
	end
	_lastClampSent = os.clock()
	sendAction({ Action = "ClampAttempt", ClampId = _clampId })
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

-- ------------------------------------------------------------------ кабинет

local function stopOffice()
	closeLockpickOverlay()
	local kit = _monitors
	_monitors = nil
	local hadRole = _officeRole
	_officeRole = ""
	if hadRole ~= "" then
		Office.Stop()
	end
	if kit ~= nil then
		-- Destroy мониторов также шлёт SelectCamera 0 и очищает живые камеры.
		kit.Destroy()
	end
end

local function startOffice(role: string)
	-- Оператор не должен видеть lockpick-оверлей Бегуна: снимаем его до
	-- Office.Start, пока Office/кабинет ещё не удерживают TouchControlsEnabled.
	closeLockpickOverlay()
	if _officeRole == role and (_monitors ~= nil or _monitorsBuilding) then
		return
	end
	stopOffice()
	local screens = Office.Start(role)
	if #screens < 3 then
		warn("[WarehouseMonitors] Office.Start returned no screens for", role)
		return
	end
	_officeRole = role
	_monitorsBuilding = true
	local ok, result = pcall(Monitors.Build, screens, role, {
		SendAction = sendAction,
	})
	_monitorsBuilding = false
	if not ok then
		warn("[WarehouseMonitors] Build failed:", result)
		_monitors = nil
		return
	end
	_monitors = result :: Monitors.Kit?
	if _monitors ~= nil and role == "Dispatcher" then
		-- Ответ сервера на SelectCamera не должен застать _monitors == nil,
		-- иначе startOffice пересоберёт и продублирует мониторы.
		sendAction({ Action = "SelectCamera", CameraIndex = 1 })
	end
end

-- Прорыв Дежурного: локальная сцена в кабинете стартует по серверной метке времени.
local function syncBreach()
	local stamp = Workspace:GetAttribute("WarehouseBreachAt")
	if typeof(stamp) ~= "number" then
		_breachShown = false
		return
	end
	if _breachShown or _officeRole == "" then
		return
	end
	_breachShown = true
	Office.Breach(stamp :: number)
end

local function syncOffice(data: { [string]: any })
	local role = tostring(data.Role or "Spectator")
	local operator = role == "Dispatcher" or role == "Coordinator"
	local downed = Players.LocalPlayer:GetAttribute("IsDowned") == true
	local seated = data.Active == true
		and operator
		and not downed
		and data.Briefing ~= true
		and not _inRoleTransition

	if not seated then
		stopOffice()
		return
	end

	startOffice(role)
	syncBreach()
	if _monitors ~= nil then
		_monitors.Update(data)
	end
end

-- ------------------------------------------------------------------ интерфейс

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

	-- Кнопки быстрого переключения ролей для соло-теста в Studio
	local debugRow = Instance.new("Frame")
	debugRow.Name = "DebugRolesRow"
	debugRow.Visible = false
	debugRow.AnchorPoint = Vector2.new(0.5, 1)
	debugRow.Size = UDim2.fromScale(0.56, 0.055)
	debugRow.Position = UDim2.fromScale(0.5, 0.985)
	debugRow.BackgroundTransparency = 1
	debugRow.Parent = gui
	_debugRolesRow = debugRow

	local roleSpecs = {
		{ Id = "Runner", Title = "Бегун" },
		{ Id = "Dispatcher", Title = "Дисп." },
		{ Id = "Coordinator", Title = "Коорд." },
	}
	for idx, spec in ipairs(roleSpecs) do
		local rBtn = Instance.new("TextButton")
		rBtn.Name = "Switch_" .. spec.Id
		rBtn.Size = UDim2.fromScale(0.235, 1)
		rBtn.Position = UDim2.fromScale((idx - 1) * 0.245, 0)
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

	-- Кнопка освобождения курсора: роли нажимаются мышью, M возвращает захват
	local cursorBtn = Instance.new("TextButton")
	cursorBtn.Name = "CursorToggle"
	cursorBtn.Size = UDim2.fromScale(0.255, 1)
	cursorBtn.Position = UDim2.fromScale(0.745, 0)
	cursorBtn.BackgroundColor3 = PALETTE.DarkWood
	cursorBtn.TextColor3 = PALETTE.CreamText
	cursorBtn.Font = Enum.Font.GothamBold
	cursorBtn.TextScaled = true
	cursorBtn.Modal = true
	cursorBtn.Parent = debugRow
	addCorner(cursorBtn, 6)
	addStroke(cursorBtn, PALETTE.Amber, 1)
	addTextConstraint(cursorBtn, 9, 14)
	_cursorToggleBtn = cursorBtn
	refreshCursorToggle()
	_trove:Connect(cursorBtn.Activated, toggleCursorFree)

	-- Чёрная шторка смены ролей после доставки коробки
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

	-- Окно взлома пломбы Бегуна: обязательные действия, без подсказок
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
	_trove:Add(InputController.BindModal(overlay, function(): boolean
		return Office.IsActive()
	end))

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
	undo.Modal = true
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
		closeLockpickOverlay()
		sendAction({ Action = "CloseLockpick" })
	end)
end

local function resetRunnerUi()
	closeLockpickOverlay()
	_enteredDigits = ""
	_clampId = nil
	_clampArmed = false
	setCursorFree(false)
	if _debugRolesRow ~= nil then
		_debugRolesRow.Visible = false
	end
end

local function applyState(data: { [string]: any })
	if data.MinigameId ~= "Warehouse" then
		return
	end
	_lastState = data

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
		stopOffice()
		resetRunnerUi()
		_lastRole = ""
		return
	end

	if _inRoleTransition then
		stopOffice()
		resetRunnerUi()
		return
	end

	local role = tostring(data.Role or "Spectator")
	if role ~= _lastRole then
		_lastRole = role
	end

	syncOffice(data)

	-- Кнопки переключения ролей для соло-теста в Studio
	if _debugRolesRow ~= nil then
		local showDebug = data.CanDebugSwitchRoles == true and data.LockpickOpen ~= true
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

	-- Окно взлома пломбы Бегуна: единственный экранный интерфейс склада
	local codeSolved = data.CodeSolved == true
	local shouldOpen = data.LockpickOpen == true and role == "Runner"
	local wasOpen = _lockpickVisible
	local wasArmed = _clampArmed
	_lockpickVisible = shouldOpen

	-- Зажимы доступны только пока зажим взведён и сервер выдал ClampId.
	-- После попытки зажима авторизация сбрасывается: снова нужен код.
	local clampReady = shouldOpen
		and (data.ClampReady == true or codeSolved)
		and typeof(data.ClampId) == "number"
	_clampArmed = clampReady
	_clampId = if clampReady then data.ClampId else nil
	if _clampId and typeof(data.ClampOrigin) == "number" and typeof(data.ZoneStart) == "number" then
		_clampOrigin = data.ClampOrigin
		if _clampZone then
			_clampZone.Position = UDim2.fromScale(data.ZoneStart, 0)
		end
	end

	if _lockpickOverlay ~= nil then
		_lockpickOverlay.Visible = shouldOpen
		InputController.SyncModal(_lockpickOverlay, shouldOpen)
	end
	if shouldOpen then
		-- Ввод кода возвращается и при переоткрытии панели, и при сбросе зажима.
		if not wasOpen or (wasArmed and not clampReady) then
			_enteredDigits = ""
			refreshCodeDisplay()
		end
		local crateIndex = tonumber(data.CrateIndex) or 0
		local crateSector = tostring(data.CrateSector or "?")
		local clampsDone = tonumber(data.ClampsDone) or 0
		local clampsReq = tonumber(data.ClampsRequired) or 3
		if _lockpickTitle ~= nil then
			_lockpickTitle.Text = string.format(
				"ПЛОМБА ЯЩИКА №%d (СЕКТОР %s)",
				crateIndex,
				crateSector
			)
		end
		if _codeSection ~= nil then
			_codeSection.Visible = not clampReady
		end
		if _clampSection ~= nil then
			_clampSection.Visible = clampReady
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
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui
	LockerView.Attach(playerGui, sendAction, _trove)

	local stateEvt = RemoteNames.GetEvent(RemoteNames.Events.MinigameStateChanged)
	if stateEvt ~= nil then
		_trove:Connect(stateEvt.OnClientEvent, function(payload: unknown)
			if typeof(payload) == "table" then
				applyState(payload :: { [string]: any })
			end
		end)
	end

	-- M (по KeyCode, работает и на русской раскладке) освобождает курсор для выбора роли
	_trove:Connect(UserInputService.InputBegan, function(input: InputObject, processed: boolean)
		if processed or input.KeyCode ~= Enum.KeyCode.M then
			return
		end
		toggleCursorFree()
	end)

	-- Камера и кабинет не должны возвращать захват, пока курсор освобождён
	_trove:Connect(RunService.RenderStepped, function(_dt: number)
		if _cursorFree then
			applyCursorFree()
		end
	end)

	-- Прорыв может начаться раньше, чем оператор окажется в кабинете
	_trove:Connect(Workspace:GetAttributeChangedSignal("WarehouseBreachAt"), syncBreach)

	-- Оглушённый оператор теряет пульты, после подъёма кабинет возвращается
	_trove:Connect(Players.LocalPlayer:GetAttributeChangedSignal("IsDowned"), function()
		local state = _lastState
		if state ~= nil then
			syncOffice(state)
		end
	end)

	-- Движение бегунка калибровки зажимов
	_trove:Connect(RunService.RenderStepped, function(_dt: number)
		if
			not _lockpickVisible
			or not _clampArmed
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
	setCursorFree(false)
	stopTransitionTween()
	stopOffice()
	_trove:Clean()
end

return WarehouseMinigameController
