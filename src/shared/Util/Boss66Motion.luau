--!strict
-- All attack frames face local -Z. Positive sweep angles move towards local +X.
local Config = require(script.Parent.Parent.Config.Boss66Config)
local Motion = {}
local center = Config.Coordinates.BossArena
local floorY = Config.Coordinates.BossArenaFloorY
local blade = Config.Attacks.WallBlade
local scan = Config.Attacks.ScanSweep
local surge = Config.Attacks.SectorSurge
type CurvePoint = { number }
type Curve = { CurvePoint }

local function smooth(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

local function curve(t: number, points: { CurvePoint }): number
	if t <= points[1][1] then
		return points[1][2]
	end
	for index = 2, #points do
		local a, b = points[index - 1], points[index]
		if t <= b[1] then
			return a[2] + (b[2] - a[2]) * smooth((t - a[1]) / (b[1] - a[1]))
		end
	end
	return points[#points][2]
end

local function face(origin: Vector3, target: Vector3): CFrame
	local direction = (target - origin) * Vector3.new(1, 0, 1)
	if direction.Magnitude < 0.001 then
		direction = (center - origin) * Vector3.new(1, 0, 1)
	end
	return if direction.Magnitude < 0.001
		then CFrame.new(origin)
		else CFrame.lookAlong(origin, direction)
end

function Motion.Hammer(source: Vector3, target: Vector3): (CFrame, Vector3)
	local cfg = Config.Attacks.FloorHammer
	local mount = face(Vector3.new(source.X, floorY + cfg.DeckHeight, source.Z), target)
	return mount, mount.Position + mount.LookVector * cfg.Reach
end

-- The arena hatches are high under the CRTs. The carriage lowers during
-- HatchOpen, before the feed emerges, and returns during HatchClose.
function Motion.BladeMount(source: Vector3, seconds: number): CFrame
	local drop = smooth(seconds / blade.LowerSeconds)
		- smooth((seconds - blade.RaiseAt) / (blade.DurationSeconds - blade.RaiseAt))
	local y = source.Y + (floorY + blade.WorkingHeight - source.Y) * drop
	return face(Vector3.new(source.X, y, source.Z), center)
end

function Motion.BladeAngle(seconds: number): number
	local yaw = blade.SwipeYaw
	local frame = math.clamp((seconds - blade.SwipeStart) * 30, 0, #yaw - 1)
	local i = math.min(math.floor(frame) + 1, #yaw - 1)
	return yaw[i] + (yaw[i + 1] - yaw[i]) * (frame - i + 1)
end

local function sector(
	frame: CFrame,
	point: Vector3,
	inner: number,
	outer: number,
	half: number,
	height: number
): boolean
	local p = frame:PointToObjectSpace(point)
	local r2 = p.X * p.X + p.Z * p.Z
	return math.abs(p.Y) <= height
		and r2 >= inner * inner
		and r2 <= outer * outer
		and -p.Z >= math.sqrt(r2) * math.cos(math.rad(half)) - 1e-5
end

function Motion.InBlade(frame: CFrame, point: Vector3): boolean
	return sector(frame, point, 0.1, blade.Range, blade.ArcHalfAngleDeg, blade.HeightTolerance)
end

function Motion.SurgeFrame(index: number): CFrame
	local angle = math.rad(30 + (index - 1) * 120)
	return CFrame.lookAlong(center, Vector3.new(math.cos(angle), 0, -math.sin(angle)))
end

function Motion.InSurge(frame: CFrame, point: Vector3): boolean
	return sector(
		frame,
		point,
		surge.InnerRadius,
		surge.OuterRadius,
		surge.HalfAngle,
		surge.HeightTolerance
	)
end

function Motion.Turret(source: Vector3): CFrame
	return face(source - Vector3.yAxis * scan.AdapterDrop, center)
end

-- Matches attacks/power.py and the baked CeilingTurret66 GLB. The rig root
-- uses (right, forward, up) as local X/Y/Z; Pitch/Yaw curves are in frames.
local DEPLOY = { { 0, 0 }, { 6, 0.23 }, { 20, 1.76 }, { 25, 1.69 }, { 108, 1.69 }, { 120, 0 } }
local YAW = { { 0, 0 }, { 27, -54 }, { 30, -53 }, { 96, 53 }, { 99, 54 }, { 114, 0 } }
local PITCH = { { 0, 0 }, { 12, 0 }, { 30, -41 }, { 60, -55 }, { 96, -43 }, { 108, 0 } }
local FOCUS = { { 0, 0 }, { 17, 0 }, { 30, 0.238 }, { 96, 0.238 }, { 104, 0 } }
local TURRET_BASIS = CFrame.fromMatrix(
	Vector3.zero,
	Vector3.new(1, 0, 0),
	Vector3.new(0, 0, -1),
	Vector3.new(0, 1, 0)
)

function Motion.Optic(mount: CFrame, seconds: number): CFrame
	local frame = seconds * 30
	local deployed = curve(frame, DEPLOY)
	local yaw = curve(frame, YAW)
	local pitch = curve(frame, PITCH)
	local extension = curve(frame, FOCUS)
	local orient = TURRET_BASIS
		* CFrame.Angles(0, 0, math.rad(yaw))
		* CFrame.Angles(math.rad(pitch), 0, 0)
	local pivot = Vector3.new(0, -2.465 - deployed, 0)
	local centerOffset = orient:VectorToWorldSpace(Vector3.new(0, 1.22 + extension, 0))
	return mount * CFrame.new(pivot + centerOffset) * orient
end

function Motion.OpticRay(mount: CFrame, seconds: number): (Vector3, Vector3)
	local focus = Motion.Optic(mount, seconds)
	return focus:PointToWorldSpace(Vector3.new(0, scan.LensOffset, 0)), focus.YVector
end

-- The character stays within the clear 8x8 shaft until the head has passed
-- the ceiling, then fans out over the mats to clear the central switchboard.
function Motion.Fall(start: Vector3, landing: Vector3, fraction: number, slot: Vector3?): Vector3
	local t = math.clamp(fraction, 0, 1)
	local y = start.Y + (landing.Y - start.Y) * t * t
	local entry = smooth(t / Config.Trap.EntryFraction)
	local entryXZ = start:Lerp(slot or start, entry)
	local clearY = Config.Coordinates.BossArenaCeilingY - 4
	local spread = smooth((clearY - y) / (clearY - landing.Y))
	local flat = entryXZ:Lerp(landing, spread)
	return Vector3.new(flat.X, y, flat.Z)
end

return table.freeze(Motion)
