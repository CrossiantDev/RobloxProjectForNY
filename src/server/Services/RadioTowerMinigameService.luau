--!strict
-- Этап 4: Реакторный блок №66 (4 зоны: Реакторный зал, Охлаждение, Котельная, Электрощитовая).

local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local AudioConfig = require(ReplicatedStorage.Shared.Config.AudioConfig)
local MinigameConfig = require(ReplicatedStorage.Shared.Config.MinigameConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Trove = require(ReplicatedStorage.Packages.Trove)

local DialogueService = require(script.Parent.DialogueService)
local EconomyService = require(script.Parent.EconomyService)
local GameStateService = require(script.Parent.GameStateService)
local NoiseService = require(script.Parent.NoiseService)
local ReviveService = require(script.Parent.ReviveService)
local RoundClock = require(script.Parent.Parent.Util.RoundClock)
local RoundLifecycle = require(script.Parent.Parent.Util.RoundLifecycle)

local RadioTowerMinigameService = {}

local RT_CFG = MinigameConfig.RadioTower

-- Баланс Реакторного блока №66 (с учётом габаритов V2: 1800×94×1500)
local BASE_HEAT_RATE = 0.85 -- %/с при отсутствии аварий
local FAULT_RATE_ONE = 0.42 -- множитель при 1 активной аварии
local FAULT_RATE_MANY = 0.12 -- множитель при 2+ авариях
local REPAIR_HEAT_BONUS_Z1 = 9
local REPAIR_HEAT_BONUS_Z2 = 10
local REPAIR_HEAT_BONUS_Z3 = 14

local ZONE2_UNLOCK_HEAT = 25
local ZONE3_UNLOCK_HEAT = 55

local FAULT_INTERVAL_Z1 = 22
local FAULT_INTERVAL_Z2 = 26
local FAULT_INTERVAL_Z3 = 32

local HELP_CD_COOLING = 18
local HELP_CD_BOILER = 18
local HELP_CD_SWITCHGEAR = 20

local WATER_SURFACE_Y = 5.75 -- ниже мостика (Y=6, HRP~9): в воде на поверхности уже доступны ВСПЛЫТЬ/НЫРНУТЬ
local WATER_SUBMERGE_Y = 4.3 -- глубже поверхности воды (5.2): расходуется кислород
local OXYGEN_DRAIN_PER_SEC = 2.6 -- ~38 секунд под водой (камерная V3 72x68)
local OXYGEN_REFILL_PER_SEC = 48.0

type ValveEntry = {
	Index: number,
	Zone: string,
	Name: string,
	SectorLabel: string,
	Kind: string, -- "Wheel" | "Lever"
	Part: BasePart,
	Prompt: ProximityPrompt,
	Highlight: Highlight?,
}

type PanelEntry = {
	Number: number,
	Part: BasePart,
	Prompt: ProximityPrompt,
	Highlight: Highlight?,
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
	LastPathAt: number,
	PathPoints: { Vector3 },
	PathIdx: number,
	IsUnderwater: boolean,
	IsBeacon: boolean,
	SpotLights: { SpotLight },
}

local _serviceTrove = Trove.new()
local _roundTrove: any = nil
local _initialized = false
local _active = false
local _participants: { Player } = {}

local _heat = 0.0
local _faultsFixed = 0

local _coolingValves: { ValveEntry } = {}
local _boilerValves: { ValveEntry } = {}
local _steamEmitters: { ParticleEmitter } = {}
local _airPockets: { BasePart } = {}
local _waterVolume: BasePart? = nil
local _zoneVolumes: { [string]: BasePart } = {}
local _safeZones: { [string]: BasePart } = {}
local _liftResets: { () -> () } = {}
local _fuseSpawns: { BasePart } = {}
local _fusePanels: { PanelEntry } = {}
local _flashLamps: { Light } = {}

local _coreGlow: BasePart? = nil
local _coreLight: PointLight? = nil
local _boardTitle: TextLabel? = nil
local _boardZ1: TextLabel? = nil
local _boardZ2: TextLabel? = nil
local _boardZ3: TextLabel? = nil
local _boardCode: TextLabel? = nil

-- Текущие аварии
local _activeCoolingValveIdx: number? = nil
local _activeBoilerValveIdx: number? = nil
local _activeSwitchgearPanelNum: number? = nil
local _activeFusePickup: BasePart? = nil
local _fuseCarrier: Player? = nil

local _nextFaultZ1 = 0.0
local _nextFaultZ2 = 0.0
local _nextFaultZ3 = 0.0

-- Кулдауны пульта помощи (Зона 0)
local _helpReadyCooling = 0.0
local _helpReadyBoiler = 0.0
local _helpReadySwitchgear = 0.0
local _steamSuppressedUntil = 0.0

-- Персональное состояние игроков
local _playerOxygen: { [Player]: number } = {}
local _playerSubZone: { [Player]: string } = {}
local _playerUnderwater: { [Player]: boolean } = {}
local _playerRepairing: { [Player]: { Zone: string, Index: number, Kind: string, Label: string }? } =
	{}

-- Монстры 3 зон
local _monsters: { [string]: MonsterEntry } = {}

local function isParticipant(player: Player): boolean
	for _, p in ipairs(_participants) do
		if p == player then
			return true
		end
	end
	return false
end

local function isInsidePart(pos: Vector3, part: BasePart, padY: number?): boolean
	local localPos = part.CFrame:PointToObjectSpace(pos)
	local half = part.Size * 0.5
	local py = padY or 0
	return math.abs(localPos.X) <= half.X
		and math.abs(localPos.Y) <= (half.Y + py)
		and math.abs(localPos.Z) <= half.Z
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

local function getArena(): Instance?
	local map = Workspace:FindFirstChild("Map")
	return if map ~= nil then map:FindFirstChild("RadioTowerArena") else nil
end

local function playSoundAt(part: BasePart, soundId: string, volume: number, speed: number?)
	local s = Instance.new("Sound")
	s.SoundId = soundId
	s.Volume = volume
	s.PlaybackSpeed = speed or 1
	s.RollOffMaxDistance = 140
	s.Parent = part
	s:Play()
	task.delay(4, function()
		if s.Parent ~= nil then
			s:Destroy()
		end
	end)
end

local function getActiveFaultCount(): number
	local n = 0
	if _activeCoolingValveIdx ~= nil then
		n += 1
	end
	if _activeBoilerValveIdx ~= nil then
		n += 1
	end
	if _activeSwitchgearPanelNum ~= nil then
		n += 1
	end
	return n
end

local function updateReactorVisuals()
	local pct = math.clamp(_heat / 100, 0, 1)
	if _coreLight ~= nil then
		_coreLight.Brightness = 1.2 + pct * 4.2
		_coreLight.Range = 28 + pct * 36
		_coreLight.Color =
			Color3.fromRGB(255, math.floor(145 + pct * 65), math.floor(65 + pct * 55))
	end
	if _coreGlow ~= nil then
		_coreGlow.Color = Color3.fromRGB(255, math.floor(120 + pct * 95), math.floor(45 + pct * 65))
	end

	if _boardTitle ~= nil then
		_boardTitle.Text = string.format("РЕАКТОР №66  •  %d%%", math.floor(_heat + 0.5))
	end
	if _boardZ1 ~= nil then
		if _activeCoolingValveIdx ~= nil then
			local v = _coolingValves[_activeCoolingValveIdx]
			_boardZ1.Text = "01 ОХЛАЖДЕНИЕ: АВАРИЯ ("
				.. (if v then v.SectorLabel else "ВЕНТИЛЬ")
				.. ")"
			_boardZ1.TextColor3 = Color3.fromRGB(255, 96, 84)
		else
			_boardZ1.Text = "01 ОХЛАЖДЕНИЕ: НОРМА"
			_boardZ1.TextColor3 = Color3.fromRGB(112, 232, 152)
		end
	end
	if _boardZ2 ~= nil then
		if _activeBoilerValveIdx ~= nil then
			local v = _boilerValves[_activeBoilerValveIdx]
			_boardZ2.Text = "02 КОТЕЛЬНАЯ: ДАВЛЕНИЕ ("
				.. (if v then v.SectorLabel else "КЛАПАН")
				.. ")"
			_boardZ2.TextColor3 = Color3.fromRGB(255, 166, 72)
		elseif _heat < ZONE2_UNLOCK_HEAT then
			_boardZ2.Text = "02 КОТЕЛЬНАЯ: ОЖИДАНИЕ ("
				.. tostring(ZONE2_UNLOCK_HEAT)
				.. "%)"
			_boardZ2.TextColor3 = Color3.fromRGB(165, 174, 184)
		else
			_boardZ2.Text = "02 КОТЕЛЬНАЯ: НОРМА"
			_boardZ2.TextColor3 = Color3.fromRGB(112, 232, 152)
		end
	end
	if _boardZ3 ~= nil then
		if _activeSwitchgearPanelNum ~= nil then
			_boardZ3.Text = "03 ЩИТОВАЯ: ВЫБИТ ПРЕДОХРАНИТЕЛЬ!"
			_boardZ3.TextColor3 = Color3.fromRGB(255, 74, 74)
		elseif _heat < ZONE3_UNLOCK_HEAT then
			_boardZ3.Text = "03 ЩИТОВАЯ: ОЖИДАНИЕ ("
				.. tostring(ZONE3_UNLOCK_HEAT)
				.. "%)"
			_boardZ3.TextColor3 = Color3.fromRGB(165, 174, 184)
		else
			_boardZ3.Text = "03 ЩИТОВАЯ: НОРМА"
			_boardZ3.TextColor3 = Color3.fromRGB(112, 232, 152)
		end
	end
	if _boardCode ~= nil then
		if _activeSwitchgearPanelNum ~= nil then
			_boardCode.Text = string.format("ЩИТОК № %d", _activeSwitchgearPanelNum)
			_boardCode.TextColor3 = Color3.fromRGB(255, 78, 66)
		else
			_boardCode.Text = "ЩИТОК № —"
			_boardCode.TextColor3 = Color3.fromRGB(142, 152, 146)
		end
	end
end

local function broadcastState(extra: { [string]: any }?)
	local evt = RemoteNames.GetEvent(RemoteNames.Events.RadioTowerStateChanged)
	if evt == nil then
		return
	end
	local now = RoundClock.Now()
	local z1Label = if _activeCoolingValveIdx ~= nil
			and _coolingValves[_activeCoolingValveIdx] ~= nil
		then _coolingValves[_activeCoolingValveIdx].SectorLabel
		else nil
	local z2Label = if _activeBoilerValveIdx ~= nil
			and _boilerValves[_activeBoilerValveIdx] ~= nil
		then _boilerValves[_activeBoilerValveIdx].SectorLabel
		else nil

	local base: { [string]: any } = {
		Active = _active,
		Mode = "Reactor66",
		HeatPercent = math.floor(_heat + 0.5),
		FaultsFixed = _faultsFixed,
		FaultZ1 = z1Label,
		FaultZ2 = z2Label,
		FaultZ3 = _activeSwitchgearPanelNum ~= nil,
		TargetPanelNumber = if #_participants <= 1 then _activeSwitchgearPanelNum else nil,
		HelpCdCooling = math.max(0, math.ceil(_helpReadyCooling - now)),
		HelpCdBoiler = math.max(0, math.ceil(_helpReadyBoiler - now)),
		HelpCdSwitchgear = math.max(0, math.ceil(_helpReadySwitchgear - now)),
		FuseCarrierName = if _fuseCarrier ~= nil then _fuseCarrier.DisplayName else nil,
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
		payload.Oxygen = math.floor((_playerOxygen[player] or 100) + 0.5)
		payload.CarryingFuse = (_fuseCarrier == player)
		payload.ActiveRepair = _playerRepairing[player]
		-- Оператор в Зоне 0 (или соло-игрок) видит цифру щитка Зоны 3
		if payload.SubZone == "Zone0_Hub" or #_participants <= 1 then
			payload.TargetPanelNumber = _activeSwitchgearPanelNum
		end
		evt:FireClient(player, payload)
	end
end

local function setValveFaultVisual(entry: ValveEntry, faulty: boolean)
	entry.Prompt.Enabled = faulty
	if entry.Highlight ~= nil then
		entry.Highlight.Enabled = faulty
	end
end

local function setPanelFaultVisual(entry: PanelEntry, faulty: boolean)
	entry.Prompt.Enabled = faulty
	if entry.Highlight ~= nil then
		entry.Highlight.Enabled = faulty
	end
end

local function clearActiveFusePickup()
	if _activeFusePickup ~= nil and _activeFusePickup.Parent ~= nil then
		_activeFusePickup:Destroy()
	end
	_activeFusePickup = nil
end

local function spawnFusePickup()
	clearActiveFusePickup()
	if #_fuseSpawns == 0 or _roundTrove == nil then
		return
	end
	local spot = _fuseSpawns[math.random(1, #_fuseSpawns)]
	local fuse = Instance.new("Part")
	fuse.Name = "ActiveReactorFuse"
	fuse.Size = Vector3.new(1.1, 0.7, 2.2)
	fuse.Material = Enum.Material.Neon
	fuse.Color = Color3.fromRGB(255, 198, 72)
	fuse.Anchored = true
	fuse.CanCollide = false
	fuse.CFrame = spot.CFrame + Vector3.new(0, 1.4, 0)
	fuse.Parent = spot.Parent or Workspace
	_roundTrove:Add(fuse)
	_activeFusePickup = fuse

	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 190, 70)
	light.Brightness = 2.0
	light.Range = 16
	light.Shadows = false
	light.Parent = fuse

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "TakeFusePrompt"
	prompt.ActionText = "Взять предохранитель"
	prompt.ObjectText = "Силовой предохранитель"
	prompt.HoldDuration = 0.35
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.ClickablePrompt = true
	prompt.Parent = fuse

	_roundTrove:Connect(prompt.Triggered, function(player: Player)
		if
			not _active
			or RoundClock.IsPaused()
			or not isParticipant(player)
			or ReviveService.IsDowned(player)
			or _fuseCarrier ~= nil
		then
			return
		end
		_fuseCarrier = player
		player:SetAttribute("CarryingFuse", true)
		playSoundAt(fuse, AudioConfig.Sfx.ShopBuy.SoundId, 0.7, 1.15)
		clearActiveFusePickup()
		broadcastState({
			Notice = player.DisplayName
				.. " подобрал предохранитель! Спроси номер щитка на табло в Зоне 0.",
		})
	end)
end

local function triggerFaultZ1()
	if _activeCoolingValveIdx ~= nil or #_coolingValves == 0 then
		return
	end
	local idx = math.random(1, #_coolingValves)
	_activeCoolingValveIdx = idx
	setValveFaultVisual(_coolingValves[idx], true)
	if _coreGlow ~= nil then
		playSoundAt(_coreGlow, AudioConfig.Sfx.ReactorAlarm.SoundId, 0.72, 1.0)
	end
	updateReactorVisuals()
	broadcastState({
		Notice = "Авария в Зоне 1 (Охлаждение): заклинил подводный вентиль ("
			.. _coolingValves[idx].SectorLabel
			.. ")!",
		Alert = true,
	})
end

local function triggerFaultZ2()
	if _activeBoilerValveIdx ~= nil or #_boilerValves == 0 then
		return
	end
	local idx = math.random(1, #_boilerValves)
	_activeBoilerValveIdx = idx
	setValveFaultVisual(_boilerValves[idx], true)
	for _, pe in ipairs(_steamEmitters) do
		pe.Rate = 18
	end
	if _coreGlow ~= nil then
		playSoundAt(_coreGlow, AudioConfig.Sfx.ReactorAlarm.SoundId, 0.72, 1.05)
	end
	updateReactorVisuals()
	broadcastState({
		Notice = "Авария в Зоне 2 (Котельная): растёт давление! Стравите клапан ("
			.. _boilerValves[idx].SectorLabel
			.. ").",
		Alert = true,
	})
end

local function triggerFaultZ3()
	if _activeSwitchgearPanelNum ~= nil or #_fusePanels == 0 then
		return
	end
	local panel = _fusePanels[math.random(1, #_fusePanels)]
	_activeSwitchgearPanelNum = panel.Number
	for _, pEntry in ipairs(_fusePanels) do
		setPanelFaultVisual(pEntry, true)
	end
	spawnFusePickup()
	if _coreGlow ~= nil then
		playSoundAt(_coreGlow, AudioConfig.Sfx.ReactorAlarm.SoundId, 0.8, 0.92)
	end
	updateReactorVisuals()
	broadcastState({
		Notice = "Авария в Зоне 3 (Электрощитовая): выбит предохранитель! Номер щитка горит на табло в Зоне 0.",
		Alert = true,
	})
end

local function ensureAnimFolderReplicated(folderName: string)
	if ReplicatedStorage:FindFirstChild(folderName) ~= nil then
		return
	end
	local assets = ServerStorage:FindFirstChild("Assets")
	local src = if assets ~= nil then assets:FindFirstChild(folderName) else nil
	if src ~= nil then
		local clone = src:Clone()
		clone:SetAttribute("ExpectedInstances", #src:GetDescendants())
		clone.Parent = ReplicatedStorage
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

	if not isUnderwater then
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = root
		weld.Part1 = eye
		weld.Parent = root

		local hum = Instance.new("Humanoid")
		hum.WalkSpeed = 10
		hum.AutoRotate = true
		hum.RequiresNeck = false
		hum.HipHeight = 0
		hum.Parent = model
		model.PrimaryPart = root
		return model, root, hum
	end

	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = eye
	weld.Parent = root
	model.PrimaryPart = root
	return model, root, nil
end

local function spawnZoneMonster(
	zone: string,
	rigCandidates: { string },
	animFolder: string,
	waypoints: { Vector3 },
	isUnderwater: boolean,
	fallbackColor: Color3
)
	if #waypoints == 0 or _roundTrove == nil then
		return
	end
	ensureAnimFolderReplicated(animFolder)

	local assets = ServerStorage:FindFirstChild("Assets")
	local rigFolder = if assets ~= nil then assets:FindFirstChild("MonsterRig") else nil
	local template: Model? = nil
	if rigFolder ~= nil then
		for _, cand in ipairs(rigCandidates) do
			local found = rigFolder:FindFirstChild(cand)
			if found ~= nil and found:IsA("Model") then
				template = found
				break
			end
		end
	end

	local model: Model
	local root: BasePart
	local hum: Humanoid?
	local spawnPos = waypoints[math.random(1, #waypoints)]
	local avoidCenter: Vector3? = if _safeZones[zone] ~= nil
		then _safeZones[zone].Position
		elseif _coreGlow ~= nil then _coreGlow.Position
		else nil
	if avoidCenter ~= nil and #waypoints >= 4 then
		local sorted = table.clone(waypoints)
		table.sort(sorted, function(a: Vector3, b: Vector3): boolean
			return (a - avoidCenter).Magnitude > (b - avoidCenter).Magnitude
		end)
		local farCount = math.max(1, math.floor(#sorted * 0.25))
		spawnPos = sorted[math.random(1, farCount)]
	end

	if template ~= nil then
		model = template:Clone()
		model.Name = "ReactorMonster_" .. zone
		model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
		local clonedAc = model:FindFirstChildOfClass("AnimationController")
		if clonedAc ~= nil then
			clonedAc:Destroy()
		end

		local feetPivot = model:GetPivot()
		local existingRoot = model:FindFirstChild("HumanoidRootPart")
		if existingRoot ~= nil and existingRoot:IsA("BasePart") then
			root = existingRoot
		else
			local clearance = if isUnderwater then 0 else 4.5
			local needsFlip180 = (
				template.Name == "CoolantEel66" or template.Name == "BoilerStalker66"
			)
			local rp = Instance.new("Part")
			rp.Name = "HumanoidRootPart"
			rp.Size = Vector3.new(2.2, 2.2, 2.2)
			rp.Transparency = 1
			rp.CanCollide = false
			rp.Anchored = isUnderwater
			rp.CFrame = (
				if needsFlip180 then (feetPivot * CFrame.Angles(0, math.pi, 0)) else feetPivot
			) + Vector3.yAxis * clearance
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
		if not isUnderwater then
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
		end
		model:SetAttribute("KfsAnimFolder", animFolder)
		model:SetAttribute("KfsLocoClip", if isUnderwater then "Swim" else "Walk")
		model:SetAttribute("KfsLocoSpeed", 1)
		model:PivotTo(CFrame.new(spawnPos + Vector3.new(0, if isUnderwater then 0 else 4.5, 0)))
	else
		model, root, hum = buildFallbackRig("ReactorMonster_" .. zone, fallbackColor, isUnderwater)
		model:PivotTo(CFrame.new(spawnPos + Vector3.new(0, if isUnderwater then 0 else 4.2, 0)))
	end

	local spotLights: { SpotLight } = {}
	local isBeacon = (
		zone == "Zone3_Switchgear"
		and template ~= nil
		and template.Name == "Beacon66"
	)
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("SpotLight") then
			table.insert(spotLights, d)
		end
	end
	if zone == "Zone3_Switchgear" and #spotLights == 0 then
		local sl = Instance.new("SpotLight")
		sl.Name = "BeaconSpill"
		sl.Face = Enum.NormalId.Front
		sl.Color = Color3.fromRGB(255, 208, 139)
		sl.Brightness = 2.2
		sl.Range = 54
		sl.Angle = 42
		sl.Shadows = false
		sl.Parent = root
		table.insert(spotLights, sl)
	elseif isUnderwater and model:FindFirstChild("LureGlow", true) == nil then
		local pl = Instance.new("PointLight")
		pl.Name = "LureLight"
		pl.Color = Color3.fromRGB(110, 245, 220)
		pl.Brightness = 1.6
		pl.Range = 24
		pl.Shadows = false
		pl.Parent = root
	end

	model.Parent = Workspace
	_roundTrove:Add(model)

	-- Постоянный тусклый электрогул и объёмные световые лучи на Beacon66 + пар/искры на BoilerStalker66 + пузырьки на CoolantEel66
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
					a1.Position = a0.Position + Vector3.new(0, -1.2, -26)
					a1.Parent = a0.Parent
					local beam = Instance.new("Beam")
					beam.Name = lensName .. "_Cone"
					beam.Attachment0 = a0
					beam.Attachment1 = a1
					beam.FaceCamera = true
					beam.Width0 = 0.55
					beam.Width1 = 6.2
					beam.LightEmission = 0.75
					beam.LightInfluence = 0.15
					beam.Color = ColorSequence.new(Color3.fromRGB(255, 226, 168))
					beam.Transparency = NumberSequence.new({
						NumberSequenceKeypoint.new(0, 0.74),
						NumberSequenceKeypoint.new(0.65, 0.90),
						NumberSequenceKeypoint.new(1, 1),
					})
					beam.Parent = a0
				end
			end
		end
	elseif zone == "Zone2_Boiler" and template ~= nil and template.Name == "BoilerStalker66" then
		for _, ventName in ipairs({ "Vent.L", "Vent.R" }) do
			local vent = model:FindFirstChild(ventName, true)
			if vent ~= nil then
				local pe = Instance.new("ParticleEmitter")
				pe.Name = "StalkerSteam"
				pe.Color = ColorSequence.new(Color3.fromRGB(220, 212, 204))
				pe.Size = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 0.45),
					NumberSequenceKeypoint.new(1, 1.8),
				})
				pe.Transparency = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 0.65),
					NumberSequenceKeypoint.new(1, 1),
				})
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
	elseif isUnderwater then
		local bub = Instance.new("ParticleEmitter")
		bub.Name = "EelBubbles"
		bub.Color = ColorSequence.new(Color3.fromRGB(165, 245, 238))
		bub.Size = NumberSequence.new(0.14, 0.28)
		bub.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.35),
			NumberSequenceKeypoint.new(1, 1),
		})
		bub.Lifetime = NumberRange.new(1.2, 2.2)
		bub.Rate = 8
		bub.Speed = NumberRange.new(1.0, 2.2)
		bub.EmissionDirection = Enum.NormalId.Top
		bub.Parent = root
	end

	_monsters[zone] = {
		Zone = zone,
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
		LastPathAt = 0,
		PathPoints = {},
		PathIdx = 1,
		IsUnderwater = isUnderwater,
		IsBeacon = isBeacon,
		SpotLights = spotLights,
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

local function triggerAction(model: Model, clip: string, loop: boolean)
	local seq = (tonumber(model:GetAttribute("KfsActionSeq")) or 0) + 1
	model:SetAttribute("KfsActionSeq", seq)
	model:SetAttribute("KfsActionClip", clip)
	model:SetAttribute("KfsActionLoop", loop)
end

local function stepMonsters(dt: number, now: number)
	for zone, m in pairs(_monsters) do
		if m.Model.Parent == nil or m.Root.Parent == nil then
			continue
		end
		if now < m.StunUntil then
			m.HadTarget = false
			m.Model:SetAttribute("KfsLocoClip", if m.IsUnderwater then "Swim" else "Walk")
			if m.Model:GetAttribute("KfsActionClip") ~= "Stunned" then
				triggerAction(m.Model, "Stunned", true)
			end
			if #m.SpotLights > 0 then
				local flick = if math.sin(now * 26) > 0 then 0.25 else 0.0
				setBeaconLights(m.SpotLights, flick, Color3.fromRGB(255, 208, 139))
			end
			if m.Humanoid ~= nil then
				m.Humanoid.WalkSpeed = 0
			end
			continue
		elseif m.Model:GetAttribute("KfsActionClip") == "Stunned" then
			m.Model:SetAttribute("KfsActionClip", "")
			m.Model:SetAttribute("KfsActionLoop", false)
			if #m.SpotLights > 0 then
				setBeaconLights(m.SpotLights, 1.65, Color3.fromRGB(255, 208, 139), 32, 38)
			end
		end

		if now < m.KillUntil then
			if m.Humanoid ~= nil then
				m.Humanoid.WalkSpeed = 0
			end
			continue
		end

		-- Ищем ближайшего живого игрока в этой зоне (игнорируем безопасный тамбур лифта SafeZones)
		local targetPlayer: Player? = nil
		local targetPos: Vector3? = nil
		local bestDist = if zone == "Zone3_Switchgear" then 58 else 50
		local safeBox = _safeZones[zone]
		for _, p in ipairs(_participants) do
			if
				p.Parent == Players
				and not ReviveService.IsDowned(p)
				and _playerSubZone[p] == zone
			then
				if m.IsUnderwater and _playerUnderwater[p] ~= true then
					continue
				end
				local hrp = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
				if hrp ~= nil and hrp:IsA("BasePart") then
					if safeBox ~= nil and isInsidePart(hrp.Position, safeBox, 4) then
						continue
					end
					local d = (hrp.Position - m.Root.Position).Magnitude
					if d < bestDist then
						bestDist = d
						targetPlayer = p
						targetPos = hrp.Position
					end
				end
			end
		end

		-- Специальное поведение Beacon66 при первом обнаружении: Peek (1.35 с) -> RunStart (0.5 с) -> Run
		if m.IsBeacon then
			if targetPlayer ~= nil and targetPos ~= nil and not m.HadTarget and bestDist > 9 then
				m.HadTarget = true
				m.PeekUntil = now + 1.35
				m.RunStartUntil = m.PeekUntil + 0.5
				triggerAction(m.Model, "Peek", false)
				setBeaconLights(m.SpotLights, 2.8, Color3.fromRGB(255, 236, 178), 44, 34)
				playSoundAt(m.Root, AudioConfig.Sfx.BeaconPeek.SoundId, 0.92, 1.0)
			elseif targetPlayer == nil then
				if m.HadTarget then
					m.HadTarget = false
					setBeaconLights(m.SpotLights, 1.65, Color3.fromRGB(255, 208, 139), 32, 38)
				end
			end

			if now < m.PeekUntil then
				if m.Humanoid ~= nil then
					m.Humanoid.WalkSpeed = 0
				end
				if targetPos ~= nil then
					local look = Vector3.new(targetPos.X, m.Root.Position.Y, targetPos.Z)
					if (look - m.Root.Position).Magnitude > 0.5 then
						m.Model:PivotTo(CFrame.lookAt(m.Root.Position, look))
					end
				end
				continue
			elseif now < m.RunStartUntil then
				if m.Model:GetAttribute("KfsActionClip") ~= "RunStart" then
					triggerAction(m.Model, "RunStart", false)
				end
				if m.Humanoid ~= nil then
					m.Humanoid.WalkSpeed = 9.0
				end
			end
		end

		-- Захват при контакте
		if
			targetPlayer ~= nil
			and targetPos ~= nil
			and bestDist <= (if m.IsUnderwater then 7.2 else 6.6)
		then
			local killDur = if m.IsBeacon then 3.0 else 2.4
			local impactDelay = if m.IsBeacon then 0.90 else 0.35
			m.KillUntil = now + killDur
			m.HadTarget = false
			triggerAction(m.Model, "Kill", false)
			if m.IsBeacon then
				playSoundAt(m.Root, AudioConfig.Sfx.BeaconKill.SoundId, 0.95, 1.0)
			elseif m.IsUnderwater then
				playSoundAt(m.Root, AudioConfig.Sfx.EelLunge.SoundId, 0.92, 1.0)
			else
				playSoundAt(m.Root, AudioConfig.Sfx.MonsterHit.SoundId, 0.9, 0.9)
			end
			local victim = targetPlayer
			_playerRepairing[victim] = nil

			if m.IsBeacon and #m.SpotLights > 0 then
				RoundLifecycle.Delay(0.45, function()
					setBeaconLights(m.SpotLights, 3.2, Color3.fromRGB(255, 240, 194), 24, 34)
				end)
				RoundLifecycle.Delay(0.90, function()
					setBeaconLights(m.SpotLights, 5.8, Color3.fromRGB(255, 250, 222), 20, 42)
					playSoundAt(m.Root, AudioConfig.Sfx.EmpBlast.SoundId, 0.85, 0.72)
				end)
				RoundLifecycle.Delay(1.25, function()
					setBeaconLights(m.SpotLights, 3.8, Color3.fromRGB(255, 156, 51), 18, 40)
				end)
				RoundLifecycle.Delay(2.30, function()
					setBeaconLights(m.SpotLights, 1.65, Color3.fromRGB(255, 208, 139), 32, 38)
				end)
			end

			RoundLifecycle.Delay(impactDelay, function()
				if _active and victim.Parent == Players and not ReviveService.IsDowned(victim) then
					ReviveService.DownPlayer(victim)
					if m.IsUnderwater and #_airPockets > 0 and victim.Character ~= nil then
						local bestPocket = _airPockets[1]
						local bestD = math.huge
						local vHrp = victim.Character:FindFirstChild("HumanoidRootPart")
						if vHrp ~= nil and vHrp:IsA("BasePart") then
							for _, pk in ipairs(_airPockets) do
								local pd = (pk.Position - vHrp.Position).Magnitude
								if pd < bestD then
									bestD = pd
									bestPocket = pk
								end
							end
							victim.Character:PivotTo(CFrame.new(bestPocket.Position))
						end
					end
					m.TargetIndex = math.random(1, #m.Waypoints)
				end
			end)
			continue
		end

		-- Движение
		if m.IsUnderwater then
			local goal = if targetPos ~= nil then targetPos else m.Waypoints[m.TargetIndex]
			local toGoal = goal - m.Root.Position
			local dist = toGoal.Magnitude
			if dist < 6 and targetPos == nil then
				m.TargetIndex = (m.TargetIndex % #m.Waypoints) + 1
			elseif dist > 0.5 then
				local spd = if targetPos ~= nil then 14.5 else 8.5
				local step = math.min(dist, spd * dt)
				local nextPos = m.Root.Position + toGoal.Unit * step
				m.Model:PivotTo(CFrame.lookAt(nextPos, goal))
			end
			m.Model:SetAttribute("KfsLocoClip", if targetPos ~= nil then "Lunge" else "Swim")
		elseif m.Humanoid ~= nil then
			local goal = if targetPos ~= nil then targetPos else m.Waypoints[m.TargetIndex]
			local flatDist =
				Vector3.new(goal.X - m.Root.Position.X, 0, goal.Z - m.Root.Position.Z).Magnitude
			if targetPos == nil and flatDist < 8 then
				m.TargetIndex = (m.TargetIndex % #m.Waypoints) + 1
				goal = m.Waypoints[m.TargetIndex]
			end

			local speed = if targetPos ~= nil
				then (if zone == "Zone3_Switchgear" then 15.0 else 13.5)
				else (if m.IsBeacon then 5.4 else 7.0)
			if not (m.IsBeacon and now < m.RunStartUntil) then
				m.Humanoid.WalkSpeed = speed
			end
			local locoClip = if targetPos ~= nil then "Run" else "Walk"
			m.Model:SetAttribute("KfsLocoClip", locoClip)
			if m.IsBeacon then
				local baseSpd = if locoClip == "Run" then 15.0 else 3.6
				m.Model:SetAttribute("KfsLocoSpeed", math.clamp(speed / baseSpd, 0.7, 1.8))
			elseif zone == "Zone2_Boiler" then
				local baseSpd = if locoClip == "Run" then 13.0 else 4.0
				m.Model:SetAttribute("KfsLocoSpeed", math.clamp(speed / baseSpd, 0.7, 1.8))
			else
				m.Model:SetAttribute("KfsLocoSpeed", 1)
			end

			if now - m.LastPathAt >= 0.75 then
				m.LastPathAt = now
				local path = PathfindingService:CreatePath({
					AgentRadius = 2.2,
					AgentHeight = if zone == "Zone3_Switchgear" then 9.5 else 9.0,
					AgentCanJump = false,
				})
				local ok = pcall(function()
					path:ComputeAsync(m.Root.Position, goal)
				end)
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
end

local function cleanupRound()
	_active = false
	Workspace:SetAttribute("RadioTowerMinigameActive", false)
	for _, p in ipairs(Players:GetPlayers()) do
		p:SetAttribute("InRadioTowerMinigame", false)
		p:SetAttribute("ReactorSubZone", nil)
		p:SetAttribute("CarryingFuse", false)
		p:SetAttribute("OnPumpHandle", nil)
	end
	table.clear(_participants)
	table.clear(_coolingValves)
	table.clear(_boilerValves)
	table.clear(_steamEmitters)
	table.clear(_airPockets)
	table.clear(_zoneVolumes)
	table.clear(_safeZones)
	for _, fn in ipairs(_liftResets) do
		fn()
	end
	table.clear(_liftResets)
	table.clear(_fuseSpawns)
	table.clear(_fusePanels)
	table.clear(_flashLamps)
	table.clear(_playerOxygen)
	table.clear(_playerSubZone)
	table.clear(_playerUnderwater)
	table.clear(_playerRepairing)
	table.clear(_monsters)

	_waterVolume = nil
	_coreGlow = nil
	_coreLight = nil
	_boardTitle = nil
	_boardZ1 = nil
	_boardZ2 = nil
	_boardZ3 = nil
	_boardCode = nil
	_activeCoolingValveIdx = nil
	_activeBoilerValveIdx = nil
	_activeSwitchgearPanelNum = nil
	_activeFusePickup = nil
	_fuseCarrier = nil

	if _roundTrove ~= nil then
		_roundTrove:Clean()
		_roundTrove = nil
	end
end

local function finishRound(victory: boolean, reason: string, returningAfterWipe: boolean?)
	if not _active then
		return
	end
	local team = table.clone(_participants)
	local fixed = _faultsFixed
	local wasAborted = RoundLifecycle.IsClosed()

	cleanupRound()
	RoundLifecycle.Finish("RadioTower")

	if victory then
		if _coreGlow ~= nil then
			playSoundAt(_coreGlow, AudioConfig.Sfx.ReactorPowerup.SoundId, 0.9, 1.0)
		end
		GameStateService.MarkStageCompleted(3)
		for _, p in ipairs(team) do
			if p.Parent == Players then
				EconomyService.AddTokens(p, RT_CFG.RewardTokens)
			end
		end
		broadcastState({
			Active = false,
			Result = "Victory",
			Notice = reason,
		})
		DialogueService.TriggerVictoryQuip("RadioTower", team)
		RoundLifecycle.Delay(2.0, function()
			ReviveService.ResetAllToHub(team)
		end)
	else
		local reward = RT_CFG.LossBaseTokens + fixed * 12
		for _, p in ipairs(team) do
			if p.Parent == Players then
				EconomyService.AddTokens(p, reward)
			end
		end
		NoiseService.AddNoise(
			MinigameConfig.Definitions.RadioTower.FailureNoisePenalty,
			"Reactor66Failure"
		)
		broadcastState({
			Active = false,
			Result = if wasAborted then "Aborted" else "Defeat",
			Notice = reason,
		})
		if not wasAborted then
			DialogueService.TriggerDefeatTaunt("RadioTower", team)
		end
		if not returningAfterWipe then
			ReviveService.ResetAllToHub(team)
		end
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
	bg.BackgroundColor3 = Color3.fromRGB(16, 18, 17)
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
		"РЕАКТОР №66  •  0%",
		Color3.fromRGB(246, 198, 114)
	)
	_boardZ1 = makeLine(
		"Z1",
		0.24,
		0.14,
		"01 ОХЛАЖДЕНИЕ: НОРМА",
		Color3.fromRGB(112, 232, 152)
	)
	_boardZ2 = makeLine(
		"Z2",
		0.40,
		0.14,
		"02 КОТЕЛЬНАЯ: ОЖИДАНИЕ",
		Color3.fromRGB(165, 174, 184)
	)
	_boardZ3 = makeLine(
		"Z3",
		0.56,
		0.14,
		"03 ЩИТОВАЯ: ОЖИДАНИЕ",
		Color3.fromRGB(165, 174, 184)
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

local function bindHelpConsole(hubFolder: Instance)
	local console = hubFolder:FindFirstChild("ControlConsole")
	if console == nil then
		return
	end

	local function bindBtn(
		partName: string,
		actionText: string,
		objText: string,
		onTrigger: (Player) -> ()
	)
		local node = console:FindFirstChild(partName, true)
		local bp = if node ~= nil then findBasePart(node) else nil
		if bp == nil then
			return
		end
		local p = Instance.new("ProximityPrompt")
		p.Name = "HelpPrompt_" .. partName
		p.ActionText = actionText
		p.ObjectText = objText
		p.HoldDuration = 0.25
		p.MaxActivationDistance = 12
		p.RequiresLineOfSight = false
		p.ClickablePrompt = true
		p.Parent = bp
		_roundTrove:Add(p)
		_roundTrove:Connect(p.Triggered, function(player: Player)
			if
				not _active
				or RoundClock.IsPaused()
				or not isParticipant(player)
				or ReviveService.IsDowned(player)
			then
				return
			end
			onTrigger(player)
		end)
	end

	bindBtn(
		"HelpCoolingPart",
		"Продуть воздух + Сонар",
		"Помощь Зоне 1",
		function(player)
			local now = RoundClock.Now()
			if now < _helpReadyCooling then
				return
			end
			_helpReadyCooling = now + HELP_CD_COOLING
			for _, member in ipairs(_participants) do
				if _playerSubZone[member] == "Zone1_Cooling" then
					_playerOxygen[member] = 100
				end
			end
			local eel = _monsters["Zone1_Cooling"]
			if eel ~= nil then
				eel.StunUntil = now + 7.0
				eel.TargetIndex = math.random(1, #eel.Waypoints)
			end
			local bp = console:FindFirstChild("HelpCoolingPart", true)
			if bp ~= nil and bp:IsA("BasePart") then
				playSoundAt(bp, AudioConfig.Sfx.SonarPing.SoundId, 0.88, 1.0)
			end
			broadcastState({
				Notice = player.DisplayName
					.. " продул воздух и дал сонар в Зону 1!",
			})
		end
	)

	bindBtn(
		"HelpBoilerPart",
		"Сброс пара + Гудок",
		"Помощь Зоне 2",
		function(player)
			local now = RoundClock.Now()
			if now < _helpReadyBoiler then
				return
			end
			_helpReadyBoiler = now + HELP_CD_BOILER
			_steamSuppressedUntil = now + 8.0
			for _, pe in ipairs(_steamEmitters) do
				pe.Enabled = false
			end
			local stalker = _monsters["Zone2_Boiler"]
			if stalker ~= nil then
				stalker.StunUntil = now + 7.0
				stalker.TargetIndex = math.random(1, #stalker.Waypoints)
			end
			local bp = console:FindFirstChild("HelpBoilerPart", true)
			if bp ~= nil and bp:IsA("BasePart") then
				playSoundAt(bp, AudioConfig.Sfx.SteamVent.SoundId, 0.88, 1.0)
			end
			broadcastState({
				Notice = player.DisplayName
					.. " сбросил пар и отвлёк Кочегара в Зоне 2!",
			})
		end
	)

	bindBtn(
		"HelpSwitchgearPart",
		"Аварийная вспышка",
		"Помощь Зоне 3",
		function(player)
			local now = RoundClock.Now()
			if now < _helpReadySwitchgear then
				return
			end
			_helpReadySwitchgear = now + HELP_CD_SWITCHGEAR
			local beacon = _monsters["Zone3_Switchgear"]
			if beacon ~= nil then
				beacon.StunUntil = now + 6.0
			end
			for _, l in ipairs(_flashLamps) do
				local orig = l.Brightness
				l.Brightness = math.max(orig * 3.2, 6.5)
				RoundLifecycle.Delay(3.2, function()
					if l.Parent ~= nil then
						l.Brightness = orig
					end
				end)
			end
			local bp = console:FindFirstChild("HelpSwitchgearPart", true)
			if bp ~= nil and bp:IsA("BasePart") then
				playSoundAt(bp, AudioConfig.Sfx.BeaconStun.SoundId, 0.92, 1.0)
			end
			if beacon ~= nil then
				playSoundAt(beacon.Root, AudioConfig.Sfx.BeaconStun.SoundId, 0.95, 1.0)
			end
			broadcastState({
				Notice = player.DisplayName
					.. " дал вспышку в Зоне 3 — Маяк ослеплён!",
			})
		end
	)
end

local function handleClientAction(player: Player, payload: any)
	if
		not _active
		or RoundClock.IsPaused()
		or not isParticipant(player)
		or ReviveService.IsDowned(player)
	then
		return
	end
	if typeof(payload) ~= "table" then
		return
	end
	local kind = payload.Kind or payload.Action
	if kind == "CancelValve" then
		_playerRepairing[player] = nil
		broadcastState()
		return
	elseif kind == "CompleteValve" then
		local rep = _playerRepairing[player]
		if rep == nil then
			return
		end
		local list = if rep.Zone == "Zone1_Cooling" then _coolingValves else _boilerValves
		local entry = list[rep.Index]
		if entry == nil then
			_playerRepairing[player] = nil
			return
		end
		local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if
			hrp == nil
			or not hrp:IsA("BasePart")
			or (hrp.Position - entry.Part.Position).Magnitude > 22
		then
			_playerRepairing[player] = nil
			broadcastState()
			return
		end
		_playerRepairing[player] = nil

		if rep.Zone == "Zone1_Cooling" and _activeCoolingValveIdx == rep.Index then
			setValveFaultVisual(entry, false)
			_activeCoolingValveIdx = nil
			_faultsFixed += 1
			_heat = math.min(100, _heat + REPAIR_HEAT_BONUS_Z1)
			_nextFaultZ1 = RoundClock.Now() + FAULT_INTERVAL_Z1
			playSoundAt(entry.Part, AudioConfig.Sfx.MetalDoorOpen.SoundId, 0.85, 1.2)
			updateReactorVisuals()
			broadcastState({
				Notice = string.format(
					"%s починил охлаждение (%s)! +%d%% к реактору.",
					player.DisplayName,
					entry.SectorLabel,
					REPAIR_HEAT_BONUS_Z1
				),
			})
		elseif rep.Zone == "Zone2_Boiler" and _activeBoilerValveIdx == rep.Index then
			setValveFaultVisual(entry, false)
			_activeBoilerValveIdx = nil
			_faultsFixed += 1
			_heat = math.min(100, _heat + REPAIR_HEAT_BONUS_Z2)
			_nextFaultZ2 = RoundClock.Now() + FAULT_INTERVAL_Z2
			for _, pe in ipairs(_steamEmitters) do
				pe.Rate = 5
			end
			playSoundAt(entry.Part, AudioConfig.Sfx.MetalDoorOpen.SoundId, 0.85, 1.05)
			updateReactorVisuals()
			broadcastState({
				Notice = string.format(
					"%s стравил давление в Котельной (%s)! +%d%% к реактору.",
					player.DisplayName,
					entry.SectorLabel,
					REPAIR_HEAT_BONUS_Z2
				),
			})
		end
	end
end

function RadioTowerMinigameService.IsActive(): boolean
	return _active
end

function RadioTowerMinigameService.Abort()
	if not _active then
		return
	end
	finishRound(false, "Раунд Реакторного блока прерван.", false)
end

function RadioTowerMinigameService.ForceComplete()
	if not _active then
		return
	end
	_heat = 100
	updateReactorVisuals()
	finishRound(
		true,
		"Реактор №66 разогрет на 100%! Питание подано.",
		false
	)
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
		for _, p in ipairs(Players:GetPlayers()) do
			if p.Parent == Players then
				table.insert(team, p)
			end
		end
	end
	if #team == 0 then
		RoundLifecycle.Finish("RadioTower")
		return false, "Нет активных игроков"
	end

	_roundTrove = Trove.new()
	_active = true
	_participants = team
	_heat = 0
	_faultsFixed = 0
	Workspace:SetAttribute("RadioTowerMinigameActive", true)

	local now = RoundClock.Now()
	_nextFaultZ1 = now + 7
	_nextFaultZ2 = now + 10
	_nextFaultZ3 = now + 10
	_helpReadyCooling = 0
	_helpReadyBoiler = 0
	_helpReadySwitchgear = 0
	_steamSuppressedUntil = 0

	-- 1. Собираем ZoneVolumes и SafeZones
	local zvFolder = arena:FindFirstChild("ZoneVolumes")
	if zvFolder ~= nil then
		for _, child in ipairs(zvFolder:GetChildren()) do
			if child:IsA("BasePart") then
				_zoneVolumes[child.Name] = child
			end
		end
	end
	local szFolder = arena:FindFirstChild("SafeZones")
	if szFolder ~= nil then
		for _, child in ipairs(szFolder:GetChildren()) do
			if child:IsA("BasePart") then
				_safeZones[child.Name] = child
			end
		end
	end

	-- 1b. Подключаем 3 вертикальных лифта V7.2 (Lift01..03) между Хабом и Зонами
	local liftsFolder = arena:FindFirstChild("Lifts")
	if liftsFolder ~= nil then
		local function collectPrefixedParts(rootInst: Instance, prefix: string): { BasePart }
			local out: { BasePart } = {}
			for _, d in ipairs(rootInst:GetDescendants()) do
				if
					d:IsA("BasePart")
					and (d.Name == prefix or string.sub(d.Name, 1, #prefix + 2) == prefix .. "__")
				then
					table.insert(out, d)
				end
			end
			return out
		end

		local function snapshotCFrames(parts: { BasePart }): { CFrame }
			local cfs: { CFrame } = {}
			for i, p in ipairs(parts) do
				cfs[i] = p.CFrame
			end
			return cfs
		end

		local function animateGroup(
			parts: { BasePart },
			fromCfs: { CFrame },
			delta: Vector3,
			duration: number,
			riders: { { Hrp: BasePart, StartCf: CFrame } }?
		)
			local t0 = os.clock()
			while true do
				local a = math.clamp((os.clock() - t0) / math.max(duration, 0.05), 0, 1)
				-- Smooth Quad InOut
				local e = if a < 0.5 then 2 * a * a else 1 - (-2 * a + 2) ^ 2 * 0.5
				local step = delta * e
				for i, p in ipairs(parts) do
					if p.Parent ~= nil then
						p.CFrame = fromCfs[i] + step
					end
				end
				if riders ~= nil then
					for _, r in ipairs(riders) do
						if r.Hrp.Parent ~= nil then
							r.Hrp.CFrame = r.StartCf + step
							r.Hrp.AssemblyLinearVelocity = Vector3.zero
						end
					end
				end
				if a >= 1 or not _active then
					break
				end
				RunService.Heartbeat:Wait()
			end
		end

		local ZONE_DOOR_TAG: { [string]: string } = {
			Zone2_Boiler = "Boiler",
			Zone1_Cooling = "Cooling",
			Zone3_Switchgear = "Electrical",
		}

		for _, lf in ipairs(liftsFolder:GetChildren()) do
			local targetZone = tostring(lf:GetAttribute("TargetZone") or "")
			local label = tostring(lf:GetAttribute("Label") or lf.Name)
			local hubFloorY = tonumber(lf:GetAttribute("HubFloorY")) or 320
			local zoneFloorY = tonumber(lf:GetAttribute("ZoneFloorY")) or 256
			local shaftX = tonumber(lf:GetAttribute("ShaftX")) or 1400
			local cabZ = tonumber(lf:GetAttribute("CabZ")) or 48.3
			local doorTag = ZONE_DOOR_TAG[targetZone] or "Boiler"

			local cabParts = collectPrefixedParts(arena, lf.Name .. "_Cab")
			local hubLParts = collectPrefixedParts(arena, lf.Name .. "_Hub_L")
			local hubRParts = collectPrefixedParts(arena, lf.Name .. "_Hub_R")
			local zoneLParts = collectPrefixedParts(arena, lf.Name .. "_" .. doorTag .. "_L")
			local zoneRParts = collectPrefixedParts(arena, lf.Name .. "_" .. doorTag .. "_R")

			local initCab = snapshotCFrames(cabParts)
			local initHubL = snapshotCFrames(hubLParts)
			local initHubR = snapshotCFrames(hubRParts)
			local initZoneL = snapshotCFrames(zoneLParts)
			local initZoneR = snapshotCFrames(zoneRParts)

			local hubBarrier = lf:FindFirstChild("HubBarrier") :: BasePart?
			local zoneBarrier = lf:FindFirstChild("ZoneBarrier") :: BasePart?
			local hubCall = lf:FindFirstChild("HubCall") :: BasePart?
			local zoneCall = lf:FindFirstChild("ZoneCall") :: BasePart?
			local hubCabPanel = lf:FindFirstChild("HubCabPanel") :: BasePart?
			local zoneCabPanel = lf:FindFirstChild("ZoneCabPanel") :: BasePart?

			local atHub = true
			local busy = false
			local travelY = zoneFloorY - hubFloorY -- отрицательное значение (вниз)

			if hubBarrier ~= nil then
				hubBarrier.CanCollide = false
			end
			if zoneBarrier ~= nil then
				zoneBarrier.CanCollide = true
			end

			table.insert(_liftResets, function()
				for i, p in ipairs(cabParts) do
					if p.Parent ~= nil then
						p.CFrame = initCab[i]
					end
				end
				for i, p in ipairs(hubLParts) do
					if p.Parent ~= nil then
						p.CFrame = initHubL[i]
					end
				end
				for i, p in ipairs(hubRParts) do
					if p.Parent ~= nil then
						p.CFrame = initHubR[i]
					end
				end
				for i, p in ipairs(zoneLParts) do
					if p.Parent ~= nil then
						p.CFrame = initZoneL[i]
					end
				end
				for i, p in ipairs(zoneRParts) do
					if p.Parent ~= nil then
						p.CFrame = initZoneR[i]
					end
				end
				if hubBarrier ~= nil then
					hubBarrier.CanCollide = false
				end
				if zoneBarrier ~= nil then
					zoneBarrier.CanCollide = true
				end
			end)

			local function setDoors(isHub: boolean, open: boolean, dur: number)
				local lp = if isHub then hubLParts else zoneLParts
				local rp = if isHub then hubRParts else zoneRParts
				local bar = if isHub then hubBarrier else zoneBarrier
				-- В кадре 1 Hub двери открыты (L сдвинут -5, R +5), а Zone двери закрыты (L/R в центре)
				local lFrom = snapshotCFrames(lp)
				local rFrom = snapshotCFrames(rp)
				local lTarget: { CFrame } = {}
				local rTarget: { CFrame } = {}
				local initL = if isHub then initHubL else initZoneL
				local initR = if isHub then initHubR else initZoneR
				for i = 1, #lp do
					if isHub then
						lTarget[i] = if open then initL[i] else (initL[i] + Vector3.new(5.0, 0, 0))
					else
						lTarget[i] = if open then (initL[i] + Vector3.new(-5.0, 0, 0)) else initL[i]
					end
				end
				for i = 1, #rp do
					if isHub then
						rTarget[i] = if open then initR[i] else (initR[i] + Vector3.new(-5.0, 0, 0))
					else
						rTarget[i] = if open then (initR[i] + Vector3.new(5.0, 0, 0)) else initR[i]
					end
				end
				if not open and bar ~= nil then
					bar.CanCollide = true
				end
				local soundAnchor = if isHub then hubCall else zoneCall
				if soundAnchor ~= nil then
					playSoundAt(
						soundAnchor,
						AudioConfig.Sfx.MetalDoorOpen.SoundId,
						0.78,
						if open then 1.0 else 0.88
					)
				end
				local t0 = os.clock()
				while true do
					local a = math.clamp((os.clock() - t0) / math.max(dur, 0.05), 0, 1)
					local e = if a < 0.5 then 2 * a * a else 1 - (-2 * a + 2) ^ 2 * 0.5
					for i, p in ipairs(lp) do
						if p.Parent ~= nil then
							p.CFrame = lFrom[i]:Lerp(lTarget[i], e)
						end
					end
					for i, p in ipairs(rp) do
						if p.Parent ~= nil then
							p.CFrame = rFrom[i]:Lerp(rTarget[i], e)
						end
					end
					if a >= 1 or not _active then
						break
					end
					RunService.Heartbeat:Wait()
				end
				if open and bar ~= nil then
					bar.CanCollide = false
				end
			end

			local function runLift(goDown: boolean, triggerPlayer: Player, carryPassengers: boolean)
				if busy or not _active then
					return
				end
				busy = true
				task.spawn(function()
					local curY = if atHub then hubFloorY else zoneFloorY
					local riders: { { Hrp: BasePart, StartCf: CFrame } } = {}
					if carryPassengers then
						local cabCenter = Vector3.new(shaftX, curY + 5, cabZ)
						for _, p in ipairs(_participants) do
							local hrp = p.Character
								and p.Character:FindFirstChild("HumanoidRootPart")
							if hrp ~= nil and hrp:IsA("BasePart") then
								local rel = hrp.Position - cabCenter
								local inCab = math.abs(rel.X) <= 6.2
									and math.abs(rel.Y) <= 7.0
									and math.abs(rel.Z) <= 6.2
								if inCab then
									table.insert(riders, { Hrp = hrp, StartCf = hrp.CFrame })
								elseif p == triggerPlayer and rel.Magnitude <= 14 then
									-- Мягко заводим инициатора в кабину, если он стоял в дверях
									local insideCf = CFrame.new(shaftX, curY + 3.2, cabZ)
										* hrp.CFrame.Rotation
									hrp.CFrame = insideCf
									table.insert(riders, { Hrp = hrp, StartCf = insideCf })
								end
							end
						end
					end

					setDoors(atHub, false, 0.45)
					if not _active then
						busy = false
						return
					end

					local moveDelta = Vector3.new(0, if goDown then travelY else -travelY, 0)
					local cabFrom = snapshotCFrames(cabParts)
					local anchor = if goDown then hubCall else zoneCall
					if anchor ~= nil then
						playSoundAt(anchor, AudioConfig.Sfx.ReactorPowerup.SoundId, 0.55, 0.72)
					end
					animateGroup(
						cabParts,
						cabFrom,
						moveDelta,
						if carryPassengers then 1.55 else 1.15,
						if carryPassengers then riders else nil
					)

					atHub = not goDown
					if _active then
						setDoors(atHub, true, 0.45)
					end
					busy = false
				end)
			end

			local function addLiftPrompt(
				part: BasePart?,
				name: string,
				action: string,
				objText: string,
				onTrig: (Player) -> ()
			)
				if part == nil then
					return
				end
				local pr = Instance.new("ProximityPrompt")
				pr.Name = name
				pr.ActionText = action
				pr.ObjectText = objText
				pr.HoldDuration = 0.2
				pr.MaxActivationDistance = 13
				pr.RequiresLineOfSight = false
				pr.ClickablePrompt = true
				pr.Parent = part
				_roundTrove:Add(pr)
				_roundTrove:Connect(pr.Triggered, function(player: Player)
					if
						not _active
						or RoundClock.IsPaused()
						or not isParticipant(player)
						or ReviveService.IsDowned(player)
					then
						return
					end
					onTrig(player)
				end)
			end

			addLiftPrompt(
				hubCall,
				lf.Name .. "_HubCallPrompt",
				"Лифт • " .. label,
				"Реакторный зал",
				function(pl)
					if atHub then
						runLift(true, pl, true)
					else
						runLift(false, pl, false)
					end
				end
			)
			addLiftPrompt(
				hubCabPanel,
				lf.Name .. "_HubCabPrompt",
				"Спуститься • " .. label,
				"Кабина лифта",
				function(pl)
					if atHub then
						runLift(true, pl, true)
					end
				end
			)
			addLiftPrompt(
				zoneCall,
				lf.Name .. "_ZoneCallPrompt",
				"Вызвать / Подняться в Хаб",
				label,
				function(pl)
					if not atHub then
						runLift(false, pl, true)
					else
						runLift(true, pl, false)
					end
				end
			)
			addLiftPrompt(
				zoneCabPanel,
				lf.Name .. "_ZoneCabPrompt",
				"Подняться в Реакторный зал",
				"Кабина лифта",
				function(pl)
					if not atHub then
						runLift(false, pl, true)
					end
				end
			)
		end
	end

	-- 2. Зона 0 (Реактор, табло, пульт помощи)
	local hub = arena:FindFirstChild("Zone0_Hub")
	if hub ~= nil then
		local core = hub:FindFirstChild("ReactorCore") or hub
		if core ~= nil then
			local glow = core:FindFirstChild("CoreGlow", true)
			if glow ~= nil and glow:IsA("BasePart") then
				_coreGlow = glow
			end
			local light = core:FindFirstChild("CoreLight", true)
			if light ~= nil and light:IsA("PointLight") then
				_coreLight = light
			else
				local anyL = core:FindFirstChildWhichIsA("PointLight", true)
				if anyL ~= nil then
					_coreLight = anyL
				end
			end
		end
		local board = hub:FindFirstChild("StatusBoard")
		local screen = if board ~= nil then board:FindFirstChild("ScreenPart", true) else nil
		if screen ~= nil and screen:IsA("BasePart") then
			buildStatusBoardGui(screen)
		end
		bindHelpConsole(hub)
	end

	-- 3. Зона 1 (Охлаждение — вода, карманы, вентили, SwimWaypoints)
	local z1 = arena:FindFirstChild("Zone1_Cooling")
	local swimPts: { Vector3 } = {}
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
		local cvFolder = z1:FindFirstChild("CoolingValves")
		if cvFolder ~= nil then
			local list = cvFolder:GetChildren()
			table.sort(list, function(a, b)
				return a.Name < b.Name
			end)
			for idx, child in ipairs(list) do
				local bp = findBasePart(child)
				if bp ~= nil then
					local sec = tostring(
						child:GetAttribute("SectorName")
							or bp:GetAttribute("SectorName")
							or ("Сектор " .. idx)
					)
					local hl = Instance.new("Highlight")
					hl.DepthMode = Enum.HighlightDepthMode.Occluded
					hl.FillColor = Color3.fromRGB(255, 86, 72)
					hl.OutlineColor = Color3.fromRGB(255, 220, 140)
					hl.FillTransparency = 0.35
					hl.Enabled = false
					hl.Parent = child
					_roundTrove:Add(hl)

					local prompt = Instance.new("ProximityPrompt")
					prompt.Name = "CoolingValvePrompt_" .. idx
					prompt.ActionText = "Открутить вентиль"
					prompt.ObjectText = "Охлаждение • " .. sec
					prompt.HoldDuration = 0.25
					prompt.MaxActivationDistance = 14
					prompt.RequiresLineOfSight = false
					prompt.ClickablePrompt = true
					prompt.Enabled = false
					prompt.Parent = bp
					_roundTrove:Add(prompt)

					local entry: ValveEntry = {
						Index = idx,
						Zone = "Zone1_Cooling",
						Name = child.Name,
						SectorLabel = sec,
						Kind = "Wheel",
						Part = bp,
						Prompt = prompt,
						Highlight = hl,
					}
					table.insert(_coolingValves, entry)

					_roundTrove:Connect(prompt.Triggered, function(player: Player)
						if
							not _active
							or RoundClock.IsPaused()
							or not isParticipant(player)
							or ReviveService.IsDowned(player)
							or _activeCoolingValveIdx ~= idx
						then
							return
						end
						_playerRepairing[player] = {
							Zone = "Zone1_Cooling",
							Index = idx,
							Kind = "Wheel",
							Label = "Подводный вентиль (" .. sec .. ")",
						}
						broadcastState()
					end)
				end
			end
		end
		local swFolder = z1:FindFirstChild("SwimWaypoints")
		if swFolder ~= nil then
			for _, pt in ipairs(swFolder:GetChildren()) do
				if pt:IsA("BasePart") then
					table.insert(swimPts, pt.Position)
				end
			end
		end
		local weFolder = z1:FindFirstChild("WaterExits")
		if weFolder ~= nil then
			for idx, we in ipairs(weFolder:GetChildren()) do
				if we:IsA("BasePart") then
					local landPos = we:GetAttribute("LandingPos")
					if typeof(landPos) == "Vector3" then
						local pr = Instance.new("ProximityPrompt")
						pr.Name = "WaterExitPrompt_" .. idx
						pr.ActionText = "Вылезти на мостик"
						pr.ObjectText = "Лестница выхода"
						pr.HoldDuration = 0.18
						pr.MaxActivationDistance = 15
						pr.RequiresLineOfSight = false
						pr.ClickablePrompt = true
						pr.Parent = we
						_roundTrove:Add(pr)
						_roundTrove:Connect(pr.Triggered, function(player: Player)
							if
								not _active
								or not isParticipant(player)
								or ReviveService.IsDowned(player)
							then
								return
							end
							local hrp = player.Character
								and player.Character:FindFirstChild("HumanoidRootPart")
							if hrp ~= nil and hrp:IsA("BasePart") then
								hrp.CFrame = CFrame.new(landPos) * hrp.CFrame.Rotation
								hrp.AssemblyLinearVelocity = Vector3.zero
							end
						end)
					end
				end
			end
		end
	end

	-- 4. Зона 2 (Котельная — вентили/рычаги, пар, BoilerWaypoints)
	local z2 = arena:FindFirstChild("Zone2_Boiler")
	local boilerPts: { Vector3 } = {}
	if z2 ~= nil then
		local bvFolder = z2:FindFirstChild("BoilerValves")
		if bvFolder ~= nil then
			local list = bvFolder:GetChildren()
			table.sort(list, function(a, b)
				return a.Name < b.Name
			end)
			for idx, child in ipairs(list) do
				local bp = findBasePart(child)
				if bp ~= nil then
					local rawKind = tostring(
						child:GetAttribute("Kind")
							or bp:GetAttribute("Kind")
							or (if idx % 2 == 0 then "Lever" else "Wheel")
					)
					local vKind = if rawKind == "Lever" then "Lever" else "Wheel"
					local sec = "Узел " .. idx
					local hl = Instance.new("Highlight")
					hl.DepthMode = Enum.HighlightDepthMode.Occluded
					hl.FillColor = Color3.fromRGB(255, 148, 52)
					hl.OutlineColor = Color3.fromRGB(255, 224, 150)
					hl.FillTransparency = 0.35
					hl.Enabled = false
					hl.Parent = child
					_roundTrove:Add(hl)

					local prompt = Instance.new("ProximityPrompt")
					prompt.Name = "BoilerValvePrompt_" .. idx
					prompt.ActionText = if vKind == "Lever"
						then "Сорвать рычаг"
						else "Крутить вентиль"
					prompt.ObjectText = "Котельная • " .. sec
					prompt.HoldDuration = 0.25
					prompt.MaxActivationDistance = 13
					prompt.RequiresLineOfSight = false
					prompt.ClickablePrompt = true
					prompt.Enabled = false
					prompt.Parent = bp
					_roundTrove:Add(prompt)

					local entry: ValveEntry = {
						Index = idx,
						Zone = "Zone2_Boiler",
						Name = child.Name,
						SectorLabel = sec,
						Kind = vKind,
						Part = bp,
						Prompt = prompt,
						Highlight = hl,
					}
					table.insert(_boilerValves, entry)

					_roundTrove:Connect(prompt.Triggered, function(player: Player)
						if
							not _active
							or RoundClock.IsPaused()
							or not isParticipant(player)
							or ReviveService.IsDowned(player)
							or _activeBoilerValveIdx ~= idx
						then
							return
						end
						_playerRepairing[player] = {
							Zone = "Zone2_Boiler",
							Index = idx,
							Kind = vKind,
							Label = if vKind == "Lever"
								then "Рычаг давления (" .. sec .. ")"
								else "Вентиль пара (" .. sec .. ")",
						}
						broadcastState()
					end)
				end
			end
		end
		local svFolder = z2:FindFirstChild("SteamVents")
		if svFolder ~= nil then
			for _, d in ipairs(svFolder:GetDescendants()) do
				if d:IsA("ParticleEmitter") then
					table.insert(_steamEmitters, d)
				end
			end
		end
		local bwFolder = z2:FindFirstChild("BoilerWaypoints")
		if bwFolder ~= nil then
			for _, pt in ipairs(bwFolder:GetChildren()) do
				if pt:IsA("BasePart") then
					table.insert(boilerPts, pt.Position)
				end
			end
		end
	end

	-- 5. Зона 3 (Электрощитовая — FuseSpawns, FusePanels, FlashLamps, SwitchgearWaypoints)
	local z3 = arena:FindFirstChild("Zone3_Switchgear")
	local switchPts: { Vector3 } = {}
	if z3 ~= nil then
		local fsFolder = z3:FindFirstChild("FuseSpawns")
		if fsFolder ~= nil then
			for _, sp in ipairs(fsFolder:GetChildren()) do
				local bp = findBasePart(sp)
				if bp ~= nil then
					table.insert(_fuseSpawns, bp)
				end
			end
		end
		local fpFolder = z3:FindFirstChild("FusePanels")
		if fpFolder ~= nil then
			for idx, pnl in ipairs(fpFolder:GetChildren()) do
				local pNum = tonumber(pnl:GetAttribute("PanelNumber")) or idx
				local slot = pnl:FindFirstChild("SlotPart", true)
				local bp = if slot ~= nil and slot:IsA("BasePart") then slot else findBasePart(pnl)
				if bp ~= nil then
					local hl = Instance.new("Highlight")
					hl.DepthMode = Enum.HighlightDepthMode.Occluded
					hl.FillColor = Color3.fromRGB(255, 200, 72)
					hl.OutlineColor = Color3.fromRGB(255, 240, 180)
					hl.FillTransparency = 0.55
					hl.Enabled = false
					hl.Parent = pnl
					_roundTrove:Add(hl)

					local prompt = Instance.new("ProximityPrompt")
					prompt.Name = "FusePanelPrompt_" .. pNum
					prompt.ActionText = "Вставить предохранитель"
					prompt.ObjectText = "Щиток №" .. tostring(pNum)
					prompt.HoldDuration = 0.4
					prompt.MaxActivationDistance = 13
					prompt.RequiresLineOfSight = false
					prompt.ClickablePrompt = true
					prompt.Enabled = false
					prompt.Parent = bp
					_roundTrove:Add(prompt)

					local entry: PanelEntry = {
						Number = pNum,
						Part = bp,
						Prompt = prompt,
						Highlight = hl,
					}
					table.insert(_fusePanels, entry)

					_roundTrove:Connect(prompt.Triggered, function(player: Player)
						if
							not _active
							or RoundClock.IsPaused()
							or not isParticipant(player)
							or ReviveService.IsDowned(player)
							or _activeSwitchgearPanelNum == nil
						then
							return
						end
						if _fuseCarrier ~= player then
							broadcastState({
								Notice = "Сначала найди и подбери предохранитель в Зоне 3!",
							})
							return
						end
						if pNum ~= _activeSwitchgearPanelNum then
							playSoundAt(bp, AudioConfig.Sfx.ShopError.SoundId, 0.9, 0.9)
							broadcastState({
								Notice = string.format(
									"Щиток №%d не тот! Сверься с табло в Зоне 0!",
									pNum
								),
								Alert = true,
							})
							return
						end

						-- Верный щиток!
						_fuseCarrier = nil
						player:SetAttribute("CarryingFuse", false)
						_activeSwitchgearPanelNum = nil
						for _, pe in ipairs(_fusePanels) do
							setPanelFaultVisual(pe, false)
						end
						_faultsFixed += 1
						_heat = math.min(100, _heat + REPAIR_HEAT_BONUS_Z3)
						_nextFaultZ3 = RoundClock.Now() + FAULT_INTERVAL_Z3
						playSoundAt(bp, AudioConfig.Sfx.FuseInsert.SoundId, 0.9, 1.0)
						updateReactorVisuals()
						broadcastState({
							Notice = string.format(
								"%s вставил предохранитель в Щиток №%d! +%d%% к реактору!",
								player.DisplayName,
								pNum,
								REPAIR_HEAT_BONUS_Z3
							),
						})
					end)
				end
			end
		end
		local flFolder = z3:FindFirstChild("FlashLamps")
		if flFolder ~= nil then
			for _, d in ipairs(flFolder:GetDescendants()) do
				if d:IsA("Light") then
					table.insert(_flashLamps, d)
				end
			end
		end
		local swFolder = z3:FindFirstChild("SwitchgearWaypoints")
		if swFolder ~= nil then
			for _, pt in ipairs(swFolder:GetChildren()) do
				if pt:IsA("BasePart") then
					table.insert(switchPts, pt.Position)
				end
			end
		end
	end

	-- 6. Спавним игроков в Зоне 0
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
	for idx, player in ipairs(_participants) do
		player:SetAttribute("InRadioTowerMinigame", true)
		player:SetAttribute("ReactorSubZone", "Zone0_Hub")
		player:SetAttribute("CarryingFuse", false)
		_playerOxygen[player] = 100
		_playerSubZone[player] = "Zone0_Hub"
		_playerUnderwater[player] = false
		if #spawns > 0 and player.Character ~= nil then
			local sp = spawns[((idx - 1) % #spawns) + 1]
			player.Character:PivotTo(sp.CFrame + Vector3.new(0, 2.5, 0))
		end
	end

	-- 7. Спавним 3 монстров в своих зонах
	spawnZoneMonster(
		"Zone1_Cooling",
		{ "CoolantEel66" },
		"CoolantEel66Animations",
		swimPts,
		true,
		Color3.fromRGB(54, 86, 82)
	)
	spawnZoneMonster(
		"Zone2_Boiler",
		{ "BoilerStalker66", "CabinMonster", "StationWatcher" },
		"BoilerStalker66Animations",
		boilerPts,
		false,
		Color3.fromRGB(82, 46, 36)
	)
	spawnZoneMonster(
		"Zone3_Switchgear",
		{ "Beacon66", "Archivist66", "StationWatcher" },
		"Beacon66Animations",
		switchPts,
		false,
		Color3.fromRGB(98, 62, 42)
	)

	updateReactorVisuals()
	broadcastState({
		Notice = "Реакторный блок №66 запущен! Разогрейте реактор до 100%, следите за табло и помогайте с пульта.",
	})

	-- 8. Основной серверный цикл (0.2 с)
	local lastBroadcast = 0.0
	local lastPultEmp = Workspace:GetAttribute("Pult_ForceEmpReady")
	_roundTrove:Add(task.spawn(function()
		while _active do
			local dt = 0.2
			RoundClock.Wait(dt)
			if not _active then
				break
			end
			local tNow = RoundClock.Now()

			-- Сброс КД пульта с ПНС (S4_A2)
			local curEmp = Workspace:GetAttribute("Pult_ForceEmpReady")
			if curEmp ~= lastPultEmp then
				lastPultEmp = curEmp
				_helpReadyCooling = 0
				_helpReadyBoiler = 0
				_helpReadySwitchgear = 0
			end

			-- Восстановление пара после сброса
			if _steamSuppressedUntil > 0 and tNow >= _steamSuppressedUntil then
				_steamSuppressedUntil = 0
				for _, pe in ipairs(_steamEmitters) do
					pe.Enabled = true
				end
			end

			-- Обновляем подзоны и кислород игроков
			for _, player in ipairs(_participants) do
				if player.Parent ~= Players then
					continue
				end
				local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
				if hrp == nil or not hrp:IsA("BasePart") then
					continue
				end
				local pos = hrp.Position
				local detectedZone = _playerSubZone[player] or "Zone0_Hub"
				for zName, zPart in pairs(_zoneVolumes) do
					if isInsidePart(pos, zPart, 4) then
						detectedZone = zName
						break
					end
				end
				if _playerSubZone[player] ~= detectedZone then
					_playerSubZone[player] = detectedZone
					player:SetAttribute("ReactorSubZone", detectedZone)
				end

				local inWater = false
				local submerged = false
				if _waterVolume ~= nil and detectedZone == "Zone1_Cooling" then
					local waterTopY = _waterVolume.Position.Y + _waterVolume.Size.Y * 0.5
					local surfY = if waterTopY > 20 then (waterTopY + 0.65) else WATER_SURFACE_Y
					local subY = if waterTopY > 20 then (waterTopY - 1.1) else WATER_SUBMERGE_Y
					if isInsidePart(pos, _waterVolume, 2.0) and pos.Y < surfY then
						inWater = true
						submerged = pos.Y < subY
					end
				end
				_playerUnderwater[player] = inWater

				local oxy = _playerOxygen[player] or 100
				if submerged and not ReviveService.IsDowned(player) then
					local inPocket = false
					for _, pk in ipairs(_airPockets) do
						if isInsidePart(pos, pk, 3) then
							inPocket = true
							break
						end
					end
					if inPocket then
						oxy = math.min(100, oxy + OXYGEN_REFILL_PER_SEC * dt)
					else
						oxy = math.max(0, oxy - OXYGEN_DRAIN_PER_SEC * dt)
						if oxy <= 0 then
							ReviveService.DownPlayer(player)
							oxy = 35
							if #_airPockets > 0 and player.Character ~= nil then
								player.Character:PivotTo(CFrame.new(_airPockets[1].Position))
							end
							broadcastState({
								Notice = player.DisplayName
									.. " захлебнулся в Зоне 1! Вытащите напарника.",
								Alert = true,
							})
						end
					end
				else
					oxy = math.min(100, oxy + OXYGEN_REFILL_PER_SEC * dt)
				end
				_playerOxygen[player] = oxy
			end

			-- Если носитель предохранителя упал в обморожение — роняем предохранитель обратно
			if
				_fuseCarrier ~= nil
				and (_fuseCarrier.Parent ~= Players or ReviveService.IsDowned(_fuseCarrier))
			then
				_fuseCarrier:SetAttribute("CarryingFuse", false)
				_fuseCarrier = nil
				if _activeSwitchgearPanelNum ~= nil then
					spawnFusePickup()
				end
			end

			-- Эскалация аварий
			if tNow >= _nextFaultZ1 and _activeCoolingValveIdx == nil then
				triggerFaultZ1()
			end
			if
				_heat >= ZONE2_UNLOCK_HEAT
				and tNow >= _nextFaultZ2
				and _activeBoilerValveIdx == nil
			then
				triggerFaultZ2()
			end
			if
				_heat >= ZONE3_UNLOCK_HEAT
				and tNow >= _nextFaultZ3
				and _activeSwitchgearPanelNum == nil
			then
				triggerFaultZ3()
			end

			-- Разогрев реактора
			local faults = getActiveFaultCount()
			local mult = if faults == 0
				then 1.0
				elseif faults == 1 then FAULT_RATE_ONE
				else FAULT_RATE_MANY
			local speedAttr = Workspace:GetAttribute("Bal_S4_CartSpeed")
			local pultMult = if typeof(speedAttr) == "number" and speedAttr > 0.2
				then speedAttr
				else 1.0
			_heat = math.min(100, _heat + BASE_HEAT_RATE * mult * pultMult * dt)

			-- Шаг ИИ 3 монстров
			stepMonsters(dt, tNow)

			updateReactorVisuals()
			if _heat >= 100 then
				finishRound(
					true,
					"Реактор №66 вышел на 100% мощности! Питание Гаража восстановлено.",
					false
				)
				break
			end

			if tNow - lastBroadcast >= 0.4 then
				lastBroadcast = tNow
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
			finishRound(
				false,
				"Вся команда обморожена в Реакторном блоке!",
				true
			)
		end
	end)

	_serviceTrove:Connect(Players.PlayerRemoving, function(player: Player)
		_playerOxygen[player] = nil
		_playerSubZone[player] = nil
		_playerUnderwater[player] = nil
		_playerRepairing[player] = nil
		if _fuseCarrier == player then
			_fuseCarrier = nil
			if _active and _activeSwitchgearPanelNum ~= nil then
				spawnFusePickup()
			end
		end
		for i, p in ipairs(_participants) do
			if p == player then
				table.remove(_participants, i)
				break
			end
		end
		if _active and #_participants == 0 then
			finishRound(
				false,
				"Все участники покинули Реакторный блок.",
				false
			)
		end
	end)
end

function RadioTowerMinigameService.Destroy()
	cleanupRound()
	_serviceTrove:Clean()
end

return RadioTowerMinigameService
