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
	Zone_TrueFinale = "TrueFinale",
}

local profiles = {
	Warehouse = {
		Lighting = {
			EnvironmentSpecularScale = 0.33,
			EnvironmentDiffuseScale = 0.16,
			ExposureCompensation = -0.25,
			ColorShift_Top = rgb(28, 36, 42),
			Brightness = 0.29,
			Ambient = rgb(34, 40, 46),
			OutdoorAmbient = rgb(44, 52, 58),
		},
		Grade = { Saturation = -0.34, Contrast = 0.085, TintColor = rgb(232, 244, 255) },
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
	RadioTower = {
		Lighting = {
			EnvironmentSpecularScale = 0.30,
			EnvironmentDiffuseScale = 0.16,
			ExposureCompensation = -0.32,
			ColorShift_Top = rgb(28, 24, 20),
			Brightness = 0.24,
			Ambient = rgb(24, 22, 20),
			OutdoorAmbient = rgb(30, 28, 25),
		},
		Air = {
			Density = 0.32,
			Offset = 0.14,
			Color = rgb(104, 98, 88),
			Decay = rgb(40, 36, 32),
			Haze = 1.1,
		},
		Grade = { Saturation = -0.22, Contrast = 0.11, TintColor = rgb(248, 238, 224) },
	},
	ReactorHub = {
		Lighting = {
			EnvironmentSpecularScale = 0.30,
			EnvironmentDiffuseScale = 0.16,
			ExposureCompensation = -0.32,
			ColorShift_Top = rgb(28, 24, 20),
			Brightness = 0.24,
			Ambient = rgb(24, 22, 20),
			OutdoorAmbient = rgb(30, 28, 25),
		},
		Air = {
			Density = 0.32,
			Offset = 0.14,
			Color = rgb(104, 98, 88),
			Decay = rgb(40, 36, 32),
			Haze = 1.1,
		},
		Grade = { Saturation = -0.22, Contrast = 0.11, TintColor = rgb(248, 238, 224) },
	},
	ReactorCooling = {
		Lighting = {
			EnvironmentSpecularScale = 0.30,
			EnvironmentDiffuseScale = 0.18,
			ExposureCompensation = -0.34,
			ColorShift_Top = rgb(16, 32, 36),
			Brightness = 0.24,
			Ambient = rgb(14, 28, 30),
			OutdoorAmbient = rgb(18, 38, 42),
		},
		Air = {
			Density = 0.52,
			Offset = 0.08,
			Color = rgb(52, 96, 102),
			Decay = rgb(16, 38, 42),
			Haze = 2.0,
		},
		Grade = { Saturation = -0.18, Contrast = 0.14, TintColor = rgb(206, 242, 246) },
	},
	ReactorBoiler = {
		Lighting = {
			EnvironmentSpecularScale = 0.30,
			EnvironmentDiffuseScale = 0.20,
			ExposureCompensation = -0.16,
			ColorShift_Top = rgb(36, 24, 18),
			Brightness = 0.30,
			Ambient = rgb(54, 42, 36),
			OutdoorAmbient = rgb(58, 46, 40),
		},
		Air = {
			Density = 0.44,
			Offset = 0.12,
			Color = rgb(104, 76, 56),
			Decay = rgb(42, 26, 18),
			Haze = 1.6,
		},
		Grade = { Saturation = -0.18, Contrast = 0.055, TintColor = rgb(255, 228, 200) },
	},
	ReactorSwitchgear = {
		Lighting = {
			EnvironmentSpecularScale = 0.28,
			EnvironmentDiffuseScale = 0.16,
			ExposureCompensation = -0.22,
			ColorShift_Top = rgb(18, 28, 30),
			Brightness = 0.24,
			Ambient = rgb(38, 50, 56),
			OutdoorAmbient = rgb(42, 54, 60),
		},
		Air = {
			Density = 0.46,
			Offset = 0.10,
			Color = rgb(48, 68, 72),
			Decay = rgb(14, 22, 24),
			Haze = 1.75,
		},
		Grade = { Saturation = -0.20, Contrast = 0.065, TintColor = rgb(220, 238, 244) },
	},
	ReactorUnderwater = {
		Lighting = {
			EnvironmentSpecularScale = 0.18,
			EnvironmentDiffuseScale = 0.10,
			ExposureCompensation = -0.26,
			ColorShift_Top = rgb(10, 22, 28),
			Brightness = 0.14,
			Ambient = rgb(46, 68, 76),
			OutdoorAmbient = rgb(46, 68, 76),
		},
		Air = {
			Density = 0.80,
			Offset = 0.04,
			Color = rgb(8, 18, 24),
			Decay = rgb(3, 9, 13),
			Haze = 2.8,
		},
		-- Keep the dark fog and unlit silhouettes above black without extending sonar range.
		Grade = { Saturation = -0.10, Contrast = 0.025, TintColor = rgb(194, 236, 244) },
	},
	TrueFinale = {
		Lighting = {
			EnvironmentSpecularScale = 0.32,
			EnvironmentDiffuseScale = 0.16,
			ExposureCompensation = -0.52,
			ColorShift_Top = rgb(36, 28, 20),
			Brightness = 0.18,
			Ambient = rgb(26, 20, 16),
			OutdoorAmbient = rgb(22, 32, 50),
		},
		Air = {
			Density = 0.22,
			Offset = 0.24,
			Color = rgb(88, 114, 150),
			Decay = rgb(24, 34, 58),
			Haze = 0.78,
		},
		Grade = { Saturation = 0.04, Contrast = 0.12, TintColor = rgb(255, 242, 224) },
	},
}

local function isCoolingSonarActive(): boolean
	local untilTs = Workspace:GetAttribute("ReactorCoolingSonarUntil")
	return typeof(untilTs) == "number" and untilTs > Workspace:GetServerTimeNow()
end

local function applyUnderwaterFog()
	if isCoolingSonarActive() then
		Lighting.FogColor = rgb(10, 32, 38)
		Lighting.FogStart = 10
		Lighting.FogEnd = 64
	else
		Lighting.FogColor = rgb(7, 17, 23)
		Lighting.FogStart = 7
		Lighting.FogEnd = 38
	end
end

local function applyBeamSpecs(light: SpotLight, isLocalViewLight: boolean)
	light.Shadows = isLocalViewLight and _stage == "Warehouse"
	if _stage == "ReactorUnderwater" then
		light.Range = if _isUpgraded then 34 else 26
		light.Angle = 50
		light.Brightness = if isLocalViewLight then 3.2 else 1.2
		light.Color = rgb(185, 245, 255)
		return
	end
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

	-- A short indoor/underwater sightline needs distance fog. Atmosphere overrides fog while parented.
	if stage == "Warehouse" or stage == "ReactorUnderwater" then
		if _parkedSky == nil then
			_fog = {
				Color = Lighting.FogColor,
				Start = Lighting.FogStart,
				End = Lighting.FogEnd,
			}
			_parkedSky = Lighting:FindFirstChildOfClass("Atmosphere")
			if _parkedSky then
				_parkedSky.Parent = nil
			end
		end
		if stage == "Warehouse" then
			Lighting.FogColor = rgb(48, 64, 73)
			Lighting.FogStart = 14
			Lighting.FogEnd = 160
		else
			applyUnderwaterFog()
		end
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
	local currentZone = player:GetAttribute("CurrentZone")
	if Workspace:GetAttribute("TrueFinaleActive") == true or currentZone == "Zone_TrueFinale" then
		return applyStage("TrueFinale")
	end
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
			if stage == "RadioTower" then
				local subZone = player:GetAttribute("ReactorSubZone")
				local reactorProfiles: { [string]: string } = {
					Zone0_Hub = "ReactorHub",
					Zone1_Cooling = "ReactorCooling",
					Zone2_Boiler = "ReactorBoiler",
					Zone3_Switchgear = "ReactorSwitchgear",
				}
				if
					subZone == "Zone1_Cooling"
					and player:GetAttribute("ReactorUnderwater") == true
				then
					if _stage == "ReactorUnderwater" then
						applyUnderwaterFog()
						return
					end
					return applyStage("ReactorUnderwater")
				end
				local profile = if typeof(subZone) == "string"
						and reactorProfiles[subZone] ~= nil
					then reactorProfiles[subZone]
					else "ReactorHub"
				return applyStage(profile)
			end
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
		if
			typeof(bat) == "number"
			and bat <= 0
			and localPlayer:GetAttribute("ReactorSubZone") ~= "Zone3_Switchgear"
		then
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
				if
					typeof(bat) == "number"
					and bat <= 12
					and bat > 0
					and localPlayer:GetAttribute("ReactorSubZone") ~= "Zone3_Switchgear"
				then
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
			"ReactorSubZone",
			"ReactorUnderwater",
			"InElevator",
			"ObservingUserId",
		}
	do
		_trove:Connect(localPlayer:GetAttributeChangedSignal(key), evaluateZoneDarkness)
	end
	_trove:Connect(
		Workspace:GetAttributeChangedSignal("ReactorCoolingSonarUntil"),
		evaluateZoneDarkness
	)
	_trove:Connect(Workspace:GetAttributeChangedSignal("TrueFinaleActive"), evaluateZoneDarkness)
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
