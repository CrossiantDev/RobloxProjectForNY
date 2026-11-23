--!strict

local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local SafeWait = require(ReplicatedStorage.Shared.Util.SafeWait)
local Trove = require(ReplicatedStorage.Packages.Trove)

local GameStateService = require(script.Parent.GameStateService)
local NoiseService = require(script.Parent.NoiseService)
local ReviveService = require(script.Parent.ReviveService)
local ZoneService = require(script.Parent.ZoneService)

export type MonsterState = "Patrol" | "Investigate" | "Chase" | "Stunned"

local MonsterService = {}

local PATROL_SPEED = 10.5
local INVESTIGATE_SPEED = 13.0
local CHASE_SPEED = 15.5
local VISION_RANGE = 52
local ATTACK_RANGE = 6.2
local STUCK_TIME_LIMIT = 2.6
local GATE_BREACH_RANGE = 14
local GATE_BREACH_SECONDS = 3.5

local _trove = Trove.new()
local _initialized = false
local _state: MonsterState = "Patrol"
local _warehouseMode = false
local _breachingGate = false
local _monsterModel: Model? = nil
local _monsterHumanoid: Humanoid? = nil
local _monsterRoot: BasePart? = nil
local _waypoints: { BasePart } = {}
local _investigateTarget: Vector3? = nil
local _chaseTarget: Player? = nil
local _stunUntil = 0
local _lastAttackTime = 0

local function collectWaypoints(): { BasePart }
	local folder = Workspace:FindFirstChild("MonsterWaypoints")
	if folder == nil then
		return {}
	end
	local list: { BasePart } = {}
	local act = GameStateService.GetCurrentAct()
	for _, child in ipairs(folder:GetChildren()) do
		if child:IsA("BasePart") then
			local name = child.Name
			local include = if _warehouseMode
				then string.sub(name, 1, 13) == "Warehouse_WP_"
				else string.sub(name, 1, 9) == "Wing1_WP_" or (act >= 2 and string.sub(
					name,
					1,
					9
				) == "Wing2_WP_") or (act >= 3 and (string.sub(name, 1, 9) == "Wing3_WP_" or string.sub(
					name,
					1,
					7
				) == "Hub_WP_"))
			if include then
				table.insert(list, child)
			end
		end
	end
	table.sort(list, function(a: BasePart, b: BasePart): boolean
		return a.Name < b.Name
	end)
	return list
end

local function setState(nextState: MonsterState)
	_state = nextState
	if _monsterModel ~= nil then
		_monsterModel:SetAttribute("State", nextState)
	end
end

local function isPlayerTargetable(player: Player): boolean
	if
		player:GetAttribute("IsSpectatorHost") == true
		or player:GetAttribute("IsHiding") == true
		or ReviveService.IsDowned(player)
		or ReviveService.IsImmune(player)
	then
		return false
	end
	if
		not _warehouseMode
		and GameStateService.GetCurrentAct() < 3
		and ZoneService.IsPlayerInHub(player)
	then
		return false
	end
	local char = player.Character
	if char == nil then
		return false
	end
	local root = char:FindFirstChild("HumanoidRootPart")
	return root ~= nil and root:IsA("BasePart")
end

local function tryBreachClosedWarehouseGate()
	if not _warehouseMode or _breachingGate or _state == "Stunned" then
		return
	end
	local mRoot = _monsterRoot
	local hum = _monsterHumanoid
	if mRoot == nil or hum == nil then
		return
	end
	local map = Workspace:FindFirstChild("Map")
	local wh = if map ~= nil then map:FindFirstChild("Warehouse") else nil
	local gates = if wh ~= nil then wh:FindFirstChild("Gates") else nil
	if gates == nil then
		return
	end

	for _, gate in ipairs(gates:GetChildren()) do
		if gate:IsA("BasePart") and gate:GetAttribute("IsOpen") == false then
			if (gate.Position - mRoot.Position).Magnitude <= GATE_BREACH_RANGE then
				_breachingGate = true
				local origColor = gate.Color
				hum.WalkSpeed = 0
				gate.Color = Color3.fromRGB(220, 45, 45)
				task.wait(GATE_BREACH_SECONDS)
				if _state ~= "Stunned" then
					gate:SetAttribute("IsOpen", true)
					gate.CanCollide = false
					gate.Transparency = 0.75
				end
				gate.Color = origColor
				_breachingGate = false
				return
			end
		end
	end
end

