--!strict
-- Bake local Bone.Transform tracks once, after parsing the folder. No live IK,
-- instances, Animator or per-frame callbacks. Source rigs: assets/{linekeeper,
-- archivist}/motion/{author.py,studio-rest.json}. Floor pivot, forward = -Z.
local CabinArchiveMotion = {}

type Key = { Time: number, CF: CFrame }
type ParsedClip = { Length: number, BoneTracks: { [string]: { Key } } }
type Curve = { { number } }
type Bind = { [string]: CFrame }

local v = Vector3.new
local rad = math.rad
local unit = CFrame.identity
local mix = "mixamorig:"
local sides = table.freeze({ "Left", "Right" })

-- Normalized author studs; *only* hip displacement is baked in metres.
-- MonsterAnimatorController multiplies it by the live model scale once.
local function bindPose(archive: boolean): Bind
	local bind: Bind = {}
	local function bone(name: string, p: Vector3, x: number, y: number, z: number, w: number)
		bind[name] = CFrame.new(p.X, p.Y, p.Z, x, y, z, w)
	end

	bone("Root", Vector3.zero, 0, 1, 0, 0)
	bone("Hips", v(0, 3.72, 0.16), 0, 0.999636, 0.026997, 0)
	bone("Spine", v(0, 4.09, 0.18), 0, 0.999972, 0.007462, 0)
	bone("Spine1", v(0, 4.76, 0.19), 0, 0.992292, -0.123924, 0)
	bone("Spine2", v(0, 5.43, 0.02), 0, 0.976345, -0.216217, 0)
	bone("Neck", v(0, 6.16, -0.32), 0, 0.905968, -0.423347, 0)
	bone("Head", v(0, 6.62, -0.87), 0, 0.945212, -0.326456, 0)
	if archive then
		bone("Mandible", v(0, 6.69, -1.29), 0, -0.322557, 0.94655, 0)
		bone("Tag", v(0, 5.56, -0.833), 0, 0, 1, 0)
	else
		bone("Mandible", v(0, 6.48, -1.1), 0, -0.448077, 0.893995, 0)
		bone("Lantern", v(0, 5.56, -0.833), 0, 0, 1, 0)
	end
	for i, side in sides do
		local s = if i == 1 then -1 else 1
		local function pair(
			name: string,
			x: number,
			y: number,
			z: number,
			a: number,
			b: number,
			c: number
		)
			bone(name, v(x * s, y, z), a * s, b, c, -a * s)
		end
		pair(side .. "Shoulder", 0.22, 5.91, -0.04, 0.480214, 0.531245, 0.506524)
		pair(side .. "Arm", 0.997, 5.93, 0.02, 0.159734, 0.047024, 0.973015)
		pair(side .. "ForeArm", 1.48, 4.53, 0.08, 0.220318, -0.160531, 0.936563)
		pair(side .. "Hand", 1.97, 3.31, -0.49, 0.118844, -0.195921, 0.966109)
		pair("Talons." .. side, 2.06, 2.87, -0.69, 0.055173, -0.177628, 0.981)
		pair("Thumb." .. side, 1.94, 3.06, -0.68, -0.300076, -0.072679, 0.902567)
		pair(side .. "UpLeg", 0.4, 3.74, 0.14, 0.070028, -0.152749, 0.98329)
		pair(side .. "Leg", 0.58, 2.28, -0.34, 0.051523, 0.114794, 0.990713)
		pair(side .. "Foot", 0.78, 0.58, 0.05, 0.095498, -0.3864, 0.91239)
		pair(side .. "ToeBase", 0.83, 0.24, -0.31, 0.06289, -0.55975, 0.823875)
		pair("Coat." .. side, 0.4, 3.9, 0.16, 0.136088, 0.075044, 0.978432)
		if archive then
			pair("Horn." .. side, 0.526, 7.12, -1, -0.613662, -0.421848, -0.262455)
		end
	end
	return bind
end

