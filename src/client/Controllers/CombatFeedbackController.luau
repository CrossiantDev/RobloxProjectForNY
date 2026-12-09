--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Trove = require(ReplicatedStorage.Packages.Trove)

local AudioController = require(script.Parent.AudioController)

local CombatFeedbackController = {}

local _trove = Trove.new()
local _initialized = false
local _flashFrame: Frame? = nil
local _finisherCamActive = false

local function ensureFeedbackGui(): Frame
	if _flashFrame ~= nil and _flashFrame.Parent ~= nil then
		return _flashFrame
	end
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local gui = Instance.new("ScreenGui")
	gui.Name = "CombatFeedbackUI"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.DisplayOrder = 25
	gui.Parent = playerGui
	_trove:Add(gui)

	local frame = Instance.new("Frame")
	frame.Name = "DamageFlash"
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = Color3.fromRGB(185, 25, 25)
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Parent = gui

	_flashFrame = frame
	return frame
end

local function triggerFlash(color: Color3, peakTransparency: number, fadeDuration: number)
	local frame = ensureFeedbackGui()
	frame.BackgroundColor3 = color
	frame.BackgroundTransparency = peakTransparency
	local tween = TweenService:Create(
		frame,
		TweenInfo.new(fadeDuration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ BackgroundTransparency = 1 }
	)
	tween:Play()
end

local function shakeCamera(duration: number, intensity: number)
	local cam = Workspace.CurrentCamera
	if cam == nil then
		return
	end
	local startTime = os.clock()
	local conn: RBXScriptConnection? = nil
	conn = RunService.RenderStepped:Connect(function()
		local elapsed = os.clock() - startTime
		if elapsed >= duration or _finisherCamActive then
			if conn ~= nil then
				conn:Disconnect()
			end
			return
		end
		local alpha = 1 - (elapsed / duration)
		local mag = intensity * alpha
		cam.CFrame = cam.CFrame
			* CFrame.new((math.random() - 0.5) * mag, (math.random() - 0.5) * mag, 0)
	end)
end

local function applyLocalKnockback(knockbackVelocity: Vector3)
	local char = Players.LocalPlayer.Character
	if char == nil then
		return
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local root = char:FindFirstChild("HumanoidRootPart")
	if hum ~= nil then
		hum.PlatformStand = true
		hum.AutoRotate = false
		hum:SetStateEnabled(Enum.HumanoidStateType.GettingUp, false)
		hum:ChangeState(Enum.HumanoidStateType.Physics)
	end
	if root ~= nil and root:IsA("BasePart") then
		root.AssemblyLinearVelocity = knockbackVelocity
		root.AssemblyAngularVelocity =
			Vector3.new(math.random(-2, 2), math.random(-2, 2), math.random(-2, 2))
	end
end

local function recoverLocalFromRagdoll(force: boolean?)
	local localPlayer = Players.LocalPlayer
	if force ~= true and localPlayer:GetAttribute("IsDowned") == true then
		return
	end
	local char = localPlayer.Character
	if char == nil then
		return
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local root = char:FindFirstChild("HumanoidRootPart")
	if root ~= nil and root:IsA("BasePart") then
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
		local look = root.CFrame.LookVector
		local flatLook = Vector3.new(look.X, 0, look.Z)
		if flatLook.Magnitude < 0.05 then
			flatLook = Vector3.new(0, 0, -1)
		end
		local uprightPos = root.Position + Vector3.new(0, 1.8, 0)
		char:PivotTo(CFrame.lookAt(uprightPos, uprightPos + flatLook.Unit))
	end
	if hum ~= nil then
		hum:SetStateEnabled(Enum.HumanoidStateType.GettingUp, true)
		hum.PlatformStand = false
		hum.AutoRotate = true
		hum:ChangeState(Enum.HumanoidStateType.GettingUp)
		task.defer(function()
			if hum.Parent ~= nil and localPlayer:GetAttribute("IsRagdolled") ~= true then
				hum:ChangeState(Enum.HumanoidStateType.Running)
			end
		end)
	end
end

