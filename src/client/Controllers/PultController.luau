--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local PultConfig = require(ReplicatedStorage.Shared.Config.PultConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local SafeWait = require(ReplicatedStorage.Shared.Util.SafeWait)
local Trove = require(ReplicatedStorage.Packages.Trove)
local VoiceAtlasConfig = require(ReplicatedStorage.Shared.Config.VoiceAtlasConfig)

local AudioController = require(script.Parent.AudioController)
local DialogueController = require(script.Parent.DialogueController)

local PultController = {}

local PIXEL_FONT = Font.fromName("PressStart2P", Enum.FontWeight.Regular, Enum.FontStyle.Normal)

local PAL = {
	Case = Color3.fromRGB(207, 198, 174), -- #CFC6AE
	CaseDark = Color3.fromRGB(142, 134, 114), -- #8E8672
	Screen = Color3.fromRGB(5, 5, 5), -- #050505
	Border = Color3.fromRGB(255, 255, 255), -- #FFFFFF
	Amber = Color3.fromRGB(255, 176, 0), -- #FFB000
	Yellow = Color3.fromRGB(255, 255, 0), -- #FFFF00
	Help = Color3.fromRGB(60, 176, 67), -- #3CB043
	HelpBg = Color3.fromRGB(14, 44, 18),
	Troll = Color3.fromRGB(224, 60, 49), -- #E03C31
	TrollBg = Color3.fromRGB(52, 14, 14),
	Service = Color3.fromRGB(242, 194, 48), -- #F2C230
	ServiceBg = Color3.fromRGB(48, 38, 10),
	Voice = Color3.fromRGB(79, 163, 255), -- #4FA3FF
	VoiceBg = Color3.fromRGB(14, 30, 52),
	Muted = Color3.fromRGB(130, 136, 145),
	DarkBtn = Color3.fromRGB(22, 24, 28),
	White = Color3.fromRGB(255, 255, 255),
}

local STAGE_NAMES: { [number]: string } = {
	[1] = "СКЛАД #66",
	[2] = "КОТЕЛЬНАЯ",
	[3] = "АРХИВ #66",
	[4] = "РАДИОВЫШКА",
	[5] = "ФИНАЛ 00:00",
}

local EMOTION_BTNS: { { Id: GameTypes.DialoguePortrait, Label: string } } = {
	{ Id = "Kiosk", Label = "ОБЫЧН" },
	{ Id = "KioskSmug", Label = "ХИТР" },
	{ Id = "KioskCreepy", Label = "ЖУТК" },
	{ Id = "KioskAnnoyed", Label = "ЗЛОЙ" },
	{ Id = "KioskGlitch", Label = "СБОЙ" },
	{ Id = "KioskHappy", Label = "РАД" },
}

type ViewMode = "Collapsed" | "Drawer" | "Open"
type TabName = "Shift" | "Balance" | "Stage" | "Voice"

local _trove = Trove.new()
local _initialized = false
local _isAdmin = false

local _viewMode: ViewMode = "Collapsed"
local _activeTab: TabName = "Shift"
local _glassMode = false
local _startStageChoice = 1
local _observe: boolean? = nil
local _selectedTargetUserId = 0 -- 0 = ВСЕМ
local _selectedEmotion: GameTypes.DialoguePortrait = "KioskSmug"
local _selectedVoiceCategory = "Подкол"
local _selectedManualGroup = "Помощь"
local _voiceSearchQuery = ""
local _voiceLarge = false
local _isHoldingAction = false
local _voiceDraftText = ""
local _uiFreezeUntil = 0

local _lastSnap: { [string]: any }? = nil

-- Все игроки
local _waitBanner: Frame? = nil
local _pauseOverlay: Frame? = nil
local _soundCheckBtn: TextButton? = nil

-- Только ведущий
local _pultGui: ScreenGui? = nil
local _collapsedBar: Frame? = nil
local _statusLed: Frame? = nil
local _drawerBar: Frame? = nil
local _drawerPlayersLabel: TextLabel? = nil
local _panelCase: Frame? = nil
local _panelScreen: Frame? = nil
local _headerStageLabel: TextLabel? = nil
local _headerPlayersLabel: TextLabel? = nil
local _tabButtons: { [TabName]: TextButton } = {}
local _contentScroll: ScrollingFrame? = nil
local _voiceInputBox: TextBox? = nil
local _voiceSearchBox: TextBox? = nil

local function sendCmd(actionId: string, args: { [string]: any }?)
	local evt = RemoteNames.GetEvent(RemoteNames.Events.PultCommand)
	if evt ~= nil then
		evt:FireServer({
			ActionId = actionId,
			Args = args or {},
		})
	end
end

local function addStroke(parent: Instance, color: Color3, thickness: number)
	local s = Instance.new("UIStroke")
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Color = color
	s.Thickness = thickness
	s.Parent = parent
end

local function addTextLimit(obj: TextLabel | TextButton | TextBox, minS: number, maxS: number)
	local c = Instance.new("UITextSizeConstraint")
	c.MinTextSize = minS
	c.MaxTextSize = maxS
	c.Parent = obj
end

local function makePixelButton(
	parent: Instance,
	text: string,
	bg: Color3,
	border: Color3,
	textColor: Color3,
	heightPx: number
): TextButton
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, 0, 0, heightPx)
	btn.BackgroundColor3 = bg
	btn.FontFace = PIXEL_FONT
	btn.TextScaled = true
	btn.TextWrapped = true
	btn.TextColor3 = textColor
	btn.Text = text
	btn.Parent = parent
	addStroke(btn, border, 2)
	addTextLimit(btn, 7, 12)

	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 6)
	pad.PaddingRight = UDim.new(0, 6)
	pad.PaddingTop = UDim.new(0, 4)
	pad.PaddingBottom = UDim.new(0, 4)
	pad.Parent = btn

	btn.InputBegan:Connect(function()
		_uiFreezeUntil = math.max(_uiFreezeUntil, os.clock() + 1.4)
	end)
	return btn
end

-- Кнопка с удержанием (как в ТЗ: полоска "ДЕРЖИ..." ползёт слева направо)
local function bindHoldButton(btn: TextButton, seconds: number, onConfirm: () -> ())
	local fill = Instance.new("Frame")
	fill.Name = "HoldFill"
	fill.Size = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = PAL.Yellow
	fill.BackgroundTransparency = 0.65
	fill.BorderSizePixel = 0
	fill.ZIndex = btn.ZIndex + 1
	fill.Parent = btn

	local holding = false
	btn.InputBegan:Connect(function(input: InputObject)
		local t = input.UserInputType
		if t ~= Enum.UserInputType.Touch and t ~= Enum.UserInputType.MouseButton1 then
			return
		end
		holding = true
		_isHoldingAction = true
		local started = os.clock()
		task.spawn(function()
			while holding and btn.Parent ~= nil do
				local p = math.clamp((os.clock() - started) / seconds, 0, 1)
				fill.Size = UDim2.fromScale(p, 1)
				if p >= 1 then
					holding = false
					_isHoldingAction = false
					fill.Size = UDim2.fromScale(0, 1)
					AudioController.PlaySfx("FlashlightClick", { VolumeScale = 0.7 })
					onConfirm()
					return
				end
				task.wait()
			end
			_isHoldingAction = false
			if fill.Parent ~= nil then
				fill.Size = UDim2.fromScale(0, 1)
			end
		end)
	end)
	btn.InputEnded:Connect(function(input: InputObject)
		local t = input.UserInputType
		if t == Enum.UserInputType.Touch or t == Enum.UserInputType.MouseButton1 then
			holding = false
			_isHoldingAction = false
		end
	end)
end

local function makeSectionHeader(parent: Instance, title: string, order: number)
	local lbl = Instance.new("TextLabel")
	lbl.LayoutOrder = order
	lbl.Size = UDim2.new(1, 0, 0, 20)
	lbl.BackgroundTransparency = 1
	lbl.FontFace = PIXEL_FONT
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.TextScaled = true
	lbl.TextColor3 = PAL.Amber
	lbl.Text = "▸ " .. title
	lbl.Parent = parent
	addTextLimit(lbl, 7, 11)
end

local rebuildActiveTab: () -> ()

local function setViewMode(mode: ViewMode)
	_viewMode = mode
	AudioController.PlaySfx("FlashlightClick", { VolumeScale = 0.45 })
	if _collapsedBar ~= nil then
		_collapsedBar.Visible = (mode == "Collapsed")
	end
	if _drawerBar ~= nil then
		_drawerBar.Visible = (mode == "Drawer")
	end
	if _panelCase ~= nil then
		if mode == "Open" then
			_panelCase.Visible = true
			-- Эффект включения CRT-кинескопа (0.22с)
			_panelCase.Size = UDim2.fromScale(0.42, 0.04)
			TweenService:Create(
				_panelCase,
				TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
				{ Size = UDim2.fromScale(0.42, 0.90) }
			):Play()
			rebuildActiveTab()
		else
			_panelCase.Visible = false
		end
	end
end

