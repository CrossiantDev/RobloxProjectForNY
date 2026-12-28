--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Boss66Config = require(ReplicatedStorage.Shared.Config.Boss66Config)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local SafeWait = require(ReplicatedStorage.Shared.Util.SafeWait)
local Trove = require(ReplicatedStorage.Packages.Trove)

local AudioController = require(script.Parent.AudioController)

local FinaleController = {}

local PALETTE = {
	Paper = Color3.fromRGB(237, 228, 205),
	DarkWood = Color3.fromRGB(46, 34, 26),
	SovietRed = Color3.fromRGB(179, 38, 30),
	PineGreen = Color3.fromRGB(46, 125, 70),
	Gold = Color3.fromRGB(242, 198, 68),
	Ink = Color3.fromRGB(28, 22, 18),
	CreamText = Color3.fromRGB(244, 236, 214),
}

local _trove = Trove.new()
local _initialized = false

local _modal: Frame? = nil
local _openRoleKey: string? = nil
local _titleLabel: TextLabel? = nil
local _cardImage: ImageLabel? = nil
local _placeholderFrame: Frame? = nil
local _placeholderText: TextLabel? = nil
local _captionLabel: TextLabel? = nil
local _toastLabel: TextLabel? = nil
local _toastSeq = 0
local _transitionFade: Frame? = nil
local _snowAnchor: Part? = nil
local _transitionSeq = 0
local _fadeTween: Tween? = nil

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

local function showToast(text: string)
	if _toastLabel == nil then
		return
	end
	_toastSeq += 1
	local seq = _toastSeq
	_toastLabel.Text = text
	_toastLabel.Visible = true
	task.delay(4.0, function()
		if _toastSeq == seq and _toastLabel ~= nil then
			_toastLabel.Visible = false
		end
	end)
end

local function spawnFireworkVfx(pos: Vector3, color: Color3, small: boolean)
	local anchor = Instance.new("Part")
	anchor.Name = "FinaleFireworkVFX"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.CastShadow = false
	anchor.Transparency = 1
	anchor.Size = Vector3.new(1, 1, 1)
	anchor.Position = pos
	anchor.Parent = Workspace

	local emitter = Instance.new("ParticleEmitter")
	emitter.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
		ColorSequenceKeypoint.new(0.35, color),
		ColorSequenceKeypoint.new(1, PALETTE.Gold),
	})
	emitter.LightEmission = 1
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, if small then 0.35 else 0.55),
		NumberSequenceKeypoint.new(1, 0.05),
	})
	emitter.Lifetime = NumberRange.new(0.8, 1.5)
	emitter.Speed = NumberRange.new(if small then 8 else 14, if small then 16 else 26)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Drag = 2.8
	emitter.Acceleration = Vector3.new(0, -14, 0)
	emitter.Rate = 0
	emitter.Parent = anchor
	emitter:Emit(if small then 28 else 52)

	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = if small then 16 else 28
	light.Brightness = if small then 2.2 else 3.8
	light.Shadows = false
	light.Parent = anchor

	TweenService:Create(
		light,
		TweenInfo.new(0.75, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Brightness = 0 }
	):Play()

	AudioController.PlaySfx("FirecrackerBlast", {
		Position = pos,
		VolumeScale = if small then 0.28 else 0.42,
		PlaybackSpeed = 1.15 + math.random() * 0.25,
	})

	task.delay(2.0, function()
		if anchor.Parent ~= nil then
			anchor:Destroy()
		end
	end)
end

