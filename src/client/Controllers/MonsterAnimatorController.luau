--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")

local AudioConfig = require(ReplicatedStorage.Shared.Config.AudioConfig)
local CabinArchiveMotion = require(script.Parent.Parent.Util.CabinArchiveMotion)
local CoolantPose = require(script.Parent.Parent.Util.CoolantPose)

type BoneKey = {
	Time: number,
	CF: CFrame,
}

type ParsedClip = {
	Length: number,
	BoneTracks: { [string]: { BoneKey } },
	Steps: { number }?,
}

type RigEntry = {
	Model: Model,
	FolderName: string,
	Bones: { [string]: Bone },
	Conns: { RBXScriptConnection },
	LocoClip: string,
	LocoTime: number,
	LocoSpeed: number,
	ActionClip: string,
	ActionSeq: number,
	ActionLoop: boolean,
	ActionSpeed: number,
	ActionTime: number,
	ActionActive: boolean,
	BlendFrom: { [string]: CFrame }?,
	BlendTime: number,
	BlendDuration: number,
	LastPosition: Vector3?,
	StepSound: Sound?,
	LastStepTime: number,
	LastPose: { [string]: CFrame },
	Eel: typeof(CoolantPose.new())?,
	Victim: Model?,
	VictimJoints: { [string]: Motor6D | AnimationConstraint }?,
}

local MonsterAnimatorController = {}

local MAX_RENDER_DISTANCE = 220
local LOCO_BLEND_SECONDS = 0.16
local ACTION_FADE_IN_SECONDS = 0.08
local ACTION_FADE_OUT_SECONDS = 0.14

local ANIM_FOLDERS = {
	"MonsterAnimations",
	"CabinMonsterAnimations",
	"Linekeeper66Animations",
	"Archivist66Animations",
	"ArchiveMonsterAnimations",
	"Beacon66Animations",
	"CoolantEel66Animations",
	"BoilerStalker66Animations",
	"DezhurnyBoss66Animations",
	"FloorHammer66Animations",
	"WallBlade66Animations",
	"CeilingTurret66Animations",
	"SurgePylon66Animations",
}

local MIXAMO_FLIP_FOLDERS: { [string]: boolean } = {
	MonsterAnimations = true,
}

-- Переносы костей Root/таза в Linekeeper66Animations и Archivist66Animations разделены
-- на GetScale() модели под встроенный Animator; при прямой записи в Bone.Transform масштаб нужно вернуть.
local SCALE_POSITION_FOLDERS: { [string]: boolean } = {
	Linekeeper66Animations = true,
	Archivist66Animations = true,
	Beacon66Animations = true,
	CoolantEel66Animations = true,
	BoilerStalker66Animations = true,
}

-- Точная фазовая синхронизация одиночных one-shot шагов по циклу Walk/Run (0..1)
local STEP_SYNC: {
	[string]: {
		SfxKey: string,
		WalkPhases: { number },
		RunPhases: { number },
	},
} =
	{
		MonsterAnimations = {
			SfxKey = "StepWatcher",
			WalkPhases = { 0.12, 0.62 },
			RunPhases = { 0.10, 0.60 },
		},
		Linekeeper66Animations = {
			SfxKey = "StepHoofWood",
			WalkPhases = { 0.08, 0.58 },
			RunPhases = { 0.06, 0.56 },
		},
		Archivist66Animations = {
			SfxKey = "StepArchivist",
			WalkPhases = { 0.10, 0.60 },
			RunPhases = { 0.08, 0.58 },
		},
		BoilerStalker66Animations = {
			SfxKey = "StepBoiler",
			WalkPhases = { 0, 0.5 },
			RunPhases = { 0, 0.5 },
		},
		Beacon66Animations = {
			SfxKey = "StepBeacon",
			WalkPhases = { 0, 46 / 84 },
			RunPhases = { 0, 20 / 39 },
		},
	}

local ROOT_HIP_BONE = "mixamorig:Hips"
local FLIP_Y_180 = CFrame.Angles(0, math.pi, 0)