local function updateTabButtonVisuals()
	for name, btn in pairs(_tabButtons) do
		local active = (name == _activeTab)
		btn.TextColor3 = if active then PAL.Yellow else PAL.White
		btn.BackgroundColor3 = if active then Color3.fromRGB(36, 36, 18) else PAL.DarkBtn
	end
end

local function clearScroll()
	if _contentScroll == nil then
		return
	end
	for _, ch in ipairs(_contentScroll:GetChildren()) do
		if not ch:IsA("UIListLayout") and not ch:IsA("UIPadding") then
			ch:Destroy()
		end
	end
	_voiceInputBox = nil
end

local function buildTabShift(scroll: ScrollingFrame, snap: { [string]: any })
	local order = 1
	local playersList = if typeof(snap.Players) == "table" then snap.Players else {}
	local shiftStarted = snap.ShiftStarted == true

	makeSectionHeader(
		scroll,
		if shiftStarted then "ИГРОКИ И РОЛИ" else "ЛОББИ · ПРИЁМ СМЕНЫ",
		order
	)
	order += 1

	for _, pInfo in ipairs(playersList) do
		local row = Instance.new("Frame")
		row.LayoutOrder = order
		order += 1
		row.Size = UDim2.new(1, 0, 0, 38)
		row.BackgroundColor3 = PAL.DarkBtn
		row.Parent = scroll
		addStroke(row, PAL.CaseDark, 1.5)

		local roleId = pInfo.Role
		local roleMeta = if typeof(roleId) == "string"
			then PultConfig.Roles[roleId :: PultConfig.StoryRoleId]
			else nil
		local roleColor = if roleMeta ~= nil then roleMeta.Color else PAL.Muted
		local roleLabel = if roleMeta ~= nil then roleMeta.Label else "НЕТ РОЛИ"

		local nameLbl = Instance.new("TextLabel")
		nameLbl.Position = UDim2.fromScale(0.02, 0.08)
		nameLbl.Size = UDim2.fromScale(0.46, 0.84)
		nameLbl.BackgroundTransparency = 1
		nameLbl.FontFace = PIXEL_FONT
		nameLbl.TextXAlignment = Enum.TextXAlignment.Left
		nameLbl.TextScaled = true
		nameLbl.TextColor3 = if pInfo.Alive then PAL.White else PAL.Troll
		local statusMark = if pInfo.Downed
			then "✝ "
			elseif pInfo.SoundReady then "✓ "
			else "• "
		nameLbl.Text = statusMark .. tostring(pInfo.Name)
		nameLbl.Parent = row
		addTextLimit(nameLbl, 7, 10)

		local roleBtn = Instance.new("TextButton")
		roleBtn.Position = UDim2.fromScale(0.50, 0.12)
		roleBtn.Size = UDim2.fromScale(0.28, 0.76)
		roleBtn.BackgroundColor3 = PAL.Screen
		roleBtn.FontFace = PIXEL_FONT
		roleBtn.TextScaled = true
		roleBtn.TextColor3 = roleColor
		roleBtn.Text = roleLabel .. " ▸"
		roleBtn.Parent = row
		addStroke(roleBtn, roleColor, 1.5)
		addTextLimit(roleBtn, 7, 10)
		roleBtn.Activated:Connect(function()
			AudioController.PlaySfx("FlashlightClick", { VolumeScale = 0.5 })
			sendCmd("SYS_ROLE", { UserId = pInfo.UserId })
		end)

		local actBtn = Instance.new("TextButton")
		actBtn.Position = UDim2.fromScale(0.80, 0.12)
		actBtn.Size = UDim2.fromScale(0.18, 0.76)
		actBtn.BackgroundColor3 = if pInfo.Downed then PAL.HelpBg else PAL.ServiceBg
		actBtn.FontFace = PIXEL_FONT
		actBtn.TextScaled = true
		actBtn.TextColor3 = if pInfo.Downed then PAL.Help else PAL.Service
		actBtn.Text = if pInfo.Downed then "ЖИВ!" else "ТП"
		actBtn.Parent = row
		addStroke(actBtn, if pInfo.Downed then PAL.Help else PAL.Service, 1.5)
		addTextLimit(actBtn, 7, 10)
		actBtn.Activated:Connect(function()
			AudioController.PlaySfx("FlashlightClick", { VolumeScale = 0.5 })
			if pInfo.Downed then
				sendCmd("G_REVIVE", { UserId = pInfo.UserId })
			else
				sendCmd("G_TP_TO_HOST", { UserId = pInfo.UserId })
			end
		end)
	end

	local quickRow = Instance.new("Frame")
	quickRow.LayoutOrder = order
	order += 1
	quickRow.Size = UDim2.new(1, 0, 0, 36)
	quickRow.BackgroundTransparency = 1
	quickRow.Parent = scroll

	local autoBtn =
		makePixelButton(quickRow, "АВТО-РОЛИ", PAL.ServiceBg, PAL.Service, PAL.Service, 36)
	autoBtn.Size = UDim2.fromScale(0.48, 1)
	autoBtn.Activated:Connect(function()
		sendCmd("SYS_AUTO_ROLES", {})
	end)

	local sndBtn = makePixelButton(
		quickRow,
		"ПРОВЕРКА СВЯЗИ",
		PAL.VoiceBg,
		PAL.Voice,
		PAL.Voice,
		36
	)
	sndBtn.Position = UDim2.fromScale(0.52, 0)
	sndBtn.Size = UDim2.fromScale(0.48, 1)
	sndBtn.Activated:Connect(function()
		sendCmd("SYS_SOUND_CHECK", {})
	end)

	if not shiftStarted then
		makeSectionHeader(scroll, "НАСТРОЙКИ СТАРТА", order)
		order += 1

		local locked = PultConfig.IsObserverOnly(Players.LocalPlayer)
		local watching = if locked
			then true
			elseif _observe == nil then #playersList >= 4
			else _observe
		local mode = makePixelButton(
			scroll,
			if locked
				then "ВЕДУЩИЙ · ТОЛЬКО НАБЛЮДЕНИЕ"
				elseif watching then "ВЕДУЩИЙ · НАБЛЮДАЮ"
				else "ВЕДУЩИЙ · ИГРАЮ",
			PAL.DarkBtn,
			PAL.Service,
			PAL.Service,
			48
		)
		mode.Name = "ObserverMode"
		mode.LayoutOrder = order
		order += 1
		mode.Interactable = not locked
		if not locked then
			mode.Activated:Connect(function()
				_observe = not watching
				rebuildActiveTab()
			end)
		end

		local stageBtn = makePixelButton(
			scroll,
			"С ЭТАПА: ◂ "
				.. tostring(_startStageChoice)
				.. " ("
				.. (STAGE_NAMES[_startStageChoice] or "")
				.. ") ▸",
			PAL.DarkBtn,
			PAL.Amber,
			PAL.Amber,
			36
		)
		stageBtn.LayoutOrder = order
		order += 1
		stageBtn.Activated:Connect(function()
			_startStageChoice = (_startStageChoice % 5) + 1
			rebuildActiveTab()
		end)

		local scrBtn = makePixelButton(
			scroll,
			"СКРИМЕРЫ: " .. tostring(snap.ScreamerMode or "Normal"),
			PAL.DarkBtn,
			PAL.Border,
			PAL.White,
			34
		)
		scrBtn.LayoutOrder = order
		order += 1
		scrBtn.Activated:Connect(function()
			sendCmd("SYS_SCREAMER_MODE", {})
		end)

		local startBtn = makePixelButton(
			scroll,
			"ДЕРЖИ 1.5с: СТАРТ СМЕНЫ",
			PAL.HelpBg,
			PAL.Help,
			PAL.Yellow,
			48
		)
		startBtn.LayoutOrder = order
		order += 1
		bindHoldButton(startBtn, 1.5, function()
			sendCmd("SYS_START", { StartStage = _startStageChoice, Observe = watching })
		end)
	else
		makeSectionHeader(scroll, "СТРАХОВКА И ФИНАЛ", order)
		order += 1

		local panicBtn = makePixelButton(
			scroll,
			"!! ВСЁ ПЛОХО !! (ПОДНЯТЬ ВСЕХ)",
			PAL.TrollBg,
			PAL.Troll,
			PAL.Yellow,
			46
		)
		panicBtn.LayoutOrder = order
		order += 1
		panicBtn.Activated:Connect(function()
			AudioController.PlaySfx("FlashlightClick", { VolumeScale = 0.7 })
			sendCmd("G_PANIC", {})
		end)

		local ctrlRow = Instance.new("Frame")
		ctrlRow.LayoutOrder = order
		order += 1
		ctrlRow.Size = UDim2.new(1, 0, 0, 38)
		ctrlRow.BackgroundTransparency = 1
		ctrlRow.Parent = scroll

		local pauseBtn = makePixelButton(
			ctrlRow,
			if snap.Paused then "СНЯТЬ ПАУЗУ" else "ТЕХПЕРЕРЫВ",
			PAL.ServiceBg,
			PAL.Service,
			PAL.Service,
			38
		)
		pauseBtn.Size = UDim2.fromScale(0.48, 1)
		pauseBtn.Activated:Connect(function()
			sendCmd("G_PAUSE", {})
		end)

		local tokBtn =
			makePixelButton(ctrlRow, "+50 ТАЛОНОВ", PAL.HelpBg, PAL.Help, PAL.Help, 38)
		tokBtn.Position = UDim2.fromScale(0.52, 0)
		tokBtn.Size = UDim2.fromScale(0.48, 1)
		tokBtn.Activated:Connect(function()
			sendCmd("G_TOKENS", {})
		end)
	end
	if snap.Phase ~= "Finale" then
		local finBtn = makePixelButton(
			scroll,
			"ДЕРЖИ 1с: ФИНАЛ 00:00 СЕЙЧАС",
			PAL.VoiceBg,
			PAL.Voice,
			PAL.Yellow,
			40
		)
		finBtn.Name = "FinaleNow"
		finBtn.Size = UDim2.new(1, 0, 0, 48)
		finBtn.LayoutOrder = order
		order += 1
		bindHoldButton(finBtn, 1.0, function()
			sendCmd("G_FINALE_NOW", {})
		end)
		local preview = makePixelButton(
			scroll,
			"ДЕРЖИ 1с: РЕПЕТИЦИЯ · 20 с",
			PAL.ServiceBg,
			PAL.Service,
			PAL.White,
			48
		)
		preview.Name = "RehearseFinale"
		preview.LayoutOrder = order
		order += 1
		bindHoldButton(preview, 1, function()
			sendCmd("G_REHEARSE", {})
		end)
	elseif snap.TrueFinaleActive == true then
		local saluteBtn = makePixelButton(
			scroll,
			"ДЕРЖИ 1с: САЛЮТ И F_FN09",
			PAL.HelpBg,
			PAL.Help,
			PAL.Yellow,
			42
		)
		saluteBtn.Name = "FinaleSaluteNow"
		saluteBtn.Size = UDim2.new(1, 0, 0, 44)
		saluteBtn.LayoutOrder = order
		order += 1
		bindHoldButton(saluteBtn, 1.0, function()
			sendCmd("G_FINALE_SALUTE", {})
		end)
	end

	-- Журнал последних действий
	local logs = if typeof(snap.Log) == "table" then snap.Log else {}
	if #logs > 0 then
		makeSectionHeader(scroll, "ЖУРНАЛ", order)
		order += 1
		local logLbl = Instance.new("TextLabel")
		logLbl.LayoutOrder = order
		logLbl.Size = UDim2.new(1, 0, 0, math.min(90, #logs * 16 + 8))
		logLbl.BackgroundColor3 = PAL.DarkBtn
		logLbl.FontFace = PIXEL_FONT
		logLbl.TextXAlignment = Enum.TextXAlignment.Left
		logLbl.TextYAlignment = Enum.TextYAlignment.Top
		logLbl.TextWrapped = true
		logLbl.TextSize = 8
		logLbl.TextColor3 = PAL.Muted
		local lines = {}
		for i = 1, math.min(5, #logs) do
			table.insert(lines, tostring(logs[i]))
		end
		logLbl.Text = table.concat(lines, "\n")
		logLbl.Parent = scroll
	end
end

local function buildTabBalance(scroll: ScrollingFrame, snap: { [string]: any })
	local order = 1
	local pLevel = tonumber(snap.PressureLevel) or 3
	local pInfo = PultConfig.PressureLevels[pLevel] or PultConfig.PressureLevels[3]

	makeSectionHeader(scroll, "ОБЩЕЕ ДАВЛЕНИЕ", order)
	order += 1

	local pRow = Instance.new("Frame")
	pRow.LayoutOrder = order
	order += 1
	pRow.Size = UDim2.new(1, 0, 0, 42)
	pRow.BackgroundColor3 = PAL.DarkBtn
	pRow.Parent = scroll
	addStroke(pRow, PAL.Amber, 2)

	local minusBtn = makePixelButton(pRow, "◂", PAL.Screen, PAL.Border, PAL.Yellow, 36)
	minusBtn.Position = UDim2.fromScale(0.02, 0.08)
	minusBtn.Size = UDim2.fromScale(0.14, 0.84)
	minusBtn.Activated:Connect(function()
		AudioController.PlaySfx("FlashlightClick", { VolumeScale = 0.45 })
		sendCmd("BAL_PRESSURE", { Delta = -1 })
	end)

	local pLbl = Instance.new("TextLabel")
	pLbl.Position = UDim2.fromScale(0.18, 0.08)
	pLbl.Size = UDim2.fromScale(0.64, 0.84)
	pLbl.BackgroundTransparency = 1
	pLbl.FontFace = PIXEL_FONT
	pLbl.TextScaled = true
	pLbl.TextColor3 = PAL.Yellow
	pLbl.Text = string.format("%s (x%.1f)", pInfo.Label, pInfo.Multiplier)
	pLbl.Parent = pRow
	addTextLimit(pLbl, 7, 11)

	local plusBtn = makePixelButton(pRow, "▸", PAL.Screen, PAL.Border, PAL.Yellow, 36)
	plusBtn.Position = UDim2.fromScale(0.84, 0.08)
	plusBtn.Size = UDim2.fromScale(0.14, 0.84)
	plusBtn.Activated:Connect(function()
		AudioController.PlaySfx("FlashlightClick", { VolumeScale = 0.45 })
		sendCmd("BAL_PRESSURE", { Delta = 1 })
	end)

	local togRow = Instance.new("Frame")
	togRow.LayoutOrder = order
	order += 1
	togRow.Size = UDim2.new(1, 0, 0, 34)
	togRow.BackgroundTransparency = 1
	togRow.Parent = scroll

	local autoBtn = makePixelButton(
		togRow,
		"АВТО-РЕЖ: " .. (if snap.AutoDirector then "ВКЛ" else "ВЫКЛ"),
		if snap.AutoDirector then PAL.HelpBg else PAL.DarkBtn,
		if snap.AutoDirector then PAL.Help else PAL.Muted,
		PAL.White,
		34
	)
	autoBtn.Size = UDim2.fromScale(0.48, 1)
	autoBtn.Activated:Connect(function()
		AudioController.PlaySfx("FlashlightClick", { VolumeScale = 0.45 })
		sendCmd("BAL_TOGGLE_AUTO", {})
	end)

	local smBtn = makePixelButton(
		togRow,
		"ПЛАВНО 5с: " .. (if snap.SmoothBalance then "ВКЛ" else "ВЫКЛ"),
		if snap.SmoothBalance then PAL.HelpBg else PAL.DarkBtn,
		if snap.SmoothBalance then PAL.Help else PAL.Muted,
		PAL.White,
		34
	)
	smBtn.Position = UDim2.fromScale(0.52, 0)
	smBtn.Size = UDim2.fromScale(0.48, 1)
	smBtn.Activated:Connect(function()
		AudioController.PlaySfx("FlashlightClick", { VolumeScale = 0.45 })
		sendCmd("BAL_TOGGLE_SMOOTH", {})
	end)

	local curStage = tonumber(snap.Stage) or 1
	makeSectionHeader(
		scroll,
		"ПАРАМЕТРЫ · " .. (STAGE_NAMES[curStage] or "ЭТАП"),
		order
	)
	order += 1

	local balVals = if typeof(snap.BalanceValues) == "table" then snap.BalanceValues else {}
	for _, def in pairs(PultConfig.BalanceDefs) do
		if def.Stage == curStage then
			local curVal = tonumber(balVals[def.Id]) or def.Default
			local row = Instance.new("Frame")
			row.LayoutOrder = order
			order += 1
			row.Size = UDim2.new(1, 0, 0, 36)
			row.BackgroundColor3 = PAL.DarkBtn
			row.Parent = scroll
			addStroke(row, PAL.CaseDark, 1)

			local lbl = Instance.new("TextLabel")
			lbl.Position = UDim2.fromScale(0.02, 0.1)
			lbl.Size = UDim2.fromScale(0.46, 0.8)
			lbl.BackgroundTransparency = 1
			lbl.FontFace = PIXEL_FONT
			lbl.TextXAlignment = Enum.TextXAlignment.Left
			lbl.TextScaled = true
			lbl.TextColor3 = PAL.White
			lbl.Text = def.Label
			lbl.Parent = row
			addTextLimit(lbl, 6, 9)

			local mBtn = makePixelButton(row, "-", PAL.Screen, PAL.Border, PAL.Yellow, 30)
			mBtn.Position = UDim2.fromScale(0.50, 0.1)
			mBtn.Size = UDim2.fromScale(0.10, 0.8)
			mBtn.Activated:Connect(function()
				AudioController.PlaySfx("FlashlightClick", { VolumeScale = 0.45 })
				sendCmd("BAL_SET", { Name = def.Id, Value = curVal - def.Step })
			end)

			local vLbl = Instance.new("TextLabel")
			vLbl.Position = UDim2.fromScale(0.61, 0.1)
			vLbl.Size = UDim2.fromScale(0.16, 0.8)
			vLbl.BackgroundTransparency = 1
			vLbl.FontFace = PIXEL_FONT
			vLbl.TextScaled = true
			vLbl.TextColor3 = PAL.Amber
			vLbl.Text = string.format("%.1f%s", curVal, def.Unit)
			vLbl.Parent = row
			addTextLimit(vLbl, 7, 10)

			local plBtn = makePixelButton(row, "+", PAL.Screen, PAL.Border, PAL.Yellow, 30)
			plBtn.Position = UDim2.fromScale(0.78, 0.1)
			plBtn.Size = UDim2.fromScale(0.10, 0.8)
			plBtn.Activated:Connect(function()
				AudioController.PlaySfx("FlashlightClick", { VolumeScale = 0.45 })
				sendCmd("BAL_SET", { Name = def.Id, Value = curVal + def.Step })
			end)

			local rBtn = makePixelButton(row, "C", PAL.ServiceBg, PAL.Service, PAL.Service, 30)
			rBtn.Position = UDim2.fromScale(0.89, 0.1)
			rBtn.Size = UDim2.fromScale(0.09, 0.8)
			rBtn.Activated:Connect(function()
				sendCmd("BAL_RESET", { Name = def.Id })
			end)
		end
	end

	local undoBtn = makePixelButton(
		scroll,
		"↶ ОТМЕНИТЬ ПОСЛЕДНЕЕ",
		PAL.ServiceBg,
		PAL.Service,
		PAL.Service,
		34
	)
	undoBtn.LayoutOrder = order
	undoBtn.Activated:Connect(function()
		sendCmd("BAL_UNDO", {})
	end)
end

local function buildTargetBar(parent: Instance, snap: { [string]: any }, order: number): number
	local pList = if typeof(snap.Players) == "table" then snap.Players else {}
	local bar = Instance.new("Frame")
	bar.LayoutOrder = order
	bar.Size = UDim2.new(1, 0, 0, 28)
	bar.BackgroundTransparency = 1
	bar.Parent = parent

	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.Padding = UDim.new(0.012, 0)
	layout.Parent = bar

	local total = math.min(4, #pList) + 1
	local w = math.clamp((1 - 0.012 * (total - 1)) / total, 0.18, 0.48)

	local allBtn = makePixelButton(
		bar,
		"ВСЕМ",
		if _selectedTargetUserId == 0 then PAL.VoiceBg else PAL.DarkBtn,
		if _selectedTargetUserId == 0 then PAL.Yellow else PAL.Muted,
		if _selectedTargetUserId == 0 then PAL.Yellow else PAL.White,
		28
	)
	allBtn.Size = UDim2.fromScale(w, 1)
	allBtn.Activated:Connect(function()
		_selectedTargetUserId = 0
		_uiFreezeUntil = os.clock() + 0.6
		rebuildActiveTab()
	end)

	for i = 1, math.min(4, #pList) do
		local p = pList[i]
		local roleId = p.Role
		local roleMeta = if typeof(roleId) == "string"
			then PultConfig.Roles[roleId :: PultConfig.StoryRoleId]
			else nil
		local label = if roleMeta ~= nil then roleMeta.Label else string.sub(tostring(p.Name), 1, 6)
		local col = if roleMeta ~= nil then roleMeta.Color else PAL.White
		local isSel = (_selectedTargetUserId == p.UserId)

		local pb = makePixelButton(
			bar,
			label,
			if isSel then PAL.VoiceBg else PAL.DarkBtn,
			if isSel then PAL.Yellow else col,
			if isSel then PAL.Yellow else col,
			28
		)
		pb.Size = UDim2.fromScale(w, 1)
		pb.Activated:Connect(function()
			_selectedTargetUserId = p.UserId
			_uiFreezeUntil = os.clock() + 0.6
			rebuildActiveTab()
		end)
	end
	return order + 1
end

local function buildTabStage(scroll: ScrollingFrame, snap: { [string]: any })
	local order = 1
	local curStage = math.clamp(tonumber(snap.Stage) or 1, 1, 4)
	local cds = if typeof(snap.Cooldowns) == "table" then snap.Cooldowns else {}
	local uses = if typeof(snap.Uses) == "table" then snap.Uses else {}

	order = buildTargetBar(scroll, snap, order)

	local invBtn = makePixelButton(
		scroll,
		"НЕВИДИМАЯ РУКА: " .. (if snap.InvisibleHand then "ВКЛ" else "ВЫКЛ"),
		if snap.InvisibleHand then PAL.VoiceBg else PAL.DarkBtn,
		PAL.Voice,
		PAL.White,
		32
	)
	invBtn.LayoutOrder = order
	order += 1
	invBtn.Activated:Connect(function()
		sendCmd("V_TOGGLE_INVISIBLE", {})
	end)

	local categories: { { Key: "Help" | "Troll" | "Service", Title: string, Bg: Color3, Col: Color3 } } =
		{
			{ Key = "Help", Title = "ПОМОЩЬ", Bg = PAL.HelpBg, Col = PAL.Help },
			{ Key = "Troll", Title = "ПОДКОЛ", Bg = PAL.TrollBg, Col = PAL.Troll },
			{
				Key = "Service",
				Title = "СЛУЖЕБНОЕ",
				Bg = PAL.ServiceBg,
				Col = PAL.Service,
			},
		}

	for _, cat in ipairs(categories) do
		makeSectionHeader(scroll, cat.Title, order)
		order += 1

		for _, meta in ipairs(PultConfig.StageActions) do
			if meta.Stage == curStage and meta.Category == cat.Key then
				local remCd = tonumber(cds[meta.Id]) or 0
				local used = tonumber(uses[meta.Id]) or 0
				local soldOut = meta.Limit ~= nil and used >= meta.Limit

				local labelText = if soldOut
					then string.format("[%s] РАСПРОДАНО", meta.Code)
					elseif remCd > 0 then string.format(
						"[%s] %s (%dс)",
						meta.Code,
						meta.Label,
						remCd
					)
					else string.format("[%s] %s\n%s", meta.Code, meta.Label, meta.Sub)

				local btn = makePixelButton(
					scroll,
					labelText,
					if soldOut or remCd > 0 then PAL.DarkBtn else cat.Bg,
					if soldOut or remCd > 0 then PAL.Muted else cat.Col,
					if soldOut or remCd > 0 then PAL.Muted else PAL.White,
					46
				)
				btn.LayoutOrder = order
				order += 1

				if not soldOut and remCd <= 0 then
					if meta.HoldSec ~= nil and meta.HoldSec > 0 then
						bindHoldButton(btn, meta.HoldSec, function()
							sendCmd(meta.Id, { TargetUserId = _selectedTargetUserId })
						end)
					else
						btn.Activated:Connect(function()
							AudioController.PlaySfx("FlashlightClick", { VolumeScale = 0.55 })
							sendCmd(meta.Id, { TargetUserId = _selectedTargetUserId })
						end)
					end
				end
			end
		end
	end
end

local function buildTabVoice(scroll: ScrollingFrame, snap: { [string]: any })
	local order = 1
	order = buildTargetBar(scroll, snap, order)
	makeSectionHeader(scroll, "ЭМОЦИЯ ДЕЖУРНОГО", order)
	order += 1

	local emoGrid = Instance.new("Frame")
	emoGrid.LayoutOrder = order
	order += 1
	emoGrid.Size = UDim2.new(1, 0, 0, 34)
	emoGrid.BackgroundTransparency = 1
	emoGrid.Parent = scroll

	local eLayout = Instance.new("UIListLayout")
	eLayout.FillDirection = Enum.FillDirection.Horizontal
	eLayout.Padding = UDim.new(0.01, 0)
	eLayout.Parent = emoGrid

	for _, e in ipairs(EMOTION_BTNS) do
		local active = (_selectedEmotion == e.Id)
		local b = makePixelButton(
			emoGrid,
			e.Label,
			if active then PAL.VoiceBg else PAL.DarkBtn,
			if active then PAL.Yellow else PAL.Muted,
			if active then PAL.Yellow else PAL.White,
			34
		)
		b.Size = UDim2.fromScale(0.158, 1)
		b.Activated:Connect(function()
			_selectedEmotion = e.Id
			rebuildActiveTab()
		end)
	end

	-- Свободный ввод
	makeSectionHeader(scroll, "СВОЙ ТЕКСТ (ДО 80 СИМВ.)", order)
	order += 1

	local box = Instance.new("TextBox")
	box.LayoutOrder = order
	order += 1
	box.Size = UDim2.new(1, 0, 0, 38)
	box.BackgroundColor3 = PAL.DarkBtn
	box.FontFace = PIXEL_FONT
	box.TextScaled = true
	box.ClearTextOnFocus = false
	box.PlaceholderText = "Введи реплику..."
	box.Text = _voiceDraftText
	box.TextColor3 = PAL.White
	box.Parent = scroll
	addStroke(box, PAL.Voice, 2)
	addTextLimit(box, 8, 12)
	_voiceInputBox = box
	box:GetPropertyChangedSignal("Text"):Connect(function()
		_voiceDraftText = box.Text
		_uiFreezeUntil = math.max(_uiFreezeUntil, os.clock() + 1.5)
	end)
	box.Focused:Connect(function()
		_uiFreezeUntil = math.max(_uiFreezeUntil, os.clock() + 2.0)
	end)

	local sendRow = Instance.new("Frame")
	sendRow.LayoutOrder = order
	order += 1
	sendRow.Size = UDim2.new(1, 0, 0, 36)
	sendRow.BackgroundTransparency = 1
	sendRow.Parent = scroll

	local sendBtn =
		makePixelButton(sendRow, "▶ ОТПРАВИТЬ", PAL.HelpBg, PAL.Help, PAL.Yellow, 36)
	sendBtn.Size = UDim2.fromScale(0.42, 1)
	sendBtn.Activated:Connect(function()
		local textToSend = if _voiceInputBox ~= nil and _voiceInputBox.Text ~= ""
			then _voiceInputBox.Text
			else _voiceDraftText
		if textToSend ~= "" then
			AudioController.PlaySfx("FlashlightClick", { VolumeScale = 0.6 })
			sendCmd("V_FREE", {
				Text = textToSend,
				Emotion = _selectedEmotion,
				TargetUserId = _selectedTargetUserId,
				Large = _voiceLarge,
			})
			_voiceDraftText = ""
			if _voiceInputBox ~= nil then
				_voiceInputBox.Text = ""
			end
		end
	end)

	local largeBtn = makePixelButton(
		sendRow,
		if _voiceLarge then "КРУПНО: ДА" else "В УГОЛ",
		if _voiceLarge then PAL.VoiceBg else PAL.DarkBtn,
		PAL.Voice,
		PAL.White,
		36
	)
	largeBtn.Position = UDim2.fromScale(0.44, 0)
	largeBtn.Size = UDim2.fromScale(0.28, 1)
	largeBtn.Activated:Connect(function()
		_voiceLarge = not _voiceLarge
		rebuildActiveTab()
	end)

	local muteBtn = makePixelButton(sendRow, "✕ ТИХО", PAL.TrollBg, PAL.Troll, PAL.White, 36)
	muteBtn.Position = UDim2.fromScale(0.74, 0)
	muteBtn.Size = UDim2.fromScale(0.26, 1)
	muteBtn.Activated:Connect(function()
		sendCmd("V_MUTE", {})
	end)

	local autoBtn = makePixelButton(
		scroll,
		"АВТООТВЕТЧИК: " .. (if snap.KioskAutoReply then "ВКЛ" else "ВЫКЛ"),
		if snap.KioskAutoReply then PAL.HelpBg else PAL.DarkBtn,
		if snap.KioskAutoReply then PAL.Help else PAL.Muted,
		PAL.White,
		32
	)
	autoBtn.LayoutOrder = order
	order += 1
	autoBtn.Activated:Connect(function()
		sendCmd("V_TOGGLE_AUTO", {})
	end)

	-- Статус текущей речи и кулдауна шуток
	local av = snap.ActiveVoice
	local qCd = tonumber(snap.QuipCooldownRemaining) or 0
	local statusTxt = if typeof(av) == "table" and typeof(av.Id) == "string"
		then string.format(
			"ГОВОРИТ: %s (%.1fс) · КД шуток: %dс",
			av.Id,
			tonumber(av.RemainingSec) or 0,
			qCd
		)
		else string.format("ТИШИНА · КД шуток: %dс", qCd)
	local statusLbl = Instance.new("TextLabel")
	statusLbl.LayoutOrder = order
	order += 1
	statusLbl.Size = UDim2.new(1, 0, 0, 26)
	statusLbl.BackgroundColor3 = PAL.DarkBtn
	statusLbl.FontFace = PIXEL_FONT
	statusLbl.TextScaled = true
	statusLbl.TextColor3 = if typeof(av) == "table" then PAL.Yellow else PAL.Muted
	statusLbl.Text = statusTxt
	statusLbl.Parent = scroll
	addStroke(statusLbl, if typeof(av) == "table" then PAL.Voice else PAL.Muted, 1)
	addTextLimit(statusLbl, 7, 10)

	-- Готовая озвучка v3 (27 ручных реплик с поиском и превью)
	makeSectionHeader(scroll, "ОЗВУЧКА V3 (27 РУЧНЫХ)", order)
	order += 1

	local searchBox = Instance.new("TextBox")
	searchBox.LayoutOrder = order
	order += 1
	searchBox.Size = UDim2.new(1, 0, 0, 32)
	searchBox.BackgroundColor3 = PAL.DarkBtn
	searchBox.FontFace = PIXEL_FONT
	searchBox.TextScaled = true
	searchBox.ClearTextOnFocus = false
	searchBox.PlaceholderText = "Поиск (ID, имя, текст)..."
	searchBox.Text = _voiceSearchQuery
	searchBox.TextColor3 = PAL.White
	searchBox.Parent = scroll
	addStroke(searchBox, PAL.Service, 1.5)
	addTextLimit(searchBox, 7, 11)
	_voiceSearchBox = searchBox
	searchBox:GetPropertyChangedSignal("Text"):Connect(function()
		_voiceSearchQuery = searchBox.Text
		_uiFreezeUntil = math.max(_uiFreezeUntil, os.clock() + 1.5)
	end)
	searchBox.FocusLost:Connect(function()
		rebuildActiveTab()
	end)

	local mgRow = Instance.new("Frame")
	mgRow.LayoutOrder = order
	order += 1
	mgRow.Size = UDim2.new(1, 0, 0, 30)
	mgRow.BackgroundTransparency = 1
	mgRow.Parent = scroll

	local mgLayout = Instance.new("UIListLayout")
	mgLayout.FillDirection = Enum.FillDirection.Horizontal
	mgLayout.Padding = UDim.new(0.008, 0)
	mgLayout.Parent = mgRow

	for _, grpName in ipairs(PultConfig.ManualVoiceGroups) do
		local act = (_selectedManualGroup == grpName) and _voiceSearchQuery == ""
		local gb = makePixelButton(
			mgRow,
			string.sub(grpName, 1, 5),
			if act then PAL.VoiceBg else PAL.DarkBtn,
			if act then PAL.Yellow else PAL.Muted,
			if act then PAL.Yellow else PAL.White,
			30
		)
		gb.Size = UDim2.fromScale(0.136, 1)
		gb.Activated:Connect(function()
			_voiceSearchQuery = ""
			_selectedManualGroup = grpName
			rebuildActiveTab()
		end)
	end

	local queryLower = string.lower(_voiceSearchQuery)
	for _, entry in ipairs(PultConfig.ManualVoiceLines) do
		local clipSpec = VoiceAtlasConfig.GetClip(entry.Id)
		local subText = if clipSpec ~= nil then clipSpec.Subtitle else ""
		local durSec = if clipSpec ~= nil then clipSpec.Duration else 0
		local matches = if queryLower ~= ""
			then (string.find(string.lower(entry.Id), queryLower, 1, true) ~= nil or string.find(
				string.lower(entry.Title),
				queryLower,
				1,
				true
			) ~= nil or string.find(string.lower(subText), queryLower, 1, true) ~= nil or string.find(
				string.lower(entry.Group),
				queryLower,
				1,
				true
			) ~= nil)
			else (entry.Group == _selectedManualGroup)
		if matches then
			local row = Instance.new("Frame")
			row.LayoutOrder = order
			order += 1
			row.Size = UDim2.new(1, 0, 0, 38)
			row.BackgroundTransparency = 1
			row.Parent = scroll

			local sendManual = makePixelButton(
				row,
				string.format("▶ %s (%.1fс)", entry.Title, durSec),
				if entry.Kind == "Scene"
					then PAL.TrollBg
					elseif entry.Kind == "Help" then PAL.HelpBg
					else PAL.DarkBtn,
				if entry.Kind == "Scene"
					then PAL.Troll
					elseif entry.Kind == "Help" then PAL.Help
					else PAL.Voice,
				PAL.White,
				38
			)
			sendManual.Size = UDim2.fromScale(0.83, 1)
			sendManual.TextXAlignment = Enum.TextXAlignment.Left
			sendManual.Activated:Connect(function()
				AudioController.PlaySfx("FlashlightClick", { VolumeScale = 0.5 })
				sendCmd("V_VOICE_ID", {
					VoiceId = entry.Id,
					TargetUserId = _selectedTargetUserId,
					Large = _voiceLarge,
				})
			end)

			local prevBtn = makePixelButton(row, "♪", PAL.ServiceBg, PAL.Service, PAL.Yellow, 38)
			prevBtn.Position = UDim2.fromScale(0.85, 0)
			prevBtn.Size = UDim2.fromScale(0.15, 1)
			prevBtn.Activated:Connect(function()
				DialogueController.PreviewVoiceLocal(entry.Id)
			end)
		end
	end

	-- Заготовки (текстовые)
	makeSectionHeader(scroll, "ЗАГОТОВКИ (ТЕКСТ)", order)
	order += 1

	local catRow = Instance.new("Frame")
	catRow.LayoutOrder = order
	order += 1
	catRow.Size = UDim2.new(1, 0, 0, 30)
	catRow.BackgroundTransparency = 1
	catRow.Parent = scroll

	local cLayout = Instance.new("UIListLayout")
	cLayout.FillDirection = Enum.FillDirection.Horizontal
	cLayout.Padding = UDim.new(0.01, 0)
	cLayout.Parent = catRow

	for _, catName in ipairs(PultConfig.VoiceCategories) do
		local act = (_selectedVoiceCategory == catName)
		local cb = makePixelButton(
			catRow,
			string.sub(catName, 1, 6),
			if act then PAL.ServiceBg else PAL.DarkBtn,
			if act then PAL.Yellow else PAL.Muted,
			if act then PAL.Yellow else PAL.White,
			30
		)
		cb.Size = UDim2.fromScale(0.158, 1)
		cb.Activated:Connect(function()
			_selectedVoiceCategory = catName
			rebuildActiveTab()
		end)
	end

	for _, preset in ipairs(PultConfig.VoicePresets) do
		if preset.Category == _selectedVoiceCategory then
			local pb = makePixelButton(
				scroll,
				"▸ " .. preset.Text,
				PAL.DarkBtn,
				PAL.Voice,
				PAL.White,
				36
			)
			pb.LayoutOrder = order
			order += 1
			pb.TextXAlignment = Enum.TextXAlignment.Left
			pb.Activated:Connect(function()
				AudioController.PlaySfx("FlashlightClick", { VolumeScale = 0.5 })
				sendCmd("V_PRESET", {
					Text = preset.Text,
					Emotion = preset.Emotion,
					TargetUserId = _selectedTargetUserId,
					Large = _voiceLarge,
				})
			end)
		end
	end
end

rebuildActiveTab = function()
	if _contentScroll == nil or _lastSnap == nil then
		return
	end
	-- Не перерисовываем вкладку ГОЛОС если ведущий прямо сейчас печатает в TextBox
	if
		_activeTab == "Voice"
		and (
			(_voiceInputBox ~= nil and _voiceInputBox:IsFocused())
			or (_voiceSearchBox ~= nil and _voiceSearchBox:IsFocused())
		)
	then
		return
	end
	local savedPos = _contentScroll.CanvasPosition
	clearScroll()
	updateTabButtonVisuals()
	if _activeTab == "Shift" then
		buildTabShift(_contentScroll, _lastSnap)
	elseif _activeTab == "Balance" then
		buildTabBalance(_contentScroll, _lastSnap)
	elseif _activeTab == "Stage" then
		buildTabStage(_contentScroll, _lastSnap)
	elseif _activeTab == "Voice" then
		buildTabVoice(_contentScroll, _lastSnap)
	end
	_contentScroll.CanvasPosition = savedPos
end

local function updateHeadersFromSnapshot(snap: { [string]: any })
	local stage = tonumber(snap.Stage) or 1
	local stageName = STAGE_NAMES[stage] or "СТАНЦИЯ #66"
	local pLevel = tonumber(snap.PressureLevel) or 3
	local bars = string.rep("■", pLevel) .. string.rep("□", 5 - pLevel)

	local pList = if typeof(snap.Players) == "table" then snap.Players else {}
	local anyDowned = false
	local parts = {}
	for _, p in ipairs(pList) do
		if p.Downed then
			anyDowned = true
		end
		local roleId = p.Role
		local roleMeta = if typeof(roleId) == "string"
			then PultConfig.Roles[roleId :: PultConfig.StoryRoleId]
			else nil
		local label = if roleMeta ~= nil then roleMeta.Label else p.Name
		table.insert(parts, label .. (if p.Downed then "✝" else "♥"))
	end
	local statusLine = table.concat(parts, "  ")

	if _statusLed ~= nil then
		_statusLed.BackgroundColor3 = if anyDowned
			then PAL.Troll
			elseif snap.Paused or not snap.ShiftStarted then PAL.Yellow
			else PAL.Help
	end
	if _headerStageLabel ~= nil then
		local remSec = tonumber(snap.MidnightRemainingSec) or -1
		local preview = tonumber(snap.RehearsalSeconds) or 0
		local clockStr = if preview > 0
			then string.format(" · РЕПЕТИЦИЯ %dс", preview)
			elseif remSec >= 0 then string.format(
				" · ДО 00:00 %02d:%02d:%02d",
				math.floor(remSec / 3600),
				math.floor(remSec / 60) % 60,
				remSec % 60
			)
			else ""
		_headerStageLabel.Text =
			string.format("ЭТАП %d · %s · ДАВЛ %s%s", stage, stageName, bars, clockStr)
	end
	if _headerPlayersLabel ~= nil then
		_headerPlayersLabel.Text = statusLine
	end
	if _drawerPlayersLabel ~= nil then
		_drawerPlayersLabel.Text = stageName .. "  |  " .. statusLine
	end
end

local function buildSharedOverlay(playerGui: PlayerGui)
	local existing = playerGui:FindFirstChild("PultSharedOverlay")
	if existing ~= nil then
		existing:Destroy()
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "PultSharedOverlay"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.DisplayOrder = 30
	gui.Parent = playerGui
	_trove:Add(gui)

	-- Для обычных игроков — чёрный экран ожидания, пока ведущий не нажмёт Старт
	-- У самого ведущего экрана нет, чтобы он видел хаб и настраивал пульт
	local waitBar = Instance.new("Frame")
	waitBar.Name = "WaitingForHost"
	waitBar.Visible = (not _isAdmin) and (Workspace:GetAttribute("ShiftStarted") ~= true)
	waitBar.Size = UDim2.fromScale(1, 1)
	waitBar.BackgroundColor3 = PAL.Screen
	waitBar.BorderSizePixel = 0
	waitBar.Parent = gui
	_waitBanner = waitBar

	local waitLbl = Instance.new("TextLabel")
	waitLbl.AnchorPoint = Vector2.new(0.5, 0.5)
	waitLbl.Position = UDim2.fromScale(0.5, 0.46)
	waitLbl.Size = UDim2.fromScale(0.76, 0.12)
	waitLbl.BackgroundTransparency = 1
	waitLbl.FontFace = PIXEL_FONT
	waitLbl.TextScaled = true
	waitLbl.TextWrapped = true
	waitLbl.TextColor3 = PAL.Amber
	waitLbl.Text = "ОЖИДАНИЕ НАЧАЛЬНИКА СМЕНЫ..."
	waitLbl.Parent = waitBar
	addTextLimit(waitLbl, 10, 22)

	local waitSub = Instance.new("TextLabel")
	waitSub.AnchorPoint = Vector2.new(0.5, 0.5)
	waitSub.Position = UDim2.fromScale(0.5, 0.56)
	waitSub.Size = UDim2.fromScale(0.68, 0.06)
	waitSub.BackgroundTransparency = 1
	waitSub.FontFace = PIXEL_FONT
	waitSub.TextScaled = true
	waitSub.TextColor3 = PAL.Muted
	waitSub.Text = "Смена №66 скоро начнётся"
	waitSub.Parent = waitBar
	addTextLimit(waitSub, 8, 13)

	local pauseOv = Instance.new("Frame")
	pauseOv.Name = "PauseOverlay"
	pauseOv.Visible = Workspace:GetAttribute("Paused") == true
	pauseOv.AnchorPoint = Vector2.new(0.5, 0.5)
	pauseOv.Position = UDim2.fromScale(0.5, 0.45)
	pauseOv.Size = UDim2.fromScale(0.62, 0.16)
	pauseOv.BackgroundColor3 = PAL.Screen
	pauseOv.Parent = gui
	addStroke(pauseOv, PAL.Border, 3)
	_pauseOverlay = pauseOv

	local pLbl = Instance.new("TextLabel")
	pLbl.Size = UDim2.fromScale(0.94, 0.8)
	pLbl.AnchorPoint = Vector2.new(0.5, 0.5)
	pLbl.Position = UDim2.fromScale(0.5, 0.5)
	pLbl.BackgroundTransparency = 1
	pLbl.FontFace = PIXEL_FONT
	pLbl.TextScaled = true
	pLbl.TextWrapped = true
	pLbl.TextColor3 = PAL.Yellow
	pLbl.Text = "ТЕХНИЧЕСКИЙ ПЕРЕРЫВ.\nНЕ СТУЧАТЬ."
	pLbl.Parent = pauseOv
	addTextLimit(pLbl, 10, 18)

	local ackBtn = makePixelButton(
		gui,
		"✓ СЛЫШУ ДЕЖУРНОГО!",
		PAL.HelpBg,
		PAL.Help,
		PAL.Yellow,
		48
	)
	ackBtn.Name = "SoundCheckAck"
	ackBtn.Visible = false
	ackBtn.AnchorPoint = Vector2.new(0.5, 0.5)
	ackBtn.Position = UDim2.fromScale(0.5, 0.65)
	ackBtn.Size = UDim2.fromScale(0.36, 0.09)
	ackBtn.Activated:Connect(function()
		ackBtn.Visible = false
		AudioController.PlaySfx("FlashlightClick", { VolumeScale = 0.6 })
		sendCmd("SYS_SOUND_ACK", {})
	end)
	_soundCheckBtn = ackBtn
end

local function buildObserverCamera(gui: ScreenGui)
	local button = makePixelButton(gui, "", PAL.DarkBtn, PAL.Service, PAL.Service, 48)
	button.Name = "NextCamera"
	button.AnchorPoint = Vector2.new(0.5, 1)
	button.Size = UDim2.fromScale(0.35, 0.15)
	button.Position = UDim2.fromScale(0.5, 0.97)
	button.Visible = false
	local bounds = Instance.new("UISizeConstraint")
	bounds.MaxSize = Vector2.new(340, 56)
	bounds.MinSize = Vector2.new(150, 48)
	bounds.Parent = button
	button.Activated:Connect(function()
		sendCmd("SYS_NEXT_CAMERA", {})
	end)
	local player = Players.LocalPlayer
	local following = false
	local function refresh()
		local id = player:GetAttribute("ObservingUserId")
		local target = if typeof(id) == "number" then Players:GetPlayerByUserId(id) else nil
		local riding = Workspace:GetAttribute("ElevatorDestination") ~= nil
		button.Visible = target ~= nil and not riding and _viewMode == "Collapsed"
		if not target and not following then
			return
		end
		local camera = Workspace.CurrentCamera
		if riding or not camera or camera.CameraType ~= Enum.CameraType.Custom then
			return
		end
		local char = (target or player).Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if target then
			button.Text = (if hum then "КАМЕРА  " else "СВЯЗЬ…  ")
				.. target.DisplayName
				.. "  ▸"
		end
		if hum then
			following = target ~= nil
			if camera.CameraSubject ~= hum then
				camera.CameraSubject = hum
			end
		end
	end
	_trove:Add(task.spawn(function()
		while true do
			refresh()
			task.wait(0.2)
		end
	end))
end

local function buildAdminGui(playerGui: PlayerGui)
	local existing = playerGui:FindFirstChild("PultAdminUI")
	if existing ~= nil then
		existing:Destroy()
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "PultAdminUI"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.DisplayOrder = 35
	gui.Parent = playerGui
	_trove:Add(gui)
	_pultGui = gui
	buildObserverCamera(gui)

	-- 1. Свёрнутый режим: кнопка 48×48 и быстрые команды слева вверху
	local col = Instance.new("Frame")
	col.Name = "CollapsedBar"
	col.AnchorPoint = Vector2.zero
	col.Position = UDim2.fromScale(0.01, 0.01)
	col.Size = UDim2.fromOffset(216, 48)
	col.BackgroundTransparency = 1
	col.Parent = gui
	_collapsedBar = col

	local cLayout = Instance.new("UIListLayout")
	cLayout.FillDirection = Enum.FillDirection.Horizontal
	cLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
	cLayout.Padding = UDim.new(0, 6)
	cLayout.Parent = col

	local hotPanic = makePixelButton(col, "!!", PAL.TrollBg, PAL.Troll, PAL.Yellow, 48)
	hotPanic.Size = UDim2.fromOffset(48, 48)
	hotPanic.Activated:Connect(function()
		sendCmd("G_PANIC", {})
	end)

	local hotPause = makePixelButton(col, "||", PAL.ServiceBg, PAL.Service, PAL.Service, 48)
	hotPause.Size = UDim2.fromOffset(48, 48)
	hotPause.Activated:Connect(function()
		sendCmd("G_PAUSE", {})
	end)

	local hotDrawer = makePixelButton(col, "ШТ", PAL.DarkBtn, PAL.Border, PAL.White, 48)
	hotDrawer.Size = UDim2.fromOffset(48, 48)
	hotDrawer.Activated:Connect(function()
		setViewMode("Drawer")
	end)

	local keyBtn = makePixelButton(col, "ПНС", PAL.Case, PAL.CaseDark, PAL.Screen, 48)
	keyBtn.Name = "OpenPult"
	keyBtn.Size = UDim2.fromOffset(54, 48)
	local function fitBar()
		hotDrawer.Visible = gui.AbsoluteSize.X >= 870
		hotPause.Visible = gui.AbsoluteSize.X >= 650
	end
	_trove:Connect(gui:GetPropertyChangedSignal("AbsoluteSize"), fitBar)
	fitBar()
	local shop = playerGui:FindFirstChild("ShopUI")
	if shop and shop:IsA("ScreenGui") then
		local function syncShop()
			gui.Enabled = not shop.Enabled
		end
		_trove:Connect(shop:GetPropertyChangedSignal("Enabled"), syncShop)
		syncShop()
	end
	keyBtn.Activated:Connect(function()
		setViewMode("Open")
	end)

	local led = Instance.new("Frame")
	led.Name = "StatusLed"
	led.AnchorPoint = Vector2.new(1, 0)
	led.Position = UDim2.new(1, -4, 0, 4)
	led.Size = UDim2.fromOffset(10, 10)
	led.BackgroundColor3 = PAL.Yellow
	led.Parent = keyBtn
	local ledCorner = Instance.new("UICorner")
	ledCorner.CornerRadius = UDim.new(0.5, 0)
	ledCorner.Parent = led
	_statusLed = led

	-- 2. Шторка сверху (20% экрана, джойстик и прыжок свободны)
	local drawer = Instance.new("Frame")
	drawer.Name = "DrawerBar"
	drawer.Visible = false
	drawer.AnchorPoint = Vector2.new(0.5, 0)
	drawer.Position = UDim2.fromScale(0.5, 0.01)
	drawer.Size = UDim2.fromScale(0.86, 0.14)
	drawer.BackgroundColor3 = PAL.Case
	drawer.Parent = gui
	addStroke(drawer, PAL.CaseDark, 2)
	_drawerBar = drawer

	local dInner = Instance.new("Frame")
	dInner.Position = UDim2.fromOffset(6, 6)
	dInner.Size = UDim2.new(1, -12, 1, -12)
	dInner.BackgroundColor3 = PAL.Screen
	dInner.Parent = drawer
	addStroke(dInner, PAL.Border, 2)

	local dStatus = Instance.new("TextLabel")
	dStatus.Position = UDim2.fromScale(0.02, 0.06)
	dStatus.Size = UDim2.fromScale(0.96, 0.36)
	dStatus.BackgroundTransparency = 1
	dStatus.FontFace = PIXEL_FONT
	dStatus.TextXAlignment = Enum.TextXAlignment.Left
	dStatus.TextScaled = true
	dStatus.TextColor3 = PAL.Amber
	dStatus.Text = "ПНС-66 · ШТОРКА"
	dStatus.Parent = dInner
	addTextLimit(dStatus, 7, 11)
	_drawerPlayersLabel = dStatus

	local dBtns = Instance.new("Frame")
	dBtns.Position = UDim2.fromScale(0.02, 0.46)
	dBtns.Size = UDim2.fromScale(0.96, 0.48)
	dBtns.BackgroundTransparency = 1
	dBtns.Parent = dInner

	local db1 =
		makePixelButton(dBtns, "!! ВСЁ ПЛОХО", PAL.TrollBg, PAL.Troll, PAL.Yellow, 28)
	db1.Size = UDim2.fromScale(0.26, 1)
	db1.Activated:Connect(function()
		sendCmd("G_PANIC", {})
	end)

	local db2 =
		makePixelButton(dBtns, "ТЕХПЕРЕРЫВ", PAL.ServiceBg, PAL.Service, PAL.Service, 28)
	db2.Position = UDim2.fromScale(0.28, 0)
	db2.Size = UDim2.fromScale(0.24, 1)
	db2.Activated:Connect(function()
		sendCmd("G_PAUSE", {})
	end)

	local db3 = makePixelButton(dBtns, "ОТКРЫТЬ", PAL.HelpBg, PAL.Help, PAL.White, 28)
	db3.Position = UDim2.fromScale(0.54, 0)
	db3.Size = UDim2.fromScale(0.22, 1)
	db3.Activated:Connect(function()
		setViewMode("Open")
	end)

	local db4 = makePixelButton(dBtns, "СВЕРНУТЬ", PAL.DarkBtn, PAL.Border, PAL.White, 28)
	db4.Position = UDim2.fromScale(0.78, 0)
	db4.Size = UDim2.fromScale(0.22, 1)
	db4.Activated:Connect(function()
		setViewMode("Collapsed")
	end)

	-- 3. Полная правая панель (бежевый корпус 1999 + чёрный CRT-экран)
	local caseFrame = Instance.new("Frame")
	caseFrame.Name = "PultPanelCase"
	caseFrame.Visible = false
	caseFrame.AnchorPoint = Vector2.new(1, 0.5)
	caseFrame.Position = UDim2.fromScale(0.99, 0.50)
	caseFrame.Size = UDim2.fromScale(0.56, 0.96)
	caseFrame.BackgroundColor3 = PAL.Case
	caseFrame.Parent = gui
	addStroke(caseFrame, PAL.CaseDark, 3)
	_panelCase = caseFrame

	local caseLimit = Instance.new("UISizeConstraint")
	caseLimit.MinSize = Vector2.new(286, 244)
	caseLimit.MaxSize = Vector2.new(440, 680)
	caseLimit.Parent = caseFrame

	-- Шапка бежевого корпуса с винтами, тумблером СТЕКЛО и кнопками сворачивания
	local topTitle = Instance.new("TextLabel")
	topTitle.Position = UDim2.fromOffset(10, 4)
	topTitle.Size = UDim2.new(1, -178, 0, 48)
	topTitle.BackgroundTransparency = 1
	topTitle.FontFace = PIXEL_FONT
	topTitle.TextXAlignment = Enum.TextXAlignment.Left
	topTitle.TextScaled = true
	topTitle.TextColor3 = PAL.Screen
	topTitle.Text = "ПНС-66 · ПУЛЬТ"
	topTitle.Parent = caseFrame
	addTextLimit(topTitle, 7, 11)

	local glassBtn = makePixelButton(caseFrame, "СТК", PAL.DarkBtn, PAL.CaseDark, PAL.White, 22)
	glassBtn.AnchorPoint = Vector2.new(1, 0)
	glassBtn.Name = "glassBtn"
	glassBtn.Position = UDim2.new(1, -110, 0, 4)
	glassBtn.Size = UDim2.fromOffset(48, 48)
	glassBtn.Activated:Connect(function()
		_glassMode = not _glassMode
		if _panelCase ~= nil and _panelScreen ~= nil then
			_panelCase.BackgroundTransparency = if _glassMode then 0.45 else 0
			_panelScreen.BackgroundTransparency = if _glassMode then 0.4 else 0
		end
	end)

	local minBtn = makePixelButton(caseFrame, "_", PAL.DarkBtn, PAL.CaseDark, PAL.Yellow, 22)
	minBtn.AnchorPoint = Vector2.new(1, 0)
	minBtn.Name = "minBtn"
	minBtn.Position = UDim2.new(1, -58, 0, 4)
	minBtn.Size = UDim2.fromOffset(48, 48)
	minBtn.Activated:Connect(function()
		setViewMode("Drawer")
	end)

	local closeBtn = makePixelButton(caseFrame, "X", PAL.TrollBg, PAL.Troll, PAL.White, 22)
	closeBtn.AnchorPoint = Vector2.new(1, 0)
	closeBtn.Name = "closeBtn"
	closeBtn.Position = UDim2.new(1, -6, 0, 4)
	closeBtn.Size = UDim2.fromOffset(48, 48)
	closeBtn.Activated:Connect(function()
		setViewMode("Collapsed")
	end)

	-- Чёрный CRT-экран внутри корпуса
	local screen = Instance.new("Frame")
	screen.Name = "CrtScreen"
	screen.Position = UDim2.fromOffset(8, 56)
	screen.Size = UDim2.new(1, -16, 1, -64)
	screen.BackgroundColor3 = PAL.Screen
	screen.Parent = caseFrame
	addStroke(screen, PAL.Border, 3)
	_panelScreen = screen

	local hStage = Instance.new("TextLabel")
	hStage.Position = UDim2.fromOffset(8, 6)
	hStage.Size = UDim2.new(1, -16, 0, 16)
	hStage.BackgroundTransparency = 1
	hStage.FontFace = PIXEL_FONT
	hStage.TextXAlignment = Enum.TextXAlignment.Left
	hStage.TextScaled = true
	hStage.TextColor3 = PAL.Amber
	hStage.Text = "ЭТАП 1 · СКЛАД #66"
	hStage.Parent = screen
	addTextLimit(hStage, 7, 10)
	_headerStageLabel = hStage

	local hPlayers = Instance.new("TextLabel")
	hPlayers.Position = UDim2.fromOffset(8, 24)
	hPlayers.Size = UDim2.new(1, -16, 0, 14)
	hPlayers.BackgroundTransparency = 1
	hPlayers.FontFace = PIXEL_FONT
	hPlayers.TextXAlignment = Enum.TextXAlignment.Left
	hPlayers.TextScaled = true
	hPlayers.TextColor3 = PAL.White
	hPlayers.Text = "ПОДКЛЮЧЕНИЕ..."
	hPlayers.Parent = screen
	addTextLimit(hPlayers, 6, 9)
	_headerPlayersLabel = hPlayers

	-- 4 вкладки
	local tabsBar = Instance.new("Frame")
	tabsBar.Position = UDim2.fromOffset(6, 44)
	tabsBar.Size = UDim2.new(1, -12, 0, 48)
	tabsBar.BackgroundTransparency = 1
	tabsBar.Parent = screen

	local tLayout = Instance.new("UIListLayout")
	tLayout.FillDirection = Enum.FillDirection.Horizontal
	tLayout.Padding = UDim.new(0.015, 0)
	tLayout.Parent = tabsBar

	local tabsSpec: { { Id: TabName, Label: string } } = {
		{ Id = "Shift", Label = "СМЕНА" },
		{ Id = "Balance", Label = "БАЛАНС" },
		{ Id = "Stage", Label = "ЭТАП" },
		{ Id = "Voice", Label = "ГОЛОС" },
	}
	for _, spec in ipairs(tabsSpec) do
		local tb = makePixelButton(tabsBar, spec.Label, PAL.DarkBtn, PAL.Border, PAL.White, 28)
		tb.Size = UDim2.fromScale(0.238, 1)
		tb.Activated:Connect(function()
			_activeTab = spec.Id
			AudioController.PlaySfx("FlashlightClick", { VolumeScale = 0.45 })
			rebuildActiveTab()
		end)
		_tabButtons[spec.Id] = tb
	end

	-- Контентная область с прокруткой
	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "TabContent"
	scroll.Position = UDim2.fromOffset(6, 98)
	scroll.Size = UDim2.new(1, -12, 1, -104)
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.ScrollBarThickness = 5
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.CanvasSize = UDim2.new(0, 0, 0, 0)
	scroll.Parent = screen
	_contentScroll = scroll

	local sLayout = Instance.new("UIListLayout")
	sLayout.SortOrder = Enum.SortOrder.LayoutOrder
	sLayout.Padding = UDim.new(0, 6)
	sLayout.Parent = scroll

	local sPad = Instance.new("UIPadding")
	sPad.PaddingRight = UDim.new(0, 6)
	sPad.PaddingBottom = UDim.new(0, 10)
	sPad.Parent = scroll
end

function PultController.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function PultController.Start()
	local localPlayer = Players.LocalPlayer
	local playerGui = SafeWait.WaitForChildWarn(localPlayer, "PlayerGui")
	if playerGui == nil or not playerGui:IsA("PlayerGui") then
		return
	end

	_isAdmin = RunService:IsStudio()
		or PultConfig.IsAdminPlayer(localPlayer)
		or localPlayer:GetAttribute("IsPultAdmin") == true

	buildSharedOverlay(playerGui)
	if _isAdmin then
		buildAdminGui(playerGui)
	end

	local function updateWaiting()
		if _waitBanner then
			_waitBanner.Visible = not _isAdmin
				and Workspace:GetAttribute("ShiftStarted") ~= true
				and Workspace:GetAttribute("FinaleActive") ~= true
		end
	end
	_trove:Connect(Workspace:GetAttributeChangedSignal("ShiftStarted"), updateWaiting)
	_trove:Connect(Workspace:GetAttributeChangedSignal("FinaleActive"), updateWaiting)
	updateWaiting()

	_trove:Connect(Workspace:GetAttributeChangedSignal("Paused"), function()
		if _pauseOverlay ~= nil then
			_pauseOverlay.Visible = Workspace:GetAttribute("Paused") == true
		end
	end)

	local stateEvt = RemoteNames.GetEvent(RemoteNames.Events.PultState)
	if stateEvt ~= nil then
		_trove:Connect(stateEvt.OnClientEvent, function(payload: unknown)
			if typeof(payload) ~= "table" then
				return
			end
			local data = payload :: { [string]: any }
			if data.Kind == "SoundCheck" then
				if _soundCheckBtn ~= nil then
					_soundCheckBtn.Visible = true
				end
			elseif data.Kind == "PlaySfx" and typeof(data.SfxId) == "string" then
				AudioController.PlaySfx(data.SfxId, {
					VolumeScale = if typeof(data.VolumeScale) == "number"
						then data.VolumeScale
						else 0.9,
				})
			elseif data.Kind == "Snapshot" and _isAdmin then
				_lastSnap = data
				updateHeadersFromSnapshot(data)
				if
					_viewMode == "Open"
					and not _isHoldingAction
					and _activeTab ~= "Voice"
					and os.clock() >= _uiFreezeUntil
				then
					rebuildActiveTab()
				end
			end
		end)
	end

	-- Синхронизация местного времени телефона ведущего до полуночи (00:00)
	if _isAdmin then
		_trove:Add(task.spawn(function()
			while true do
				local t = os.date("*t")
				local secToMidnight = (23 - t.hour) * 3600 + (59 - t.min) * 60 + (60 - t.sec)
				sendCmd("SYS_MIDNIGHT", { Seconds = secToMidnight })
				task.wait(30)
			end
		end))
	end
end

function PultController.Destroy()
	_trove:Clean()
end

return PultController
