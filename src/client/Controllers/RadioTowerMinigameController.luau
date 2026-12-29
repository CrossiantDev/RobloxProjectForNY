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

local AudioController = require(script.Parent.AudioController)
local DialogueController = require(script.Parent.DialogueController)
local Office = require(script.Parent.Parent.Util.ReactorOperatorOffice)
local Monitors = require(script.Parent.Parent.Util.ReactorMonitors)
local Tactile = require(script.Parent.Parent.Util.ReactorTactileGames)

local _atlasesPreloaded = false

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
local _prevSonarActive = false
local _waterVolume: BasePart? = nil
local _waterClimbY = 4.4
local rampParams = RaycastParams.new()
rampParams.FilterType = Enum.RaycastFilterType.Include
rampParams.RespectCanCollide = true

local _gui: ScreenGui? = nil
local _noticeLbl: TextLabel? = nil
local _noticeSeq = 0
local _carryBadge: TextLabel? = nil
local _shockBanner: TextLabel? = nil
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
local _liftLoopSound: Sound? = nil
local _currentSubZone = "Zone0_Hub"
local _activeMusicTrack: string? = nil
local _prevShockWarn = false

local SUBZONE_MUSIC: { [string]: string } = {
	Zone0_Hub = "ReactorHub",
	Zone2_Boiler = "ReactorBoiler",
	Zone1_Cooling = "ReactorCooling",
	Zone3_Switchgear = "ReactorSwitchgear",
}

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
	local sfxGroup = SoundService:FindFirstChild("SFX")
	if sfxGroup ~= nil and sfxGroup:IsA("SoundGroup") then
		s.SoundGroup = sfxGroup
	end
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