local _initialized = false
local _clipCache: { [string]: { [string]: ParsedClip } } = {}
local _nextFolderCheckAt: { [string]: number } = {}
local _rigs: { [Model]: RigEntry } = {}
local _watchConns: { RBXScriptConnection } = {}
local _renderConn: RBXScriptConnection? = nil

local function parseKeyframeSequence(kfs: KeyframeSequence, folder: string): ParsedClip
	local rawFrames = kfs:GetKeyframes()
	table.sort(rawFrames, function(a: Keyframe, b: Keyframe): boolean
		return a.Time < b.Time
	end)

	local length = 0
	local boneTracks: { [string]: { BoneKey } } = {}
	local steps = {}
	-- These two Studio imports have a +Z bind (Skull.Z=3.50, Head.Z=0.88).
	-- The server already turns the mesh. Change local basis, never turn the root twice.
	local rebase = folder == "BoilerStalker66Animations"

	for _, kf in ipairs(rawFrames) do
		local t = kf.Time
		if t > length then
			length = t
		end
		for _, marker in kf:GetMarkers() do
			if marker.Name == "LeftStep" or marker.Name == "RightStep" then
				table.insert(steps, t)
			end
		end
		for _, desc in ipairs(kf:GetDescendants()) do
			if desc:IsA("Pose") and desc.Weight > 0 and desc.Name ~= "HumanoidRootPart" then
				local track = boneTracks[desc.Name]
				if track == nil then
					track = {}
					boneTracks[desc.Name] = track
				end
				local cf = desc.CFrame
				if rebase then
					cf = FLIP_Y_180 * cf * FLIP_Y_180:Inverse()
				elseif MIXAMO_FLIP_FOLDERS[folder] and desc.Name == ROOT_HIP_BONE then
					cf = FLIP_Y_180 * cf
				end
				table.insert(track, {
					Time = t,
					CF = cf,
				})
			end
		end
	end

	for i, t in steps do
		steps[i] = t / math.max(length, 0.04)
	end
	return {
		Length = math.max(length, 0.04),
		BoneTracks = boneTracks,
		Steps = if #steps >= 2 then steps else nil,
	}
end

-- Legacy Mixamo cycles contain a duplicate end sample in a different pose.
-- Fit a short bridge through the two sides of the seam once, in clip time.
local function closeLegacyCycle(clip: ParsedClip)
	for _, keys in clip.BoneTracks do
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
			continue
		end
		local lo, hi = n - 1, 2
		while lo > 2 and keys[lo].Time > clip.Length - 0.12 do
			lo -= 1
		end
		while hi < lo and keys[hi].Time < 0.12 do
			hi += 1
		end
		local a, b = keys[lo], keys[hi]
		local span = clip.Length - a.Time + b.Time
		for i, key in keys do
			if i > lo or i < hi then
				local t = if i > lo then key.Time else key.Time + clip.Length
				key.CF = a.CF:Lerp(b.CF, math.clamp((t - a.Time) / span, 0, 1))
			end
		end
	end
end

local function synthesizeEelStun(swim: ParsedClip): ParsedClip
	local stun: ParsedClip = { Length = 2.0, BoneTracks = {} }
	for name in swim.BoneTracks do
		local track: { BoneKey } = {}
		for i = 0, 120 do
			local t = i / 60
			table.insert(track, { Time = t, CF = CoolantPose.stun(name, t) })
		end
		stun.BoneTracks[name] = track
	end
	return stun
end

