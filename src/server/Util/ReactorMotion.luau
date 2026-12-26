--!strict
-- The AI selects a destination at 5 Hz. The motor and contact clock run every
-- simulation step, independent of pathfinding yields and the dispatcher UI.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config.Reactor66Config)
local RoundClock = require(script.Parent.RoundClock)

local Motion = {}
local timings = Config.Motion
local YAW_RATE = math.rad(280)

function Motion.play(model: Model, clip: string, looped: boolean, at: number)
	model:SetAttribute("KfsActionStartedAt", RoundClock.ToServerTime(at))
	model:SetAttribute("KfsPauseBase", workspace:GetAttribute("RoundPausedSeconds") or 0)
	model:SetAttribute("KfsActionLoop", looped)
	model:SetAttribute("KfsActionClip", clip)
	model:SetAttribute("KfsActionSeq", (tonumber(model:GetAttribute("KfsActionSeq")) or 0) + 1)
end

function Motion.turn(root: BasePart, goal: Vector3, dt: number, rate: number?)
	local delta = (goal - root.Position) * Vector3.new(1, 0, 1)
	if delta.Magnitude < 0.1 then
		return
	end
	local current = root.CFrame.LookVector
	local angle = math.atan2(current:Cross(delta).Y, current:Dot(delta))
	local step = (rate or YAW_RATE) * dt
	root.CFrame = CFrame.new(root.Position)
		* CFrame.Angles(0, math.clamp(angle, -step, step), 0)
		* root.CFrame.Rotation
	root.AssemblyAngularVelocity = Vector3.zero
end

export type Swim = {
	Goal: Vector3?,
	Speed: number,
	Pursuing: boolean,
	LungeAt: number,
	Heading: Vector3,
	Params: RaycastParams,
	Avoid: Vector3?,
	AvoidUntil: number,
}

function Motion.newSwim(model: Model, water: BasePart?): Swim
	local params = RaycastParams.new()
	params.IgnoreWater = true
	params.RespectCanCollide = true
	params.FilterDescendantsInstances = if water then { model, water } else { model }
	return {
		Goal = nil,
		Speed = 0,
		Pursuing = false,
		LungeAt = -math.huge,
		Heading = Vector3.zero,
		Params = params,
		Avoid = nil,
		AvoidUntil = 0,
	}
end

function Motion.swim(
	state: Swim,
	model: Model,
	root: BasePart,
	water: BasePart?,
	dt: number,
	now: number
)
	local goal = state.Goal
	if not goal then
		return
	end
	local pos = root.Position
	local data = Config.Monsters.Zone1_Cooling
	local delta = goal - pos
	local distance = delta.Magnitude
	if distance < 0.05 then
		return
	end
	local target = delta.Unit
	local t = now - state.LungeAt
	local speed = if state.Pursuing then data.ChaseSpeed else data.PatrolSpeed
	if t < timings.Eel.Lunge then
		-- The 2.8 stud extension is already baked into Core. Commit to a line
		-- after the wind-up; a sidestep can evade the bite.
		speed = if t < 0.18 then 0 elseif t < 0.44 then data.ChaseSpeed * 1.32 else 3.5
		target = state.Heading
	elseif state.Pursuing and distance < timings.Eel.StrikeRange + 6 then
		speed *= 0.62
	end
	local desired = if state.Avoid and now < state.AvoidUntil then state.Avoid else target
	local look = root.CFrame.LookVector
	local turn = math.clamp(look:Cross(desired).Y, -1, 1)
	local flatTarget = Vector3.new(desired.X, 0, desired.Z)
	if flatTarget.Magnitude < 0.01 then
		flatTarget = Vector3.new(look.X, 0, look.Z)
	end
	local heading = math.atan2(-look.X, -look.Z)
	local yaw = math.atan2(look:Cross(flatTarget).Y, look:Dot(flatTarget))
	local pitch = math.asin(math.clamp(look.Y, -1, 1))
	local limit = math.rad(if state.Pursuing then 190 else 105) * dt
	heading += math.clamp(yaw, -limit, limit)
	pitch += math.clamp(math.asin(math.clamp(desired.Y, -0.82, 0.82)) - pitch, -limit, limit)
	local orientation = CFrame.fromOrientation(pitch, heading, 0)
	local dir = orientation.LookVector
	state.Speed += (speed - state.Speed) * (1 - math.exp(-dt * (if t < 0.8 then 21 else 5)))
	local travel = math.min(distance, state.Speed * dt) * math.clamp(dir:Dot(desired) + 0.12, 0, 1)
	local hit = workspace:Spherecast(pos, 0.9, dir * (travel + 4.3), state.Params)
	if
		hit
		and not hit.Instance:FindFirstAncestorOfClass("Accessory")
		and not (hit.Instance.Parent and hit.Instance.Parent:FindFirstChildOfClass("Humanoid"))
	then
		travel = math.min(travel, math.max(0, hit.Distance - 4.2))
		if now >= state.AvoidUntil then
			local tangent = target - hit.Normal * target:Dot(hit.Normal)
			if tangent.Magnitude < 0.15 then
				tangent = orientation.RightVector
			end
			state.Avoid = (tangent.Unit + hit.Normal * 0.42).Unit
			state.AvoidUntil = now + 0.48
		end
	end
	local nextPos = pos + dir * travel
	if water then
		local half = water.Size.Y * 0.5
		local y =
			math.clamp(nextPos.Y, water.Position.Y - half + 1.5, water.Position.Y + half - 1.6)
		nextPos = Vector3.new(nextPos.X, y, nextPos.Z)
	end
	model:PivotTo(CFrame.new(nextPos) * orientation * CFrame.Angles(0, 0, -turn * 0.12))
