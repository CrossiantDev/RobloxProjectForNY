--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local SafeWait = require(ReplicatedStorage.Shared.Util.SafeWait)
local Trove = require(ReplicatedStorage.Packages.Trove)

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
local _heatTrack: Frame? = nil
local _heatTrackDefaultColor: Color3? = nil
local _heatFill: Frame? = nil
local _heatLabel: TextLabel? = nil
local _woodLabel: TextLabel? = nil
local _radioLabel: TextLabel? = nil
local _windowsRow: Frame? = nil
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
	panel.Size = UDim2.fromScale(0.24, 0.29)
	panel.BackgroundColor3 = PALETTE.Paper
	panel.BorderSizePixel = 0
	panel.Parent = gui
	addCorner(panel, 10)
	addStroke(panel, PALETTE.DarkWood, 2.5)
	_panel = panel

	local header = Instance.new("TextLabel")
	header.Name = "TimerLabel"
	header.Position = UDim2.fromScale(0.04, 0.04)
	header.Size = UDim2.fromScale(0.92, 0.18)
	header.BackgroundColor3 = PALETTE.DarkWood
	header.Font = Enum.Font.Code
	header.TextScaled = true
	header.TextColor3 = PALETTE.CreamText
	header.Text = "ОБОРОНА • 01:35"
	header.Parent = panel
	addCorner(header, 6)
	addTextConstraint(header, 10, 18)
	_timerLabel = header

	local heatTrack = Instance.new("Frame")
	heatTrack.Name = "HeatTrack"
	heatTrack.Position = UDim2.fromScale(0.04, 0.25)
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
	heatLbl.Text = "ПЕЧЬ: 75%"
	heatLbl.Parent = heatTrack
	addTextConstraint(heatLbl, 9, 14)
	_heatLabel = heatLbl

	local winRow = Instance.new("Frame")
	winRow.Name = "WindowsRow"
	winRow.Position = UDim2.fromScale(0.04, 0.42)
	winRow.Size = UDim2.fromScale(0.92, 0.19)
	winRow.BackgroundTransparency = 1
	winRow.Parent = panel
	_windowsRow = winRow

	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Left
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.Padding = UDim.new(0.02, 0)
	layout.Parent = winRow

	table.clear(_windowBadges)
	for i = 1, 6 do
		local badge = Instance.new("TextLabel")
		badge.Name = "Win_" .. i
		badge.LayoutOrder = i
		badge.Visible = false
		badge.Size = UDim2.fromScale(0.15, 0.92)
		badge.BackgroundColor3 = PALETTE.PineGreen
		badge.Font = Enum.Font.Code
		badge.TextScaled = true
		badge.TextColor3 = PALETTE.CreamText
		badge.Text = "О" .. i
		badge.Parent = winRow
		addCorner(badge, 5)
		addTextConstraint(badge, 8, 13)
		table.insert(_windowBadges, badge)
	end

	local woodLbl = Instance.new("TextLabel")
	woodLbl.Name = "WoodLabel"
	woodLbl.Position = UDim2.fromScale(0.04, 0.64)
	woodLbl.Size = UDim2.fromScale(0.92, 0.15)
	woodLbl.BackgroundColor3 = Color3.fromRGB(220, 208, 182)
	woodLbl.Font = Enum.Font.GothamBold
	woodLbl.TextScaled = true
	woodLbl.TextColor3 = PALETTE.Ink
	woodLbl.Text = "Запас дров"
	woodLbl.Parent = panel
	addCorner(woodLbl, 6)
	addTextConstraint(woodLbl, 8, 14)
	_woodLabel = woodLbl

	local radioLbl = Instance.new("TextLabel")
	radioLbl.Name = "RadioLabel"
	radioLbl.Position = UDim2.fromScale(0.04, 0.82)
	radioLbl.Size = UDim2.fromScale(0.92, 0.14)
	radioLbl.BackgroundColor3 = Color3.fromRGB(58, 128, 72)
	radioLbl.Font = Enum.Font.GothamBold
	radioLbl.TextScaled = true
	radioLbl.TextColor3 = Color3.fromRGB(245, 245, 240)
	radioLbl.Text = "РАЦИЯ 2 ЭТ.: ОК"
	radioLbl.Parent = panel
	addCorner(radioLbl, 6)
	addTextConstraint(radioLbl, 8, 13)
	_radioLabel = radioLbl

	local notice = Instance.new("TextLabel")
	notice.Name = "CabinNotice"
	notice.Visible = false
	notice.AnchorPoint = Vector2.new(0.5, 0)
	notice.Position = UDim2.fromScale(0.5, 0.19)
	notice.Size = UDim2.fromScale(0.46, 0.055)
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
		local alert = data.Breached == true
			or data.Result == "Defeat"
			or string.find(data.Notice, "пробито") ~= nil
			or string.find(data.Notice, "ПРОРЫВ") ~= nil
			or string.find(data.Notice, "погасла") ~= nil
			or string.find(data.Notice, "Связь прервалась") ~= nil
			or string.find(data.Notice, "обморожение") ~= nil
		showNotice(data.Notice, alert)
	end

	if not isActive then
		return
	end

	local rem = if typeof(data.RemainingSeconds) == "number" then data.RemainingSeconds else 0
	local breached = data.Breached == true
	local timerSlowed = data.TimerSlowed == true
	if _timerLabel ~= nil then
		local prefix = if breached then "ПРОРЫВ!" else "ОБОРОНА"
		local suffix = if timerSlowed then " (ЗАМЕДЛ.)" else ""
		_timerLabel.Text = string.format("%s • %s%s", prefix, formatSeconds(rem), suffix)
		_timerLabel.BackgroundColor3 = if breached
			then PALETTE.SovietRed
			elseif timerSlowed then Color3.fromRGB(138, 66, 28)
			else PALETTE.DarkWood
	end

	local heat = if typeof(data.FurnaceHeat) == "number"
		then math.clamp(data.FurnaceHeat, 0, 100)
		else 0
	local furnaceOut = data.FurnaceOut == true or heat <= 0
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

	local radioOnline = data.RadioOnline ~= false
	if _radioLabel ~= nil then
		if radioOnline then
			_radioLabel.Text = "РАЦИЯ 2 ЭТ.: ОК"
			_radioLabel.BackgroundColor3 = Color3.fromRGB(58, 128, 72)
		else
			_radioLabel.Text = "РАЦИЯ 2 ЭТ.: СБОЙ! (таймер x0.2)"
			_radioLabel.BackgroundColor3 = PALETTE.SovietRed
		end
	end

	if typeof(data.Windows) == "table" then
		for _, badge in ipairs(_windowBadges) do
			badge.Visible = false
		end
		for idx, win in ipairs(data.Windows :: { { Index: number, Boards: number } }) do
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