local function ensureFolderLoaded(folderName: string): { [string]: ParsedClip }
	local cached = _clipCache[folderName]
	if cached ~= nil then
		return cached
	end

	local now = os.clock()
	local nextAt = _nextFolderCheckAt[folderName]
	if nextAt ~= nil and now < nextAt then
		return {}
	end

	local map: { [string]: ParsedClip } = {}
	local folder = ReplicatedStorage:FindFirstChild(folderName)
	if folder == nil then
		_nextFolderCheckAt[folderName] = now + 0.35
		return map
	end
	local expected = folder:GetAttribute("ExpectedInstances")
	if folderName == "Linekeeper66Animations" and expected == nil then
		_nextFolderCheckAt[folderName] = now + 0.35
		return map
	end
	if typeof(expected) == "number" and #folder:GetDescendants() < expected then
		_nextFolderCheckAt[folderName] = now + 0.35
		return map
	end
	for _, child in ipairs(folder:GetChildren()) do
		if child:IsA("KeyframeSequence") then
			local clip = parseKeyframeSequence(child, folderName)
			if
				(folderName == "MonsterAnimations" or folderName == "CabinMonsterAnimations")
				and (child.Name == "Walk" or child.Name == "Run")
			then
				closeLegacyCycle(clip)
			end
			map[child.Name] = clip
		end
	end
	if folderName == "Linekeeper66Animations" or folderName == "Archivist66Animations" then
		CabinArchiveMotion.prepare(folderName, map)
	elseif folderName == "CoolantEel66Animations" then
		if map.Swim ~= nil and map.Stunned == nil then
			map.Stunned = synthesizeEelStun(map.Swim)
		end
	end
	if next(map) == nil then
		_nextFolderCheckAt[folderName] = now + 0.35
		return map
	end
	_nextFolderCheckAt[folderName] = nil
	_clipCache[folderName] = map
	return map
end

local function sampleTrack(keys: { BoneKey }, timePos: number): CFrame
	local n = #keys
	if n == 0 then
		return CFrame.identity
	elseif n == 1 or timePos <= keys[1].Time then
		return keys[1].CF
	elseif timePos >= keys[n].Time then
		return keys[n].CF
	end

	-- Двоичный поиск интервала ключей по отсортированному времени
	local lo = 1
	local hi = n
	while hi - lo > 1 do
		local mid = math.floor((lo + hi) * 0.5)
		if keys[mid].Time <= timePos then
			lo = mid
		else
			hi = mid
		end
	end

	local a = keys[lo]
	local b = keys[hi]
	local span = b.Time - a.Time
	if span <= 0.0001 then
		return b.CF
	end
	local alpha = math.clamp((timePos - a.Time) / span, 0, 1)
	return a.CF:Lerp(b.CF, alpha)
end

-- RegisterAnimationClip is a preview API. Sample absolute poses after the
-- Animator, even when it cannot load a temporary ID. Never add a second
-- translation to the character or advance a local clock during a pause.
local victimParts = {
	Root = "LowerTorso",
	RootJoint = "LowerTorso",
	Waist = "UpperTorso",
	Neck = "Head",
	LeftShoulder = "LeftUpperArm",
	RightShoulder = "RightUpperArm",
	LeftElbow = "LeftLowerArm",
	RightElbow = "RightLowerArm",
	LeftWrist = "LeftHand",
	RightWrist = "RightHand",
	LeftHip = "LeftUpperLeg",
	RightHip = "RightUpperLeg",
	LeftKnee = "LeftLowerLeg",
	RightKnee = "RightLowerLeg",
	LeftAnkle = "LeftFoot",
	RightAnkle = "RightFoot",
} :: { [string]: string }

local function sampleVictim(entry: RigEntry)
	local id = entry.Model:GetAttribute("KfsVictimId")
	local clips = _clipCache[entry.FolderName]
	local clip = clips and clips.VictimKill
	if
		not entry.ActionActive
		or entry.ActionClip ~= "Kill"
		or typeof(id) ~= "number"
		or not clip
	then
		entry.Victim, entry.VictimJoints = nil, nil
		return
	end
	local player = Players:GetPlayerByUserId(id)
	local char = player and player.Character
	if not char then
		return
	end
	if entry.Victim ~= char then
		local joints: { [string]: Motor6D | AnimationConstraint } = {}
		for _, joint in char:GetDescendants() do
			local part = victimParts[joint.Name]
			if
				part
				and (joint:IsA("Motor6D") or joint:IsA("AnimationConstraint"))
				and clip.BoneTracks[part]
			then
				joints[part] = joint
			end
		end
		entry.Victim, entry.VictimJoints = char, joints
	end
	if entry.VictimJoints then
		for part, joint in entry.VictimJoints do
			if joint.Parent then
				joint.Transform = sampleTrack(clip.BoneTracks[part], entry.ActionTime)
			end
		end
	end
end

local function transition(entry: RigEntry, duration: number)
	if next(entry.LastPose) then
		entry.BlendFrom = table.clone(entry.LastPose)
		entry.BlendDuration = duration
		entry.BlendTime = 0
	end
