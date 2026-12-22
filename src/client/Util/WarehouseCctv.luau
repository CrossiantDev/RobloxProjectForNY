--!strict
-- Живой CCTV Диспетчера. На время просмотра основной Workspace.CurrentCamera
-- переезжает в точку SecurityCam_N и медленно панорамирует, поэтому склад,
-- бегун и Дежурный видны в реальном времени без копии карты.

local GuiService = game:GetService("GuiService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Office = require(script.Parent.WarehouseOffice)

local Cctv = {}

export type SendAction = (payload: { [string]: any }) -> ()
export type Options = {
	SendAction: SendAction,
	OnOpenChanged: ((open: boolean) -> ())?,
	OnClose: (() -> ())?,
}
export type Kit = {
	Open: (index: number?) -> (),
	Close: () -> (),
	IsOpen: () -> boolean,
	SelectCamera: (index: number) -> (),
	Update: (data: { [string]: any }) -> (),
	Destroy: () -> (),
}

local CAMERA_COUNT = 6
local CCTV_FOV = 78
local PAN_SPEED = 0.45
local PAN_AMPLITUDE = math.rad(26)
local CAMERA_OFFSET = CFrame.new(0, 0, -2.5)
local RENDER_PRIORITY = Enum.RenderPriority.Camera.Value + 12
local PENDING_TIMEOUT = 2

-- Резервные точки на случай, если деталь камеры ещё не загрузилась.
local FALLBACK: { { Pos: Vector3, Look: Vector3 } } = {
	{ Pos = Vector3.new(-178, 23, -288.5), Look = Vector3.new(-176, 9, -490) },
	{ Pos = Vector3.new(-95, 21, -476), Look = Vector3.new(40, 10, -476) },
	{ Pos = Vector3.new(48, 23, -288.5), Look = Vector3.new(48, 10, -610) },
	{ Pos = Vector3.new(-180, 23, -1041.5), Look = Vector3.new(-180, 10, -730) },
	{ Pos = Vector3.new(-105, 21, -855), Look = Vector3.new(45, 10, -855) },
	{ Pos = Vector3.new(48, 23, -1041.5), Look = Vector3.new(48, 10, -720) },
}

type HiddenPart = { part: BasePart, modifier: number }

type SavedCamera = {
	camera: Camera,
	cameraType: Enum.CameraType,
	fovMode: Enum.FieldOfViewMode,
	fov: number,
	cframe: CFrame,
	focus: CFrame,
	mouseBehavior: Enum.MouseBehavior,
	mouseIcon: boolean,
	touch: boolean,
}

local nextKitId = 0

local function validIndex(value: unknown): number?
	local n = tonumber(value)
	if n == nil or n ~= n or n % 1 ~= 0 or n < 1 or n > CAMERA_COUNT then
		return nil
	end
	return n
end

local function getCamPart(index: number): BasePart?
	local map = Workspace:FindFirstChild("Map")
	local wh = if map ~= nil then map:FindFirstChild("Warehouse") else nil
	local cams = if wh ~= nil then wh:FindFirstChild("SecurityCameras") else nil
	local camPart = if cams ~= nil then cams:FindFirstChild("SecurityCam_" .. index) else nil
	return if camPart ~= nil and camPart:IsA("BasePart") then camPart else nil
end

local function targetCFrame(index: number, panTime: number): CFrame
	local yaw = math.sin(panTime * PAN_SPEED) * PAN_AMPLITUDE
	local camPart = getCamPart(index)
	if camPart ~= nil then
		return camPart.CFrame * CFrame.Angles(0, yaw, 0) * CAMERA_OFFSET
	end
	local spec = FALLBACK[index]
	return CFrame.lookAt(spec.Pos, spec.Look) * CFrame.Angles(0, yaw, 0) * CAMERA_OFFSET
end

local function restoreHidden(hidden: { HiddenPart })
	while #hidden > 0 do
		local entry = table.remove(hidden)
		if entry ~= nil and entry.part.Parent ~= nil then
			entry.part.LocalTransparencyModifier = entry.modifier
		end
	end
end

local function hideCameraAssembly(hidden: { HiddenPart }, index: number)
	restoreHidden(hidden)
	local camPart = getCamPart(index)
	if camPart == nil then
		return
	end
	local function hide(part: BasePart)
		table.insert(hidden, { part = part, modifier = part.LocalTransparencyModifier })
		part.LocalTransparencyModifier = 1
	end
	hide(camPart)
	for _, desc in ipairs(camPart:GetDescendants()) do
		if desc:IsA("BasePart") then
			hide(desc)
		end
	end
end

function Cctv.Create(options: Options): Kit
	nextKitId += 1
	local bindName = "WarehouseCctv_" .. tostring(nextKitId)
	local sendAction = options.SendAction
	local onOpenChanged = options.OnOpenChanged
	local onClose = options.OnClose

	local destroyed = false
	local open = false
	local bound = false
	local serverIndex = 0
	local requestedIndex: number? = nil
	local requestedAt = 0
	local ignoreServerUntilZero = false
	local officeAtOpen = false
	local currentIndex = 0
	local panTime = 0
	local saved: SavedCamera? = nil
	local hidden: { HiddenPart } = {}
	local irPart: Part? = nil
	local irLight: SpotLight? = nil
	local colorFx: ColorCorrectionEffect? = nil
	local inputConn: RBXScriptConnection? = nil
	local menuConn: RBXScriptConnection? = nil
	local closeInternal: (notifyClose: boolean) -> ()

	local function ensureEffects()
		if irPart == nil or irPart.Parent == nil then
			local emitter = Instance.new("Part")
			emitter.Name = "WarehouseCctvIrEmitter"
			emitter.Size = Vector3.new(0.2, 0.2, 0.2)
			emitter.Transparency = 1
			emitter.Anchored = true
			emitter.CanCollide = false
			emitter.CanQuery = false
			emitter.CanTouch = false
			emitter.CastShadow = false
			emitter.Parent = Workspace.CurrentCamera or Workspace

			local spot = Instance.new("SpotLight")
			spot.Name = "CctvNightVisionLight"
			spot.Face = Enum.NormalId.Front
			spot.Color = Color3.fromRGB(190, 240, 205)
			spot.Range = 175
			spot.Angle = 96
			spot.Brightness = 2.2
			spot.Shadows = false
			spot.Enabled = true
			spot.Parent = emitter
			irPart = emitter
			irLight = spot
		end
		if colorFx == nil or colorFx.Parent == nil then
			local cc = Instance.new("ColorCorrectionEffect")
			cc.Name = "WarehouseCctvFilter"
			cc.Brightness = 0.08
			cc.Contrast = 0.14
			cc.Saturation = -0.38
			cc.TintColor = Color3.fromRGB(205, 250, 215)
			cc.Parent = Lighting
			colorFx = cc
		end
	end

	local function clearEffects()
		if irLight ~= nil then
			irLight.Enabled = false
			irLight = nil
		end
		if irPart ~= nil then
			irPart:Destroy()
			irPart = nil
		end
		if colorFx ~= nil then
			colorFx.Enabled = false
			colorFx:Destroy()
			colorFx = nil
		end
	end

	local function snapCamera()
		local camera = Workspace.CurrentCamera
		if camera == nil then
			return
		end
		local cf = targetCFrame(currentIndex, panTime)
		camera.CFrame = cf
		camera.Focus = cf
		if irPart ~= nil then
			irPart.CFrame = cf
		end
	end

	local function applyIndex(index: number)
		if currentIndex == index then
			return
		end
		currentIndex = index
		panTime = 0
		hideCameraAssembly(hidden, index)
	end

	local function render(dt: number)
		if destroyed or not open then
			return
		end
		if Players.LocalPlayer:GetAttribute("IsDowned") == true then
			closeInternal(true)
			return
		end
		local camera = Workspace.CurrentCamera
		if camera == nil then
			return
		end
		-- Workspace.CurrentCamera мог быть пересоздан: сохраняем состояние новой
		-- камеры и переносим на неё IR-эмиттер, чтобы Close не трогал старую.
		local state = saved
		if state ~= nil and state.camera ~= camera then
			state.camera = camera
			state.cameraType = camera.CameraType
			state.fovMode = camera.FieldOfViewMode
			state.fov = camera.FieldOfView
			state.cframe = camera.CFrame
			state.focus = camera.Focus
			if irPart ~= nil then
				irPart:Destroy()
				irPart = nil
				irLight = nil
			end
		end
		-- Office.Stop сбрасывает флаг; пока CCTV открыт, кабинет не ведёт камеру.
		Office.SetExternalCamera(true)
		if camera.CameraType ~= Enum.CameraType.Scriptable then
			camera.CameraType = Enum.CameraType.Scriptable
		end
		if camera.FieldOfViewMode ~= Enum.FieldOfViewMode.Vertical then
			camera.FieldOfViewMode = Enum.FieldOfViewMode.Vertical
		end
		if camera.FieldOfView ~= CCTV_FOV then
			camera.FieldOfView = CCTV_FOV
		end
		-- Если Office остановился во время CCTV, его cleanup уже вернул мышь и touch.
		if not officeAtOpen or Office.IsActive() then
			if UserInputService.MouseBehavior ~= Enum.MouseBehavior.Default then
				UserInputService.MouseBehavior = Enum.MouseBehavior.Default
			end
			if not UserInputService.MouseIconEnabled then
				UserInputService.MouseIconEnabled = true
			end
		end
		ensureEffects()
		panTime += dt
		local cf = targetCFrame(currentIndex, panTime)
		camera.CFrame = cf
		camera.Focus = cf
		if irPart ~= nil then
			irPart.CFrame = cf
		end
	end

	local function onInputBegan(input: InputObject, processed: boolean)
		if processed or destroyed or not open then
			return
		end
		if UserInputService:GetFocusedTextBox() ~= nil then
			return
		end
		local key = input.KeyCode
		if key == Enum.KeyCode.Q or key == Enum.KeyCode.Escape or key == Enum.KeyCode.Backspace then
			closeInternal(true)
		end
	end

	local function onMenuOpened()
		if open and not destroyed then
			closeInternal(true)
		end
	end

	local function requestCamera(index: number)
		requestedIndex = index
		requestedAt = os.clock()
		sendAction({ Action = "SelectCamera", CameraIndex = index })
	end

	-- Снимает выбор камеры на сервере (чистит ReplicationFocus) и не даёт
	-- устаревшему эху ActiveCamera > 0 снова открыть CCTV до прихода нуля.
	local function clearServerSelection()
		if serverIndex > 0 or currentIndex > 0 or requestedIndex ~= nil then
			sendAction({ Action = "SelectCamera", CameraIndex = 0 })
			ignoreServerUntilZero = true
		end
		serverIndex = 0
		requestedIndex = nil
	end

	closeInternal = function(notifyClose: boolean)
		if not open then
			return
		end
		open = false
		clearServerSelection()

		if bound then
			RunService:UnbindFromRenderStep(bindName)
			bound = false
		end
		if inputConn ~= nil then
			inputConn:Disconnect()
			inputConn = nil
		end
		if menuConn ~= nil then
			menuConn:Disconnect()
			menuConn = nil
		end

		restoreHidden(hidden)
		clearEffects()
		currentIndex = 0
		panTime = 0

		local state = saved
		saved = nil
		local officeActive = Office.IsActive()
		local currentCamera = Workspace.CurrentCamera
		if state ~= nil then
			local camera = state.camera
			if camera.Parent ~= nil and camera == currentCamera then
				if officeAtOpen and not officeActive then
					-- Office.Stop уже вернул камеру игрока; снимаем только CCTV-режим.
					camera.FieldOfViewMode = Enum.FieldOfViewMode.Vertical
					camera.FieldOfView = 70
					camera.CameraType = Enum.CameraType.Custom
				else
					camera.FieldOfViewMode = state.fovMode
					camera.FieldOfView = state.fov
					camera.CFrame = state.cframe
					camera.Focus = state.focus
					camera.CameraType = state.cameraType
				end
			end
			if not (officeAtOpen and not officeActive) then
				UserInputService.MouseBehavior = state.mouseBehavior
				UserInputService.MouseIconEnabled = state.mouseIcon
				GuiService.TouchControlsEnabled = state.touch
			end
		end
		officeAtOpen = false

		Office.SetExternalCamera(false)

		if onOpenChanged ~= nil then
			onOpenChanged(false)
		end
		if notifyClose and onClose ~= nil then
			onClose()
		end
	end

	local function openInternal(index: number?, announce: boolean)
		if destroyed or open then
			return
		end
		local camera = Workspace.CurrentCamera
		if camera == nil then
			return
		end
		local target = validIndex(index)
		if target == nil then
			target = validIndex(serverIndex) or 1
		end

		saved = {
			camera = camera,
			cameraType = camera.CameraType,
			fovMode = camera.FieldOfViewMode,
			fov = camera.FieldOfView,
			cframe = camera.CFrame,
			focus = camera.Focus,
			mouseBehavior = UserInputService.MouseBehavior,
			mouseIcon = UserInputService.MouseIconEnabled,
			touch = GuiService.TouchControlsEnabled,
		}
		open = true
		currentIndex = 0
		panTime = 0
		requestedIndex = nil
		ignoreServerUntilZero = false
		officeAtOpen = Office.IsActive()

		Office.SetExternalCamera(true)
		GuiService.TouchControlsEnabled = false
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = true

		camera.CameraType = Enum.CameraType.Scriptable
		camera.FieldOfViewMode = Enum.FieldOfViewMode.Vertical
		camera.FieldOfView = CCTV_FOV
		applyIndex(target)
		ensureEffects()
		snapCamera()

		inputConn = UserInputService.InputBegan:Connect(onInputBegan)
		menuConn = GuiService.MenuOpened:Connect(onMenuOpened)
		RunService:BindToRenderStep(bindName, RENDER_PRIORITY, render)
		bound = true

		if announce or serverIndex ~= target then
			requestCamera(target)
		end
		if onOpenChanged ~= nil then
			onOpenChanged(true)
		end
	end

	local function selectCamera(index: number)
		if destroyed then
			return
		end
		local target = validIndex(index)
		if target == nil then
			if index == 0 then
				if open then
					closeInternal(true)
				else
					clearServerSelection()
				end
			end
			return
		end
		ignoreServerUntilZero = false
		if not open then
			sendAction({ Action = "SelectCamera", CameraIndex = target })
			return
		end
		applyIndex(target)
		snapCamera()
		requestCamera(target)
	end

	local function update(data: { [string]: any })
		if destroyed then
			return
		end
		local raw = data.ActiveCamera
		if raw == nil then
			return
		end
		local active = validIndex(raw)
		if active == nil then
			serverIndex = 0
			ignoreServerUntilZero = false
			return
		end
		if not open then
			serverIndex = active
			-- Серверный prompt или SelectCamera включили камеру: открываем оверлей.
			-- После локального Close/Destroy ждём ActiveCamera == 0, чтобы старое
			-- эхо не переоткрыло CCTV.
			if not ignoreServerUntilZero then
				openInternal(active, false)
			end
			return
		end
		local pending = requestedIndex
		if pending ~= nil then
			if active == pending or os.clock() - requestedAt >= PENDING_TIMEOUT then
				requestedIndex = nil
			else
				-- Устаревшее эхо состояния, отправленного до нашего SelectCamera.
				return
			end
		end
		serverIndex = active
		if active ~= currentIndex then
			applyIndex(active)
			snapCamera()
		end
	end

	local function openCamera(index: number?)
		if destroyed then
			return
		end
		ignoreServerUntilZero = false
		if open then
			local target = validIndex(index)
			if target ~= nil then
				selectCamera(target)
			end
			return
		end
		openInternal(index, true)
	end

	local function destroy()
		if destroyed then
			return
		end
		destroyed = true
		if open then
			closeInternal(false)
		else
			clearServerSelection()
		end
		restoreHidden(hidden)
		clearEffects()
	end

	local kit: Kit = {
		Open = openCamera,
		Close = function()
			closeInternal(true)
		end,
		IsOpen = function(): boolean
			return open
		end,
		SelectCamera = selectCamera,
		Update = update,
		Destroy = destroy,
	}
	return kit
end

return Cctv
