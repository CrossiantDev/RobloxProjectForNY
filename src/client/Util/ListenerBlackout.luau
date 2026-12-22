--!strict
-- Смертельный удар: мгновенная 100% чернота поверх всего HUD, короткая пауза,
-- сухой вердикт дежурного «УВОЛЕН» и плавный выход. Только визуальный слой:
-- без звука, кнопок, плашек и ввода. Clear() — мгновенный и идемпотентный.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local ListenerBlackout = {}

local SCREEN_NAME = "ListenerBlackoutUI"
local VERDICT = "УВОЛЕН"

-- Тайминг: суммарно ~2.8 с, из них 0.8 с — плавный выход.
local SILENCE = 0.26 -- чернота до появления вердикта
local NOISE = 0.34 -- длительность аналоговой помехи
local HOLD = 2.0 -- до этого момента вердикт держится
local TOTAL = 2.8
local FADE = TOTAL - HOLD
local WATCHDOG = 0.4 -- страховка от вечного затемнения

local AMBER = Color3.fromRGB(236, 172, 62)
local BAND = Color3.fromRGB(196, 198, 190)

type Session = {
	Token: number,
	Gui: ScreenGui,
	Tweens: { Tween },
}

local session: Session? = nil
local generation = 0

-- Сухой узкий гротеск с кириллицей; при отсутствии семьи — тяжёлый Gotham.
local function resolveFont(): Font
	for _, family in ipairs({ "Roboto Condensed", "Oswald" }) do
		local ok, font = pcall(Font.fromName, family, Enum.FontWeight.Bold)
		if ok and typeof(font) == "Font" then
			return font
		end
	end
	return Font.fromEnum(Enum.Font.GothamBlack)
end

local FONT = resolveFont()

local function build(playerGui: PlayerGui): (ScreenGui, Frame, TextLabel)
	local gui = Instance.new("ScreenGui")
	gui.Name = SCREEN_NAME
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.ScreenInsets = Enum.ScreenInsets.None
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 1000
	gui.Parent = playerGui

	local black = Instance.new("Frame")
	black.Name = "Black"
	black.AnchorPoint = Vector2.new(0, 0)
	black.Position = UDim2.fromScale(0, 0)
	black.Size = UDim2.fromScale(1, 1)
	black.BackgroundColor3 = Color3.new(0, 0, 0)
	black.BackgroundTransparency = 0
	black.BorderSizePixel = 0
	black.Active = false
	black.ZIndex = 1
	black.Parent = gui

	local verdict = Instance.new("TextLabel")
	verdict.Name = "Verdict"
	verdict.AnchorPoint = Vector2.new(0.5, 0.5)
	verdict.Position = UDim2.fromScale(0.5, 0.5)
	verdict.Size = UDim2.fromScale(0.84, 0.36)
	verdict.BackgroundTransparency = 1
	verdict.BorderSizePixel = 0
	verdict.FontFace = FONT
	verdict.Text = VERDICT
	verdict.TextColor3 = AMBER
	verdict.TextScaled = true
	verdict.TextStrokeTransparency = 1
	verdict.TextXAlignment = Enum.TextXAlignment.Center
	verdict.TextYAlignment = Enum.TextYAlignment.Center
	verdict.Visible = false
	verdict.ZIndex = 2
	verdict.Parent = gui

	local limit = Instance.new("UITextSizeConstraint")
	limit.MinTextSize = 28
	limit.MaxTextSize = 220
	limit.Parent = verdict

	return gui, black, verdict
end

-- Деликатная помеха: полосы развёртки и сдвиг кадра только гаснут, ничего не мигает.
local function addInterference(gui: ScreenGui, verdict: TextLabel, tweens: { Tween })
	if GuiService.ReducedMotionEnabled then
		return
	end

	local rows = { 0.3, 0.47, 0.62, 0.71 }
	for index, y in ipairs(rows) do
		local band = Instance.new("Frame")
		band.Name = "ScanBand"
		band.AnchorPoint = Vector2.new(0, 0)
		band.Position = UDim2.fromScale(0, y)
		band.Size = UDim2.new(1, 0, 0, if index % 2 == 0 then 2 else 1)
		band.BackgroundColor3 = BAND
		band.BackgroundTransparency = 0.8
		band.BorderSizePixel = 0
		band.ZIndex = 3
		band.Parent = gui

		local fade = TweenService:Create(
			band,
			TweenInfo.new(
				NOISE,
				Enum.EasingStyle.Quad,
				Enum.EasingDirection.Out,
				0,
				false,
				(index - 1) * 0.03
			),
			{ BackgroundTransparency = 1 }
		)
		table.insert(tweens, fade)
		fade:Play()
	end

	local ghost = verdict:Clone()
	ghost.Name = "VerdictGhost"
	ghost.Visible = true
	ghost.TextColor3 = BAND
	ghost.TextTransparency = 0.6
	ghost.Position = UDim2.fromScale(0.508, 0.5)
	ghost.ZIndex = 3
	ghost.Parent = gui

	local ghostFade = TweenService:Create(
		ghost,
		TweenInfo.new(NOISE * 0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Position = UDim2.fromScale(0.5, 0.5), TextTransparency = 1 }
	)
	table.insert(tweens, ghostFade)
	ghostFade:Play()

	local settle = TweenService:Create(
		verdict,
		TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Position = UDim2.fromScale(0.5, 0.5) }
	)
	table.insert(tweens, settle)
	settle:Play()
end

local function isCurrent(token: number): boolean
	local current = session
	return current ~= nil and current.Token == token
end

function ListenerBlackout.Clear()
	generation += 1
	local current = session
	session = nil
	if current == nil then
		return
	end
	for _, tween in ipairs(current.Tweens) do
		tween:Cancel()
	end
	current.Gui:Destroy()
end

function ListenerBlackout.Show()
	local player = Players.LocalPlayer
	local playerGui = if player ~= nil then player:FindFirstChildOfClass("PlayerGui") else nil
	if playerGui == nil then
		return
	end

	-- Повторный вызов безопасен: прошлая сессия снимается целиком.
	ListenerBlackout.Clear()
	local stale = playerGui:FindFirstChild(SCREEN_NAME)
	if stale ~= nil then
		stale:Destroy()
	end

	local token = generation
	local gui, black, verdict = build(playerGui)
	local tweens: { Tween } = {}
	session = { Token = token, Gui = gui, Tweens = tweens }

	task.delay(SILENCE, function()
		if not isCurrent(token) then
			return
		end
		verdict.Visible = true
		verdict.TextTransparency = 0
		verdict.Position = if GuiService.ReducedMotionEnabled
			then UDim2.fromScale(0.5, 0.5)
			else UDim2.fromScale(0.494, 0.5)
		addInterference(gui, verdict, tweens)

		local hold = HOLD - SILENCE
		local textFade = TweenService:Create(
			verdict,
			TweenInfo.new(
				FADE * 0.55,
				Enum.EasingStyle.Sine,
				Enum.EasingDirection.InOut,
				0,
				false,
				hold
			),
			{ TextTransparency = 1 }
		)
		table.insert(tweens, textFade)
		textFade:Play()
	end)

	local lift = TweenService:Create(
		black,
		TweenInfo.new(FADE, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, 0, false, HOLD),
		{ BackgroundTransparency = 1 }
	)
	table.insert(tweens, lift)
	lift.Completed:Once(function()
		if isCurrent(token) then
			ListenerBlackout.Clear()
		end
	end)
	lift:Play()

	task.delay(TOTAL + WATCHDOG, function()
		if isCurrent(token) then
			ListenerBlackout.Clear()
		end
	end)
end

return ListenerBlackout