local function playFinisherCamera(monsterRoot: BasePart, impactDelay: number)
	local cam = Workspace.CurrentCamera
	if cam == nil then
		return
	end
	_finisherCamActive = true
	local prevType = cam.CameraType
	cam.CameraType = Enum.CameraType.Scriptable

	triggerFlash(Color3.fromRGB(160, 18, 18), 0.65, impactDelay)

	local startTime = os.clock()
	local conn: RBXScriptConnection? = nil
	conn = RunService.RenderStepped:Connect(function()
		local elapsed = os.clock() - startTime
		if elapsed >= impactDelay or monsterRoot.Parent == nil then
			if conn ~= nil then
				conn:Disconnect()
			end
			_finisherCamActive = false
			cam.CameraType = prevType
			return
		end
		local progress = math.clamp(elapsed / math.max(0.1, impactDelay), 0, 1)
		local shakeMag = 0.08 + progress * 0.32
		local jitter =
			Vector3.new((math.random() - 0.5) * shakeMag, (math.random() - 0.5) * shakeMag, 0)
		local lookAtHead = monsterRoot.Position + Vector3.new(0, 3.0, 0)
		local forward = monsterRoot.CFrame.LookVector
		local right = monsterRoot.CFrame.RightVector
		local dist = 6.4 - progress * 1.6
		local camPos = monsterRoot.Position
			+ forward * dist
			+ right * (0.6 - progress * 0.4)
			+ Vector3.new(0, 1.2, 0)
			+ jitter
		cam.CFrame = CFrame.lookAt(camPos, lookAtHead)
	end)
end

function CombatFeedbackController.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function CombatFeedbackController.Start()
	ensureFeedbackGui()

	local localPlayer = Players.LocalPlayer
	local localUserId = localPlayer.UserId

	-- Гарантированный выход из Physics-состояния при снятии рэгдолла сервером
	_trove:Connect(localPlayer:GetAttributeChangedSignal("IsRagdolled"), function()
		if localPlayer:GetAttribute("IsRagdolled") == false then
			recoverLocalFromRagdoll()
		end
	end)

	local evt = RemoteNames.GetEvent(RemoteNames.Events.MonsterCombatEvent)
	if evt == nil then
		return
	end

	_trove:Connect(evt.OnClientEvent, function(payload: { [string]: any })
		if type(payload) ~= "table" then
			return
		end
		local kind = payload.Kind
		if payload.TargetUserId ~= localUserId then
			return
		end

		if kind == "Hit" then
			local vel = payload.KnockbackVelocity
			if typeof(vel) == "Vector3" then
				applyLocalKnockback(vel)
			end
			triggerFlash(Color3.fromRGB(190, 28, 28), 0.42, 0.55)
			shakeCamera(0.4, 0.7)
			AudioController.PlaySfx("MonsterHit")
			AudioController.TriggerChaseMusic(8)
		elseif kind == "RagdollEnd" then
			recoverLocalFromRagdoll(true)
		elseif kind == "FinisherStart" then
			local mRoot = payload.MonsterRoot
			local impactDelay = if type(payload.ImpactDelay) == "number"
				then payload.ImpactDelay
				else 1.15
			if typeof(mRoot) == "Instance" and mRoot:IsA("BasePart") then
				playFinisherCamera(mRoot, impactDelay)
			end
			local screamerMode = Workspace:GetAttribute("ScreamerMode")
			if screamerMode ~= "Off" then
				AudioController.PlaySfx("JumpscareScream", {
					VolumeScale = if screamerMode == "Soft" then 0.35 else 1,
				})
			end
			AudioController.TriggerChaseMusic(10)
		elseif kind == "FinisherImpact" then
			if payload.Instakill ~= true then
				local vel = payload.KnockbackVelocity
				if typeof(vel) == "Vector3" then
					applyLocalKnockback(vel)
				end
			end
			triggerFlash(
				if payload.Instakill == true
					then Color3.fromRGB(185, 22, 22)
					else Color3.fromRGB(145, 220, 255),
				0.25,
				1.2
			)
			shakeCamera(0.65, 1.2)
			AudioController.PlaySfx("MonsterImpact")
		end
	end)
end

function CombatFeedbackController.Destroy()
	_finisherCamActive = false
	_trove:Clean()
end

return CombatFeedbackController
