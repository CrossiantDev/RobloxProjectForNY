--!strict
-- The warehouse observer is a local, non-colliding skin. The original watcher owns navigation and combat.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")
local AudioConfig = require(ReplicatedStorage.Shared.Config.AudioConfig)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local Motion = require(script.Parent.ListenerMotion)
local ListenerGrab = require(script.Parent.ListenerGrab)
local Listener = {}
local plane = Vector3.new(1, 0, 1)
local function ease(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

local function heading(frame: CFrame, goal: Vector3, previous: number): number
	local v = frame:PointToObjectSpace(goal)
	if v.X * v.X + v.Z * v.Z < 0.25 then
		return 0
	end
	-- A point almost directly behind the bell should not switch ears
	-- every time network noise moves it across the +/- pi seam.
	if v.Z < 0 and math.abs(v.X) < -0.2 * v.Z and math.abs(previous) > 0.05 then
		return if previous < 0 then -1.16 else 1.16
	end
	return math.clamp(math.atan2(v.X, v.Z), -1.16, 1.16)
end

local function locomotion(state: string): boolean
	return state == "Patrol" or state == "Chase" or state == "Investigate"
end

-- The watcher is server-owned. Reconstruct the travel BETWEEN distinct XZ
-- observations, then apply an exact critically damped step. No extrapolation:
-- the visible root settles at the last observation if a gate stops the hunt.
local function newPath()
	return {
		sample = Vector3.zero,
		start = Vector3.zero,
		ramp = Vector3.zero,
		gap = 0,
		span = 0,
		velocity = Vector3.zero,
		yaw = 0,
		spin = 0,
	}
end

local function followPath(
	path: typeof(newPath()),
	last: CFrame?,
	raw: CFrame,
	dt: number,
	walking: boolean,
	lock: number
): (CFrame, boolean)
	local point = raw.Position
	local facing = raw.LookVector
	local angle = math.atan2(-facing.X, -facing.Z)
	local delta = point - path.sample
	if not last or delta.Magnitude > 5 or dt > 0.2 then
		path.sample, path.start, path.ramp = point, point, point
		path.velocity, path.yaw, path.spin = Vector3.zero, angle, 0
		path.gap, path.span = 0.15, math.min(dt, 0.05)
		return CFrame.new(point) * CFrame.Angles(0, angle, 0), true
	end
	path.gap += dt
	if not walking then
		path.sample, path.start, path.ramp = point, point, point
		path.gap, path.span = 0.15, dt
	elseif delta.X * delta.X + delta.Z * delta.Z > 0.000004 then
		local gap = if path.gap > 0.145 then dt else path.gap
		path.span += (math.min(gap, 0.1) - path.span) * 0.38
		path.start, path.sample, path.gap = path.ramp, point, 0
	end
	local u = math.min(1, (path.gap + dt) / math.max(path.span, 0.001))
	path.ramp = path.start:Lerp(path.sample, u)
	local goal = Vector3.new(path.ramp.X, point.Y, path.ramp.Z)
	local rate = if walking then 2 / (0.036 + 0.9 * dt) else 48
	local decay = math.exp(-rate * dt)
	local errorPos = last.Position - goal
	local change = (path.velocity + errorPos * rate) * dt
	path.velocity = (path.velocity - change * rate) * decay * (1 - lock)
	local display = goal + (errorPos + change) * decay * (1 - lock)

	-- Follow the shortest yaw arc without inheriting physical pitch/roll.
	local errorYaw = (path.yaw - angle + math.pi) % (2 * math.pi) - math.pi
	local stiffness = if walking then 19 else 32
	local attenuation = math.exp(-stiffness * dt) * (1 - lock)
	local correction = (path.spin + stiffness * errorYaw) * dt
	path.spin = (path.spin - stiffness * correction) * attenuation
	local step = (errorYaw + correction) * attenuation - errorYaw
	if walking then
		step = math.clamp(step, -9 * dt, 9 * dt)
		path.spin = math.clamp(path.spin, -9, 9)
	end
	path.yaw = (path.yaw + step + math.pi) % (2 * math.pi) - math.pi
	return CFrame.new(display) * CFrame.Angles(0, path.yaw, 0), false
end

function Listener.Start(scope: any)
	local skin: Model? = nil
	local old: BasePart? = nil
	local alpha = 0
	local pieces: { [string]: BasePart } = {}
	local rest: Motion.Pose = {}
	local pose: Motion.Pose = {}
	local previous: Motion.Pose = {}
	local transition: Motion.Transition = {
		from = previous,
		alpha = 1,
		victim = nil,
		keepStride = false,
		plants = { {}, {} },
	}
	local keys: { number } = {}
	local path = newPath()
	local humanoid: Humanoid? = nil
	local phase, clock, stride, run, aim, turn, speed = 0, 0, 0, 0, 0, 0, 0
	local lastFrame: CFrame? = nil
	local lastState = ""
	local lastAge = 0
	local blend = 1
	local stepSound: Sound? = nil
	local lastStepAt = 0
	local warned = false
	local function clear()
		if old and old.Parent then
			old.LocalTransparencyModifier = alpha
			local owner = old.Parent
			if owner:IsA("Model") then
				owner:SetAttribute("ListenerVisualActive", false)
			end
		end
		if skin then
			skin:Destroy()
		end
		skin, old, lastFrame, humanoid = nil, nil, nil, nil
		if stepSound ~= nil then
			stepSound:Destroy()
			stepSound = nil
		end
		lastStepAt = 0
		phase, clock, stride, run, aim, turn, speed = 0, 0, 0, 0, 0, 0, 0
		lastState = ""
		table.clear(pieces)
		table.clear(rest)
		table.clear(pose)
		table.clear(previous)
	end
	scope:Add(clear)
	scope:Connect(RunService.PreRender, function(dt: number)
		local model = Workspace:FindFirstChild("StationWatcher")
		local root = model and model:FindFirstChild("HumanoidRootPart")
		local body = model and model:FindFirstChild("BodyMesh")
		if
			not model
			or not root
			or not root:IsA("BasePart")
			or root.Position.Z > -284
			or not body
			or not body:IsA("BasePart")
		then
			if skin then
				clear()
			end
			return
		end
		if old ~= body then
			clear()
			local source = ReplicatedStorage:FindFirstChild("ListenerJoints")
			local parts = 0
			if source and source:IsA("Model") then
				for _, piece in source:GetChildren() do
					if piece:IsA("BasePart") then
						parts += 1
					end
				end
			end
			if not source or not source:IsA("Model") or parts == 0 then
				if not warned then
					warn(string.format("[Listener] ListenerJoints unusable (parts=%d)", parts))
					warned = true
				end
				return
			end
			local copy = source:Clone() :: Model?
			if copy == nil then
				if not warned then
					warn("[Listener] ListenerJoints clone failed")
					warned = true
				end
				return
			end
			for _, piece in copy:GetChildren() do
				if piece:IsA("BasePart") then
					pieces[piece.Name] = piece
					rest[piece.Name] = piece.CFrame
				end
			end
			skin = copy
			humanoid = model:FindFirstChildOfClass("Humanoid")
			alpha = body.LocalTransparencyModifier
			old = body
			body.LocalTransparencyModifier = 1
			copy.Name = "ListenerVisual"
			copy.Parent = Workspace
			model:SetAttribute("ListenerVisualActive", true)
			warned = false
		end
		if lastFrame and Workspace:GetAttribute("Paused") then
			return
		end
		dt = math.max(dt, 0.0001)
		local state = model:GetAttribute("State") or "Patrol"
		local epoch = model:GetAttribute("MotionStart")
		local target = model:GetAttribute("HeardPoint")
		local breach = model:GetAttribute("BreachStart")
		if breach and state ~= "Stunned" and state ~= "Attacking" and state ~= "Finisher" then
			state = "Breach"
			epoch = breach
			target = model:GetAttribute("BreachPoint")
		end
		local t = if typeof(epoch) == "number"
			then math.max(0, Workspace:GetServerTimeNow() - epoch)
			else clock
		transition.victim = nil
		local stage: CFrame? = nil
		if state == "Finisher" then
			t, transition.victim, stage = ListenerGrab.Sample(root, t)
		end
		local walking = locomotion(state)
		local raw = Motion.base(stage or root.CFrame)
		-- Take out all visual lag before either hand has to make contact.
		local lock = if state == "Attacking"
			then ease(t / (GameConfig.LISTENER_HIT_DELAY * 0.8))
			elseif state == "Finisher" then ease(t / 0.19)
			else 0
		local base, reset = followPath(path, lastFrame, raw, dt, walking, lock)
		if reset then
			lastState, speed, stride, run, turn, aim = "", 0, 0, 0, 0, 0
		end
		local advance = if lastFrame and not reset
			then ((base.Position - lastFrame.Position) * plane).Magnitude
			else 0
		transition.base = base
		if reset or (not walking and lastState ~= state) then
			Motion.releaseFeet(transition)
		end
		-- A second petard can restart the recoil without changing State.
		if state ~= lastState or (state == "Stunned" and t < lastAge - 0.05) then
			for name, matrix in pose do
				previous[name] = matrix
			end
			transition.keepStride = locomotion(lastState)
				and walking
				and (blend == 1 or transition.keepStride)
			blend = if lastState == "" then 1 else 0
			lastState = state
		end
		lastAge = t
		local follow = 1 - math.exp(-dt * 14)
		-- Measure what was rendered, not the requested velocity. A blocked chase
		-- must settle onto both feet rather than running in place against a gate.
		local measured = if walking
			then math.min(advance / dt, GameConfig.MONSTER_CHASE_SPEED * 2)
			else 0
		speed += (measured - speed) * follow
		local moving = ease((speed - 0.18) / 3.6)
		stride += (moving - stride) * follow
		local sprint = if state == "Chase" then ease((speed - 3.8) / 9) else 0
		run += (sprint - run) * (1 - math.exp(-dt * 9))
		clock += dt
		-- Integrate actual rendered distance. Never throw away a packet's
		-- distance or restart the swing on Patrol ↔ Investigate ↔ Chase.
		if walking and stride > 0.005 then
			local prevPhase = phase
			phase = (phase + advance / (Motion.strideLength(run) * math.max(stride, 0.65))) % 1
			if stride > 0.2 and advance > 0 and phase ~= prevPhase then
				local span = (phase - prevPhase) % 1
				local function touched(mark: number): boolean
					local d = (mark - prevPhase) % 1
					return d > 0 and d <= span + 1e-6
				end
				if touched(0) or touched(0.5) then
					local nowClk = os.clock()
					if nowClk - lastStepAt >= 0.14 then
						lastStepAt = nowClk
						local spec = AudioConfig.Sfx.StepWatcher
						if spec ~= nil then
							local snd = stepSound
							if snd == nil or snd.Parent ~= root then
								snd = Instance.new("Sound")
								snd.Name = "SyncedFootstep"
								snd.SoundId = spec.SoundId
								snd.Volume = spec.Volume
								snd.RollOffMaxDistance = spec.RollOffMaxDistance or 85
								local sfxGroup = SoundService:FindFirstChild("SFX")
								if sfxGroup ~= nil and sfxGroup:IsA("SoundGroup") then
									snd.SoundGroup = sfxGroup
								end
								snd.Parent = root
								stepSound = snd
							end
							snd.PlaybackSpeed = 0.93 + math.random() * 0.14
							snd.Volume = spec.Volume
							snd:Play()
						end
					end
				end
			end
		end
		local wanted = if typeof(target) == "Vector3" then heading(base, target, aim) else 0
		if state == "Chase" then
			-- The server doesn't expose the player id. Lead the chest with its
			-- current MoveTo goal, falling back to the unsmoothed heading.
			wanted = heading(base, base.Position - raw.LookVector * 4, aim)
			local goal = if humanoid then humanoid.WalkToPoint else nil
			if goal then
				local distance = ((goal - raw.Position) * plane).Magnitude
				if distance > 2 and distance < GameConfig.MONSTER_VISION_RANGE * 1.5 then
					wanted += (heading(base, goal, aim) - wanted) * ease((distance - 2) / 3)
				end
			end
		end
		local look = (wanted - aim) * (1 - math.exp(-dt * 17))
		aim += if state == "Chase" then math.clamp(look, -6.5 * dt, 6.5 * dt) else look
		local steering = math.clamp(path.spin / 4, -1, 1)
		turn += (steering - turn) * follow
		lastFrame = base
		local range = model:GetAttribute("ContactRange")
		if state == "Breach" and typeof(target) == "Vector3" then
			range = ((target - base.Position) * Vector3.new(1, 0, 1)).Magnitude
		end
		local stunDuration = if state == "Stunned" then model:GetAttribute("StunDuration") else nil
		local duration = if state == "Attacking"
			then 0.065
			elseif state == "Stunned" then 0.07
			elseif state == "Patrol" and not transition.keepStride then 0.21
			else 0.14
		-- Replication can skip the wind-up. Never blend past an impact marker.
		local age = if state == "Attacking"
				or state == "Finisher"
				or state == "Stunned"
			then t
			else 0
		blend = math.min(1, math.max(blend + dt / duration, age / duration))
		transition.alpha = blend * blend * (3 - 2 * blend)
		Motion.evaluate(
			pose,
			keys,
			state,
			t,
			clock,
			phase,
			stride,
			run,
			aim,
			turn,
			range,
			stunDuration,
			transition
		)
		for name, piece in pieces do
			piece.CFrame = base * pose[name] * rest[name]
		end
	end)
end
return Listener