local function buildGui(playerGui: PlayerGui)
	local existing = playerGui:FindFirstChild("FinaleGiftUI")
	if existing ~= nil then
		existing:Destroy()
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "FinaleGiftUI"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 25
	gui.Parent = playerGui
	_trove:Add(gui)

	local modal = Instance.new("Frame")
	modal.Name = "GiftModal"
	modal.Visible = false
	modal.AnchorPoint = Vector2.new(0.5, 0.5)
	modal.Position = UDim2.fromScale(0.5, 0.5)
	modal.Size = UDim2.fromScale(0.78, 0.82)
	modal.BackgroundColor3 = PALETTE.Paper
	modal.BorderSizePixel = 0
	modal.Parent = gui
	addCorner(modal, 14)
	addStroke(modal, PALETTE.Gold, 3)
	_modal = modal

	local title = Instance.new("TextLabel")
	title.Name = "GiftTitle"
	title.Position = UDim2.fromScale(0.03, 0.03)
	title.Size = UDim2.fromScale(0.94, 0.11)
	title.BackgroundColor3 = PALETTE.SovietRed
	title.Font = Enum.Font.Code
	title.TextScaled = true
	title.TextColor3 = PALETTE.CreamText
	title.Text = "НОВОГОДНИЙ ПОДАРОК"
	title.Parent = modal
	addCorner(title, 8)
	addTextConstraint(title, 12, 22)
	_titleLabel = title

	-- Область для картинки-открытки (ImageLabel)
	local cardImg = Instance.new("ImageLabel")
	cardImg.Name = "GiftCardImage"
	cardImg.Visible = false
	cardImg.Position = UDim2.fromScale(0.03, 0.16)
	cardImg.Size = UDim2.fromScale(0.94, 0.58)
	cardImg.BackgroundColor3 = PALETTE.DarkWood
	cardImg.ScaleType = Enum.ScaleType.Fit
	cardImg.Image = ""
	cardImg.Parent = modal
	addCorner(cardImg, 10)
	addStroke(cardImg, PALETTE.DarkWood, 2)
	_cardImage = cardImg

	-- Заглушка, пока GiftImageId в StoryConfig.luau пустой
	local ph = Instance.new("Frame")
	ph.Name = "GiftPlaceholder"
	ph.Visible = true
	ph.Position = UDim2.fromScale(0.03, 0.16)
	ph.Size = UDim2.fromScale(0.94, 0.58)
	ph.BackgroundColor3 = Color3.fromRGB(54, 40, 32)
	ph.BorderSizePixel = 0
	ph.Parent = modal
	addCorner(ph, 10)
	addStroke(ph, PALETTE.Gold, 2)
	_placeholderFrame = ph

	local phText = Instance.new("TextLabel")
	phText.Name = "PlaceholderText"
	phText.Position = UDim2.fromScale(0.06, 0.12)
	phText.Size = UDim2.fromScale(0.88, 0.62)
	phText.BackgroundTransparency = 1
	phText.Font = Enum.Font.GothamBold
	phText.TextScaled = true
	phText.TextWrapped = true
	phText.TextColor3 = PALETTE.CreamText
	phText.Text = ""
	phText.Parent = ph
	addTextConstraint(phText, 12, 22)
	_placeholderText = phText

	local phHint = Instance.new("TextLabel")
	phHint.Name = "PlaceholderHint"
	phHint.Position = UDim2.fromScale(0.06, 0.78)
	phHint.Size = UDim2.fromScale(0.88, 0.16)
	phHint.BackgroundTransparency = 1
	phHint.Font = Enum.Font.Code
	phHint.TextScaled = true
	phHint.TextColor3 = PALETTE.Gold
	phHint.Text = "СМЕНА №66 • 31 ДЕКАБРЯ 2026 → 2027"
	phHint.Parent = ph
	addTextConstraint(phHint, 9, 14)

	local caption = Instance.new("TextLabel")
	caption.Name = "GiftCaption"
	caption.Position = UDim2.fromScale(0.03, 0.755)
	caption.Size = UDim2.fromScale(0.94, 0.085)
	caption.BackgroundTransparency = 1
	caption.Font = Enum.Font.GothamBold
	caption.TextScaled = true
	caption.TextWrapped = true
	caption.TextColor3 = PALETTE.Ink
	caption.Text = ""
	caption.Parent = modal
	addTextConstraint(caption, 10, 17)
	_captionLabel = caption

	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "CloseGiftButton"
	closeBtn.AnchorPoint = Vector2.new(0.5, 1)
	closeBtn.Position = UDim2.fromScale(0.5, 0.97)
	closeBtn.Size = UDim2.fromScale(0.56, 0.115)
	closeBtn.BackgroundColor3 = PALETTE.PineGreen
	closeBtn.Font = Enum.Font.GothamBlack
	closeBtn.TextScaled = true
	closeBtn.TextColor3 = PALETTE.CreamText
	closeBtn.Text = "С НОВЫМ ГОДОМ!"
	closeBtn.Parent = modal
	addCorner(closeBtn, 10)
	addStroke(closeBtn, PALETTE.DarkWood, 2)
	addTextConstraint(closeBtn, 12, 20)
	local minSz = Instance.new("UISizeConstraint")
	minSz.MinSize = Vector2.new(160, 48)
	minSz.Parent = closeBtn

	_trove:Connect(closeBtn.Activated, function()
		modal.Visible = false
		local roleKey = _openRoleKey
		_openRoleKey = nil
		if typeof(roleKey) == "string" and roleKey ~= "" then
			local evt = RemoteNames.GetEvent(RemoteNames.Events.FinaleEvent)
			if evt ~= nil then
				evt:FireServer({ Kind = "GiftClosed", RoleKey = roleKey })
			end
		end
	end)

	local toast = Instance.new("TextLabel")
	toast.Name = "FinaleToast"
	toast.Visible = false
	toast.AnchorPoint = Vector2.new(0.5, 0)
	toast.Position = UDim2.fromScale(0.5, 0.10)
	toast.Size = UDim2.fromScale(0.62, 0.08)
	toast.BackgroundColor3 = PALETTE.DarkWood
	toast.Font = Enum.Font.GothamBold
	toast.TextScaled = true
	toast.TextWrapped = true
	toast.TextColor3 = PALETTE.CreamText
	toast.Text = ""
	toast.Parent = gui
	addCorner(toast, 8)
	addStroke(toast, PALETTE.Gold, 2)
	addTextConstraint(toast, 10, 17)
	_toastLabel = toast

	local existingFade = playerGui:FindFirstChild("TrueFinaleFadeUI")
	if existingFade ~= nil then
		existingFade:Destroy()
	end
	local fadeGui = Instance.new("ScreenGui")
	fadeGui.Name = "TrueFinaleFadeUI"
	fadeGui.ResetOnSpawn = false
	fadeGui.IgnoreGuiInset = true
	fadeGui.DisplayOrder = 30
	fadeGui.Parent = playerGui
	_trove:Add(fadeGui)

	local fadeFrame = Instance.new("Frame")
	fadeFrame.Name = "TransitionFade"
	fadeFrame.Visible = false
	fadeFrame.Size = UDim2.fromScale(1, 1)
	fadeFrame.BackgroundColor3 = Color3.fromRGB(255, 244, 214)
	fadeFrame.BackgroundTransparency = 1
	fadeFrame.BorderSizePixel = 0
	fadeFrame.Parent = fadeGui
	_transitionFade = fadeFrame