end

local function syncActionFromAttributes(entry: RigEntry)
	local rawClip = entry.Model:GetAttribute("KfsActionClip")
	local clipName = if typeof(rawClip) == "string" then rawClip else ""
	local rawSeq = entry.Model:GetAttribute("KfsActionSeq")
	local seq = if typeof(rawSeq) == "number" then rawSeq else 0
	local rawLoop = entry.Model:GetAttribute("KfsActionLoop")
	local isLoop = rawLoop == true
	local rawSpd = entry.Model:GetAttribute("KfsActionSpeed")
	local spd = if typeof(rawSpd) == "number" and rawSpd > 0 then rawSpd else 1

	if clipName == "" then
		if entry.ActionActive then
			transition(entry, ACTION_FADE_OUT_SECONDS)
			if entry.ActionClip == "CrawlWindow" and entry.BlendFrom then
				-- The server has transferred the baked displacement to the model pivot.
				entry.BlendFrom.Root = CFrame.identity
			end
		end
		entry.ActionActive = false
		entry.ActionClip = ""
		return
	end

	entry.ActionLoop = isLoop
	entry.ActionSpeed = spd
	if seq ~= entry.ActionSeq or clipName ~= entry.ActionClip then
		transition(entry, ACTION_FADE_IN_SECONDS)
		entry.ActionSeq = seq
		entry.ActionClip = clipName
		entry.ActionTime = 0
		entry.ActionActive = true
	end
end

local function syncLocoFromAttributes(entry: RigEntry)
	local rawClip = entry.Model:GetAttribute("KfsLocoClip")
	local clipName = if typeof(rawClip) == "string" then rawClip else ""
	local rawSpd = entry.Model:GetAttribute("KfsLocoSpeed")
	local spd = if typeof(rawSpd) == "number" and rawSpd >= 0 then rawSpd else 1
	entry.LocoSpeed = spd

	if clipName ~= entry.LocoClip then
		if not entry.ActionActive then
			transition(entry, LOCO_BLEND_SECONDS)
		end
		local clips = _clipCache[entry.FolderName]
		local old = clips and clips[entry.LocoClip]
		local new = clips and clips[clipName]
		local keepPhase = (entry.LocoClip == "Walk" or entry.LocoClip == "Run")
			and (clipName == "Walk" or clipName == "Run")
		entry.LocoTime = if old
				and new
				and keepPhase
			then entry.LocoTime / old.Length * new.Length
			else 0
		entry.LocoClip = clipName
	end
end

local function untrackModel(model: Model)
	local entry = _rigs[model]
	if entry == nil then
		return
	end
	for _, conn in ipairs(entry.Conns) do
		conn:Disconnect()
	end
	if entry.StepSound then
		entry.StepSound:Destroy()
	end
	_rigs[model] = nil
end

