--!strict
-- One local six-second shot. No changes to StationWatcher, its target or the server clock.
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local Config = require(ReplicatedStorage.Shared.Config.GameConfig)
local Audio = require(script.Parent.Parent.Controllers.AudioController)
local ListenerBlackout = require(script.Parent.ListenerBlackout)
local Motion = require(script.Parent.ListenerMotion)
local Set = require(script.Parent.WarehouseOfficeSet)

local Breach = {}
local cf, rot, v = CFrame.new, CFrame.Angles, Vector3.new
local BREAK = 2.45
local RUN = 2.78
local ATTACK = 4.78
local HIT = ATTACK + Config.LISTENER_HIT_DELAY

local function ramp(t: number, a: number, b: number): number
	local x = math.clamp((t - a) / (b - a), 0, 1)
	return x * x * (3 - 2 * x)
end

local function knock(t: number, at: number): number
	local age = t - at
	return if age < 0 then 0 else math.exp(-age * 9) * math.sin(age * 33)
end

local function intruder(room: Set.Room): (number) -> ()
	-- ListenerJoints is the articulated U66Listener. Older places have only the
	-- original six rigid meshes, with the same +Z bind pose and sole at Y=0.
	local source = ReplicatedStorage:FindFirstChild("ListenerJoints")
	if not source or not source:IsA("Model") or #source:GetChildren() ~= 16 then
		source = ReplicatedStorage:FindFirstChild("U66Listener")
	end
	local actor = Instance.new("Model")
	actor.Name = "U66Listener"
	local parts: { [string]: BasePart } = {}
	local rest: Motion.Pose = {}
	if source then
		for _, original in source:GetChildren() do
			if original:IsA("BasePart") then
				local piece = original:Clone()
				piece.Anchored = true
				piece.CanCollide = false
				piece.CanTouch = false
				piece.CanQuery = false
				piece.CastShadow = false
				piece.LocalTransparencyModifier = 0
				local joint = piece.Name:gsub("^Shin", "Thigh"):gsub("^Claw", "Sleeve")
				parts[joint] = piece
				rest[joint] = piece.CFrame
				piece.Parent = actor
			end
		end
	end
	if not parts.Ear or not parts.Coat then
		actor:Destroy()
		warn("[WarehouseOffice] Missing ListenerJoints / U66Listener")
		return function() end
	end
	-- Own the copy even when Stop interrupts the shot before the door opens.
	for name, piece in parts do
		piece.CFrame = room.passage * cf(0, 0, -5.6) * rest[name]
	end
	actor.Parent = room.model
	local pose: Motion.Pose = {}
	local keys: { number } = {}
	local blend: Motion.Transition = { from = {}, alpha = 1, keepStride = false }
	local last = ""
	local reach = 4.45
	local stride = Motion.strideLength(1)
	return function(t: number)
		local walk = ramp(t, RUN, ATTACK)
		local distance = (8.5 - reach + 5.6) * walk
		local state = if t < RUN then "Breach" elseif t < ATTACK then "Chase" else "Attacking"
		local age = if state == "Breach"
			then (1.73 + t - BREAK) * Config.LISTENER_BREACH_DURATION / 2
			elseif state == "Chase" then t - RUN
			else t - ATTACK
		if state ~= last then
			for key, frame in pose do
				blend.from[key] = frame
			end
			last = state
		end
		blend.alpha = if not blend.from.Coat
			then 1
			else ramp(age, 0, if state == "Chase" then 0.21 else 0.073)
		local weight = if state == "Chase" then 4 * walk * (1 - walk) else 0
		Motion.evaluate(
			pose,
			keys,
			state,
			age,
			t,
			distance / stride,
			weight,
			weight,
			0,
			0,
			if state == "Breach" then 5.6 else reach,
			nil,
			blend
		)
		local root = room.passage * cf(0, 0, distance - 5.6)
		for name, piece in parts do
			piece.CFrame = root * (pose[name] or CFrame.identity) * rest[name]
		end
	end
