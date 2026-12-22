--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)

local ArenaCamera = {}

local FIRST_PERSON_ZOOM = 0.5
local STANDARD_CAMERA_MODE = Enum.CameraMode.Classic
local STANDARD_MIN_ZOOM = GameConfig.CAMERA_MIN_ZOOM
local STANDARD_MAX_ZOOM = GameConfig.CAMERA_MAX_ZOOM

local _initialized = false
local _started = false
local _firstPerson = false
local _renderConnection: RBXScriptConnection? = nil

local function hasActiveArena(player: Player): boolean
	local role = player:GetAttribute("WarehouseRole")
	if typeof(role) == "string" and role ~= "" then
		return true
	end
	return player:GetAttribute("InCabinMinigame") == true
		or player:GetAttribute("InArchiveMinigame") == true
		or player:GetAttribute("InRadioTowerMinigame") == true
end

local function isExcluded(player: Player): boolean
	if player:GetAttribute("IsSpectatorHost") == true then
		return true
	end
	if Workspace:GetAttribute("FinaleActive") == true then
		return true
	end
	if
		player:GetAttribute("InElevator")
		or Workspace:GetAttribute("ElevatorDestination") ~= nil
	then
		return true
	end
	if player:GetAttribute("IsDowned") == true or player:GetAttribute("ArchiveDead") == true then
		return true
	end
	local character = player.Character
	local humanoid = if character ~= nil then character:FindFirstChildOfClass("Humanoid") else nil
	return humanoid == nil or humanoid.Health <= 0
end

local function applyFirstPerson(player: Player)
	if player.CameraMode ~= STANDARD_CAMERA_MODE then
		player.CameraMode = STANDARD_CAMERA_MODE
	end
	if player.CameraMinZoomDistance ~= FIRST_PERSON_ZOOM then
		player.CameraMinZoomDistance = FIRST_PERSON_ZOOM
	end
	if player.CameraMaxZoomDistance ~= FIRST_PERSON_ZOOM then
		player.CameraMaxZoomDistance = FIRST_PERSON_ZOOM
	end
end

local function restoreStandard(player: Player)
	player.CameraMode = STANDARD_CAMERA_MODE
	if player.CameraMaxZoomDistance ~= STANDARD_MAX_ZOOM then
		player.CameraMaxZoomDistance = STANDARD_MAX_ZOOM
	end
	if player.CameraMinZoomDistance ~= STANDARD_MIN_ZOOM then
		player.CameraMinZoomDistance = STANDARD_MIN_ZOOM
	end
end

local function update(_dt: number)
	local player = Players.LocalPlayer
	local camera = Workspace.CurrentCamera
	if player == nil or camera == nil then
		return
	end
	if hasActiveArena(player) and not isExcluded(player) then
		if not _firstPerson and camera.CameraType == Enum.CameraType.Custom then
			applyFirstPerson(player)
			_firstPerson = true
		end
		return
	end

	if _firstPerson then
		restoreStandard(player)
		_firstPerson = false
	end
end

function ArenaCamera.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function ArenaCamera.Start()
	if _started then
		return
	end
	_started = true
	if _renderConnection == nil then
		_renderConnection = RunService.RenderStepped:Connect(update)
	end
end

function ArenaCamera.IsFirstPersonActive(): boolean
	return _firstPerson
end

function ArenaCamera.Destroy()
	if _renderConnection ~= nil then
		_renderConnection:Disconnect()
		_renderConnection = nil
	end
	if _firstPerson then
		local player = Players.LocalPlayer
		if player ~= nil then
			restoreStandard(player)
		end
		_firstPerson = false
	end
	_started = false
	_initialized = false
end

return ArenaCamera