local function trackModel(model: Model)
	if _rigs[model] ~= nil then
		return
	end
	local rawFolder = model:GetAttribute("KfsAnimFolder")
	if typeof(rawFolder) ~= "string" or rawFolder == "" then
		return
	end

	ensureFolderLoaded(rawFolder)

	local bones: { [string]: Bone } = {}
	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("Bone") then
			bones[desc.Name] = desc
		end
	end

	local entry: RigEntry = {
		Model = model,
		FolderName = rawFolder,
		Bones = bones,
		Conns = {},
		LocoClip = "",
		LocoTime = 0,
		LocoSpeed = 1,
		ActionClip = "",
		ActionSeq = 0,
		ActionLoop = false,
		ActionSpeed = 1,
		ActionTime = 0,
		ActionActive = false,
		BlendFrom = nil,
		BlendTime = 0,
		BlendDuration = 0,
		LastPosition = nil,
		StepSound = nil,
		LastStepTime = 0,
		LastPose = {},
		Eel = if rawFolder == "CoolantEel66Animations" then CoolantPose.new() else nil,
		Victim = nil,
		VictimJoints = nil,
	}

	-- Поддержка стриминга на телефонах: кости могут догружаться с задержкой
	table.insert(
		entry.Conns,
		model.DescendantAdded:Connect(function(desc: Instance)
			if desc:IsA("Bone") then
				entry.Bones[desc.Name] = desc
			end
		end)
	)
	table.insert(
		entry.Conns,
		model.DescendantRemoving:Connect(function(desc: Instance)
			if desc:IsA("Bone") and entry.Bones[desc.Name] == desc then
				entry.Bones[desc.Name] = nil
			end
		end)
	)
	table.insert(
		entry.Conns,
		model:GetAttributeChangedSignal("KfsLocoClip"):Connect(function()
			syncLocoFromAttributes(entry)
		end)
	)
	table.insert(
		entry.Conns,
		model:GetAttributeChangedSignal("KfsLocoSpeed"):Connect(function()
			syncLocoFromAttributes(entry)
		end)
	)
	table.insert(
		entry.Conns,
		model:GetAttributeChangedSignal("KfsActionClip"):Connect(function()
			syncActionFromAttributes(entry)
		end)
	)
	table.insert(
		entry.Conns,
		model:GetAttributeChangedSignal("KfsActionLoop"):Connect(function()
			syncActionFromAttributes(entry)
		end)
	)
	table.insert(
		entry.Conns,
		model:GetAttributeChangedSignal("KfsActionSeq"):Connect(function()
			syncActionFromAttributes(entry)
		end)
	)
	table.insert(
		entry.Conns,
		model:GetAttributeChangedSignal("KfsActionSpeed"):Connect(function()
			syncActionFromAttributes(entry)
		end)
	)
	table.insert(
		entry.Conns,
		model.AncestryChanged:Connect(function(_, parent: Instance?)
			if parent == nil then
				untrackModel(model)
			end
		end)
	)

	syncLocoFromAttributes(entry)
	syncActionFromAttributes(entry)
	_rigs[model] = entry
end

local function inspectCandidate(inst: Instance)
	if not inst:IsA("Model") then
		return
	end
	if typeof(inst:GetAttribute("KfsAnimFolder")) == "string" then
		trackModel(inst)
		return
	end
	local shouldWatchAttr = inst.Parent == Workspace
		or inst.Name == "DezhurnyBoss66"
		or (inst.Parent ~= nil and inst.Parent.Name == "Boss66ClientVFX")
	if not shouldWatchAttr then
		return
	end
	local attrConn: RBXScriptConnection? = nil
	local ancConn: RBXScriptConnection? = nil
	attrConn = inst:GetAttributeChangedSignal("KfsAnimFolder"):Connect(function()
		if typeof(inst:GetAttribute("KfsAnimFolder")) == "string" then
			if attrConn ~= nil then
				attrConn:Disconnect()
				attrConn = nil
			end
			if ancConn ~= nil then
				ancConn:Disconnect()
				ancConn = nil
			end
			trackModel(inst)
		end
	end)
	ancConn = inst.AncestryChanged:Connect(function(_, parent: Instance?)
		if parent == nil then
			if attrConn ~= nil then
				attrConn:Disconnect()
				attrConn = nil
			end
			if ancConn ~= nil then
				ancConn:Disconnect()
				ancConn = nil
			end
		end
	end)
end