end

export type Shot = (number, number) -> (CFrame, number, number)

function Breach.Begin(
	room: Set.Room,
	start: CFrame,
	startFov: number,
	fade: ColorCorrectionEffect
): Shot
	local mode = Workspace:GetAttribute("ScreamerMode")
	local steady = GuiService.ReducedMotionEnabled or mode == "Soft" or mode == "Off"
	local animate = intruder(room)
	local previous = -1
	local blackoutShown = false
	local retreat = room.base * cf(0, 4.22, 0.4)
	local gate = room.passage
	local bulb = room.alarm.Parent :: BasePart
	local function cue(t: number, at: number, sound: string, volume: number, pitch: number)
		if previous < at and t >= at and t - at < 0.32 then
			Audio.PlaySfx(sound, {
				Parent = bulb,
				VolumeScale = volume * (if steady then 0.45 else 1),
				PlaybackSpeed = pitch,
			})
		end
	end

	return function(t: number, aspect: number): (CFrame, number, number)
		local darkness = if mode == "Off"
			then ramp(t, 3.12, 4.13)
			else ramp(t, HIT - 0.025, HIT + 0.33)
		fade.Brightness = -darkness
		fade.TintColor = Color3.new(1 - darkness, 1 - darkness, 1 - darkness)
		local jolt = knock(t, 0.2) * 0.55 + knock(t, 1.46) + knock(t, BREAK) * 1.48
		local open = ramp(t, BREAK, 2.82)
		local swing = 1.71 * open - 0.14 * ramp(t, 2.82, 3.1) + 0.034 * jolt
		room.door:PivotTo(room.hinge * rot(0, room.side * swing, 0))
		room.alarm.Brightness = 1.55 + math.abs(jolt) * 1.45 + open * 0.91
		room.workLight.Brightness = 2.5 - 1.32 * open - 0.56 * math.abs(jolt)
		room.backlight.Brightness = open * 3.5
		if t >= BREAK and darkness < 1 then
			animate(t)
		end
		cue(t, 0.2, "MonsterImpact", 0.47, 0.74)
		cue(t, 1.46, "MonsterImpact", 0.7, 0.84)
		cue(t, BREAK, "MonsterImpact", 0.9, 0.64)
		cue(t, BREAK + 0.05, "MetalDoorOpen", 0.8, 1.15)
		if mode ~= "Off" then
			cue(t, 3.13, "MonsterGrowl", 0.7, 0.87)
			cue(t, HIT, "MonsterHit", 0.94, 0.91)
		end
		if not blackoutShown and t >= HIT then
			blackoutShown = true
			-- Keep the breach shot running to its full 6s end underneath the verdict screen.
			ListenerBlackout.Show()
		end
		previous = t

		-- First withdraw from the tube, then turn in the chair, not through the monitors.
		local pull = ramp(t, 0, 0.4)
		local turn = ramp(t, 0.28, 1.13)
		local rush = ramp(t, RUN, ATTACK)
		local recoil = if steady then 0 else ramp(t, HIT, HIT + 0.13)
		local shake = if steady then 0 else jolt * 0.024
		local eye = gate * v(0, 4.22 - recoil * 0.42, 8.5 + recoil * 0.47)
		local aim = gate * v(0, 4.78 + rush * 1.76 - ramp(t, ATTACK, HIT) * 1.55, rush * 4.65)
		local shot = CFrame.lookAt(eye, aim) * rot(shake, 0, -room.side * (shake + 0.18 * recoil))
		local frame = start:Lerp(retreat, pull):Lerp(shot, turn)
		local fov = math.clamp(67 + (1 - math.min(1, aspect)) * 55 + 9 * rush, 67, 107)
		return frame, startFov + (fov - startFov) * pull, 8.5 - 4.65 * rush
	end
end

return Breach
