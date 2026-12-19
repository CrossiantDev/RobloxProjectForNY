--!strict

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Signal = require(ReplicatedStorage.Packages.Signal)
local Trove = require(ReplicatedStorage.Packages.Trove)

local AudioController = require(script.Parent.AudioController)

local LightingController = {}

LightingController.FlashlightChanged = Signal.new()
LightingController.BatteryEmpty = Signal.new()

local _trove = Trove.new()
local _initialized = false
local _isOn = false
local _isUpgraded = false
local _inDarkWarehouse = false

local _bodySpotLight: SpotLight? = nil
local _viewLampPart: Part? = nil
local _viewSpotLight: SpotLight? = nil

local _baseLighting = {
	Brightness = Lighting.Brightness,
	Ambient = Lighting.Ambient,
	OutdoorAmbient = Lighting.OutdoorAmbient,
}

local function notifyServerFlashlight(enabled: boolean)
	local evt = RemoteNames.GetEvent(RemoteNames.Events.FlashlightState)
	if evt ~= nil then
		evt:FireServer(enabled)
	end
end

local _baseAtmo: {
	Density: number,
	Offset: number,
	Color: Color3,
	Decay: Color3,
	Haze: number,
}? =
	nil

local WAREHOUSE_LIGHTING = {
	Brightness = 1,
	Ambient = Color3.fromRGB(62, 76, 98),
	OutdoorAmbient = Color3.fromRGB(70, 86, 109),
}

local WAREHOUSE_ATMO = {
	Density = 0.48,
	Offset = 0.10,
	Color = Color3.fromRGB(103, 136, 171),
	Decay = Color3.fromRGB(36, 52, 72),
	Haze = 2.1,
}

local function applyBeamSpecs(light: SpotLight, isLocalViewLight: boolean)
	if _isUpgraded then
		light.Range = 64
		light.Angle = 76
		light.Brightness = if isLocalViewLight then 3.8 else 1.4
		light.Color = Color3.fromRGB(245, 248, 255)
	else
		light.Range = 42
		light.Angle = 62
		light.Brightness = if isLocalViewLight then 2.8 else 1.0
		light.Color = Color3.fromRGB(255, 240, 205)
	end
end

local function ensureViewFlashlight()
	if _viewLampPart ~= nil and _viewLampPart.Parent ~= nil then
		return
	end
	local holder = Instance.new("Part")
	holder.Name = "LocalFlashlightEmitter"
	holder.Size = Vector3.new(0.2, 0.2, 0.2)
	holder.Transparency = 1
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.CanTouch = false
	holder.CastShadow = false
	holder.Parent = Workspace.CurrentCamera or Workspace
	_trove:Add(holder)

	local spot = Instance.new("SpotLight")
	spot.Name = "ViewFlashlight"
	spot.Face = Enum.NormalId.Front
	spot.Shadows = false
	spot.Enabled = _isOn
	applyBeamSpecs(spot, true)
	spot.Parent = holder

	_viewLampPart = holder
	_viewSpotLight = spot
end

local function attachToCharacter(character: Model)
	if _bodySpotLight ~= nil then
		_bodySpotLight:Destroy()
		_bodySpotLight = nil
	end

	local root = character:WaitForChild("HumanoidRootPart", 10)
	if root == nil or not root:IsA("BasePart") then
		return
	end

	-- Мягкий вспомогательный свет на корпусе, а основной луч в 1-м лице идёт от камеры
	local light = Instance.new("SpotLight")
	light.Name = "PlayerFlashlight"
	light.Face = Enum.NormalId.Front
	light.Shadows = false
	light.Enabled = _isOn
	applyBeamSpecs(light, false)
	light.Parent = root

	_bodySpotLight = light
end

local function applyWarehouseDarkness(inWarehouse: boolean)
	if _inDarkWarehouse == inWarehouse then
		return
	end
	_inDarkWarehouse = inWarehouse

	local tweenInfo = TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local targetLighting = if inWarehouse then WAREHOUSE_LIGHTING else _baseLighting
	TweenService:Create(Lighting, tweenInfo, {
		Brightness = targetLighting.Brightness,
		Ambient = targetLighting.Ambient,
		OutdoorAmbient = targetLighting.OutdoorAmbient,
	}):Play()

	local atmo = Lighting:FindFirstChildOfClass("Atmosphere")
	if atmo ~= nil and _baseAtmo ~= nil then
		local targetAtmo = if inWarehouse then WAREHOUSE_ATMO else _baseAtmo
		TweenService:Create(atmo, tweenInfo, {
			Density = targetAtmo.Density,
			Offset = targetAtmo.Offset,
			Color = targetAtmo.Color,
			Decay = targetAtmo.Decay,
			Haze = targetAtmo.Haze,
		}):Play()
	end
end

local function evaluateZoneDarkness()
	local localPlayer = Players.LocalPlayer
	local zoneAttr = localPlayer:GetAttribute("CurrentZone")
	local inWarehouse = zoneAttr == "Zone_Warehouse"
	if not inWarehouse then
		local char = localPlayer.Character
		local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
		if root ~= nil and root:IsA("BasePart") and root.Position.Z < -280 then
			inWarehouse = true
		end
	end
	applyWarehouseDarkness(inWarehouse)