local function updateRig(
	entry: RigEntry,
	dt: number,
	camPos: Vector3?,
	now: number,
	pausedSeconds: number
)
	local root = entry.Model.PrimaryPart or entry.Model:FindFirstChild("HumanoidRootPart")
	local position = if root and root:IsA("BasePart") then root.Position else nil
	local visible = (
		not position
		or not camPos
		or (position - camPos).Magnitude <= MAX_RENDER_DISTANCE
	) and entry.Model:GetAttribute("ListenerVisualActive") ~= true
	local clips = _clipCache[entry.FolderName]
	if clips == nil then
		ensureFolderLoaded(entry.FolderName)
		return
	end

	local currClip = if entry.LocoClip ~= "" then clips[entry.LocoClip] else nil
	local actionClip = if entry.ActionClip ~= "" then clips[entry.ActionClip] else nil
	local from = entry.LastPosition
	entry.LastPosition = position
	if currClip ~= nil then
		local prevPhase = entry.LocoTime / math.max(currClip.Length, 1e-4)
		local advance = dt * entry.LocoSpeed
		local stride = entry.Model:GetAttribute("KfsStride")
		if typeof(stride) == "number" and stride > 0 and position and from then
			local delta = position - from
			local distance = Vector3.new(delta.X, 0, delta.Z).Magnitude
			advance = if distance < 4 then distance * currClip.Length / stride else 0
		end
		if entry.ActionActive and entry.ActionClip == "RunStart" then
			advance = 0
			entry.LocoTime = 0
		end
		entry.LocoTime = (entry.LocoTime + advance) % currClip.Length
		local nextPhase = entry.LocoTime / math.max(currClip.Length, 1e-4)

		-- Фазовая синхронизация одиночных one-shot шагов точно в момент касания пола
		local stepCfg = STEP_SYNC[entry.FolderName]
		local isMovingLoco = (entry.LocoClip == "Walk" or entry.LocoClip == "Run")
		if
			visible
			and stepCfg ~= nil
			and isMovingLoco
			and entry.LocoSpeed > 0.08
			and not entry.ActionActive
			and advance < currClip.Length * 0.5
			and root ~= nil
			and root:IsA("BasePart")
		then
			local phases = currClip.Steps
				or (if entry.LocoClip == "Run" then stepCfg.RunPhases else stepCfg.WalkPhases)
			local crossed = false
			for _, ph in ipairs(phases) do
				if nextPhase >= prevPhase then
					if prevPhase < ph and nextPhase >= ph then
						crossed = true
						break
					end
				else
					-- переход через 1.0 -> 0.0
					if prevPhase < ph or nextPhase >= ph then
						crossed = true
						break
					end
				end
			end
			if crossed then
				local nowClk = os.clock()
				if nowClk - entry.LastStepTime >= 0.14 then
					entry.LastStepTime = nowClk
					local spec = AudioConfig.Sfx[stepCfg.SfxKey]
					if spec ~= nil then
						local snd = entry.StepSound
						if snd == nil or snd.Parent ~= root then
							local s = Instance.new("Sound")
							s.Name = "SyncedFootstep"
							s.SoundId = spec.SoundId
							s.Volume = spec.Volume
							s.RollOffMaxDistance = spec.RollOffMaxDistance or 95
							local sfxGroup = SoundService:FindFirstChild("SFX")
							if sfxGroup ~= nil and sfxGroup:IsA("SoundGroup") then
								s.SoundGroup = sfxGroup
							end
							s.Parent = root
							entry.StepSound = s
							snd = s
						end
						if snd ~= nil then
							snd.PlaybackSpeed = 0.93 + math.random() * 0.14
							snd.Volume = if entry.LocoClip == "Run"
								then math.min(1, spec.Volume * 1.15)
								else spec.Volume
							snd:Play()
						end
					end
				end
			end
		end
	end
	if entry.ActionActive and actionClip ~= nil then
		local started = entry.Model:GetAttribute("KfsActionStartedAt")
		local pauseBase = entry.Model:GetAttribute("KfsPauseBase")
		if typeof(started) == "number" then
			local paused = if typeof(pauseBase) == "number"
				then math.max(0, pausedSeconds - pauseBase)
				else 0
			entry.ActionTime = math.max(0, now - started - paused) * entry.ActionSpeed
		else
			entry.ActionTime += dt * entry.ActionSpeed
		end
		if entry.ActionLoop then
			entry.ActionTime = entry.ActionTime % actionClip.Length
		elseif
			entry.ActionClip == "CrawlWindow"
			or entry.Model:GetAttribute("KfsActionHoldEnd") == true
		then
			entry.ActionTime = math.min(entry.ActionTime, actionClip.Length)
		elseif entry.ActionTime >= actionClip.Length then
			entry.ActionActive = false
			if entry.ActionClip == "RunStart" then
				entry.LocoTime = 0
			end
			-- RunStart F30 already matches Run F0. The eel's additive
			-- envelopes reach zero on the continuous underlying wave.
			if
				entry.ActionClip ~= "RunStart"
				and not (entry.Eel and (entry.ActionClip == "Lunge" or entry.ActionClip == "Kill"))
			then
				transition(entry, ACTION_FADE_OUT_SECONDS)
			end
		end
	end

	if not visible then
		entry.BlendFrom = nil
		table.clear(entry.LastPose)
		return
	end
	local blend = 1
	if entry.BlendFrom then
		entry.BlendTime += dt
		local u = math.min(1, entry.BlendTime / entry.BlendDuration)
		blend = u * u * (3 - 2 * u)
		if u >= 1 then
			entry.BlendFrom = nil
		end
	end
	local posScale = if SCALE_POSITION_FOLDERS[entry.FolderName] then entry.Model:GetScale() else 1
	local eel = entry.Eel
	local flipEel = eel ~= nil and entry.Model:GetAttribute("EelFlip") ~= false
	local stunned = entry.ActionActive and entry.ActionClip == "Stunned"
	if eel and root and root:IsA("BasePart") then
		CoolantPose.update(
			eel,
			root.CFrame.LookVector,
			entry.Model:GetAttribute("EelAlert") == true,
			if entry.ActionActive then entry.ActionClip else "",
			entry.ActionTime,
			dt
		)
	end

	for boneName, bone in pairs(entry.Bones) do
		local baseCf = CFrame.identity
		local actTrack = if entry.ActionActive
				and actionClip
				and (not eel or stunned)
			then actionClip.BoneTracks[boneName]
			else nil
		if actTrack then
			baseCf = sampleTrack(actTrack, entry.ActionTime)
		elseif currClip ~= nil and not (eel and stunned) then
			local track = currClip.BoneTracks[boneName]
			if track ~= nil then
				baseCf = sampleTrack(track, entry.LocoTime)
			end
		end
		if eel and not stunned then
			baseCf = CoolantPose.layer(eel, boneName, baseCf, entry.ActionTime)
		end
		if flipEel then
			baseCf = FLIP_Y_180 * baseCf * FLIP_Y_180:Inverse()
		end

		if posScale ~= 1 and baseCf.Position.Magnitude > 1e-5 then
			baseCf = CFrame.new(baseCf.Position * posScale) * baseCf.Rotation
		end

		local source = entry.BlendFrom and entry.BlendFrom[boneName]
		if source then
			baseCf = source:Lerp(baseCf, blend)
		end
		entry.LastPose[boneName] = baseCf

		bone.Transform = baseCf
	end
