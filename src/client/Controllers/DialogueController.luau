--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local DialogueConfig = require(ReplicatedStorage.Shared.Config.DialogueConfig)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local SafeWait = require(ReplicatedStorage.Shared.Util.SafeWait)
local StoryConfig = require(ReplicatedStorage.Shared.Config.StoryConfig)
local Trove = require(ReplicatedStorage.Packages.Trove)

local AudioController = require(script.Parent.AudioController)

local DialogueController = {}

local PALETTE = {
	Paper = Color3.fromRGB(237, 228, 205),
	DarkWood = Color3.fromRGB(46, 34, 26),
	SovietRed = Color3.fromRGB(179, 38, 30),
	PineGreen = Color3.fromRGB(46, 125, 70),
	Amber = Color3.fromRGB(214, 152, 42),
	Ink = Color3.fromRGB(28, 22, 18),
	CreamText = Color3.fromRGB(244, 236, 214),
}

local MAX_DIALOGUE_DISTANCE = GameConfig.PROMPT_MAX_DISTANCE + 8

local _trove = Trove.new()
local _initialized = false

local _gui: ScreenGui? = nil
local _card: Frame? = nil
local _speakerLabel: TextLabel? = nil
local _bodyLabel: TextLabel? = nil
local _choicesFrame: Frame? = nil
local _nextBtn: TextButton? = nil
local _bannerFrame: Frame? = nil
local _bannerSpeaker: TextLabel? = nil
local _bannerText: TextLabel? = nil
local _bannerSeq = 0

local _activeTree: GameTypes.DialogueTree? = nil
local _currentNode: GameTypes.DialogueNode? = nil
local _activeAnchor: BasePart? = nil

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

local function addTextConstraint(obj: TextLabel | TextButton, minSize: number, maxSize: number)
	local c = Instance.new("UITextSizeConstraint")
	c.MinTextSize = minSize
	c.MaxTextSize = maxSize
	c.Parent = obj
end

local function closeDialogue()
	_activeTree = nil
	_currentNode = nil
	_activeAnchor = nil
	if _card ~= nil then
		_card.Visible = false
	end
end

local function clearChoices()
	if _choicesFrame == nil then
		return
	end
	for _, child in ipairs(_choicesFrame:GetChildren()) do
		if child:IsA("TextButton") then
			child:Destroy()
		end
	end
end

local showNode: (nodeId: string?) -> ()

