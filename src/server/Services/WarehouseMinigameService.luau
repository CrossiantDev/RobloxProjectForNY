--!strict

local RoundClock = require(script.Parent.Parent.Util.RoundClock)
local CombatGeometry = require(script.Parent.Parent.Util.CombatGeometry)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterPlayer = game:GetService("StarterPlayer")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local MinigameConfig = require(ReplicatedStorage.Shared.Config.MinigameConfig)
local ClampTiming = require(ReplicatedStorage.Shared.Util.ClampTiming)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Trove = require(ReplicatedStorage.Packages.Trove)

local DialogueService = require(script.Parent.DialogueService)
local EconomyService = require(script.Parent.EconomyService)
local RoundLifecycle = require(script.Parent.Parent.Util.RoundLifecycle)
local WarehouseRoute = require(script.Parent.Parent.Util.WarehouseRoute)
local ElevatorService = require(script.Parent.ElevatorService)
local ParcelHall = require(script.Parent.Parent.Util.ParcelHall)
local GameStateService = require(script.Parent.GameStateService)
local MonsterService = require(script.Parent.MonsterService)
local NoiseService = require(script.Parent.NoiseService)
local RagdollService = require(script.Parent.RagdollService)
local ReviveService = require(script.Parent.ReviveService)
local WarehouseLives = require(script.Parent.Parent.Util.WarehouseLives)

export type WarehouseRole = "Runner" | "Dispatcher" | "Coordinator"

type CargoPointInfo = {
	Index: number,
	Part: BasePart,
	Sector: string,
}

type MonsterSnapshot = {
	Time: number,
	Sector: string,
	State: string,
}

local WarehouseMinigameService = {}

local WH_CFG = MinigameConfig.Warehouse
local WH_MIN_X = -297
local WH_WIDTH_X = 461
local WH_MIN_Z = -1046
local WH_DEPTH_Z = 760

-- Coordinator observes the monster with a fixed server-side delay; the
-- dispatcher sees the live state.
local MONSTER_COORDINATOR_DELAY_SECONDS = 6
local MONSTER_HISTORY_SECONDS = 20
local MONSTER_SAMPLE_INTERVAL = 0.1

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
local _roleCycle = 0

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
local _monsterHistory: { MonsterSnapshot } = {}

local _decoyReadyAt: { [number]: number } = { [1] = 0, [2] = 0, [3] = 0 }
local _sirensUsedCount = 0
local _roundStartedAt = 0
local _gateStates: { [number]: boolean } = { [1] = true, [2] = true, [3] = true, [4] = true }
local _lastGateToggle: { [Player]: number } = {}
local _lastActionTime: { [Player]: number } = {}
local _hidingState: { [Player]: { Locker: BasePart, ExitCFrame: CFrame } } = {}
local _lockerAir: { [Player]: number } = {}
local _lockerDoorClosed: { [BasePart]: CFrame } = {}
local _lockerDoorSeq: { [BasePart]: number } = {}
local LOCKER_AIR_DRAIN_PER_SEC = 6.8
local LOCKER_AIR_RECOVER_PER_SEC = 14.0
local LOCKER_MONSTER_NEAR_DIST = 44
local _lockpickOpenFor: Player? = nil
local _clampId = 0
local _clampOrigin = 0
local _zoneStart = 0
local _decryptOpenFor: Player? = nil
local _decryptProgress = 0
local _decryptMode = "Signal"
local _decryptModeCycle = 0
local _decryptSeqCells: { number } = {}
local _decryptRelayState: { number } = { 0, 0, 0, 0 }
local _decryptRelayTarget: { number } = { 1, 0, 1, 0 }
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
local _lastCameraScan: {
	[Player]: { RunnerCams: { number }, MonsterCams: { number }, At: number },
} =
	{}
local _lastCameraScanAt: { [Player]: number } = {}
local CAMERA_SCAN_COOLDOWN = 1.5
local CAMERA_SCAN_RANGE = 96
local CAMERA_SCAN_NEAREST_MAX = 150
local CAMERA_SCAN_TTL = 6.5
local _briefing = false
local _descending = false
local _breached = false
local _breachSeq = 0
type PostHold = {
	Character: Model,
	Root: BasePart,
	Anchored: boolean,
	WalkSpeed: number,
	JumpPower: number,
	JumpHeight: number,
}
local _postHolds: { [Player]: PostHold } = {}
local _breachFrozen: { [Player]: BasePart } = {}
local _hookedChars: { [Model]: boolean } = {}
local _pendingRespawnRestore: { [Player]: { Token: any, Cargo: boolean } } = {}
local hookCharacter: (Player, Model?) -> ()

local _codeIssuedSpoken = false
local _lastCloseWarnAt = 0

local function playSirenReactionIfMonsterNear()
	-- Only trigger F_WH07 when the pursuer actually exists.
	local mPos = MonsterService.GetPosition()
	if mPos ~= nil then
		DialogueService.PlayVoice("F_WH07", {
			Targets = _participants,
			Priority = DialogueService.Priority.Hint,
			CooldownKey = "WH_F07",
			CooldownSec = 35,
			Portrait = "KioskSmug",
		})
	end
end

local function isMonsterNearGate(gateIndex: number): boolean
	local mPos = MonsterService.GetPosition()
	if mPos == nil then
		return false
	end
	local map = Workspace:FindFirstChild("Map")
	local wh = if map ~= nil then map:FindFirstChild("Warehouse") else nil
	local gates = if wh ~= nil then wh:FindFirstChild("Gates") else nil
	local gate = if gates ~= nil then gates:FindFirstChild("Gate_" .. tostring(gateIndex)) else nil
	if gate == nil then
		return false
	end
	local gPos = if gate:IsA("BasePart")
		then gate.Position
		elseif gate:IsA("Model") then gate:GetPivot().Position
		else nil
	if gPos == nil then
		return false
	end
	return (Vector3.new(mPos.X, 0, mPos.Z) - Vector3.new(gPos.X, 0, gPos.Z)).Magnitude <= 26
end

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

local function sampleMonsterSnapshot(now: number)
	local pos = MonsterService.GetPosition()
	table.insert(
		_monsterHistory,
		{
			Time = now,
			Sector = if pos ~= nil then getSectorFromPos(pos) else "?",
			State = MonsterService.GetState(),
		} :: MonsterSnapshot
	)
	local cutoff = now - MONSTER_HISTORY_SECONDS
	while #_monsterHistory > 0 and _monsterHistory[1].Time < cutoff do
		table.remove(_monsterHistory, 1)
	end
end

local function getDelayedMonsterSnapshot(now: number): (string, string)
	local targetTime = now - MONSTER_COORDINATOR_DELAY_SECONDS
	local chosen: MonsterSnapshot? = nil
	for _, snapshot in ipairs(_monsterHistory) do
		if snapshot.Time <= targetTime then
			chosen = snapshot
		else
			break
		end
	end
	if chosen == nil then
		-- Until a full six-second-old snapshot exists, report unknown instead of fresher data.
		return "?", ""
	end
	return chosen.Sector, chosen.State
end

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
		local focusPos = camPart.Position
		task.spawn(function()
			pcall(function()
				player:RequestStreamAroundAsync(focusPos, 1.5)
			end)
		end)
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

local function getRoleSpawn(role: WarehouseRole): BasePart?
	local spawns = Workspace:FindFirstChild("Spawns")
	local point = if spawns ~= nil then spawns:FindFirstChild("Warehouse_Spawn_" .. role) else nil
	return if point ~= nil and point:IsA("BasePart") then point else nil
end

local function isInputBlocked(): boolean
	return _briefing or _descending or _breached
end

local function releasePostHold(player: Player)
	local hold = _postHolds[player]
	if hold == nil then
		return
	end
	_postHolds[player] = nil
	local char = player.Character
	if char ~= nil and hold.Character == char then
		local root = char:FindFirstChild("HumanoidRootPart")
		if root ~= nil and root:IsA("BasePart") then
			root.Anchored = hold.Anchored
			root.AssemblyLinearVelocity = Vector3.zero
		end
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum ~= nil then
			local speed = WH_CFG.DefaultWalkSpeed * getSpeedMultiplier(player)
			if _carryingPlayer == player then
				local carryAttr = Workspace:GetAttribute("Bal_S1_CarrySpeed")
				local carryMult = if typeof(carryAttr) == "number" then carryAttr else 1.0
				speed = WH_CFG.CarryWalkSpeed * carryMult * getSpeedMultiplier(player)
			end
			hum.WalkSpeed = speed
			hum.JumpPower = if hold.JumpPower > 0 then hold.JumpPower else 50
			hum.JumpHeight = if hold.JumpHeight > 0 then hold.JumpHeight else hum.JumpHeight
		end
	end
