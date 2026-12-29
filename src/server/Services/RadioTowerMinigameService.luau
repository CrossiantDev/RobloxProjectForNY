--!strict
-- Reactor Block #66 (Reworked):
-- Sequential 3-zone progression (Boiler -> Cooling -> Switchgear) via Doors-style lifts.
-- Progress persists across field wipes. 0-2 operators stay at the Blender 3-monitor
-- ReactorDispatchDesk in Zone0_Hub with tiered support abilities (Tier 1 at 1+, Tier 2 at 2).

local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local AudioConfig = require(ReplicatedStorage.Shared.Config.AudioConfig)
local MinigameConfig = require(ReplicatedStorage.Shared.Config.MinigameConfig)
local ReactorCfg = require(ReplicatedStorage.Shared.Config.Reactor66Config)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Trove = require(ReplicatedStorage.Packages.Trove)

local DialogueService = require(script.Parent.DialogueService)
local EconomyService = require(script.Parent.EconomyService)
local GameStateService = require(script.Parent.GameStateService)
local NoiseService = require(script.Parent.NoiseService)
local ReviveService = require(script.Parent.ReviveService)
local Drive = require(script.Parent.Parent.Util.MonsterDrive)
local RoundClock = require(script.Parent.Parent.Util.RoundClock)
local RoundLifecycle = require(script.Parent.Parent.Util.RoundLifecycle)
local CombatGeometry = require(script.Parent.Parent.Util.CombatGeometry)
local ReactorMotion = require(script.Parent.Parent.Util.ReactorMotion)
local addCoolantVictim = require(script.Parent.Parent.Util.CoolantVictim)

local RadioTowerMinigameService = {}

local RT_CFG = MinigameConfig.RadioTower

type Phase = "Hub" | "Boarding" | "LiftDescending" | "InZone" | "LiftReturning"

type TaskNode = {
	Index: number,
	Zone: string,
	Kind: string, -- "Wheel" | "Lever" | "CoolingFuse" | "CoolingBox" | "FuseLatch" | "TurbineSync" | "BreakerSurge"
	Label: string,
	Part: BasePart,
	Prompt: ProximityPrompt,
	Highlight: Highlight?,
	Completed: boolean,
	PanelNumber: number?,
}

type MonsterEntry = {
	Zone: string,
	Model: Model,
	Root: BasePart,
	Humanoid: Humanoid?,
	Waypoints: { Vector3 },
	TargetIndex: number,
	StunUntil: number,
	KillUntil: number,
	PeekUntil: number,
	RunStartUntil: number,
	HadTarget: boolean,
	LastSeenAt: number,
	AlertPos: Vector3?,
	AlertUntil: number,
	SawHiddenUntil: { [Player]: number },
	LastPathAt: number,
	PathPoints: { Vector3 },
	PathIdx: number,
	IsUnderwater: boolean,
	IsBeacon: boolean,
	SpotLights: { SpotLight },
	Swim: ReactorMotion.Swim?,
	Grip: ReactorMotion.Grip?,
	KillToken: number,
	KillStart: number,
	KillVictim: Player?,
	NextLungeAt: number,
	LastLungeAt: number,
	LastProgressAt: number,
	ProgressPos: Vector3,
	DisengageUntil: number,
	PeekGoal: Vector3?,
	Clicked: boolean,
}

type PortalRef = {
	ZoneId: string,
	Order: number,
	Barrier: BasePart,
	SignLabel: TextLabel,
	Prompt: ProximityPrompt,
	Strip: BasePart,
}

local _serviceTrove = Trove.new()
local _roundTrove: any = nil
local _zoneTrove: any = nil
local _initialized = false
local _active = false

local _participants: { Player } = {}
local _phase: Phase = "Hub"
local _completedZones: { [string]: boolean } = {}
local _currentStageIdx = 1
local _activeZone: string? = nil
local _fieldPlayers: { Player } = {}
local _boardedSet: { [Player]: boolean } = {}
local _boardingDeadline = 0.0
local _evacuating = false
local _descentEpoch = 0
local _evacEpoch = 0

local _seatedHelpers: { [Player]: number } = {} -- player -> post 1 or 2
local _zoneVolumes: { [string]: BasePart } = {}
local _safeZones: { [string]: BasePart } = {}
local _airPockets: { BasePart } = {}
local _hidingSpots: { BasePart } = {}
local _waterVolume: BasePart? = nil
local _steamEmitters: { ParticleEmitter } = {}
local _flashLamps: { Light } = {}
local _flashBaseBrightness: { [Light]: number } = {}
local _portals: { [string]: PortalRef } = {}

local _coreGlow: BasePart? = nil
local _coreLight: PointLight? = nil
local _boardTitle: TextLabel? = nil
local _boardZ1: TextLabel? = nil
local _boardZ2: TextLabel? = nil
local _boardZ3: TextLabel? = nil
local _boardCode: TextLabel? = nil

-- Active zone objectives
local _activeTasks: { TaskNode } = {}
local _coolingFuses: { [number]: BasePart } = {}
local _coolingBoxes: { TaskNode } = {}
local _coolingCarriedBy: { [Player]: number } = {}
local _coolingInserted = 0
local _coolingNeeded = 0
local _switchgearTargetPanel: number? = nil
local _rxFirstDownSpoken = false
local _rxDispatchSpoken = false
local _rxLastZoneSpoken = false
local _rxHumSpoken = false
local _rxZoneIntroSpoken: { [string]: boolean } = {}
local _rxLastBeaconWarnAt = 0
local _switchgearFusePart: BasePart? = nil
local _switchgearFuseCarrier: Player? = nil
local _switchgearDone = { Fuse = false, Turbine = false, Breaker = false }
local _switchgearEmergencyNote: TextLabel? = nil
local _fusePanelNodes: { TaskNode } = {}

-- Helper ability cooldowns & active buffs
local _tier1ReadyAt = 0.0
local _tier2ReadyAt = 0.0
local _steamSuppressedUntil = 0.0
local _boilerBoostUntil = 0.0
local _sonarHighlightUntil = 0.0
local _turbineAssistUntil = 0.0
local _shockWarnUntil = 0.0
local _lastShocker: Player? = nil

-- Per-player state
local _playerSubZone: { [Player]: string } = {}
local _playerUnderwater: { [Player]: boolean } = {}
local _shockSlowUntil: { [Player]: number } = {}
local _playerRepairing: { [Player]: { Zone: string, Index: number, Kind: string, Label: string, Assist: boolean? }? } =
	{}

-- Active zone monster (only 1 monster spawned at a time for current zone!)
local _monster: MonsterEntry? = nil

-- Forward declarations
local broadcastState: (extra: { [string]: any }?) -> ()
local enterZone: (zoneId: string) -> ()
local evacuateFieldTeam: (reason: string, completedCurrent: boolean) -> ()
local finishRound: (victory: boolean, reason: string) -> ()
local cancelMonsterKill: (MonsterEntry, boolean) -> ()
local stepContact: (MonsterEntry, number, number) -> ()

local function isParticipant(player: Player): boolean
	for _, p in ipairs(_participants) do
		if p == player then
			return true
		end
	end
	return false
end

local function isInField(player: Player): boolean
	for _, p in ipairs(_fieldPlayers) do
		if p == player then
			return true
		end
	end
	return false
end

local function getArena(): Instance?
	local map = Workspace:FindFirstChild("Map")
	return if map ~= nil then map:FindFirstChild("RadioTowerArena") else nil
end

local function findBasePart(inst: Instance): BasePart?
	if inst:IsA("BasePart") then
		return inst
	end
	if inst:IsA("Model") and inst.PrimaryPart ~= nil then
		return inst.PrimaryPart
	end
	return inst:FindFirstChildWhichIsA("BasePart", true)
end

local function isInsidePart(pos: Vector3, part: BasePart, padY: number?): boolean
	local lp = part.CFrame:PointToObjectSpace(pos)
	local half = part.Size * 0.5
	local py = padY or 0
	return math.abs(lp.X) <= half.X and math.abs(lp.Y) <= (half.Y + py) and math.abs(lp.Z) <= half.Z
end

local function playSoundAt(part: BasePart, soundId: string, volume: number, speed: number?)
	local s = Instance.new("Sound")
	s.SoundId = soundId
	s.Volume = volume
	s.PlaybackSpeed = speed or 1
	s.RollOffMaxDistance = 140
	s.Parent = part
	s:Play()
	task.delay(4.0, function()
		if s.Parent ~= nil then
			s:Destroy()
		end
	end)
end

