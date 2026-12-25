--!strict
-- Minimal atmospheric horror controller for Reactor Block #66.
-- Zero bulky HUD panels or UI swim buttons: diegetic 3-monitor desk lives on the
-- Blender ReactorDispatchDesk, underwater swimming follows camera pitch naturally,
-- lifts play a tense Doors-style enclosed descent/ascent cabin transition.

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local AudioConfig = require(ReplicatedStorage.Shared.Config.AudioConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Trove = require(ReplicatedStorage.Packages.Trove)

local Office = require(script.Parent.Parent.Util.ReactorOperatorOffice)
local Monitors = require(script.Parent.Parent.Util.ReactorMonitors)
local Tactile = require(script.Parent.Parent.Util.ReactorTactileGames)

local RadioTowerMinigameController = {}

local C = {
	Glass = Color3.fromRGB(14, 16, 18),
	Amber = Color3.fromRGB(244, 178, 74),
	Green = Color3.fromRGB(96, 232, 146),
	Red = Color3.fromRGB(238, 78, 66),
	Cyan = Color3.fromRGB(96, 224, 228),
	Cream = Color3.fromRGB(240, 236, 224),
}

local _trove = Trove.new()
local _initialized = false
local _active = false
local _underwater = false
local _prevUnderwater = false
local _prevOxygen = 100

local _gui: ScreenGui? = nil
local _noticeLbl: TextLabel? = nil
local _noticeSeq = 0
local _carryBadge: TextLabel? = nil
local _shockBanner: TextLabel? = nil
local _breathBg: Frame? = nil
local _breathFill: Frame? = nil
local _waterBlur: BlurEffect? = nil
local _exitDeskBtn: TextButton? = nil

-- Doors-style lift cabin transition overlay
local _liftOverlay: Frame? = nil
local _liftTitle: TextLabel? = nil
local _liftDepth: TextLabel? = nil
local _liftLamp: Frame? = nil
local _liftRideActive = false
local _liftEndAt = 0.0
local _liftStartAt = 0.0
local _liftFromDepth = 0
local _liftToDepth = 0

local _zoneAmbSounds: { [string]: Sound } = {}
local _activeAmbKey: string? = nil

local _monitors: Monitors.Kit? = nil
local _tactile: Tactile.Kit? = nil
local _seatedPost: number? = nil

local function sendAction(payload: { [string]: any })
	local evt = RemoteNames.GetEvent(RemoteNames.Events.RadioTowerAction)
	if evt ~= nil then
		evt:FireServer(payload)
	end
end

local function addCorner(inst: Instance, r: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = inst
end

local function addStroke(inst: Instance, col: Color3, thick: number)
	local s = Instance.new("UIStroke")
	s.Color = col
	s.Thickness = thick
	s.Transparency = 0.2
	s.Parent = inst
end

local function playSfx(key: string, volMult: number?)
	local spec = AudioConfig.Sfx[key]
	if spec == nil then
		return
	end
	local s = Instance.new("Sound")
	s.SoundId = spec.SoundId
	s.Volume = spec.Volume * (volMult or 1)
	s.Parent = SoundService
	s:Play()
	task.delay(4.0, function()
		if s.Parent ~= nil then
			s:Destroy()
		end
	end)
end

local function setAmbient(key: string?)
	if _activeAmbKey == key then
		return
	end
	_activeAmbKey = key
	for k, snd in pairs(_zoneAmbSounds) do
		if k == key then
			if not snd.IsPlaying then
				snd:Play()
			end
		elseif snd.IsPlaying then
			snd:Stop()
		end
	end
end

local function showNotice(text: string, isAlert: boolean)
	if _noticeLbl == nil then
		return
	end
	_noticeSeq += 1
	local seq = _noticeSeq
	_noticeLbl.Text = text
	_noticeLbl.BackgroundColor3 = if isAlert then Color3.fromRGB(64, 20, 18) else C.Glass
	_noticeLbl.Visible = true
	task.delay(3.6, function()
		if _noticeSeq == seq and _noticeLbl ~= nil then
			_noticeLbl.Visible = false
		end
	end)
end

local function getDeskScreens(): { BasePart }
	local map = Workspace:FindFirstChild("Map")
	local arena = if map ~= nil then map:FindFirstChild("RadioTowerArena") else nil
	local hub = if arena ~= nil then arena:FindFirstChild("Zone0_Hub") else nil
	local desk = if hub ~= nil then hub:FindFirstChild("ReactorDispatchDesk") else nil
	if desk == nil or not desk:IsA("Model") then
		return {}
	end
	local list: { BasePart } = {}
	for i = 1, 3 do
		local sc = desk:FindFirstChild("Screen" .. i, true)
		if sc ~= nil and sc:IsA("BasePart") then
			table.insert(list, sc)
		end
	end
	return list
end

local function ensureMonitorsBuilt()
	if _monitors ~= nil then
		return
	end
	local screens = getDeskScreens()
	if #screens < 3 then
		return
	end
	_monitors = Monitors.Build(screens, {
		SendAction = sendAction,
		OnExit = function()
			_seatedPost = nil
			if Office.IsActive() then
				Office.Stop()
			end
			if _exitDeskBtn ~= nil then
				_exitDeskBtn.Visible = false
			end
			sendAction({ Kind = "LeaveConsole" })
		end,
		OnFocus = function(idx: number)
			Office.Focus(idx)
		end,
	})
end

local function destroyMonitors()
	if _monitors ~= nil then
		_monitors.Destroy()
		_monitors = nil
	end
end

local function stopOperator()
	if Office.IsActive() then
		Office.Stop()
	end
	if _exitDeskBtn ~= nil then
		_exitDeskBtn.Visible = false
	end
end

local function leaveOperatorAndNotify()
	_seatedPost = nil
	stopOperator()
	sendAction({ Kind = "LeaveConsole" })
end

local function startOperator()
	ensureMonitorsBuilt()
	if Office.IsActive() then
		return
	end
	local screens = Office.Start(leaveOperatorAndNotify, function(_idx: number)
		-- Focus hook reserved for subtle feedback if needed
	end)
	if #screens < 3 then
		return
	end
	if _exitDeskBtn ~= nil then
		_exitDeskBtn.Visible = true
	end
end

local function buildGui(playerGui: PlayerGui)
	local old = playerGui:FindFirstChild("RadioTowerMinigameUI")
	if old ~= nil then
		old:Destroy()
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "RadioTowerMinigameUI"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 14
	gui.Parent = playerGui
	_trove:Add(gui)
	_gui = gui

	-- Minimal transient top ticker (fades out after 3.6 s)
	local notice = Instance.new("TextLabel")
	notice.Name = "NoticeLabel"
	notice.Visible = false
	notice.AnchorPoint = Vector2.new(0.5, 0)
	notice.Position = UDim2.fromScale(0.5, 0.03)
	notice.Size = UDim2.fromScale(0.52, 0.055)
	notice.BackgroundColor3 = C.Glass
	notice.BackgroundTransparency = 0.14
	notice.Font = Enum.Font.GothamBold
	notice.TextScaled = true
	notice.TextWrapped = true
	notice.TextColor3 = C.Cream
	notice.Text = ""
	notice.Parent = gui
	addCorner(notice, 6)
	addStroke(notice, C.Amber, 1.2)
	_noticeLbl = notice

	-- Compact carry indicator (only when carrying green Cooling rod or PN-2 fuse)
	local carry = Instance.new("TextLabel")
	carry.Name = "CarryBadge"
	carry.Visible = false
	carry.AnchorPoint = Vector2.new(0.5, 0)
	carry.Position = UDim2.fromScale(0.5, 0.098)
	carry.Size = UDim2.fromScale(0.32, 0.042)
	carry.BackgroundColor3 = Color3.fromRGB(22, 54, 34)
	carry.BackgroundTransparency = 0.1
	carry.Font = Enum.Font.GothamBold
	carry.TextScaled = true
	carry.TextColor3 = C.Green
	carry.Text = ""
	carry.Parent = gui
	addCorner(carry, 6)
	addStroke(carry, C.Green, 1.4)
	_carryBadge = carry

	-- Electric shock warning banner (only during 2.5s Tier-2 CoolingShock countdown)
	local shock = Instance.new("TextLabel")
	shock.Name = "ShockWarning"
	shock.Visible = false
	shock.AnchorPoint = Vector2.new(0.5, 0)
	shock.Position = UDim2.fromScale(0.5, 0.16)
	shock.Size = UDim2.fromScale(0.56, 0.068)
	shock.BackgroundColor3 = Color3.fromRGB(96, 22, 18)
	shock.BackgroundTransparency = 0.06
	shock.Font = Enum.Font.GothamBlack
	shock.TextScaled = true
	shock.TextColor3 = Color3.fromRGB(255, 228, 128)
	shock.Text = "⚡ РАЗРЯД ПО ВОДЕ • В ВОЗДУШНЫЙ КАРМАН!"
	shock.Parent = gui
	addCorner(shock, 6)
	addStroke(shock, C.Red, 2)
	_shockBanner = shock

	-- Minimal underwater breath bar (no bulky panel, no swim buttons!)
	local bBg = Instance.new("Frame")
	bBg.Name = "BreathBar"
	bBg.Visible = false
	bBg.AnchorPoint = Vector2.new(0.5, 1)
	bBg.Position = UDim2.fromScale(0.5, 0.94)
	bBg.Size = UDim2.fromScale(0.24, 0.018)
	bBg.BackgroundColor3 = Color3.fromRGB(10, 18, 20)
	bBg.BackgroundTransparency = 0.25
	bBg.BorderSizePixel = 0
	bBg.Parent = gui
	addCorner(bBg, 99)
	addStroke(bBg, C.Cyan, 1.2)
	_breathBg = bBg

	local bFill = Instance.new("Frame")
	bFill.Size = UDim2.fromScale(1, 1)
	bFill.BackgroundColor3 = C.Cyan
	bFill.BorderSizePixel = 0
	bFill.Parent = bBg
	addCorner(bFill, 99)
	_breathFill = bFill

	-- Compact button to exit the Blender 3-monitor operator view
	local exitBtn = Instance.new("TextButton")
	exitBtn.Name = "ExitConsoleButton"
	exitBtn.Visible = false
	exitBtn.AnchorPoint = Vector2.new(0, 1)
	exitBtn.Position = UDim2.fromScale(0.02, 0.96)
	exitBtn.Size = UDim2.fromScale(0.18, 0.068)
	exitBtn.BackgroundColor3 = Color3.fromRGB(78, 24, 20)
	exitBtn.Font = Enum.Font.GothamBold
	exitBtn.TextScaled = true
	exitBtn.TextColor3 = C.Cream
	exitBtn.Text = "ВСТАТЬ [Q]"
	exitBtn.Parent = gui
	addCorner(exitBtn, 6)
	addStroke(exitBtn, C.Red, 1.4)
	_exitDeskBtn = exitBtn
	_trove:Connect(exitBtn.Activated, leaveOperatorAndNotify)

	-- Doors-style lift ride transition cabin
	local lift = Instance.new("Frame")
	lift.Name = "LiftRideOverlay"
	lift.Visible = false
	lift.Size = UDim2.fromScale(1, 1)
	lift.BackgroundColor3 = Color3.fromRGB(8, 9, 10)
	lift.BorderSizePixel = 0
	lift.ZIndex = 30
	lift.Parent = gui
	_liftOverlay = lift

	local lamp = Instance.new("Frame")
	lamp.AnchorPoint = Vector2.new(0.5, 0)
	lamp.Position = UDim2.fromScale(0.5, 0.14)
	lamp.Size = UDim2.fromScale(0.32, 0.018)
	lamp.BackgroundColor3 = C.Amber
	lamp.BorderSizePixel = 0
	lamp.ZIndex = 31
	lamp.Parent = lift
	_liftLamp = lamp

	local lTitle = Instance.new("TextLabel")
	lTitle.AnchorPoint = Vector2.new(0.5, 0.5)
	lTitle.Position = UDim2.fromScale(0.5, 0.44)
	lTitle.Size = UDim2.fromScale(0.7, 0.10)
	lTitle.BackgroundTransparency = 1
	lTitle.Font = Enum.Font.GothamBlack
	lTitle.TextScaled = true
	lTitle.TextColor3 = C.Amber
	lTitle.Text = "СПУСК В ШАХТУ"
	lTitle.ZIndex = 31
	lTitle.Parent = lift
	_liftTitle = lTitle

	local lDepth = Instance.new("TextLabel")
	lDepth.AnchorPoint = Vector2.new(0.5, 0.5)
	lDepth.Position = UDim2.fromScale(0.5, 0.56)
	lDepth.Size = UDim2.fromScale(0.5, 0.12)
	lDepth.BackgroundTransparency = 1
	lDepth.Font = Enum.Font.Code
	lDepth.TextScaled = true
	lDepth.TextColor3 = C.Cream
	lDepth.Text = "0 м"
	lDepth.ZIndex = 31
	lDepth.Parent = lift
	_liftDepth = lDepth

	_tactile = Tactile.Create(gui, { SendAction = sendAction })
	_trove:Add(_tactile.Destroy)
end

local function applyState(data: any)
	if typeof(data) ~= "table" then
		return
	end

	-- Handle Doors-style lift ride command
	if typeof(data.LiftRide) == "table" then
		local lr = data.LiftRide
		local dur = math.max(0.4, tonumber(lr.Duration) or 10)
		_liftRideActive = true
		_liftStartAt = os.clock()
		_liftEndAt = _liftStartAt + dur
		_liftFromDepth = tonumber(lr.FromDepth) or 0
		_liftToDepth = tonumber(lr.ToDepth) or -32
		if _liftTitle ~= nil then
			_liftTitle.Text = if lr.Dir == "Down"
				then ("СПУСК: " .. tostring(lr.Title or "ШАХТА"))
				else "ПОДЪЁМ В РЕАКТОРНЫЙ ЗАЛ"
		end
		if _liftOverlay ~= nil then
			_liftOverlay.Visible = true
		end
		if _tactile ~= nil then
			_tactile.Close(false)
		end
		stopOperator()
		playSfx("MetalDoorOpen", 0.8)
		return
	end

	_active = data.Active == true
	if not _active then
		_underwater = false
		_prevUnderwater = false
		_prevOxygen = 100
		_liftRideActive = false
		_seatedPost = nil
		setAmbient(nil)
		stopOperator()
		destroyMonitors()
		if _tactile ~= nil then
			_tactile.Close(false)
		end
		if _liftOverlay ~= nil then
			_liftOverlay.Visible = false
		end
		if _breathBg ~= nil then
			_breathBg.Visible = false
		end
		if _carryBadge ~= nil then
			_carryBadge.Visible = false
		end
		if _shockBanner ~= nil then
			_shockBanner.Visible = false
		end
		if _waterBlur ~= nil then
			_waterBlur.Enabled = false
		end
		if typeof(data.Notice) == "string" and data.Notice ~= "" then
			showNotice(data.Notice, data.Result ~= "Victory")
		end
		return
	end

	local sub = tostring(data.SubZone or "Zone0_Hub")
	_underwater = data.Underwater == true
	local oxy = math.clamp(tonumber(data.Oxygen) or 100, 0, 100)

	if _underwater and not _prevUnderwater then
		playSfx("WaterSplash", 0.85)
	elseif (not _underwater and _prevUnderwater) or (_underwater and oxy - _prevOxygen >= 15) then
		playSfx("AirGasp", 0.85)
	end
	_prevUnderwater = _underwater
	_prevOxygen = oxy

	-- Local zone ambients
	if _underwater then
		setAmbient("AmbUnderwater")
	elseif sub == "Zone3_Switchgear" then
		setAmbient("AmbZone3Hum50")
	elseif sub == "Zone0_Hub" then
		setAmbient("AmbReactorHum")
	else
		setAmbient(nil)
	end

	-- Minimal underwater breath bar
	if _breathBg ~= nil then
		_breathBg.Visible = _underwater
	end
	if _breathFill ~= nil then
		_breathFill.Size = UDim2.fromScale(oxy / 100, 1)
		_breathFill.BackgroundColor3 = if oxy <= 35 then C.Red else C.Cyan
	end
	if _waterBlur ~= nil then
		_waterBlur.Enabled = _underwater
		_waterBlur.Size = if oxy <= 30 then 10 else 6
	end

	-- Compact carry badge
	if _carryBadge ~= nil then
		local ck = data.CarryingKind
		if ck == "CoolingFuse" then
			_carryBadge.Visible = true
			_carryBadge.Text = "ЗЕЛЁНЫЙ СТЕРЖЕНЬ • НЕСИ НАВЕРХ"
			_carryBadge.TextColor3 = C.Green
		elseif ck == "PowerFuse" then
			_carryBadge.Visible = true
			_carryBadge.Text = "ПН-2 В РУКАХ • ИЩИ ЩИТОК"
			_carryBadge.TextColor3 = C.Amber
		else
			_carryBadge.Visible = false
		end
	end

	-- Tier-2 CoolingShock warning
	if _shockBanner ~= nil then
		local warnSec = tonumber(data.ShockWarn) or 0
		_shockBanner.Visible = warnSec > 0 and sub == "Zone1_Cooling"
		if _shockBanner.Visible then
			_shockBanner.Text =
				string.format("⚡ РАЗРЯД ЧЕРЕЗ %.1f с • В КАРМАН!", warnSec)
		end
	end

	-- Keep the 3 physical CRT monitors glowing live throughout the entire round
	ensureMonitorsBuilt()
	if _monitors ~= nil then
		_monitors.Update(data)
	end

	-- Diegetic 3-monitor operator seat sync
	local newPost = if typeof(data.SeatedPost) == "number" then data.SeatedPost else nil
	_seatedPost = newPost
	if _seatedPost ~= nil and data.Phase ~= "LiftDescending" and not _liftRideActive then
		startOperator()
	else
		stopOperator()
	end

	-- Tactile 2D minigame modal
	if _tactile ~= nil then
		if typeof(data.ActiveRepair) == "table" then
			_tactile.Open(data.ActiveRepair)
		elseif _tactile.IsOpen() then
			_tactile.Close(false)
		end
	end

	if typeof(data.Notice) == "string" and data.Notice ~= "" then
		showNotice(data.Notice, data.Alert == true)
	end
end

function RadioTowerMinigameController.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function RadioTowerMinigameController.Start()
	local lp = Players.LocalPlayer
	local pg = lp:WaitForChild("PlayerGui") :: PlayerGui
	buildGui(pg)

	local blur = Instance.new("BlurEffect")
	blur.Name = "ReactorUnderwaterBlur"
	blur.Size = 6
	blur.Enabled = false
	blur.Parent = Lighting
	_trove:Add(blur)
	_waterBlur = blur

	for _, key in ipairs({ "AmbReactorHum", "AmbUnderwater", "AmbZone3Hum50" }) do
		local spec = AudioConfig.Sfx[key]
		if spec ~= nil then
			local s = Instance.new("Sound")
			s.Name = "Reactor_" .. key
			s.SoundId = spec.SoundId
			s.Volume = spec.Volume
			s.Looped = true
			s.Parent = SoundService
			_trove:Add(s)
			_zoneAmbSounds[key] = s
		end
	end

	local stateEvt = RemoteNames.GetEvent(RemoteNames.Events.RadioTowerStateChanged)
	if stateEvt ~= nil then
		_trove:Connect(stateEvt.OnClientEvent, applyState)
	end

	-- Lift cabin animation + lazy monitor retry + natural camera-pitch underwater swimming (no UI buttons!)
	local _nextMonTryAt = 0.0
	_trove:Connect(RunService.Heartbeat, function()
		if _active and _monitors == nil then
			local nowC = os.clock()
			if nowC >= _nextMonTryAt then
				_nextMonTryAt = nowC + 0.5
				ensureMonitorsBuilt()
			end
		end
		if _liftRideActive then
			local now = os.clock()
			if now >= _liftEndAt then
				_liftRideActive = false
				if _liftOverlay ~= nil then
					_liftOverlay.Visible = false
				end
				playSfx("MetalDoorOpen", 0.85)
			else
				local a = math.clamp(
					(now - _liftStartAt) / math.max(0.1, _liftEndAt - _liftStartAt),
					0,
					1
				)
				local curDepth =
					math.floor(_liftFromDepth + (_liftToDepth - _liftFromDepth) * a + 0.5)
				if _liftDepth ~= nil then
					_liftDepth.Text = string.format("%d м", curDepth)
				end
				if _liftLamp ~= nil then
					_liftLamp.BackgroundTransparency = if math.sin(now * 19) > 0.78
						then 0.72
						else 0.05
				end
			end
		end

		if not _active or not _underwater then
			return
		end
		local char = lp.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local cam = Workspace.CurrentCamera
		if hrp == nil or not hrp:IsA("BasePart") or hum == nil or cam == nil then
			return
		end

		local moveDir = hum.MoveDirection
		local vy = 1.2 -- gentle neutral buoyancy
		if UserInputService:IsKeyDown(Enum.KeyCode.Space) or hum.Jump then
			vy = 16.5
		elseif moveDir.Magnitude > 0.12 then
			-- Look up while moving forward to rise, look down to dive deep!
			local lookY = cam.CFrame.LookVector.Y
			vy = math.clamp(lookY * 22.0, -16.0, 17.0)
			if hrp.Position.Y >= 4.4 and lookY > -0.1 then
				vy = math.max(vy, 11.0) -- effortless climb onto perimeter deck
			end
		end
		local cur = hrp.AssemblyLinearVelocity
		hrp.AssemblyLinearVelocity =
			Vector3.new(cur.X * 0.90 + moveDir.X * 1.4, vy, cur.Z * 0.90 + moveDir.Z * 1.4)
	end)
end

function RadioTowerMinigameController.Destroy()
	stopOperator()
	destroyMonitors()
	_trove:Clean()
end

return RadioTowerMinigameController