end

local function clearSnowVfx()
	if _snowAnchor ~= nil and _snowAnchor.Parent ~= nil then
		_snowAnchor:Destroy()
	end
	_snowAnchor = nil
end

local function ensureSnowVfx()
	if _snowAnchor ~= nil and _snowAnchor.Parent ~= nil then
		return
	end
	local anchor = Instance.new("Part")
	anchor.Name = "TrueFinaleSnowVFX"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.CastShadow = false
	anchor.Transparency = 1
	anchor.Size = Vector3.new(44, 1, 24)
	anchor.Position = Boss66Config.TrueFinale.SnowOrigin
	anchor.Parent = Workspace

	local emitter = Instance.new("ParticleEmitter")
	emitter.Color = ColorSequence.new(Color3.fromRGB(238, 246, 255))
	emitter.LightEmission = 0.25
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.28),
		NumberSequenceKeypoint.new(1, 0.14),
	})
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.25),
		NumberSequenceKeypoint.new(0.85, 0.3),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.Lifetime = NumberRange.new(5.5, 8.5)
	emitter.Rate = 28
	emitter.Speed = NumberRange.new(3.5, 6.5)
	emitter.SpreadAngle = Vector2.new(18, 18)
	emitter.EmissionDirection = Enum.NormalId.Bottom
	emitter.Parent = anchor

	_snowAnchor = anchor
end

local function cancelTransitionFade()
	_transitionSeq += 1
	if _fadeTween ~= nil then
		_fadeTween:Cancel()
		_fadeTween = nil
	end
	local frame = _transitionFade
	if frame ~= nil then
		frame.Visible = false
		frame.BackgroundTransparency = 1
	end
