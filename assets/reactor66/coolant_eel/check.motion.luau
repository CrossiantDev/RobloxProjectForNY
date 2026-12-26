-- Offline: lune run assets/reactor66/coolant_eel/check.motion.luau (from project root).
-- Real motion/config code, synthetic solid plane and water; no Studio or place writes.
local fs = require("@lune/fs")
local rb = require("@lune/roblox")
local V, CF = rb.Vector3, rb.CFrame
local wall = math.huge
local world = {}
function world:Spherecast(pos, radius, dir)
	if dir.Z < 0 and pos.Z + dir.Z - radius <= -wall then
		return { Distance = math.max(0, wall + pos.Z - radius), Normal = V.zAxis }
	end
	return nil
end
function world:Raycast()
	return nil
end

local function module(path, start, cfg)
	local text = fs.readFile(path)
	local first = string.find(text, start, 1, true)
	assert(first, path)
	local chunk = assert(loadstring(string.sub(text, first)), path)
	setfenv(
		chunk,
		setmetatable({
			CFrame = CF,
			Vector3 = V,
			Color3 = rb.Color3,
			Config = cfg,
			Eel = cfg and cfg.Motion.Eel,
			CombatGeometry = {
				SolidParams = function()
					return {}
				end,
			},
			workspace = world,
		}, { __index = getfenv() })
	)
	return chunk()
end

local config = module("src/shared/Config/Reactor66Config.luau", "local Reactor66Config")
local motion = module("src/server/Util/ReactorMotion.luau", "local Motion =", config)
local pose = module("src/client/Util/CoolantPose.luau", "local Pose =", config)
local eel = config.Motion.Eel
local function check(cf)
	for _, n in { cf:GetComponents() } do
		assert(n == n and math.abs(n) < 1e6, "nonfinite component")
	end
end
local function errorSize(a, b)
	local err = 0
	local coeff = { b:GetComponents() }
	for i, n in { a:GetComponents() } do
		err = math.max(err, math.abs(n - coeff[i]))
	end
	return err
end

local names = { "Core", "Skull", "Jaw", "LureBase", "LureTip" }
for i = 1, 10 do
	table.insert(names, string.format("Tail%02d", i))
	if i <= 6 then
		table.insert(names, string.format("Neck%02d", i))
	end
end
for action, duration in { Stunned = 2, Lunge = eel.Lunge, Kill = eel.Length } do
	local seam = 0
	local state = pose.new()
	state.Alert = 1
	for i = 0, math.round(duration * 120) do
		local t = i / 120
		pose.update(state, -V.zAxis, true, action, t, 1 / 120)
		for _, name in names do
			local base = CF.Angles(0.11, -0.06, 0.21)
			local actual = if action == "Stunned"
				then pose.stun(name, t)
				else pose.layer(state, name, base, t)
			check(actual)
			if i == math.round(duration * 120) or (action == "Lunge" and i == 0) then
				local neutral = pose.new()
				neutral.Alert = 1
				local expected = if action == "Stunned"
					then pose.stun(name, 0)
					else pose.layer(neutral, name, base, 0)
				seam = math.max(seam, errorSize(actual, expected))
			end
		end
	end
	assert(seam < 1e-5, action)
	print(action, "max seam component", seam)
end

local root = {}
local model = {
	GetScale = function()
		return eel.Scale
	end,
}
function model:PivotTo(cf)
	check(cf)
	root.CFrame, root.Position = cf, cf.Position
end
local water = { Size = V.new(360, 81, 464), Position = V.zero }
local function swimCase(fps, barrier)
	wall = barrier
	model:PivotTo(CF.identity)
	local state = motion.newSwim(model, water)
	state.Goal = V.new(0, 0, -18)
	state.Pursuing = true
	assert(not motion.strike(state, root, {}, V.zero, 0), "zero heading")
	assert(motion.strike(state, root, {}, state.Goal, 0))
	local maxStep, nearest = 0, math.huge
	for i = 1, math.floor(0.79 * fps) do
		local before = root.Position
		local ready = motion.swim(state, model, root, water, 1 / fps, i / fps)
		maxStep = math.max(maxStep, (root.Position - before).Magnitude)
		if i / fps <= eel.Windup then
			assert(root.Position.Magnitude == 0, "wind-up drift")
		end
		if ready then
			nearest = math.min(
				nearest,
				(root.Position + root.CFrame.LookVector * state.Reach - state.Goal).Magnitude
			)
		end
	end
	print("dash", fps, barrier, "path", -root.Position.Z, "maxStep", maxStep, "nearest", nearest)
	if barrier == math.huge then
		assert(nearest < 0.001, "missed straight dash")
	else
		assert(
			nearest > eel.BiteRadius and -root.Position.Z + state.Reach + state.Radius < barrier,
			"wall"
		)
	end
end
for _, fps in { 15, 30, 60, 120 } do
	swimCase(fps, math.huge)
end
swimCase(60, 15)
wall = math.huge
model:PivotTo(CF.identity)
local state = motion.newSwim(model, water)
local highest = 0
for _, goal in { V.zero, V.yAxis * 60, -V.yAxis * 60, V.zAxis * 60 } do
	state.Goal = goal
	for i = 1, 600 do
		motion.swim(state, model, root, water, 1 / 60, i / 60)
		local nose = root.Position + root.CFrame.LookVector * state.Reach
		highest = math.max(highest, math.abs(nose.Y))
	end
end
assert(highest <= 40.5 - state.Radius, "waterline")
print("max absolute nose Y", highest)
model:PivotTo(CF.identity)
local start = CF.new(0, -0.45, -state.Reach)
local victim = { CFrame = start, Position = start.Position, Parent = {} }
local grip = motion.grip(model, root, victim, true)
local deepest, maxStep = 0, 0
for i = 0, 90 do
	assert(motion.hold(grip, i / 60))
	check(victim.CFrame)
	maxStep = math.max(maxStep, (victim.CFrame.Position - victim.Position).Magnitude)
	victim.Position = victim.CFrame.Position
	deepest = math.max(deepest, victim.Position.Z - start.Z)
end
motion.release(grip)
assert(not victim.Anchored and errorSize(victim.CFrame, start) < 1e-5, "release")
print("swallow", deepest, "maxStep", maxStep, "release", errorSize(victim.CFrame, start))