showNode = function(nodeId: string?)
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

	if _speakerLabel ~= nil then
		_speakerLabel.Text = StoryConfig.FormatText(node.Speaker)
	end
	if _bodyLabel ~= nil then
		_bodyLabel.Text = StoryConfig.FormatText(node.Text)
	end

	clearChoices()

	local choices = node.Choices
	if choices ~= nil and #choices > 0 then
		if _nextBtn ~= nil then
			_nextBtn.Visible = false
		end
		if _choicesFrame ~= nil then
			_choicesFrame.Visible = true
			for idx, choice in ipairs(choices) do
				local btn = Instance.new("TextButton")
				btn.Name = "Choice_" .. tostring(idx)
				btn.LayoutOrder = idx
				btn.Size = UDim2.fromScale(1 / math.max(1, #choices) - 0.02, 0.92)
				btn.BackgroundColor3 = if idx == 1 then PALETTE.DarkWood else PALETTE.SovietRed
				btn.Font = Enum.Font.GothamBold
				btn.TextScaled = true
				btn.TextWrapped = true
				btn.TextColor3 = PALETTE.CreamText
				btn.Text = StoryConfig.FormatText(choice.Label)
				btn.Parent = _choicesFrame
				addCorner(btn, 8)
				addStroke(btn, PALETTE.Amber, 1.5)
				addTextConstraint(btn, 10, 16)

				local pad = Instance.new("UIPadding")
				pad.PaddingLeft = UDim.new(0, 8)
				pad.PaddingRight = UDim.new(0, 8)
				pad.Parent = btn

				btn.Activated:Connect(function()
					AudioController.PlaySfx("FlashlightClick", { VolumeScale = 0.65 })
					showNode(choice.NextNodeId)
				end)
			end
		end
	else
		if _choicesFrame ~= nil then
			_choicesFrame.Visible = false
		end
		if _nextBtn ~= nil then
			_nextBtn.Visible = true
			_nextBtn.Text = if node.NextNodeId ~= nil
				then "ДАЛЬШЕ ▶"
				else "ПОНЯТНО ✓"
			_nextBtn.BackgroundColor3 = if node.NextNodeId ~= nil
				then PALETTE.DarkWood
				else PALETTE.PineGreen
		end
	end
end

local function openTree(treeId: string, anchor: BasePart?)
	local tree = DialogueConfig.Trees[treeId]
	if tree == nil then
		return
	end
	if _bannerFrame ~= nil then
		_bannerFrame.Visible = false
	end
	_activeTree = tree
	_activeAnchor = anchor
	if _card ~= nil then
		_card.Visible = true
	end
	AudioController.PlaySfx("StaticGlitch", { VolumeScale = 0.38 })
	showNode(tree.StartNodeId)
end

local function showBanner(treeId: string)
	local tree = DialogueConfig.Trees[treeId]
	if tree == nil then
		return
	end
	local node = tree.Nodes[tree.StartNodeId]
	if node == nil or _bannerFrame == nil then
		return
	end
	if _card ~= nil and _card.Visible then
		return
	end
	_bannerSeq += 1
	local seq = _bannerSeq
	if _bannerSpeaker ~= nil then
		_bannerSpeaker.Text = StoryConfig.FormatText(node.Speaker)
	end
	if _bannerText ~= nil then
		_bannerText.Text = StoryConfig.FormatText(node.Text)
	end
	_bannerFrame.Visible = true
	AudioController.PlaySfx("StaticGlitch", { VolumeScale = 0.3 })
	task.delay(5.5, function()
		if _bannerSeq == seq and _bannerFrame ~= nil then
			_bannerFrame.Visible = false
		end
	end)
end

local function buildGui(playerGui: PlayerGui)
	local existing = playerGui:FindFirstChild("DialogueUI")
	if existing ~= nil then
		existing:Destroy()
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "DialogueUI"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.DisplayOrder = 18
	gui.Parent = playerGui
	_trove:Add(gui)
	_gui = gui

	-- Интерактивная карточка диалога (внизу по центру, крупная для телефона)
	local card = Instance.new("Frame")
	card.Name = "DialogueCard"
	card.Visible = false
	card.AnchorPoint = Vector2.new(0.5, 1)
	card.Position = UDim2.fromScale(0.5, 0.96)
	card.Size = UDim2.fromScale(0.84, 0.34)
	card.BackgroundColor3 = PALETTE.Paper
	card.Parent = gui
	addCorner(card, 14)
	addStroke(card, PALETTE.DarkWood, 2.5)
	_card = card

	local sizeConstraint = Instance.new("UISizeConstraint")
	sizeConstraint.MaxSize = Vector2.new(760, 260)
	sizeConstraint.MinSize = Vector2.new(280, 150)
	sizeConstraint.Parent = card

	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 14)
	pad.PaddingRight = UDim.new(0, 14)
	pad.PaddingTop = UDim.new(0, 10)
	pad.PaddingBottom = UDim.new(0, 10)
	pad.Parent = card

	local speaker = Instance.new("TextLabel")
	speaker.Name = "Speaker"
	speaker.Position = UDim2.fromScale(0, 0)
	speaker.Size = UDim2.fromScale(0.84, 0.19)
	speaker.BackgroundTransparency = 1
	speaker.Font = Enum.Font.GothamBold
	speaker.TextXAlignment = Enum.TextXAlignment.Left
	speaker.TextScaled = true
	speaker.TextColor3 = PALETTE.SovietRed
	speaker.Text = "Киоск «Дежурный»"
	speaker.Parent = card
	addTextConstraint(speaker, 11, 20)
	_speakerLabel = speaker

	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "CloseButton"
	closeBtn.AnchorPoint = Vector2.new(1, 0)
	closeBtn.Position = UDim2.fromScale(1, 0)
	closeBtn.Size = UDim2.fromScale(0.11, 0.2)
	closeBtn.BackgroundColor3 = PALETTE.SovietRed
	closeBtn.Font = Enum.Font.GothamBold
	closeBtn.TextScaled = true
	closeBtn.TextColor3 = PALETTE.CreamText
	closeBtn.Text = "✕"
	closeBtn.Parent = card
	addCorner(closeBtn, 8)
	addTextConstraint(closeBtn, 11, 18)
	_trove:Connect(closeBtn.Activated, function()
		AudioController.PlaySfx("FlashlightClick", { VolumeScale = 0.65 })
		closeDialogue()
	end)

	local body = Instance.new("TextLabel")
	body.Name = "Body"
	body.Position = UDim2.fromScale(0, 0.22)
	body.Size = UDim2.fromScale(1, 0.42)
	body.BackgroundTransparency = 1
	body.Font = Enum.Font.GothamMedium
	body.TextXAlignment = Enum.TextXAlignment.Left
	body.TextYAlignment = Enum.TextYAlignment.Top
	body.TextScaled = true
	body.TextWrapped = true
	body.TextColor3 = PALETTE.Ink
	body.Text = ""
	body.Parent = card
	addTextConstraint(body, 11, 19)
	_bodyLabel = body

	local choices = Instance.new("Frame")
	choices.Name = "Choices"
	choices.Visible = false
	choices.AnchorPoint = Vector2.new(0.5, 1)
	choices.Position = UDim2.fromScale(0.5, 1)
	choices.Size = UDim2.fromScale(1, 0.30)
	choices.BackgroundTransparency = 1
	choices.Parent = card
	_choicesFrame = choices

	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Horizontal
	list.HorizontalAlignment = Enum.HorizontalAlignment.Center
	list.VerticalAlignment = Enum.VerticalAlignment.Center
	list.Padding = UDim.new(0.02, 0)
	list.Parent = choices

	local nextBtn = Instance.new("TextButton")
	nextBtn.Name = "NextButton"
	nextBtn.AnchorPoint = Vector2.new(1, 1)
	nextBtn.Position = UDim2.fromScale(1, 1)
	nextBtn.Size = UDim2.fromScale(0.36, 0.27)
	nextBtn.BackgroundColor3 = PALETTE.DarkWood
	nextBtn.Font = Enum.Font.GothamBold
	nextBtn.TextScaled = true
	nextBtn.TextColor3 = PALETTE.CreamText
	nextBtn.Text = "ДАЛЬШЕ ▶"
	nextBtn.Parent = card
	addCorner(nextBtn, 8)
	addStroke(nextBtn, PALETTE.Amber, 1.5)
	addTextConstraint(nextBtn, 11, 17)
	_nextBtn = nextBtn

	_trove:Connect(nextBtn.Activated, function()
		AudioController.PlaySfx("FlashlightClick", { VolumeScale = 0.65 })
		if _currentNode ~= nil then
			showNode(_currentNode.NextNodeId)
		else
			closeDialogue()
		end
	end)

	-- Компактная плашка Киоска при переходе между актами (не перекрывает управление)
	local banner = Instance.new("Frame")
	banner.Name = "StageBanner"
	banner.Visible = false
	banner.AnchorPoint = Vector2.new(0.5, 1)
	banner.Position = UDim2.fromScale(0.5, 0.96)
	banner.Size = UDim2.fromScale(0.76, 0.16)
	banner.BackgroundColor3 = PALETTE.DarkWood
	banner.Parent = gui
	addCorner(banner, 10)
	addStroke(banner, PALETTE.Amber, 2)
	_bannerFrame = banner

	local bannerPad = Instance.new("UIPadding")
	bannerPad.PaddingLeft = UDim.new(0, 12)
	bannerPad.PaddingRight = UDim.new(0, 12)
	bannerPad.PaddingTop = UDim.new(0, 6)
	bannerPad.PaddingBottom = UDim.new(0, 6)
	bannerPad.Parent = banner

	local bSpeaker = Instance.new("TextLabel")
	bSpeaker.Name = "BannerSpeaker"
	bSpeaker.Size = UDim2.fromScale(1, 0.34)
	bSpeaker.BackgroundTransparency = 1
	bSpeaker.Font = Enum.Font.GothamBold
	bSpeaker.TextXAlignment = Enum.TextXAlignment.Left
	bSpeaker.TextScaled = true
	bSpeaker.TextColor3 = PALETTE.Amber
	bSpeaker.Text = "Киоск «Дежурный»"
	bSpeaker.Parent = banner
	addTextConstraint(bSpeaker, 10, 15)
	_bannerSpeaker = bSpeaker

	local bText = Instance.new("TextLabel")
	bText.Name = "BannerText"
	bText.Position = UDim2.fromScale(0, 0.36)
	bText.Size = UDim2.fromScale(1, 0.64)
	bText.BackgroundTransparency = 1
	bText.Font = Enum.Font.GothamMedium
	bText.TextXAlignment = Enum.TextXAlignment.Left
	bText.TextScaled = true
	bText.TextWrapped = true
	bText.TextColor3 = PALETTE.CreamText
	bText.Text = ""
	bText.Parent = banner
	addTextConstraint(bText, 10, 16)
	_bannerText = bText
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

	buildGui(playerGui)

	local evt = RemoteNames.GetEvent(RemoteNames.Events.DialogueTrigger)
	if evt ~= nil then
		_trove:Connect(evt.OnClientEvent, function(payload: unknown)
			if typeof(payload) ~= "table" then
				return
			end
			local data = payload :: { TreeId: string?, Anchor: BasePart?, ToastOnly: boolean? }
			if typeof(data.TreeId) ~= "string" then
				return
			end
			if data.ToastOnly == true then
				showBanner(data.TreeId)
			else
				local anchor = if typeof(data.Anchor) == "Instance"
						and data.Anchor:IsA("BasePart")
					then data.Anchor
					else nil
				openTree(data.TreeId, anchor)
			end
		end)
	end

	_trove:Connect(RunService.Heartbeat, function()
		if _card == nil or not _card.Visible or _activeAnchor == nil then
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
	_trove:Clean()
end

return DialogueController
