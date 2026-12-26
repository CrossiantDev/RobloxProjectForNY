--!strict
-- All attack frames face local -Z. Positive sweep angles move towards local +X.
local Config = require(script.Parent.Parent.Config.Boss66Config)
local Motion = {}
local center = Config.Coordinates.BossArena
local floorY = Config.Coordinates.BossArenaFloorY
local blade = Config.Attacks.WallBlade
local scan = Config.Attacks.ScanSweep
local surge = Config.Attacks.SectorSurge

local function smooth(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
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

-- Same deployed linkage as attacks/power.py. Used for the server cover ray
-- at SweepEnd and as a visual fallback when the Focus bone is unavailable.
function Motion.Optic(mount: CFrame, seconds: number): CFrame
	local yaw = -53
		+ 106
			* smooth((seconds - scan.TelegraphSeconds) / (scan.SweepEnd - scan.TelegraphSeconds))
	local pitch = -41 - 14 * smooth(seconds - 1) + 12 * smooth((seconds - 2) / 1.2)
	return mount
		* CFrame.new(0, scan.OpticBind.Y - 1.69, 0)
		* CFrame.Angles(0, math.rad(yaw), 0)
		* CFrame.Angles(math.rad(pitch), 0, 0)
		* CFrame.new(0, 0, scan.OpticBind.Z - 0.238)
end

-- The character stays within the clear 8x8 shaft until the head has passed
-- the ceiling, then fans out over the mats to clear the central switchboard.
function Motion.Fall(start: Vector3, landing: Vector3, fraction: number): Vector3
	local t = math.clamp(fraction, 0, 1)
	local y = start.Y + (landing.Y - start.Y) * t * t
	local clearY = Config.Coordinates.BossArenaCeilingY - 4
	local spread = smooth((clearY - y) / (clearY - landing.Y))
	local flat = start:Lerp(landing, spread)
	return Vector3.new(flat.X, y, flat.Z)
end

return table.freeze(Motion)
