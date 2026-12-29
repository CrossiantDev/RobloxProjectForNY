--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local ImageFriendArt = require(ReplicatedStorage.Shared.Util.ImageFriendArt)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local SafeWait = require(ReplicatedStorage.Shared.Util.SafeWait)
local Trove = require(ReplicatedStorage.Packages.Trove)

local AudioController = require(script.Parent.AudioController)
local Field = require(script.Parent.Parent.Util.DangerHud).Palette

local CabinMinigameController = {}

local PALETTE = {
	Glass = Field.Glass,
	GlassRaised = Field.GlassRaised,
	Etch = Field.Etch,
	PaleText = Field.Pale,
	CreamText = Color3.fromRGB(238, 234, 224),
	Ink = Color3.fromRGB(20, 18, 16),
	SovietRed = Color3.fromRGB(168, 42, 36),
	RedDark = Color3.fromRGB(98, 28, 26),
	PineGreen = Color3.fromRGB(48, 114, 72),
	Amber = Color3.fromRGB(218, 146, 46),
	AmberDark = Color3.fromRGB(112, 68, 26),
	IceBlue = Color3.fromRGB(76, 152, 206),
	IceDark = Color3.fromRGB(30, 56, 82),
}

local _trove = Trove.new()
local _initialized = false

local _gui: ScreenGui? = nil
local _panel: Frame? = nil
local _timerLabel: TextLabel? = nil
local _radioStatusLabel: TextLabel? = nil
local _coldBanner: TextLabel? = nil
local _catBanner: TextLabel? = nil
local _friendScareGui: ScreenGui? = nil
local _friendFace: Frame? = nil
local _friendScareUntil = 0
local _heatTrack: Frame? = nil
local _heatFill: Frame? = nil
local _heatLabel: TextLabel? = nil
local _woodLabel: TextLabel? = nil
local _windowsGrid: UIGridLayout? = nil
local _windowBadges: { TextLabel } = {}
local _noticeLabel: TextLabel? = nil
local _noticeStroke: UIStroke? = nil
local _noticeSeq = 0

local _isActive = false
local _isDead = false
local _aliveUserIds: { number } = {}
local _spectateIndex = 1
local _spectateReadyAt = 0
local _spectateTimerSeq = 0
local _spectateBar: Frame? = nil
local _spectateLabel: TextLabel? = nil

local function addCorner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function addStroke(parent: Instance, color: Color3, thickness: number): UIStroke
	local s = Instance.new("UIStroke")
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Color = color
	s.Thickness = thickness
	s.Parent = parent
	return s
end

local function addTextConstraint(obj: TextLabel, minSize: number, maxSize: number)
	local c = Instance.new("UITextSizeConstraint")
	c.MinTextSize = minSize
	c.MaxTextSize = maxSize
	c.Parent = obj
end

local function showNotice(_text: string, _isAlert: boolean)
	-- Hints are voiced by Dezhurny; keep HUD free of floating text banners.
	_noticeSeq += 1
	if _noticeLabel ~= nil then
		_noticeLabel.Visible = false
	end
end

local function getSpectateTargets(): { { Name: string, Humanoid: Humanoid } }
	local targets: { { Name: string, Humanoid: Humanoid } } = {}
	for _, uid in ipairs(_aliveUserIds) do
		local p = Players:GetPlayerByUserId(uid)
		if
			p ~= nil
			and p ~= Players.LocalPlayer
			and p:GetAttribute("IsSpectatorHost") ~= true
			and p.Character ~= nil
		then
			local hum = p.Character:FindFirstChildOfClass("Humanoid")
			if hum ~= nil then
				table.insert(targets, { Name = p.DisplayName, Humanoid = hum })
			end
		end
	end
	return targets
end

local function updateSpectatorCamera()
	local cam = Workspace.CurrentCamera
	if cam == nil then
		return
	end
	if _isDead and _isActive and os.clock() < _spectateReadyAt then
		-- Let FinisherCamera finish uninterrupted underneath «УВОЛЕН».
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

local function formatSeconds(sec: number): string
	local s = math.max(0, math.floor(sec))
	local m = math.floor(s / 60)
	local rem = s % 60
	return string.format("%02d:%02d", m, rem)
end

