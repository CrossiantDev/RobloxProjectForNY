--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local DialogueConfig = require(ReplicatedStorage.Shared.Config.DialogueConfig)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local SafeWait = require(ReplicatedStorage.Shared.Util.SafeWait)
local StoryConfig = require(ReplicatedStorage.Shared.Config.StoryConfig)
local Trove = require(ReplicatedStorage.Packages.Trove)

local AudioController = require(script.Parent.AudioController)

local DialogueController = {}

local PIXEL_FONT = Font.fromName("PressStart2P", Enum.FontWeight.Regular, Enum.FontStyle.Normal)

local COLORS = {
	Black = Color3.fromRGB(0, 0, 0),
	White = Color3.fromRGB(255, 255, 255),
	FrameBorder = Color3.fromRGB(220, 226, 240),
	KioskName = Color3.fromRGB(114, 255, 190),
	PlayerName = Color3.fromRGB(255, 238, 68),
	ChoiceHover = Color3.fromRGB(255, 238, 68),
	Muted = Color3.fromRGB(165, 175, 190),
	Danger = Color3.fromRGB(255, 102, 102),
}

local MAX_DIALOGUE_DISTANCE = GameConfig.PROMPT_MAX_DISTANCE + 9
local TYPEWRITER_CPS = 44

local _trove = Trove.new()
local _initialized = false
local _introPlayed = false

local _gui: ScreenGui? = nil
local _boxWrapper: Frame? = nil
local _boxFrame: ImageLabel? = nil
local _portraitImage: ImageLabel? = nil
local _portraitCorner: UICorner? = nil
local _speakerLabel: TextLabel? = nil
local _bodyLabel: TextLabel? = nil
local _continueHint: TextLabel? = nil
local _closeBtn: TextButton? = nil
local _choicesBar: Frame? = nil
local _playerBadgeImg: ImageLabel? = nil

local _activeTree: GameTypes.DialogueTree? = nil
local _currentNode: GameTypes.DialogueNode? = nil
local _activeAnchor: BasePart? = nil
local _activeVoiceSound: Sound? = nil

local _typewriterSeq = 0
local _isTyping = false
local _pendingChoices: { GameTypes.DialogueChoice }? = nil
local _pendingNextNodeId: string? = nil
local _pendingAutoCloseSeq = 0
local _isQuickQuip = false
local _isPlayerEcho = false

local _localAvatarUrl = ""

local function getFrameSpecForLocalPlayer(): DialogueConfig.CustomFrameSpec
	local plr = Players.LocalPlayer
	local custom = DialogueConfig.Visuals.CustomFramesByUser
	local byId = custom[plr.UserId]
	if byId ~= nil then
		return byId
	end
	local byName = custom[string.lower(plr.Name)]
	if byName ~= nil then
		return byName
	end
	return DialogueConfig.Visuals.DefaultFrame
end

local function addTextConstraint(obj: TextLabel | TextButton, minSize: number, maxSize: number)
	local c = Instance.new("UITextSizeConstraint")
	c.MinTextSize = minSize
	c.MaxTextSize = maxSize
	c.Parent = obj
end

local function stopActiveVoice()
	if _activeVoiceSound ~= nil then
		_activeVoiceSound:Stop()
		_activeVoiceSound:Destroy()
		_activeVoiceSound = nil
	end
end

local function clearChoices()
	if _choicesBar == nil then
		return
	end
	for _, child in ipairs(_choicesBar:GetChildren()) do
		if child:IsA("TextButton") then
			child:Destroy()
		end
	end
	_choicesBar.Visible = false
end

local function closeDialogue()
	_typewriterSeq += 1
	_pendingAutoCloseSeq += 1
	_isTyping = false
	_isQuickQuip = false
	_isPlayerEcho = false
	_activeTree = nil
	_currentNode = nil
	_activeAnchor = nil
	_pendingChoices = nil
	_pendingNextNodeId = nil
	stopActiveVoice()
	clearChoices()
	if _boxWrapper ~= nil then
		_boxWrapper.Visible = false
	end
end

