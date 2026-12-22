--!strict
-- The listener pulls apart an afterimage, never the character or its joints.
-- Every nearby viewer sees the same grip; only the victim lends us a camera.
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local Motion = require(script.Parent.ListenerMotion)

local ListenerGrab = {}
local cf, rot = CFrame.new, CFrame.Angles

local function smooth(t: number, a: number, b: number): number
	local u = math.clamp((t - a) / (b - a), 0, 1)
	return u * u * (3 - 2 * u)
end

type Piece = { part: BasePart, rest: CFrame, lower: boolean, arm: boolean }
type Grip = { root: BasePart, origin: CFrame, stage: CFrame, impact: number, confirmed: number? }
local active: Grip? = nil

-- One presentation clock for both the hands and the echo. Hold tension until
-- the server confirms impact, then catch up during release, not mid-split.
function ListenerGrab.Sample(root: BasePart, age: number): (number, CFrame?, CFrame?)
	local grip = active
	if not grip or grip.root ~= root then
		return age, nil, nil
	end
	local confirmed = grip.confirmed
	if not confirmed then
		return math.min(age, grip.impact), grip.origin, grip.stage
	end
	local after = math.max(0, age - confirmed)
	local time = grip.impact + after
	return time + (age - time) * smooth(after, 0.17, 0.39), grip.origin, grip.stage
end

local function silhouette(character: Model, root: BasePart, scope: any): (Model, { Piece })
	local shadow = Instance.new("Model")
	shadow.Name = "ListenerEcho"
	scope:Add(shadow)
	local pieces: { Piece } = {}

	for _, source in character:GetChildren() do
		if not source:IsA("BasePart") or source == root or not source.Archivable then
			continue
		end
		local copy = source:Clone()
		for _, child in copy:GetChildren() do
			if child:IsA("SpecialMesh") then
				child.TextureId = ""
			else
				child:Destroy()
			end
		end
		copy.Anchored = true
		copy.CanCollide, copy.CanTouch, copy.CanQuery = false, false, false
		copy.CastShadow = false
		copy.LocalTransparencyModifier = 0
		copy.Color = Color3.fromRGB(18, 30, 34)
		copy.Material = Enum.Material.SmoothPlastic
		if copy:IsA("MeshPart") then
			copy.TextureID = ""
		end
		copy.Parent = shadow
		local name = source.Name
		table.insert(pieces, {
			part = copy,
			rest = root.CFrame:ToObjectSpace(source.CFrame),
			lower = name == "LowerTorso" or name:find("Leg") ~= nil or name:find("Foot") ~= nil,
			arm = name:find("Arm") ~= nil or name:find("Hand") ~= nil,
		})
	end
	return shadow, pieces
end

local function hideCharacter(character: Model, scope: any)
	local hidden: { [BasePart | Decal]: number } = {}
	scope:Add(function()
		for part, transparency in hidden do
			if part.Parent and part.Transparency == 1 then
				part.Transparency = transparency
			end
		end
	end)
	for _, part in character:GetDescendants() do
		if (part:IsA("BasePart") or part:IsA("Decal")) and part.Transparency < 1 then
			hidden[part] = part.Transparency
			part.Transparency = 1
		end
	end
end

local function lightEcho(shadow: Model, fallback: BasePart): (Highlight, PointLight)
	local rim = Instance.new("Highlight")
	rim.DepthMode = Enum.HighlightDepthMode.Occluded
	rim.FillColor = Color3.fromRGB(32, 49, 54)
	rim.FillTransparency = 0.14
	rim.OutlineColor = Color3.fromRGB(164, 208, 202)
	rim.OutlineTransparency = 0.22
	rim.Parent = shadow
	-- A small practical light reveals the contact even after the flashlight drops.
	local light = Instance.new("PointLight")
	light.Shadows = false
	light.Range = 14
	light.Color = Color3.fromRGB(164, 198, 207)
	light.Brightness = 1.55
	light.Parent = shadow:FindFirstChild("UpperTorso") or shadow:FindFirstChild("Torso") or fallback
	return rim, light
end

local function frameShot(
	scope: any,
	camera: Camera,
	stage: CFrame,
	character: Model,
	monster: Instance,
	impact: number
)
	local previousType, previousFocus, previousFrame =
		camera.CameraType, camera.Focus, camera.CFrame
	camera.CameraType = Enum.CameraType.Scriptable
	scope:Add(function()
		if camera.Parent and camera.CameraType == Enum.CameraType.Scriptable then
			camera.Focus, camera.CFrame = previousFocus, previousFrame
			camera.CameraType = previousType
		end
	end)

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character, monster }
	params.RespectCanCollide = true
	local function clearance(origin: Vector3, offset: Vector3): number
		local hit = Workspace:Raycast(origin, offset, params)
		return if hit then math.max(0.05, hit.Distance - 0.45) else offset.Magnitude
	end
	local center = stage:PointToWorldSpace(Vector3.new(0, 0, -2.65))
	local side = 1
	local best = -1
	local cameraSide = stage:PointToObjectSpace(previousFrame.Position).X
	for _, sign in { 1, -1 } do
		local wide = stage:VectorToWorldSpace(Vector3.new(7.8 * sign, -0.44, -4.65))
		local close = stage:VectorToWorldSpace(Vector3.new(6.2 * sign, -0.86, -3.75))
		local distance = math.min(
			clearance(center - Vector3.yAxis * 0.5, wide),
			clearance(center + Vector3.yAxis * 0.48, close)
		)
		if cameraSide * sign > 0 then
			distance += 0.35
		end
		if distance > best then
			side, best = sign, distance
		end
	end
	local steady = GuiService.ReducedMotionEnabled
		or Workspace:GetAttribute("ScreamerMode") == "Soft"
	local radius = math.huge
	local elapsed = 0
	return function(t: number, sinceImpact: number, dt: number)
		-- Carry the camera into the shot instead of snapping it to a side.
		-- Rise with the catch, hold on the tilted bell, then pull away once.
		elapsed += dt
		local push = if steady then 0.35 else smooth(t, 0.08, impact - 0.12)
		local lift = if steady then 0.5 else smooth(t, 0.29, 0.78)
		local recoil = if steady then 0 else smooth(sinceImpact, 0, 0.18)
		local pressure = if steady then 0 else smooth(t, impact - 0.115, impact) * (1 - recoil)
		local focus = center
			+ Vector3.new(0, -0.5 + lift * 0.98 - pressure * 0.19 - recoil * 0.2, 0)
		local offset = stage:VectorToWorldSpace(
			Vector3.new(
				side * (7.8 - 1.6 * push + 1.25 * recoil),
				-0.44 - 0.42 * push,
				-4.65 + 0.9 * push - 0.6 * recoil
			)
		)
		-- Retract immediately for obstacles, ease back out past shelf edges.
		radius = math.min(clearance(focus, offset), radius + dt * 9)
		local eye = focus + offset.Unit * radius
		local roll = if steady then 0 else side * 0.028 * (push - recoil)
		local shot = CFrame.lookAt(eye, focus) * rot(0, 0, roll)
		local blend = smooth(elapsed, 0, 0.25) * (1 - smooth(sinceImpact, 0.22, 0.39))
		camera.CFrame = previousFrame:Lerp(shot, blend)
		camera.Focus = previousFocus:Lerp(cf(focus), blend)
	end
