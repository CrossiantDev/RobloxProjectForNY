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
local ArenaArt = require(script.Parent.Parent.Util.ArenaArt)
local FlashlightView = require(script.Parent.Parent.Util.FlashlightView)

local LightingController = {}

LightingController.FlashlightChanged = Signal.new()
LightingController.BatteryEmpty = Signal.new()

local _trove = Trove.new()
local _initialized = false
local _isOn = false
local _isUpgraded = false
local _stage: string? = nil
local _grade: ColorCorrectionEffect? = nil
local _parkedSky: Atmosphere? = nil
local _fog = { Color = Lighting.FogColor, Start = Lighting.FogStart, End = Lighting.FogEnd }

local _bodySpotLight: SpotLight? = nil
local _viewLampPart: Part? = nil
local _viewSpotLight: SpotLight? = nil

local _baseLighting = {
	EnvironmentSpecularScale = Lighting.EnvironmentSpecularScale,
	EnvironmentDiffuseScale = Lighting.EnvironmentDiffuseScale,
	ColorShift_Top = Lighting.ColorShift_Top,
	ExposureCompensation = Lighting.ExposureCompensation,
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

local rgb = Color3.fromRGB
local zones = {
	Zone_Warehouse = "Warehouse",
	Zone_Cabin = "Cabin",
	Zone_ArchiveArena = "Archive",
	Zone_RadioTower = "RadioTower",
}

local profiles = {
	Warehouse = {
		Lighting = {
			EnvironmentSpecularScale = 0.33,
			EnvironmentDiffuseScale = 0.12,
			ExposureCompensation = -0.39,
			ColorShift_Top = rgb(24, 31, 36),
			Brightness = 0.21,
			Ambient = rgb(24, 29, 33),
			OutdoorAmbient = rgb(36, 43, 48),
		},
		Grade = { Saturation = -0.39, Contrast = 0.085, TintColor = rgb(230, 242, 255) },
	},
	Cabin = {
		Lighting = {
			EnvironmentSpecularScale = 0.34,
			EnvironmentDiffuseScale = 0.22,
			ExposureCompensation = -0.24,
			ColorShift_Top = rgb(28, 38, 52),
			Brightness = 0.28,
			Ambient = rgb(24, 26, 32),
			OutdoorAmbient = rgb(36, 48, 66),
		},
		Air = {
			Density = 0.44,
			Offset = 0.10,
			Color = rgb(92, 114, 138),
			Decay = rgb(34, 46, 64),
			Haze = 1.65,
		},
		Grade = { Saturation = -0.26, Contrast = 0.10, TintColor = rgb(242, 246, 255) },
	},
	Archive = {
		Lighting = {
			EnvironmentSpecularScale = 0.32,
			EnvironmentDiffuseScale = 0.18,
			ExposureCompensation = -0.32,
			ColorShift_Top = rgb(22, 32, 28),
			Brightness = 0.24,
			Ambient = rgb(20, 26, 23),
			OutdoorAmbient = rgb(28, 36, 33),
		},
		Air = {
			Density = 0.36,
			Offset = 0.12,
			Color = rgb(88, 104, 94),
			Decay = rgb(36, 44, 38),
			Haze = 1.15,
		},
		Grade = { Saturation = -0.24, Contrast = 0.11, TintColor = rgb(238, 250, 240) },
	},
	-- The cart's snow effect already adds contrast and a cold tint.
	RadioTower = {
		Lighting = {
			Brightness = 0.78,
			Ambient = rgb(57, 64, 73),
			OutdoorAmbient = rgb(76, 85, 97),
		},
		Air = {
			Density = 0.41,
			Offset = 0.16,
			Color = rgb(155, 167, 178),
			Decay = rgb(80, 91, 107),
			Haze = 1.4,
		},
		Grade = { Saturation = -0.43, Contrast = 0, TintColor = rgb(254, 254, 255) },
	},
}

local function applyBeamSpecs(light: SpotLight, isLocalViewLight: boolean)
	light.Shadows = isLocalViewLight and _stage == "Warehouse"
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
	if _stage == "Warehouse" then
		light.Color = rgb(237, 246, 255)
		light.Angle = if _isUpgraded then 64 else 53
		light.Brightness = if isLocalViewLight then (if _isUpgraded then 5.2 else 4.2) else 0.48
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

local function applyStage(stage: string?)
	if _stage == stage then
		return
	end
	_stage = stage
	if _viewSpotLight then
		applyBeamSpecs(_viewSpotLight, true)
	end
	if _bodySpotLight then
		applyBeamSpecs(_bodySpotLight, false)
	end

	local tweenInfo = TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local profile = if stage then profiles[stage] else nil
	local values: { [string]: any } = table.clone(_baseLighting) :: any
	if profile then
		for k, v in profile.Lighting do
			values[k] = v
		end
	end
	TweenService:Create(Lighting, tweenInfo, values):Play()
	if _grade then
		local neutral = { Saturation = 0, Contrast = 0, TintColor = Color3.new(1, 1, 1) }
		TweenService:Create(_grade, tweenInfo, if profile then profile.Grade else neutral):Play()
	end

	-- A short indoor sightline needs distance fog. Atmosphere overrides fog while parented.
	if stage == "Warehouse" then
		_fog = { Color = Lighting.FogColor, Start = Lighting.FogStart, End = Lighting.FogEnd }
		_parkedSky = Lighting:FindFirstChildOfClass("Atmosphere")
		if _parkedSky then
			_parkedSky.Parent = nil
		end
		Lighting.FogColor = rgb(48, 64, 73)
		Lighting.FogStart = 14
		Lighting.FogEnd = 160
		return
	end
	Lighting.FogColor = _fog.Color
	Lighting.FogStart = _fog.Start
	Lighting.FogEnd = _fog.End
	if _parkedSky then
		_parkedSky.Parent = Lighting
		_parkedSky = nil
	end
	local atmo = Lighting:FindFirstChildOfClass("Atmosphere")
	if atmo ~= nil and _baseAtmo ~= nil then
		TweenService:Create(atmo, tweenInfo, if profile then profile.Air else _baseAtmo):Play()
	end
end

local function evaluateZoneDarkness()
	local player = Players.LocalPlayer
	if player:GetAttribute("InElevator") or Workspace:GetAttribute("FinaleActive") then
		return applyStage(nil)
	end
	local target = player:GetAttribute("ObservingUserId")
	if player:GetAttribute("IsSpectatorHost") and typeof(target) == "number" then
		player = Players:GetPlayerByUserId(target) or player
	end
	local role = player:GetAttribute("WarehouseRole")
	if typeof(role) == "string" and role ~= "" then
		return applyStage("Warehouse")
	end
	for _, stage in { "Cabin", "Archive", "RadioTower" } do
		if player:GetAttribute("In" .. stage .. "Minigame") then
			return applyStage(stage)
		end
	end
	local zone = player:GetAttribute("CurrentZone")
	applyStage(if typeof(zone) == "string" then zones[zone] else nil)
end

function LightingController.IsFlashlightOn(): boolean
	return _isOn
end

function LightingController.IsInDarkWarehouse(): boolean
	return _stage == "Warehouse"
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
		EnvironmentSpecularScale = Lighting.EnvironmentSpecularScale,
		EnvironmentDiffuseScale = Lighting.EnvironmentDiffuseScale,
		ColorShift_Top = Lighting.ColorShift_Top,
		ExposureCompensation = Lighting.ExposureCompensation,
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
	local grade = Instance.new("ColorCorrectionEffect")
	grade.Name = "StationArenaGrade"
	grade.Parent = Lighting
	_grade = grade
	_trove:Add(grade)
	ArenaArt.Start(_trove)
	FlashlightView.Start(_trove, LightingController.IsFlashlightOn)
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

	for _, key in
		{
			"CurrentZone",
			"WarehouseRole",
			"InCabinMinigame",
			"InArchiveMinigame",
			"InRadioTowerMinigame",
			"InElevator",
			"ObservingUserId",
		}
	do
		_trove:Connect(localPlayer:GetAttributeChangedSignal(key), evaluateZoneDarkness)
	end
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
	applyStage(nil)
	_grade = nil
	_trove:Clean()
end

return LightingController
