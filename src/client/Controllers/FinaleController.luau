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
local _showLetter: ((string, string, string, string) -> ())? = nil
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
	gui.DisplayOrder = 85
	gui.Parent = playerGui
	_trove:Add(gui)

	local modal = Instance.new("Frame")
	modal.Name = "GiftModal"
	modal.Visible = false
	modal.AnchorPoint = Vector2.new(0.5, 0.5)
	modal.Position = UDim2.fromScale(0.5, 0.5)
	modal.Size = UDim2.fromScale(0.96, 0.965)
	modal.BackgroundTransparency = 1
	modal.Parent = gui
	_modal = modal
	local bounds = Instance.new("UISizeConstraint")
	bounds.MaxSize = Vector2.new(645, 900)
	bounds.Parent = modal
	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "Letter"
	scroll.Size = UDim2.new(1, 0, 1, -56)
	scroll.ScrollBarThickness = 4
	scroll.ScrollBarImageColor3 = PALETTE.SovietRed
	scroll.BackgroundColor3 = PALETTE.Paper
	scroll.BorderSizePixel = 0
	scroll.ScrollingDirection = Enum.ScrollingDirection.Y
	scroll.CanvasSize = UDim2.new()
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.None
	scroll.Parent = modal
	local paper = Instance.new("Frame")
	paper.Name = "Paper"
	paper.BackgroundColor3 = PALETTE.Paper
	paper.BorderSizePixel = 0
	paper.ZIndex = 2
	paper.AutomaticSize = Enum.AutomaticSize.Y
	paper.Size = UDim2.fromScale(1, 0)
	paper.Parent = scroll
	local flow = Instance.new("UIListLayout")
	flow.SortOrder = Enum.SortOrder.LayoutOrder
	flow.HorizontalAlignment = Enum.HorizontalAlignment.Center
	flow.Padding = UDim.new(0, 12)
	flow.Parent = paper
	local function line(i: number, font: Enum.Font, size: number, color: Color3)
		local t = Instance.new("TextLabel")
		t.LayoutOrder = i
		t.BackgroundTransparency = 1
		t.Size = UDim2.fromScale(0.86, 0)
		t.AutomaticSize = Enum.AutomaticSize.Y
		t.Font = font
		t.TextSize = size
		t.TextColor3 = color
		t.TextWrapped = true
		t.TextXAlignment = Enum.TextXAlignment.Left
		t.Parent = paper
		return t
	end
	local header = line(1, Enum.Font.Code, 15, PALETTE.CreamText)
	header.Size = UDim2.new(1, 0, 0, 40)
	header.TextXAlignment = Enum.TextXAlignment.Center
	header.BackgroundColor3 = Color3.fromRGB(24, 67, 62)
	header.BackgroundTransparency = 0
	header.Text = "СТАНЦИЯ №66     ✦     29.XII.2026"
	local title = line(2, Enum.Font.Antique, 40, PALETTE.SovietRed)
	title.Name = "GiftTitle"
	local body = line(3, Enum.Font.SourceSans, 21, PALETTE.Ink)
	body.LineHeight = 1.08
	body.Name = "GiftMessage"
	local signature = line(4, Enum.Font.SourceSansItalic, 20, PALETTE.SovietRed)
	signature.Name = "Signature"
	local footer = line(5, Enum.Font.Code, 14, Color3.fromRGB(24, 67, 62))
	footer.Size = UDim2.new(0.86, 0, 0, 44)
	footer.Text = "✦   С НОВЫМ 2027 ГОДОМ   ✦"
	footer.TextXAlignment = Enum.TextXAlignment.Center
	local photo = Instance.new("ImageLabel")
	photo.Name = "GiftCardImage"
	photo.BackgroundTransparency = 1
	photo.Visible = false
	photo.Size = UDim2.fromScale(1, 0)
	photo.ScaleType = Enum.ScaleType.Fit
	photo.Parent = scroll
	local closeBtn = Instance.new("TextButton")
	local function measure()
		-- Fit centers the PNG. On short landscape screens allow scrolling instead of shrinking the text.
		local available = modal.AbsoluteSize.Y - 56
		local imageHeight =
			math.floor(math.min(modal.AbsoluteSize.X * 1.25, math.max(460, available)))
		photo.Size = UDim2.new(1, 0, 0, imageHeight)
		scroll.BackgroundTransparency = if paper.Visible then 0 else 1
		local height = if paper.Visible then math.ceil(paper.AbsoluteSize.Y) else imageHeight
		local inset = if paper.Visible then 0 else math.max(0, math.floor((available - height) / 2))
		scroll.Position = UDim2.fromOffset(0, inset)
		scroll.Size = UDim2.new(1, 0, 1, -56 - inset * 2)
		closeBtn.Position = UDim2.new(0.5, 0, 1, -inset)
		scroll.CanvasSize = UDim2.fromOffset(0, height)
	end
	_trove:Connect(modal:GetPropertyChangedSignal("AbsoluteSize"), measure)
	_trove:Connect(paper:GetPropertyChangedSignal("AbsoluteSize"), measure)
	local seq = 0
	_showLetter = function(name, text, image, tail)
		seq += 1
		local ticket = seq
		title.Text = name
		body.Text = text
		signature.Text = tail
		paper.Visible = true
		photo.Image = image
		photo.Visible = image ~= ""
		scroll.CanvasPosition = Vector2.zero
		measure()
		if image == "" then
			return
		end
		-- Invisible ImageLabels may not load, and IsLoaded doesn't reliably signal.
		task.defer(function()
			for _ = 1, 100 do
				if ticket ~= seq or not modal.Parent or not modal.Visible then
					return
				end
				if photo.IsLoaded then
					paper.Visible = false
					measure()
					return
				end
				task.wait(0.1)
			end
			if ticket == seq and photo.Parent then
				photo.Visible = false
			end
		end)
	end

	closeBtn.Name = "CloseGiftButton"
	closeBtn.AnchorPoint = Vector2.new(0.5, 1)
	closeBtn.Position = UDim2.fromScale(0.5, 1)
	closeBtn.Size = UDim2.new(0.76, 0, 0, 48)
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

		if _showLetter then
			_showLetter(
				title,
				msg,
				imgId,
				if typeof(data.Signature) == "string" then data.Signature else ""
			)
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
	_showLetter = nil
	clearSnowVfx()
	cancelTransitionFade()
	_trove:Clean()
end

return FinaleController
