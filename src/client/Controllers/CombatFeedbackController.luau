--!strict

local AnimationClipProvider = game:GetService("AnimationClipProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Trove = require(ReplicatedStorage.Packages.Trove)

local AudioController = require(script.Parent.AudioController)
local Screamer = require(script.Parent.ScreamerController)
local FinisherCamera = require(script.Parent.Parent.Util.FinisherCamera)
local KeyframePoseSampler = require(script.Parent.Parent.Util.KeyframePoseSampler)
local ListenerBlackout = require(script.Parent.Parent.Util.ListenerBlackout)
local ListenerGrab = require(script.Parent.Parent.Util.ListenerGrab)

local CombatFeedbackController = {}

local _trove = Trove.new()
local _initialized = false
local _flashFrame: Frame? = nil
local _flashTween: Tween? = nil

local function clearFlash()
	if _flashTween then
		_flashTween:Cancel()
		_flashTween = nil
	end
	if _flashFrame then
		_flashFrame.BackgroundTransparency = 1
	end
end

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
	local mode = Screamer.Mode()
	if mode == "Off" then
		return
	end
	clearFlash()
	local frame = ensureFeedbackGui()
	frame.BackgroundColor3 = color
	frame.BackgroundTransparency = if mode == "Soft"
		then math.max(0.88, peakTransparency)
		else peakTransparency
	local tween = TweenService:Create(
		frame,
		TweenInfo.new(fadeDuration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ BackgroundTransparency = 1 }
	)
	_flashTween = tween
	tween:Play()
end

local function shakeCamera(scope: any, duration: number, intensity: number)
	scope:Clean()
	local cam = Workspace.CurrentCamera
	if cam == nil or cam.CameraType ~= Enum.CameraType.Custom or Screamer.Mode() ~= "Full" then
		return
	end
	local elapsed = 0
	scope:BindToRenderStep("StationHit", Enum.RenderPriority.Camera.Value + 1, function(dt: number)
		if
			Workspace.CurrentCamera ~= cam
			or cam.CameraType ~= Enum.CameraType.Custom
			or Screamer.Mode() ~= "Full"
		then
			scope:Clean()
			return
		end
		if Workspace:GetAttribute("Paused") then
			return
		end
		elapsed += dt
		if elapsed >= duration then
			scope:Clean()
			return
		end
		local strength = intensity * (1 - elapsed / duration) ^ 2
		cam.CFrame *= CFrame.new(
			math.sin(elapsed * 40) * strength,
			math.sin(elapsed * 57) * strength,
			0
		)
	end)
end

local function applyLocalKnockback(knockbackVelocity: Vector3)
	local char = Players.LocalPlayer.Character
	if char == nil or Players.LocalPlayer:GetAttribute("IsRagdolled") ~= true then
		return
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local root = char:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") or root.Anchored or not hum or hum.Health <= 0 then
		return
	end
	hum:SetStateEnabled(Enum.HumanoidStateType.GettingUp, false)
	hum:ChangeState(Enum.HumanoidStateType.Physics)
	root.AssemblyLinearVelocity = knockbackVelocity
end

local function recoverLocalFromRagdoll(): boolean
	local localPlayer = Players.LocalPlayer
	if localPlayer:GetAttribute("IsDowned") or localPlayer:GetAttribute("IsRagdolled") then
		return false
	end
	local char = localPlayer.Character
	if char == nil then
		return false
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then
		return false
	end
	-- RagdollService already rights and lifts the root on the server.
	hum:SetStateEnabled(Enum.HumanoidStateType.GettingUp, true)
	hum.PlatformStand = false
	hum.AutoRotate = true
	hum:ChangeState(Enum.HumanoidStateType.GettingUp)
	return true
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
	local finisher = _trove:Extend()
	local shake = _trove:Extend()
	local function clearEffects()
		finisher:Clean()
		shake:Clean()
		clearFlash()
	end
	local grabTarget: number? = nil
	local confirm: (() -> ())? = nil
	local ragdolledChar: Model? = if localPlayer:GetAttribute("IsRagdolled") == true
		then localPlayer.Character
		else nil
	local function recoverRagdollOnce()
		local char = localPlayer.Character
		if char == nil or ragdolledChar ~= char then
			return
		end
		if recoverLocalFromRagdoll() then
			ragdolledChar = nil
		end
	end
	local pairedTracks: { [number]: AnimationTrack } = {}
	local pairedClips: {
		[number]: {
			Char: Model,
			Clip: KeyframePoseSampler.Clip,
			Joints: { [string]: KeyframePoseSampler.Joint },
			Elapsed: number,
			Duration: number,
		},
	} =
		{}
	local pairedClipCache: { [KeyframeSequence]: KeyframePoseSampler.Clip } = {}
	local function stopPairedFor(userId: number)
		local track = pairedTracks[userId]
		if track ~= nil then
			pairedTracks[userId] = nil
			pcall(function()
				track:Stop(0.05)
			end)
		end
		local entry = pairedClips[userId]
		if entry ~= nil then
			pairedClips[userId] = nil
			KeyframePoseSampler.reset(entry.Joints)
		end
	end
	local function stopPaired()
		for userId in pairs(pairedTracks) do
			stopPairedFor(userId)
		end
		for userId in pairs(pairedClips) do
			stopPairedFor(userId)
		end
	end
	local function playPairedClip(payload: { [string]: any })
		local path = payload.PairedClip
		if type(path) ~= "string" then
			return
		end
		local folderName, clipName = string.match(path, "^([^/]+)/(.+)$")
		if folderName == nil or clipName == nil or type(payload.TargetUserId) ~= "number" then
			return
		end
		local target = Players:GetPlayerByUserId(payload.TargetUserId)
		local char = target and target.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if target == nil or char == nil or hum == nil or hum.Health <= 0 then
			return
		end
		local folder = ReplicatedStorage:FindFirstChild(folderName)
		local kfs = folder and folder:FindFirstChild(clipName)
		if kfs == nil or not kfs:IsA("KeyframeSequence") then
			return
		end
		stopPairedFor(target.UserId)

		-- RegisterAnimationClip is Studio-only. Keep it as the editor fast path.
		local okId, clipId = pcall(function()
			return AnimationClipProvider:RegisterAnimationClip(kfs)
		end)
		if okId and type(clipId) == "string" then
			local animator = hum:FindFirstChildOfClass("Animator")
			if animator == nil then
				animator = Instance.new("Animator")
				animator.Parent = hum
			end
			local anim = Instance.new("Animation")
			anim.Name = "PairedFinisher"
			anim.AnimationId = clipId
			local okTrack, track = pcall(function()
				return animator:LoadAnimation(anim)
			end)
			anim:Destroy()
			if okTrack and track ~= nil then
				track.Priority = Enum.AnimationPriority.Action4
				track.Looped = false
				track:Play(0, 1, 1)
				pairedTracks[target.UserId] = track
				local userId = target.UserId
				local duration = tonumber(payload.Duration) or 3
				task.delay(math.max(0.1, duration), function()
					if pairedTracks[userId] == track then
						pairedTracks[userId] = nil
					end
				end)
				return
			end
		end

		-- Production: sample the KeyframeSequence onto the victim's R15 joints.
		local clip = pairedClipCache[kfs]
		if clip == nil then
			local okParse, parsed = pcall(KeyframePoseSampler.parse, kfs)
			if not okParse or parsed == nil or next(parsed.Tracks) == nil then
				return
			end
			clip = parsed
			pairedClipCache[kfs] = clip
		end
		local joints = KeyframePoseSampler.collectR15Joints(char, clip.Tracks)
		if next(joints) == nil then
			return
		end
		local duration = math.max(0.1, tonumber(payload.Duration) or clip.Length)
		pairedClips[target.UserId] = {
			Char = char,
			Clip = clip,
			Joints = joints,
			Elapsed = 0,
			Duration = duration,
		}
		KeyframePoseSampler.apply(joints, clip, 0)
	end
	local function samplePaired(dt: number)
		if next(pairedClips) == nil then
			return
		end
		local paused = Workspace:GetAttribute("Paused") == true
		local finished: { number } = {}
		for userId, entry in pairs(pairedClips) do
			local target = Players:GetPlayerByUserId(userId)
			local hum = if entry.Char.Parent ~= nil
				then entry.Char:FindFirstChildOfClass("Humanoid")
				else nil
			if target == nil or target.Character ~= entry.Char or hum == nil or hum.Health <= 0 then
				table.insert(finished, userId)
			else
				if not paused then
					entry.Elapsed += math.clamp(dt, 0, 0.1)
				end
				if entry.Elapsed >= math.min(entry.Duration, entry.Clip.Length) then
					table.insert(finished, userId)
				else
					KeyframePoseSampler.apply(entry.Joints, entry.Clip, entry.Elapsed)
				end
			end
		end
		for _, userId in ipairs(finished) do
			stopPairedFor(userId)
		end
	end
	_trove:Connect(RunService.RenderStepped, samplePaired)
	local function resetFeedback(clearBlackout: boolean?)
		clearEffects()
		stopPaired()
		grab:Clean()
		if clearBlackout then
			ListenerBlackout.Clear()
		end
	end

	-- The remote and the two replicated flags can arrive in any order.
	_trove:Connect(localPlayer:GetAttributeChangedSignal("IsRagdolled"), function()
		if localPlayer:GetAttribute("IsRagdolled") then
			ragdolledChar = localPlayer.Character
		else
			recoverRagdollOnce()
		end
	end)
	_trove:Connect(localPlayer:GetAttributeChangedSignal("IsDowned"), recoverRagdollOnce)
	_trove:Connect(localPlayer.CharacterRemoving, function()
		ragdolledChar = nil
		-- Do not cancel ListenerBlackout on respawn right after a lethal hit.
		resetFeedback(false)
	end)
	_trove:Connect(Workspace:GetAttributeChangedSignal("ActiveRound"), function()
		-- Keep ListenerBlackout running smoothly across round-end return to lobby.
		resetFeedback(false)
	end)
	_trove:Connect(Workspace:GetAttributeChangedSignal("ScreamerMode"), function()
		clearEffects()
		if grabTarget == localUserId and Screamer.Mode() == "Off" then
			grab:Clean()
		end
	end)
	_trove:Connect(Workspace:GetAttributeChangedSignal("FinaleActive"), function()
		if Workspace:GetAttribute("FinaleActive") == true then
			resetFeedback(true)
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
		if kind == "FinisherStart" and type(payload.PairedClip) == "string" then
			playPairedClip(payload)
		elseif kind == "FinisherCancel" and type(payload.TargetUserId) == "number" then
			stopPairedFor(payload.TargetUserId)
		end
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
			clearEffects()
			return
		end

		if kind == "Hit" then
			local vel = payload.KnockbackVelocity
			if typeof(vel) == "Vector3" then
				applyLocalKnockback(vel)
			end
			triggerFlash(Color3.fromRGB(190, 28, 28), 0.6, 0.45)
			shakeCamera(shake, 0.32, 0.24)
			AudioController.PlaySfx(
				"MonsterHit",
				{ VolumeScale = math.max(0.35, Screamer.Volume()) }
			)
			AudioController.TriggerChaseMusic(8)
		elseif kind == "RagdollEnd" then
			recoverRagdollOnce()
		elseif kind == "FinisherStart" then
			clearEffects()
			local mode = Screamer.Mode()
			if mode == "Off" or Workspace:GetAttribute("FinaleActive") then
				return
			end
			if
				type(payload.StartedAt) == "number"
				and Workspace:GetServerTimeNow() - payload.StartedAt
					>= (tonumber(payload.Duration) or 1.8)
			then
				return
			end
			Screamer.PlayScream(finisher)
			if not listener then
				FinisherCamera.Play(finisher, payload, mode == "Soft")
			end
			AudioController.TriggerChaseMusic(10)
		elseif kind == "FinisherImpact" then
			local activeRound = Workspace:GetAttribute("ActiveRound")
			local warehouseLethal = listener
				and payload.Lethal ~= false
				and activeRound == "Warehouse"
				and localPlayer:GetAttribute("WarehouseRole") == "Runner"
			local instantDeathRound = payload.Instakill == true
				and (
					activeRound == "Warehouse"
					or activeRound == "Cabin"
					or activeRound == "Archive"
				)
			if payload.ShowDeathScreen == true or warehouseLethal or instantDeathRound then
				ListenerBlackout.Show()
			end
			if payload.Instakill ~= true then
				local vel = payload.KnockbackVelocity
				if typeof(vel) == "Vector3" then
					applyLocalKnockback(vel)
				end
			end
			if Screamer.Mode() == "Off" then
				return
			end
			if listener then
				triggerFlash(Color3.fromRGB(114, 156, 165), 0.83, 0.45)
			else
				triggerFlash(
					if payload.Instakill == true
						then Color3.fromRGB(185, 22, 22)
						else Color3.fromRGB(145, 220, 255),
					0.64,
					0.56
				)
				shakeCamera(shake, 0.36, 0.28)
			end
			AudioController.PlaySfx("MonsterImpact", { VolumeScale = Screamer.Volume() })
		end
	end)
end

function CombatFeedbackController.Destroy()
	ListenerBlackout.Clear()
	clearFlash()
	_trove:Clean()
	_flashFrame = nil
end

return CombatFeedbackController
