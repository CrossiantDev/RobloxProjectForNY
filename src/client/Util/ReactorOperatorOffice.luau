--!strict
-- Diegetic 3-monitor operator office anchored directly to the physical Blender
-- ReactorDispatchDesk in Zone0_Hub. Mirrors WarehouseOffice: smooth zoom onto any
-- of the 3 CRT glasses (Screen1..3), outside/Q/RMB returns to 3-screen overview.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Trove = require(ReplicatedStorage.Packages.Trove)

local Office = {}

local _scope = Trove.new()
local _desk: Model? = nil
local _screens: { BasePart } = {}
local _active = false
local _focus = 0
local _fromCf = CFrame.identity
local _fromFov = 65
local _travel = 1.0
local _onExit: (() -> ())? = nil
local _onFocusChanged: ((number) -> ())? = nil

local function getDesk(): (Model?, { BasePart })
	local map = Workspace:FindFirstChild("Map")
	local arena = if map ~= nil then map:FindFirstChild("RadioTowerArena") else nil
	local hub = if arena ~= nil then arena:FindFirstChild("Zone0_Hub") else nil
	local desk = if hub ~= nil then hub:FindFirstChild("ReactorDispatchDesk") else nil
	if desk == nil or not desk:IsA("Model") then
		return nil, {}
	end
	local list: { BasePart } = {}
	for i = 1, 3 do
		local sc = desk:FindFirstChild("Screen" .. i, true)
		if sc ~= nil and sc:IsA("BasePart") then
			table.insert(list, sc)
		end
	end
	return desk, list
end

local function computeView(desk: Model, screens: { BasePart }, aspect: number): (CFrame, number)
	if _focus >= 1 and _focus <= #screens then
		local panel = screens[_focus]
		-- Screen Front face points along panel.CFrame.LookVector toward operator.
		local frontCenter = panel.CFrame * CFrame.new(0, 0, -panel.Size.Z * 0.5)
		local halfH = math.max(1.08, (panel.Size.X * 0.54) / math.max(aspect, 0.4))
		local dist = math.max(2.35, halfH / 0.54)
		local camCf = CFrame.lookAt(
			frontCenter.Position + frontCenter.LookVector * dist,
			frontCenter.Position,
			panel.CFrame.UpVector
		)
		local fov = math.clamp(math.deg(2 * math.atan(halfH / dist)), 36, 78)
		return camCf, fov
	end

	-- 3-monitor overview right behind the desk, facing -Z toward the Reactor Core.
	local centerSc = screens[2] or screens[1]
	if centerSc == nil then
		local piv = desk:GetPivot()
		return piv * CFrame.new(0, 5.4, 8.2), 62
	end
	local forward = centerSc.CFrame.LookVector -- points toward operator (+Z)
	local right = centerSc.CFrame.RightVector
	local up = Vector3.yAxis
	local aim = centerSc.Position - up * 0.35
	local back = math.clamp(5.6 / math.max(aspect * 0.72, 0.45), 6.8, 12.2)
	local camPos = aim + forward * back + up * 1.45
	local camCf = CFrame.lookAt(camPos, aim, up)
	local _ = right
	local fov = math.clamp(if aspect < 1.15 then 72 else 58, 48, 78)
	return camCf, fov
end

function Office.Focus(index: number)
	local camera = Workspace.CurrentCamera
	if not _active or camera == nil or index < 0 or index > #_screens or index == _focus then
		return
	end
	_fromCf = camera.CFrame
	_fromFov = camera.FieldOfView
	_focus = index
	_travel = 0
	if _onFocusChanged ~= nil then
		_onFocusChanged(index)
	end
end

function Office.GetFocus(): number
	return _focus
end

function Office.IsActive(): boolean
	return _active
end

function Office.Stop()
	if not _active then
		return
	end
	_active = false
	_desk = nil
	table.clear(_screens)
	_focus = 0
	_travel = 1
	_onExit = nil
	_onFocusChanged = nil
	_scope:Clean()
end