end

-- Extract only root translation. Clients sample rotation and all 14 other
-- tracks on the character; no second throw impulse is applied at Release.
local offsets: { Vector3 } = {}
local function victimOffset(seconds: number): Vector3
	if #offsets == 0 then
		local folder = ReplicatedStorage:FindFirstChild("Beacon66Animations")
		local kfs = folder and folder:FindFirstChild("VictimKill")
		if not kfs or not kfs:IsA("KeyframeSequence") then
			return Vector3.zero
		end
		local frames = kfs:GetKeyframes()
		table.sort(frames, function(a, b)
			return a.Time < b.Time
		end)
		for _, frame in frames do
			local pose = frame:FindFirstChild("LowerTorso", true)
			table.insert(
				offsets,
				if pose and pose:IsA("Pose") then pose.CFrame.Position else Vector3.zero
			)
		end
	end
	if #offsets < 2 then
		return Vector3.zero
	end
	local frame = math.clamp(seconds * 60, 0, #offsets - 1)
	local i = math.min(math.floor(frame) + 1, #offsets - 1)
	return offsets[i]:Lerp(offsets[i + 1], frame + 1 - i)
end

export type Grip = {
	Root: BasePart,
	Start: CFrame,
	Base: CFrame,
	Params: RaycastParams,
	Blocked: boolean,
}

function Motion.grip(monster: Model, anchor: BasePart, root: BasePart): Grip
	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { monster, root.Parent :: Instance }
	params.RespectCanCollide = true
	params.IgnoreWater = true
	local base = anchor.CFrame * CFrame.new(0, 2.88 - 4.5, -4.54) * CFrame.Angles(0, math.pi, 0)
	root.Anchored = true
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	return { Root = root, Start = root.CFrame, Base = base, Params = params, Blocked = false }
end

function Motion.hold(grip: Grip, elapsed: number): boolean
	local offset = victimOffset(elapsed)
	local target = grip.Base * CFrame.new(offset.X, math.max(0, offset.Y), offset.Z)
	local u = math.clamp((elapsed - timings.Beacon.Grab) / 0.16, 0, 1)
	local cf = grip.Start:Lerp(target, u * u * (3 - 2 * u))
	local root = grip.Root
	local path = cf.Position - root.Position
	if path.Magnitude > 0.001 and not grip.Blocked then
		local hit = workspace:Spherecast(root.Position, 0.9, path, grip.Params)
		if hit then
			if elapsed < timings.Beacon.Release then
				return false
			end
			grip.Blocked = true
		end
	end
	if grip.Blocked then
		-- Settle vertically at a wall, without continuing through it.
		root.CFrame = CFrame.new(root.Position.X, math.min(root.Position.Y, cf.Y), root.Position.Z)
			* cf.Rotation
	else
		root.CFrame = cf
	end
	return true
end

function Motion.release(grip: Grip?)
	if grip and grip.Root.Parent then
		grip.Root.Anchored = false
		grip.Root.AssemblyLinearVelocity = Vector3.zero
		grip.Root.AssemblyAngularVelocity = Vector3.zero
	end
end

return Motion