end

function LightingController.IsFlashlightOn(): boolean
	return _isOn
end

function LightingController.IsInDarkWarehouse(): boolean
	return _inDarkWarehouse
end

function LightingController.SetFlashlightEnabled(enabled: boolean)
	local localPlayer = Players.LocalPlayer
	if enabled then
		local bat = localPlayer:GetAttribute("FlashlightBattery")
		if typeof(bat) == "number" and bat <= 0 then
			LightingController.BatteryEmpty:Fire()
			enabled = false
		end
	end

	if _isOn == enabled then
		return
	end
	_isOn = enabled

	ensureViewFlashlight()
	if _viewSpotLight ~= nil then
		_viewSpotLight.Enabled = _isOn
	end
	if _bodySpotLight ~= nil then
		_bodySpotLight.Enabled = _isOn
	end
	notifyServerFlashlight(_isOn)
	LightingController.FlashlightChanged:Fire(_isOn)
	AudioController.PlaySfx("FlashlightClick")
end

function LightingController.ToggleFlashlight()
	LightingController.SetFlashlightEnabled(not _isOn)
end

function LightingController.SetUpgraded(upgraded: boolean)
	if _isUpgraded == upgraded then
		return
	end
	_isUpgraded = upgraded
	if _viewSpotLight ~= nil then
		applyBeamSpecs(_viewSpotLight, true)
	end
	if _bodySpotLight ~= nil then
		applyBeamSpecs(_bodySpotLight, false)
	end
end

function LightingController.Init()
	if _initialized then
		return
	end
	_initialized = true

	_baseLighting = {
		Brightness = Lighting.Brightness,
		Ambient = Lighting.Ambient,
		OutdoorAmbient = Lighting.OutdoorAmbient,
	}
	local atmo = Lighting:FindFirstChildOfClass("Atmosphere")
	if atmo ~= nil then
		_baseAtmo = {
			Density = atmo.Density,
			Offset = atmo.Offset,
			Color = atmo.Color,
			Decay = atmo.Decay,
			Haze = atmo.Haze,
		}
	end
end

function LightingController.Start()
	_trove:Add(LightingController.FlashlightChanged)
	_trove:Add(LightingController.BatteryEmpty)
	ensureViewFlashlight()

	local localPlayer = Players.LocalPlayer
	_trove:Connect(localPlayer.CharacterAdded, function(character: Model)
		task.spawn(attachToCharacter, character)
	end)

	if localPlayer.Character ~= nil then
		task.spawn(attachToCharacter, localPlayer.Character)
	end

	-- Направляем луч фонарика точно по взгляду игрока от 1-го лица
	_trove:Connect(RunService.RenderStepped, function()
		if _isOn and _viewLampPart ~= nil then
			local cam = Workspace.CurrentCamera
			if cam ~= nil then
				if _viewLampPart.Parent ~= cam then
					_viewLampPart.Parent = cam
				end
				_viewLampPart.CFrame = cam.CFrame
			end
			if _viewSpotLight ~= nil then
				local bat = localPlayer:GetAttribute("FlashlightBattery")
				if typeof(bat) == "number" and bat <= 12 and bat > 0 then
					local flicker = 0.72 + 0.28 * math.sin(os.clock() * 24)
					local baseBr = if _isUpgraded then 3.8 else 2.8
					_viewSpotLight.Brightness = baseBr * flicker
				elseif _viewSpotLight.Brightness < (if _isUpgraded then 3.7 else 2.7) then
					applyBeamSpecs(_viewSpotLight, true)
				end
			end
		end
	end)

	_trove:Connect(localPlayer:GetAttributeChangedSignal("FlashlightOn"), function()
		local serverOn = localPlayer:GetAttribute("FlashlightOn")
		if serverOn == false and _isOn then
			_isOn = false
			if _viewSpotLight ~= nil then
				_viewSpotLight.Enabled = false
			end
			if _bodySpotLight ~= nil then
				_bodySpotLight.Enabled = false
			end
			LightingController.FlashlightChanged:Fire(false)
		end
	end)

	_trove:Connect(localPlayer:GetAttributeChangedSignal("CurrentZone"), evaluateZoneDarkness)
	_trove:Add(task.spawn(function()
		while true do
			task.wait(0.4)
			evaluateZoneDarkness()
		end
	end))
	evaluateZoneDarkness()

	local invEvent = RemoteNames.GetEvent(RemoteNames.Events.InventoryChanged)
	if invEvent ~= nil then
		_trove:Connect(invEvent.OnClientEvent, function(inv: unknown)
			if typeof(inv) == "table" then
				local owned = (inv :: { [string]: number })["ProFlashlight"]
				LightingController.SetUpgraded(owned ~= nil and owned > 0)
			end
		end)
	end
end

function LightingController.Destroy()
	applyWarehouseDarkness(false)
	_trove:Clean()
end

return LightingController