end

function ListenerGrab.Play(scope: any, data: { [string]: any }, target: Player): (() -> ())?
	local camera = Workspace.CurrentCamera
	local character = target.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local monsterRoot: BasePart = data.MonsterRoot
	local monster = monsterRoot.Parent
	local stage: CFrame = data.ListenerFrame
	local origin: CFrame = data.VictimFrame
	local localVictim = target == Players.LocalPlayer
	if not camera or not character or not root or not root:IsA("BasePart") or not monster then
		return nil
	end
	if not localVictim and (camera.CFrame.Position - origin.Position).Magnitude > 135 then
		return nil
	end
	if
		localVictim
		and (
			camera.CameraType ~= Enum.CameraType.Custom
			or Workspace:GetAttribute("ScreamerMode") == "Off"
		)
	then
		return nil
	end

	local shadow, pieces = silhouette(character, root, scope)
	if #pieces == 0 then
		scope:Clean()
		return nil
	end
	local rim, light = lightEcho(shadow, pieces[1].part)
	local shoot = if localVictim
		then frameShot(scope, camera, stage, character, monster, data.ImpactDelay)
		else nil
	hideCharacter(character, scope)
	shadow.Parent = Workspace
	local epoch: number = data.StartedAt
	local grip: Grip = {
		root = monsterRoot,
		origin = Motion.base(stage):ToObjectSpace(origin),
		stage = stage,
		impact = data.ImpactDelay,
		confirmed = nil,
	}
	active = grip
	scope:Add(function()
		if active == grip then
			active = nil
		end
	end)
	local started = false
	local age = 0
	local base = Motion.base(stage)
	local function render(dt: number)
		if
			not monsterRoot.Parent
			or target.Character ~= character
			or not root.Parent
			or Workspace.CurrentCamera ~= camera
			or Workspace:GetAttribute("FinaleActive")
			or (localVictim and camera.CameraType ~= Enum.CameraType.Scriptable)
		then
			scope:Clean()
			return
		end
		if Workspace:GetAttribute("Paused") then
			return
		end
		local state = monster:GetAttribute("State")
		if state == "Finisher" then
			started = true
			epoch = monster:GetAttribute("MotionStart") or epoch
		elseif started and not grip.confirmed then
			scope:Clean()
			return
		end
		age = math.max(0, Workspace:GetServerTimeNow() - epoch)
		local confirmed = grip.confirmed
		local after = if confirmed then math.max(0, age - confirmed) else 0
		if after >= 0.4 or age > data.Duration + 0.35 then
			scope:Clean()
			return
		end
		local t = ListenerGrab.Sample(monsterRoot, age)
		local top, bottom, lift, strain, split = Motion.grip(t, grip.origin)
		-- Highlight skips translucent avatar parts on mobile. Keep them opaque
		-- through separation; dim the contour first, then let the shadow dissolve.
		local dim = smooth(after, 0.17, 0.28)
		local fade = smooth(after, 0.28, 0.39)
		rim.OutlineTransparency = 0.22 + dim * 0.78
		rim.FillTransparency = 0.14 + dim * 0.86
		light.Brightness = (1.55 + 1.85 * split) * (1 - smooth(after, 0.16, 0.39))
		local upper, lower = base * top, base * bottom
		local arms = upper
			* cf(0, 0.66, 0)
			* rot(0.54 * lift - 0.18 * strain, 0, 0)
			* cf(0, -0.66, 0)
		for _, piece in pieces do
			local group = if piece.lower then lower elseif piece.arm then arms else upper
			piece.part.CFrame = group * piece.rest
			piece.part.Transparency = fade
		end
		if fade >= 1 then
			shadow.Parent = nil
		end
		if shoot then
			shoot(t, after, dt)
		end
	end
	scope:Connect(RunService.PreRender, render)
	render(0)
	-- Do not split on prediction: a teammate can still interrupt the wind-up.
	return function()
		if not grip.confirmed then
			grip.confirmed = if Workspace:GetAttribute("Paused")
				then age
				else math.max(0, Workspace:GetServerTimeNow() - epoch)
		end
	end
end

return ListenerGrab
