--!strict
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Input = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Trove = require(ReplicatedStorage.Packages.Trove)
local Set = require(script.Parent.WarehouseOfficeSet)
local Breach = require(script.Parent.WarehouseOfficeBreach)

local Office = {}
local scope = Trove.new()
local room: Set.Room? = nil
local activeRole = ""
local focus = 0
local from = CFrame.identity
local fromFov, fromDepth, depth = 70, 7, 7
local travel = 1
local shot: Breach.Shot? = nil
local epoch = 0
local face = CFrame.Angles(0, math.pi, 0)
-- Живой CCTV Диспетчера временно занимает Workspace.CurrentCamera.
local externalCamera = false
local lastFrame: CFrame? = nil
local lastFov = 70

local function origin(role: string): CFrame
	local spawns = Workspace:FindFirstChild("Spawns")
	local marker = spawns and spawns:FindFirstChild("Warehouse_Spawn_" .. role)
	-- A private set above the warehouse roof keeps streamed props and avatars out of
	-- the camera without changing transparency, prompts or physics on the real map.
	local base = if marker and marker:IsA("BasePart")
		then marker.CFrame
		elseif role == "Dispatcher" then CFrame.new(-256, 10, -319)
		else CFrame.new(124, 10, -1010)
	return base + Vector3.new(0, 56, 0)
end

local function view(set: Set.Room, aspect: number): (CFrame, number, number)
	if focus == 0 then
		local back = math.clamp(6.1 / (1.51 * aspect) - 5.72, 0, 5)
		local half = math.max(0.49, 6.1 / ((5.72 + back) * aspect))
		return set.base * CFrame.new(0, 4.22, 0.4 + back),
			math.min(116, math.deg(2 * math.atan(half))),
			7.05 + back
	end
	local panel = set.screens[focus]
	local center = panel.CFrame * CFrame.new(0, 0, -panel.Size.Z / 2) * face
	-- Fit the entire glass and the return key, including on a portrait viewport.
	local halfHeight = math.max(1.32, 1.78 / aspect)
	local distance = math.max(2.65, halfHeight / 1.32)
	return center * CFrame.new(0, 0, distance),
		math.deg(2 * math.atan(halfHeight / distance)),
		distance
end

function Office.Focus(index: number)
	local camera = Workspace.CurrentCamera
	if
		not room
		or not camera
		or shot
		or index == focus
		or index % 1 ~= 0
		or index < 0
		or index > 3
	then
		return
	end
	from, fromFov, fromDepth = camera.CFrame, camera.FieldOfView, depth
	focus, travel = index, 0
end

function Office.Breach(serverTimestamp: number)
	local camera, set = Workspace.CurrentCamera, room
	if not set or not camera or shot then
		return
	end
	local fade = Instance.new("ColorCorrectionEffect")
	fade.Name = "WarehouseOfficeFade"
	fade.Parent = camera
	scope:Add(fade)
	epoch = serverTimestamp
	externalCamera = false
	local startFrame, startFov = camera.CFrame, camera.FieldOfView
	if externalCamera and lastFrame ~= nil then
		startFrame, startFov = lastFrame, lastFov
	end
	shot = Breach.Begin(set, startFrame, startFov, fade)
end

function Office.Stop()
	room, shot = nil, nil
	activeRole, focus, travel = "", 0, 1
	lastFrame = nil
	externalCamera = false
	scope:Clean()
end

-- Пока CCTV открыт, Office не пишет камеру и не ловит ввод; комната и фокус
-- сохраняются, а после снятия флага render снова ведёт камеру.
function Office.SetExternalCamera(active: boolean)
	externalCamera = active
end

function Office.IsActive(): boolean
	return room ~= nil
end

