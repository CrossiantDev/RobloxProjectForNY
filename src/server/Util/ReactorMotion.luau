--!strict
-- The AI selects a destination at 5 Hz. The motor and contact clock run every
-- simulation step, independent of pathfinding yields and the dispatcher UI.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config.Reactor66Config)
local CombatGeometry = require(script.Parent.CombatGeometry)
local Drive = require(script.Parent.MonsterDrive)
local RoundClock = require(script.Parent.RoundClock)

local Motion = {}
local timings = Config.Motion
local eel = timings.Eel
local YAW_RATE = math.rad(280)

local function smooth(t: number, a: number, b: number): number
	local u = math.clamp((t - a) / (b - a), 0, 1)
	return u * u * (3 - 2 * u)
end

function Motion.play(model: Model, clip: string, looped: boolean, at: number)
	model:SetAttribute("KfsActionSpeed", 1)
	model:SetAttribute("KfsActionStartedAt", RoundClock.ToServerTime(at))
	model:SetAttribute("KfsPauseBase", workspace:GetAttribute("RoundPausedSeconds") or 0)
	model:SetAttribute("KfsActionLoop", looped)
	model:SetAttribute("KfsActionClip", clip)
	model:SetAttribute("KfsActionSeq", (tonumber(model:GetAttribute("KfsActionSeq")) or 0) + 1)
end

-- Only touch the unparented clone. Resolve both the Studio +Z import and
-- the original GLB -Z bind; the pivot is Core, not the mesh bounding box.
function Motion.fitEel(model: Model): CFrame?
	local core = model:FindFirstChild("Core", true)
	local skull = model:FindFirstChild("Skull", true)
	local jaw = model:FindFirstChild("Jaw", true)
	local tail = model:FindFirstChild("Tail10", true)
	if
		not (
			core
			and core:IsA("Bone")
			and skull
			and skull:IsA("Bone")
			and jaw
			and jaw:IsA("Bone")
			and jaw.Parent == skull
			and tail
			and tail:IsA("Bone")
		)
	then
		return nil
	end
	local span = skull.WorldPosition - core.WorldPosition
	local scale = model:GetScale()
	if
		math.abs(span.Magnitude / scale - 3.5) > 0.12
		or math.abs((tail.WorldPosition - core.WorldPosition).Magnitude / scale - 5) > 0.15
		or math.abs(span.Unit.Y) > 0.05
	then
		return nil
	end
	model:SetAttribute("EelFlip", core.WorldCFrame:VectorToObjectSpace(span).Z > 0)
	model:ScaleTo(eel.Scale)
	return CFrame.lookAt(core.WorldPosition, skull.WorldPosition)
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
	Reach: number,
	Radius: number,
	MinY: number,
	MaxY: number,
	Dash: number,
	DashProgress: number,
	Target: Player?,
	DiveUntil: number,
	Bank: number,
	Params: RaycastParams,
	Avoid: Vector3?,
	AvoidUntil: number,
}

function Motion.newSwim(model: Model, water: BasePart?): Swim
	local params = CombatGeometry.SolidParams(model, water, true)
	local scale = model:GetScale()
	local reach = eel.Mouth * scale
	local radius = eel.Radius * scale
	local half = if water then math.max(0, water.Size.Y / 2 - radius - 0.25) else math.huge
	local waterY = if water then water.Position.Y else 0
	return {
		Goal = nil,
		Speed = 0,
		Pursuing = false,
		LungeAt = -math.huge,
		Heading = Vector3.zero,
		Reach = reach,
		Radius = radius,
		MinY = waterY - half,
		MaxY = waterY + half,
		Dash = 0,
		DashProgress = 0,
		Target = nil,
		DiveUntil = 0,
		Bank = 0,
		Params = params,
		Avoid = nil,
		AvoidUntil = 0,
	}
end

function Motion.strike(
	state: Swim,
	root: BasePart,
	player: Player,
	delta: Vector3,
	now: number
): boolean
	local distance = delta.Magnitude
	if
		distance < state.Reach - 1.5
		or distance > math.min(eel.StrikeRange, state.Reach + 9)
		or distance < 0.05
		or root.CFrame.LookVector:Dot(delta.Unit) < 0.97
		or now < state.DiveUntil
		or now < state.AvoidUntil
	then
		return false
	end
	-- The water clamp bounds the pitch the eel can actually hold, so a target
	-- too steep to aim at (e.g. straight above the snout) must not spend Lunge.
	local span = math.min(0.82, (state.MaxY - state.MinY) / state.Reach)
	local up = math.clamp((state.MaxY - root.Position.Y) / state.Reach, 0, span)
	local down = math.clamp((state.MinY - root.Position.Y) / state.Reach, -span, 0)
	local aimY = delta.Y / distance
	if aimY > up or aimY < down then
		return false
	end
	state.LungeAt = now
	state.Heading = delta.Unit
	state.Dash = math.max(0, distance - state.Reach)
	state.DashProgress = 0
	state.Target = player
	state.Speed = 0
	return true
