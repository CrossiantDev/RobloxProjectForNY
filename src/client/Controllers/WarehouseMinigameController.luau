--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local SafeWait = require(ReplicatedStorage.Shared.Util.SafeWait)
local Trove = require(ReplicatedStorage.Packages.Trove)

local WarehouseMinigameController = {}

local PALETTE = {
	Paper = Color3.fromRGB(237, 228, 205),
	DarkWood = Color3.fromRGB(46, 34, 26),
	PanelBg = Color3.fromRGB(32, 26, 22),
	SovietRed = Color3.fromRGB(179, 38, 30),
	PineGreen = Color3.fromRGB(46, 125, 70),
	Amber = Color3.fromRGB(214, 152, 42),
	Ink = Color3.fromRGB(28, 22, 18),
	CreamText = Color3.fromRGB(244, 236, 214),
}

local ROLE_TITLES: { [string]: string } = {
	Runner = "РОЛЬ: БЕГУН (СКЛАД)",
	Dispatcher = "РОЛЬ: ДИСПЕТЧЕР ВОРОТ",
	Coordinator = "РОЛЬ: КООРДИНАТОР",
	Spectator = "НАБЛЮДАТЕЛЬ",
}

local _trove = Trove.new()
local _initialized = false

local _gui: ScreenGui? = nil
local _rolePanel: Frame? = nil
local _roleHeader: TextLabel? = nil
local _roleBody: TextLabel? = nil
local _controlsRow: Frame? = nil
local _debugRolesRow: Frame? = nil
local _noticeLabel: TextLabel? = nil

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

local function rebuildQuickControls(role: string, data: { [string]: any })
	if _controlsRow == nil then
		return
	end
	for _, child in ipairs(_controlsRow:GetChildren()) do
		if child:IsA("TextButton") then
			child:Destroy()
		end
	end

	if role == "Dispatcher" then
		_controlsRow.Visible = true
		local gates = data.Gates :: { boolean }?
		local labels = { "В1 А-Б", "В2 А-В", "В3 Б-Г", "В4 В-Г" }
		for i = 1, 4 do
			local isOpen = gates == nil or gates[i] ~= false
			local btn = Instance.new("TextButton")
			btn.Name = "GateBtn_" .. i
			btn.Size = UDim2.fromScale(0.235, 1)
			btn.Position = UDim2.fromScale((i - 1) * 0.255, 0)
			btn.BackgroundColor3 = if isOpen then PALETTE.PineGreen else PALETTE.SovietRed
			btn.TextColor3 = PALETTE.CreamText
			btn.Font = Enum.Font.GothamBold
			btn.TextScaled = true
			btn.Modal = true
			btn.Text = string.format("%s\n%s", labels[i], if isOpen then "ОТКР" else "ЗАКР")
			btn.Parent = _controlsRow
			addCorner(btn, 6)
			addTextConstraint(btn, 10, 16)
			btn.Activated:Connect(function()
				sendAction({ Action = "ToggleGate", GateIndex = i })
			end)
		end
	elseif role == "Coordinator" then
		_controlsRow.Visible = true
		local cds = data.DecoyCooldowns :: { number }?
		local sectors = { "Сирена Б", "Сирена В", "Сирена Г" }
		for i = 1, 3 do
			local cd = if cds ~= nil then (cds[i] or 0) else 0
			local btn = Instance.new("TextButton")
			btn.Name = "DecoyBtn_" .. i
			btn.Size = UDim2.fromScale(0.315, 1)
			btn.Position = UDim2.fromScale((i - 1) * 0.34, 0)
			btn.BackgroundColor3 = if cd <= 0 then PALETTE.Amber else Color3.fromRGB(80, 72, 66)
			btn.TextColor3 = if cd <= 0 then PALETTE.Ink else PALETTE.CreamText
			btn.Font = Enum.Font.GothamBold
			btn.TextScaled = true
			btn.Modal = true
			btn.Text = if cd <= 0 then sectors[i] else string.format("%s\n%dс", sectors[i], cd)
			btn.Parent = _controlsRow
			addCorner(btn, 6)
			addTextConstraint(btn, 10, 16)
			btn.Activated:Connect(function()
				if cd <= 0 then
					sendAction({ Action = "TriggerDecoy", DecoyIndex = i })
				end
			end)
		end
	else
		_controlsRow.Visible = false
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
	rolePanel.Size = UDim2.fromScale(0.32, 0.24)
	rolePanel.Position = UDim2.fromScale(0.02, 0.14)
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
	addTextConstraint(roleBody, 11, 18)
	_roleBody = roleBody

	local controlsRow = Instance.new("Frame")
	controlsRow.Name = "QuickControls"
	controlsRow.Visible = false
	controlsRow.Size = UDim2.fromScale(0.94, 0.25)
	controlsRow.Position = UDim2.fromScale(0.03, 0.72)
	controlsRow.BackgroundTransparency = 1
	controlsRow.Parent = rolePanel
	_controlsRow = controlsRow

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
		addTextConstraint(rBtn, 10, 15)
		rBtn.Activated:Connect(function()
			sendAction({ Action = "DebugSwitchRole", Role = spec.Id })
		end)
	end

	-- 2. Баннер уведомлений
	local notice = Instance.new("TextLabel")
	notice.Name = "NoticeBanner"
	notice.Visible = false
	notice.Size = UDim2.fromScale(0.56, 0.08)
	notice.Position = UDim2.fromScale(0.22, 0.84)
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

	-- 3. Мобильное окно взлома пломбы посылки (центр экрана)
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
end