-- Seconds, hip X / forward / height, back pitch / roll / yaw, skull pitch /
-- roll / yaw, jaw, pendant, lead foot advance / lift, shoulder reach, horns.
-- Linekeeper: spring off the rear hoof, clamp both shoulders, drive the rack
-- straight down. Victim faces the monster at (0, floor, -4.80).
-- stylua: ignore
local keeperBody: Curve = {
	{0,    0,-0.12,3.52,  5,  0, 0,  0,  0, 0,  4,  0, 0,0, 0,0},
	{0.09, 0,-0.19,3.12, 15, -4, 5,  4, -3, 1, 11,-13, 0,0, 4,0},
	{0.20,-0.07,0.49,3.23,28,-3, 3, 13, -4, 0, 21, -9, 0.72,0.42,14,0},
	{0.32,-0.09,1.07,3.14,35, 2,-3, 19,  4, 0, 24, 17, 1.42,0,21,0},
	{0.43,-0.06,0.99,3.04,34, 3,-4, 16,  4, 0, 19,  5, 1.42,0,19,0},
	{0.64,-0.08,0.95,3.33,26,-2, 5, -5, -5, 1, 32,-16, 1.42,0,20,0},
	{0.72,-0.05,1.09,3.24,31,-1, 4,  5, -3, 0, 30, -7, 1.42,0,21,0},
	{0.82,-0.01,1.32,3.02,57, 1,-2, 55,  3, 0,  3, 32, 1.42,0,16,0},
	{0.89,-0.01,1.3, 2.97,58, 3,-3, 58,  4, 1,  2, 21, 1.42,0,16,0},
	{1.04,-0.11,1.16,3.03,49, 6,-7, 43,  9,-4,  9,-11, 1.42,0,15,0},
	{1.13,-0.14,1.02,3.03,44, 6,-8, 39, 11,-5, 15, -9, 1.42,0,13,0},
	{1.32,-0.08,0.53,3.14,30, 1,-5, 34,  4,-2, 10, 18, 1.42,0, 7,0},
	{1.48, 0.13,0.08,3.12,19,-5, 6, 22, -6, 6,  8, -7, 0.68,0.32,3,0},
	{1.65, 0.03,-0.14,3.42,8,-1, 2,  7, -3, 3,  6,  4, 0,0, 0,0},
	{1.8,  0,-0.12,3.52,  5,  0, 0,  0,  0, 0,  4,  0, 0,0, 0,0},
}

-- Seconds, wrist half-width / forward / height, pitch / roll / curl,
-- then left-minus-right half differences in forward reach and height.
-- stylua: ignore
local keeperGrip: Curve = {
	{0,    1.93,0.59,3.15, -6, 7,10, 0, 0},
	{0.10, 2.27,1.38,3.82,-32,-7, 4, 0.14, 0.08},
	{0.22, 1.79,3.46,4.44,-66, 1, 2, 0.1, 0.12},
	{0.32, 1.09,4.32,4.05,-67, 8,22, 0, 0.05},
	{0.41, 1.02,4.33,3.99,-69,12,54, 0, 0.04},
	{0.65, 1.03,4.19,4.25,-70,13,58, 0, 0.03},
	{0.82, 1.04,4.36,3.94,-60,14,60, 0, 0},
	{0.93, 1.08,4.39,3.79,-59,12,55, 0,-0.06},
	{1.05, 1.13,4.38,3.62,-52, 8,40, 0,-0.1},
	{1.13, 1.54,4.15,3.53,-40, 4, 9, 0,-0.15},
	{1.32, 2.26,2.27,2.74, -8,-7, 4,-0.13,0.05},
	{1.53, 1.99,0.26,2.92,  3, 0,21,-0.06,0.09},
	{1.8,  1.93,0.59,3.15, -6, 7,10, 0, 0},
}

