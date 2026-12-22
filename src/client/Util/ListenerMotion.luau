--!strict
-- Authoring space is the original Blender bind pose (forward +Z, floor at 0).
-- All returned frames are deltas from that pose. No Instances are created per frame.
local GameConfig = require(game:GetService("ReplicatedStorage").Shared.Config.GameConfig)
local Motion = {}
local V, CF, R = Vector3.new, CFrame.new, CFrame.Angles
local pi, sin, cos, clamp = math.pi, math.sin, math.cos, math.clamp
local tau = pi * 2
local up = Vector3.yAxis
local hip = V(0, 1.17, -0.025) / 0.28 -- exact midpoint of the two bind-pose thigh sockets
local ear = V(-0.236, 7.93, 0.729)
local hitDelay = GameConfig.LISTENER_HIT_DELAY
local impact = GameConfig.MONSTER_FINISHER_IMPACT_DELAY
local rootHeight = 4.9 -- StationWatcher: HipHeight + half root height
local floorOffset = CF(0, -rootHeight, 0) * R(0, pi, 0)
function Motion.base(root: CFrame): CFrame
	return root * floorOffset
end

local function ease(x: number): number
	x = clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

-- Ease into extension before the square-root singularity of a straight
-- knee/elbow. A hard clamp made the joint pop on consecutive frames.
local function softLimit(x: number, ceiling: number, band: number): number
	local start = ceiling - band
	if x <= start then
		return x
	end
	return ceiling - band * band / (x - start + band)
end
-- Incommensurate partials: cheap, allocation free, and it never repeats exactly,
-- so nothing in the idle reads as a clean sine.
local function drift(x: number): number
	return 0.5 * sin(x) + 0.31 * sin(x * 1.713 + 1.3) + 0.19 * sin(x * 2.917 + 4.1)
end

