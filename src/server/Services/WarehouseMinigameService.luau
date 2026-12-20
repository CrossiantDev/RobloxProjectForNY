--!strict

local RoundClock = require(script.Parent.Parent.Util.RoundClock)
local CombatGeometry = require(script.Parent.Parent.Util.CombatGeometry)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local MinigameConfig = require(ReplicatedStorage.Shared.Config.MinigameConfig)
local ClampTiming = require(ReplicatedStorage.Shared.Util.ClampTiming)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Trove = require(ReplicatedStorage.Packages.Trove)

local DialogueService = require(script.Parent.DialogueService)
local EconomyService = require(script.Parent.EconomyService)
local RoundLifecycle = require(script.Parent.Parent.Util.RoundLifecycle)
local WarehouseRoute = require(script.Parent.Parent.Util.WarehouseRoute)
local GameStateService = require(script.Parent.GameStateService)
local MonsterService = require(script.Parent.MonsterService)
local NoiseService = require(script.Parent.NoiseService)
local ReviveService = require(script.Parent.ReviveService)

export type WarehouseRole = "Runner" | "Dispatcher" | "Coordinator"

type CargoPointInfo = {
	Index: number,
	Part: BasePart,
	Sector: string,
}

local WarehouseMinigameService = {}

local WH_CFG = MinigameConfig.Warehouse
local WH_MIN_X = -297
local WH_WIDTH_X = 461
local WH_MIN_Z = -1046
local WH_DEPTH_Z = 760

local function normalizeWarehousePos(pos: Vector3): (number, number)
	local nx = math.clamp((pos.X - WH_MIN_X) / WH_WIDTH_X, 0.02, 0.98)
	local ny = math.clamp((pos.Z - WH_MIN_Z) / WH_DEPTH_Z, 0.02, 0.98)
	return nx, ny
end

local DECOY_TARGETS: { [number]: { Sector: string, Position: Vector3 } } = {
	[1] = { Sector = "Б", Position = Vector3.new(48, 10, -476) },
	[2] = { Sector = "В", Position = Vector3.new(-180, 10, -855) },
	[3] = { Sector = "Г", Position = Vector3.new(48, 10, -855) },
}

local _serviceTrove = Trove.new()
local _roundTrove: any = nil
local _initialized = false

local _active = false
local _roles: { [Player]: WarehouseRole } = {}
local _participants: { Player } = {}
local _deliveredCount = 0

local _activeCrateIndex = 0
local _activeCrateSector = "А"
local _activeCrateCode = "123"
local _activeCrateCodeSolved = false
local _codeRevealedUntil = 0
local _activeCrateClampsDone = 0
local _activeCrateModel: Model? = nil
local _activeCrateAnchor: BasePart? = nil
local _carryingPlayer: Player? = nil
local _carryProp: BasePart? = nil
local _usedCrateIndices: { [number]: boolean } = {}
local _lastCrateSector = ""

local _decoyReadyAt: { [number]: number } = { [1] = 0, [2] = 0, [3] = 0 }
local _sirensUsedCount = 0
local _roundStartedAt = 0
local _gateStates: { [number]: boolean } = { [1] = true, [2] = true, [3] = true, [4] = true }
local _lastGateToggle: { [Player]: number } = {}
local _lastActionTime: { [Player]: number } = {}
local _hidingState: { [Player]: { Locker: BasePart, ExitCFrame: CFrame } } = {}
local _lockpickOpenFor: Player? = nil
local _clampId = 0
local _clampOrigin = 0
local _zoneStart = 0
local _decryptOpenFor: Player? = nil
local _decryptProgress = 0
local _decryptGreenCell = 0
local _decryptLastGreenCell = 0
local _decryptRedCells: { [number]: boolean } = {}
local _decryptNextWaveAt = 0
local _decryptPhase = "Pause"
local _decryptSessionSeq = 0
local _roleTransitionHold = false
local _transitionSeq = 0
local _rotationOrder: { Player } = {}
local _activeCameras: { [Player]: number } = {}

local function getPlayersWithRole(role: WarehouseRole): { Player }
	local list: { Player } = {}
	for _, p in ipairs(_participants) do
		if p.Parent ~= nil and _roles[p] == role then
			table.insert(list, p)
		end
	end
	return list
end

local getSectorFromPos = WarehouseRoute.Sector

local function getWarehouseFolder(): Instance?
	local map = Workspace:FindFirstChild("Map")
	if map == nil then
		return nil
	end
	return map:FindFirstChild("Warehouse")
end

local function clearPlayerCamera(player: Player)
	_activeCameras[player] = nil
	if player.Parent ~= nil and player.ReplicationFocus ~= nil then
		player.ReplicationFocus = nil
	end
end

local function setPlayerCamera(player: Player, camIndex: number)
	if camIndex <= 0 then
		clearPlayerCamera(player)
		return
	end
	local wh = getWarehouseFolder()
	local cams = if wh ~= nil then wh:FindFirstChild("SecurityCameras") else nil
	local camPart = if cams ~= nil then cams:FindFirstChild("SecurityCam_" .. camIndex) else nil
	if camPart ~= nil and camPart:IsA("BasePart") then
		_activeCameras[player] = camIndex
		player.ReplicationFocus = camPart
	else
		clearPlayerCamera(player)
	end
end

local function getInteractablesFolder(): Instance?
	local wh = getWarehouseFolder()
	if wh == nil then
		return nil
	end
	return wh:FindFirstChild("WarehouseInteractables")
end

local function ensureActivePropsFolder(): Folder
	local existing = Workspace:FindFirstChild("ActiveMinigameProps")
	if existing ~= nil and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = "ActiveMinigameProps"
	folder.Parent = Workspace
	return folder
end

local function getSpeedMultiplier(player: Player): number
	local mult = player:GetAttribute("SpeedMultiplier")
	return if typeof(mult) == "number" then mult else 1
end

local function getRoleHolder(role: WarehouseRole): Player?
	for player, assigned in pairs(_roles) do
		if assigned == role and player.Parent ~= nil then
			return player
		end
	end
	return nil
end

local function setGateOpen(gateIndex: number, isOpen: boolean)
	_gateStates[gateIndex] = isOpen
	local wh = getWarehouseFolder()
	local gates = if wh ~= nil then wh:FindFirstChild("Gates") else nil
	local gate = if gates ~= nil then gates:FindFirstChild("WarehouseGate_" .. gateIndex) else nil
	if gate ~= nil and gate:IsA("BasePart") then
		gate:SetAttribute("IsOpen", isOpen)
		gate.CanCollide = not isOpen
		gate.Transparency = if isOpen then 0.78 else 0.0
	end

	local whInt = getInteractablesFolder()
	local ctrl = if whInt ~= nil then whInt:FindFirstChild("GateControl_" .. gateIndex) else nil
	if ctrl ~= nil and ctrl:IsA("BasePart") then
		ctrl.Color = if isOpen then Color3.fromRGB(58, 170, 92) else Color3.fromRGB(190, 52, 46)
		local prompt = ctrl:FindFirstChildOfClass("ProximityPrompt")
		if prompt ~= nil then
			prompt.ActionText = if isOpen
				then string.format("Закрыть ворота №%d", gateIndex)
				else string.format("Открыть ворота №%d", gateIndex)
		end
	end
end

local function unhidePlayer(player: Player)
	local state = _hidingState[player]
	if state == nil then
		return
	end
	_hidingState[player] = nil
	player:SetAttribute("IsHiding", false)

	local char = player.Character
	if char == nil then
		return
	end
	local root = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	if root ~= nil and root:IsA("BasePart") then
		root.Anchored = false
		char:PivotTo(state.ExitCFrame)
	end
	if hum ~= nil and not ReviveService.IsDowned(player) then
		local carryAttr = Workspace:GetAttribute("Bal_S1_CarrySpeed")
		local carryMult = if typeof(carryAttr) == "number" then carryAttr else 1.0
		local baseSpeed = if _carryingPlayer == player
			then WH_CFG.CarryWalkSpeed * carryMult
			else WH_CFG.DefaultWalkSpeed
		hum.WalkSpeed = baseSpeed * getSpeedMultiplier(player)
		hum.JumpPower = 50
	end

	local prompt = state.Locker:FindFirstChildOfClass("ProximityPrompt")
	if prompt ~= nil then
		prompt.ActionText = "Спрятаться"
	end