end

local function playTransitionFade()
	local frame = _transitionFade
	if frame == nil then
		return
	end
	cancelTransitionFade()
	local seq = _transitionSeq
	frame.Visible = true
	frame.BackgroundTransparency = 1
	local inTween = TweenService:Create(
		frame,
		TweenInfo.new(0.55, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
		{ BackgroundTransparency = 0 }
	)
	_fadeTween = inTween
	inTween:Play()
	task.delay(1.0, function()
		if _transitionSeq ~= seq or frame.Parent == nil then
			return
		end
		local outTween = TweenService:Create(
			frame,
			TweenInfo.new(0.85, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
			{ BackgroundTransparency = 1 }
		)
		_fadeTween = outTween
		outTween:Play()
		task.delay(0.9, function()
			if _transitionSeq == seq and frame.Parent ~= nil then
				if _fadeTween == outTween then
					_fadeTween = nil
				end
				frame.Visible = false
			end
		end)
	end)
end

local function handleFinaleEvent(payload: unknown)
	if typeof(payload) ~= "table" then
		return
	end
	local data = payload :: { [string]: any }
	if data.Kind == "Firework" then
		local pos = data.Position
		local col = data.Color
		if typeof(pos) == "Vector3" then
			spawnFireworkVfx(
				pos,
				if typeof(col) == "Color3" then col else PALETTE.Gold,
				data.Small == true
			)
		end
	elseif data.Kind == "Toast" and typeof(data.Text) == "string" then
		showToast(data.Text)
	elseif data.Kind == "TrueFinaleTransition" then
		playTransitionFade()
	elseif data.Kind == "TrueCelebration" then
		ensureSnowVfx()
		if typeof(data.Text) == "string" then
			showToast(data.Text)
		end
	elseif data.Kind == "ResetTrueFinale" then
		_openRoleKey = nil
		clearSnowVfx()
		cancelTransitionFade()
		_toastSeq += 1
		if _toastLabel ~= nil then
			_toastLabel.Visible = false
		end
		if _modal ~= nil then
			_modal.Visible = false
		end
	elseif data.Kind == "OpenGift" then
		_openRoleKey = if typeof(data.RoleKey) == "string" then data.RoleKey else nil
		AudioController.PlaySfx("Victory", { VolumeScale = 0.7 })
		local title = if typeof(data.GiftTitle) == "string"
			then data.GiftTitle
			else "НОВОГОДНИЙ ПОДАРОК"
		local msg = if typeof(data.GiftMessage) == "string" then data.GiftMessage else ""
		local imgId = if typeof(data.GiftImageId) == "string" then data.GiftImageId else ""

		if _titleLabel ~= nil then
			_titleLabel.Text = string.upper(title)
		end
		if imgId ~= "" then
			if _cardImage ~= nil then
				_cardImage.Image = imgId
				_cardImage.Visible = true
			end
			if _placeholderFrame ~= nil then
				_placeholderFrame.Visible = false
			end
			if _captionLabel ~= nil then
				_captionLabel.Text = msg
			end
		else
			if _cardImage ~= nil then
				_cardImage.Visible = false
			end
			if _placeholderFrame ~= nil then
				_placeholderFrame.Visible = true
			end
			if _placeholderText ~= nil then
				_placeholderText.Text = msg
			end
			if _captionLabel ~= nil then
				_captionLabel.Text =
					"Открой остальные подарки под ёлкой!"
			end
		end
		if _modal ~= nil then
			_modal.Visible = true
		end
	end
end

function FinaleController.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function FinaleController.Start()
	local localPlayer = Players.LocalPlayer
	local playerGui = SafeWait.WaitForChildWarn(localPlayer, "PlayerGui")
	if playerGui == nil or not playerGui:IsA("PlayerGui") then
		return
	end

	buildGui(playerGui)

	local evt = RemoteNames.GetEvent(RemoteNames.Events.FinaleEvent)
	if evt ~= nil then
		_trove:Connect(evt.OnClientEvent, handleFinaleEvent)
	end
end

function FinaleController.Destroy()
	clearSnowVfx()
	cancelTransitionFade()
	_trove:Clean()
end

return FinaleController
