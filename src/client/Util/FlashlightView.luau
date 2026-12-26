--!strict
-- First-person viewmodel for the hand flashlight.
-- Cosmetic only: the real beam already lives on the camera (LightingController),
-- this module poses a local clone without moving the camera or its beam.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local ArenaCamera = require(script.Parent.ArenaCamera)

local V = Vector3.new
local CF = CFrame.new
local rot = CFrame.Angles
local rad = math.rad
local clamp = math.clamp

local FlashlightView = {}

-- The server normalizes the kit's units before replicating the view model.
local ART_FOLDER = "StationArt"
local ART_MODEL = "Flashlight"
local CLONE_NAME = "LocalFlashlightView"

-- Camera-space poses in studs. The art points down -Z with +Y up and a centred pivot,
-- so zero rotation already looks straight down the view axis.
local RAISED_POS = V(0.62, -0.55, -1.08)
local RAISED_PITCH, RAISED_YAW, RAISED_ROLL = 0.09, 0.4, 0.06
local LOWERED_POS = V(0.8, -1.45, -0.95)
local LOWERED_PITCH, LOWERED_YAW, LOWERED_ROLL = -0.95, 0.16, 0.42

-- Reference framing, used to keep the same on-screen footprint at any FOV/aspect.
local REFERENCE_FOV = 70
local REFERENCE_ASPECT = 1.78
local REFERENCE_TAN = math.tan(rad(REFERENCE_FOV) * 0.5)

local FIRST_PERSON_DISTANCE = 1.75
local EVAL_INTERVAL = 0.1

-- Raise spring: slightly underdamped so the hand overshoots and settles.
local RAISE_STIFFNESS_UP, RAISE_DAMPING_UP = 170, 22
local RAISE_STIFFNESS_DOWN, RAISE_DAMPING_DOWN = 120, 25
local RAISE_MIN, RAISE_MAX = -0.2, 1.25

-- Lag spring for camera inertia.
local SWAY_STIFFNESS, SWAY_DAMPING = 90, 14
local SWAY_GAIN = 2.6
local SWAY_MAX = 0.085

local BOB_SPEED_FLOOR = 0.6
local BOB_MAX_SPEED = 16

-- State
local _alive = false
local _started = false
local _isOn: (() -> boolean)? = nil
local _source: Model? = nil
local _clone: Model? = nil
local _dirty = true
local _isTouch = false

local _raise = 0
local _raiseVel = 0
local _sway = Vector2.zero
local _swayVel = Vector2.zero
local _lastLook = V(0, 0, -1)
local _bobPhase = 0
local _bobWeight = 0
local _eligible = false
local _nextEval = 0

local function markDirty()
	_dirty = true
end

local function destroyClone()
	if _clone ~= nil then
		_clone:Destroy()
		_clone = nil
	end
	_source = nil
end

local function findSource(): Model?
	local art = ReplicatedStorage:FindFirstChild(ART_FOLDER)
	if art == nil then
		return nil
	end
	local model = art:FindFirstChild(ART_MODEL)
	if model ~= nil and model:IsA("Model") then
		return model
	end
	return nil
end

local function buildClone(source: Model): Model
	local clone = source:Clone()
	clone.Name = CLONE_NAME
	for _, item in clone:GetDescendants() do
		if item:IsA("BasePart") then
			-- Purely visual prop: no physics, no raycast hits, no shadows.
			item.Anchored = true
			item.CanCollide = false
			item.CanQuery = false
			item.CanTouch = false
			item.CastShadow = false
			item.Massless = true
		elseif item:IsA("Light") then
			-- The beam is owned by the camera; never duplicate or move it.
			item.Enabled = false
		end
	end
	-- A tiny bounce from the reflector reveals the barrel in pitch-black
	-- aisles without changing the reach of the player's actual beam.
	local barrel = clone:FindFirstChildWhichIsA("BasePart", true)
	if barrel then
		local anchor = Instance.new("Attachment")
		anchor.Position = Vector3.new(0, 0.68, 0)
		anchor.Parent = barrel
		local fill = Instance.new("PointLight")
		fill.Color = Color3.fromRGB(232, 225, 208)
		fill.Range = 2.4
		fill.Brightness = 0.82
		fill.Parent = anchor
	end
	return clone
