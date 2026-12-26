--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local AudioConfig = require(ReplicatedStorage.Shared.Config.AudioConfig)

type BoneKey = {
	Time: number,
	CF: CFrame,
}

type ParsedClip = {
	Length: number,
	BoneTracks: { [string]: { BoneKey } },
}

type RigEntry = {
	Model: Model,
	FolderName: string,
	Bones: { [string]: Bone },
	Conns: { RBXScriptConnection },
	LocoClip: string,
	PrevLocoClip: string,
	LocoTime: number,
	PrevLocoTime: number,
	LocoBlend: number,
	LocoSpeed: number,
	ActionClip: string,
	ActionSeq: number,
	ActionLoop: boolean,
	ActionSpeed: number,
	ActionTime: number,
	ActionActive: boolean,
	ActionWeight: number,
	StepSound: Sound?,
	LastStepTime: number,
	LastPose: { [string]: CFrame },
	RawYaw: number?,
	VisualYaw: number?,
	LastPivot: CFrame?,
}

local MonsterAnimatorController = {}

local MAX_RENDER_DISTANCE = 220
local LOCO_BLEND_SECONDS = 0.16
local ACTION_FADE_IN_SECONDS = 0.08
local ACTION_FADE_OUT_SECONDS = 0.14
local POSE_STEP_LIMIT_DEGREES = 24
local POSE_CATCHUP_DEGREES_PER_SECOND = 720
local POSE_STEP_LIMIT_RADIANS = math.rad(POSE_STEP_LIMIT_DEGREES)
local POSE_CATCHUP_RADIANS_PER_SECOND = math.rad(POSE_CATCHUP_DEGREES_PER_SECOND)
local RIG_YAW_MAX_RADIANS_PER_SECOND = math.rad(720)
local ARCHIVE_YAW_FOLDERS: { [string]: boolean } = {
	Archivist66Animations = true,
	ArchiveMonsterAnimations = true,
}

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
			WalkPhases = { 0.08, 0.58 },
			RunPhases = { 0.06, 0.56 },
		},
		Beacon66Animations = {
			SfxKey = "StepBeacon",
			WalkPhases = { 0.02, 0.55 }, -- F0/84 и F46/84 из beacon66/README.md
			RunPhases = { 0.02, 0.51 }, -- F0/39 и F20/39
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

local function parseKeyframeSequence(kfs: KeyframeSequence, flipRootHips: boolean): ParsedClip
	local rawFrames = kfs:GetKeyframes()
	table.sort(rawFrames, function(a: Keyframe, b: Keyframe): boolean
		return a.Time < b.Time
	end)

	local length = 0
	local boneTracks: { [string]: { BoneKey } } = {}

	for _, kf in ipairs(rawFrames) do
		local t = kf.Time
		if t > length then
			length = t
		end
		for _, desc in ipairs(kf:GetDescendants()) do
			if desc:IsA("Pose") and desc.Weight > 0 and desc.Name ~= "HumanoidRootPart" then
				local track = boneTracks[desc.Name]
				if track == nil then
					track = {}
					boneTracks[desc.Name] = track
				end
				local cf = desc.CFrame
				if flipRootHips and desc.Name == ROOT_HIP_BONE then
					cf = FLIP_Y_180 * cf
				end
				table.insert(track, {
					Time = t,
					CF = cf,
				})
			end
		end
	end

	return {
		Length = math.max(length, 0.04),
		BoneTracks = boneTracks,
	}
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

	local flipRootHips = MIXAMO_FLIP_FOLDERS[folderName] == true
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
			map[child.Name] = parseKeyframeSequence(child, flipRootHips)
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

local function rotationAngleBetween(a: CFrame, b: CFrame): number
	local dot = a.XVector:Dot(b.XVector) + a.YVector:Dot(b.YVector) + a.ZVector:Dot(b.ZVector)
	return math.acos(math.clamp((dot - 1) * 0.5, -1, 1))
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

	entry.ActionLoop = isLoop
	entry.ActionSpeed = spd

	if clipName == "" then
		if entry.ActionClip == "CrawlWindow" then
			entry.ActionWeight = 0
			entry.ActionClip = ""
		end
		entry.ActionActive = false
		return
	end

	if seq ~= entry.ActionSeq or clipName ~= entry.ActionClip then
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
	local spd = if typeof(rawSpd) == "number" and rawSpd > 0 then rawSpd else 1
	entry.LocoSpeed = spd

	if clipName ~= entry.LocoClip then
		entry.PrevLocoClip = entry.LocoClip
		entry.PrevLocoTime = entry.LocoTime
		entry.LocoClip = clipName
		entry.LocoTime = 0
		entry.LocoBlend = if entry.PrevLocoClip ~= "" then 0 else 1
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
		PrevLocoClip = "",
		LocoTime = 0,
		PrevLocoTime = 0,
		LocoBlend = 1,
		LocoSpeed = 1,
		ActionClip = "",
		ActionSeq = 0,
		ActionLoop = false,
		ActionSpeed = 1,
		ActionTime = 0,
		ActionActive = false,
		ActionWeight = 0,
		StepSound = nil,
		LastStepTime = 0,
		LastPose = {},
		RawYaw = nil,
		VisualYaw = nil,
		LastPivot = nil,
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

local function wrapAngle(angle: number): number
	return (angle + math.pi) % (2 * math.pi) - math.pi
end

local function samePivot(a: CFrame, b: CFrame): boolean
	return (a.Position - b.Position).Magnitude <= 0.001
		and a.LookVector:Dot(b.LookVector) > 0.999999
		and a.UpVector:Dot(b.UpVector) > 0.999999
end

-- Ограничивает только визуальный yaw корня Архива: Humanoid AutoRotate на сервере
-- (hum:MoveTo в ArchiveMonsterService) может мгновенно развернуть HumanoidRootPart
-- при смене точки пути. Работает в существующем RenderStepped, без нового цикла.
local function limitArchiveRigYaw(entry: RigEntry, dt: number)
	if not ARCHIVE_YAW_FOLDERS[entry.FolderName] then
		return
	end
	local pivot = entry.Model:GetPivot()
	if entry.LastPivot == nil or not samePivot(entry.LastPivot, pivot) then
		local look = pivot.LookVector
		entry.RawYaw = math.atan2(-look.X, -look.Z)
		entry.LastPivot = pivot
	end
	local rawYaw = entry.RawYaw
	if rawYaw == nil or dt <= 0 then
		return
	end
	if entry.VisualYaw == nil then
		entry.VisualYaw = rawYaw
		return
	end
	local delta = wrapAngle(rawYaw - entry.VisualYaw)
	if math.abs(delta) <= 1e-5 then
		return
	end
	local maxStep = RIG_YAW_MAX_RADIANS_PER_SECOND * dt
	entry.VisualYaw = wrapAngle(entry.VisualYaw + math.clamp(delta, -maxStep, maxStep))
	local visual = CFrame.new(pivot.Position) * CFrame.Angles(0, entry.VisualYaw, 0)
	entry.Model:PivotTo(visual)
	entry.LastPivot = visual
end

local function updateRig(entry: RigEntry, dt: number, camPos: Vector3?)
	local root = entry.Model.PrimaryPart or entry.Model:FindFirstChild("HumanoidRootPart")
	if root ~= nil and root:IsA("BasePart") and camPos ~= nil then
		if (root.Position - camPos).Magnitude > MAX_RENDER_DISTANCE then
			return
		end
	end

	if
		entry.FolderName == "Linekeeper66Animations"
		and Workspace:GetAttribute("Paused") == true
	then
		return
	end
	limitArchiveRigYaw(entry, dt)
	local clips = _clipCache[entry.FolderName]
	if clips == nil then
		ensureFolderLoaded(entry.FolderName)
		return
	end

	local currClip = if entry.LocoClip ~= "" then clips[entry.LocoClip] else nil
	local prevClip = if entry.PrevLocoClip ~= "" then clips[entry.PrevLocoClip] else nil
	local actionClip = if entry.ActionClip ~= "" then clips[entry.ActionClip] else nil

	if currClip ~= nil then
		local prevPhase = entry.LocoTime / math.max(currClip.Length, 1e-4)
		entry.LocoTime = (entry.LocoTime + dt * entry.LocoSpeed) % currClip.Length
		local nextPhase = entry.LocoTime / math.max(currClip.Length, 1e-4)

		-- Фазовая синхронизация одиночных one-shot шагов точно в момент касания пола
		local stepCfg = STEP_SYNC[entry.FolderName]
		local isMovingLoco = (entry.LocoClip == "Walk" or entry.LocoClip == "Run")
		if
			stepCfg ~= nil
			and isMovingLoco
			and entry.LocoSpeed > 0.08
			and entry.ActionWeight < 0.35
			and root ~= nil
			and root:IsA("BasePart")
		then
			local phases = if entry.LocoClip == "Run" then stepCfg.RunPhases else stepCfg.WalkPhases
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
	if prevClip ~= nil and entry.LocoBlend < 1 then
		entry.PrevLocoTime = (entry.PrevLocoTime + dt * entry.LocoSpeed) % prevClip.Length
		entry.LocoBlend = math.min(1, entry.LocoBlend + dt / LOCO_BLEND_SECONDS)
		if entry.LocoBlend >= 1 then
			entry.PrevLocoClip = ""
		end
	end

	if entry.ActionActive and actionClip ~= nil then
		entry.ActionTime += dt * entry.ActionSpeed
		if entry.ActionLoop then
			entry.ActionTime = entry.ActionTime % actionClip.Length
			entry.ActionWeight = math.min(1, entry.ActionWeight + dt / ACTION_FADE_IN_SECONDS)
		elseif
			entry.ActionClip == "CrawlWindow"
			or entry.Model:GetAttribute("KfsActionHoldEnd") == true
		then
			entry.ActionTime = math.min(entry.ActionTime, actionClip.Length)
			entry.ActionWeight = 1
		elseif entry.ActionTime >= actionClip.Length then
			entry.ActionTime = actionClip.Length
			entry.ActionActive = false
			entry.ActionWeight = math.max(0, entry.ActionWeight - dt / ACTION_FADE_OUT_SECONDS)
		else
			entry.ActionWeight = math.min(1, entry.ActionWeight + dt / ACTION_FADE_IN_SECONDS)
		end
	elseif entry.ActionWeight > 0 then
		entry.ActionWeight = math.max(0, entry.ActionWeight - dt / ACTION_FADE_OUT_SECONDS)
	end

	local blendPrev = prevClip ~= nil and entry.LocoBlend < 1
	local actW = if actionClip ~= nil then entry.ActionWeight else 0
	local posScale = if SCALE_POSITION_FOLDERS[entry.FolderName] then entry.Model:GetScale() else 1

	for boneName, bone in pairs(entry.Bones) do
		local baseCf = CFrame.identity
		if currClip ~= nil then
			local track = currClip.BoneTracks[boneName]
			if track ~= nil then
				baseCf = sampleTrack(track, entry.LocoTime)
			end
		end

		if blendPrev and prevClip ~= nil then
			local prevTrack = prevClip.BoneTracks[boneName]
			if prevTrack ~= nil then
				local prevCf = sampleTrack(prevTrack, entry.PrevLocoTime)
				baseCf = prevCf:Lerp(baseCf, entry.LocoBlend)
			end
		end

		if actW > 0 and actionClip ~= nil then
			local actTrack = actionClip.BoneTracks[boneName]
			if actTrack ~= nil then
				local actCf = sampleTrack(actTrack, entry.ActionTime)
				baseCf = baseCf:Lerp(actCf, actW)
			end
		end

		if posScale ~= 1 and baseCf.Position.Magnitude > 1e-5 then
			baseCf = CFrame.new(baseCf.Position * posScale) * baseCf.Rotation
		end

		-- Короткий догон только для резких скачков позы (стык цикла, смена/вход в клип):
		-- плавная анимация ниже порога идёт без задержки и без отдельного Heartbeat.
		local prevPose = entry.LastPose[boneName]
		if prevPose ~= nil and dt > 0 then
			local delta = rotationAngleBetween(prevPose, baseCf)
			if delta > POSE_STEP_LIMIT_RADIANS then
				local maxStep = POSE_CATCHUP_RADIANS_PER_SECOND * dt
				baseCf = prevPose:Lerp(baseCf, math.min(1, maxStep / delta))
			end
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

	_renderConn = RunService.RenderStepped:Connect(function(dt: number)
		local cam = Workspace.CurrentCamera
		local camPos = if cam ~= nil then cam.CFrame.Position else nil
		local clampedDt = math.min(dt, 0.1)
		for _, entry in pairs(_rigs) do
			updateRig(entry, clampedDt, camPos)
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