-- time, waist pitch, twist, lean, drop, head pitch, head roll, left reach, right reach, finger closure, lunge
-- Keys include the follow-through. Contact is sampled from the server's gameplay markers.
type Track = { { number } }
local strike: Track = {
	{ 0, 0.22, 0, 0, 0.34, 0, 0, 0.17, 0.1, 0.09, 0 },
	{ 0.075, -0.08, -0.53, -0.09, 0.51, 0.18, -0.18, -0.52, 0.33, 0.68, -0.24 },
	{ 0.158, 0.29, 0.18, 0.08, 0.59, -0.08, 0.11, 0.66, -0.12, 0.05, 0.58 },
	{ hitDelay, 0.455, 0.44, 0.108, 0.47, -0.11, 0.16, 1, 0.02, 0.03, 1.21 },
	{ 0.295, 0.48, 0.52, 0.13, 0.65, -0.06, 0.09, 0.91, 0.15, 0.93, 1.04 },
	{ 0.46, 0.34, 0.36, 0.15, 0.7, 0.23, -0.21, 0.48, 0.16, 0.97, 0.52 },
	{ 0.73, 0.06, -0.07, -0.028, 0.24, 0.11, 0.07, -0.16, -0.08, 0.58, 0 },
	{ 1.03, 0.21, 0.02, 0, 0.31, 0.02, 0, 0.14, 0.1, 0.18, 0 },
}
local finish: Track = {
	{ 0, 0.19, 0, 0, 0.3, 0, 0, 0.1, 0.06, 0.23, 0 },
	{ 0.2, 0.31, 0.08, 0.07, 0.57, 0.03, 0.15, 0.68, 0.59, 0.04, 0.21 },
	{ 0.34, 0.34, 0.08, 0.04, 0.71, 0.12, 0.06, 0.62, 0.63, 0.94, 0.22 },
	{ 0.71, -0.055, -0.06, -0.06, 0.21, 0.31, -0.35, 0.34, 0.45, 0.99, -0.08 },
	{ 0.87, 0.018, -0.025, -0.025, 0.28, 0.38, -0.47, 0.36, 0.47, 0.91, 0.04 },
	{ impact - 0.115, -0.068, 0.09, 0.015, 0.23, 0.28, -0.17, 0.39, 0.48, 1, -0.04 },
	{ impact, 0.205, -0.065, 0.045, 0.59, 0.14, 0.09, 0.74, 0.71, 1, 0.21 },
	{ impact + 0.15, 0.115, 0.19, -0.11, 0.49, 0.08, -0.11, 0.74, 0.64, 0.86, 0.12 },
	{ impact + 0.36, 0.24, 0.13, -0.075, 0.55, 0.26, 0.23, 0.42, 0.27, 0.07, 0.2 },
	{ GameConfig.MONSTER_FINISHER_DURATION, 0.05, 0, 0, 0.18, 0.02, 0, 0.02, 0.06, 0.31, 0 },
}
local gate: Track = {
	{ 0, 0.05, 0, 0, 0.17, 0.04, 0, 0, 0, 0.3, 0 },
	{ 0.32, 0.25, 0.14, 0.08, 0.42, 0.1, 0.16, 0.56, 0.22, 0.06, 0.3 },
	{ 0.57, -0.11, 0.44, 0.12, 0.38, 0.21, -0.1, 0.18, -0.5, 0.98, -0.26 },
	{ 0.74, 0.39, -0.39, -0.15, 0.68, -0.18, 0.03, 0.13, 0.98, 1, 0.75 },
	{ 0.92, 0.22, -0.26, -0.08, 0.54, 0.08, 0.22, 0.21, 0.47, 0.81, 0.22 },
	{ 1.35, -0.18, -0.49, -0.18, 0.43, 0.23, -0.33, -0.57, 0.15, 1, -0.31 },
	{ 1.73, 0.55, 0.43, 0.15, 0.83, -0.14, 0.07, 1, 0.18, 0.94, 1.08 },
	{ 1.84, 0.49, 0.38, 0.12, 0.76, 0.03, 0.14, 0.87, 0.13, 0.68, 0.91 },
	{ 2, 0.15, 0, 0, 0.23, 0.1, 0, 0.21, 0.16, 0.44, 0.16 },
}
local dazed: Track = {
	{ 0, 0.13, 0, 0, 0.23, 0.04, 0, 0.15, 0.11, 0.38, 0 },
	{ 0.09, -0.32, -0.09, 0.18, 0.25, -0.37, 0.43, -0.24, 0.44, 0.05, -0.32 },
	{ 0.21, -0.15, 0.12, -0.11, 0.37, -0.16, -0.4, 0.09, -0.13, 0.22, -0.14 },
	{ 0.48, 0.57, 0.16, 0.17, 1.14, 0.32, 0.68, 0.03, 0.13, 0.74, 0.09 },
	{ 0.72, 0.42, 0.09, 0.1, 0.96, 0.28, 0.58, 0.04, 0.08, 0.37, 0 },
	{ 1, 0.51, 0.1, 0.08, 1.04, 0.37, 0.65, 0.035, 0.07, 0.45, 0 },
}
local listen: Track = {
	{ 0, 0.065, 0, 0, 0.21, 0.06, 0, 0.04, 0.01, 0.38, 0 },
	{ 0.095, -0.07, 0.04, -0.06, 0.25, -0.21, 0.41, -0.13, 0.04, 0.01, -0.05 },
	{ 0.28, -0.03, 0.07, -0.09, 0.28, -0.13, 0.31, -0.11, 0.08, 0.024, 0 },
	{ 0.52, 0.15, 0.09, -0.13, 0.43, 0.06, 0.51, 0.01, 0.19, 0.19, 0.06 },
	{ 0.87, 0.18, 0.04, -0.06, 0.36, 0.08, 0.32, 0.06, 0.14, 0.25, 0.08 },
}
local function sample(out: { number }, track: Track, t: number)
	local j = 2
	while j < #track and track[j][1] < t do
		j += 1
	end
	local a, b = track[j - 1], track[j]
	local k = ease((t - a[1]) / (b[1] - a[1]))
	for i = 2, 11 do
		out[i] = a[i] + (b[i] - a[i]) * k
	end
end

