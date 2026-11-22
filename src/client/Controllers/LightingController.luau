--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Signal = require(ReplicatedStorage.Packages.Signal)
local Trove = require(ReplicatedStorage.Packages.Trove)

local LightingController = {}

LightingController.FlashlightChanged = Signal.new()

local _trove = Trove.new()
local _initialized = false
local _isOn = false
local _isUpgraded = false
local _spotLight: SpotLight? = nil

local function applyBeamSpecs(light: SpotLight)
	if _isUpgraded then
		light.Range = 46
		light.Angle = 72
		light.Brightness = 3.2
		light.Color = Color3.fromRGB(245, 248, 255)
	else
		light.Range = 30
		light.Angle = 55
		light.Brightness = 2.2
		light.Color = Color3.fromRGB(255, 240, 205)
	end
end

local function attachToCharacter(character: Model)
	if _spotLight ~= nil then
		_spotLight:Destroy()
		_spotLight = nil
	end

	local root = character:WaitForChild("HumanoidRootPart", 10)
	if root == nil or not root:IsA("BasePart") then
		return
	end

	local light = Instance.new("SpotLight")
	light.Name = "PlayerFlashlight"
	light.Face = Enum.NormalId.Front
	light.Shadows = false
	light.Enabled = _isOn
	applyBeamSpecs(light)
	light.Parent = root

	_spotLight = light
end

function LightingController.IsFlashlightOn(): boolean
	return _isOn
end

function LightingController.SetFlashlightEnabled(enabled: boolean)
	if _isOn == enabled then
		return
	end
	_isOn = enabled

	local light = _spotLight
	if light ~= nil then
		light.Enabled = _isOn
	end
	LightingController.FlashlightChanged:Fire(_isOn)
end

function LightingController.ToggleFlashlight()
	LightingController.SetFlashlightEnabled(not _isOn)
end

function LightingController.SetUpgraded(upgraded: boolean)
	if _isUpgraded == upgraded then
		return
	end
	_isUpgraded = upgraded
	if _spotLight ~= nil then
		applyBeamSpecs(_spotLight)
	end
end

function LightingController.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function LightingController.Start()
	_trove:Add(LightingController.FlashlightChanged)

	local localPlayer = Players.LocalPlayer
	_trove:Connect(localPlayer.CharacterAdded, function(character: Model)
		task.spawn(attachToCharacter, character)
	end)

	if localPlayer.Character ~= nil then
		task.spawn(attachToCharacter, localPlayer.Character)
	end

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
	_trove:Clean()
end

return LightingController