end

function Motion.dive(state: Swim, now: number)
	state.Target = nil
	state.Speed = 0
	state.LungeAt = -math.huge
	state.DiveUntil = now + 0.85
end

function Motion.swim(
	state: Swim,
	model: Model,
	root: BasePart,
	water: BasePart?,
	dt: number,
	now: number
): boolean
	local goal = state.Goal
	if not goal or dt <= 0 then
		return false
	end
	local pos = root.Position
	local data = Config.Monsters.Zone1_Cooling
	local delta = goal - pos
	local distance = delta.Magnitude
	local look = root.CFrame.LookVector
	local target = if distance > 0.05 then delta.Unit else look
	local t = now - state.LungeAt
	local lunging = t >= 0 and t < eel.Lunge
	local retreat = now < state.DiveUntil
	local speed = if state.Pursuing then data.ChaseSpeed else data.PatrolSpeed
	if lunging then
		speed = 0
		target = state.Heading
	elseif retreat then
		target = (root.CFrame.RightVector - Vector3.yAxis * 0.55 + look * 0.4).Unit
		speed = data.PatrolSpeed
	elseif distance < 0.05 and Drive.matches(root) then
		speed = 0
	elseif state.Pursuing and distance < eel.StrikeRange + 10 then
		speed *= 0.38 + 0.62 * smooth(distance, eel.StrikeRange, eel.StrikeRange + 10)
	end
	local avoiding = not lunging and state.Avoid and now < state.AvoidUntil
	local desired = if avoiding and state.Avoid then state.Avoid else target
	local turn = math.clamp(look:Cross(desired).Y, -1, 1)
	local flatTarget = Vector3.new(desired.X, 0, desired.Z)
	if flatTarget.Magnitude < 0.01 then
		flatTarget = Vector3.new(look.X, 0, look.Z)
	end
	local heading = math.atan2(-look.X, -look.Z)
	local yaw = math.atan2(look:Cross(flatTarget).Y, look:Dot(flatTarget))
	local pitch = math.asin(math.clamp(look.Y, -1, 1))
	local limit = math.rad(if state.Pursuing then 135 else 88) * dt
	heading += math.clamp(yaw, -limit, limit)
	pitch += math.clamp(math.asin(math.clamp(desired.Y, -0.82, 0.82)) - pitch, -limit, limit)
	local radius = state.Radius
	local reach = state.Reach
	local minY, maxY = -math.huge, math.huge
	if water then
		local half = math.max(0, water.Size.Y / 2 - radius - 0.25)
		minY, maxY = water.Position.Y - half, water.Position.Y + half
		-- Keep the snout below the surface, not just the center of mass.
		local span = math.min(0.82, (maxY - minY) / reach)
		local low = math.clamp((minY - pos.Y) / reach, -span, 0)
		local high = math.clamp((maxY - pos.Y) / reach, 0, span)
		pitch = math.clamp(pitch, math.asin(low), math.asin(high))
	end
	local orientation = CFrame.fromOrientation(pitch, heading, 0)
	local dir = orientation.LookVector
	state.Speed += (speed - state.Speed) * (1 - math.exp(-dt * 5))
	local travel = math.min(distance, state.Speed * dt) * math.clamp(dir:Dot(desired) + 0.12, 0, 1)
	local backwards = not lunging
		and not avoiding
		and not retreat
		and state.Pursuing
		and distance < reach - 0.5
	if lunging then
		-- Absolute easing, not frame-count integration. Core's baked dash is
		-- removed on the client, so there is only one advancing mouth.
		local progress = smooth(t, eel.Windup, eel.DashEnd)
		travel = state.Dash * math.max(0, progress - state.DashProgress)
		state.DashProgress = progress
	elseif backwards then
		dir = -dir
		travel = math.min(7 * dt, reach - distance)
	elseif state.Pursuing and not avoiding and not retreat then
		travel = math.min(travel, math.max(0, distance - reach))
	end
	local reserve = if backwards then 0 else reach + 0.4
	local hit = workspace:Spherecast(pos, radius, dir * (travel + reserve), state.Params)
	local along = delta:Dot(dir)
	local blocked = hit ~= nil
	if blocked and lunging and along > 0 and hit.Distance + radius >= along then
		-- Geometry at or behind the target must not clip the dash or cancel the bite.
		blocked = false
		hit = nil
	end
	if hit then
		travel = math.min(travel, math.max(0, hit.Distance - reserve))
		if not lunging and now >= state.AvoidUntil then
			local tangent = target - hit.Normal * target:Dot(hit.Normal)
			if tangent.Magnitude < 0.15 then
				tangent = orientation.RightVector
			end
			state.Avoid = (tangent.Unit + hit.Normal * 0.55).Unit
			state.AvoidUntil = now + 0.85
		end
	end
	local nextPos = pos + dir * travel
	local noseY = orientation.LookVector.Y * reach
	local lowY = minY - math.min(0, noseY)
	local y = math.clamp(nextPos.Y, lowY, math.max(lowY, maxY - math.max(0, noseY)))
	state.Bank += (turn - state.Bank) * (1 - math.exp(-dt * 6))
	model:PivotTo(
		CFrame.new(nextPos.X, y, nextPos.Z) * orientation * CFrame.Angles(0, 0, -state.Bank * 0.19)
	)
	if state.Target and t >= eel.Lunge then
		Motion.dive(state, now)
	end
	return t >= eel.Windup and t <= eel.BiteEnd and state.Target ~= nil and not blocked