end

local function refresh(camera: Camera)
	local source = findSource()
	if source == _source and _clone ~= nil and _clone.Parent == camera then
		return
	end
	destroyClone()
	_source = source
	if source == nil then
		return
	end
	_clone = buildClone(source)
end

local function onDescendantAdded(child: Instance)
	if child.Name == ART_FOLDER or child.Name == ART_MODEL then
		_dirty = true
		return
	end
	local art = ReplicatedStorage:FindFirstChild(ART_FOLDER)
	if art ~= nil and child:IsDescendantOf(art) then
		_dirty = true
	end
end

local function onDescendantRemoved(child: Instance)
	if
		child.Name == ART_FOLDER
		or child.Name == ART_MODEL
		or child == _source
		or (_source ~= nil and child:IsDescendantOf(_source))
	then
		_dirty = true
	end
end

local function refreshInput()
	_isTouch = UserInputService.PreferredInput == Enum.PreferredInput.Touch
end

local function isFirstPerson(camera: Camera, character: Model): boolean
	local head = character:FindFirstChild("Head")
	if head == nil or not head:IsA("BasePart") then
		return false
	end
	return (camera.CFrame.Position - head.Position).Magnitude <= FIRST_PERSON_DISTANCE
end

local function evaluate(player: Player, camera: Camera): boolean
	if not ArenaCamera.IsFirstPersonActive() or camera.CameraType ~= Enum.CameraType.Custom then
		return false
	end
	if player:GetAttribute("IsDowned") == true or player:GetAttribute("IsRagdolled") == true then
		return false
	end
	local character = player.Character
	if character == nil then
		return false
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid == nil or humanoid.Health <= 0 then
		return false
	end
	if character:FindFirstChild("HumanoidRootPart") == nil then
		return false
	end
	return isFirstPerson(camera, character)
end

local function readIsOn(): boolean
	local getter = _isOn
	if getter == nil then
		return false
	end
	local ok, value = pcall(getter)
	return ok and value == true
end

local function stepRaise(target: number, dt: number)
	local stiffness = if target > _raise then RAISE_STIFFNESS_UP else RAISE_STIFFNESS_DOWN
	local damping = if target > _raise then RAISE_DAMPING_UP else RAISE_DAMPING_DOWN
	local steps = clamp(math.ceil(dt / 0.006), 1, 10)
	local h = dt / steps
	for _ = 1, steps do
		local accel = (target - _raise) * stiffness - _raiseVel * damping
		_raiseVel += accel * h
		_raise += _raiseVel * h
	end
	_raise = clamp(_raise, RAISE_MIN, RAISE_MAX)
end

local function stepSway(camera: Camera, dt: number, scale: number)
	local look = camera.CFrame.LookVector
	local delta = look - _lastLook
	_lastLook = look
	if delta.Magnitude > 0.5 then
		-- Teleport or camera swap: do not fling the prop.
		return
	end
	local frame = camera.CFrame
	_swayVel -= Vector2.new(delta:Dot(frame.RightVector), delta:Dot(frame.UpVector)) * SWAY_GAIN * scale
	local steps = clamp(math.ceil(dt / 0.008), 1, 6)
	local h = dt / steps
	for _ = 1, steps do
		local accel = -_sway * SWAY_STIFFNESS - _swayVel * SWAY_DAMPING
		_swayVel += accel * h
		_sway += _swayVel * h
	end
	_sway = Vector2.new(clamp(_sway.X, -SWAY_MAX, SWAY_MAX), clamp(_sway.Y, -SWAY_MAX, SWAY_MAX))
end

