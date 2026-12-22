--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Trove = require(ReplicatedStorage.Packages.Trove)

local AudioController = require(script.Parent.AudioController)
local ListenerBlackout = require(script.Parent.Parent.Util.ListenerBlackout)
local ListenerGrab = require(script.Parent.Parent.Util.ListenerGrab)

local CombatFeedbackController = {}

local _trove = Trove.new()
local _initialized = false
local _flashFrame: Frame? = nil
local _finisherCamActive = false
local _finisherCamCancel: (() -> ())? = nil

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

local function recoverLocalFromRagdoll(force: boolean?): boolean
	local localPlayer = Players.LocalPlayer
	if force ~= true and localPlayer:GetAttribute("IsDowned") == true then
		return false
	end
	local char = localPlayer.Character
	if char == nil then
		return false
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
	return true
end

local function stopFinisherCamera()
	local cancel = _finisherCamCancel
	if cancel ~= nil then
		cancel()
	end
end

local function playFinisherCamera(monsterRoot: BasePart, impactDelay: number)
	local cam = Workspace.CurrentCamera
	if cam == nil then
		return
	end
	stopFinisherCamera()

	local duration = math.max(0.1, impactDelay)
	_finisherCamActive = true
	local prevType = cam.CameraType
	cam.CameraType = Enum.CameraType.Scriptable

	triggerFlash(Color3.fromRGB(160, 18, 18), 0.65, duration)

	local elapsed = 0
	local finished = false
	local conn: RBXScriptConnection? = nil
	local function finish()
		if finished then
			return
		end
		finished = true
		if conn ~= nil then
			conn:Disconnect()
			conn = nil
		end
		if _finisherCamCancel == finish then
			_finisherCamCancel = nil
		end
		_finisherCamActive = false
		if cam.Parent ~= nil and cam.CameraType == Enum.CameraType.Scriptable then
			cam.CameraType = prevType
		end
	end
	_finisherCamCancel = finish
	conn = RunService.RenderStepped:Connect(function(deltaTime: number)
		if finished then
			return
		end
		if monsterRoot.Parent == nil then
			finish()
			return
		end
		if Workspace:GetAttribute("Paused") == true then
			return
		end
		elapsed += deltaTime
		if elapsed >= duration then
			finish()
			return
		end
		local progress = math.clamp(elapsed / duration, 0, 1)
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
	local grab = _trove:Extend()
	local grabTarget: number? = nil
	local confirm: (() -> ())? = nil
	local ragdolledChar: Model? = if localPlayer:GetAttribute("IsRagdolled") == true
		then localPlayer.Character
		else nil
	local recoveredRagdollChar: Model? = nil
	local function recoverRagdollOnce(force: boolean?)
		local char = localPlayer.Character
		if char == nil or ragdolledChar ~= char or recoveredRagdollChar == char then
			return
		end
		if recoverLocalFromRagdoll(force) then
			recoveredRagdollChar = char
		end
	end
	local function resetCharacterFeedback()
		ragdolledChar = nil
		recoveredRagdollChar = nil
		ListenerBlackout.Clear()
	end

	-- Гарантированный выход из Physics-состояния при снятии рэгдолла сервером
	_trove:Connect(localPlayer:GetAttributeChangedSignal("IsRagdolled"), function()
		local ragdolled = localPlayer:GetAttribute("IsRagdolled")
		if ragdolled == true then
			ragdolledChar = localPlayer.Character
			recoveredRagdollChar = nil
		elseif ragdolled == false then
			recoverRagdollOnce(false)
		end
	end)
	_trove:Connect(localPlayer.CharacterRemoving, resetCharacterFeedback)
	_trove:Connect(localPlayer.CharacterAdded, resetCharacterFeedback)
	_trove:Connect(Workspace:GetAttributeChangedSignal("ActiveRound"), function()
		ListenerBlackout.Clear()
	end)
	_trove:Connect(Workspace:GetAttributeChangedSignal("FinaleActive"), function()
		if Workspace:GetAttribute("FinaleActive") == true then
			ListenerBlackout.Clear()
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
		-- The echo belongs to the world, but sounds, camera and knockback
		-- still belong exclusively to the victim.
		local listener = false
		if kind == "FinisherStart" then
			grab:Clean()
			listener = typeof(payload.ListenerFrame) == "CFrame" or payload.Listener == true
			if
				listener
				and typeof(payload.MonsterRoot) == "Instance"
				and payload.MonsterRoot:IsA("BasePart")
			then
				local target = Players:GetPlayerByUserId(payload.TargetUserId)
				if target then
					grabTarget = target.UserId
					grab:Add(function()
						grabTarget, confirm = nil, nil
					end)
					confirm = ListenerGrab.Play(grab, payload, target)
				end
			end
		elseif payload.TargetUserId == grabTarget then
			if kind == "FinisherCancel" then
				grab:Clean()
			elseif kind == "FinisherImpact" then
				listener = true
				if confirm then
					confirm()
				end
			end
		elseif kind == "FinisherImpact" and payload.Listener == true then
			listener = true
		end
		if payload.TargetUserId ~= localUserId then
			return
		end
		if kind == "FinisherCancel" then
			stopFinisherCamera()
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
			recoverRagdollOnce(true)
		elseif kind == "FinisherStart" then
			local mRoot = payload.MonsterRoot
			local impactDelay = if type(payload.ImpactDelay) == "number"
				then payload.ImpactDelay
				else 1.15
			if not listener and typeof(mRoot) == "Instance" and mRoot:IsA("BasePart") then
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
			if
				listener
				and payload.Lethal ~= false
				and Workspace:GetAttribute("ActiveRound") == "Warehouse"
				and localPlayer:GetAttribute("WarehouseRole") == "Runner"
			then
				ListenerBlackout.Show()
			end
			if payload.Instakill ~= true then
				local vel = payload.KnockbackVelocity
				if typeof(vel) == "Vector3" then
					applyLocalKnockback(vel)
				end
			end
			if listener then
				if Workspace:GetAttribute("ScreamerMode") ~= "Off" then
					triggerFlash(Color3.fromRGB(114, 156, 165), 0.83, 0.45)
				end
			else
				triggerFlash(
					if payload.Instakill == true
						then Color3.fromRGB(185, 22, 22)
						else Color3.fromRGB(145, 220, 255),
					0.25,
					1.2
				)
				shakeCamera(0.65, 1.2)
			end
			AudioController.PlaySfx("MonsterImpact")
		end
	end)
end

function CombatFeedbackController.Destroy()
	ListenerBlackout.Clear()
	stopFinisherCamera()
	_finisherCamActive = false
	_trove:Clean()
end

return CombatFeedbackController