-- Two-bone solver. Project the pole into the bend plane, keep both lengths fixed,
-- and clamp out-of-reach wrists to avoid separating the elbow at full extension.
local function solve(
	start: Vector3,
	goal: Vector3,
	pole: Vector3,
	a: number,
	b: number
): (Vector3, Vector3)
	local delta = goal - start
	local length = clamp(delta.Magnitude, math.abs(a - b) + 0.005, a + b - 0.004)
	local dir = if delta.Magnitude > 0.0001 then delta.Unit else -up
	local bend = pole - dir * dir:Dot(pole)
	if bend.Magnitude < 0.0001 then
		bend = dir:Cross(if math.abs(dir.X) < 0.9 then Vector3.xAxis else up)
	end
	local along = (a * a - b * b + length * length) / (2 * length)
	local height = math.sqrt(math.max(0, a * a - along * along))
	return start + dir * along + bend.Unit * height, start + dir * length
end
local function bone(a: Vector3, b: Vector3, x: Vector3, y: Vector3): CFrame
	return CF(x) * CFrame.fromRotationBetweenVectors(b - a, y - x) * CF(-a)
end

local function joints(s: number)
	local suffix = if s < 0 then "L" else "R"
	local function point(x: number, y: number, z: number): Vector3
		return V(x, z, -y) / 0.28
	end
	local h = point(0.15 * s, 0.025, 1.17)
	local k = point(0.211 * s, -0.123, 0.665)
	local a = point(0.225 * s, 0, 0.16)
	local sh = point(-0.06 + 0.366 * s, 0.014, 1.843 + 0.055 * s)
	local el = point(s * 0.584 - 0.062, 0.132 + 0.22 * s, 1.203 + 0.164 * s)
	local wr = point(s * 0.735 - 0.117, -0.354 - 0.23 * s, 0.684 + 0.192 * s)
	return {
		side = s,
		thigh = "Thigh" .. suffix,
		calf = "Calf" .. suffix,
		boot = "Boot" .. suffix,
		sleeve = "Sleeve" .. suffix,
		forearm = "Forearm" .. suffix,
		palm = "Palm" .. suffix,
		digits = "Digits" .. suffix,
		h = h,
		k = k,
		a = a,
		sh = sh,
		el = el,
		wr = wr,
		upperLeg = (h - k).Magnitude,
		lowerLeg = (k - a).Magnitude,
		upperArm = (sh - el).Magnitude,
		lowerArm = (wr - el).Magnitude,
		knuckle = point(0.012 * s, -0.075, -0.105),
	}
end
local limbs = { joints(-1), joints(1) }
function Motion.strideLength(run: number): number
	return 7.42 + 3.18 * run
end

-- Walk keeps a double support window; the run shortens stance under half a cycle,
-- which is what opens the airborne gap between the two swings.
local function stanceOf(run: number): number
	return 0.595 - 0.25 * run
end
-- forward offset, ankle lift, boot pitch. The stance foot rolls heel to toe and the
-- swing foot keeps that toe-off angle until it is dragged through.
local function foot(cycle: number, run: number, weight: number): (number, number, number)
	local stance = stanceOf(run)
	local distance = Motion.strideLength(run)
	local reach = distance * stance * 0.5
	local heelStrike = 0.235 - 0.13 * run
	if cycle < stance then
		local s = cycle / stance
		local toe = if s < 0.22
			then -heelStrike * (1 - ease(s / 0.22))
			elseif s > 0.57 then 0.48 * ease((s - 0.57) / 0.43)
			else 0
		return reach * (1 - 2 * s) * weight, 0, toe * weight
	end
	local u = (cycle - stance) / (1 - stance)
	-- Fold the calf earlier in a sprint, then reach ahead on the way down.
	local arc = sin(pi * u) ^ 2
	local height = arc * (0.59 + 0.51 * run) * (1 + 0.32 * run * cos(pi * u))
		+ 0.18 * sin(pi * clamp((u - 0.57) / 0.43, 0, 1)) ^ 2
	local extend = ease((u - 0.48) / 0.41)
	local toe = 0.48 * (1 - ease(u / 0.6))
		+ (0.15 + 0.22 * run) * arc * (1 - extend)
		- heelStrike * extend
	-- Match the rearward velocity of the planted foot at both ends of swing.
	local carry = distance * (1 - stance) * u * (1 - u) * (2 * u - 1)
	return (reach * (2 * ease(u) - 1) + carry) * weight, height * weight, toe * weight