local function onRender(dt: number)
	if not _alive then
		return
	end
	local player = Players.LocalPlayer
	local camera = Workspace.CurrentCamera
	if player == nil or camera == nil then
		return
	end

	if _dirty then
		_dirty = false
		refresh(camera)
	end

	local clone = _clone
	if clone == nil then
		return
	end
	local now = os.clock()
	if now >= _nextEval then
		_nextEval = now + EVAL_INTERVAL
		_eligible = evaluate(player, camera)
	end

	local target = if _eligible and readIsOn() then 1 else 0
	local settled = math.abs(_raise - target) < 0.002 and math.abs(_raiseVel) < 0.02
	if
		not _eligible
		or camera.CameraType ~= Enum.CameraType.Custom
		or (settled and target == 0)
	then
		if clone.Parent then
			clone.Parent = nil
		end
		_raise, _raiseVel = 0, 0
		return
	end

	stepRaise(target, dt)

	local bobScale = if _isTouch then 0.3 else 1
	local swayScale = if _isTouch then 0.35 else 1
	stepSway(camera, dt, swayScale)

	local character = player.Character
	local root = if character ~= nil then character:FindFirstChild("HumanoidRootPart") else nil
	local speed = 0
	if root ~= nil and root:IsA("BasePart") then
		local velocity = root.AssemblyLinearVelocity
		speed = V(velocity.X, 0, velocity.Z).Magnitude
	end
	local bobTarget = if speed > BOB_SPEED_FLOOR then clamp(speed / BOB_MAX_SPEED, 0, 1) else 0
	_bobWeight += (bobTarget - _bobWeight) * math.min(1, dt * 6)
	_bobPhase += dt * (5.2 + speed * 0.42)
	if _bobPhase > math.pi * 200 then
		_bobPhase -= math.pi * 200
	end

	local bobX = math.sin(_bobPhase) * 0.02 * _bobWeight * bobScale
	local bobY = math.cos(_bobPhase * 2) * 0.016 * _bobWeight * bobScale
	local breathe = if _isTouch then 0 else math.sin(now * 1.3) * 0.004

	-- Keep the same screen footprint across FOV and aspect changes.
	local viewport = camera.ViewportSize
	local aspect = if viewport.Y > 0 then viewport.X / viewport.Y else REFERENCE_ASPECT
	local tan = math.tan(rad(camera.FieldOfView) * 0.5)
	local yScale = tan / REFERENCE_TAN
	local xScale = clamp(aspect / REFERENCE_ASPECT, 0.45, 1.2) * yScale

	local t = _raise
	local pos = LOWERED_POS:Lerp(RAISED_POS, t)
	if player:GetAttribute("WarehouseRole") == "Runner" then
		pos += V(0.11, -0.075, -0.03) * t
	end
	pos = V(pos.X * xScale + bobX + _sway.X, pos.Y * yScale + bobY + breathe + _sway.Y, pos.Z)
	local pitch = LOWERED_PITCH + (RAISED_PITCH - LOWERED_PITCH) * t + _sway.Y * 1.2
	local yaw = LOWERED_YAW + (RAISED_YAW - LOWERED_YAW) * t - _sway.X * 1.2
	local roll = LOWERED_ROLL + (RAISED_ROLL - LOWERED_ROLL) * t + bobX * 2

	clone:PivotTo(camera.CFrame * CF(pos) * rot(pitch, yaw, roll))
	if clone.Parent ~= camera then
		clone.Parent = camera
	end
end

function FlashlightView.Start(scope: any, isOn: () -> boolean)
	if _started then
		return
	end
	_started = true
	_alive = true
	_isOn = isOn
	_dirty = true
	refreshInput()

	-- Registered first so Trove cleanup stops the loop before disconnecting it.
	scope:Add(function()
		_alive = false
		destroyClone()
		_isOn = nil
		_started = false
	end)

	scope:Connect(ReplicatedStorage.DescendantAdded, onDescendantAdded)
	scope:Connect(ReplicatedStorage.DescendantRemoving, onDescendantRemoved)
	scope:Connect(Workspace:GetPropertyChangedSignal("CurrentCamera"), markDirty)
	scope:Connect(UserInputService:GetPropertyChangedSignal("PreferredInput"), refreshInput)
	scope:Connect(RunService.RenderStepped, onRender)
end

return FlashlightView
