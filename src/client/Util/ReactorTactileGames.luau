--!strict
-- 5 tactile, hand-motor Soviet industrial minigames for Reactor Block #66.
-- Uses uploaded weathered 2D textures from Reactor66Config.Art (no brain puzzles,
-- built for rapid touch/drag/crank actions on mobile phones and mouse).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local UserInputService = game:GetService("UserInputService")

local AudioConfig = require(ReplicatedStorage.Shared.Config.AudioConfig)
local ReactorCfg = require(ReplicatedStorage.Shared.Config.Reactor66Config)
local Trove = require(ReplicatedStorage.Packages.Trove)

local Tactile = {}

export type RepairInfo = {
	Zone: string,
	Index: number,
	Kind: string, -- "Wheel" | "Lever" | "CoolingLatch" | "FuseLatch" | "TurbineSync" | "BreakerSurge"
	Label: string,
	Assist: boolean?,
}

export type Options = {
	SendAction: (payload: { [string]: any }) -> (),
}

export type Kit = {
	Open: (info: RepairInfo) -> (),
	Close: (notifyServer: boolean) -> (),
	IsOpen: () -> boolean,
	Destroy: () -> (),
}

local C = {
	Glass = Color3.fromRGB(16, 18, 20),
	Dark = Color3.fromRGB(24, 26, 28),
	Amber = Color3.fromRGB(244, 178, 74),
	Green = Color3.fromRGB(108, 226, 146),
	Red = Color3.fromRGB(238, 82, 68),
	Cyan = Color3.fromRGB(98, 218, 224),
	Cream = Color3.fromRGB(240, 234, 220),
	Brass = Color3.fromRGB(196, 152, 82),
}

local function playSfx(key: string, volMult: number?, pitchMin: number?, pitchMax: number?)
	local spec = AudioConfig.Sfx[key]
	if spec == nil then
		return
	end
	local s = Instance.new("Sound")
	s.SoundId = spec.SoundId
	s.Volume = spec.Volume * (volMult or 1)
	local pMin = pitchMin or 0.94
	local pMax = pitchMax or 1.06
	s.PlaybackSpeed = pMin + math.random() * (pMax - pMin)
	local sfxGroup = SoundService:FindFirstChild("SFX")
	if sfxGroup ~= nil and sfxGroup:IsA("SoundGroup") then
		s.SoundGroup = sfxGroup
	end
	s.Parent = SoundService
	s:Play()
	task.delay(3.5, function()
		if s.Parent ~= nil then
			s:Destroy()
		end
	end)
end