local function setPortrait(mode: GameTypes.DialoguePortrait?)
	if _portraitImage == nil then
		return
	end
	if mode == "Player" then
		_portraitImage.Image = _localAvatarUrl
		_portraitImage.ResampleMode = Enum.ResamplerMode.Default
		_portraitImage.BackgroundTransparency = 0
		_portraitImage.BackgroundColor3 = Color3.fromRGB(22, 26, 36)
		if _portraitCorner ~= nil then
			_portraitCorner.CornerRadius = UDim.new(0.5, 0)
		end
	elseif mode == "KioskHappy" then
		_portraitImage.Image = DialogueConfig.Visuals.KioskPortraitHappy
		_portraitImage.ResampleMode = Enum.ResamplerMode.Pixelated
		_portraitImage.BackgroundTransparency = 1
		if _portraitCorner ~= nil then
			_portraitCorner.CornerRadius = UDim.new(0, 0)
		end
	else
		_portraitImage.Image = DialogueConfig.Visuals.KioskPortraitNeutral
		_portraitImage.ResampleMode = Enum.ResamplerMode.Pixelated
		_portraitImage.BackgroundTransparency = 1
		if _portraitCorner ~= nil then
			_portraitCorner.CornerRadius = UDim.new(0, 0)
		end
	end
end

local function stripRichTags(richText: string): string
	return (string.gsub(richText, "<[^>]+>", ""))
end

local showNode: (nodeId: string?) -> ()
local startTypewriter: (
	speaker: string,
	richText: string,
	portrait: GameTypes.DialoguePortrait?,
	voiceSoundId: string?,
	choices: { GameTypes.DialogueChoice }?,
	nextNodeId: string?,
	onChoicePicked: ((choice: GameTypes.DialogueChoice) -> ())?
) -> ()

local function renderChoices(
	choices: { GameTypes.DialogueChoice },
	onChoicePicked: ((choice: GameTypes.DialogueChoice) -> ())?
)
	clearChoices()
	if _choicesBar == nil or #choices == 0 then
		return
	end

	if _playerBadgeImg ~= nil then
		_playerBadgeImg.Image = _localAvatarUrl
	end

	for idx, choice in ipairs(choices) do
		local btn = Instance.new("TextButton")
		btn.Name = "Choice_" .. tostring(idx)
		btn.LayoutOrder = idx
		btn.Size = UDim2.fromScale(0, 0.92)
		btn.AutomaticSize = Enum.AutomaticSize.None
		btn.BackgroundColor3 = COLORS.Black
		btn.FontFace = PIXEL_FONT
		btn.TextScaled = true
		btn.TextWrapped = true
		btn.TextColor3 = COLORS.ChoiceHover
		btn.Text = "▶ " .. StoryConfig.FormatText(choice.Label)
		btn.Parent = _choicesBar

		local stroke = Instance.new("UIStroke")
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Color = COLORS.FrameBorder
		stroke.Thickness = 2
		stroke.Parent = btn

		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0, 8)
		pad.PaddingRight = UDim.new(0, 8)
		pad.PaddingTop = UDim.new(0, 4)
		pad.PaddingBottom = UDim.new(0, 4)
		pad.Parent = btn

		addTextConstraint(btn, 8, 13)

		-- Распределяем ширину равномерно с учётом аватарки игрока слева
		local count = #choices
		local availWidth = 0.86 - (count - 1) * 0.015
		btn.Size = UDim2.fromScale(availWidth / count, 0.92)

		btn.Activated:Connect(function()
			AudioController.PlaySfx("FlashlightClick", { VolumeScale = 0.65 })
			clearChoices()
			if onChoicePicked ~= nil then
				onChoicePicked(choice)
			else
				-- Сначала короткая реплика игрока с его Roblox-аватаркой, затем ответ Дежурного
				_isPlayerEcho = true
				startTypewriter(
					Players.LocalPlayer.DisplayName,
					StoryConfig.FormatText(choice.Label),
					"Player",
					nil,
					nil,
					choice.NextNodeId,
					nil
				)
			end
		end)
	end

	_choicesBar.Visible = true
	if _continueHint ~= nil then
		_continueHint.Visible = false
	end
end