local function applyState(data: { [string]: any })
	_lastState = data
	if data.MinigameId ~= "Warehouse" then
		return
	end

	local active = data.Active == true
	if _rolePanel ~= nil then
		_rolePanel.Visible = active
	end

	if typeof(data.Notice) == "string" and data.Notice ~= "" then
		local isAlert = data.Feedback == "CodeFail" or data.Feedback == "ClampFail"
		showNotice(data.Notice, isAlert)
	end

	if not active then
		if _lockpickOverlay ~= nil then
			_lockpickOverlay.Visible = false
		end
		_lockpickVisible = false
		_enteredDigits = ""
		return
	end

	local role = tostring(data.Role or "Spectator")
	if _roleHeader ~= nil then
		_roleHeader.Text = ROLE_TITLES[role] or "СКЛАД #66"
	end

	local delivered = tonumber(data.Delivered) or 0
	local targetDel = tonumber(data.TargetDeliveries) or 4
	local crateSector = tostring(data.CrateSector or "?")
	local crateIndex = tonumber(data.CrateIndex) or 0
	local crateCode = tostring(data.CrateCode or "???")
	local clampsDone = tonumber(data.ClampsDone) or 0
	local clampsReq = tonumber(data.ClampsRequired) or 3
	local runnerSector = tostring(data.RunnerSector or "?")
	local runnerStatus = tostring(data.RunnerStatus or "")
	local monsterSector = tostring(data.MonsterSector or "?")

	if _roleBody ~= nil then
		if role == "Runner" then
			local taskLine = if data.Carrying == true
				then "НЕСИ ПОСЫЛКУ К ЛИФТУ (Сектор А)!"
				elseif data.HasCoordinator == true then string.format(
					"Цель: Сектор %s • Ящик №%d\nУзнай 3-значный код у Координатора!",
					crateSector,
					crateIndex
				)
				else string.format(
					"Цель: Сектор %s • Ящик №%d\nКод пломбы: %s (зажимы %d/%d)",
					crateSector,
					crateIndex,
					crateCode,
					clampsDone,
					clampsReq
				)
			_roleBody.Text =
				string.format("Посылки: %d/%d\n%s", delivered, targetDel, taskLine)
		elseif role == "Coordinator" then
			_roleBody.Text = string.format(
				"Посылки: %d/%d | КОД: %s\nЯщик №%d (Сектор %s) • Зажимы %d/%d\nБегун: Сектор %s (%s) | Монстр: Сектор %s",
				delivered,
				targetDel,
				crateCode,
				crateIndex,
				crateSector,
				clampsDone,
				clampsReq,
				runnerSector,
				runnerStatus,
				monsterSector
			)
		elseif role == "Dispatcher" then
			_roleBody.Text = string.format(
				"Посылки: %d/%d | Груз: Сектор %s\nБегун: Сектор %s (%s)\nМОНСТР: Сектор %s (%s)",
				delivered,
				targetDel,
				crateSector,
				runnerSector,
				runnerStatus,
				monsterSector,
				tostring(data.MonsterState or "Patrol")
			)
		else
			_roleBody.Text = string.format(
				"Посылки: %d/%d | Бегун: %s | Монстр: %s",
				delivered,
				targetDel,
				runnerSector,
				monsterSector
			)
		end
	end

	rebuildQuickControls(role, data)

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

	-- Состояние окна взлома пломбы
	local shouldOpen = data.LockpickOpen == true and role == "Runner"
	local wasOpen = _lockpickVisible
	_lockpickVisible = shouldOpen
	_codeSolved = data.CodeSolved == true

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

	-- Движение бегунка калибровки зажимов
	_trove:Connect(RunService.RenderStepped, function(dt: number)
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
	_trove:Clean()
end

return WarehouseMinigameController