local function addCorner(inst: Instance, r: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = inst
end

local function addStroke(inst: Instance, col: Color3, thick: number): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = col
	s.Thickness = thick
	s.Transparency = 0.15
	s.Parent = inst
	return s
end

function Tactile.Create(parentGui: ScreenGui, opts: Options): Kit
	local rootScope = Trove.new()
	local gameScope = Trove.new()
	rootScope:Add(gameScope)

	local modal = Instance.new("Frame")
	modal.Name = "RepairMinigameModal"
	modal.Visible = false
	modal.AnchorPoint = Vector2.new(0.5, 0.5)
	modal.Position = UDim2.fromScale(0.5, 0.50)
	modal.Size = UDim2.fromScale(0.52, 0.72)
	modal.BackgroundColor3 = C.Glass
	modal.BackgroundTransparency = 0.04
	modal.BorderSizePixel = 0
	modal.Parent = parentGui
	addCorner(modal, 10)
	local modalStroke = addStroke(modal, C.Amber, 2.2)
	local mAspect = Instance.new("UIAspectRatioConstraint")
	mAspect.AspectRatio = 0.94
	mAspect.DominantAxis = Enum.DominantAxis.Height
	mAspect.Parent = modal
	rootScope:Add(modal)

	-- Weathered Soviet panel backdrop inside modal
	local bgImg = Instance.new("ImageLabel")
	bgImg.Name = "PanelBackdrop"
	bgImg.Size = UDim2.fromScale(1, 1)
	bgImg.Image = ReactorCfg.Art.SwitchPanelBg
	bgImg.ImageTransparency = 0.15
	bgImg.ScaleType = Enum.ScaleType.Crop
	bgImg.BackgroundTransparency = 1
	bgImg.ZIndex = 1
	bgImg.Parent = modal
	addCorner(bgImg, 10)

	local shade = Instance.new("Frame")
	shade.Size = UDim2.fromScale(1, 1)
	shade.BackgroundColor3 = Color3.fromRGB(10, 12, 12)
	shade.BackgroundTransparency = 0.52
	shade.BorderSizePixel = 0
	shade.ZIndex = 2
	shade.Parent = modal
	addCorner(shade, 10)

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.Position = UDim2.fromScale(0.06, 0.03)
	title.Size = UDim2.fromScale(0.88, 0.08)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBold
	title.TextScaled = true
	title.TextColor3 = C.Amber
	title.Text = "РЕМОНТ"
	title.ZIndex = 3
	title.Parent = modal

	local hint = Instance.new("TextLabel")
	hint.Name = "Hint"
	hint.Position = UDim2.fromScale(0.06, 0.11)
	hint.Size = UDim2.fromScale(0.88, 0.065)
	hint.BackgroundTransparency = 1
	hint.Font = Enum.Font.GothamMedium
	hint.TextScaled = true
	hint.TextColor3 = C.Cream
	hint.Text = ""
	hint.ZIndex = 3
	hint.Parent = modal

	local barBg = Instance.new("Frame")
	barBg.Position = UDim2.fromScale(0.08, 0.19)
	barBg.Size = UDim2.fromScale(0.84, 0.045)
	barBg.BackgroundColor3 = Color3.fromRGB(28, 30, 32)
	barBg.BorderSizePixel = 0
	barBg.ZIndex = 3
	barBg.Parent = modal
	addCorner(barBg, 4)

	local barFill = Instance.new("Frame")
	barFill.Size = UDim2.fromScale(0, 1)
	barFill.BackgroundColor3 = C.Green
	barFill.BorderSizePixel = 0
	barFill.ZIndex = 4
	barFill.Parent = barBg
	addCorner(barFill, 4)

	local stage = Instance.new("Frame")
	stage.Name = "Stage"
	stage.Position = UDim2.fromScale(0.06, 0.25)
	stage.Size = UDim2.fromScale(0.88, 0.59)
	stage.BackgroundTransparency = 1
	stage.ZIndex = 3
	stage.Parent = modal

	local cancelBtn = Instance.new("TextButton")
	cancelBtn.Name = "CancelRepairButton"
	cancelBtn.AnchorPoint = Vector2.new(0.5, 1)
	cancelBtn.Position = UDim2.fromScale(0.5, 0.965)
	cancelBtn.Size = UDim2.fromScale(0.60, 0.105)
	cancelBtn.BackgroundColor3 = Color3.fromRGB(92, 26, 22)
	cancelBtn.Font = Enum.Font.GothamBold
	cancelBtn.TextScaled = true
	cancelBtn.TextColor3 = C.Cream
	cancelBtn.Text = "УБЕЖАТЬ (ОТМЕНА)"
	cancelBtn.ZIndex = 4
	cancelBtn.Parent = modal
	addCorner(cancelBtn, 6)
	addStroke(cancelBtn, C.Red, 1.8)

	local current: RepairInfo? = nil
	local lastSfxAt = 0.0
	local lastNoiseAt = 0.0

	local function setProgress(p: number, barCol: Color3?)
		barFill.Size = UDim2.fromScale(math.clamp(p, 0, 1), 1)
		if barCol ~= nil then
			barFill.BackgroundColor3 = barCol
		end
	end

	local function emitSfx(key: string, minGap: number, vol: number?)
		local now = os.clock()
		if now - lastSfxAt >= minGap then
			lastSfxAt = now
			playSfx(key, vol or 0.9)
		end
	end

	local function emitNoise()
		local now = os.clock()
		if now - lastNoiseAt >= 1.5 then
			lastNoiseAt = now
			opts.SendAction({ Kind = "RepairNoise" })
		end
	end

	local function close(notifyServer: boolean)
		gameScope:Clean()
		stage:ClearAllChildren()
		current = nil
		modal.Visible = false
		if notifyServer then
			opts.SendAction({ Kind = "CancelRepair" })
		end
	end

	local function complete()
		local done = current
		if done == nil then
			return
		end
		playSfx("FuseInsert", 0.95)
		close(false)
		opts.SendAction({
			Kind = "CompleteRepair",
			Zone = done.Zone,
			Index = done.Index,
			TaskKind = done.Kind,
		})
	end

	rootScope:Connect(cancelBtn.Activated, function()
		close(true)
	end)

	-- ---------------------------------------------------------------- 1. WHEEL
	local function buildWheel(assist: boolean)
		hint.Text = if assist
			then "КРУТИ ВЕНТИЛЬ (УСКОРЕНИЕ ХАБА!)"
			else "КРУТИ ВЕНТИЛЬ ПАЛЬЦЕМ ПО КРУГУ (ИЛИ ЖМИ)"
		local wheel = Instance.new("ImageLabel")
		wheel.Name = "WheelImg"
		wheel.AnchorPoint = Vector2.new(0.5, 0.5)
		wheel.Position = UDim2.fromScale(0.5, 0.48)
		wheel.Size = UDim2.fromScale(0.84, 0.84)
		wheel.BackgroundTransparency = 1
		wheel.Image = ReactorCfg.Art.ValveWheel
		wheel.ScaleType = Enum.ScaleType.Fit
		wheel.ZIndex = 4
		wheel.Parent = stage
		local wa = Instance.new("UIAspectRatioConstraint")
		wa.Parent = wheel

		local hit = Instance.new("TextButton")
		hit.Size = UDim2.fromScale(1, 1)
		hit.BackgroundTransparency = 1
		hit.Text = ""
		hit.ZIndex = 5
		hit.Parent = wheel

		local progress = 0.0
		local dragging = false
		local wheelDragged = false
		local dragProgress = 0.0
		local lastAng: number? = nil
		local totalRad = (math.pi * 2 * ReactorCfg.Tactile.WheelTurns)
			/ (if assist then 1.6 else 1.0)

		gameScope:Connect(hit.InputBegan, function(inp: InputObject)
			if
				inp.UserInputType == Enum.UserInputType.Touch
				or inp.UserInputType == Enum.UserInputType.MouseButton1
			then
				dragging = true
				wheelDragged = false
				dragProgress = 0.0
				local c = wheel.AbsolutePosition + wheel.AbsoluteSize * 0.5
				lastAng = math.atan2(inp.Position.Y - c.Y, inp.Position.X - c.X)
			end
		end)
		gameScope:Connect(hit.Activated, function()
			if wheelDragged then
				wheelDragged = false
				return
			end
			wheel.Rotation += 42
			progress = math.clamp(progress + 0.14, 0, 1)
			setProgress(progress, C.Green)
			emitSfx("ValveTurn", 0.35, 0.85)
			if progress >= 1 then
				complete()
			end
		end)
		gameScope:Connect(UserInputService.InputChanged, function(inp: InputObject)
			if
				not dragging
				or (
					inp.UserInputType ~= Enum.UserInputType.Touch
					and inp.UserInputType ~= Enum.UserInputType.MouseMovement
				)
			then
				return
			end
			local c = wheel.AbsolutePosition + wheel.AbsoluteSize * 0.5
			local ang = math.atan2(inp.Position.Y - c.Y, inp.Position.X - c.X)
			if lastAng ~= nil then
				local d = ang - lastAng
				if d > math.pi then
					d -= math.pi * 2
				elseif d < -math.pi then
					d += math.pi * 2
				end
				wheel.Rotation += math.deg(d)
				local gained = math.abs(d) / totalRad
				progress = math.clamp(progress + gained, 0, 1)
				dragProgress += gained
				if dragProgress >= 0.02 then
					wheelDragged = true
				end
				setProgress(progress, C.Green)
				emitSfx("ValveTurn", 0.42, 0.8)
				if progress >= 1 then
					complete()
				end
			end
			lastAng = ang
		end)
		gameScope:Connect(UserInputService.InputEnded, function(inp: InputObject)
			if
				inp.UserInputType == Enum.UserInputType.Touch
				or inp.UserInputType == Enum.UserInputType.MouseButton1
			then
				dragging = false
				lastAng = nil
			end
		end)
	end

	-- ---------------------------------------------------------------- 2. LEVER
	local function buildLever(assist: boolean)
		local targetPulls = if assist
			then math.max(3, math.floor(ReactorCfg.Tactile.LeverPulls / 1.6))
			else ReactorCfg.Tactile.LeverPulls
		hint.Text = if assist
			then string.format(
				"ДЁРГАЙ РЫЧАГ (УСКОРЕНИЕ ХАБА) (0/%d)",
				targetPulls
			)
			else string.format(
				"ДЁРГАЙ РЫЧАГ ВНИЗ-ВВЕРХ! (0/%d)",
				targetPulls
			)

		local slot = Instance.new("Frame")
		slot.AnchorPoint = Vector2.new(0.5, 0.5)
		slot.Position = UDim2.fromScale(0.5, 0.5)
		slot.Size = UDim2.fromScale(0.32, 0.88)
		slot.BackgroundColor3 = Color3.fromRGB(14, 16, 16)
		slot.BorderSizePixel = 0
		slot.Parent = stage
		addCorner(slot, 10)
		addStroke(slot, C.Brass, 2.5)

		local rail = Instance.new("Frame")
		rail.AnchorPoint = Vector2.new(0.5, 0.5)
		rail.Position = UDim2.fromScale(0.5, 0.5)
		rail.Size = UDim2.fromScale(0.18, 0.82)
		rail.BackgroundColor3 = Color3.fromRGB(4, 4, 5)
		rail.BorderSizePixel = 0
		rail.Parent = slot
		addCorner(rail, 6)

		local knob = Instance.new("TextButton")
		knob.AnchorPoint = Vector2.new(0.5, 0.5)
		knob.Position = UDim2.fromScale(0.5, 0.16)
		knob.Size = UDim2.fromScale(1.38, 0.24)
		knob.BackgroundColor3 = Color3.fromRGB(168, 42, 32)
		knob.Font = Enum.Font.GothamBlack
		knob.TextScaled = true
		knob.TextColor3 = C.Cream
		knob.Text = "▼"
		knob.Parent = slot
		addCorner(knob, 8)
		addStroke(knob, C.Amber, 2)

		local pulls = 0
		local expectDown = true
		local dragging = false
		local draggedStroke = false
		local lastPullAt = os.clock()

		local function registerStroke(nowDown: boolean): boolean
			if nowDown ~= expectDown then
				return false
			end
			expectDown = not expectDown
			pulls += 1
			lastPullAt = os.clock()
			knob.Position = UDim2.fromScale(0.5, if expectDown then 0.16 else 0.84)
			knob.Text = if expectDown then "▼" else "▲"
			emitSfx("LeverPull", 0.14, 0.92)
			hint.Text = string.format(
				"ДЁРГАЙ РЫЧАГ ВНИЗ-ВВЕРХ! (%d/%d)",
				pulls,
				targetPulls
			)
			setProgress(pulls / targetPulls, C.Amber)
			if pulls >= targetPulls then
				complete()
			end
			return true
		end

		gameScope:Connect(knob.Activated, function()
			if draggedStroke then
				draggedStroke = false
				return
			end
			registerStroke(expectDown)
		end)
		gameScope:Connect(knob.InputBegan, function(inp: InputObject)
			if
				inp.UserInputType == Enum.UserInputType.Touch
				or inp.UserInputType == Enum.UserInputType.MouseButton1
			then
				dragging = true
				draggedStroke = false
			end
		end)
		gameScope:Connect(UserInputService.InputChanged, function(inp: InputObject)
			if
				not dragging
				or (
					inp.UserInputType ~= Enum.UserInputType.Touch
					and inp.UserInputType ~= Enum.UserInputType.MouseMovement
				)
			then
				return
			end
			local relY = (inp.Position.Y - slot.AbsolutePosition.Y)
				/ math.max(1, slot.AbsoluteSize.Y)
			relY = math.clamp(relY, 0.16, 0.84)
			knob.Position = UDim2.fromScale(0.5, relY)
			if expectDown and relY >= 0.74 then
				if registerStroke(true) then
					draggedStroke = true
				end
			elseif not expectDown and relY <= 0.26 then
				if registerStroke(false) then
					draggedStroke = true
				end
			end
		end)
		gameScope:Connect(UserInputService.InputEnded, function(inp: InputObject)
			if
				inp.UserInputType == Enum.UserInputType.Touch
				or inp.UserInputType == Enum.UserInputType.MouseButton1
			then
				dragging = false
			end
		end)
		gameScope:Connect(RunService.Heartbeat, function()
			if pulls > 0 and os.clock() - lastPullAt > 2.8 then
				pulls = math.max(0, pulls - 1)
				lastPullAt = os.clock()
				hint.Text =
					string.format("ДАВЛЕНИЕ РАСТЁТ! (%d/%d)", pulls, targetPulls)
				setProgress(pulls / targetPulls, C.Red)
			end
		end)
	end

	-- -------------------------------------------------- 3. FUSE / COOLING LATCH
	local function buildFuseLatch(isCooling: boolean)
		hint.Text = if isCooling
			then "ВСТАВЬ СТЕРЖЕНЬ В ПАЗ И ЗАЩЁЛКНИ ЗАЖИМЫ!"
			else "ВСТАВЬ ПН-2 В ГНЕЗДО И ЗАЖМИ ОБЕ СКОБЫ!"

		local socket = Instance.new("Frame")
		socket.AnchorPoint = Vector2.new(0.5, 0.5)
		socket.Position = UDim2.fromScale(0.5, 0.44)
		socket.Size = UDim2.fromScale(0.32, 0.62)
		socket.BackgroundColor3 = Color3.fromRGB(16, 18, 20)
		socket.BorderSizePixel = 0
		socket.Parent = stage
		addCorner(socket, 8)
		local sockStroke = addStroke(socket, if isCooling then C.Green else C.Amber, 2.5)

		local fuse = Instance.new("ImageLabel")
		fuse.AnchorPoint = Vector2.new(0.5, 0.5)
		fuse.Position = UDim2.fromScale(0.5, 0.80)
		fuse.Size = UDim2.fromScale(0.34, 0.56)
		fuse.BackgroundTransparency = 1
		fuse.Image = ReactorCfg.Art.FuseCartridge
		fuse.ImageColor3 = if isCooling then Color3.fromRGB(150, 255, 190) else Color3.new(1, 1, 1)
		fuse.ScaleType = Enum.ScaleType.Fit
		fuse.ZIndex = 3
		fuse.Parent = stage

		local dragBtn = Instance.new("TextButton")
		dragBtn.Size = UDim2.fromScale(1, 1)
		dragBtn.BackgroundTransparency = 1
		dragBtn.Text = ""
		dragBtn.ZIndex = 4
		dragBtn.Parent = fuse

		local seated = false
		local latchesDone = 0
		local dragging = false

		local function makeClamp(name: string, xScale: number): TextButton
			local b = Instance.new("TextButton")
			b.Name = name
			b.Visible = false
			b.AnchorPoint = Vector2.new(0.5, 0.5)
			b.Position = UDim2.fromScale(xScale, 0.44)
			b.Size = UDim2.fromScale(0.24, 0.24)
			b.BackgroundColor3 = C.Amber
			b.Font = Enum.Font.GothamBlack
			b.TextScaled = true
			b.TextColor3 = Color3.fromRGB(18, 16, 12)
			b.Text = "ЗАЖАТЬ"
			b.ZIndex = 5
			b.Parent = stage
			addCorner(b, 8)
			return b
		end
		local clampL = makeClamp("ClampL", 0.17)
		local clampR = makeClamp("ClampR", 0.83)

		local function snapIn()
			if seated then
				return
			end
			seated = true
			dragging = false
			fuse.Position = UDim2.fromScale(0.5, 0.44)
			sockStroke.Color = C.Cyan
			clampL.Visible = true
			clampR.Visible = true
			playSfx("ItemPickup", 0.85, 0.95, 1.05)
			setProgress(0.5, C.Cyan)
			hint.Text = "ЗАЩЁЛКНИ ОБЕ СКОБЫ ПО КРАЯМ!"
		end

		for _, b in ipairs({ clampL, clampR }) do
			gameScope:Connect(b.Activated, function()
				if not b.Active then
					return
				end
				b.Active = false
				b.BackgroundColor3 = C.Green
				b.Text = "✓"
				latchesDone += 1
				playSfx("LeverPull", 0.85, 1.1)
				setProgress(0.5 + latchesDone * 0.25, C.Green)
				if latchesDone >= 2 then
					complete()
				end
			end)
		end

		gameScope:Connect(dragBtn.Activated, function()
			if not seated then
				snapIn()
			end
		end)
		gameScope:Connect(dragBtn.InputBegan, function(inp: InputObject)
			if
				not seated
				and (
					inp.UserInputType == Enum.UserInputType.Touch
					or inp.UserInputType == Enum.UserInputType.MouseButton1
				)
			then
				dragging = true
			end
		end)
		gameScope:Connect(UserInputService.InputChanged, function(inp: InputObject)
			if
				not dragging
				or seated
				or (
					inp.UserInputType ~= Enum.UserInputType.Touch
					and inp.UserInputType ~= Enum.UserInputType.MouseMovement
				)
			then
				return
			end
			local relY = (inp.Position.Y - stage.AbsolutePosition.Y)
				/ math.max(1, stage.AbsoluteSize.Y)
			fuse.Position = UDim2.fromScale(0.5, math.clamp(relY, 0.36, 0.85))
			if relY <= 0.50 then
				snapIn()
			end
		end)
		gameScope:Connect(UserInputService.InputEnded, function(inp: InputObject)
			if
				inp.UserInputType == Enum.UserInputType.Touch
				or inp.UserInputType == Enum.UserInputType.MouseButton1
			then
				dragging = false
			end
		end)
	end

	-- --------------------------------------------------------- 4. TURBINE SYNC
	local function turbineHint(assist: boolean?)
		hint.Text = if assist
			then "УСИЛЕНИЕ ХАБА! СЕКТОР 45,6–55,6 Гц РАСШИРЕН"
			else "ПОДКАЧИВАЙ И ДЕРЖИ СТРЕЛКУ В 48–53,2 Гц!"
	end

	local function buildTurbineSync(info: RepairInfo)
		local holdNeed = ReactorCfg.Tactile.TurbineHoldSeconds
		turbineHint(info.Assist)

		local dial = Instance.new("ImageLabel")
		dial.AnchorPoint = Vector2.new(0.5, 0.5)
		dial.Position = UDim2.fromScale(0.5, 0.38)
		dial.Size = UDim2.fromScale(0.76, 0.76)
		dial.BackgroundTransparency = 1
		dial.Image = ReactorCfg.Art.FreqGauge
		dial.ScaleType = Enum.ScaleType.Fit
		dial.ZIndex = 4
		dial.Parent = stage
		local da = Instance.new("UIAspectRatioConstraint")
		da.Parent = dial

		-- Rotating needle scaled proportionally inside the dial face
		local needlePivot = Instance.new("Frame")
		needlePivot.AnchorPoint = Vector2.new(0.5, 0.5)
		needlePivot.Position = UDim2.fromScale(0.5, 0.5)
		needlePivot.Size = UDim2.fromScale(1, 1)
		needlePivot.BackgroundTransparency = 1
		needlePivot.Rotation = -48
		needlePivot.ZIndex = 5
		needlePivot.Parent = dial

		local needle = Instance.new("Frame")
		needle.AnchorPoint = Vector2.new(0.5, 1)
		needle.Position = UDim2.fromScale(0.5, 0.5)
		needle.Size = UDim2.fromScale(0.024, 0.30)
		needle.BackgroundColor3 = C.Red
		needle.BorderSizePixel = 0
		needle.ZIndex = 6
		needle.Parent = needlePivot
		local cap = Instance.new("Frame")
		cap.AnchorPoint = Vector2.new(0.5, 0.5)
		cap.Position = UDim2.fromScale(0.5, 0.5)
		cap.Size = UDim2.fromScale(0.06, 0.06)
		cap.BackgroundColor3 = Color3.fromRGB(38, 36, 32)
		cap.BorderSizePixel = 0
		cap.ZIndex = 7
		cap.Parent = dial
		addCorner(cap, 99)

		local pumpBtn = Instance.new("TextButton")
		pumpBtn.AnchorPoint = Vector2.new(0.5, 1)
		pumpBtn.Position = UDim2.fromScale(0.5, 0.96)
		pumpBtn.Size = UDim2.fromScale(0.68, 0.20)
		pumpBtn.BackgroundColor3 = Color3.fromRGB(36, 86, 56)
		pumpBtn.Font = Enum.Font.GothamBlack
		pumpBtn.TextScaled = true
		pumpBtn.TextColor3 = C.Cream
		pumpBtn.Text = "ПОДКАЧАТЬ ОБОРОТЫ ▲"
		pumpBtn.ZIndex = 5
		pumpBtn.Parent = stage
		addCorner(pumpBtn, 10)
		addStroke(pumpBtn, C.Green, 2.2)

		local rpm = 0.15 -- 0..1 maps 40..60 Hz
		local hold = 0.0
		gameScope:Connect(pumpBtn.Activated, function()
			rpm = math.min(1.0, rpm + 0.19)
			emitSfx("ValveTurn", 0.2, 0.8)
		end)
		gameScope:Connect(RunService.Heartbeat, function(dt: number)
			rpm = math.max(0.0, rpm - 0.30 * dt)
			needlePivot.Rotation = -56 + rpm * 112
			local margin = if info.Assist then 0.12 else 0
			local inGreen = rpm >= ReactorCfg.Tactile.TurbineGreenMin - margin
				and rpm <= ReactorCfg.Tactile.TurbineGreenMax + margin
			local inRed = rpm >= 0.84
			if inGreen then
				hold = math.min(holdNeed, hold + dt)
				modalStroke.Color = C.Green
				setProgress(hold / holdNeed, C.Green)
				if hold >= holdNeed then
					modalStroke.Color = C.Amber
					playSfx("TurbineSyncLock", 0.92, 0.98, 1.02)
					complete()
				end
			elseif inRed then
				hold = math.max(0, hold - dt * 1.4)
				modalStroke.Color = C.Red
				setProgress(hold / holdNeed, C.Red)
				emitNoise()
			else
				hold = math.max(0, hold - dt * 0.35)
				modalStroke.Color = C.Amber
				setProgress(hold / holdNeed, C.Amber)
			end
		end)
	end

	-- -------------------------------------------------------- 5. BREAKER SURGE
	local function buildBreakerSurge()
		local need = ReactorCfg.Tactile.BreakerSurges
		hint.Text =
			string.format("СБРАСЫВАЙ ГОРЯЩИЕ РУБИЛЬНИКИ! (0/%d)", need)

		local switches: { TextButton } = {}
		local strokes: { UIStroke } = {}
		local hotIdx = math.random(1, 4)
		local cleared = 0
		local holding = false
		local holdTime = 0.0
		local mainPhase = false

		for i = 1, 4 do
			local x = 0.14 + (i - 1) * 0.24
			local b = Instance.new("TextButton")
			b.AnchorPoint = Vector2.new(0.5, 0.5)
			b.Position = UDim2.fromScale(x, 0.42)
			b.Size = UDim2.fromScale(0.19, 0.54)
			b.BackgroundColor3 = Color3.fromRGB(38, 40, 42)
			b.Font = Enum.Font.GothamBlack
			b.TextScaled = true
			b.TextColor3 = C.Cream
			b.Text = tostring(i)
			b.Parent = stage
			addCorner(b, 8)
			local st = addStroke(b, C.Brass, 2.2)
			switches[i] = b
			strokes[i] = st
		end

		local mainBtn = Instance.new("TextButton")
		mainBtn.Visible = false
		mainBtn.AnchorPoint = Vector2.new(0.5, 0.5)
		mainBtn.Position = UDim2.fromScale(0.5, 0.50)
		mainBtn.Size = UDim2.fromScale(0.76, 0.46)
		mainBtn.BackgroundColor3 = Color3.fromRGB(36, 92, 54)
		mainBtn.Font = Enum.Font.GothamBlack
		mainBtn.TextScaled = true
		mainBtn.TextColor3 = C.Cream
		mainBtn.Text = "УДЕРЖИВАЙ!\nГЛАВНЫЙ ВВОД"
		mainBtn.Parent = stage
		addCorner(mainBtn, 10)
		addStroke(mainBtn, C.Green, 3)

		local function refreshHot()
			for i = 1, 4 do
				local isHot = (not mainPhase) and (i == hotIdx)
				switches[i].BackgroundColor3 = if isHot
					then Color3.fromRGB(196, 52, 34)
					else Color3.fromRGB(36, 40, 42)
				strokes[i].Color = if isHot then C.Amber else C.Brass
				switches[i].Text = if isHot then "⚡" else tostring(i)
			end
		end
		refreshHot()

		for i = 1, 4 do
			gameScope:Connect(switches[i].Activated, function()
				if mainPhase then
					return
				end
				if i == hotIdx then
					cleared += 1
					playSfx("BreakerSnap", 0.9, 0.95, 1.05)
					setProgress((cleared / need) * 0.72, C.Amber)
					hint.Text = string.format(
						"СБРАСЫВАЙ ГОРЯЩИЕ РУБИЛЬНИКИ! (%d/%d)",
						cleared,
						need
					)
					if cleared >= need then
						mainPhase = true
						for j = 1, 4 do
							switches[j].Visible = false
						end
						mainBtn.Visible = true
						hint.Text = "УДЕРЖИВАЙ ГЛАВНЫЙ ВВОД 1 СЕКУНДУ!"
					else
						local nextI = math.random(1, 3)
						if nextI >= hotIdx then
							nextI += 1
						end
						hotIdx = nextI
						refreshHot()
					end
				else
					playSfx("ShopError", 0.75)
					emitNoise()
				end
			end)
		end

		gameScope:Connect(mainBtn.MouseButton1Down, function()
			holding = true
		end)
		gameScope:Connect(mainBtn.MouseButton1Up, function()
			holding = false
		end)
		gameScope:Connect(mainBtn.InputBegan, function(inp: InputObject)
			if inp.UserInputType == Enum.UserInputType.Touch then
				holding = true
			end
		end)
		gameScope:Connect(mainBtn.InputEnded, function(inp: InputObject)
			if inp.UserInputType == Enum.UserInputType.Touch then
				holding = false
			end
		end)
		-- Освобождение пальца/мыши вне кнопки не приходит в GuiObject.InputEnded,
		-- поэтому сбрасываем удержание глобально, иначе фаза удержания зависает.
		gameScope:Connect(UserInputService.InputEnded, function(inp: InputObject)
			if
				inp.UserInputType == Enum.UserInputType.Touch
				or inp.UserInputType == Enum.UserInputType.MouseButton1
			then
				holding = false
			end
		end)
		gameScope:Connect(UserInputService.WindowFocusReleased, function()
			holding = false
		end)
		gameScope:Connect(RunService.Heartbeat, function(dt: number)
			if not mainPhase then
				return
			end
			if holding then
				holdTime += dt
				local alpha = math.clamp(holdTime / ReactorCfg.Tactile.BreakerHoldSeconds, 0, 1)
				setProgress(0.72 + alpha * 0.28, C.Green)
				if alpha >= 1 then
					playSfx("BreakerSnap", 1.0, 0.92, 0.98)
					complete()
				end
			else
				holdTime = math.max(0, holdTime - dt * 0.6)
				setProgress(
					0.72 + (holdTime / ReactorCfg.Tactile.BreakerHoldSeconds) * 0.28,
					C.Amber
				)
			end
		end)
	end

	local function open(info: RepairInfo)
		if
			current ~= nil
			and current.Zone == info.Zone
			and current.Index == info.Index
			and current.Kind == info.Kind
		then
			-- Update an open dial without resetting RPM or accumulated hold time.
			if info.Kind == "TurbineSync" and current.Assist ~= info.Assist then
				current.Assist = info.Assist
				turbineHint(info.Assist)
			end
			return
		end
		gameScope:Clean()
		stage:ClearAllChildren()
		current = info
		title.Text = info.Label
		modalStroke.Color = C.Amber
		setProgress(0, C.Green)
		modal.Visible = true

		if info.Kind == "Lever" then
			buildLever(info.Assist == true)
		elseif info.Kind == "CoolingLatch" then
			buildFuseLatch(true)
		elseif info.Kind == "FuseLatch" then
			buildFuseLatch(false)
		elseif info.Kind == "TurbineSync" then
			buildTurbineSync(info)
		elseif info.Kind == "BreakerSurge" then
			buildBreakerSurge()
		else
			buildWheel(info.Assist == true)
		end
	end

	return {
		Open = open,
		Close = close,
		IsOpen = function(): boolean
			return current ~= nil
		end,
		Destroy = function()
			rootScope:Clean()
		end,
	}
end

return Tactile
