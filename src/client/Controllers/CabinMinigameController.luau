--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local SafeWait = require(ReplicatedStorage.Shared.Util.SafeWait)
local Trove = require(ReplicatedStorage.Packages.Trove)

local AudioController = require(script.Parent.AudioController)

local CabinMinigameController = {}

local PALETTE = {
	Paper = Color3.fromRGB(237, 228, 205),
	DarkWood = Color3.fromRGB(46, 34, 26),
	PanelBg = Color3.fromRGB(28, 24, 21),
	SovietRed = Color3.fromRGB(179, 38, 30),
	PineGreen = Color3.fromRGB(46, 125, 70),
	Amber = Color3.fromRGB(214, 152, 42),
	IceBlue = Color3.fromRGB(82, 165, 220),
	Ink = Color3.fromRGB(28, 22, 18),
	CreamText = Color3.fromRGB(244, 236, 214),
}

local _trove = Trove.new()
local _initialized = false

local _gui: ScreenGui? = nil
local _panel: Frame? = nil
local _timerLabel: TextLabel? = nil
local _radioStatusLabel: TextLabel? = nil
local _heatTrack: Frame? = nil
local _heatTrackDefaultColor: Color3? = nil
local _heatFill: Frame? = nil
local _heatLabel: TextLabel? = nil
local _woodLabel: TextLabel? = nil
local _windowsRow: Frame? = nil
local _windowsGrid: UIGridLayout? = nil
local _windowBadges: { TextLabel } = {}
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

local function addTextConstraint(obj: TextLabel, minSize: number, maxSize: number)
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
	task.delay(3.6, function()
		if _noticeSeq == seq and _noticeLabel ~= nil then
			_noticeLabel.Visible = false
		end
	end)
end

