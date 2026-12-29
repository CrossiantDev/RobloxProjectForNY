--!strict

-- Soviet industrial PC-friendly Admin Pult console (9 sections, Observation/FreeCam/POV,
-- 27 manual voice lines with full text/search/preview/favorites/history/deny reasons,
-- manual minigame/Boss66/Finale/Emergency controls, and Owner-Only Live Rehearsal mode).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local AudioConfig = require(ReplicatedStorage.Shared.Config.AudioConfig)
local PultConfig = require(ReplicatedStorage.Shared.Config.PultConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Trove = require(ReplicatedStorage.Packages.Trove)
local VoiceAtlasConfig = require(ReplicatedStorage.Shared.Config.VoiceAtlasConfig)

local DialogueController = require(script.Parent.DialogueController)
local PlayerAnimController = require(script.Parent.PlayerAnimController)

local PultController = {}

-- Soviet industrial control desk palette
local C_BG = Color3.fromRGB(23, 26, 28)
local C_PANEL = Color3.fromRGB(33, 37, 41)
local C_CARD = Color3.fromRGB(41, 46, 52)
local C_CARD_ALT = Color3.fromRGB(36, 40, 45)
local C_BORDER = Color3.fromRGB(68, 74, 82)
local C_AMBER = Color3.fromRGB(229, 169, 60)
local C_AMBER_DIM = Color3.fromRGB(115, 86, 36)
local C_CREAM = Color3.fromRGB(237, 230, 214)
local C_MUTED = Color3.fromRGB(150, 160, 170)
local C_RED = Color3.fromRGB(201, 64, 56)
local C_RED_DARK = Color3.fromRGB(88, 30, 28)
local C_GREEN = Color3.fromRGB(82, 183, 136)
local C_GREEN_DARK = Color3.fromRGB(32, 74, 54)
local C_BLUE = Color3.fromRGB(86, 152, 208)

local FONT_HEAD = Enum.Font.GothamBold
local FONT_BODY = Enum.Font.GothamMedium
local FONT_MONO = Enum.Font.Code

local STAGE_NAMES = {
	[1] = "Склад #66",
	[2] = "Дом #66",
	[3] = "Архив #66",
	[4] = "Реактор №66",
	[5] = "Босс / Финал",
}

local ATLAS_SAMPLES = {
	{ Atlas = 1, VoiceId = "STORY_01", Label = "Атлас 1" },
	{ Atlas = 2, VoiceId = "ACT2_11", Label = "Атлас 2" },
	{ Atlas = 3, VoiceId = "F_RX08", Label = "Атлас 3" },
	{ Atlas = 4, VoiceId = "DOWN_02", Label = "Атлас 4" },
}

local ANIM_PREVIEWS = {
	{ Id = "FlashlightHold", Label = "Фонарик" },
	{ Id = "CarryHeavy", Label = "Груз" },
	{ Id = "SwimForward", Label = "Плавание" },
	{ Id = "FrostDowned", Label = "Обморожен" },
	{ Id = "ReviveKneel", Label = "Подъём" },
	{ Id = "RepairWork", Label = "Ремонт" },
	{ Id = "ConsoleOperate", Label = "Пульт" },
	{ Id = "LockerHide", Label = "Шкаф" },
}

local _trove = Trove.new()
local _contentTrove = Trove.new()
local _initialized = false
local _built = false

local _localPlayer = Players.LocalPlayer
local _cmdEvt: RemoteEvent? = nil
local _gui: ScreenGui? = nil
local _rootPanel: Frame? = nil
local _compactBar: Frame? = nil
local _obsBadge: Frame? = nil
local _obsBadgeLbl: TextLabel? = nil
local _contentScroll: ScrollingFrame? = nil
local _confirmOverlay: Frame? = nil
local _confirmTitleLbl: TextLabel? = nil
local _confirmDescLbl: TextLabel? = nil
local _confirmCallback: (() -> ())? = nil
local _sidebarButtons: { [string]: TextButton } = {}
local _feedbackBar: Frame? = nil
local _feedbackLbl: TextLabel? = nil
local _headerStageLbl: TextLabel? = nil
local _headerTimerLbl: TextLabel? = nil
local _headerVoiceLbl: TextLabel? = nil
local _headerPauseBtn: TextButton? = nil
local _compactStageLbl: TextLabel? = nil
local _compactPauseBtn: TextButton? = nil
local _compactPlayersRow: Frame? = nil
local _soundCheckOverlay: Frame? = nil

-- Console state
local _expanded = false
local _activeSection = "Overview"
local _selectedStageTab = 0 -- 0 = follow active stage
local _snapshot: { [string]: any }? = nil
local _lastRenderedKey = ""
local _lastFeedbackAt = -1
local _lastContentRebuild = 0

-- Voice tab state
local _voiceWhoFilter = "Все"
local _voiceStageFilter = "Все"
local _voiceKindFilter = "Все"
local _voiceSpecialFilter = "None" -- "None" | "Fav" | "History"
local _voiceSearch = ""
local _voiceTargetUserId = 0 -- 0 = all crew
local _voiceFavorites: { [string]: boolean } = {}
local _customText = ""

-- Camera / observation state
local _camMode: "Off" | "Follow" | "POV" | "FreeCam" | "Location" = "Off"
local _camTargetUserId: number? = nil
local _camLocationId: string? = nil
local _freeCamPos = Vector3.new(0, 18, 28)
local _freeCamYaw = 0
local _freeCamPitch = -0.25
local _freeCamSpeed = 36
local _rmbDragging = false
local _lastFreeFocusSent = 0
local _fpsValue = 60
local _atlasStatus: { [number]: string } = {}
local _previewAnimLabel = "Выкл"

local function isAdminLocal(): boolean
	if RunService:IsStudio() then
		return true
	end
	if _localPlayer == nil then
		return false
	end
	return PultConfig.IsAdminPlayer(_localPlayer)
end

local function sendCmd(actionId: string, args: { [string]: any }?)
	if _cmdEvt == nil then
		return
	end
	_cmdEvt:FireServer({
		ActionId = actionId,
		Args = args or {},
	})
end

local function fmtTime(sec: number): string
	local s = math.max(0, math.floor(sec))
	return string.format("%02d:%02d", math.floor(s / 60), s % 60)
end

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

local function addPadding(inst: GuiObject, h: number, v: number)
	local p = Instance.new("UIPadding")
	p.PaddingLeft = UDim.new(0, h)
	p.PaddingRight = UDim.new(0, h)
	p.PaddingTop = UDim.new(0, v)
	p.PaddingBottom = UDim.new(0, v)
	p.Parent = inst
end

local function makeLabel(
	parent: Instance,
	text: string,
	size: UDim2,
	textSize: number,
	color: Color3,
	font: Enum.Font?,
	alignX: Enum.TextXAlignment?,
	wrap: boolean?
): TextLabel
	local lbl = Instance.new("TextLabel")
	lbl.Size = size
	lbl.BackgroundTransparency = 1
	lbl.Text = text
	lbl.TextSize = textSize
	lbl.TextColor3 = color
	lbl.Font = font or FONT_BODY
	lbl.TextXAlignment = alignX or Enum.TextXAlignment.Left
	lbl.TextYAlignment = Enum.TextYAlignment.Center
	lbl.TextWrapped = wrap == true
	lbl.Parent = parent
	return lbl
end

local function makeButton(
	parent: Instance,
	text: string,
	size: UDim2,
	bg: Color3,
	textColor: Color3,
	textSize: number?,
	onClick: () -> ()
): TextButton
	local btn = Instance.new("TextButton")
	btn.Size = size
	btn.BackgroundColor3 = bg
	btn.BorderSizePixel = 0
	btn.AutoButtonColor = true
	btn.Text = text
	btn.TextSize = textSize or 12
	btn.TextColor3 = textColor
	btn.Font = FONT_HEAD
	btn.TextWrapped = true
	btn.Parent = parent
	addCorner(btn, 4)
	addStroke(btn, C_BORDER, 1)
	btn.Activated:Connect(onClick)
	return btn
end

local function makeCard(parent: Instance, title: string?, accent: Color3?): Frame
	local card = Instance.new("Frame")
	card.Size = UDim2.new(1, -6, 0, 0)
	card.AutomaticSize = Enum.AutomaticSize.Y
	card.BackgroundColor3 = C_CARD
	card.BorderSizePixel = 0
	card.Parent = parent
	addCorner(card, 6)
	addStroke(card, accent or C_BORDER, 1)
	addPadding(card, 10, 8)

	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 6)
	layout.Parent = card

	if title ~= nil and title ~= "" then
		local hdr = makeLabel(card, title, UDim2.new(1, 0, 0, 18), 12, accent or C_AMBER, FONT_HEAD)
		hdr.LayoutOrder = 0
	end
	return card
end

local function makeFlowRow(parent: Instance, height: number?): Frame
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, 0, 0, height or 0)
	row.AutomaticSize = if height == nil then Enum.AutomaticSize.Y else Enum.AutomaticSize.None
	row.BackgroundTransparency = 1
	row.Parent = parent
	local fl = Instance.new("UIListLayout")
	fl.FillDirection = Enum.FillDirection.Horizontal
	fl.Wraps = true
	fl.SortOrder = Enum.SortOrder.LayoutOrder
	fl.Padding = UDim.new(0, 6)
	fl.Parent = row
	return row
end

local function askConfirm(title: string, desc: string, onYes: () -> ())
	if _confirmOverlay == nil then
		onYes()
		return
	end
	_confirmCallback = onYes
	if _confirmTitleLbl ~= nil then
		_confirmTitleLbl.Text = title
	end
	if _confirmDescLbl ~= nil then
		_confirmDescLbl.Text = desc
	end
	_confirmOverlay.Visible = true
end

local function getPlayerDisplay(pInfo: { [string]: any }): string
	local r = pInfo.Role
	if typeof(r) == "string" then
		local meta = PultConfig.Roles[r :: PultConfig.StoryRoleId]
		if meta ~= nil then
			return meta.Label
		end
	end
	return tostring(pInfo.DisplayName or pInfo.Name or "?")
end

local function getPlayerStatusText(pInfo: { [string]: any }): (string, Color3)
	if pInfo.IsSpectator == true then
		return "НАБЛЮДАТЕЛЬ", C_AMBER
	elseif pInfo.CabinDead == true then
		return "ПОГИБ (ДОМ)", C_RED
	elseif pInfo.ArchiveDead == true then
		return "ПОГИБ (АРХИВ)", C_RED
	elseif pInfo.Downed == true then
		return "ЛЕЖИТ (ЖДЁТ)", Color3.fromRGB(255, 166, 62)
	elseif pInfo.Alive == true then
		return string.format("ЖИВ · %d HP", tonumber(pInfo.Health) or 100), C_GREEN
	end
	return "НЕАКТИВЕН", C_MUTED
end

local function setCameraObservePlayer(userId: number, mode: "Follow" | "POV")
	_camMode = mode
	_camTargetUserId = userId
	_camLocationId = nil
	sendCmd("OBS_PLAYER", { UserId = userId })
end

local function setCameraLocation(loc: PultConfig.LocationCameraDef)
	_camMode = "Location"
	_camLocationId = loc.Id
	_camTargetUserId = nil
	_freeCamPos = loc.Position
	local dir = (loc.LookAt - loc.Position).Unit
	_freeCamPitch = math.asin(math.clamp(dir.Y, -0.95, 0.95))
	_freeCamYaw = math.atan2(-dir.X, -dir.Z)
	sendCmd("OBS_LOCATION", { LocationId = loc.Id })
end

