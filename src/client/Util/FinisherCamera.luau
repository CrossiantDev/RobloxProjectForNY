--!strict

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local CameraShot = require(script.Parent.CameraShot)

local FinisherCamera = {}

local function smooth(t: number, from: number, to: number): number
	local x = math.clamp((t - from) / math.max(0.001, to - from), 0, 1)
	return x * x * (3 - 2 * x)
end

local function bone(model: Instance, name: string): Bone?
	local part = model:FindFirstChild("mixamorig:" .. name, true)
		or model:FindFirstChild(name, true)
	return if part and part:IsA("Bone") then part else nil
end

function FinisherCamera.Play(scope: any, data: { [string]: any }, steady: boolean)
	local camera = Workspace.CurrentCamera
	local character = Players.LocalPlayer.Character
	local victim = character and character:FindFirstChild("Head")
	local root = data.MonsterRoot
	if
		not camera
		or not character
		or not victim
		or not victim:IsA("BasePart")
		or typeof(root) ~= "Instance"
		or not root:IsA("BasePart")
		or not root.Parent
	then
		return
	end

	local model = if typeof(data.Monster) == "Instance" and data.Monster:IsA("Model")
		then data.Monster
		else root.Parent
	local head = bone(model, "Head")
	local left, right = bone(model, "LeftHand"), bone(model, "RightHand")
	local fallback = model:FindFirstChild("Head", true)
	local function face(): Vector3
		if head and head.Parent then
			return head.TransformedWorldCFrame.Position
		end
		if fallback and fallback:IsA("BasePart") and fallback.Parent then
			return fallback.Position
		end
		return root.Position + Vector3.yAxis * 3
	end

	-- StartedAt is server wall time, all markers are offsets in simulation time.
	local now = Workspace:GetServerTimeNow()
	local epoch = tonumber(data.StartedAt) or now
	local duration = math.max(0.1, tonumber(data.Duration) or 1.8)
	local impact =
		math.clamp(tonumber(data.ImpactTime) or tonumber(data.ImpactDelay) or 1.15, 0, duration)
	local grab = math.clamp(tonumber(data.GrabTime) or impact * 0.5, 0, impact)
	local release = math.clamp(tonumber(data.ReleaseTime) or impact + 0.26, impact, duration)
	local initialAge = math.max(0, now - epoch)
	if initialAge >= release then
		return
	end

	local initial, initialFocus = camera.CFrame, camera.Focus
	local restore = CameraShot.Take(camera)
	if not restore then
		return
	end
	scope:Add(restore)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { model, character }
	params.RespectCanCollide = true
	params.IgnoreWater = true

	-- The archivist may still be turning. Choose a side of the victim/monster
	-- axis once, so that turning the head cannot swing the camera through them.
	local axis = (victim.Position - root.Position) * Vector3.new(1, 0, 1)
	local forward = if axis.Magnitude > 0.1 then axis.Unit else root.CFrame.LookVector
	local side = forward:Cross(Vector3.yAxis)
	local aim = face():Lerp(victim.Position, 0.45)
	local function clearance(origin: Vector3, delta: Vector3): number
		if delta.Magnitude < 0.01 then
			return 0
		end
		local hit = Workspace:Spherecast(origin, 0.45, delta, params)
		-- Spherecast skips geometry overlapping its start sphere.
		local wall = Workspace:Raycast(origin, delta, params)
		return math.max(
			0,
			math.min(
				if hit then hit.Distance - 0.08 else delta.Magnitude,
				if wall then wall.Distance - 0.5 else delta.Magnitude
			)
		)
	end
	local best, bearing = -math.huge, side
	for _, direction in { side, -side, forward } do
		local offset = (direction + forward * 0.55 - Vector3.yAxis * 0.08).Unit
		local room = clearance(aim, offset * 7)
		local score = room
			+ (if direction == forward then -1 else 0)
			+ (if offset:Dot(initial.Position - aim) > 0 then 0.3 else 0)
		if score > best then
			best, bearing = score, offset
		end
	end

	local pausedAt: number? = if Workspace:GetAttribute("Paused") then now else nil
	scope:Connect(Workspace:GetAttributeChangedSignal("Paused"), function()
		local start = pausedAt
		if Workspace:GetAttribute("Paused") then
			pausedAt = Workspace:GetServerTimeNow()
		elseif start then
			epoch += Workspace:GetServerTimeNow() - start
			pausedAt = nil
		end
	end)

	local radius = math.huge
	scope:Connect(RunService.RenderStepped, function(dt: number)
		if
			Workspace.CurrentCamera ~= camera
			or camera.CameraType ~= Enum.CameraType.Scriptable
			or not root:IsDescendantOf(Workspace)
			or not victim.Parent
			or Players.LocalPlayer.Character ~= character
		then
			scope:Clean()
			return
		end
		if pausedAt then
			return
		end
		local t = math.max(0, Workspace:GetServerTimeNow() - epoch)
		if t >= duration then
			scope:Clean()
			return
		end

		local contact = victim.Position
		if left and left.Parent and right and right.Parent then
			local hands = left.TransformedWorldCFrame.Position:Lerp(
				right.TransformedWorldCFrame.Position,
				0.5
			)
			local hold = smooth(t, 0, grab) * (1 - smooth(t, release, release + 0.12))
			contact = contact:Lerp(hands, 0.55 * hold)
		end
		local target = face():Lerp(contact, 0.45)
		aim = aim:Lerp(target, 1 - math.exp(-(if steady then 10 else 20) * dt))
		local push = if steady then 0 else smooth(t, grab * 0.5, impact)
		local pull = if steady then 0 else smooth(t, release, duration)
		local blend = smooth(t - initialAge, 0, if steady then 0.32 else 0.2)
			* (1 - smooth(t, release, duration))
		local desired = aim + bearing * (6.9 - 1.45 * push + 1.9 * pull)
		-- Check the blended path as well as the final angle. Retract immediately
		-- beside a wall and ease back out after clearing the obstruction.
		local delta = initial.Position:Lerp(desired, blend) - aim
		radius = math.min(clearance(aim, delta), radius + 14 * dt)
		if radius < 0.6 then
			scope:Clean()
			return
		end
		local eye = aim + delta.Unit * radius
		local rotation = initial.Rotation:Lerp(CFrame.lookAt(eye, aim).Rotation, blend)
		camera.CFrame = CFrame.new(eye) * rotation
		camera.Focus = initialFocus:Lerp(CFrame.new(aim), blend)
	end)
end

return FinisherCamera