local function refreshColdBanner()
	if _coldBanner == nil then
		return
	end
	local lp = Players.LocalPlayer
	local coldActive = lp:GetAttribute("CabinColdActive") == true
	local rate = tonumber(lp:GetAttribute("CabinColdRateMultiplier")) or 1
	_coldBanner.Visible = coldActive
	if coldActive then
		if rate >= 1.5 then
			_coldBanner.Text = string.format("СИЛЬНЫЙ МОРОЗ • x%.1f", rate)
			_coldBanner.BackgroundColor3 = PALETTE.IceBlue
			_coldBanner.TextColor3 = PALETTE.Ink
		else
			_coldBanner.Text = "МОРОЗ • ВЕРНИСЬ К ПЕЧИ"
			_coldBanner.BackgroundColor3 = PALETTE.IceDark
			_coldBanner.TextColor3 = PALETTE.CreamText
		end
	end
end

local function buildGui(playerGui: PlayerGui)
	local existing = playerGui:FindFirstChild("CabinDefenseUI")
	if existing ~= nil then
		existing:Destroy()
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "CabinDefenseUI"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 6
	gui.Parent = playerGui
	_trove:Add(gui)
	_gui = gui

	local panel = Instance.new("Frame")
	panel.Name = "DefensePanel"
	panel.Visible = false
	panel.Position = UDim2.fromScale(0.015, 0.21)
	panel.Size = UDim2.fromScale(0.27, 0)
	panel.BackgroundColor3 = PALETTE.Glass
	panel.BackgroundTransparency = 0.14
	panel.BorderSizePixel = 0
	panel.AutomaticSize = Enum.AutomaticSize.Y
	panel.Parent = gui
	addCorner(panel, 4)
	addStroke(panel, PALETTE.Etch, 1.2)
	_panel = panel

	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0.04, 0)
	pad.PaddingRight = UDim.new(0.04, 0)
	pad.PaddingTop = UDim.new(0, 6)
	pad.PaddingBottom = UDim.new(0, 6)
	pad.Parent = panel

	local list = Instance.new("UIListLayout")
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.FillDirection = Enum.FillDirection.Vertical
	list.HorizontalAlignment = Enum.HorizontalAlignment.Center
	list.Padding = UDim.new(0, 5)
	list.Parent = panel

	local header = Instance.new("TextLabel")
	header.Name = "TimerLabel"
	header.LayoutOrder = 1
	header.Size = UDim2.new(1, 0, 0, 28)
	header.BackgroundColor3 = PALETTE.GlassRaised
	header.Font = Enum.Font.Code
	header.TextScaled = true
	header.TextColor3 = PALETTE.Amber
	header.Text = "ПОСТ 66 • 02:00"
	header.Parent = panel
	addCorner(header, 3)
	addStroke(header, PALETTE.Etch, 1)
	addTextConstraint(header, 11, 18)
	_timerLabel = header

	local radioLbl = Instance.new("TextLabel")
	radioLbl.Name = "RadioStatusLabel"
	radioLbl.LayoutOrder = 2
	radioLbl.Visible = false
	radioLbl.Size = UDim2.new(1, 0, 0, 22)
	radioLbl.BackgroundColor3 = PALETTE.SovietRed
	radioLbl.Font = Enum.Font.GothamBold
	radioLbl.TextScaled = true
	radioLbl.TextColor3 = PALETTE.CreamText
	radioLbl.Text = "РАЦИЯ (2 ЭТ.) СЛОМАНА • x0.2"
	radioLbl.Parent = panel
	addCorner(radioLbl, 3)
	addTextConstraint(radioLbl, 9, 13)
	_radioStatusLabel = radioLbl

	local coldLbl = Instance.new("TextLabel")
	coldLbl.Name = "ColdBanner"
	coldLbl.LayoutOrder = 3
	coldLbl.Visible = false
	coldLbl.Size = UDim2.new(1, 0, 0, 20)
	coldLbl.BackgroundColor3 = PALETTE.IceDark
	coldLbl.Font = Enum.Font.GothamBold
	coldLbl.TextScaled = true
	coldLbl.TextColor3 = PALETTE.CreamText
	coldLbl.Text = "МОРОЗ • ВЕРНИСЬ К ПЕЧИ"
	coldLbl.Parent = panel
	addCorner(coldLbl, 3)
	addStroke(coldLbl, PALETTE.IceBlue, 1)
	addTextConstraint(coldLbl, 9, 13)
	_coldBanner = coldLbl

	local heatTrack = Instance.new("Frame")
	heatTrack.Name = "HeatTrack"
	heatTrack.LayoutOrder = 4
	heatTrack.Size = UDim2.new(1, 0, 0, 24)
	heatTrack.BackgroundColor3 = PALETTE.GlassRaised
	heatTrack.BorderSizePixel = 0
	heatTrack.ClipsDescendants = true
	heatTrack.Parent = panel
	addCorner(heatTrack, 4)
	addStroke(heatTrack, PALETTE.Etch, 1)
	_heatTrack = heatTrack

	local heatFill = Instance.new("Frame")
	heatFill.Name = "HeatFill"
	heatFill.Size = UDim2.fromScale(0.75, 1)
	heatFill.BackgroundColor3 = PALETTE.Amber
	heatFill.BorderSizePixel = 0
	heatFill.Parent = heatTrack
	addCorner(heatFill, 4)
	_heatFill = heatFill

	local heatLbl = Instance.new("TextLabel")
	heatLbl.Name = "HeatLabel"
	heatLbl.Size = UDim2.fromScale(1, 1)
	heatLbl.BackgroundTransparency = 1
	heatLbl.Font = Enum.Font.GothamBold
	heatLbl.TextScaled = true
	heatLbl.TextColor3 = PALETTE.CreamText
	heatLbl.Text = "ПЕЧЬ: 60%"
	heatLbl.Parent = heatTrack
	addTextConstraint(heatLbl, 10, 14)
	_heatLabel = heatLbl

	local winRow = Instance.new("Frame")
	winRow.Name = "WindowsRow"
	winRow.LayoutOrder = 5
	winRow.Size = UDim2.new(1, 0, 0, 56)
	winRow.BackgroundTransparency = 1
	winRow.Parent = panel

	local grid = Instance.new("UIGridLayout")
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.FillDirection = Enum.FillDirection.Horizontal
	grid.HorizontalAlignment = Enum.HorizontalAlignment.Center
	grid.VerticalAlignment = Enum.VerticalAlignment.Center
	grid.CellSize = UDim2.fromScale(0.31, 0.45)
	grid.CellPadding = UDim2.fromScale(0.03, 0.08)
	grid.Parent = winRow
	_windowsGrid = grid

	table.clear(_windowBadges)
	for i = 1, 6 do
		local badge = Instance.new("TextLabel")
		badge.Name = "Win_" .. i
		badge.LayoutOrder = i
		badge.Visible = false
		badge.BackgroundColor3 = PALETTE.PineGreen
		badge.Font = Enum.Font.Code
		badge.TextScaled = true
		badge.TextColor3 = PALETTE.CreamText
		badge.Text = "О" .. i
		badge.Parent = winRow
		addCorner(badge, 4)
		addStroke(badge, PALETTE.Etch, 1)
		addTextConstraint(badge, 10, 14)
		table.insert(_windowBadges, badge)
	end

	local woodLbl = Instance.new("TextLabel")
	woodLbl.Name = "WoodLabel"
	woodLbl.LayoutOrder = 6
	woodLbl.Size = UDim2.new(1, 0, 0, 24)
	woodLbl.BackgroundColor3 = PALETTE.GlassRaised
	woodLbl.Font = Enum.Font.GothamBold
	woodLbl.TextScaled = true
	woodLbl.TextColor3 = PALETTE.PaleText
	woodLbl.Text = "Запас бревен: 0"
	woodLbl.Parent = panel
	addCorner(woodLbl, 3)
	addStroke(woodLbl, PALETTE.Etch, 1)
	addTextConstraint(woodLbl, 9, 14)
	_woodLabel = woodLbl

	local catLbl = Instance.new("TextLabel")
	catLbl.Name = "CatBanner"
	catLbl.LayoutOrder = 7
	catLbl.Visible = false
	catLbl.Size = UDim2.new(1, 0, 0, 22)
	catLbl.BackgroundColor3 = PALETTE.AmberDark
	catLbl.Font = Enum.Font.GothamBold
	catLbl.TextScaled = true
	catLbl.TextColor3 = PALETTE.CreamText
	catLbl.Text = "КОТ ГОЛОДЕН • 50%"
	catLbl.Parent = panel
	addCorner(catLbl, 3)
	addStroke(catLbl, PALETTE.Amber, 1)
	addTextConstraint(catLbl, 9, 13)
	_catBanner = catLbl

	local oldScare = playerGui:FindFirstChild("CabinFriendScareUI")
	if oldScare ~= nil then
		oldScare:Destroy()
	end
	local scareGui = Instance.new("ScreenGui")
	scareGui.Name = "CabinFriendScareUI"
	scareGui.ResetOnSpawn = false
	scareGui.ScreenInsets = Enum.ScreenInsets.None
	scareGui.IgnoreGuiInset = true
	scareGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	scareGui.DisplayOrder = 80
	scareGui.Enabled = false
	scareGui.Parent = playerGui
	_trove:Add(scareGui)
	_friendScareGui = scareGui

	local scareBg = Instance.new("Frame")
	scareBg.Name = "Backdrop"
	scareBg.Size = UDim2.fromScale(1, 1)
	scareBg.BackgroundColor3 = Color3.new(0, 0, 0)
	scareBg.BackgroundTransparency = 0
	scareBg.BorderSizePixel = 0
	scareBg.ZIndex = 1
	scareBg.Parent = scareGui

	local face = ImageFriendArt.Build(scareBg, 2, false)
	face.Size = UDim2.fromScale(0.78, 0.78)
	_friendFace = face

	local notice = Instance.new("TextLabel")
	notice.Name = "CabinNotice"
	notice.Visible = false
	notice.AnchorPoint = Vector2.new(0.5, 1)
	notice.Position = UDim2.fromScale(0.5, 0.94)
	notice.Size = UDim2.fromScale(0.48, 0.06)
	notice.BackgroundColor3 = PALETTE.Glass
	notice.BackgroundTransparency = 0.08
	notice.Font = Enum.Font.GothamBold
	notice.TextScaled = true
	notice.TextColor3 = PALETTE.CreamText
	notice.Text = ""
	notice.Parent = gui
	addCorner(notice, 6)
	_noticeStroke = addStroke(notice, PALETTE.Amber, 1.5)
	addTextConstraint(notice, 11, 18)
	_noticeLabel = notice

	local specBar = Instance.new("Frame")
	specBar.Name = "SpectateBar"
	specBar.Visible = false
	specBar.AnchorPoint = Vector2.new(0.5, 1)
	specBar.Position = UDim2.fromScale(0.5, 0.94)
	specBar.Size = UDim2.fromScale(0.54, 0.08)
	specBar.BackgroundColor3 = PALETTE.Glass
	specBar.BackgroundTransparency = 0.08
	specBar.BorderSizePixel = 0
	specBar.Parent = gui
	addCorner(specBar, 6)
	addStroke(specBar, PALETTE.SovietRed, 1.5)
	_spectateBar = specBar

	local specLbl = Instance.new("TextLabel")
	specLbl.Name = "SpectateLabel"
	specLbl.Position = UDim2.fromScale(0.03, 0.1)
	specLbl.Size = UDim2.fromScale(0.68, 0.8)
	specLbl.BackgroundTransparency = 1
	specLbl.Font = Enum.Font.GothamBold
	specLbl.TextScaled = true
	specLbl.TextColor3 = PALETTE.CreamText
	specLbl.TextXAlignment = Enum.TextXAlignment.Left
	specLbl.Text = "ВЫ ПОГИБЛИ • НАБЛЮДЕНИЕ"
	specLbl.Parent = specBar
	addTextConstraint(specLbl, 10, 16)
	_spectateLabel = specLbl

	local nextBtn = Instance.new("TextButton")
	nextBtn.Name = "NextTargetBtn"
	nextBtn.Position = UDim2.fromScale(0.73, 0.14)
	nextBtn.Size = UDim2.fromScale(0.24, 0.72)
	nextBtn.BackgroundColor3 = PALETTE.GlassRaised
	nextBtn.Font = Enum.Font.GothamBold
	nextBtn.TextScaled = true
	nextBtn.TextColor3 = PALETTE.Amber
	nextBtn.Text = "СЛЕДУЮЩИЙ"
	nextBtn.Parent = specBar
	addCorner(nextBtn, 4)
	addStroke(nextBtn, PALETTE.Amber, 1)
	local nbConstraint = Instance.new("UITextSizeConstraint")
	nbConstraint.MinTextSize = 9
	nbConstraint.MaxTextSize = 14
	nbConstraint.Parent = nextBtn
	_trove:Connect(nextBtn.Activated, function()
		local targets = getSpectateTargets()
		if #targets > 0 then
			_spectateIndex = (_spectateIndex % #targets) + 1
			updateSpectatorCamera()
		end
	end)
end

local function applyState(data: { [string]: any })
	local isActive = data.Active == true
	if _panel ~= nil then
		_panel.Visible = isActive
	end

	if typeof(data.Notice) == "string" and data.Notice ~= "" then
		local alert = data.Result == "Defeat"
			or string.find(data.Notice, "погасла") ~= nil
			or string.find(data.Notice, "ПОГАСЛА") ~= nil
			or string.find(data.Notice, "обморожение") ~= nil
		showNotice(data.Notice, alert)
	end

	if data.Result == "Victory" then
		AudioController.PlaySfx("Victory")
	elseif data.Result == "Defeat" then
		AudioController.PlaySfx("Defeat")
	end

	if data.FriendScare == true and _friendScareGui ~= nil then
		_friendScareUntil = os.clock() + 1.2
		_friendScareGui.Enabled = true
		if data.RemainingSeconds == nil then
			return
		end
	end

	if not isActive then
		_isActive = false
		_isDead = false
		_spectateReadyAt = 0
		_spectateTimerSeq += 1
		table.clear(_aliveUserIds)
		updateSpectatorCamera()
		if _spectateBar ~= nil then
			_spectateBar.Visible = false
		end
		if _coldBanner ~= nil then
			_coldBanner.Visible = false
		end
		if _catBanner ~= nil then
			_catBanner.Visible = false
		end
		return
	end

	_isActive = true
	local wasDead = _isDead
	_isDead = data.IsDead == true
	if typeof(data.AliveUserIds) == "table" then
		_aliveUserIds = data.AliveUserIds :: { number }
	end
	if _isDead and not wasDead then
		_spectateReadyAt = os.clock() + 1.4
		_spectateTimerSeq += 1
		local seq = _spectateTimerSeq
		task.delay(1.45, function()
			if _spectateTimerSeq == seq and _isDead and _isActive then
				updateSpectatorCamera()
				if _spectateBar ~= nil then
					_spectateBar.Visible = true
				end
			end
		end)
	elseif not _isDead then
		_spectateReadyAt = 0
		_spectateTimerSeq += 1
	end
	updateSpectatorCamera()
	if _spectateBar ~= nil then
		_spectateBar.Visible = _isDead and os.clock() >= _spectateReadyAt
	end

	refreshColdBanner()

	local rem = if typeof(data.RemainingSeconds) == "number" then data.RemainingSeconds else 0
	local radioOnline = data.RadioOnline ~= false
	local timerSlowed = data.TimerSlowed == true
	local furnaceOut = data.FurnaceOut == true
		or (typeof(data.FurnaceHeat) == "number" and data.FurnaceHeat <= 0)
	if _timerLabel ~= nil then
		local suffix = if not radioOnline then " [x0.2]" elseif furnaceOut then " [x0.5]" else ""
		_timerLabel.Text = string.format("ПОСТ 66 • %s%s", formatSeconds(rem), suffix)
		_timerLabel.BackgroundColor3 = if timerSlowed
			then PALETTE.AmberDark
			else PALETTE.GlassRaised
	end
	if _radioStatusLabel ~= nil then
		_radioStatusLabel.Visible = not radioOnline
	end

	local heat = if typeof(data.FurnaceHeat) == "number"
		then math.clamp(data.FurnaceHeat, 0, 100)
		else 0
	if _heatTrack ~= nil then
		_heatTrack.BackgroundColor3 = if furnaceOut then PALETTE.RedDark else PALETTE.GlassRaised
	end
	if _heatFill ~= nil then
		_heatFill.Size = UDim2.fromScale(heat / 100, 1)
		_heatFill.BackgroundColor3 = if furnaceOut
			then PALETTE.SovietRed
			elseif heat <= 20 then PALETTE.IceBlue
			else PALETTE.Amber
	end
	if _heatLabel ~= nil then
		_heatLabel.Text = if furnaceOut
			then "ПЕЧЬ ПОГАСЛА • 0%"
			else string.format("ПЕЧЬ: %d%%", heat)
	end

	local carrying = data.CarryingWood == true
	local carryingDry = data.CarryingDryWood == true
	local indoorLeft = if typeof(data.IndoorWoodLeft) == "number" then data.IndoorWoodLeft else 0
	if _woodLabel ~= nil then
		if carryingDry then
			_woodLabel.Text = "Сухое бревно (+40%)"
			_woodLabel.BackgroundColor3 = PALETTE.Amber
			_woodLabel.TextColor3 = PALETTE.Ink
		elseif carrying then
			_woodLabel.Text = "Бревно на спине"
			_woodLabel.BackgroundColor3 = PALETTE.Amber
			_woodLabel.TextColor3 = PALETTE.Ink
		else
			_woodLabel.Text = string.format("Запас бревен: %d", indoorLeft)
			_woodLabel.BackgroundColor3 = PALETTE.GlassRaised
			_woodLabel.TextColor3 = PALETTE.PaleText
		end
	end

	if _catBanner ~= nil then
		local catActive = data.CatActive == true
		local catTransformed = data.CatTransformed == true
		local carryingFood = data.CarryingCatFood == true
		local catHunger = if typeof(data.CatHunger) == "number" then data.CatHunger else 100
		if not catActive or (not catTransformed and not carryingFood and catHunger > 60) then
			_catBanner.Visible = false
		elseif catTransformed then
			_catBanner.Visible = true
			_catBanner.Text = "IMAGE_FRIEND ВЫРВАЛСЯ!"
			_catBanner.BackgroundColor3 = PALETTE.SovietRed
			_catBanner.TextColor3 = PALETTE.CreamText
		elseif carryingFood then
			_catBanner.Visible = true
			_catBanner.Text = "КОРМ В РУКАХ • К КОТУ (1 ЭТ.)"
			_catBanner.BackgroundColor3 = PALETTE.Amber
			_catBanner.TextColor3 = PALETTE.Ink
		elseif catHunger <= 25 then
			_catBanner.Visible = true
			_catBanner.Text = string.format("КОТ В ЯРОСТИ! • %d%%", catHunger)
			_catBanner.BackgroundColor3 = PALETTE.SovietRed
			_catBanner.TextColor3 = PALETTE.CreamText
		else
			_catBanner.Visible = true
			_catBanner.Text = string.format("КОТ ГОЛОДЕН • %d%%", catHunger)
			_catBanner.BackgroundColor3 = PALETTE.AmberDark
			_catBanner.TextColor3 = PALETTE.CreamText
		end
	end

	if typeof(data.Windows) == "table" then
		local winList = data.Windows :: { { Index: number, Boards: number } }
		if _windowsGrid ~= nil then
			local singleRow = #winList <= 3
			_windowsGrid.CellSize = if singleRow
				then UDim2.fromScale(0.31, 0.80)
				else UDim2.fromScale(0.31, 0.45)
		end
		for _, badge in ipairs(_windowBadges) do
			badge.Visible = false
		end
		for idx, win in ipairs(winList) do
			local badge = _windowBadges[idx]
			if badge ~= nil then
				badge.Visible = true
				local boards = win.Boards or 0
				badge.Text = string.format("О%d:%d", win.Index, boards)
				if boards <= 0 then
					badge.BackgroundColor3 = PALETTE.SovietRed
				elseif boards < 3 then
					badge.BackgroundColor3 = PALETTE.Amber
				else
					badge.BackgroundColor3 = PALETTE.PineGreen
				end
			end
		end
	end
end

function CabinMinigameController.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function CabinMinigameController.Start()
	local localPlayer = Players.LocalPlayer
	local playerGui = SafeWait.WaitForChildWarn(localPlayer, "PlayerGui")
	if playerGui == nil or not playerGui:IsA("PlayerGui") then
		return
	end

	buildGui(playerGui)

	_trove:Connect(localPlayer:GetAttributeChangedSignal("CabinColdActive"), refreshColdBanner)
	_trove:Connect(
		localPlayer:GetAttributeChangedSignal("CabinColdRateMultiplier"),
		refreshColdBanner
	)

	_trove:Connect(RunService.RenderStepped, function()
		if _friendScareGui == nil or not _friendScareGui.Enabled then
			return
		end
		local left = _friendScareUntil - os.clock()
		if left <= 0 then
			_friendScareGui.Enabled = false
			return
		end
		if _friendFace ~= nil then
			local progress = 1 - math.clamp(left / 1.2, 0, 1)
			local zoom = 0.65 + 0.35 * math.min(1, progress * 3.5)
			local jx = (math.random() - 0.5) * 0.055
			local jy = (math.random() - 0.5) * 0.055
			_friendFace.Size = UDim2.fromScale(zoom, zoom)
			_friendFace.Position = UDim2.fromScale(0.5 + jx, 0.5 + jy)
		end
	end)

	local evt = RemoteNames.GetEvent(RemoteNames.Events.CabinStateChanged)
	if evt ~= nil then
		_trove:Connect(evt.OnClientEvent, function(payload: unknown)
			if typeof(payload) == "table" then
				applyState(payload :: { [string]: any })
			end
		end)
	end
end

function CabinMinigameController.Destroy()
	_trove:Clean()
end

return CabinMinigameController