local function bindInput(set: Set.Room, camera: Camera)
	local gui = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { set.model }
	local pressed: { [InputObject]: Vector3 } = {}
	local mouseDown: Vector3? = nil
	scope:Connect(Input.InputBegan, function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			mouseDown = input.Position
		elseif input.UserInputType == Enum.UserInputType.Touch then
			pressed[input] = input.Position
		end
	end)
	scope:Connect(Input.InputEnded, function(input: InputObject, processed: boolean)
		local start: Vector3? = pressed[input]
		pressed[input] = nil
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			start, mouseDown = mouseDown, nil
		end
		if
			shot
			or externalCamera
			or Workspace:GetAttribute("Paused")
			or GuiService.MenuIsOpen
			or Input:GetFocusedTextBox()
		then
			return
		end
		if
			not processed
			and (
				input.KeyCode == Enum.KeyCode.Q
				or input.UserInputType == Enum.UserInputType.MouseButton2
			)
		then
			Office.Focus(0)
			return
		end
		local point = input.Position
		if not start or (point - start).Magnitude > 18 then
			return
		end
		-- SurfaceGui itself may mark the click processed. Never sink it or move the
		-- camera on press: let the button receive its release at the same position.
		if processed and gui then
			for _, item in gui:GetGuiObjectsAtPosition(point.X, point.Y) do
				if item.Active and item:FindFirstAncestorOfClass("ScreenGui") then
					return
				end
			end
		end
		local ray = camera:ScreenPointToRay(point.X, point.Y)
		local hit = Workspace:Raycast(ray.Origin, ray.Direction * 24, params)
		if hit then
			local index = table.find(set.screens, hit.Instance)
			if index then
				Office.Focus(index)
			end
		elseif not processed then
			Office.Focus(0)
		end
	end)
end

function Office.Start(role: string): { BasePart }
	local current = room
	if current and role == activeRole then
		return current.screens
	end
	Office.Stop()
	local camera = Workspace.CurrentCamera
	if not camera or (role ~= "Dispatcher" and role ~= "Coordinator") then
		return {}
	end
	local set = Set.Build(origin(role), role)
	room, activeRole = set, role
	scope:Add(set.model)
	set.model.Parent = Workspace
	local oldFrame, oldFocus = camera.CFrame, camera.Focus
	local oldType, oldFov, oldMode = camera.CameraType, camera.FieldOfView, camera.FieldOfViewMode
	local mouse, icon, touch =
		Input.MouseBehavior, Input.MouseIconEnabled, GuiService.TouchControlsEnabled
	scope:Add(function()
		if camera.Parent then
			camera.FieldOfViewMode = oldMode
			camera.FieldOfView = oldFov
			camera.CFrame, camera.Focus = oldFrame, oldFocus
			camera.CameraType = oldType
		end
		Input.MouseBehavior, Input.MouseIconEnabled = mouse, icon
		GuiService.TouchControlsEnabled = touch
	end)
	GuiService.TouchControlsEnabled = false
	camera.FieldOfViewMode = Enum.FieldOfViewMode.Vertical
	bindInput(set, camera)
	local function render(dt: number)
		if Workspace.CurrentCamera ~= camera then
			Office.Stop()
			return
		end
		if externalCamera then
			return
		end
		if camera.CameraType ~= Enum.CameraType.Scriptable then
			camera.CameraType = Enum.CameraType.Scriptable
		end
		if Input.MouseBehavior ~= Enum.MouseBehavior.Default then
			Input.MouseBehavior = Enum.MouseBehavior.Default
		end
		if not Input.MouseIconEnabled then
			Input.MouseIconEnabled = true
		end
		local size = camera.ViewportSize
		local aspect = math.max(0.35, size.X / math.max(size.Y, 1))
		local frame: CFrame
		local fov: number
		local play = shot
		if play then
			frame, fov, depth = play(math.clamp(Workspace:GetServerTimeNow() - epoch, 0, 6), aspect)
		else
			frame, fov, depth = view(set, aspect)
			if travel < 1 then
				travel = math.min(1, travel + dt / 0.39)
				local t = travel * travel * (3 - 2 * travel)
				frame = from:Lerp(frame, t)
				fov = fromFov + (fov - fromFov) * t
				depth = fromDepth + (depth - fromDepth) * t
			end
		end
		lastFrame, lastFov = frame, fov
		camera.CFrame = frame
		camera.Focus = frame * CFrame.new(0, 0, -depth)
		camera.FieldOfView = fov
	end
	render(0)
	scope:BindToRenderStep("WarehouseOffice", Enum.RenderPriority.Camera.Value + 8, render)
	return set.screens
end

return Office