local function enterFreeCam()
	local cam = Workspace.CurrentCamera
	if cam ~= nil then
		_freeCamPos = cam.CFrame.Position
		local lv = cam.CFrame.LookVector
		_freeCamPitch = math.asin(math.clamp(lv.Y, -0.95, 0.95))
		_freeCamYaw = math.atan2(-lv.X, -lv.Z)
	end
	_camMode = "FreeCam"
	_camLocationId = nil
	sendCmd("OBS_FREECAM_FOCUS", { Position = _freeCamPos })
end

local function clearObservation()
	_camMode = "Off"
	_camTargetUserId = nil
	_camLocationId = nil
	sendCmd("OBS_CLEAR")
	local cam = Workspace.CurrentCamera
	local char = _localPlayer and _localPlayer.Character
	local hum = if char ~= nil then char:FindFirstChildOfClass("Humanoid") else nil
	if cam ~= nil then
		cam.CameraType = Enum.CameraType.Custom
		if hum ~= nil then
			cam.CameraSubject = hum
		end
	end
end

local function setExpanded(expanded: boolean)
	_expanded = expanded
	if _rootPanel ~= nil then
		_rootPanel.Visible = expanded
	end
	if _compactBar ~= nil then
		_compactBar.Visible = not expanded
	end
	for id, btn in pairs(_sidebarButtons) do
		local active = id == _activeSection
		btn.BackgroundColor3 = if active then C_AMBER_DIM else C_PANEL
		btn.TextColor3 = if active then C_CREAM else C_MUTED
	end
end

local rebuildContent: () -> ()

local function triggerAction(meta: PultConfig.PultActionMeta)
	if meta.ConfirmRequired == true then
		askConfirm(
			"Подтвердите действие",
			meta.Label .. "\n" .. meta.Sub,
			function()
				sendCmd(meta.Id)
			end
		)
	else
		sendCmd(meta.Id)
	end
end

local function addActionButton(
	parent: Instance,
	meta: PultConfig.PultActionMeta,
	cdMap: { [string]: number }
)
	local rem = cdMap[meta.Id] or 0
	local bg = if meta.Category == "Service"
		then C_RED_DARK
		elseif meta.Category == "Troll" then Color3.fromRGB(72, 46, 32)
		else C_GREEN_DARK
	local fg = if meta.Category == "Service" then Color3.fromRGB(255, 198, 192) else C_CREAM
	local label = if rem > 0 then string.format("%s (%dс)", meta.Label, rem) else meta.Label
	local btn = makeButton(parent, label, UDim2.fromOffset(178, 42), bg, fg, 11, function()
		triggerAction(meta)
	end)
	if rem > 0 then
		btn.BackgroundTransparency = 0.35
	end
end

-- ===========================================================================
-- 9 Console Sections
-- ===========================================================================