end

local function toggleHideLocker(player: Player, locker: BasePart)
	if not _active or ReviveService.IsDowned(player) then
		return
	end
	if _hidingState[player] ~= nil then
		unhidePlayer(player)
		return
	end

	-- Проверяем, не занят ли шкафчик кем-то другим
	for other, st in pairs(_hidingState) do
		if other ~= player and st.Locker == locker then
			return
		end
	end

	local char = player.Character
	local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
	local hum = if char ~= nil then char:FindFirstChildOfClass("Humanoid") else nil
	if char == nil or root == nil or not root:IsA("BasePart") or hum == nil then
		return
	end

	local exitCf = root.CFrame
	_hidingState[player] = {
		Locker = locker,
		ExitCFrame = exitCf,
	}
	player:SetAttribute("IsHiding", true)
	hum.WalkSpeed = 0
	hum.JumpPower = 0
	root.Anchored = true
	char:PivotTo(CFrame.new(locker.Position.X, locker.Position.Y - 1.5, locker.Position.Z))

	local prompt = locker:FindFirstChildOfClass("ProximityPrompt")
	if prompt ~= nil then
		prompt.ActionText = "Выйти из шкафа"
	end
end

local function clearCarryProp()
	if _carryProp ~= nil then
		_carryProp:Destroy()
		_carryProp = nil
	end
end

local function attachCarryProp(player: Player)
	clearCarryProp()
	local char = player.Character
	local torso = if char ~= nil
		then (char:FindFirstChild("UpperTorso") or char:FindFirstChild("Torso"))
		else nil
	if torso == nil or not torso:IsA("BasePart") then
		return
	end

	local box = Instance.new("Part")
	box.Name = "CarriedCargoBox"
	box.Size = Vector3.new(1.8, 1.4, 1.4)
	box.Material = Enum.Material.WoodPlanks
	box.Color = Color3.fromRGB(165, 118, 72)
	box.CanCollide = false
	box.Massless = true
	box.CastShadow = false
	box.CFrame = torso.CFrame * CFrame.new(0, 0.1, 1.15)
	box.Parent = char

	local weld = Instance.new("WeldConstraint")
	weld.Part0 = torso
	weld.Part1 = box
	weld.Parent = box

	_carryProp = box
end

local function canWorkOnSeal(player: Player): boolean
	local anchor = _activeCrateAnchor
	if
		not _active
		or _roleTransitionHold
		or _carryingPlayer
		or not anchor
		or not anchor.Parent
		or player.Parent ~= Players
		or _roles[player] ~= "Runner"
		or ReviveService.IsDowned(player)
		or player:GetAttribute("IsHiding")
		or player:GetAttribute("IsRagdolled")
	then
		return false
	end
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	return root ~= nil
		and root:IsA("BasePart")
		and hum ~= nil
		and hum.Health > 0
		and (root.Position - anchor.Position).Magnitude <= WH_CFG.MaxInteractDistance
		and CombatGeometry.Clear(root.Position, anchor.Position, char, _activeCrateModel)
end

local function nextClamp()
	-- Идентификатор не обнуляется при смене посылки или перезапуске раунда.
	_clampId += 1
	_clampOrigin = RoundClock.Now()
	local margin = WH_CFG.ClampMargin
	_zoneStart = margin + math.random() * (1 - 2 * margin - WH_CFG.ClampZoneWidth)
end

local function getRunnerWaypoint(position: Vector3): (Vector3?, number?, boolean)
	local target: Instance? = nil
	if _carryingPlayer then
		local folder = getInteractablesFolder()
		target = if folder then folder:FindFirstChild("CargoDropoff") else nil
	elseif #_participants == 1 then
		target = _activeCrateAnchor
	end
	if not target or not target:IsA("BasePart") then
		return nil, nil, false
	end
	local warehouse = getWarehouseFolder()
	return WarehouseRoute.Next(
		position,
		target.Position,
		if warehouse then warehouse:FindFirstChild("Gates") else nil,
		_gateStates
	)
end

local function buildStatePayloadFor(player: Player): { [string]: any }
	local role = _roles[player]
	local hasCoordinator = getRoleHolder("Coordinator") ~= nil
	local runner = getRoleHolder("Runner")
	local runnerSector = "А"
	local runnerStatus = "В пути"
	local runnerNormX = 0.27
	local runnerNormY = 0.95
	local routeTarget: Vector3? = nil
	local routeGate: number? = nil
	local routeBlocked = false
	if runner ~= nil then
		local rChar = runner.Character
		local rRoot = if rChar ~= nil then rChar:FindFirstChild("HumanoidRootPart") else nil
		if rRoot ~= nil and rRoot:IsA("BasePart") then
			runnerSector = getSectorFromPos(rRoot.Position)
			runnerNormX, runnerNormY = normalizeWarehousePos(rRoot.Position)
			if player == runner then
				routeTarget, routeGate, routeBlocked = getRunnerWaypoint(rRoot.Position)
			end
		end
		if ReviveService.IsDowned(runner) then
			runnerStatus = "ОБМОРОЖЕН"
		elseif runner:GetAttribute("IsHiding") == true then
			runnerStatus = "В шкафу"
		elseif _carryingPlayer == runner then
			runnerStatus = "Несёт посылку к лифту"
		elseif _lockpickOpenFor == runner then
			runnerStatus = "Вскрывает пломбу"
		else
			runnerStatus = "Ищет ящик"
		end
	end

	local crateNormX = 0.27
	local crateNormY = 0.97
	if _activeCrateAnchor ~= nil then
		crateNormX, crateNormY = normalizeWarehousePos(_activeCrateAnchor.Position)
	end

	local isCoordinator = role == "Coordinator"
	local isDispatcher = role == "Dispatcher"
	local monsterSector: string? = nil
	local monsterState: string? = nil
	if not isCoordinator then
		local monsterPos = MonsterService.GetPosition()
		monsterSector = if monsterPos ~= nil then getSectorFromPos(monsterPos) else "?"
		monsterState = MonsterService.GetState()
	end

	local now = RoundClock.Now()
	local decoyCooldowns = {
		math.max(0, math.ceil(_decoyReadyAt[1] - now)),
		math.max(0, math.ceil(_decoyReadyAt[2] - now)),
		math.max(0, math.ceil(_decoyReadyAt[3] - now)),
	}

	local codeActive = _codeRevealedUntil > 0
		and now < _codeRevealedUntil
		and not _activeCrateCodeSolved
	local codeTimeLeft = if codeActive then math.max(0, math.ceil(_codeRevealedUntil - now)) else 0
	local canSeeCode = isCoordinator and codeActive
	local ownsClamp = _lockpickOpenFor == player and _activeCrateCodeSolved
	local gatesCopy = { _gateStates[1], _gateStates[2], _gateStates[3], _gateStates[4] }
	local activeCam = if isDispatcher then (_activeCameras[player] or 0) else 0

	local decryptReds: { number }? = nil
	if _decryptOpenFor == player then
		local list: { number } = {}
		for cellIdx, activeRed in pairs(_decryptRedCells) do
			if activeRed then
				table.insert(list, cellIdx)
			end
		end
		decryptReds = list
	end

	return {
		MinigameId = "Warehouse",
		Active = _active,
		Role = role or "Spectator",
		Delivered = _deliveredCount,
		TargetDeliveries = WH_CFG.TargetDeliveries,
		CrateIndex = _activeCrateIndex,
		CrateSector = _activeCrateSector,
		CrateCode = if canSeeCode then _activeCrateCode else "???",
		CanSeeCode = canSeeCode,
		CodeTimeLeft = codeTimeLeft,
		CrateNormX = if isCoordinator or isDispatcher then crateNormX else nil,
		CrateNormY = if isCoordinator or isDispatcher then crateNormY else nil,
		RouteTarget = routeTarget,
		RouteGate = routeGate,
		RouteBlocked = routeBlocked,
		CodeSolved = _activeCrateCodeSolved,
		ClampsDone = _activeCrateClampsDone,
		ClampsRequired = WH_CFG.ClampsRequired,
		Carrying = _carryingPlayer == player,
		SomeoneCarrying = _carryingPlayer ~= nil,
		RunnerSector = runnerSector,
		RunnerStatus = runnerStatus,
		RunnerNormX = if isCoordinator then runnerNormX else nil,
		RunnerNormY = if isCoordinator then runnerNormY else nil,
		MonsterSector = monsterSector,
		MonsterState = monsterState,
		Gates = gatesCopy,
		DecoyCooldowns = decoyCooldowns,
		HasCoordinator = hasCoordinator,
		ActiveCamera = activeCam,
		LockpickOpen = _lockpickOpenFor == player,
		ClampId = if ownsClamp then _clampId else nil,
		ClampOrigin = if ownsClamp then RoundClock.ToServerTime(_clampOrigin) else nil,
		ZoneStart = if ownsClamp then _zoneStart else nil,
		DecryptBusy = _decryptOpenFor ~= nil and _decryptOpenFor ~= player,
		DecryptOpen = (_decryptOpenFor == player and isCoordinator and not _activeCrateCodeSolved),
		DecryptProgress = _decryptProgress,
		DecryptRequired = WH_CFG.DecryptTapsRequired or 5,
		DecryptGreen = if _decryptOpenFor == player then _decryptGreenCell else 0,
		DecryptReds = decryptReds,
		RoleTransitionHold = _roleTransitionHold,
		CanDebugSwitchRoles = RunService:IsStudio(),
	}