function Office.Start(onExit: (() -> ())?, onFocusChanged: ((number) -> ())?): { BasePart }
	local desk, screens = getDesk()
	local camera = Workspace.CurrentCamera
	if desk == nil or #screens < 3 or camera == nil then
		return {}
	end
	if _active then
		return _screens
	end

	_active = true
	_desk = desk
	_screens = screens
	_focus = 0
	_travel = 0
	_onExit = onExit
	_onFocusChanged = onFocusChanged

	local oldType = camera.CameraType
	local oldCf = camera.CFrame
	local oldFocus = camera.Focus
	local oldFov = camera.FieldOfView
	local oldMode = camera.FieldOfViewMode
	local oldMouse = UserInputService.MouseBehavior
	local oldIcon = UserInputService.MouseIconEnabled
	local oldTouch = GuiService.TouchControlsEnabled

	_fromCf = oldCf
	_fromFov = oldFov

	_scope:Add(function()
		if camera.Parent ~= nil then
			camera.FieldOfViewMode = oldMode
			camera.FieldOfView = oldFov
			camera.CFrame = oldCf
			camera.Focus = oldFocus
			camera.CameraType = oldType
		end
		UserInputService.MouseBehavior = oldMouse
		UserInputService.MouseIconEnabled = oldIcon
		GuiService.TouchControlsEnabled = oldTouch
	end)

	GuiService.TouchControlsEnabled = false
	camera.FieldOfViewMode = Enum.FieldOfViewMode.Vertical

	local lp = Players.LocalPlayer
	local pg = lp:FindFirstChildOfClass("PlayerGui")
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Include
	rayParams.FilterDescendantsInstances = screens

	local touchStarts: { [InputObject]: Vector3 } = {}
	local mouseStart: Vector3? = nil

	_scope:Connect(UserInputService.InputBegan, function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			mouseStart = input.Position
		elseif input.UserInputType == Enum.UserInputType.Touch then
			touchStarts[input] = input.Position
		end
	end)

	_scope:Connect(UserInputService.InputEnded, function(input: InputObject, processed: boolean)
		local startPos = touchStarts[input]
		touchStarts[input] = nil
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			startPos = mouseStart
			mouseStart = nil
		end
		if
			not _active
			or Workspace:GetAttribute("Paused") == true
			or GuiService.MenuIsOpen
			or UserInputService:GetFocusedTextBox() ~= nil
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
			if _focus > 0 then
				Office.Focus(0)
			elseif _onExit ~= nil then
				_onExit()
			end
			return
		end
		if input.KeyCode == Enum.KeyCode.Escape and not processed and _onExit ~= nil then
			_onExit()
			return
		end
		local point = input.Position
		if startPos == nil or (point - startPos).Magnitude > 18 then
			return
		end
		if processed and pg ~= nil then
			for _, obj in ipairs(pg:GetGuiObjectsAtPosition(point.X, point.Y)) do
				if obj.Active and obj:FindFirstAncestorOfClass("ScreenGui") ~= nil then
					return
				end
			end
		end
		local ray = camera:ScreenPointToRay(point.X, point.Y)
		local hit = Workspace:Raycast(ray.Origin, ray.Direction * 30, rayParams)
		if hit ~= nil then
			local idx = table.find(_screens, hit.Instance)
			if idx ~= nil then
				Office.Focus(idx)
			end
		elseif not processed and _focus > 0 then
			Office.Focus(0)
		end
	end)

	local function render(dt: number)
		if not _active or _desk == nil or _desk.Parent == nil then
			Office.Stop()
			return
		end
		if Workspace.CurrentCamera ~= camera then
			Office.Stop()
			return
		end
		if camera.CameraType ~= Enum.CameraType.Scriptable then
			camera.CameraType = Enum.CameraType.Scriptable
		end
		if UserInputService.MouseBehavior ~= Enum.MouseBehavior.Default then
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		end
		if not UserInputService.MouseIconEnabled then
			UserInputService.MouseIconEnabled = true
		end

		local vp = camera.ViewportSize
		local aspect = math.max(0.35, vp.X / math.max(vp.Y, 1))
		local targetCf, targetFov = computeView(_desk, _screens, aspect)
		if _travel < 1 then
			_travel = math.min(1, _travel + dt / 0.36)
			local t = _travel * _travel * (3 - 2 * _travel)
			targetCf = _fromCf:Lerp(targetCf, t)
			targetFov = _fromFov + (targetFov - _fromFov) * t
		end
		camera.CFrame = targetCf
		camera.Focus = targetCf * CFrame.new(0, 0, -6)
		camera.FieldOfView = targetFov
	end

	render(0)
	_scope:BindToRenderStep("ReactorOperatorOffice", Enum.RenderPriority.Camera.Value + 8, render)
	return _screens
end

return Office
