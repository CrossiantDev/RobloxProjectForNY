--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local MinigameConfig = require(ReplicatedStorage.Shared.Config.MinigameConfig)
local Trove = require(ReplicatedStorage.Packages.Trove)
local SafeWait = require(ReplicatedStorage.Shared.Util.SafeWait)
local FuseBoxController = {}
local service = Trove.new()
local toast = service:Extend()

local cream = Color3.fromHex("fff0c8")
local gold = Color3.fromHex("ffcc7a")
local ink = Color3.fromHex("14252d")
local green = Color3.fromHex("6feaBF")
local red = Color3.fromHex("a54332")
local cyan = Color3.fromHex("526e73")
local muted = Color3.fromHex("b4ced2")
local settings = MinigameConfig.FuseBox
local bonus = string.format(
	"+%d талонов всей смене   •   +%d тепла в доме",
	MinigameConfig.Definitions.FuseBox.BaseReward,
	settings.HeatBonus
)

type Packet = {
	Mode: string,
	Id: number,
	Stage: number,
	Index: number,
	Count: number,
	Lit: number,
	Time: number,
	Revision: number,
}

local function place(
	obj: GuiObject,
	parent: Instance,
	name: string,
	x: number,
	y: number,
	w: number,
	h: number
)
	obj.Name = name
	obj.AnchorPoint = Vector2.new(0.5, 0.5)
	obj.Size = UDim2.fromScale(w, h)
	obj.Position = UDim2.fromScale(x, y)
	obj.BorderSizePixel = 0
	obj.Parent = parent
end

local function styleText(text: TextLabel | TextButton, name: string, value: string, limit: number)
	text.Name = name
	text.Text = value
	text.Font = Enum.Font.GothamBold
	text.TextScaled = true
	text.TextColor3 = cream
	local bounds = Instance.new("UITextSizeConstraint")
	bounds.MinTextSize = 9
	bounds.MaxTextSize = limit
	bounds.Parent = text
end

local function corners(obj: GuiObject)
	local round = Instance.new("UICorner")
	round.CornerRadius = UDim.new(0.09, 0)
	round.Parent = obj
end

local function label(
	parent: Instance,
	name: string,
	text: string,
	limit: number,
	x: number,
	y: number,
	w: number,
	h: number
): TextLabel
	local t = Instance.new("TextLabel")
	place(t, parent, name, x, y, w, h)
	t.BackgroundTransparency = 1
	styleText(t, name, text, limit)
	return t
end

local function button(
	parent: Instance,
	name: string,
	text: string,
	limit: number,
	x: number,
	y: number,
	w: number,
	h: number,
	fill: Color3
): TextButton
	local b = Instance.new("TextButton")
	place(b, parent, name, x, y, w, h)
	styleText(b, name, text, limit)
	b.BackgroundColor3 = fill
	b.AutoButtonColor = false
	corners(b)
	return b
end

local function constrain(obj: GuiObject, width: number, height: number)
	local bound = Instance.new("UISizeConstraint")
	bound.MaxSize = Vector2.new(width, height)
	bound.Parent = obj
end