local function renderOverview(parent: Frame, snap: { [string]: any })
	local stage = tonumber(snap.Stage) or 1
	local cdMap = (snap.Cooldowns or {}) :: { [string]: number }

	local topCard = makeCard(parent, "СОСТОЯНИЕ СМЕНЫ", C_AMBER)
	makeLabel(
		topCard,
		string.format(
			"%s  |  Фаза: %s  |  Время этапа: %s  |  %s",
			tostring(snap.Objectives or STAGE_NAMES[stage] or "Лобби"),
			tostring(snap.Phase or "Lobby"),
			fmtTime(tonumber(snap.RoundTime) or 0),
			if snap.Paused then "ПАУЗА" else "В РАБОТЕ"
		),
		UDim2.new(1, 0, 0, 20),
		13,
		C_CREAM,
		FONT_HEAD
	)
	makeLabel(
		topCard,
		string.format(
			"Прогресс: %s   •   Угроза: %s",
			tostring(snap.ProgressText or "—"),
			tostring(snap.ThreatState or "Спокойно")
		),
		UDim2.new(1, 0, 0, 20),
		12,
		C_MUTED,
		FONT_BODY,
		Enum.TextXAlignment.Left,
		true
	)

	if snap.ActiveVoice ~= nil then
		local av = snap.ActiveVoice
		local vBar = makeCard(parent, "АКТИВНАЯ РЕПЛИКА", C_BLUE)
		makeLabel(
			vBar,
			string.format(
				"[%s · %s] %s  (осталось %.1f с)",
				tostring(av.Id),
				tostring(av.Actor),
				tostring(av.Text),
				tonumber(av.RemainingSec) or 0
			),
			UDim2.fromScale(1, 0),
			12,
			C_CREAM,
			FONT_BODY,
			Enum.TextXAlignment.Left,
			true
		).AutomaticSize =
			Enum.AutomaticSize.Y
		makeButton(
			vBar,
			"ОСТАНОВИТЬ РЕПЛИКУ",
			UDim2.fromOffset(170, 28),
			C_RED_DARK,
			C_CREAM,
			11,
			function()
				sendCmd("V_MUTE")
			end
		)
	end

	-- Crew cards
	local crewCard = makeCard(parent, "КОМАНДА (БЫСТРЫЙ ОБЗОР)", C_GREEN)
	local row = makeFlowRow(crewCard)
	for _, p in ipairs(snap.Players or {}) do
		if p.IsSpectator == true then
			continue
		end
		local stText, stCol = getPlayerStatusText(p)
		local pCard = Instance.new("Frame")
		pCard.Size = UDim2.fromOffset(244, 0)
		pCard.AutomaticSize = Enum.AutomaticSize.Y
		pCard.BackgroundColor3 = C_CARD_ALT
		pCard.BorderSizePixel = 0
		pCard.Parent = row
		addCorner(pCard, 5)
		addStroke(pCard, stCol, 1)
		addPadding(pCard, 8, 6)
		local pl = Instance.new("UIListLayout")
		pl.SortOrder = Enum.SortOrder.LayoutOrder
		pl.Padding = UDim.new(0, 4)
		pl.Parent = pCard

		local nameLbl = makeLabel(
			pCard,
			getPlayerDisplay(p) .. " (" .. tostring(p.DisplayName) .. ")",
			UDim2.new(1, 0, 0, 16),
			12,
			C_CREAM,
			FONT_HEAD
		)
		nameLbl.LayoutOrder = 1
		local stLbl = makeLabel(pCard, stText, UDim2.new(1, 0, 0, 15), 11, stCol, FONT_MONO)
		stLbl.LayoutOrder = 2
		local extraRole = if p.WarehouseRole ~= ""
			then "Склад: " .. tostring(p.WarehouseRole)
			elseif p.ReactorSubZone ~= "" then "Зона: " .. tostring(p.ReactorSubZone)
			else tostring(p.Zone or "—")
		local roleLbl = makeLabel(pCard, extraRole, UDim2.new(1, 0, 0, 14), 10, C_MUTED, FONT_BODY)
		roleLbl.LayoutOrder = 3

		local btnRow = makeFlowRow(pCard)
		btnRow.LayoutOrder = 4
		makeButton(
			btnRow,
			"Глядеть",
			UDim2.fromOffset(66, 22),
			C_PANEL,
			C_CREAM,
			10,
			function()
				setCameraObservePlayer(p.UserId, "Follow")
			end
		)
		makeButton(
			btnRow,
			"Поднять",
			UDim2.fromOffset(66, 22),
			C_GREEN_DARK,
			C_CREAM,
			10,
			function()
				sendCmd("G_REVIVE", { UserId = p.UserId })
			end
		)
		makeButton(
			btnRow,
			"Вытащить",
			UDim2.fromOffset(66, 22),
			C_AMBER_DIM,
			C_CREAM,
			10,
			function()
				sendCmd("G_UNSTUCK", { UserId = p.UserId })
			end
		)
	end

	-- Quick actions
	local qCard = makeCard(parent, "БЫСТРЫЕ ДЕЙСТВИЯ", C_AMBER)
	local qRow = makeFlowRow(qCard)
	if not snap.ShiftStarted then
		makeButton(
			qRow,
			"СТАРТ СМЕНЫ (ЭТАП 1)",
			UDim2.fromOffset(180, 34),
			C_GREEN_DARK,
			C_CREAM,
			11,
			function()
				sendCmd("SYS_START", { StartStage = 1 })
			end
		)
	end
	makeButton(
		qRow,
		if snap.Paused then "ПРОДОЛЖИТЬ ИГРУ" else "ПАУЗА",
		UDim2.fromOffset(140, 34),
		if snap.Paused then C_GREEN_DARK else C_AMBER_DIM,
		C_CREAM,
		11,
		function()
			sendCmd("G_PAUSE")
		end
	)
	makeButton(
		qRow,
		"СПАСТИ ВСЕХ (СТАН 15с)",
		UDim2.fromOffset(170, 34),
		C_RED_DARK,
		C_CREAM,
		11,
		function()
			sendCmd("G_PANIC")
		end
	)
	makeButton(
		qRow,
		"ВОССТАНОВИТЬ КАМЕРЫ",
		UDim2.fromOffset(165, 34),
		C_PANEL,
		C_CREAM,
		11,
		function()
			sendCmd("G_RECOVER_CLIENT")
		end
	)
	makeButton(
		qRow,
		"ПРОВЕРКА СВЯЗИ",
		UDim2.fromOffset(140, 34),
		C_PANEL,
		C_CREAM,
		11,
		function()
			sendCmd("SYS_SOUND_CHECK")
		end
	)
	for _, meta in ipairs(PultConfig.StageActions) do
		if meta.Stage == stage and meta.Category == "Help" and #qRow:GetChildren() < 9 then
			addActionButton(qRow, meta, cdMap)
		end
	end

	-- Recent events
	local logCard = makeCard(parent, "ПОСЛЕДНИЕ СОБЫТИЯ", C_BORDER)
	local logLines = snap.Log or {}
	local show = math.min(#logLines, 10)
	if show == 0 then
		makeLabel(
			logCard,
			"Событий пока нет.",
			UDim2.new(1, 0, 0, 16),
			11,
			C_MUTED,
			FONT_MONO
		)
	else
		for i = 1, show do
			makeLabel(
				logCard,
				tostring(logLines[i]),
				UDim2.new(1, 0, 0, 15),
				11,
				C_CREAM,
				FONT_MONO
			)
		end
	end
end

local function renderObserve(parent: Frame, snap: { [string]: any })
	local modeCard = makeCard(
		parent,
		"РЕЖИМ НАБЛЮДЕНИЯ (БЕЗ ТЕЛЕПОРТА ВЕДУЩЕГО)",
		C_AMBER
	)
	makeLabel(
		modeCard,
		"Текущий режим: "
			.. _camMode
			.. (if _camLocationId ~= nil then " · " .. _camLocationId else ""),
		UDim2.new(1, 0, 0, 18),
		12,
		C_CREAM,
		FONT_HEAD
	)
	local mRow = makeFlowRow(modeCard)
	makeButton(
		mRow,
		"СВОБОДНАЯ КАМЕРА (FreeCam)",
		UDim2.fromOffset(210, 34),
		if _camMode == "FreeCam" then C_AMBER_DIM else C_PANEL,
		C_CREAM,
		11,
		function()
			enterFreeCam()
			rebuildContent()
		end
	)
	makeButton(
		mRow,
		"МОЙ ПЕРСОНАЖ (СБРОС)",
		UDim2.fromOffset(180, 34),
		if _camMode == "Off" then C_GREEN_DARK else C_PANEL,
		C_CREAM,
		11,
		function()
			clearObservation()
			rebuildContent()
		end
	)
	if _camTargetUserId ~= nil then
		local tId = _camTargetUserId
		makeButton(
			mRow,
			"ВЕРНУТЬСЯ К ИГРОКУ",
			UDim2.fromOffset(165, 34),
			C_PANEL,
			C_CREAM,
			11,
			function()
				setCameraObservePlayer(tId, "Follow")
				rebuildContent()
			end
		)
	end
	makeLabel(
		modeCard,
		"FreeCam: WASD — движение, Q/E — вверх/вниз, Shift — ускорение, зажать ПКМ — поворот, колёсико — скорость. Режим «Взгляд» показывает только направление головы игрока (не трансляцию его UI).",
		UDim2.fromScale(1, 0),
		11,
		C_MUTED,
		FONT_BODY,
		Enum.TextXAlignment.Left,
		true
	).AutomaticSize =
		Enum.AutomaticSize.Y

	local pCard =
		makeCard(parent, "ИГРОКИ (БЫСТРОЕ ПЕРЕКЛЮЧЕНИЕ)", C_GREEN)
	for _, p in ipairs(snap.Players or {}) do
		if p.IsSpectator == true then
			continue
		end
		local stText, stCol = getPlayerStatusText(p)
		local row = makeFlowRow(pCard, 34)
		makeLabel(
			row,
			string.format("%s · %s · %s", getPlayerDisplay(p), stText, tostring(p.Zone or "—")),
			UDim2.fromOffset(320, 32),
			12,
			stCol,
			FONT_BODY
		)
		makeButton(
			row,
			"Следить (3-е лицо)",
			UDim2.fromOffset(145, 30),
			if _camMode == "Follow" and _camTargetUserId == p.UserId then C_AMBER_DIM else C_PANEL,
			C_CREAM,
			11,
			function()
				setCameraObservePlayer(p.UserId, "Follow")
				rebuildContent()
			end
		)
		makeButton(
			row,
			"Ракурс взгляда",
			UDim2.fromOffset(130, 30),
			if _camMode == "POV" and _camTargetUserId == p.UserId then C_AMBER_DIM else C_PANEL,
			C_CREAM,
			11,
			function()
				setCameraObservePlayer(p.UserId, "POV")
				rebuildContent()
			end
		)
	end

	local lCard = makeCard(parent, "КАМЕРЫ ЛОКАЦИЙ (StreamingEnabled FOCUS)", C_BLUE)
	local lRow = makeFlowRow(lCard)
	for _, loc in ipairs(PultConfig.LocationCameras) do
		local active = _camMode == "Location" and _camLocationId == loc.Id
		makeButton(
			lRow,
			loc.Label,
			UDim2.fromOffset(162, 32),
			if active then C_AMBER_DIM else C_CARD_ALT,
			C_CREAM,
			11,
			function()
				setCameraLocation(loc)
				rebuildContent()
			end
		)
	end
end

local function renderStage(parent: Frame, snap: { [string]: any })
	local liveStage = tonumber(snap.Stage) or 1
	local stage = if _selectedStageTab > 0 then _selectedStageTab else liveStage
	local cdMap = (snap.Cooldowns or {}) :: { [string]: number }

	local pickCard = makeCard(parent, "ВЫБОР ЭТАПА", C_AMBER)
	local pRow = makeFlowRow(pickCard, 30)
	makeButton(
		pRow,
		"Текущий (" .. (STAGE_NAMES[liveStage] or "?") .. ")",
		UDim2.fromOffset(150, 28),
		if _selectedStageTab == 0 then C_AMBER_DIM else C_PANEL,
		C_CREAM,
		11,
		function()
			_selectedStageTab = 0
			rebuildContent()
		end
	)
	for s = 1, 5 do
		makeButton(
			pRow,
			STAGE_NAMES[s],
			UDim2.fromOffset(108, 28),
			if _selectedStageTab == s then C_AMBER_DIM else C_PANEL,
			C_CREAM,
			11,
			function()
				_selectedStageTab = s
				rebuildContent()
			end
		)
	end

	-- Live telemetry card for active stage
	local detail = (snap.StageDetail or {}) :: { [string]: any }
	if stage == liveStage then
		local tCard =
			makeCard(parent, "ТЕЛЕМЕТРИЯ: " .. (STAGE_NAMES[stage] or "?"), C_GREEN)
		local summary = ""
		if stage == 1 then
			summary = string.format(
				"Активен: %s  |  Грузов: %s/%s  |  Жизни: %s/%s  |  Код: %s (%s с)  |  Прорыв: %s",
				tostring(detail.Active),
				tostring(detail.Delivered or 0),
				tostring(detail.TargetDeliveries or 3),
				tostring(detail.Lives or 0),
				tostring(detail.MaxLives or 3),
				tostring(detail.Code or "—"),
				tostring(detail.CodeExpiresIn or 0),
				tostring(detail.BreachActive)
			)
		elseif stage == 2 then
			summary = string.format(
				"Активен: %s  |  Таймер: %s/%s с  |  Печь: %s%%  |  Кот: %s%%  |  Рация: %s  |  Окна пробито: %s/%s  |  Монстр: %s",
				tostring(detail.Active),
				tostring(detail.TimeLeft or 0),
				tostring(detail.Duration or 120),
				tostring(detail.Heat or 0),
				tostring(detail.CatHunger or 0),
				if detail.RadioOnline then "РАБОТАЕТ" else "СЛОМАНА",
				tostring(detail.BrokenWindows or 0),
				tostring(detail.TotalWindows or 0),
				tostring(detail.MonsterState or "—")
			)
		elseif stage == 3 then
			summary = string.format(
				"Активен: %s  |  Улик: %s/%s  |  Код: %s  |  В шкафах: %s  |  Монстр: %s",
				tostring(detail.Active),
				tostring(detail.FoundCount or 0),
				tostring(detail.CluesTotal or 4),
				tostring(detail.CodeString or "—"),
				tostring(detail.LockersOccupied or 0),
				tostring(detail.MonsterState or "—")
			)
		elseif stage == 4 then
			summary = string.format(
				"Активен: %s  |  Фаза: %s  |  Зона: %s  |  Закрыто: %s/%s  |  Щиток №: %s  |  Монстр: %s (стан %s с)",
				tostring(detail.Active),
				tostring(detail.Phase or "—"),
				tostring(detail.ActiveZone or "Хаб"),
				tostring(detail.CompletedCount or 0),
				tostring(detail.TotalZones or 3),
				tostring(detail.TargetPanelNumber or "—"),
				tostring(detail.MonsterName or "—"),
				tostring(detail.MonsterStunRemaining or 0)
			)
		elseif stage == 5 then
			summary = string.format(
				"Активен: %s  |  Фаза: %s/3  |  ОЗ: %s/%s  |  Узлы: %s/%s  |  Реле: %s/%s  |  Синхр.: %s с  |  Атака: %s",
				tostring(detail.Active),
				tostring(detail.Phase or 0),
				tostring(detail.Hp or 0),
				tostring(detail.MaxHp or 100),
				tostring(detail.NodesDone or 0),
				tostring(detail.NodesNeeded or 0),
				tostring(detail.RelaysDone or 0),
				tostring(detail.RelaysNeeded or 0),
				tostring(detail.SyncRemaining or 0),
				tostring(detail.ActiveAttack or "—")
			)
		end
		makeLabel(
			tCard,
			summary,
			UDim2.fromScale(1, 0),
			12,
			C_CREAM,
			FONT_MONO,
			Enum.TextXAlignment.Left,
			true
		).AutomaticSize =
			Enum.AutomaticSize.Y
	end

	local helpCard =
		makeCard(parent, "РУЧНАЯ ПОМОЩЬ И ВМЕШАТЕЛЬСТВО", C_GREEN)
	local hRow = makeFlowRow(helpCard)
	for _, meta in ipairs(PultConfig.StageActions) do
		if meta.Stage == stage and meta.Category == "Help" then
			addActionButton(hRow, meta, cdMap)
		end
	end

	local trollCard =
		makeCard(parent, "ПУГАЛКИ / УСЛОЖНЕНИЕ", Color3.fromRGB(220, 130, 60))
	local trRow = makeFlowRow(trollCard)
	local trollCount = 0
	for _, meta in ipairs(PultConfig.StageActions) do
		if meta.Stage == stage and meta.Category == "Troll" then
			addActionButton(trRow, meta, cdMap)
			trollCount += 1
		end
	end
	if trollCount == 0 then
		makeLabel(
			trRow,
			"Для этого этапа нет пугалок.",
			UDim2.new(1, 0, 0, 20),
			11,
			C_MUTED,
			FONT_BODY
		)
	end

	local srvCard = makeCard(
		parent,
		"СЛУЖЕБНЫЕ ДЕЙСТВИЯ (С ПОДТВЕРЖДЕНИЕМ)",
		C_RED
	)
	local sRow = makeFlowRow(srvCard)
	for _, meta in ipairs(PultConfig.StageActions) do
		if meta.Stage == stage and meta.Category == "Service" then
			addActionButton(sRow, meta, cdMap)
		end
	end
end

local function renderVoice(parent: Frame, snap: { [string]: any })
	local av = snap.ActiveVoice
	local activeCard = makeCard(parent, "СЕЙЧАС ГОВОРИТ / АДРЕСАТ", C_BLUE)
	makeLabel(
		activeCard,
		if av ~= nil
			then string.format(
				"[%s] %s  (%.1f с)",
				tostring(av.Id),
				tostring(av.Text),
				tonumber(av.RemainingSec) or 0
			)
			else "Эфир свободен",
		UDim2.fromScale(1, 0),
		12,
		if av ~= nil then C_AMBER else C_MUTED,
		FONT_BODY,
		Enum.TextXAlignment.Left,
		true
	).AutomaticSize =
		Enum.AutomaticSize.Y

	local tRow = makeFlowRow(activeCard, 28)
	makeButton(
		tRow,
		"Вся команда",
		UDim2.fromOffset(102, 26),
		if _voiceTargetUserId == 0 then C_AMBER_DIM else C_PANEL,
		C_CREAM,
		11,
		function()
			_voiceTargetUserId = 0
			rebuildContent()
		end
	)
	for _, p in ipairs(snap.Players or {}) do
		if p.IsSpectator == true then
			continue
		end
		makeButton(
			tRow,
			getPlayerDisplay(p),
			UDim2.fromOffset(86, 26),
			if _voiceTargetUserId == p.UserId then C_AMBER_DIM else C_PANEL,
			C_CREAM,
			11,
			function()
				_voiceTargetUserId = p.UserId
				rebuildContent()
			end
		)
	end
	makeButton(
		tRow,
		"СТОП РЕЧЬ",
		UDim2.fromOffset(100, 26),
		C_RED_DARK,
		C_CREAM,
		11,
		function()
			sendCmd("V_CANCEL_OWN")
		end
	)
	makeButton(
		tRow,
		"Авто-Дежурный: " .. (if snap.KioskAutoReply then "ВКЛ" else "ВЫКЛ"),
		UDim2.fromOffset(150, 26),
		C_PANEL,
		C_CREAM,
		10,
		function()
			sendCmd("V_TOGGLE_AUTO")
		end
	)

	-- Filters & Search
	local filterCard =
		makeCard(parent, "ФИЛЬТРЫ И ПОИСК (27 РУЧНЫХ РЕПЛИК)", C_AMBER)
	local searchBox = Instance.new("TextBox")
	searchBox.Size = UDim2.new(1, 0, 0, 30)
	searchBox.BackgroundColor3 = C_BG
	searchBox.BorderSizePixel = 0
	searchBox.PlaceholderText = "Поиск по тексту, ID или названию..."
	searchBox.Text = _voiceSearch
	searchBox.TextColor3 = C_CREAM
	searchBox.PlaceholderColor3 = C_MUTED
	searchBox.Font = FONT_BODY
	searchBox.TextSize = 12
	searchBox.ClearTextOnFocus = false
	searchBox.Parent = filterCard
	addCorner(searchBox, 4)
	addStroke(searchBox, C_BORDER, 1)
	addPadding(searchBox, 8, 0)
	searchBox.FocusLost:Connect(function()
		_voiceSearch = string.lower(searchBox.Text)
		rebuildContent()
	end)

	local wRow = makeFlowRow(filterCard, 24)
	for _, w in ipairs({
		"Все",
		"Алиса",
		"Лиза",
		"Макс",
		"Команда",
		"Общие",
	}) do
		makeButton(
			wRow,
			w,
			UDim2.fromOffset(74, 22),
			if _voiceWhoFilter == w then C_AMBER_DIM else C_PANEL,
			C_CREAM,
			10,
			function()
				_voiceWhoFilter = w
				_voiceSpecialFilter = "None"
				rebuildContent()
			end
		)
	end
	makeButton(
		wRow,
		"★ Избр.",
		UDim2.fromOffset(68, 22),
		if _voiceSpecialFilter == "Fav" then C_AMBER_DIM else C_PANEL,
		C_AMBER,
		10,
		function()
			_voiceSpecialFilter = if _voiceSpecialFilter == "Fav" then "None" else "Fav"
			rebuildContent()
		end
	)
	makeButton(
		wRow,
		"История",
		UDim2.fromOffset(72, 22),
		if _voiceSpecialFilter == "History" then C_AMBER_DIM else C_PANEL,
		C_CREAM,
		10,
		function()
			_voiceSpecialFilter = if _voiceSpecialFilter == "History" then "None" else "History"
			rebuildContent()
		end
	)

	local stRow = makeFlowRow(filterCard, 24)
	for _, st in ipairs({
		"Все",
		"Склад",
		"Дом",
		"Архив",
		"Реактор",
		"Финал",
	}) do
		makeButton(
			stRow,
			st,
			UDim2.fromOffset(72, 22),
			if _voiceStageFilter == st then C_AMBER_DIM else C_PANEL,
			C_CREAM,
			10,
			function()
				_voiceStageFilter = st
				rebuildContent()
			end
		)
	end
	for _, kd in ipairs({ "Сюжет", "Помощь", "Шутка" }) do
		makeButton(
			stRow,
			kd,
			UDim2.fromOffset(72, 22),
			if _voiceKindFilter == kd then C_BLUE else C_PANEL,
			C_CREAM,
			10,
			function()
				_voiceKindFilter = if _voiceKindFilter == kd then "Все" else kd
				rebuildContent()
			end
		)
	end

	-- History view
	if _voiceSpecialFilter == "History" then
		local histCard = makeCard(parent, "ИСТОРИЯ ИСПОЛЬЗОВАНИЯ", C_BORDER)
		local hist = snap.VoiceHistory or {}
		if #hist == 0 then
			makeLabel(
				histCard,
				"Пока ни одной ручной реплики не отправлялось.",
				UDim2.new(1, 0, 0, 18),
				11,
				C_MUTED,
				FONT_BODY
			)
		else
			for _, h in ipairs(hist) do
				makeLabel(
					histCard,
					string.format(
						"%s  [%s] %s → %s",
						tostring(h.TimeStr),
						tostring(h.Id),
						tostring(h.Title),
						tostring(h.TargetName)
					),
					UDim2.new(1, 0, 0, 16),
					11,
					C_CREAM,
					FONT_MONO
				)
			end
		end
	end

	-- Voice cards
	local voiceCdMap = (snap.VoiceCooldowns or {}) :: { [string]: number }
	local quipCd = tonumber(snap.QuipCooldownRemaining) or 0
	local whoMap = {
		Alisa = "Алиса",
		Liza = "Лиза",
		Max = "Макс",
		All = "Команда",
		General = "Общие",
	}
	local stageMap = {
		Any = "Все",
		Warehouse = "Склад",
		Cabin = "Дом",
		Archive = "Архив",
		Reactor = "Реактор",
		Finale = "Финал",
	}
	local kindMap = { Scene = "Сюжет", Help = "Помощь", Quip = "Шутка" }

	local shown = 0
	for _, entry in ipairs(PultConfig.ManualVoiceLines) do
		local clip = VoiceAtlasConfig.GetClip(entry.Id)
		local subtitle = if clip ~= nil then clip.Subtitle else "(нет текста)"
		local dur = if clip ~= nil then clip.Duration else 0
		local whoRu = whoMap[entry.Who] or "Общие"
		local stRu = stageMap[entry.Stage] or "Все"
		local kdRu = kindMap[entry.Kind] or "Шутка"

		if _voiceSpecialFilter == "Fav" and not _voiceFavorites[entry.Id] then
			continue
		end
		if _voiceWhoFilter ~= "Все" and whoRu ~= _voiceWhoFilter then
			continue
		end
		if _voiceStageFilter ~= "Все" and stRu ~= _voiceStageFilter and stRu ~= "Все" then
			continue
		end
		if _voiceKindFilter ~= "Все" and kdRu ~= _voiceKindFilter then
			continue
		end
		if _voiceSearch ~= "" then
			local hay = string.lower(entry.Id .. " " .. entry.Title .. " " .. subtitle)
			if string.find(hay, _voiceSearch, 1, true) == nil then
				continue
			end
		end

		shown += 1
		local cdLeft = voiceCdMap[entry.Id] or 0
		if entry.Kind == "Quip" and quipCd > cdLeft then
			cdLeft = quipCd
		end
		local blockedReason = ""
		if snap.Boss66CutsceneActive == true then
			blockedReason = "Катсцена Босса"
		elseif entry.SceneOnly == "Cabin" and snap.Stage ~= 2 then
			blockedReason = "Только в Доме"
		elseif
			entry.SceneOnly == "FakeFinale" and (snap.Phase ~= "Finale" or snap.TrueFinaleActive)
		then
			blockedReason = "Только ложный финал"
		end

		local vCard = makeCard(parent, nil, if _voiceFavorites[entry.Id] then C_AMBER else C_BORDER)
		local topRow = makeFlowRow(vCard, 22)
		makeLabel(
			topRow,
			string.format(
				"[%s] %s  ·  %s  ·  %s  ·  %.1f с",
				entry.Id,
				entry.Title,
				kdRu,
				whoRu,
				dur
			),
			UDim2.fromOffset(500, 20),
			11,
			C_AMBER,
			FONT_MONO
		)
		if blockedReason ~= "" then
			makeLabel(
				topRow,
				"⛔ " .. blockedReason,
				UDim2.fromOffset(140, 20),
				10,
				C_RED,
				FONT_HEAD
			)
		end

		local subLbl = makeLabel(
			vCard,
			subtitle,
			UDim2.fromScale(1, 0),
			12,
			C_CREAM,
			FONT_BODY,
			Enum.TextXAlignment.Left,
			true
		)
		subLbl.AutomaticSize = Enum.AutomaticSize.Y

		local bRow = makeFlowRow(vCard, 28)
		makeButton(
			bRow,
			if _voiceFavorites[entry.Id] then "★" else "☆",
			UDim2.fromOffset(34, 26),
			C_PANEL,
			C_AMBER,
			13,
			function()
				_voiceFavorites[entry.Id] = not _voiceFavorites[entry.Id]
				rebuildContent()
			end
		)
		makeButton(bRow, "♪ Себе", UDim2.fromOffset(74, 26), C_PANEL, C_BLUE, 11, function()
			DialogueController.PreviewVoiceLocal(entry.Id)
		end)
		local sendText = if cdLeft > 0
			then string.format("КД %d с", cdLeft)
			else "СКАЗАТЬ"
		makeButton(
			bRow,
			sendText,
			UDim2.fromOffset(108, 26),
			if blockedReason ~= "" or cdLeft > 0 then C_PANEL else C_GREEN_DARK,
			C_CREAM,
			11,
			function()
				sendCmd("V_VOICE_ID", {
					VoiceId = entry.Id,
					TargetUserId = _voiceTargetUserId,
				})
			end
		)
	end

	if shown == 0 then
		makeLabel(
			parent,
			"Ни одна реплика не подходит под выбранные фильтры.",
			UDim2.new(1, 0, 0, 24),
			12,
			C_MUTED,
			FONT_BODY
		)
	end

	-- Custom text cue
	local freeCard = makeCard(
		parent,
		"СВОЯ ТЕКСТОВАЯ РЕПЛИКА (ЧЕРЕЗ ФИЛЬТР ROBLOX)",
		C_BORDER
	)
	local fBox = Instance.new("TextBox")
	fBox.Size = UDim2.new(1, 0, 0, 30)
	fBox.BackgroundColor3 = C_BG
	fBox.BorderSizePixel = 0
	fBox.PlaceholderText = "До 80 символов ({имя}, {до_полуночи})..."
	fBox.Text = _customText
	fBox.TextColor3 = C_CREAM
	fBox.PlaceholderColor3 = C_MUTED
	fBox.Font = FONT_BODY
	fBox.TextSize = 12
	fBox.ClearTextOnFocus = false
	fBox.Parent = freeCard
	addCorner(fBox, 4)
	addStroke(fBox, C_BORDER, 1)
	addPadding(fBox, 8, 0)
	fBox:GetPropertyChangedSignal("Text"):Connect(function()
		_customText = fBox.Text
	end)
	makeButton(
		freeCard,
		"ОТПРАВИТЬ ТЕКСТ",
		UDim2.fromOffset(150, 28),
		C_BLUE,
		C_CREAM,
		11,
		function()
			sendCmd("V_FREE", { Text = fBox.Text, TargetUserId = _voiceTargetUserId })
			fBox.Text = ""
			_customText = ""
		end
	)
end

local function renderBalance(parent: Frame, snap: { [string]: any })
	local pCard = makeCard(parent, "ДАВЛЕНИЕ И АВТО-РЕЖИССЁР", C_AMBER)
	local curP = tonumber(snap.PressureLevel) or 3
	local pRow = makeFlowRow(pCard, 32)
	for lvl = 1, 5 do
		local info = PultConfig.PressureLevels[lvl]
		makeButton(
			pRow,
			info.Label,
			UDim2.fromOffset(134, 30),
			if curP == lvl then C_AMBER_DIM else C_PANEL,
			C_CREAM,
			10,
			function()
				sendCmd("BAL_PRESSURE", { Delta = lvl - curP })
			end
		)
	end
	local tRow = makeFlowRow(pCard, 28)
	makeButton(
		tRow,
		"Авто-режиссёр: " .. (if snap.AutoDirector then "ВКЛ" else "ВЫКЛ"),
		UDim2.fromOffset(170, 26),
		C_PANEL,
		C_CREAM,
		11,
		function()
			sendCmd("BAL_TOGGLE_AUTO")
		end
	)
	makeButton(
		tRow,
		"Плавное применение: "
			.. (if snap.SmoothBalance then "ВКЛ" else "ВЫКЛ"),
		UDim2.fromOffset(195, 26),
		C_PANEL,
		C_CREAM,
		11,
		function()
			sendCmd("BAL_TOGGLE_SMOOTH")
		end
	)
	makeButton(
		tRow,
		"ОТМЕНИТЬ ПОСЛЕДНЕЕ",
		UDim2.fromOffset(170, 26),
		C_RED_DARK,
		C_CREAM,
		11,
		function()
			sendCmd("BAL_UNDO")
		end
	)

	local balVals = (snap.BalanceValues or {}) :: { [string]: number }
	for s = 1, 5 do
		local sCard = makeCard(parent, "БАЛАНС: " .. (STAGE_NAMES[s] or "?"), C_BORDER)
		for id, def in pairs(PultConfig.BalanceDefs) do
			if def.Stage ~= s then
				continue
			end
			local curVal = balVals[id] or def.Default
			local r = makeFlowRow(sCard, 28)
			makeLabel(r, def.Label, UDim2.fromOffset(240, 26), 12, C_CREAM, FONT_BODY)
			makeButton(r, "−", UDim2.fromOffset(32, 26), C_PANEL, C_CREAM, 14, function()
				sendCmd("BAL_SET", { Name = id, Value = curVal - def.Step })
			end)
			makeLabel(
				r,
				string.format("%.2f%s", curVal, def.Unit),
				UDim2.fromOffset(74, 26),
				12,
				C_AMBER,
				FONT_MONO,
				Enum.TextXAlignment.Center
			)
			makeButton(r, "+", UDim2.fromOffset(32, 26), C_PANEL, C_CREAM, 14, function()
				sendCmd("BAL_SET", { Name = id, Value = curVal + def.Step })
			end)
			makeButton(r, "Сброс", UDim2.fromOffset(62, 26), C_PANEL, C_MUTED, 10, function()
				sendCmd("BAL_RESET", { Name = id })
			end)
		end
	end
end

local function renderCrew(parent: Frame, snap: { [string]: any })
	local topCard = makeCard(parent, "РАСПРЕДЕЛЕНИЕ РОЛЕЙ", C_AMBER)
	local tr = makeFlowRow(topCard, 30)
	makeButton(
		tr,
		"АВТО-РОЛИ",
		UDim2.fromOffset(120, 28),
		C_GREEN_DARK,
		C_CREAM,
		11,
		function()
			sendCmd("SYS_AUTO_ROLES")
		end
	)
	makeButton(
		tr,
		"+50 ТАЛОНОВ ВСЕМ",
		UDim2.fromOffset(150, 28),
		C_PANEL,
		C_CREAM,
		11,
		function()
			sendCmd("G_TOKENS", { Delta = 50 })
		end
	)
	makeButton(
		tr,
		"СКРИМЕРЫ: " .. tostring(snap.ScreamerMode or "Normal"),
		UDim2.fromOffset(170, 28),
		C_PANEL,
		C_CREAM,
		11,
		function()
			sendCmd("SYS_SCREAMER_MODE")
		end
	)

	for _, p in ipairs(snap.Players or {}) do
		local stText, stCol = getPlayerStatusText(p)
		local pCard = makeCard(
			parent,
			string.format("%s  (%s)", getPlayerDisplay(p), tostring(p.DisplayName)),
			stCol
		)
		makeLabel(
			pCard,
			string.format(
				"Статус: %s  |  Зона: %s  |  Роль Склада: %s  |  Реактор: %s  |  Талоны: %s  |  Связь: %s",
				stText,
				tostring(p.Zone or "—"),
				if p.WarehouseRole ~= "" then p.WarehouseRole else "—",
				if p.ReactorSubZone ~= "" then p.ReactorSubZone else "—",
				tostring(p.Tokens or 0),
				if p.SoundReady then "ДА" else "—"
			),
			UDim2.fromScale(1, 0),
			11,
			C_CREAM,
			FONT_MONO,
			Enum.TextXAlignment.Left,
			true
		).AutomaticSize =
			Enum.AutomaticSize.Y
		if p.IsSpectator ~= true then
			local bRow = makeFlowRow(pCard)
			makeButton(
				bRow,
				"Наблюдать",
				UDim2.fromOffset(96, 26),
				C_PANEL,
				C_CREAM,
				10,
				function()
					setCameraObservePlayer(p.UserId, "Follow")
				end
			)
			makeButton(
				bRow,
				"Воскресить",
				UDim2.fromOffset(96, 26),
				C_GREEN_DARK,
				C_CREAM,
				10,
				function()
					sendCmd("G_REVIVE", { UserId = p.UserId })
				end
			)
			makeButton(
				bRow,
				"Вытащить",
				UDim2.fromOffset(88, 26),
				C_AMBER_DIM,
				C_CREAM,
				10,
				function()
					sendCmd("G_UNSTUCK", { UserId = p.UserId })
				end
			)
			makeButton(
				bRow,
				"Сброс UI/камеры",
				UDim2.fromOffset(122, 26),
				C_PANEL,
				C_CREAM,
				10,
				function()
					sendCmd("G_RECOVER_CLIENT", { UserId = p.UserId })
				end
			)
			makeButton(
				bRow,
				"Цель озвучки",
				UDim2.fromOffset(104, 26),
				C_BLUE,
				C_CREAM,
				10,
				function()
					_voiceTargetUserId = p.UserId
					_activeSection = "Voice"
					setExpanded(true)
					rebuildContent()
				end
			)
			makeButton(
				bRow,
				"+25 тал.",
				UDim2.fromOffset(72, 26),
				C_PANEL,
				C_CREAM,
				10,
				function()
					sendCmd("G_TOKENS", { UserId = p.UserId, Delta = 25 })
				end
			)
			makeButton(
				bRow,
				"Сменить роль",
				UDim2.fromOffset(104, 26),
				C_PANEL,
				C_CREAM,
				10,
				function()
					sendCmd("SYS_ROLE", { UserId = p.UserId })
				end
			)
		end
	end
end

local function renderEmergency(parent: Frame, snap: { [string]: any })
	local safeCard = makeCard(
		parent,
		"БЕЗОПАСНОЕ ВОССТАНОВЛЕНИЕ (БЕЗ ПЕРЕЗАПУСКА СЕРВЕРА)",
		C_GREEN
	)
	local sRow = makeFlowRow(safeCard)
	makeButton(
		sRow,
		if snap.Paused then "ПРОДОЛЖИТЬ" else "ПАУЗА",
		UDim2.fromOffset(140, 34),
		C_AMBER_DIM,
		C_CREAM,
		11,
		function()
			sendCmd("G_PAUSE")
		end
	)
	makeButton(
		sRow,
		"ВОСКРЕСИТЬ ВСЕХ",
		UDim2.fromOffset(155, 34),
		C_GREEN_DARK,
		C_CREAM,
		11,
		function()
			sendCmd("G_REVIVE")
		end
	)
	makeButton(
		sRow,
		"ВОССТАНОВИТЬ КАМЕРУ И УПРАВЛЕНИЕ",
		UDim2.fromOffset(235, 34),
		C_PANEL,
		C_CREAM,
		11,
		function()
			sendCmd("G_RECOVER_CLIENT")
		end
	)
	makeButton(
		sRow,
		"СБРОСИТЬ ЛИФТ И ФЕЙДЫ",
		UDim2.fromOffset(195, 34),
		C_PANEL,
		C_CREAM,
		11,
		function()
			sendCmd("G_RECOVER_TRANSITION")
		end
	)
	makeButton(
		sRow,
		"ОСТАНОВИТЬ РЕПЛИКУ",
		UDim2.fromOffset(165, 34),
		C_PANEL,
		C_CREAM,
		11,
		function()
			sendCmd("V_MUTE")
		end
	)

	local dangerCard = makeCard(
		parent,
		"ОПАСНЫЕ ДЕЙСТВИЯ (ТРЕБУЮТ ПОДТВЕРЖДЕНИЯ)",
		C_RED
	)
	local dRow = makeFlowRow(dangerCard)
	makeButton(
		dRow,
		"ПЕРЕЗАПУСТИТЬ ЭТАП",
		UDim2.fromOffset(175, 34),
		C_RED_DARK,
		C_CREAM,
		11,
		function()
			local st = tonumber(snap.Stage) or 1
			askConfirm(
				"Перезапуск этапа",
				"Перезапустить " .. (STAGE_NAMES[st] or "?") .. "?",
				function()
					sendCmd("S" .. tostring(math.min(st, 4)) .. "_C2")
				end
			)
		end
	)
	makeButton(
		dRow,
		"ПОВТОРИТЬ КАТСЦЕНУ ЛОВУШКИ",
		UDim2.fromOffset(215, 34),
		C_RED_DARK,
		C_CREAM,
		11,
		function()
			askConfirm(
				"Катсцена ловушки",
				"Сбросить ловушку и запустить падение к Боссу заново?",
				function()
					sendCmd("G_REPLAY_TRAP")
				end
			)
		end
	)
	makeButton(
		dRow,
		"ПЕРЕЗАПУСТИТЬ ФАЗУ БОССА",
		UDim2.fromOffset(195, 34),
		C_RED_DARK,
		C_CREAM,
		11,
		function()
			askConfirm(
				"Фаза Босса",
				"Сбросить узлы, реле и ОЗ текущей фазы Босса №66?",
				function()
					sendCmd("G_BOSS_RESTART_PHASE")
				end
			)
		end
	)
	makeButton(
		dRow,
		"ЗАСЧИТАТЬ ЭТАП → ДАЛЬШЕ",
		UDim2.fromOffset(195, 34),
		C_RED_DARK,
		C_CREAM,
		11,
		function()
			local st = math.min(tonumber(snap.Stage) or 1, 4)
			askConfirm(
				"Аварийный пропуск",
				"Принудительно засчитать этап "
					.. (STAGE_NAMES[st] or "?")
					.. "?",
				function()
					sendCmd("S" .. tostring(st) .. "_C1")
				end
			)
		end
	)
	makeButton(
		dRow,
		"СБРОС ВСЕЙ СМЕНЫ В ЛОББИ",
		UDim2.fromOffset(205, 34),
		Color3.fromRGB(120, 24, 24),
		C_CREAM,
		11,
		function()
			askConfirm(
				"Полный сброс",
				"Остановить все этапы и вернуть команду в Лобби?",
				function()
					sendCmd("G_RESET_SHIFT")
				end
			)
		end
	)

	local logCard = makeCard(parent, "ЖУРНАЛ ДЕЙСТВИЙ ПУЛЬТА", C_BORDER)
	local logs = snap.Log or {}
	if #logs == 0 then
		makeLabel(logCard, "Журнал пуст.", UDim2.new(1, 0, 0, 18), 11, C_MUTED, FONT_MONO)
	else
		for _, line in ipairs(logs) do
			makeLabel(logCard, tostring(line), UDim2.new(1, 0, 0, 15), 11, C_CREAM, FONT_MONO)
		end
	end
end

local function renderFinale(parent: Frame, snap: { [string]: any })
	local fin = (snap.FinaleStatus or {}) :: { [string]: any }
	local stCard = makeCard(parent, "СТАТУС ФИНАЛА И САЛЮТА", C_AMBER)
	makeLabel(
		stCard,
		string.format(
			"Ложный финал: %s  |  Истинный финал: %s  |  Подарки открыты: %s  |  Салют придержан: %s  |  Салют запущен: %s",
			if fin.FakeRoomActive then "ДА" else "НЕТ",
			if fin.TrueCelebrationActive then "ДА" else "НЕТ",
			if fin.GiftsUnlocked then "ДА" else "НЕТ",
			if fin.SaluteHeld then "ДА" else "НЕТ",
			if fin.SaluteTriggered then "ДА" else "НЕТ"
		),
		UDim2.fromScale(1, 0),
		12,
		C_CREAM,
		FONT_MONO,
		Enum.TextXAlignment.Left,
		true
	).AutomaticSize =
		Enum.AutomaticSize.Y

	local cardsCard = makeCard(
		parent,
		"ОТКРЫТКИ УЧАСТНИКОВ (БЕЗ УЧАСТИЯ ВЕДУЩЕГО)",
		C_GREEN
	)
	for _, c in ipairs(fin.Cards or {}) do
		if not c.Assigned then
			continue
		end
		local stateStr = if c.Closed
			then "ЗАКРЫЛ ✓"
			elseif c.Reading then "ЧИТАЕТ СЕЙЧАС"
			elseif c.Opened then "ОТКРЫЛ"
			else "НЕ ОТКРЫЛ"
		local col = if c.Closed then C_GREEN elseif c.Reading then C_AMBER else C_MUTED
		makeLabel(
			cardsCard,
			string.format("%s (%s) — %s", tostring(c.Name), tostring(c.RoleKey), stateStr),
			UDim2.new(1, 0, 0, 20),
			12,
			col,
			FONT_HEAD
		)
	end

	local cCard = makeCard(parent, "УПРАВЛЕНИЕ ФИНАЛОМ", C_AMBER)
	local row = makeFlowRow(cCard)
	makeButton(
		row,
		"ЗАПУСТИТЬ ЛОЖНЫЙ ФИНАЛ",
		UDim2.fromOffset(195, 32),
		C_PANEL,
		C_CREAM,
		11,
		function()
			askConfirm(
				"Финал",
				"Перенести команду в ложный финал к подарку?",
				function()
					sendCmd("G_FINALE_NOW")
				end
			)
		end
	)
	makeButton(
		row,
		if fin.SaluteHeld
			then "СНЯТЬ ПАУЗУ САЛЮТА"
			else "ПРИДЕРЖАТЬ САЛЮТ",
		UDim2.fromOffset(175, 32),
		if fin.SaluteHeld then C_AMBER_DIM else C_PANEL,
		C_CREAM,
		11,
		function()
			sendCmd("FIN_HOLD_SALUTE", { Held = not fin.SaluteHeld })
		end
	)
	makeButton(
		row,
		"РАЗБЛОКИРОВАТЬ ПОДАРКИ",
		UDim2.fromOffset(195, 32),
		C_GREEN_DARK,
		C_CREAM,
		11,
		function()
			sendCmd("FIN_UNLOCK_GIFTS")
		end
	)
	makeButton(
		row,
		"ЗАПУСТИТЬ F_FN09 + САЛЮТ",
		UDim2.fromOffset(195, 32),
		C_RED_DARK,
		C_CREAM,
		11,
		function()
			askConfirm(
				"Запуск салюта",
				"Запустить финальное поздравление и салют прямо сейчас?",
				function()
					sendCmd("FIN_LAUNCH_SALUTE")
				end
			)
		end
	)
	makeButton(
		row,
		"ПОВТОРИТЬ САЛЮТ",
		UDim2.fromOffset(155, 32),
		C_PANEL,
		C_CREAM,
		11,
		function()
			sendCmd("FIN_REPLAY_CELEBRATION")
		end
	)
	makeButton(
		row,
		"СОБРАТЬ В TrueFinaleRoom",
		UDim2.fromOffset(195, 32),
		C_PANEL,
		C_CREAM,
		11,
		function()
			sendCmd("FIN_RETURN_ROOM")
		end
	)
end

local function renderRehearsal(parent: Frame, snap: { [string]: any })
	local playOn = snap.OwnerRehearsalPlay == true
	local modeCard = makeCard(
		parent,
		"ПРОВЕРКА С ОДНОГО АККАУНТА (ТОЛЬКО ВЛАДЕЛЕЦ)",
		C_AMBER
	)
	makeLabel(
		modeCard,
		if playOn
			then "АКТИВЕН РЕЖИМ «Я ИГРАЮ» — вы участвуете как игрок Алиса (для соло-проверки в Roblox)."
			else "АКТИВЕН РЕЖИМ СМЕНЫ 3+1 — вы наблюдатель, вне команды.",
		UDim2.fromScale(1, 0),
		12,
		if playOn then C_GREEN else C_AMBER,
		FONT_HEAD,
		Enum.TextXAlignment.Left,
		true
	).AutomaticSize =
		Enum.AutomaticSize.Y
	local mRow = makeFlowRow(modeCard, 34)
	makeButton(
		mRow,
		if playOn
			then "ВЕРНУТЬСЯ В НАБЛЮДАТЕЛИ (3+1)"
			else "ВКЛЮЧИТЬ РЕЖИМ «Я ИГРАЮ» (СОЛО)",
		UDim2.fromOffset(260, 32),
		if playOn then C_AMBER_DIM else C_GREEN_DARK,
		C_CREAM,
		11,
		function()
			sendCmd("REH_TOGGLE_PLAY_MODE", { Play = not playOn })
		end
	)
	makeButton(
		mRow,
		"СИМУЛИРОВАТЬ НАПАРНИКОВ",
		UDim2.fromOffset(220, 32),
		C_BLUE,
		C_CREAM,
		11,
		function()
			sendCmd("REH_SIM_COOP")
		end
	)

	local jumpCard =
		makeCard(parent, "БЫСТРЫЙ ЗАПУСК ЛЮБОГО ЭТАПА", C_GREEN)
	local jRow = makeFlowRow(jumpCard)
	makeButton(
		jRow,
		"Лобби (сброс)",
		UDim2.fromOffset(125, 30),
		C_PANEL,
		C_CREAM,
		11,
		function()
			sendCmd("G_RESET_SHIFT")
		end
	)
	makeButton(jRow, "1. Склад", UDim2.fromOffset(100, 30), C_PANEL, C_CREAM, 11, function()
		sendCmd("REH_LAUNCH_STAGE", { Stage = 1 })
	end)
	makeButton(jRow, "2. Дом", UDim2.fromOffset(90, 30), C_PANEL, C_CREAM, 11, function()
		sendCmd("REH_LAUNCH_STAGE", { Stage = 2 })
	end)
	makeButton(jRow, "3. Архив", UDim2.fromOffset(95, 30), C_PANEL, C_CREAM, 11, function()
		sendCmd("REH_LAUNCH_STAGE", { Stage = 3 })
	end)
	makeButton(
		jRow,
		"4. Реактор",
		UDim2.fromOffset(110, 30),
		C_PANEL,
		C_CREAM,
		11,
		function()
			sendCmd("REH_LAUNCH_STAGE", { Stage = 4 })
		end
	)
	makeButton(
		jRow,
		"Ложный финал",
		UDim2.fromOffset(120, 30),
		C_PANEL,
		C_CREAM,
		11,
		function()
			sendCmd("G_FINALE_NOW")
		end
	)
	makeButton(
		jRow,
		"Катсцена ловушки",
		UDim2.fromOffset(145, 30),
		C_AMBER_DIM,
		C_CREAM,
		11,
		function()
			sendCmd("REH_LAUNCH_TRAP")
		end
	)
	makeButton(
		jRow,
		"Босс №66 (сразу)",
		UDim2.fromOffset(138, 30),
		C_RED_DARK,
		C_CREAM,
		11,
		function()
			sendCmd("REH_LAUNCH_BOSS")
		end
	)
	makeButton(
		jRow,
		"Истинный финал",
		UDim2.fromOffset(138, 30),
		C_GREEN_DARK,
		C_CREAM,
		11,
		function()
			sendCmd("REH_LAUNCH_TRUE_FINALE")
		end
	)

	local animCard = makeCard(
		parent,
		"ТЕСТ R15-АНИМАЦИЙ (ЛОКАЛЬНО НА СЕБЕ): " .. _previewAnimLabel,
		C_BLUE
	)
	local aRow = makeFlowRow(animCard)
	for _, ap in ipairs(ANIM_PREVIEWS) do
		makeButton(aRow, ap.Label, UDim2.fromOffset(102, 28), C_PANEL, C_CREAM, 11, function()
			PlayerAnimController.SetLocalPreviewClip(ap.Id)
			_previewAnimLabel = ap.Id
			rebuildContent()
		end)
	end
	makeButton(
		aRow,
		"Сброс позы",
		UDim2.fromOffset(102, 28),
		C_RED_DARK,
		C_CREAM,
		11,
		function()
			PlayerAnimController.SetLocalPreviewClip(nil)
			_previewAnimLabel = "Выкл"
			rebuildContent()
		end
	)

	local audCard = makeCard(
		parent,
		"ПРОВЕРКА 4 АУДИОАТЛАСОВ (ТОЛЬКО СЕБЕ)",
		C_AMBER
	)
	local auRow = makeFlowRow(audCard)
	for _, sample in ipairs(ATLAS_SAMPLES) do
		local status = _atlasStatus[sample.Atlas] or "не проверен"
		makeButton(
			auRow,
			sample.Label .. " (" .. status .. ")",
			UDim2.fromOffset(165, 30),
			C_PANEL,
			C_CREAM,
			10,
			function()
				DialogueController.PreviewVoiceLocal(sample.VoiceId)
				local id = VoiceAtlasConfig.GetAtlasSoundId(sample.Atlas)
				_atlasStatus[sample.Atlas] = if id ~= "" then "отправлен" else "нет ID"
				rebuildContent()
			end
		)
	end

	local diagCard = makeCard(parent, "ДИАГНОСТИКА СРЕДЫ", C_BORDER)
	local clipCount = PlayerAnimController.GetLoadedClipCount()
	local text = string.format(
		"IsStudio: %s  |  StreamingEnabled: %s  |  FPS: %d  |  R15 клипов: %d  |  Игроков: %d  |  IsSpectatorHost: %s  |  OwnerRehearsalPlay: %s",
		tostring(RunService:IsStudio()),
		tostring(Workspace.StreamingEnabled),
		math.floor(_fpsValue + 0.5),
		clipCount,
		#Players:GetPlayers(),
		tostring(snap.IsSpectatorHost),
		tostring(playOn)
	)
	makeLabel(
		diagCard,
		text,
		UDim2.fromScale(1, 0),
		11,
		C_CREAM,
		FONT_MONO,
		Enum.TextXAlignment.Left,
		true
	).AutomaticSize =
		Enum.AutomaticSize.Y
end

local _lastRebuiltSection = ""

rebuildContent = function()
	local scroll = _contentScroll
	local snap = _snapshot
	if scroll == nil or snap == nil then
		return
	end
	local keepScroll = (_lastRebuiltSection == _activeSection)
	local prevY = if keepScroll then scroll.CanvasPosition.Y else 0
	_lastRebuiltSection = _activeSection
	_contentTrove:Clean()
	for _, child in ipairs(scroll:GetChildren()) do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end

	local host = Instance.new("Frame")
	host.Size = UDim2.new(1, -4, 0, 0)
	host.AutomaticSize = Enum.AutomaticSize.Y
	host.BackgroundTransparency = 1
	host.Parent = scroll
	local ll = Instance.new("UIListLayout")
	ll.SortOrder = Enum.SortOrder.LayoutOrder
	ll.Padding = UDim.new(0, 8)
	ll.Parent = host

	if _activeSection == "Overview" then
		renderOverview(host, snap)
	elseif _activeSection == "Observe" then
		renderObserve(host, snap)
	elseif _activeSection == "Stage" then
		renderStage(host, snap)
	elseif _activeSection == "Voice" then
		renderVoice(host, snap)
	elseif _activeSection == "Balance" then
		renderBalance(host, snap)
	elseif _activeSection == "Crew" then
		renderCrew(host, snap)
	elseif _activeSection == "Emergency" then
		renderEmergency(host, snap)
	elseif _activeSection == "Finale" then
		renderFinale(host, snap)
	elseif _activeSection == "Rehearsal" then
		renderRehearsal(host, snap)
	end
	if keepScroll then
		task.defer(function()
			if scroll.Parent ~= nil then
				scroll.CanvasPosition = Vector2.new(0, prevY)
			end
		end)
	else
		scroll.CanvasPosition = Vector2.zero
	end
	_lastContentRebuild = os.clock()
end

local function updateHeaders(snap: { [string]: any })
	local st = tonumber(snap.Stage) or 1
	local stageText = STAGE_NAMES[st] or "Лобби"
	if _headerStageLbl ~= nil then
		_headerStageLbl.Text = string.format("%s · %s", stageText, tostring(snap.Phase or "Lobby"))
	end
	if _headerTimerLbl ~= nil then
		_headerTimerLbl.Text = fmtTime(tonumber(snap.RoundTime) or 0)
	end
	if _headerPauseBtn ~= nil then
		_headerPauseBtn.Text = if snap.Paused then "▶ ДАЛЬШЕ" else "|| ПАУЗА"
		_headerPauseBtn.BackgroundColor3 = if snap.Paused then C_GREEN_DARK else C_AMBER_DIM
	end
	if _compactPauseBtn ~= nil then
		_compactPauseBtn.Text = if snap.Paused then "▶" else "||"
		_compactPauseBtn.BackgroundColor3 = if snap.Paused then C_GREEN_DARK else C_AMBER_DIM
	end
	if _headerVoiceLbl ~= nil then
		if snap.ActiveVoice ~= nil then
			_headerVoiceLbl.Text = string.format(
				"🔊 %s (%.1fс)",
				tostring(snap.ActiveVoice.Id),
				tonumber(snap.ActiveVoice.RemainingSec) or 0
			)
			_headerVoiceLbl.TextColor3 = C_AMBER
		else
			_headerVoiceLbl.Text = "Эфир тих"
			_headerVoiceLbl.TextColor3 = C_MUTED
		end
	end
	if _compactStageLbl ~= nil then
		_compactStageLbl.Text =
			string.format("%s %s", stageText, fmtTime(tonumber(snap.RoundTime) or 0))
	end

	local fb = snap.LastFeedback
	if fb ~= nil and _feedbackBar ~= nil and _feedbackLbl ~= nil then
		if fb.At ~= _lastFeedbackAt then
			_lastFeedbackAt = fb.At
			_feedbackLbl.Text = tostring(fb.Reason or "")
			_feedbackBar.BackgroundColor3 = if fb.Ok then C_GREEN_DARK else C_RED_DARK
			_feedbackBar.Visible = true
		end
	end

	-- Compact player quick pills
	if _compactPlayersRow ~= nil then
		for _, ch in ipairs(_compactPlayersRow:GetChildren()) do
			if ch:IsA("GuiObject") then
				ch:Destroy()
			end
		end
		for _, p in ipairs(snap.Players or {}) do
			if p.IsSpectator == true then
				continue
			end
			local _, stCol = getPlayerStatusText(p)
			local active = _camTargetUserId == p.UserId
				and (_camMode == "Follow" or _camMode == "POV")
			makeButton(
				_compactPlayersRow,
				getPlayerDisplay(p),
				UDim2.fromOffset(72, 30),
				if active then C_AMBER_DIM else C_CARD,
				stCol,
				10,
				function()
					setCameraObservePlayer(p.UserId, "Follow")
				end
			)
		end
	end

	-- Bottom observation overlay when watching someone
	if _obsBadge ~= nil and _obsBadgeLbl ~= nil then
		if _camMode == "Off" or _expanded then
			_obsBadge.Visible = false
		else
			local label = if _camMode == "FreeCam"
				then "СВОБОДНАЯ КАМЕРА (WASD/QE/ПКМ)"
				elseif _camMode == "Location" then "КАМЕРА ЛОКАЦИИ: " .. tostring(
					_camLocationId
				)
				else "НАБЛЮДЕНИЕ"
			if (_camMode == "Follow" or _camMode == "POV") and _camTargetUserId ~= nil then
				for _, p in ipairs(snap.Players or {}) do
					if p.UserId == _camTargetUserId then
						local stTxt = getPlayerStatusText(p)
						label = string.format(
							"%s %s  |  %s  |  %s",
							if _camMode == "POV" then "[ВЗГЛЯД]" else "[СЛЕЖЕНИЕ]",
							getPlayerDisplay(p),
							stTxt,
							tostring(p.Zone or "—")
						)
						break
					end
				end
			end
			_obsBadgeLbl.Text = label
			_obsBadge.Visible = true
		end
	end
end

local function buildConsoleUi()
	if _built or _localPlayer == nil then
		return
	end
	_built = true
	local playerGui = _localPlayer:WaitForChild("PlayerGui", 10)
	if playerGui == nil then
		return
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "Station66PultUI"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 80
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = playerGui
	_gui = gui

	-- Compact Top Bar (visible when collapsed)
	local bar = Instance.new("Frame")
	bar.Name = "CompactBar"
	bar.Size = UDim2.fromOffset(0, 44)
	bar.AutomaticSize = Enum.AutomaticSize.X
	bar.Position = UDim2.new(0.5, 0, 0, 10)
	bar.AnchorPoint = Vector2.new(0.5, 0)
	bar.BackgroundColor3 = C_BG
	bar.BackgroundTransparency = 0.08
	bar.BorderSizePixel = 0
	bar.Visible = true
	bar.Parent = gui
	addCorner(bar, 6)
	addStroke(bar, C_AMBER_DIM, 1.5)
	addPadding(bar, 8, 6)
	_compactBar = bar

	local barLayout = Instance.new("UIListLayout")
	barLayout.FillDirection = Enum.FillDirection.Horizontal
	barLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	barLayout.SortOrder = Enum.SortOrder.LayoutOrder
	barLayout.Padding = UDim.new(0, 6)
	barLayout.Parent = bar

	_compactStageLbl =
		makeLabel(bar, "Станция #66", UDim2.fromOffset(132, 30), 11, C_AMBER, FONT_MONO)
	_compactStageLbl.LayoutOrder = 1
	local cPlayers = Instance.new("Frame")
	cPlayers.Size = UDim2.fromOffset(0, 32)
	cPlayers.AutomaticSize = Enum.AutomaticSize.X
	cPlayers.BackgroundTransparency = 1
	cPlayers.LayoutOrder = 2
	cPlayers.Parent = bar
	local cpl = Instance.new("UIListLayout")
	cpl.FillDirection = Enum.FillDirection.Horizontal
	cpl.SortOrder = Enum.SortOrder.LayoutOrder
	cpl.Padding = UDim.new(0, 4)
	cpl.Parent = cPlayers
	_compactPlayersRow = cPlayers

	local bFree = makeButton(
		bar,
		"Своб.",
		UDim2.fromOffset(56, 30),
		C_CARD,
		C_CREAM,
		10,
		function()
			if _camMode == "FreeCam" then
				clearObservation()
			else
				enterFreeCam()
			end
		end
	)
	bFree.LayoutOrder = 3
	local bPov = makeButton(
		bar,
		"Ракурс",
		UDim2.fromOffset(62, 30),
		C_CARD,
		C_CREAM,
		10,
		function()
			if _camTargetUserId ~= nil then
				setCameraObservePlayer(
					_camTargetUserId,
					if _camMode == "POV" then "Follow" else "POV"
				)
			end
		end
	)
	bPov.LayoutOrder = 4
	_compactPauseBtn = makeButton(
		bar,
		"||",
		UDim2.fromOffset(38, 30),
		C_AMBER_DIM,
		C_CREAM,
		12,
		function()
			sendCmd("G_PAUSE")
		end
	)
	_compactPauseBtn.LayoutOrder = 5
	local bStop = makeButton(
		bar,
		"Стоп",
		UDim2.fromOffset(48, 30),
		C_RED_DARK,
		C_CREAM,
		10,
		function()
			sendCmd("V_MUTE")
		end
	)
	bStop.LayoutOrder = 6
	local bOpen = makeButton(
		bar,
		"ПУЛЬТ [F4]",
		UDim2.fromOffset(108, 30),
		C_AMBER,
		C_BG,
		11,
		function()
			setExpanded(true)
			rebuildContent()
		end
	)
	bOpen.LayoutOrder = 7

	-- Bottom observation badge
	local obsBadge = Instance.new("Frame")
	obsBadge.Size = UDim2.fromOffset(460, 30)
	obsBadge.Position = UDim2.new(0.5, 0, 1, -18)
	obsBadge.AnchorPoint = Vector2.new(0.5, 1)
	obsBadge.BackgroundColor3 = C_BG
	obsBadge.BackgroundTransparency = 0.15
	obsBadge.Visible = false
	obsBadge.Parent = gui
	addCorner(obsBadge, 5)
	addStroke(obsBadge, C_AMBER_DIM, 1)
	_obsBadge = obsBadge
	_obsBadgeLbl = makeLabel(
		obsBadge,
		"",
		UDim2.fromScale(1, 1),
		12,
		C_CREAM,
		FONT_MONO,
		Enum.TextXAlignment.Center
	)

	-- Expanded Console Window
	local panel = Instance.new("Frame")
	panel.Name = "ExpandedConsole"
	panel.Size = UDim2.fromScale(0.84, 0.84)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.BackgroundColor3 = C_BG
	panel.BackgroundTransparency = 0.04
	panel.BorderSizePixel = 0
	panel.Visible = false
	panel.Parent = gui
	addCorner(panel, 8)
	addStroke(panel, C_AMBER_DIM, 2)
	local sz = Instance.new("UISizeConstraint")
	sz.MinSize = Vector2.new(760, 480)
	sz.MaxSize = Vector2.new(1120, 720)
	sz.Parent = panel
	_rootPanel = panel

	-- Top Header
	local header = Instance.new("Frame")
	header.Size = UDim2.new(1, 0, 0, 48)
	header.BackgroundColor3 = C_PANEL
	header.BorderSizePixel = 0
	header.Parent = panel
	addCorner(header, 8)
	addPadding(header, 12, 6)

	local hLayout = Instance.new("UIListLayout")
	hLayout.FillDirection = Enum.FillDirection.Horizontal
	hLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	hLayout.SortOrder = Enum.SortOrder.LayoutOrder
	hLayout.Padding = UDim.new(0, 10)
	hLayout.Parent = header

	local hBrand =
		makeLabel(header, "ПУЛЬТ #66", UDim2.fromOffset(102, 32), 14, C_AMBER, FONT_HEAD)
	hBrand.LayoutOrder = 1
	_headerStageLbl =
		makeLabel(header, "Лобби", UDim2.fromOffset(175, 32), 12, C_CREAM, FONT_HEAD)
	_headerStageLbl.LayoutOrder = 2
	_headerTimerLbl = makeLabel(header, "00:00", UDim2.fromOffset(62, 32), 14, C_GREEN, FONT_MONO)
	_headerTimerLbl.LayoutOrder = 3
	_headerVoiceLbl =
		makeLabel(header, "Эфир тих", UDim2.fromOffset(170, 32), 11, C_MUTED, FONT_BODY)
	_headerVoiceLbl.LayoutOrder = 4
	_headerPauseBtn = makeButton(
		header,
		"|| ПАУЗА",
		UDim2.fromOffset(96, 30),
		C_AMBER_DIM,
		C_CREAM,
		11,
		function()
			sendCmd("G_PAUSE")
		end
	)
	_headerPauseBtn.LayoutOrder = 5
	local hMute = makeButton(
		header,
		"СТОП РЕЧЬ",
		UDim2.fromOffset(92, 30),
		C_RED_DARK,
		C_CREAM,
		10,
		function()
			sendCmd("V_MUTE")
		end
	)
	hMute.LayoutOrder = 6
	local hClose = makeButton(
		header,
		"СВЕРНУТЬ [F4]",
		UDim2.fromOffset(112, 30),
		C_CARD,
		C_CREAM,
		10,
		function()
			setExpanded(false)
		end
	)
	hClose.LayoutOrder = 7

	-- Inline Admin Feedback Bar
	local fbBar = Instance.new("Frame")
	fbBar.Size = UDim2.new(1, -16, 0, 26)
	fbBar.Position = UDim2.fromOffset(8, 52)
	fbBar.BackgroundColor3 = C_GREEN_DARK
	fbBar.BorderSizePixel = 0
	fbBar.Visible = false
	fbBar.Parent = panel
	addCorner(fbBar, 4)
	_feedbackBar = fbBar
	_feedbackLbl = makeLabel(fbBar, "", UDim2.new(1, -16, 1, 0), 11, C_CREAM, FONT_BODY)
	_feedbackLbl.Position = UDim2.fromOffset(8, 0)

	-- Left Sidebar (9 sections)
	local sidebar = Instance.new("Frame")
	sidebar.Size = UDim2.new(0, 178, 1, -90)
	sidebar.Position = UDim2.fromOffset(8, 84)
	sidebar.BackgroundColor3 = C_PANEL
	sidebar.BorderSizePixel = 0
	sidebar.Parent = panel
	addCorner(sidebar, 6)
	addPadding(sidebar, 6, 6)
	local sbLayout = Instance.new("UIListLayout")
	sbLayout.Padding = UDim.new(0, 4)
	sbLayout.SortOrder = Enum.SortOrder.LayoutOrder
	sbLayout.Parent = sidebar

	for _, sec in ipairs(PultConfig.Sections) do
		local btn = makeButton(
			sidebar,
			sec.Title,
			UDim2.new(1, 0, 0, 34),
			if sec.Id == _activeSection then C_AMBER_DIM else C_PANEL,
			if sec.Id == _activeSection then C_CREAM else C_MUTED,
			11,
			function()
				_activeSection = sec.Id
				for id, b in pairs(_sidebarButtons) do
					local act = id == _activeSection
					b.BackgroundColor3 = if act then C_AMBER_DIM else C_PANEL
					b.TextColor3 = if act then C_CREAM else C_MUTED
				end
				rebuildContent()
			end
		)
		btn.TextXAlignment = Enum.TextXAlignment.Left
		btn.LayoutOrder = sec.Order
		addPadding(btn, 8, 0)
		_sidebarButtons[sec.Id] = btn
	end

	-- Right Scrolling Content
	local scroll = Instance.new("ScrollingFrame")
	scroll.Size = UDim2.new(1, -202, 1, -90)
	scroll.Position = UDim2.fromOffset(194, 84)
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.CanvasSize = UDim2.fromOffset(0, 0)
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.ScrollBarThickness = 6
	scroll.ScrollBarImageColor3 = C_AMBER_DIM
	scroll.Parent = panel
	_contentScroll = scroll

	-- Admin-only Confirm Modal
	local conf = Instance.new("Frame")
	conf.Size = UDim2.fromScale(1, 1)
	conf.BackgroundColor3 = Color3.new(0, 0, 0)
	conf.BackgroundTransparency = 0.45
	conf.Visible = false
	conf.ZIndex = 20
	conf.Parent = panel
	_confirmOverlay = conf

	local cBox = Instance.new("Frame")
	cBox.Size = UDim2.fromOffset(380, 175)
	cBox.Position = UDim2.fromScale(0.5, 0.5)
	cBox.AnchorPoint = Vector2.new(0.5, 0.5)
	cBox.BackgroundColor3 = C_PANEL
	cBox.Parent = conf
	addCorner(cBox, 8)
	addStroke(cBox, C_RED, 2)
	addPadding(cBox, 16, 14)

	_confirmTitleLbl = makeLabel(
		cBox,
		"Подтверждение",
		UDim2.new(1, 0, 0, 24),
		15,
		C_AMBER,
		FONT_HEAD
	)
	_confirmDescLbl = makeLabel(
		cBox,
		"",
		UDim2.new(1, 0, 0, 68),
		12,
		C_CREAM,
		FONT_BODY,
		Enum.TextXAlignment.Left,
		true
	)
	_confirmDescLbl.Position = UDim2.fromOffset(0, 30)

	local cRow = makeFlowRow(cBox, 36)
	cRow.Position = UDim2.new(0, 0, 1, -36)
	makeButton(
		cRow,
		"ПОДТВЕРДИТЬ",
		UDim2.fromOffset(160, 34),
		C_RED,
		C_CREAM,
		12,
		function()
			conf.Visible = false
			local cb = _confirmCallback
			_confirmCallback = nil
			if cb ~= nil then
				cb()
			end
		end
	)
	makeButton(cRow, "ОТМЕНА", UDim2.fromOffset(160, 34), C_CARD, C_CREAM, 12, function()
		conf.Visible = false
		_confirmCallback = nil
	end)

	setExpanded(false)
end

local function showSoundCheckForAll()
	if _localPlayer == nil then
		return
	end
	local pg = _localPlayer:FindFirstChildOfClass("PlayerGui")
	if pg == nil then
		return
	end
	if _soundCheckOverlay ~= nil then
		_soundCheckOverlay:Destroy()
	end
	local sg = Instance.new("ScreenGui")
	sg.Name = "Station66SoundCheck"
	sg.ResetOnSpawn = false
	sg.DisplayOrder = 95
	sg.Parent = pg
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.fromOffset(220, 54)
	btn.Position = UDim2.fromScale(0.5, 0.78)
	btn.AnchorPoint = Vector2.new(0.5, 0.5)
	btn.BackgroundColor3 = C_AMBER
	btn.TextColor3 = C_BG
	btn.Font = FONT_HEAD
	btn.TextSize = 16
	btn.Text = "СЛЫШУ ✓"
	btn.Parent = sg
	addCorner(btn, 8)
	btn.Activated:Connect(function()
		sendCmd("SYS_SOUND_ACK")
		sg:Destroy()
		_soundCheckOverlay = nil
	end)
	_soundCheckOverlay = sg :: any
	task.delay(15, function()
		if sg.Parent ~= nil then
			sg:Destroy()
		end
	end)
end

local function playRemoteSfx(sfxId: string, volScale: number)
	local spec = AudioConfig.Sfx[sfxId]
	if spec == nil then
		return
	end
	local snd = Instance.new("Sound")
	snd.SoundId = spec.SoundId
	snd.Volume = (spec.Volume or 0.7) * volScale
	snd.Parent = SoundService
	snd:Play()
	task.delay(6, function()
		if snd.Parent ~= nil then
			snd:Destroy()
		end
	end)
end

function PultController.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function PultController.Start()
	_cmdEvt = RemoteNames.GetEvent(RemoteNames.Events.PultCommand)
	local stateEvt = RemoteNames.GetEvent(RemoteNames.Events.PultState)
	if stateEvt == nil then
		return
	end

	_trove:Connect(stateEvt.OnClientEvent, function(payload: unknown)
		if typeof(payload) ~= "table" then
			return
		end
		local data = payload :: { [string]: any }
		if data.Kind == "PlaySfx" and typeof(data.SfxId) == "string" then
			playRemoteSfx(data.SfxId, tonumber(data.VolumeScale) or 0.9)
			return
		elseif data.Kind == "SoundCheck" then
			showSoundCheckForAll()
			return
		elseif data.Kind == "Snapshot" then
			if not isAdminLocal() then
				return
			end
			if not _built then
				buildConsoleUi()
			end
			_snapshot = data
			updateHeaders(data)
			if
				_expanded
				and os.clock() - _lastContentRebuild >= 0.45
				and UserInputService:GetFocusedTextBox() == nil
			then
				local key = tostring(data.Stage) .. "|" .. _activeSection
				if
					_activeSection ~= "Voice"
					or key ~= _lastRenderedKey
					or data.ActiveVoice ~= nil
				then
					_lastRenderedKey = key
					rebuildContent()
				end
			end
		end
	end)

	if not isAdminLocal() then
		return
	end

	buildConsoleUi()

	_trove:Connect(UserInputService.InputBegan, function(input: InputObject, gp: boolean)
		if input.KeyCode == Enum.KeyCode.F4 then
			setExpanded(not _expanded)
			if _expanded then
				rebuildContent()
			end
			return
		end
		if gp then
			return
		end
		if input.KeyCode == Enum.KeyCode.P then
			setExpanded(not _expanded)
			if _expanded then
				rebuildContent()
			end
		elseif input.UserInputType == Enum.UserInputType.MouseButton2 and _camMode == "FreeCam" then
			_rmbDragging = true
		end
	end)

	_trove:Connect(UserInputService.InputEnded, function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton2 then
			_rmbDragging = false
		end
	end)

	_trove:Connect(UserInputService.InputChanged, function(input: InputObject)
		if _camMode ~= "FreeCam" then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseMovement and _rmbDragging then
			_freeCamYaw -= input.Delta.X * 0.0045
			_freeCamPitch = math.clamp(_freeCamPitch - input.Delta.Y * 0.0045, -1.45, 1.45)
		elseif input.UserInputType == Enum.UserInputType.MouseWheel then
			_freeCamSpeed = math.clamp(_freeCamSpeed + input.Position.Z * 6, 10, 140)
		end
	end)

	_trove:Connect(RunService.RenderStepped, function(dt: number)
		_fpsValue = _fpsValue * 0.9 + (1 / math.max(dt, 0.001)) * 0.1
		if _camMode == "Off" then
			return
		end
		local cam = Workspace.CurrentCamera
		if cam == nil then
			return
		end
		if _camMode == "FreeCam" then
			cam.CameraType = Enum.CameraType.Scriptable
			local rot = CFrame.Angles(0, _freeCamYaw, 0) * CFrame.Angles(_freeCamPitch, 0, 0)
			local move = Vector3.zero
			if UserInputService:IsKeyDown(Enum.KeyCode.W) then
				move += Vector3.new(0, 0, -1)
			end
			if UserInputService:IsKeyDown(Enum.KeyCode.S) then
				move += Vector3.new(0, 0, 1)
			end
			if UserInputService:IsKeyDown(Enum.KeyCode.A) then
				move += Vector3.new(-1, 0, 0)
			end
			if UserInputService:IsKeyDown(Enum.KeyCode.D) then
				move += Vector3.new(1, 0, 0)
			end
			if UserInputService:IsKeyDown(Enum.KeyCode.E) then
				move += Vector3.new(0, 1, 0)
			end
			if UserInputService:IsKeyDown(Enum.KeyCode.Q) then
				move += Vector3.new(0, -1, 0)
			end
			local boost = if UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) then 2.4 else 1.0
			if move.Magnitude > 0 then
				_freeCamPos += rot:VectorToWorldSpace(move.Unit) * _freeCamSpeed * boost * dt
			end
			cam.CFrame = CFrame.new(_freeCamPos) * rot
			if os.clock() - _lastFreeFocusSent >= 0.6 then
				_lastFreeFocusSent = os.clock()
				sendCmd("OBS_FREECAM_FOCUS", { Position = _freeCamPos })
			end
		elseif _camMode == "Location" and _camLocationId ~= nil then
			for _, loc in ipairs(PultConfig.LocationCameras) do
				if loc.Id == _camLocationId then
					cam.CameraType = Enum.CameraType.Scriptable
					cam.CFrame = CFrame.lookAt(loc.Position, loc.LookAt)
					break
				end
			end
		elseif (_camMode == "Follow" or _camMode == "POV") and _camTargetUserId ~= nil then
			local snap = _snapshot
			if snap ~= nil and snap.Boss66CutsceneActive == true then
				return
			end
			local target = Players:GetPlayerByUserId(_camTargetUserId)
			local char = target and target.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			local head = char and char:FindFirstChild("Head")
			if _camMode == "Follow" then
				if hum ~= nil then
					cam.CameraType = Enum.CameraType.Custom
					cam.CameraSubject = hum
				end
			elseif _camMode == "POV" and head ~= nil and head:IsA("BasePart") then
				cam.CameraType = Enum.CameraType.Scriptable
				cam.CFrame =
					CFrame.lookAt(head.Position, head.Position + head.CFrame.LookVector * 12)
			end
		end
	end)
end

function PultController.Destroy()
	PlayerAnimController.SetLocalPreviewClip(nil)
	_previewAnimLabel = "Выкл"
	_contentTrove:Clean()
	_trove:Clean()
	if _gui ~= nil then
		_gui:Destroy()
		_gui = nil
	end
end

return PultController
