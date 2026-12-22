--!strict

local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local Trove = require(ReplicatedStorage.Packages.Trove)

local LightingController = require(script.Parent.LightingController)
local ArenaCamera = require(script.Parent.Parent.Util.ArenaCamera)

local InputController = {}

local FLASHLIGHT_ACTION = "ToggleFlashlight"

local _trove = Trove.new()
local _initialized = false
local _modalPanels: { [GuiObject]: boolean } = {}
local _modalGuards: { [GuiObject]: () -> boolean } = {}
local _savedHuds: { [ScreenGui]: boolean } = {}
local _savedTouch: boolean? = nil

local function modalHoldsTouch(): boolean
	for _, guard in pairs(_modalGuards) do
		if guard() then
			return true
		end
	end
	return false
end

-- Вложенные панели не должны возвращать прыжок и фонарь друг поверх друга.
local function setModal(panel: GuiObject, open: boolean)
	_modalPanels[panel] = if open then true else nil
	if next(_modalPanels) then
		if _savedTouch ~= nil then
			return
		end
		_savedTouch = GuiService.TouchControlsEnabled
		GuiService.TouchControlsEnabled = false
		local gui = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
		for _, name in { "HUD_Mobile", "ItemsHudUI", "ContextActionGui" } do
			local hud = if gui then gui:FindFirstChild(name) else nil
			if hud and hud:IsA("ScreenGui") then
				_savedHuds[hud] = hud.Enabled
				hud.Enabled = false
			end
		end
	elseif _savedTouch ~= nil then
		-- Office/CCTV могут удерживать touch-управление выключенным; не возвращаем
		-- его поверх их блокировки.
		GuiService.TouchControlsEnabled = if modalHoldsTouch() then false else _savedTouch
		_savedTouch = nil
		for hud, wasEnabled in _savedHuds do
			if hud.Parent then
				hud.Enabled = wasEnabled
			end
		end
		table.clear(_savedHuds)
	end
end

-- Синхронно приводит состояние модала в соответствие с Visible: сигнал
-- Visible может прийти отложенно уже после Office.Start.
function InputController.SyncModal(panel: GuiObject, open: boolean)
	setModal(panel, open)
end

-- Для самостоятельных панелей в ScreenGui. Очистку добавляет владелец в свой Trove.
function InputController.BindModal(panel: GuiObject, shouldHoldTouch: (() -> boolean)?): () -> ()
	if shouldHoldTouch ~= nil then
		_modalGuards[panel] = shouldHoldTouch
	end
	local connection = panel:GetPropertyChangedSignal("Visible"):Connect(function()
		setModal(panel, panel.Visible)
	end)
	setModal(panel, panel.Visible)
	return function()
		connection:Disconnect()
		setModal(panel, false)
		_modalGuards[panel] = nil
	end
end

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
	ArenaCamera.Init()
end

function InputController.Start()
	local localPlayer = Players.LocalPlayer
	localPlayer.CameraMode = Enum.CameraMode.Classic
	localPlayer.CameraMinZoomDistance = GameConfig.CAMERA_MIN_ZOOM
	localPlayer.CameraMaxZoomDistance = GameConfig.CAMERA_MAX_ZOOM
	ArenaCamera.Start()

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
	ArenaCamera.Destroy()
end

return InputController
