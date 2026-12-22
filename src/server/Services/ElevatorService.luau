--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config.ElevatorConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Trove = require(ReplicatedStorage.Packages.Trove)
local RoundClock = require(script.Parent.Parent.Util.RoundClock)
local RoundLifecycle = require(script.Parent.Parent.Util.RoundLifecycle)

local ElevatorService = {}

-- Keep boarding inside the hub's streamed area. The empty space below the
-- station is clear of both the lobby floor and the arenas.
local CABIN_ORIGIN = CFrame.new(0, -39, 0)

type Landings = { BasePart } | (number) -> { BasePart }

type Rider = {
	Player: Player,
	Root: BasePart,
	Humanoid: Humanoid,
	Original: CFrame,
	Anchored: boolean,
	NameMode: Enum.HumanoidDisplayDistanceType,
	Speed: number,
	Slot: CFrame,
	Boarded: boolean,
}

type Trip = {
	Id: number,
	Riders: { Rider },
	Scope: any,
	Event: RemoteEvent,
	Started: number,
	Stage: string,
	Origin: CFrame,
}

local current: Trip? = nil
local initialized = false

local function eligible(player: Player): boolean
	return player.Parent == Players
		and not player:GetAttribute("IsSpectatorHost")
		and not player:GetAttribute("IsDowned")
		and not player:GetAttribute("IsHiding")
		and not player:GetAttribute("IsRagdolled")
end

local function present(rider: Rider): boolean
	return eligible(rider.Player)
		and rider.Player.Character == rider.Root.Parent
		and rider.Root.Parent ~= nil
		and rider.Humanoid.Health > 0
end