function FuseBoxController.Init() end
function FuseBoxController.Start()
	local event = RemoteNames.GetEvent(RemoteNames.Events.FuseBox)
	local pg = SafeWait.WaitForChildWarn(Players.LocalPlayer, "PlayerGui")
	if not event or not pg then
		return
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = "SwitchboardUI"
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 27
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = pg
	service:Add(gui)

	local shade = Instance.new("Frame")
	place(shade, gui, "Mask", 0.5, 0.5, 1, 1)
	shade.BackgroundColor3 = Color3.fromHex("080e17")
	shade.BackgroundTransparency = 0.17
	shade.Active = true
	shade.Visible = false
	local panel = Instance.new("Frame")
	place(panel, shade, "Switchboard", 0.5, 0.508, 0.85, 0.94)
	panel.BackgroundColor3 = ink
	constrain(panel, 580, 354)
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2
	stroke.Color = gold
	stroke.Parent = panel
	local plate = label(panel, "Nameplate", "ЩИТ  02", 21, 0.46, 0.11, 0.25, 0.123)
	plate.TextColor3 = gold
	plate.TextXAlignment = Enum.TextXAlignment.Center
	local timer = label(panel, "Seconds", "", 21, 0.702, 0.11, 0.18, 0.119)
	timer.Font = Enum.Font.RobotoMono
	local close = button(panel, "Exit", "×", 36, 0.901, 0.11, 0.154, 0.181, red)
	local info = label(panel, "Instruction", "", 24, 0.5, 0.286, 0.932, 0.137)
	local status = label(panel, "Series", "", 16, 0.5, 0.398, 0.89, 0.075)
	status.TextColor3 = muted
	local keys: { TextButton } = {}
	for index = 1, 4 do
		local key = button(
			panel,
			"Key" .. index,
			tostring(index),
			38,
			0.15 + (index - 1) * 0.233,
			0.61,
			0.205,
			0.267,
			cyan
		)
		keys[index] = key
	end
	local repeatButton =
		button(panel, "Replay", "ЕЩЁ РАЗ", 16, 0.212, 0.86, 0.344, 0.186, cyan)
	local reward = label(panel, "Reward", bonus, 15, 0.693, 0.86, 0.52, 0.158)
	reward.TextWrapped = true
	reward.TextColor3 = gold
	local notice = label(gui, "Result", "", 18, 0.5, 0.719, 0.76, 0.14)
	notice.BackgroundColor3 = ink
	notice.BackgroundTransparency = 0.02
	notice.TextWrapped = true
	notice.Visible = false
	constrain(notice, 536, 70)
	corners(notice)

	local current: Packet? = nil
	local function send(action: number | string)
		local state = current
		if not state then
			return
		end
		if
			action == "Exit" or (state.Mode == "Input" and Workspace:GetAttribute("Paused") ~= true)
		then
			event:FireServer(state.Id, action, state.Revision)
		end
	end
	local function resize()
		local tall = gui.AbsoluteSize.Y > gui.AbsoluteSize.X
		panel.Size = if tall then UDim2.fromScale(0.92, 0.66) else UDim2.fromScale(0.85, 0.94)
		plate.Position = UDim2.fromScale(if tall then 0.31 else 0.46, 0.11)
		plate.Size = UDim2.fromScale(if tall then 0.47 else 0.25, 0.123)
	end
	service:Connect(gui:GetPropertyChangedSignal("AbsoluteSize"), resize)
	resize()
	local function draw()
		local state = current
		if not state then
			return
		end
		local paused = Workspace:GetAttribute("Paused") == true
		local input = state.Mode == "Input" and not paused
		timer.Text = string.format("0:%02d", state.Time % 60)
		if state.Time >= 60 then
			timer.Text = "1:00"
		end
		timer.TextColor3 = if state.Time <= 10 then gold else cream
		status.Text = string.format(
			"ЦЕПЬ %d / %d      •      %d из %d",
			state.Stage,
			#settings.Lengths,
			state.Index,
			state.Count
		)
		info.Text = if paused
			then "Пауза"
			elseif state.Mode == "Miss" then "Сбой. Смотрите ещё раз"
			elseif state.Mode == "Next" then "Первая цепь готова"
			elseif input then "Повторите по порядку"
			else "Запомните вспышки"
		info.TextColor3 = if input then green else cream
		for i, key in keys do
			local lit = state.Lit == i and not paused
			key.Active = input
			key.AutoButtonColor = input
			key.BackgroundColor3 = if lit
				then (if input then green else gold)
				elseif input then cyan
				else Color3.fromHex("273d47")
			key.TextColor3 = if lit then ink elseif input then cream else muted
			key.Text = if lit then "• " .. i .. " •" else tostring(i)
		end
		repeatButton.Active = input
		repeatButton.AutoButtonColor = input
		repeatButton.TextColor3 = if input then cream else muted
		repeatButton.BackgroundColor3 = if input then red else Color3.fromHex("273d47")
	end
	service:Connect(close.Activated, function()
		send("Exit")
	end)
	service:Connect(repeatButton.Activated, function()
		send("Replay")
	end)
	for i, key in keys do
		service:Connect(key.Activated, function()
			send(i)
		end)
	end
	local numbers = {
		[Enum.KeyCode.One] = 1,
		[Enum.KeyCode.Two] = 2,
		[Enum.KeyCode.Three] = 3,
		[Enum.KeyCode.Four] = 4,
	}
	service:Connect(UserInputService.InputBegan, function(action, processed)
		if not current or processed then
			return
		end
		local number = numbers[action.KeyCode]
		if number then
			send(number)
		elseif action.KeyCode == Enum.KeyCode.X then
			send("Exit")
		end
	end)
	service:Connect(Workspace:GetAttributeChangedSignal("Paused"), draw)
	service:Connect(Workspace:GetAttributeChangedSignal("ActiveRound"), function()
		if Workspace:GetAttribute("ActiveRound") then
			current = nil
			notice.Visible = false
			shade.Visible = false
		end
	end)
	service:Connect(event.OnClientEvent, function(data: Packet)
		local mode = data.Mode
		if mode == "Closed" or mode == "Expired" or mode == "Success" or mode == "Powered" then
			current = nil
			shade.Visible = false
			if mode == "Closed" then
				return
			end
			toast:Clean()
			notice.Text = if mode == "Expired"
				then "Время вышло. Щит можно запустить снова."
				else "Резерв включён\n" .. bonus
			notice.TextColor3 = if mode == "Expired" then gold else green
			notice.Visible = not Workspace:GetAttribute("ActiveRound")
			toast:Add(task.delay(3.7, function()
				notice.Visible = false
			end))
			return
		end
		notice.Visible = false
		current = data
		shade.Visible = true
		draw()
	end)
end

function FuseBoxController.Destroy()
	service:Clean()
end
return FuseBoxController