local _activeOnChoicePicked: ((choice: GameTypes.DialogueChoice) -> ())? = nil

local function finishTypingImmediately()
	if not _isTyping or _bodyLabel == nil then
		return
	end
	_typewriterSeq += 1
	_isTyping = false
	_bodyLabel.MaxVisibleGraphemes = -1
	if _pendingChoices ~= nil and #_pendingChoices > 0 then
		renderChoices(_pendingChoices, _activeOnChoicePicked)
	elseif _continueHint ~= nil then
		_continueHint.Visible = true
		_continueHint.Text = if _pendingNextNodeId ~= nil or _isPlayerEcho
			then "▼ ДАЛЬШЕ"
			else "✓ ЗАКРЫТЬ"
	end
end

startTypewriter = function(
	speaker: string,
	richText: string,
	portrait: GameTypes.DialoguePortrait?,
	voiceSoundId: string?,
	choices: { GameTypes.DialogueChoice }?,
	nextNodeId: string?,
	onChoicePicked: ((choice: GameTypes.DialogueChoice) -> ())?
)
	if _boxWrapper == nil or _bodyLabel == nil or _speakerLabel == nil then
		return
	end

	stopActiveVoice()
	clearChoices()

	_boxWrapper.Visible = true
	_typewriterSeq += 1
	local seq = _typewriterSeq
	_isTyping = true
	_pendingChoices = choices
	_pendingNextNodeId = nextNodeId
	_activeOnChoicePicked = onChoicePicked

	setPortrait(portrait)
	_speakerLabel.Text = string.upper(StoryConfig.FormatText(speaker))
	_speakerLabel.TextColor3 = if portrait == "Player" then COLORS.PlayerName else COLORS.KioskName

	local formatted = "* " .. StoryConfig.FormatText(richText)
	_bodyLabel.Text = formatted
	_bodyLabel.MaxVisibleGraphemes = 0

	if _continueHint ~= nil then
		_continueHint.Visible = false
	end

	-- Поддержка будущей озвучки (голос Максима/Ильи)
	if voiceSoundId ~= nil and voiceSoundId ~= "" then
		local snd = Instance.new("Sound")
		snd.Name = "DialogueVoice"
		snd.SoundId = voiceSoundId
		snd.Volume = 0.9
		snd.Parent = _gui
		snd:Play()
		_activeVoiceSound = snd
	end

	local plainLen = utf8.len(stripRichTags(formatted)) or #formatted
	local stepDelay = 1 / TYPEWRITER_CPS
	local isPlayerSpeak = portrait == "Player"

	task.spawn(function()
		for i = 1, plainLen do
			if _typewriterSeq ~= seq then
				return
			end
			if _bodyLabel ~= nil then
				_bodyLabel.MaxVisibleGraphemes = i
			end
			if i % 3 == 1 and voiceSoundId == nil then
				AudioController.PlaySfx("FlashlightClick", {
					VolumeScale = 0.18,
					PlaybackSpeed = if isPlayerSpeak then 1.85 else 1.45,
				})
			end
			task.wait(stepDelay)
		end

		if _typewriterSeq ~= seq then
			return
		end
		_isTyping = false
		if _bodyLabel ~= nil then
			_bodyLabel.MaxVisibleGraphemes = -1
		end
		if choices ~= nil and #choices > 0 then
			renderChoices(choices, onChoicePicked)
		elseif _continueHint ~= nil then
			_continueHint.Visible = true
			_continueHint.Text = if nextNodeId ~= nil or _isPlayerEcho
				then "▼ ДАЛЬШЕ"
				else "✓ ЗАКРЫТЬ"
		end
	end)
end

showNode = function(nodeId: string?)
	_isPlayerEcho = false
	_isQuickQuip = false
	if _activeTree == nil or nodeId == nil then
		closeDialogue()
		return
	end
	local node = _activeTree.Nodes[nodeId]
	if node == nil then
		closeDialogue()
		return
	end
	_currentNode = node
	startTypewriter(
		node.Speaker,
		node.Text,
		node.Portrait or "Kiosk",
		node.SoundId,
		node.Choices,
		node.NextNodeId,
		nil
	)
end