end

-- Support vertices of U66Joints.glb, relative to the ankle. The centre of
-- the tread sits slightly below both bevels when the sole is flat.
local function sole(s: number, c: number): number
	local edge = if s > 0 then 0.8732 else -0.4089
	return math.max(0.575 * c + 0.21429 * s, 0.5625 * c + edge * s)
end

-- Both the fingers and ListenerEcho use these frames in +Z bind space. Pull
-- close enough for the shorter upper arm, even when a wall blocked the staging.
function Motion.grip(t: number, origin: CFrame): (CFrame, CFrame, number, number, number)
	local lift = ease((t - 0.3) / 0.445)
	local strain = ease((t - 0.84) / 0.195) * (1 - ease((t - impact) / 0.1))
	local impactLoad = ease((t - impact + 0.115) / 0.115) * (1 - ease((t - impact) / 0.15))
	local split = ease((t - impact) / 0.145)
	local draw = ease((t - 0.1) / 0.16)
	local reach = clamp(origin.Z, 3.9, 4.8)
	local held = origin:Lerp(CF(0, origin.Y, reach), draw)
		* CF(
			0,
			(rootHeight - origin.Y) * lift + 0.09 * strain - 0.31 * impactLoad,
			(4.23 - reach) * lift + 0.12 * strain + 0.18 * impactLoad + 0.21 * split
		)
		* R(-0.14 * lift + 0.11 * strain, 0.07 * lift, -0.09 * lift)
	local upper = held * CF(-1.18 * split, 1.44 * split, 0) * R(0.18 * split, 0, 0.34 * split)
	local lower = held * CF(1.18 * split, -1.07 * split, 0) * R(0.27 * lift, 0, -0.37 * split)
	return upper, lower, lift, strain, split
end

export type Pose = { [string]: CFrame }
type Plant = { mark: Vector3?, offset: Vector3?, cycle: number? }
export type Transition = {
	from: Pose,
	alpha: number,
	victim: CFrame?,
	keepStride: boolean,
	base: CFrame?,
	plants: { Plant }?,
}

function Motion.releaseFeet(transition: Transition)
	if transition.plants then
		for _, plant in transition.plants do
			plant.mark, plant.offset, plant.cycle = nil, nil, nil
		end
	end
end

-- Lock the flat tread, not the ankle (which rolls about it). Preserve the
-- residual correction through toe-off and unwind it while the foot is free.
local function plantFoot(
	plant: Plant,
	base: CFrame,
	point: Vector3,
	cycle: number,
	stance: number,
	weight: number
): Vector3
	local lastCycle = plant.cycle
	plant.cycle = cycle
	if weight <= 0.18 then
		plant.mark, plant.offset = nil, nil
		return Vector3.zero
	end
	if cycle >= stance then
		plant.mark = nil
		return (plant.offset or Vector3.zero) * (1 - ease((cycle - stance) / 0.22))
	end
	if not plant.mark or (lastCycle and cycle < lastCycle) then
		plant.mark = base * point
	end
	local offset = base:PointToObjectSpace(plant.mark :: Vector3) - point
	offset = V(offset.X, 0, offset.Z)
	-- A sharp corner must not pull the legs across each other.
	local distance = offset.Magnitude
	if distance > 0.21 then
		offset *= softLimit(distance, 0.52, 0.31) / distance
	end
	offset *= ease((weight - 0.18) / 0.64)
	plant.offset = offset
	return offset
end

