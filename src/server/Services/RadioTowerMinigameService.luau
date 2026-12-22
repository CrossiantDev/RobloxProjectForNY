--!strict

local RoundClock = require(script.Parent.Parent.Util.RoundClock)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Layout = require(ReplicatedStorage.Shared.Config.RadioTowerLayout)
local MinigameConfig = require(ReplicatedStorage.Shared.Config.MinigameConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Tuning = require(ReplicatedStorage.Shared.Config.RadioTowerTuning)

local DialogueService = require(script.Parent.DialogueService)
local EconomyService = require(script.Parent.EconomyService)
local RoundLifecycle = require(script.Parent.Parent.Util.RoundLifecycle)
local ElevatorService = require(script.Parent.ElevatorService)
local GameStateService = require(script.Parent.GameStateService)
local RadioTowerGreybox = require(script.Parent.Parent.Util.RadioTowerGreybox)
local RadioTowerHordeService = require(script.Parent.RadioTowerHordeService)
local ReviveService = require(script.Parent.ReviveService)

export type RadioPhase =
	"RideMain"
	| "WaitTunnelBreaker"
	| "OpenTunnelGate"
	| "WaitSwitch"
	| "RideBranch"
	| "WaitRubble"
	| "RideClimb"
	| "FinalAntennas"

type AntennaState = {
	Name: string,
	Title: string,
	Color: Color3,
	Model: Model,
	Panel: BasePart,
	Lamp: BasePart?,
	BaseFreq: number,
	PhaseOffset: number,
	TuneProgress: number,
	TunedUntil: number,
	ActiveTuner: Player?,
	TunerFreq: number,
}

type BoothState = {
	Name: string,
	Dispenser: BasePart,
	Stock: number,
	MaxStock: number,
	RestockAt: number,
}

local RadioTowerMinigameService = {}

local RT_CFG = MinigameConfig.RadioTower

local _serviceTrove = Trove.new()
local _roundTrove: any = nil
local _initialized = false
local _active = false

local _stage: Model? = nil
local _originCF: CFrame = CFrame.new(0, 6, 3000)
local _participants: { Player } = {}
local _phase: RadioPhase = "RideMain"

-- Дрезина и маршрут
local _cartModel: Model? = nil
local _cartDeck: BasePart? = nil
local _cartPartOffsets: { { Part: BasePart, Offset: CFrame } } = {}
local _cartWheelEntries: { { Part: BasePart, Offset: CFrame } } = {}
local _pumpHandleEntries: { { Part: BasePart, PivotOffset: CFrame, LocalFromPivot: CFrame, PhaseSign: number } } =
	{}
local _fuseBulbParts: { BasePart } = {}
local _wheelSpinAngle = 0
local _pumpSwingPhase = 0
local _pumpBeatImpulse = 0
local _empEmitter: BasePart? = nil
local _headLampSpot: SpotLight? = nil
local _wireParts: { [string]: BasePart } = {}

local _routePoints: { Layout.TrackPoint } = {}
local _segLengths: { number } = {}
local _segCumDist: { number } = {}
local _totalRouteLen = 924
local _routeDist = 0
local _cartSpeed = 0
local _currentZone = "Depot"
local _chosenBranch = "Long"
local _branchLocked = false

-- Ритм-качалка
local _beatOrigin = 0
local _pumpOccupants: { Front: Player?, Back: Player? } = { Front = nil, Back = nil }
local _handles: { [string]: BasePart } = {}
local _pumpScores: { [Player]: { number } } = {}
local _lastPumpBeatIdx: { [Player]: number } = {}
local _lastGoodBeatBySlot: { Front: number, Back: number } = { Front = -1, Back = -1 }
local _missStreak: { [Player]: number } = {}
local _syncHintShown = false
local _idleCartSec = 0

-- Предохранители
local _cartFuses = 2
local _fuseBurnAccum = 0
local _carryingFuse: { [Player]: boolean } = {}
local _fuseProps: { [Player]: BasePart } = {}
local _booths: { BoothState } = {}
local _fuseLowHinted = false
local _fuseEmptyHinted = false

-- Провод, ЭМП, перегрев
local _wireCutSocket: string? = nil
local _empCharge = 35
local _empOverheatUntil = 0
local _empWeakHinted = false
local _empFullHinted = false

-- События
local _blackoutActive = false
local _tunnelGate: BasePart? = nil
local _tunnelGateOrigCF: CFrame? = nil
local _tunnelBreakerDone = false
local _tunnelGateTimer = 0
local _watcherHinted = false

local _switchTimer = 0
local _switchTouched = false

local _rubbleLeft: { [string]: BasePart } = {}
local _rubbleFlare: BasePart? = nil
local _rubbleWaitSec = 0

local _stowawayModel: Model? = nil
local _stowawayHp = 0
local _stowawaySpawned = false
local _lastStowawaySwipe = 0

-- Финал: 3 антенны и сигнал
local _antennas: { AntennaState } = {}
local _towerBeacon: BasePart? = nil
local _signalProgress = 0 -- 0..100
local _signal50Hinted = false
local _signal90Hinted = false

-- Режиссёр волн и давление (0..3)
local _pressure = 0
local _pressureChangedAt = 0
local _reliefUntil = 0
local _stingerActive = false
local _spawnPoints: { { Pos: Vector3, Zone: string, Kind: string } } = {}
local _segmentsCleared = 0

local function toWorld(localPos: Vector3): Vector3
	return _originCF:PointToWorldSpace(localPos)
end

local function isParticipant(player: Player): boolean
	for _, p in ipairs(_participants) do
		if p == player then
			return true
		end
	end
	return false
end

local function isSolo(): boolean
	return #_participants == 1
end

local function recoverSolo(player: Player, amount: number)
	if not isSolo() or ReviveService.IsDowned(player) then
		return
	end
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if hum and hum.Health > 0 then
		hum.Health = math.min(hum.MaxHealth, hum.Health + amount)
	end
end

local function countAliveParticipants(): number
	local alive = 0
	for _, p in ipairs(_participants) do
		if p.Parent ~= nil and not ReviveService.IsDowned(p) then
			alive += 1
		end
	end
	return alive
end

local function getCartCF(): CFrame
	if _cartDeck ~= nil and _cartDeck.Parent ~= nil then
		return _cartDeck.CFrame
	end
	return _originCF * CFrame.new(0, Layout.DeckHeight, 0) * CFrame.Angles(0, math.rad(180), 0)
end

local function getCartPos(): Vector3
	return getCartCF().Position
end

local function isOnDeck(deck: CFrame, position: Vector3): boolean
	local point = deck:PointToObjectSpace(position)
	-- Проезжающий вагон не должен волочить того, кто стоит на шпалах.
	return math.abs(point.X) <= 4.35
		and math.abs(point.Z) <= 7.35
		and point.Y >= 1.8
		and point.Y <= 8
end

local function getLocalCartPos(): Vector3
	return _originCF:PointToObjectSpace(getCartPos())
end

local function rebuildRouteTables(branch: string)
	_routePoints = Layout.GetRoute(branch)
	table.clear(_segLengths)
	table.clear(_segCumDist)
	local acc = 0
	_segCumDist[1] = 0
	for i = 1, #_routePoints - 1 do
		local len = (_routePoints[i + 1].Pos - _routePoints[i].Pos).Magnitude
		_segLengths[i] = len
		acc += len
		_segCumDist[i + 1] = acc
	end
	_totalRouteLen = math.max(1, acc)
end

local function getStopDistance(stopName: string): number
	for i, wp in ipairs(_routePoints) do
		if wp.Name == stopName then
			return _segCumDist[i] or 0
		end
	end
	return _totalRouteLen
end

local function sampleRouteCFrame(dist: number): CFrame
	local clamped = math.clamp(dist, 0, _totalRouteLen)
	local segIdx = 1
	for i = 1, #_segLengths do
		if clamped <= (_segCumDist[i + 1] or _totalRouteLen) or i == #_segLengths then
			segIdx = i
			break
		end
	end
	local p0 = _routePoints[segIdx].Pos
	local p1 = _routePoints[math.min(#_routePoints, segIdx + 1)].Pos
	local segLen = math.max(0.01, _segLengths[segIdx] or 1)
	local alpha = math.clamp((clamped - (_segCumDist[segIdx] or 0)) / segLen, 0, 1)
	local localPos = p0:Lerp(p1, alpha) + Vector3.new(0, Layout.DeckHeight, 0)
	local localNext = localPos + (p1 - p0).Unit
	local worldPos = toWorld(localPos)
	local worldNext = toWorld(localNext)
	-- LookVector платформы = вперёд по движению (локальный -Z платформы)
	return CFrame.lookAt(worldPos, worldNext)
end

local function setCartAtDistance(dist: number, dtForAnim: number?)
	local oldCF = getCartCF()
	local prevDist = _routeDist
	_routeDist = math.clamp(dist, 0, _totalRouteLen)
	local newCF = sampleRouteCFrame(_routeDist)
	local movedDist = _routeDist - prevDist

	if dtForAnim ~= nil and dtForAnim > 0 then
		_wheelSpinAngle = (_wheelSpinAngle + movedDist / 0.825) % (math.pi * 20)
		local anyPumping = _pumpOccupants.Front ~= nil or _pumpOccupants.Back ~= nil
		if anyPumping and (_cartSpeed > 0.25 or _pumpBeatImpulse > 0.05) then
			_pumpSwingPhase = (_pumpSwingPhase + dtForAnim * 7.8) % (math.pi * 20)
		end
		if _pumpBeatImpulse > 0 then
			_pumpBeatImpulse = math.max(0, _pumpBeatImpulse - dtForAnim * 2.2)
		end
	end

	for _, entry in ipairs(_cartPartOffsets) do
		if entry.Part.Parent ~= nil then
			entry.Part.CFrame = newCF * entry.Offset
		end
	end
	for _, entry in ipairs(_cartWheelEntries) do
		if entry.Part.Parent ~= nil then
			entry.Part.CFrame = newCF * entry.Offset * CFrame.Angles(_wheelSpinAngle, 0, 0)
		end
	end
	local pumpAmp = math.clamp((_cartSpeed / 8.0) + _pumpBeatImpulse, 0, 1)
	for _, entry in ipairs(_pumpHandleEntries) do
		if entry.Part.Parent ~= nil then
			local tilt = math.sin(_pumpSwingPhase) * math.rad(13) * pumpAmp * entry.PhaseSign
			entry.Part.CFrame = newCF
				* entry.PivotOffset
				* CFrame.Angles(tilt, 0, 0)
				* entry.LocalFromPivot
		end
	end

	-- Обморожение освобождает рычаг, но пассажир остаётся на платформе
	-- вместе с подсказкой для спасения. Людей на путях отсекает isOnDeck.
	if math.abs(movedDist) > 0.001 then
		local deltaCF = newCF * oldCF:Inverse()
		for _, p in ipairs(_participants) do
			if p.Parent ~= nil then
				local char = p.Character
				local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
				if root ~= nil and root:IsA("BasePart") then
					if isOnDeck(oldCF, root.Position) then
						root.CFrame = deltaCF * root.CFrame
					end
				end
			end
		end
	end

	-- Перемещаем безбилетника вместе с дрезиной
	if _stowawayModel ~= nil and _stowawayModel.Parent ~= nil then
		local seatCF = newCF * CFrame.new(0, 3.8, 2.8)
		_stowawayModel:PivotTo(seatCF)
	end
end

local function detectZoneFromLocal(localPos: Vector3): string
	for _, z in ipairs(Layout.Zones) do
		local half = z.Size * 0.5
		if
			math.abs(localPos.X - z.Center.X) <= half.X
			and math.abs(localPos.Z - z.Center.Z) <= half.Z
		then
			return z.Id
		end
	end
	return _currentZone
end

local function setCarryingFuse(player: Player, carrying: boolean)
	_carryingFuse[player] = carrying
	player:SetAttribute("CarryingFuse", carrying)

	local oldProp = _fuseProps[player]
	if oldProp ~= nil then
		oldProp:Destroy()
		_fuseProps[player] = nil
	end

	local char = player.Character
	local hum = if char ~= nil then char:FindFirstChildOfClass("Humanoid") else nil
	if hum ~= nil and not ReviveService.IsDowned(player) then
		hum.WalkSpeed = if carrying then 16 * Tuning.Fuse.CarryWalkSpeedMul else 16
	end

	if carrying and char ~= nil then
		local root = char:FindFirstChild("HumanoidRootPart")
		if root ~= nil and root:IsA("BasePart") then
			local prop = Instance.new("Part")
			prop.Name = "CarriedFuseProp"
			prop.Shape = Enum.PartType.Cylinder
			prop.Size = Vector3.new(1.5, 0.55, 0.55)
			prop.Color = Color3.fromRGB(53, 224, 255)
			prop.Material = Enum.Material.Neon
			prop.CanCollide = false
			prop.Massless = true
			prop.CastShadow = false
			prop.CFrame = root.CFrame * CFrame.new(0, 2.8, 0)
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = root
			weld.Part1 = prop
			weld.Parent = prop
			prop.Parent = char
			_fuseProps[player] = prop
		end
	end
end

local function getOperatorRoot(player: Player): BasePart?
	if player.Parent ~= Players or not isParticipant(player) or ReviveService.IsDowned(player) then
		return nil
	end
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	return if root and root:IsA("BasePart") and hum and hum.Health > 0 then root else nil
end

local function setPromptEnabled(part: BasePart?, enabled: boolean)
	local prompt = part and part:FindFirstChildOfClass("ProximityPrompt")
	if prompt then
		prompt.Enabled = enabled
	end
end

local function leavePump(player: Player): boolean
	if _pumpOccupants.Front == player then
		_pumpOccupants.Front = nil
		_lastGoodBeatBySlot.Front = -1
		setPromptEnabled(_handles.Front, _active and _phase ~= "FinalAntennas")
	elseif _pumpOccupants.Back == player then
		_pumpOccupants.Back = nil
		_lastGoodBeatBySlot.Back = -1
		setPromptEnabled(_handles.Back, _active and _phase ~= "FinalAntennas")
	else
		return false
	end
	_pumpScores[player] = nil
	_missStreak[player] = nil
	player:SetAttribute("OnPumpHandle", nil)
	return true
end

local function leaveAntenna(player: Player): boolean
	for _, ant in ipairs(_antennas) do
		if ant.ActiveTuner == player then
			ant.ActiveTuner = nil
			setPromptEnabled(ant.Panel, _active and _phase == "FinalAntennas")
			return true
		end
	end
	return false
end

local function getEmpTier(charge: number): {
	Name: string,
	From: number,
	Radius: number,
	Damage: number,
	Stun: number,
}?
	local best = nil
	for _, tier in ipairs(Tuning.Emp.Tiers) do
		if charge >= tier.From then
			best = tier
		end
	end
	return best
end

local function updateCartVisuals()
	if _empEmitter ~= nil and _empEmitter.Parent ~= nil then
		local light = _empEmitter:FindFirstChildOfClass("PointLight")
		local isOverheat = RoundClock.Now() < _empOverheatUntil
		if _wireCutSocket ~= nil then
			_empEmitter.Color = Color3.fromRGB(255, 70, 60)
		elseif isOverheat then
			_empEmitter.Color = Color3.fromRGB(255, 130, 40)
		elseif _empCharge >= 100 then
			_empEmitter.Color = Color3.fromRGB(160, 250, 255)
		elseif _empCharge >= 60 then
			_empEmitter.Color = Color3.fromRGB(53, 224, 255)
		else
			_empEmitter.Color = Color3.fromRGB(45, 120, 175)
		end
		if light ~= nil then
			light.Color = _empEmitter.Color
			light.Brightness = if _empCharge >= 100 then 1.4 else 0.45 + (_empCharge / 100) * 0.7
		end
	end
	for sockName, part in pairs(_wireParts) do
		if part.Parent ~= nil then
			local isCut = (_wireCutSocket == sockName)
			part.Color = if isCut then Color3.fromRGB(255, 55, 45) else Color3.fromRGB(90, 220, 130)
			local prompt = part:FindFirstChildOfClass("ProximityPrompt")
			if prompt ~= nil then
				prompt.Enabled = isCut
			end
			local sparks = part:FindFirstChildOfClass("ParticleEmitter")
			if sparks ~= nil then
				sparks.Enabled = isCut
			end
		end
	end
	for idx, bulb in ipairs(_fuseBulbParts) do
		if bulb.Parent ~= nil then
			local lit = idx <= _cartFuses
			bulb.Color = if lit then Color3.fromRGB(53, 224, 255) else Color3.fromRGB(52, 56, 64)
			bulb.Material = if lit then Enum.Material.Neon else Enum.Material.SmoothPlastic
		end
	end
end

local function setTunnelLightsEnabled(enabled: boolean)
	local stage = _stage
	if stage == nil then
		return
	end
	local events = stage:FindFirstChild("Events")
	local tunnel = if events ~= nil then events:FindFirstChild("Tunnel") else nil
	local lights = if tunnel ~= nil then tunnel:FindFirstChild("Lights") else nil
	if lights == nil then
		return
	end
	for _, lamp in ipairs(lights:GetChildren()) do
		if lamp:IsA("BasePart") then
			lamp.Color = if enabled
				then Color3.fromRGB(255, 176, 112)
				else Color3.fromRGB(36, 38, 44)
			lamp.Material = if enabled then Enum.Material.Neon else Enum.Material.SmoothPlastic
			local pl = lamp:FindFirstChildOfClass("PointLight")
			if pl ~= nil then
				pl.Enabled = enabled
			end
		end
	end
end

local function getAntennaTargetFreq(ant: AntennaState, now: number): number
	local wobble = math.sin((now / Tuning.Final.BandPeriod) * math.pi * 2 + ant.PhaseOffset)
		* Tuning.Final.BandWobble
	return math.clamp(ant.BaseFreq + wobble, Tuning.Final.FreqMin + 1.5, Tuning.Final.FreqMax - 1.5)
end

local function buildStatePayload(extra: { [string]: any }?): { [string]: any }
	local now = RoundClock.Now()
	local antennasSummary = {}
	local tunedCount = 0
	for _, ant in ipairs(_antennas) do
		local isTuned = now < ant.TunedUntil
		if isTuned then
			tunedCount += 1
		end
		table.insert(antennasSummary, {
			Name = ant.Name,
			Title = ant.Title,
			ColorHex = ant.Color:ToHex(),
			Tuned = isTuned,
			HoldLeft = if isTuned then math.ceil(ant.TunedUntil - now) else 0,
			TuneProgress = math.floor(ant.TuneProgress * 100 + 0.5),
			TargetFreq = math.floor(getAntennaTargetFreq(ant, now) * 10 + 0.5) / 10,
			ActiveTunerId = if ant.ActiveTuner ~= nil then ant.ActiveTuner.UserId else 0,
		})
	end

	local rubbleCount = 0
	for _ in pairs(_rubbleLeft) do
		rubbleCount += 1
	end

	local payload: { [string]: any } = {
		Active = _active,
		Phase = _phase,
		Zone = _currentZone,
		RouteProgress = math.floor((_routeDist / _totalRouteLen) * 100 + 0.5),
		CartSpeed = math.floor(_cartSpeed * 10 + 0.5) / 10,
		Fuses = _cartFuses,
		MaxFuses = Tuning.Fuse.Slots,
		EmpCharge = math.floor(_empCharge),
		EmpOverheat = math.max(0, math.ceil(_empOverheatUntil - now)),
		WireCut = _wireCutSocket ~= nil,
		RepairSocket = _wireCutSocket,
		Stowaway = _stowawayModel ~= nil and _stowawayModel.Parent ~= nil,
		Blackout = _blackoutActive,
		Pressure = _pressure,
		Stinger = _stingerActive,
		BeatInterval = Tuning.Pump.BeatInterval,
		BeatOrigin = RoundClock.ToServerTime(_beatOrigin),
		GoodWindow = Tuning.Pump.GoodWindow,
		PerfectWindow = Tuning.Pump.PerfectWindow,
		TunnelGateLeft = math.ceil(_tunnelGateTimer),
		SwitchLeft = math.ceil(_switchTimer),
		SwitchBranch = _chosenBranch,
		RubbleLeft = rubbleCount,
		SignalProgress = math.floor(_signalProgress + 0.5),
		AntennasTuned = tunedCount,
		Antennas = antennasSummary,
		HordeAlive = RadioTowerHordeService.GetAliveCount(),
	}

	if extra ~= nil then
		for k, v in pairs(extra) do
			payload[k] = v
		end
	end
	return payload
end

local function broadcastState(extra: { [string]: any }?)
	local evt = RemoteNames.GetEvent(RemoteNames.Events.RadioTowerStateChanged)
	if evt == nil then
		return
	end
	local cartPos = getCartPos()
	local base = buildStatePayload(extra)
	for _, player in ipairs(_participants) do
		if player.Parent ~= nil then
			local perPlayer = table.clone(base)
			local char = player.Character
			local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
			local distCart = if root ~= nil and root:IsA("BasePart")
				then (root.Position - cartPos).Magnitude
				else 999
			perPlayer.NearCart = distCart <= Tuning.Emp.ControlDistance
			perPlayer.OnPump = (_pumpOccupants.Front == player or _pumpOccupants.Back == player)
			perPlayer.CarryingFuse = _carryingFuse[player] == true

			local tuningAntName: string? = nil
			for _, ant in ipairs(_antennas) do
				if ant.ActiveTuner == player then
					tuningAntName = ant.Name
					break
				end
			end
			perPlayer.TuningAntenna = tuningAntName
			evt:FireClient(player, perPlayer)
		end
	end
end

local function pickArchetypeForZone(zoneId: string): RadioTowerHordeService.MonsterArchetype
	local w = Tuning.Director.ZoneWeights[zoneId] or { 25, 50, 25 }
	local total = w[1] + w[2] + w[3]
	if total <= 0 then
		return "CabinMonster"
	end
	local roll = math.random() * total
	if roll <= w[1] then
		return "StationWatcher"
	elseif roll <= w[1] + w[2] then
		return "CabinMonster"
	else
		return "ArchiveMonster"
	end
end

local function spawnDirectorWave(count: number, forcedZone: string?)
	if #_spawnPoints == 0 or count <= 0 then
		return
	end
	local cartPos = getCartPos()
	local cartFwd = getCartCF().LookVector
	local zoneId = forcedZone or _currentZone

	local minCartDist = if zoneId == "Tunnel" then 14 else Tuning.Director.SpawnMinDist
	local maxCartDist = if zoneId == "Tunnel" then 75 else Tuning.Director.SpawnMaxDist
	local minPlrDist = if zoneId == "Tunnel" then 12 else Tuning.Director.SpawnMinPlayerDist

	local candidates: { { Pos: Vector3, Zone: string, Kind: string, Score: number } } = {}
	for _, sp in ipairs(_spawnPoints) do
		local dCart = (sp.Pos - cartPos).Magnitude
		if dCart >= minCartDist and dCart <= maxCartDist then
			local tooClosePlayer = false
			for _, p in ipairs(_participants) do
				local char = p.Character
				local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
				if root ~= nil and root:IsA("BasePart") then
					if (sp.Pos - root.Position).Magnitude < minPlrDist then
						tooClosePlayer = true
						break
					end
				end
			end
			if not tooClosePlayer then
				local score = if sp.Zone == zoneId then 50 else 0
				local dir = (sp.Pos - cartPos).Unit
				if cartFwd:Dot(dir) < Tuning.Director.SpawnBehindDot then
					score += 20
				end
				score += math.random(0, 15)
				table.insert(candidates, {
					Pos = sp.Pos,
					Zone = sp.Zone,
					Kind = sp.Kind,
					Score = score,
				})
			end
		end
	end

	-- Fallback если в строгом радиусе никого нет
	if #candidates == 0 then
		for _, sp in ipairs(_spawnPoints) do
			if sp.Zone == zoneId then
				table.insert(candidates, {
					Pos = sp.Pos,
					Zone = sp.Zone,
					Kind = sp.Kind,
					Score = math.random(1, 20),
				})
			end
		end
	end

	table.sort(candidates, function(a, b)
		return a.Score > b.Score
	end)

	local maxAlive = Tuning.Director.Levels[_pressure].MaxAliveBase
		+ Tuning.Director.Levels[_pressure].MaxAlivePerPlayer * math.max(1, #_participants)
	if #_participants <= 1 then
		maxAlive = math.max(2, math.floor(maxAlive * Tuning.Director.SoloMaxAliveMul))
	end

	for i = 1, math.min(count, #candidates) do
		if RadioTowerHordeService.GetAliveCount() >= maxAlive then
			break
		end
		local chosen = candidates[i]
		local spawnPos = chosen.Pos
		RadioTowerHordeService.SpawnWaveMember(spawnPos, pickArchetypeForZone(zoneId))
	end
end

local function spawnStowaway()
	if _stowawaySpawned or _cartDeck == nil then
		return
	end
	_stowawaySpawned = true
	_stowawayHp = Tuning.Stowaway.Health
	_lastStowawaySwipe = RoundClock.Now()

	local assets = ServerStorage:FindFirstChild("Assets")
	local rigFolder = if assets ~= nil then assets:FindFirstChild("MonsterRig") else nil
	local template: Instance? = nil
	if rigFolder ~= nil then
		template = rigFolder:FindFirstChild("CabinMonster")
			or rigFolder:FindFirstChild("StationWatcher")
	end
	if template == nil then
		template = ServerStorage:FindFirstChild("CabinMonster")
			or ServerStorage:FindFirstChild("StationWatcher")
	end
	local model: Model
	if template ~= nil and template:IsA("Model") then
		model = template:Clone()
	else
		model = Instance.new("Model")
		local body = Instance.new("Part")
		body.Name = "HumanoidRootPart"
		body.Size = Vector3.new(3, 5, 3)
		body.Color = Color3.fromRGB(180, 45, 45)
		body.Parent = model
		model.PrimaryPart = body
	end

	model.Name = "StowawayMonster"
	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.Anchored = true
			desc.CanCollide = false
		end
	end

	local root = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart")
	if root ~= nil then
		model.PrimaryPart = root
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "KnockOffPrompt"
		prompt.ActionText = "Сбросить безбилетника!"
		prompt.ObjectText = "Безбилетник на дрезине"
		prompt.HoldDuration = 0.45
		prompt.MaxActivationDistance = 14
		prompt.ClickablePrompt = true
		prompt.RequiresLineOfSight = false
		prompt.Parent = root

		_roundTrove:Connect(prompt.Triggered, function(plr: Player)
			if RoundClock.IsPaused() then
				return
			end
			if not _active or not isParticipant(plr) or ReviveService.IsDowned(plr) then
				return
			end
			_stowawayHp -= 35
			if _stowawayHp <= 0 then
				if _stowawayModel ~= nil then
					_stowawayModel:Destroy()
					_stowawayModel = nil
				end
				_empCharge = math.min(Tuning.Emp.MaxCharge, _empCharge + Tuning.Emp.ChargePerKill)
				broadcastState({
					Notice = plr.DisplayName .. " сбросил безбилетника!",
				})
			else
				broadcastState({
					Notice = "Ещё удар — безбилетник почти сорвался!",
				})
			end
		end)
	end

	model:PivotTo(getCartCF() * CFrame.new(0, 3.8, 2.8))
	model.Parent = Workspace
	_roundTrove:Add(model)
	_stowawayModel = model
	DialogueService.TriggerHint("RadioTower_Stowaway", _participants, 15, true)
	broadcastState({
		Notice = "Безбилетник на крыше дрезины! Сбросьте его или дайте ЭМП!",
	})
end

local function setRubbleFlare(enabled: boolean)
	if _rubbleFlare then
		_rubbleFlare.Transparency = if enabled then 0 else 1
		_rubbleFlare.CanCollide = false
		local light = _rubbleFlare:FindFirstChildOfClass("PointLight")
		if light then
			light.Enabled = enabled
		end
	end
end

local function clearAllRubble(notice: string)
	setRubbleFlare(false)
	for name, part in pairs(_rubbleLeft) do
		if part.Parent ~= nil then
			part.Transparency = 1
			part.CanCollide = false
			local prompt = part:FindFirstChildOfClass("ProximityPrompt")
			if prompt ~= nil then
				prompt.Enabled = false
			end
		end
		_rubbleLeft[name] = nil
	end
	if _phase == "WaitRubble" then
		_phase = "RideClimb"
		_segmentsCleared = math.max(_segmentsCleared, 3)
		DialogueService.TriggerHint("RadioTower_RubbleClear", _participants, 10, true)
		broadcastState({ Notice = notice })
	end
end

local function triggerEmpDischarge(player: Player)
	if RoundClock.IsPaused() then
		return
	end
	local operator = getOperatorRoot(player)
	if not _active or not operator then
		return
	end
	if
		_phase ~= "FinalAntennas"
		and (operator.Position - getCartPos()).Magnitude > Tuning.Emp.ControlDistance
	then
		return
	end
	local now = RoundClock.Now()
	if now < _empOverheatUntil or _wireCutSocket ~= nil then
		return
	end
	local tier = getEmpTier(_empCharge)
	if tier == nil then
		return
	end

	local originPos = getCartPos() + Vector3.new(0, 6, 0)
	local groundCenter = getCartPos()
	local radius = tier.Radius
	if _phase == "FinalAntennas" and _towerBeacon ~= nil then
		originPos = _towerBeacon.Position
		groundCenter =
			Vector3.new(_towerBeacon.Position.X, _originCF.Position.Y + 18, _towerBeacon.Position.Z)
		radius = tier.Radius * Tuning.Emp.FinalRadiusMul
	end

	local isFull = tier.Name == "Full"
	local isWeak = tier.Name == "Weak"
	_empCharge = 0
	_empFullHinted = false
	if isFull then
		_empOverheatUntil = now + Tuning.Emp.FullOverheat
		DialogueService.TriggerHint("RadioTower_Overheat", _participants, 12)
	elseif isWeak and not _empWeakHinted then
		_empWeakHinted = true
		DialogueService.TriggerHint("RadioTower_EmpWeak", _participants, 30)
	end
	updateCartVisuals()

	-- Отталкиваем игроков слишком близко к катушке без урона («отойдите на шаг»)
	for _, p in ipairs(_participants) do
		local char = p.Character
		local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
		if root ~= nil and root:IsA("BasePart") then
			local d = (root.Position - groundCenter).Magnitude
			if d <= Tuning.Emp.PlayerKnockbackRadius and d > 0.1 then
				local pushDir = Vector3.new(
					root.Position.X - groundCenter.X,
					0,
					root.Position.Z - groundCenter.Z
				)
				if pushDir.Magnitude > 0.05 then
					root.AssemblyLinearVelocity = pushDir.Unit * Tuning.Emp.PlayerKnockbackForce
						+ Vector3.new(0, 12, 0)
				end
			end
		end
	end

	-- Сбиваем безбилетника любым разрядом
	if _stowawayModel ~= nil and _stowawayModel.Parent ~= nil then
		_stowawayModel:Destroy()
		_stowawayModel = nil
	end

	-- Полный разряд сносит завал на путях!
	if isFull and _phase == "WaitRubble" then
		local rubblePos = toWorld(Layout.Rubble[1].Pos)
		if (rubblePos - groundCenter).Magnitude <= Tuning.Emp.FullClearsRubbleRadius then
			clearAllRubble("Полный ЭМП-разряд снёс завал на путях!")
		end
	end

	local hitTargets, killedCount =
		RadioTowerHordeService.ApplyEmpBlast(groundCenter, radius, tier.Damage, tier.Stun, 50)

	broadcastState({
		Kind = "EmpBlast",
		EmpTier = tier.Name,
		Origin = originPos,
		GroundCenter = groundCenter,
		Radius = radius,
		HitTargets = hitTargets,
		Notice = string.format(
			"%s: ЭМП (%s)! Поражено: %d, уничтожено: %d",
			player.DisplayName,
			if isFull
				then "ПОЛНЫЙ"
				elseif tier.Name == "Mid" then "СРЕДНИЙ"
				else "СЛАБЫЙ",
			#hitTargets,
			killedCount
		),
	})
end

local function handlePumpBeat(player: Player)
	if not _active or _phase == "FinalAntennas" then
		return
	end
	if RoundClock.Now() < _empOverheatUntil then
		return
	end
	-- Качать можно только встав на передний или задний рычаг (после «Слезть» ритм не срабатывает)
	local handle = if _pumpOccupants.Front == player
		then _handles.Front
		elseif _pumpOccupants.Back == player then _handles.Back
		else nil
	local root = getOperatorRoot(player)
	if
		not handle
		or not root
		or not isOnDeck(getCartCF(), root.Position)
		or (root.Position - handle.Position).Magnitude > Tuning.Pump.ReleaseDistance
	then
		return
	end

	local now = RoundClock.InputTime(player, Tuning.Pump.MaxInputRewind)
	local beatInterval = Tuning.Pump.BeatInterval
	local elapsed = now - _beatOrigin
	local nearestBeat = math.floor(elapsed / beatInterval + 0.5)
	if nearestBeat <= (_lastPumpBeatIdx[player] or -1) then
		return
	end
	_lastPumpBeatIdx[player] = nearestBeat

	local delta = math.abs(elapsed - nearestBeat * beatInterval)
	local grade = "Miss"
	local score = Tuning.Pump.ScoreMiss
	if delta <= Tuning.Pump.PerfectWindow then
		grade = "Perfect"
		score = Tuning.Pump.ScorePerfect
	elseif delta <= Tuning.Pump.GoodWindow then
		grade = "Good"
		score = Tuning.Pump.ScoreGood
	end

	local hist = _pumpScores[player]
	if hist == nil then
		hist = {}
		_pumpScores[player] = hist
	end
	table.insert(hist, score)
	while #hist > Tuning.Pump.DriveBeats do
		table.remove(hist, 1)
	end

	if grade == "Miss" then
		_missStreak[player] = (_missStreak[player] or 0) + 1
		if _missStreak[player] >= Tuning.Pump.MissStreakHint then
			_missStreak[player] = 0
			DialogueService.TriggerHint("RadioTower_PumpMiss", { player }, 35)
		end
	else
		_missStreak[player] = 0
		_idleCartSec = 0
		recoverSolo(player, Tuning.Solo.HealthPerBeat * score)
		_pumpBeatImpulse = 1.0
		_pumpSwingPhase = (_pumpSwingPhase + math.pi * 0.85) % (math.pi * 20)
		local slot = if _pumpOccupants.Front == player then "Front" else "Back"
		if slot == "Front" then
			_lastGoodBeatBySlot.Front = nearestBeat
		else
			_lastGoodBeatBySlot.Back = nearestBeat
		end
		if
			_lastGoodBeatBySlot.Front == nearestBeat
			and _lastGoodBeatBySlot.Back == nearestBeat
			and not _syncHintShown
		then
			_syncHintShown = true
			DialogueService.TriggerHint("RadioTower_PumpSync", _participants, 60)
		end

		if _wireCutSocket == nil then
			local gain = if grade == "Perfect"
				then Tuning.Emp.ChargePerfect
				else Tuning.Emp.ChargeGood
			_empCharge = math.min(Tuning.Emp.MaxCharge, _empCharge + gain)
		end
	end

	local evt = RemoteNames.GetEvent(RemoteNames.Events.RadioTowerStateChanged)
	if evt ~= nil then
		evt:FireClient(player, {
			Kind = "PumpFeedback",
			Grade = grade,
			EmpCharge = math.floor(_empCharge),
		})
	end
end

local function computeDriveForPlayer(player: Player?): number
	if player == nil or player.Parent == nil or ReviveService.IsDowned(player) then
		return 0
	end
	local now = RoundClock.Now()
	local currentBeat = math.floor((now - _beatOrigin) / Tuning.Pump.BeatInterval)
	local lastBeat = _lastPumpBeatIdx[player] or -999
	if currentBeat - lastBeat > 2 then
		return 0
	end
	local hist = _pumpScores[player]
	if hist == nil or #hist == 0 then
		return 0
	end
	local sum = 0
	for _, s in ipairs(hist) do
		sum += s
	end
	return sum / #hist
end

local function finishRound(success: boolean, reason: string, returningAfterWipe: boolean?)
	if not _active then
		return
	end
	_active = false
	RoundLifecycle.Finish("RadioTower")
	local enteringFinale = RoundLifecycle.IsClosed()
	RadioTowerHordeService.Deactivate()

	local finishedParticipants = table.clone(_participants)
	for _, p in ipairs(finishedParticipants) do
		if p.Parent ~= nil then
			p:SetAttribute("InRadioTowerMinigame", false)
			leavePump(p)
			leaveAntenna(p)
			setCarryingFuse(p, false)
		end
	end

	if _roundTrove ~= nil then
		_roundTrove:Clean()
		_roundTrove = nil
	end

	setTunnelLightsEnabled(true)
	if _tunnelGate ~= nil and _tunnelGateOrigCF ~= nil then
		_tunnelGate.CFrame = _tunnelGateOrigCF
		_tunnelGate.CanCollide = true
	end

	if success then
		GameStateService.MarkStageCompleted(3)
		for _, p in ipairs(finishedParticipants) do
			if p.Parent ~= nil then
				EconomyService.AddTokens(p, RT_CFG.RewardTokens)
			end
		end
	else
		local consolation = RT_CFG.LossBaseTokens + _segmentsCleared * RT_CFG.LossSegmentTokens
		for _, p in ipairs(finishedParticipants) do
			if p.Parent ~= nil then
				EconomyService.AddTokens(p, consolation)
			end
		end
	end

	local evt = RemoteNames.GetEvent(RemoteNames.Events.RadioTowerStateChanged)
	if evt ~= nil then
		for _, p in ipairs(finishedParticipants) do
			if p.Parent ~= nil then
				evt:FireClient(p, {
					Active = false,
					Ended = true,
					Success = success,
					Result = if enteringFinale
						then "Aborted"
						elseif success then "Victory"
						else "Defeat",
					Reason = reason,
					Notice = if enteringFinale then nil else reason,
				})
			end
		end
	end

	if success then
		DialogueService.TriggerVictoryQuip("RadioTower", finishedParticipants)
	elseif not enteringFinale then
		DialogueService.TriggerDefeatTaunt("RadioTower", finishedParticipants)
	end

	if not returningAfterWipe then
		RoundLifecycle.Delay(2.0, function()
			ReviveService.ResetAllToHub(finishedParticipants)
		end)
	end

	table.clear(_participants)
end

local function handleMinigameAction(player: Player, payload: unknown)
	if RoundClock.IsPaused() then
		return
	end
	if not _active or typeof(payload) ~= "table" or not isParticipant(player) then
		return
	end
	local data = payload :: { Action: string?, Kind: string?, Freq: number? }
	local action = data.Action or data.Kind
	if action == "RadioTower_Emp" or action == "TriggerEmp" then
		triggerEmpDischarge(player)
	elseif action == "RadioTower_PumpBeat" then
		handlePumpBeat(player)
	elseif
		(action == "RadioTower_LeavePump" and leavePump(player))
		or (action == "RadioTower_LeaveAntenna" and leaveAntenna(player))
	then
		broadcastState(nil)
	elseif
		action == "RadioTower_AntennaFreq"
		and typeof(data.Freq) == "number"
		and data.Freq >= Tuning.Final.FreqMin
		and data.Freq <= Tuning.Final.FreqMax
	then
		for _, ant in ipairs(_antennas) do
			if ant.ActiveTuner == player then
				ant.TunerFreq = math.clamp(data.Freq, Tuning.Final.FreqMin, Tuning.Final.FreqMax)
				break
			end
		end
	end
end

function RadioTowerMinigameService.IsActive(): boolean
	return _active
end

local function setIndicator(part: BasePart, color: Color3, enabled: boolean)
	part.Color = color
	local light = part:FindFirstChildOfClass("PointLight")
	if light then
		light.Color = color
		light.Enabled = enabled
	end
end

function RadioTowerMinigameService.StartRound(initiator: Player?): (boolean, string?)
	if _active then
		return false, "Этап Радиовышки уже идёт"
	end
	if initiator ~= nil and Workspace:GetAttribute("RadioTowerUnlocked") ~= true then
		return false, "Сначала введи 4-значный код из Архива!"
	end
	if not RoundLifecycle.CanStart() then
		return false,
			"Дождитесь начала смены или окончания текущего этапа"
	end

	Tuning.ApplyOverrides(Workspace)
	local stage = RadioTowerGreybox.EnsureBuilt()
	_stage = stage
	local originPart = stage:FindFirstChild("Origin")
	if originPart == nil or not originPart:IsA("BasePart") then
		return false, "В RadioTowerStage нет Origin"
	end
	_originCF = originPart.CFrame

	local cart = stage:FindFirstChild("RailCart")
	if cart == nil or not cart:IsA("Model") or cart.PrimaryPart == nil then
		return false, "В RadioTowerStage нет RailCart"
	end
	_cartModel = cart
	_cartDeck = cart.PrimaryPart

	local playerSpawns = stage:FindFirstChild("PlayerSpawns")
	local spawnParts: { BasePart } = {}
	if playerSpawns then
		for _, point in playerSpawns:GetChildren() do
			if point:IsA("BasePart") then
				table.insert(spawnParts, point)
			end
		end
	end
	if #spawnParts == 0 then
		return false, "В депо отсутствуют точки входа"
	end
	local playersList = ElevatorService.Descend("RadioTower", spawnParts, initiator)
	if #playersList == 0 then
		return false, "Спуск отменён"
	end

	if _roundTrove ~= nil then
		_roundTrove:Clean()
	end
	_roundTrove = Trove.new()
	_roundTrove:Connect(Workspace:GetAttributeChangedSignal("Paused"), function()
		if _active and not RoundClock.IsPaused() then
			broadcastState(nil)
		end
	end)

	-- Записываем оффсеты частей дрезины относительно PrimaryPart (Deck)
	table.clear(_cartPartOffsets)
	table.clear(_cartWheelEntries)
	table.clear(_pumpHandleEntries)
	table.clear(_fuseBulbParts)
	table.clear(_wireParts)
	_wheelSpinAngle = 0
	_pumpSwingPhase = 0
	_pumpBeatImpulse = 0
	local baseCF = (_cartDeck :: BasePart).CFrame
	local frontPivot = CFrame.new(0, 0.55, -4.6)
	local backPivot = CFrame.new(0, 0.55, 4.6)
	local frontMesh = cart:FindFirstChild("PumpHandle_Front_Mesh")
	local backMesh = cart:FindFirstChild("PumpHandle_Back_Mesh")
	for _, desc in ipairs(cart:GetDescendants()) do
		if desc:IsA("BasePart") then
			local relCF = baseCF:ToObjectSpace(desc.CFrame)
			if desc.Name == "Wheel" then
				table.insert(_cartWheelEntries, { Part = desc, Offset = relCF })
			elseif
				desc.Name == "PumpHandle_Front"
				or (frontMesh ~= nil and desc:IsDescendantOf(frontMesh))
			then
				table.insert(_pumpHandleEntries, {
					Part = desc,
					PivotOffset = frontPivot,
					LocalFromPivot = frontPivot:ToObjectSpace(relCF),
					PhaseSign = 1,
				})
			elseif
				desc.Name == "PumpHandle_Back"
				or (backMesh ~= nil and desc:IsDescendantOf(backMesh))
			then
				table.insert(_pumpHandleEntries, {
					Part = desc,
					PivotOffset = backPivot,
					LocalFromPivot = backPivot:ToObjectSpace(relCF),
					PhaseSign = -1,
				})
			else
				table.insert(_cartPartOffsets, { Part = desc, Offset = relCF })
			end

			if desc.Name == "EmpEmitter" then
				_empEmitter = desc
			elseif desc.Name == "WireSocket_L" or desc.Name == "WireSocket_R" then
				_wireParts[desc.Name] = desc
			elseif
				desc.Name == "FuseBulb_1"
				or desc.Name == "FuseBulb_2"
				or desc.Name == "FuseBulb_3"
			then
				local idx = tonumber(string.sub(desc.Name, -1))
				if idx ~= nil then
					_fuseBulbParts[idx] = desc
				end
			elseif desc.Name == "HeadLamp" then
				local sp = desc:FindFirstChildOfClass("SpotLight")
				if sp ~= nil then
					_headLampSpot = sp
				end
			end
		end
	end

	-- Сброс всех переменных раунда
	_active = true
	_participants = playersList
	_phase = "RideMain"
	_chosenBranch = Tuning.Switch.DefaultBranch
	_branchLocked = false
	rebuildRouteTables(_chosenBranch)
	setCartAtDistance(0)

	_cartSpeed = 0
	_currentZone = "Depot"
	_beatOrigin = RoundClock.Now()
	_pumpOccupants = { Front = nil, Back = nil }
	table.clear(_pumpScores)
	table.clear(_lastPumpBeatIdx)
	_lastGoodBeatBySlot = { Front = -1, Back = -1 }
	table.clear(_missStreak)
	_syncHintShown = false
	_idleCartSec = 0

	_cartFuses = Tuning.Fuse.StartCount
	_fuseBurnAccum = 0
	table.clear(_carryingFuse)
	table.clear(_fuseProps)
	_fuseLowHinted = false
	_fuseEmptyHinted = false

	_wireCutSocket = nil
	_empCharge = 35
	_empOverheatUntil = 0
	_empWeakHinted = false
	_empFullHinted = false

	_blackoutActive = false
	_tunnelBreakerDone = false
	_tunnelGateTimer = 0
	_watcherHinted = false
	_switchTimer = 0
	_switchTouched = false
	_rubbleWaitSec = 0
	_stowawayModel = nil
	_stowawayHp = 0
	_stowawaySpawned = false
	_signalProgress = 0
	_signal50Hinted = false
	_signal90Hinted = false
	_pressure = 0
	_pressureChangedAt = RoundClock.Now()
	_reliefUntil = 0
	_stingerActive = false
	_segmentsCleared = 0

	setTunnelLightsEnabled(true)
	updateCartVisuals()

	-- Подключаем рычаги качалки, слот предохранителей, кнопку ЭМП и провода дрезины
	table.clear(_handles)
	for _, slotInfo in ipairs({
		{ Name = "PumpHandle_Front", Slot = "Front" },
		{ Name = "PumpHandle_Back", Slot = "Back" },
	}) do
		local handle = cart:FindFirstChild(slotInfo.Name)
		local prompt = if handle ~= nil
			then handle:FindFirstChildOfClass("ProximityPrompt")
			else nil
		if prompt and handle and handle:IsA("BasePart") then
			_handles[slotInfo.Slot] = handle
			prompt.Enabled = true
			prompt.MaxActivationDistance = Tuning.Pump.HandleReach
			_roundTrove:Connect(prompt.Triggered, function(plr: Player)
				if
					not _active
					or RoundClock.IsPaused()
					or _phase == "FinalAntennas"
					or not prompt.Enabled
				then
					return
				end
				local root = getOperatorRoot(plr)
				if
					not root
					or (root.Position - handle.Position).Magnitude > Tuning.Pump.HandleReach
				then
					return
				end
				-- Check the destination before releasing the player's current slot.
				local front = slotInfo.Slot == "Front"
				local occupant = if front then _pumpOccupants.Front else _pumpOccupants.Back
				if occupant ~= nil then
					return
				end
				leavePump(plr)
				if front then
					_pumpOccupants.Front = plr
				else
					_pumpOccupants.Back = plr
				end
				prompt.Enabled = false
				plr:SetAttribute("OnPumpHandle", slotInfo.Slot)
				-- Board from the platform, even when the prompt was used beside the track.
				local side = if getCartCF():PointToObjectSpace(root.Position).X < 0 then -1 else 1
				root.CFrame = getCartCF() * CFrame.new(side * 1.3, 3.7, if front then -3.5 else 5.6)
				root.AssemblyLinearVelocity = Vector3.zero
				broadcastState(nil)
			end)
		end
	end

	local fuseSock = cart:FindFirstChild("FuseSocket")
	local fusePrompt = if fuseSock ~= nil
		then fuseSock:FindFirstChildOfClass("ProximityPrompt")
		else nil
	if fusePrompt and fuseSock and fuseSock:IsA("BasePart") then
		fusePrompt.MaxActivationDistance = 7
		fusePrompt.KeyboardKeyCode = Enum.KeyCode.G
		fusePrompt.GamepadKeyCode = Enum.KeyCode.ButtonY
		fusePrompt.UIOffset = Vector2.new(0, -44)
		_roundTrove:Connect(fusePrompt.Triggered, function(plr: Player)
			if RoundClock.IsPaused() then
				return
			end
			local root = getOperatorRoot(plr)
			if
				not _active
				or not root
				or (root.Position - fuseSock.Position).Magnitude
					> fusePrompt.MaxActivationDistance
			then
				return
			end
			if _carryingFuse[plr] == true then
				if _cartFuses < Tuning.Fuse.Slots then
					setCarryingFuse(plr, false)
					_cartFuses += 1
					_fuseLowHinted = false
					_fuseEmptyHinted = false
					broadcastState({
						Notice = plr.DisplayName .. " вставил предохранитель!",
					})
				else
					broadcastState({
						Notice = "Все 3 слота предохранителей уже полны!",
					})
				end
			elseif _cartFuses > 0 then
				_cartFuses -= 1
				setCarryingFuse(plr, true)
				broadcastState({
					Notice = plr.DisplayName
						.. " снял предохранитель с дрезины!",
				})
			end
		end)
	end

	local empBtn = cart:FindFirstChild("EmpButton")
	local empPrompt = if empBtn ~= nil then empBtn:FindFirstChildOfClass("ProximityPrompt") else nil
	if empPrompt ~= nil then
		-- Для разряда уже есть кнопка на экране и клавиша Q.
		empPrompt.Enabled = false
	end

	for sockName, part in pairs(_wireParts) do
		local wPrompt = part:FindFirstChildOfClass("ProximityPrompt")
		if wPrompt ~= nil then
			wPrompt.Enabled = false
			wPrompt.HoldDuration = Tuning.Wire.RepairHold
			wPrompt.MaxActivationDistance = Tuning.Wire.RepairDistance
			wPrompt.KeyboardKeyCode = Enum.KeyCode.T
			wPrompt.GamepadKeyCode = Enum.KeyCode.ButtonL1
			wPrompt.Style = Enum.ProximityPromptStyle.Custom
			_roundTrove:Connect(wPrompt.Triggered, function(plr: Player)
				if RoundClock.IsPaused() then
					return
				end
				local root = getOperatorRoot(plr)
				if
					not _active
					or _wireCutSocket ~= sockName
					or not root
					or (root.Position - part.Position).Magnitude > Tuning.Wire.RepairDistance
				then
					return
				end
				_wireCutSocket = nil
				updateCartVisuals()
				DialogueService.TriggerHint("RadioTower_WireFixed", _participants, 12)
				broadcastState({
					Notice = plr.DisplayName .. " починил провод катушки!",
				})
			end)
		end
	end

	-- Будки с предохранителями
	table.clear(_booths)
	local boothsFolder = stage:FindFirstChild("FuseBooths")
	if boothsFolder ~= nil then
		for _, bm in ipairs(boothsFolder:GetChildren()) do
			local disp = bm:FindFirstChild("Dispenser")
			if disp ~= nil and disp:IsA("BasePart") then
				local maxStock = if bm.Name == "FuseBooth_5"
					then Tuning.Fuse.BoothStockDachas
					else Tuning.Fuse.BoothStock
				local bState: BoothState = {
					Name = bm.Name,
					Dispenser = disp,
					Stock = maxStock,
					MaxStock = maxStock,
					RestockAt = 0,
				}
				table.insert(_booths, bState)
				local bPrompt = disp:FindFirstChildOfClass("ProximityPrompt")
				if bPrompt ~= nil then
					setIndicator(disp, Color3.fromRGB(53, 224, 255), true)
					bPrompt.Enabled = true
					_roundTrove:Connect(bPrompt.Triggered, function(plr: Player)
						if RoundClock.IsPaused() then
							return
						end
						if not _active or not isParticipant(plr) or ReviveService.IsDowned(plr) then
							return
						end
						if _carryingFuse[plr] == true or bState.Stock <= 0 then
							return
						end
						bState.Stock -= 1
						bState.RestockAt = RoundClock.Now() + Tuning.Fuse.BoothRestock
						setCarryingFuse(plr, true)
						if bState.Stock <= 0 then
							bPrompt.Enabled = false
							setIndicator(disp, Color3.fromRGB(70, 75, 82), false)
						end
						broadcastState({
							Notice = plr.DisplayName .. " взял предохранитель!",
						})
					end)
				end
			end
		end
	end

	-- События: Тоннель, Стрелка, Завал
	local eventsFolder = stage:FindFirstChild("Events")
	if eventsFolder ~= nil then
		local tunnel = eventsFolder:FindFirstChild("Tunnel")
		if tunnel ~= nil then
			local gate = tunnel:FindFirstChild("TrackGate")
			if gate ~= nil and gate:IsA("BasePart") then
				_tunnelGate = gate
				if _tunnelGateOrigCF == nil then
					_tunnelGateOrigCF = gate.CFrame
				else
					gate.CFrame = _tunnelGateOrigCF
				end
				gate.CanCollide = true
			end
			local breaker = tunnel:FindFirstChild("BreakerPanel")
			local bLamp = tunnel:FindFirstChild("BreakerLamp")
			if bLamp ~= nil and bLamp:IsA("BasePart") then
				setIndicator(bLamp, Color3.fromRGB(220, 40, 40), true)
			end
			local bPrompt = if breaker ~= nil
				then breaker:FindFirstChildOfClass("ProximityPrompt")
				else nil
			if bPrompt ~= nil then
				bPrompt.Enabled = false
				_roundTrove:Connect(bPrompt.Triggered, function(plr: Player)
					if RoundClock.IsPaused() then
						return
					end
					if
						not _active
						or _phase ~= "WaitTunnelBreaker"
						or _tunnelBreakerDone
						or not isParticipant(plr)
						or ReviveService.IsDowned(plr)
					then
						return
					end
					if _carryingFuse[plr] ~= true then
						broadcastState({
							Notice = "Щитку нужен предохранитель! Возьми из будки или с дрезины.",
						})
						return
					end
					setCarryingFuse(plr, false)
					_tunnelBreakerDone = true
					bPrompt.Enabled = false
					if bLamp ~= nil and bLamp:IsA("BasePart") then
						setIndicator(bLamp, Color3.fromRGB(70, 240, 120), true)
					end
					_phase = "OpenTunnelGate"
					_tunnelGateTimer = Tuning.Tunnel.GateOpenTime
					DialogueService.TriggerHint("RadioTower_Lever", _participants, 10, true)
					broadcastState({
						Notice = "Щиток запитан! Ворота откроются через 8 секунд!",
					})
				end)
			end
		end

		local sw = eventsFolder:FindFirstChild("Switch")
		if sw ~= nil then
			local lever = sw:FindFirstChild("SwitchLever")
			local lPrompt = if lever ~= nil
				then lever:FindFirstChildOfClass("ProximityPrompt")
				else nil
			if lPrompt ~= nil then
				lPrompt.Enabled = false
				_roundTrove:Connect(lPrompt.Triggered, function(plr: Player)
					if RoundClock.IsPaused() then
						return
					end
					if
						not _active
						or _phase ~= "WaitSwitch"
						or _branchLocked
						or not getOperatorRoot(plr)
					then
						return
					end
					_switchTouched = true
					_chosenBranch = if _chosenBranch == "Long" then "Short" else "Long"
					if _chosenBranch == "Short" then
						DialogueService.TriggerHint("RadioTower_SwitchShort", _participants, 8)
						broadcastState({
							Notice = "Стрелка переведена: МОСТ (коротко и опасно)!",
						})
					else
						DialogueService.TriggerHint("RadioTower_SwitchLong", _participants, 8)
						broadcastState({
							Notice = "Стрелка переведена: ДАЧИ (длиннее и тише)!",
						})
					end
				end)
			end
		end

		table.clear(_rubbleLeft)
		_rubbleFlare = nil
		local rubble = eventsFolder:FindFirstChild("Rubble")
		if rubble ~= nil then
			for _, piece in ipairs(rubble:GetChildren()) do
				if piece:IsA("BasePart") and piece.Name == "RubbleFlare" then
					_rubbleFlare = piece
					setRubbleFlare(true)
				elseif
					piece:IsA("BasePart")
					and piece:GetAttribute("RubbleKind")
					and piece:FindFirstChildOfClass("ProximityPrompt")
				then
					piece.Transparency = 0
					piece.CanCollide = true
					_rubbleLeft[piece.Name] = piece
					local rPrompt = piece:FindFirstChildOfClass("ProximityPrompt")
					if rPrompt ~= nil then
						rPrompt.Enabled = false
						_roundTrove:Connect(rPrompt.Triggered, function(plr: Player)
							if RoundClock.IsPaused() then
								return
							end
							if
								not _active
								or _phase ~= "WaitRubble"
								or _rubbleLeft[piece.Name] == nil
								or not isParticipant(plr)
								or ReviveService.IsDowned(plr)
							then
								return
							end
							piece.Transparency = 1
							piece.CanCollide = false
							rPrompt.Enabled = false
							_rubbleLeft[piece.Name] = nil
							local rem = 0
							for _ in pairs(_rubbleLeft) do
								rem += 1
							end
							if rem == 0 then
								clearAllRubble(
									"Завал разобран! Поехали на подъём!"
								)
							else
								broadcastState({
									Notice = string.format(
										"Разобран обломок! Осталось: %d",
										rem
									),
								})
							end
						end)
					end
				end
			end
		end
	end

	-- Финал: 3 антенны и ядро вышки
	table.clear(_antennas)
	local towerFolder = stage:FindFirstChild("Tower")
	if towerFolder ~= nil then
		local core = towerFolder:FindFirstChild("TowerBeaconCore")
		_towerBeacon = if core ~= nil and core:IsA("BasePart") then core else nil
		local antFolder = towerFolder:FindFirstChild("Antennas")
		if antFolder ~= nil then
			for idx, def in ipairs(Layout.Antennas) do
				local m = antFolder:FindFirstChild(def.Name)
				if m ~= nil and m:IsA("Model") then
					local panel = m:FindFirstChild("Panel")
					local lamp = m:FindFirstChild("Lamp")
					if panel ~= nil and panel:IsA("BasePart") then
						local aState: AntennaState = {
							Name = def.Name,
							Title = def.Title,
							Color = def.Color,
							Model = m,
							Panel = panel,
							Lamp = if lamp ~= nil and lamp:IsA("BasePart") then lamp else nil,
							BaseFreq = 92.0 + (idx - 1) * 6.0,
							PhaseOffset = idx * 2.1,
							TuneProgress = 0,
							TunedUntil = 0,
							ActiveTuner = nil,
							TunerFreq = 98.0,
						}
						table.insert(_antennas, aState)

						local aPrompt = panel:FindFirstChildOfClass("ProximityPrompt")
						if aPrompt ~= nil then
							aPrompt.Enabled = false
							_roundTrove:Connect(aPrompt.Triggered, function(plr: Player)
								if RoundClock.IsPaused() then
									return
								end
								if
									not _active
									or _phase ~= "FinalAntennas"
									or aState.ActiveTuner ~= nil
									or not aPrompt.Enabled
								then
									return
								end
								local root = getOperatorRoot(plr)
								if
									not root
									or (root.Position - panel.Position).Magnitude
										> aPrompt.MaxActivationDistance
								then
									return
								end
								leaveAntenna(plr)
								aState.ActiveTuner = plr
								aPrompt.Enabled = false
								aState.TunerFreq = aState.BaseFreq - 3.5
								broadcastState(nil)
							end)
						end
					end
				end
			end
		end
	end

	-- Точки спавна орды
	table.clear(_spawnPoints)
	local spFolder = stage:FindFirstChild("SpawnPoints")
	if spFolder ~= nil then
		for _, p in ipairs(spFolder:GetChildren()) do
			if p:IsA("BasePart") then
				table.insert(_spawnPoints, {
					Pos = p.Position,
					Zone = tostring(p:GetAttribute("ZoneId") or "Embankment"),
					Kind = tostring(p:GetAttribute("Kind") or "Ground"),
				})
			end
		end
	end

	-- Выход из лифта в депо
	for idx, p in ipairs(playersList) do
		p:SetAttribute("InRadioTowerMinigame", true)
		if p.Character ~= nil then
			local targetCF = if #spawnParts > 0
				then spawnParts[((idx - 1) % #spawnParts) + 1].CFrame + Vector3.new(0, 3, 0)
				else _originCF * CFrame.new((idx - 2.5) * 4, 3, -5)
			p.Character:PivotTo(targetCF)
		end
	end

	-- Запускаем орду с 3 уникальными архетипами
	RadioTowerHordeService.Activate({
		IsSolo = isSolo,
		TargetFilter = function(plr: Player): boolean
			return isParticipant(plr)
		end,
		GetCartCFrame = getCartCF,
		GetSabotageTarget = function(fromPos: Vector3): RadioTowerHordeService.SabotageTarget?
			if _phase == "FinalAntennas" then
				local now = RoundClock.Now()
				local bestAnt: AntennaState? = nil
				local bestD = math.huge
				for _, ant in ipairs(_antennas) do
					if now < ant.TunedUntil then
						local d = (ant.Panel.Position - fromPos).Magnitude
						if d < bestD then
							bestD = d
							bestAnt = ant
						end
					end
				end
				if bestAnt ~= nil then
					return {
						Kind = "Antenna",
						Id = bestAnt.Name,
						Pos = bestAnt.Panel.Position,
						Part = bestAnt.Panel,
					}
				end
			elseif _wireCutSocket == nil then
				local bestName: string? = nil
				local bestPos: Vector3? = nil
				local bestD = math.huge
				for sockName, part in pairs(_wireParts) do
					if part.Parent ~= nil then
						local d = (part.Position - fromPos).Magnitude
						if d < bestD then
							bestD = d
							bestName = sockName
							bestPos = part.Position
						end
					end
				end
				if bestName ~= nil and bestPos ~= nil then
					return {
						Kind = "Wire",
						Id = bestName,
						Pos = bestPos,
						Part = _wireParts[bestName],
					}
				end
			end
			return nil
		end,
		OnWireCut = function(sockId: string)
			if not _active or _wireCutSocket ~= nil then
				return
			end
			_wireCutSocket = sockId
			updateCartVisuals()
			DialogueService.TriggerHint("RadioTower_WireCut", _participants, 15, true)
			broadcastState({
				Notice = "Архивариус перекусил провод! Почините его на борту дрезины!",
			})
		end,
		OnAntennaDetuned = function(antId: string)
			if not _active then
				return
			end
			for _, ant in ipairs(_antennas) do
				if ant.Name == antId then
					ant.TunedUntil = 0
					ant.TuneProgress = 0
					DialogueService.TriggerHint("RadioTower_AntennaLost", _participants, 15, true)
					broadcastState({ Notice = "Антенна «" .. ant.Title .. "» сбита!" })
					break
				end
			end
		end,
		OnMonsterKilled = function(pos: Vector3)
			if not _active or _wireCutSocket ~= nil then
				return
			end
			if
				_phase == "FinalAntennas"
				or (pos - getCartPos()).Magnitude <= Tuning.Emp.KillChargeRadius
			then
				_empCharge = math.min(Tuning.Emp.MaxCharge, _empCharge + Tuning.Emp.ChargePerKill)
			end
		end,
		OnWatcherFrozen = function()
			if not _watcherHinted and _currentZone == "Tunnel" then
				_watcherHinted = true
				DialogueService.TriggerHint("RadioTower_Watcher", _participants, 40)
			end
		end,
		OnPlayerDamaged = function(plr: Player, dmg: number)
			if dmg >= Tuning.Final.KickOutDamage then
				leaveAntenna(plr)
			end
		end,
	})

	broadcastState({
		Notice = "Вставайте на рычаги дрезины и качайте в такт! Предохранители — в жёлтых будках.",
	})

	-- Плавный Heartbeat-цикл движения дрезины
	_roundTrove:Connect(RunService.Heartbeat, function(dt: number)
		if not _active or Workspace:GetAttribute("Paused") == true then
			return
		end
		local clampedDt = math.min(dt, 0.1)
		local now = RoundClock.Now()

		-- Отцепляем качальщиков, если отошли от дрезины или упали
		local pumpDropped = false
		for _, slotKey in ipairs({ "Front", "Back" }) do
			local occ = if slotKey == "Front" then _pumpOccupants.Front else _pumpOccupants.Back
			if occ ~= nil then
				local root = getOperatorRoot(occ)
				local handle = _handles[slotKey]
				if
					not root
					or not handle
					or not isOnDeck(getCartCF(), root.Position)
					or (root.Position - handle.Position).Magnitude > Tuning.Pump.ReleaseDistance
				then
					leavePump(occ)
					pumpDropped = true
				end
			end
		end
		if pumpDropped then
			broadcastState(nil)
		end

		local canMove = _phase == "RideMain" or _phase == "RideBranch" or _phase == "RideClimb"
		local targetSpeed = 0
		if canMove and now >= _empOverheatUntil then
			local dFront = computeDriveForPlayer(_pumpOccupants.Front)
			local dBack = computeDriveForPlayer(_pumpOccupants.Back)
			local aliveCount = countAliveParticipants()
			local perSpeed = if aliveCount <= 1
				then Tuning.Pump.SoloPerPumperSpeed
				else Tuning.Pump.PerPumperSpeed
			targetSpeed = (dFront + dBack) * perSpeed

			if dFront > 0.3 and dBack > 0.3 then
				targetSpeed *= Tuning.Pump.SyncBonus
			end
			if _cartFuses <= 0 then
				targetSpeed *= Tuning.Cart.SpeedMulNoFuse
			end
			if _wireCutSocket ~= nil then
				targetSpeed *= Tuning.Cart.SpeedMulWireCut
			end
			if _stowawayModel ~= nil and _stowawayModel.Parent ~= nil then
				targetSpeed *= Tuning.Cart.SpeedMulStowaway
			end
			if _currentZone == "Climb" then
				targetSpeed *= Tuning.Cart.SpeedMulClimb
			end

			local balCart = Workspace:GetAttribute("Bal_S4_CartSpeed")
			if typeof(balCart) == "number" then
				targetSpeed *= balCart
			end
			targetSpeed = math.min(targetSpeed, Tuning.Cart.MaxSpeed)
		end

		if targetSpeed > _cartSpeed then
			_cartSpeed = math.min(targetSpeed, _cartSpeed + Tuning.Pump.Acceleration * clampedDt)
		else
			_cartSpeed = math.max(targetSpeed, _cartSpeed - Tuning.Pump.Deceleration * clampedDt)
		end

		if canMove and _cartSpeed > 0.05 then
			local nextDist = _routeDist + _cartSpeed * clampedDt

			-- Триггер начала тоннеля (Blackout)
			local blackoutDist = getStopDistance(Layout.Stops.BlackoutStart)
			if not _blackoutActive and not _tunnelBreakerDone and nextDist >= blackoutDist then
				_blackoutActive = true
				setTunnelLightsEnabled(false)
				DialogueService.TriggerHint("RadioTower_Blackout", _participants, 15, true)
				broadcastState({
					Notice = "Свет в тоннеле погас! Фонарики включены!",
				})
			end

			-- Стоп у ворот тоннеля
			local gateDist = getStopDistance(Layout.Stops.TunnelGate)
			if _phase == "RideMain" and not _tunnelBreakerDone and nextDist >= gateDist then
				setCartAtDistance(gateDist)
				_cartSpeed = 0
				_phase = "WaitTunnelBreaker"
				setPromptEnabled(stage.Events.Tunnel.BreakerPanel, true)
				broadcastState({
					Notice = "Ворота тоннеля закрыты! Вставьте предохранитель в щиток у выхода!",
				})
				return
			end

			-- Выезд из тоннеля
			local exitDist = getStopDistance(Layout.Stops.TunnelExit)
			if _blackoutActive and nextDist >= exitDist then
				_blackoutActive = false
				setTunnelLightsEnabled(true)
				DialogueService.TriggerHint("RadioTower_TunnelExit", _participants, 15)
			end

			-- Стоп у стрелки
			local switchDist = getStopDistance(Layout.Stops.Switch)
			if _phase == "RideMain" and not _branchLocked and nextDist >= switchDist then
				setCartAtDistance(switchDist)
				_cartSpeed = 0
				_phase = "WaitSwitch"
				setPromptEnabled(stage.Events.Switch.SwitchLever, true)
				_switchTimer = Tuning.Switch.Countdown
				_segmentsCleared = math.max(_segmentsCleared, 1)
				DialogueService.TriggerHint("RadioTower_Switch", _participants, 15, true)
				broadcastState({
					Notice = "Стрелка! 12 сек на выбор: МОСТ (короче, засада) или ДАЧИ (длиннее, тише)!",
				})
				return
			end

			-- Стоп у завала
			local rubbleDist = getStopDistance(Layout.Stops.Rubble)
			local hasRubble = next(_rubbleLeft) ~= nil
			if _phase == "RideBranch" and hasRubble and nextDist >= rubbleDist then
				setCartAtDistance(rubbleDist)
				_cartSpeed = 0
				_phase = "WaitRubble"
				for _, piece in pairs(_rubbleLeft) do
					setPromptEnabled(piece, true)
				end
				_rubbleWaitSec = 0
				_segmentsCleared = math.max(_segmentsCleared, 2)
				DialogueService.TriggerHint("RadioTower_Rubble", _participants, 15, true)
				broadcastState({
					Notice = "Завал на путях! Разберите руками или выжгите ПОЛНЫМ (100%) ЭМП!",
				})
				return
			end

			-- Безбилетник на подъёме
			local stowDist = getStopDistance(Layout.Stops.Stowaway)
			if not _stowawaySpawned and nextDist >= stowDist then
				spawnStowaway()
			end

			-- Прибытие в док у Радиовышки (старт финала)
			local dockDist = getStopDistance(Layout.Stops.Dock)
			if nextDist >= dockDist then
				setCartAtDistance(dockDist)
				_cartSpeed = 0
				_phase = "FinalAntennas"
				for _, player in ipairs(_participants) do
					leavePump(player)
				end
				setPromptEnabled(_handles.Front, false)
				setPromptEnabled(_handles.Back, false)
				_segmentsCleared = 3
				for _, ant in ipairs(_antennas) do
					local pr = ant.Panel:FindFirstChildOfClass("ProximityPrompt")
					if pr ~= nil then
						pr.Enabled = true
					end
				end
				DialogueService.TriggerHint("RadioTower_Antennas", _participants, 15, true)
				broadcastState({
					Notice = "Плато вышки! Настройте все 3 антенны на частоту и удерживайте сигнал!",
				})
				return
			end

			setCartAtDistance(nextDist, clampedDt)
		elseif _pumpBeatImpulse > 0 then
			setCartAtDistance(_routeDist, clampedDt)
		end
	end)

	-- Основной 0.25с тик: предохранители, режиссёр волн, события, антенны, поражение
	_roundTrove:Add(task.spawn(function()
		local tickStep = 0.25
		local spawnAcc = 0
		local lastEmpForce = 0
		while _active do
			RoundClock.Wait(tickStep)
			if not _active then
				break
			end
			if Workspace:GetAttribute("Paused") == true then
				continue
			end

			-- Общим поражением и единственным возвратом в холл управляет
			-- ReviveService. Пока все лежат, сигнал и волны не продвигаются.
			if countAliveParticipants() == 0 then
				continue
			end
			local now = RoundClock.Now()
			_currentZone = detectZoneFromLocal(getLocalCartPos())

			-- Проверяем команду пульта Pult_ForceEmpReady
			local forceEmp = Workspace:GetAttribute("Pult_ForceEmpReady")
			if typeof(forceEmp) == "number" and forceEmp > lastEmpForce then
				lastEmpForce = forceEmp
				_empCharge = Tuning.Emp.MaxCharge
			end

			-- Расход предохранителей при движении
			if _cartSpeed > 0.5 and _cartFuses > 0 then
				_fuseBurnAccum += tickStep
				if _fuseBurnAccum >= Tuning.Fuse.SecondsPerFuse then
					_fuseBurnAccum = 0
					_cartFuses = math.max(0, _cartFuses - 1)
					if _cartFuses == 1 and not _fuseLowHinted then
						_fuseLowHinted = true
						DialogueService.TriggerHint("RadioTower_FuseLow", _participants, 25)
					elseif _cartFuses == 0 and not _fuseEmptyHinted then
						_fuseEmptyHinted = true
						DialogueService.TriggerHint("RadioTower_FuseEmpty", _participants, 25, true)
					end
				end
			end

			-- Авто-ресток будок
			for _, b in ipairs(_booths) do
				if b.Stock < b.MaxStock and b.RestockAt > 0 and now >= b.RestockAt then
					b.Stock = b.MaxStock
					b.RestockAt = 0
					setIndicator(b.Dispenser, Color3.fromRGB(53, 224, 255), true)
					local pr = b.Dispenser:FindFirstChildOfClass("ProximityPrompt")
					if pr ~= nil then
						pr.Enabled = true
					end
				end
			end

			-- Лёгкий пассивный заряд ЭМП
			if
				_wireCutSocket == nil
				and now >= _empOverheatUntil
				and _empCharge < Tuning.Emp.MaxCharge
			then
				local wasFull = _empCharge >= 99.5
				_empCharge = math.min(
					Tuning.Emp.MaxCharge,
					_empCharge + Tuning.Emp.PassiveChargePerSec * tickStep
				)
				if not wasFull and _empCharge >= 99.5 and not _empFullHinted then
					_empFullHinted = true
					DialogueService.TriggerHint("RadioTower_Emp", _participants, 35)
				end
			end
			updateCartVisuals()

			-- Подсказка при простое дрезины
			if _phase == "RideMain" or _phase == "RideBranch" or _phase == "RideClimb" then
				if _cartSpeed < 0.3 and now >= _empOverheatUntil then
					_idleCartSec += tickStep
					if _idleCartSec >= Tuning.Pump.IdleHintAfter then
						_idleCartSec = 0
						DialogueService.TriggerHint("RadioTower_Push", _participants, 40)
					end
				else
					_idleCartSec = 0
				end
			end

			-- Открытие ворот тоннеля (8с)
			if _phase == "OpenTunnelGate" then
				_tunnelGateTimer = math.max(0, _tunnelGateTimer - tickStep)
				if _tunnelGate ~= nil and _tunnelGateOrigCF ~= nil then
					local frac = 1 - (_tunnelGateTimer / math.max(1, Tuning.Tunnel.GateOpenTime))
					_tunnelGate.CFrame = _tunnelGateOrigCF + Vector3.new(0, frac * 16, 0)
				end
				if _tunnelGateTimer <= 0 then
					if _tunnelGate ~= nil then
						_tunnelGate.CanCollide = false
					end
					_phase = "RideMain"
					broadcastState({
						Notice = "Ворота тоннеля открыты! Качайте на выезд!",
					})
				end
			end

			-- Таймер выбора стрелки (12с)
			if _phase == "WaitSwitch" then
				_switchTimer = math.max(0, _switchTimer - tickStep)
				if _switchTimer <= 0 then
					_branchLocked = true
					setPromptEnabled(stage.Events.Switch.SwitchLever, false)
					local curDist = _routeDist
					rebuildRouteTables(_chosenBranch)
					setCartAtDistance(curDist)
					_phase = "RideBranch"
					if not _switchTouched then
						DialogueService.TriggerHint("RadioTower_SwitchTimeout", _participants, 15)
					end
					broadcastState({
						Notice = if _chosenBranch == "Short"
							then "Поехали на МОСТ! Осторожно — засада из оврага!"
							else "Поехали через ДАЧИ! Ищите лишние предохранители в будке!",
					})
				end
			end

			-- Эскалация на завале через 30с
			if _phase == "WaitRubble" then
				_rubbleWaitSec += tickStep
			end

			-- Атаки безбилетника на крыше
			if _stowawayModel ~= nil and _stowawayModel.Parent ~= nil then
				if now - _lastStowawaySwipe >= Tuning.Stowaway.SwipeInterval then
					_lastStowawaySwipe = now
					local cartPos = getCartPos()
					for _, p in ipairs(_participants) do
						local char = p.Character
						local root = if char ~= nil
							then char:FindFirstChild("HumanoidRootPart")
							else nil
						local hum = if char ~= nil
							then char:FindFirstChildOfClass("Humanoid")
							else nil
						if
							root ~= nil
							and root:IsA("BasePart")
							and hum ~= nil
							and not ReviveService.IsDowned(p)
							and not ReviveService.IsImmune(p)
							and hum.Health > 0
							and (root.Position - cartPos).Magnitude <= 10
						then
							if hum.Health - Tuning.Stowaway.SwipeDamage <= 1 then
								ReviveService.DownPlayer(p)
							else
								hum:TakeDamage(Tuning.Stowaway.SwipeDamage)
							end
							break
						end
					end
				end
			end

			-- Финал: обработка 3 антенн и рост сигнала
			if _phase == "FinalAntennas" then
				local alivePlayers = math.max(1, countAliveParticipants())
				local holdDur = Tuning.Final.HoldSeconds[math.min(3, alivePlayers)] or 12
				local tunedCount = 0

				for _, ant in ipairs(_antennas) do
					if ant.ActiveTuner ~= nil then
						local p = ant.ActiveTuner
						local char = p.Character
						local root = if char ~= nil
							then char:FindFirstChild("HumanoidRootPart")
							else nil
						if
							p.Parent == nil
							or ReviveService.IsDowned(p)
							or root == nil
							or not root:IsA("BasePart")
							or (root.Position - ant.Panel.Position).Magnitude > 16
						then
							leaveAntenna(p)
						else
							local targetFreq = getAntennaTargetFreq(ant, now)
							if
								math.abs(ant.TunerFreq - targetFreq)
								<= Tuning.Final.BandWidth * 0.5
							then
								ant.TuneProgress = math.min(
									1,
									ant.TuneProgress + tickStep / Tuning.Final.TuneFillTime
								)
								if ant.TuneProgress >= 1 then
									if now >= ant.TunedUntil then
										recoverSolo(p, Tuning.Solo.HealthPerTune)
									end
									ant.TunedUntil = now + holdDur
									leaveAntenna(p)
									broadcastState({
										Notice = "Антенна «"
											.. ant.Title
											.. "» поймала волну!",
									})
								end
							else
								ant.TuneProgress = math.max(
									0,
									ant.TuneProgress - Tuning.Final.TuneDrainPerSec * tickStep
								)
							end
						end
					elseif now >= ant.TunedUntil and ant.TuneProgress >= 1 then
						ant.TuneProgress = Tuning.Final.RetuneStart
						DialogueService.TriggerHint("RadioTower_AntennaLost", _participants, 15)
					end

					local isTuned = now < ant.TunedUntil
					if isTuned then
						tunedCount += 1
					end
					if ant.Lamp ~= nil then
						setIndicator(
							ant.Lamp,
							if isTuned then Color3.fromRGB(90, 255, 140) else ant.Color,
							true
						)
					end
				end

				-- Сигнал растёт при всех 3 настроенных антеннах (в соло также плавно при 2/3, чтобы не было софтлока)
				local chargeMul = 0
				if tunedCount >= 3 then
					chargeMul = 1.0
				elseif alivePlayers == 1 and tunedCount == 2 then
					chargeMul = 0.45
				end
				if chargeMul > 0 then
					_signalProgress = math.min(
						100,
						_signalProgress + (100 / Tuning.Final.SignalSeconds) * chargeMul * tickStep
					)
					if _signalProgress >= 50 and not _signal50Hinted then
						_signal50Hinted = true
						DialogueService.TriggerHint("RadioTower_Signal50", _participants, 20)
					elseif _signalProgress >= 90 and not _signal90Hinted then
						_signal90Hinted = true
						DialogueService.TriggerHint("RadioTower_Signal90", _participants, 20)
					elseif _signalProgress >= 100 then
						finishRound(
							true,
							"Сигнал Радиовышки пробит на 100%!"
						)
						break
					end
				end
			end

			-- Режиссёр волн: расчёт давления 0..3 с передышками и стингером
			local desiredPressure = 1
			if _currentZone == "Depot" then
				desiredPressure = 0
			elseif _phase == "FinalAntennas" then
				local frac = _signalProgress / 100
				for _, rule in ipairs(Tuning.Final.PressureBySignal) do
					if frac < rule.Below then
						desiredPressure = rule.Pressure
						break
					end
				end
			elseif
				_phase == "OpenTunnelGate"
				or _currentZone == "Bridge"
				or (_phase == "WaitRubble" and _rubbleWaitSec >= Tuning.Rubble.EscalateAfter)
			then
				desiredPressure = 3
			elseif
				_currentZone == "Tunnel"
				or _currentZone == "Climb"
				or _phase == "WaitRubble"
			then
				desiredPressure = 2
			elseif _currentZone == "Dachas" then
				desiredPressure = 1
			end

			-- Ограничение пика + передышки (кроме финала)
			if _phase ~= "FinalAntennas" then
				if now < _reliefUntil then
					desiredPressure = math.min(desiredPressure, 1)
				elseif
					_pressure == 3
					and (now - _pressureChangedAt) >= Tuning.Director.PeakMaxDuration
				then
					_reliefUntil = now + Tuning.Director.ReliefAfter3
					desiredPressure = 1
				end
			end

			if desiredPressure ~= _pressure then
				if desiredPressure == 3 and _pressure < 3 and not _stingerActive then
					_stingerActive = true
					broadcastState({ Kind = "StingerLead" })
					RoundLifecycle.Delay(Tuning.Director.StingerLead, function()
						_stingerActive = false
						if _active then
							_pressure = 3
							_pressureChangedAt = RoundClock.Now()
						end
					end)
				elseif not _stingerActive then
					local wasZero = _pressure == 0
					_pressure = desiredPressure
					_pressureChangedAt = now
					-- Как только выехали из Депо, первая волна появляется быстро (через ~1.2с)
					if wasZero and _pressure >= 1 then
						local nextSpec = Tuning.Director.Levels[_pressure]
						if nextSpec ~= nil and nextSpec.Interval < 1000 then
							spawnAcc = math.max(spawnAcc, nextSpec.Interval - 1.2)
						end
					end
				end
			end

			-- Спавн орды по уровню давления и Bal_Pressure
			local lvlSpec = Tuning.Director.Levels[_pressure]
			if lvlSpec ~= nil and lvlSpec.Interval < 1000 and not _stingerActive then
				local pAttr = Workspace:GetAttribute("Bal_Pressure")
				local pScale = if typeof(pAttr) == "number"
					then math.clamp(pAttr, 0.5, 1.6)
					else 1.0
				spawnAcc += tickStep
				if spawnAcc >= (lvlSpec.Interval / pScale) then
					spawnAcc = 0
					local grpCount = math.random(lvlSpec.Group[1], lvlSpec.Group[2])
					spawnDirectorWave(grpCount, nil)
				end
			end

			broadcastState(nil)
		end
	end))

	return true, nil
end

function RadioTowerMinigameService.Abort()
	finishRound(false, "Сопровождение к Радиовышке прервано")
end

function RadioTowerMinigameService.ForceComplete()
	if _active then
		finishRound(
			true,
			"Радиовышка засчитана начальником смены!"
		)
	end
end

function RadioTowerMinigameService.Init()
	if _initialized then
		return
	end
	_initialized = true
	Workspace:SetAttribute("RadioTowerMinigameActive", false)
end

function RadioTowerMinigameService.Start()
	local ServerScriptService = game:GetService("ServerScriptService")
	local bridge = ServerScriptService:FindFirstChild("_RadioTowerRoundBridge")
	if bridge == nil or not bridge:IsA("BindableFunction") then
		local bf = Instance.new("BindableFunction")
		bf.Name = "_RadioTowerRoundBridge"
		bf.Parent = ServerScriptService
		_serviceTrove:Add(bf)
		bridge = bf
	end
	(bridge :: BindableFunction).OnInvoke = function(action: string, arg1: any)
		if action == "Start" then
			return RadioTowerMinigameService.StartRound(arg1)
		elseif action == "Abort" then
			RadioTowerMinigameService.Abort()
			return true
		end
		return false
	end

	local rtActionEvt = RemoteNames.GetEvent(RemoteNames.Events.RadioTowerAction)
	if rtActionEvt ~= nil then
		_serviceTrove:Connect(rtActionEvt.OnServerEvent, handleMinigameAction)
	end

	local actEvt = RemoteNames.GetEvent(RemoteNames.Events.MinigameAction)
	if actEvt ~= nil then
		_serviceTrove:Connect(actEvt.OnServerEvent, handleMinigameAction)
	end

	-- Автоматически убеждаемся, что новая карта RadioTowerStage построена
	task.defer(function()
		RadioTowerGreybox.EnsureBuilt()
	end)

	_serviceTrove:Connect(ReviveService.AllPlayersDowned, function()
		if _active then
			finishRound(
				false,
				"Вся команда пала на пути к Радиовышке!",
				true
			)
		end
	end)

	_serviceTrove:Connect(Players.PlayerRemoving, function(player: Player)
		leavePump(player)
		leaveAntenna(player)
		_lastPumpBeatIdx[player] = nil
		if _carryingFuse[player] then
			setCarryingFuse(player, false)
		end
		_carryingFuse[player] = nil
		player:SetAttribute("InRadioTowerMinigame", false)
		if not _active then
			return
		end
		for idx, p in ipairs(_participants) do
			if p == player then
				table.remove(_participants, idx)
				break
			end
		end
		if #_participants == 0 then
			finishRound(false, "Все участники покинули миссию")
		end
	end)
end

function RadioTowerMinigameService.Destroy()
	RadioTowerMinigameService.Abort()
	_serviceTrove:Clean()
end

return RadioTowerMinigameService