local function handleBoxTap()
	if _boxWrapper == nil or not _boxWrapper.Visible then
		return
	end
	if _isTyping then
		finishTypingImmediately()
		return
	end
	-- Если показаны кнопки выбора — тап по самому окну их не сбрасывает
	if _choicesBar ~= nil and _choicesBar.Visible then
		return
	end

	AudioController.PlaySfx("FlashlightClick", { VolumeScale = 0.55 })

	if _isQuickQuip then
		closeDialogue()
		return
	end
	if _isPlayerEcho then
		local target = _pendingNextNodeId
		showNode(target)
		return
	end
	if _currentNode ~= nil then
		showNode(_currentNode.NextNodeId)
	else
		closeDialogue()
	end
end

local function openTree(treeId: string, anchor: BasePart?)
	local tree = DialogueConfig.Trees[treeId]
	if tree == nil then
		return
	end
	_pendingAutoCloseSeq += 1
	_activeTree = tree
	_activeAnchor = anchor
	_isQuickQuip = false
	AudioController.PlaySfx("StaticGlitch", { VolumeScale = 0.28 })
	showNode(tree.StartNodeId)
end

local function openPoke(text: string, repeatTreeId: string?, anchor: BasePart?)
	_pendingAutoCloseSeq += 1
	_activeTree = nil
	_currentNode = nil
	_activeAnchor = anchor
	_isQuickQuip = false
	_isPlayerEcho = false

	local choices: { GameTypes.DialogueChoice } = {}
	if repeatTreeId ~= nil and DialogueConfig.Trees[repeatTreeId] ~= nil then
		table.insert(
			choices,
			{ Label = "Повторить инструктаж", NextNodeId = repeatTreeId }
		)
	end
	table.insert(choices, { Label = "Ладно, ухожу", NextNodeId = nil })

	AudioController.PlaySfx("StaticGlitch", { VolumeScale = 0.22 })
	startTypewriter("Дежурный", text, "Kiosk", nil, choices, nil, function(choice)
		if choice.NextNodeId ~= nil then
			openTree(choice.NextNodeId, anchor)
		else
			closeDialogue()
		end
	end)
end

local function openQuickQuip(
	text: string,
	portrait: GameTypes.DialoguePortrait?,
	durationSec: number?
)
	-- Не перебиваем открытый интерактивный диалог
	if _activeTree ~= nil and _boxWrapper ~= nil and _boxWrapper.Visible then
		return
	end
	_activeTree = nil
	_currentNode = nil
	_activeAnchor = nil
	_isQuickQuip = true
	_isPlayerEcho = false
	_pendingAutoCloseSeq += 1
	local closeSeq = _pendingAutoCloseSeq

	AudioController.PlaySfx("StaticGlitch", { VolumeScale = 0.25 })
	startTypewriter("Дежурный", text, portrait or "Kiosk", nil, nil, nil, nil)

	local delayTime = durationSec or 5.2
	task.delay(delayTime, function()
		if _pendingAutoCloseSeq == closeSeq and _isQuickQuip then
			closeDialogue()
		end
	end)
end