function Motion.evaluate(
	out: Pose,
	keys: { number },
	state: string,
	t: number,
	clock: number,
	phase: number,
	weight: number,
	run: number,
	aim: number,
	turn: number,
	range: number?,
	stunDuration: number?,
	transition: Transition?
)
	local blend = if transition then transition.alpha else 1
	local prev = if transition and blend < 1 then transition.from else nil
	local stepping = transition and transition.keepStride
	local cycleAngle = phase * tau
	local step = sin(cycleAngle)
	local stance = stanceOf(run)
	local support = cos(cycleAngle - pi * stance)
	-- +1 at the middle of each stance, -1 in the middle of each flight/swing gap.
	local mid = 2 * support * support - 1
	local still = clamp(1 - weight, 0, 1)
	local calm = 1 - 0.9 * weight
	-- Irregular listening: the head cocks toward a side in bursts, and the chest
	-- stops moving while it happens.
	local listening = ease((drift(clock * 0.53) - 0.18) * 3.2) * calm
	local side1 = clamp(drift(clock * 0.29) * 4, -1, 1)
	-- Breathing: inhale is sharper than exhale and the depth wanders.
	local breathe = (sin(clock * 1.84) + 0.32 * sin(clock * 3.68 - 1.1))
		* (0.72 + 0.28 * drift(clock * 0.37))
		* (1 - 0.8 * listening)
	-- Weight change: the pelvis wanders over one leg instead of oscillating.
	local shift = (drift(clock * 0.41 + 2.2) - 0.38 * listening * side1) * still
	-- One compression per footfall, not a sine plus a second, narrow impact
	-- pulse. The longer right arm loads that side slightly more heavily.
	local compression = cos(2 * cycleAngle - 1.73)
	local pitch = 0.055
		+ 0.055 * weight
		+ 0.176 * run
		+ 0.016 * breathe
		- 0.05 * listening
		+ 0.024 * run * sin(2 * cycleAngle - 1.02)
	local yaw = -(0.102 + 0.042 * run) * cos(cycleAngle - 0.33) * weight + 0.09 * shift
	local roll = 0.037 * support * weight
		- 0.093 * turn
		+ 0.055 * shift
		+ 0.05 * listening * side1
		- 0.032 * run
	local drop = 0.205
		+ (0.252 + (0.032 - 0.117 * mid) * (1 - run) + 0.145 * run * compression) * weight
		+ (0.143 - 0.019 * support) * run
		- 0.024 * breathe
		+ 0.035 * math.abs(shift)
		- 0.05 * listening
	local nod = 0.03 + 0.02 * breathe - 0.162 * run + 0.07 * listening - 0.023 * mid * weight
	local tilt = -0.035 * step * weight + 0.04 * breathe + 0.24 * listening * side1
	local scan = if state == "Patrol"
		then 0.36 * drift(clock * 0.61) + 0.14 * drift(clock * 1.43) + 0.5 * listening * side1
		else 0
	local left, right, curl, lunge = 0, 0, 0.32 + 0.21 * run, 0
	local action = 0
	local movement = weight
	-- idle baseline, kept so the stun can climb back to it
	local p0, y0, r0, d0, n0, t0, c0 = pitch, yaw, roll, drop, nod, tilt, curl
	local stun = 1
	local catchStep, brace = 0, 0
	local strain = 0
	local upper, lower = CFrame.identity, CFrame.identity
	local stunTime = math.max(0.01, stunDuration or GameConfig.PETARD_STUN_DURATION)
	local stunAge = t * math.max(1, 1.45 / stunTime)
	if state == "Chase" then
		-- Sight the quarry before committing the shoulders. A sustained
		-- inquisitive cant reads through the run, without a head bob per step.
		local sight = 1 - ease(t / 0.48)
		local stalk = ease((sin(t * 1.77 - 0.6) + 0.34) * 0.84)
		scan = 0.87 * aim
		yaw += 0.12 * aim - 0.037 * run
		tilt += 0.18 * sight - 0.15 * stalk - 0.065 * run
		nod -= 0.155 * sight + 0.041 * stalk + 0.018 * sin(2 * cycleAngle - 1.02) * weight
		pitch += 0.04 * sight
	elseif state ~= "Patrol" then
		local track = if state == "Finisher"
			then finish
			elseif state == "Attacking" then strike
			elseif state == "Breach" then gate
			elseif state == "Stunned" then dazed
			else listen
		sample(
			keys,
			track,
			if state == "Breach"
				then 2 * t / GameConfig.LISTENER_BREACH_DURATION
				elseif state == "Stunned" then stunAge
				else t
		)
		pitch, yaw, roll, drop, nod, tilt, left, right, curl, lunge = table.unpack(keys, 2, 11)
		if state == "Investigate" then
			scan = aim * ease(t / 0.12)
			yaw += 0.18 * scan
			pitch += 0.038 * weight
			-- Investigate is an upper-body overlay. Keep the same live pelvis
			-- as Patrol/Chase, including while the listening pose blends out.
			drop, lunge = d0, 0
			tilt += 0.047 * sin(clock * 4)
			action = 0.25
		else
			movement = 0
			action = 1
			if state == "Breach" then
				yaw += aim * 0.56
				scan = aim * 0.44
			end
			if state == "Attacking" then
				-- impulse and return: the body rocks off the contact and settles back
				local after = t - hitDelay
				if after > 0 then
					local rebound = 0.11 * math.exp(-after * 7) * sin(after * 24)
					pitch -= rebound
					drop += 0.5 * math.abs(rebound)
				end
			end
			if state == "Finisher" then
				local origin = if transition then transition.victim else nil
				local _lift
				upper, lower, _lift, strain = Motion.grip(t, origin or CF(0, 3.1, range or 4.8))
				local recoil = sin(pi * clamp((t - impact) / 0.42, 0, 1))
				roll += 0.009 * strain * sin(t * 29)
				drop += 0.065 * recoil
				brace = 0.13 * sin(pi * clamp(t / 0.77, 0, 1)) - 0.18 * recoil
			end
			if state == "Stunned" then
				-- hit, buckle, then breathing that hitches and never finds a rhythm
				local gasp = ease((drift(t * 1.3 + 5) - 0.25) * 4) * ease(stunAge - 0.35)
				tilt += sin(31 * stunAge) * (0.105 * math.exp(-4 * stunAge) + 0.009)
				drop += 0.035 * breathe + 0.09 * gasp
				nod -= 0.14 * gasp
				roll += 0.03 * drift(t * 2.3)
				-- Catch the fall on the right boot. The bell wakes first, then the
				-- torso straightens and the dragging foot comes back under the hips.
				local remaining = math.max(stunTime, 1.45) - stunAge
				stun = ease((remaining - 0.05) / 0.59)
				local head = ease((remaining - 0.19) / 0.52)
				catchStep = ease((stunAge - 0.07) / 0.26) * ease((remaining - 0.12) / 0.32)
				brace = 0.19 * catchStep - 0.21 * sin(pi * clamp(stunAge / 0.36, 0, 1))
				pitch += (p0 - pitch) * (1 - stun)
				yaw += (y0 - yaw) * (1 - stun)
				roll += (r0 - roll) * (1 - stun)
				drop += (d0 - drop) * (1 - stun)
				nod += (n0 - nod) * (1 - head)
				tilt += (t0 - tilt) * (1 - head)
				curl += (c0 - curl) * (1 - stun)
				left *= stun
				right *= stun
				lunge *= stun
				action *= stun
			end
		end
	end
	if state == "Attacking" or state == "Breach" then
		lunge *= clamp(((range or 8) - 3) * 0.2, 0.04, 1)
	end
	-- the pelvis sits over the supporting foot, not over the one in the air
	local locomoting = state == "Patrol" or state == "Investigate" or state == "Chase"
	local sway = -support * (0.154 - 0.047 * run) * movement
		+ 0.22 * shift * (if locomoting then 1 else 1 - action)
		+ brace
	local center = hip + V(sway, -drop, lunge)
	local hipTurn = (0.105 + 0.028 * run) * cos(cycleAngle) * movement
	local chest = R(pitch, yaw, roll)
	local counter = if state == "Chase" then 0.92 else 0.62
	local bell = chest * R(nod, scan - 0.318 - yaw * counter + turn * 0.14, tilt)
	-- One blended hip pivot for the coat AND both thighs. During a live
	-- stride, blend only the upper-body rotation; never freeze the old hips.
	if prev then
		if not stepping then
			center = (prev.Coat * hip):Lerp(center, blend)
			local axis = prev.ThighR * limbs[2].h - prev.ThighL * limbs[1].h
			local oldTurn = math.atan2(-axis.Z, axis.X)
			hipTurn = oldTurn + (hipTurn - oldTurn) * blend
		end
		chest = prev.Coat.Rotation:Lerp(chest, blend)
		bell = prev.Ear.Rotation:Lerp(bell, blend)
	end
	local pelvis = CF(center) * R(0, hipTurn, 0) * CF(-hip)
	local torso = CF(center) * chest * CF(-hip)
	out.Coat = torso
	out.Ear = CF(torso * ear) * bell * CF(-ear)
	for i, j in limbs do
		local side = j.side
		local cycle = (phase + (if side > 0 then 0.5 else 0)) % 1
		local forward, lift, toe = foot(cycle, run, movement)
		local stagger = if side > 0 then catchStep else 0
		lift += 0.22 * sin(pi * stagger)
		forward -= 0.72 * stagger
		local s, c = sin(toe), cos(toe)
		local edge = if toe > 0 then 0.8732 else -0.4089
		-- Rotate around the loaded edge in Z as well as Y, to keep the tread
		-- planted while the ankle passes over it. Turn out around world up.
		local rollZ = edge * (1 - c) + 0.5625 * s
		local yawBoot = side * 0.055
		local boot = R(0, yawBoot, 0) * R(toe, 0, 0)
		local tread = V(j.a.X + side * (0.035 * movement + 0.1 * stagger), 0, forward)
		if locomoting and transition and transition.base and transition.plants then
			tread += plantFoot(
				transition.plants[i],
				transition.base,
				tread,
				cycle,
				stance,
				movement
			)
		end
		local heel = tread + V(sin(yawBoot) * rollZ, lift + sole(s, c), cos(yawBoot) * rollZ)
		local joint = pelvis * j.h
		if prev and not stepping then
			local last = prev[j.boot]
			local old = last * j.a
			local raised = math.max(0, old.Y - sole(last.LookVector.Y, last.UpVector.Y))
			boot = last.Rotation:Lerp(boot, blend)
			heel = old:Lerp(heel, blend)
			heel = V(
				heel.X,
				sole(boot.LookVector.Y, boot.UpVector.Y) + raised + (lift - raised) * blend,
				heel.Z
			)
		end
		-- If steering pulls a planted foot too far, shorten horizontal reach
		-- instead of lifting the sole off the floor to satisfy the two bones.
		local horizontal = V(heel.X - joint.X, 0, heel.Z - joint.Z)
		local span = horizontal.Magnitude
		local limit = j.upperLeg + j.lowerLeg - 0.025
		local room = math.sqrt(math.max(0, limit * limit - (joint.Y - heel.Y) ^ 2))
		if span > 0.001 and span > room - 0.09 then
			heel += horizontal * (softLimit(span, room, math.min(0.09, room)) / span - 1)
		end
		local knee, ankle = solve(joint, heel, V(side * 0.17, 0, 1), j.upperLeg, j.lowerLeg)
		out[j.thigh] = bone(j.h, j.k, joint, knee)
		out[j.calf] = bone(j.k, j.a, knee, ankle)
		out[j.boot] = CF(ankle) * boot * CF(-j.a)
		local sh = torso * j.sh
		local reach = if side < 0 then left else right
		-- The shorter arm feels ahead, the long arm trails like a pendulum.
		-- Delay the wrists relative to the shoulder instead of mirroring limbs.
		local lead = side < 0
		local swingPhase = cycleAngle - 0.32 - (if lead then 0 else 0.27 * run)
		local sweep = side * cos(swingPhase) * movement
		local length1, length2 = j.upperArm, j.lowerArm
		local lag = still * (1 - action) * drift(clock * 1.23 - side)
		local hanging = V(
			side * (0.82 + 0.16 * run + 0.11 * lag - 0.21 * run * sweep),
			-(length1 + length2)
				+ (if lead then 0.84 else 1.98)
				+ 0.14 * lag
				+ (if lead then 1.08 else 0.63) * run
				+ 0.52 * run * ease(0.5 + 0.5 * sweep),
			0.63
				+ 0.22 * lag
				+ sweep * (1.02 + run * (if lead then 0.38 else 0.93))
				+ (if lead then 1.04 else 0.15) * run
		)
		local braced = V(side * (0.87 + 0.31 * math.abs(reach)), -(length1 + length2) + 0.71, 0.92)
		local offset = hanging:Lerp(braced, action)
		offset += V(
			-side * 0.97 * math.max(0, reach),
			3.05 * math.max(0, reach) + 0.27 * sweep * sweep,
			4.07 * reach
		)
		if state == "Stunned" then
			local flinch = math.exp(-3 * stunAge) * sin(16 * stunAge)
			offset += V(side * (0.29 + 0.62 * flinch), 0.77 + 0.49 * flinch, 0.41) * stun
		end
		local wristTarget = sh + R(0, yaw * 0.36, 0) * offset
		local swing = -0.17 * side * cos(swingPhase - 0.26) * movement
			- 0.052 * sin(clock * 3.3 + side)
		local hook = if lead then 0.48 * run * movement else 0
		local palm =
			R(-1.16 * math.max(0, reach) + swing - hook, side * 0.12 + hook * 0.62, side * 0.086)
		if state == "Attacking" and side < 0 then
			local contact = V(-0.18, 3.86, math.max(1.53, (range or 8) - 1.39))
			wristTarget = wristTarget:Lerp(contact, ease((reach - 0.34) / 0.65))
			-- the swing travels wide before it lands on the contact frame
			local arc = sin(pi * clamp(t / hitDelay, 0, 1))
			wristTarget += V(-0.72 * arc, 0.62 * arc, 0)
		elseif state == "Finisher" then
			local held = if side < 0 then upper else lower
			local grab = ease((t - 0.02) / 0.23) * (1 - ease((t - impact - 0.17) / 0.39))
			local open = 1 - ease((t - 0.14) / 0.15)
			local at = held * V(side * (1.06 + 0.58 * open), -side * 0.63, -0.24)
			local close = held.Rotation * R(0, -side * (0.35 + 0.4 * curl), 0) * R(-1.24, 0, 0)
			-- Bind the knuckle, not the wrist, to the moving half of the echo.
			wristTarget = wristTarget:Lerp(at - close * j.knuckle, grab)
			palm = palm:Lerp(close, grab)
		elseif state == "Breach" then
			local contact = R(0, aim, 0)
				* V(side * 0.45, 4.44, clamp((range or 8) - 1.65, 1.65, 7.64))
			wristTarget = wristTarget:Lerp(contact, ease((reach - 0.56) / 0.42))
		end
		-- The curled hand points forward during the grip; allow a low catch
		-- on short avatars without lowering the dangling claws at rest.
		local floor = if state == "Finisher"
			then 1.81 - 0.52 * ease(t / 0.22) * (1 - ease((t - 0.34) / 0.22))
			else 1.81
		local height = if locomoting
			then -softLimit(-wristTarget.Y, -floor, 0.19)
			else math.max(floor, wristTarget.Y)
		wristTarget = V(wristTarget.X, height, wristTarget.Z)
		if prev then
			wristTarget = (prev[j.palm] * j.wr):Lerp(wristTarget, blend)
			palm = prev[j.palm].Rotation:Lerp(palm, blend)
		end
		if locomoting then
			local arm = wristTarget - sh
			if arm.Magnitude > length1 + length2 - 0.24 then
				wristTarget = sh
					+ arm.Unit * softLimit(arm.Magnitude, length1 + length2 - 0.04, 0.2)
			end
		end
		local elbow, wrist = solve(sh, wristTarget, V(side * 0.92, -0.16, -1), length1, length2)
		out[j.sleeve] = bone(j.sh, j.el, sh, elbow)
		out[j.forearm] = bone(j.el, j.wr, elbow, wrist)
		local hand = CF(wrist) * palm * CF(-j.wr)
		out[j.palm] = hand
		local knuckle = j.wr + j.knuckle
		local flex = 0.98 * curl
			- 0.21
			+ 0.048 * sin(clock * 4 + side)
			+ 0.09 * still * drift(clock * 1.9 + side * 2)
		flex -= 0.35 * hook * (1 + sweep)
		if prev then
			local old = prev[j.palm].Rotation:ToObjectSpace(prev[j.digits].Rotation)
			local angle = math.atan2(old.LookVector.Y, old.UpVector.Y)
			flex = angle + (flex - angle) * blend
		end
		out[j.digits] = hand * CF(knuckle) * R(flex, 0, 0) * CF(-knuckle)
	end
end
return Motion
