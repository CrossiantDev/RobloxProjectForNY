--!strict
-- Вид изнутри шкафа (через вентиляционные жалюзи), шкала воздуха O2 и
-- ритмичная миниигра «ЗАДЕРЖИ ДЫХАНИЕ», когда Дежурный проходит рядом.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local LockerView = {}

type SendAction = (payload: { [string]: any }) -> ()

local BREATH_SPEED = 1.15
local BREATH_ZONE_WIDTH = 0.28
local BREATH_TIMEOUT = 4.2

local function findLocker(name: string): BasePart?
	if name == "" then
		return nil
	end
	local map = Workspace:FindFirstChild("Map")
	local wh = if map ~= nil then map:FindFirstChild("Warehouse") else nil
	local wi = if wh ~= nil then wh:FindFirstChild("WarehouseInteractables") else nil
	local part = if wi ~= nil then wi:FindFirstChild(name) else nil
	return if part ~= nil and part:IsA("BasePart") then part else nil
end

function LockerView.Attach(playerGui: PlayerGui, send: SendAction, scope: any)
	local lp = Players.LocalPlayer

	local gui = Instance.new("ScreenGui")
	gui.Name = "WarehouseLockerUI"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.DisplayOrder = 22
	gui.Enabled = false
	gui.Parent = playerGui
	scope:Add(gui)

	-- Тёмная рамка шкафа + горизонтальные прорези-жалюзи
	local vignette = Instance.new("Frame")
	vignette.Name = "Vignette"
	vignette.Size = UDim2.fromScale(1, 1)
	vignette.BackgroundColor3 = Color3.fromRGB(4, 6, 8)
	vignette.BackgroundTransparency = 0.55
	vignette.BorderSizePixel = 0
	vignette.Parent = gui

	for i = 1, 5 do
		local bar = Instance.new("Frame")
		bar.Name = "Louver_" .. i
		bar.Position = UDim2.fromScale(0, (i - 1) * 0.2)
		bar.Size = UDim2.fromScale(1, 0.045)
		bar.BackgroundColor3 = Color3.fromRGB(8, 12, 14)
		bar.BackgroundTransparency = 0.25
		bar.BorderSizePixel = 0
		bar.Parent = gui
	end

	-- Шкала воздуха O2 (сверху по центру)
	local airPanel = Instance.new("Frame")
	airPanel.Name = "AirPanel"
	airPanel.AnchorPoint = Vector2.new(0.5, 0)
	airPanel.Position = UDim2.fromScale(0.5, 0.04)
	airPanel.Size = UDim2.fromScale(0.42, 0.085)
	airPanel.BackgroundColor3 = Color3.fromRGB(12, 18, 20)
	airPanel.BackgroundTransparency = 0.15
	airPanel.BorderSizePixel = 0
	airPanel.Parent = gui
	local airSizeLimit = Instance.new("UISizeConstraint")
	airSizeLimit.MinSize = Vector2.new(220, 48)
	airSizeLimit.MaxSize = Vector2.new(420, 68)
	airSizeLimit.Parent = airPanel
	local airStroke = Instance.new("UIStroke")
	airStroke.Color = Color3.fromRGB(84, 168, 168)
	airStroke.Thickness = 2
	airStroke.Parent = airPanel

	local airLabel = Instance.new("TextLabel")
	airLabel.Name = "AirLabel"
	airLabel.Position = UDim2.fromScale(0.04, 0.06)
	airLabel.Size = UDim2.fromScale(0.92, 0.48)
	airLabel.BackgroundTransparency = 1
	airLabel.Font = Enum.Font.Code
	airLabel.TextColor3 = Color3.fromRGB(224, 238, 234)
	airLabel.TextScaled = true
	airLabel.Text = "ВОЗДУХ В ШКАФУ: 100%"
	airLabel.Parent = airPanel

	local airTrack = Instance.new("Frame")
	airTrack.Name = "AirTrack"
	airTrack.Position = UDim2.fromScale(0.04, 0.62)
	airTrack.Size = UDim2.fromScale(0.92, 0.24)
	airTrack.BackgroundColor3 = Color3.fromRGB(28, 36, 40)
	airTrack.BorderSizePixel = 0
	airTrack.Parent = airPanel

	local airFill = Instance.new("Frame")
	airFill.Name = "AirFill"
	airFill.Size = UDim2.fromScale(1, 1)
	airFill.BackgroundColor3 = Color3.fromRGB(98, 206, 178)
	airFill.BorderSizePixel = 0
	airFill.Parent = airTrack

	-- Миниигра тишины (появляется, когда Дежурный близко)
	local breathPanel = Instance.new("Frame")
	breathPanel.Name = "BreathMinigame"
	breathPanel.Visible = false
	breathPanel.AnchorPoint = Vector2.new(0.5, 0.5)
	breathPanel.Position = UDim2.fromScale(0.5, 0.56)
	breathPanel.Size = UDim2.fromScale(0.56, 0.26)
	breathPanel.BackgroundColor3 = Color3.fromRGB(16, 12, 14)
	breathPanel.BackgroundTransparency = 0.12
	breathPanel.BorderSizePixel = 0
	breathPanel.Parent = gui
	local breathLimit = Instance.new("UISizeConstraint")
	breathLimit.MinSize = Vector2.new(280, 145)
	breathLimit.MaxSize = Vector2.new(480, 210)
	breathLimit.Parent = breathPanel
	local breathStroke = Instance.new("UIStroke")
	breathStroke.Color = Color3.fromRGB(214, 72, 62)
	breathStroke.Thickness = 2
	breathStroke.Parent = breathPanel

	local breathTitle = Instance.new("TextLabel")
	breathTitle.Position = UDim2.fromScale(0.04, 0.06)
	breathTitle.Size = UDim2.fromScale(0.92, 0.24)
	breathTitle.BackgroundTransparency = 1
	breathTitle.Font = Enum.Font.GothamBold
	breathTitle.TextColor3 = Color3.fromRGB(238, 92, 82)
	breathTitle.TextScaled = true
	breathTitle.Text = "ДЕЖУРНЫЙ РЯДОМ · ЗАДЕРЖИ ДЫХАНИЕ!"
	breathTitle.Parent = breathPanel

	local barTrack = Instance.new("Frame")
	barTrack.Position = UDim2.fromScale(0.06, 0.36)
	barTrack.Size = UDim2.fromScale(0.88, 0.16)
	barTrack.BackgroundColor3 = Color3.fromRGB(34, 28, 30)
	barTrack.BorderSizePixel = 0
	barTrack.Parent = breathPanel

	local calmZone = Instance.new("Frame")
	calmZone.Position = UDim2.fromScale(0.36, 0)
	calmZone.Size = UDim2.fromScale(BREATH_ZONE_WIDTH, 1)
	calmZone.BackgroundColor3 = Color3.fromRGB(82, 206, 146)
	calmZone.BorderSizePixel = 0
	calmZone.Parent = barTrack

	local cursor = Instance.new("Frame")
	cursor.AnchorPoint = Vector2.new(0.5, 0.5)
	cursor.Position = UDim2.fromScale(0.1, 0.5)
	cursor.Size = UDim2.fromScale(0.035, 1.35)
	cursor.BackgroundColor3 = Color3.fromRGB(246, 236, 202)
	cursor.BorderSizePixel = 0
	cursor.Parent = barTrack

	local holdBtn = Instance.new("TextButton")
	holdBtn.Name = "HoldBreathButton"
	holdBtn.AnchorPoint = Vector2.new(0.5, 1)
	holdBtn.Position = UDim2.fromScale(0.5, 0.94)
	holdBtn.Size = UDim2.fromScale(0.68, 0.36)
	holdBtn.BackgroundColor3 = Color3.fromRGB(218, 168, 72)
	holdBtn.TextColor3 = Color3.fromRGB(16, 18, 20)
	holdBtn.Font = Enum.Font.GothamBold
	holdBtn.TextScaled = true
	holdBtn.Text = "ТИХО (ПРОБЕЛ / ТАП)"
	holdBtn.AutoButtonColor = true
	holdBtn.Parent = breathPanel
	local holdLimit = Instance.new("UISizeConstraint")
	holdLimit.MinSize = Vector2.new(180, 52)
	holdLimit.Parent = holdBtn

	-- Кнопка выхода из шкафа (снизу по центру, крупная для телефона)
	local exitBtn = Instance.new("TextButton")
	exitBtn.Name = "ExitLockerButton"
	exitBtn.AnchorPoint = Vector2.new(0.5, 1)
	exitBtn.Position = UDim2.fromScale(0.5, 0.94)
	exitBtn.Size = UDim2.fromScale(0.38, 0.1)
	exitBtn.BackgroundColor3 = Color3.fromRGB(28, 42, 46)
	exitBtn.TextColor3 = Color3.fromRGB(232, 236, 234)
	exitBtn.Font = Enum.Font.GothamBold
	exitBtn.TextScaled = true
	exitBtn.Text = "ВЫЙТИ ИЗ ШКАФА (Q)"
	exitBtn.Parent = gui
	local exitLimit = Instance.new("UISizeConstraint")
	exitLimit.MinSize = Vector2.new(200, 52)
	exitLimit.MaxSize = Vector2.new(360, 68)
	exitLimit.Parent = exitBtn
	local exitStroke = Instance.new("UIStroke")
	exitStroke.Color = Color3.fromRGB(108, 178, 174)
	exitStroke.Thickness = 2
	exitStroke.Parent = exitBtn

	local active = false
	local savedCamType: Enum.CameraType? = nil
	local savedFov: number? = nil
	local breathPhase = 0
	local zoneStart = 0.36
	local breathDeadline = 0
	local breathActive = false
	local swayTime = 0

	local function resetBreathBeat()
		zoneStart = 0.15 + math.random() * (0.7 - BREATH_ZONE_WIDTH)
		calmZone.Position = UDim2.fromScale(zoneStart, 0)
		breathDeadline = os.clock() + BREATH_TIMEOUT
	end

	local function attemptBreath()
		if not active or not breathActive then
			return
		end
		local pos = 0.5 + 0.5 * math.sin(breathPhase)
		local ok = pos >= zoneStart and pos <= (zoneStart + BREATH_ZONE_WIDTH)
		send({ Action = "LockerBreathResult", Success = ok })
		if ok then
			resetBreathBeat()
		else
			breathActive = false
			breathPanel.Visible = false
		end
	end

	scope:Connect(holdBtn.Activated, attemptBreath)
	scope:Connect(exitBtn.Activated, function()
		if active then
			send({ Action = "ExitLocker" })
		end
	end)

	scope:Connect(UserInputService.InputBegan, function(input: InputObject, processed: boolean)
		if processed or not active or UserInputService:GetFocusedTextBox() ~= nil then
			return
		end
		if input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.E then
			if breathActive then
				attemptBreath()
			end
		elseif input.KeyCode == Enum.KeyCode.Q or input.KeyCode == Enum.KeyCode.F then
			send({ Action = "ExitLocker" })
		end
	end)

	local function setHidingActive(isHiding: boolean)
		if active == isHiding then
			return
		end
		active = isHiding
		gui.Enabled = isHiding
		local cam = Workspace.CurrentCamera
		if isHiding then
			swayTime = 0
			breathActive = false
			breathPanel.Visible = false
			if cam ~= nil then
				savedCamType = cam.CameraType
				savedFov = cam.FieldOfView
				cam.CameraType = Enum.CameraType.Scriptable
				cam.FieldOfView = 64
			end
		else
			breathActive = false
			breathPanel.Visible = false
			if cam ~= nil then
				cam.CameraType = savedCamType or Enum.CameraType.Custom
				cam.FieldOfView = savedFov or 70
			end
			savedCamType = nil
			savedFov = nil
		end
	end

	scope:Connect(lp:GetAttributeChangedSignal("IsHiding"), function()
		setHidingActive(lp:GetAttribute("IsHiding") == true)
	end)

	scope:Connect(RunService.RenderStepped, function(dt: number)
		if not active then
			return
		end
		swayTime += dt
		local airRaw = lp:GetAttribute("LockerAir")
		local air = if typeof(airRaw) == "number" then math.clamp(airRaw, 0, 100) else 100
		airLabel.Text = string.format("ВОЗДУХ В ШКАФУ: %d%%", math.floor(air + 0.5))
		airFill.Size = UDim2.fromScale(air / 100, 1)
		if air <= 25 then
			airFill.BackgroundColor3 = Color3.fromRGB(224, 68, 58)
			vignette.BackgroundTransparency = 0.25 + 0.12 * math.sin(swayTime * 8)
		elseif air <= 50 then
			airFill.BackgroundColor3 = Color3.fromRGB(224, 174, 72)
			vignette.BackgroundTransparency = 0.45
		else
			airFill.BackgroundColor3 = Color3.fromRGB(98, 206, 178)
			vignette.BackgroundTransparency = 0.58
		end

		local near = lp:GetAttribute("LockerMonsterNear") == true
		if near and not breathActive then
			breathActive = true
			breathPanel.Visible = true
			resetBreathBeat()
		elseif not near and breathActive then
			breathActive = false
			breathPanel.Visible = false
		end

		if breathActive then
			breathPhase += dt * BREATH_SPEED * math.pi
			local pos = 0.5 + 0.5 * math.sin(breathPhase)
			cursor.Position = UDim2.fromScale(pos, 0.5)
			if os.clock() >= breathDeadline then
				send({ Action = "LockerBreathResult", Success = false })
				breathActive = false
				breathPanel.Visible = false
			end
		end

		local lockerName = lp:GetAttribute("HidingLockerName")
		local locker = if typeof(lockerName) == "string" then findLocker(lockerName) else nil
		local cam = Workspace.CurrentCamera
		if locker ~= nil and cam ~= nil then
			local eye = locker.Position + Vector3.new(0, 1.85, 0) + locker.CFrame.LookVector * 0.65
			local yawSway = math.sin(swayTime * 1.4) * math.rad(4)
			local pitchSway = math.sin(swayTime * 2.3) * math.rad(1.4)
			local baseCF = CFrame.lookAt(eye, eye + locker.CFrame.LookVector * 12)
			cam.CFrame = baseCF * CFrame.Angles(pitchSway, yawSway, 0)
		end
	end)

	setHidingActive(lp:GetAttribute("IsHiding") == true)
end

return LockerView
