--!strict

local AnimationClipProvider = game:GetService("AnimationClipProvider")
local ContextActionService = game:GetService("ContextActionService")
local KeyframeSequenceProvider = game:GetService("KeyframeSequenceProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local SafeWait = require(ReplicatedStorage.Shared.Util.SafeWait)
local Trove = require(ReplicatedStorage.Packages.Trove)

local AudioController = require(script.Parent.AudioController)
local KeyframePoseSampler = require(script.Parent.Parent.Util.KeyframePoseSampler)

local ArchiveMinigameController = {}

local Field = require(script.Parent.Parent.Util.DangerHud).Palette
local PALETTE = {
	Paper = Color3.fromRGB(237, 228, 205),
	DarkWood = Color3.fromRGB(30, 34, 32),
	SovietRed = Color3.fromRGB(168, 42, 36),
	RedDark = Color3.fromRGB(98, 26, 24),
	PineGreen = Color3.fromRGB(46, 132, 82),
	Amber = Color3.fromRGB(214, 152, 42),
	AmberDark = Color3.fromRGB(112, 72, 26),
	IceBlue = Color3.fromRGB(64, 138, 198),
	Ink = Color3.fromRGB(20, 22, 20),
	CreamText = Color3.fromRGB(238, 236, 226),
	Glass = Field.Glass,
	GlassRaised = Field.GlassRaised,
	Etch = Field.Etch,
}

local CROUCH_ACTION = "ArchiveToggleCrouch"

local _trove = Trove.new()
local _initialized = false
local _isActive = false
local _isCrouching = false
local _isHiding = false
local _isDead = false
local _hasAllyBot = false
local _crouchBound = false
local _crouchPoseApplied = false
local _lastCrouchToggleAt = 0
local _aliveUserIds: { number } = {}
local _spectateIndex = 1
local _spectateReadyAt = 0
local _spectateTimerSeq = 0
local _origC0: { [Motor6D]: CFrame } = {}
local _crouchTracksChar: Model? = nil
local _crouchIdleTracks: { AnimationTrack } = {}
local _crouchIdleCurrent = 1
local _crouchIdleFadeConn: RBXScriptConnection? = nil
local _crouchIdleFadeUntil = 0
local _crouchIdleClosedId: string? = nil
local _crouchIdleClosedSource: string? = nil
local _crouchIdleClosePending = false
local _crouchIdleProceduralClip: KeyframePoseSampler.Clip? = nil
local _crouchIdleProceduralJoints: { [string]: KeyframePoseSampler.Joint }? = nil
local _crouchIdleProceduralChar: Model? = nil
local _crouchIdleProceduralConn: RBXScriptConnection? = nil
local _crouchIdleProceduralTime = 0
local _crouchWalkTrack: AnimationTrack? = nil
local _crouchMoveConn: RBXScriptConnection? = nil
local _crouchCameraConn: RBXScriptConnection? = nil
local _crouchCameraTarget: Vector3? = nil

local _gui: ScreenGui? = nil
local _panel: Frame? = nil
local _slotLabels: { TextLabel } = {}
local _statusLabel: TextLabel? = nil
local _listenBanner: TextLabel? = nil
local _crouchBtn: TextButton? = nil
local _exitLockerBtn: TextButton? = nil
local _spectateBar: Frame? = nil
local _spectateLabel: TextLabel? = nil
local _noticeLabel: TextLabel? = nil
local _noticeStroke: UIStroke? = nil
local _noticeSeq = 0

local _keypadModal: Frame? = nil
local _keypadLayout: (() -> ())? = nil
local _keypadDisplay: TextLabel? = nil
local _keypadHint: TextLabel? = nil
local _keypadError: TextLabel? = nil
local _enteredCode = ""
local _foundSlots: { number } = { -1, -1, -1, -1 }
local _radioHintCode: string? = nil

local function addCorner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function addStroke(parent: Instance, color: Color3, thickness: number): UIStroke
	local s = Instance.new("UIStroke")
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Color = color
	s.Thickness = thickness
	s.Parent = parent
	return s
end

local function addTextConstraint(obj: TextLabel | TextButton, minSize: number, maxSize: number)
	local c = Instance.new("UITextSizeConstraint")
	c.MinTextSize = minSize
	c.MaxTextSize = maxSize
	c.Parent = obj
end

local function sendAction(payload: { [string]: any })
	local evt = RemoteNames.GetEvent(RemoteNames.Events.ArchiveAction)
	if evt ~= nil then
		evt:FireServer(payload)
	end
end

local function restoreOriginalC0()
	for motor, orig in pairs(_origC0) do
		if motor.Parent ~= nil then
			motor.C0 = orig
		end
	end
	table.clear(_origC0)
end

local function stopProceduralCrouchIdle()
	if _crouchIdleProceduralConn ~= nil then
		_crouchIdleProceduralConn:Disconnect()
		_crouchIdleProceduralConn = nil
	end
	if _crouchIdleProceduralJoints ~= nil then
		KeyframePoseSampler.reset(_crouchIdleProceduralJoints)
	end
	_crouchIdleProceduralTime = 0
end

local function startProceduralCrouchIdle()
	local clip = _crouchIdleProceduralClip
	local char = _crouchTracksChar
	if clip == nil or char == nil or char.Parent == nil or _crouchIdleProceduralConn ~= nil then
		return
	end
	if _crouchIdleProceduralChar ~= char or _crouchIdleProceduralJoints == nil then
		_crouchIdleProceduralJoints = KeyframePoseSampler.collectR15Joints(char, clip.Tracks)
		_crouchIdleProceduralChar = char
	end
	local joints = _crouchIdleProceduralJoints
	_crouchIdleProceduralTime = 0
	KeyframePoseSampler.apply(joints, clip, 0)
	-- RenderStepped runs after the Animator, so the closed pose wins over the
	-- default Animate tracks without depending on a temporary clip ID.
	_crouchIdleProceduralConn = RunService.RenderStepped:Connect(function(dt: number)
		if
			not _crouchPoseApplied
			or _crouchTracksChar ~= char
			or char.Parent == nil
			or _crouchIdleProceduralClip ~= clip
		then
			stopProceduralCrouchIdle()
			return
		end
		if not Workspace:GetAttribute("Paused") then
			_crouchIdleProceduralTime = (_crouchIdleProceduralTime + math.clamp(dt, 0, 0.1))
				% clip.Length
		end
		KeyframePoseSampler.apply(joints, clip, _crouchIdleProceduralTime)
	end)
end

local function stopCrouchIdleLoop()
	stopProceduralCrouchIdle()
	if _crouchIdleFadeConn ~= nil then
		_crouchIdleFadeConn:Disconnect()
		_crouchIdleFadeConn = nil
	end
	for _, track in ipairs(_crouchIdleTracks) do
		if track.IsPlaying then
			track:Stop(0.12)
		end
	end
	_crouchIdleCurrent = 1
end

local function disposeCrouchIdleTracks()
	for _, track in ipairs(_crouchIdleTracks) do
		track:Stop()
		track:Destroy()
	end
	table.clear(_crouchIdleTracks)
end

local function stopCrouchTracks()
	if _crouchMoveConn ~= nil then
		_crouchMoveConn:Disconnect()
		_crouchMoveConn = nil
	end
	stopCrouchIdleLoop()
	if _crouchWalkTrack ~= nil and _crouchWalkTrack.IsPlaying then
		_crouchWalkTrack:Stop(0.15)
	end
end

local function startCrouchIdleLoop()
	if _crouchIdleProceduralClip ~= nil then
		if _crouchPoseApplied then
			startProceduralCrouchIdle()
		end
		return
	end
	if #_crouchIdleTracks < 2 or _crouchIdleFadeConn ~= nil then
		return
	end
	local fade = 0.24
	_crouchIdleCurrent = 1
	local first = _crouchIdleTracks[1]
	first:Play(0.12, 1, 1)
	first.TimePosition = 0
	_crouchIdleFadeConn = RunService.Heartbeat:Connect(function()
		if not _crouchPoseApplied then
			return
		end
		local active = _crouchIdleTracks[_crouchIdleCurrent]
		local other = _crouchIdleTracks[if _crouchIdleCurrent == 1 then 2 else 1]
		if active == nil or other == nil or not active.IsPlaying then
			return
		end
		local length = active.Length
		if length <= 0.1 then
			length = 1.967
		end
		if active.TimePosition >= math.max(0.1, length - fade) and not other.IsPlaying then
			other:Play(fade, 1, 1)
			other.TimePosition = 0
			active:AdjustWeight(0, fade)
			local leaving = active
			_crouchIdleCurrent = if _crouchIdleCurrent == 1 then 2 else 1
			task.delay(fade + 0.02, function()
				if leaving.IsPlaying and leaving ~= _crouchIdleTracks[_crouchIdleCurrent] then
					leaving:Stop(0)
				end
			end)
		end
	end)
end

local function closeCrouchIdleCycle(kfs: KeyframeSequence)
	local frames = kfs:GetKeyframes()
	table.sort(frames, function(a, b)
		return a.Time < b.Time
	end)
	local length = 0
	local tracks: { [string]: { { Time: number, CF: CFrame, Pose: Pose } } } = {}
	for _, kf in ipairs(frames) do
		if kf.Time > length then
			length = kf.Time
		end
		for _, desc in ipairs(kf:GetDescendants()) do
			if desc:IsA("Pose") and desc.Name ~= "HumanoidRootPart" then
				local track = tracks[desc.Name]
				if track == nil then
					track = {}
					tracks[desc.Name] = track
				end
				table.insert(track, { Time = kf.Time, CF = desc.CFrame, Pose = desc })
			end
		end
	end
	for _, keys in pairs(tracks) do
		local n = #keys
		if n < 5 then
			continue
		end
		local first, last = keys[1], keys[n]
		local _, angle = first.CF:ToObjectSpace(last.CF):ToAxisAngle()
		local edge = (first.CF.Position - last.CF.Position).Magnitude
		local _, before = keys[n - 1].CF:ToObjectSpace(last.CF):ToAxisAngle()
		local _, after = first.CF:ToObjectSpace(keys[2].CF):ToAxisAngle()
		if math.max(angle, before, after) < math.rad(3) and edge < 0.005 then
			last.CF = first.CF
			last.Pose.CFrame = first.CF
			continue
		end
		local lo, hi = n - 1, 2
		while lo > 2 and keys[lo].Time > length - 0.12 do
			lo -= 1
		end
		while hi < lo and keys[hi].Time < 0.12 do
			hi += 1
		end
		local a, b = keys[lo], keys[hi]
		local span = math.max(length - a.Time + b.Time, 0.001)
		for i, key in keys do
			if i > lo or i < hi then
				local t = if i > lo then key.Time else key.Time + length
				key.CF = a.CF:Lerp(b.CF, math.clamp((t - a.Time) / span, 0, 1))
			end
			key.Pose.CFrame = key.CF
		end
	end
end

local function loadCrouchIdleTracks(animator: Animator, animationId: string): { AnimationTrack }
	local anim = Instance.new("Animation")
	anim.AnimationId = animationId
	local tracks = {}
	for _ = 1, 2 do
		local ok, tr = pcall(function()
			return animator:LoadAnimation(anim)
		end)
		if ok and tr ~= nil then
			tr.Looped = false
			tr.Priority = Enum.AnimationPriority.Action2
			table.insert(tracks, tr)
		end
	end
	anim:Destroy()
	return tracks
end

local function applyClosedCrouchIdle(char: Model, animator: Animator)
	if
		_crouchIdleClosedId == nil
		or not _crouchPoseApplied
		or _crouchTracksChar ~= char
		or animator.Parent == nil
	then
		return
	end
	local tracks = loadCrouchIdleTracks(animator, _crouchIdleClosedId)
	if #tracks < 2 then
		for _, tr in ipairs(tracks) do
			tr:Destroy()
		end
		return
	end
	local walking = _crouchWalkTrack ~= nil and _crouchWalkTrack.IsPlaying
	stopCrouchIdleLoop()
	disposeCrouchIdleTracks()
	for _, tr in ipairs(tracks) do
		table.insert(_crouchIdleTracks, tr)
	end
	if not walking then
		startCrouchIdleLoop()
	end
end

local function applyProceduralCrouchIdle(char: Model, clip: KeyframePoseSampler.Clip)
	if not _crouchPoseApplied or _crouchTracksChar ~= char or char.Parent == nil then
		return
	end
	_crouchIdleProceduralClip = clip
	local walking = _crouchWalkTrack ~= nil and _crouchWalkTrack.IsPlaying
	stopCrouchIdleLoop()
	disposeCrouchIdleTracks()
	if not walking then
		startProceduralCrouchIdle()
	end
end

local function ensureCrouchTracks(char: Model, hum: Humanoid)
	if
		_crouchTracksChar == char
		and (#_crouchIdleTracks > 0 or _crouchWalkTrack ~= nil or _crouchIdleProceduralClip ~= nil)
	then
		return
	end
	stopCrouchTracks()
	_crouchTracksChar = char
	disposeCrouchIdleTracks()
	if _crouchWalkTrack ~= nil then
		_crouchWalkTrack:Destroy()
		_crouchWalkTrack = nil
	end

	local animator = hum:FindFirstChildOfClass("Animator")
	if animator == nil then
		animator = Instance.new("Animator")
		animator.Parent = hum
	end

	local folder = ReplicatedStorage:FindFirstChild("ArchivePlayerAnimations")
	if folder == nil then
		return
	end

	local idleAnim = folder:FindFirstChild("CrouchIdle")
	if idleAnim ~= nil and idleAnim:IsA("Animation") and idleAnim.AnimationId ~= "" then
		if _crouchIdleClosedId ~= nil then
			for _, tr in ipairs(loadCrouchIdleTracks(animator :: Animator, _crouchIdleClosedId)) do
				table.insert(_crouchIdleTracks, tr)
			end
		elseif _crouchIdleProceduralClip == nil then
			for _ = 1, 2 do
				local ok, tr = pcall(function()
					return (animator :: Animator):LoadAnimation(idleAnim)
				end)
				if ok and tr ~= nil then
					tr.Looped = false
					tr.Priority = Enum.AnimationPriority.Action2
					table.insert(_crouchIdleTracks, tr)
				end
			end
			local source = idleAnim.AnimationId
			if not _crouchIdleClosePending and _crouchIdleClosedSource ~= source then
				_crouchIdleClosePending = true
				local trackChar = char
				local trackAnimator = animator :: Animator
				task.spawn(function()
					local okClip, kfs = pcall(function()
						return KeyframeSequenceProvider:GetKeyframeSequenceAsync(source)
					end)
					local clipId: string? = nil
					local clip: KeyframePoseSampler.Clip? = nil
					if okClip and kfs ~= nil then
						local okReg, id = pcall(function()
							closeCrouchIdleCycle(kfs)
							return AnimationClipProvider:RegisterAnimationClip(kfs)
						end)
						if okReg and type(id) == "string" then
							clipId = id
						else
							-- RegisterAnimationClip is Studio-only. In a live game
							-- sample the closed KeyframeSequence on the R15 rig.
							local okParse, parsed = pcall(KeyframePoseSampler.parse, kfs)
							if okParse and parsed ~= nil and next(parsed.Tracks) ~= nil then
								KeyframePoseSampler.closeCycle(parsed)
								clip = parsed
							end
						end
					end
					_crouchIdleClosePending = false
					if clipId ~= nil then
						_crouchIdleClosedId = clipId
						if _crouchTracksChar == trackChar and trackAnimator.Parent ~= nil then
							applyClosedCrouchIdle(trackChar, trackAnimator)
						end
						_crouchIdleClosedSource = source
					elseif clip ~= nil then
						_crouchIdleProceduralClip = clip
						if _crouchTracksChar == trackChar and trackAnimator.Parent ~= nil then
							applyProceduralCrouchIdle(trackChar, clip)
						end
						_crouchIdleClosedSource = source
					end
				end)
			end
		end
	end

	local walkAnim = folder:FindFirstChild("CrouchWalk")
	if walkAnim ~= nil and walkAnim:IsA("Animation") and walkAnim.AnimationId ~= "" then
		local ok, tr = pcall(function()
			return (animator :: Animator):LoadAnimation(walkAnim)
		end)
		if ok and tr ~= nil then
			tr.Looped = true
			tr.Priority = Enum.AnimationPriority.Action2
			_crouchWalkTrack = tr
		end
	end
end

local function syncCrouchTrackMotion(speed: number)
	if not _crouchPoseApplied then
		return
	end
	local moving = speed > 0.6
	if moving then
		stopCrouchIdleLoop()
		if _crouchWalkTrack ~= nil and not _crouchWalkTrack.IsPlaying then
			_crouchWalkTrack:Play(0.12)
		end
	else
		if _crouchWalkTrack ~= nil and _crouchWalkTrack.IsPlaying then
			_crouchWalkTrack:Stop(0.12)
		end
		if _crouchIdleProceduralClip ~= nil or #_crouchIdleTracks >= 2 then
			startCrouchIdleLoop()
		elseif #_crouchIdleTracks == 1 and not _crouchIdleTracks[1].IsPlaying then
			_crouchIdleTracks[1]:Play(0.12)
		end
	end
end

local function setCrouchCameraOffset(hum: Humanoid, target: Vector3)
	_crouchCameraTarget = target
	if _crouchCameraConn ~= nil then
		return
	end
	_crouchCameraConn = RunService.Heartbeat:Connect(function(dt: number)
		if not hum.Parent or not _crouchCameraTarget then
			if _crouchCameraConn ~= nil then
				_crouchCameraConn:Disconnect()
				_crouchCameraConn = nil
			end
			return
		end
		local current = hum.CameraOffset
		local goal = _crouchCameraTarget
		local alpha = 1 - math.exp(-math.clamp(dt, 0, 0.1) * 9)
		local nextOffset = current:Lerp(goal, alpha)
		if (nextOffset - goal).Magnitude < 0.015 then
			nextOffset = goal
			if _crouchCameraConn ~= nil then
				_crouchCameraConn:Disconnect()
				_crouchCameraConn = nil
			end
		end
		hum.CameraOffset = nextOffset
	end)
end

local function applyCrouchPose(crouching: boolean)
	local char = Players.LocalPlayer.Character
	local hum = if char ~= nil then char:FindFirstChildOfClass("Humanoid") else nil
	if hum ~= nil then
		setCrouchCameraOffset(hum, if crouching then Vector3.new(0, -1.4, 0) else Vector3.zero)
	end

	if not crouching then
		if _crouchPoseApplied then
			_crouchPoseApplied = false
			stopCrouchTracks()
			restoreOriginalC0()
		end
		return
	end

	if char == nil or hum == nil then
		return
	end

	if _crouchPoseApplied then
		return
	end
	_crouchPoseApplied = true

	if hum.RigType == Enum.HumanoidRigType.R15 then
		ensureCrouchTracks(char, hum)
		if #_crouchIdleTracks > 0 or _crouchWalkTrack ~= nil then
			local root = char:FindFirstChild("HumanoidRootPart")
			local curSpeed = if root ~= nil and root:IsA("BasePart")
				then Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z).Magnitude
				else 0
			syncCrouchTrackMotion(curSpeed)
			if _crouchMoveConn ~= nil then
				_crouchMoveConn:Disconnect()
			end
			_crouchMoveConn = hum.Running:Connect(function(speed: number)
				syncCrouchTrackMotion(speed)
			end)
			return
		end
	end

	-- Фолбэк для классического R6
	local offsets: { [string]: CFrame } = {
		RootJoint = CFrame.new(0, -1.2, 0) * CFrame.Angles(math.rad(-22), 0, 0),
		["Left Hip"] = CFrame.new(0, 0.9, -0.5) * CFrame.Angles(math.rad(55), 0, 0),
		["Right Hip"] = CFrame.new(0, 0.9, -0.5) * CFrame.Angles(math.rad(55), 0, 0),
		Neck = CFrame.Angles(math.rad(18), 0, 0),
	}
	for _, desc in ipairs(char:GetDescendants()) do
		if desc:IsA("Motor6D") then
			local delta = offsets[desc.Name]
			if delta ~= nil then
				if _origC0[desc] == nil then
					_origC0[desc] = desc.C0
				end
				desc.C0 = delta * _origC0[desc]
			end
		end
	end
end

local function toggleCrouchLocal()
	if not _isActive or _isHiding or _isDead then
		return
	end
	local now = os.clock()
	if now - _lastCrouchToggleAt < 0.18 then
		return
	end
	_lastCrouchToggleAt = now
	sendAction({ Kind = "ToggleCrouch" })
end

local function getSpectateTargets(): { { Name: string, Humanoid: Humanoid } }
	local targets: { { Name: string, Humanoid: Humanoid } } = {}
	for _, uid in ipairs(_aliveUserIds) do
		local p = Players:GetPlayerByUserId(uid)
		if p ~= nil and p.Character ~= nil then
			local hum = p.Character:FindFirstChildOfClass("Humanoid")
			if hum ~= nil then
				table.insert(targets, { Name = p.DisplayName, Humanoid = hum })
			end
		end
	end
	if #targets == 0 and _hasAllyBot then
		local props = Workspace:FindFirstChild("ActiveMinigameProps")
		local bot = if props ~= nil then props:FindFirstChild("ArchiveAllyBot") else nil
		local bHum = if bot ~= nil then bot:FindFirstChildOfClass("Humanoid") else nil
		if bHum ~= nil then
			table.insert(targets, { Name = "Напарник (Бот)", Humanoid = bHum })
		end
	end
	return targets
end

local function updateSpectatorCamera()
	local cam = Workspace.CurrentCamera
	if cam == nil then
		return
	end
	if _isDead and _isActive and os.clock() < _spectateReadyAt then
		-- Let FinisherCamera finish uninterrupted underneath «УВОЛЕН».
		return
	end
	local targets = if _isDead and _isActive then getSpectateTargets() else {}
	if #targets == 0 then
		if cam.CameraType == Enum.CameraType.Custom then
			local localChar = Players.LocalPlayer.Character
			local localHum = if localChar ~= nil
				then localChar:FindFirstChildOfClass("Humanoid")
				else nil
			if localHum ~= nil and cam.CameraSubject ~= localHum then
				cam.CameraSubject = localHum
			end
		end
		return
	end

	if _spectateIndex > #targets or _spectateIndex < 1 then
		_spectateIndex = 1
	end
	local chosen = targets[_spectateIndex]
	if _spectateLabel ~= nil then
		_spectateLabel.Text =
			string.format("ВЫ ПОГИБЛИ • НАБЛЮДЕНИЕ: %s", chosen.Name)
	end
	if cam.CameraType == Enum.CameraType.Custom and cam.CameraSubject ~= chosen.Humanoid then
		cam.CameraSubject = chosen.Humanoid
	end
end

local function showNotice(_text: string, _isAlert: boolean)
	-- Hints are voiced by Dezhurny; keep HUD free of floating text banners.
	if _noticeLabel ~= nil then
		_noticeLabel.Visible = false
	end
end

local function refreshKeypadDisplay()
	if _keypadDisplay ~= nil then
		local chars: { string } = {}
		for i = 1, 4 do
			local ch = string.sub(_enteredCode, i, i)
			table.insert(chars, if ch ~= "" then ch else "_")
		end
		_keypadDisplay.Text = table.concat(chars, "  ")
	end
	if _keypadHint ~= nil then
		if _radioHintCode ~= nil and _radioHintCode ~= "" then
			_keypadHint.Text = "Код из Архива: " .. _radioHintCode
		else
			_keypadHint.Text = "Собери 4 цифры в Архиве"
		end
	end
end

local function setKeypadOpen(open: boolean)
	if _keypadModal == nil then
		return
	end
	_keypadModal.Visible = open
	if open then
		if _keypadLayout ~= nil then
			_keypadLayout()
		end
		_enteredCode = ""
		if _keypadError ~= nil then
			_keypadError.Text = ""
		end
		refreshKeypadDisplay()
	end
end

local function bindCrouchKey(shouldBind: boolean)
	if shouldBind == _crouchBound then
		return
	end
	_crouchBound = shouldBind
	if shouldBind then
		ContextActionService:BindAction(CROUCH_ACTION, function(_name, inputState)
			if inputState == Enum.UserInputState.Begin and _isActive and not _isHiding then
				toggleCrouchLocal()
				return Enum.ContextActionResult.Sink
			end
			return Enum.ContextActionResult.Pass
		end, false, Enum.KeyCode.C, Enum.KeyCode.LeftShift, Enum.KeyCode.LeftControl)
	else
		ContextActionService:UnbindAction(CROUCH_ACTION)
	end
end

local function buildGui(playerGui: PlayerGui)
	local existing = playerGui:FindFirstChild("ArchiveMinigameUI")
	if existing ~= nil then
		existing:Destroy()
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "ArchiveMinigameUI"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 15
	gui.Parent = playerGui
	_trove:Add(gui)
	_gui = gui

	-- Компактная панель шифра и скрытности слева сверху
	local panel = Instance.new("Frame")
	panel.Name = "ArchivePanel"
	panel.Visible = false
	panel.Position = UDim2.fromScale(0.015, 0.21)
	panel.Size = UDim2.fromScale(0.27, 0.24)
	panel.BackgroundColor3 = PALETTE.Glass
	panel.BackgroundTransparency = 0.12
	panel.BorderSizePixel = 0
	panel.Parent = gui
	addCorner(panel, 3)
	addStroke(panel, PALETTE.Etch, 1)
	_panel = panel

	local header = Instance.new("TextLabel")
	header.Name = "HeaderLabel"
	header.Position = UDim2.fromScale(0.04, 0.05)
	header.Size = UDim2.fromScale(0.92, 0.21)
	header.BackgroundColor3 = PALETTE.GlassRaised
	header.Font = Enum.Font.Code
	header.TextScaled = true
	header.TextColor3 = Color3.fromRGB(110, 224, 152)
	header.Text = "АРХИВ 66 • ШИФР"
	header.Parent = panel
	addCorner(header, 3)
	addStroke(header, PALETTE.Etch, 1)
	addTextConstraint(header, 10, 17)

	local slotsRow = Instance.new("Frame")
	slotsRow.Name = "SlotsRow"
	slotsRow.Position = UDim2.fromScale(0.04, 0.30)
	slotsRow.Size = UDim2.fromScale(0.92, 0.38)
	slotsRow.BackgroundTransparency = 1
	slotsRow.Parent = panel

	local grid = Instance.new("UIGridLayout")
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.HorizontalAlignment = Enum.HorizontalAlignment.Center
	grid.VerticalAlignment = Enum.VerticalAlignment.Center
	grid.CellSize = UDim2.fromScale(0.22, 0.90)
	grid.CellPadding = UDim2.fromScale(0.03, 0)
	grid.Parent = slotsRow

	table.clear(_slotLabels)
	for i = 1, 4 do
		local slot = Instance.new("TextLabel")
		slot.Name = "Slot_" .. i
		slot.LayoutOrder = i
		slot.BackgroundColor3 = PALETTE.GlassRaised
		slot.Font = Enum.Font.Code
		slot.TextScaled = true
		slot.TextColor3 = PALETTE.CreamText
		slot.Text = "?"
		slot.Parent = slotsRow
		addCorner(slot, 3)
		addStroke(slot, PALETTE.Etch, 1)
		addTextConstraint(slot, 12, 22)
		table.insert(_slotLabels, slot)
	end

	local statusLbl = Instance.new("TextLabel")
	statusLbl.Name = "StatusLabel"
	statusLbl.Visible = false
	statusLbl.Position = UDim2.fromScale(0.04, 0.72)
	statusLbl.Size = UDim2.fromScale(0.92, 0.22)
	statusLbl.BackgroundColor3 = PALETTE.Amber
	statusLbl.Font = Enum.Font.GothamBold
	statusLbl.TextScaled = true
	statusLbl.TextColor3 = PALETTE.CreamText
	statusLbl.Text = "ШУМНО • ПРИСЯДЬ"
	statusLbl.Parent = panel
	addCorner(statusLbl, 6)
	addTextConstraint(statusLbl, 9, 15)
	_statusLabel = statusLbl

	-- Крупная сенсорная кнопка приседания справа выше кнопки прыжка (>= 52px)
	local crouchBtn = Instance.new("TextButton")
	crouchBtn.Name = "CrouchButton"
	crouchBtn.Visible = false
	crouchBtn.ZIndex = 30
	crouchBtn.Position = UDim2.fromScale(0.79, 0.44)
	crouchBtn.Size = UDim2.fromScale(0.18, 0.12)
	crouchBtn.BackgroundColor3 = PALETTE.Glass
	crouchBtn.BackgroundTransparency = 0.08
	crouchBtn.Font = Enum.Font.GothamBold
	crouchBtn.TextScaled = true
	crouchBtn.TextColor3 = PALETTE.CreamText
	crouchBtn.Text = "ПРИСЕСТЬ (ТИХО)"
	crouchBtn.Parent = gui
	addCorner(crouchBtn, 8)
	addStroke(crouchBtn, PALETTE.PineGreen, 1.8)
	addTextConstraint(crouchBtn, 10, 17)
	local crouchMin = Instance.new("UISizeConstraint")
	crouchMin.MinSize = Vector2.new(124, 52)
	crouchMin.Parent = crouchBtn
	_crouchBtn = crouchBtn

	_trove:Connect(crouchBtn.Activated, function()
		toggleCrouchLocal()
	end)

	-- Баннер акустического импульса «Прислушивание» сверху по центру
	local listenLbl = Instance.new("TextLabel")
	listenLbl.Name = "ListenBanner"
	listenLbl.Visible = false
	listenLbl.AnchorPoint = Vector2.new(0.5, 0)
	listenLbl.Position = UDim2.fromScale(0.5, 0.11)
	listenLbl.Size = UDim2.fromScale(0.52, 0.06)
	listenLbl.BackgroundColor3 = PALETTE.RedDark
	listenLbl.BackgroundTransparency = 0.06
	listenLbl.Font = Enum.Font.GothamBold
	listenLbl.TextScaled = true
	listenLbl.TextColor3 = PALETTE.CreamText
	listenLbl.Text =
		"АРХИВАРИУС ПРИСЛУШИВАЕТСЯ • ЗАМРИ ИЛИ ПРИСЯДЬ!"
	listenLbl.ZIndex = 35
	listenLbl.Parent = gui
	addCorner(listenLbl, 6)
	addStroke(listenLbl, PALETTE.Amber, 2)
	addTextConstraint(listenLbl, 11, 18)
	_listenBanner = listenLbl

	-- Кнопка выхода из шкафа (>= 52px)
	local exitLockerBtn = Instance.new("TextButton")
	exitLockerBtn.Name = "ExitLockerButton"
	exitLockerBtn.Visible = false
	exitLockerBtn.AnchorPoint = Vector2.new(0.5, 1)
	exitLockerBtn.Position = UDim2.fromScale(0.5, 0.84)
	exitLockerBtn.Size = UDim2.fromScale(0.28, 0.10)
	exitLockerBtn.BackgroundColor3 = PALETTE.Glass
	exitLockerBtn.BackgroundTransparency = 0.06
	exitLockerBtn.Font = Enum.Font.GothamBold
	exitLockerBtn.TextScaled = true
	exitLockerBtn.Modal = true
	exitLockerBtn.TextColor3 = PALETTE.CreamText
	exitLockerBtn.Text = "ВЫЙТИ ИЗ ШКАФА"
	exitLockerBtn.Parent = gui
	addCorner(exitLockerBtn, 8)
	addStroke(exitLockerBtn, PALETTE.IceBlue, 2)
	addTextConstraint(exitLockerBtn, 11, 20)
	local exitMin = Instance.new("UISizeConstraint")
	exitMin.MinSize = Vector2.new(170, 52)
	exitMin.Parent = exitLockerBtn
	_exitLockerBtn = exitLockerBtn

	_trove:Connect(exitLockerBtn.Activated, function()
		if _isActive and _isHiding then
			sendAction({ Kind = "ExitLocker" })
		end
	end)

	-- Панель наблюдателя для погибших игроков
	local specBar = Instance.new("Frame")
	specBar.Name = "SpectateBar"
	specBar.Visible = false
	specBar.AnchorPoint = Vector2.new(0.5, 1)
	specBar.Position = UDim2.fromScale(0.5, 0.86)
	specBar.Size = UDim2.fromScale(0.56, 0.085)
	specBar.BackgroundColor3 = PALETTE.DarkWood
	specBar.BorderSizePixel = 0
	specBar.Parent = gui
	addCorner(specBar, 10)
	addStroke(specBar, PALETTE.SovietRed, 2)
	_spectateBar = specBar

	local specLbl = Instance.new("TextLabel")
	specLbl.Name = "SpectateLabel"
	specLbl.Position = UDim2.fromScale(0.03, 0.1)
	specLbl.Size = UDim2.fromScale(0.66, 0.8)
	specLbl.BackgroundTransparency = 1
	specLbl.Font = Enum.Font.GothamBold
	specLbl.TextScaled = true
	specLbl.TextColor3 = PALETTE.CreamText
	specLbl.TextXAlignment = Enum.TextXAlignment.Left
	specLbl.Text = "ВЫ ПОГИБЛИ • НАБЛЮДЕНИЕ"
	specLbl.Parent = specBar
	addTextConstraint(specLbl, 9, 17)
	_spectateLabel = specLbl

	local nextBtn = Instance.new("TextButton")
	nextBtn.Name = "NextTargetButton"
	nextBtn.Position = UDim2.fromScale(0.71, 0.12)
	nextBtn.Size = UDim2.fromScale(0.26, 0.76)
	nextBtn.BackgroundColor3 = PALETTE.IceBlue
	nextBtn.Font = Enum.Font.GothamBold
	nextBtn.TextScaled = true
	nextBtn.TextColor3 = PALETTE.CreamText
	nextBtn.Text = "СЛЕД. ИГРОК"
	nextBtn.Parent = specBar
	addCorner(nextBtn, 8)
	addTextConstraint(nextBtn, 9, 15)

	_trove:Connect(nextBtn.Activated, function()
		local targets = getSpectateTargets()
		if _isDead and #targets > 0 then
			_spectateIndex = (_spectateIndex % #targets) + 1
			updateSpectatorCamera()
		end
	end)

	-- Модальное окно кодового телепорта к 4-й игре (Радиовышка).
	-- Отдельный ScreenGui с высоким DisplayOrder, чтобы окно было поверх HUD,
	-- но не перекрывало правую нижнюю зону с сенсорной кнопкой «Свет».
	local keypadGui = Instance.new("ScreenGui")
	keypadGui.Name = "ArchiveKeypadUI"
	keypadGui.ResetOnSpawn = false
	keypadGui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	keypadGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	keypadGui.DisplayOrder = 45
	keypadGui.Parent = playerGui
	_trove:Add(keypadGui)

	local modal = Instance.new("Frame")
	modal.Name = "KeypadModal"
	modal.Visible = false
	modal.AnchorPoint = Vector2.new(0, 0.5)
	modal.Position = UDim2.fromScale(0.02, 0.5)
	modal.Size = UDim2.fromScale(0.62, 0.76)
	modal.BackgroundColor3 = PALETTE.DarkWood
	modal.BorderSizePixel = 0
	modal.Parent = keypadGui
	addCorner(modal, 12)
	addStroke(modal, PALETTE.Paper, 2.5)
	local modalSize = Instance.new("UISizeConstraint")
	modalSize.MinSize = Vector2.new(340, 196)
	modalSize.MaxSize = Vector2.new(620, 236)
	modalSize.Parent = modal
	_keypadModal = modal

	-- Левая колонка: заголовок, код, подсказка, ошибка и крупный крестик
	local infoColumn = Instance.new("Frame")
	infoColumn.Name = "InfoColumn"
	infoColumn.BackgroundTransparency = 1
	infoColumn.BorderSizePixel = 0
	infoColumn.Parent = modal

	local kpTitle = Instance.new("TextLabel")
	kpTitle.Name = "TitleLabel"
	kpTitle.BackgroundTransparency = 1
	kpTitle.Font = Enum.Font.GothamBold
	kpTitle.TextScaled = true
	kpTitle.TextColor3 = PALETTE.CreamText
	kpTitle.TextXAlignment = Enum.TextXAlignment.Left
	kpTitle.TextYAlignment = Enum.TextYAlignment.Top
	kpTitle.Text = "КОД РАДИОВЫШКИ"
	kpTitle.Parent = infoColumn
	addTextConstraint(kpTitle, 12, 20)

	local display = Instance.new("TextLabel")
	display.Name = "CodeDisplay"
	display.BackgroundColor3 = Color3.fromRGB(22, 30, 24)
	display.Font = Enum.Font.Code
	display.TextScaled = true
	display.TextColor3 = Color3.fromRGB(130, 240, 155)
	display.Text = "_  _  _  _"
	display.Parent = infoColumn
	addCorner(display, 8)
	addStroke(display, Color3.fromRGB(80, 140, 95), 1.5)
	addTextConstraint(display, 14, 26)
	_keypadDisplay = display

	local hint = Instance.new("TextLabel")
	hint.Name = "HintLabel"
	hint.BackgroundTransparency = 1
	hint.Font = Enum.Font.Code
	hint.TextScaled = true
	hint.TextColor3 = PALETTE.Paper
	hint.TextXAlignment = Enum.TextXAlignment.Left
	hint.Text = "Найдено: ? ? ? ?"
	hint.Parent = infoColumn
	addTextConstraint(hint, 10, 15)
	_keypadHint = hint

	local errLbl = Instance.new("TextLabel")
	errLbl.Name = "ErrorLabel"
	errLbl.BackgroundTransparency = 1
	errLbl.Font = Enum.Font.GothamBold
	errLbl.TextScaled = true
	errLbl.TextColor3 = Color3.fromRGB(255, 110, 100)
	errLbl.TextXAlignment = Enum.TextXAlignment.Left
	errLbl.TextWrapped = true
	errLbl.Text = ""
	errLbl.Parent = infoColumn
	addTextConstraint(errLbl, 9, 14)
	_keypadError = errLbl

	-- Крупный крестик живёт отдельно от сетки клавиш
	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "CloseButton"
	closeBtn.AnchorPoint = Vector2.new(1, 1)
	closeBtn.BackgroundColor3 = PALETTE.SovietRed
	closeBtn.Font = Enum.Font.GothamBold
	closeBtn.TextScaled = true
	closeBtn.Modal = true
	closeBtn.TextColor3 = PALETTE.CreamText
	closeBtn.Text = "X"
	closeBtn.Parent = infoColumn
	addCorner(closeBtn, 8)
	addStroke(closeBtn, PALETTE.Paper, 2)
	addTextConstraint(closeBtn, 16, 26)
	_trove:Connect(closeBtn.Activated, function()
		setKeypadOpen(false)
	end)

	-- Правая колонка: сетка 3x4
	local padColumn = Instance.new("Frame")
	padColumn.Name = "PadColumn"
	padColumn.BackgroundTransparency = 1
	padColumn.BorderSizePixel = 0
	padColumn.Parent = modal

	local padGrid = Instance.new("UIGridLayout")
	padGrid.SortOrder = Enum.SortOrder.LayoutOrder
	padGrid.HorizontalAlignment = Enum.HorizontalAlignment.Center
	padGrid.VerticalAlignment = Enum.VerticalAlignment.Center
	padGrid.CellSize = UDim2.fromOffset(72, 42)
	padGrid.CellPadding = UDim2.fromOffset(6, 6)
	padGrid.Parent = padColumn

	local keys = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "СБР", "0", "ОК" }
	for idx, keyLabel in ipairs(keys) do
		local btn = Instance.new("TextButton")
		btn.Name = "Key_" .. keyLabel
		btn.LayoutOrder = idx
		btn.Font = Enum.Font.GothamBold
		btn.TextScaled = true
		btn.Modal = true
		btn.TextColor3 = PALETTE.CreamText
		btn.Text = keyLabel
		if keyLabel == "СБР" then
			btn.BackgroundColor3 = PALETTE.SovietRed
		elseif keyLabel == "ОК" then
			btn.BackgroundColor3 = PALETTE.PineGreen
		else
			btn.BackgroundColor3 = Color3.fromRGB(78, 64, 52)
		end
		btn.Parent = padColumn
		addCorner(btn, 8)
		addStroke(btn, PALETTE.DarkWood, 1.5)
		addTextConstraint(btn, 12, 22)

		_trove:Connect(btn.Activated, function()
			if keyLabel == "СБР" then
				_enteredCode = ""
				if _keypadError ~= nil then
					_keypadError.Text = ""
				end
				refreshKeypadDisplay()
			elseif keyLabel == "ОК" then
				if #_enteredCode == 4 then
					sendAction({ Kind = "SubmitRadioCode", Code = _enteredCode })
				elseif _keypadError ~= nil then
					_keypadError.Text = "Введите все 4 цифры!"
				end
			else
				if #_enteredCode < 4 then
					errLbl.Text = ""
					_enteredCode ..= keyLabel
					refreshKeypadDisplay()
				end
			end
		end)
	end

	-- Адаптивная раскладка: широкая (инфо слева, клавиши справа) на альбомном
	-- экране и вертикальная (инфо сверху, клавиши снизу) на узком/портретном.
	local function layoutKeypad()
		local cam = Workspace.CurrentCamera
		if cam == nil then
			return
		end
		local vw = cam.ViewportSize.X
		local vh = cam.ViewportSize.Y
		if vw <= 0 or vh <= 0 then
			return
		end

		local isWide = (vw / vh) >= 1.3
		local compact = isWide and vh < 550
		modal.AnchorPoint = if compact then Vector2.new(0, 0.5) else Vector2.new(0.5, 0.5)
		modal.Position = if compact then UDim2.fromScale(0.02, 0.5) else UDim2.fromScale(0.5, 0.5)
		modal.Size = if isWide then UDim2.fromScale(0.62, 0.76) else UDim2.fromScale(0.94, 0.9)
		modalSize.MinSize = if isWide then Vector2.new(340, 196) else Vector2.new(280, 380)
		modalSize.MaxSize = if isWide then Vector2.new(620, 236) else Vector2.new(460, 640)

		local abs = modal.AbsoluteSize
		local w = abs.X
		local h = abs.Y
		if w <= 1 or h <= 1 then
			return
		end

		local padding = 12
		local gap = 14
		local innerW = w - padding * 2
		local innerH = h - padding * 2

		if isWide then
			local infoW = math.floor((innerW - gap) * 0.42)
			infoColumn.AnchorPoint = Vector2.new(0, 0)
			infoColumn.Position = UDim2.fromOffset(padding, padding)
			infoColumn.Size = UDim2.fromOffset(infoW, innerH)
			padColumn.AnchorPoint = Vector2.new(0, 0)
			padColumn.Position = UDim2.fromOffset(padding + infoW + gap, padding)
			padColumn.Size = UDim2.fromOffset(innerW - infoW - gap, innerH)
		else
			local infoH = 150
			infoColumn.AnchorPoint = Vector2.new(0, 0)
			infoColumn.Position = UDim2.fromOffset(padding, padding)
			infoColumn.Size = UDim2.fromOffset(innerW, infoH)
			padColumn.AnchorPoint = Vector2.new(0, 0)
			padColumn.Position = UDim2.fromOffset(padding, padding + infoH + gap)
			padColumn.Size = UDim2.fromOffset(innerW, math.max(innerH - infoH - gap, 0))
		end

		local infoWidth = infoColumn.Size.X.Offset
		local infoHeight = infoColumn.Size.Y.Offset
		local closeW = 56
		local closeH = 46

		kpTitle.Position = UDim2.fromOffset(0, 0)
		kpTitle.Size = UDim2.fromOffset(infoWidth, 30)
		display.Position = UDim2.fromOffset(0, 36)
		display.Size = UDim2.fromOffset(infoWidth, 44)
		hint.Position = UDim2.fromOffset(0, 84)
		hint.Size = UDim2.fromOffset(infoWidth, 20)
		errLbl.Position = UDim2.fromOffset(0, 106)
		errLbl.Size = UDim2.fromOffset(math.max(infoWidth - closeW - 8, 40), infoHeight - 106)
		closeBtn.Position = UDim2.fromOffset(infoWidth, infoHeight)
		closeBtn.Size = UDim2.fromOffset(closeW, closeH)

		local padWidth = padColumn.Size.X.Offset
		local padHeight = padColumn.Size.Y.Offset
		local cellH = math.clamp(math.floor((padHeight - 18) / 4), 42, 52)
		local cellW = math.clamp(math.floor((padWidth - 12) / 3), 48, 100)
		padGrid.CellSize = UDim2.fromOffset(cellW, cellH)
	end

	_keypadLayout = layoutKeypad
	layoutKeypad()
	_trove:Connect(modal:GetPropertyChangedSignal("AbsoluteSize"), layoutKeypad)

	-- Нижний тост (не перекрывает ObjectiveCard сверху)
	local notice = Instance.new("TextLabel")
	notice.Name = "ArchiveNotice"
	notice.Visible = false
	notice.AnchorPoint = Vector2.new(0.5, 1)
	notice.Position = UDim2.fromScale(0.5, 0.95)
	notice.Size = UDim2.fromScale(0.52, 0.06)
	notice.BackgroundColor3 = PALETTE.Glass
	notice.BackgroundTransparency = 0.08
	notice.Font = Enum.Font.GothamBold
	notice.TextScaled = true
	notice.TextColor3 = PALETTE.CreamText
	notice.Text = ""
	notice.Parent = gui
	addCorner(notice, 6)
	_noticeStroke = addStroke(notice, PALETTE.PineGreen, 1.5)
	addTextConstraint(notice, 10, 18)
	_noticeLabel = notice
end

local function applyState(data: { [string]: any })
	local active = data.Active == true
	_isActive = active
	bindCrouchKey(active)

	if _panel ~= nil then
		_panel.Visible = active
	end

	if typeof(data.Notice) == "string" and data.Notice ~= "" then
		local alert = data.Result == "Defeat"
			or string.find(data.Notice, "ТРЕВОГА") ~= nil
			or string.find(data.Notice, "воздух") ~= nil
		showNotice(data.Notice, alert)
	end

	if typeof(data.RadioHintCode) == "string" then
		_radioHintCode = data.RadioHintCode
	elseif typeof(data.RadioTowerCode) == "string" then
		_radioHintCode = data.RadioTowerCode
	end

	if data.CloseKeypad == true then
		setKeypadOpen(false)
	elseif data.OpenRadioKeypad == true then
		setKeypadOpen(true)
	end

	if typeof(data.KeypadError) == "string" and _keypadError ~= nil then
		_keypadError.Text = data.KeypadError
		_enteredCode = ""
		refreshKeypadDisplay()
		AudioController.PlaySfx("ShopError")
	end

	if data.Result == "Victory" then
		AudioController.PlaySfx("Victory")
	elseif data.Result == "Defeat" then
		AudioController.PlaySfx("Defeat")
	end

	if not active then
		_isCrouching = false
		_isHiding = false
		_isDead = false
		_hasAllyBot = false
		table.clear(_aliveUserIds)
		applyCrouchPose(false)
		updateSpectatorCamera()
		if _crouchBtn ~= nil then
			_crouchBtn.Visible = false
		end
		if _exitLockerBtn ~= nil then
			_exitLockerBtn.Visible = false
		end
		if _spectateBar ~= nil then
			_spectateBar.Visible = false
		end
		if _listenBanner ~= nil then
			_listenBanner.Visible = false
		end
		return
	end

	local wasDead = _isDead
	_isCrouching = data.IsCrouching == true
	_isHiding = data.IsHiding == true
	_isDead = data.IsDead == true
	_hasAllyBot = data.HasAllyBot == true
	if typeof(data.AliveUserIds) == "table" then
		_aliveUserIds = data.AliveUserIds :: { number }
	end
	if _isDead and not wasDead then
		_spectateReadyAt = os.clock() + 1.4
		_spectateTimerSeq += 1
		local seq = _spectateTimerSeq
		task.delay(1.45, function()
			if _spectateTimerSeq == seq and _isDead and _isActive then
				updateSpectatorCamera()
				if _spectateBar ~= nil then
					_spectateBar.Visible = true
				end
			end
		end)
	elseif not _isDead then
		_spectateReadyAt = 0
		_spectateTimerSeq += 1
	end
	applyCrouchPose(_isCrouching and not _isHiding and not _isDead)
	updateSpectatorCamera()

	if _crouchBtn ~= nil then
		_crouchBtn.Visible = not _isHiding and not _isDead
		if _isCrouching then
			_crouchBtn.Text = "ВСТАТЬ"
			_crouchBtn.BackgroundColor3 = PALETTE.PineGreen
		else
			_crouchBtn.Text = "ПРИСЕСТЬ (ТИХО)"
			_crouchBtn.BackgroundColor3 = PALETTE.Glass
		end
	end

	if _listenBanner ~= nil then
		local listening = data.ListenPulse == true
			or Workspace:GetAttribute("ArchiveListenPulse") == true
		_listenBanner.Visible = listening and not _isDead
	end

	if _exitLockerBtn ~= nil then
		_exitLockerBtn.Visible = _isHiding and not _isDead
	end

	if _spectateBar ~= nil then
		_spectateBar.Visible = _isDead and os.clock() >= _spectateReadyAt
	end

	if typeof(data.FoundSlots) == "table" then
		local slots = data.FoundSlots :: { number }
		for i = 1, 4 do
			local val = slots[i] or -1
			_foundSlots[i] = val
			local lbl = _slotLabels[i]
			if lbl ~= nil then
				if val >= 0 then
					lbl.Text = tostring(val)
					lbl.BackgroundColor3 = PALETTE.PineGreen
				else
					lbl.Text = "?"
					lbl.BackgroundColor3 = PALETTE.GlassRaised
				end
			end
		end
		refreshKeypadDisplay()
	end

	if _statusLabel ~= nil then
		local monsterAlert = data.MonsterAlert == true
		local listening = data.ListenPulse == true
			or Workspace:GetAttribute("ArchiveListenPulse") == true
		local isDowned = Players.LocalPlayer:GetAttribute("IsDowned") == true
		local hideRem = if typeof(data.HideRemaining) == "number" then data.HideRemaining else 0
		if _isDead then
			_statusLabel.Text = "ПОГИБ • НАБЛЮДЕНИЕ"
			_statusLabel.BackgroundColor3 = PALETTE.SovietRed
		elseif isDowned then
			_statusLabel.Text = "ОБМОРОЖЕНИЕ • ЖДИ ПОМОЩИ"
			_statusLabel.BackgroundColor3 = PALETTE.SovietRed
		elseif _isHiding then
			_statusLabel.Text = string.format("В ШКАФУ • %dс", math.ceil(hideRem))
			_statusLabel.BackgroundColor3 = if hideRem <= 4
				then PALETTE.SovietRed
				else PALETTE.IceBlue
		elseif listening then
			_statusLabel.Text = "ПРИСЛУШИВАЕТСЯ • ЗАМРИ!"
			_statusLabel.BackgroundColor3 = PALETTE.SovietRed
		elseif monsterAlert then
			_statusLabel.Text = "МОНСТР УСЛЫШАЛ!"
			_statusLabel.BackgroundColor3 = PALETTE.SovietRed
		elseif _isCrouching then
			_statusLabel.Text = "ТИХО • ПРИСЕД"
			_statusLabel.BackgroundColor3 = PALETTE.PineGreen
		else
			_statusLabel.Text = "ШУМНО • ХОДЬБА"
			_statusLabel.BackgroundColor3 = PALETTE.AmberDark
		end
	end
end

function ArchiveMinigameController.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function ArchiveMinigameController.Start()
	local localPlayer = Players.LocalPlayer
	local playerGui = SafeWait.WaitForChildWarn(localPlayer, "PlayerGui")
	if playerGui == nil or not playerGui:IsA("PlayerGui") then
		return
	end

	buildGui(playerGui)

	-- A teammate can call a lift while this player is still at the keypad.
	_trove:Connect(Workspace:GetAttributeChangedSignal("ElevatorDestination"), function()
		if Workspace:GetAttribute("ElevatorDestination") then
			setKeypadOpen(false)
		end
	end)

	_trove:Connect(Workspace:GetAttributeChangedSignal("ArchiveListenPulse"), function()
		if _listenBanner ~= nil then
			_listenBanner.Visible = _isActive
				and not _isDead
				and Workspace:GetAttribute("ArchiveListenPulse") == true
		end
	end)

	local evt = RemoteNames.GetEvent(RemoteNames.Events.ArchiveStateChanged)
	if evt ~= nil then
		_trove:Connect(evt.OnClientEvent, function(payload: unknown)
			if typeof(payload) == "table" then
				applyState(payload :: { [string]: any })
			end
		end)
	end

	_trove:Add(function()
		bindCrouchKey(false)
		applyCrouchPose(false)
	end)
end

function ArchiveMinigameController.Destroy()
	stopCrouchTracks()
	if _crouchCameraConn ~= nil then
		_crouchCameraConn:Disconnect()
		_crouchCameraConn = nil
	end
	_trove:Clean()
	_keypadLayout = nil
	_keypadModal = nil
end

return ArchiveMinigameController
