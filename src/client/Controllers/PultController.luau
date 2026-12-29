--!strict

-- Adaptive Soviet-industrial Admin Pult console for The Station #66.
-- Desktop mode keeps the full 9-section sidebar console, F4/P hotkeys, compact bar,
-- and mouse/WASD FreeCam. Mobile / narrow mode switches automatically to a safe-area
-- touch dashboard with 5 thumb-sized bottom tabs (Portrait), an observation-first
-- right-side drawer (Landscape), multitouch FreeCam (TouchCameraRig), dirty-state
-- DOM caching for smooth scrolling, and client-only host audio mute modes.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Boss66Config = require(ReplicatedStorage.Shared.Config.Boss66Config)
local AudioConfig = require(ReplicatedStorage.Shared.Config.AudioConfig)
local PultConfig = require(ReplicatedStorage.Shared.Config.PultConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Lucide = require(ReplicatedStorage.Packages.Lucide)
local Trove = require(ReplicatedStorage.Packages.Trove)
local VoiceAtlasConfig = require(ReplicatedStorage.Shared.Config.VoiceAtlasConfig)

local AudioController = require(script.Parent.AudioController)
local DialogueController = require(script.Parent.DialogueController)
local InputController = require(script.Parent.InputController)
local PlayerAnimController = require(script.Parent.PlayerAnimController)
local TouchCameraRig = require(script.Parent.Parent.Util.TouchCameraRig)

type LayoutMode = "Desktop" | "MobilePortrait" | "MobileLandscape"

local PultController = {}

-- Soviet industrial control desk palette
local C_BG = Color3.fromHex("0C141B")
local C_PANEL = Color3.fromHex("14212B")
local C_CARD = Color3.fromHex("1B2B37")
local C_CARD_ALT = Color3.fromHex("11202B")
local C_BORDER = Color3.fromHex("3A5261")
local C_AMBER = Color3.fromHex("FFC061")
local C_AMBER_DIM = Color3.fromHex("694718")
local C_CREAM = Color3.fromHex("F4F5EF")
local C_MUTED = Color3.fromHex("B3C4CD")
local C_RED = Color3.fromHex("FF8A79")
local C_RED_DARK = Color3.fromHex("702E2B")
local C_GREEN = Color3.fromHex("68E1B0")
local C_GREEN_DARK = Color3.fromHex("195343")
local C_BLUE = Color3.fromHex("8FCBFF")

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

local MOBILE_TABS = {
	{ Id = "Overview", Label = "Обзор" },
	{ Id = "Observe", Label = "Камеры" },
	{ Id = "Voice", Label = "Голос" },
	{ Id = "Stage", Label = "Игра" },
	{ Id = "More", Label = "Ещё" },
}

local MORE_SUBTABS = {
	{ Id = "Audio", Label = "Звук" },
	{ Id = "Crew", Label = "Люди" },
	{ Id = "Balance", Label = "Баланс" },
	{ Id = "Emergency", Label = "Авария" },
	{ Id = "Finale", Label = "Финал" },
	{ Id = "Rehearsal", Label = "Тест" },
}

local AUDIO_MODE_ORDER: { AudioController.HostAudioMode } = { "Normal", "VoiceOnly", "Silent" }
local AUDIO_MODE_META: { [string]: { Icon: string, Short: string, Label: string, Desc: string } } =
	{
		Normal = {
			Icon = "🔊",
			Short = "Звук",
			Label = "Обычный звук",
			Desc = "Музыка, эффекты и голос слышны на этом устройстве в обычном режиме.",
		},
		VoiceOnly = {
			Icon = "🎙",
			Short = "Голос",
			Label = "Только голос",
			Desc = "Музыка, эмбиент и скримеры заглушены локально. Слышен только эфир Дежурного и превью.",
		},
		Silent = {
			Icon = "🔇",
			Short = "Тихий",
			Label = "Тихий ведущий",
			Desc = "Полная тишина на телефоне: музыка, SFX, скримеры и эфир заглушены локально. Кнопка «♪ Себе» всё равно слышна.",
		},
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
local _camConnTrove = Trove.new()
local _compactPlayersTrove = Trove.new()
local _contentTrove = Trove.new()
local _initialized = false
local _built = false

local _localPlayer = Players.LocalPlayer
local _cmdEvt: RemoteEvent? = nil
local _gui: ScreenGui? = nil
local _rootPanel: Frame? = nil
local _sizeConstraint: UISizeConstraint? = nil
local _headerFrame: Frame? = nil
local _headerBrandLbl: TextLabel? = nil
local _headerStageLbl: TextLabel? = nil
local _headerTimerLbl: TextLabel? = nil
local _headerVoiceLbl: TextLabel? = nil
local _headerAudioBtn: TextButton? = nil
local _headerPauseBtn: TextButton? = nil
local _headerMuteBtn: TextButton? = nil
local _headerCloseBtn: TextButton? = nil
local _feedbackBar: Frame? = nil
local _feedbackLbl: TextLabel? = nil
local _activeVoiceBanner: Frame? = nil
local _activeVoiceLbl: TextLabel? = nil
local _sidebar: Frame? = nil
local _sidebarButtons: { [string]: TextButton } = {}
local _bottomTabBar: Frame? = nil
local _bottomTabButtons: { [string]: TextButton } = {}
local _moreSubBar: Frame? = nil
local _moreSubButtons: { [string]: TextButton } = {}
local _contentScroll: ScrollingFrame? = nil
local _confirmOverlay: Frame? = nil
local _confirmTitleLbl: TextLabel? = nil
local _confirmDescLbl: TextLabel? = nil
local _confirmCallback: (() -> ())? = nil
local _compactBar: Frame? = nil
local _compactStageLbl: TextLabel? = nil
local _compactPlayersRow: Frame? = nil
local _compactAudioBtn: TextButton? = nil
local _compactPauseBtn: TextButton? = nil
local _compactStopBtn: TextButton? = nil
local _compactPovBtn: TextButton? = nil
local _compactOpenBtn: TextButton? = nil
local _mobilePill: Frame? = nil
local _mobilePillStageLbl: TextLabel? = nil
local _mobilePillAudioBtn: TextButton? = nil
local _mobilePillPauseBtn: TextButton? = nil
local _mobilePillCamBtn: TextButton? = nil
local _mobilePillOpenBtn: TextButton? = nil
local _obsBadge: Frame? = nil
local _obsBadgeLbl: TextLabel? = nil
local _touchRig: TouchCameraRig.Rig? = nil
local _soundCheckOverlay: ScreenGui? = nil

-- Console state
local _layoutMode: LayoutMode = "Desktop"
local _expanded = false
local _activeSection = "Overview"
local _moreSubSection = "Audio"
local _selectedStageTab = 0 -- 0 = follow active stage
local _snapshot: { [string]: any }? = nil
local _lastRenderedSig = ""
local _lastFeedbackAt = -1
local _lastCompactPlayersSig = ""
local _lastSpectatorState: boolean? = nil
local _lastContentRebuild = 0
local _lastRebuiltKey = ""
local _activeScrollTouch: InputObject? = nil
local _isTouchScrolling = false

-- Voice tab state
local _voiceWhoFilter = "Все"
local _voiceStageFilter = "Все"
local _voiceKindFilter = "Все"
local _voiceSpecialFilter = "None" -- "None" | "Fav" | "History"
local _voiceSearch = ""
local _filtersOpen = false
local _voiceTargetUserId = 0 -- 0 = all crew
local _voiceFavorites: { [string]: boolean } = {}
local _customText = ""

-- Camera / observation state
local hunt = {
	boss = require(script.Parent.Parent.Util.BossControls).new(),
	zoom = 1,
	pulse = 0,
	untilReady = 0,

	id = 0,
	retired = 0,
	lastSent = 0,
	strike = false,
	startTime = 0,
	ready = false,
	title = "",
	ray = RaycastParams.new(),
}
hunt.ray.RespectCanCollide = true
local MONSTER_LABELS: { [string]: string } = {
	StationWatcher = "Смотритель",
	CabinMonsterActive = "Петрович",
	ArchiveMonsterActive = "Архивариус",
	ReactorMonster_Zone1_Cooling = "Угорь",
	ReactorMonster_Zone2_Boiler = "Кочегар",
	ReactorMonster_Zone3_Switchgear = "Маяк",
}

local _camMode: "Off" | "Follow" | "POV" | "FreeCam" | "Location" = "Off"
local _camTargetUserId: number? = nil
local _camLocationId: string? = nil
local _freeCamPos = Vector3.new(0, 18, 28)
local _freeCamYaw = 0
local _freeCamPitch = -0.25
local _freeCamSpeed = 36
local _savedCamFov = 70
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

local function isMobileLayout(): boolean
	return _layoutMode ~= "Desktop"
end

local function detectLayoutMode(): LayoutMode
	local cam = Workspace.CurrentCamera
	local vp = if cam ~= nil then cam.ViewportSize else Vector2.new(1280, 720)
	if not UserInputService.TouchEnabled and vp.X >= 920 and vp.Y >= 520 then
		return "Desktop"
	end
	if vp.Y >= vp.X then
		return "MobilePortrait"
	end
	return "MobileLandscape"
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

local function effectiveSectionId(): string
	if isMobileLayout() and _activeSection == "More" then
		return _moreSubSection
	end
	return _activeSection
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

local function makeAutoLabel(
	parent: Instance,
	text: string,
	textSize: number,
	color: Color3,
	font: Enum.Font?
): TextLabel
	local lbl = makeLabel(
		parent,
		text,
		UDim2.fromScale(1, 0),
		math.max(textSize, 12),
		color,
		font or FONT_BODY,
		Enum.TextXAlignment.Left,
		true
	)
	lbl.AutomaticSize = Enum.AutomaticSize.Y
	return lbl
end

local function bindSafeTap(btn: TextButton, onClick: () -> ())
	local insideScroll = _contentScroll ~= nil and btn:IsDescendantOf(_contentScroll)
	if not insideScroll then
		btn.Activated:Connect(onClick)
		return
	end
	local startY = 0
	local startPos: Vector2? = nil
	btn.InputBegan:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.Touch then
			startY = if _contentScroll ~= nil then _contentScroll.CanvasPosition.Y else 0
			startPos = Vector2.new(input.Position.X, input.Position.Y)
		else
			startPos = nil
		end
	end)
	btn.Activated:Connect(function(inputObj: InputObject)
		if startPos ~= nil and inputObj.UserInputType == Enum.UserInputType.Touch then
			local curY = if _contentScroll ~= nil then _contentScroll.CanvasPosition.Y else 0
			local curPos = Vector2.new(inputObj.Position.X, inputObj.Position.Y)
			if math.abs(curY - startY) > 8 or (curPos - startPos).Magnitude > 14 then
				startPos = nil
				return
			end
		end
		startPos = nil
		onClick()
	end)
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
	btn.Active = true
	btn.AutoButtonColor = true
	btn.Text = text
	btn.TextSize = math.max(textSize or 13, if isMobileLayout() then 12 else 11)
	btn.TextColor3 = if bg == C_BLUE then C_BG else textColor
	btn.Font = FONT_HEAD
	btn.TextWrapped = true
	btn.Parent = parent
	addCorner(btn, 7)
	addStroke(btn, C_BORDER, 1)
	bindSafeTap(btn, onClick)
	return btn
end

local function makeCard(parent: Instance, title: string?, accent: Color3?): Frame
	local mob = isMobileLayout()
	local card = Instance.new("Frame")
	card.Size = UDim2.new(1, if mob then -2 else -6, 0, 0)
	card.AutomaticSize = Enum.AutomaticSize.Y
	card.BackgroundColor3 = C_CARD
	card.BorderSizePixel = 0
	card.Parent = parent
	addCorner(card, 10)
	addStroke(card, C_BORDER, 1)
	addPadding(card, if mob then 11 else 15, if mob then 11 else 13)

	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, if mob then 8 else 6)
	layout.Parent = card

	if title ~= nil and title ~= "" then
		local titleColor = if accent == C_BORDER then C_MUTED else (accent or C_AMBER)
		local hdr = makeAutoLabel(card, title, 13, titleColor, FONT_HEAD)
		addPadding(hdr, 10, 0)
		local mark = Instance.new("Frame")
		mark.Name = "SectionMark"
		mark.BorderSizePixel = 0
		mark.BackgroundColor3 = titleColor
		mark.Size = UDim2.fromOffset(3, 12)
		mark.Position = UDim2.new(0, -10, 0.5, -6)
		mark.Parent = hdr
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
	fl.VerticalAlignment = Enum.VerticalAlignment.Center
	fl.SortOrder = Enum.SortOrder.LayoutOrder
	fl.Padding = UDim.new(0, 6)
	fl.Parent = row
	return row
end

local function makeResponsiveGrid(parent: Instance, cols: number, cellHeight: number): Frame
	local grid = Instance.new("Frame")
	grid.Size = UDim2.fromScale(1, 0)
	grid.AutomaticSize = Enum.AutomaticSize.Y
	grid.BackgroundTransparency = 1
	grid.Parent = parent
	local gl = Instance.new("UIGridLayout")
	gl.CellPadding = UDim2.fromOffset(6, 6)
	gl.CellSize = UDim2.new(1 / cols, -math.ceil(6 * (cols - 1) / cols), 0, cellHeight)
	gl.SortOrder = Enum.SortOrder.LayoutOrder
	gl.Parent = grid
	return grid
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

local rebuildContent: () -> ()
local syncTouchOverlay: () -> ()
local updateHeaders: (snap: { [string]: any }) -> ()
local syncTabVisuals: () -> ()