end

local function broadcastState(extraEvent: { [string]: any }?)
	local evt = RemoteNames.GetEvent(RemoteNames.Events.MinigameStateChanged)
	if evt == nil then
		return
	end
	for _, player in ipairs(Players:GetPlayers()) do
		local payload = buildStatePayloadFor(player)
		if extraEvent ~= nil then
			for k, v in pairs(extraEvent) do
				payload[k] = v
			end
		end
		evt:FireClient(player, payload)
	end
end

local function stopDecryptSession()
	_decryptSessionSeq += 1
	_decryptOpenFor = nil
	_decryptProgress = 0
	_decryptGreenCell = 0
	_decryptLastGreenCell = 0
	_decryptPhase = "Pause"
	table.clear(_decryptRedCells)
	_decryptNextWaveAt = 0
end

local function enterDecryptPause(durationSeconds: number)
	_decryptPhase = "Pause"
	_decryptGreenCell = 0
	table.clear(_decryptRedCells)
	_decryptNextWaveAt = RoundClock.Now() + durationSeconds
end

local function enterDecryptLitWave(forceGreen: boolean?)
	table.clear(_decryptRedCells)
	local gridSize = WH_CFG.DecryptGridSize or 9
	local redChance = WH_CFG.DecryptRedChance or 0.35
	local isRedOnly = (not forceGreen) and _decryptProgress >= 1 and math.random() < redChance

	if isRedOnly then
		_decryptGreenCell = 0
		local trapCount = math.random(1, 2)
		if _decryptLastGreenCell >= 1 and math.random() < 0.55 then
			_decryptRedCells[_decryptLastGreenCell] = true
		end
		local pool: { number } = {}
		for i = 1, gridSize do
			if not _decryptRedCells[i] then
				table.insert(pool, i)
			end
		end
		while true do
			local currentCount = 0
			for _ in pairs(_decryptRedCells) do
				currentCount += 1
			end
			if currentCount >= trapCount or #pool == 0 then
				break
			end
			local pickIdx = math.random(1, #pool)
			local chosen = pool[pickIdx]
			table.remove(pool, pickIdx)
			_decryptRedCells[chosen] = true
		end
	else
		local greenCandidates: { number } = {}
		for i = 1, gridSize do
			if i ~= _decryptLastGreenCell then
				table.insert(greenCandidates, i)
			end
		end
		local chosenGreen = if #greenCandidates > 0
			then greenCandidates[math.random(1, #greenCandidates)]
			else math.random(1, gridSize)
		_decryptGreenCell = chosenGreen
		_decryptLastGreenCell = chosenGreen

		-- С шансом ~40% после первого попадания зажигаем рядом 1 красную кнопку
		if _decryptProgress >= 1 and math.random() < 0.40 then
			local redPool: { number } = {}
			for i = 1, gridSize do
				if i ~= chosenGreen then
					table.insert(redPool, i)
				end
			end
			if #redPool > 0 then
				_decryptRedCells[redPool[math.random(1, #redPool)]] = true
			end
		end
	end

	_decryptPhase = "Lit"
	_decryptNextWaveAt = RoundClock.Now() + (WH_CFG.DecryptLitSeconds or 1.0)
end

local function startDecryptSession(player: Player)
	if
		_decryptOpenFor ~= nil
		or _carryingPlayer
		or not _activeCrateModel
		or player:GetAttribute("IsHiding")
	then
		return
	end
	stopDecryptSession()
	_decryptOpenFor = player
	local seq = _decryptSessionSeq
	enterDecryptLitWave(true)

	if _roundTrove ~= nil then
		_roundTrove:Add(task.spawn(function()
			while _active and _decryptOpenFor == player and _decryptSessionSeq == seq do
				if RoundClock.Now() >= _decryptNextWaveAt then
					if _decryptPhase == "Lit" then
						enterDecryptPause(WH_CFG.DecryptOffSeconds or 0.28)
					else
						enterDecryptLitWave(false)
					end
					broadcastState(nil)
				end
				RoundClock.Wait(0.08)
			end
		end))
	end
end

local function updateManifestSurface()
	local whInt = getInteractablesFolder()
	local term = if whInt ~= nil then whInt:FindFirstChild("ManifestTerminal") else nil
	if term == nil or not term:IsA("BasePart") then
		return
	end
	local gui = term:FindFirstChild("ManifestGui")
	if gui == nil then
		local sg = Instance.new("SurfaceGui")
		sg.Name = "ManifestGui"
		sg.Face = Enum.NormalId.Left
		sg.CanvasSize = Vector2.new(400, 260)
		sg.Parent = term

		local lbl = Instance.new("TextLabel")
		lbl.Name = "Info"
		lbl.Size = UDim2.fromScale(1, 1)
		lbl.BackgroundColor3 = Color3.fromRGB(16, 36, 24)
		lbl.TextColor3 = Color3.fromRGB(130, 255, 165)
		lbl.Font = Enum.Font.Code
		lbl.TextWrapped = true
		lbl.TextScaled = true
		lbl.Parent = sg
		gui = sg
	end
	local lbl = gui:FindFirstChild("Info")
	if lbl ~= nil and lbl:IsA("TextLabel") then
		if not _active then
			lbl.Text = "НАКЛАДНАЯ #66\nОЖИДАНИЕ СМЕНЫ"
		else
			local now = RoundClock.Now()
			local codeText: string
			if _activeCrateCodeSolved then
				codeText = "ВЗЛОМАН"
			elseif _codeRevealedUntil > 0 and now < _codeRevealedUntil then
				codeText = string.format(
					"У КООРДИНАТОРА (%dс)",
					math.ceil(_codeRevealedUntil - now)
				)
			else
				codeText = "ЗАШИФРОВАН"
			end
			lbl.Text = string.format(
				"НАКЛАДНАЯ #66 (%d/%d)\nСЕКТОР: %s | ЯЩИК №%d\nКОД ПЛОМБЫ: %s\nЗАЖИМЫ: %d/%d",
				_deliveredCount,
				WH_CFG.TargetDeliveries,
				_activeCrateSector,
				_activeCrateIndex,
				codeText,
				_activeCrateClampsDone,
				WH_CFG.ClampsRequired
			)
		end
	end
end

local function collectCargoSpawns(): { CargoPointInfo }
	local list: { CargoPointInfo } = {}
	local whInt = getInteractablesFolder()
	if whInt == nil then
		return list
	end
	for i = 1, 8 do
		local part = whInt:FindFirstChild("CargoSpawn_" .. i)
		if part ~= nil and part:IsA("BasePart") then
			table.insert(list, {
				Index = i,
				Part = part,
				Sector = getSectorFromPos(part.Position),
			})
		end
	end
	return list
end

local function generateCode(): string
	local digits = {}
	for _ = 1, WH_CFG.CodeLength do
		table.insert(digits, tostring(math.random(1, 9)))
	end
	return table.concat(digits, "")
end

local function destroyActiveCrate()
	if _activeCrateModel ~= nil then
		_activeCrateModel:Destroy()
		_activeCrateModel = nil
	end
	_activeCrateAnchor = nil
end

local function enableSoloSeal()
	if #_participants ~= 1 or _activeCrateModel == nil then
		return
	end
	stopDecryptSession()
	_codeRevealedUntil = 0
	_activeCrateCodeSolved = true
	if _lockpickOpenFor then
		nextClamp()
	end
	updateManifestSurface()
end

local function spawnNextCargoCrate(suppressNotice: boolean?)
	destroyActiveCrate()
	_activeCrateCodeSolved = false
	_codeRevealedUntil = 0
	stopDecryptSession()
	_activeCrateClampsDone = 0
	_lockpickOpenFor = nil

	local spawns = collectCargoSpawns()
	if #spawns == 0 then
		return
	end

	-- Стараемся выбирать новый сектор и неиспользованную точку
	local candidates: { CargoPointInfo } = {}
	for _, info in ipairs(spawns) do
		if not _usedCrateIndices[info.Index] and info.Sector ~= _lastCrateSector then
			table.insert(candidates, info)
		end
	end
	if #candidates == 0 then
		for _, info in ipairs(spawns) do
			if not _usedCrateIndices[info.Index] then
				table.insert(candidates, info)
			end
		end
	end
	if #candidates == 0 then
		table.clear(_usedCrateIndices)
		candidates = spawns
	end

	local chosen = candidates[math.random(1, #candidates)]
	_usedCrateIndices[chosen.Index] = true
	_lastCrateSector = chosen.Sector
	_activeCrateIndex = chosen.Index
	_activeCrateSector = chosen.Sector
	_activeCrateCode = generateCode()

	local model = Instance.new("Model")
	model.Name = "ActiveWarehouseCrate_" .. chosen.Index

	local crate = Instance.new("Part")
	crate.Name = "CrateBody"
	crate.Size = Vector3.new(4.2, 3.2, 4.2)
	crate.Material = Enum.Material.WoodPlanks
	crate.Color = Color3.fromRGB(168, 122, 74)
	crate.Anchored = true
	crate.CastShadow = false
	crate.CFrame = CFrame.new(chosen.Part.Position + Vector3.new(0, 1.8, 0))
	crate.Parent = model

	local beacon = Instance.new("Part")
	beacon.Name = "SealBeacon"
	beacon.Shape = Enum.PartType.Ball
	beacon.Size = Vector3.new(0.8, 0.8, 0.8)
	beacon.Material = Enum.Material.Neon
	beacon.Color = Color3.fromRGB(255, 196, 66)
	beacon.Anchored = true
	beacon.CanCollide = false
	beacon.CastShadow = false
	beacon.CFrame = crate.CFrame * CFrame.new(0, 2.0, 0)
	beacon.Parent = model

	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 196, 66)
	light.Brightness = 1.6
	light.Range = 20
	light.Shadows = false
	light.Parent = beacon

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "SealPrompt"
	prompt.ActionText = "Вскрыть пломбу"
	prompt.ObjectText =
		string.format("Посылка №%d (Сектор %s)", chosen.Index, chosen.Sector)
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 10
	prompt.ClickablePrompt = true
	prompt.RequiresLineOfSight = false
	prompt.Parent = crate

	model.PrimaryPart = crate
	model.Parent = ensureActivePropsFolder()
	_activeCrateModel = model
	_activeCrateAnchor = crate
	enableSoloSeal()

	if _roundTrove ~= nil then
		_roundTrove:Add(model)
		_roundTrove:Connect(prompt.Triggered, function(player: Player)
			if RoundClock.IsPaused() then
				return
			end
			if _activeCrateModel ~= model or _lockpickOpenFor or not canWorkOnSeal(player) then
				return
			end
			_lockpickOpenFor = player
			if _activeCrateCodeSolved then
				nextClamp()
			end
			broadcastState({ Notice = "Снимай пломбу — следи за шумом!" })
		end)
	end

	updateManifestSurface()
	if not suppressNotice then
		broadcastState({
			Notice = string.format(
				"Новый груз: Сектор %s, Ящик №%d",
				_activeCrateSector,
				_activeCrateIndex
			),
		})
	end
end

local function triggerDecoyAlarm(player: Player, decoyIndex: number)
	if not _active or _roles[player] ~= "Coordinator" then
		return
	end
	local target = DECOY_TARGETS[decoyIndex]
	if target == nil then
		return
	end
	local now = RoundClock.Now()
	if now < (_decoyReadyAt[decoyIndex] or 0) then
		return
	end
	local cdAttr = Workspace:GetAttribute("Bal_S1_SirenCooldown")
	local cdMult = if typeof(cdAttr) == "number" then math.clamp(cdAttr, 0.3, 2.5) else 1.0
	_decoyReadyAt[decoyIndex] = now + WH_CFG.DecoyCooldownSeconds * cdMult
	_sirensUsedCount += 1

	-- Создаём мигающую лампу-сирену в целевом секторе
	local beacon = Instance.new("Part")
	beacon.Name = "DecoyBeacon_" .. decoyIndex
	beacon.Shape = Enum.PartType.Ball
	beacon.Size = Vector3.new(1.8, 1.8, 1.8)
	beacon.Material = Enum.Material.Neon
	beacon.Color = Color3.fromRGB(255, 48, 48)
	beacon.Anchored = true
	beacon.CanCollide = false
	beacon.CastShadow = false
	beacon.Position = target.Position + Vector3.new(0, 6, 0)
	beacon.Parent = ensureActivePropsFolder()

	local pl = Instance.new("PointLight")
	pl.Color = Color3.fromRGB(255, 48, 48)
	pl.Brightness = 3.2
	pl.Range = 36
	pl.Shadows = false
	pl.Parent = beacon

	if _roundTrove ~= nil then
		_roundTrove:Add(beacon)
	end
	RoundLifecycle.Delay(6.0, function()
		if beacon.Parent ~= nil then
			beacon:Destroy()
		end
	end)

	NoiseService.AddNoise(100, target.Position)
	MonsterService.LureTo(target.Position)

	broadcastState({
		Notice = string.format(
			"Сирена-приманка в Секторе %s!",
			target.Sector
		),
	})
end

local function assignRolesForCycle(stepIndex: number): Player?
	for player in pairs(_hidingState) do
		unhidePlayer(player)
	end
	_lockpickOpenFor = nil
	stopDecryptSession()
	_codeRevealedUntil = 0
	for _, p in ipairs(_participants) do
		clearPlayerCamera(p)
	end

	local liveOrder: { Player } = {}
	for _, p in ipairs(_rotationOrder) do
		if p.Parent ~= nil and table.find(_participants, p) ~= nil then
			table.insert(liveOrder, p)
		end
	end
	if #liveOrder == 0 then
		for _, p in ipairs(_participants) do
			if p.Parent ~= nil then
				table.insert(liveOrder, p)
			end
		end
	end

	local n = #liveOrder
	if n == 0 then
		return nil
	end

	local pool: { WarehouseRole }
	if n == 1 then
		pool = { "Runner" }
	elseif n == 2 then
		pool = { "Runner", "Coordinator" }
	elseif n == 3 then
		pool = { "Runner", "Dispatcher", "Coordinator" }
	else
		pool = { "Runner", "Dispatcher", "Coordinator", "Coordinator" }
	end

	local shift = stepIndex % n
	local assigned: { WarehouseRole } = {}
	local runnerIdx = 1
	for idx = 1, n do
		local slot = ((idx - 1 + n - shift) % n) + 1
		local role = pool[math.min(slot, #pool)]
		assigned[idx] = role
		if role == "Runner" then
			runnerIdx = idx
		end
	end

	if ReviveService.IsDowned(liveOrder[runnerIdx]) then
		for idx, candidate in ipairs(liveOrder) do
			if idx ~= runnerIdx and not ReviveService.IsDowned(candidate) then
				assigned[runnerIdx], assigned[idx] = assigned[idx], assigned[runnerIdx]
				runnerIdx = idx
				break
			end
		end
	end

	local spawns = Workspace:FindFirstChild("Spawns")
	local spawnByRole: { [WarehouseRole]: BasePart? } = {
		Runner = if spawns ~= nil
			then spawns:FindFirstChild("Warehouse_Spawn_Runner") :: BasePart?
			else nil,
		Dispatcher = if spawns ~= nil
			then spawns:FindFirstChild("Warehouse_Spawn_Dispatcher") :: BasePart?
			else nil,
		Coordinator = if spawns ~= nil
			then spawns:FindFirstChild("Warehouse_Spawn_Coordinator") :: BasePart?
			else nil,
	}

	table.clear(_roles)
	local roleCounts: { [WarehouseRole]: number } = {}
	for idx, player in ipairs(liveOrder) do
		local role = assigned[idx]
		_roles[player] = role
		player:SetAttribute("WarehouseRole", role)
		player:SetAttribute("IsHiding", false)
		player:SetAttribute("IsCarryingCargo", false)

		local count = (roleCounts[role] or 0) + 1
		roleCounts[role] = count
		local targetSpawn = spawnByRole[role]
		if
			targetSpawn ~= nil
			and player.Character ~= nil
			and not ReviveService.IsDowned(player)
		then
			player.Character:PivotTo(targetSpawn.CFrame + Vector3.new(0, 3, (count - 1) * 3.5))
		end
	end

	return liveOrder[runnerIdx]
end

local function finishRound(success: boolean, reason: string)
	if not _active then
		return
	end
	_active = false
	RoundLifecycle.Finish("Warehouse")
	local enteringFinale = RoundLifecycle.IsClosed()
	_transitionSeq += 1
	_roleTransitionHold = false
	_lockpickOpenFor = nil
	stopDecryptSession()
	_codeRevealedUntil = 0

	for player in pairs(_hidingState) do
		unhidePlayer(player)
	end
	for _, p in ipairs(_participants) do
		clearPlayerCamera(p)
	end
	clearCarryProp()

	if _carryingPlayer ~= nil then
		_carryingPlayer:SetAttribute("IsCarryingCargo", false)
		local char = _carryingPlayer.Character
		local hum = if char ~= nil then char:FindFirstChildOfClass("Humanoid") else nil
		if hum ~= nil and not ReviveService.IsDowned(_carryingPlayer) then
			hum.WalkSpeed = WH_CFG.DefaultWalkSpeed * getSpeedMultiplier(_carryingPlayer)
		end
		_carryingPlayer = nil
	end

	-- Возвращаем все ворота в открытое состояние, монстра оставляем на складе
	for i = 1, 4 do
		setGateOpen(i, true)
	end
	MonsterService.ResetToFarWaypoint()

	-- Возвращаем участников к лифту в Wing1_Sorting (или в вестибюль)
	local returnPos = Vector3.new(-10, 9.5, 10)
	local lift = Workspace.Map:FindFirstChild("Wing1_Sorting")
		and Workspace.Map.Wing1_Sorting:FindFirstChild("FreightLift", true)
	if lift ~= nil and lift:IsA("BasePart") then
		returnPos = lift.Position + Vector3.new(0, 3.5, 6)
	elseif lift ~= nil and lift:IsA("Model") then
		returnPos = lift:GetPivot().Position + Vector3.new(0, 3.5, 6)
	end

	if success then
		GameStateService.MarkStageCompleted(1)
	end

	local lossBonus = WH_CFG.LossBaseTokens + _deliveredCount * WH_CFG.LossTokensPerDelivery
	for index, player in ipairs(_participants) do
		if player.Parent ~= nil then
			if success then
				EconomyService.AddTokens(player, WH_CFG.RewardTokens)
			elseif lossBonus > 0 then
				EconomyService.AddTokens(player, lossBonus)
			end
			player:SetAttribute("WarehouseRole", "")
			local char = player.Character
			if char ~= nil then
				char:PivotTo(CFrame.new(returnPos + Vector3.new((index - 2) * 3.5, 0, 0)))
			end
		end
	end

	local finishedParticipants = table.clone(_participants)
	table.clear(_roles)
	table.clear(_participants)
	table.clear(_rotationOrder)
	table.clear(_activeCameras)
	table.clear(_usedCrateIndices)
	destroyActiveCrate()
	if _roundTrove ~= nil then
		_roundTrove:Clean()
		_roundTrove = nil
	end

	updateManifestSurface()
	broadcastState({
		Active = false,
		RoleTransitionHold = false,
		TransitionPhase = "Reset",
		Result = if success then "Victory" else "Aborted",
		Notice = if enteringFinale then nil else reason,
	})
	if success then
		DialogueService.TriggerVictoryQuip("Warehouse", finishedParticipants)
	elseif not enteringFinale then
		DialogueService.TriggerDefeatTaunt("Warehouse", finishedParticipants)
	end
end

local function completeCurrentCrate(player: Player)
	destroyActiveCrate()
	_lockpickOpenFor = nil
	_carryingPlayer = player
	player:SetAttribute("IsCarryingCargo", true)
	attachCarryProp(player)

	local char = player.Character
	local hum = if char ~= nil then char:FindFirstChildOfClass("Humanoid") else nil
	if hum ~= nil then
		local carryAttr = Workspace:GetAttribute("Bal_S1_CarrySpeed")
		local carryMult = if typeof(carryAttr) == "number" then carryAttr else 1.0
		hum.WalkSpeed = WH_CFG.CarryWalkSpeed * carryMult * getSpeedMultiplier(player)
	end

	broadcastState({
		Notice = "Пломба снята! Неси посылку к грузовому лифту!",
	})
end

local function actionIndex(value: unknown, min: number, max: number): number?
	if typeof(value) == "number" and value >= min and value <= max and value % 1 == 0 then
		return value
	end
	return nil
end

local function handleClientAction(player: Player, payload: unknown)
	if RoundClock.IsPaused() then
		return
	end
	if not _active or typeof(payload) ~= "table" or ReviveService.IsDowned(player) then
		return
	end
	local data = payload :: { [string]: any }
	local action = data.Action

	if _roleTransitionHold and action ~= "DebugSwitchRole" then
		return
	end

	if action == "CloseLockpick" then
		if _lockpickOpenFor == player then
			_lockpickOpenFor = nil
			broadcastState(nil)
		end
		return
	end

	if action == "CloseDecrypt" then
		if _decryptOpenFor == player then
			stopDecryptSession()
			broadcastState(nil)
		end
		return
	end

	local now = RoundClock.Now()
	if now - (_lastActionTime[player] or 0) < 0.08 then
		return
	end
	_lastActionTime[player] = now

	if action == "OpenDecrypt" then
		if
			_roles[player] ~= "Coordinator"
			or ReviveService.IsDowned(player)
			or _activeCrateCodeSolved
		then
			return
		end
		if _codeRevealedUntil > 0 and now < _codeRevealedUntil then
			broadcastState({
				Notice = string.format(
					"Код у координатора, осталось %d с",
					math.max(1, math.ceil(_codeRevealedUntil - now))
				),
			})
			return
		end
		startDecryptSession(player)
		broadcastState(nil)
		return
	end

	if action == "DecryptTap" then
		if
			_roles[player] ~= "Coordinator"
			or _decryptOpenFor ~= player
			or _activeCrateCodeSolved
			or ReviveService.IsDowned(player)
		then
			return
		end
		local cell = actionIndex(data.Channel, 1, WH_CFG.DecryptGridSize)
		if not cell then
			return
		end
		local req = WH_CFG.DecryptTapsRequired or 5
		if _decryptGreenCell > 0 and cell == _decryptGreenCell then
			_decryptProgress += 1
			if _decryptProgress >= req then
				local ttl = WH_CFG.CodeVisibleSeconds or 10
				stopDecryptSession()
				_activeCrateCode = generateCode()
				_codeRevealedUntil = now + ttl
				updateManifestSurface()
				broadcastState({
					Feedback = "DecryptOk",
					Notice = string.format(
						"Код у координатора! Передайте бегуну за %d с.",
						ttl
					),
				})
				local runners = getPlayersWithRole("Runner")
				if #runners > 0 then
					DialogueService.TriggerHint("Warehouse_Code", runners, 60)
				end
			else
				enterDecryptPause(WH_CFG.DecryptOffSeconds or 0.28)
				broadcastState({
					Feedback = "DecryptStep",
				})
			end
		elseif _decryptRedCells[cell] == true then
			_decryptProgress = 0
			local char = player.Character
			local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
			if root ~= nil and root:IsA("BasePart") then
				NoiseService.AddNoise(8, root.Position)
			end
			enterDecryptPause(0.35)
			broadcastState({
				Feedback = "DecryptFail",
				Notice = "Красная кнопка! Прогресс сброшен, начинай заново!",
			})
			DialogueService.TriggerMoment("RedButtonFail", _participants)
		end
		return
	end

	if action == "SubmitCode" or action == "ClampAttempt" then
		if _lockpickOpenFor ~= player then
			return
		end
		if not canWorkOnSeal(player) then
			_lockpickOpenFor = nil
			broadcastState(nil)
			return
		end
	end

	if action == "SubmitCode" then
		if _activeCrateCodeSolved then
			return
		end
		if _codeRevealedUntil <= 0 or now >= _codeRevealedUntil then
			broadcastState({
				Feedback = "CodeFail",
				Notice = "Код не расшифрован или время истекло! Запроси у Координатора!",
			})
			return
		end
		local submitted = tostring(data.Code or "")
		if submitted == _activeCrateCode then
			_activeCrateCodeSolved = true
			nextClamp()
			_codeRevealedUntil = 0
			updateManifestSurface()
			broadcastState({
				Feedback = "CodeOk",
				Notice = "Код принят! Сними 3 силовых зажима!",
			})
		else
			local pos = if _activeCrateAnchor ~= nil
				then _activeCrateAnchor.Position
				else Vector3.zero
			NoiseService.AddNoise(WH_CFG.WrongCodeNoise, pos)
			if NoiseService.GetLevel() >= 50 then
				MonsterService.Investigate(pos)
			end
			broadcastState({
				Feedback = "CodeFail",
				Notice = "Ошибка кода! Зуммер привлёк Дежурного!",
			})
			DialogueService.TriggerHint("Warehouse_Code", { player }, 45)
		end
		return
	end

	if action == "ClampAttempt" then
		if not _activeCrateCodeSolved or data.ClampId ~= _clampId then
			return
		end
		local pos = if _activeCrateAnchor ~= nil then _activeCrateAnchor.Position else Vector3.zero
		local elapsed = RoundClock.InputTime(player, WH_CFG.ClampMaxRewind) - _clampOrigin
		local center = ClampTiming.Center(elapsed)
		local hit = center >= _zoneStart and center <= _zoneStart + WH_CFG.ClampZoneWidth
		nextClamp()
		if hit then
			_activeCrateClampsDone += 1
			NoiseService.AddNoise(WH_CFG.ClampHitNoise, pos)
			updateManifestSurface()
			if _activeCrateClampsDone >= WH_CFG.ClampsRequired then
				completeCurrentCrate(player)
			else
				broadcastState({
					Feedback = "ClampOk",
				})
			end
		else
			NoiseService.AddNoise(WH_CFG.ClampMissNoise, pos)
			MonsterService.Investigate(pos)
			broadcastState({
				Feedback = "ClampFail",
				Notice = "Срыв зажима! Монстр идёт на шум!",
			})
			DialogueService.TriggerMoment("ClampMiss", _participants)
		end
		return
	end

	if action == "ToggleGate" then
		local g = actionIndex(data.GateIndex, 1, 4)
		if _roles[player] ~= "Dispatcher" or not g then
			return
		end
		if now - (_lastGateToggle[player] or 0) < WH_CFG.GateToggleCooldownSeconds then
			return
		end
		_lastGateToggle[player] = now
		setGateOpen(g, not _gateStates[g])
		broadcastState(nil)
		return
	end

	if action == "SelectCamera" then
		if _roles[player] ~= "Dispatcher" or ReviveService.IsDowned(player) then
			return
		end
		local camIdx = actionIndex(data.CameraIndex, 0, 6)
		if not camIdx then
			return
		end
		if camIdx == 0 then
			clearPlayerCamera(player)
		else
			setPlayerCamera(player, camIdx)
		end
		broadcastState(nil)
		return
	end

	if action == "TriggerDecoy" then
		local decoyIdx = actionIndex(data.DecoyIndex, 1, 3)
		if decoyIdx then
			triggerDecoyAlarm(player, decoyIdx)
		end
		return
	end

	if action == "DebugSwitchRole" then
		if not RunService:IsStudio() then
			return
		end
		local targetRole = data.Role
		if
			targetRole ~= "Runner"
			and targetRole ~= "Dispatcher"
			and targetRole ~= "Coordinator"
		then
			return
		end
		if _hidingState[player] ~= nil then
			unhidePlayer(player)
		end
		if targetRole ~= "Dispatcher" then
			clearPlayerCamera(player)
		end
		if _lockpickOpenFor == player and targetRole ~= "Runner" then
			_lockpickOpenFor = nil
		end
		if _decryptOpenFor == player and targetRole ~= "Coordinator" then
			stopDecryptSession()
		end
		_roles[player] = targetRole :: WarehouseRole
		player:SetAttribute("WarehouseRole", targetRole)

		local spawnName = "Warehouse_Spawn_" .. targetRole
		local spawns = Workspace:FindFirstChild("Spawns")
		local targetSpawn = if spawns ~= nil then spawns:FindFirstChild(spawnName) else nil
		if targetSpawn ~= nil and targetSpawn:IsA("BasePart") and player.Character ~= nil then
			player.Character:PivotTo(targetSpawn.CFrame + Vector3.new(0, 3, 0))
		end

		broadcastState({
			Notice = string.format("Тест-режим: роль → %s", targetRole),
		})
		return
	end
end

local function handleDropoff(player: Player)
	if RoundClock.IsPaused() then
		return
	end
	if not _active or _carryingPlayer ~= player or ReviveService.IsDowned(player) then
		return
	end
	_carryingPlayer = nil
	player:SetAttribute("IsCarryingCargo", false)
	clearCarryProp()

	local char = player.Character
	local hum = if char ~= nil then char:FindFirstChildOfClass("Humanoid") else nil
	if hum ~= nil and not ReviveService.IsDowned(player) then
		hum.WalkSpeed = WH_CFG.DefaultWalkSpeed * getSpeedMultiplier(player)
	end

	_deliveredCount += 1
	updateManifestSurface()

	if _deliveredCount >= WH_CFG.TargetDeliveries then
		finishRound(
			true,
			string.format(
				"Склад разгружен! +%d талонов каждому",
				WH_CFG.RewardTokens
			)
		)
	else
		_transitionSeq += 1
		local seq = _transitionSeq
		_roleTransitionHold = true
		_lockpickOpenFor = nil
		stopDecryptSession()
		_codeRevealedUntil = 0

		for hPlayer in pairs(_hidingState) do
			unhidePlayer(hPlayer)
		end
		for _, p in ipairs(_participants) do
			clearPlayerCamera(p)
		end
		MonsterService.ResetToFarWaypoint()

		broadcastState({
			TransitionPhase = "FadeIn",
			RoleTransitionHold = true,
		})

		if _roundTrove ~= nil then
			_roundTrove:Add(task.spawn(function()
				RoundClock.Wait(0.55)
				if not _active or _transitionSeq ~= seq then
					return
				end
				for i = 1, 4 do
					setGateOpen(i, true)
				end
				MonsterService.ResetToFarWaypoint()
				local nextRunner = assignRolesForCycle(_deliveredCount)
				local nextRunnerName = if nextRunner ~= nil then nextRunner.DisplayName else "?"
				spawnNextCargoCrate(true)
				broadcastState({
					TransitionPhase = "ShowText",
					RoleTransitionHold = true,
					TransitionBanner = {
						Delivered = _deliveredCount,
						Total = WH_CFG.TargetDeliveries,
						NextRunner = nextRunnerName,
					},
				})
				RoundClock.Wait(2.35)
				if not _active or _transitionSeq ~= seq then
					return
				end
				_roleTransitionHold = false
				broadcastState({
					TransitionPhase = "FadeOut",
					RoleTransitionHold = false,
				})
			end))
		else
			_roleTransitionHold = false
		end
	end
end

local function handleParticipantRemoved(leavingPlayer: Player)
	if not _active or _roles[leavingPlayer] == nil then
		return
	end
	local lostRole = _roles[leavingPlayer]
	_roles[leavingPlayer] = nil
	_hidingState[leavingPlayer] = nil
	clearPlayerCamera(leavingPlayer)

	if _carryingPlayer == leavingPlayer then
		_carryingPlayer = nil
		clearCarryProp()
	end
	if _lockpickOpenFor == leavingPlayer then
		_lockpickOpenFor = nil
	end
	if _decryptOpenFor == leavingPlayer then
		stopDecryptSession()
	end

	local remaining: { Player } = {}
	for _, p in ipairs(_participants) do
		if p ~= leavingPlayer and p.Parent ~= nil then
			table.insert(remaining, p)
		end
	end
	_participants = remaining

	local remainingRot: { Player } = {}
	for _, p in ipairs(_rotationOrder) do
		if p ~= leavingPlayer and p.Parent ~= nil then
			table.insert(remainingRot, p)
		end
	end
	_rotationOrder = remainingRot

	if #remaining == 0 then
		finishRound(false, "Смена на складе прервана")
		return
	end

	-- Сохраняем действующего Бегуна и расшифровку. Если роль освободилась,
	-- в первую очередь переводим свободного второго Координатора.
	local function switchRole(player: Player, role: WarehouseRole)
		if _decryptOpenFor == player then
			stopDecryptSession()
		end
		if _hidingState[player] then
			unhidePlayer(player)
		end
		clearPlayerCamera(player)
		_roles[player] = role
		player:SetAttribute("WarehouseRole", role)
		local spawns = Workspace:FindFirstChild("Spawns")
		local point = spawns and spawns:FindFirstChild("Warehouse_Spawn_" .. role)
		if
			point
			and point:IsA("BasePart")
			and player.Character
			and not ReviveService.IsDowned(player)
		then
			player.Character:PivotTo(point.CFrame + Vector3.new(0, 3, 0))
		end
	end
	local function replacement(): Player?
		local coordinators = getPlayersWithRole("Coordinator")
		local standby: Player? = nil
		for _, candidate in remaining do
			if _roles[candidate] == "Runner" then
				continue
			end
			if not standby or ReviveService.IsDowned(standby) then
				standby = candidate
			end
			if
				not ReviveService.IsDowned(candidate)
				and candidate ~= _decryptOpenFor
				and (
					(_roles[candidate] == "Coordinator" and #coordinators > 1)
					or (_roles[candidate] == "Dispatcher" and #remaining < 3)
				)
			then
				return candidate
			end
		end
		return standby
	end

	if not getRoleHolder("Runner") then
		local nextRunner = replacement()
		if nextRunner then
			switchRole(nextRunner, "Runner")
		end
	end
	if #remaining >= 2 and not getRoleHolder("Coordinator") then
		local nextCoordinator = replacement()
		if nextCoordinator then
			switchRole(nextCoordinator, "Coordinator")
		end
	end
	if #remaining >= 3 and not getRoleHolder("Dispatcher") then
		local nextDispatcher = replacement()
		if nextDispatcher then
			switchRole(nextDispatcher, "Dispatcher")
		end
	end
	if lostRole == "Dispatcher" or not getRoleHolder("Dispatcher") then
		for i = 1, 4 do
			setGateOpen(i, true)
		end
	end
	if not _activeCrateModel and not _carryingPlayer and not _roleTransitionHold then
		spawnNextCargoCrate(true)
	else
		enableSoloSeal()
	end

	broadcastState({
		Notice = "Роли перераспределены после выхода игрока",
	})
end

function WarehouseMinigameService.IsActive(): boolean
	return _active
end

function WarehouseMinigameService.GetActiveCode(): string
	return _activeCrateCode
end

function WarehouseMinigameService.StartRound(initiator: Player?): boolean
	if _active then
		return false
	end

	local playersList: { Player } = {}
	for _, player in ipairs(Players:GetPlayers()) do
		if
			player:GetAttribute("IsSpectatorHost") ~= true
			and player.Character ~= nil
			and not ReviveService.IsDowned(player)
		then
			table.insert(playersList, player)
		end
	end
	if #playersList == 0 then
		return false
	end

	-- Инициатор или первый игрок становится Бегуном, затем Диспетчер и Координатор
	if initiator ~= nil then
		for i, p in ipairs(playersList) do
			if p == initiator and i ~= 1 then
				playersList[1], playersList[i] = playersList[i], playersList[1]
				break
			end
		end
	end

	if not RoundLifecycle.TryBegin("Warehouse") then
		return false
	end
	_active = true
	_deliveredCount = 0
	_carryingPlayer = nil
	_lockpickOpenFor = nil
	stopDecryptSession()
	_codeRevealedUntil = 0
	_roleTransitionHold = false
	_transitionSeq += 1
	_lastCrateSector = ""
	table.clear(_roles)
	table.clear(_usedCrateIndices)
	table.clear(_hidingState)
	table.clear(_activeCameras)
	_participants = playersList
	_rotationOrder = table.clone(playersList)
	_decoyReadyAt = { [1] = 0, [2] = 0, [3] = 0 }
	_sirensUsedCount = 0
	_roundStartedAt = RoundClock.Now()

	if _roundTrove ~= nil then
		_roundTrove:Clean()
	end
	_roundTrove = Trove.new()
	_roundTrove:Connect(Workspace:GetAttributeChangedSignal("Paused"), function()
		if _active and not RoundClock.IsPaused() then
			broadcastState(nil)
		end
	end)

	assignRolesForCycle(0)

	-- Изначально все ворота открыты (если нет Диспетчера — остаются открытыми)
	for i = 1, 4 do
		setGateOpen(i, true)
	end

	MonsterService.SetWarehouseMode(true)
	spawnNextCargoCrate(false)

	-- Обновляем тактическую карту (маркер Бегуна), проверяем 10с таймер кода и камеры каждые 0.35с
	_roundTrove:Add(task.spawn(function()
		while _active do
			RoundClock.Wait(0.35)
			if _active then
				if _lockpickOpenFor and not canWorkOnSeal(_lockpickOpenFor) then
					_lockpickOpenFor = nil
				end
				if
					_decryptOpenFor
					and (
						ReviveService.IsDowned(_decryptOpenFor)
						or _decryptOpenFor:GetAttribute("IsHiding")
					)
				then
					stopDecryptSession()
				end
				for p in pairs(_activeCameras) do
					if
						p.Parent == nil
						or _roles[p] ~= "Dispatcher"
						or ReviveService.IsDowned(p)
					then
						clearPlayerCamera(p)
					end
				end

				local now = RoundClock.Now()
				local codeExpiredNow = false
				if _codeRevealedUntil > 0 then
					if now >= _codeRevealedUntil then
						_codeRevealedUntil = 0
						if not _activeCrateCodeSolved then
							_activeCrateCode = generateCode()
							codeExpiredNow = true
						end
					end
					updateManifestSurface()
				end

				if codeExpiredNow then
					broadcastState({
						Notice = "Время кода истекло! Координатор должен расшифровать заново.",
					})
				else
					broadcastState(nil)
				end

				local roundElapsed = now - _roundStartedAt
				local noiseNow = NoiseService.GetLevel()
				if
					roundElapsed >= 25
					and noiseNow >= 35
					and _gateStates[1]
					and _gateStates[2]
					and _gateStates[3]
					and _gateStates[4]
				then
					local dispatchers = getPlayersWithRole("Dispatcher")
					if #dispatchers > 0 then
						DialogueService.TriggerHint("Warehouse_Gates", dispatchers, 55)
					end
				elseif roundElapsed >= 35 and _sirensUsedCount == 0 and noiseNow >= 50 then
					local coordinators = getPlayersWithRole("Coordinator")
					if #coordinators > 0 then
						DialogueService.TriggerHint("Warehouse_Sirens", coordinators, 55)
					end
				end
			end
		end
	end))

	return true
end

function WarehouseMinigameService.Abort()
	finishRound(false, "Смена на складе отменена")
end

function WarehouseMinigameService.ForceComplete()
	if _active then
		finishRound(true, "Склад засчитан начальником смены!")
	end
end

function WarehouseMinigameService.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function WarehouseMinigameService.Start()
	-- The watcher's breach also changes the physical gate. Keep the map and switches in sync.
	local warehouse = getWarehouseFolder()
	local gates = warehouse and warehouse:FindFirstChild("Gates")
	for index = 1, 4 do
		local gate = gates and gates:FindFirstChild("WarehouseGate_" .. index)
		if gate then
			_serviceTrove:Connect(gate:GetAttributeChangedSignal("IsOpen"), function()
				local opened = gate:GetAttribute("IsOpen") == true
				if _active and opened ~= _gateStates[index] then
					setGateOpen(index, opened)
					broadcastState(nil)
				end
			end)
		end
	end
	local actionEvt = RemoteNames.GetEvent(RemoteNames.Events.MinigameAction)
	if actionEvt ~= nil then
		_serviceTrove:Connect(actionEvt.OnServerEvent, handleClientAction)
	end

	-- Подключаем точку входа у грузового лифта (Start_Sorting)
	local interactables = Workspace:FindFirstChild("Interactables")
	local startPart = if interactables ~= nil
		then interactables:FindFirstChild("Start_Sorting")
		else nil
	if startPart ~= nil then
		local prompt = startPart:FindFirstChildOfClass("ProximityPrompt")
		if prompt == nil then
			local p = Instance.new("ProximityPrompt")
			p.ActionText = "Спуститься на Склад #66"
			p.ObjectText = "Грузовой лифт"
			p.HoldDuration = 0
			p.MaxActivationDistance = 10
			p.ClickablePrompt = true
			p.Parent = startPart
			prompt = p
		else
			prompt.ActionText = "Спуститься на Склад #66"
			prompt.ObjectText = "Грузовой лифт"
			prompt.ClickablePrompt = true
		end
		if prompt ~= nil then
			_serviceTrove:Connect(prompt.Triggered, function(player: Player)
				if RoundClock.IsPaused() then
					return
				end
				if not _active and GameStateService.CanUseEntrance(player, "Warehouse") then
					WarehouseMinigameService.StartRound(player)
				end
			end)
		end
	end

	-- Подключаем интерактивные объекты склада
	local whInt = getInteractablesFolder()
	if whInt ~= nil then
		-- 4 пульта ворот в комнате Диспетчера
		for i = 1, 4 do
			local ctrl = whInt:FindFirstChild("GateControl_" .. i)
			local prompt = if ctrl ~= nil
				then ctrl:FindFirstChildOfClass("ProximityPrompt")
				else nil
			if prompt ~= nil then
				prompt.ClickablePrompt = true
				_serviceTrove:Connect(prompt.Triggered, function(player: Player)
					if RoundClock.IsPaused() then
						return
					end
					if
						not _active
						or _roles[player] ~= "Dispatcher"
						or ReviveService.IsDowned(player)
					then
						return
					end
					local now = RoundClock.Now()
					if now - (_lastGateToggle[player] or 0) < WH_CFG.GateToggleCooldownSeconds then
						return
					end
					_lastGateToggle[player] = now
					setGateOpen(i, not _gateStates[i])
					broadcastState(nil)
				end)
			end
		end

		-- 3 сирены-приманки в комнате Координатора
		for i = 1, 3 do
			local decoy = whInt:FindFirstChild("DecoyAlarm_" .. i)
			local prompt = if decoy ~= nil
				then decoy:FindFirstChildOfClass("ProximityPrompt")
				else nil
			if prompt ~= nil then
				prompt.ActionText =
					string.format("Приманка → Сектор %s", DECOY_TARGETS[i].Sector)
				prompt.ClickablePrompt = true
				_serviceTrove:Connect(prompt.Triggered, function(player: Player)
					if RoundClock.IsPaused() then
						return
					end
					triggerDecoyAlarm(player, i)
				end)
			end
		end

		-- Терминал накладных и дешифратор Координатора
		local term = whInt:FindFirstChild("ManifestTerminal")
		local termPrompt = if term ~= nil
			then term:FindFirstChildOfClass("ProximityPrompt")
			else nil
		if termPrompt ~= nil then
			termPrompt.ActionText = "Терминал и дешифровка кода"
			termPrompt.ClickablePrompt = true
			_serviceTrove:Connect(termPrompt.Triggered, function(player: Player)
				if RoundClock.IsPaused() then
					return
				end
				if
					_active
					and not _roleTransitionHold
					and _roles[player] == "Coordinator"
					and not ReviveService.IsDowned(player)
				then
					if
						_activeCrateCodeSolved
						or (_codeRevealedUntil > 0 and RoundClock.Now() < _codeRevealedUntil)
					then
						broadcastState({
							OpenTactical = true,
						})
					else
						startDecryptSession(player)
						broadcastState({
							OpenTactical = true,
							Notice = "Лови зелёную кнопку и не нажимай красную!",
						})
					end
				end
			end)
		end

		-- Мониторы камер видеонаблюдения в комнате Диспетчера
		local whFolder = getWarehouseFolder()
		local dispRoom = if whFolder ~= nil then whFolder:FindFirstChild("DispatcherRoom") else nil
		if dispRoom ~= nil then
			local camIdx = 0
			for _, desc in ipairs(dispRoom:GetDescendants()) do
				if desc:IsA("BasePart") and desc.Name == "Screen" then
					camIdx += 1
					local defaultCam = ((camIdx - 1) % 6) + 1
					local cPrompt = desc:FindFirstChildOfClass("ProximityPrompt")
					if cPrompt == nil then
						local p = Instance.new("ProximityPrompt")
						p.Name = "DispatcherCctvPrompt"
						p.HoldDuration = 0
						p.MaxActivationDistance = 10
						p.ClickablePrompt = true
						p.RequiresLineOfSight = false
						p.Parent = desc
						cPrompt = p
					end
					if cPrompt ~= nil then
						cPrompt.ActionText = "Смотреть камеры (CCTV)"
						cPrompt.ObjectText = "Монитор склада"
						_serviceTrove:Connect(cPrompt.Triggered, function(player: Player)
							if RoundClock.IsPaused() then
								return
							end
							if
								_active
								and _roles[player] == "Dispatcher"
								and not ReviveService.IsDowned(player)
							then
								setPlayerCamera(player, defaultCam)
								broadcastState(nil)
							end
						end)
					end
				end
			end
		end

		-- 8 шкафчиков для пряток
		for i = 1, 8 do
			local locker = whInt:FindFirstChild("HideLocker_" .. i)
			local prompt = if locker ~= nil
				then locker:FindFirstChildOfClass("ProximityPrompt")
				else nil
			if locker ~= nil and locker:IsA("BasePart") and prompt ~= nil then
				prompt.ActionText = "Спрятаться"
				prompt.ClickablePrompt = true
				_serviceTrove:Connect(prompt.Triggered, function(player: Player)
					if RoundClock.IsPaused() then
						return
					end
					toggleHideLocker(player, locker)
				end)
			end
		end

		-- Зона сдачи груза у лифта
		local dropoff = whInt:FindFirstChild("CargoDropoff")
		local dropPrompt = if dropoff ~= nil
			then dropoff:FindFirstChildOfClass("ProximityPrompt")
			else nil
		if dropPrompt ~= nil then
			dropPrompt.ActionText = "Сдать посылку"
			dropPrompt.ObjectText = "Грузовой лифт"
			dropPrompt.ClickablePrompt = true
			_serviceTrove:Connect(dropPrompt.Triggered, handleDropoff)
		end
	end

	_serviceTrove:Connect(ReviveService.AllPlayersDowned, function()
		if _active then
			local lossBonus = WH_CFG.LossBaseTokens + _deliveredCount * WH_CFG.LossTokensPerDelivery
			finishRound(
				false,
				string.format(
					"Команда обморожена — утешительные +%d тал.",
					lossBonus
				)
			)
		end
	end)

	_serviceTrove:Connect(Players.PlayerRemoving, function(player: Player)
		_lastGateToggle[player] = nil
		_lastActionTime[player] = nil
		handleParticipantRemoved(player)
	end)

	updateManifestSurface()
end

function WarehouseMinigameService.Destroy()
	if _roundTrove ~= nil then
		_roundTrove:Clean()
		_roundTrove = nil
	end
	_serviceTrove:Clean()
end

return WarehouseMinigameService