local function formatSeconds(sec: number): string
	local s = math.max(0, math.floor(sec))
	local m = math.floor(s / 60)
	local rem = s % 60
	return string.format("%02d:%02d", m, rem)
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
	panel.Size = UDim2.fromScale(0.28, 0.30)
	panel.BackgroundColor3 = PALETTE.Paper
	panel.BorderSizePixel = 0
	panel.Parent = gui
	addCorner(panel, 10)
	addStroke(panel, PALETTE.DarkWood, 2.5)
	_panel = panel

	local header = Instance.new("TextLabel")
	header.Name = "TimerLabel"
	header.Position = UDim2.fromScale(0.04, 0.04)
	header.Size = UDim2.fromScale(0.92, 0.17)
	header.BackgroundColor3 = PALETTE.DarkWood
	header.Font = Enum.Font.Code
	header.TextScaled = true
	header.TextColor3 = PALETTE.CreamText
	header.Text = "ОБОРОНА • 02:00"
	header.Parent = panel
	addCorner(header, 6)
	addTextConstraint(header, 10, 18)
	_timerLabel = header

	local radioLbl = Instance.new("TextLabel")
	radioLbl.Name = "RadioStatusLabel"
	radioLbl.Visible = false
	radioLbl.Position = UDim2.fromScale(0.04, 0.23)
	radioLbl.Size = UDim2.fromScale(0.92, 0.12)
	radioLbl.BackgroundColor3 = PALETTE.SovietRed
	radioLbl.Font = Enum.Font.GothamBold
	radioLbl.TextScaled = true
	radioLbl.TextColor3 = PALETTE.CreamText
	radioLbl.Text = "РАЦИЯ (2 ЭТ.) СЛОМАНА • x0.2"
	radioLbl.Parent = panel
	addCorner(radioLbl, 5)
	addTextConstraint(radioLbl, 8, 13)
	_radioStatusLabel = radioLbl

	local heatTrack = Instance.new("Frame")
	heatTrack.Name = "HeatTrack"
	heatTrack.Position = UDim2.fromScale(0.04, 0.37)
	heatTrack.Size = UDim2.fromScale(0.92, 0.14)
	_heatTrack = heatTrack
	heatTrack.BackgroundColor3 = Color3.fromRGB(64, 54, 46)
	heatTrack.BorderSizePixel = 0
	heatTrack.Parent = panel
	addCorner(heatTrack, 6)

	local heatFill = Instance.new("Frame")
	heatFill.Name = "HeatFill"
	heatFill.Size = UDim2.fromScale(0.75, 1)
	heatFill.BackgroundColor3 = PALETTE.Amber
	heatFill.BorderSizePixel = 0
	heatFill.Parent = heatTrack
	addCorner(heatFill, 6)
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
	addTextConstraint(heatLbl, 9, 14)
	_heatLabel = heatLbl

	local winRow = Instance.new("Frame")
	winRow.Name = "WindowsRow"
	winRow.Position = UDim2.fromScale(0.04, 0.53)
	winRow.Size = UDim2.fromScale(0.92, 0.28)
	winRow.BackgroundTransparency = 1
	winRow.Parent = panel
	_windowsRow = winRow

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
		addCorner(badge, 5)
		addTextConstraint(badge, 9, 14)
		table.insert(_windowBadges, badge)
	end

	local woodLbl = Instance.new("TextLabel")
	woodLbl.Name = "WoodLabel"
	woodLbl.Position = UDim2.fromScale(0.04, 0.83)
	woodLbl.Size = UDim2.fromScale(0.92, 0.14)
	woodLbl.BackgroundColor3 = Color3.fromRGB(220, 208, 182)
	woodLbl.Font = Enum.Font.GothamBold
	woodLbl.TextScaled = true
	woodLbl.TextColor3 = PALETTE.Ink
	woodLbl.Text = "Запас бревен"
	woodLbl.Parent = panel
	addCorner(woodLbl, 6)
	addTextConstraint(woodLbl, 8, 14)
	_woodLabel = woodLbl

	local notice = Instance.new("TextLabel")
	notice.Name = "CabinNotice"
	notice.Visible = false
	notice.AnchorPoint = Vector2.new(0.5, 1)
	notice.Position = UDim2.fromScale(0.5, 0.94)
	notice.Size = UDim2.fromScale(0.46, 0.06)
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

	if not isActive then
		return
	end

	local rem = if typeof(data.RemainingSeconds) == "number" then data.RemainingSeconds else 0
	local radioOnline = data.RadioOnline ~= false
	local timerSlowed = data.TimerSlowed == true
	local furnaceOut = data.FurnaceOut == true
		or (typeof(data.FurnaceHeat) == "number" and data.FurnaceHeat <= 0)
	if _timerLabel ~= nil then
		local suffix = if not radioOnline then " [x0.2]" elseif furnaceOut then " [x0.5]" else ""
		_timerLabel.Text = string.format("ОБОРОНА • %s%s", formatSeconds(rem), suffix)
		_timerLabel.BackgroundColor3 = if timerSlowed
			then Color3.fromRGB(115, 58, 28)
			else PALETTE.DarkWood
	end
	if _radioStatusLabel ~= nil then
		_radioStatusLabel.Visible = not radioOnline
	end
	if _heatTrack ~= nil then
		_heatTrack.Position = if radioOnline
			then UDim2.fromScale(0.04, 0.25)
			else UDim2.fromScale(0.04, 0.37)
	end
	if _windowsRow ~= nil then
		_windowsRow.Position = if radioOnline
			then UDim2.fromScale(0.04, 0.43)
			else UDim2.fromScale(0.04, 0.53)
		_windowsRow.Size = if radioOnline
			then UDim2.fromScale(0.92, 0.36)
			else UDim2.fromScale(0.92, 0.28)
	end

	local heat = if typeof(data.FurnaceHeat) == "number"
		then math.clamp(data.FurnaceHeat, 0, 100)
		else 0
	if _heatTrack ~= nil then
		if _heatTrackDefaultColor == nil then
			_heatTrackDefaultColor = _heatTrack.BackgroundColor3
		end
		if furnaceOut then
			_heatTrack.BackgroundColor3 = PALETTE.SovietRed
		elseif _heatTrackDefaultColor ~= nil then
			_heatTrack.BackgroundColor3 = _heatTrackDefaultColor
		end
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
		elseif carrying then
			_woodLabel.Text = "Бревно на спине"
			_woodLabel.BackgroundColor3 = PALETTE.Amber
		else
			_woodLabel.Text = string.format("Запас бревен: %d", indoorLeft)
			_woodLabel.BackgroundColor3 = Color3.fromRGB(220, 208, 182)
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