local function snapshot(initiator: Player?, origin: CFrame): { Rider }
	local riders: { Rider } = {}
	for _, player in Players:GetPlayers() do
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if eligible(player) and root and root:IsA("BasePart") and hum and hum.Health > 0 then
			local rider: Rider = {
				Player = player,
				Root = root,
				Humanoid = hum,
				Original = root.CFrame,
				Anchored = root.Anchored,
				NameMode = hum.DisplayDistanceType,
				Speed = hum.WalkSpeed,
				Slot = origin,
				Boarded = false,
			}
			if player == initiator then
				table.insert(riders, 1, rider)
			else
				table.insert(riders, rider)
			end
		end
	end
	for i, rider in riders do
		local row = math.floor((i - 1) / 3)
		local width = math.min(3, #riders - row * 3)
		local x = ((i - 1) % 3 - (width - 1) / 2) * 3.45
		local hum = rider.Humanoid
		local height = hum.HipHeight + rider.Root.Size.Y * 0.5
		if hum.RigType == Enum.HumanoidRigType.R6 then
			height += 2
		end
		rider.Slot = origin * CFrame.new(x, height + 0.08, 1 + row * 3.1)
	end
	return riders
end

local function send(trip: Trip, kind: string)
	for _, player in Players:GetPlayers() do
		if
			player:GetAttribute("InElevator") == trip.Id or player:GetAttribute("IsSpectatorHost")
		then
			trip.Event:FireClient(player, {
				Kind = kind,
				Id = trip.Id,
				Stage = trip.Stage,
				Origin = trip.Origin,
				StartTime = RoundClock.ToServerTime(trip.Started),
				Elapsed = RoundClock.Now() - trip.Started,
				Paused = RoundClock.IsPaused(),
			})
		end
	end
end

local function release(trip: Trip, arrived: boolean): { Player }
	if current ~= trip then
		return {}
	end
	current = nil
	local team = {}
	send(trip, if arrived then "Arrived" else "Cancel")
	for _, rider in trip.Riders do
		local p, root, hum = rider.Player, rider.Root, rider.Humanoid
		if p.Parent == Players then
			p:SetAttribute("InElevator", nil)
			local joining = arrived and present(rider)
			if p.Character and root.Parent == p.Character then
				if rider.Boarded then
					hum:Move(Vector3.zero)
					hum.WalkSpeed = rider.Speed
				end
				hum.DisplayDistanceType = rider.NameMode
				if not joining then
					root.CFrame = rider.Original
				end
				root.AssemblyLinearVelocity = Vector3.zero
				root.AssemblyAngularVelocity = Vector3.zero
				root.Anchored = rider.Anchored
				if rider.Boarded and root:CanSetNetworkOwnership() then
					root:SetNetworkOwnershipAuto()
				end
			end
			if joining then
				table.insert(team, p)
			end
		end
	end
	trip.Scope:Destroy()
	Workspace:SetAttribute("ElevatorDestination", nil)
	if #team > 0 then
		RoundLifecycle.Arrive(trip.Stage)
	else
		RoundLifecycle.Finish("Elevator")
	end
	return team
end

local function board(trip: Trip)
	-- A single real collision floor. The cabin, shaft, landing and moving doors
	-- are local scenery; no per-frame transforms need to cross the network.
	local floor = Instance.new("Part")
	floor.Name = "StationLiftFloor"
	floor.Size = Vector3.new(20, 1, 48)
	floor.Anchored = true
	floor.CanTouch = false
	floor.Transparency = 1
	floor.CFrame = trip.Origin * CFrame.new(0, -0.5, -10)
	trip.Scope:Add(floor)
	floor.Parent = Workspace
	for _, rider in trip.Riders do
		if present(rider) then
			-- Let the humanoid settle on the floor. An anchored root can leave
			-- the avatar in its freefall pose for the entire trip.
			local root, hum = rider.Root, rider.Humanoid
			rider.Boarded = true
			hum.WalkSpeed = 0
			hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
			root.CFrame = rider.Slot
			root.AssemblyLinearVelocity = Vector3.zero
			root.AssemblyAngularVelocity = Vector3.zero
			root.Anchored = false
			if root:CanSetNetworkOwnership() then
				root:SetNetworkOwner(nil)
			end
			hum:Move(Vector3.zero)
		end
	end
end

local function walkOut(trip: Trip)
	for _, rider in trip.Riders do
		if present(rider) then
			local root, hum = rider.Root, rider.Humanoid
			if root:CanSetNetworkOwnership() then
				root:SetNetworkOwner(nil)
			end
			hum.WalkSpeed = Config.ExitSpeed
			hum:MoveTo(Vector3.new(rider.Slot.X, root.Position.Y, trip.Origin.Z + Config.ExitZ))
		end
	end
end

local function loadLanding(scope: any, player: Player, point: BasePart)
	-- Keep the destination loaded throughout the ride, including a host pause.
	-- The player's normal focus will follow their character after distribution.
	player:AddReplicationFocus(point)
	scope:Add(function()
		if player.Parent == Players then
			player:RemoveReplicationFocus(point)
		end
	end)
	scope:Add(task.spawn(function()
		pcall(function()
			player:RequestStreamAroundAsync(point.Position, Config.Fade)
		end)
	end))
end

local function preload(scope: any, riders: { Rider }, landings: Landings): boolean
	local destinations = if type(landings) == "function" then landings(#riders) else landings
	if #destinations == 0 then
		return false
	end
	if not Workspace.StreamingEnabled then
		return true
	end
	scope:Clean()
	-- The panel initially follows the lowest user ID in the crew.
	local firstId, firstPoint = math.huge, destinations[1]
	for index, rider in riders do
		local point = destinations[(index - 1) % #destinations + 1]
		if rider.Player.UserId < firstId then
			firstId, firstPoint = rider.Player.UserId, point
		end
		loadLanding(scope, rider.Player, point)
	end
	for _, player in Players:GetPlayers() do
		if player:GetAttribute("IsSpectatorHost") then
			loadLanding(scope, player, firstPoint)
		end
	end
	return true
end

local function run(trip: Trip, landings: Landings)
	local loading = trip.Scope:Extend()
	local aboard = table.clone(trip.Riders)
	if not preload(loading, aboard, landings) then
		return false
	end
	Workspace:SetAttribute("ElevatorDestination", trip.Stage)
	for _, rider in trip.Riders do
		rider.Root.Anchored = true
		rider.Player:SetAttribute("InElevator", trip.Id)
	end
	trip.Scope:Connect(Workspace:GetAttributeChangedSignal("Paused"), function()
		if not RoundClock.IsPaused() then
			for _, rider in trip.Riders do
				if rider.Boarded and present(rider) and rider.Root:CanSetNetworkOwnership() then
					rider.Root:SetNetworkOwner(nil)
				end
			end
		end
		send(trip, "Clock")
	end)
	send(trip, "Start")
	local boarded, walking = false, false
	while current == trip do
		if RoundLifecycle.IsClosed() or not Workspace:GetAttribute("ShiftStarted") then
			return false
		end
		local previousCount = #aboard
		table.clear(aboard)
		for _, rider in trip.Riders do
			if present(rider) then
				table.insert(aboard, rider)
			end
		end
		-- A departure may change a passenger's job and landing while in transit.
		if
			#aboard == 0 or (#aboard ~= previousCount and not preload(loading, aboard, landings))
		then
			return false
		end
		local elapsed = RoundClock.Now() - trip.Started
		if RoundClock.IsPaused() then
			walking = false
		elseif elapsed >= Config.Finish then
			return true
		elseif elapsed >= Config.Board and not boarded then
			board(trip)
			boarded = true
		elseif elapsed >= Config.Walk and not walking then
			walkOut(trip)
			walking = true
		end
		RunService.Heartbeat:Wait()
	end
	return false
end

-- Called after stage-specific access and geometry checks. Returns only the
-- passengers who actually travelled, in boarding order, never late arrivals.
function ElevatorService.Descend(stage: string, landings: Landings, initiator: Player?): { Player }
	local event = RemoteNames.GetEvent(RemoteNames.Events.Elevator)
	if current or not event or not Config.Stops[stage] then
		return {}
	end
	local riders = snapshot(initiator, CABIN_ORIGIN)
	if #riders == 0 or not RoundLifecycle.TryBegin("Elevator") then
		return {}
	end
	local trip: Trip = {
		Id = RoundLifecycle.Id(),
		Riders = riders,
		Scope = Trove.new(),
		Event = event,
		Started = RoundClock.Now(),
		Stage = stage,
		Origin = CABIN_ORIGIN,
	}
	current = trip
	local ok, arrived = xpcall(run, debug.traceback, trip, landings)
	if not ok then
		warn("[Elevator] " .. tostring(arrived))
	end
	return release(trip, ok and arrived == true)
end

function ElevatorService.Abort()
	if current then
		release(current, false)
	end
end

function ElevatorService.Init()
	if initialized then
		return
	end
	initialized = true
	Workspace:SetAttribute("ElevatorDestination", nil)
end

function ElevatorService.Start() end

function ElevatorService.Destroy()
	ElevatorService.Abort()
end

return ElevatorService