end

local function releaseAllPostHolds()
	for _, p in ipairs(_participants) do
		releasePostHold(p)
	end
	table.clear(_postHolds)
end

local function applyPostHold(player: Player)
	if not _active or _briefing or _descending or _breached then
		return
	end
	local role = _roles[player]
	if role == nil or role == "Runner" then
		return
	end
	local char = player.Character
	if char == nil then
		return
	end
	local root = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	if root == nil or not root:IsA("BasePart") or hum == nil then
		return
	end
	local existing = _postHolds[player]
	if existing ~= nil and existing.Character ~= char then
		_postHolds[player] = nil
		existing = nil
	end
	if existing == nil then
		_postHolds[player] = {
			Character = char,
			Root = root,
			Anchored = root.Anchored,
			WalkSpeed = hum.WalkSpeed,
			JumpPower = hum.JumpPower,
			JumpHeight = hum.JumpHeight,
		}
	end
	if hum.Health > 0 then
		root.Anchored = true
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
		hum.WalkSpeed = 0
		hum.JumpPower = 0
		hum.JumpHeight = 0
	end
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

local function pulseLockerDoor(locker: BasePart)
	local visual = locker:FindFirstChild("LockerVisual")
	local doorModel = if visual ~= nil then visual:FindFirstChild("DoorModel") else nil
	if doorModel == nil or not doorModel:IsA("Model") or doorModel.PrimaryPart == nil then
		return
	end
	local closedCF = _lockerDoorClosed[locker]
	if closedCF == nil then
		closedCF = doorModel:GetPivot()
		_lockerDoorClosed[locker] = closedCF
	end
	local openDeg = locker:GetAttribute("DoorOpenAngle")
	local openRad = math.rad(if typeof(openDeg) == "number" then openDeg else 82)
	local seq = (_lockerDoorSeq[locker] or 0) + 1
	_lockerDoorSeq[locker] = seq

	task.spawn(function()
		-- Быстрое открытие двери (0.18 с), короткая пауза (0.12 с), закрытие (0.24 с)
		local stepsOpen = 7
		for s = 1, stepsOpen do
			if _lockerDoorSeq[locker] ~= seq or doorModel.Parent == nil then
				return
			end
			local a = s / stepsOpen
			local eased = 1 - (1 - a) * (1 - a)
			doorModel:PivotTo(closedCF * CFrame.Angles(0, openRad * eased, 0))
			task.wait(0.025)
		end
		task.wait(0.12)
		local stepsClose = 9
		for s = 1, stepsClose do
			if _lockerDoorSeq[locker] ~= seq or doorModel.Parent == nil then
				return
			end
			local a = s / stepsClose
			local eased = 1 - (1 - a) * (1 - a)
			doorModel:PivotTo(closedCF * CFrame.Angles(0, openRad * (1 - eased), 0))
			task.wait(0.025)
		end
		if _lockerDoorSeq[locker] == seq and doorModel.Parent ~= nil then
			doorModel:PivotTo(closedCF)
		end
	end)
end

local function unhidePlayer(player: Player)
	local state = _hidingState[player]
	if state == nil then
		return
	end
	_hidingState[player] = nil
	player:SetAttribute("IsHiding", false)
	player:SetAttribute("HidingLockerName", "")
	player:SetAttribute("LockerMonsterNear", false)
	pulseLockerDoor(state.Locker)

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
	if not _active or isInputBlocked() or ReviveService.IsDowned(player) then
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

	local exitCf = CFrame.new(
		locker.Position + locker.CFrame.LookVector * 4.2 - Vector3.new(0, 1.5, 0),
		locker.Position + locker.CFrame.LookVector * 10 - Vector3.new(0, 1.5, 0)
	)
	_hidingState[player] = {
		Locker = locker,
		ExitCFrame = exitCf,
	}
	if _lockerAir[player] == nil or _lockerAir[player] < 20 then
		_lockerAir[player] = 100
	end
	player:SetAttribute("IsHiding", true)
	player:SetAttribute("HidingLockerName", locker.Name)
	player:SetAttribute("LockerAir", math.floor(_lockerAir[player] + 0.5))
	player:SetAttribute("LockerMonsterNear", false)
	pulseLockerDoor(locker)

	hum.WalkSpeed = 0
	hum.JumpPower = 0
	root.Anchored = true
	char:PivotTo(
		CFrame.lookAt(
			Vector3.new(locker.Position.X, locker.Position.Y - 1.5, locker.Position.Z),
			Vector3.new(locker.Position.X, locker.Position.Y - 1.5, locker.Position.Z)
				+ locker.CFrame.LookVector
		)
	)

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
		or isInputBlocked()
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

local function closeSealSession()
	_lockpickOpenFor = nil
	if #_participants > 1 and _activeCrateCodeSolved then
		_activeCrateCodeSolved = false
		_codeRevealedUntil = 0
	end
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
	local now = RoundClock.Now()
	local monsterSector: string? = nil
	local monsterState: string? = nil
	local monsterDelayed = isCoordinator
	if isCoordinator then
		monsterSector, monsterState = getDelayedMonsterSnapshot(now)
	elseif not isDispatcher then
		local monsterPos = MonsterService.GetPosition()
		monsterSector = if monsterPos ~= nil then getSectorFromPos(monsterPos) else "?"
		monsterState = MonsterService.GetState()
	end
	local monsterDelaySeconds = if monsterDelayed then MONSTER_COORDINATOR_DELAY_SECONDS else 0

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
	local runnerAtSeal = _lockpickOpenFor ~= nil
	local clampReady = _activeCrateCodeSolved and runnerAtSeal
	local needsCode = runnerAtSeal and not _activeCrateCodeSolved
	local gatesCopy = { _gateStates[1], _gateStates[2], _gateStates[3], _gateStates[4] }
	local activeCam = if isDispatcher then (_activeCameras[player] or 0) else 0
	local scanInfo = if isDispatcher then _lastCameraScan[player] else nil
	local cameraScan: { [string]: any }? = nil
	if scanInfo ~= nil and now - scanInfo.At <= CAMERA_SCAN_TTL then
		cameraScan = {
			RunnerCams = table.clone(scanInfo.RunnerCams),
			MonsterCams = table.clone(scanInfo.MonsterCams),
			Seq = scanInfo.At,
		}
	end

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
		RunnerSector = if isCoordinator then nil else runnerSector,
		RunnerStatus = if isCoordinator then nil else runnerStatus,
		RunnerNormX = if isDispatcher then runnerNormX else nil,
		RunnerNormY = if isDispatcher then runnerNormY else nil,
		MonsterSector = if isDispatcher then nil else monsterSector,
		MonsterState = if isDispatcher then nil else monsterState,
		MonsterDelaySeconds = if isDispatcher then 0 else monsterDelaySeconds,
		MonsterDelayed = if isDispatcher then false else monsterDelayed,
		Gates = gatesCopy,
		DecoyCooldowns = decoyCooldowns,
		HasCoordinator = hasCoordinator,
		ActiveCamera = activeCam,
		CameraScan = cameraScan,
		LockpickOpen = _lockpickOpenFor == player,
		RunnerAtSeal = runnerAtSeal,
		ClampReady = clampReady,
		NeedsCode = needsCode,
		ClampId = if ownsClamp then _clampId else nil,
		ClampOrigin = if ownsClamp then RoundClock.ToServerTime(_clampOrigin) else nil,
		ZoneStart = if ownsClamp then _zoneStart else nil,
		DecryptBusy = _decryptOpenFor ~= nil and _decryptOpenFor ~= player,
		DecryptOpen = (_decryptOpenFor == player and isCoordinator and not _activeCrateCodeSolved),
		DecryptMode = if _decryptOpenFor == player then _decryptMode else "Signal",
		DecryptProgress = _decryptProgress,
		DecryptRequired = if _decryptMode == "Signal" then (WH_CFG.DecryptTapsRequired or 5) else 4,
		DecryptGreen = if _decryptOpenFor == player then _decryptGreenCell else 0,
		DecryptReds = decryptReds,
		DecryptSeqCells = if _decryptOpenFor == player and _decryptMode == "Sequence"
			then table.clone(_decryptSeqCells)
			else nil,
		DecryptRelayState = if _decryptOpenFor == player and _decryptMode == "Relays"
			then table.clone(_decryptRelayState)
			else nil,
		DecryptRelayTarget = if _decryptOpenFor == player and _decryptMode == "Relays"
			then table.clone(_decryptRelayTarget)
			else nil,
		RoleTransitionHold = _roleTransitionHold,
		Breached = _breached,
		BreachAt = Workspace:GetAttribute("WarehouseBreachAt"),
		Briefing = _briefing,
		BriefingUntil = if _briefing then Workspace:GetAttribute("WarehouseBriefingUntil") else nil,
		Lives = WarehouseLives.GetLives(),
		MaxLives = WarehouseLives.MaxLives,
		CanDebugSwitchRoles = RunService:IsStudio(),
	}