local function canSeeTarget(origin: Vector3, targetChar: Model, targetPos: Vector3): boolean
	local direction = targetPos - origin
	if direction.Magnitude > VISION_RANGE then
		return false
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local excludes: { Instance } = {}
	if _monsterModel ~= nil then
		table.insert(excludes, _monsterModel)
	end
	table.insert(excludes, targetChar)
	params.FilterDescendantsInstances = excludes

	local result = Workspace:Raycast(origin + Vector3.new(0, 2, 0), direction, params)
	return result == nil
end

local function findNearestVisibleTarget(): Player?
	local mRoot = _monsterRoot
	if mRoot == nil then
		return nil
	end
	local bestPlayer: Player? = nil
	local bestDist = VISION_RANGE

	for _, player in ipairs(Players:GetPlayers()) do
		if isPlayerTargetable(player) then
			local char = player.Character :: Model
			local pRoot = char:FindFirstChild("HumanoidRootPart") :: BasePart
			local dist = (pRoot.Position - mRoot.Position).Magnitude
			if dist < bestDist and canSeeTarget(mRoot.Position, char, pRoot.Position) then
				bestDist = dist
				bestPlayer = player
			end
		end
	end
	return bestPlayer
end

local function getFarthestWaypointPos(fromPos: Vector3): Vector3?
	local wps = collectWaypoints()
	if #wps == 0 then
		return nil
	end
	local best: BasePart = wps[1]
	local bestDist = 0
	for _, wp in ipairs(wps) do
		local d = (wp.Position - fromPos).Magnitude
		if d > bestDist then
			bestDist = d
			best = wp
		end
	end
	return best.Position
end

local function moveAlongPath(destination: Vector3, maxStepSeconds: number): boolean
	local mRoot = _monsterRoot
	local hum = _monsterHumanoid
	if mRoot == nil or hum == nil then
		return false
	end

	local path = PathfindingService:CreatePath({
		AgentRadius = 2.2,
		AgentHeight = 7.5,
		AgentCanJump = false,
	})
	local ok = pcall(function()
		path:ComputeAsync(mRoot.Position, destination)
	end)

	local points: { Vector3 } = {}
	if ok and path.Status == Enum.PathStatus.Success then
		for _, wp in ipairs(path:GetWaypoints()) do
			table.insert(points, wp.Position)
		end
	end
	if #points == 0 then
		table.insert(points, destination)
	end

	local startTime = os.clock()
	for _, pt in ipairs(points) do
		if _state == "Stunned" or os.clock() - startTime > maxStepSeconds then
			return false
		end
		hum:MoveTo(pt)
		local lastPos = mRoot.Position
		local lastMoveTime = os.clock()
		while (mRoot.Position - pt).Magnitude > 4.0 do
			if _state == "Stunned" or os.clock() - startTime > maxStepSeconds then
				return false
			end
			if _state ~= "Chase" and findNearestVisibleTarget() ~= nil then
				return false
			end
			task.wait(0.2)
			if (mRoot.Position - lastPos).Magnitude > 1.2 then
				lastPos = mRoot.Position
				lastMoveTime = os.clock()
			elseif os.clock() - lastMoveTime > STUCK_TIME_LIMIT then
				return false
			end
		end
	end
	return true
end

function MonsterService.GetState(): MonsterState
	return _state
end

function MonsterService.Investigate(position: Vector3)
	if _state == "Stunned" or _state == "Chase" then
		return
	end
	_investigateTarget = position
	setState("Investigate")
end

function MonsterService.Stun(durationSeconds: number?)
	local dur = durationSeconds or GameConfig.PETARD_STUN_DURATION
	setState("Stunned")
	_stunUntil = os.clock() + dur
	_chaseTarget = nil
	_investigateTarget = nil
	if _monsterHumanoid ~= nil then
		_monsterHumanoid.WalkSpeed = 0
	end
end

function MonsterService.ResetToFarWaypoint()
	local mModel = _monsterModel
	local mRoot = _monsterRoot
	if mModel == nil or mRoot == nil then
		return
	end
	setState("Patrol")
	_chaseTarget = nil
	_investigateTarget = nil
	local farPos = getFarthestWaypointPos(Vector3.zero)
	if farPos ~= nil then
		mModel:PivotTo(CFrame.new(farPos + Vector3.new(0, 3.5, 0)))
	end
end