local function cycleHostAudioMode()
	local cur = AudioController.GetHostAudioMode()
	local nextIdx = 1
	for i, m in ipairs(AUDIO_MODE_ORDER) do
		if m == cur then
			nextIdx = (i % #AUDIO_MODE_ORDER) + 1
			break
		end
	end
	AudioController.SetHostAudioMode(AUDIO_MODE_ORDER[nextIdx])
	_lastRenderedSig = ""
	if _snapshot ~= nil then
		updateHeaders(_snapshot)
	end
	if _expanded then
		rebuildContent()
	end
end

local function setHostAudioMode(mode: AudioController.HostAudioMode)
	AudioController.SetHostAudioMode(mode)
	_lastRenderedSig = ""
	if _snapshot ~= nil then
		updateHeaders(_snapshot)
	end
	if _expanded then
		rebuildContent()
	end
end

local function audioButtonStyle(): (string, string, Color3)
	local mode = AudioController.GetHostAudioMode()
	local meta = AUDIO_MODE_META[mode] or AUDIO_MODE_META.Normal
	local bg = if mode == "Silent"
		then C_RED_DARK
		elseif mode == "VoiceOnly" then C_AMBER_DIM
		else C_CARD
	return meta.Icon, meta.Short, bg
end

local hiddenHud: { [ScreenGui]: boolean } = {}
local function suppressParticipantInput()
	if not _localPlayer then
		return
	end
	_localPlayer:Move(Vector3.zero, false)
	local char = _localPlayer.Character
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	if hum then
		hum.Jump = false
	end
end

local function endHunt()
	if hunt.id == 0 then
		return
	end
	hunt.retired = hunt.id
	RunService:UnbindFromRenderStep("Station66HuntControls")
	for hud in pairs(hiddenHud) do
		if hud.Parent then
			hud.Enabled = true
		end
	end
	table.clear(hiddenHud)

	sendCmd("DRIVE_STOP", { Id = hunt.id })
	hunt.id = 0
	hunt.ready = false
	hunt.strike = false
	_rmbDragging = false
	hunt.ray.FilterDescendantsInstances = {}
	if _touchRig then
		_touchRig.SetHunter(false, false)
	end
end

local function setCameraObservePlayer(userId: number, mode: "Follow" | "POV")
	endHunt()
	_camMode = mode
	_camTargetUserId = userId
	_camLocationId = nil
	sendCmd("OBS_PLAYER", { UserId = userId })
	syncTouchOverlay()
end

local function setCameraLocation(loc: PultConfig.LocationCameraDef)
	endHunt()
	_camMode = "Location"
	_camLocationId = loc.Id
	_camTargetUserId = nil
	_freeCamPos = loc.Position
	local dir = (loc.LookAt - loc.Position).Unit
	_freeCamPitch = math.asin(math.clamp(dir.Y, -0.95, 0.95))
	_freeCamYaw = math.atan2(-dir.X, -dir.Z)
	sendCmd("OBS_LOCATION", { LocationId = loc.Id })
	syncTouchOverlay()
end

local function enterFreeCam()
	endHunt()
	local cam = Workspace.CurrentCamera
	if cam ~= nil then
		if _camMode ~= "FreeCam" then
			_savedCamFov = cam.FieldOfView
		end
		_freeCamPos = cam.CFrame.Position
		local lv = cam.CFrame.LookVector
		_freeCamPitch = math.asin(math.clamp(lv.Y, -0.95, 0.95))
		_freeCamYaw = math.atan2(-lv.X, -lv.Z)
	end
	_camMode = "FreeCam"
	_camLocationId = nil
	sendCmd("OBS_FREECAM_FOCUS", { Position = _freeCamPos })
	syncTouchOverlay()
end

local function clearObservation()
	endHunt()
	_camMode = "Off"
	_camTargetUserId = nil
	_camLocationId = nil
	sendCmd("OBS_CLEAR")
	local cam = Workspace.CurrentCamera
	local char = _localPlayer and _localPlayer.Character
	local hum = if char ~= nil then char:FindFirstChildOfClass("Humanoid") else nil
	if cam ~= nil then
		cam.CameraType = Enum.CameraType.Custom
		cam.FieldOfView = _savedCamFov
		if hum ~= nil then
			cam.CameraSubject = hum
		end
	end
	syncTouchOverlay()
end

local function setExpanded(expanded: boolean)
	if expanded and hunt.id ~= 0 then
		clearObservation()
	end
	_expanded = expanded
	if _rootPanel ~= nil then
		_rootPanel.Visible = expanded
	end
	if _compactBar ~= nil then
		_compactBar.Visible = not expanded
			and (
				_layoutMode == "Desktop"
				or (_layoutMode == "MobileLandscape" and _camMode ~= "FreeCam")
			)
	end
	if _mobilePill ~= nil then
		_mobilePill.Visible = not expanded
			and (_layoutMode == "MobilePortrait" and _camMode ~= "FreeCam")
	end
	syncTabVisuals()
	syncTouchOverlay()
end

local function syncHunter(data: { [string]: any })
	local id = tonumber(data.DriveId) or 0
	if id ~= 0 then
		hunt.untilReady = os.clock() + (tonumber(data.DriveDelay) or 0)
	end
	if id == hunt.id or (id ~= 0 and id == hunt.retired) then
		return
	end
	if id == 0 then
		clearObservation()
		return
	end
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	if _camMode ~= "FreeCam" then
		_savedCamFov = cam.FieldOfView
	end
	hunt.id = id
	hunt.zoom = 1
	hunt.pulse = 0
	hunt.lastStatus = ""
	RunService:BindToRenderStep(
		"Station66HuntControls",
		Enum.RenderPriority.Input.Value + 1,
		suppressParticipantInput
	)
	if _gui and _gui.Parent then
		for _, name in
			{ "ArchiveMinigameUI", "WarehouseMinigameUI", "CabinDefenseUI", "RadioTowerMinigameUI" }
		do
			local hud = _gui.Parent:FindFirstChild(name)
			if hud and hud:IsA("ScreenGui") and hud.Enabled then
				hiddenHud[hud] = true
				hud.Enabled = false
			end
		end
	end
	hunt.title = MONSTER_LABELS[data.MonsterName] or "Монстр"
	hunt.startTime = os.clock()
	hunt.lastSent = 0
	hunt.ready = false
	hunt.strike = false
	_camMode = "FreeCam"
	_camTargetUserId = nil
	_camLocationId = nil
	_freeCamPitch = -0.26
	if _touchRig then
		_touchRig.SetHunter(true, data.MonsterName == "ReactorMonster_Zone1_Cooling")
	end
	setExpanded(false)
end

function hunt.press()
	local now = os.clock()
	if
		hunt.id ~= 0
		and hunt.ready
		and _snapshot
		and _snapshot.DriveState == "Move"
		and now >= hunt.pulse
		and now >= hunt.untilReady
	then
		hunt.strike = true
		hunt.pulse = now + 0.45
	end
end

function hunt.updateStrike(data: { [string]: any }, now: number, swim: boolean)
	local cd = hunt.untilReady - now
	local busy = if data.DriveState == "Stun"
		then "Оглушение"
		elseif data.DriveState == "Busy" then "Атака"
		elseif cd > 0.05 then string.format("%.1f с", cd)
		elseif now < hunt.pulse then "Команда"
		else nil
	local caption = busy or (if swim then "РЫВОК" else "УДАР")
	if _touchRig and _touchRig.IsVisible() then
		_touchRig.SetAttack(caption, busy == nil)
	elseif _obsBadgeLbl then
		local text = hunt.title
			.. "   /   R  "
			.. caption
			.. "   ·   Shift  шаг   ·   P  выход"
		if _obsBadgeLbl.Text ~= text then
			_obsBadgeLbl.Text = text
		end
	end
end

local function driveCamera(cam: Camera, move: Vector3, rot: CFrame)
	local data = _snapshot
	if not data then
		return
	end
	local part = data.DriveRoot
	if not part or not part.Parent then
		if hunt.ready or os.clock() - hunt.startTime > 2 then
			clearObservation()
		end
		return
	end
	local swim = data.MonsterName == "ReactorMonster_Zone1_Cooling"
	if not hunt.ready then
		hunt.ready = true
		local look = part.CFrame.LookVector
		_freeCamYaw = math.atan2(-look.X, -look.Z)
		rot = CFrame.Angles(0, _freeCamYaw, 0) * CFrame.Angles(_freeCamPitch, 0, 0)
		hunt.ray.FilterDescendantsInstances = { part.Parent }
	end
	local portrait = cam.ViewportSize.X < cam.ViewportSize.Y
	local zoom = if _touchRig and _touchRig.IsVisible() then _touchRig.GetHuntZoom() else hunt.zoom
	local focus = part.Position + Vector3.yAxis * (if swim then 1 else 3.15)
	local back = -rot.LookVector * (if swim then 13 elseif portrait then 12 else 10) * zoom
	local hit = Workspace:Raycast(focus, back, hunt.ray)
	local eye = focus
		+ back.Unit * (if hit then math.max(0.25, hit.Distance - 0.35) else back.Magnitude)
	cam.CFrame = CFrame.lookAt(eye, focus)
	cam.Focus = CFrame.new(focus)
	local now = os.clock()
	hunt.updateStrike(data, now, swim)
	if now - hunt.lastSent >= 0.066 then
		local direction = CFrame.Angles(0, _freeCamYaw, 0):VectorToWorldSpace(move)
		if not swim then
			direction *= Vector3.new(1, 0, 1)
		end
		if direction.Magnitude > 1 then
			direction = direction.Unit
		end
		if UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) then
			direction *= 0.55
		end
		sendCmd("DRIVE_INPUT", { Id = hunt.id, Move = direction, Strike = hunt.strike })
		hunt.strike = false
		hunt.lastSent = now
	end
end

syncTouchOverlay = function()
	hunt.boss.refresh(_snapshot, _expanded, _layoutMode == "MobilePortrait", _camMode == "FreeCam")
	local useTouchRig = isMobileLayout() and _camMode == "FreeCam" and not _expanded
	if _touchRig ~= nil then
		_touchRig.SetVisible(useTouchRig)
	end
	if _compactBar ~= nil then
		_compactBar.Visible = not _expanded
			and (
				_layoutMode == "Desktop"
				or (_layoutMode == "MobileLandscape" and _camMode ~= "FreeCam")
			)
	end
	if _mobilePill ~= nil then
		local isSpectator = _snapshot ~= nil and _snapshot.IsSpectatorHost == true
		if isSpectator then
			_mobilePill.Position = UDim2.new(1, -10, 1, -10)
			_mobilePill.AnchorPoint = Vector2.new(1, 1)
		else
			_mobilePill.Position = UDim2.new(0.5, 0, 0, 6)
			_mobilePill.AnchorPoint = Vector2.new(0.5, 0)
		end
		_mobilePill.Visible = not _expanded
			and (_layoutMode == "MobilePortrait" and _camMode ~= "FreeCam")
	end
	if _rootPanel ~= nil then
		local isSpectator = _snapshot ~= nil and _snapshot.IsSpectatorHost == true
		local suppressTouch = hunt.id ~= 0
			or isMobileLayout() and (_expanded or _camMode == "FreeCam" or isSpectator)
		InputController.SyncModal(_rootPanel, suppressTouch)
	end
end

local NAV_ICONS = {
	Overview = "layout-dashboard",
	Observe = "video",
	Stage = "gamepad-2",
	Voice = "mic",
	More = "ellipsis",
	Balance = "sliders-horizontal",
	Crew = "users",
	Emergency = "siren",
	Finale = "gift",
	Rehearsal = "clapperboard",
}

local function decorateTab(btn: TextButton, id: string, bottom: boolean)
	local asset = Lucide.GetAsset(NAV_ICONS[id] or "radio", 48)
	local icon = Instance.new("ImageLabel")
	icon.Name = "TabIcon"
	icon.BackgroundTransparency = 1
	icon.Image = asset.Url
	icon.ImageRectOffset = asset.ImageRectOffset
	icon.ImageRectSize = asset.ImageRectSize
	icon.Size = UDim2.fromOffset(20, 20)
	icon.AnchorPoint = Vector2.new(0.5, 0.5)
	icon.Position = if bottom then UDim2.new(0.5, 0, 0, 16) else UDim2.new(0, 20, 0.5, 0)
	icon.Parent = btn
	local title = makeLabel(
		btn,
		btn.Text,
		if bottom then UDim2.new(1, 0, 0, 18) else UDim2.new(1, -40, 1, 0),
		if bottom then 12 else 13,
		C_MUTED,
		FONT_HEAD,
		if bottom then Enum.TextXAlignment.Center else Enum.TextXAlignment.Left
	)
	title.Name = "Caption"
	title.Position = if bottom then UDim2.fromOffset(0, 29) else UDim2.fromOffset(38, 0)
	btn.TextTransparency = 1
	local stroke = btn:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Enabled = false
	end
end

local function selectTab(btn: TextButton, active: boolean)
	local tint = if active then C_AMBER else C_MUTED
	btn.BackgroundColor3 = if active then Color3.fromHex("443424") else C_PANEL
	btn.BackgroundTransparency = if active then 0 else 0.35
	local icon = btn:FindFirstChild("TabIcon")
	local caption = btn:FindFirstChild("Caption")
	if icon and icon:IsA("ImageLabel") then
		icon.ImageColor3 = tint
	end
	if caption and caption:IsA("TextLabel") then
		caption.TextColor3 = tint
	end
end

syncTabVisuals = function()
	for id, btn in pairs(_sidebarButtons) do
		selectTab(btn, id == _activeSection)
	end
	for id, btn in pairs(_bottomTabButtons) do
		selectTab(btn, id == _activeSection)
	end
	for id, btn in pairs(_moreSubButtons) do
		local active = id == _moreSubSection
		btn.BackgroundColor3 = if active then C_AMBER_DIM else C_CARD
		btn.TextColor3 = if active then C_CREAM else C_MUTED
	end
	local showMoreBar = isMobileLayout() and _activeSection == "More"
	if _moreSubBar ~= nil then
		_moreSubBar.Visible = showMoreBar
	end
	if _contentScroll ~= nil then
		local topY = 52
		if _layoutMode ~= "Desktop" then
			topY = 56
		end
		if _feedbackBar ~= nil and _feedbackBar.Visible then
			topY += 30
		end
		if _activeVoiceBanner ~= nil and _activeVoiceBanner.Visible then
			topY += 42
		end
		if showMoreBar then
			_moreSubBar.Position = UDim2.fromOffset(8, topY)
			topY += 86
		end
		local bottomH = if isMobileLayout() then 70 else 8
		if _layoutMode == "Desktop" then
			_contentScroll.Position = UDim2.fromOffset(194, topY + 4)
			_contentScroll.Size = UDim2.new(1, -202, 1, -(topY + 12))
			if _sidebar ~= nil then
				_sidebar.Position = UDim2.fromOffset(8, topY + 4)
				_sidebar.Size = UDim2.new(0, 178, 1, -(topY + 12))
			end
		else
			_contentScroll.Position = UDim2.fromOffset(8, topY + 2)
			_contentScroll.Size = UDim2.new(1, -16, 1, -(topY + bottomH))
		end
	end
end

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
	cdMap: { [string]: number },
	useGrid: boolean?
)
	local mob = isMobileLayout()
	local rem = cdMap[meta.Id] or 0
	local bg = if meta.Category == "Service"
		then C_RED_DARK
		elseif meta.Category == "Troll" then Color3.fromRGB(72, 46, 32)
		else C_GREEN_DARK
	local fg = if meta.Category == "Service" then Color3.fromRGB(255, 198, 192) else C_CREAM
	local label = if rem > 0 then string.format("%s (%dс)", meta.Label, rem) else meta.Label
	local size = if useGrid
		then UDim2.fromScale(1, 1)
		elseif mob then UDim2.new(1, 0, 0, 46)
		else UDim2.fromOffset(178, 42)
	local btn = makeButton(parent, label, size, bg, fg, if mob then 12 else 11, function()
		triggerAction(meta)
	end)
	if rem > 0 then
		btn.BackgroundTransparency = 0.35
	end
end

-- ===========================================================================
-- Dirty Signature (prevents 0.45s full DOM thrash while keeping live headers)
-- ===========================================================================