end

local function broadcastState(extraEvent: { [string]: any }?)
	local evt = RemoteNames.GetEvent(RemoteNames.Events.MinigameStateChanged)
	if evt == nil then
		return
	end
	for _, player in ipairs(Players:GetPlayers()) do
		if player:GetAttribute("IsSpectatorHost") or (_active and not _roles[player]) then
			continue
		end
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

local DECRYPT_MODES: { string } = { "Signal", "Sequence", "Relays" }

local function setupSequenceDecrypt()
	table.clear(_decryptSeqCells)
	local pool: { number } = {}
	local gridSize = WH_CFG.DecryptGridSize or 9
	for i = 1, gridSize do
		table.insert(pool, i)
	end
	for _ = 1, 4 do
		if #pool == 0 then
			break
		end
		local pick = math.random(1, #pool)
		table.insert(_decryptSeqCells, pool[pick])
		table.remove(pool, pick)
	end
end

local function countRelayMatches(): number
	local matches = 0
	for i = 1, 4 do
		if _decryptRelayState[i] == _decryptRelayTarget[i] then
			matches += 1
		end
	end
	return matches
end

local function setupRelaysDecrypt()
	for i = 1, 4 do
		_decryptRelayTarget[i] = math.random(0, 1)
		_decryptRelayState[i] = math.random(0, 1)
	end
	-- Гарантируем, что минимум 2 тумблера требуют переключения
	if countRelayMatches() >= 3 then
		_decryptRelayState[1] = 1 - _decryptRelayTarget[1]
		_decryptRelayState[3] = 1 - _decryptRelayTarget[3]
	end
	_decryptProgress = countRelayMatches()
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
	_decryptModeCycle = (_decryptModeCycle % #DECRYPT_MODES) + 1
	_decryptMode = DECRYPT_MODES[_decryptModeCycle]

	if _decryptMode == "Sequence" then
		setupSequenceDecrypt()
		return
	elseif _decryptMode == "Relays" then
		setupRelaysDecrypt()
		return
	end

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

local function generateCode(previous: string?): string
	local code = ""
	repeat
		local digits = {}
		for _ = 1, WH_CFG.CodeLength do
			table.insert(digits, tostring(math.random(1, 9)))
		end
		code = table.concat(digits, "")
	until code ~= (previous or "")
	return code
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
	_activeCrateCode = generateCode(_activeCrateCode)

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
			if #_participants == 1 then
				enableSoloSeal()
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
	if not _active or isInputBlocked() or _roles[player] ~= "Coordinator" then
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
	playSirenReactionIfMonsterNear()
	MonsterService.LureTo(target.Position)

	broadcastState({
		Notice = string.format(
			"Сирена-приманка в Секторе %s!",
			target.Sector
		),
	})
end

-- Use the actual role order for both streaming the landing and spawning the
-- crew. With two passengers the second one goes to the remote control room.
local function roleForSlot(slot: number, count: number): WarehouseRole
	if slot == 1 then
		return "Runner"
	end
	return if slot == 2 and count >= 3 then "Dispatcher" else "Coordinator"
end

local function warehouseLandings(count: number): { BasePart }
	local spawns = Workspace:FindFirstChild("Spawns")
	local destinations: { BasePart } = {}
	for slot = 1, count do
		local role = roleForSlot(slot, count)
		local point = spawns and spawns:FindFirstChild("Warehouse_Spawn_" .. role)
		if not point or not point:IsA("BasePart") then
			return {}
		end
		table.insert(destinations, point)
	end
	return destinations
end

local function assignRolesForCycle(stepIndex: number, allowTeleport: boolean?): Player?
	for player in pairs(_hidingState) do
		unhidePlayer(player)
	end
	for _, p in ipairs(_participants) do
		releasePostHold(p)
	end
	table.clear(_postHolds)
	_lockpickOpenFor = nil
	_activeCrateCodeSolved = false
	stopDecryptSession()
	_codeRevealedUntil = 0
	for _, p in ipairs(_participants) do
		clearPlayerCamera(p)
	end
	local shouldTeleport = allowTeleport ~= false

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

	local shift = stepIndex % n
	local assigned: { WarehouseRole } = {}
	local runnerIdx = 1
	for idx = 1, n do
		local slot = ((idx - 1 + n - shift) % n) + 1
		local role = roleForSlot(slot, n)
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
			shouldTeleport
			and targetSpawn ~= nil
			and player.Character ~= nil
			and not ReviveService.IsDowned(player)
		then
			player.Character:PivotTo(targetSpawn.CFrame + Vector3.new(0, 3, (count - 1) * 3.5))
		end
	end

	if shouldTeleport then
		for _, player in ipairs(liveOrder) do
			applyPostHold(player)
			hookCharacter(player, player.Character)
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
	_breachSeq += 1
	_briefing = false
	_descending = false
	_breached = false
	_roleTransitionHold = false
	_lockpickOpenFor = nil
	_activeCrateCodeSolved = false
	stopDecryptSession()
	_codeRevealedUntil = 0
	table.clear(_monsterHistory)
	WarehouseLives.EndRound()
	table.clear(_pendingRespawnRestore)

	for player in pairs(_hidingState) do
		unhidePlayer(player)
	end
	for _, p in ipairs(_participants) do
		releasePostHold(p)
		local frozenRoot = _breachFrozen[p]
		if frozenRoot ~= nil and frozenRoot.Parent ~= nil then
			frozenRoot.Anchored = false
			frozenRoot.AssemblyLinearVelocity = Vector3.zero
		end
		clearPlayerCamera(p)
		if RagdollService.IsRagdolled(p) then
			RagdollService.Unragdoll(p)
		end
	end
	table.clear(_postHolds)
	table.clear(_breachFrozen)
	table.clear(_hookedChars)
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
			player:SetAttribute("IsHiding", false)
			player:SetAttribute("IsCarryingCargo", false)
			local char = player.Character
			if char ~= nil then
				local root = char:FindFirstChild("HumanoidRootPart")
				if root ~= nil and root:IsA("BasePart") then
					root.Anchored = false
					root.AssemblyLinearVelocity = Vector3.zero
				end
				local hum = char:FindFirstChildOfClass("Humanoid")
				if hum ~= nil then
					hum.Health = hum.MaxHealth
					hum.WalkSpeed = WH_CFG.DefaultWalkSpeed * getSpeedMultiplier(player)
					hum.JumpPower = StarterPlayer.CharacterJumpPower
					hum.JumpHeight = StarterPlayer.CharacterJumpHeight
				end
				char:PivotTo(CFrame.new(returnPos + Vector3.new((index - 2) * 3.5, 0, 0)))
			end
		end
	end

	local finishedParticipants = table.clone(_participants)
	table.clear(_roles)
	table.clear(_participants)
	table.clear(_rotationOrder)
	table.clear(_activeCameras)
	table.clear(_lastCameraScan)
	table.clear(_lastCameraScanAt)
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

local function restoreRunnerInPlace(player: Player, char: Model, token: any, cargoLost: boolean)
	if not _active or _breached or isInputBlocked() or _roles[player] ~= "Runner" then
		return
	end
	if player.Parent ~= Players or player.Character ~= char then
		return
	end
	RagdollService.Unragdoll(player)
	local root = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum ~= nil then
		hum.Health = hum.MaxHealth
		hum.WalkSpeed = WH_CFG.DefaultWalkSpeed * getSpeedMultiplier(player)
		hum.JumpPower = StarterPlayer.CharacterJumpPower
		hum.JumpHeight = StarterPlayer.CharacterJumpHeight
	end
	if root ~= nil and root:IsA("BasePart") then
		root.Anchored = false
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
		local spawn = getRoleSpawn("Runner")
		if spawn ~= nil then
			char:PivotTo(spawn.CFrame + Vector3.new(0, 3, 0))
		end
	end
	player:SetAttribute("IsDowned", false)
	player:SetAttribute("IsCarryingCargo", false)
	WarehouseLives.ReleaseToken(token)
	hookCharacter(player, char)
	if
		cargoLost
		and _active
		and not _breached
		and not _roleTransitionHold
		and not _activeCrateModel
		and not _carryingPlayer
	then
		spawnNextCargoCrate(true)
	end
	broadcastState({ Notice = "Бегун возвращён на смену" })
end

local function restoreNewRunnerCharacter(
	player: Player,
	char: Model,
	token: any,
	cargoLost: boolean
)
	task.spawn(function()
		local root = char:WaitForChild("HumanoidRootPart", 5)
		local hum = char:WaitForChild("Humanoid", 5)
		if
			not _active
			or _breached
			or isInputBlocked()
			or _roles[player] ~= "Runner"
			or player.Character ~= char
		then
			return
		end
		if hum ~= nil and hum:IsA("Humanoid") then
			hum.Health = hum.MaxHealth
			hum.WalkSpeed = WH_CFG.DefaultWalkSpeed * getSpeedMultiplier(player)
			hum.JumpPower = StarterPlayer.CharacterJumpPower
			hum.JumpHeight = StarterPlayer.CharacterJumpHeight
		end
		if root ~= nil and root:IsA("BasePart") then
			root.Anchored = false
			root.AssemblyLinearVelocity = Vector3.zero
			local spawn = getRoleSpawn("Runner")
			if spawn ~= nil then
				char:PivotTo(spawn.CFrame + Vector3.new(0, 3, 0))
			end
		end
		player:SetAttribute("IsDowned", false)
		player:SetAttribute("IsCarryingCargo", false)
		WarehouseLives.ReleaseToken(token)
		hookCharacter(player, char)
		if
			cargoLost
			and _active
			and not _breached
			and not _roleTransitionHold
			and not _activeCrateModel
			and not _carryingPlayer
		then
			spawnNextCargoCrate(true)
		end
		broadcastState(nil)
	end)
end

local function freezeForBreach(player: Player)
	local char = player.Character
	if char == nil then
		return
	end
	local root = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	if root ~= nil and root:IsA("BasePart") then
		_breachFrozen[player] = root
		root.Anchored = true
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
	end
	if hum ~= nil then
		hum.WalkSpeed = 0
		hum.JumpPower = 0
		hum.JumpHeight = 0
	end
end

local function startBreach()
	if _breached or not _active then
		return
	end
	_breached = true
	_breachSeq += 1
	local seq = _breachSeq
	_transitionSeq += 1
	_roleTransitionHold = false
	_lockpickOpenFor = nil
	_activeCrateCodeSolved = false
	stopDecryptSession()
	_codeRevealedUntil = 0
	for hPlayer in pairs(_hidingState) do
		unhidePlayer(hPlayer)
	end
	for _, p in ipairs(_participants) do
		clearPlayerCamera(p)
		freezeForBreach(p)
	end
	if Workspace:GetAttribute("WarehouseBreachAt") == nil then
		Workspace:SetAttribute("WarehouseBreachAt", Workspace:GetServerTimeNow())
	end
	MonsterService.StartWarehouseBreach(WarehouseLives.BreachDuration)
	broadcastState({
		Breached = true,
		BreachAt = Workspace:GetAttribute("WarehouseBreachAt"),
		Notice = "Бегун погиб! Дежурный прорвался на склад — смена провалена.",
	})
	task.spawn(function()
		RoundClock.Wait(WarehouseLives.BreachDuration)
		if _active and _breached and _breachSeq == seq then
			finishRound(false, "Склад захвачен — смена провалена")
		end
	end)
end

local function handleRunnerLethal(player: Player, token: any): boolean
	if not _active then
		return false
	end
	if _breached then
		return true
	end
	if isInputBlocked() then
		return false
	end
	if _roles[player] ~= "Runner" then
		return false
	end
	local livesLeft, breachedNow, changed = WarehouseLives.Deduct(token)
	if not changed then
		return true
	end
	if _hidingState[player] ~= nil then
		unhidePlayer(player)
	end
	if _lockpickOpenFor == player then
		closeSealSession()
	end
	if _decryptOpenFor == player then
		stopDecryptSession()
	end
	local cargoLost = false
	if _carryingPlayer == player then
		_carryingPlayer = nil
		player:SetAttribute("IsCarryingCargo", false)
		clearCarryProp()
		cargoLost = true
	end
	WarehouseLives.GrantSafe(player, WarehouseLives.SafeSeconds)
	if breachedNow or livesLeft <= 0 then
		startBreach()
		return true
	end
	local char = player.Character
	if typeof(token) == "Instance" and (token :: Instance):IsA("Model") then
		char = token :: Model
	end
	local hum = if char ~= nil then char:FindFirstChildOfClass("Humanoid") else nil
	local isDead = hum == nil or hum.Health <= 0

	-- В коопе (>=2 игроков) смерть Бегуна ротирует роли так же, как доставка посылки.
	if #_participants >= 2 and _roundTrove ~= nil then
		_transitionSeq += 1
		local seq = _transitionSeq
		_roleTransitionHold = true
		_lockpickOpenFor = nil
		_activeCrateCodeSolved = false
		stopDecryptSession()
		_codeRevealedUntil = 0

		-- Let the Runner finisher animation play to completion underneath «УВОЛЕН»
		-- before cutting to the role-transition curtain or resetting the monster.
		local finishTail = math.max(
			0.15,
			GameConfig.MONSTER_FINISHER_DURATION - GameConfig.MONSTER_FINISHER_IMPACT_DELAY + 0.12
		)
		_roundTrove:Add(task.spawn(function()
			RoundClock.Wait(finishTail)
			if not _active or _breached or _transitionSeq ~= seq then
				return
			end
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
				Notice = string.format(
					"Бегун выбит! Жизней склада: %d — смена ролей.",
					livesLeft
				),
			})

			RoundClock.Wait(0.55)
			if not _active or _breached or _transitionSeq ~= seq then
				return
			end
			if isDead and player.Parent == Players then
				pcall(function()
					player:LoadCharacter()
				end)
				RoundClock.Wait(0.35)
				if not _active or _breached or _transitionSeq ~= seq then
					return
				end
			else
				RagdollService.Unragdoll(player)
				if char ~= nil and hum ~= nil and hum.Health > 0 then
					hum.Health = hum.MaxHealth
					hum.PlatformStand = false
				end
			end
			for i = 1, 4 do
				setGateOpen(i, true)
			end
			MonsterService.ResetToFarWaypoint()
			_roleCycle += 1
			local nextRunner = assignRolesForCycle(_roleCycle, true)
			if nextRunner ~= nil then
				WarehouseLives.GrantSafe(nextRunner, WarehouseLives.SafeSeconds)
			end
			local nextRunnerName = if nextRunner ~= nil then nextRunner.DisplayName else "?"
			if cargoLost then
				spawnNextCargoCrate(true)
			end
			broadcastState({
				TransitionPhase = "ShowText",
				RoleTransitionHold = true,
				TransitionBanner = {
					Delivered = _deliveredCount,
					Total = WH_CFG.TargetDeliveries,
					NextRunner = nextRunnerName,
				},
			})
			-- Give time after «УВОЛЕН» (2.8s) clears so the next-runner banner is readable.
			RoundClock.Wait(3.2)
			if not _active or _breached or _transitionSeq ~= seq then
				return
			end
			_roleTransitionHold = false
			releaseAllPostHolds()
			broadcastState({
				TransitionPhase = "FadeOut",
				RoleTransitionHold = false,
			})
		end))
		return true
	end

	if char == nil then
		return true
	end
	local soloTail = math.max(
		0.35,
		GameConfig.MONSTER_FINISHER_DURATION - GameConfig.MONSTER_FINISHER_IMPACT_DELAY + 0.12
	)
	broadcastState({
		Notice = string.format("Бегун выбит! Жизней склада: %d", livesLeft),
	})
	if isDead then
		local expectedChar = char
		local rawToken = token
		RoundLifecycle.Delay(soloTail, function()
			if
				not _active
				or _breached
				or isInputBlocked()
				or _roles[player] ~= "Runner"
				or player.Parent ~= Players
			then
				return
			end
			MonsterService.ResetToFarWaypoint()
			if player.Character ~= expectedChar then
				local current = player.Character
				if current ~= nil then
					restoreNewRunnerCharacter(player, current, rawToken, cargoLost)
				end
				return
			end
			_pendingRespawnRestore[player] = { Token = rawToken, Cargo = cargoLost }
			local ok = pcall(function()
				player:LoadCharacter()
			end)
			if not ok then
				_pendingRespawnRestore[player] = nil
			end
		end)
	else
		local expectedChar = char
		local rawToken = token
		RoundLifecycle.Delay(math.max(0.9, soloTail), function()
			if
				not _active
				or _breached
				or isInputBlocked()
				or _roles[player] ~= "Runner"
				or player.Parent ~= Players
			then
				return
			end
			MonsterService.ResetToFarWaypoint()
			if player.Character ~= expectedChar then
				local current = player.Character
				if current ~= nil then
					restoreNewRunnerCharacter(player, current, rawToken, cargoLost)
				end
				return
			end
			restoreRunnerInPlace(player, expectedChar, rawToken, cargoLost)
		end)
	end
	return true