local function playIntroCredits(playerGui: PlayerGui)
	if _introPlayed then
		return
	end
	_introPlayed = true

	local lines = DialogueConfig.IntroCredits
	if #lines == 0 then
		return
	end

	local overlay = Instance.new("ScreenGui")
	overlay.Name = "IntroCreditsUI"
	overlay.ResetOnSpawn = false
	overlay.IgnoreGuiInset = true
	overlay.DisplayOrder = 40
	overlay.Parent = playerGui
	_trove:Add(overlay)

	local bg = Instance.new("TextButton")
	bg.Name = "Backdrop"
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = COLORS.Black
	bg.Text = ""
	bg.AutoButtonColor = false
	bg.Parent = overlay

	local lineLabel = Instance.new("TextLabel")
	lineLabel.Name = "CreditLine"
	lineLabel.AnchorPoint = Vector2.new(0.5, 0.5)
	lineLabel.Position = UDim2.fromScale(0.5, 0.48)
	lineLabel.Size = UDim2.fromScale(0.78, 0.34)
	lineLabel.BackgroundTransparency = 1
	lineLabel.FontFace = PIXEL_FONT
	lineLabel.RichText = true
	lineLabel.TextScaled = true
	lineLabel.TextWrapped = true
	lineLabel.TextColor3 = COLORS.White
	lineLabel.Text = ""
	lineLabel.Parent = bg
	addTextConstraint(lineLabel, 12, 24)

	local hint = Instance.new("TextLabel")
	hint.Name = "TapHint"
	hint.AnchorPoint = Vector2.new(0.5, 1)
	hint.Position = UDim2.fromScale(0.5, 0.90)
	hint.Size = UDim2.fromScale(0.6, 0.06)
	hint.BackgroundTransparency = 1
	hint.FontFace = PIXEL_FONT
	hint.TextScaled = true
	hint.TextColor3 = COLORS.Muted
	hint.Text = "[ НАЖМИ, ЧТОБЫ ПРОДОЛЖИТЬ ]"
	hint.Parent = bg
	addTextConstraint(hint, 8, 13)

	local skipBtn = Instance.new("TextButton")
	skipBtn.Name = "SkipButton"
	skipBtn.AnchorPoint = Vector2.new(1, 0)
	skipBtn.Position = UDim2.fromScale(0.96, 0.07)
	skipBtn.Size = UDim2.fromScale(0.22, 0.065)
	skipBtn.BackgroundColor3 = COLORS.Black
	skipBtn.FontFace = PIXEL_FONT
	skipBtn.TextScaled = true
	skipBtn.TextColor3 = COLORS.FrameBorder
	skipBtn.Text = "ПРОПУСТИТЬ >>"
	skipBtn.Parent = bg
	addTextConstraint(skipBtn, 8, 13)

	local skipStroke = Instance.new("UIStroke")
	skipStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	skipStroke.Color = COLORS.FrameBorder
	skipStroke.Thickness = 2
	skipStroke.Parent = skipBtn

	local currentIdx = 0
	local lineSeq = 0
	local lineTyping = false
	local finished = false

	local function finishIntro()
		if finished then
			return
		end
		finished = true
		lineSeq += 1
		local fade = TweenService:Create(
			bg,
			TweenInfo.new(0.65, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
			{ BackgroundTransparency = 1 }
		)
		TweenService:Create(
			lineLabel,
			TweenInfo.new(0.4, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
			{ TextTransparency = 1 }
		):Play()
		TweenService:Create(
			hint,
			TweenInfo.new(0.3, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
			{ TextTransparency = 1 }
		):Play()
		skipBtn.Visible = false
		fade:Play()
		task.delay(0.7, function()
			if overlay.Parent ~= nil then
				overlay:Destroy()
			end
		end)
	end

	local function showCreditLine(idx: number)
		if finished then
			return
		end
		if idx > #lines then
			finishIntro()
			return
		end
		currentIdx = idx
		lineSeq += 1
		local seq = lineSeq
		lineTyping = true

		local raw = StoryConfig.FormatText(lines[idx])
		lineLabel.Text = "* " .. raw
		lineLabel.MaxVisibleGraphemes = 0
		local plainLen = utf8.len(stripRichTags(lineLabel.Text)) or #lineLabel.Text

		task.spawn(function()
			for i = 1, plainLen do
				if lineSeq ~= seq or finished then
					return
				end
				lineLabel.MaxVisibleGraphemes = i
				if i % 3 == 1 then
					AudioController.PlaySfx("FlashlightClick", {
						VolumeScale = 0.14,
						PlaybackSpeed = 1.35,
					})
				end
				task.wait(1 / 36)
			end
			if lineSeq == seq and not finished then
				lineTyping = false
				lineLabel.MaxVisibleGraphemes = -1
			end
		end)
	end

	bg.Activated:Connect(function()
		if finished then
			return
		end
		if lineTyping then
			lineSeq += 1
			lineTyping = false
			lineLabel.MaxVisibleGraphemes = -1
		else
			showCreditLine(currentIdx + 1)
		end
	end)

	skipBtn.Activated:Connect(function()
		AudioController.PlaySfx("FlashlightClick", { VolumeScale = 0.55 })
		finishIntro()
	end)

	showCreditLine(1)
end

local function buildGui(playerGui: PlayerGui)
	local existing = playerGui:FindFirstChild("DialogueUI")
	if existing ~= nil then
		existing:Destroy()
	end

	local frameSpec = getFrameSpecForLocalPlayer()

	local gui = Instance.new("ScreenGui")
	gui.Name = "DialogueUI"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.DisplayOrder = 22
	gui.Parent = playerGui
	_trove:Add(gui)
	_gui = gui

	local wrapper = Instance.new("Frame")
	wrapper.Name = "DialogueWrapper"
	wrapper.Visible = false
	wrapper.AnchorPoint = Vector2.new(0.5, 1)
	wrapper.Position = UDim2.fromScale(0.5, 0.97)
	wrapper.Size = UDim2.fromScale(0.88, 0.36)
	wrapper.BackgroundTransparency = 1
	wrapper.Parent = gui
	_boxWrapper = wrapper

	local sizeConstraint = Instance.new("UISizeConstraint")
	sizeConstraint.MaxSize = Vector2.new(820, 290)
	sizeConstraint.MinSize = Vector2.new(300, 155)
	sizeConstraint.Parent = wrapper

	-- Панель вариантов выбора над рамкой (с аватаркой игрока слева)
	local choicesBar = Instance.new("Frame")
	choicesBar.Name = "ChoicesBar"
	choicesBar.Visible = false
	choicesBar.AnchorPoint = Vector2.new(0.5, 0)
	choicesBar.Position = UDim2.fromScale(0.5, 0)
	choicesBar.Size = UDim2.fromScale(1, 0.27)
	choicesBar.BackgroundTransparency = 1
	choicesBar.Parent = wrapper
	_choicesBar = choicesBar

	local choicesLayout = Instance.new("UIListLayout")
	choicesLayout.FillDirection = Enum.FillDirection.Horizontal
	choicesLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	choicesLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	choicesLayout.SortOrder = Enum.SortOrder.LayoutOrder
	choicesLayout.Padding = UDim.new(0.015, 0)
	choicesLayout.Parent = choicesBar

	local badgeHolder = Instance.new("Frame")
	badgeHolder.Name = "PlayerAvatarBadge"
	badgeHolder.LayoutOrder = 0
	badgeHolder.Size = UDim2.fromScale(0.11, 0.92)
	badgeHolder.BackgroundColor3 = COLORS.Black
	badgeHolder.Parent = choicesBar

	local badgeAspect = Instance.new("UIAspectRatioConstraint")
	badgeAspect.AspectRatio = 1
	badgeAspect.Parent = badgeHolder

	local badgeCorner = Instance.new("UICorner")
	badgeCorner.CornerRadius = UDim.new(0.5, 0)
	badgeCorner.Parent = badgeHolder

	local badgeStroke = Instance.new("UIStroke")
	badgeStroke.Color = COLORS.PlayerName
	badgeStroke.Thickness = 2
	badgeStroke.Parent = badgeHolder

	local badgeImg = Instance.new("ImageLabel")
	badgeImg.Name = "Headshot"
	badgeImg.Size = UDim2.fromScale(1, 1)
	badgeImg.BackgroundTransparency = 1
	badgeImg.Image = _localAvatarUrl
	badgeImg.Parent = badgeHolder

	local badgeImgCorner = Instance.new("UICorner")
	badgeImgCorner.CornerRadius = UDim.new(0.5, 0)
	badgeImgCorner.Parent = badgeImg
	_playerBadgeImg = badgeImg

	-- Главная пиксельная 9-Slice рамка в стиле Deltarune
	local box = Instance.new("ImageLabel")
	box.Name = "DialogueBox"
	box.AnchorPoint = Vector2.new(0.5, 1)
	box.Position = UDim2.fromScale(0.5, 1)
	box.Size = UDim2.fromScale(1, 0.70)
	box.BackgroundTransparency = 1
	box.Image = frameSpec.Image
	box.ScaleType = Enum.ScaleType.Slice
	box.SliceCenter = frameSpec.SliceCenter
	box.SliceScale = frameSpec.SliceScale or 0.55
	box.ResampleMode = Enum.ResamplerMode.Pixelated
	box.Parent = wrapper
	_boxFrame = box

	-- Кликабельная зона поверх всего окна (для допечатывания/перехода)
	local tapBtn = Instance.new("TextButton")
	tapBtn.Name = "TapArea"
	tapBtn.Size = UDim2.fromScale(1, 1)
	tapBtn.BackgroundTransparency = 1
	tapBtn.Text = ""
	tapBtn.ZIndex = 2
	tapBtn.Parent = box
	_trove:Connect(tapBtn.Activated, handleBoxTap)

	local innerPad = Instance.new("UIPadding")
	innerPad.PaddingLeft = UDim.new(0, 28)
	innerPad.PaddingRight = UDim.new(0, 28)
	innerPad.PaddingTop = UDim.new(0, 20)
	innerPad.PaddingBottom = UDim.new(0, 20)
	innerPad.Parent = box

	-- Портрет слева (Дежурный — пиксель-арт, игрок — Roblox аватарка)
	local portrait = Instance.new("ImageLabel")
	portrait.Name = "Portrait"
	portrait.AnchorPoint = Vector2.new(0, 0.5)
	portrait.Position = UDim2.fromScale(0.01, 0.5)
	portrait.Size = UDim2.fromScale(0.21, 0.88)
	portrait.BackgroundTransparency = 1
	portrait.ScaleType = Enum.ScaleType.Fit
	portrait.ResampleMode = Enum.ResamplerMode.Pixelated
	portrait.Image = DialogueConfig.Visuals.KioskPortraitNeutral
	portrait.ZIndex = 1
	portrait.Parent = box
	_portraitImage = portrait

	local pAspect = Instance.new("UIAspectRatioConstraint")
	pAspect.AspectRatio = 1
	pAspect.Parent = portrait

	local pCorner = Instance.new("UICorner")
	pCorner.CornerRadius = UDim.new(0, 0)
	pCorner.Parent = portrait
	_portraitCorner = pCorner

	-- Имя говорящего
	local speaker = Instance.new("TextLabel")
	speaker.Name = "Speaker"
	speaker.Position = UDim2.fromScale(0.24, 0)
	speaker.Size = UDim2.fromScale(0.65, 0.18)
	speaker.BackgroundTransparency = 1
	speaker.FontFace = PIXEL_FONT
	speaker.TextXAlignment = Enum.TextXAlignment.Left
	speaker.TextScaled = true
	speaker.TextColor3 = COLORS.KioskName
	speaker.Text = "ДЕЖУРНЫЙ"
	speaker.ZIndex = 1
	speaker.Parent = box
	addTextConstraint(speaker, 8, 14)
	_speakerLabel = speaker

	-- Кнопка закрытия
	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "CloseButton"
	closeBtn.AnchorPoint = Vector2.new(1, 0)
	closeBtn.Position = UDim2.fromScale(1, 0)
	closeBtn.Size = UDim2.fromScale(0.08, 0.22)
	closeBtn.BackgroundColor3 = COLORS.Black
	closeBtn.FontFace = PIXEL_FONT
	closeBtn.TextScaled = true
	closeBtn.TextColor3 = COLORS.Danger
	closeBtn.Text = "X"
	closeBtn.ZIndex = 4
	closeBtn.Parent = box
	addTextConstraint(closeBtn, 9, 15)
	_closeBtn = closeBtn

	local closeStroke = Instance.new("UIStroke")
	closeStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	closeStroke.Color = COLORS.FrameBorder
	closeStroke.Thickness = 1.5
	closeStroke.Parent = closeBtn

	_trove:Connect(closeBtn.Activated, function()
		AudioController.PlaySfx("FlashlightClick", { VolumeScale = 0.6 })
		closeDialogue()
	end)

	-- Основной текст с RichText и печатной машинкой
	local body = Instance.new("TextLabel")
	body.Name = "Body"
	body.Position = UDim2.fromScale(0.24, 0.21)
	body.Size = UDim2.fromScale(0.75, 0.62)
	body.BackgroundTransparency = 1
	body.FontFace = PIXEL_FONT
	body.RichText = true
	body.TextXAlignment = Enum.TextXAlignment.Left
	body.TextYAlignment = Enum.TextYAlignment.Top
	body.TextScaled = true
	body.TextWrapped = true
	body.TextColor3 = COLORS.White
	body.Text = ""
	body.ZIndex = 1
	body.Parent = box
	addTextConstraint(body, 11, 19)
	_bodyLabel = body

	-- Подсказка «▼ ДАЛЬШЕ»
	local cont = Instance.new("TextLabel")
	cont.Name = "ContinueHint"
	cont.Visible = false
	cont.AnchorPoint = Vector2.new(1, 1)
	cont.Position = UDim2.fromScale(1, 1)
	cont.Size = UDim2.fromScale(0.32, 0.16)
	cont.BackgroundTransparency = 1
	cont.FontFace = PIXEL_FONT
	cont.TextXAlignment = Enum.TextXAlignment.Right
	cont.TextScaled = true
	cont.TextColor3 = COLORS.PlayerName
	cont.Text = "▼ ДАЛЬШЕ"
	cont.ZIndex = 1
	cont.Parent = box
	addTextConstraint(cont, 8, 12)
	_continueHint = cont
end

function DialogueController.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function DialogueController.Start()
	local localPlayer = Players.LocalPlayer
	local playerGui = SafeWait.WaitForChildWarn(localPlayer, "PlayerGui")
	if playerGui == nil or not playerGui:IsA("PlayerGui") then
		return
	end

	-- Асинхронно подгружаем Roblox-аватарку игрока для диалогового портрета
	task.spawn(function()
		local ok, content = pcall(function()
			return Players:GetUserThumbnailAsync(
				localPlayer.UserId,
				Enum.ThumbnailType.HeadShot,
				Enum.ThumbnailSize.Size180x180
			)
		end)
		if ok and typeof(content) == "string" then
			_localAvatarUrl = content
			if _playerBadgeImg ~= nil then
				_playerBadgeImg.Image = content
			end
		end
	end)

	buildGui(playerGui)
	playIntroCredits(playerGui)

	local evt = RemoteNames.GetEvent(RemoteNames.Events.DialogueTrigger)
	if evt ~= nil then
		_trove:Connect(evt.OnClientEvent, function(payload: unknown)
			if typeof(payload) ~= "table" then
				return
			end
			local data = payload :: {
				Mode: string?,
				TreeId: string?,
				RepeatTreeId: string?,
				Text: string?,
				Portrait: GameTypes.DialoguePortrait?,
				Duration: number?,
				Anchor: BasePart?,
				ToastOnly: boolean?,
			}

			local anchor = if typeof(data.Anchor) == "Instance"
					and data.Anchor:IsA("BasePart")
				then data.Anchor
				else nil

			if data.Mode == "Quip" and typeof(data.Text) == "string" then
				openQuickQuip(data.Text, data.Portrait, data.Duration)
			elseif data.Mode == "Poke" and typeof(data.Text) == "string" then
				openPoke(data.Text, data.RepeatTreeId, anchor)
			elseif typeof(data.TreeId) == "string" then
				if data.ToastOnly == true then
					local tree = DialogueConfig.Trees[data.TreeId]
					local firstNode = if tree ~= nil then tree.Nodes[tree.StartNodeId] else nil
					if firstNode ~= nil then
						openQuickQuip(firstNode.Text, firstNode.Portrait, 5.5)
					end
				else
					openTree(data.TreeId, anchor)
				end
			end
		end)
	end

	_trove:Connect(RunService.Heartbeat, function()
		if _boxWrapper == nil or not _boxWrapper.Visible or _activeAnchor == nil then
			return
		end
		local char = localPlayer.Character
		local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
		if root == nil or not root:IsA("BasePart") then
			closeDialogue()
			return
		end
		if (root.Position - _activeAnchor.Position).Magnitude > MAX_DIALOGUE_DISTANCE then
			closeDialogue()
		end
	end)
end

function DialogueController.Destroy()
	stopActiveVoice()
	_trove:Clean()
end

return DialogueController