local function buildDirtySignature(snap: { [string]: any }): string
	local sec = effectiveSectionId()
	local parts: { string } = {
		_layoutMode,
		_activeSection,
		sec,
		tostring(snap.Stage),
		tostring(snap.Phase),
		tostring(snap.Paused),
		tostring(snap.ShiftStarted),
		tostring(snap.IsSpectatorHost),
		tostring(snap.MonsterName),
		tostring(hunt.boss.state(snap) ~= nil),
		AudioController.GetHostAudioMode(),
		_camMode,
		tostring(_camTargetUserId or 0),
		tostring(_camLocationId or ""),
	}
	if snap.ActiveVoice ~= nil then
		table.insert(parts, "AV:" .. tostring(snap.ActiveVoice.Id))
	else
		table.insert(parts, "AV:none")
	end

	if sec == "Overview" then
		table.insert(parts, tostring(snap.ProgressText or ""))
		for _, m in ipairs(snap.Players or {}) do
			table.insert(
				parts,
				table.concat({
					tostring(m.Zone),
					tostring(m.ReactorSubZone),
					tostring(m.CabinDead),
					tostring(m.ArchiveDead),
					tostring(m.Alive),
					tostring(m.IsSpectator),
				}, ":")
			)
		end
		table.insert(parts, tostring(snap.ThreatState or ""))
		for _, p in ipairs(snap.Players or {}) do
			table.insert(
				parts,
				string.format(
					"%s:%s:%s:%s:%s",
					tostring(p.UserId),
					tostring(p.Role),
					tostring(p.Health),
					tostring(p.Downed),
					tostring(p.WarehouseRole)
				)
			)
		end
		table.insert(parts, "L" .. tostring(#(snap.Log or {})))
		if snap.Log and snap.Log[1] then
			table.insert(parts, tostring(snap.Log[1]))
		end
	elseif sec == "Observe" then
		table.insert(parts, tostring(snap.MonsterName))
		for _, p in ipairs(snap.Players or {}) do
			table.insert(
				parts,
				string.format(
					"%s:%s:%s:%s",
					tostring(p.UserId),
					tostring(p.Health),
					tostring(p.Downed),
					tostring(p.Zone)
				)
			)
		end
	elseif sec == "Stage" then
		table.insert(parts, "STAB:" .. tostring(_selectedStageTab))
		local d = snap.StageDetail or {}
		for k, v in pairs(d) do
			if k ~= "TimeLeft" then
				table.insert(parts, k .. "=" .. tostring(v))
			end
		end
		for k, v in pairs(snap.Cooldowns or {}) do
			table.insert(parts, "CD:" .. k .. "=" .. tostring(v))
		end
	elseif sec == "Voice" then
		table.insert(parts, _voiceWhoFilter)
		table.insert(parts, _voiceStageFilter)
		table.insert(parts, _voiceKindFilter)
		table.insert(parts, _voiceSpecialFilter)
		table.insert(parts, _voiceSearch)
		table.insert(parts, tostring(_voiceTargetUserId))
		table.insert(parts, tostring(snap.KioskAutoReply))
		table.insert(parts, tostring(snap.Boss66CutsceneActive))
		table.insert(parts, tostring(snap.TrueFinaleActive))
		table.insert(parts, "QCD:" .. tostring(snap.QuipCooldownRemaining or 0))
		table.insert(parts, "H:" .. tostring(#(snap.VoiceHistory or {})))
		for id, fav in pairs(_voiceFavorites) do
			if fav then
				table.insert(parts, "F:" .. id)
			end
		end
		for id, cd in pairs(snap.VoiceCooldowns or {}) do
			if cd > 0 then
				table.insert(parts, "VCD:" .. id .. "=" .. tostring(cd))
			end
		end
	elseif sec == "Balance" then
		table.insert(parts, tostring(snap.PressureLevel))
		table.insert(parts, tostring(snap.AutoDirector))
		table.insert(parts, tostring(snap.SmoothBalance))
		for k, v in pairs(snap.BalanceValues or {}) do
			table.insert(parts, k .. "=" .. string.format("%.2f", tonumber(v) or 0))
		end
	elseif sec == "Crew" then
		table.insert(parts, tostring(snap.ScreamerMode))
		for _, p in ipairs(snap.Players or {}) do
			table.insert(
				parts,
				string.format(
					"%s:%s:%s:%s:%s:%s:%s",
					tostring(p.UserId),
					tostring(p.Role),
					tostring(p.Health),
					tostring(p.Downed),
					tostring(p.Tokens),
					tostring(p.SoundReady),
					tostring(p.Zone)
				)
			)
		end
	elseif sec == "Emergency" then
		table.insert(parts, "L" .. tostring(#(snap.Log or {})))
		if snap.Log and snap.Log[1] then
			table.insert(parts, tostring(snap.Log[1]))
		end
	elseif sec == "Finale" then
		local fin = snap.FinaleStatus or {}
		table.insert(
			parts,
			string.format(
				"%s:%s:%s:%s:%s",
				tostring(fin.FakeRoomActive),
				tostring(fin.TrueCelebrationActive),
				tostring(fin.GiftsUnlocked),
				tostring(fin.SaluteHeld),
				tostring(fin.SaluteTriggered)
			)
		)
		for _, c in ipairs(fin.Cards or {}) do
			table.insert(
				parts,
				string.format(
					"%s:%s:%s:%s",
					tostring(c.RoleKey),
					tostring(c.Opened),
					tostring(c.Reading),
					tostring(c.Closed)
				)
			)
		end
	elseif sec == "Rehearsal" then
		table.insert(parts, tostring(snap.OwnerRehearsalPlay))
		table.insert(parts, tostring(snap.IsSpectatorHost))
		table.insert(parts, _previewAnimLabel)
		table.insert(parts, tostring(#Players:GetPlayers()))
		for idx, st in pairs(_atlasStatus) do
			table.insert(parts, tostring(idx) .. "=" .. st)
		end
	end
	table.sort(parts)
	return table.concat(parts, "|")
end

-- ===========================================================================
-- Section Renderers (Responsive PC + Mobile)
-- ===========================================================================

local function renderAudioCard(parent: Frame)
	local mob = isMobileLayout()
	local curMode = AudioController.GetHostAudioMode()
	local info = AUDIO_MODE_META[curMode] or AUDIO_MODE_META.Normal

	local card = makeCard(
		parent,
		"ЛОКАЛЬНЫЙ ЗВУК ВЕДУЩЕГО (ТОЛЬКО ЭТО УСТРОЙСТВО)",
		C_BLUE
	)
	makeAutoLabel(
		card,
		"Сейчас: " .. info.Icon .. " " .. info.Label .. "\n" .. info.Desc,
		if mob then 13 else 12,
		C_CREAM,
		FONT_BODY
	)
	makeAutoLabel(
		card,
		"Переключение никогда не меняет громкость у друзей и не трогает сервер.",
		11,
		C_MUTED,
		FONT_BODY
	)
	local btnHost = if mob then makeResponsiveGrid(card, 1, 48) else makeFlowRow(card)
	local orderedModes: { AudioController.HostAudioMode } = { "Silent", "VoiceOnly", "Normal" }
	for _, modeId in ipairs(orderedModes) do
		local m = AUDIO_MODE_META[modeId]
		local active = curMode == modeId
		local bg = if active
			then (if modeId == "Silent"
				then C_RED_DARK
				elseif modeId == "VoiceOnly" then C_AMBER_DIM
				else C_GREEN_DARK)
			else C_PANEL
		local btn = makeButton(
			btnHost,
			m.Icon .. "  " .. m.Label .. (if active then "  ✓" else ""),
			if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(180, 38),
			bg,
			C_CREAM,
			if mob then 14 else 12,
			function()
				setHostAudioMode(modeId)
			end
		)
		if active then
			local st = btn:FindFirstChildOfClass("UIStroke")
			if st ~= nil then
				st.Color = C_AMBER
			end
		end
	end

	local testRow = makeFlowRow(card, if mob then 46 else 32)
	makeButton(
		testRow,
		"♪ Проверить превью (слышно даже в Тихом)",
		if mob then UDim2.new(1, 0, 0, 44) else UDim2.fromOffset(320, 30),
		C_PANEL,
		C_BLUE,
		if mob then 13 else 11,
		function()
			DialogueController.PreviewVoiceLocal("F_HELP01")
		end
	)
end

function hunt.shortcuts(parent: Frame, snap: { [string]: any })
	if not snap.IsSpectatorHost then
		return
	end
	local mob = isMobileLayout()
	if snap.MonsterName then
		local name = MONSTER_LABELS[snap.MonsterName] or "Монстр"
		local card = makeCard(parent, "ОХОТА   /   " .. name, C_RED)
		local btn = makeButton(
			card,
			if snap.Paused then "Смена на паузе" else "Взять управление",
			UDim2.new(1, 0, 0, 48),
			C_RED_DARK,
			C_CREAM,
			15,
			function()
				sendCmd("DRIVE_START", { Model = snap.MonsterName })
			end
		)
		btn.Name = "TakeMonster"
		btn.Interactable = not snap.Paused
		makeAutoLabel(
			card,
			if mob
				then "ШАГ ограничивает бег. ВИД меняет дистанцию. Удар работает вблизи."
				else "WASD — движение, Shift — шаг, ПКМ — обзор, колесо — дистанция, R — удар, P — вернуть ИИ.",
			12,
			C_MUTED
		)
	elseif hunt.boss.state(snap) then
		local card = makeCard(parent, "БОСС №66   /   РУЧНОЙ ВЫБОР", C_AMBER)
		makeAutoLabel(
			card,
			"Один выбор заменяет следующую атаку. Авто возвращает обычный порядок.",
			13,
			C_MUTED
		)
		local btn = makeButton(
			card,
			"Атаки поверх камеры",
			UDim2.new(1, 0, 0, 48),
			C_AMBER,
			C_BG,
			14,
			function()
				if not _snapshot or not hunt.boss.state(_snapshot) then
					return
				end
				if _camMode == "Off" or _camMode == "FreeCam" then
					for _, p in _snapshot.Players or {} do
						if p.Alive and not p.IsSpectator then
							setCameraObservePlayer(p.UserId, "Follow")
							break
						end
					end
					if _camMode == "FreeCam" then
						clearObservation()
					end
				end
				hunt.boss.pin()
				setExpanded(false)
				updateHeaders(_snapshot)
			end
		)
		btn.Name = "PinBoss"
	end
end

local function renderOverview(parent: Frame, snap: { [string]: any })
	local mob = isMobileLayout()
	local stage = tonumber(snap.Stage) or 1
	local cdMap = (snap.Cooldowns or {}) :: { [string]: number }

	local idle = snap.Phase == "Lobby" and not snap.ShiftStarted
	local topCard = makeCard(
		parent,
		if snap.Paused
			then "СМЕНА ПРИОСТАНОВЛЕНА"
			elseif idle then "СТАНЦИЯ №66   /   ДО СТАРТА"
			else "СТАНЦИЯ №66   /   В РАБОТЕ",
		C_AMBER
	)
	makeAutoLabel(
		topCard,
		if idle
			then "Ожидание команды"
			else tostring(snap.Objectives or STAGE_NAMES[stage] or "Лобби"),
		if mob then 18 else 22,
		C_CREAM,
		FONT_HEAD
	)
	makeAutoLabel(topCard, tostring(snap.ProgressText or "—"), 14, C_MUTED, FONT_BODY)
	if not idle then
		makeAutoLabel(
			topCard,
			"Угроза  ·  " .. tostring(snap.ThreatState or "Спокойно"),
			13,
			C_AMBER,
			FONT_HEAD
		)
	end

	-- Crew cards
	local crewCard = makeCard(parent, "КОМАНДА", C_GREEN)
	local crewContainer = if mob then crewCard else makeFlowRow(crewCard)
	local teamSize = 0
	for _, member in ipairs(snap.Players or {}) do
		if not member.IsSpectator then
			teamSize += 1
		end
	end
	local cols = math.clamp(teamSize, 1, 3)
	local crewCount = 0
	for _, p in ipairs(snap.Players or {}) do
		if p.IsSpectator == true then
			continue
		end
		crewCount += 1
		local stText, stCol = getPlayerStatusText(p)
		local pCard = Instance.new("Frame")
		pCard.Size = if mob then UDim2.fromScale(1, 0) else UDim2.new(1 / cols, -4, 0, 0)
		pCard.AutomaticSize = Enum.AutomaticSize.Y
		pCard.BackgroundColor3 = C_CARD_ALT
		pCard.BorderSizePixel = 0
		pCard.Parent = crewContainer
		addCorner(pCard, 6)
		addStroke(pCard, C_BORDER, 1)
		addPadding(pCard, 10, 8)
		local pl = Instance.new("UIListLayout")
		pl.SortOrder = Enum.SortOrder.LayoutOrder
		pl.Padding = UDim.new(0, 6)
		pl.Parent = pCard

		local nameLbl = makeAutoLabel(
			pCard,
			getPlayerDisplay(p) .. "   ·   " .. tostring(p.DisplayName),
			15,
			C_CREAM,
			FONT_HEAD
		)
		nameLbl.LayoutOrder = 1
		local stLbl = makeAutoLabel(pCard, stText, 13, stCol, FONT_HEAD)
		stLbl.LayoutOrder = 2
		local zone = tostring(p.Zone or "")
		local zoneTitle = {
			Zone_HubLobby = "Вестибюль",
			Zone_Warehouse = "Склад",
			Zone_Cabin = "Дом",
			Zone_ArchiveArena = "Архив",
			Zone_Finale = "Подарки",
			Zone_TrueFinale = "Новый год",
			Zone_RadioTower = "Реактор",
			Zone0_Hub = "Центральный зал",
			Zone1_Cooling = "Охлаждение",
			Zone2_Boiler = "Котельная",
			Zone3_Switchgear = "Электрощитовая",
		} :: { [string]: string }
		local role = tostring(p.WarehouseRole or "")
		local sub = tostring(p.ReactorSubZone or "")
		local location = if role ~= ""
			then (({
				Runner = "Бегун",
				Dispatcher = "Диспетчер",
				Coordinator = "Координатор",
			} :: { [string]: string })[role] or role)
			else zoneTitle[sub] or zoneTitle[zone] or zone
		if location ~= "" then
			stLbl.Text ..= "   /   " .. location
		end
		local bGrid = makeResponsiveGrid(pCard, 3, if mob then 44 else 38)
		bGrid.LayoutOrder = 4
		makeButton(
			bGrid,
			"Камера",
			if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(66, 24),
			C_PANEL,
			C_CREAM,
			12,
			function()
				setCameraObservePlayer(p.UserId, "Follow")
				if mob then
					setExpanded(false)
				end
			end
		)
		makeButton(
			bGrid,
			"Поднять",
			if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(66, 24),
			C_GREEN_DARK,
			C_CREAM,
			if mob then 12 else 10,
			function()
				sendCmd("G_REVIVE", { UserId = p.UserId })
			end
		)
		makeButton(
			bGrid,
			"Спасти",
			if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(66, 24),
			C_AMBER_DIM,
			C_CREAM,
			if mob then 12 else 10,
			function()
				sendCmd("G_UNSTUCK", { UserId = p.UserId })
			end
		)
	end
	if crewCount == 0 then
		makeAutoLabel(
			crewContainer,
			"Активных участников пока нет.",
			12,
			C_MUTED,
			FONT_BODY
		)
	end

	-- Quick actions
	local qCard = makeCard(parent, "БЫСТРЫЕ ДЕЙСТВИЯ", C_AMBER)
	local qHost = makeResponsiveGrid(qCard, if mob then 2 else 4, if mob then 48 else 40)
	if not snap.ShiftStarted then
		makeButton(
			qHost,
			"Начать смену",
			if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(180, 34),
			C_GREEN_DARK,
			C_CREAM,
			if mob then 12 else 11,
			function()
				sendCmd("SYS_START", { StartStage = 1 })
			end
		)
	end
	makeButton(
		qHost,
		if snap.Paused then "Продолжить" else "Пауза",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(140, 34),
		if snap.Paused then C_GREEN_DARK else C_AMBER_DIM,
		C_CREAM,
		if mob then 12 else 11,
		function()
			sendCmd("G_PAUSE")
		end
	)
	local aIcon, aShort, aBg = audioButtonStyle()
	makeButton(
		qHost,
		aIcon .. "  " .. aShort .. " у меня",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(140, 34),
		aBg,
		C_CREAM,
		if mob then 12 else 11,
		cycleHostAudioMode
	)
	makeButton(
		qHost,
		"Оглушить · 15 с",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(165, 34),
		C_RED_DARK,
		C_CREAM,
		13,
		function()
			sendCmd("G_PANIC")
		end
	)
	makeButton(
		qHost,
		"Сброс камер",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(165, 34),
		C_PANEL,
		C_CREAM,
		if mob then 12 else 11,
		function()
			sendCmd("G_RECOVER_CLIENT")
		end
	)
	makeButton(
		qHost,
		"Проверка связи",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(140, 34),
		C_PANEL,
		C_CREAM,
		if mob then 12 else 11,
		function()
			sendCmd("SYS_SOUND_CHECK")
		end
	)
	for _, meta in ipairs(PultConfig.StageActions) do
		if meta.Stage == stage and meta.Category == "Help" and #qHost:GetChildren() < 9 then
			addActionButton(qHost, meta, cdMap, true)
		end
	end

	-- Recent events
	local logCard = makeCard(parent, "ПОСЛЕДНИЕ СОБЫТИЯ", C_BORDER)
	local logLines = snap.Log or {}
	local show = math.min(#logLines, if mob then 6 else 10)
	if show == 0 then
		makeAutoLabel(logCard, "Событий пока нет.", 11, C_MUTED, FONT_MONO)
	else
		for i = 1, show do
			makeAutoLabel(logCard, tostring(logLines[i]), 11, C_CREAM, FONT_MONO)
		end
	end
end

local function renderObserve(parent: Frame, snap: { [string]: any })
	local mob = isMobileLayout()
	local modeCard = makeCard(parent, "КАМЕРЫ", C_AMBER)
	makeAutoLabel(
		modeCard,
		({
			Off = "Обзор",
			Follow = "За игроком",
			POV = "Глазами игрока",
			FreeCam = "Свободная камера",
			Location = "Камера станции",
		})[_camMode] .. (if _camLocationId ~= nil then " · " .. _camLocationId else ""),
		if mob then 13 else 12,
		C_CREAM,
		FONT_HEAD
	)
	local mHost = if mob then makeResponsiveGrid(modeCard, 1, 48) else makeFlowRow(modeCard)
	makeButton(
		mHost,
		if mob then "СВОБОДНАЯ КАМЕРА" else "СВОБОДНАЯ КАМЕРА",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(220, 34),
		if _camMode == "FreeCam" then C_AMBER_DIM else C_GREEN_DARK,
		C_CREAM,
		if mob then 13 else 11,
		function()
			enterFreeCam()
			if mob then
				setExpanded(false)
			else
				_lastRenderedSig = ""
				rebuildContent()
			end
		end
	)
	makeButton(
		mHost,
		"МОЙ ПЕРСОНАЖ (СБРОС)",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(180, 34),
		if _camMode == "Off" then C_AMBER_DIM else C_PANEL,
		C_CREAM,
		if mob then 13 else 11,
		function()
			clearObservation()
			_lastRenderedSig = ""
			rebuildContent()
		end
	)
	if _camTargetUserId ~= nil then
		local tId = _camTargetUserId
		makeButton(
			mHost,
			"ВЕРНУТЬСЯ К ИГРОКУ",
			if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(165, 34),
			C_PANEL,
			C_CREAM,
			if mob then 13 else 11,
			function()
				setCameraObservePlayer(tId, "Follow")
				if mob then
					setExpanded(false)
				else
					_lastRenderedSig = ""
					rebuildContent()
				end
			end
		)
	end
	makeAutoLabel(
		modeCard,
		if mob
			then "В свободной камере: левый джойстик — полёт, правый палец — обзор, ▲/▼ — высота, кнопки +/− — зум, сверху — игроки и локации."
			else "FreeCam: WASD — движение, Q/E — вверх/вниз, Shift — ускорение, зажать ПКМ — поворот, колёсико — скорость. «Ракурс» показывает направление взгляда головы игрока.",
		11,
		C_MUTED,
		FONT_BODY
	)

	local pCard = makeCard(parent, "ИГРОКИ", C_GREEN)
	for _, p in ipairs(snap.Players or {}) do
		if p.IsSpectator == true then
			continue
		end
		local stText, stCol = getPlayerStatusText(p)
		if mob then
			local rowCard = Instance.new("Frame")
			rowCard.Size = UDim2.fromScale(1, 0)
			rowCard.AutomaticSize = Enum.AutomaticSize.Y
			rowCard.BackgroundColor3 = C_CARD_ALT
			rowCard.BorderSizePixel = 0
			rowCard.Parent = pCard
			addCorner(rowCard, 6)
			addStroke(rowCard, stCol, 1)
			addPadding(rowCard, 8, 8)
			local rl = Instance.new("UIListLayout")
			rl.SortOrder = Enum.SortOrder.LayoutOrder
			rl.Padding = UDim.new(0, 6)
			rl.Parent = rowCard
			local nameLbl = makeAutoLabel(
				rowCard,
				string.format(
					"%s · %s · %s",
					getPlayerDisplay(p),
					stText,
					tostring(p.Zone or "—")
				),
				13,
				stCol,
				FONT_HEAD
			)
			nameLbl.LayoutOrder = 1
			local bg = makeResponsiveGrid(rowCard, 2, 44)
			bg.LayoutOrder = 2
			makeButton(
				bg,
				"Следить",
				UDim2.fromScale(1, 1),
				if _camMode == "Follow" and _camTargetUserId == p.UserId
					then C_AMBER_DIM
					else C_PANEL,
				C_CREAM,
				13,
				function()
					setCameraObservePlayer(p.UserId, "Follow")
					setExpanded(false)
				end
			)
			makeButton(
				bg,
				"Ракурс",
				UDim2.fromScale(1, 1),
				if _camMode == "POV" and _camTargetUserId == p.UserId then C_AMBER_DIM else C_PANEL,
				C_CREAM,
				13,
				function()
					setCameraObservePlayer(p.UserId, "POV")
					setExpanded(false)
				end
			)
		else
			local row = makeFlowRow(pCard, 34)
			makeLabel(
				row,
				string.format(
					"%s · %s · %s",
					getPlayerDisplay(p),
					stText,
					tostring(p.Zone or "—")
				),
				UDim2.fromOffset(320, 32),
				12,
				stCol,
				FONT_BODY
			)
			makeButton(
				row,
				"Следить (3-е лицо)",
				UDim2.fromOffset(145, 30),
				if _camMode == "Follow" and _camTargetUserId == p.UserId
					then C_AMBER_DIM
					else C_PANEL,
				C_CREAM,
				11,
				function()
					setCameraObservePlayer(p.UserId, "Follow")
					_lastRenderedSig = ""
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
					_lastRenderedSig = ""
					rebuildContent()
				end
			)
		end
	end

	local lCard = makeCard(parent, "КАМЕРЫ ЛОКАЦИЙ (StreamingEnabled FOCUS)", C_BLUE)
	local lHost = if mob then makeResponsiveGrid(lCard, 2, 46) else makeFlowRow(lCard)
	for _, loc in ipairs(PultConfig.LocationCameras) do
		local active = _camMode == "Location" and _camLocationId == loc.Id
		makeButton(
			lHost,
			loc.Label,
			if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(162, 32),
			if active then C_AMBER_DIM else C_CARD_ALT,
			C_CREAM,
			if mob then 12 else 11,
			function()
				setCameraLocation(loc)
				if mob then
					setExpanded(false)
				else
					_lastRenderedSig = ""
					rebuildContent()
				end
			end
		)
	end
end

local function renderStage(parent: Frame, snap: { [string]: any })
	local mob = isMobileLayout()
	local liveStage = tonumber(snap.Stage) or 1
	local stage = if _selectedStageTab > 0 then _selectedStageTab else liveStage
	local cdMap = (snap.Cooldowns or {}) :: { [string]: number }

	local pickCard = makeCard(parent, "ВЫБОР ЭТАПА", C_AMBER)
	local pHost = if mob then makeResponsiveGrid(pickCard, 3, 44) else makeFlowRow(pickCard, 30)
	makeButton(
		pHost,
		"Текущий (" .. (STAGE_NAMES[liveStage] or "?") .. ")",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(150, 28),
		if _selectedStageTab == 0 then C_AMBER_DIM else C_PANEL,
		C_CREAM,
		if mob then 11 else 11,
		function()
			_selectedStageTab = 0
			_lastRenderedSig = ""
			rebuildContent()
		end
	)
	for s = 1, 5 do
		makeButton(
			pHost,
			STAGE_NAMES[s],
			if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(108, 28),
			if _selectedStageTab == s then C_AMBER_DIM else C_PANEL,
			C_CREAM,
			if mob then 11 else 11,
			function()
				_selectedStageTab = s
				_lastRenderedSig = ""
				rebuildContent()
			end
		)
	end

	local detail = (snap.StageDetail or {}) :: { [string]: any }
	if stage == 5 and liveStage == 5 and detail.Active and snap.IsSpectatorHost then
		local phase = Boss66Config.Phases[detail.Phase]
		if phase then
			local card = makeCard(parent, "СЛЕДУЮЩАЯ АТАКА", C_RED)
			makeAutoLabel(card, hunt.boss.summary(snap), 14, C_CREAM, FONT_HEAD)
			local opts = makeResponsiveGrid(card, if mob then 2 else 4, 46)
			local names = hunt.boss.names
			local available = { "" }
			for _, name in ipairs(phase.AttackPattern) do
				if not table.find(available, name) then
					table.insert(available, name)
				end
			end
			for _, name in ipairs(available) do
				local button = makeButton(
					opts,
					names[name] or name,
					UDim2.fromScale(1, 1),
					if (detail.QueuedAttack or "") == name then C_AMBER_DIM else C_PANEL,
					C_CREAM,
					12,
					function()
						sendCmd("DIRECT_BOSS", { Name = name, Phase = detail.Phase })
					end
				)
				button.Interactable = hunt.boss.lock(snap) == nil
			end
		end
	end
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
				"Активен: %s  |  Таймер: %s/%s с  |  Печь: %s%%  |  Кот: %s%%  |  Рация: %s  |  Окна: %s/%s  |  Монстр: %s",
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
				if detail.ActiveAttack == ""
					then "—"
					else (hunt.boss.names[detail.ActiveAttack] or "—")
			)
		end
		makeAutoLabel(tCard, summary, 12, C_CREAM, FONT_MONO)
	end

	local helpCard =
		makeCard(parent, "РУЧНАЯ ПОМОЩЬ И ВМЕШАТЕЛЬСТВО", C_GREEN)
	local hHost = if mob then makeResponsiveGrid(helpCard, 2, 48) else makeFlowRow(helpCard)
	for _, meta in ipairs(PultConfig.StageActions) do
		if meta.Stage == stage and meta.Category == "Help" then
			addActionButton(hHost, meta, cdMap, mob)
		end
	end

	local trollCard =
		makeCard(parent, "ПУГАЛКИ / УСЛОЖНЕНИЕ", Color3.fromRGB(220, 130, 60))
	local trHost = if mob then makeResponsiveGrid(trollCard, 2, 48) else makeFlowRow(trollCard)
	local trollCount = 0
	for _, meta in ipairs(PultConfig.StageActions) do
		if meta.Stage == stage and meta.Category == "Troll" then
			addActionButton(trHost, meta, cdMap, mob)
			trollCount += 1
		end
	end
	if trollCount == 0 then
		makeAutoLabel(
			trollCard,
			"Для этого этапа нет пугалок.",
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
	local sHost = if mob then makeResponsiveGrid(srvCard, 2, 48) else makeFlowRow(srvCard)
	for _, meta in ipairs(PultConfig.StageActions) do
		if meta.Stage == stage and meta.Category == "Service" then
			addActionButton(sHost, meta, cdMap, mob)
		end
	end
end

local function searchKey(value: string): string
	local result = string.gsub(string.lower(value), utf8.charpattern, function(char)
		local cp = utf8.codepoint(char)
		if cp >= 1040 and cp <= 1071 then
			return utf8.char(cp + 32)
		end
		if char == "Ё" then
			return "ё"
		end
		return char
	end)
	return result
end

local function renderVoice(parent: Frame, snap: { [string]: any })
	local mob = isMobileLayout()
	local targetCard = makeCard(parent, "АДРЕСАТ И ЭФИР", C_BLUE)

	local tHost = if mob then makeResponsiveGrid(targetCard, 4, 44) else makeFlowRow(targetCard, 28)
	makeButton(
		tHost,
		"Все",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(102, 26),
		if _voiceTargetUserId == 0 then C_AMBER_DIM else C_PANEL,
		C_CREAM,
		if mob then 13 else 11,
		function()
			_voiceTargetUserId = 0
			_lastRenderedSig = ""
			rebuildContent()
		end
	)
	for _, p in ipairs(snap.Players or {}) do
		if p.IsSpectator == true then
			continue
		end
		makeButton(
			tHost,
			getPlayerDisplay(p),
			if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(86, 26),
			if _voiceTargetUserId == p.UserId then C_AMBER_DIM else C_PANEL,
			C_CREAM,
			if mob then 13 else 11,
			function()
				_voiceTargetUserId = p.UserId
				_lastRenderedSig = ""
				rebuildContent()
			end
		)
	end

	local ctrlRow = if mob
		then makeResponsiveGrid(targetCard, 2, 44)
		else makeFlowRow(targetCard, 28)
	makeButton(
		ctrlRow,
		"Стоп своей речи",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(128, 26),
		C_RED_DARK,
		C_CREAM,
		if mob then 12 else 11,
		function()
			sendCmd("V_CANCEL_OWN")
		end
	)
	makeButton(
		ctrlRow,
		"Авто: " .. (if snap.KioskAutoReply then "ВКЛ" else "ВЫКЛ"),
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(142, 26),
		C_PANEL,
		C_CREAM,
		if mob then 12 else 10,
		function()
			sendCmd("V_TOGGLE_AUTO")
		end
	)

	-- Filters & Search
	local filterCard = makeCard(parent, nil, C_AMBER)
	local searchRow = makeFlowRow(filterCard, 44)
	local searchBox = Instance.new("TextBox")
	searchBox.Size = UDim2.new(1, if mob then -106 else 0, 0, 44)
	searchBox.BackgroundColor3 = C_BG
	searchBox.BorderSizePixel = 0
	searchBox.PlaceholderText = "Найти реплику"
	searchBox.TextXAlignment = Enum.TextXAlignment.Left
	searchBox.Text = _voiceSearch
	searchBox.TextColor3 = C_CREAM
	searchBox.PlaceholderColor3 = C_MUTED
	searchBox.Font = FONT_BODY
	searchBox.TextSize = if mob then 14 else 12
	searchBox.ClearTextOnFocus = false
	searchBox.Parent = searchRow
	addCorner(searchBox, 5)
	addStroke(searchBox, C_BORDER, 1)
	addPadding(searchBox, 10, 0)
	searchBox.FocusLost:Connect(function()
		if searchBox.Text == _voiceSearch then
			return
		end
		_voiceSearch = searchBox.Text
		_lastRenderedSig = ""
		rebuildContent()
	end)

	if mob then
		local selected = (_voiceWhoFilter ~= "Все" and 1 or 0)
			+ (_voiceStageFilter ~= "Все" and 1 or 0)
			+ (_voiceKindFilter ~= "Все" and 1 or 0)
			+ (_voiceSpecialFilter ~= "None" and 1 or 0)
		makeButton(
			searchRow,
			if _filtersOpen
				then "Скрыть  −"
				else (if selected > 0
					then "Фильтры · " .. selected
					else "Фильтры  +"),
			UDim2.fromOffset(100, 44),
			if selected > 0 then C_AMBER_DIM else C_PANEL,
			C_CREAM,
			12,
			function()
				_filtersOpen = not _filtersOpen
				rebuildContent()
			end
		)
	end
	if not mob or _filtersOpen then
		local chipH = if mob then 44 else 30
		local wRow = if mob
			then makeResponsiveGrid(filterCard, 4, chipH)
			else makeFlowRow(filterCard)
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
				UDim2.fromOffset(if mob then 78 else 74, chipH),
				if _voiceWhoFilter == w then C_AMBER_DIM else C_PANEL,
				C_CREAM,
				if mob then 12 else 10,
				function()
					_voiceWhoFilter = w
					_voiceSpecialFilter = "None"
					_lastRenderedSig = ""
					rebuildContent()
				end
			)
		end
		makeButton(
			wRow,
			"★ Избр.",
			UDim2.fromOffset(if mob then 80 else 68, chipH),
			if _voiceSpecialFilter == "Fav" then C_AMBER_DIM else C_PANEL,
			C_AMBER,
			if mob then 12 else 10,
			function()
				_voiceSpecialFilter = if _voiceSpecialFilter == "Fav" then "None" else "Fav"
				_lastRenderedSig = ""
				rebuildContent()
			end
		)
		makeButton(
			wRow,
			"История",
			UDim2.fromOffset(if mob then 82 else 72, chipH),
			if _voiceSpecialFilter == "History" then C_AMBER_DIM else C_PANEL,
			C_CREAM,
			if mob then 12 else 10,
			function()
				_voiceSpecialFilter = if _voiceSpecialFilter == "History" then "None" else "History"
				_lastRenderedSig = ""
				rebuildContent()
			end
		)

		local stRow = if mob
			then makeResponsiveGrid(filterCard, 3, chipH)
			else makeFlowRow(filterCard)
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
				UDim2.fromOffset(if mob then 76 else 72, chipH),
				if _voiceStageFilter == st then C_AMBER_DIM else C_PANEL,
				C_CREAM,
				if mob then 12 else 10,
				function()
					_voiceStageFilter = st
					_lastRenderedSig = ""
					rebuildContent()
				end
			)
		end
		for _, kd in ipairs({ "Сюжет", "Помощь", "Шутка" }) do
			makeButton(
				stRow,
				kd,
				UDim2.fromOffset(if mob then 78 else 72, chipH),
				if _voiceKindFilter == kd then C_AMBER_DIM else C_PANEL,
				C_CREAM,
				if mob then 12 else 10,
				function()
					_voiceKindFilter = if _voiceKindFilter == kd then "Все" else kd
					_lastRenderedSig = ""
					rebuildContent()
				end
			)
		end
	end
	-- History view
	if _voiceSpecialFilter == "History" then
		local histCard = makeCard(parent, "ИСТОРИЯ ИСПОЛЬЗОВАНИЯ", C_BORDER)
		local hist = snap.VoiceHistory or {}
		if #hist == 0 then
			makeAutoLabel(
				histCard,
				"Пока ни одной ручной реплики не отправлялось.",
				12,
				C_MUTED,
				FONT_BODY
			)
		else
			for _, h in ipairs(hist) do
				makeAutoLabel(
					histCard,
					string.format(
						"%s  [%s] %s → %s",
						tostring(h.TimeStr),
						tostring(h.Id),
						tostring(h.Title),
						tostring(h.TargetName)
					),
					11,
					C_CREAM,
					FONT_MONO
				)
			end
		end
	end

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

	local query = searchKey(_voiceSearch)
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
			local hay = searchKey(entry.Id .. " " .. entry.Title .. " " .. subtitle)
			if string.find(hay, query, 1, true) == nil then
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

		local vCard = makeCard(parent, nil)
		-- Preserve script order within each group. A cooldown must not move a button under the finger.
		vCard.LayoutOrder = if blockedReason == "" then 1 else 2
		makeAutoLabel(
			vCard,
			string.format("%s  ·  %s  /  %s  ·  %.1f с", entry.Title, kdRu, whoRu, dur),
			if mob then 12 else 11,
			C_AMBER,
			FONT_MONO
		)
		if blockedReason ~= "" then
			makeAutoLabel(vCard, blockedReason, 12, Color3.fromHex("FFA694"), FONT_HEAD)
		end
		makeAutoLabel(vCard, subtitle, 15, C_CREAM, FONT_BODY)

		local bRow = makeFlowRow(vCard)
		local btnH = if mob then 46 else 28
		makeButton(
			bRow,
			if _voiceFavorites[entry.Id] then "★" else "☆",
			UDim2.fromOffset(if mob then 48 else 34, btnH),
			C_PANEL,
			C_AMBER,
			if mob then 18 else 13,
			function()
				_voiceFavorites[entry.Id] = not _voiceFavorites[entry.Id]
				_lastRenderedSig = ""
				rebuildContent()
			end
		)
		makeButton(
			bRow,
			"♪ Себе",
			UDim2.fromOffset(if mob then 104 else 74, btnH),
			C_PANEL,
			C_BLUE,
			if mob then 13 else 11,
			function()
				DialogueController.PreviewVoiceLocal(entry.Id)
			end
		)
		local sendText = if cdLeft > 0
			then string.format("КД %d с", cdLeft)
			elseif blockedReason ~= "" then "Закрыто"
			else "В эфир"
		makeButton(
			bRow,
			sendText,
			if mob then UDim2.new(1, -164, 0, btnH) else UDim2.fromOffset(108, btnH),
			if blockedReason ~= "" or cdLeft > 0 then C_PANEL else C_GREEN_DARK,
			C_CREAM,
			if mob then 13 else 11,
			function()
				if blockedReason ~= "" or cdLeft > 0 then
					return
				end
				sendCmd("V_VOICE_ID", {
					VoiceId = entry.Id,
					TargetUserId = _voiceTargetUserId,
				})
			end
		)
	end

	if shown == 0 then
		makeAutoLabel(
			parent,
			"Ни одна реплика не подходит под выбранные фильтры.",
			12,
			C_MUTED,
			FONT_BODY
		)
	end

	local freeCard = makeCard(
		parent,
		"СВОЯ ТЕКСТОВАЯ РЕПЛИКА (ЧЕРЕЗ ФИЛЬТР ROBLOX)",
		C_BORDER
	)
	freeCard.LayoutOrder = 3
	local fBox = Instance.new("TextBox")
	fBox.Size = UDim2.new(1, 0, 0, if mob then 42 else 30)
	fBox.BackgroundColor3 = C_BG
	fBox.BorderSizePixel = 0
	fBox.PlaceholderText = "До 80 символов ({имя}, {до_полуночи})..."
	fBox.Text = _customText
	fBox.TextColor3 = C_CREAM
	fBox.PlaceholderColor3 = C_MUTED
	fBox.Font = FONT_BODY
	fBox.TextSize = if mob then 14 else 12
	fBox.ClearTextOnFocus = false
	fBox.Parent = freeCard
	addCorner(fBox, 5)
	addStroke(fBox, C_BORDER, 1)
	addPadding(fBox, 10, 0)
	fBox:GetPropertyChangedSignal("Text"):Connect(function()
		_customText = fBox.Text
	end)
	makeButton(
		freeCard,
		"ОТПРАВИТЬ ТЕКСТ",
		if mob then UDim2.new(1, 0, 0, 44) else UDim2.fromOffset(150, 28),
		C_BLUE,
		C_CREAM,
		if mob then 13 else 11,
		function()
			sendCmd("V_FREE", { Text = fBox.Text, TargetUserId = _voiceTargetUserId })
			fBox.Text = ""
			_customText = ""
		end
	)
end

local function renderBalance(parent: Frame, snap: { [string]: any })
	local mob = isMobileLayout()
	local pCard = makeCard(parent, "ДАВЛЕНИЕ И АВТО-РЕЖИССЁР", C_AMBER)
	local curP = tonumber(snap.PressureLevel) or 3
	local pHost = if mob then makeResponsiveGrid(pCard, 2, 44) else makeFlowRow(pCard, 32)
	for lvl = 1, 5 do
		local info = PultConfig.PressureLevels[lvl]
		makeButton(
			pHost,
			info.Label,
			if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(134, 30),
			if curP == lvl then C_AMBER_DIM else C_PANEL,
			C_CREAM,
			if mob then 11 else 10,
			function()
				sendCmd("BAL_PRESSURE", { Delta = lvl - curP })
			end
		)
	end
	local tHost = if mob then makeResponsiveGrid(pCard, 1, 44) else makeFlowRow(pCard, 28)
	makeButton(
		tHost,
		"Авто-режиссёр: " .. (if snap.AutoDirector then "ВКЛ" else "ВЫКЛ"),
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(170, 26),
		C_PANEL,
		C_CREAM,
		if mob then 13 else 11,
		function()
			sendCmd("BAL_TOGGLE_AUTO")
		end
	)
	makeButton(
		tHost,
		"Плавное применение: "
			.. (if snap.SmoothBalance then "ВКЛ" else "ВЫКЛ"),
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(195, 26),
		C_PANEL,
		C_CREAM,
		if mob then 13 else 11,
		function()
			sendCmd("BAL_TOGGLE_SMOOTH")
		end
	)
	makeButton(
		tHost,
		"ОТМЕНИТЬ ПОСЛЕДНЕЕ",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(170, 26),
		C_RED_DARK,
		C_CREAM,
		if mob then 13 else 11,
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
			if mob then
				makeAutoLabel(sCard, def.Label, 13, C_CREAM, FONT_BODY)
				local r = makeResponsiveGrid(sCard, 4, 42)
				makeButton(r, "−", UDim2.fromScale(1, 1), C_PANEL, C_CREAM, 18, function()
					sendCmd("BAL_SET", { Name = id, Value = curVal - def.Step })
				end)
				makeLabel(
					r,
					string.format("%.2f%s", curVal, def.Unit),
					UDim2.fromScale(1, 1),
					12,
					C_AMBER,
					FONT_MONO,
					Enum.TextXAlignment.Center
				)
				makeButton(r, "+", UDim2.fromScale(1, 1), C_PANEL, C_CREAM, 18, function()
					sendCmd("BAL_SET", { Name = id, Value = curVal + def.Step })
				end)
				makeButton(r, "Сброс", UDim2.fromScale(1, 1), C_PANEL, C_MUTED, 11, function()
					sendCmd("BAL_RESET", { Name = id })
				end)
			else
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
				makeButton(
					r,
					"Сброс",
					UDim2.fromOffset(62, 26),
					C_PANEL,
					C_MUTED,
					10,
					function()
						sendCmd("BAL_RESET", { Name = id })
					end
				)
			end
		end
	end
end

local function renderCrew(parent: Frame, snap: { [string]: any })
	local mob = isMobileLayout()
	local topCard = makeCard(parent, "РАСПРЕДЕЛЕНИЕ РОЛЕЙ", C_AMBER)
	local tr = if mob then makeResponsiveGrid(topCard, 2, 44) else makeFlowRow(topCard, 30)
	makeButton(
		tr,
		"АВТО-РОЛИ",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(120, 28),
		C_GREEN_DARK,
		C_CREAM,
		if mob then 12 else 11,
		function()
			sendCmd("SYS_AUTO_ROLES")
		end
	)
	makeButton(
		tr,
		"+50 ТАЛОНОВ ВСЕМ",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(150, 28),
		C_PANEL,
		C_CREAM,
		if mob then 11 else 11,
		function()
			sendCmd("G_TOKENS", { Delta = 50 })
		end
	)
	makeButton(
		tr,
		"СКРИМЕРЫ: " .. tostring(snap.ScreamerMode or "Normal"),
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(170, 28),
		C_PANEL,
		C_CREAM,
		if mob then 11 else 11,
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
		makeAutoLabel(
			pCard,
			string.format(
				"Статус: %s  |  Зона: %s  |  Склад: %s  |  Реактор: %s  |  Талоны: %s  |  Связь: %s",
				stText,
				tostring(p.Zone or "—"),
				if p.WarehouseRole ~= "" then p.WarehouseRole else "—",
				if p.ReactorSubZone ~= "" then p.ReactorSubZone else "—",
				tostring(p.Tokens or 0),
				if p.SoundReady then "ДА" else "—"
			),
			11,
			C_CREAM,
			FONT_MONO
		)
		if p.IsSpectator ~= true then
			local bHost = if mob then makeResponsiveGrid(pCard, 2, 44) else makeFlowRow(pCard)
			makeButton(
				bHost,
				"Наблюдать",
				if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(96, 26),
				C_PANEL,
				C_CREAM,
				if mob then 12 else 10,
				function()
					setCameraObservePlayer(p.UserId, "Follow")
					if mob then
						setExpanded(false)
					end
				end
			)
			makeButton(
				bHost,
				"Воскресить",
				if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(96, 26),
				C_GREEN_DARK,
				C_CREAM,
				if mob then 12 else 10,
				function()
					sendCmd("G_REVIVE", { UserId = p.UserId })
				end
			)
			makeButton(
				bHost,
				"Вытащить",
				if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(88, 26),
				C_AMBER_DIM,
				C_CREAM,
				if mob then 12 else 10,
				function()
					sendCmd("G_UNSTUCK", { UserId = p.UserId })
				end
			)
			makeButton(
				bHost,
				"Сброс камеры",
				if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(122, 26),
				C_PANEL,
				C_CREAM,
				if mob then 12 else 10,
				function()
					sendCmd("G_RECOVER_CLIENT", { UserId = p.UserId })
				end
			)
			makeButton(
				bHost,
				"Цель озвучки",
				if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(104, 26),
				C_BLUE,
				C_CREAM,
				if mob then 12 else 10,
				function()
					_voiceTargetUserId = p.UserId
					_activeSection = "Voice"
					_lastRenderedSig = ""
					setExpanded(true)
					rebuildContent()
				end
			)
			makeButton(
				bHost,
				"+25 тал.",
				if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(72, 26),
				C_PANEL,
				C_CREAM,
				if mob then 12 else 10,
				function()
					sendCmd("G_TOKENS", { UserId = p.UserId, Delta = 25 })
				end
			)
			makeButton(
				bHost,
				"Сменить роль",
				if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(104, 26),
				C_PANEL,
				C_CREAM,
				if mob then 12 else 10,
				function()
					sendCmd("SYS_ROLE", { UserId = p.UserId })
				end
			)
		end
	end
end

local function renderEmergency(parent: Frame, snap: { [string]: any })
	local mob = isMobileLayout()
	local safeCard = makeCard(parent, "БЕЗОПАСНОЕ ВОССТАНОВЛЕНИЕ", C_GREEN)
	local sHost = if mob then makeResponsiveGrid(safeCard, 2, 48) else makeFlowRow(safeCard)
	makeButton(
		sHost,
		if snap.Paused then "Продолжить" else "Пауза",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(140, 34),
		C_AMBER_DIM,
		C_CREAM,
		if mob then 12 else 11,
		function()
			sendCmd("G_PAUSE")
		end
	)
	makeButton(
		sHost,
		"ВОСКРЕСИТЬ ВСЕХ",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(155, 34),
		C_GREEN_DARK,
		C_CREAM,
		if mob then 12 else 11,
		function()
			sendCmd("G_REVIVE")
		end
	)
	makeButton(
		sHost,
		"СБРОС КАМЕР/УПР.",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(235, 34),
		C_PANEL,
		C_CREAM,
		if mob then 12 else 11,
		function()
			sendCmd("G_RECOVER_CLIENT")
		end
	)
	makeButton(
		sHost,
		"СБРОС ЛИФТА/ФЕЙДА",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(195, 34),
		C_PANEL,
		C_CREAM,
		if mob then 12 else 11,
		function()
			sendCmd("G_RECOVER_TRANSITION")
		end
	)
	makeButton(
		sHost,
		"СТОП РЕПЛИКУ",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(165, 34),
		C_PANEL,
		C_CREAM,
		if mob then 12 else 11,
		function()
			sendCmd("V_MUTE")
		end
	)

	local dangerCard =
		makeCard(parent, "ОПАСНЫЕ ДЕЙСТВИЯ (С ПОДТВЕРЖДЕНИЕМ)", C_RED)
	local dHost = if mob then makeResponsiveGrid(dangerCard, 1, 48) else makeFlowRow(dangerCard)
	makeButton(
		dHost,
		"ПЕРЕЗАПУСТИТЬ ЭТАП",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(175, 34),
		C_RED_DARK,
		C_CREAM,
		if mob then 12 else 11,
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
		dHost,
		"ПОВТОРИТЬ КАТСЦЕНУ ЛОВУШКИ",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(215, 34),
		C_RED_DARK,
		C_CREAM,
		if mob then 12 else 11,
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
		dHost,
		"ПЕРЕЗАПУСТИТЬ ФАЗУ БОССА",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(195, 34),
		C_RED_DARK,
		C_CREAM,
		if mob then 12 else 11,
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
		dHost,
		"ЗАСЧИТАТЬ ЭТАП → ДАЛЬШЕ",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(195, 34),
		C_RED_DARK,
		C_CREAM,
		if mob then 12 else 11,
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
		dHost,
		"СБРОС ВСЕЙ СМЕНЫ В ЛОББИ",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(205, 34),
		Color3.fromRGB(120, 24, 24),
		C_CREAM,
		if mob then 12 else 11,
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
		makeAutoLabel(logCard, "Журнал пуст.", 11, C_MUTED, FONT_MONO)
	else
		for _, line in ipairs(logs) do
			makeAutoLabel(logCard, tostring(line), 11, C_CREAM, FONT_MONO)
		end
	end
end

local function renderFinale(parent: Frame, snap: { [string]: any })
	local mob = isMobileLayout()
	local fin = (snap.FinaleStatus or {}) :: { [string]: any }
	local stCard = makeCard(parent, "СТАТУС ФИНАЛА И САЛЮТА", C_AMBER)
	makeAutoLabel(
		stCard,
		string.format(
			"Ложный финал: %s  |  Истинный: %s  |  Подарки: %s  |  Пауза салюта: %s  |  Салют запущен: %s",
			if fin.FakeRoomActive then "ДА" else "НЕТ",
			if fin.TrueCelebrationActive then "ДА" else "НЕТ",
			if fin.GiftsUnlocked then "ДА" else "НЕТ",
			if fin.SaluteHeld then "ДА" else "НЕТ",
			if fin.SaluteTriggered then "ДА" else "НЕТ"
		),
		12,
		C_CREAM,
		FONT_MONO
	)

	local cardsCard =
		makeCard(parent, "ОТКРЫТКИ УЧАСТНИКОВ (БЕЗ ВЕДУЩЕГО)", C_GREEN)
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
		makeAutoLabel(
			cardsCard,
			string.format("%s (%s) — %s", tostring(c.Name), tostring(c.RoleKey), stateStr),
			if mob then 13 else 12,
			col,
			FONT_HEAD
		)
	end

	local cCard = makeCard(parent, "УПРАВЛЕНИЕ ФИНАЛОМ", C_AMBER)
	local host = if mob then makeResponsiveGrid(cCard, 1, 48) else makeFlowRow(cCard)
	makeButton(
		host,
		"ЗАПУСТИТЬ ЛОЖНЫЙ ФИНАЛ",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(195, 32),
		C_PANEL,
		C_CREAM,
		if mob then 12 else 11,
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
		host,
		if fin.SaluteHeld
			then "СНЯТЬ ПАУЗУ САЛЮТА"
			else "ПРИДЕРЖАТЬ САЛЮТ",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(175, 32),
		if fin.SaluteHeld then C_AMBER_DIM else C_PANEL,
		C_CREAM,
		if mob then 12 else 11,
		function()
			sendCmd("FIN_HOLD_SALUTE", { Held = not fin.SaluteHeld })
		end
	)
	makeButton(
		host,
		"РАЗБЛОКИРОВАТЬ ПОДАРКИ",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(195, 32),
		C_GREEN_DARK,
		C_CREAM,
		if mob then 12 else 11,
		function()
			sendCmd("FIN_UNLOCK_GIFTS")
		end
	)
	makeButton(
		host,
		"ЗАПУСТИТЬ F_FN09 + САЛЮТ",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(195, 32),
		C_RED_DARK,
		C_CREAM,
		if mob then 12 else 11,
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
		host,
		"ПОВТОРИТЬ САЛЮТ",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(155, 32),
		C_PANEL,
		C_CREAM,
		if mob then 12 else 11,
		function()
			sendCmd("FIN_REPLAY_CELEBRATION")
		end
	)
	makeButton(
		host,
		"СОБРАТЬ В TrueFinaleRoom",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(195, 32),
		C_PANEL,
		C_CREAM,
		if mob then 12 else 11,
		function()
			sendCmd("FIN_RETURN_ROOM")
		end
	)
end

local function renderRehearsal(parent: Frame, snap: { [string]: any })
	local mob = isMobileLayout()
	local playOn = snap.OwnerRehearsalPlay == true
	local modeCard = makeCard(
		parent,
		"ПРОВЕРКА С ОДНОГО АККАУНТА (ТОЛЬКО ВЛАДЕЛЕЦ)",
		C_AMBER
	)
	makeAutoLabel(
		modeCard,
		if playOn
			then "АКТИВЕН РЕЖИМ «Я ИГРАЮ» — вы участвуете как игрок Алиса (для соло-проверки)."
			else "АКТИВЕН РЕЖИМ СМЕНЫ 3+1 — вы наблюдатель, вне команды.",
		12,
		if playOn then C_GREEN else C_AMBER,
		FONT_HEAD
	)
	local mHost = if mob then makeResponsiveGrid(modeCard, 1, 48) else makeFlowRow(modeCard, 34)
	makeButton(
		mHost,
		if playOn
			then "ВЕРНУТЬСЯ В НАБЛЮДАТЕЛИ (3+1)"
			else "ВКЛЮЧИТЬ РЕЖИМ «Я ИГРАЮ» (СОЛО)",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(260, 32),
		if playOn then C_AMBER_DIM else C_GREEN_DARK,
		C_CREAM,
		if mob then 12 else 11,
		function()
			sendCmd("REH_TOGGLE_PLAY_MODE", { Play = not playOn })
		end
	)
	makeButton(
		mHost,
		"СИМУЛИРОВАТЬ НАПАРНИКОВ",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(220, 32),
		C_BLUE,
		C_CREAM,
		if mob then 12 else 11,
		function()
			sendCmd("REH_SIM_COOP")
		end
	)

	local jumpCard =
		makeCard(parent, "БЫСТРЫЙ ЗАПУСК ЛЮБОГО ЭТАПА", C_GREEN)
	local jHost = if mob then makeResponsiveGrid(jumpCard, 2, 46) else makeFlowRow(jumpCard)
	makeButton(
		jHost,
		"Лобби (сброс)",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(125, 30),
		C_PANEL,
		C_CREAM,
		11,
		function()
			sendCmd("G_RESET_SHIFT")
		end
	)
	makeButton(
		jHost,
		"1. Склад",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(100, 30),
		C_PANEL,
		C_CREAM,
		11,
		function()
			sendCmd("REH_LAUNCH_STAGE", { Stage = 1 })
		end
	)
	makeButton(
		jHost,
		"2. Дом",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(90, 30),
		C_PANEL,
		C_CREAM,
		11,
		function()
			sendCmd("REH_LAUNCH_STAGE", { Stage = 2 })
		end
	)
	makeButton(
		jHost,
		"3. Архив",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(95, 30),
		C_PANEL,
		C_CREAM,
		11,
		function()
			sendCmd("REH_LAUNCH_STAGE", { Stage = 3 })
		end
	)
	makeButton(
		jHost,
		"4. Реактор",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(110, 30),
		C_PANEL,
		C_CREAM,
		11,
		function()
			sendCmd("REH_LAUNCH_STAGE", { Stage = 4 })
		end
	)
	makeButton(
		jHost,
		"Ложный финал",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(120, 30),
		C_PANEL,
		C_CREAM,
		11,
		function()
			sendCmd("G_FINALE_NOW")
		end
	)
	makeButton(
		jHost,
		"Катсцена ловушки",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(145, 30),
		C_AMBER_DIM,
		C_CREAM,
		11,
		function()
			sendCmd("REH_LAUNCH_TRAP")
		end
	)
	makeButton(
		jHost,
		"Босс №66 (сразу)",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(138, 30),
		C_RED_DARK,
		C_CREAM,
		11,
		function()
			sendCmd("REH_LAUNCH_BOSS")
		end
	)
	makeButton(
		jHost,
		"Истинный финал",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(138, 30),
		C_GREEN_DARK,
		C_CREAM,
		11,
		function()
			sendCmd("REH_LAUNCH_TRUE_FINALE")
		end
	)

	local animCard = makeCard(
		parent,
		"ТЕСТ R15-АНИМАЦИЙ (ЛОКАЛЬНО): " .. _previewAnimLabel,
		C_BLUE
	)
	local aHost = if mob then makeResponsiveGrid(animCard, 3, 44) else makeFlowRow(animCard)
	for _, ap in ipairs(ANIM_PREVIEWS) do
		makeButton(
			aHost,
			ap.Label,
			if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(102, 28),
			C_PANEL,
			C_CREAM,
			11,
			function()
				PlayerAnimController.SetLocalPreviewClip(ap.Id)
				_previewAnimLabel = ap.Id
				_lastRenderedSig = ""
				rebuildContent()
			end
		)
	end
	makeButton(
		aHost,
		"Сброс позы",
		if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(102, 28),
		C_RED_DARK,
		C_CREAM,
		11,
		function()
			PlayerAnimController.SetLocalPreviewClip(nil)
			_previewAnimLabel = "Выкл"
			_lastRenderedSig = ""
			rebuildContent()
		end
	)

	local audCard = makeCard(
		parent,
		"ПРОВЕРКА 4 АУДИОАТЛАСОВ (ТОЛЬКО СЕБЕ)",
		C_AMBER
	)
	local auHost = if mob then makeResponsiveGrid(audCard, 2, 44) else makeFlowRow(audCard)
	for _, sample in ipairs(ATLAS_SAMPLES) do
		local status = _atlasStatus[sample.Atlas] or "—"
		makeButton(
			auHost,
			sample.Label .. " (" .. status .. ")",
			if mob then UDim2.fromScale(1, 1) else UDim2.fromOffset(165, 30),
			C_PANEL,
			C_CREAM,
			10,
			function()
				DialogueController.PreviewVoiceLocal(sample.VoiceId)
				local id = VoiceAtlasConfig.GetAtlasSoundId(sample.Atlas)
				_atlasStatus[sample.Atlas] = if id ~= "" then "ок" else "нет ID"
				_lastRenderedSig = ""
				rebuildContent()
			end
		)
	end

	local diagCard = makeCard(parent, "ДИАГНОСТИКА СРЕДЫ", C_BORDER)
	local clipCount = PlayerAnimController.GetLoadedClipCount()
	makeAutoLabel(
		diagCard,
		string.format(
			"IsStudio: %s  |  Streaming: %s  |  FPS: %d  |  R15 клипов: %d  |  Игроков: %d  |  Observer: %s  |  Я играю: %s  |  Layout: %s",
			tostring(RunService:IsStudio()),
			tostring(Workspace.StreamingEnabled),
			math.floor(_fpsValue + 0.5),
			clipCount,
			#Players:GetPlayers(),
			tostring(snap.IsSpectatorHost),
			tostring(playOn),
			_layoutMode
		),
		11,
		C_CREAM,
		FONT_MONO
	)
end

-- ===========================================================================
-- Content Rebuild (Dirty-Checked) & Live In-Place Header Updates
-- ===========================================================================

rebuildContent = function()
	local scroll = _contentScroll
	local snap = _snapshot
	if scroll == nil or snap == nil then
		return
	end
	local sec = effectiveSectionId()
	local key = _layoutMode .. "|" .. sec
	local keepScroll = (_lastRebuiltKey == key)
	local prevY = if keepScroll then scroll.CanvasPosition.Y else 0
	_lastRebuiltKey = key
	_lastRenderedSig = buildDirtySignature(snap)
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

	if
		sec == "Overview"
		or sec == "Observe"
		or (sec == "Stage" and (_selectedStageTab == 0 or _selectedStageTab == snap.Stage))
	then
		hunt.shortcuts(host, snap)
	end
	if sec == "Overview" then
		renderOverview(host, snap)
	elseif sec == "Observe" then
		renderObserve(host, snap)
	elseif sec == "Stage" then
		renderStage(host, snap)
	elseif sec == "Voice" then
		renderVoice(host, snap)
	elseif sec == "Audio" then
		renderAudioCard(host)
	elseif sec == "Balance" then
		renderBalance(host, snap)
	elseif sec == "Crew" then
		renderCrew(host, snap)
	elseif sec == "Emergency" then
		renderEmergency(host, snap)
	elseif sec == "Finale" then
		renderFinale(host, snap)
	elseif sec == "Rehearsal" then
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

updateHeaders = function(snap: { [string]: any })
	local isSpecNow = snap.IsSpectatorHost == true
	if _lastSpectatorState ~= isSpecNow then
		_lastSpectatorState = isSpecNow
		syncTouchOverlay()
	end
	local st = tonumber(snap.Stage) or 1
	local isLobbyIdle = snap.Phase == "Lobby" and not snap.ShiftStarted
	local stageText = if isLobbyIdle then "Лобби" else (STAGE_NAMES[st] or "Лобби")
	local timeStr = fmtTime(tonumber(snap.RoundTime) or 0)
	local aIcon, aShort, aBg = audioButtonStyle()

	if _headerStageLbl ~= nil then
		_headerStageLbl.Text = if isMobileLayout()
			then stageText
			elseif isLobbyIdle then "Лобби · Ожидание"
			else stageText
	end
	if _headerTimerLbl ~= nil then
		_headerTimerLbl.Text = timeStr
	end
	if _headerAudioBtn ~= nil then
		_headerAudioBtn.Text = if isMobileLayout() then aIcon else aIcon .. " " .. aShort
		_headerAudioBtn.BackgroundColor3 = aBg
	end
	if _headerPauseBtn ~= nil then
		_headerPauseBtn.Text = if isMobileLayout()
			then (if snap.Paused then "▶" else "||")
			else (if snap.Paused then "▶ ДАЛЬШЕ" else "|| ПАУЗА")
		_headerPauseBtn.BackgroundColor3 = if snap.Paused then C_GREEN_DARK else C_AMBER_DIM
	end
	if _compactAudioBtn ~= nil then
		_compactAudioBtn.Text = aIcon
		_compactAudioBtn.BackgroundColor3 = aBg
	end
	if _compactPauseBtn ~= nil then
		_compactPauseBtn.Text = if snap.Paused then "▶" else "||"
		_compactPauseBtn.BackgroundColor3 = if snap.Paused then C_GREEN_DARK else C_AMBER_DIM
	end
	if _mobilePillAudioBtn ~= nil then
		_mobilePillAudioBtn.Text = aIcon
		_mobilePillAudioBtn.BackgroundColor3 = aBg
	end
	if _mobilePillPauseBtn ~= nil then
		_mobilePillPauseBtn.Text = if snap.Paused then "▶" else "||"
		_mobilePillPauseBtn.BackgroundColor3 = if snap.Paused then C_GREEN_DARK else C_AMBER_DIM
	end
	if _mobilePillStageLbl ~= nil then
		_mobilePillStageLbl.Text = string.format("%s\n%s", stageText, timeStr)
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
		_compactStageLbl.Text = string.format("%s %s", stageText, timeStr)
	end

	-- In-place active voice banner (no scroll rebuild needed)
	if _activeVoiceBanner ~= nil and _activeVoiceLbl ~= nil then
		local prevVis = _activeVoiceBanner.Visible
		if snap.ActiveVoice ~= nil then
			local av = snap.ActiveVoice
			_activeVoiceLbl.Text = string.format(
				"🔊 [%s] %s (%.1fс)",
				tostring(av.Id),
				tostring(av.Text),
				tonumber(av.RemainingSec) or 0
			)
			_activeVoiceBanner.Visible = true
		else
			_activeVoiceBanner.Visible = false
		end
		if prevVis ~= _activeVoiceBanner.Visible then
			syncTabVisuals()
		end
	end

	-- Feedback bar
	local fb = snap.LastFeedback
	if fb ~= nil and _feedbackBar ~= nil and _feedbackLbl ~= nil then
		if fb.At ~= _lastFeedbackAt then
			_lastFeedbackAt = fb.At
			_feedbackLbl.Text = tostring(fb.Reason or "")
			_feedbackBar.BackgroundColor3 = if fb.Ok then C_GREEN_DARK else C_RED_DARK
			_feedbackBar.Visible = true
			syncTabVisuals()
		end
	end

	-- Compact player quick pills (rebuilt only when players/active target change)
	local pChips: { TouchCameraRig.PlayerChip } = {}
	local sigParts = { tostring(_camMode), tostring(_camTargetUserId or 0) }
	for _, p in ipairs(snap.Players or {}) do
		if p.IsSpectator == true then
			continue
		end
		local _, stCol = getPlayerStatusText(p)
		local lbl = getPlayerDisplay(p)
		table.insert(pChips, {
			UserId = p.UserId,
			Label = lbl,
			Color = stCol,
		})
		table.insert(sigParts, tostring(p.UserId) .. ":" .. lbl .. ":" .. stCol:ToHex())
	end
	local cpSig = table.concat(sigParts, "|")
	if _compactPlayersRow ~= nil and cpSig ~= _lastCompactPlayersSig then
		_lastCompactPlayersSig = cpSig
		_compactPlayersTrove:Clean()
		for _, ch in ipairs(_compactPlayersRow:GetChildren()) do
			if ch:IsA("GuiObject") then
				ch:Destroy()
			end
		end
		for _, chip in ipairs(pChips) do
			local active = _camTargetUserId == chip.UserId
				and (_camMode == "Follow" or _camMode == "POV")
			local btn = makeButton(
				_compactPlayersRow,
				chip.Label,
				UDim2.fromOffset(
					if isMobileLayout() then 64 else 72,
					if isMobileLayout() then 34 else 30
				),
				if active then C_AMBER_DIM else C_CARD,
				chip.Color,
				if isMobileLayout() then 11 else 10,
				function()
					setCameraObservePlayer(chip.UserId, "Follow")
				end
			)
			_compactPlayersTrove:Add(btn)
		end
	end

	-- Update TouchCameraRig if active
	if _touchRig ~= nil then
		_touchRig.UpdateState(
			pChips,
			_camTargetUserId,
			PultConfig.LocationCameras,
			_camLocationId,
			if hunt.id ~= 0
				then hunt.title
				else string.format("FreeCam · %s %s", stageText, timeStr),
			AudioController.GetHostAudioMode()
		)
	end

	-- Bottom observation overlay when watching someone (not FreeCam on mobile, TouchCameraRig shows its own)
	local bossVisible =
		hunt.boss.refresh(snap, _expanded, _layoutMode == "MobilePortrait", _camMode == "FreeCam")
	if _obsBadge ~= nil and _obsBadgeLbl ~= nil then
		if
			bossVisible
			or _camMode == "Off"
			or _expanded
			or (isMobileLayout() and _camMode == "FreeCam")
		then
			_obsBadge.Visible = false
		else
			local label = if hunt.id ~= 0
				then hunt.title .. "  ·  R удар  ·  P выход"
				elseif _camMode == "FreeCam" then "СВОБОДНАЯ КАМЕРА (WASD/QE/ПКМ)"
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

-- ===========================================================================
-- Responsive Layout Switching (Desktop / MobilePortrait / MobileLandscape)
-- ===========================================================================

local function applyLayout()
	local newMode = detectLayoutMode()
	local changed = newMode ~= _layoutMode
	_layoutMode = newMode

	if _rootPanel == nil or _sizeConstraint == nil or _sidebar == nil or _bottomTabBar == nil then
		return
	end
	local header = _headerFrame
	if newMode == "Desktop" then
		_sizeConstraint.MinSize = Vector2.new(760, 480)
		_sizeConstraint.MaxSize = Vector2.new(1120, 720)
		_rootPanel.Size = UDim2.fromScale(0.84, 0.84)
		_rootPanel.Position = UDim2.fromScale(0.5, 0.5)
		_rootPanel.AnchorPoint = Vector2.new(0.5, 0.5)
		_sidebar.Visible = true
		_bottomTabBar.Visible = false
		if header ~= nil then
			header.Size = UDim2.new(1, 0, 0, 48)
		end
		if _headerBrandLbl ~= nil then
			_headerBrandLbl.Visible = true
		end
		if _headerStageLbl ~= nil then
			_headerStageLbl.Size = UDim2.new(0.50, -264, 0, 32)
		end
		if _headerVoiceLbl ~= nil then
			_headerVoiceLbl.Visible = true
		end
		if _headerAudioBtn ~= nil then
			_headerAudioBtn.Size = UDim2.fromOffset(82, 30)
		end
		if _headerPauseBtn ~= nil then
			_headerPauseBtn.Size = UDim2.fromOffset(96, 30)
		end
		if _headerMuteBtn ~= nil then
			_headerMuteBtn.Visible = true
		end
		if _headerCloseBtn ~= nil then
			_headerCloseBtn.Text = "СВЕРНУТЬ [F4]"
			_headerCloseBtn.Size = UDim2.fromOffset(112, 30)
		end
		if _compactBar ~= nil then
			_compactBar.Position = UDim2.new(0.5, 0, 0, 8)
			_compactBar.Size = UDim2.fromOffset(0, 44)
		end
		if _compactPovBtn ~= nil then
			_compactPovBtn.Visible = true
		end
		if _compactStopBtn ~= nil then
			_compactStopBtn.Visible = true
		end
		if _compactOpenBtn ~= nil then
			_compactOpenBtn.Text = "ПУЛЬТ [F4]"
			_compactOpenBtn.Size = UDim2.fromOffset(104, 30)
		end
		if _activeSection == "More" then
			_activeSection = _moreSubSection
			if _activeSection == "Audio" then
				_activeSection = "Overview"
			end
		end
	elseif newMode == "MobilePortrait" then
		_sizeConstraint.MinSize = Vector2.new(0, 0)
		_sizeConstraint.MaxSize = Vector2.new(4096, 4096)
		_rootPanel.Size = UDim2.fromScale(1, 1)
		_rootPanel.Position = UDim2.fromScale(0, 0)
		_rootPanel.AnchorPoint = Vector2.new(0, 0)
		_sidebar.Visible = false
		_bottomTabBar.Visible = true
		if header ~= nil then
			header.Size = UDim2.new(1, 0, 0, 52)
		end
		if _headerBrandLbl ~= nil then
			_headerBrandLbl.Visible = false
		end
		if _headerStageLbl ~= nil then
			_headerStageLbl.Size = UDim2.new(1, -218, 0, 34)
		end
		if _headerVoiceLbl ~= nil then
			_headerVoiceLbl.Visible = false
		end
		if _headerAudioBtn ~= nil then
			_headerAudioBtn.Size = UDim2.fromOffset(44, 44)
		end
		if _headerPauseBtn ~= nil then
			_headerPauseBtn.Size = UDim2.fromOffset(44, 44)
		end
		if _headerMuteBtn ~= nil then
			_headerMuteBtn.Visible = false
		end
		if _headerCloseBtn ~= nil then
			_headerCloseBtn.Text = "×"
			_headerCloseBtn.Size = UDim2.fromOffset(44, 44)
		end
		if
			_activeSection ~= "Overview"
			and _activeSection ~= "Observe"
			and _activeSection ~= "Voice"
			and _activeSection ~= "Stage"
			and _activeSection ~= "More"
		then
			_moreSubSection = _activeSection
			_activeSection = "More"
		end
	else
		-- MobileLandscape: right-side slide-over drawer leaving live viewport visible on left
		_sizeConstraint.MinSize = Vector2.new(340, 260)
		_sizeConstraint.MaxSize = Vector2.new(540, 1200)
		_rootPanel.Size = UDim2.fromScale(0.56, 1)
		_rootPanel.Position = UDim2.fromScale(1, 0)
		_rootPanel.AnchorPoint = Vector2.new(1, 0)
		_sidebar.Visible = false
		_bottomTabBar.Visible = true
		if header ~= nil then
			header.Size = UDim2.new(1, 0, 0, 50)
		end
		if _headerBrandLbl ~= nil then
			_headerBrandLbl.Visible = false
		end
		if _headerStageLbl ~= nil then
			_headerStageLbl.Size = UDim2.new(1, -218, 0, 32)
		end
		if _headerVoiceLbl ~= nil then
			_headerVoiceLbl.Visible = false
		end
		if _headerAudioBtn ~= nil then
			_headerAudioBtn.Size = UDim2.fromOffset(44, 44)
		end
		if _headerPauseBtn ~= nil then
			_headerPauseBtn.Size = UDim2.fromOffset(44, 44)
		end
		if _headerMuteBtn ~= nil then
			_headerMuteBtn.Visible = false
		end
		if _headerCloseBtn ~= nil then
			_headerCloseBtn.Text = "×"
			_headerCloseBtn.Size = UDim2.fromOffset(44, 44)
		end
		if _compactBar ~= nil then
			_compactBar.Position = UDim2.new(0.5, 0, 0, 4)
			_compactBar.Size = UDim2.fromOffset(0, 44)
		end
		if _compactPovBtn ~= nil then
			_compactPovBtn.Visible = false
		end
		if _compactStopBtn ~= nil then
			_compactStopBtn.Visible = false
		end
		if _compactOpenBtn ~= nil then
			_compactOpenBtn.Text = "ПУЛЬТ"
			_compactOpenBtn.Size = UDim2.fromOffset(74, 34)
		end
		if
			_activeSection ~= "Overview"
			and _activeSection ~= "Observe"
			and _activeSection ~= "Voice"
			and _activeSection ~= "Stage"
			and _activeSection ~= "More"
		then
			_moreSubSection = _activeSection
			_activeSection = "More"
		end
	end

	syncTabVisuals()
	syncTouchOverlay()
	if _snapshot ~= nil then
		updateHeaders(_snapshot)
		if changed and _expanded then
			_lastRenderedSig = ""
			rebuildContent()
		end
	end
end

local function bindViewportListener()
	_camConnTrove:Clean()
	local cam = Workspace.CurrentCamera
	if cam ~= nil then
		_camConnTrove:Connect(cam:GetPropertyChangedSignal("ViewportSize"), function()
			applyLayout()
		end)
	end
end

-- ===========================================================================
-- Build UI (Admin Host Only)
-- ===========================================================================

local function buildConsoleUi()
	if _built or _localPlayer == nil then
		return
	end
	_built = true
	local playerGui = _localPlayer:WaitForChild("PlayerGui", 10)
	if playerGui == nil then
		return
	end

	-- Allow portrait/landscape rotation ONLY on the Admin Host's device.
	-- Regular players keep StarterGui.ScreenOrientation = LandscapeSensor.
	pcall(function()
		playerGui.ScreenOrientation = Enum.ScreenOrientation.Sensor
	end)

	local gui = Instance.new("ScreenGui")
	gui.Name = "Station66PultUI"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.ClipToDeviceSafeArea = true
	gui.DisplayOrder = 80
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = playerGui
	_gui = gui
	hunt.boss.mount(gui, sendCmd)

	-- Touch FreeCam overlay (mobile FreeCam only)
	_touchRig = TouchCameraRig.new(gui, {
		OnStrike = function()
			hunt.press()
		end,
		OnExit = function()
			clearObservation()
		end,
		OnSelectPlayer = function(userId: number)
			setCameraObservePlayer(userId, "Follow")
		end,
		OnSelectLocation = function(locId: string)
			for _, loc in ipairs(PultConfig.LocationCameras) do
				if loc.Id == locId then
					setCameraLocation(loc)
					break
				end
			end
		end,
		OnToggleMute = cycleHostAudioMode,
		OnOpenPult = function()
			setExpanded(true)
			_lastRenderedSig = ""
			rebuildContent()
		end,
	})

	-- Compact Top Bar (PC & MobileLandscape observation mode)
	local bar = Instance.new("Frame")
	bar.Name = "CompactBar"
	bar.Size = UDim2.fromOffset(0, 44)
	bar.AutomaticSize = Enum.AutomaticSize.X
	bar.Position = UDim2.new(0.5, 0, 0, 8)
	bar.AnchorPoint = Vector2.new(0.5, 0)
	bar.BackgroundColor3 = C_BG
	bar.BackgroundTransparency = 0.08
	bar.BorderSizePixel = 0
	bar.Active = true
	bar.Visible = false
	bar.Parent = gui
	addCorner(bar, 8)
	addStroke(bar, C_AMBER_DIM, 1.5)
	addPadding(bar, 6, 4)
	_compactBar = bar

	local barLayout = Instance.new("UIListLayout")
	barLayout.FillDirection = Enum.FillDirection.Horizontal
	barLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	barLayout.SortOrder = Enum.SortOrder.LayoutOrder
	barLayout.Padding = UDim.new(0, 5)
	barLayout.Parent = bar

	_compactStageLbl =
		makeLabel(bar, "Станция #66", UDim2.fromOffset(118, 30), 11, C_AMBER, FONT_MONO)
	_compactStageLbl.LayoutOrder = 1
	local cPlayers = Instance.new("Frame")
	cPlayers.Size = UDim2.fromOffset(0, 34)
	cPlayers.AutomaticSize = Enum.AutomaticSize.X
	cPlayers.BackgroundTransparency = 1
	cPlayers.LayoutOrder = 2
	cPlayers.Parent = bar
	local cpl = Instance.new("UIListLayout")
	cpl.FillDirection = Enum.FillDirection.Horizontal
	cpl.VerticalAlignment = Enum.VerticalAlignment.Center
	cpl.SortOrder = Enum.SortOrder.LayoutOrder
	cpl.Padding = UDim.new(0, 4)
	cpl.Parent = cPlayers
	_compactPlayersRow = cPlayers

	local bFree = makeButton(
		bar,
		"Своб.",
		UDim2.fromOffset(54, 32),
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
	_compactPovBtn = makeButton(
		bar,
		"Ракурс",
		UDim2.fromOffset(58, 30),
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
	_compactPovBtn.LayoutOrder = 4
	_compactAudioBtn =
		makeButton(bar, "🔊", UDim2.fromOffset(38, 32), C_CARD, C_CREAM, 13, cycleHostAudioMode)
	_compactAudioBtn.LayoutOrder = 5
	_compactPauseBtn = makeButton(
		bar,
		"||",
		UDim2.fromOffset(38, 32),
		C_AMBER_DIM,
		C_CREAM,
		12,
		function()
			sendCmd("G_PAUSE")
		end
	)
	_compactPauseBtn.LayoutOrder = 6
	_compactStopBtn = makeButton(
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
	_compactStopBtn.LayoutOrder = 7
	_compactOpenBtn = makeButton(
		bar,
		"ПУЛЬТ [F4]",
		UDim2.fromOffset(104, 32),
		C_AMBER,
		C_BG,
		11,
		function()
			setExpanded(true)
			_lastRenderedSig = ""
			rebuildContent()
		end
	)
	_compactOpenBtn.LayoutOrder = 8

	-- Mobile Portrait Floating Pill (always accessible, bottom-right safe area)
	local pill = Instance.new("Frame")
	pill.Name = "MobilePill"
	pill.Size = UDim2.fromOffset(0, 56)
	pill.AutomaticSize = Enum.AutomaticSize.X
	pill.Position = UDim2.new(1, -10, 1, -10)
	pill.AnchorPoint = Vector2.new(1, 1)
	pill.BackgroundColor3 = C_BG
	pill.BackgroundTransparency = 0.06
	pill.BorderSizePixel = 0
	pill.Active = true
	pill.Visible = false
	pill.Parent = gui
	addCorner(pill, 14)
	addStroke(pill, C_AMBER_DIM, 1.5)
	addPadding(pill, 8, 5)
	_mobilePill = pill

	local pillList = Instance.new("UIListLayout")
	pillList.FillDirection = Enum.FillDirection.Horizontal
	pillList.VerticalAlignment = Enum.VerticalAlignment.Center
	pillList.SortOrder = Enum.SortOrder.LayoutOrder
	pillList.Padding = UDim.new(0, 6)
	pillList.Parent = pill

	_mobilePillStageLbl = makeLabel(
		pill,
		"Лобби\n00:00",
		UDim2.fromOffset(82, 42),
		10,
		C_AMBER,
		FONT_MONO,
		Enum.TextXAlignment.Center,
		true
	)
	_mobilePillStageLbl.LayoutOrder = 1
	_mobilePillAudioBtn =
		makeButton(pill, "🔊", UDim2.fromOffset(44, 44), C_CARD, C_CREAM, 16, cycleHostAudioMode)
	_mobilePillAudioBtn.LayoutOrder = 2
	_mobilePillPauseBtn = makeButton(
		pill,
		"||",
		UDim2.fromOffset(44, 44),
		C_AMBER_DIM,
		C_CREAM,
		14,
		function()
			sendCmd("G_PAUSE")
		end
	)
	_mobilePillPauseBtn.LayoutOrder = 3
	_mobilePillCamBtn = makeButton(
		pill,
		"📷",
		UDim2.fromOffset(44, 44),
		C_CARD,
		C_CREAM,
		15,
		function()
			enterFreeCam()
		end
	)
	_mobilePillCamBtn.LayoutOrder = 4
	_mobilePillOpenBtn = makeButton(
		pill,
		"ПУЛЬТ",
		UDim2.fromOffset(84, 44),
		C_AMBER,
		C_BG,
		13,
		function()
			setExpanded(true)
			_lastRenderedSig = ""
			rebuildContent()
		end
	)
	_mobilePillOpenBtn.LayoutOrder = 5

	-- Bottom observation badge (when following player / location camera)
	local obsBadge = Instance.new("Frame")
	obsBadge.Name = "ObservationBadge"
	obsBadge.Size = UDim2.new(0.86, 0, 0, 30)
	obsBadge.Position = UDim2.new(0.5, 0, 1, -74)
	obsBadge.AnchorPoint = Vector2.new(0.5, 1)
	obsBadge.BackgroundColor3 = C_BG
	obsBadge.BackgroundTransparency = 0.15
	obsBadge.Visible = false
	obsBadge.Parent = gui
	addCorner(obsBadge, 6)
	addStroke(obsBadge, C_AMBER_DIM, 1)
	local obsConstraint = Instance.new("UISizeConstraint")
	obsConstraint.MaxSize = Vector2.new(520, 32)
	obsConstraint.Parent = obsBadge
	_obsBadge = obsBadge
	_obsBadgeLbl = makeLabel(
		obsBadge,
		"",
		UDim2.fromScale(1, 1),
		11,
		C_CREAM,
		FONT_MONO,
		Enum.TextXAlignment.Center
	)

	-- Expanded Console Window (adaptive geometry controlled by applyLayout)
	local panel = Instance.new("Frame")
	panel.Name = "ExpandedConsole"
	panel.Size = UDim2.fromScale(0.84, 0.84)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.BackgroundColor3 = C_BG
	panel.BackgroundTransparency = 0
	panel.BorderSizePixel = 0
	panel.Active = true
	panel.Visible = false
	panel.Parent = gui
	addCorner(panel, 8)
	addStroke(panel, C_BORDER, 1)
	local sz = Instance.new("UISizeConstraint")
	sz.MinSize = Vector2.new(760, 480)
	sz.MaxSize = Vector2.new(1120, 720)
	sz.Parent = panel
	_rootPanel = panel
	_sizeConstraint = sz

	-- Header
	local header = Instance.new("Frame")
	header.Name = "Header"
	header.Size = UDim2.new(1, 0, 0, 48)
	header.BackgroundColor3 = C_PANEL
	header.BorderSizePixel = 0
	header.Parent = panel
	addCorner(header, 8)
	addPadding(header, 8, 3)
	_headerFrame = header

	local hLayout = Instance.new("UIListLayout")
	hLayout.FillDirection = Enum.FillDirection.Horizontal
	hLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	hLayout.SortOrder = Enum.SortOrder.LayoutOrder
	hLayout.Padding = UDim.new(0, 6)
	hLayout.Parent = header

	_headerBrandLbl =
		makeLabel(header, "ПУЛЬТ  /  66", UDim2.fromOffset(102, 32), 15, C_AMBER, FONT_HEAD)
	_headerBrandLbl.LayoutOrder = 1
	_headerStageLbl = makeLabel(
		header,
		"Лобби",
		UDim2.new(0.50, -264, 0, 32),
		14,
		C_CREAM,
		FONT_HEAD,
		nil,
		true
	)
	_headerStageLbl.LayoutOrder = 2
	_headerTimerLbl = makeLabel(header, "00:00", UDim2.fromOffset(62, 32), 19, C_GREEN, FONT_MONO)
	_headerTimerLbl.LayoutOrder = 3
	_headerVoiceLbl =
		makeLabel(header, "Эфир тих", UDim2.new(0.50, -300, 0, 32), 12, C_MUTED, FONT_BODY)
	_headerVoiceLbl.TextTruncate = Enum.TextTruncate.AtEnd
	_headerVoiceLbl.LayoutOrder = 4
	_headerAudioBtn = makeButton(
		header,
		"🔊 Звук",
		UDim2.fromOffset(82, 30),
		C_CARD,
		C_CREAM,
		11,
		cycleHostAudioMode
	)
	_headerAudioBtn.LayoutOrder = 5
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
	_headerPauseBtn.LayoutOrder = 6
	_headerMuteBtn = makeButton(
		header,
		"СТОП",
		UDim2.fromOffset(66, 30),
		C_RED_DARK,
		C_CREAM,
		10,
		function()
			sendCmd("V_MUTE")
		end
	)
	_headerMuteBtn.LayoutOrder = 7
	_headerCloseBtn = makeButton(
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
	_headerCloseBtn.LayoutOrder = 8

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

	-- In-place Active Voice Banner (never destroys scrolling DOM)
	local avBar = Instance.new("Frame")
	avBar.Name = "ActiveVoiceBanner"
	avBar.Size = UDim2.new(1, -16, 0, 38)
	avBar.Position = UDim2.fromOffset(8, 54)
	avBar.BackgroundColor3 = Color3.fromRGB(30, 48, 66)
	avBar.BorderSizePixel = 0
	avBar.Visible = false
	avBar.Parent = panel
	addCorner(avBar, 6)
	addStroke(avBar, C_BLUE, 1)
	_activeVoiceBanner = avBar
	_activeVoiceLbl = makeLabel(
		avBar,
		"",
		UDim2.new(1, -96, 1, 0),
		11,
		C_CREAM,
		FONT_BODY,
		Enum.TextXAlignment.Left,
		true
	)
	_activeVoiceLbl.Position = UDim2.fromOffset(8, 0)
	local avStop = makeButton(
		avBar,
		"СТОП",
		UDim2.fromOffset(76, 30),
		C_RED_DARK,
		C_CREAM,
		11,
		function()
			sendCmd("V_MUTE")
		end
	)
	avStop.Position = UDim2.new(1, -82, 0.5, -15)

	-- Left Sidebar (PC 9 sections)
	local sidebar = Instance.new("Frame")
	sidebar.Name = "DesktopSidebar"
	sidebar.Size = UDim2.new(0, 178, 1, -64)
	sidebar.Position = UDim2.fromOffset(8, 56)
	sidebar.BackgroundColor3 = C_PANEL
	sidebar.BorderSizePixel = 0
	sidebar.Parent = panel
	addCorner(sidebar, 6)
	addPadding(sidebar, 6, 6)
	local sbLayout = Instance.new("UIListLayout")
	sbLayout.Padding = UDim.new(0, 4)
	sbLayout.SortOrder = Enum.SortOrder.LayoutOrder
	sbLayout.Parent = sidebar
	_sidebar = sidebar

	for _, sec in ipairs(PultConfig.Sections) do
		local btn = makeButton(
			sidebar,
			(string.gsub(sec.Title, "^%d+%.%s*", "")),
			UDim2.new(1, 0, 1 / 9, -4),
			if sec.Id == _activeSection then C_AMBER_DIM else C_PANEL,
			if sec.Id == _activeSection then C_CREAM else C_MUTED,
			11,
			function()
				_activeSection = sec.Id
				_lastRenderedSig = ""
				syncTabVisuals()
				rebuildContent()
			end
		)
		btn.TextXAlignment = Enum.TextXAlignment.Left
		local cap = Instance.new("UISizeConstraint")
		cap.MaxSize = Vector2.new(240, 48)
		cap.Parent = btn
		btn.LayoutOrder = sec.Order
		decorateTab(btn, sec.Id, false)
		_sidebarButtons[sec.Id] = btn
	end

	-- Mobile "More" Sub-Tab Bar (3x2 grid fits all 6 sub-tabs cleanly without horizontal scroll)
	local moreBar = Instance.new("Frame")
	moreBar.Name = "MoreSubTabs"
	moreBar.Size = UDim2.new(1, -16, 0, 82)
	moreBar.Position = UDim2.fromOffset(8, 56)
	moreBar.BackgroundColor3 = C_PANEL
	moreBar.BorderSizePixel = 0
	moreBar.Visible = false
	moreBar.Parent = panel
	addCorner(moreBar, 6)
	addPadding(moreBar, 4, 4)
	local mbGrid = Instance.new("UIGridLayout")
	mbGrid.CellSize = UDim2.new(1 / 3, -4, 0, 35)
	mbGrid.CellPadding = UDim2.fromOffset(4, 4)
	mbGrid.SortOrder = Enum.SortOrder.LayoutOrder
	mbGrid.Parent = moreBar
	_moreSubBar = moreBar

	for idx, sub in ipairs(MORE_SUBTABS) do
		local btn = makeButton(
			moreBar,
			sub.Label,
			UDim2.fromScale(1, 1),
			if sub.Id == _moreSubSection then C_AMBER_DIM else C_CARD,
			if sub.Id == _moreSubSection then C_CREAM else C_MUTED,
			12,
			function()
				_moreSubSection = sub.Id
				_lastRenderedSig = ""
				syncTabVisuals()
				rebuildContent()
			end
		)
		btn.LayoutOrder = idx
		_moreSubButtons[sub.Id] = btn
	end

	-- Scrolling Content
	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "ContentScroll"
	scroll.Size = UDim2.new(1, -202, 1, -64)
	scroll.Position = UDim2.fromOffset(194, 56)
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.CanvasSize = UDim2.fromOffset(0, 0)
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.ScrollBarThickness = 3
	scroll.ScrollBarImageColor3 = C_AMBER
	scroll.ScrollingDirection = Enum.ScrollingDirection.Y
	scroll.Parent = panel
	_contentScroll = scroll

	-- Track active touch scrolling so background refreshes don't fight the finger
	_trove:Connect(scroll.InputBegan, function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.Touch then
			_activeScrollTouch = input
		end
	end)
	_trove:Connect(UserInputService.TouchMoved, function(input: InputObject)
		if _activeScrollTouch ~= nil and input == _activeScrollTouch then
			_isTouchScrolling = true
		end
	end)
	_trove:Connect(UserInputService.InputEnded, function(input: InputObject)
		if _activeScrollTouch ~= nil and input == _activeScrollTouch then
			_activeScrollTouch = nil
			task.delay(0.15, function()
				if _activeScrollTouch == nil then
					_isTouchScrolling = false
				end
			end)
		end
	end)

	-- Mobile Fixed 5-Tab Bottom Bar
	local botBar = Instance.new("Frame")
	botBar.Name = "MobileBottomTabs"
	botBar.Size = UDim2.new(1, -8, 0, 62)
	botBar.Position = UDim2.new(0.5, 0, 1, -4)
	botBar.AnchorPoint = Vector2.new(0.5, 1)
	botBar.BackgroundColor3 = C_PANEL
	botBar.BorderSizePixel = 0
	botBar.Active = true
	botBar.Visible = false
	botBar.Parent = panel
	addCorner(botBar, 8)
	addStroke(botBar, C_BORDER, 1)
	addPadding(botBar, 4, 4)
	_bottomTabBar = botBar

	local btGrid = Instance.new("UIGridLayout")
	btGrid.CellSize = UDim2.new(0.2, -2, 1, 0)
	btGrid.CellPadding = UDim2.fromOffset(2, 0)
	btGrid.SortOrder = Enum.SortOrder.LayoutOrder
	btGrid.Parent = botBar

	for idx, tab in ipairs(MOBILE_TABS) do
		local btn = makeButton(
			botBar,
			tab.Label,
			UDim2.fromScale(1, 1),
			if tab.Id == _activeSection then C_AMBER_DIM else C_PANEL,
			if tab.Id == _activeSection then C_CREAM else C_MUTED,
			12,
			function()
				_activeSection = tab.Id
				_lastRenderedSig = ""
				syncTabVisuals()
				rebuildContent()
			end
		)
		btn.LayoutOrder = idx
		decorateTab(btn, tab.Id, true)
		_bottomTabButtons[tab.Id] = btn
	end

	-- Admin-only Confirm Modal
	local conf = Instance.new("Frame")
	conf.Name = "ConfirmOverlay"
	conf.Size = UDim2.fromScale(1, 1)
	conf.BackgroundColor3 = Color3.new(0, 0, 0)
	conf.BackgroundTransparency = 0.45
	conf.Active = true
	conf.Visible = false
	conf.ZIndex = 20
	conf.Parent = panel
	_confirmOverlay = conf

	local cBox = Instance.new("Frame")
	cBox.Size = UDim2.new(0.88, 0, 0, 185)
	cBox.Position = UDim2.fromScale(0.5, 0.5)
	cBox.AnchorPoint = Vector2.new(0.5, 0.5)
	cBox.BackgroundColor3 = C_PANEL
	cBox.Parent = conf
	addCorner(cBox, 8)
	addStroke(cBox, C_RED, 2)
	addPadding(cBox, 14, 14)
	local cSize = Instance.new("UISizeConstraint")
	cSize.MaxSize = Vector2.new(380, 210)
	cSize.Parent = cBox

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
		UDim2.new(1, 0, 0, 74),
		13,
		C_CREAM,
		FONT_BODY,
		Enum.TextXAlignment.Left,
		true
	)
	_confirmDescLbl.Position = UDim2.fromOffset(0, 30)

	local cRow = makeResponsiveGrid(cBox, 2, 44)
	cRow.Position = UDim2.new(0, 0, 1, -44)
	makeButton(
		cRow,
		"ПОДТВЕРДИТЬ",
		UDim2.fromScale(1, 1),
		C_RED_DARK,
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
	makeButton(cRow, "ОТМЕНА", UDim2.fromScale(1, 1), C_CARD, C_CREAM, 12, function()
		conf.Visible = false
		_confirmCallback = nil
	end)

	bindViewportListener()
	_trove:Connect(Workspace:GetPropertyChangedSignal("CurrentCamera"), function()
		bindViewportListener()
		applyLayout()
	end)

	applyLayout()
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
	_soundCheckOverlay = sg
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
	local sfxGroup = SoundService:FindFirstChild("SFX")
	if sfxGroup ~= nil and sfxGroup:IsA("SoundGroup") then
		snd.SoundGroup = sfxGroup
	end
	snd.Parent = SoundService
	snd:Play()
	task.delay(6, function()
		if snd.Parent ~= nil then
			snd:Destroy()
		end
	end)
end

-- Client UI helpers (only active when admin UI is built)
function PultController.SetExpanded(expanded: boolean)
	if not _built then
		return
	end
	setExpanded(expanded)
	if expanded then
		_lastRenderedSig = ""
		rebuildContent()
	end
end

function PultController.SelectSection(sectionId: string, moreSubId: string?)
	if not _built then
		return
	end
	if
		isMobileLayout()
		and (
			sectionId == "Audio"
			or sectionId == "Crew"
			or sectionId == "Balance"
			or sectionId == "Emergency"
			or sectionId == "Finale"
			or sectionId == "Rehearsal"
		)
	then
		_activeSection = "More"
		_moreSubSection = sectionId
	else
		_activeSection = sectionId
		if moreSubId ~= nil then
			_moreSubSection = moreSubId
		end
	end
	_lastRenderedSig = ""
	syncTabVisuals()
	if _expanded then
		rebuildContent()
	end
end

function PultController.EnterFreeCam()
	if not _built then
		return
	end
	enterFreeCam()
	if isMobileLayout() then
		setExpanded(false)
	end
end

function PultController.ExitObservation()
	if not _built then
		return
	end
	clearObservation()
end

function PultController.GetLayoutMode(): string
	return _layoutMode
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
			syncHunter(data)
			updateHeaders(data)
			if
				_expanded
				and not _isTouchScrolling
				and os.clock() - _lastContentRebuild >= 0.45
				and UserInputService:GetFocusedTextBox() == nil
			then
				local sig = buildDirtySignature(data)
				if sig ~= _lastRenderedSig then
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
				_lastRenderedSig = ""
				rebuildContent()
			end
			return
		end
		if gp then
			return
		end
		if hunt.id ~= 0 and input.KeyCode == Enum.KeyCode.R then
			hunt.press()
			return
		end
		if input.KeyCode == Enum.KeyCode.P then
			setExpanded(not _expanded)
			if _expanded then
				_lastRenderedSig = ""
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
			if hunt.id ~= 0 then
				hunt.zoom = math.clamp(hunt.zoom - input.Position.Z * 0.1, 0.55, 1.4)
			else
				_freeCamSpeed = math.clamp(_freeCamSpeed + input.Position.Z * 6, 10, 140)
			end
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
			local speedMult = 1.0
			local move = Vector3.zero

			if _touchRig ~= nil and _touchRig.IsVisible() then
				local lookDelta = _touchRig.ConsumeLookDelta()
				if lookDelta.Magnitude > 0 then
					_freeCamYaw -= lookDelta.X * 0.0055
					_freeCamPitch = math.clamp(_freeCamPitch - lookDelta.Y * 0.0055, -1.45, 1.45)
				end
				move += _touchRig.GetMoveVector()
				speedMult = _touchRig.GetSpeedMultiplier()
				cam.FieldOfView = _touchRig.GetFov()
			end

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
			local rot = CFrame.Angles(0, _freeCamYaw, 0) * CFrame.Angles(_freeCamPitch, 0, 0)
			if hunt.id ~= 0 then
				driveCamera(cam, move, rot)
				return
			end
			if move.Magnitude > 0 then
				local clampedMove = if move.Magnitude > 1 then move.Unit else move
				_freeCamPos += rot:VectorToWorldSpace(clampedMove) * _freeCamSpeed * speedMult * boost * dt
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
	endHunt()
	PlayerAnimController.SetLocalPreviewClip(nil)
	_previewAnimLabel = "Выкл"
	if _rootPanel ~= nil then
		InputController.SyncModal(_rootPanel, false)
	end
	if _touchRig ~= nil then
		_touchRig.Destroy()
		_touchRig = nil
	end
	_camConnTrove:Clean()
	_compactPlayersTrove:Clean()
	_contentTrove:Clean()
	_trove:Clean()
	if _gui ~= nil then
		_gui:Destroy()
		_gui = nil
	end
end

return PultController
