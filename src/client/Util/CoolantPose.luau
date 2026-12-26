--!strict
-- Work in the authored -Z basis. The controller converts to the actual bind
-- once, after composing the layer. None of these offsets advances the HRP.
local Eel = require(game:GetService("ReplicatedStorage").Shared.Config.Reactor66Config).Motion.Eel
local Pose = {}
local rad, sin = math.rad, math.sin
local chain: { [string]: number } = {}
for i = 1, 10 do
	chain[string.format("Tail%02d", i)] = -i
	if i <= 6 then
		chain[string.format("Neck%02d", i)] = i
	end
end

local function ramp(t: number, lo: number, hi: number): number
	local u = math.clamp((t - lo) / (hi - lo), 0, 1)
	return u * u * (3 - 2 * u)
end

function Pose.new()
	return {
		Look = Vector3.zero,
		Bend = 0,
		Alert = 0,
		Coil = 0,
		Strike = 0,
		Gape = 0,
		Gulp = 0,
		Shake = 0,
		Dive = 0,
	}
end
type Layer = typeof(Pose.new())

function Pose.update(s: Layer, look: Vector3, alert: boolean, action: string, t: number, dt: number)
	local yaw = math.clamp(s.Look:Cross(look).Y / math.max(dt, 1 / 120), -2, 2)
	s.Bend += (yaw * 0.5 - s.Bend) * (1 - math.exp(-dt * 6))
	s.Look = look
	s.Alert += ((if alert then 1 else 0) - s.Alert) * (1 - math.exp(-dt * 5))
	s.Coil, s.Strike, s.Gape, s.Gulp, s.Shake, s.Dive = 0, 0, 0, 0, 0, 0
	if action == "Lunge" then
		s.Coil = ramp(t, 0, Eel.Windup) - ramp(t, Eel.Windup, 0.39)
		s.Strike = ramp(t, 0.14, 0.34) - ramp(t, Eel.BiteEnd, Eel.Lunge)
		s.Gape = ramp(t, 0.03, Eel.Windup) - ramp(t, Eel.BiteEnd, 0.69)
	elseif action == "Kill" then
		s.Strike = 1 - ramp(t, Eel.Release, Eel.Length)
		s.Gape = 1 - ramp(t, 0.18, Eel.Kill)
		s.Gulp = ramp(t, Eel.Kill, 0.63) - ramp(t, 0.78, 1.16)
		s.Shake = sin((t - Eel.Kill) * 31) * ramp(t, 0.23, Eel.Kill) * (1 - ramp(t, Eel.Kill, 0.83))
		s.Dive = ramp(t, Eel.Release, 1.26) - ramp(t, 1.26, Eel.Length)
	end
end

-- Two-second periodic spasm, no Swim sampling. Integral frequencies and
-- a travelling envelope close position AND velocity at each loop boundary.
function Pose.stun(name: string, t: number): CFrame
	local n = chain[name] or 0
	local phase = math.pi * t
	local pulse = (0.5 + 0.5 * math.cos(phase * 3 + n * 0.24)) ^ 4
	local shock = (0.23 + 0.77 * pulse) * sin(phase * 13 + n * 0.85)
	if name == "Core" then
		return CFrame.new(0, 0.09 * shock, 0)
			* CFrame.Angles(rad(5 * shock), 0, rad(32 + 9 * shock + 6 * sin(phase)))
	elseif name == "Jaw" then
		return CFrame.Angles(rad(-20 - 16 * shock), 0, 0)
	elseif n ~= 0 then
		local sign = if n < 0 then -1 else 1
		return CFrame.Angles(rad(3.5 * shock), rad(sign * (4 + 6 * shock)), rad(2 * shock))
	elseif name == "Skull" or name == "LureBase" or name == "LureTip" then
		return CFrame.Angles(rad(8 * shock), rad(4 * sin(phase * 9)), rad(-6 * shock))
	end
	return CFrame.identity
end

function Pose.layer(s: Layer, name: string, swim: CFrame, t: number): CFrame
	local n = chain[name]
	local lock = s.Strike
	local bend = s.Bend * (1 - lock)
	if name == "Core" then
		return swim:Lerp(CFrame.identity, 0.92 * lock)
			* CFrame.new(0, 0.09 * s.Coil - 0.28 * s.Dive, 0.36 * s.Coil)
			* CFrame.Angles(rad(-7 * s.Dive), rad(8 * s.Coil), rad(9 * s.Shake + 15 * s.Dive))
	elseif n and n < 0 then
		-- Delayed tail counter-steer. Never restart the 1.4 s Swim clock.
		return swim
			* CFrame.Angles(
				0,
				rad(-4.1 * bend - 3.2 * s.Coil + 2.8 * lock * sin(22 * t + n * 0.55)),
				0
			)
	elseif n then
		local throat = s.Gulp * sin(10 * t + n * 0.76)
		return swim:Lerp(CFrame.identity, 0.92 * lock)
			* CFrame.Angles(
				rad(1.9 * throat - 0.8 * s.Dive),
				rad(2.9 * bend - 1.3 * s.Coil),
				rad(0.65 * s.Shake)
			)
	elseif name == "Skull" then
		return swim:Lerp(CFrame.identity, lock)
			* CFrame.Angles(
				rad(3 * s.Alert + 8 * s.Gape - 4 * s.Gulp),
				rad(5 * bend + 5 * s.Shake),
				0
			)
	elseif name == "Jaw" then
		local hunt = swim:Lerp(CFrame.Angles(rad(-16), 0, 0), s.Alert)
		local close = 14 - 22 * s.Gulp
		return hunt:Lerp(CFrame.Angles(rad(close), 0, 0), lock)
			:Lerp(CFrame.Angles(rad(-53), 0, 0), s.Gape)
	elseif name == "LureBase" then
		return swim * CFrame.Angles(rad(-13 * lock + 9 * s.Shake), 0, 0)
	end
	return swim
end

return Pose