local function showNotice(_text: string, _isAlert: boolean)
	-- Hints are voiced by Dezhurny; keep HUD free of floating text banners.
	_noticeSeq += 1
	if _noticeLbl ~= nil then
		_noticeLbl.Visible = false
	end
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
	-- Leave room for the admin buttons on a narrow landscape viewport.
	notice.Size = UDim2.fromScale(0.46, 0.065)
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
	carry.Position = UDim2.fromScale(0.5, 0.105)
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

	-- Electric shock warning banner (3.3s Tier-2 CoolingShock countdown, synced with F_RX05)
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
	shock.Text = "⚡ РАЗРЯД ЧЕРЕЗ %.1f с • В ВОЗДУШНЫЙ КАРМАН!"
	shock.Parent = gui
	addCorner(shock, 6)
	addStroke(shock, C.Red, 2)
	_shockBanner = shock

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
	local localPlayer = Players.LocalPlayer
	if localPlayer ~= nil and localPlayer:GetAttribute("IsSpectatorHost") == true then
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
		_activeMusicTrack = "ReactorLift"
		AudioController.SetTrackOverride("ReactorLift", true)
		if _liftLoopSound ~= nil then
			_liftLoopSound.TimePosition = 0
			_liftLoopSound:Play()
		end
		playSfx("MetalDoorOpen", 0.8)
		return
	end

	_active = data.Active == true
	if not _active then
		_waterVolume = nil
		_underwater = false
		_prevUnderwater = false
		_prevSonarActive = false
		_prevShockWarn = false
		_liftRideActive = false
		_seatedPost = nil
		_currentSubZone = "Zone0_Hub"
		_activeMusicTrack = nil
		AudioController.SetTrackOverride(nil)
		if _liftLoopSound ~= nil and _liftLoopSound.IsPlaying then
			_liftLoopSound:Stop()
		end
		setAmbient(nil)
		stopOperator()
		destroyMonitors()
		if _tactile ~= nil then
			_tactile.Close(false)
		end
		if _liftOverlay ~= nil then
			_liftOverlay.Visible = false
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
		_atlasesPreloaded = false
		if typeof(data.Notice) == "string" and data.Notice ~= "" then
			showNotice(data.Notice, data.Result ~= "Victory")
		end
		return
	end

	if not _atlasesPreloaded then
		_atlasesPreloaded = true
		DialogueController.PreloadAtlases({ 2, 3 })
	end

	local sub = tostring(data.SubZone or "Zone0_Hub")
	_currentSubZone = sub
	if not _liftRideActive then
		local desiredTrack = SUBZONE_MUSIC[sub] or "ReactorHub"
		if _activeMusicTrack ~= desiredTrack then
			_activeMusicTrack = desiredTrack
			AudioController.SetTrackOverride(desiredTrack)
		end
	end
	_underwater = data.Underwater == true
	if sub == "Zone1_Cooling" then
		local map = Workspace:FindFirstChild("Map")
		local arena = if map ~= nil then map:FindFirstChild("RadioTowerArena") else nil
		local z1 = if arena ~= nil then arena:FindFirstChild("Zone1_Cooling") else nil
		local wv = if z1 ~= nil then z1:FindFirstChild("WaterVolume") else nil
		if wv ~= nil and wv:IsA("BasePart") then
			if _waterVolume ~= wv then
				_waterVolume = wv
				rampParams.FilterDescendantsInstances = { wv.Parent :: Instance }
			end
			_waterClimbY = (wv.Position.Y + wv.Size.Y * 0.5) - 1.35
		else
			_waterVolume = nil
			_waterClimbY = 4.4
		end
	else
		_waterVolume = nil
	end
	local sonarActive = data.SonarActive == true

	if _underwater and not _prevUnderwater then
		playSfx("WaterSplash", 0.85)
	elseif not _underwater and _prevUnderwater then
		playSfx("AirGasp", 0.85)
	end
	if sonarActive and not _prevSonarActive then
		playSfx("SonarPing", 0.90)
	end
	_prevUnderwater = _underwater
	_prevSonarActive = sonarActive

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

	-- Subtle underwater blur (visibility is controlled by Subnautica fog in LightingController)
	if _waterBlur ~= nil then
		_waterBlur.Enabled = _underwater
		_waterBlur.Size = if _underwater then 3 else 0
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
		local shockActive = warnSec > 0 and sub == "Zone1_Cooling"
		if shockActive and not _prevShockWarn then
			playSfx("ReactorAlarm", 0.72)
		end
		_prevShockWarn = shockActive
		_shockBanner.Visible = shockActive
		if _shockBanner.Visible then
			_shockBanner.Text = string.format(
				"⚡ РАЗРЯД ЧЕРЕЗ %.1f с • В ВОЗДУШНЫЙ КАРМАН!",
				warnSec
			)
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
			local sfxGroup = SoundService:FindFirstChild("SFX")
			if sfxGroup ~= nil and sfxGroup:IsA("SoundGroup") then
				s.SoundGroup = sfxGroup
			end
			s.Parent = SoundService
			_trove:Add(s)
			_zoneAmbSounds[key] = s
		end
	end

	local liftSpec = AudioConfig.Sfx.LiftRideLoop
	if liftSpec ~= nil then
		local ls = Instance.new("Sound")
		ls.Name = "Reactor_LiftRideLoop"
		ls.SoundId = liftSpec.SoundId
		ls.Volume = 0.24
		ls.Looped = true
		local sfxGroup = SoundService:FindFirstChild("SFX")
		if sfxGroup ~= nil and sfxGroup:IsA("SoundGroup") then
			ls.SoundGroup = sfxGroup
		end
		ls.Parent = SoundService
		_trove:Add(ls)
		_liftLoopSound = ls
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
				if _liftLoopSound ~= nil and _liftLoopSound.IsPlaying then
					_liftLoopSound:Stop()
				end
				playSfx("LiftArriveChime", 0.85)
				playSfx("MetalDoorOpen", 0.85)
				if _active then
					local zoneTrack = SUBZONE_MUSIC[_currentSubZone] or "ReactorHub"
					_activeMusicTrack = zoneTrack
					AudioController.SetTrackOverride(zoneTrack)
				end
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
	end)

	-- A server snapshot can arrive several physics frames after crossing the
	-- surface. Use the streamed volume for movement, keeping game state server-side.
	_trove:Connect(RunService.PreSimulation, function(dt: number)
		local water = _waterVolume
		if
			not _active
			or _liftRideActive
			or water == nil
			or water.Parent == nil
			or lp:GetAttribute("IsDowned")
		then
			return
		end
		local char = lp.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local cam = Workspace.CurrentCamera
		if hrp == nil or not hrp:IsA("BasePart") or hum == nil or cam == nil then
			return
		end

		local pos = hrp.Position
		local half = water.Size * 0.5
		local offset = water.CFrame:PointToObjectSpace(pos)
		if
			math.abs(offset.X) > half.X
			or math.abs(offset.Z) > half.Z
			or offset.Y < -half.Y - 2
			or offset.Y > half.Y + 0.65
		then
			return
		end
		local moveDir = hum.MoveDirection
		local surface = water.Position.Y + half.Y
		local climbing = false
		local vy = 1.2 -- gentle neutral buoyancy
		if UserInputService:IsKeyDown(Enum.KeyCode.Space) or hum.Jump then
			vy = 16.5
		elseif moveDir.Magnitude > 0.12 then
			-- Look up while moving forward to rise, look down to dive deep!
			local lookY = cam.CFrame.LookVector.Y
			vy = math.clamp(lookY * 22.0, -16.0, 17.0)
			if pos.Y >= _waterClimbY - 10 and lookY > -0.1 then
				-- Approach the sloped top before the swimmer can pass under its lip.
				local ahead = Vector3.new(pos.X, surface + 6, pos.Z) + moveDir * 9
				local hit = Workspace:Raycast(ahead, Vector3.new(0, -12, 0), rampParams)
				if hit and hit.Instance.Name:match("^Slipway%d+") then
					climbing = true
					vy = math.max(vy, 14)
				end
			end
		end
		local cur = hrp.AssemblyLinearVelocity
		local horizontal = Vector3.new(cur.X, 0, cur.Z):Lerp(moveDir * 14, 1 - 0.9 ^ (60 * dt))
		if climbing and pos.Y < _waterClimbY then
			horizontal = moveDir * 5
		elseif not climbing then
			vy = math.min(vy, (surface - pos.Y) * 8)
		end
		-- Compensate the mean gravity loss over this physics step.
		hrp.AssemblyLinearVelocity = horizontal
			+ Vector3.yAxis * (vy + Workspace.Gravity * dt * 0.5)
	end)
end

function RadioTowerMinigameController.Destroy()
	stopOperator()
	destroyMonitors()
	_trove:Clean()
end

return RadioTowerMinigameController