-- Archivist: turn the listening bell, right foot leads, one palm finds
-- the collar first. Freeze on the sound, then shear across the head.
-- Victim faces the monster at (0, floor, -4.60); rig scale = 3.7175424.
-- stylua: ignore
local archiveBody: Curve = {
	{0,    0,-0.12,3.52, 5,  0,  0,  0,  0,  0,  3, 0, 0,0, 0,0},
	{0.17, 0.08,-0.16,3.33,14,-6,8,  6,-10, 22,  5,-5, 0,0, 3,11},
	{0.32, 0.15,0.02,3.42,13,-9,14, -4,-24, 43,  9, 6, 0,0, 7,26},
	{0.43, 0.16,0.11,3.39,15,-9,14, -3,-26, 45, 10, 2, 0.36,0.22,9,29},
	{0.53, 0.15,0.59,3.23,26,-4,10, 10,-19, 31, 12,-6, 1.19,0.16,16,27},
	{0.62, 0.12,0.91,3.12,34, 1, 3, 17,-11, 19, 10, 9, 1.67,0,19,22},
	{0.78, 0.16,0.97,3.18,36, 6,-5, 12, 13,-22,  7, 3, 1.67,0,17,27},
	{0.93, 0.23,1.01,3.13,39, 9,-9, 10, 29,-44,  3,-3, 1.67,0,16,33},
	{1.08, 0.23,1.02,3.13,39, 9,-9, 10, 30,-45,  3, 0, 1.67,0,16,34},
	{1.14, 0.18,1.08,3.08,42, 5,-3, 15, 17,-28,  9, 2, 1.67,0,17,25},
	{1.21,-0.18,1.2, 2.98,48,-9,17, 28,-19, 11, 15,12, 1.67,0,19, 3},
	{1.29,-0.25,1.12,2.94,47,-12,21,30,-28, 24, 13, 4, 1.67,0,18,-4},
	{1.38,-0.19,1.01,2.99,42,-9,16, 23,-19, 16,  7,-6, 1.67,0,16, 1},
	{1.44,-0.12,0.92,3.03,37,-6,10, 19,-12,  9,  5,-3, 1.67,0,15, 8},
	{1.58,-0.15,0.39,3.16,24,-4, 2, 14, -7, -6,  6, 6, 0.81,0.27,8,13},
	{1.72,-0.04,-0.09,3.4,10, 1,-2,  2,  3, -4,  4,-2, 0,0, 2, 3},
	{1.8,  0,-0.12,3.52, 5,  0,  0,  0,  0,  0,  3, 0, 0,0, 0,0},
}

-- stylua: ignore
local archiveGrip: Curve = {
	{0,    1.93,0.59,3.15, -6, 7,10, 0,0},
	{0.21, 1.94,1.02,3.59,-22, 1,15, 0.28,0.33},
	{0.34, 1.89,1.58,4.03,-45, 9,12, 0.73,0.67},
	{0.43, 1.69,1.95,4.15,-53,10, 8, 0.71,0.61},
	{0.53, 1.39,3.29,4.06,-61, 5, 3, 0.42,0.41},
	{0.62, 0.99,3.98,3.93,-66, 3,21, 0.05,0.32},
	{0.72, 0.91,4.01,3.99,-68,11,43,-0.03,0.27},
	{0.93, 0.86,4.03,4.08,-72,17,46,-0.08,0.22},
	{1.08, 0.86,4.03,4.08,-72,17,47,-0.08,0.22},
	{1.21, 0.82,4.01,3.97,-61,11,58, 0.18,-0.36},
	{1.29, 0.87,3.98,3.83,-53,12,53, 0.23,-0.41},
	{1.38, 1.01,4.01,3.61,-46, 7,31, 0.17,-0.33},
	{1.44, 1.41,3.84,3.62,-44, 4, 9, 0.16,-0.22},
	{1.58, 2.22,2.42,3.26,-24,-4, 3, 0.28,-0.15},
	{1.72, 2.08,0.88,3.17, -8, 1,14, 0.1,-0.05},
	{1.8,  1.93,0.59,3.15, -6, 7,10, 0,0},
}

-- Monotone cubic tangents: preserve the listening hold and do not lift
-- planted feet between two zero-height keys.
local function tangent(curve: Curve, i: number, j: number): number
	if i <= 1 or i >= #curve then
		return 0
	end
	local a, b, c = curve[i - 1], curve[i], curve[i + 1]
	local l = (b[j] - a[j]) / (b[1] - a[1])
	local r = (c[j] - b[j]) / (c[1] - b[1])
	return if l * r > 0 then 2 * l * r / (l + r) else 0
end

local function sample(curve: Curve, time: number): { number }
	local i = 1
	while i < #curve - 1 and curve[i + 1][1] < time do
		i += 1
	end
	local a, b = curve[i], curve[i + 1]
	local dt = b[1] - a[1]
	local t = (time - a[1]) / dt
	local result = { time }
	for j = 2, #a do
		result[j] = a[j]
			+ (b[j] - a[j]) * (t * t * (3 - 2 * t))
			+ dt * t * (1 - t) * ((1 - t) * tangent(curve, i, j) - t * tangent(curve, i + 1, j))
	end
	return result
end

local function turn(pitch: number, lean: number, yaw: number): CFrame
	-- Blender XYZ mapped by B(x,y,z) = (-x,z,y).
	return CFrame.Angles(0, rad(yaw), 0)
		* CFrame.Angles(0, 0, rad(lean))
		* CFrame.Angles(-rad(pitch), 0, 0)
end