end

function MonsterAnimatorController.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function MonsterAnimatorController.Start()
	task.spawn(function()
		for _, folderName in ipairs(ANIM_FOLDERS) do
			ensureFolderLoaded(folderName)
			task.wait()
		end
	end)

	for _, desc in ipairs(Workspace:GetDescendants()) do
		inspectCandidate(desc)
	end

	table.insert(
		_watchConns,
		Workspace.DescendantAdded:Connect(function(desc: Instance)
			inspectCandidate(desc)
		end)
	)
	table.insert(
		_watchConns,
		Workspace.DescendantRemoving:Connect(function(desc: Instance)
			if desc:IsA("Model") and _rigs[desc] ~= nil then
				untrackModel(desc)
			end
		end)
	)

	table.insert(
		_watchConns,
		RunService.PreSimulation:Connect(function()
			for _, entry in _rigs do
				if entry.Eel or entry.FolderName == "Beacon66Animations" then
					sampleVictim(entry)
				end
			end
		end)
	)

	_renderConn = RunService.RenderStepped:Connect(function(dt: number)
		if Workspace:GetAttribute("Paused") then
			return
		end
		local cam = Workspace.CurrentCamera
		local camPos = if cam ~= nil then cam.CFrame.Position else nil
		local now = Workspace:GetServerTimeNow()
		local paused = tonumber(Workspace:GetAttribute("RoundPausedSeconds")) or 0
		for _, entry in pairs(_rigs) do
			updateRig(entry, dt, camPos, now, paused)
		end
	end)
end

function MonsterAnimatorController.Destroy()
	if _renderConn ~= nil then
		_renderConn:Disconnect()
		_renderConn = nil
	end
	for _, conn in ipairs(_watchConns) do
		conn:Disconnect()
	end
	table.clear(_watchConns)
	table.clear(_nextFolderCheckAt)
	for model in pairs(_rigs) do
		untrackModel(model)
	end
end

return MonsterAnimatorController
