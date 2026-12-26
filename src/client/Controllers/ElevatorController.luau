--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ProximityPromptService = game:GetService("ProximityPromptService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config.ElevatorConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Scene = require(script.Parent.Parent.Util.ElevatorScene)
local DangerHud = require(script.Parent.Parent.Util.DangerHud)
local InputController = require(script.Parent.InputController)
local AudioController = require(script.Parent.AudioController)

local ElevatorController = {}
local scope = Trove.new()
local ride = Trove.new()
local currentId: number? = nil
local clockStart = 0
local pausedAt: number? = nil
local initialized = false
local fade: ColorCorrectionEffect? = nil

local function ease(t: number, a: number, b: number): number
	local u = math.clamp((t - a) / (b - a), 0, 1)
	return u * u * (3 - 2 * u)
end

local function stop(arrived: boolean)
	currentId = nil
	ride:Clean()
	local mask = fade
	fade = nil
	if not mask then
		return
	end
	if arrived then
		mask.Brightness = -1
		local reveal = TweenService:Create(mask, TweenInfo.new(0.52), { Brightness = 0 })
		reveal.Completed:Once(function()
			mask:Destroy()
			reveal:Destroy()
		end)
		reveal:Play()
	else
		mask:Destroy()
	end
end

local function hideControls(gui: PlayerGui): ScreenGui
	-- Join the same modal stack as the keypad and the inventory, so closing
	-- one of those while travelling cannot restore touch controls early.
	local screen = Instance.new("ScreenGui")
	screen.Name = "ElevatorUI"
	screen.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screen.ResetOnSpawn = false
	screen.DisplayOrder = 24
	screen.Parent = gui
	ride:Add(screen)
	local block = Instance.new("Frame")
	block.BackgroundTransparency = 1
	block.Size = UDim2.fromScale(1, 1)
	block.Active = true
	block.Parent = screen
	ride:Add(InputController.BindModal(block))
	local prompts = ProximityPromptService.Enabled
	ProximityPromptService.Enabled = false
	ride:Add(function()
		ProximityPromptService.Enabled = prompts
	end)
	for _, name in { "DialogueUI", "ShopUI", "IntroCreditsUI", "PultAdminUI" } do
		local panel = gui:FindFirstChild(name)
		if panel and panel:IsA("ScreenGui") and panel.Enabled then
			if name == "PultAdminUI" and Players.LocalPlayer:GetAttribute("IsSpectatorHost") then
				continue
			end
			panel.Enabled = false
			if name == "ShopUI" or name == "IntroCreditsUI" then
				continue
			end
			ride:Add(function()
				if panel.Parent then
					panel.Enabled = true
				end
			end)
		end
	end
	return screen
end

local function begin(data: { [string]: any })
	local camera = Workspace.CurrentCamera
	local gui = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
	if not camera or not gui then
		return
	end
	local base: CFrame = data.Origin
	local model = Instance.new("Model")
	model.Name = "StationElevator_" .. data.Stage
	ride:Add(model)
	local render = Scene.Build(model, base, data.Stage)
	render(1, 0, 0)
	model.Parent = Workspace
	local overlay = hideControls(gui)
	local oldType = camera.CameraType
	local oldFov = camera.FieldOfView
	local oldCF = camera.CFrame
	local oldFocus = camera.Focus
	local mask = Instance.new("ColorCorrectionEffect")
	mask.Name = "LiftFade"
	mask.Parent = camera
	fade = mask
	local tookCamera = false
	ride:Add(function()
		if tookCamera and camera.CameraType == Enum.CameraType.Scriptable then
			camera.CFrame = oldCF
			camera.Focus = oldFocus
			camera.FieldOfView = oldFov
			camera.CameraType = oldType
		end
	end)

	local previous = -1
	local function playAt(t: number, at: number, name: string, volume: number, speed: number)
		if previous < at and t >= at and t - at < 0.55 then
			AudioController.PlaySfx(name, { VolumeScale = volume, PlaybackSpeed = speed })
		end
	end
	ride:BindToRenderStep("StationElevator", Enum.RenderPriority.Camera.Value + 5, function()
		local t = pausedAt or Workspace:GetServerTimeNow() - clockStart
		local close = ease(t, Config.Close, Config.Descend - 0.1)
		local move = ease(t, Config.Descend, Config.Arrive)
		local open = ease(t, Config.Open, Config.Walk - 0.08)
		local exit = ease(t, Config.Walk - 0.15, Config.Finish)
		local moving = math.sin(move * math.pi)
		local braking = math.exp(-math.abs(t - Config.Arrive) * 5)
			* math.sin((t - Config.Arrive) * 15)
		local darken = ease(t, 0, 0.36)
			- ease(t, Config.Board + 0.07, Config.Board + 0.54)
			+ ease(t, Config.Fade, Config.Finish - 0.04)
		mask.Brightness = -math.clamp(darken, 0, 1)
		if t >= 0.4 then
			tookCamera = true
			camera.CameraType = Enum.CameraType.Scriptable
			local pos = Vector3.new(
				0.45 * math.sin(t * 0.67) + moving * math.sin(t * 14) * 0.032,
				6.45 + 0.5 * move + moving * math.sin(t * 18) * 0.045 + 0.19 * braking - 0.94 * exit,
				11.3 - 1.25 * move - 10.8 * exit
			)
			local target = Vector3.new(0, 5.32 + move * 0.46 - exit * 1.17, -6.3 - exit * 14)
			local aspect = camera.ViewportSize.X / math.max(1, camera.ViewportSize.Y)
			camera.FieldOfView =
				math.clamp(45 + math.max(0, 1.45 - aspect) * 45 - move * 3 + exit * 9, 40, 88)
			camera.CFrame = base * CFrame.lookAt(pos, target)
			camera.Focus = base * CFrame.new(target)
			render(1 - close + open, move, t)
		end
		playAt(t, Config.Close, "MetalDoorOpen", 0.64, 0.92)
		if previous < Config.Descend and t >= Config.Descend then
			DangerHud.Interference(overlay, ride)
		end
		playAt(t, Config.Descend, "FlashlightClick", 0.65, 0.73)
		playAt(t, Config.Descend + 0.14, "EmpCharge", 0.28, 0.67)
		playAt(t, Config.Arrive, "LiftArriveChime", 0.85, 1.0)
		playAt(t, Config.Open, "MetalDoorOpen", 0.72, 1.04)
		previous = t
	end)
end

local function receive(data: { [string]: any })
	if data.Kind == "Start" then
		stop(false)
		currentId = data.Id
		clockStart = data.StartTime
		pausedAt = if data.Paused then data.Elapsed else nil
		local ok, err = xpcall(begin, debug.traceback, data)
		if not ok then
			stop(false)
			warn("[Elevator] " .. tostring(err))
		end
	elseif data.Id == currentId then
		if data.Kind == "Clock" then
			clockStart = data.StartTime
			pausedAt = if data.Paused then data.Elapsed else nil
		else
			stop(data.Kind == "Arrived")
		end
	end
end

function ElevatorController.Init()
	if initialized then
		return
	end
	initialized = true
end

function ElevatorController.Start()
	local event = RemoteNames.GetEvent(RemoteNames.Events.Elevator)
	if event then
		scope:Connect(event.OnClientEvent, receive)
	end
end

function ElevatorController.Destroy()
	stop(false)
	scope:Clean()
end

return ElevatorController