end

hookCharacter = function(player: Player, char: Model?)
	local target = char or player.Character
	if target == nil or _hookedChars[target] then
		return
	end
	local hum = target:FindFirstChildOfClass("Humanoid")
	if hum == nil then
		task.spawn(function()
			target:WaitForChild("Humanoid", 5)
			if _active then
				hookCharacter(player, target)
			end
		end)
		return
	end
	if _roundTrove == nil then
		return
	end
	_hookedChars[target] = true
	_roundTrove:Connect(hum.Died, function()
		if not _active or isInputBlocked() then
			return
		end
		if _roles[player] ~= "Runner" then
			return
		end
		handleRunnerLethal(player, target)
	end)
end

local function onWarehouseCharacterAdded(player: Player, char: Model)
	_postHolds[player] = nil
	_breachFrozen[player] = nil
	if not _active then
		return
	end
	local pending = _pendingRespawnRestore[player]
	if pending ~= nil then
		_pendingRespawnRestore[player] = nil
		if not isInputBlocked() and not _breached and _roles[player] == "Runner" then
			restoreNewRunnerCharacter(player, char, pending.Token, pending.Cargo)
		end
		return
	end
	if isInputBlocked() then
		return
	end
	local role = _roles[player]
	if role == nil then
		return
	end
	task.spawn(function()
		local root = char:WaitForChild("HumanoidRootPart", 5)
		local hum = char:WaitForChild("Humanoid", 5)
		if
			not _active
			or isInputBlocked()
			or _breached
			or _roles[player] ~= role
			or player.Character ~= char
		then
			return
		end
		local spawn = getRoleSpawn(role)
		if spawn ~= nil and root ~= nil and root:IsA("BasePart") then
			char:PivotTo(spawn.CFrame + Vector3.new(0, 3, 0))
		end
		if role == "Runner" and hum ~= nil and hum:IsA("Humanoid") then
			hum.Health = hum.MaxHealth
		end
		hookCharacter(player, char)
	end)