function MonsterService.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function MonsterService.Start()
	local assets = SafeWait.WaitForChildWarn(ServerStorage, "Assets")
	local rigFolder = if assets ~= nil then SafeWait.WaitForChildWarn(assets, "MonsterRig") else nil
	local template = if rigFolder ~= nil then rigFolder:FindFirstChild("StationWatcher") else nil
	if template == nil or not template:IsA("Model") then
		warn(
			"[MonsterService] Модель ServerStorage.Assets.MonsterRig.StationWatcher не найдена"
		)
		return
	end

	local existing = Workspace:FindFirstChild("StationWatcher")
	if existing ~= nil then
		existing:Destroy()
	end

	local clone = template:Clone()
	clone.Parent = Workspace
	_trove:Add(clone)

	_monsterModel = clone
	_monsterHumanoid = clone:FindFirstChildOfClass("Humanoid")
	_monsterRoot = clone.PrimaryPart
	if _monsterHumanoid ~= nil then
		_monsterHumanoid.HipHeight = 2.9
	end

	_waypoints = collectWaypoints()
	MonsterService.ResetToFarWaypoint()

	_trove:Connect(NoiseService.AlertTriggered, function(originPos: Vector3)
		MonsterService.Investigate(originPos)
	end)

	_trove:Connect(ReviveService.AllPlayersDowned, function()
		NoiseService.Reset()
		MonsterService.ResetToFarWaypoint()
	end)

	-- Perception & Attack loop
	_trove:Add(task.spawn(function()
		while true do
			task.wait(0.25)
			local mRoot = _monsterRoot
			local hum = _monsterHumanoid
			if mRoot == nil or hum == nil then
				continue
			end

			if _state == "Stunned" then
				if os.clock() >= _stunUntil then
					local farPos = getFarthestWaypointPos(mRoot.Position)
					if farPos ~= nil and _monsterModel ~= nil then
						_monsterModel:PivotTo(CFrame.new(farPos + Vector3.new(0, 3.5, 0)))
					end
					setState("Patrol")
				end
				continue
			end

			local seen = findNearestVisibleTarget()
			if seen ~= nil then
				_chaseTarget = seen
				setState("Chase")
			elseif _state == "Chase" then
				local target = _chaseTarget
				if target == nil or not isPlayerTargetable(target) then
					_chaseTarget = nil
					setState("Patrol")
				end
			end

			if _state == "Chase" and _chaseTarget ~= nil then
				local char = _chaseTarget.Character
				local tRoot = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
				if tRoot ~= nil and tRoot:IsA("BasePart") then
					local dist = (tRoot.Position - mRoot.Position).Magnitude
					if dist <= ATTACK_RANGE and os.clock() - _lastAttackTime > 2.0 then
						_lastAttackTime = os.clock()
						ReviveService.DownPlayer(_chaseTarget)
						_chaseTarget = nil
						setState("Patrol")
					elseif dist > VISION_RANGE * 1.35 then
						_chaseTarget = nil
						setState("Patrol")
					end
				end
			end
		end
	end))

	-- Movement FSM loop
	_trove:Add(task.spawn(function()
		local wpIndex = 1
		while true do
			local hum = _monsterHumanoid
			local mRoot = _monsterRoot
			if hum == nil or mRoot == nil then
				task.wait(0.5)
				continue
			end

			if _state == "Stunned" then
				hum.WalkSpeed = 0
				task.wait(0.3)
			elseif _state == "Chase" and _chaseTarget ~= nil then
				tryBreachClosedWarehouseGate()
				hum.WalkSpeed = CHASE_SPEED
				local char = _chaseTarget.Character
				local tRoot = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
				if tRoot ~= nil and tRoot:IsA("BasePart") then
					hum:MoveTo(tRoot.Position)
				end
				task.wait(0.25)
			elseif _state == "Investigate" and _investigateTarget ~= nil then
				tryBreachClosedWarehouseGate()
				hum.WalkSpeed = INVESTIGATE_SPEED
				local targetPos = _investigateTarget
				_investigateTarget = nil
				moveAlongPath(targetPos, 8)
				if _state == "Investigate" then
					setState("Patrol")
				end
			else
				tryBreachClosedWarehouseGate()
				hum.WalkSpeed = PATROL_SPEED
				_waypoints = collectWaypoints()
				if #_waypoints > 0 then
					wpIndex = ((wpIndex - 1) % #_waypoints) + 1
					local targetWp = _waypoints[wpIndex]
					moveAlongPath(targetWp.Position, 7)
					wpIndex += 1
				else
					task.wait(1)
				end
			end
		end
	end))
end

function MonsterService.SetWarehouseMode(enabled: boolean)
	if _warehouseMode == enabled then
		return
	end
	_warehouseMode = enabled
	_waypoints = collectWaypoints()
	MonsterService.ResetToFarWaypoint()
end

function MonsterService.Destroy()
	_trove:Clean()
end

return MonsterService