local function aim(a: Vector3, b: Vector3): CFrame
	local axis = a:Cross(b)
	local length = axis.Magnitude
	return if length < 1e-6
		then unit
		else CFrame.fromAxisAngle(axis / length, math.atan2(length, a:Dot(b)))
end

local function pose(clip: ParsedClip, bind: Bind, time: number, body: { number }, grip: { number })
	local archive = bind.Tag ~= nil
	local function put(name: string, parent: string, rotation: CFrame, shift: Vector3?)
		local bone = bind[name]
		local delta = bone.Rotation:Inverse() * rotation * bone.Rotation
		if shift then
			delta += bone:VectorToObjectSpace(shift) * 0.28
		end
		local key = if parent == ""
				or name == "Mandible"
				or name == "Tag"
				or name == "Lantern"
				or string.find(name, ".", 1, true)
			then name
			else mix .. name
		local track = clip.BoneTracks[key]
		if not track then
			track = {}
			clip.BoneTracks[key] = track
		end
		table.insert(track, { Time = time, CF = delta })
	end

	-- All targets are world offsets from the feet; emit only parent-local
	-- rotations. The two-link solve never scales bones or translates wrists.
	local function limb(
		a: string,
		b: string,
		c: string,
		base: Vector3,
		parent: CFrame,
		target: Vector3,
		pole: Vector3
	): CFrame
		local upper = bind[b].Position - bind[a].Position
		local lower = bind[c].Position - bind[b].Position
		local l, r = upper.Magnitude, lower.Magnitude
		local ray = target - base
		local length = math.clamp(ray.Magnitude, math.abs(l - r) + 0.02, l + r - 0.008)
		local dir = ray.Unit
		local side = (pole - dir * dir:Dot(pole)).Unit
		local u = (l * l - r * r + length * length) / (2 * length)
		local elbow = dir * u + side * math.sqrt(math.max(0, l * l - u * u))
		local first = aim(upper, elbow)
		local second = aim(lower, dir * length - elbow)
		put(a, b, parent:Inverse() * first)
		put(b, a, first:Inverse() * second)
		return second
	end

	local hips = v(body[2], body[4], -body[3])
	local pelvis = turn(0, body[6] * 0.25, 0)
	put("Root", "", unit)
	put("Hips", "Root", pelvis, hips - bind.Hips.Position)
	local pos, rotation, parent = hips, pelvis, "Hips"
	local function spine(name: string, pitch: number, lean: number, yaw: number)
		local nextRotation = turn(pitch, lean, yaw)
		pos += rotation * (bind[name].Position - bind[parent].Position)
		put(name, parent, rotation:Inverse() * nextRotation)
		rotation, parent = nextRotation, name
	end
	spine("Spine", body[5] * 0.38, body[6] * 0.38, body[7] * 0.38)
	spine("Spine1", body[5] * 0.72, body[6] * 0.72, body[7] * 0.72)
	spine("Spine2", body[5], body[6], body[7])
	local chestPos, chest = pos, rotation
	spine(
		"Neck",
		body[5] * 0.76 + body[8] * 0.24,
		body[6] * 0.76 + body[9] * 0.24,
		body[7] * 0.76 + body[10] * 0.24
	)
	spine("Head", body[8], body[9], body[10])
	put("Mandible", "Head", turn(body[11], 0, 0))
	if archive then
		put("Tag", "Spine2", turn(body[12], body[7] * 0.32, 0))
	else
		put("Lantern", "Spine2", chest:Inverse() * turn(body[12], body[6] * 0.5, body[7]))
	end

	for i, side in sides do
		local s = if i == 1 then -1 else 1
		local lead = if (i == 1) ~= archive then 1 else 0
		local thigh, shin, foot = side .. "UpLeg", side .. "Leg", side .. "Foot"
		local ankle = v(0.77 * s, 0.58 + lead * body[14], 0.09 + 0.18 * s - lead * body[13])
		local leg = limb(
			thigh,
			shin,
			foot,
			hips + pelvis * (bind[thigh].Position - bind.Hips.Position),
			pelvis,
			ankle,
			v(s * 0.23, 0.025, -1)
		)
		put(foot, shin, leg:Inverse() * turn(0, 0, -5 * s))
		put(side .. "ToeBase", foot, unit)
		local coat = 3 + 29 * math.max(0, 3.43 - hips.Y) + 0.28 * body[14] * 30
		put("Coat." .. side, "Hips", pelvis:Inverse() * turn(coat, s * 4, body[7] * 0.24))

		local shoulder, arm = side .. "Shoulder", side .. "Arm"
		local reach = turn(0, s * body[15] * 0.39, s * body[15])
		put(shoulder, "Spine2", reach)
		local base = chestPos
			+ chest * (bind[shoulder].Position - bind.Spine2.Position)
			+ chest * reach * (bind[arm].Position - bind[shoulder].Position)
		local hand = side .. "Hand"
		local wrist = v(s * grip[2], grip[4] - s * grip[9], -grip[3] + s * grip[8])
		local fore =
			limb(arm, side .. "ForeArm", hand, base, chest * reach, wrist, v(s, -0.14, 0.3))
		put(hand, arm, fore:Inverse() * turn(grip[5], -s * grip[6], s * 12))
		local curl = grip[7]
		put("Talons." .. side, hand, turn(-curl, curl * 0.3, s * curl * 0.25))
		put("Thumb." .. side, hand, turn(-curl * 0.56, s * curl * 0.48, -s * curl * 0.36))
		if archive then
			put("Horn." .. side, "Head", turn(0, -s * body[16] * 0.21, s * body[16]))
		end
	end
