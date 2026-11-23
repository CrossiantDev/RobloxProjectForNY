--!strict

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local Trove = require(ReplicatedStorage.Packages.Trove)

local LightingController = require(script.Parent.LightingController)

local InputController = {}

local FLASHLIGHT_ACTION = "ToggleFlashlight"

local _trove = Trove.new()
local _initialized = false

local function onFlashlightAction(
	_actionName: string,
	inputState: Enum.UserInputState,
	_inputObj: InputObject
): Enum.ContextActionResult
	if inputState ~= Enum.UserInputState.Begin then
		return Enum.ContextActionResult.Pass
	end

	LightingController.ToggleFlashlight()
	return Enum.ContextActionResult.Sink
end

local function updateTouchButtonLabel(isOn: boolean)
	pcall(function()
		ContextActionService:SetTitle(
			FLASHLIGHT_ACTION,
			if isOn then "Свет: ВКЛ" else "Свет"
		)
	end)
end

function InputController.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function InputController.Start()
	local localPlayer = Players.LocalPlayer
	localPlayer.CameraMode = Enum.CameraMode.LockFirstPerson
	localPlayer.CameraMinZoomDistance = GameConfig.CAMERA_MIN_ZOOM
	localPlayer.CameraMaxZoomDistance = GameConfig.CAMERA_MAX_ZOOM

	ContextActionService:BindAction(FLASHLIGHT_ACTION, onFlashlightAction, true, Enum.KeyCode.F)
	pcall(function()
		ContextActionService:SetTitle(FLASHLIGHT_ACTION, "Свет")
		ContextActionService:SetPosition(FLASHLIGHT_ACTION, UDim2.fromScale(0.08, 0.20))
	end)

	task.spawn(function()
		for _ = 1, 20 do
			local btn = ContextActionService:GetButton(FLASHLIGHT_ACTION)
			if btn ~= nil then
				pcall(function()
					ContextActionService:SetPosition(FLASHLIGHT_ACTION, UDim2.fromScale(0.06, 0.18))
				end)
				btn.Position = UDim2.fromScale(0.06, 0.18)
				break
			end
			task.wait()
		end
	end)

	_trove:Add(function()
		ContextActionService:UnbindAction(FLASHLIGHT_ACTION)
	end)

	_trove:Connect(LightingController.FlashlightChanged, updateTouchButtonLabel)
	updateTouchButtonLabel(LightingController.IsFlashlightOn())
end

function InputController.Destroy()
	_trove:Clean()
end

return InputController
