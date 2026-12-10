--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local MinigameConfig = require(ReplicatedStorage.Shared.Config.MinigameConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Trove = require(ReplicatedStorage.Packages.Trove)

local DialogueService = require(script.Parent.DialogueService)
local EconomyService = require(script.Parent.EconomyService)
local GameStateService = require(script.Parent.GameStateService)
local RadioTowerHordeService = require(script.Parent.RadioTowerHordeService)
local ReviveService = require(script.Parent.ReviveService)

export type RadioPhase =
	"PushToStation1"
	| "WaitStation1"
	| "HoldStation1"
	| "PushToStation2"
	| "WaitStation2"
	| "HoldStation2"
	| "PushToTower"
	| "ChargeTower"

local RadioTowerMinigameService = {}

local RT_CFG = MinigameConfig.RadioTower

local _serviceTrove = Trove.new()
local _roundTrove: any = nil
local _initialized = false

local _active = false
local _phase: RadioPhase = "PushToStation1"
local _participants: { Player } = {}

local _cartModel: Model? = nil
local _cartBaseCFrame: CFrame? = nil
local _cartCurrentX = RT_CFG.StartX
local _cartPartOffsets: { { Part: BasePart, Offset: CFrame } } = {}
local _pushRing: BasePart? = nil
local _empEmitter: BasePart? = nil
local _empPrompt: ProximityPrompt? = nil

local _station1LeverPrompt: ProximityPrompt? = nil
local _station2LeverPrompt: ProximityPrompt? = nil
local _station1GateOrig: CFrame? = nil
local _station2GateOrig: CFrame? = nil

local _towerBeaconCore: BasePart? = nil
local _dockGlow: BasePart? = nil

local _empCharge = 100
local _towerCharge = 0
local _stationHoldRemaining = 0
local _pushersCount = 0
local _stationCleared = { [1] = false, [2] = false }
local _segmentsCleared = 0
local _hordeSpawns: { BasePart } = {}

local function getArena(): Instance?
	local map = Workspace:FindFirstChild("Map")
	if map == nil then
		return nil
	end
	return map:FindFirstChild("RadioTowerArena")
end

local function isParticipant(player: Player): boolean
	for _, p in ipairs(_participants) do
		if p == player then
			return true
		end
	end
	return false
end

local function getCartPosition(): Vector3
	if _cartModel ~= nil and _cartModel.PrimaryPart ~= nil then
		return _cartModel.PrimaryPart.Position
	end
	return Vector3.new(_cartCurrentX, 8, 0)
end

local function setCartX(newX: number)
	_cartCurrentX = newX
	local baseCf = _cartBaseCFrame
	if baseCf == nil then
		return
	end
	local deltaX = newX - RT_CFG.StartX
	local targetOrigin = baseCf + Vector3.new(deltaX, 0, 0)
	for _, entry in ipairs(_cartPartOffsets) do
		if entry.Part.Parent ~= nil then
			entry.Part.CFrame = targetOrigin * entry.Offset
		end
	end
end

local function countPushersNearCart(): (number, { Player })
	local cartPos = getCartPosition()
	local near: { Player } = {}
	for _, player in ipairs(_participants) do
		if player.Parent ~= nil and not ReviveService.IsDowned(player) then
			local char = player.Character
			local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
			if root ~= nil and root:IsA("BasePart") then
				local dx = root.Position.X - cartPos.X
				local dz = root.Position.Z - cartPos.Z
				if math.sqrt(dx * dx + dz * dz) <= RT_CFG.PushRadius then
					table.insert(near, player)
				end
			end
		end
	end
	return #near, near
end

local function updatePushRingVisual(pushers: number)
	if _pushRing == nil then
		return
	end
	if _phase == "ChargeTower" then
		_pushRing.Color = Color3.fromRGB(85, 225, 255)
		_pushRing.Transparency = 0.78
	elseif pushers > 0 then
		_pushRing.Color = Color3.fromRGB(68, 225, 130)
		_pushRing.Transparency = 0.65
	else
		_pushRing.Color = Color3.fromRGB(220, 75, 65)
		_pushRing.Transparency = 0.72
	end
end

local function updateEmpVisuals(charge: number)
	local frac = math.clamp(charge / 100, 0, 1)
	local ready = charge >= 100
	if _empEmitter ~= nil then
		_empEmitter.Transparency = 1
		local light = _empEmitter:FindFirstChildOfClass("PointLight")
		if light ~= nil then
			light.Brightness = if ready then 3.2 else 0.5 + frac * 1.9
			light.Range = if ready then 26 else 12 + frac * 8
		end
		local sparks = _empEmitter:FindFirstChild("CoilSparks", true)
		if sparks ~= nil and sparks:IsA("ParticleEmitter") then
			sparks.Enabled = charge >= 15
			sparks.Rate = if ready then 26 else math.floor(4 + frac * 10)
		end
		for idx = 1, 3 do
			local arc = _empEmitter:FindFirstChild("TeslaArc_" .. idx)
			if arc ~= nil and arc:IsA("Beam") then
				arc.Enabled = charge >= 25
				arc.Width0 = if ready then 0.24 else 0.12
				arc.Width1 = if ready then 0.44 else 0.22
			end
		end
	end
	if _empPrompt ~= nil then
		_empPrompt.Enabled = ready
		_empPrompt.ActionText = if ready
			then "Разряд ЭМП (ГОТОВ!)"
			else string.format("Заряд ЭМП: %d%%", math.floor(charge))
	end
end

local function updateStationVisuals(arena: Instance, stIdx: number, opened: boolean)
	local stations = arena:FindFirstChild("Stations")
	local st = if stations ~= nil then stations:FindFirstChild("Station_" .. stIdx) else nil
	if st == nil then
		return
	end
	local gate = st:FindFirstChild("TrackGate")
	local lamp = st:FindFirstChild("SemaphoreLamp")
	local orig = if stIdx == 1 then _station1GateOrig else _station2GateOrig
	if gate ~= nil and gate:IsA("BasePart") and orig ~= nil then
		gate.CFrame = if opened then orig * CFrame.new(0, 15.5, 0) else orig
	end
	if lamp ~= nil and lamp:IsA("BasePart") then
		lamp.Color = if opened then Color3.fromRGB(68, 225, 120) else Color3.fromRGB(220, 45, 40)
		local pl = lamp:FindFirstChildOfClass("PointLight")
		if pl ~= nil then
			pl.Color = lamp.Color
		end
	end
end

local function updateTowerVisuals(pct: number)
	if _towerBeaconCore ~= nil then
		local t = math.clamp(pct / 100, 0, 1)
		local color = if t >= 0.99
			then Color3.fromRGB(95, 245, 255)
			elseif t >= 0.45 then Color3.fromRGB(245, 195, 65)
			else Color3.fromRGB(220, 50, 45)
		_towerBeaconCore.Color = color
		local pl = _towerBeaconCore:FindFirstChildOfClass("PointLight")
		if pl ~= nil then
			pl.Color = color
			pl.Brightness = 2.0 + t * 3.5
		end
	end
	if _dockGlow ~= nil then
		_dockGlow.Color = if _phase == "ChargeTower"
			then Color3.fromRGB(85, 235, 255)
			else Color3.fromRGB(235, 160, 45)
	end
end

local function computeRouteProgress(): number
	local span = RT_CFG.TowerDockX - RT_CFG.StartX
	if span <= 1 then
		return 100
	end
	return math.clamp(((_cartCurrentX - RT_CFG.StartX) / span) * 100, 0, 100)
end

local function buildStatePayload(extra: { [string]: any }?): { [string]: any }
	local payload: { [string]: any } = {
		Active = _active,
		Phase = _phase,
		RouteProgress = math.floor(computeRouteProgress() + 0.5),
		TowerCharge = math.floor(_towerCharge + 0.5),
		EmpCharge = math.floor(_empCharge + 0.5),
		StationHoldRemaining = math.ceil(_stationHoldRemaining),
		PushersCount = _pushersCount,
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
	local cartPos = getCartPosition()
	local base = buildStatePayload(extra)
	for _, player in ipairs(_participants) do
		if player.Parent ~= nil then
			local perPlayer = table.clone(base)
			local char = player.Character
			local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
			local nearEmp = root ~= nil
				and root:IsA("BasePart")
				and (root.Position - cartPos).Magnitude <= RT_CFG.EmpInteractRadius
			perPlayer.NearEmp = nearEmp
			evt:FireClient(player, perPlayer)
		end
	end
end

local function spawnWaveAround(centerX: number, count: number)
	if #_hordeSpawns == 0 then
		return
	end
	-- Ищем точки спавна, которые немного впереди или с флангов относительно текущего X поезда
	local sorted = table.clone(_hordeSpawns)
	table.sort(sorted, function(a: BasePart, b: BasePart): boolean
		local da = math.abs(a.Position.X - (centerX + 35))
		local db = math.abs(b.Position.X - (centerX + 35))
		return da < db
	end)
	local pool = math.min(6, #sorted)
	for _ = 1, count do
		if RadioTowerHordeService.GetAliveCount() >= RT_CFG.MaxHordeAlive then
			break
		end
		local sp = sorted[math.random(1, pool)]
		local jitter = Vector3.new(math.random(-6, 6), 0, math.random(-5, 5))
		RadioTowerHordeService.SpawnWaveMember(sp.Position + jitter)
	end
end

local function finishRound(success: boolean, reason: string, skipTeleport: boolean?)
	if not _active then
		return
	end
	_active = false
	Workspace:SetAttribute("RadioTowerMinigameActive", false)

	RadioTowerHordeService.Deactivate()

	local arena = getArena()
	if arena ~= nil then
		updateStationVisuals(arena, 1, false)
		updateStationVisuals(arena, 2, false)
	end
	setCartX(RT_CFG.StartX)
	updateTowerVisuals(0)
	updateEmpVisuals(100)

	if success then
		GameStateService.MarkStageCompleted(3)
	end

	local lossTotal = RT_CFG.LossBaseTokens + _segmentsCleared * RT_CFG.LossSegmentTokens

	local hubSpawns: { BasePart } = {}
	local spawnsFolder = Workspace:FindFirstChild("Spawns")
	if spawnsFolder ~= nil then
		for _, child in ipairs(spawnsFolder:GetChildren()) do
			if child:IsA("SpawnLocation") and child.Enabled then
				table.insert(hubSpawns, child)
			end
		end
	end

	for idx, player in ipairs(_participants) do
		if player.Parent ~= nil then
			player:SetAttribute("InRadioTowerMinigame", false)
			if success then
				EconomyService.AddTokens(player, RT_CFG.RewardTokens)
			else
				EconomyService.AddTokens(player, lossTotal)
			end
			if skipTeleport ~= true then
				local char = player.Character
				if char ~= nil then
					if #hubSpawns > 0 then
						local sp = hubSpawns[((idx - 1) % #hubSpawns) + 1]
						char:PivotTo(sp.CFrame + Vector3.new(0, 3, 0))
					else
						char:PivotTo(CFrame.new(Vector3.new((idx - 2) * 3, 9.5, 0)))
					end
				end
			end
		end
	end

	local finalMsg = if success
		then string.format(
			"%s Получено +%d тал.! Купите «Код ворот гаража» в Киоске!",
			reason,
			RT_CFG.RewardTokens
		)
		else string.format("%s (+%d тал.)", reason, lossTotal)

	local finishedParticipants = table.clone(_participants)
	broadcastState({
		Active = false,
		Result = if success then "Victory" else "Defeat",
		Notice = finalMsg,
	})
	if success then
		DialogueService.TriggerVictoryQuip("RadioTower", finishedParticipants)
	else
		DialogueService.TriggerDefeatTaunt("RadioTower", finishedParticipants)
	end

	table.clear(_participants)
	table.clear(_cartPartOffsets)
	table.clear(_hordeSpawns)
	_cartModel = nil
	_cartBaseCFrame = nil
	_pushRing = nil
	_empEmitter = nil
	_empPrompt = nil
	_station1LeverPrompt = nil
	_station2LeverPrompt = nil
	_towerBeaconCore = nil
	_dockGlow = nil

	if _roundTrove ~= nil then
		_roundTrove:Clean()
		_roundTrove = nil
	end
end

local function triggerEmpDischarge(player: Player)
	if not _active or not isParticipant(player) or ReviveService.IsDowned(player) then
		return
	end
	if _empCharge < 99.5 then
		return
	end
	local char = player.Character
	local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
	local cartPos = getCartPosition()
	if
		root == nil
		or not root:IsA("BasePart")
		or (root.Position - cartPos).Magnitude > RT_CFG.EmpInteractRadius + 2
	then
		return
	end

	_empCharge = 0
	updateEmpVisuals(0)

	local emitterPos = if _empEmitter ~= nil
		then _empEmitter.Position
		else cartPos + Vector3.new(0, 6, 0)
	local hitTargets = RadioTowerHordeService.StunInRange(
		cartPos,
		RT_CFG.EmpRadius,
		RT_CFG.EmpStunSeconds,
		RT_CFG.EmpPushSpeed
	)

	broadcastState({
		Kind = "EmpBlast",
		Origin = emitterPos,
		GroundCenter = Vector3.new(cartPos.X, 6.2, cartPos.Z),
		Radius = RT_CFG.EmpRadius,
		HitTargets = hitTargets,
		Notice = string.format(
			"%s запустил ЭМП-разряд! Оглушено целей: %d",
			player.DisplayName,
			#hitTargets
		),
	})
end

function RadioTowerMinigameService.IsActive(): boolean
	return _active
end

function RadioTowerMinigameService.StartRound(initiator: Player?): (boolean, string?)
	if _active then
		return false, "Эскорт генератора к Радиовышке уже идёт"
	end
	if Workspace:GetAttribute("WarehouseMinigameActive") == true then
		return false, "Сначала завершите смену на складе"
	end
	if Workspace:GetAttribute("CabinMinigameActive") == true then
		return false, "Сначала завершите оборону дома"
	end
	if Workspace:GetAttribute("ArchiveMinigameActive") == true then
		return false, "Сначала завершите поиск в Архиве"
	end
	if initiator ~= nil and Workspace:GetAttribute("RadioTowerUnlocked") ~= true then
		return false, "Сначала введи 4-значный код из Архива!"
	end

	local arena = getArena()
	if arena == nil then
		return false, "Локация RadioTowerArena не найдена в Workspace.Map"
	end

	local spawnsFolder = arena:FindFirstChild("PlayerSpawns")
	local hordeFolder = arena:FindFirstChild("MonsterSpawns")
	local interFolder = arena:FindFirstChild("Interactables")
	local stationsFolder = arena:FindFirstChild("Stations")
	local supplyFolder = arena:FindFirstChild("SupplyTerminals")
	if spawnsFolder == nil or hordeFolder == nil or interFolder == nil or stationsFolder == nil then
		return false, "В RadioTowerArena не хватает папок сцены"
	end

	local cart = interFolder:FindFirstChild("RailCart")
	if cart == nil or not cart:IsA("Model") or cart.PrimaryPart == nil then
		return false, "В RadioTowerArena.Interactables не найден RailCart"
	end

	local playersList: { Player } = {}
	for _, p in ipairs(Players:GetPlayers()) do
		if
			p:GetAttribute("IsSpectatorHost") ~= true
			and not ReviveService.IsDowned(p)
			and p.Character ~= nil
		then
			table.insert(playersList, p)
		end
	end
	if #playersList == 0 then
		return false, "Нет активных игроков"
	end

	if _roundTrove ~= nil then
		_roundTrove:Clean()
	end
	_roundTrove = Trove.new()

	_active = true
	Workspace:SetAttribute("RadioTowerMinigameActive", true)
	_participants = playersList
	_phase = "PushToStation1"
	_empCharge = 100
	_towerCharge = 0
	_stationHoldRemaining = 0
	_pushersCount = 0
	_segmentsCleared = 0
	_stationCleared[1] = false
	_stationCleared[2] = false

	-- Собираем спавны и офсеты тележки (для плавного сдвига включая любую Tripo-модель внутри)
	local spawns: { BasePart } = {}
	for _, c in ipairs(spawnsFolder:GetChildren()) do
		if c:IsA("BasePart") then
			table.insert(spawns, c)
		end
	end
	table.sort(spawns, function(a, b)
		return a.Name < b.Name
	end)

	table.clear(_hordeSpawns)
	for _, c in ipairs(hordeFolder:GetChildren()) do
		if c:IsA("BasePart") then
			table.insert(_hordeSpawns, c)
		end
	end

	_cartModel = cart
	local baseCf = cart.PrimaryPart.CFrame
	_cartBaseCFrame = baseCf
	table.clear(_cartPartOffsets)
	for _, desc in ipairs(cart:GetDescendants()) do
		if desc:IsA("BasePart") then
			table.insert(_cartPartOffsets, {
				Part = desc,
				Offset = baseCf:ToObjectSpace(desc.CFrame),
			})
		end
	end
	setCartX(RT_CFG.StartX)

	local ring = cart:FindFirstChild("PushZoneRing")
	_pushRing = if ring ~= nil and ring:IsA("BasePart") then ring else nil
	local emp = cart:FindFirstChild("EmpEmitter")
	_empEmitter = if emp ~= nil and emp:IsA("BasePart") then emp else nil
	if _empEmitter ~= nil then
		local ePrompt = Instance.new("ProximityPrompt")
		ePrompt.Name = "RadioTowerEmpPrompt"
		ePrompt.ActionText = "Разряд ЭМП (ГОТОВ!)"
		ePrompt.ObjectText = "Генератор"
		ePrompt.HoldDuration = 0
		ePrompt.MaxActivationDistance = 12
		ePrompt.ClickablePrompt = true
		ePrompt.RequiresLineOfSight = false
		ePrompt.Parent = _empEmitter
		_roundTrove:Add(ePrompt)
		_empPrompt = ePrompt

		_roundTrove:Connect(ePrompt.Triggered, triggerEmpDischarge)
	end
	updateEmpVisuals(100)

	-- Подключаем рубильники и магазины снабжения на Станции 1 и 2
	for stIdx = 1, 2 do
		local st = stationsFolder:FindFirstChild("Station_" .. stIdx)
		if st ~= nil then
			local gate = st:FindFirstChild("TrackGate")
			if gate ~= nil and gate:IsA("BasePart") then
				if stIdx == 1 then
					_station1GateOrig = gate.CFrame
				else
					_station2GateOrig = gate.CFrame
				end
			end
			updateStationVisuals(arena, stIdx, false)

			local lever = st:FindFirstChild("SemaphoreLever")
			if lever ~= nil and lever:IsA("BasePart") then
				local lPrompt = Instance.new("ProximityPrompt")
				lPrompt.Name = "StationLeverPrompt_" .. stIdx
				lPrompt.ActionText = string.format("Открыть семафор #%d", stIdx)
				lPrompt.ObjectText = "Станция №" .. stIdx
				lPrompt.HoldDuration = 0.75
				lPrompt.MaxActivationDistance = 11
				lPrompt.ClickablePrompt = true
				lPrompt.RequiresLineOfSight = false
				lPrompt.Enabled = false
				lPrompt.Parent = lever
				_roundTrove:Add(lPrompt)

				if stIdx == 1 then
					_station1LeverPrompt = lPrompt
				else
					_station2LeverPrompt = lPrompt
				end

				_roundTrove:Connect(lPrompt.Triggered, function(player: Player)
					if
						not _active
						or not isParticipant(player)
						or ReviveService.IsDowned(player)
					then
						return
					end
					if stIdx == 1 and _phase == "WaitStation1" then
						lPrompt.Enabled = false
						_phase = "HoldStation1"
						_stationHoldRemaining = RT_CFG.StationHoldSeconds
						spawnWaveAround(RT_CFG.Station1X + 35, 3)
						broadcastState({
							Notice = string.format(
								"%s нажал рычаг Станции №1! Держитесь %d сек, пока ворота открываются!",
								player.DisplayName,
								RT_CFG.StationHoldSeconds
							),
						})
						DialogueService.TriggerHint("RadioTower_Lever", _participants, 10, true)
					elseif stIdx == 2 and _phase == "WaitStation2" then
						lPrompt.Enabled = false
						_phase = "HoldStation2"
						_stationHoldRemaining = RT_CFG.StationHoldSeconds
						spawnWaveAround(RT_CFG.Station2X + 35, 3)
						broadcastState({
							Notice = string.format(
								"%s нажал рычаг Станции №2! Держитесь %d сек, пока ворота открываются!",
								player.DisplayName,
								RT_CFG.StationHoldSeconds
							),
						})
						DialogueService.TriggerHint("RadioTower_Lever", _participants, 10, true)
					end
				end)
			end
		end
	end

	if supplyFolder ~= nil then
		for _, child in ipairs(supplyFolder:GetChildren()) do
			local target: BasePart? = if child:IsA("BasePart")
				then child
				elseif child:IsA("Model") then child.PrimaryPart or child:FindFirstChildWhichIsA(
					"BasePart"
				)
				else nil
			if target ~= nil then
				local sPrompt = Instance.new("ProximityPrompt")
				sPrompt.Name = "StationShopPrompt"
				sPrompt.ActionText = "Открыть снабжение"
				sPrompt.ObjectText = "Терминал станции"
				sPrompt.HoldDuration = 0
				sPrompt.MaxActivationDistance = 11
				sPrompt.ClickablePrompt = true
				sPrompt.RequiresLineOfSight = false
				sPrompt.Parent = target
				_roundTrove:Add(sPrompt)
			end
		end
	end

	local towerStruct = interFolder:FindFirstChild("RadioTowerStructure")
	if towerStruct ~= nil then
		local core = towerStruct:FindFirstChild("TowerBeaconCore", true)
		_towerBeaconCore = if core ~= nil and core:IsA("BasePart") then core else nil
		local dock = towerStruct:FindFirstChild("DockStatusGlow", true)
		_dockGlow = if dock ~= nil and dock:IsA("BasePart") then dock else nil
	end
	updateTowerVisuals(0)

	-- Переносим команду на стартовое депо
	for idx, player in ipairs(playersList) do
		player:SetAttribute("InRadioTowerMinigame", true)
		if #spawns > 0 and player.Character ~= nil then
			local sp = spawns[((idx - 1) % #spawns) + 1]
			player.Character:PivotTo(sp.CFrame + Vector3.new(0, 3, 0))
		end
	end

	RadioTowerHordeService.Activate(function(player: Player): boolean
		return isParticipant(player)
	end)
	spawnWaveAround(RT_CFG.StartX + 75, 2)

	broadcastState({
		Notice = "Зомби-трейн! Сопровождайте генератор к Радиовышке!",
	})

	-- Плавный цикл движения поезда (Heartbeat)
	_roundTrove:Connect(RunService.Heartbeat, function(dt: number)
		if not _active or Workspace:GetAttribute("Paused") == true then
			return
		end
		local clampedDt = math.min(dt, 0.1)
		local pCount = countPushersNearCart()
		_pushersCount = pCount
		updatePushRingVisual(pCount)

		if _phase == "PushToStation1" or _phase == "PushToStation2" or _phase == "PushToTower" then
			if pCount > 0 then
				local mult = RT_CFG.SpeedMultipliersByPushers[math.clamp(pCount, 1, 4)] or 1.0
				local balCart = Workspace:GetAttribute("Bal_S4_CartSpeed")
				local cartMult = if typeof(balCart) == "number" then balCart else 1.0
				local nextX = _cartCurrentX + RT_CFG.BasePushSpeed * mult * cartMult * clampedDt

				if _phase == "PushToStation1" and nextX >= RT_CFG.Station1X then
					setCartX(RT_CFG.Station1X)
					_phase = "WaitStation1"
					if _station1LeverPrompt ~= nil then
						_station1LeverPrompt.Enabled = true
					end
					spawnWaveAround(RT_CFG.Station1X, 3)
					broadcastState({
						Notice = "Станция №1! Пополните припасы и переключите семафор!",
					})
				elseif _phase == "PushToStation2" and nextX >= RT_CFG.Station2X then
					setCartX(RT_CFG.Station2X)
					_phase = "WaitStation2"
					if _station2LeverPrompt ~= nil then
						_station2LeverPrompt.Enabled = true
					end
					spawnWaveAround(RT_CFG.Station2X, 3)
					broadcastState({
						Notice = "Станция №2! Докупите петарды и откройте семафор к вышке!",
					})
				elseif _phase == "PushToTower" and nextX >= RT_CFG.TowerDockX then
					setCartX(RT_CFG.TowerDockX)
					_phase = "ChargeTower"
					_segmentsCleared = 3
					spawnWaveAround(RT_CFG.TowerDockX, 4)
					broadcastState({
						Notice = "Генератор подключён к Радиовышке! Защищайте её до 100% заряда!",
					})
				else
					setCartX(nextX)
				end
			end
		end
	end)

	-- Цикл зарядки ЭМП, зарядки Вышки, спавна волн и синхронизации HUD
	local spawnAcc = 0
	local idlePushSec = 0
	local lastEmpForce = 0
	_roundTrove:Add(task.spawn(function()
		local tickStep = 0.25
		while _active do
			task.wait(tickStep)
			if not _active then
				break
			end
			if Workspace:GetAttribute("Paused") == true then
				continue
			end

			local forceEmp = Workspace:GetAttribute("Pult_ForceEmpReady")
			if typeof(forceEmp) == "number" and forceEmp > lastEmpForce then
				lastEmpForce = forceEmp
				_empCharge = 100
				updateEmpVisuals(_empCharge)
			end

			local empCdAttr = Workspace:GetAttribute("Bal_S4_EmpCooldown")
			local empCd = if typeof(empCdAttr) == "number" and empCdAttr > 0
				then empCdAttr
				else RT_CFG.EmpChargeSeconds
			local empRate = 100 / empCd
			local pushBonus = if _pushersCount > 0 then 1.25 else 0.9
			if _empCharge < 100 then
				local wasReady = _empCharge >= 99.5
				_empCharge = math.min(100, _empCharge + empRate * pushBonus * tickStep)
				updateEmpVisuals(_empCharge)
				if not wasReady and _empCharge >= 99.5 then
					DialogueService.TriggerHint("RadioTower_Emp", _participants, 42)
				end
			end

			local isPushPhase = _phase == "PushToStation1"
				or _phase == "PushToStation2"
				or _phase == "PushToTower"
			if isPushPhase and _pushersCount == 0 then
				idlePushSec += tickStep
				if idlePushSec >= 11 then
					idlePushSec = 0
					DialogueService.TriggerHint("RadioTower_Push", _participants, 45)
				end
			else
				idlePushSec = 0
			end

			if _phase == "HoldStation1" or _phase == "HoldStation2" then
				_stationHoldRemaining = math.max(0, _stationHoldRemaining - tickStep)
				if _stationHoldRemaining <= 0 then
					local stIdx = if _phase == "HoldStation1" then 1 else 2
					_stationCleared[stIdx] = true
					_segmentsCleared = math.max(_segmentsCleared, stIdx)
					updateStationVisuals(arena, stIdx, true)
					if stIdx == 1 then
						_phase = "PushToStation2"
						broadcastState({
							Notice = "Ворота Станции №1 открыты! Толкаем дальше!",
						})
					else
						_phase = "PushToTower"
						broadcastState({
							Notice = "Путь к Радиовышке открыт! Последний рывок!",
						})
					end
				end
			end

			if _phase == "ChargeTower" then
				local defenders = countPushersNearCart()
				if defenders > 0 then
					local chargeRate = 100 / RT_CFG.TowerChargeSeconds
					_towerCharge = math.min(100, _towerCharge + chargeRate * tickStep)
					updateTowerVisuals(_towerCharge)
					if _towerCharge >= 100 then
						finishRound(true, "Радиовышка запущена на 100%!")
						break
					end
				end
			end

			spawnAcc += tickStep
			local baseSpawnInterval = if _phase == "ChargeTower"
				then RT_CFG.DefenseHordeInterval
				else RT_CFG.HordeSpawnInterval
			local pAttr = Workspace:GetAttribute("Bal_Pressure")
			local pScale = if typeof(pAttr) == "number" then math.clamp(pAttr, 0.5, 1.6) else 1.0
			local spawnInterval = baseSpawnInterval / pScale
			if spawnAcc >= spawnInterval then
				spawnAcc = 0
				spawnWaveAround(_cartCurrentX, 2)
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

	local actionEvt = RemoteNames.GetEvent(RemoteNames.Events.RadioTowerAction)
	if actionEvt ~= nil then
		_serviceTrove:Connect(actionEvt.OnServerEvent, function(player: Player, payload: unknown)
			if typeof(payload) == "table" and (payload :: any).Kind == "TriggerEmp" then
				triggerEmpDischarge(player)
			end
		end)
	end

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
		if not _active then
			return
		end
		player:SetAttribute("InRadioTowerMinigame", false)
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
	if _roundTrove ~= nil then
		_roundTrove:Clean()
		_roundTrove = nil
	end
	_serviceTrove:Clean()
end

return RadioTowerMinigameService