end

local function kill(bind: Bind, body: Curve, grip: Curve): ParsedClip
	local clip: ParsedClip = { Length = 1.8, BoneTracks = {} }
	-- Retain exact contacts, not rounded to the closest 30 Hz sample.
	for i = 1, #body - 1 do
		local start = body[i][1]
		local dt = body[i + 1][1] - start
		local count = math.ceil(dt * 30)
		for j = 0, count - 1 do
			local t = start + dt * j / count
			pose(clip, bind, t, sample(body, t), sample(grip, t))
		end
	end
	pose(clip, bind, clip.Length, body[#body], grip[#grip])
	return clip
end

local function idle(bind: Bind): ParsedClip
	local clip: ParsedClip = { Length = 3.6, BoneTracks = {} }
	-- One breathing cycle, a delayed skull scan, double-frequency lantern.
	-- Closed by construction; both ankles and Root stay planted.
	for i = 0, 36 do
		local t = (i % 36) * math.pi / 18
		local breath, scan = math.sin(t), math.sin(t - 0.65)
		local swing = math.sin(2 * t - 0.4)
		-- stylua: ignore
		local body = {0, 0,-0.12,3.49, 7 - 2.2 * breath, 1.7 * scan, 3 * breath,
			3 + 4 * math.cos(t), 4 * scan, 12 * scan, 5 + 2 * breath, 4 * swing, 0,0, 2 + 1.6 * breath,0}
		-- stylua: ignore
		local grip = {0, 1.93, 0.64 + 0.09 * swing, 3.19 + 0.065 * breath,
			-9 - 3 * swing, 7, 12 + 5 * math.cos(t), 0.09 * scan, 0.07 * scan}
		pose(clip, bind, clip.Length * i / 36, body, grip)
	end
	return clip
end

local function fixWindup(clip: ParsedClip)
	-- Authored 30 Hz take: the elbow pole flips between frames 3 and 4.
	-- Route the entire chain around it; leave board contact (10/30) and
	-- all post-impact motion byte-for-byte intact. Frames are zero-based.
	local function arc(name: string, first: number, last: number)
		local keys = clip.BoneTracks[mix .. name]
		if not keys or #keys ~= 25 or math.abs(keys[last + 1].Time - last / 30) > 0.001 then
			return
		end
		local a, b = keys[first + 1].CF, keys[last + 1].CF
		for i = first + 1, last - 1 do
			keys[i + 1].CF = a:Lerp(b, (i - first) / (last - first))
		end
	end
	for _, name in { "LeftArm", "LeftHand" } do
		arc(name, 0, 5)
		arc(name, 5, 7)
	end
	arc("LeftForeArm", 0, 7)
	arc("LeftForeArm", 7, 10)
end

function CabinArchiveMotion.prepare(folderName: string, clips: { [string]: ParsedClip })
	if folderName == "Linekeeper66Animations" then
		local bind = bindPose(false)
		clips.Kill = kill(bind, keeperBody, keeperGrip)
		clips.Idle = idle(bind)
		if clips.BreakWindow then
			fixWindup(clips.BreakWindow)
		end
	elseif folderName == "Archivist66Animations" then
		clips.Kill = kill(bindPose(true), archiveBody, archiveGrip)
	end
end

return CabinArchiveMotion