end

local function completeCurrentCrate(player: Player)
	destroyActiveCrate()
	_lockpickOpenFor = nil
	_activeCrateCodeSolved = false
	_codeRevealedUntil = 0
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
	if
		not _active
		or isInputBlocked()
		or typeof(payload) ~= "table"
		or ReviveService.IsDowned(player)
	then
		return
	end
	local data = payload :: { [string]: any }
	local action = data.Action

	if _roleTransitionHold and action ~= "DebugSwitchRole" then
		return
	end

	if action == "CloseLockpick" then
		if _lockpickOpenFor == player then
			closeSealSession()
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

	if action == "ExitLocker" then
		if _hidingState[player] ~= nil then
			unhidePlayer(player)
			broadcastState(nil)
		end
		return
	end

	if action == "LockerBreathResult" then
		local hState = _hidingState[player]
		if hState == nil then
			return
		end
		if data.Success == true then
			local curAir = _lockerAir[player] or 100
			_lockerAir[player] = math.min(100, curAir + 8)
			player:SetAttribute("LockerAir", math.floor(_lockerAir[player] + 0.5))
		else
			local pos = hState.Locker.Position
			unhidePlayer(player)
			NoiseService.AddNoise(100, pos)
			broadcastState({
				Feedback = "DecryptFail",
				Notice = "Ты сбил дыхание! Дежурный услышал шкаф!",
			})
		end
		return
	end

	-- Быстрое открытие/закрытие CCTV не должно отбрасываться общим throttle.
	if action == "SelectCamera" then
		if _roles[player] ~= "Dispatcher" or ReviveService.IsDowned(player) then
			return
		end
		local camIdx = actionIndex(data.CameraIndex, 0, 8)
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

	if action == "ScanCamera" then
		if _roles[player] ~= "Dispatcher" or ReviveService.IsDowned(player) then
			return
		end
		local nowScan = RoundClock.Now()
		if nowScan - (_lastCameraScanAt[player] or 0) < CAMERA_SCAN_COOLDOWN then
			return
		end
		_lastCameraScanAt[player] = nowScan
		local wh = getWarehouseFolder()
		local cams = if wh ~= nil then wh:FindFirstChild("SecurityCameras") else nil

		local runnerPos: Vector3? = nil
		local runner = getRoleHolder("Runner")
		if runner ~= nil and runner.Character ~= nil then
			local rRoot = runner.Character:FindFirstChild("HumanoidRootPart")
			if rRoot ~= nil and rRoot:IsA("BasePart") then
				runnerPos = rRoot.Position
			end
		end
		local monsterPos = MonsterService.GetPosition()

		local runnerCams: { number } = {}
		local monsterCams: { number } = {}
		local bestRunnerCam, bestRunnerDist = 0, CAMERA_SCAN_NEAREST_MAX
		local bestMonsterCam, bestMonsterDist = 0, CAMERA_SCAN_NEAREST_MAX

		if cams ~= nil then
			for i = 1, 8 do
				local camPart = cams:FindFirstChild("SecurityCam_" .. i)
				if camPart ~= nil and camPart:IsA("BasePart") then
					local cp = camPart.Position
					if runnerPos ~= nil then
						local d = (runnerPos - cp).Magnitude
						if d <= CAMERA_SCAN_RANGE then
							table.insert(runnerCams, i)
						end
						if d < bestRunnerDist then
							bestRunnerDist = d
							bestRunnerCam = i
						end
					end
					if monsterPos ~= nil then
						local d = (monsterPos - cp).Magnitude
						if d <= CAMERA_SCAN_RANGE then
							table.insert(monsterCams, i)
						end
						if d < bestMonsterDist then
							bestMonsterDist = d
							bestMonsterCam = i
						end
					end
				end
			end
		end
		if #runnerCams == 0 and bestRunnerCam > 0 then
			table.insert(runnerCams, bestRunnerCam)
		end
		if #monsterCams == 0 and bestMonsterCam > 0 then
			table.insert(monsterCams, bestMonsterCam)
		end

		_lastCameraScan[player] = {
			RunnerCams = runnerCams,
			MonsterCams = monsterCams,
			At = nowScan,
		}

		local function fmtCams(list: { number }): string
			local parts: { string } = {}
			for _, idx in ipairs(list) do
				table.insert(parts, "К" .. tostring(idx))
			end
			return table.concat(parts, ",")
		end

		local hasM = #monsterCams > 0
		local hasR = #runnerCams > 0
		local notice = if hasM and hasR
			then string.format(
				"СКАН: ДЕЖУРНЫЙ → %s · БЕГУН → %s",
				fmtCams(monsterCams),
				fmtCams(runnerCams)
			)
			elseif hasM then string.format(
				"СКАН: ОБНАРУЖЕН ДЕЖУРНЫЙ → %s!",
				fmtCams(monsterCams)
			)
			elseif hasR then string.format(
				"СКАН: обнаружен Бегун → %s",
				fmtCams(runnerCams)
			)
			else "СКАН ВСЕХ КАМЕР: чисто."
		broadcastState({
			Feedback = if hasM then "CameraAlert" elseif hasR then "CameraPing" else "CameraClear",
			Notice = notice,
		})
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

		local function grantCode()
			local ttl = WH_CFG.CodeVisibleSeconds or 10
			stopDecryptSession()
			_activeCrateCode = generateCode(_activeCrateCode)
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
			local coords = getPlayersWithRole("Coordinator")
			if not _codeIssuedSpoken then
				_codeIssuedSpoken = true
				local targets: { Player } = {}
				for _, p in ipairs(runners) do
					table.insert(targets, p)
				end
				for _, p in ipairs(coords) do
					table.insert(targets, p)
				end
				DialogueService.PlayVoice("F_WH03", {
					Targets = if #targets > 0 then targets else _participants,
					Priority = DialogueService.Priority.Reaction,
					CooldownKey = "WH_F03",
					CooldownSec = 90,
					Portrait = "KioskSmug",
				})
			end
		end

		if _decryptMode == "Sequence" then
			local expected = _decryptSeqCells[_decryptProgress + 1]
			if expected ~= nil and cell == expected then
				_decryptProgress += 1
				if _decryptProgress >= #_decryptSeqCells then
					grantCode()
				else
					broadcastState({ Feedback = "DecryptStep" })
				end
			else
				_decryptProgress = 0
				broadcastState({
					Feedback = "DecryptFail",
					Notice = "Неверный порядок цепи! Начинай с 1.",
				})
			end
			return
		elseif _decryptMode == "Relays" then
			if cell >= 1 and cell <= 4 then
				_decryptRelayState[cell] = 1 - (_decryptRelayState[cell] or 0)
				_decryptProgress = countRelayMatches()
				if _decryptProgress >= 4 then
					grantCode()
				else
					broadcastState({ Feedback = "DecryptStep" })
				end
			end
			return
		end

		local req = WH_CFG.DecryptTapsRequired or 5
		if _decryptGreenCell > 0 and cell == _decryptGreenCell then
			_decryptProgress += 1
			if _decryptProgress >= req then
				grantCode()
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
			closeSealSession()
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
			_codeRevealedUntil = 0
			nextClamp()
			updateManifestSurface()
			broadcastState({
				Feedback = "CodeOk",
				Notice = "Код принят! Сними текущий зажим!",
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
		if hit then
			_activeCrateClampsDone += 1
			NoiseService.AddNoise(WH_CFG.ClampHitNoise, pos)
			if _activeCrateClampsDone >= WH_CFG.ClampsRequired then
				updateManifestSurface()
				completeCurrentCrate(player)
				return
			end
		else
			NoiseService.AddNoise(WH_CFG.ClampMissNoise, pos)
			MonsterService.Investigate(pos)
			DialogueService.TriggerMoment("ClampMiss", _participants)
		end

		if #_participants == 1 then
			-- Соло-режим: авторизация сбрасывается, следующий зажим взводится автоматически.
			_activeCrateCodeSolved = false
			_codeRevealedUntil = 0
			nextClamp()
			_activeCrateCodeSolved = true
			updateManifestSurface()
			if hit then
				broadcastState({
					Feedback = "ClampOk",
				})
			else
				broadcastState({
					Feedback = "ClampFail",
					Notice = "Срыв зажима! Монстр идёт на шум!",
				})
			end
		else
			-- Кооп: после любой попытки авторизация и сессия зажима закрываются.
			closeSealSession()
			updateManifestSurface()
			if hit then
				broadcastState({
					Feedback = "ClampOk",
					Notice = "Зажим снят! Для следующего нужен новый код Координатора.",
				})
			else
				broadcastState({
					Feedback = "ClampFail",
					Notice = "Срыв зажима! Монстр идёт на шум!",
				})
			end
		end
		return
	end

	if action == "ToggleGate" then
		local g = actionIndex(data.GateIndex, 1, 4)
		if _roles[player] ~= "Dispatcher" or not g then
			return
		end
		if now - (_lastGateToggle[player] or 0) < WH_CFG.GateToggleCooldownSeconds then
			DialogueService.ShowTextCue("Шлюз ещё перезаряжается.", {
				Targets = { player },
				SfxId = "ShopError",
				Duration = 2.2,
			})
			return
		end
		_lastGateToggle[player] = now
		local nextOpen = not _gateStates[g]
		setGateOpen(g, nextOpen)
		if not nextOpen and isMonsterNearGate(g) then
			DialogueService.PlayVoice("F_WH08", {
				Targets = _participants,
				Priority = DialogueService.Priority.Hint,
				CooldownKey = "WH_F08",
				CooldownSec = 30,
				Portrait = "KioskSmug",
			})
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
		releasePostHold(player)
		if _hidingState[player] ~= nil then
			unhidePlayer(player)
		end
		if targetRole ~= "Dispatcher" then
			clearPlayerCamera(player)
		end
		if _lockpickOpenFor == player and targetRole ~= "Runner" then
			closeSealSession()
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
		hookCharacter(player, player.Character)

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
	if
		not _active
		or isInputBlocked()
		or _carryingPlayer ~= player
		or ReviveService.IsDowned(player)
	then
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
		_activeCrateCodeSolved = false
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
				_roleCycle += 1
				local prevRunner = player
				local nextRunner = assignRolesForCycle(_roleCycle)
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
				-- If roles actually rotated, play F_WH02 (skip F_WH06). Otherwise play F_WH06.
				if nextRunner ~= nil and nextRunner ~= prevRunner then
					DialogueService.PlayVoice("F_WH02", {
						Targets = _participants,
						Priority = DialogueService.Priority.Story,
						Portrait = "KioskSmug",
						KeepAcrossTransition = true,
					})
				else
					DialogueService.PlayVoice("F_WH06", {
						Targets = _participants,
						Priority = DialogueService.Priority.Reaction,
						Portrait = "KioskSmug",
					})
				end
				RoundClock.Wait(2.35)
				if not _active or _transitionSeq ~= seq then
					return
				end
				_roleTransitionHold = false
				releaseAllPostHolds()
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
	releasePostHold(leavingPlayer)
	local frozenRoot = _breachFrozen[leavingPlayer]
	if frozenRoot ~= nil and frozenRoot.Parent ~= nil then
		frozenRoot.Anchored = false
	end
	_breachFrozen[leavingPlayer] = nil
	_pendingRespawnRestore[leavingPlayer] = nil
	leavingPlayer:SetAttribute("WarehouseRole", "")
	clearPlayerCamera(leavingPlayer)

	if _carryingPlayer == leavingPlayer then
		_carryingPlayer = nil
		clearCarryProp()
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
	if _lockpickOpenFor == leavingPlayer then
		closeSealSession()
	end

	if #remaining == 0 then
		finishRound(false, "Смена на складе прервана")
		return
	end
	if isInputBlocked() then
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
		releasePostHold(player)
		clearPlayerCamera(player)
		_roles[player] = role
		player:SetAttribute("WarehouseRole", role)
		local point = getRoleSpawn(role)
		if point and player.Character and not ReviveService.IsDowned(player) then
			player.Character:PivotTo(point.CFrame + Vector3.new(0, 3, 0))
		end
		hookCharacter(player, player.Character)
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
	return _active and not _descending
end

function WarehouseMinigameService.GetActiveCode(): string
	return _activeCrateCode
end

function WarehouseMinigameService.GetAdminState(): { [string]: any }
	local now = RoundClock.Now()
	local rolesMap: { [number]: string } = {}
	local runnerUserId: number? = nil
	for plr, r in pairs(_roles) do
		rolesMap[plr.UserId] = r
		if r == "Runner" then
			runnerUserId = plr.UserId
		end
	end
	local codeLeft = if _codeRevealedUntil > now then math.ceil(_codeRevealedUntil - now) else 0
	return {
		Active = _active and not _descending,
		Delivered = _deliveredCount,
		TargetDeliveries = WH_CFG.TargetDeliveries,
		Lives = WarehouseLives.GetLives(),
		MaxLives = WarehouseLives.MaxLives,
		BreachActive = _breached,
		Code = _activeCrateCode,
		CodeSolved = _activeCrateCodeSolved,
		CodeExpiresIn = codeLeft,
		Roles = rolesMap,
		RunnerUserId = runnerUserId,
		Cycle = _roleCycle,
	}
end

function WarehouseMinigameService.AdjustLives(delta: number): number
	local lives = WarehouseLives.AdjustLives(delta)
	if _active then
		if lives > 0 and _breached then
			_breached = false
			_breachSeq += 1
			for _, p in ipairs(_participants) do
				local char = p.Character
				local hum = if char ~= nil then char:FindFirstChildOfClass("Humanoid") else nil
				if hum ~= nil then
					hum.WalkSpeed = WH_CFG.DefaultWalkSpeed
					hum.JumpPower = 50
				end
			end
		end
		broadcastState({
			Lives = lives,
			MaxLives = WarehouseLives.MaxLives,
			Breached = _breached,
		})
	end
	return lives
end

function WarehouseMinigameService.ForceRotateRoles(): boolean
	if not _active or _descending or _breached then
		return false
	end
	_roleCycle += 1
	local nextRunner = assignRolesForCycle(_roleCycle, true)
	if nextRunner ~= nil then
		WarehouseLives.GrantSafe(nextRunner, WarehouseLives.SafeSeconds)
	end
	broadcastState({
		Active = true,
		Delivered = _deliveredCount,
		Lives = WarehouseLives.GetLives(),
		MaxLives = WarehouseLives.MaxLives,
	})
	return true
end

function WarehouseMinigameService.ExtendCodeTimer(seconds: number): boolean
	if not _active or _descending then
		return false
	end
	local now = RoundClock.Now()
	local base = math.max(now, _codeRevealedUntil)
	_codeRevealedUntil = base + math.clamp(seconds, 5, 45)
	broadcastState({
		Active = true,
		CodeExpiresIn = math.ceil(_codeRevealedUntil - now),
	})
	return true
end

function WarehouseMinigameService.GetSafePosition(player: Player): Vector3
	local role = _roles[player] or "Runner"
	local spawns = Workspace:FindFirstChild("Spawns")
	local sp = if spawns ~= nil then spawns:FindFirstChild("Warehouse_Spawn_" .. role) else nil
	if sp ~= nil and sp:IsA("BasePart") then
		return sp.Position + Vector3.new(0, 3.2, 0)
	end
	return Vector3.new(-170, 13.5, -325)
end

function WarehouseMinigameService.RestoreRunner(player: Player): boolean
	if player.Parent ~= Players then
		return false
	end
	ReviveService.RevivePlayer(player)
	RagdollService.Unragdoll(player)
	if _hidingState[player] ~= nil then
		unhidePlayer(player)
	end
	local char = player.Character
	if char ~= nil then
		local root = char:FindFirstChild("HumanoidRootPart")
		if root ~= nil and root:IsA("BasePart") then
			root.Anchored = false
			root.AssemblyLinearVelocity = Vector3.zero
			root.AssemblyAngularVelocity = Vector3.zero
		end
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum ~= nil then
			hum.PlatformStand = false
			hum.WalkSpeed = WH_CFG.DefaultWalkSpeed
			hum.Health = hum.MaxHealth
		end
		if _active then
			char:PivotTo(CFrame.new(WarehouseMinigameService.GetSafePosition(player)))
			WarehouseLives.GrantSafe(player, WarehouseLives.SafeSeconds)
		end
	end
	return true
end

function WarehouseMinigameService.SimulateCoopHelper(host: Player): (boolean, string)
	if not _active or _descending then
		return false, "Склад сейчас не активен"
	end
	if _activeCrateCode == "" then
		return false, "Нет активного ящика с кодом"
	end
	_codeRevealedUntil = RoundClock.Now() + 30
	_activeCrateCodeSolved = true
	broadcastState({
		Active = true,
		Code = _activeCrateCode,
		CodeExpiresIn = 30,
	})
	return true,
		"Кооп-симуляция: код "
			.. _activeCrateCode
			.. " открыт на 30 с ("
			.. host.DisplayName
			.. ")"
end

local function collectWarehouseCandidates(initiator: Player?): { Player }
	local list: { Player } = {}
	local function consider(player: Player)
		if player.Parent ~= Players or player:GetAttribute("IsSpectatorHost") then
			return
		end
		if
			player:GetAttribute("IsDowned")
			or player:GetAttribute("IsHiding")
			or player:GetAttribute("IsRagdolled")
		then
			return
		end
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if root == nil or not root:IsA("BasePart") or hum == nil or hum.Health <= 0 then
			return
		end
		table.insert(list, player)
	end
	if initiator ~= nil then
		consider(initiator)
	end
	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= initiator then
			consider(player)
		end
	end
	return list
end

function WarehouseMinigameService.StartRound(initiator: Player?): boolean
	if _active then
		return false
	end
	local candidates = collectWarehouseCandidates(initiator)
	if #candidates == 0 then
		return false
	end

	_active = true
	_briefing = false
	_descending = false
	_breached = false
	_deliveredCount = 0
	_roleCycle = 0
	_carryingPlayer = nil
	_lockpickOpenFor = nil
	_activeCrateCodeSolved = false
	stopDecryptSession()
	_codeRevealedUntil = 0
	table.clear(_monsterHistory)
	_roleTransitionHold = false
	_transitionSeq += 1
	_breachSeq += 1
	_lastCrateSector = ""
	table.clear(_roles)
	table.clear(_usedCrateIndices)
	table.clear(_hidingState)
	table.clear(_activeCameras)
	table.clear(_lastCameraScan)
	table.clear(_lastCameraScanAt)
	table.clear(_postHolds)
	table.clear(_breachFrozen)
	table.clear(_hookedChars)
	table.clear(_pendingRespawnRestore)
	_participants = candidates
	_rotationOrder = table.clone(candidates)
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

	WarehouseLives.BeginRound()

	-- Сначала анимация лифта и высадка, и только ПОСЛЕ спавна показываем брифинг ролей.
	_descending = true
	local playersList = ElevatorService.Descend("Warehouse", warehouseLandings, initiator)
	_descending = false
	if not _active then
		return false
	end
	if #playersList == 0 then
		finishRound(false, "Смена на складе прервана")
		return false
	end
	_participants = playersList
	_rotationOrder = table.clone(playersList)
	_roundStartedAt = RoundClock.Now()
	_codeIssuedSpoken = false
	_lastCloseWarnAt = 0
	assignRolesForCycle(0, true)
	DialogueService.PlayVoice("F_WH01", {
		Targets = _participants,
		Priority = DialogueService.Priority.Story,
		Portrait = "Kiosk",
	})

	-- Изначально все ворота открыты (если нет Диспетчера — остаются открытыми)
	for i = 1, 4 do
		setGateOpen(i, true)
	end
	spawnNextCargoCrate(false)

	_briefing = true
	WarehouseLives.BeginBriefing()
	broadcastState(nil)
	while _active and _briefing do
		local deadlineAttr = Workspace:GetAttribute("WarehouseBriefingUntil")
		if typeof(deadlineAttr) ~= "number" then
			break
		end
		if Workspace:GetServerTimeNow() >= deadlineAttr then
			break
		end
		RoundClock.Wait(0.1)
	end
	if not _active then
		return false
	end
	_briefing = false
	WarehouseLives.EndBriefing()
	releaseAllPostHolds()
	broadcastState(nil)

	MonsterService.SetWarehouseMode(true)
	table.clear(_monsterHistory)
	sampleMonsterSnapshot(RoundClock.Now())

	-- Непрерывная история наблюдений монстра: не зависит от частоты broadcastState.
	_roundTrove:Add(task.spawn(function()
		while _active do
			sampleMonsterSnapshot(RoundClock.Now())
			RoundClock.Wait(MONSTER_SAMPLE_INTERVAL)
		end
	end))

	-- Тик воздуха в шкафу и близости монстра (0.2 с)
	_roundTrove:Add(task.spawn(function()
		local dt = 0.2
		while _active do
			RoundClock.Wait(dt)
			if not _active or _briefing or _breached then
				continue
			end
			local mPos = MonsterService.GetPosition()
			for _, p in ipairs(_participants) do
				local hState = _hidingState[p]
				if hState ~= nil then
					local near = mPos ~= nil
						and (mPos - hState.Locker.Position).Magnitude
							<= LOCKER_MONSTER_NEAR_DIST
					p:SetAttribute("LockerMonsterNear", near)
					local drain = if near
						then LOCKER_AIR_DRAIN_PER_SEC * 1.25
						else LOCKER_AIR_DRAIN_PER_SEC
					local nextAir = math.max(0, (_lockerAir[p] or 100) - drain * dt)
					_lockerAir[p] = nextAir
					p:SetAttribute("LockerAir", math.floor(nextAir + 0.5))
					if nextAir <= 30 and nextAir > 24 then
						DialogueService.TriggerHint("Archive_Locker", { p }, 45)
					end
					if nextAir <= 0 then
						local pos = hState.Locker.Position
						unhidePlayer(p)
						NoiseService.AddNoise(90, pos)
						broadcastState({
							Notice = "Воздух закончился! Бегун вывалился из шкафа с шумом!",
						})
					end
				else
					local curAir = _lockerAir[p] or 100
					if curAir < 100 then
						local rec = math.min(100, curAir + LOCKER_AIR_RECOVER_PER_SEC * dt)
						_lockerAir[p] = rec
						p:SetAttribute("LockerAir", math.floor(rec + 0.5))
					end
				end
			end
		end
	end))

	-- Обновляем тактическую карту (маркер Бегуна), проверяем 10с таймер кода и камеры каждые 0.35с
	_roundTrove:Add(task.spawn(function()
		while _active do
			RoundClock.Wait(0.35)
			if _active then
				if _lockpickOpenFor and not canWorkOnSeal(_lockpickOpenFor) then
					closeSealSession()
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

				if not isInputBlocked() then
					local runner = getRoleHolder("Runner")
					if runner ~= nil then
						local rChar = runner.Character
						local rHum = if rChar ~= nil
							then rChar:FindFirstChildOfClass("Humanoid")
							else nil
						if rHum ~= nil and rHum.Health <= 0 then
							handleRunnerLethal(runner, rChar)
						end
					end
				end

				local now = RoundClock.Now()
				local codeExpiredNow = false
				if _codeRevealedUntil > 0 then
					if now >= _codeRevealedUntil then
						_codeRevealedUntil = 0
						if not _activeCrateCodeSolved then
							_activeCrateCode = generateCode(_activeCrateCode)
							codeExpiredNow = true
						end
					end
					updateManifestSurface()
				end

				if codeExpiredNow then
					broadcastState({
						Notice = "Время кода истекло! Координатор должен расшифровать заново.",
					})
					local targets: { Player } = {}
					for _, p in ipairs(getPlayersWithRole("Runner")) do
						table.insert(targets, p)
					end
					for _, p in ipairs(getPlayersWithRole("Coordinator")) do
						table.insert(targets, p)
					end
					DialogueService.PlayVoice("F_WH09", {
						Targets = if #targets > 0 then targets else _participants,
						Priority = DialogueService.Priority.Hint,
						CooldownKey = "WH_F09",
						CooldownSec = 25,
						Portrait = "KioskAnnoyed",
					})
				else
					broadcastState(nil)
				end

				-- Runner proximity warning (F_WH05)
				if not isInputBlocked() and now - _lastCloseWarnAt >= 25 then
					local runner = getRoleHolder("Runner")
					local mPosNow = MonsterService.GetPosition()
					if
						runner ~= nil
						and mPosNow ~= nil
						and _hidingState[runner] == nil
						and not ReviveService.IsDowned(runner)
					then
						local rRoot = runner.Character
							and runner.Character:FindFirstChild("HumanoidRootPart")
						if
							rRoot ~= nil
							and rRoot:IsA("BasePart")
							and (rRoot.Position - mPosNow).Magnitude <= 22
						then
							_lastCloseWarnAt = now
							DialogueService.PlayVoice("F_WH05", {
								Targets = { runner },
								Priority = DialogueService.Priority.Danger,
								Portrait = "KioskCreepy",
							})
						end
					end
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
	if _active and not _breached then
		finishRound(true, "Склад засчитан начальником смены!")
	end
end

function WarehouseMinigameService.Init()
	if _initialized then
		return
	end
	_initialized = true
	Workspace:SetAttribute("WarehouseLives", 0)
	Workspace:SetAttribute("WarehouseBreachAt", nil)
	Workspace:SetAttribute("WarehouseBriefingUntil", nil)
	WarehouseLives.SetLethalHandler(handleRunnerLethal)
	local warehouse = getWarehouseFolder()
	if warehouse then
		ParcelHall.Start(warehouse, _serviceTrove)
	end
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
			p.ActionText = "Спуститься"
			p.ObjectText = "Грузовой лифт"
			p.HoldDuration = 0
			p.MaxActivationDistance = 10
			p.ClickablePrompt = true
			p.Parent = startPart
			prompt = p
		else
			prompt.ActionText = "Спуститься"
			prompt.ObjectText = "Грузовой лифт"
			prompt.ClickablePrompt = true
		end
		if prompt ~= nil then
			prompt.ObjectText = "01 · Грузовой лифт · Склад"
			prompt.RequiresLineOfSight = false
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
						or isInputBlocked()
						or _roles[player] ~= "Dispatcher"
						or ReviveService.IsDowned(player)
					then
						return
					end
					local now = RoundClock.Now()
					if now - (_lastGateToggle[player] or 0) < WH_CFG.GateToggleCooldownSeconds then
						DialogueService.ShowTextCue(
							"Шлюз ещё перезаряжается.",
							{
								Targets = { player },
								SfxId = "ShopError",
								Duration = 2.2,
							}
						)
						return
					end
					_lastGateToggle[player] = now
					local nextOpen = not _gateStates[i]
					setGateOpen(i, nextOpen)
					if not nextOpen and isMonsterNearGate(i) then
						DialogueService.PlayVoice("F_WH08", {
							Targets = _participants,
							Priority = DialogueService.Priority.Hint,
							CooldownKey = "WH_F08",
							CooldownSec = 30,
							Portrait = "KioskSmug",
						})
					end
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
					and not isInputBlocked()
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
								and not isInputBlocked()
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

		-- 12 шкафчиков для пряток (динамически подключаем все HideLocker_*)
		for _, child in ipairs(whInt:GetChildren()) do
			if string.sub(child.Name, 1, 11) == "HideLocker_" and child:IsA("BasePart") then
				local prompt = child:FindFirstChildOfClass("ProximityPrompt")
				if prompt ~= nil then
					prompt.ActionText = "Спрятаться"
					prompt.ClickablePrompt = true
					_serviceTrove:Connect(prompt.Triggered, function(player: Player)
						if RoundClock.IsPaused() then
							return
						end
						toggleHideLocker(player, child)
					end)
				end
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

	local function watchPlayer(player: Player)
		_serviceTrove:Connect(player.CharacterAdded, function(char: Model)
			onWarehouseCharacterAdded(player, char)
		end)
		_serviceTrove:Connect(player.CharacterRemoving, function()
			_postHolds[player] = nil
			_breachFrozen[player] = nil
		end)
	end
	_serviceTrove:Connect(Players.PlayerAdded, watchPlayer)
	for _, player in ipairs(Players:GetPlayers()) do
		watchPlayer(player)
	end

	_serviceTrove:Connect(Players.PlayerRemoving, function(player: Player)
		_lastGateToggle[player] = nil
		_lastActionTime[player] = nil
		handleParticipantRemoved(player)
		_postHolds[player] = nil
		_breachFrozen[player] = nil
		_pendingRespawnRestore[player] = nil
		WarehouseLives.ClearSafe(player)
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