end

-- Split only the replicated copy. Keep the below-hip landing in the pose
-- so that the HRP itself stays above the floor during the throw.
local offsets: { Vector3 } = {}
function Motion.splitBeacon(folder: Instance)
	local kfs = folder:FindFirstChild("VictimKill")
	if not kfs or not kfs:IsA("KeyframeSequence") or #offsets > 0 then
		return
	end
	local frames = kfs:GetKeyframes()
	table.sort(frames, function(a, b)
		return a.Time < b.Time
	end)
	for _, frame in frames do
		local pose = frame:FindFirstChild("LowerTorso", true)
		local offset = Vector3.zero
		if pose and pose:IsA("Pose") then
			local p = pose.CFrame.Position
			offset = Vector3.new(p.X, math.max(0, p.Y), p.Z)
			pose.CFrame -= offset
		end
		table.insert(offsets, offset)
	end
end

local function victimOffset(seconds: number): Vector3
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
	EelScale: number?,
	Impacted: boolean,
	Grabbed: boolean,
	Released: boolean,
	Flash: boolean,
	Charred: boolean,
}

function Motion.grip(monster: Model, anchor: BasePart, root: BasePart, underwater: boolean): Grip
	local params = CombatGeometry.SolidParams(monster, root.Parent, true)
	local base = if underwater
		then anchor.CFrame
		else anchor.CFrame * CFrame.new(0, 2.88 - 4.5, -4.54) * CFrame.Angles(0, math.pi, 0)
	root.Anchored = true
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	return {
		Root = root,
		Start = root.CFrame,
		Base = base,
		Params = params,
		Blocked = false,
		EelScale = if underwater then monster:GetScale() else nil,
		Impacted = false,
		Grabbed = false,
		Released = false,
		Flash = false,
		Charred = false,
	}
end

function Motion.hold(grip: Grip, elapsed: number): boolean
	local scale = grip.EelScale
	local cf: CFrame
	if scale then
		-- Draw head-first to the hinges, contract the throat, then slip free
		-- as the predator dives. Rescue remains at the original water position.
		local swallow = smooth(elapsed, 0.23, 0.77)
		local target = grip.Base
			* CFrame.new(0, (-0.28 + 0.16 * swallow) * scale, (-eel.Mouth + 1.6 * swallow) * scale)
			* CFrame.Angles(0, math.pi, 0)
			* CFrame.Angles(math.rad(-68 - 20 * swallow), 0, math.rad(14 * swallow))
		local u = smooth(elapsed, eel.Grab, eel.Kill)
			* (1 - smooth(elapsed, eel.Release, eel.Length))
		cf = grip.Start:Lerp(target, u)
	else
		local target = grip.Base * CFrame.new(victimOffset(elapsed))
		cf = grip.Start:Lerp(target, smooth(elapsed, 0, timings.Beacon.Grab))
	end
	local root = grip.Root
	local path = cf.Position - root.Position
	if path.Magnitude > 0.001 and not grip.Blocked then
		if
			workspace:Spherecast(root.Position, 0.95, path, grip.Params)
			or workspace:Raycast(root.Position, path, grip.Params)
		then
			if not grip.Impacted then
				return false
			end
			grip.Blocked = true
		end
	end
	if grip.Blocked then
		-- Settle vertically at a wall, without continuing through it.
		local down = Vector3.yAxis * math.min(0, cf.Y - root.Position.Y)
		if down.Y < -0.001 and not workspace:Spherecast(root.Position, 0.95, down, grip.Params) then
			root.CFrame = CFrame.new(root.Position + down) * cf.Rotation
		end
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