local function ensureAnimFolderReplicated(folderName: string)
	local existing = ReplicatedStorage:FindFirstChild(folderName)
	local assets = ServerStorage:FindFirstChild("Assets")
	local src = if assets ~= nil then assets:FindFirstChild(folderName) else nil
	local folder = existing or (src and src:Clone())
	if folder then
		if folderName == "Beacon66Animations" then
			ReactorMotion.splitBeacon(folder)
		elseif folderName == "CoolantEel66Animations" then
			addCoolantVictim(folder)
		end
		folder:SetAttribute("ExpectedInstances", #folder:GetDescendants())
		if not existing then
			folder.Parent = ReplicatedStorage
		end
	end
end

local function getCurrentUnlockedZoneId(): string?
	return ReactorCfg.ZoneOrder[_currentStageIdx]
end

local function getCompletedCount(): number
	local n = 0
	for _, zId in ipairs(ReactorCfg.ZoneOrder) do
		if _completedZones[zId] then
			n += 1
		end
	end
	return n
end

local function getHelperCount(): number
	local count = 0
	for p in pairs(_seatedHelpers) do
		if
			p.Parent == Players
			and isParticipant(p)
			and not ReviveService.IsDowned(p)
			and not isInField(p)
			and (_playerSubZone[p] or "Zone0_Hub") == "Zone0_Hub"
		then
			count += 1
		end
	end
	return math.min(2, count)
end

local function normalizeInZone(zoneId: string, pos: Vector3): (number, number)
	local vol = _zoneVolumes[zoneId]
	if vol == nil then
		return 0.5, 0.5
	end
	local lp = vol.CFrame:PointToObjectSpace(pos)
	local nx = 0.5 + (lp.X / math.max(1, vol.Size.X))
	local ny = 0.5 + (lp.Z / math.max(1, vol.Size.Z))
	return math.clamp(nx, 0.04, 0.96), math.clamp(ny, 0.06, 0.94)
end

local function updatePortalsAndBoard()
	local unlocked = getCurrentUnlockedZoneId()
	local canBoard = (_phase == "Hub" or _phase == "Boarding")
	for _, zId in ipairs(ReactorCfg.ZoneOrder) do
		local pr = _portals[zId]
		if pr ~= nil then
			local done = _completedZones[zId] == true
			local isOpen = canBoard and unlocked == zId and not done
			pr.Barrier.CanCollide = not isOpen
			pr.Prompt.Enabled = isOpen
			if done then
				pr.SignLabel.Text = pr.Order
					.. ". "
					.. ReactorCfg.Zones[zId].Title
					.. "\nПРОЙДЕНО ✓"
				pr.SignLabel.TextColor3 = Color3.fromRGB(112, 232, 152)
				pr.Strip.Color = Color3.fromRGB(58, 210, 118)
			elseif isOpen then
				pr.SignLabel.Text = pr.Order
					.. ". "
					.. ReactorCfg.Zones[zId].Title
					.. "\nОТКРЫТ — ВХОД"
				pr.SignLabel.TextColor3 = Color3.fromRGB(250, 198, 92)
				pr.Strip.Color = Color3.fromRGB(246, 178, 66)
			else
				pr.SignLabel.Text = pr.Order
					.. ". "
					.. ReactorCfg.Zones[zId].Title
					.. "\nЗАКРЫТ"
				pr.SignLabel.TextColor3 = Color3.fromRGB(210, 82, 72)
				pr.Strip.Color = Color3.fromRGB(172, 46, 40)
			end
		end
	end

	local doneCnt = getCompletedCount()
	local pct = doneCnt / 3
	if _coreLight ~= nil then
		_coreLight.Brightness = 1.4 + pct * 4.0
		_coreLight.Range = 30 + pct * 34
		_coreLight.Color =
			Color3.fromRGB(255, math.floor(140 + pct * 80), math.floor(62 + pct * 70))
	end
	if _coreGlow ~= nil then
		_coreGlow.Color = Color3.fromRGB(255, math.floor(118 + pct * 96), math.floor(46 + pct * 72))
	end

	if _boardTitle ~= nil then
		_boardTitle.Text = string.format("РЕАКТОР №66 • %d/3 ЗОН", doneCnt)
	end
	local function setLine(lbl: TextLabel?, zId: string, num: string)
		if lbl == nil then
			return
		end
		local meta = ReactorCfg.Zones[zId]
		if _completedZones[zId] then
			lbl.Text = num .. " " .. meta.Title .. ": ВОССТАНОВЛЕНА"
			lbl.TextColor3 = Color3.fromRGB(112, 232, 152)
		elseif _activeZone == zId then
			lbl.Text = num .. " " .. meta.Title .. ": ГРУППА ВНУТРИ"
			lbl.TextColor3 = Color3.fromRGB(255, 192, 74)
		elseif unlocked == zId then
			lbl.Text = num .. " " .. meta.Title .. ": ГОТОВА К СПУСКУ"
			lbl.TextColor3 = Color3.fromRGB(110, 224, 232)
		else
			lbl.Text = num .. " " .. meta.Title .. ": ЗАБЛОКИРОВАНА"
			lbl.TextColor3 = Color3.fromRGB(154, 162, 172)
		end
	end
	setLine(_boardZ1, "Zone2_Boiler", "01")
	setLine(_boardZ2, "Zone1_Cooling", "02")
	setLine(_boardZ3, "Zone3_Switchgear", "03")

	if _boardCode ~= nil then
		if
			_activeZone == "Zone3_Switchgear"
			and _switchgearTargetPanel ~= nil
			and not _switchgearDone.Fuse
		then
			_boardCode.Text = string.format("ЩИТОК № %d", _switchgearTargetPanel)
			_boardCode.TextColor3 = Color3.fromRGB(255, 78, 66)
		else
			_boardCode.Text = "ЩИТОК № —"
			_boardCode.TextColor3 = Color3.fromRGB(142, 152, 146)
		end
	end
	if _switchgearEmergencyNote ~= nil then
		local needSoloNote = _activeZone == "Zone3_Switchgear"
			and _switchgearTargetPanel ~= nil
			and not _switchgearDone.Fuse
			and getHelperCount() == 0
		_switchgearEmergencyNote.Text = if needSoloNote
			then string.format(
				"АВАРИЙНЫЙ ШИЛЬДИК:\nЩИТОК № %d",
				_switchgearTargetPanel :: number
			)
			else "СВЕРЬСЯ С ТАБЛО В ХАБЕ"
	end
end

local function buildMapDots(
	includeMonster: boolean
): { { X: number, Y: number, Kind: string, Tag: string? } }
	local dots: { { X: number, Y: number, Kind: string, Tag: string? } } = {}
	local zId = _activeZone
	if zId == nil then
		return dots
	end
	for _, p in ipairs(_fieldPlayers) do
		local hrp = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
		if hrp ~= nil and hrp:IsA("BasePart") then
			local nx, ny = normalizeInZone(zId, hrp.Position)
			table.insert(
				dots,
				{ X = nx, Y = ny, Kind = "Player", Tag = string.sub(p.DisplayName, 1, 6) }
			)
		end
	end
	for _, t in ipairs(_activeTasks) do
		if not t.Completed and t.Part.Parent ~= nil then
			local nx, ny = normalizeInZone(zId, t.Part.Position)
			local kind = if zId == "Zone1_Cooling" then "Fuse" else "Goal"
			table.insert(dots, { X = nx, Y = ny, Kind = kind, Tag = nil })
		end
	end
	for _, fuse in pairs(_coolingFuses) do
		if fuse.Parent ~= nil then
			local nx, ny = normalizeInZone(zId, fuse.Position)
			table.insert(dots, { X = nx, Y = ny, Kind = "Fuse", Tag = nil })
		end
	end
	if _switchgearFusePart ~= nil and _switchgearFusePart.Parent ~= nil then
		local nx, ny = normalizeInZone(zId, _switchgearFusePart.Position)
		table.insert(dots, { X = nx, Y = ny, Kind = "Fuse", Tag = "ПН-2" })
	end
	if includeMonster and _monster ~= nil and _monster.Root.Parent ~= nil then
		local nx, ny = normalizeInZone(zId, _monster.Root.Position)
		table.insert(dots, { X = nx, Y = ny, Kind = "Monster", Tag = "ВРАГ" })
	end
	return dots
end

broadcastState = function(extra: { [string]: any }?)
	local evt = RemoteNames.GetEvent(RemoteNames.Events.RadioTowerStateChanged)
	if evt == nil then
		return
	end
	local now = RoundClock.Now()
	local helperCount = getHelperCount()
	local zId = _activeZone
	local meta = if zId ~= nil then ReactorCfg.Zones[zId] else nil

	local fieldTeam: { { Name: string, Downed: boolean, Underwater: boolean, Carrying: boolean } } =
		{}
	for _, p in ipairs(_fieldPlayers) do
		if p.Parent == Players then
			table.insert(fieldTeam, {
				Name = p.DisplayName,
				Downed = ReviveService.IsDowned(p),
				Underwater = _playerUnderwater[p] == true,
				Carrying = (_coolingCarriedBy[p] ~= nil) or (_switchgearFuseCarrier == p),
			})
		end
	end

	local helperAbilities: { [string]: any }? = nil
	if meta ~= nil then
		helperAbilities = {
			Tier1 = {
				Id = meta.Tier1.Id,
				Title = meta.Tier1.Title,
				Desc = meta.Tier1.Desc,
				Cooldown = math.max(0, _tier1ReadyAt - now),
				MaxCooldown = meta.Tier1.Cooldown,
			},
			Tier2 = {
				Id = meta.Tier2.Id,
				Title = meta.Tier2.Title,
				Desc = meta.Tier2.Desc,
				Cooldown = math.max(0, _tier2ReadyAt - now),
				MaxCooldown = meta.Tier2.Cooldown,
				Unlocked = helperCount >= 2 or (helperCount >= 1 and #_participants >= 3),
			},
		}
	end

	local showMonsterOnMap = (
		now < _sonarHighlightUntil
		or (zId == "Zone3_Switchgear" and now < _turbineAssistUntil)
		or helperCount >= 2
	)

	local base: { [string]: any } = {
		Active = _active,
		Mode = "Reactor66_V2",
		Phase = _phase,
		ActiveZone = zId,
		UnlockedZone = getCurrentUnlockedZoneId(),
		CompletedZones = table.clone(_completedZones),
		CompletedCount = getCompletedCount(),
		HelperCount = helperCount,
		HelperAbilities = helperAbilities,
		FieldTeam = fieldTeam,
		MapDots = if _phase == "InZone" then buildMapDots(showMonsterOnMap) else {},
		SonarActive = now < _sonarHighlightUntil,
		ShockWarn = if now < _shockWarnUntil then math.max(0, _shockWarnUntil - now) else 0,
		BoilerBoost = now < _boilerBoostUntil,
	}
	if extra ~= nil then
		for k, v in pairs(extra) do
			base[k] = v
		end
	end

	for _, player in ipairs(Players:GetPlayers()) do
		local payload = table.clone(base)
		payload.SubZone = _playerSubZone[player] or "Zone0_Hub"
		payload.Underwater = _playerUnderwater[player] == true
		payload.SeatedPost = _seatedHelpers[player]
		payload.CarryingKind = if _coolingCarriedBy[player] ~= nil
			then "CoolingFuse"
			elseif _switchgearFuseCarrier == player then "PowerFuse"
			else nil
		local repair = _playerRepairing[player]
		if repair and repair.Kind == "TurbineSync" then
			repair.Assist = now < _turbineAssistUntil
		end
		payload.ActiveRepair = repair
		-- Panel number visible to Hub helpers (and solo/0-helper players so no softlock)
		if
			_activeZone == "Zone3_Switchgear"
			and not _switchgearDone.Fuse
			and ((not isInField(player)) or helperCount == 0)
		then
			payload.TargetPanelNumber = _switchgearTargetPanel
		end
		evt:FireClient(player, payload)
	end
end

local function buildStatusBoardGui(screenPart: BasePart)
	local old = screenPart:FindFirstChild("ReactorStatusBoardGui")
	if old ~= nil then
		old:Destroy()
	end
	local gui = Instance.new("SurfaceGui")
	gui.Name = "ReactorStatusBoardGui"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 36
	gui.LightInfluence = 0.15
	gui.Parent = screenPart
	_roundTrove:Add(gui)

	local bg = Instance.new("Frame")
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = Color3.fromRGB(14, 18, 17)
	bg.BorderSizePixel = 0
	bg.Parent = gui

	local function makeLine(
		name: string,
		y: number,
		h: number,
		text: string,
		col: Color3
	): TextLabel
		local lbl = Instance.new("TextLabel")
		lbl.Name = name
		lbl.Position = UDim2.fromScale(0.05, y)
		lbl.Size = UDim2.fromScale(0.9, h)
		lbl.BackgroundTransparency = 1
		lbl.Font = Enum.Font.Code
		lbl.TextScaled = true
		lbl.TextXAlignment = Enum.TextXAlignment.Left
		lbl.TextColor3 = col
		lbl.Text = text
		lbl.Parent = bg
		return lbl
	end

	_boardTitle = makeLine(
		"Title",
		0.04,
		0.16,
		"РЕАКТОР №66 • 0/3 ЗОН",
		Color3.fromRGB(246, 198, 114)
	)
	_boardZ1 = makeLine(
		"Z1",
		0.24,
		0.14,
		"01 КОТЕЛЬНАЯ: ГОТОВА",
		Color3.fromRGB(110, 224, 232)
	)
	_boardZ2 = makeLine(
		"Z2",
		0.40,
		0.14,
		"02 ОХЛАЖДЕНИЕ: ЗАБЛОКИРОВАНА",
		Color3.fromRGB(154, 162, 172)
	)
	_boardZ3 = makeLine(
		"Z3",
		0.56,
		0.14,
		"03 ЩИТОВАЯ: ЗАБЛОКИРОВАНА",
		Color3.fromRGB(154, 162, 172)
	)

	local codeLbl = Instance.new("TextLabel")
	codeLbl.Name = "PanelCode"
	codeLbl.Position = UDim2.fromScale(0.05, 0.74)
	codeLbl.Size = UDim2.fromScale(0.9, 0.22)
	codeLbl.BackgroundColor3 = Color3.fromRGB(28, 16, 14)
	codeLbl.BorderSizePixel = 0
	codeLbl.Font = Enum.Font.GothamBlack
	codeLbl.TextScaled = true
	codeLbl.TextColor3 = Color3.fromRGB(142, 152, 146)
	codeLbl.Text = "ЩИТОК № —"
	codeLbl.Parent = bg
	_boardCode = codeLbl
end

local function buildLiftPortals(arena: Instance)
	table.clear(_portals)
	local portalFolder = Instance.new("Folder")
	portalFolder.Name = "RuntimeLiftPortals"
	portalFolder.Parent = arena
	_roundTrove:Add(portalFolder)

	-- Read lift portal markers from Zone0_Hub.LiftPortals (V8.1+), fallback to legacy V3 openings
	local hub = arena:FindFirstChild("Zone0_Hub")
	local lpFolder = if hub ~= nil then hub:FindFirstChild("LiftPortals") else nil
	local defs = {
		{
			ZoneId = "Zone2_Boiler",
			Order = 1,
			Pos = Vector3.new(1363.2, 10.5, 23),
			Normal = Vector3.new(1, 0, 0),
			Size = Vector3.new(1.2, 9.0, 10.0),
			CF = nil :: CFrame?,
		},
		{
			ZoneId = "Zone1_Cooling",
			Order = 2,
			Pos = Vector3.new(1400.0, 10.5, 1.2),
			Normal = Vector3.new(0, 0, 1),
			Size = Vector3.new(10.0, 9.0, 1.2),
			CF = nil :: CFrame?,
		},
		{
			ZoneId = "Zone3_Switchgear",
			Order = 3,
			Pos = Vector3.new(1436.8, 10.5, 23),
			Normal = Vector3.new(-1, 0, 0),
			Size = Vector3.new(1.2, 9.0, 10.0),
			CF = nil :: CFrame?,
		},
	}
	if lpFolder ~= nil then
		for _, d in ipairs(defs) do
			local marker = lpFolder:FindFirstChild(d.ZoneId)
			if marker ~= nil and marker:IsA("BasePart") then
				d.Pos = marker.Position
				d.Normal = marker.CFrame.LookVector
				d.Size = marker.Size
				d.CF = marker.CFrame
			end
		end
	end

	for _, d in ipairs(defs) do
		local meta = ReactorCfg.Zones[d.ZoneId]
		local bar = Instance.new("Part")
		bar.Name = "LiftBarrier_" .. d.ZoneId
		bar.Size = d.Size
		bar.CFrame = if d.CF ~= nil then d.CF else CFrame.new(d.Pos)
		bar.Transparency = 0.84
		bar.Color = Color3.fromRGB(28, 22, 18)
		bar.Material = Enum.Material.Metal
		bar.Anchored = true
		bar.CanCollide = true
		bar.Parent = portalFolder

		local signPart = Instance.new("Part")
		signPart.Name = "LiftSign_" .. d.ZoneId
		signPart.Size = Vector3.new(5.6, 2.0, 0.25)
		local signPos = d.Pos + Vector3.new(0, 5.2, 0) + d.Normal * 1.4
		signPart.CFrame = CFrame.lookAt(signPos, signPos + d.Normal, Vector3.yAxis)
		signPart.Color = Color3.fromRGB(24, 26, 26)
		signPart.Material = Enum.Material.Metal
		signPart.Anchored = true
		signPart.CanCollide = false
		signPart.Parent = portalFolder

		local sg = Instance.new("SurfaceGui")
		sg.Face = Enum.NormalId.Front
		sg.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
		sg.CanvasSize = Vector2.new(320, 114)
		sg.LightInfluence = 0.12
		sg.Parent = signPart

		local sl = Instance.new("TextLabel")
		sl.Size = UDim2.fromScale(1, 1)
		sl.BackgroundColor3 = Color3.fromRGB(16, 18, 18)
		sl.Font = Enum.Font.GothamBold
		sl.TextScaled = true
		sl.TextWrapped = true
		sl.TextColor3 = Color3.fromRGB(240, 198, 108)
		sl.Text = meta.Title
		sl.Parent = sg

		local strip = Instance.new("Part")
		strip.Name = "LiftStrip_" .. d.ZoneId
		strip.Size = Vector3.new(5.4, 0.25, 0.3)
		local stripPos = d.Pos + Vector3.new(0, 4.05, 0) + d.Normal * 1.4
		strip.CFrame = CFrame.lookAt(stripPos, stripPos + d.Normal, Vector3.yAxis)
		strip.Material = Enum.Material.Neon
		strip.Color = Color3.fromRGB(172, 46, 40)
		strip.Anchored = true
		strip.CanCollide = false
		strip.Parent = portalFolder

		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "BoardLift_" .. d.ZoneId
		prompt.ActionText = "Зайти в лифт"
		prompt.ObjectText = meta.LiftPrompt
		prompt.HoldDuration = 0.25
		prompt.MaxActivationDistance = 14
		prompt.RequiresLineOfSight = false
		prompt.ClickablePrompt = true
		prompt.Enabled = false
		prompt.Parent = bar

		_portals[d.ZoneId] = {
			ZoneId = d.ZoneId,
			Order = d.Order,
			Barrier = bar,
			SignLabel = sl,
			Prompt = prompt,
			Strip = strip,
		}

		_roundTrove:Connect(prompt.Triggered, function(player: Player)
			if
				not _active
				or RoundClock.IsPaused()
				or not isParticipant(player)
				or ReviveService.IsDowned(player)
			then
				return
			end
			if getCurrentUnlockedZoneId() ~= d.ZoneId then
				return
			end
			if _phase ~= "Hub" and _phase ~= "Boarding" then
				return
			end
			_seatedHelpers[player] = nil
			_boardedSet[player] = true
			if _phase == "Hub" then
				_phase = "Boarding"
				_boardingDeadline = RoundClock.Now() + ReactorCfg.Lift.BoardingSeconds
				broadcastState({
					Notice = string.format(
						"Лифт в %s: посадка (%d с)! Кто останется за пультом — поможет снизу.",
						meta.Title,
						math.ceil(ReactorCfg.Lift.BoardingSeconds)
					),
				})
			else
				broadcastState({
					Notice = player.DisplayName
						.. " зашёл в лифт ("
						.. meta.Title
						.. ").",
				})
			end
		end)
	end
end

local function bindDispatchDesk(hub: Instance)
	local desk = hub:FindFirstChild("ReactorDispatchDesk") or hub:FindFirstChild("ControlConsole")
	if desk == nil then
		return
	end
	local anchors = {
		{ Post = 1, Name = "Post1_Anchor", Text = "Пост 1 • Оператор пульта" },
		{
			Post = 2,
			Name = "Post2_Anchor",
			Text = "Пост 2 • Инженер поддержки",
		},
	}
	for _, info in ipairs(anchors) do
		local node = desk:FindFirstChild(info.Name, true)
		local bp = if node ~= nil then findBasePart(node) else findBasePart(desk)
		if bp == nil then
			continue
		end
		local pr = Instance.new("ProximityPrompt")
		pr.Name = "SitConsolePost_" .. info.Post
		pr.ActionText = "Сесть за пульт"
		pr.ObjectText = info.Text
		pr.HoldDuration = 0.2
		pr.MaxActivationDistance = 12
		pr.RequiresLineOfSight = false
		pr.ClickablePrompt = true
		pr.Parent = bp
		_roundTrove:Add(pr)

		_roundTrove:Connect(pr.Triggered, function(player: Player)
			if
				not _active
				or RoundClock.IsPaused()
				or not isParticipant(player)
				or ReviveService.IsDowned(player)
				or isInField(player)
			then
				return
			end
			_boardedSet[player] = nil
			_seatedHelpers[player] = info.Post
			if not _rxDispatchSpoken then
				_rxDispatchSpoken = true
				DialogueService.PlayVoice("F_RX02", {
					Targets = _participants,
					Priority = DialogueService.Priority.Story,
					Portrait = "Kiosk",
				})
			end
			updatePortalsAndBoard()
			broadcastState()
		end)
	end
end

local function restoreShockSlow(player: Player)
	_shockSlowUntil[player] = nil
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if hum ~= nil and hum.WalkSpeed < 12 and not ReviveService.IsDowned(player) then
		hum.WalkSpeed = 16
	end
end

local function collectHidingSpots(zFolder: Instance)
	table.clear(_hidingSpots)
	local hFolder = zFolder:FindFirstChild("HidingSpots")
	if hFolder ~= nil then
		for _, ch in ipairs(hFolder:GetDescendants()) do
			if ch:IsA("BasePart") then
				table.insert(_hidingSpots, ch)
			end
		end
	end
	for _, ch in ipairs(zFolder:GetDescendants()) do
		if ch:IsA("BasePart") and string.sub(ch.Name, 1, 4) == "Hide" then
			table.insert(_hidingSpots, ch)
		end
	end
end

local function isPlayerInHiding(pos: Vector3): boolean
	for _, spot in ipairs(_hidingSpots) do
		if spot.Parent ~= nil and isInsidePart(pos, spot, 1.5) then
			return true
		end
	end
	return false
end

local function hasLineOfSight(
	origin: Vector3,
	targetPos: Vector3,
	monsterModel: Model,
	playerChar: Model?
): boolean
	local dir = targetPos - origin
	if dir.Magnitude < 1.0 then
		return true
	end
	local exclude: { Instance } = { monsterModel }
	if playerChar ~= nil then
		table.insert(exclude, playerChar)
	end
	if _waterVolume ~= nil then
		table.insert(exclude, _waterVolume)
	end
	for _, zPart in pairs(_zoneVolumes) do
		table.insert(exclude, zPart)
	end
	for _, sPart in pairs(_safeZones) do
		table.insert(exclude, sPart)
	end
	for _, hPart in ipairs(_hidingSpots) do
		if hPart.Parent ~= nil then
			table.insert(exclude, hPart)
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = exclude
	params.IgnoreWater = true
	local hit = Workspace:Raycast(origin, dir, params)
	return hit == nil
end

local function clearZoneRuntime()
	if _monster and _monster.Grip then
		cancelMonsterKill(_monster, false)
	end
	_monster = nil
	table.clear(_activeTasks)
	table.clear(_coolingFuses)
	table.clear(_coolingBoxes)
	table.clear(_coolingCarriedBy)
	table.clear(_fusePanelNodes)
	table.clear(_hidingSpots)
	_switchgearFusePart = nil
	_switchgearFuseCarrier = nil
	_switchgearTargetPanel = nil
	_switchgearEmergencyNote = nil
	_activeZone = nil
	_descentEpoch += 1
	_steamSuppressedUntil = 0
	_boilerBoostUntil = 0
	_sonarHighlightUntil = 0
	_turbineAssistUntil = 0
	_shockWarnUntil = 0
	_lastShocker = nil
	Workspace:SetAttribute("ReactorCoolingSonarUntil", 0)
	for _, p in ipairs(_participants) do
		_playerRepairing[p] = nil
		restoreShockSlow(p)
		p:SetAttribute("CarryingFuse", false)
		p:SetAttribute("ReactorUnderwater", false)
	end
	if _zoneTrove ~= nil then
		_zoneTrove:Clean()
		_zoneTrove = nil
	end
end

local function buildFallbackRig(
	name: string,
	color: Color3,
	isUnderwater: boolean
): (Model, BasePart, Humanoid?)
	local model = Instance.new("Model")
	model.Name = name
	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = if isUnderwater then Vector3.new(2.2, 1.8, 9.5) else Vector3.new(2.6, 8.2, 2.2)
	root.Color = color
	root.Material = Enum.Material.CorrodedMetal
	root.Anchored = isUnderwater
	root.CanCollide = false
	root.Parent = model

	local eye = Instance.new("Part")
	eye.Name = "BeaconLens"
	eye.Size = if isUnderwater then Vector3.new(0.8, 0.8, 0.8) else Vector3.new(1.8, 1.4, 0.8)
	eye.Material = Enum.Material.Neon
	eye.Color = if isUnderwater
		then Color3.fromRGB(110, 245, 220)
		else Color3.fromRGB(255, 208, 139)
	eye.CanCollide = false
	eye.Anchored = isUnderwater
	eye.CFrame = root.CFrame
		* CFrame.new(0, if isUnderwater then 0.2 else 3.2, if isUnderwater then -4.6 else -1.1)
	eye.Parent = model

	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = eye
	weld.Parent = root

	if not isUnderwater then
		local hum = Instance.new("Humanoid")
		hum.WalkSpeed = 10
		hum.AutoRotate = true
		hum.RequiresNeck = false
		hum.HipHeight = 0
		hum.Parent = model
		model.PrimaryPart = root
		return model, root, hum
	end
	model.PrimaryPart = root
	return model, root, nil
end

local function spawnZoneMonster(zoneId: string, waypoints: { Vector3 })
	if #waypoints == 0 or _zoneTrove == nil then
		return
	end
	local meta = ReactorCfg.Zones[zoneId]
	ensureAnimFolderReplicated(meta.AnimFolder)

	local assets = ServerStorage:FindFirstChild("Assets")
	local rigFolder = if assets ~= nil then assets:FindFirstChild("MonsterRig") else nil
	local template: Model? = nil
	if rigFolder ~= nil then
		for _, cand in ipairs(meta.RigCandidates) do
			local found = rigFolder:FindFirstChild(cand)
			if found ~= nil and found:IsA("Model") then
				template = found
				break
			end
		end
	end

	-- Always spawn far from the zone's safe entry!
	local avoid = meta.SafeEntryPos
	local sorted = table.clone(waypoints)
	table.sort(sorted, function(a: Vector3, b: Vector3): boolean
		return (a - avoid).Magnitude > (b - avoid).Magnitude
	end)
	local farCount = math.max(1, math.floor(#sorted * 0.25))
	local spawnPos = sorted[math.random(1, farCount)]

	local model: Model
	local root: BasePart
	local hum: Humanoid?
	if template ~= nil then
		model = template:Clone()
		model.Name = "ReactorMonster_" .. zoneId
		model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
		local clonedAc = model:FindFirstChildOfClass("AnimationController")
		if clonedAc ~= nil then
			clonedAc:Destroy()
		end

		local eelPivot = if meta.IsUnderwater then ReactorMotion.fitEel(model) else nil
		local feetPivot = model:GetPivot()
		local existingRoot = model:FindFirstChild("HumanoidRootPart")
		if existingRoot ~= nil and existingRoot:IsA("BasePart") then
			root = existingRoot
		else
			local clearance = if meta.IsUnderwater then 0 else 4.5
			local needsFlip180 = (
				template.Name == "CoolantEel66" or template.Name == "BoilerStalker66"
			)
			local rp = Instance.new("Part")
			rp.Name = "HumanoidRootPart"
			rp.Size = Vector3.new(2.2, 2.2, 2.2)
			rp.Transparency = 1
			rp.CanCollide = false
			rp.Anchored = meta.IsUnderwater
			rp.CFrame = eelPivot
				or (
						if needsFlip180
							then (feetPivot * CFrame.Angles(0, math.pi, 0))
							else feetPivot
					)
					+ Vector3.yAxis * clearance
			rp.Parent = model
			for _, d in ipairs(model:GetDescendants()) do
				if d:IsA("BasePart") and d ~= rp then
					d.Anchored = false
					d.CanCollide = false
					d.Massless = true
					local w = Instance.new("WeldConstraint")
					w.Part0 = rp
					w.Part1 = d
					w.Parent = rp
				end
			end
			root = rp
		end
		model.PrimaryPart = root
		if not meta.IsUnderwater then
			local existingHum = model:FindFirstChildOfClass("Humanoid")
			if existingHum == nil then
				local h = Instance.new("Humanoid")
				h.RigType = Enum.HumanoidRigType.R15
				h.RequiresNeck = false
				h.HipHeight = 3.4
				h.WalkSpeed = 9
				h.Parent = model
				hum = h
			else
				existingHum.RequiresNeck = false
				hum = existingHum
			end
		else
			root.Anchored = true
			for _, part in model:GetDescendants() do
				if part:IsA("BasePart") then
					part.CanCollide = false
					part.CanTouch = false
					part.CanQuery = false
					part.CastShadow = false
				end
			end
		end
		model:SetAttribute("KfsAnimFolder", meta.AnimFolder)
		model:SetAttribute("KfsLocoClip", if meta.IsUnderwater then "Swim" else "Walk")
		model:SetAttribute("KfsLocoSpeed", 1)
		model:PivotTo(
			CFrame.new(spawnPos + Vector3.new(0, if meta.IsUnderwater then 0 else 4.5, 0))
		)
	else
		model, root, hum =
			buildFallbackRig("ReactorMonster_" .. zoneId, meta.FallbackColor, meta.IsUnderwater)
		model:PivotTo(
			CFrame.new(spawnPos + Vector3.new(0, if meta.IsUnderwater then 0 else 4.2, 0))
		)
	end

	local spotLights: { SpotLight } = {}
	local isBeacon = (
		zoneId == "Zone3_Switchgear"
		and template ~= nil
		and template.Name == "Beacon66"
	)
	-- Non-deforming camera socket: FinisherCamera already follows this alias.
	if isBeacon or meta.IsUnderwater then
		local head = model:FindFirstChild(if isBeacon then "BeaconHead" else "Skull", true)
		if head and head:IsA("Bone") and not model:FindFirstChild("mixamorig:Head", true) then
			local socket = Instance.new("Bone")
			socket.Name = "mixamorig:Head"
			socket.Parent = head
		end
	end
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("SpotLight") then
			d.Shadows = false
			table.insert(spotLights, d)
		end
	end
	if isBeacon then
		local buzzSpec = AudioConfig.Sfx.BeaconHeadBuzz
		if buzzSpec ~= nil then
			local buzz = Instance.new("Sound")
			buzz.Name = "BeaconHeadBuzz"
			buzz.SoundId = buzzSpec.SoundId
			buzz.Volume = buzzSpec.Volume
			buzz.Looped = true
			buzz.RollOffMaxDistance = buzzSpec.RollOffMaxDistance or 72
			buzz.Parent = root
			buzz:Play()
		end
		local headBone = model:FindFirstChild("BeaconHead", true)
		if headBone ~= nil then
			for _, lensName in ipairs({ "Lens_R", "Lens_L", "Lens_Lower" }) do
				local a0 = model:FindFirstChild(lensName, true)
				if a0 ~= nil and a0:IsA("Attachment") then
					local a1 = Instance.new("Attachment")
					a1.Name = lensName .. "_BeamEnd"
					a1.CFrame = a0.CFrame * CFrame.new(0, 0, -26)
					a1.Parent = a0.Parent
					local beam = Instance.new("Beam")
					beam.Name = lensName .. "_Cone"
					beam.Attachment0 = a0
					beam.Attachment1 = a1
					beam.FaceCamera = true
					beam.Segments = 3
					beam.Width0 = 0.34
					beam.Width1 = 6.2
					beam.LightEmission = 0.52
					beam.LightInfluence = 0.15
					beam.Color = ColorSequence.new(Color3.fromRGB(255, 226, 168))
					beam.Transparency = NumberSequence.new({
						-- Three camera-facing cones overlap at the lenses.
						NumberSequenceKeypoint.new(0, 0.96),
						NumberSequenceKeypoint.new(0.12, 0.83),
						NumberSequenceKeypoint.new(0.65, 0.93),
						NumberSequenceKeypoint.new(1, 1),
					})
					beam.Parent = a0
				end
			end
		end
	elseif zoneId == "Zone2_Boiler" and template ~= nil and template.Name == "BoilerStalker66" then
		for _, ventName in ipairs({ "Vent.L", "Vent.R" }) do
			local vent = model:FindFirstChild(ventName, true)
			if vent ~= nil then
				local pe = Instance.new("ParticleEmitter")
				pe.Name = "StalkerSteam"
				pe.Color = ColorSequence.new(Color3.fromRGB(220, 212, 204))
				pe.Size = NumberSequence.new(0.45, 1.8)
				pe.Transparency = NumberSequence.new(0.65, 1)
				pe.Lifetime = NumberRange.new(0.8, 1.4)
				pe.Rate = 7
				pe.Speed = NumberRange.new(1.5, 3.2)
				pe.SpreadAngle = Vector2.new(25, 25)
				pe.Parent = vent
			end
		end
		local fbox = model:FindFirstChild("Firebox", true)
		if fbox ~= nil then
			local emb = Instance.new("ParticleEmitter")
			emb.Name = "FireboxEmbers"
			emb.Color = ColorSequence.new(Color3.fromRGB(255, 162, 52), Color3.fromRGB(255, 68, 22))
			emb.Size = NumberSequence.new(0.10, 0.02)
			emb.Lifetime = NumberRange.new(0.5, 1.1)
			emb.Rate = 8
			emb.Speed = NumberRange.new(1.2, 3.0)
			emb.SpreadAngle = Vector2.new(45, 45)
			emb.LightEmission = 1
			emb.Parent = fbox
		end
	elseif meta.IsUnderwater then
		-- Welded eye props lag behind the animated skull. Light the actual
		-- sensory pits and keep the existing LureGlow on its own bone.
		local skull = model:FindFirstChild("Skull", true) or root
		local eelLight = Instance.new("PointLight")
		eelLight.Name = "EelBioGlow"
		eelLight.Range = 16
		eelLight.Brightness = 1.4
		eelLight.Color = Color3.fromRGB(48, 238, 214)
		eelLight.Shadows = false
		eelLight.Parent = skull

		local bub = Instance.new("ParticleEmitter")
		bub.Name = "EelBubbles"
		bub.Color = ColorSequence.new(Color3.fromRGB(165, 245, 238))
		bub.Size = NumberSequence.new(0.14, 0.28)
		bub.Transparency = NumberSequence.new(0.35, 1)
		bub.Lifetime = NumberRange.new(1.2, 2.2)
		bub.Rate = 8
		bub.Speed = NumberRange.new(1.0, 2.2)
		bub.EmissionDirection = Enum.NormalId.Top
		bub.Parent = model:FindFirstChild("Jaw", true) or root
	end

	model.Parent = Workspace
	if isBeacon and root:CanSetNetworkOwnership() then
		root:SetNetworkOwner(nil)
	end
	_zoneTrove:Add(model)
	_zoneTrove:Connect(RunService.Heartbeat, function(frameDt: number)
		local m = _monster
		if
			m == nil
			or m.Model ~= model
			or not _active
			or _phase ~= "InZone"
			or Workspace:GetAttribute("Paused") == true
		then
			return
		end
		local simNow = RoundClock.Now()
		if simNow < m.StunUntil then
			if m.Grip ~= nil or m.KillVictim ~= nil then
				cancelMonsterKill(m, true)
			end
			return
		end
		stepContact(m, simNow, math.min(frameDt, 0.1))
	end)

	_monster = {
		Zone = zoneId,
		Model = model,
		Root = root,
		Humanoid = hum,
		Waypoints = waypoints,
		TargetIndex = math.random(1, #waypoints),
		StunUntil = 0,
		KillUntil = 0,
		PeekUntil = 0,
		RunStartUntil = 0,
		HadTarget = false,
		LastSeenAt = RoundClock.Now(),
		AlertPos = nil,
		AlertUntil = 0,
		SawHiddenUntil = {},
		LastPathAt = 0,
		PathPoints = {},
		PathIdx = 1,
		IsUnderwater = meta.IsUnderwater,
		IsBeacon = isBeacon,
		SpotLights = spotLights,
		Swim = if meta.IsUnderwater then ReactorMotion.newSwim(model, _waterVolume) else nil,
		Grip = nil,
		KillToken = 0,
		KillStart = 0,
		KillVictim = nil,
		NextLungeAt = 0,
		LastLungeAt = -math.huge,
		LastProgressAt = RoundClock.Now(),
		ProgressPos = root.Position,
		DisengageUntil = 0,
		PeekGoal = nil,
		Clicked = false,
	}
end

local function setBeaconLights(
	lights: { SpotLight },
	brightness: number,
	color: Color3,
	range: number?,
	angle: number?
)
	for _, sl in ipairs(lights) do
		if sl.Parent ~= nil then
			sl.Brightness = brightness
			sl.Color = color
			if range ~= nil then
				sl.Range = range
			end
			if angle ~= nil then
				sl.Angle = angle
			end
		end
	end
end

local function triggerMonsterAction(model: Model, clip: string, loop: boolean)
	ReactorMotion.play(model, clip, loop, RoundClock.Now())
end

local function eelBurst(m: MonsterEntry, shock: boolean)
	local glow = m.Model:FindFirstChild("EelBioGlow", true)
	if glow and glow:IsA("PointLight") then
		glow.Brightness = if shock then 3.1 else 1.4
		glow.Color = if shock then Color3.fromRGB(186, 210, 255) else Color3.fromRGB(48, 238, 214)
	end
	local bubbles = m.Model:FindFirstChild("EelBubbles", true)
	if bubbles and bubbles:IsA("ParticleEmitter") then
		bubbles:Emit(if shock then 22 else 12)
	end
end

cancelMonsterKill = function(m: MonsterEntry, restoreRoot: boolean)
	local victim = m.KillVictim
	local wasActive = (m.Grip ~= nil) or victim ~= nil
	m.KillToken += 1
	m.KillUntil = 0
	m.KillVictim = nil
	if m.Grip then
		local grip = m.Grip
		m.Grip = nil
		if
			restoreRoot
			and not grip.Impacted
			and grip.Root.Parent ~= nil
			and not grip.Blocked
			and CombatGeometry.Clear(
				grip.Root.Position,
				grip.Start.Position,
				m.Model,
				grip.Root.Parent
			)
			and (
				(grip.Root.Position - grip.Start.Position).Magnitude < 0.001
				or not Workspace:Spherecast(
					grip.Root.Position,
					0.95,
					grip.Start.Position - grip.Root.Position,
					grip.Params
				)
			)
		then
			grip.Root.CFrame = grip.Start
		end
		ReactorMotion.release(grip)
		m.Model:SetAttribute("KfsVictimId", nil)
		m.Model:SetAttribute("KfsActionClip", "")
		if m.IsBeacon then
			setBeaconLights(m.SpotLights, 1.65, Color3.fromRGB(255, 208, 139), 32, 38)
		end
	end
	if wasActive and victim ~= nil and (m.IsBeacon or m.IsUnderwater) then
		local evt = RemoteNames.GetEvent(RemoteNames.Events.MonsterCombatEvent)
		if evt ~= nil then
			evt:FireAllClients({ Kind = "FinisherCancel", TargetUserId = victim.UserId })
		end
	end
end

local function stunMonster(m: MonsterEntry, untilTime: number)
	if untilTime > m.StunUntil then
		m.StunUntil = untilTime
	end
	m.HadTarget = false
	m.PeekGoal = nil
	m.PeekUntil = 0
	m.RunStartUntil = 0
	cancelMonsterKill(m, true)
	if m.Swim ~= nil then
		m.Swim.Goal = nil
		m.Swim.Speed = 0
		m.Swim.LungeAt = -math.huge
		m.Swim.Avoid = nil
		m.Swim.Target = nil
		m.Swim.DiveUntil = 0
		m.Model:SetAttribute("KfsLocoClip", "")
		m.Model:SetAttribute("EelAlert", false)
		eelBurst(m, true)
	end
	m.NextLungeAt = 0
	m.LastLungeAt = -math.huge
	m.LastProgressAt = untilTime
	m.ProgressPos = m.Root.Position
	m.DisengageUntil = 0
	if m.Humanoid ~= nil then
		m.Humanoid.WalkSpeed = 0
		m.Humanoid:MoveTo(m.Root.Position)
	end
	if m.Model:GetAttribute("KfsActionClip") ~= "Stunned" then
		triggerMonsterAction(m.Model, "Stunned", true)
	end
end

local function beginGrip(m: MonsterEntry, victim: Player, now: number)
	local char = victim.Character
	local tRoot = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if
		not tRoot
		or not tRoot:IsA("BasePart")
		or tRoot.Anchored
		or not hum
		or hum.Health <= 0
		or ReviveService.IsDowned(victim)
		or ReviveService.IsImmune(victim)
		or not CombatGeometry.Clear(m.Root.Position, tRoot.Position, m.Model, char)
	then
		return
	end
	local timing = if m.IsBeacon then ReactorCfg.Motion.Beacon else ReactorCfg.Motion.Eel
	if m.IsBeacon then
		local flat = (tRoot.Position - m.Root.Position) * Vector3.new(1, 0, 1)
		if flat.Magnitude > 0.05 then
			m.Model:PivotTo(CFrame.lookAt(m.Root.Position, m.Root.Position + flat.Unit))
		end
		if m.Humanoid then
			m.Humanoid.WalkSpeed = 0
			m.Humanoid:MoveTo(m.Root.Position)
		end
		playSoundAt(m.Root, AudioConfig.Sfx.BeaconKill.SoundId, 0.95, 1)
	elseif m.Swim then
		m.Swim.Target = nil
		eelBurst(m, false)
	end
	m.PeekGoal = nil
	m.PeekUntil, m.RunStartUntil = 0, 0
	m.HadTarget = false
	_playerRepairing[victim] = nil
	m.KillToken += 1
	m.KillStart = now
	m.KillUntil = now + timing.Length
	m.KillVictim = victim
	m.Grip = ReactorMotion.grip(m.Model, m.Root, tRoot, m.IsUnderwater)
	m.Model:SetAttribute("KfsVictimId", victim.UserId)
	ReactorMotion.play(m.Model, "Kill", false, now)
	local evt = RemoteNames.GetEvent(RemoteNames.Events.MonsterCombatEvent)
	if evt ~= nil then
		evt:FireAllClients({
			Kind = "FinisherStart",
			TargetUserId = victim.UserId,
			MonsterRoot = m.Root,
			Monster = m.Model,
			StartedAt = RoundClock.ToServerTime(now),
			Duration = timing.Length,
			GrabTime = timing.Grab,
			ImpactTime = timing.Kill,
			ReleaseTime = timing.Release,
			ImpactDelay = timing.Kill,
			PairedClip = ReactorCfg.Zones[m.Zone].AnimFolder .. "/VictimKill",
		})
	end
end

local function exposedInWater(pos: Vector3): boolean
	local water = _waterVolume
	if
		not water
		or not isInsidePart(pos, water)
		or pos.Y > water.Position.Y + water.Size.Y / 2 - 0.6
	then
		return false
	end
	for _, pocket in _airPockets do
		if isInsidePart(pos, pocket, 1) then
			return false
		end
	end
	local safe = _safeZones.Zone1_Cooling
	return not safe or not isInsidePart(pos, safe, 4)
end

local function sparks(root: BasePart, count: number)
	local pe = Instance.new("ParticleEmitter")
	pe.Name = "BeaconDischarge"
	pe.Rate = 0
	pe.LightEmission = 0.9
	pe.Color = ColorSequence.new(Color3.fromRGB(255, 243, 184), Color3.fromRGB(255, 98, 17))
	pe.Size = NumberSequence.new(0.14, 0)
	pe.Lifetime = NumberRange.new(0.24, 0.48)
	pe.Speed = NumberRange.new(4, 8)
	pe.SpreadAngle = Vector2.new(120, 120)
	pe.Acceleration = Vector3.new(0, -12, 0)
	pe.Parent = root
	pe:Emit(count)
	game:GetService("Debris"):AddItem(pe, 0.65)
end

-- One simulation clock drives contact, lights and damage. No delayed
-- callbacks survive a stun, lift evacuation, character swap or disconnect.
local function stepGrip(m: MonsterEntry, grip: ReactorMotion.Grip, now: number)
	local victim = m.KillVictim
	local root = grip.Root
	local char = victim and victim.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local info = if m.IsBeacon then ReactorCfg.Motion.Beacon else ReactorCfg.Motion.Eel
	local elapsed = now - m.KillStart
	if
		not victim
		or victim.Parent ~= Players
		or not isInField(victim)
		or not char
		or root.Parent ~= char
		or not char:IsDescendantOf(Workspace)
		or not hum
		or hum.Health <= 0
		or ReviveService.IsDowned(victim) ~= grip.Impacted
		or ReviveService.IsImmune(victim)
		or not m.Root.Parent
		or not m.Model.Parent
	then
		cancelMonsterKill(m, false)
		return
	end
	if not ReactorMotion.hold(grip, elapsed) then
		cancelMonsterKill(m, true)
		return
	end
	if not grip.Grabbed and elapsed >= info.Grab then
		grip.Grabbed = true
		if m.IsBeacon then
			setBeaconLights(m.SpotLights, 3.2, Color3.fromRGB(255, 240, 194), 12, 34)
		end
	end
	if not grip.Impacted and elapsed >= info.Kill then
		if
			not CombatGeometry.Clear(m.Root.Position, root.Position, m.Model, char)
			or (m.IsUnderwater and not exposedInWater(root.Position))
		then
			cancelMonsterKill(m, true)
			return
		end
		grip.Impacted = true
		ReviveService.DownPlayer(victim)
		if not ReviveService.IsDowned(victim) then
			grip.Impacted = false
			cancelMonsterKill(m, true)
			return
		end
		if m.IsBeacon then
			setBeaconLights(m.SpotLights, 5.8, Color3.fromRGB(255, 250, 222), 10, 42)
			playSoundAt(m.Root, AudioConfig.Sfx.EmpBlast.SoundId, 0.85, 0.72)
			sparks(root, 14)
		else
			eelBurst(m, false)
		end
		local evt = RemoteNames.GetEvent(RemoteNames.Events.MonsterCombatEvent)
		if evt then
			evt:FireAllClients({
				Kind = "FinisherImpact",
				TargetUserId = victim.UserId,
				AttackerPos = m.Root.Position,
				Instakill = true,
				Lethal = true,
			})
		end
	end
	if m.IsBeacon then
		if not grip.Flash and elapsed >= info.Kill + 2 / 60 then
			grip.Flash = true
			setBeaconLights(m.SpotLights, 3.3, Color3.fromRGB(255, 156, 51), 9, 40)
		end
		if not grip.Charred and elapsed >= ReactorCfg.Motion.Beacon.Charred then
			grip.Charred = true
			setBeaconLights(m.SpotLights, 1.9, Color3.fromRGB(255, 79, 16), 8, 42)
		end
		if not grip.Released and elapsed >= info.Release then
			grip.Released = true
			setBeaconLights(m.SpotLights, 1.65, Color3.fromRGB(255, 208, 139), 32, 38)
		end
	end
	if elapsed >= info.Length then
		m.Grip, m.KillVictim = nil, nil
		m.Model:SetAttribute("KfsVictimId", nil)
		ReactorMotion.release(grip)
		if m.Swim then
			ReactorMotion.dive(m.Swim, now)
			m.NextLungeAt = now + ReactorCfg.Motion.Eel.Recovery
		end
		m.TargetIndex = math.random(1, #m.Waypoints)
	end
end

stepContact = function(m: MonsterEntry, now: number, dt: number)
	if m.Grip then
		stepGrip(m, m.Grip, now)
		return
	end
	local swim = m.Swim
	if swim and now >= m.KillUntil then
		if not ReactorMotion.swim(swim, m.Model, m.Root, _waterVolume, dt, now) then
			return
		end
		local victim = swim.Target
		local char = victim and victim.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		if
			victim
			and victim.Parent == Players
			and isInField(victim)
			and root
			and root:IsA("BasePart")
			and exposedInWater(root.Position)
		then
			local mouth = m.Root.CFrame:PointToWorldSpace(Vector3.new(0, -0.45, -swim.Reach))
			if (root.Position - mouth).Magnitude <= ReactorCfg.Motion.Eel.BiteRadius then
				beginGrip(m, victim, now)
			end
		end
	elseif m.IsBeacon and m.PeekGoal then
		local cfg = ReactorCfg.Motion.Beacon
		local elapsed = now - m.PeekUntil + cfg.Peek
		if not m.Clicked and elapsed >= cfg.Click then
			m.Clicked = true
			playSoundAt(m.Root, AudioConfig.Sfx.BeaconPeek.SoundId, 0.92, 1)
			setBeaconLights(m.SpotLights, 2.8, Color3.fromRGB(255, 236, 178), 44, 34)
		end
		if now < m.PeekUntil then
			ReactorMotion.turn(m.Root, m.PeekGoal, dt, math.rad(145))
		elseif now < m.RunStartUntil then
			if m.Model:GetAttribute("KfsActionClip") ~= "RunStart" then
				ReactorMotion.play(m.Model, "RunStart", false, m.PeekUntil)
				m.Model:SetAttribute("KfsLocoClip", "Run")
				m.Model:SetAttribute("KfsStride", cfg.RunStride)
				if m.Humanoid then
					m.Humanoid:MoveTo(m.PeekGoal)
				end
			end
			if m.Humanoid then
				-- Derivative of the authored path max(0, F - 14)^2 / 128.
				m.Humanoid.WalkSpeed = math.clamp(((now - m.PeekUntil) * 60 - 14) * 60 / 64, 0, 15)
			end
		else
			m.PeekGoal = nil
			if m.Humanoid then
				m.Humanoid.WalkSpeed = ReactorCfg.Monsters.Zone3_Switchgear.ChaseSpeed
			end
		end
	end
end

local function stepMonster(_dt: number, now: number)
	local m = _monster
	if m == nil or m.Model.Parent == nil or m.Root.Parent == nil then
		return
	end
	if now < m.StunUntil then
		if m.Grip ~= nil or m.KillVictim ~= nil then
			cancelMonsterKill(m, true)
		end
		m.HadTarget = false
		m.PeekUntil = 0
		m.RunStartUntil = 0
		m.Model:SetAttribute("KfsLocoClip", if m.IsUnderwater then "" else "Walk")
		if m.Model:GetAttribute("KfsActionClip") ~= "Stunned" then
			triggerMonsterAction(m.Model, "Stunned", true)
		end
		if #m.SpotLights > 0 then
			local flick = if math.sin(now * 26) > 0 then 0.25 else 0.0
			setBeaconLights(m.SpotLights, flick, Color3.fromRGB(255, 208, 139))
		end
		if m.Humanoid ~= nil then
			m.Humanoid.WalkSpeed = 0
		end
		return
	elseif m.Model:GetAttribute("KfsActionClip") == "Stunned" then
		if m.IsUnderwater then
			m.Model:SetAttribute("KfsLocoClip", "Swim")
			eelBurst(m, false)
		end
		m.Model:SetAttribute("KfsActionClip", "")
		m.Model:SetAttribute("KfsActionLoop", false)
		if #m.SpotLights > 0 then
			setBeaconLights(m.SpotLights, 1.65, Color3.fromRGB(255, 208, 139), 32, 38)
		end
	end

	if now < m.KillUntil or m.Grip then
		if m.Humanoid ~= nil then
			m.Humanoid.WalkSpeed = 0
		end
		return
	elseif m.KillVictim ~= nil and m.Grip == nil then
		m.KillVictim = nil
	end

	local cfg = ReactorCfg.Monsters[m.Zone]
	local targetPlayer: Player? = nil
	local targetPos: Vector3? = nil
	local bestDist = cfg.DetectRange
	local safeBox = _safeZones[m.Zone]
	local eyePos = m.Root.Position + Vector3.new(0, if m.IsUnderwater then 0.5 else 3.2, 0)
	for _, p in ipairs(_fieldPlayers) do
		if
			p.Parent == Players
			and not ReviveService.IsDowned(p)
			and (not (m.IsUnderwater or m.IsBeacon) or not ReviveService.IsImmune(p))
		then
			if m.IsUnderwater and _playerUnderwater[p] ~= true then
				continue
			end
			local char = p.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			if hrp ~= nil and hrp:IsA("BasePart") then
				if m.IsUnderwater and not exposedInWater(hrp.Position) then
					continue
				end
				if safeBox ~= nil and isInsidePart(hrp.Position, safeBox, 4) then
					continue
				end
				local d = (hrp.Position - m.Root.Position).Magnitude
				local hidden = not m.IsUnderwater and isPlayerInHiding(hrp.Position)
				local canSee = d <= cfg.DetectRange
					and hasLineOfSight(eyePos, hrp.Position + Vector3.new(0, 1.5, 0), m.Model, char)
				if hidden then
					if (m.SawHiddenUntil[p] or 0) <= now then
						continue
					end
				elseif canSee and d <= 24 then
					m.SawHiddenUntil[p] = now + 4.5
				elseif not canSee and d > cfg.HearingRange then
					continue
				end
				if d < bestDist or targetPlayer == nil then
					bestDist = d
					targetPlayer = p
					targetPos = hrp.Position
				end
			end
		end
	end

	if targetPos ~= nil and now < m.DisengageUntil then
		targetPlayer = nil
		targetPos = nil
	end

	if targetPlayer ~= nil then
		m.LastSeenAt = now
		m.AlertPos = nil
		m.AlertUntil = 0
	elseif m.AlertPos ~= nil and now >= m.AlertUntil then
		m.AlertPos = nil
		m.AlertUntil = 0
	end

	if m.IsBeacon and not Drive.matches(m.Root) then
		if targetPos and not m.HadTarget and bestDist > 9 then
			if targetPlayer ~= nil and now - _rxLastBeaconWarnAt >= 20 then
				_rxLastBeaconWarnAt = now
				DialogueService.PlayVoice("F_RX11", {
					Targets = { targetPlayer },
					Priority = DialogueService.Priority.Danger,
					Portrait = "KioskCreepy",
				})
				DialogueService.ShowTextCue("⚠ УЙДИ ИЗ ЛУЧА СВЕТА", {
					Targets = { targetPlayer },
					Duration = 2.6,
				})
			end
			m.PeekUntil = now + cfg.PeekDuration
			m.RunStartUntil = m.PeekUntil + cfg.RunStartDuration
			m.Clicked = false
			ReactorMotion.play(m.Model, "Peek", false, now)
			setBeaconLights(m.SpotLights, 1.15, Color3.fromRGB(255, 208, 139), 32, 38)
		elseif targetPlayer == nil and m.HadTarget then
			m.PeekUntil, m.RunStartUntil = 0, 0
			m.PeekGoal = nil
			m.Model:SetAttribute("KfsActionClip", "")
			setBeaconLights(m.SpotLights, 1.65, Color3.fromRGB(255, 208, 139), 32, 38)
		end
		m.HadTarget = targetPlayer ~= nil
		if now < m.RunStartUntil then
			m.PeekGoal = targetPos
			if now < m.PeekUntil and m.Humanoid then
				m.Humanoid.WalkSpeed = 0
				m.Humanoid:MoveTo(m.Root.Position)
			end
			return
		end
	end

	if
		not m.IsUnderwater
		and Drive.allowAttack(m.Root)
		and targetPlayer
		and targetPos
		and bestDist <= cfg.KillRange
		and CombatGeometry.Clear(m.Root.Position, targetPos, m.Model, targetPlayer.Character)
	then
		if m.IsBeacon then
			beginGrip(m, targetPlayer, now)
			return
		end
		m.KillUntil = now + ReactorCfg.Motion.Boiler.Length
		m.KillToken += 1
		local killToken = m.KillToken
		m.HadTarget = false
		m.PeekUntil = 0
		m.RunStartUntil = 0
		m.KillVictim = targetPlayer
		triggerMonsterAction(m.Model, "Kill", false)
		playSoundAt(m.Root, AudioConfig.Sfx.MonsterHit.SoundId, 0.9, 0.9)
		local victim = targetPlayer
		local victimChar = victim.Character
		_playerRepairing[victim] = nil
		RoundLifecycle.Delay(ReactorCfg.Motion.Boiler.Kill, function()
			if
				_monster ~= m
				or m.KillToken ~= killToken
				or not _active
				or _phase ~= "InZone"
				or victim.Parent ~= Players
				or victim.Character ~= victimChar
				or victimChar == nil
				or not victimChar:IsDescendantOf(Workspace)
				or ReviveService.IsDowned(victim)
			then
				return
			end
			if ReviveService.IsImmune(victim) then
				cancelMonsterKill(m, true)
				return
			end
			local hrp = victimChar:FindFirstChild("HumanoidRootPart")
			if hrp == nil or not hrp:IsA("BasePart") then
				return
			end
			if
				(hrp.Position - m.Root.Position).Magnitude > cfg.KillRange + 2
				or not CombatGeometry.Clear(m.Root.Position, hrp.Position, m.Model, victimChar)
			then
				cancelMonsterKill(m, true)
				return
			end
			ReviveService.DownPlayer(victim)
			local evt = RemoteNames.GetEvent(RemoteNames.Events.MonsterCombatEvent)
			if evt ~= nil then
				evt:FireAllClients({
					Kind = "FinisherImpact",
					TargetUserId = victim.UserId,
					AttackerPos = m.Root.Position,
					Lethal = true,
				})
			end
		end)
		return
	end

	-- Active sector patrolling: steer patrol toward alive field players after idle period
	local patrolGoal = m.Waypoints[m.TargetIndex]
	if targetPos == nil and m.AlertPos == nil and now - m.LastSeenAt >= cfg.StalkIdleSeconds then
		local bestWpIdx: number? = nil
		local bestWpScore = math.huge
		local minD = cfg.OrbitMinDist or 42
		local maxD = cfg.OrbitMaxDist or 90
		for _, fp in ipairs(_fieldPlayers) do
			if fp.Parent == Players and not ReviveService.IsDowned(fp) then
				local hrp = fp.Character and fp.Character:FindFirstChild("HumanoidRootPart")
				if hrp ~= nil and hrp:IsA("BasePart") then
					for wi, wp in ipairs(m.Waypoints) do
						local distToP = (wp - hrp.Position).Magnitude
						if distToP >= minD and distToP <= maxD then
							local score = math.abs(distToP - (minD + maxD) * 0.5)
							if score < bestWpScore then
								bestWpScore = score
								bestWpIdx = wi
							end
						end
					end
				end
			end
		end
		if bestWpIdx ~= nil then
			m.TargetIndex = bestWpIdx
			patrolGoal = m.Waypoints[bestWpIdx]
		end
		m.LastSeenAt = now
	end

	local goal = if targetPos ~= nil
		then targetPos
		elseif m.AlertPos ~= nil then m.AlertPos
		else patrolGoal

	if m.IsUnderwater then
		local swim = m.Swim
		if swim ~= nil then
			local timing = ReactorCfg.Motion.Eel
			local pursuing = targetPos ~= nil
			if pursuing and not swim.Pursuing then
				m.LastProgressAt = now
				m.ProgressPos = m.Root.Position
			end
			if pursuing and (m.Root.Position - m.ProgressPos).Magnitude > 0.25 then
				m.ProgressPos = m.Root.Position
				m.LastProgressAt = now
			end
			if
				targetPos
				and targetPlayer
				and Drive.allowAttack(m.Root)
				and bestDist <= timing.StrikeRange
				and math.abs(targetPos.Y - m.Root.Position.Y) <= timing.BiteRadius + 0.45
				and now >= m.NextLungeAt
				and CombatGeometry.Clear(
					m.Root.Position,
					targetPos,
					m.Model,
					targetPlayer.Character
				)
				and ReactorMotion.strike(
					swim,
					m.Root,
					targetPlayer,
					targetPos - m.Root.Position,
					now
				)
			then
				m.NextLungeAt = now + timing.Recovery
				m.LastLungeAt = now
				m.LastProgressAt = now
				ReactorMotion.play(m.Model, "Lunge", false, now)
				playSoundAt(m.Root, AudioConfig.Sfx.EelLunge.SoundId, 0.92, 1)
			end
			local idle = now - m.LastProgressAt
			if
				not Drive.matches(m.Root)
				and pursuing
				and now >= m.NextLungeAt
				and (idle >= timing.Recovery + 1.5 or (bestDist <= swim.Reach + 0.3 and idle >= 1))
			then
				targetPlayer = nil
				targetPos = nil
				goal = patrolGoal
				swim.Target = nil
				ReactorMotion.dive(swim, now)
				m.AlertPos = nil
				m.AlertUntil = 0
				m.NextLungeAt = now + timing.Recovery
				m.DisengageUntil = now + timing.Recovery
				m.LastProgressAt = now
				m.ProgressPos = m.Root.Position
				m.Model:SetAttribute("KfsActionClip", "")
				m.Model:SetAttribute("KfsActionLoop", false)
			end
			if
				m.Model:GetAttribute("KfsActionClip") == "Lunge"
				and now >= m.LastLungeAt + timing.Lunge + 0.05
			then
				m.Model:SetAttribute("KfsActionClip", "")
				m.Model:SetAttribute("KfsActionLoop", false)
			end
			if not targetPos and (goal - m.Root.Position).Magnitude < 7 then
				m.AlertPos = nil
				m.TargetIndex = m.TargetIndex % #m.Waypoints + 1
				goal = m.Waypoints[m.TargetIndex]
			end
			local manual = Drive.matches(m.Root)
			local steer = Drive.vector()
			swim.Goal = if manual then m.Root.Position + steer * 14 else goal
			swim.Pursuing = if manual then steer.Magnitude > 0.76 else targetPos ~= nil
			m.Model:SetAttribute("EelAlert", swim.Pursuing and now >= swim.DiveUntil)
			m.Model:SetAttribute("KfsLocoSpeed", math.clamp(0.54 + swim.Speed / 24, 0.54, 1.3))
		end
	elseif m.Humanoid ~= nil then
		if Drive.matches(m.Root) then
			table.clear(m.PathPoints)
			m.LastPathAt = -math.huge
			m.PeekUntil = 0
			m.RunStartUntil = 0
			local clip = Drive.walk(
				m.Humanoid,
				cfg.PatrolSpeed,
				cfg.ChaseSpeed,
				math.clamp(tonumber(Workspace:GetAttribute("Bal_S4_MonsterSpeed")) or 1, 0.5, 1.8)
			)
			m.Model:SetAttribute("KfsLocoClip", clip or "")
			local run = clip == "Run"
			local timing = ReactorCfg.Motion.Beacon
			local stride = if m.IsBeacon
				then (if run then timing.RunStride else timing.WalkStride)
				else (if run then 8.45 else 4.4)
			local ref = if m.IsBeacon then (if run then 15 else 3.6) else (if run then 13 else 4)
			m.Model:SetAttribute("KfsStride", stride)
			m.Model:SetAttribute("KfsLocoSpeed", math.clamp(m.Humanoid.WalkSpeed / ref, 0.7, 1.8))
			return
		end
		local flat =
			Vector3.new(goal.X - m.Root.Position.X, 0, goal.Z - m.Root.Position.Z).Magnitude
		if targetPos == nil and flat < 8 then
			if m.AlertPos ~= nil then
				m.AlertPos = nil
				m.AlertUntil = 0
			else
				m.TargetIndex = (m.TargetIndex % #m.Waypoints) + 1
				goal = m.Waypoints[m.TargetIndex]
			end
		end
		local speed = if targetPos ~= nil
			then cfg.ChaseSpeed
			elseif m.AlertPos ~= nil then math.min(cfg.ChaseSpeed - 1.5, cfg.PatrolSpeed + 4.5)
			else cfg.PatrolSpeed
		local spdMult =
			math.clamp(tonumber(Workspace:GetAttribute("Bal_S4_MonsterSpeed")) or 1.0, 0.5, 1.8)
		speed *= spdMult
		if not (m.IsBeacon and now < m.RunStartUntil) then
			m.Humanoid.WalkSpeed = speed
		end
		local locoClip = if targetPos ~= nil or m.AlertPos ~= nil then "Run" else "Walk"
		m.Model:SetAttribute("KfsLocoClip", locoClip)
		if m.IsBeacon then
			local timing = ReactorCfg.Motion.Beacon
			m.Model:SetAttribute(
				"KfsStride",
				if locoClip == "Run" then timing.RunStride else timing.WalkStride
			)
		elseif m.Model:GetAttribute("KfsAnimFolder") == "BoilerStalker66Animations" then
			-- boiler_stalker/tracks/manifest.json: Walk 1.1 s * 4 studs/s, Run 0.65 s * 13 studs/s.
			m.Model:SetAttribute("KfsStride", if locoClip == "Run" then 8.45 else 4.4)
		end
		local baseSpd = if m.IsBeacon
			then (if locoClip == "Run" then 15.0 else 3.6)
			else (if locoClip == "Run" then 13.0 else 4.0)
		m.Model:SetAttribute("KfsLocoSpeed", math.clamp(speed / baseSpd, 0.7, 1.8))

		if now - m.LastPathAt >= 0.75 then
			m.LastPathAt = now
			local path = PathfindingService:CreatePath({
				AgentRadius = 2.2,
				AgentHeight = if m.Zone == "Zone3_Switchgear" then 9.5 else 9.0,
				AgentCanJump = false,
			})
			local ok = pcall(function()
				path:ComputeAsync(m.Root.Position, goal)
			end)
			if
				Drive.matches(m.Root)
				or _monster ~= m
				or m.Grip
				or RoundClock.Now() < m.StunUntil
			then
				return
			end
			if ok and path.Status == Enum.PathStatus.Success then
				local wps = path:GetWaypoints()
				local pts: { Vector3 } = {}
				for i = 2, #wps do
					table.insert(pts, wps[i].Position)
				end
				m.PathPoints = pts
				m.PathIdx = 1
			else
				m.PathPoints = { goal }
				m.PathIdx = 1
			end
		end
		local nextPt = m.PathPoints[m.PathIdx] or goal
		if
			Vector3.new(nextPt.X - m.Root.Position.X, 0, nextPt.Z - m.Root.Position.Z).Magnitude
			< 4.5
		then
			if m.PathIdx < #m.PathPoints then
				m.PathIdx += 1
				nextPt = m.PathPoints[m.PathIdx]
			end
		end
		m.Humanoid:MoveTo(nextPt)
	end
end

local function addReturnLiftPrompt(zoneId: string, entryPos: Vector3)
	if _zoneTrove == nil then
		return
	end
	local anchor = Instance.new("Part")
	anchor.Name = "ZoneReturnLift"
	anchor.Size = Vector3.new(3.2, 5.2, 1.2)
	anchor.CFrame = CFrame.new(entryPos + Vector3.new(0, 1.8, 0))
	anchor.Color = Color3.fromRGB(48, 52, 50)
	anchor.Material = Enum.Material.Metal
	anchor.Transparency = 0.55
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.Parent = Workspace
	_zoneTrove:Add(anchor)

	local pr = Instance.new("ProximityPrompt")
	pr.Name = "ReturnToHubPrompt_" .. zoneId
	pr.ActionText = "Подняться в Реакторный зал"
	pr.ObjectText = "Лифт эвакуации"
	pr.HoldDuration = 0.5
	pr.MaxActivationDistance = 12
	pr.RequiresLineOfSight = false
	pr.ClickablePrompt = true
	pr.Parent = anchor
	_zoneTrove:Connect(pr.Triggered, function(player: Player)
		if
			not _active
			or _phase ~= "InZone"
			or not isInField(player)
			or ReviveService.IsDowned(player)
		then
			return
		end
		evacuateFieldTeam(
			"Группа вернулась в Хаб на лифте. Прогресс сохранён.",
			false
		)
	end)
end

local function spawnSwitchgearFuse()
	local arena = getArena()
	local z3 = arena and arena:FindFirstChild("Zone3_Switchgear")
	local fsFolder = z3 and z3:FindFirstChild("FuseSpawns")
	if fsFolder == nil or _zoneTrove == nil then
		return
	end
	local list: { BasePart } = {}
	for _, ch in ipairs(fsFolder:GetChildren()) do
		local bp = findBasePart(ch)
		if bp ~= nil then
			table.insert(list, bp)
		end
	end
	if #list == 0 then
		return
	end
	if _switchgearFusePart ~= nil and _switchgearFusePart.Parent ~= nil then
		_switchgearFusePart:Destroy()
	end
	local spot = list[math.random(1, #list)]
	local fuse = Instance.new("Part")
	fuse.Name = "ActiveReactorFuse"
	fuse.Size = Vector3.new(1.0, 0.7, 2.2)
	fuse.Material = Enum.Material.Neon
	fuse.Color = Color3.fromRGB(255, 198, 74)
	fuse.Anchored = true
	fuse.CanCollide = false
	fuse.CFrame = spot.CFrame + Vector3.new(0, 1.4, 0)
	fuse.Parent = Workspace
	_zoneTrove:Add(fuse)
	_switchgearFusePart = fuse

	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 190, 70)
	light.Brightness = 2.0
	light.Range = 16
	light.Shadows = false
	light.Parent = fuse

	local pr = Instance.new("ProximityPrompt")
	pr.Name = "TakeSwitchgearFuse"
	pr.ActionText = "Взять предохранитель ПН-2"
	pr.ObjectText = "Силовой предохранитель"
	pr.HoldDuration = 0.3
	pr.MaxActivationDistance = 12
	pr.RequiresLineOfSight = false
	pr.ClickablePrompt = true
	pr.Parent = fuse

	_zoneTrove:Connect(pr.Triggered, function(player: Player)
		if
			not _active
			or _phase ~= "InZone"
			or not isInField(player)
			or ReviveService.IsDowned(player)
			or _switchgearFuseCarrier ~= nil
		then
			return
		end
		_switchgearFuseCarrier = player
		player:SetAttribute("CarryingFuse", true)
		playSoundAt(fuse, AudioConfig.Sfx.ItemPickup.SoundId, 0.78, 1.05)
		fuse:Destroy()
		_switchgearFusePart = nil
		broadcastState({
			Notice = player.DisplayName
				.. " взял ПН-2! Уточни номер щитка в Хабе и вставь его.",
		})
	end)
end

local function setupBoilerZone(z2: Instance)
	collectHidingSpots(z2)
	local bvFolder = z2:FindFirstChild("BoilerValves")
	local pts: { Vector3 } = {}
	local bwFolder = z2:FindFirstChild("BoilerWaypoints")
	if bwFolder ~= nil then
		for _, pt in ipairs(bwFolder:GetChildren()) do
			if pt:IsA("BasePart") then
				table.insert(pts, pt.Position)
			end
		end
	end
	if bvFolder ~= nil then
		local list = bvFolder:GetChildren()
		table.sort(list, function(a, b)
			return a.Name < b.Name
		end)
		local need = if #_fieldPlayers <= 1 then math.min(3, #list) else math.min(4, #list)
		for idx = 1, need do
			local child = list[idx]
			local bp = findBasePart(child)
			if bp ~= nil then
				local kind = if idx % 2 == 0 then "Lever" else "Wheel"
				local label = if kind == "Lever"
					then ("Рычаг давления " .. idx)
					else ("Вентиль пара " .. idx)
				local hl = Instance.new("Highlight")
				hl.DepthMode = Enum.HighlightDepthMode.Occluded
				hl.FillColor = Color3.fromRGB(255, 148, 52)
				hl.OutlineColor = Color3.fromRGB(255, 224, 150)
				hl.FillTransparency = 0.4
				hl.Enabled = true
				hl.Parent = child
				_zoneTrove:Add(hl)

				local pr = Instance.new("ProximityPrompt")
				pr.Name = "BoilerTask_" .. idx
				pr.ActionText = if kind == "Lever"
					then "Сорвать рычаг"
					else "Крутить вентиль"
				pr.ObjectText = label
				pr.HoldDuration = 0.2
				pr.MaxActivationDistance = 13
				pr.RequiresLineOfSight = false
				pr.ClickablePrompt = true
				pr.Parent = bp
				_zoneTrove:Add(pr)

				local node: TaskNode = {
					Index = idx,
					Zone = "Zone2_Boiler",
					Kind = kind,
					Label = label,
					Part = bp,
					Prompt = pr,
					Highlight = hl,
					Completed = false,
				}
				table.insert(_activeTasks, node)

				_zoneTrove:Connect(pr.Triggered, function(player: Player)
					if
						not _active
						or _phase ~= "InZone"
						or node.Completed
						or not isInField(player)
						or ReviveService.IsDowned(player)
					then
						return
					end
					_playerRepairing[player] = {
						Zone = "Zone2_Boiler",
						Index = idx,
						Kind = kind,
						Label = label,
						Assist = RoundClock.Now() < _boilerBoostUntil,
					}
					broadcastState()
				end)
			end
		end
	end
	spawnZoneMonster("Zone2_Boiler", pts)
end

local function setupCoolingZone(z1: Instance)
	collectHidingSpots(z1)
	local pts: { Vector3 } = {}
	local swFolder = z1:FindFirstChild("SwimWaypoints")
	if swFolder ~= nil then
		for _, pt in ipairs(swFolder:GetChildren()) do
			if pt:IsA("BasePart") then
				table.insert(pts, pt.Position)
			end
		end
	end
	local cvFolder = z1:FindFirstChild("CoolingValves")
	local fuseSpots: { Vector3 } = {}
	if cvFolder ~= nil then
		for _, ch in ipairs(cvFolder:GetChildren()) do
			local bp = findBasePart(ch)
			if bp ~= nil then
				table.insert(fuseSpots, bp.Position + Vector3.new(0, 1.5, 0))
			end
		end
	end
	if #fuseSpots < 4 then
		local waterCutoff = if _waterVolume ~= nil
			then (_waterVolume.Position.Y + _waterVolume.Size.Y * 0.5 - 4)
			else 0
		for _, p in ipairs(pts) do
			if p.Y < waterCutoff and #fuseSpots < 4 then
				table.insert(fuseSpots, p)
			end
		end
	end

	_coolingNeeded = if #_fieldPlayers <= 1 then 3 else math.min(4, #fuseSpots)
	_coolingInserted = 0

	-- Spawn glowing emerald-green underwater fuse rods
	for i = 1, _coolingNeeded do
		local pos = fuseSpots[i] or Vector3.new(1400, -4, -60)
		local rod = Instance.new("Part")
		rod.Name = "CoolingFuse_" .. i
		rod.Shape = Enum.PartType.Cylinder
		rod.Size = Vector3.new(2.8, 0.75, 0.75)
		rod.CFrame = CFrame.new(pos) * CFrame.Angles(0, 0, math.pi * 0.5)
		rod.Material = Enum.Material.Neon
		rod.Color = Color3.fromRGB(64, 245, 132)
		rod.Anchored = true
		rod.CanCollide = false
		rod.Parent = Workspace
		_zoneTrove:Add(rod)
		_coolingFuses[i] = rod

		local pl = Instance.new("PointLight")
		pl.Color = Color3.fromRGB(68, 255, 148)
		pl.Brightness = 2.6
		pl.Range = 22
		pl.Shadows = false
		pl.Parent = rod

		local hl = Instance.new("Highlight")
		hl.DepthMode = Enum.HighlightDepthMode.Occluded
		hl.FillColor = Color3.fromRGB(64, 245, 132)
		hl.OutlineColor = Color3.fromRGB(190, 255, 210)
		hl.FillTransparency = 0.25
		hl.Enabled = true
		hl.Parent = rod

		local pr = Instance.new("ProximityPrompt")
		pr.Name = "TakeCoolingFuse_" .. i
		pr.ActionText = "Забрать зелёный стержень"
		pr.ObjectText = "Охладитель #" .. i
		pr.HoldDuration = 0.25
		pr.MaxActivationDistance = 15
		pr.RequiresLineOfSight = false
		pr.ClickablePrompt = true
		pr.Parent = rod

		_zoneTrove:Connect(pr.Triggered, function(player: Player)
			if
				not _active
				or _phase ~= "InZone"
				or not isInField(player)
				or ReviveService.IsDowned(player)
				or _coolingCarriedBy[player] ~= nil
			then
				return
			end
			if _coolingFuses[i] == nil then
				return
			end
			_coolingCarriedBy[player] = i
			player:SetAttribute("CarryingFuse", true)
			rod:Destroy()
			_coolingFuses[i] = nil
			local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if hrp ~= nil and hrp:IsA("BasePart") then
				playSoundAt(hrp, AudioConfig.Sfx.ItemPickup.SoundId, 0.78, 1.0)
			end
			broadcastState({
				Notice = player.DisplayName
					.. " нашёл зелёный стержень! Всплывай и вставь в коробку наверху.",
			})
			DialogueService.PlayVoice("F_RX04", {
				Targets = { player },
				Priority = DialogueService.Priority.Hint,
				CooldownKey = "RX_Rod",
				CooldownSec = 35,
				Portrait = "Kiosk",
			})
		end)
	end

	-- Surface receptacles (CoolingBox_1..N): prefer V8.1 CoolingBoxes markers, fallback to V3 boxCoords
	local cbFolder = z1:FindFirstChild("CoolingBoxes")
	local boxMarkers: { BasePart } = {}
	if cbFolder ~= nil then
		for _, ch in ipairs(cbFolder:GetChildren()) do
			local bp = findBasePart(ch)
			if bp ~= nil then
				table.insert(boxMarkers, bp)
			end
		end
		table.sort(boxMarkers, function(a, b)
			return a.Name < b.Name
		end)
	end
	local useV81Boxes = #boxMarkers > 0
	local boxCoords = {
		Vector3.new(1372, 7.6, -24),
		Vector3.new(1428, 7.6, -24),
		Vector3.new(1372, 7.6, -90),
		Vector3.new(1428, 7.6, -90),
	}
	for i = 1, _coolingNeeded do
		local marker = boxMarkers[i]
		local box = Instance.new("Part")
		box.Name = "CoolingBox_" .. i
		box.Size = Vector3.new(2.4, 3.0, 2.0)
		box.CFrame = if useV81Boxes and marker ~= nil
			then CFrame.new(marker.Position)
			else CFrame.new(boxCoords[i])
		box.Color = Color3.fromRGB(48, 62, 58)
		box.Material = Enum.Material.Metal
		box.Transparency = if useV81Boxes then 1 else 0
		box.Anchored = true
		box.CanCollide = not useV81Boxes
		box.Parent = Workspace
		_zoneTrove:Add(box)

		local strip = Instance.new("Part")
		strip.Name = "GlowStrip"
		strip.Size = Vector3.new(0.45, 2.1, 0.25)
		strip.CFrame = box.CFrame * CFrame.new(0, 0, if useV81Boxes then 1.15 else 0.85)
		strip.Material = Enum.Material.Neon
		strip.Color = Color3.fromRGB(246, 152, 56)
		strip.Anchored = true
		strip.CanCollide = false
		strip.Parent = box

		local hl = Instance.new("Highlight")
		hl.DepthMode = Enum.HighlightDepthMode.Occluded
		hl.FillColor = Color3.fromRGB(92, 232, 168)
		hl.OutlineColor = Color3.fromRGB(220, 255, 235)
		hl.FillTransparency = 0.45
		hl.Enabled = true
		hl.Parent = box

		local pr = Instance.new("ProximityPrompt")
		pr.Name = "InsertCoolingFuse_" .. i
		pr.ActionText = "Вставить стержень"
		pr.ObjectText = "Коробка охлаждения #" .. i
		pr.HoldDuration = 0.2
		pr.MaxActivationDistance = 14
		pr.RequiresLineOfSight = false
		pr.ClickablePrompt = true
		pr.Parent = box

		local node: TaskNode = {
			Index = i,
			Zone = "Zone1_Cooling",
			Kind = "CoolingLatch",
			Label = "Коробка охлаждения #" .. i,
			Part = box,
			Prompt = pr,
			Highlight = hl,
			Completed = false,
		}
		table.insert(_coolingBoxes, node)
		table.insert(_activeTasks, node)

		_zoneTrove:Connect(pr.Triggered, function(player: Player)
			if
				not _active
				or _phase ~= "InZone"
				or node.Completed
				or not isInField(player)
				or ReviveService.IsDowned(player)
			then
				return
			end
			if _coolingCarriedBy[player] == nil then
				broadcastState({
					Notice = "Сначала найди зелёный стержень под водой!",
				})
				return
			end
			_playerRepairing[player] = {
				Zone = "Zone1_Cooling",
				Index = i,
				Kind = "CoolingLatch",
				Label = "Фиксация охладителя #" .. i,
			}
			broadcastState()
		end)
	end

	spawnZoneMonster("Zone1_Cooling", pts)
end

local function setupSwitchgearZone(z3: Instance)
	collectHidingSpots(z3)
	_switchgearDone = { Fuse = false, Turbine = false, Breaker = false }
	local pts: { Vector3 } = {}
	local swFolder = z3:FindFirstChild("SwitchgearWaypoints")
	if swFolder ~= nil then
		for _, pt in ipairs(swFolder:GetChildren()) do
			if pt:IsA("BasePart") then
				table.insert(pts, pt.Position)
			end
		end
	end
	if #pts == 0 then
		local entryFallback = ReactorCfg.Zones.Zone3_Switchgear.SafeEntryPos
		table.insert(pts, entryFallback + Vector3.new(0, 0, -28))
		table.insert(pts, entryFallback + Vector3.new(18, 0, -40))
		table.insert(pts, entryFallback + Vector3.new(-18, 0, -40))
	end

	-- Emergency wall plate at Switchgear entry (visible only when HelperCount == 0)
	local entry = ReactorCfg.Zones.Zone3_Switchgear.SafeEntryPos
	-- Keep all four corners below the flashlight HUD at the first-person landing.
	local platePos = entry + Vector3.new(3, 1.8, -8.5)
	local notePart = Instance.new("Part")
	notePart.Name = "EmergencyCodePlate"
	notePart.Size = Vector3.new(3.8, 1.8, 0.2)
	notePart.CFrame = CFrame.lookAt(platePos, Vector3.new(entry.X, platePos.Y, entry.Z))
	notePart.Color = Color3.fromRGB(28, 30, 28)
	notePart.Material = Enum.Material.Metal
	notePart.Anchored = true
	notePart.CanCollide = false
	notePart.Parent = Workspace
	_zoneTrove:Add(notePart)
	local nsg = Instance.new("SurfaceGui")
	nsg.Face = Enum.NormalId.Front
	nsg.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	nsg.CanvasSize = Vector2.new(280, 120)
	nsg.LightInfluence = 0.25
	nsg.Parent = notePart
	local nlbl = Instance.new("TextLabel")
	nlbl.Size = UDim2.fromScale(1, 1)
	nlbl.BackgroundColor3 = Color3.fromRGB(16, 18, 16)
	nlbl.Font = Enum.Font.GothamBold
	nlbl.TextScaled = true
	nlbl.TextWrapped = true
	nlbl.TextColor3 = Color3.fromRGB(246, 182, 74)
	nlbl.Text = "СВЕРЬСЯ С ТАБЛО В ХАБЕ"
	nlbl.Parent = nsg
	_switchgearEmergencyNote = nlbl

	local fpFolder = z3:FindFirstChild("FusePanels")
	local panels: { { Num: number, Part: BasePart, Inst: Instance } } = {}
	if fpFolder ~= nil then
		for idx, pnl in ipairs(fpFolder:GetChildren()) do
			local pNum = tonumber(pnl:GetAttribute("PanelNumber")) or idx
			local slot = pnl:FindFirstChild("SlotPart", true)
			local bp = if slot ~= nil and slot:IsA("BasePart") then slot else findBasePart(pnl)
			if bp ~= nil then
				table.insert(panels, { Num = pNum, Part = bp, Inst = pnl })
			end
		end
		table.sort(panels, function(a, b)
			return a.Num < b.Num
		end)
	end

	-- Pick panel for FuseLatch, TurbineSync, and BreakerSurge
	if #panels > 0 then
		_switchgearTargetPanel = panels[math.random(1, #panels)].Num
		local turbIdx = if #panels >= 2 then ((_switchgearTargetPanel % #panels) + 1) else 1
		local brkIdx = if #panels >= 3 then ((turbIdx % #panels) + 1) else 1

		for i, pInfo in ipairs(panels) do
			local isTurbine = (i == turbIdx and not (i == brkIdx and #panels >= 3))
			local isBreaker = (i == brkIdx and #panels >= 3)
			local hl = Instance.new("Highlight")
			hl.DepthMode = Enum.HighlightDepthMode.Occluded
			hl.FillColor = if isTurbine
				then Color3.fromRGB(92, 224, 152)
				elseif isBreaker then Color3.fromRGB(244, 108, 62)
				else Color3.fromRGB(255, 200, 72)
			hl.OutlineColor = Color3.fromRGB(255, 240, 180)
			hl.FillTransparency = 0.50
			hl.Enabled = true
			hl.Parent = pInfo.Inst
			_zoneTrove:Add(hl)

			local pr = Instance.new("ProximityPrompt")
			pr.Name = "SwitchgearPanel_" .. pInfo.Num
			pr.ActionText = if isTurbine
				then "Синхронизировать 50 Гц"
				elseif isBreaker then "Сбросить перегрузку"
				else "Вставить ПН-2"
			pr.ObjectText = "Щиток №" .. tostring(pInfo.Num)
			pr.HoldDuration = 0.25
			pr.MaxActivationDistance = 13
			pr.RequiresLineOfSight = false
			pr.ClickablePrompt = true
			pr.Parent = pInfo.Part
			_zoneTrove:Add(pr)

			local nodeKind = if isTurbine
				then "TurbineSync"
				elseif isBreaker then "BreakerSurge"
				else "FuseLatch"
			local node: TaskNode = {
				Index = pInfo.Num,
				Zone = "Zone3_Switchgear",
				Kind = nodeKind,
				Label = if isTurbine
					then ("Генератор 50 Гц (Щиток №" .. pInfo.Num .. ")")
					elseif isBreaker then (
						"Автоматы перегрузки (Щиток №"
						.. pInfo.Num
						.. ")"
					)
					else ("Щиток №" .. pInfo.Num .. " • ПН-2"),
				Part = pInfo.Part,
				Prompt = pr,
				Highlight = hl,
				Completed = false,
				PanelNumber = pInfo.Num,
			}
			table.insert(_fusePanelNodes, node)
			if isTurbine or isBreaker or pInfo.Num == _switchgearTargetPanel then
				table.insert(_activeTasks, node)
			end

			_zoneTrove:Connect(pr.Triggered, function(player: Player)
				if
					not _active
					or _phase ~= "InZone"
					or not isInField(player)
					or ReviveService.IsDowned(player)
				then
					return
				end
				if isTurbine then
					if _switchgearDone.Turbine then
						return
					end
					_playerRepairing[player] = {
						Zone = "Zone3_Switchgear",
						Index = pInfo.Num,
						Kind = "TurbineSync",
						Label = "Синхронизация 50 Гц",
					}
					broadcastState()
				elseif isBreaker then
					if _switchgearDone.Breaker then
						return
					end
					_playerRepairing[player] = {
						Zone = "Zone3_Switchgear",
						Index = pInfo.Num,
						Kind = "BreakerSurge",
						Label = "Сброс автоматов щитка",
					}
					broadcastState()
				else
					if _switchgearDone.Fuse then
						return
					end
					if _switchgearFuseCarrier ~= player then
						DialogueService.PlayVoice("F_RX09", {
							Targets = { player },
							Priority = DialogueService.Priority.Hint,
							CooldownKey = "RX_NoPN2",
							CooldownSec = 16,
							Portrait = "KioskAnnoyed",
						})
						broadcastState({
							Notice = "Сначала найди предохранитель ПН-2 в Электрощитовой!",
						})
						return
					end
					if pInfo.Num ~= _switchgearTargetPanel then
						playSoundAt(pInfo.Part, AudioConfig.Sfx.ShopError.SoundId, 0.9, 0.9)
						NoiseService.AddNoise(22, "ReactorWrongPanel")
						DialogueService.PlayVoice("F_RX10", {
							Targets = { player },
							Priority = DialogueService.Priority.Hint,
							CooldownKey = "RX_WrongPanel",
							CooldownSec = 15,
							Portrait = "KioskAnnoyed",
						})
						if _monster ~= nil then
							_monster.TargetIndex = math.random(1, #_monster.Waypoints)
						end
						broadcastState({
							Notice = "Неверный щиток №"
								.. pInfo.Num
								.. "! Сверься с табло в Хабе!",
							Alert = true,
						})
						return
					end
					_playerRepairing[player] = {
						Zone = "Zone3_Switchgear",
						Index = pInfo.Num,
						Kind = "FuseLatch",
						Label = "Зажим ПН-2 • Щиток №" .. pInfo.Num,
					}
					broadcastState()
				end
			end)
		end
	end

	spawnSwitchgearFuse()
	spawnZoneMonster("Zone3_Switchgear", pts)
end

local function checkZoneCompleted(zoneId: string): boolean
	if zoneId == "Zone2_Boiler" then
		for _, t in ipairs(_activeTasks) do
			if not t.Completed then
				return false
			end
		end
		return #_activeTasks > 0
	elseif zoneId == "Zone1_Cooling" then
		return _coolingInserted >= _coolingNeeded and _coolingNeeded > 0
	elseif zoneId == "Zone3_Switchgear" then
		return _switchgearDone.Fuse and _switchgearDone.Turbine and _switchgearDone.Breaker
	end
	return false
end

evacuateFieldTeam = function(reason: string, completedCurrent: boolean)
	if not _active or _evacuating then
		return
	end
	_evacuating = true
	local returning = table.clone(_fieldPlayers)
	local zId = _activeZone
	if completedCurrent and zId ~= nil then
		_completedZones[zId] = true
		_currentStageIdx = math.min(#ReactorCfg.ZoneOrder, _currentStageIdx + 1)
		for _, p in ipairs(_participants) do
			if p.Parent == Players then
				EconomyService.AddTokens(p, ReactorCfg.Rewards.ZoneClearBonus)
			end
		end
	end

	_phase = "LiftReturning"
	clearZoneRuntime()
	_evacEpoch += 1
	local evacEpoch = _evacEpoch

	local overrideLiftDur = tonumber(Workspace:GetAttribute("ReactorLiftDuration"))
	local dur = overrideLiftDur
		or (
			if completedCurrent
				then ReactorCfg.Lift.ReturnSeconds
				else ReactorCfg.Lift.WipeEvacSeconds
		)
	local isIntermediateClear = completedCurrent and getCompletedCount() < #ReactorCfg.ZoneOrder
	local returnDelay = dur
	if isIntermediateClear then
		-- Play F_RX13 (4.64s) with a 1.7s gather buffer during normal gameplay (preserve test override).
		if overrideLiftDur == nil then
			returnDelay = dur + 1.7
		end
		DialogueService.PlayVoice("F_RX13", {
			Targets = _participants,
			Priority = DialogueService.Priority.Story,
			Portrait = "KioskSmug",
			KeepAcrossTransition = true,
		})
	end
	local evt = RemoteNames.GetEvent(RemoteNames.Events.RadioTowerStateChanged)
	if evt ~= nil then
		for _, p in ipairs(returning) do
			if p.Parent == Players then
				p:SetAttribute("InReactorLift", true)
				evt:FireClient(p, {
					Active = true,
					LiftRide = {
						Dir = "Up",
						Zone = zId or "Zone0_Hub",
						Duration = returnDelay,
						FromDepth = if zId ~= nil then ReactorCfg.Zones[zId].DepthMeters else -32,
						ToDepth = 0,
					},
				})
			end
		end
	end

	RoundLifecycle.Delay(returnDelay, function()
		if evacEpoch ~= _evacEpoch or not _active or _phase ~= "LiftReturning" then
			return
		end
		_evacuating = false
		local arena = getArena()
		local spawnsFolder = arena and arena:FindFirstChild("PlayerSpawns")
		local spawns: { BasePart } = {}
		if spawnsFolder ~= nil then
			for _, sp in ipairs(spawnsFolder:GetChildren()) do
				if sp:IsA("BasePart") then
					table.insert(spawns, sp)
				end
			end
		end
		for i, p in ipairs(returning) do
			if p.Parent == Players then
				p:SetAttribute("InReactorLift", false)
				ReviveService.RevivePlayer(p)
				_playerSubZone[p] = "Zone0_Hub"
				_playerUnderwater[p] = false
				restoreShockSlow(p)
				p:SetAttribute("ReactorSubZone", "Zone0_Hub")
				p:SetAttribute("ReactorUnderwater", false)
				if #spawns > 0 and p.Character ~= nil then
					local sp = spawns[((i - 1) % #spawns) + 1]
					p.Character:PivotTo(sp.CFrame + Vector3.new(0, 2.5, 0))
				end
			end
		end
		table.clear(_fieldPlayers)
		table.clear(_boardedSet)

		if getCompletedCount() >= #ReactorCfg.ZoneOrder then
			finishRound(
				true,
				"Все 3 зоны восстановлены! Реактор №66 стабилизирован."
			)
			return
		end
		_phase = "Hub"
		_tier1ReadyAt = 0
		_tier2ReadyAt = 0
		updatePortalsAndBoard()
		broadcastState({ Notice = reason })
	end)
end

enterZone = function(zoneId: string)
	if not _active then
		return
	end
	local meta = ReactorCfg.Zones[zoneId]
	local arena = getArena()
	if meta == nil or arena == nil then
		return
	end

	-- Everyone who boarded goes down; alive players staying in Hub become helpers!
	_descentEpoch += 1
	local descentEpoch = _descentEpoch
	table.clear(_fieldPlayers)
	for p in pairs(_boardedSet) do
		if p.Parent == Players and isParticipant(p) and not ReviveService.IsDowned(p) then
			table.insert(_fieldPlayers, p)
		end
	end
	if #_fieldPlayers == 0 then
		table.clear(_boardedSet)
		_phase = "Hub"
		_tier1ReadyAt = 0
		_tier2ReadyAt = 0
		updatePortalsAndBoard()
		broadcastState({
			Notice = "Лифт не отправлен: в группе нет живых игроков.",
		})
		return
	end

	_phase = "LiftDescending"
	_activeZone = zoneId
	_tier1ReadyAt = 0
	_tier2ReadyAt = 0
	local dur = tonumber(Workspace:GetAttribute("ReactorLiftDuration"))
		or ReactorCfg.Lift.DefaultDescentSeconds
	if getCompletedCount() >= 2 and not _rxLastZoneSpoken and dur >= 5.0 then
		_rxLastZoneSpoken = true
		DialogueService.PlayVoice("F_RX16", {
			Targets = _fieldPlayers,
			Priority = DialogueService.Priority.Story,
			Portrait = "Kiosk",
			KeepAcrossTransition = true,
		})
	end
	local evt = RemoteNames.GetEvent(RemoteNames.Events.RadioTowerStateChanged)
	if evt ~= nil then
		for _, p in ipairs(_fieldPlayers) do
			p:SetAttribute("InReactorLift", true)
			evt:FireClient(p, {
				Active = true,
				LiftRide = {
					Dir = "Down",
					Zone = zoneId,
					Title = meta.Title,
					Duration = dur,
					FromDepth = 0,
					ToDepth = meta.DepthMeters,
				},
			})
		end
	end
	updatePortalsAndBoard()
	broadcastState({
		Notice = "Лифт спускается: "
			.. meta.Title
			.. " ("
			.. meta.DepthMeters
			.. " м)...",
	})

	RoundLifecycle.Delay(dur, function()
		if
			not _active
			or descentEpoch ~= _descentEpoch
			or _phase ~= "LiftDescending"
			or _activeZone ~= zoneId
		then
			return
		end
		if #_fieldPlayers == 0 then
			evacuateFieldTeam(
				"Группа не спустилась в зону! Возврат в Хаб — прогресс сохранён.",
				false
			)
			return
		end
		_zoneTrove = Trove.new()
		_activeZone = zoneId
		_phase = "InZone"

		for i, p in ipairs(_fieldPlayers) do
			if p.Parent == Players then
				p:SetAttribute("InReactorLift", false)
				_playerSubZone[p] = zoneId
				_playerUnderwater[p] = false
				restoreShockSlow(p)
				p:SetAttribute("ReactorSubZone", zoneId)
				p:SetAttribute("ReactorUnderwater", false)
				if p.Character ~= nil then
					local off = Vector3.new(((i - 1) - (#_fieldPlayers - 1) * 0.5) * 2.5, 0, 0)
					p.Character:PivotTo(CFrame.new(meta.SafeEntryPos + off))
				end
			end
		end

		addReturnLiftPrompt(zoneId, meta.SafeEntryPos)
		local zFolder = arena:FindFirstChild(zoneId)
		if zFolder ~= nil then
			if zoneId == "Zone2_Boiler" then
				setupBoilerZone(zFolder)
			elseif zoneId == "Zone1_Cooling" then
				setupCoolingZone(zFolder)
			elseif zoneId == "Zone3_Switchgear" then
				setupSwitchgearZone(zFolder)
			end
		end

		if not _rxZoneIntroSpoken[zoneId] then
			_rxZoneIntroSpoken[zoneId] = true
			if zoneId == "Zone1_Cooling" then
				DialogueService.PlayVoice("F_RX03", {
					Targets = _fieldPlayers,
					Priority = DialogueService.Priority.Story,
					Portrait = "Kiosk",
				})
			elseif zoneId == "Zone2_Boiler" then
				DialogueService.PlayVoice("F_RX07", {
					Targets = _fieldPlayers,
					Priority = DialogueService.Priority.Story,
					Portrait = "KioskSmug",
				})
			elseif zoneId == "Zone3_Switchgear" then
				DialogueService.PlayVoice("F_RX08", {
					Targets = _participants,
					Priority = DialogueService.Priority.Story,
					Portrait = "Kiosk",
				})
			end
		end
		if not _rxHumSpoken and _zoneTrove ~= nil then
			local zTrove = _zoneTrove
			zTrove:Add(task.delay(20.0, function()
				if
					_active
					and _phase == "InZone"
					and _zoneTrove == zTrove
					and not _rxHumSpoken
					and not DialogueService.IsStoryOrAlertBusy()
				then
					_rxHumSpoken = true
					DialogueService.PlayVoice("F_RX14", {
						Targets = _participants,
						Priority = DialogueService.Priority.Ambient,
						Portrait = "KioskGlitch",
					})
				end
			end))
		end

		updatePortalsAndBoard()
		broadcastState({
			Notice = "Прибытие: "
				.. meta.Title
				.. ". Выполните все задачи, чтобы открыть следующий лифт!",
		})
	end)
end

local function handleHelperAbility(player: Player, tier: number, abilityId: string)
	if
		_seatedHelpers[player] == nil
		or ReviveService.IsDowned(player)
		or _phase ~= "InZone"
		or _activeZone == nil
		or isInField(player)
		or (_playerSubZone[player] or "Zone0_Hub") ~= "Zone0_Hub"
	then
		return
	end
	local helperCount = getHelperCount()
	local meta = ReactorCfg.Zones[_activeZone]
	if meta == nil then
		return
	end
	local now = RoundClock.Now()
	if tier == 1 then
		if helperCount < 1 or abilityId ~= meta.Tier1.Id or now < _tier1ReadyAt then
			return
		end
		local cdMult =
			math.clamp(tonumber(Workspace:GetAttribute("Bal_S4_AbilityCooldown")) or 1.0, 0.4, 2.0)
		_tier1ReadyAt = now + meta.Tier1.Cooldown * cdMult
		if abilityId == "BoilerHorn" then
			_steamSuppressedUntil = now + 8.0
			for _, pe in ipairs(_steamEmitters) do
				pe.Enabled = false
			end
			if _monster ~= nil then
				stunMonster(_monster, now + 7.0)
				_monster.TargetIndex = math.random(1, #_monster.Waypoints)
			end
			if _coreGlow ~= nil then
				playSoundAt(_coreGlow, AudioConfig.Sfx.SteamVent.SoundId, 0.85, 1.0)
			end
			broadcastState({
				Notice = player.DisplayName
					.. " дал гудок и сбросил пар в Котельной!",
			})
		elseif abilityId == "CoolingSonar" or abilityId == "CoolingAirSonar" then
			_sonarHighlightUntil = now + 10.0
			Workspace:SetAttribute("ReactorCoolingSonarUntil", Workspace:GetServerTimeNow() + 10.0)
			if _coreGlow ~= nil then
				playSoundAt(_coreGlow, AudioConfig.Sfx.SonarPing.SoundId, 0.9, 1.0)
			end
			broadcastState({
				Notice = player.DisplayName
					.. " включил сонар и пробил подводную мглу на 10 с!",
			})
		elseif abilityId == "SwitchgearFlash" then
			if _monster ~= nil then
				stunMonster(_monster, now + 6.0)
			end
			for _, l in ipairs(_flashLamps) do
				local orig = _flashBaseBrightness[l] or l.Brightness
				l.Brightness = math.max(orig * 3.2, 6.5)
				RoundLifecycle.Delay(3.2, function()
					if l.Parent ~= nil then
						l.Brightness = orig
					end
				end)
			end
			if _monster ~= nil then
				playSoundAt(_monster.Root, AudioConfig.Sfx.BeaconStun.SoundId, 0.95, 1.0)
			end
			broadcastState({
				Notice = player.DisplayName
					.. " ослепил Маяк аварийной вспышкой!",
			})
		end
	elseif tier == 2 then
		-- Server-gated: 2 seated operators, or 1 operator + 2 field players (3-person crew).
		local tier2Ready = helperCount >= 2 or (helperCount >= 1 and #_participants >= 3)
		if not tier2Ready or abilityId ~= meta.Tier2.Id or now < _tier2ReadyAt then
			return
		end
		local cdMult =
			math.clamp(tonumber(Workspace:GetAttribute("Bal_S4_AbilityCooldown")) or 1.0, 0.4, 2.0)
		_tier2ReadyAt = now + meta.Tier2.Cooldown * cdMult
		if abilityId == "BoilerBeaconBoost" then
			_boilerBoostUntil = now + 15.0
			broadcastState({
				Notice = player.DisplayName
					.. " включил маяки и напор ремонта (+скорость в Котельной)!",
			})
		elseif abilityId == "CoolingShock" then
			-- Increased from 2.5s to 3.3s so F_RX05 (2.424s) always finishes with reaction headroom.
			local warnSeconds = 3.3
			_shockWarnUntil = now + warnSeconds
			_lastShocker = player
			broadcastState({
				Notice = string.format(
					"ВНИМАНИЕ: РАЗРЯД ПО ВОДЕ ЧЕРЕЗ %.1f с! Прячьтесь в воздушных карманах!",
					warnSeconds
				),
				Alert = true,
			})
			DialogueService.PlayVoice("F_RX05", {
				Targets = _fieldPlayers,
				Priority = DialogueService.Priority.Danger,
				MaxDelaySec = 0.65,
				QueueIfBusy = false,
				Portrait = "KioskGlitch",
			})
			RoundLifecycle.Delay(warnSeconds, function()
				if not _active or _phase ~= "InZone" or _activeZone ~= "Zone1_Cooling" then
					return
				end
				if _monster ~= nil then
					stunMonster(_monster, RoundClock.Now() + 8.0)
					playSoundAt(_monster.Root, AudioConfig.Sfx.EmpBlast.SoundId, 0.88, 0.9)
				end
				for _, fp in ipairs(_fieldPlayers) do
					if
						fp.Parent == Players
						and _playerUnderwater[fp]
						and not ReviveService.IsDowned(fp)
					then
						local hrp = fp.Character and fp.Character:FindFirstChild("HumanoidRootPart")
						local safe = false
						if hrp ~= nil and hrp:IsA("BasePart") then
							for _, pk in ipairs(_airPockets) do
								if isInsidePart(hrp.Position, pk, 3.5) then
									safe = true
									break
								end
							end
						end
						if not safe then
							local slowDur = ReactorCfg.Water.ShockSlowSeconds or 2.5
							_shockSlowUntil[fp] = RoundClock.Now() + slowDur
							local hum = fp.Character
								and fp.Character:FindFirstChildOfClass("Humanoid")
							if hum ~= nil then
								hum.WalkSpeed = 8
							end
							local hrpPart = fp.Character
								and fp.Character:FindFirstChild("HumanoidRootPart")
							if hrpPart ~= nil and hrpPart:IsA("BasePart") then
								playSoundAt(hrpPart, AudioConfig.Sfx.EmpBlast.SoundId, 0.72, 1.25)
							end
							DialogueService.PlayVoice("F_RX06", {
								Targets = { fp },
								Priority = DialogueService.Priority.Story,
								CooldownKey = "RX_Shocked_" .. tostring(fp.UserId),
								CooldownSec = 15,
								Portrait = "KioskAnnoyed",
							})
							local evtShock =
								RemoteNames.GetEvent(RemoteNames.Events.RadioTowerStateChanged)
							if evtShock ~= nil then
								evtShock:FireClient(fp, {
									Active = true,
									Notice = "Вас задело разрядом — вылезайте из воды!",
									Alert = true,
								})
							end
						end
					end
				end
				broadcastState({
					Notice = (if _lastShocker then _lastShocker.DisplayName else "Хаб")
						.. " пустил разряд по воде — Угорь оглушён на 8 с!",
				})
			end)
		elseif abilityId == "SwitchgearPhaseAssist" then
			_turbineAssistUntil = now + 18.0
			broadcastState({
				Notice = player.DisplayName
					.. " расширил зелёный сектор 50 Гц и открыл пеленг Маяка!",
			})
		end
	end
end

local function getRepairPart(rep: any): BasePart?
	if rep.Zone == "Zone2_Boiler" then
		for _, t in ipairs(_activeTasks) do
			if t.Zone == "Zone2_Boiler" and t.Index == rep.Index then
				return t.Part
			end
		end
	elseif rep.Zone == "Zone1_Cooling" then
		for _, box in ipairs(_coolingBoxes) do
			if box.Index == rep.Index then
				return box.Part
			end
		end
	elseif rep.Zone == "Zone3_Switchgear" then
		for _, n in ipairs(_fusePanelNodes) do
			if n.Kind == rep.Kind and n.Index == rep.Index then
				return n.Part
			end
		end
	end
	return nil
end

local function isRepairInRange(player: Player, rep: any): boolean
	local part = getRepairPart(rep)
	if part == nil then
		return false
	end
	local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if hrp == nil or not hrp:IsA("BasePart") then
		return false
	end
	return (hrp.Position - part.Position).Magnitude <= 26
end

local function handleClientAction(player: Player, payload: any)
	if
		not _active
		or RoundClock.IsPaused()
		or not isParticipant(player)
		or typeof(payload) ~= "table"
	then
		return
	end
	local kind = tostring(payload.Kind or payload.Action or "")

	if kind == "LeaveConsole" then
		_seatedHelpers[player] = nil
		updatePortalsAndBoard()
		broadcastState()
		return
	elseif kind == "SitConsole" then
		if not isInField(player) and not ReviveService.IsDowned(player) then
			_boardedSet[player] = nil
			_seatedHelpers[player] = if payload.Post == 2 then 2 else 1
			updatePortalsAndBoard()
			broadcastState()
		end
		return
	elseif kind == "CancelRepair" then
		_playerRepairing[player] = nil
		broadcastState()
		return
	elseif kind == "RepairNoise" then
		NoiseService.AddNoise(18, "ReactorRepairSlip")
		if _monster ~= nil then
			local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if hrp ~= nil and hrp:IsA("BasePart") then
				local cfg = ReactorCfg.Monsters[_monster.Zone]
				local d = (hrp.Position - _monster.Root.Position).Magnitude
				if d <= cfg.NoiseRange then
					_monster.AlertPos = hrp.Position
					_monster.AlertUntil = RoundClock.Now() + 8.0
				end
			end
		end
		return
	elseif kind == "HelperAbility" then
		handleHelperAbility(player, tonumber(payload.Tier) or 0, tostring(payload.AbilityId or ""))
		return
	elseif kind == "CompleteRepair" then
		local rep = _playerRepairing[player]
		if
			rep == nil
			or _phase ~= "InZone"
			or _activeZone ~= rep.Zone
			or ReviveService.IsDowned(player)
		then
			_playerRepairing[player] = nil
			return
		end
		_playerRepairing[player] = nil
		if not isRepairInRange(player, rep) then
			local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if hrp ~= nil and hrp:IsA("BasePart") then
				playSoundAt(hrp, AudioConfig.Sfx.ShopError.SoundId, 0.75, 1.15)
				DialogueService.PlayVoice("F_RX12", {
					Targets = { player },
					Priority = DialogueService.Priority.Hint,
					CooldownKey = "RX_TooFar_" .. tostring(player.UserId),
					CooldownSec = 22,
					Portrait = "KioskSmug",
				})
			end
			broadcastState()
			return
		end

		if rep.Zone == "Zone2_Boiler" then
			for _, t in ipairs(_activeTasks) do
				if t.Index == rep.Index and not t.Completed then
					local hrp = player.Character
						and player.Character:FindFirstChild("HumanoidRootPart")
					if
						hrp == nil
						or not hrp:IsA("BasePart")
						or (hrp.Position - t.Part.Position).Magnitude > 26
					then
						if
							hrp ~= nil
							and hrp:IsA("BasePart")
							and (hrp.Position - t.Part.Position).Magnitude > 26
						then
							playSoundAt(hrp, AudioConfig.Sfx.ShopError.SoundId, 0.75, 1.15)
							DialogueService.PlayVoice("F_RX12", {
								Targets = { player },
								Priority = DialogueService.Priority.Hint,
								CooldownKey = "RX_TooFar_" .. tostring(player.UserId),
								CooldownSec = 22,
								Portrait = "KioskSmug",
							})
						end
						broadcastState()
						return
					end
					t.Completed = true
					t.Prompt.Enabled = false
					if t.Highlight ~= nil then
						t.Highlight.Enabled = false
					end
					playSoundAt(t.Part, AudioConfig.Sfx.MetalDoorOpen.SoundId, 0.85, 1.08)
					if checkZoneCompleted("Zone2_Boiler") then
						evacuateFieldTeam(
							"Котельная восстановлена! Открыт лифт 2 — Бассейн охлаждения.",
							true
						)
					else
						broadcastState({
							Notice = player.DisplayName .. " закрыл: " .. t.Label,
						})
					end
					return
				end
			end
		elseif rep.Zone == "Zone1_Cooling" then
			local rodId = _coolingCarriedBy[player]
			if rodId == nil then
				return
			end
			for _, box in ipairs(_coolingBoxes) do
				if box.Index == rep.Index and not box.Completed then
					box.Completed = true
					box.Prompt.Enabled = false
					if box.Highlight ~= nil then
						box.Highlight.Enabled = false
					end
					local strip = box.Part:FindFirstChild("GlowStrip")
					if strip ~= nil and strip:IsA("BasePart") then
						strip.Color = Color3.fromRGB(68, 245, 132)
					end
					_coolingCarriedBy[player] = nil
					player:SetAttribute("CarryingFuse", false)
					_coolingInserted += 1
					playSoundAt(box.Part, AudioConfig.Sfx.FuseInsert.SoundId, 0.9, 1.0)
					if checkZoneCompleted("Zone1_Cooling") then
						evacuateFieldTeam(
							"Охлаждение запущено! Открыт лифт 3 — Электрощитовая.",
							true
						)
					else
						broadcastState({
							Notice = string.format(
								"Стержень установлен (%d/%d)!",
								_coolingInserted,
								_coolingNeeded
							),
						})
					end
					return
				end
			end
		elseif rep.Zone == "Zone3_Switchgear" then
			if
				rep.Kind == "FuseLatch"
				and _switchgearFuseCarrier == player
				and not _switchgearDone.Fuse
			then
				_switchgearDone.Fuse = true
				_switchgearFuseCarrier = nil
				player:SetAttribute("CarryingFuse", false)
				for _, n in ipairs(_fusePanelNodes) do
					if n.Kind == "FuseLatch" then
						n.Completed = true
						n.Prompt.Enabled = false
						if n.Highlight ~= nil then
							n.Highlight.Enabled = false
						end
					end
				end
				updatePortalsAndBoard()
				broadcastState({
					Notice = "Предохранитель ПН-2 зафиксирован в нужном щитке!",
				})
			elseif rep.Kind == "TurbineSync" and not _switchgearDone.Turbine then
				_switchgearDone.Turbine = true
				for _, n in ipairs(_fusePanelNodes) do
					if n.Kind == "TurbineSync" then
						n.Completed = true
						n.Prompt.Enabled = false
						if n.Highlight ~= nil then
							n.Highlight.Enabled = false
						end
					end
				end
				broadcastState({
					Notice = "Генератор синхронизирован на 50 Гц!",
				})
			elseif rep.Kind == "BreakerSurge" and not _switchgearDone.Breaker then
				_switchgearDone.Breaker = true
				for _, n in ipairs(_fusePanelNodes) do
					if n.Kind == "BreakerSurge" then
						n.Completed = true
						n.Prompt.Enabled = false
						if n.Highlight ~= nil then
							n.Highlight.Enabled = false
						end
					end
				end
				broadcastState({
					Notice = "Перегрузка автоматов полностью сброшена!",
				})
			end
			if checkZoneCompleted("Zone3_Switchgear") then
				evacuateFieldTeam(
					"Электрощитовая запущена! Реакторный блок №66 спасён!",
					true
				)
			end
		end
	end
end

local function cleanupRound()
	_active = false
	_phase = "Hub"
	_evacuating = false
	_evacEpoch += 1
	clearZoneRuntime()
	Workspace:SetAttribute("RadioTowerMinigameActive", false)
	for _, p in ipairs(Players:GetPlayers()) do
		p:SetAttribute("InRadioTowerMinigame", false)
		p:SetAttribute("ReactorSubZone", nil)
		p:SetAttribute("InReactorLift", false)
		p:SetAttribute("CarryingFuse", false)
	end
	table.clear(_participants)
	table.clear(_fieldPlayers)
	table.clear(_boardedSet)
	table.clear(_completedZones)
	table.clear(_seatedHelpers)
	table.clear(_zoneVolumes)
	table.clear(_safeZones)
	table.clear(_airPockets)
	table.clear(_hidingSpots)
	table.clear(_steamEmitters)
	table.clear(_flashLamps)
	table.clear(_flashBaseBrightness)
	table.clear(_portals)
	table.clear(_playerSubZone)
	table.clear(_playerUnderwater)
	table.clear(_shockSlowUntil)
	table.clear(_playerRepairing)
	Workspace:SetAttribute("ReactorCoolingSonarUntil", 0)
	for _, p in ipairs(Players:GetPlayers()) do
		p:SetAttribute("ReactorUnderwater", false)
		restoreShockSlow(p)
	end
	_waterVolume = nil
	_coreGlow = nil
	_coreLight = nil
	_boardTitle = nil
	_boardZ1 = nil
	_boardZ2 = nil
	_boardZ3 = nil
	_boardCode = nil
	_currentStageIdx = 1
	DialogueService.SetDownedOverride(nil)
	if _roundTrove ~= nil then
		_roundTrove:Clean()
		_roundTrove = nil
	end
end

finishRound = function(victory: boolean, reason: string)
	if not _active then
		return
	end
	local team = table.clone(_participants)
	local cleared = getCompletedCount()
	local wasAborted = RoundLifecycle.IsClosed()
	local core = _coreGlow

	cleanupRound()
	RoundLifecycle.Finish("RadioTower")

	if victory then
		if core ~= nil then
			playSoundAt(core, AudioConfig.Sfx.ReactorPowerup.SoundId, 0.9, 1.0)
		end
		GameStateService.MarkStageCompleted(3)
		for _, p in ipairs(team) do
			if p.Parent == Players then
				EconomyService.AddTokens(p, RT_CFG.RewardTokens)
			end
		end
		broadcastState({ Active = false, Result = "Victory", Notice = reason })
		DialogueService.TriggerVictoryQuip("RadioTower", team)
		RoundLifecycle.Delay(2.0, function()
			ReviveService.ResetAllToHub(team)
		end)
	else
		local reward = RT_CFG.LossBaseTokens + cleared * 20
		for _, p in ipairs(team) do
			if p.Parent == Players then
				EconomyService.AddTokens(p, reward)
			end
		end
		broadcastState({
			Active = false,
			Result = if wasAborted then "Aborted" else "Defeat",
			Notice = reason,
		})
		ReviveService.ResetAllToHub(team)
	end
end

function RadioTowerMinigameService.StunActiveMonster(seconds: number): boolean
	if not _active or _phase ~= "InZone" or _monster == nil then
		return false
	end
	stunMonster(_monster, RoundClock.Now() + math.max(0.5, seconds))
	return true
end

function RadioTowerMinigameService.GetSafePosition(player: Player): Vector3
	if _active and _phase == "InZone" and _activeZone ~= nil and isInField(player) then
		local meta = ReactorCfg.Zones[_activeZone]
		if meta ~= nil then
			return meta.SafeEntryPos + Vector3.new(0, 3.2, 0)
		end
	end
	local arena = getArena()
	local spawns = if arena ~= nil then arena:FindFirstChild("PlayerSpawns") else nil
	if spawns ~= nil then
		for _, c in ipairs(spawns:GetChildren()) do
			if c:IsA("BasePart") then
				return c.Position + Vector3.new(0, 3.2, 0)
			end
		end
	end
	return Vector3.new(2000, 174, -187)
end

function RadioTowerMinigameService.GetAdminState(): { [string]: any }
	local now = RoundClock.Now()
	local fieldIds: { number } = {}
	for _, p in ipairs(_fieldPlayers) do
		table.insert(fieldIds, p.UserId)
	end
	local helperIds: { number } = {}
	for p in pairs(_seatedHelpers) do
		table.insert(helperIds, p.UserId)
	end
	local doneCount = getCompletedCount()
	local stunLeft = if _monster ~= nil and _monster.StunUntil > now
		then math.ceil(_monster.StunUntil - now)
		else 0
	local shockIn = if _shockWarnUntil > now then math.ceil(_shockWarnUntil - now) else 0
	return {
		Active = _active,
		Phase = _phase,
		ActiveZone = _activeZone,
		UnlockedZone = getCurrentUnlockedZoneId(),
		CompletedZones = table.clone(_completedZones),
		CompletedCount = doneCount,
		TotalZones = #ReactorCfg.ZoneOrder,
		TargetPanelNumber = _switchgearTargetPanel,
		FieldUserIds = fieldIds,
		HelperUserIds = helperIds,
		MonsterName = if _monster ~= nil then _monster.Model.Name else nil,
		MonsterStunRemaining = stunLeft,
		CoolingShockIn = shockIn,
		CoolingInserted = _coolingInserted,
		CoolingNeeded = _coolingNeeded,
		SwitchgearDone = table.clone(_switchgearDone),
	}
end

function RadioTowerMinigameService.DelayHazard(seconds: number): boolean
	if not _active then
		return false
	end
	local now = RoundClock.Now()
	local sec = math.clamp(seconds, 5, 30)
	_tier2ReadyAt = math.max(_tier2ReadyAt, now) + sec
	if _monster ~= nil then
		stunMonster(_monster, math.max(_monster.StunUntil, now) + math.min(sec, 8))
	end
	broadcastState({
		Notice = string.format("Пульт сдвинул угрозу на %d с.", sec),
	})
	return true
end

function RadioTowerMinigameService.EvacuateSafe(): boolean
	if not _active or _phase ~= "InZone" then
		return false
	end
	evacuateFieldTeam("Безопасная эвакуация ведущим.", false)
	return true
end

function RadioTowerMinigameService.SimulateCoopHelper(host: Player): (boolean, string)
	if not _active then
		return false, "Реактор сейчас не активен"
	end
	local zId = _activeZone or getCurrentUnlockedZoneId()
	if zId == nil then
		return false, "Все зоны завершены"
	end
	local now = RoundClock.Now()
	if zId == "Zone2_Boiler" then
		_boilerBoostUntil = now + 18
		_steamSuppressedUntil = now + 12
		for _, pe in ipairs(_steamEmitters) do
			pe.Enabled = false
		end
		if _monster ~= nil then
			stunMonster(_monster, now + 8)
		end
		broadcastState({
			Notice = "Кооп-симуляция: пар сброшен и маяки включены.",
		})
		return true,
			"Котельная: пар сброшен, маяки включены ("
				.. host.DisplayName
				.. ")"
	elseif zId == "Zone1_Cooling" then
		_sonarHighlightUntil = now + 15
		Workspace:SetAttribute("ReactorCoolingSonarUntil", Workspace:GetServerTimeNow() + 15)
		if _monster ~= nil then
			stunMonster(_monster, now + 8)
		end
		broadcastState({ Notice = "Кооп-симуляция: сонар и стан угря." })
		return true, "Охлаждение: сонар 15с, угорь оглушён 8с"
	elseif zId == "Zone3_Switchgear" then
		_turbineAssistUntil = now + 20
		if _monster ~= nil then
			stunMonster(_monster, now + 8)
		end
		local panelTxt = tostring(_switchgearTargetPanel or "?")
		broadcastState({
			Notice = "Кооп-симуляция: нужный щиток №" .. panelTxt,
		})
		return true,
			"Щитовая: целевой щиток №"
				.. panelTxt
				.. ", фаза 50 Гц расширена"
	end
	return false, "Неизвестная зона"
end

function RadioTowerMinigameService.IsActive(): boolean
	return _active
end

function RadioTowerMinigameService.GetDebugState(): { [string]: any }
	return {
		Active = _active,
		Phase = _phase,
		ActiveZone = _activeZone,
		UnlockedZone = getCurrentUnlockedZoneId(),
		CompletedZones = table.clone(_completedZones),
		CompletedCount = getCompletedCount(),
		HelperCount = getHelperCount(),
		CoolingInserted = _coolingInserted,
		CoolingNeeded = _coolingNeeded,
		SwitchgearPanel = _switchgearTargetPanel,
		SwitchgearDone = table.clone(_switchgearDone),
		MonsterName = if _monster ~= nil then _monster.Model.Name else nil,
		MonsterStunned = _monster ~= nil and RoundClock.Now() < _monster.StunUntil,
		BoilerBoost = RoundClock.Now() < _boilerBoostUntil,
		TurbineAssist = RoundClock.Now() < _turbineAssistUntil,
	}
end

function RadioTowerMinigameService.DebugBoardPlayer(player: Player, zoneId: string?)
	if not _active then
		return
	end
	local target = zoneId or getCurrentUnlockedZoneId()
	if target == nil or getCurrentUnlockedZoneId() ~= target then
		return
	end
	_seatedHelpers[player] = nil
	_boardedSet[player] = true
	if _phase == "Hub" then
		_phase = "Boarding"
		_boardingDeadline = RoundClock.Now() + 0.1
	end
end

function RadioTowerMinigameService.DebugCompleteCurrentZone()
	if not _active or _phase ~= "InZone" or _activeZone == nil then
		return
	end
	evacuateFieldTeam("Зона завершена (QA).", true)
end

function RadioTowerMinigameService.Abort()
	if not _active then
		return
	end
	finishRound(false, "Раунд Реакторного блока прерван.")
end

function RadioTowerMinigameService.ForceComplete()
	if not _active then
		return
	end
	for _, zId in ipairs(ReactorCfg.ZoneOrder) do
		_completedZones[zId] = true
	end
	updatePortalsAndBoard()
	finishRound(true, "Реактор №66 полностью восстановлен!")
end

function RadioTowerMinigameService.StartRound(_initiator: Player?): (boolean, string?)
	if _active then
		return false, "Реакторный блок уже запущен"
	end
	if not RoundLifecycle.TryBegin("RadioTower") then
		return false, "Другая миниигра уже активна"
	end
	local arena = getArena()
	if arena == nil then
		RoundLifecycle.Finish("RadioTower")
		return false, "Не найдена Workspace.Map.RadioTowerArena"
	end

	local team: { Player } = {}
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Parent == Players and not p:GetAttribute("IsSpectatorHost") then
			table.insert(team, p)
		end
	end
	if #team == 0 then
		RoundLifecycle.Finish("RadioTower")
		return false, "Нет активных игроков"
	end

	_roundTrove = Trove.new()
	_active = true
	_evacuating = false
	_descentEpoch += 1
	_evacEpoch += 1
	_participants = team
	_phase = "Hub"
	_currentStageIdx = 1
	table.clear(_completedZones)
	table.clear(_fieldPlayers)
	table.clear(_boardedSet)
	table.clear(_seatedHelpers)
	_tier1ReadyAt = 0
	_tier2ReadyAt = 0
	_rxFirstDownSpoken = false
	_rxDispatchSpoken = false
	_rxLastZoneSpoken = false
	_rxHumSpoken = false
	_rxLastBeaconWarnAt = 0
	table.clear(_rxZoneIntroSpoken)
	DialogueService.SetDownedOverride(function(_player: Player): boolean
		if _active and not _rxFirstDownSpoken then
			_rxFirstDownSpoken = true
			DialogueService.PlayVoice("F_RX15", {
				Targets = _participants,
				Priority = DialogueService.Priority.Story,
				Portrait = "Kiosk",
			})
			return true
		end
		return false
	end)
	Workspace:SetAttribute("RadioTowerMinigameActive", true)

	local zvFolder = arena:FindFirstChild("ZoneVolumes")
	if zvFolder ~= nil then
		for _, c in ipairs(zvFolder:GetChildren()) do
			if c:IsA("BasePart") then
				_zoneVolumes[c.Name] = c
			end
		end
	end
	local szFolder = arena:FindFirstChild("SafeZones")
	if szFolder ~= nil then
		for _, c in ipairs(szFolder:GetChildren()) do
			if c:IsA("BasePart") then
				_safeZones[c.Name] = c
			end
		end
	end

	local hub = arena:FindFirstChild("Zone0_Hub")
	if hub ~= nil then
		local core = hub:FindFirstChild("ReactorCore") or hub
		local glow = core:FindFirstChild("CoreGlow", true)
		if glow ~= nil and glow:IsA("BasePart") then
			_coreGlow = glow
		end
		local light = core:FindFirstChild("CoreLight", true)
			or core:FindFirstChildWhichIsA("PointLight", true)
		if light ~= nil and light:IsA("PointLight") then
			_coreLight = light
		end
		local board = hub:FindFirstChild("StatusBoard")
		local screen = board and board:FindFirstChild("ScreenPart", true)
		if screen ~= nil and screen:IsA("BasePart") then
			buildStatusBoardGui(screen)
		end
		bindDispatchDesk(hub)
	end

	local z1 = arena:FindFirstChild("Zone1_Cooling")
	if z1 ~= nil then
		local wv = z1:FindFirstChild("WaterVolume")
		if wv ~= nil and wv:IsA("BasePart") then
			_waterVolume = wv
		end
		local apFolder = z1:FindFirstChild("AirPockets")
		if apFolder ~= nil then
			for _, pk in ipairs(apFolder:GetChildren()) do
				local bp = findBasePart(pk)
				if bp ~= nil then
					table.insert(_airPockets, bp)
				end
			end
		end
	end
	local z2 = arena:FindFirstChild("Zone2_Boiler")
	if z2 ~= nil then
		local svFolder = z2:FindFirstChild("SteamVents")
		if svFolder ~= nil then
			for _, d in ipairs(svFolder:GetDescendants()) do
				if d:IsA("ParticleEmitter") then
					table.insert(_steamEmitters, d)
				end
			end
		end
	end
	local z3 = arena:FindFirstChild("Zone3_Switchgear")
	if z3 ~= nil then
		local flFolder = z3:FindFirstChild("FlashLamps")
		if flFolder ~= nil then
			for _, d in ipairs(flFolder:GetDescendants()) do
				if d:IsA("Light") then
					table.insert(_flashLamps, d)
					_flashBaseBrightness[d] = d.Brightness
				end
			end
		end
	end

	buildLiftPortals(arena)
	updatePortalsAndBoard()

	local spawnsFolder = arena:FindFirstChild("PlayerSpawns")
	local spawns: { BasePart } = {}
	if spawnsFolder ~= nil then
		for _, sp in ipairs(spawnsFolder:GetChildren()) do
			if sp:IsA("BasePart") then
				table.insert(spawns, sp)
			end
		end
		table.sort(spawns, function(a, b)
			return a.Name < b.Name
		end)
	end
	for idx, p in ipairs(_participants) do
		p:SetAttribute("InRadioTowerMinigame", true)
		p:SetAttribute("ReactorSubZone", "Zone0_Hub")
		p:SetAttribute("CarryingFuse", false)
		p:SetAttribute("InReactorLift", false)
		p:SetAttribute("ReactorUnderwater", false)
		_playerSubZone[p] = "Zone0_Hub"
		_playerUnderwater[p] = false
		if #spawns > 0 and p.Character ~= nil then
			p.Character:PivotTo(spawns[((idx - 1) % #spawns) + 1].CFrame + Vector3.new(0, 2.5, 0))
		end
	end

	broadcastState({
		Notice = "Блок №66: зачистите 3 зоны по очереди. Садитесь за пульт в Хабе, чтобы помогать группе!",
	})

	local lastBroadcast = 0.0
	_roundTrove:Add(task.spawn(function()
		while _active do
			local dt = 0.2
			RoundClock.Wait(dt)
			if not _active then
				break
			end
			local now = RoundClock.Now()

			if _phase == "Boarding" then
				local readyCount = 0
				for _ in pairs(_boardedSet) do
					readyCount += 1
				end
				if now >= _boardingDeadline or readyCount == #_participants then
					local target = getCurrentUnlockedZoneId()
					if target ~= nil then
						enterZone(target)
					else
						_phase = "Hub"
					end
				end
			end

			if _steamSuppressedUntil > 0 and now >= _steamSuppressedUntil then
				_steamSuppressedUntil = 0
				for _, pe in ipairs(_steamEmitters) do
					pe.Enabled = true
				end
			end

			-- Update player zones & underwater visibility state (no oxygen drain)
			for _, p in ipairs(_participants) do
				if p.Parent ~= Players then
					continue
				end
				if _shockSlowUntil[p] ~= nil and now >= _shockSlowUntil[p] then
					restoreShockSlow(p)
				end
				local hrp = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
				if hrp == nil or not hrp:IsA("BasePart") then
					continue
				end
				local pos = hrp.Position
				local activeRepair = _playerRepairing[p]
				if
					activeRepair ~= nil
					and (ReviveService.IsDowned(p) or not isRepairInRange(p, activeRepair))
				then
					_playerRepairing[p] = nil
				end
				local detected = _playerSubZone[p] or "Zone0_Hub"
				for zName, zPart in pairs(_zoneVolumes) do
					if isInsidePart(pos, zPart, 4) then
						detected = zName
						break
					end
				end
				if _playerSubZone[p] ~= detected then
					_playerSubZone[p] = detected
					p:SetAttribute("ReactorSubZone", detected)
				end

				local inWater = false
				local submerged = false
				if _waterVolume ~= nil and detected == "Zone1_Cooling" then
					local waterTopY = _waterVolume.Position.Y + _waterVolume.Size.Y * 0.5
					local surfY = if waterTopY > 20
						then (waterTopY + 0.65)
						else ReactorCfg.Water.SurfaceY
					local subY = if waterTopY > 20
						then (waterTopY - 1.1)
						else ReactorCfg.Water.SubmergeY
					if isInsidePart(pos, _waterVolume, 2.0) and pos.Y < surfY then
						inWater = true
						submerged = pos.Y < subY
					end
				end
				_playerUnderwater[p] = inWater
				if p:GetAttribute("ReactorUnderwater") ~= submerged then
					p:SetAttribute("ReactorUnderwater", submerged)
				end
			end

			if _phase == "InZone" then
				stepMonster(dt, now)

				-- Drop Switchgear fuse if carrier went down
				if
					_switchgearFuseCarrier ~= nil
					and (
						_switchgearFuseCarrier.Parent ~= Players
						or ReviveService.IsDowned(_switchgearFuseCarrier)
					)
				then
					_switchgearFuseCarrier:SetAttribute("CarryingFuse", false)
					_switchgearFuseCarrier = nil
					if not _switchgearDone.Fuse then
						spawnSwitchgearFuse()
					end
				end

				-- Check field team wipe -> evacuate back to Hub keeping completed zones!
				if #_fieldPlayers > 0 and not _evacuating then
					local anyAlive = false
					for _, fp in ipairs(_fieldPlayers) do
						if fp.Parent == Players and not ReviveService.IsDowned(fp) then
							anyAlive = true
							break
						end
					end
					if not anyAlive and not (_monster and _monster.Grip) then
						evacuateFieldTeam(
							"Выездная группа обморожена! Эвакуация в Хаб — пройденные зоны сохранены.",
							false
						)
					end
				end
			end

			if now - lastBroadcast >= 0.4 then
				lastBroadcast = now
				broadcastState()
			end
		end
	end))

	return true, nil
end

function RadioTowerMinigameService.Init()
	if _initialized then
		return
	end
	_initialized = true
	Workspace:SetAttribute("RadioTowerMinigameActive", false)
end

function RadioTowerMinigameService.Start()
	ensureAnimFolderReplicated("CoolantEel66Animations")
	ensureAnimFolderReplicated("BoilerStalker66Animations")
	ensureAnimFolderReplicated("Beacon66Animations")

	local bridge = ServerScriptService:FindFirstChild("_RadioTowerRoundBridge")
	if bridge == nil then
		local bf = Instance.new("BindableFunction")
		bf.Name = "_RadioTowerRoundBridge"
		bf.Parent = ServerScriptService
		bridge = bf
		_serviceTrove:Add(bf)
	end
	if bridge ~= nil and bridge:IsA("BindableFunction") then
		bridge.OnInvoke = function(cmd: string, initiator: Player?)
			if cmd == "Start" then
				return RadioTowerMinigameService.StartRound(initiator)
			elseif cmd == "Abort" then
				RadioTowerMinigameService.Abort()
				return true, nil
			end
			return false, "Unknown command"
		end
	end

	local actionEvt = RemoteNames.GetEvent(RemoteNames.Events.RadioTowerAction)
	if actionEvt ~= nil then
		_serviceTrove:Connect(actionEvt.OnServerEvent, handleClientAction)
	end
	local miniEvt = RemoteNames.GetEvent(RemoteNames.Events.MinigameAction)
	if miniEvt ~= nil then
		_serviceTrove:Connect(miniEvt.OnServerEvent, handleClientAction)
	end

	_serviceTrove:Connect(ReviveService.AllPlayersDowned, function()
		if _active then
			if _phase == "InZone" then
				evacuateFieldTeam(
					"Вся группа обморожена! Возвращение в Хаб с сохранением прогресса.",
					false
				)
			elseif _phase == "Hub" or _phase == "Boarding" then
				for _, p in ipairs(_participants) do
					if p.Parent == Players then
						ReviveService.RevivePlayer(p)
					end
				end
			end
		end
	end)

	_serviceTrove:Connect(Players.PlayerRemoving, function(player: Player)
		_playerSubZone[player] = nil
		_playerUnderwater[player] = nil
		restoreShockSlow(player)
		_playerRepairing[player] = nil
		_seatedHelpers[player] = nil
		_boardedSet[player] = nil
		local coolingRod = _coolingCarriedBy[player]
		_coolingCarriedBy[player] = nil
		if coolingRod ~= nil then
			player:SetAttribute("CarryingFuse", false)
			if
				_active
				and _phase == "InZone"
				and _activeZone == "Zone1_Cooling"
				and _coolingNeeded > 0
			then
				_coolingNeeded -= 1
				if _coolingInserted >= _coolingNeeded then
					evacuateFieldTeam(
						"Носитель стержня покинул игру — охлаждение запущено! Открыт лифт 3 — Электрощитовая.",
						true
					)
				else
					broadcastState()
				end
			end
		end
		if _switchgearFuseCarrier == player then
			_switchgearFuseCarrier = nil
			if _active and _phase == "InZone" and not _switchgearDone.Fuse then
				spawnSwitchgearFuse()
			end
		end
		local wasField = false
		for i = #_fieldPlayers, 1, -1 do
			if _fieldPlayers[i] == player then
				table.remove(_fieldPlayers, i)
				wasField = true
			end
		end
		for i = #_participants, 1, -1 do
			if _participants[i] == player then
				table.remove(_participants, i)
			end
		end
		if _active and #_participants == 0 then
			finishRound(
				false,
				"Все участники покинули Реакторный блок."
			)
		elseif _active then
			if
				wasField
				and #_fieldPlayers == 0
				and not _evacuating
				and (_phase == "InZone" or _phase == "LiftDescending")
			then
				evacuateFieldTeam(
					"Выездная группа покинула зону! Эвакуация в Хаб — пройденные зоны сохранены.",
					false
				)
			elseif not _evacuating then
				local anyAlive = false
				for _, p in ipairs(_participants) do
					if p.Parent == Players and not ReviveService.IsDowned(p) then
						anyAlive = true
						break
					end
				end
				if not anyAlive then
					RoundLifecycle.Delay(3.0, function()
						if not _active or _evacuating then
							return
						end
						if _phase ~= "InZone" and _phase ~= "Hub" and _phase ~= "Boarding" then
							return
						end
						for _, p in ipairs(_participants) do
							if p.Parent == Players and not ReviveService.IsDowned(p) then
								return
							end
						end
						finishRound(
							false,
							"Все оставшиеся участники обморожены."
						)
					end)
				end
			end
		end
	end)
end

function RadioTowerMinigameService.Destroy()
	cleanupRound()
	_serviceTrove:Clean()
end

function RadioTowerMinigameService.DriveStatus(): (string, number)
	local m = _monster
	if not m then
		return "Busy", 0
	end
	local now = RoundClock.Now()
	if now < m.StunUntil then
		return "Stun", m.StunUntil - now
	end
	if m.Grip or now < m.KillUntil then
		return "Busy", math.max(0, m.KillUntil - now)
	end
	return "Move", if m.IsUnderwater then math.max(0, m.NextLungeAt - now) else 0
end

function RadioTowerMinigameService.DriveRoot(): BasePart?
	local m = _monster
	return if _active and _phase == "InZone" and m then m.Root else nil
end

return RadioTowerMinigameService
