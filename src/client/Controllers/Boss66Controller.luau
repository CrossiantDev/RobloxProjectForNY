--!strict
-- Client controller for Boss "Дежурный №66":
-- compact mobile boss HUD, live CRT face on BossScreenPart (with "ДИСКЕТА США-99" glitches),
-- attack telegraphs (ScanSweep, TentacleSlam, SectorSurge), Phase 2 relay toggles,
-- Phase 3 final antivirus button, and Reboot2027 festive lighting + hatch snow.

local KeyframePoseSampler = require(script.Parent.Parent.Util.KeyframePoseSampler)
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Boss66Config = require(ReplicatedStorage.Shared.Config.Boss66Config)
local DialogueConfig = require(ReplicatedStorage.Shared.Config.DialogueConfig)
local Motion = require(ReplicatedStorage.Shared.Util.Boss66Motion)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local SafeWait = require(ReplicatedStorage.Shared.Util.SafeWait)
local Trove = require(ReplicatedStorage.Packages.Trove)

local AudioController = require(script.Parent.AudioController)
local DialogueController = require(script.Parent.DialogueController)

local Boss66Controller = {}

local PALETTE = {
	FrameBg = Color3.fromRGB(22, 18, 16),
	CrtDark = Color3.fromRGB(10, 18, 12),
	Cream = Color3.fromRGB(244, 236, 214),
	Amber = Color3.fromRGB(245, 192, 68),
	AlertRed = Color3.fromRGB(220, 52, 42),
	GlowGreen = Color3.fromRGB(92, 238, 128),
	WarnYellow = Color3.fromRGB(255, 224, 96),
	SparkBlue = Color3.fromRGB(120, 214, 255),
	Steel = Color3.fromRGB(58, 56, 52),
	FestiveGold = Color3.fromRGB(255, 214, 120),
}

local _trove = Trove.new()
local _vfxTrove: any = nil
local _crtTrove: any = nil
local _initialized = false

-- Latest replicated state
local _active = false
local _stunned = false
local _completed = false
local _phase = 0
local _phaseTitle = ""
local _hp = Boss66Config.Phases[1].HpStart
local _maxHp = Boss66Config.Phases[1].HpStart
local _nodes: { boolean } = { false, false, false }
local _relays: { boolean } = { false, false, false }
local _nodesRequired = 0
local _phase3EndsAt: number? = nil
local _screenMode = Boss66Config.Texts.ScreenModes.Smug
local _lineSeq = 0
local _glitchIdx = 1
local _glitchTimer = 0
local _spriteRow = 0
local _spriteTimer = 0
local _lastPhase3Sec = -1
local _snowAnchor: Part? = nil
local _festivalApplied = false

-- Fake Gift cutscene state (live-compatible KeyframePoseSampler, zero Studio-only API)
type CutsceneActor = {
	Char: Model,
	Joints: { [string]: KeyframePoseSampler.Joint },
	Clip: KeyframePoseSampler.Clip,
	Elapsed: number,
	Looped: boolean,
}
local _cutsceneTrove: any = nil
local _cutsceneSlots: { [number]: number } = {}
local _cutsceneActors: { [string]: CutsceneActor } = {}
local _cutsceneClipCache: { [string]: KeyframePoseSampler.Clip } = {}
local _cutsceneCameraHijacked = false
local _cutsceneOriginalFov: number? = nil

-- UI handles
local _bossBarFrame: Frame? = nil
local _titleLabel: TextLabel? = nil
local _hpFill: Frame? = nil
local _objectiveLabel: TextLabel? = nil
local _phasePips: { Frame } = {}
local _bannerLabel: TextLabel? = nil
local _relayPanel: Frame? = nil
local _relayButtons: { TextButton } = {}
local _antivirusBtn: TextButton? = nil

-- Canonical sprite-based CRT screen pool (BossScreenPart + ArenaWallScreen_1..6)
type CrtEntry = {
	Part: BasePart,
	Carrier: BasePart?,
	Surface: SurfaceGui,
	Bg: Frame,
	Sprite: ImageLabel,
	Status: TextLabel,
	GlitchBar: Frame,
	IsPrimary: boolean,
}
local _crtEntries: { [BasePart]: CrtEntry } = {}
local _headBone: Bone? = nil
local _headBindOffset: CFrame? = nil
local _headCarrier: Part? = nil

local function addCorner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function addStroke(parent: Instance, color: Color3, thickness: number)
	local s = Instance.new("UIStroke")
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Color = color
	s.Thickness = thickness
	s.Parent = parent
end

local function addTextConstraint(obj: TextLabel | TextButton, minSize: number, maxSize: number)
	local c = Instance.new("UITextSizeConstraint")
	c.MinTextSize = minSize
	c.MaxTextSize = maxSize
	c.Parent = obj
end

local function sendAction(payload: { [string]: any })
	local evt = RemoteNames.GetEvent(RemoteNames.Events.Boss66Action)
	if evt ~= nil then
		evt:FireServer(payload)
	end
end

local function isLocalDowned(): boolean
	return Players.LocalPlayer:GetAttribute("IsDowned") == true
end

local function countTrue(list: { boolean }): number
	local n = 0
	for i = 1, 3 do
		if list[i] == true then
			n += 1
		end
	end
	return n
end

local function ensureVfxFolder(): Folder
	local existing = Workspace:FindFirstChild("Boss66ClientVFX")
	if existing ~= nil and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = "Boss66ClientVFX"
	folder.Parent = Workspace
	return folder
end

local function findBasePartByName(name: string): BasePart?
	local inst = Workspace:FindFirstChild(name, true)
	if inst == nil then
		return nil
	end
	if inst:IsA("BasePart") then
		return inst
	end
	if inst:IsA("Model") then
		if inst.PrimaryPart ~= nil then
			return inst.PrimaryPart
		end
		for _, desc in ipairs(inst:GetDescendants()) do
			if desc:IsA("BasePart") then
				return desc
			end
		end
	end
	return nil
end

local function getBossOrigin(): Vector3
	local screen = findBasePartByName(Boss66Config.Scene.BossScreenPart)
	if screen ~= nil then
		return screen.Position
	end
	local rig = findBasePartByName(Boss66Config.Scene.BossRig)
	if rig ~= nil then
		return rig.Position
	end
	local center = Boss66Config.Coordinates.BossArena
	return Vector3.new(center.X, Boss66Config.Coordinates.BossArenaFloorY + 18, center.Z - 30)
end

local function showBanner(text: string, color: Color3?, duration: number?)
	if _bannerLabel == nil or text == "" then
		return
	end
	_lineSeq += 1
	local seq = _lineSeq
	_bannerLabel.Text = text
	_bannerLabel.TextColor3 = if color ~= nil then color else PALETTE.Cream
	_bannerLabel.Visible = true
	local hold = if duration ~= nil then duration else 4.2
	task.delay(hold, function()
		if _lineSeq == seq and _bannerLabel ~= nil then
			_bannerLabel.Visible = false
		end
	end)
end

-- ---------------------------------------------------------------------------
-- Live CRT Screens on BossScreenPart + ArenaWallScreen_1..6 (canonical sprites)
-- ---------------------------------------------------------------------------

local function moodForScreenMode(mode: string): string
	local modes = Boss66Config.Texts.ScreenModes
	if mode == modes.Happy2027 or mode == modes.Dezhurny then
		return "KioskHappy"
	elseif mode == modes.Overloaded or mode == modes.Virus then
		return "KioskGlitch"
	elseif mode == modes.Angry then
		return "KioskCreepy"
	elseif mode == modes.Glitch then
		return "KioskGlitch"
	end
	return "KioskSmug"
end

local function updateCrtEntry(entry: CrtEntry, mode: string)
	local modes = Boss66Config.Texts.ScreenModes
	local sheet = DialogueConfig.Visuals.KioskSpriteSheet
	local mood = moodForScreenMode(mode)
	local col = sheet.MoodColumns[mood] or 0
	local row = _spriteRow % 3

	local rectSize = Boss66Config.Scene.ScreenSpriteRectSize
	local rectOff = Boss66Config.Scene.ScreenSpriteOffset
	entry.Sprite.Image = sheet.Image
	entry.Sprite.ImageRectSize = rectSize
	entry.Sprite.ImageRectOffset =
		Vector2.new(col * sheet.CellSize.X + rectOff.X, row * sheet.CellSize.Y + rectOff.Y)
	entry.Sprite.ResampleMode = Enum.ResamplerMode.Pixelated

	if mode == modes.Happy2027 then
		entry.Bg.BackgroundColor3 = Color3.fromRGB(16, 36, 22)
		entry.Status.Text = "ВИРУС УДАЛЁН · С НОВЫМ 2027 ГОДОМ!"
		entry.Status.TextColor3 = PALETTE.GlowGreen
		entry.GlitchBar.Visible = false
	elseif mode == modes.Overloaded then
		entry.Bg.BackgroundColor3 = Color3.fromRGB(48, 28, 10)
		entry.Status.Text = "ПЕРЕГРУЗКА · СБОЙ ПИТАНИЯ"
		entry.Status.TextColor3 = PALETTE.WarnYellow
		entry.GlitchBar.BackgroundColor3 = PALETTE.WarnYellow
		entry.GlitchBar.Visible = true
	elseif mode == modes.Angry then
		entry.Bg.BackgroundColor3 = Color3.fromRGB(36, 10, 10)
		entry.Status.Text = "РЕГЛАМЕНТ НАРУШЕН"
		entry.Status.TextColor3 = PALETTE.AlertRed
		entry.GlitchBar.Visible = false
	elseif mode == modes.Glitch then
		entry.Bg.BackgroundColor3 = Color3.fromRGB(28, 8, 12)
		local lines = Boss66Config.Texts.GlitchLines
		entry.Status.Text = lines[_glitchIdx] or "ОШИБКА: ИМПОРТНЫЙ ВИРУС"
		entry.Status.TextColor3 = PALETTE.WarnYellow
		entry.GlitchBar.BackgroundColor3 = PALETTE.AlertRed
		entry.GlitchBar.Visible = true
	elseif mode == modes.Virus then
		entry.Bg.BackgroundColor3 = Color3.fromRGB(48, 8, 10)
		entry.Status.Text = "ВИРУС США-99 · ЗАХВАТ"
		entry.Status.TextColor3 = Color3.fromRGB(255, 110, 96)
		entry.GlitchBar.BackgroundColor3 = PALETTE.AlertRed
		entry.GlitchBar.Visible = true
	elseif mode == modes.Dezhurny then
		entry.Bg.BackgroundColor3 = Color3.fromRGB(10, 34, 22)
		entry.Status.Text = "ДЕЖУРНЫЙ №66 · НА СВЯЗИ"
		entry.Status.TextColor3 = PALETTE.GlowGreen
		entry.GlitchBar.Visible = false
	else
		entry.Bg.BackgroundColor3 = PALETTE.CrtDark
		entry.Status.Text = "ДЕЖУРНЫЙ №66 · ГОТОВ К СМЕНЕ"
		entry.Status.TextColor3 = PALETTE.GlowGreen
		entry.GlitchBar.Visible = false
	end
end

local function releaseCrtEntry(part: BasePart, entry: CrtEntry)
	if _headCarrier == entry.Carrier then
		_headCarrier = nil
		_headBone = nil
		_headBindOffset = nil
	end
	if _crtTrove ~= nil then
		_crtTrove:Remove(entry.Surface)
		if entry.Carrier ~= nil then
			_crtTrove:Remove(entry.Carrier)
		end
	else
		if entry.Surface.Parent ~= nil then
			entry.Surface:Destroy()
		end
		if entry.Carrier ~= nil and entry.Carrier.Parent ~= nil then
			entry.Carrier:Destroy()
		end
	end
	_crtEntries[part] = nil
end

local function applyCrtMode(mode: string)
	_screenMode = mode
	for part, entry in pairs(_crtEntries) do
		if part.Parent == nil or entry.Surface.Parent == nil then
			releaseCrtEntry(part, entry)
		else
			updateCrtEntry(entry, mode)
		end
	end
end

local function detachCrt()
	if _crtTrove ~= nil then
		_crtTrove:Clean()
		_crtTrove = nil
	end
	_headBone = nil
	_headBindOffset = nil
	_headCarrier = nil
	table.clear(_crtEntries)
end

local function isBossOrWallScreen(inst: Instance): boolean
	if not inst:IsA("BasePart") then
		return false
	end
	local name = inst.Name
	if name == Boss66Config.Scene.BossScreenPart then
		return true
	end
	return string.match(name, "^ArenaWallScreen_%d+$") ~= nil
end

local function attachCrtTo(part: BasePart)
	local existing = _crtEntries[part]
	if existing ~= nil then
		local carrierAlive = existing.Carrier == nil or existing.Carrier.Parent ~= nil
		if existing.Surface.Parent ~= nil and carrierAlive and part.Parent ~= nil then
			return
		end
		releaseCrtEntry(part, existing)
	end
	if _crtTrove == nil then
		_crtTrove = Trove.new()
	end

	local old = part:FindFirstChild("Boss66ScreenGui")
	if old ~= nil then
		old:Destroy()
	end

	local isPrimary = part.Name == Boss66Config.Scene.BossScreenPart
	local adornee: BasePart = part
	local carrier: Part? = nil
	if isPrimary then
		local rig = Workspace:FindFirstChild(Boss66Config.Scene.BossRig, true)
		local headBone = if rig ~= nil then rig:FindFirstChild("Head", true) else nil
		if headBone ~= nil and headBone:IsA("Bone") then
			local c = Instance.new("Part")
			c.Name = "Boss66ScreenCarrier"
			c.Anchored = true
			c.CanCollide = false
			c.CanQuery = false
			c.CanTouch = false
			c.CastShadow = false
			c.Transparency = 1
			c.Size = part.Size
			c.CFrame = part.CFrame
			-- Постоянный носитель экрана не должен жить во временной VFX-папке:
			-- clearVfx() при Aborted удаляет её целиком.
			c.Parent = Workspace
			_crtTrove:Add(c)
			_headBone = headBone
			_headBindOffset =
				headBone.WorldCFrame:ToObjectSpace(part.CFrame * CFrame.new(0, 0, 0.12))
			_headCarrier = c
			adornee = c
			carrier = c
		end
	end

	local sg = Instance.new("SurfaceGui")
	sg.Name = "Boss66ScreenGui"
	sg.Adornee = adornee
	sg.Face = if isPrimary then Enum.NormalId.Back else Enum.NormalId.Front
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = if isPrimary then 36 else 24
	sg.LightInfluence = 0.05
	sg.AlwaysOnTop = false
	sg.ResetOnSpawn = false
	sg.Parent = adornee
	_crtTrove:Add(sg)

	local bg = Instance.new("Frame")
	bg.Name = "CrtRoot"
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = PALETTE.CrtDark
	bg.BorderSizePixel = 0
	bg.Parent = sg

	local sprite = Instance.new("ImageLabel")
	sprite.Name = "FaceSprite"
	sprite.AnchorPoint = Vector2.new(0.5, 0)
	sprite.Position = UDim2.fromScale(0.5, 0.04)
	sprite.Size = UDim2.fromScale(0.92, 0.72)
	sprite.BackgroundTransparency = 1
	sprite.ScaleType = Enum.ScaleType.Fit
	sprite.ResampleMode = Enum.ResamplerMode.Pixelated
	sprite.Parent = bg
	local spriteRatio = Instance.new("UIAspectRatioConstraint")
	spriteRatio.AspectRatio = 1
	spriteRatio.Parent = sprite

	local status = Instance.new("TextLabel")
	status.Name = "Status"
	status.Position = UDim2.fromScale(0.04, 0.78)
	status.Size = UDim2.fromScale(0.92, 0.18)
	status.BackgroundTransparency = 1
	status.Font = Enum.Font.Code
	status.TextScaled = true
	status.TextWrapped = true
	status.TextColor3 = PALETTE.GlowGreen
	status.Text = "ДЕЖУРНЫЙ №66"
	status.Parent = bg

	local glitchBar = Instance.new("Frame")
	glitchBar.Name = "GlitchBar"
	glitchBar.Visible = false
	glitchBar.Position = UDim2.fromScale(0, 0.42)
	glitchBar.Size = UDim2.fromScale(1, 0.08)
	glitchBar.BackgroundColor3 = PALETTE.AlertRed
	glitchBar.BackgroundTransparency = 0.45
	glitchBar.BorderSizePixel = 0
	glitchBar.Parent = bg

	local entry: CrtEntry = {
		Part = part,
		Carrier = carrier,
		Surface = sg,
		Bg = bg,
		Sprite = sprite,
		Status = status,
		GlitchBar = glitchBar,
		IsPrimary = isPrimary,
	}
	_crtEntries[part] = entry
	updateCrtEntry(entry, _screenMode)
end

local function tryBindCrt()
	local primary = findBasePartByName(Boss66Config.Scene.BossScreenPart)
	if primary ~= nil then
		attachCrtTo(primary)
	end
	for _, wallName in ipairs(Boss66Config.Scene.ArenaWallScreens) do
		local wp = findBasePartByName(wallName)
		if wp ~= nil then
			attachCrtTo(wp)
		end
	end
	-- Also catch any streamed ArenaWallScreen_* outside the fixed list
	for _, desc in ipairs(Workspace:GetDescendants()) do
		if isBossOrWallScreen(desc) then
			attachCrtTo(desc :: BasePart)
		end
	end
end

-- ---------------------------------------------------------------------------
-- Client Attack & Celebration VFX
-- ---------------------------------------------------------------------------

local function spawnTempPart(
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	transparency: number
): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Transparency = transparency
	p.Size = size
	p.CFrame = cframe
	p.Parent = ensureVfxFolder()
	return p
end

local _bossActionSeq = 0

local function getBossRigModel(): Model?
	local map = Workspace:FindFirstChild(Boss66Config.Scene.MapName)
	local arena = if map ~= nil then map:FindFirstChild(Boss66Config.Scene.ArenaName) else nil
	local rig = if arena ~= nil then arena:FindFirstChild(Boss66Config.Scene.BossRig) else nil
	if rig ~= nil and rig:IsA("Model") then
		return rig
	end
	return nil
end

local function ensureBossRigIdle(clearAction: boolean?)
	local rig = getBossRigModel()
	if rig == nil then
		return
	end
	rig:SetAttribute("KfsAnimFolder", "DezhurnyBoss66Animations")
	rig:SetAttribute("KfsLocoClip", "Idle")
	rig:SetAttribute("KfsLocoSpeed", 1)
	if clearAction then
		rig:SetAttribute("KfsActionClip", "")
		rig:SetAttribute("KfsActionLoop", false)
		rig:SetAttribute("KfsActionHoldEnd", false)
	end
end

local function playBossRigAnim(
	clipName: string,
	looped: boolean,
	holdEnd: boolean?,
	startedAt: number?
)
	local rig = getBossRigModel()
	if rig == nil then
		return
	end
	ensureBossRigIdle(false)
	_bossActionSeq += 1
	rig:SetAttribute("KfsActionHoldEnd", holdEnd == true)
	rig:SetAttribute("KfsActionLoop", looped)
	rig:SetAttribute("KfsActionSpeed", 1)
	rig:SetAttribute("KfsActionStartedAt", startedAt or Workspace:GetServerTimeNow())
	rig:SetAttribute("KfsPauseBase", Workspace:GetAttribute("RoundPausedSeconds") or 0)
	rig:SetAttribute("KfsActionClip", clipName)
	rig:SetAttribute("KfsActionSeq", _bossActionSeq)
end

local function trySpawnAttackRig(
	rigName: string,
	actionName: string,
	mountCF: CFrame,
	duration: number,
	startedAt: number?
): boolean
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local folder = if assets ~= nil then assets:FindFirstChild("Boss66AttackRigs") else nil
	local template = if folder ~= nil then folder:FindFirstChild(rigName) else nil
	if template == nil or not template:IsA("Model") then
		return false
	end
	local clone = template:Clone()
	clone:PivotTo(mountCF)
	clone:SetAttribute("KfsAnimFolder", rigName .. "Animations")
	clone:SetAttribute("KfsLocoClip", "")
	clone:SetAttribute("KfsLocoSpeed", 1)
	clone:SetAttribute("KfsActionLoop", false)
	clone:SetAttribute("KfsActionHoldEnd", false)
	clone:SetAttribute("KfsActionSpeed", 1)
	clone:SetAttribute("KfsActionStartedAt", startedAt or Workspace:GetServerTimeNow())
	clone:SetAttribute("KfsPauseBase", Workspace:GetAttribute("RoundPausedSeconds") or 0)
	clone:SetAttribute("KfsActionClip", actionName)
	clone:SetAttribute("KfsActionSeq", 1)
	clone.Parent = ensureVfxFolder()
	task.delay(math.max(0.1, duration) + 0.2, function()
		if clone.Parent ~= nil then
			clone:Destroy()
		end
	end)
	return true
end

local function showScanSweepVfx(data: { [string]: any })
	local origins: { Vector3 } = if typeof(data.SourcePositions) == "table"
			and #data.SourcePositions > 0
		then data.SourcePositions
		else { getBossOrigin() }
	local turretNames: { string }? = if typeof(data.TurretNames) == "table"
		then data.TurretNames
		else nil
	local clipDuration = tonumber(data.ClipDuration) or 4
	local startedAt = tonumber(data.StartedAt) or Workspace:GetServerTimeNow()
	local sweepStart = tonumber(data.SweepStart) or 1
	local sweepEnd = tonumber(data.SweepEnd) or 3.2
	local retract = tonumber(data.Retract) or 3.6
	local pauseBase = tonumber(data.PauseBase) or Workspace:GetAttribute("RoundPausedSeconds") or 0
	local function elapsed(): number
		local paused =
			math.max(0, (tonumber(Workspace:GetAttribute("RoundPausedSeconds")) or 0) - pauseBase)
		return math.max(0, Workspace:GetServerTimeNow() - startedAt - paused)
	end
	if turretNames ~= nil then
		for i, _ in ipairs(turretNames) do
			local tPos = origins[i + 1] or origins[1]
			trySpawnAttackRig(
				"CeilingTurret66",
				"DeployAndSweep",
				Motion.Turret(tPos),
				clipDuration,
				startedAt
			)
		end
	end
	local beams = {}
	for idx, origin in ipairs(origins) do
		local part =
			spawnTempPart(Vector3.new(0.55, 0.55, 72), CFrame.new(origin), PALETTE.AlertRed, 0.45)
		part.Transparency = 1
		table.insert(beams, { part = part, origin = origin, turret = idx - 1 })
	end
	task.spawn(function()
		while true do
			local e = elapsed()
			if e >= retract or not _active then
				break
			end
			local visible = e >= sweepStart and e <= sweepEnd
			for _, beam in ipairs(beams) do
				local part: BasePart = beam.part
				if part.Parent ~= nil then
					if visible then
						local origin, dir
						if beam.turret > 0 then
							local tPos = origins[beam.turret + 1] or origins[1]
							origin, dir = Motion.OpticRay(Motion.Turret(tPos), e)
						else
							local center = Boss66Config.Coordinates.BossArena
							origin = beam.origin
							local delta = Vector3.new(center.X, origin.Y, center.Z) - origin
							dir = if delta.Magnitude > 0.01
								then delta.Unit
								else Vector3.new(0, 0, -1)
						end
						part.Transparency = 0.42
						part.CFrame = CFrame.lookAt(origin, origin + dir) * CFrame.new(0, 0, -36)
					else
						part.Transparency = 1
					end
				end
			end
			RunService.RenderStepped:Wait()
		end
		for _, beam in ipairs(beams) do
			if beam.part.Parent ~= nil then
				beam.part:Destroy()
			end
		end
	end)
	task.delay(sweepStart, function()
		if _active then
			AudioController.PlaySfx(
				"BossTurretSweep",
				{ Position = origins[1], VolumeScale = 0.92 }
			)
		end
	end)
end

local function showWallBladeTelegraph(data: { [string]: any })
	local cfg = Boss66Config.Attacks.WallBlade
	local duration = tonumber(data.Duration) or cfg.TelegraphSeconds
	local clipDuration = tonumber(data.ClipDuration) or cfg.DurationSeconds
	local startedAt = tonumber(data.StartedAt)
	local source = if typeof(data.SourcePosition) == "Vector3"
		then data.SourcePosition
		else getBossOrigin()
	local working = if typeof(data.WorkingPosition) == "Vector3"
		then data.WorkingPosition
		else Vector3.new(
			source.X,
			Boss66Config.Coordinates.BossArenaFloorY + cfg.WorkingHeight,
			source.Z
		)
	local forward = if typeof(data.Forward) == "Vector3"
		then Vector3.new(data.Forward.X, 0, data.Forward.Z)
		else Vector3.new(0, 0, 1)
	if forward.Magnitude < 0.01 then
		forward = Vector3.new(0, 0, 1)
	end
	forward = forward.Unit
	local radius = tonumber(data.Radius) or cfg.Range
	local half = math.rad(tonumber(data.ArcHalfAngleDeg) or cfg.ArcHalfAngleDeg)
	local right = Vector3.new(-forward.Z, 0, forward.X)
	local floorY = Boss66Config.Coordinates.BossArenaFloorY + 0.5
	local origin = Vector3.new(working.X, floorY, working.Z)
	AudioController.PlaySfx("BossHatchOpen", { Position = source, VolumeScale = 0.85 })
	trySpawnAttackRig(
		"WallBlade66",
		"WallLungeSwipe",
		CFrame.lookAt(
			Vector3.new(working.X, working.Y, working.Z),
			Vector3.new(working.X, working.Y, working.Z) + forward
		),
		clipDuration,
		startedAt
	)
	local segments = 12
	for i = 0, segments do
		local angle = -half + (2 * half) * (i / segments)
		local dir = (forward * math.cos(angle) + right * math.sin(angle)).Unit
		local beam = spawnTempPart(
			Vector3.new(0.55, 0.22, radius),
			CFrame.lookAt(origin, origin + dir) * CFrame.new(0, 0, -radius * 0.5),
			PALETTE.WarnYellow,
			0.7
		)
		TweenService:Create(
			beam,
			TweenInfo.new(duration, Enum.EasingStyle.Linear),
			{ Color = PALETTE.AlertRed, Transparency = 0.46 }
		):Play()
		task.delay(duration + 0.2, function()
			if beam.Parent ~= nil then
				beam:Destroy()
			end
		end)
	end
	local arc = spawnTempPart(
		Vector3.new(0.65, 0.22, 0.65),
		CFrame.new(origin + forward * radius),
		PALETTE.AlertRed,
		0.5
	)
	task.delay(duration + 0.2, function()
		if arc.Parent ~= nil then
			arc:Destroy()
		end
	end)
end

local function triggerCameraShake(intensity: number, duration: number)
	if Players.LocalPlayer:GetAttribute("IsSpectatorHost") == true then
		return
	end
	local cam = Workspace.CurrentCamera
	if cam == nil then
		return
	end
	task.spawn(function()
		local elapsed = 0
		while elapsed < duration do
			local dt = RunService.RenderStepped:Wait()
			elapsed += dt
			local falloff = math.max(0, 1 - elapsed / duration)
			local offset = Vector3.new(
				(math.random() - 0.5) * 2 * intensity * falloff,
				(math.random() - 0.5) * 2 * intensity * falloff,
				0
			)
			cam.CFrame = cam.CFrame * CFrame.new(offset)
		end
	end)
end

local function showTentacleSlamTelegraph(
	pos: Vector3,
	radius: number,
	duration: number,
	sourceType: string?,
	sourcePos: Vector3?
)
	local origin = if sourcePos ~= nil then sourcePos else getBossOrigin()
	if sourceType == "FloorHatch" or sourceType == "WallHatch" then
		local rigName = if sourceType == "WallHatch" then "WallBlade66" else "FloorHammer66"
		local actionName = if sourceType == "WallHatch" then "WallLungeSwipe" else "EmergeAndSlam"
		local floorY = Boss66Config.Coordinates.BossArenaFloorY
		local center = Boss66Config.Coordinates.BossArena
		local spawnCF: CFrame
		if sourceType == "WallHatch" then
			local mountPos = Vector3.new(origin.X, floorY + 4.5, origin.Z)
			spawnCF = CFrame.lookAt(mountPos, Vector3.new(center.X, mountPos.Y, center.Z))
		else
			local mountPos = Vector3.new(origin.X, floorY + 0.163, origin.Z)
			spawnCF = CFrame.lookAt(mountPos, Vector3.new(pos.X, mountPos.Y, pos.Z))
		end
		AudioController.PlaySfx("BossHatchOpen", { Position = origin, VolumeScale = 0.85 })
		local spawned = trySpawnAttackRig(rigName, actionName, spawnCF, duration + 1.8)
		if not spawned then
			-- Grounded fallback: glowing hatch rim + rising hammer/blade sweep toward target
			local hatchSize = if sourceType == "WallHatch"
				then Vector3.new(4.8, 4.8, 0.35)
				else Vector3.new(4.4, 0.35, 4.4)
			local hatchRim = spawnTempPart(hatchSize, spawnCF, PALETTE.WarnYellow, 0.35)
			local dir = (pos - origin)
			local len = math.max(2, dir.Magnitude)
			local beamSize = if sourceType == "WallHatch"
				then Vector3.new(3.2, 0.35, 1.5)
				else Vector3.new(1.8, 1.8, 1.5)
			local arm = spawnTempPart(
				beamSize,
				CFrame.lookAt(origin, pos),
				if sourceType == "WallHatch"
					then Color3.fromRGB(220, 226, 236)
					else Color3.fromRGB(220, 120, 50),
				0.2
			)
			TweenService
				:Create(
					arm,
					TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
					{
						Size = Vector3.new(beamSize.X, beamSize.Y, len),
						CFrame = CFrame.lookAt(origin, pos) * CFrame.new(0, 0, -len * 0.5),
					}
				)
				:Play()
			task.delay(duration + 0.35, function()
				if hatchRim.Parent ~= nil then
					hatchRim:Destroy()
				end
				if arm.Parent ~= nil then
					arm:Destroy()
				end
			end)
		end
	end

	local ringY = Boss66Config.Coordinates.BossArenaFloorY + 0.4
	local ringPos = Vector3.new(pos.X, ringY, pos.Z)
	local outer = spawnTempPart(
		Vector3.new(0.25, radius * 2, radius * 2),
		CFrame.new(ringPos) * CFrame.Angles(0, 0, math.pi * 0.5),
		PALETTE.AlertRed,
		0.72
	)
	outer.Shape = Enum.PartType.Cylinder

	local fill = spawnTempPart(
		Vector3.new(0.32, 0.8, 0.8),
		CFrame.new(ringPos) * CFrame.Angles(0, 0, math.pi * 0.5),
		PALETTE.WarnYellow,
		0.38
	)
	fill.Shape = Enum.PartType.Cylinder
	TweenService:Create(
		fill,
		TweenInfo.new(duration, Enum.EasingStyle.Linear),
		{ Size = Vector3.new(0.32, radius * 2, radius * 2), Color = PALETTE.AlertRed }
	):Play()

	task.delay(duration + 0.12, function()
		if outer.Parent ~= nil then
			outer:Destroy()
		end
		if fill.Parent ~= nil then
			fill:Destroy()
		end
	end)
end

local function showFloorHammerImpact(pos: Vector3, radius: number)
	triggerCameraShake(1.15, 0.38)
	AudioController.PlaySfx("BossHammerSlam", {
		Position = pos,
		VolumeScale = 0.95,
	})
	local ring = spawnTempPart(
		Vector3.new(0.5, 2, 2),
		CFrame.new(pos.X, Boss66Config.Coordinates.BossArenaFloorY + 0.55, pos.Z)
			* CFrame.Angles(0, 0, math.pi * 0.5),
		Color3.fromRGB(255, 180, 90),
		0.15
	)
	ring.Shape = Enum.PartType.Cylinder
	TweenService:Create(
		ring,
		TweenInfo.new(0.45, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
		{ Size = Vector3.new(0.5, radius * 2.4, radius * 2.4), Transparency = 1 }
	):Play()
	task.delay(0.5, function()
		if ring.Parent ~= nil then
			ring:Destroy()
		end
	end)
end

local function showWallBladeSwipeFlash(
	sourcePos: Vector3,
	forward: Vector3,
	range: number,
	workingPos: Vector3?
)
	triggerCameraShake(0.65, 0.22)
	AudioController.PlaySfx("BossBladeSwipe", {
		Position = sourcePos,
		VolumeScale = 0.92,
	})
	local arcY = Boss66Config.Coordinates.BossArenaFloorY + 4.5
	if workingPos ~= nil then
		arcY = workingPos.Y
	end
	local origin = Vector3.new(sourcePos.X, arcY, sourcePos.Z)
	local slash = spawnTempPart(
		Vector3.new(range * 1.4, 0.5, 2.2),
		CFrame.lookAt(origin, origin + forward) * CFrame.new(0, 0, -range * 0.55),
		Color3.fromRGB(255, 224, 175),
		0.2
	)
	TweenService:Create(
		slash,
		TweenInfo.new(0.32, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Transparency = 1 }
	):Play()
	task.delay(0.38, function()
		if slash.Parent ~= nil then
			slash:Destroy()
		end
	end)
end

local function showTentacleSlamImpact(pos: Vector3, radius: number)
	AudioController.PlaySfx("FirecrackerBlast", {
		Position = pos,
		VolumeScale = 0.45,
		PlaybackSpeed = 0.65,
	})
	local flash = spawnTempPart(
		Vector3.new(0.6, radius * 2.1, radius * 2.1),
		CFrame.new(pos.X, Boss66Config.Coordinates.BossArenaFloorY + 0.6, pos.Z)
			* CFrame.Angles(0, 0, math.pi * 0.5),
		Color3.fromRGB(255, 190, 120),
		0.2
	)
	flash.Shape = Enum.PartType.Cylinder
	TweenService:Create(
		flash,
		TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Transparency = 1 }
	):Play()
	task.delay(0.5, function()
		if flash.Parent ~= nil then
			flash:Destroy()
		end
	end)
end

local function resolveSegmentPart(segmentIndex: number, segmentName: string?): BasePart?
	local name = if segmentName ~= nil and segmentName ~= ""
		then segmentName
		else Boss66Config.Scene.FloorSegments[segmentIndex]
	if name == nil then
		return nil
	end
	return findBasePartByName(name)
end

local function showSectorSurgeTelegraph(
	segmentIndex: number,
	segmentName: string?,
	duration: number,
	data: { [string]: any }?
)
	local floorY = Boss66Config.Coordinates.BossArenaFloorY + 0.55
	local surge = Boss66Config.Attacks.SectorSurge
	local frame = Motion.SurgeFrame(segmentIndex)
	local inner = surge.InnerRadius
	local outer = surge.OuterRadius
	local half = math.rad(surge.HalfAngle)
	local created = {}
	for i = 0, 10 do
		local angle = -half + (2 * half) * (i / 10)
		for _, r in ipairs({
			inner + (outer - inner) * 0.33,
			inner + (outer - inner) * 0.68,
			outer - 0.8,
		}) do
			local localPos = Vector3.new(r * math.sin(angle), 0, -r * math.cos(angle))
			local world = frame:PointToWorldSpace(localPos)
			local cf = CFrame.new(Vector3.new(world.X, floorY, world.Z))
				* CFrame.Angles(0, math.atan2(math.sin(angle), math.cos(angle)), 0)
			local bar = spawnTempPart(
				Vector3.new(2.0, 0.25, 2.0),
				cf,
				if data ~= nil then PALETTE.Amber else PALETTE.WarnYellow,
				0.58
			)
			table.insert(created, bar)
		end
	end
	if data ~= nil and typeof(data.SocketPosition) == "Vector3" then
		local sPos = data.SocketPosition :: Vector3
		local marker = spawnTempPart(
			Vector3.new(1.8, 6, 1.8),
			CFrame.new(sPos + Vector3.new(0, 3, 0)),
			PALETTE.SparkBlue,
			0.4
		)
		table.insert(created, marker)
	end
	for _, part in ipairs(created) do
		TweenService:Create(
			part,
			TweenInfo.new(duration, Enum.EasingStyle.Linear),
			{ Color = PALETTE.AlertRed, Transparency = 0.3 }
		):Play()
		task.delay(duration + 0.15, function()
			if part.Parent ~= nil then
				part:Destroy()
			end
		end)
	end
	if #created == 0 then
		return
	end
	local seg = resolveSegmentPart(segmentIndex, segmentName)
	if seg ~= nil then
		local marker = spawnTempPart(
			Vector3.new(seg.Size.X, 0.35, seg.Size.Z),
			seg.CFrame + Vector3.new(0, seg.Size.Y * 0.5 + 0.25, 0),
			PALETTE.Amber,
			0.62
		)
		table.insert(created, marker)
		task.delay(duration + 0.15, function()
			if marker.Parent ~= nil then
				marker:Destroy()
			end
		end)
	end
end

local function showSectorSurgeDischarge(segmentIndex: number, segmentName: string?)
	local seg = resolveSegmentPart(segmentIndex, segmentName)
	local pos: Vector3
	local size: Vector3
	local cf: CFrame
	if seg ~= nil then
		pos = seg.Position
		size = Vector3.new(seg.Size.X, 1.2, seg.Size.Z)
		cf = seg.CFrame + Vector3.new(0, seg.Size.Y * 0.5 + 0.6, 0)
	else
		local center = Boss66Config.Coordinates.BossArena
		local angle = ((segmentIndex - 0.5) / 3) * math.pi * 2
		pos = Vector3.new(
			center.X + math.cos(angle) * 24,
			Boss66Config.Coordinates.BossArenaFloorY + 0.8,
			center.Z + math.sin(angle) * 24
		)
		size = Vector3.new(1.0, 32, 32)
		cf = CFrame.new(pos) * CFrame.Angles(0, 0, math.pi * 0.5)
	end
	local bolt = spawnTempPart(size, cf, PALETTE.SparkBlue, 0.15)
	if seg == nil then
		bolt.Shape = Enum.PartType.Cylinder
	end
	AudioController.PlaySfx("BossSurgeDischarge", { Position = pos, VolumeScale = 0.95 })
	TweenService:Create(
		bolt,
		TweenInfo.new(0.42, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Transparency = 1 }
	):Play()
	task.delay(0.45, function()
		if bolt.Parent ~= nil then
			bolt:Destroy()
		end
	end)
end

local function applyFestiveAtmosphere()
	if _festivalApplied then
		return
	end
	_festivalApplied = true

	-- Warm any lights under FestivalLights in BossArena66
	local arena = Workspace:FindFirstChild(Boss66Config.Scene.ArenaName, true)
	if arena ~= nil then
		for _, desc in ipairs(arena:GetDescendants()) do
			if desc:IsA("Light") then
				local parentName = if desc.Parent ~= nil then desc.Parent.Name else ""
				if
					string.find(parentName, "Festival") ~= nil
					or string.find(desc.Name, "Festival") ~= nil
				then
					desc.Enabled = true
					desc.Color = PALETTE.FestiveGold
					desc.Brightness = math.min(math.max(desc.Brightness, 1.0), 1.2)
				elseif desc.Color.R > 0.7 and desc.Color.G < 0.35 then
					TweenService:Create(
						desc,
						TweenInfo.new(1.2),
						{ Color = PALETTE.FestiveGold, Brightness = 0.85 }
					):Play()
				end
			end
		end
	end

	-- Snow / confetti falling from the open ceiling hatch
	local hatch = findBasePartByName("CeilingHatchOpening")
	local topPos = if hatch ~= nil
		then hatch.Position
		else Vector3.new(
			Boss66Config.Coordinates.BossArena.X,
			Boss66Config.Coordinates.BossArenaCeilingY - 1,
			Boss66Config.Coordinates.BossArena.Z
		)

	if _snowAnchor ~= nil and _snowAnchor.Parent ~= nil then
		_snowAnchor:Destroy()
	end
	local anchor = Instance.new("Part")
	anchor.Name = "Boss66SnowSource"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.CastShadow = false
	anchor.Transparency = 1
	anchor.Size = Vector3.new(14, 1, 14)
	anchor.Position = topPos
	anchor.Parent = ensureVfxFolder()
	_snowAnchor = anchor

	local snow = Instance.new("ParticleEmitter")
	snow.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
		ColorSequenceKeypoint.new(0.6, PALETTE.FestiveGold),
		ColorSequenceKeypoint.new(1, PALETTE.SparkBlue),
	})
	snow.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.25),
		NumberSequenceKeypoint.new(1, 0.12),
	})
	snow.Lifetime = NumberRange.new(4.5, 7.0)
	snow.Rate = 26
	snow.Speed = NumberRange.new(4, 9)
	snow.SpreadAngle = Vector2.new(25, 25)
	snow.EmissionDirection = Enum.NormalId.Bottom
	snow.LightEmission = 0.65
	snow.Parent = anchor
end

local function clearVfx()
	if _snowAnchor ~= nil and _snowAnchor.Parent ~= nil then
		_snowAnchor:Destroy()
		_snowAnchor = nil
	end
	_festivalApplied = false
	local folder = Workspace:FindFirstChild("Boss66ClientVFX")
	if folder ~= nil then
		folder:Destroy()
	end
end

-- ---------------------------------------------------------------------------
-- UI refresh & builder
-- ---------------------------------------------------------------------------

local function updateHud()
	if _bossBarFrame == nil then
		return
	end
	if Workspace:GetAttribute("TrueFinaleActive") == true then
		_bossBarFrame.Visible = false
		if _bannerLabel ~= nil then
			_bannerLabel.Visible = false
		end
		if _relayPanel ~= nil then
			_relayPanel.Visible = false
		end
		if _antivirusBtn ~= nil then
			_antivirusBtn.Visible = false
		end
		return
	end
	local showBar = _active or _completed
	_bossBarFrame.Visible = showBar

	if _hpFill ~= nil then
		local ratio = math.clamp(if _maxHp > 0 then _hp / _maxHp else 0, 0, 1)
		TweenService:Create(
			_hpFill,
			TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Size = UDim2.fromScale(ratio, 1) }
		):Play()
		_hpFill.BackgroundColor3 = if _completed
			then PALETTE.GlowGreen
			elseif _stunned then PALETTE.Amber
			else PALETTE.AlertRed
	end

	if _titleLabel ~= nil then
		if _completed then
			_titleLabel.Text = "ВИРУС УДАЛЁН · С НОВЫМ 2027 ГОДОМ!"
			_titleLabel.TextColor3 = PALETTE.FestiveGold
		elseif _stunned then
			_titleLabel.Text = "ДЕЖУРНЫЙ №66 · ПЕРЕГРУЗКА"
			_titleLabel.TextColor3 = PALETTE.Amber
		else
			_titleLabel.Text = string.format(
				"ДЕЖУРНЫЙ №66 · ФАЗА %d: %s",
				math.max(1, _phase),
				_phaseTitle
			)
			_titleLabel.TextColor3 = PALETTE.Cream
		end
	end

	for i, pip in ipairs(_phasePips) do
		if _completed or i < _phase then
			pip.BackgroundColor3 = PALETTE.GlowGreen
		elseif i == _phase then
			pip.BackgroundColor3 = PALETTE.AlertRed
		else
			pip.BackgroundColor3 = PALETTE.Steel
		end
	end

	local nodesActive = countTrue(_nodes)
	if _objectiveLabel ~= nil then
		_objectiveLabel.Visible = false
		_objectiveLabel.Text = ""
	end

	local downed = isLocalDowned()
	if _relayPanel ~= nil then
		_relayPanel.Visible = _active and not _stunned and _phase == 2 and not downed
		for i, btn in ipairs(_relayButtons) do
			local done = _relays[i] == true
			btn.BackgroundColor3 = if done then Color3.fromRGB(36, 118, 62) else PALETTE.Steel
			btn.Text = if done
				then string.format("РЕЛЕ %d ✓", i)
				else string.format("СБРОС %d", i)
		end
	end

	if _antivirusBtn ~= nil then
		_antivirusBtn.Visible = _active
			and not _stunned
			and _phase == 3
			and nodesActive >= _nodesRequired
			and not downed
	end
end

local function buildGui(playerGui: PlayerGui)
	local existing = playerGui:FindFirstChild("Boss66UI")
	if existing ~= nil then
		existing:Destroy()
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "Boss66UI"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 22
	gui.Parent = playerGui
	_trove:Add(gui)

	-- Compact top boss bar (decluttered: hints come from Dezhurny via PA speakers)
	local bar = Instance.new("Frame")
	bar.Name = "BossBarFrame"
	bar.Visible = false
	bar.AnchorPoint = Vector2.new(0.5, 0)
	bar.Position = UDim2.fromScale(0.5, 0.015)
	bar.Size = UDim2.fromScale(0.44, 0.072)
	bar.BackgroundColor3 = PALETTE.FrameBg
	bar.BackgroundTransparency = 0.14
	bar.BorderSizePixel = 0
	bar.Parent = gui
	addCorner(bar, 10)
	addStroke(bar, PALETTE.Amber, 2)
	local barSize = Instance.new("UISizeConstraint")
	barSize.MaxSize = Vector2.new(420, 52)
	barSize.Parent = bar
	_bossBarFrame = bar

	local title = Instance.new("TextLabel")
	title.Name = "BossTitle"
	title.Position = UDim2.fromScale(0.03, 0.08)
	title.Size = UDim2.fromScale(0.74, 0.42)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.Code
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.TextScaled = true
	title.TextColor3 = PALETTE.Cream
	title.Text = "ДЕЖУРНЫЙ №66"
	title.Parent = bar
	addTextConstraint(title, 10, 16)
	_titleLabel = title

	-- 3 phase pips top-right
	_phasePips = {}
	for i = 1, 3 do
		local pip = Instance.new("Frame")
		pip.Name = "PhasePip_" .. tostring(i)
		pip.Position = UDim2.fromScale(0.80 + (i - 1) * 0.062, 0.16)
		pip.Size = UDim2.fromScale(0.048, 0.26)
		pip.BackgroundColor3 = PALETTE.Steel
		pip.BorderSizePixel = 0
		pip.Parent = bar
		addCorner(pip, 4)
		table.insert(_phasePips, pip)
	end

	local hpTrack = Instance.new("Frame")
	hpTrack.Name = "HpTrack"
	hpTrack.Position = UDim2.fromScale(0.03, 0.56)
	hpTrack.Size = UDim2.fromScale(0.94, 0.30)
	hpTrack.BackgroundColor3 = Color3.fromRGB(40, 34, 32)
	hpTrack.BorderSizePixel = 0
	hpTrack.Parent = bar
	addCorner(hpTrack, 6)

	local hpFill = Instance.new("Frame")
	hpFill.Name = "HpFill"
	hpFill.Size = UDim2.fromScale(1, 1)
	hpFill.BackgroundColor3 = PALETTE.AlertRed
	hpFill.BorderSizePixel = 0
	hpFill.Parent = hpTrack
	addCorner(hpFill, 6)
	_hpFill = hpFill

	local objLbl = Instance.new("TextLabel")
	objLbl.Name = "Objective"
	objLbl.Visible = false
	objLbl.Position = UDim2.fromScale(0.03, 0.68)
	objLbl.Size = UDim2.fromScale(0.94, 0.28)
	objLbl.BackgroundTransparency = 1
	objLbl.Font = Enum.Font.GothamBold
	objLbl.TextScaled = true
	objLbl.TextColor3 = PALETTE.Amber
	objLbl.Text = ""
	objLbl.Parent = bar
	addTextConstraint(objLbl, 9, 14)
	_objectiveLabel = objLbl

	-- Dialogue / event banner
	local banner = Instance.new("TextLabel")
	banner.Name = "BossBanner"
	banner.Visible = false
	banner.AnchorPoint = Vector2.new(0.5, 0)
	banner.Position = UDim2.fromScale(0.5, 0.145)
	banner.Size = UDim2.fromScale(0.52, 0.075)
	banner.BackgroundColor3 = PALETTE.FrameBg
	banner.BackgroundTransparency = 0.14
	banner.Font = Enum.Font.GothamBold
	banner.TextScaled = true
	banner.TextWrapped = true
	banner.TextColor3 = PALETTE.Cream
	banner.Text = ""
	banner.Parent = gui
	addCorner(banner, 8)
	addStroke(banner, PALETTE.AlertRed, 2)
	addTextConstraint(banner, 10, 16)
	local bannerSize = Instance.new("UISizeConstraint")
	bannerSize.MaxSize = Vector2.new(520, 60)
	bannerSize.Parent = banner
	_bannerLabel = banner

	-- Phase 2 tactile relay panel (positioned above jump button, right-center)
	local relayPanel = Instance.new("Frame")
	relayPanel.Name = "RelayPanel"
	relayPanel.Visible = false
	relayPanel.AnchorPoint = Vector2.new(1, 0.5)
	relayPanel.Position = UDim2.fromScale(0.97, 0.48)
	relayPanel.Size = UDim2.fromScale(0.24, 0.34)
	relayPanel.BackgroundColor3 = PALETTE.FrameBg
	relayPanel.BackgroundTransparency = 0.1
	relayPanel.BorderSizePixel = 0
	relayPanel.Parent = gui
	addCorner(relayPanel, 10)
	addStroke(relayPanel, PALETTE.Amber, 2)
	local relayRatio = Instance.new("UIAspectRatioConstraint")
	relayRatio.AspectRatio = 0.9
	relayRatio.DominantAxis = Enum.DominantAxis.Height
	relayRatio.Parent = relayPanel
	_relayPanel = relayPanel

	local relayTitle = Instance.new("TextLabel")
	relayTitle.Position = UDim2.fromScale(0.06, 0.04)
	relayTitle.Size = UDim2.fromScale(0.88, 0.16)
	relayTitle.BackgroundTransparency = 1
	relayTitle.Font = Enum.Font.Code
	relayTitle.TextScaled = true
	relayTitle.TextColor3 = PALETTE.Amber
	relayTitle.Text = "СБРОС РЕЛЕ"
	relayTitle.Parent = relayPanel
	addTextConstraint(relayTitle, 10, 15)

	_relayButtons = {}
	for i = 1, 3 do
		local btn = Instance.new("TextButton")
		btn.Name = "RelayBtn_" .. tostring(i)
		btn.Position = UDim2.fromScale(0.08, 0.22 + (i - 1) * 0.25)
		btn.Size = UDim2.fromScale(0.84, 0.21)
		btn.BackgroundColor3 = PALETTE.Steel
		btn.Font = Enum.Font.GothamBlack
		btn.TextScaled = true
		btn.TextColor3 = PALETTE.Cream
		btn.Text = string.format("СБРОС %d", i)
		btn.Parent = relayPanel
		addCorner(btn, 8)
		addStroke(btn, PALETTE.Amber, 1.5)
		addTextConstraint(btn, 10, 15)
		local idx = i
		_trove:Connect(btn.Activated, function()
			AudioController.PlaySfx("ButtonClick", { VolumeScale = 0.55 })
			sendAction({ Kind = "ToggleRelay", Index = idx })
		end)
		table.insert(_relayButtons, btn)
	end

	-- Phase 3 final antivirus button
	local antiBtn = Instance.new("TextButton")
	antiBtn.Name = "AntivirusButton"
	antiBtn.Visible = false
	antiBtn.AnchorPoint = Vector2.new(0.5, 1)
	antiBtn.Position = UDim2.fromScale(0.5, 0.86)
	antiBtn.Size = UDim2.fromScale(0.56, 0.11)
	antiBtn.BackgroundColor3 = PALETTE.AlertRed
	antiBtn.Font = Enum.Font.GothamBlack
	antiBtn.TextScaled = true
	antiBtn.TextColor3 = PALETTE.Cream
	antiBtn.Text = Boss66Config.Texts.FinalButton
	antiBtn.Parent = gui
	addCorner(antiBtn, 12)
	addStroke(antiBtn, PALETTE.WarnYellow, 3)
	addTextConstraint(antiBtn, 11, 20)
	local antiMin = Instance.new("UISizeConstraint")
	antiMin.MinSize = Vector2.new(210, 48)
	antiMin.Parent = antiBtn
	_antivirusBtn = antiBtn

	_trove:Connect(antiBtn.Activated, function()
		AudioController.PlaySfx("TurbineSyncLock", { VolumeScale = 0.7 })
		sendAction({ Kind = "PressAntivirus" })
	end)
end

-- ---------------------------------------------------------------------------
-- Server event handler
-- ---------------------------------------------------------------------------

local function applySnapshot(data: { [string]: any })
	if typeof(data.Active) == "boolean" then
		_active = data.Active
	end
	if typeof(data.Stunned) == "boolean" then
		_stunned = data.Stunned
	end
	if typeof(data.Completed) == "boolean" then
		_completed = data.Completed
	end
	if typeof(data.Phase) == "number" then
		_phase = data.Phase
	end
	if typeof(data.PhaseTitle) == "string" then
		_phaseTitle = data.PhaseTitle
	end
	if typeof(data.Hp) == "number" then
		_hp = data.Hp
	end
	if typeof(data.MaxHp) == "number" then
		_maxHp = data.MaxHp
	end
	if typeof(data.NodesRequired) == "number" then
		_nodesRequired = data.NodesRequired
	end
	if typeof(data.Nodes) == "table" then
		for i = 1, 3 do
			_nodes[i] = data.Nodes[i] == true
		end
	end
	if typeof(data.Relays) == "table" then
		for i = 1, 3 do
			_relays[i] = data.Relays[i] == true
		end
	end
	if typeof(data.Phase3WindowEndsAt) == "number" then
		_phase3EndsAt = data.Phase3WindowEndsAt
	else
		_phase3EndsAt = nil
	end
end

local _clawSeq = 0

local function applyPhaseArenaLighting(phaseIndex: number)
	local map = Workspace:FindFirstChild(Boss66Config.Scene.MapName)
	local arena = if map ~= nil then map:FindFirstChild(Boss66Config.Scene.ArenaName) else nil
	if arena == nil then
		return
	end
	local targetRed = if phaseIndex <= 0
		then 0
		elseif phaseIndex == 1 then 0.55
		elseif phaseIndex == 2 then 1.05
		else 1.55
	for _, d in ipairs(arena:GetDescendants()) do
		if
			d:IsA("PointLight")
			and d.Parent ~= nil
			and string.sub(d.Parent.Name, 1, 13) == "EmergencyRed_"
		then
			TweenService:Create(
				d,
				TweenInfo.new(0.8, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
				{ Brightness = targetRed }
			):Play()
		end
	end
end

-- ---------------------------------------------------------------------------
-- Fake New Year Room Gift-Trap Cutscene
-- ---------------------------------------------------------------------------

local function sampleCutsceneCamera(t: number): (CFrame, number)
	local beats = Boss66Config.Cutscene.Beats
	local beat = beats[1]
	for _, def in ipairs(beats) do
		if t >= def.Start then
			beat = def
		end
	end
	local keys = beat.CameraKeyframes
	local count = #keys
	if count == 0 then
		return CFrame.new(), 70
	end
	local index = 1
	for i, key in ipairs(keys) do
		if t >= key.Time then
			index = i
		end
	end
	local cur = keys[index]
	if index >= count then
		return cur.CFrame, cur.Fov
	end
	local nextKey = keys[index + 1]
	if nextKey.Cut then
		return cur.CFrame, cur.Fov
	end
	local span = nextKey.Time - cur.Time
	local alpha = if span > 0 then math.clamp((t - cur.Time) / span, 0, 1) else 1
	return cur.CFrame:Lerp(nextKey.CFrame, alpha), cur.Fov + (nextKey.Fov - cur.Fov) * alpha
end

local function getCutsceneClip(clipName: string): KeyframePoseSampler.Clip?
	local cached = _cutsceneClipCache[clipName]
	if cached ~= nil then
		return cached
	end
	local folder = ReplicatedStorage:FindFirstChild(Boss66Config.Cutscene.AnimationsFolder)
	local kfs = if folder ~= nil then folder:FindFirstChild(clipName) else nil
	if kfs == nil or not kfs:IsA("KeyframeSequence") then
		return nil
	end
	local okParse, parsed = pcall(KeyframePoseSampler.parse, kfs)
	if not okParse or parsed == nil or next(parsed.Tracks) == nil then
		return nil
	end
	if parsed.Loop then
		KeyframePoseSampler.closeCycle(parsed)
	end
	_cutsceneClipCache[clipName] = parsed
	return parsed
end

local function stopCutsceneTrack(key: string)
	local actor = _cutsceneActors[key]
	if actor == nil then
		return
	end
	_cutsceneActors[key] = nil
	KeyframePoseSampler.reset(actor.Joints)
end

local function stopCutsceneTracks()
	local keys: { string } = {}
	for key in pairs(_cutsceneActors) do
		table.insert(keys, key)
	end
	for _, key in ipairs(keys) do
		stopCutsceneTrack(key)
	end
	table.clear(_cutsceneActors)
end

local function playCutsceneClip(
	char: Model?,
	clipName: string,
	looped: boolean,
	key: string
): boolean
	if char == nil or char.Parent == nil then
		return false
	end
	local clip = getCutsceneClip(clipName)
	if clip == nil or char.Parent == nil then
		return false
	end
	local joints = KeyframePoseSampler.collectR15Joints(char, clip.Tracks)
	if next(joints) == nil then
		return false
	end
	stopCutsceneTrack(key)
	_cutsceneActors[key] = {
		Char = char,
		Joints = joints,
		Clip = clip,
		Elapsed = 0,
		Looped = looped,
	}
	KeyframePoseSampler.apply(joints, clip, 0)
	return true
end

local function sampleCutsceneActors(dt: number)
	if next(_cutsceneActors) == nil then
		return
	end
	local paused = Workspace:GetAttribute("Paused") == true
	local step = if paused then 0 else math.clamp(dt, 0, 0.1)
	local stale: { string } = {}
	for key, actor in pairs(_cutsceneActors) do
		if actor.Char.Parent == nil then
			table.insert(stale, key)
		else
			if actor.Looped then
				actor.Elapsed = (actor.Elapsed + step) % actor.Clip.Length
			else
				actor.Elapsed = math.min(actor.Elapsed + step, actor.Clip.Length)
			end
			KeyframePoseSampler.apply(actor.Joints, actor.Clip, actor.Elapsed)
		end
	end
	for _, key in ipairs(stale) do
		stopCutsceneTrack(key)
	end
end

local function restoreCutsceneCamera()
	if not _cutsceneCameraHijacked then
		return
	end
	_cutsceneCameraHijacked = false
	local camera = Workspace.CurrentCamera
	if camera ~= nil then
		camera.CameraType = Enum.CameraType.Custom
		if _cutsceneOriginalFov ~= nil then
			camera.FieldOfView = _cutsceneOriginalFov
		end
	end
	_cutsceneOriginalFov = nil
end

local function findFinaleRoom(): Instance?
	local map = Workspace:FindFirstChild(Boss66Config.Scene.MapName)
	local room = if map ~= nil then map:FindFirstChild(Boss66Config.Scene.FinaleRoomName) else nil
	if room ~= nil then
		return room
	end
	return Workspace:FindFirstChild(Boss66Config.Scene.FinaleRoomName, true)
end

local function flickerRoomLightsRed(trove: any)
	local room = findFinaleRoom()
	if room == nil then
		return
	end
	local lights: { any } = {}
	for _, desc in ipairs(room:GetDescendants()) do
		if desc:IsA("PointLight") or desc:IsA("SpotLight") or desc:IsA("SurfaceLight") then
			table.insert(lights, desc)
		end
	end
	if #lights == 0 then
		return
	end
	local saved: { [any]: { Color: Color3, Brightness: number, Enabled: boolean } } = {}
	for _, light in ipairs(lights) do
		saved[light] = {
			Color = light.Color,
			Brightness = light.Brightness,
			Enabled = light.Enabled,
		}
	end
	local function restoreLights()
		for light, state in pairs(saved) do
			if light.Parent ~= nil then
				light.Color = state.Color
				light.Brightness = state.Brightness
				light.Enabled = state.Enabled
			end
		end
	end
	trove:Add(restoreLights)
	trove:Add(task.spawn(function()
		local red = PALETTE.AlertRed
		local endAt = os.clock() + 1.5
		local on = true
		while os.clock() < endAt and _cutsceneTrove == trove do
			for _, light in ipairs(lights) do
				if light.Parent ~= nil then
					local state = saved[light]
					light.Enabled = true
					light.Color = if on then red else state.Color
					light.Brightness = if on
						then math.max(state.Brightness, 2.2)
						else state.Brightness
				end
			end
			on = not on
			task.wait(if on then 0.07 else 0.1)
		end
		restoreLights()
	end))
end

local function startCutsceneFall()
	local trove = _cutsceneTrove
	if trove == nil then
		return
	end
	local fallClip = Boss66Config.Cutscene.Drop.FallClip
	for userId in pairs(_cutsceneSlots) do
		local player = Players:GetPlayerByUserId(userId)
		if player ~= nil and player:GetAttribute("IsSpectatorHost") ~= true then
			local char = player.Character
			if char ~= nil then
				stopCutsceneTrack("slot:" .. tostring(userId))
				local fallChar = char
				local key = "fall:" .. tostring(userId)
				task.spawn(function()
					if _cutsceneTrove ~= trove then
						return
					end
					playCutsceneClip(fallChar, fallClip, true, key)
				end)
			end
		end
	end
end

local function playCutsceneLand()
	local landClip = Boss66Config.Cutscene.Drop.LandClip
	for userId in pairs(_cutsceneSlots) do
		local player = Players:GetPlayerByUserId(userId)
		if player ~= nil and player:GetAttribute("IsSpectatorHost") ~= true then
			local char = player.Character
			if char ~= nil then
				stopCutsceneTrack("fall:" .. tostring(userId))
				local landChar = char
				local key = "land:" .. tostring(userId)
				playCutsceneClip(landChar, landClip, false, key)
			end
		end
	end
end

local function endTrapCutscene()
	local trove = _cutsceneTrove
	_cutsceneTrove = nil
	restoreCutsceneCamera()
	stopCutsceneTracks()
	local player = Players.LocalPlayer
	local activeAttribute = Boss66Config.Cutscene.ActiveAttribute
	if player ~= nil and player:GetAttribute(activeAttribute) == true then
		player:SetAttribute(activeAttribute, false)
	end
	if trove ~= nil then
		trove:Clean()
	end
end

local function startTrapCutscene(data: { [string]: any })
	endTrapCutscene()
	local localPlayer = Players.LocalPlayer
	local cfg = Boss66Config.Cutscene
	local markers = cfg.Markers
	local slots = if typeof(data.Slots) == "table" then data.Slots :: { [any]: any } else {}
	local startedAt = tonumber(data.StartedAt) or Workspace:GetServerTimeNow()
	local trove = Trove.new()
	_cutsceneTrove = trove
	table.clear(_cutsceneSlots)

	trove:Add(function()
		restoreCutsceneCamera()
		if _cutsceneTrove == trove then
			_cutsceneTrove = nil
		end
	end)

	type SlotEntry = { Target: Player, SlotIndex: number }
	local entries: { SlotEntry } = {}
	for key, value in pairs(slots) do
		local userId = tonumber(key)
		local slotIndex = tonumber(value)
		if userId ~= nil and slotIndex ~= nil then
			_cutsceneSlots[userId] = slotIndex
			local target = Players:GetPlayerByUserId(userId)
			if target ~= nil and target:GetAttribute("IsSpectatorHost") ~= true then
				table.insert(entries, { Target = target, SlotIndex = slotIndex })
			end
		end
	end

	local isSpectator = localPlayer:GetAttribute("IsSpectatorHost") == true
	local localSlot = _cutsceneSlots[localPlayer.UserId]
	if not isSpectator and localSlot ~= nil then
		localPlayer:SetAttribute(cfg.ActiveAttribute, true)
		local camera = Workspace.CurrentCamera
		if camera ~= nil then
			_cutsceneCameraHijacked = true
			_cutsceneOriginalFov = camera.FieldOfView
			camera.CameraType = Enum.CameraType.Scriptable
			local cf, fov = sampleCutsceneCamera(0)
			camera.CFrame = cf
			camera.FieldOfView = fov
			trove:Connect(RunService.RenderStepped, function()
				local cam = Workspace.CurrentCamera
				if cam == nil then
					return
				end
				if cam.CameraType ~= Enum.CameraType.Scriptable then
					cam.CameraType = Enum.CameraType.Scriptable
				end
				local elapsed = math.max(0, Workspace:GetServerTimeNow() - startedAt)
				local targetCF, targetFov = sampleCutsceneCamera(elapsed)
				cam.CFrame = targetCF
				cam.FieldOfView = targetFov
			end)
		end
	end

	-- Drive all participating non-spectator characters on RenderStepped (after Animator)
	trove:Connect(RunService.RenderStepped, function(dt: number)
		sampleCutsceneActors(dt)
	end)

	for _, entry in ipairs(entries) do
		local target = entry.Target
		local slotIndex = entry.SlotIndex
		local clipName = cfg.SlotClips[slotIndex]
		local char = target.Character
		if clipName ~= nil and char ~= nil then
			local slotChar = char
			local key = "slot:" .. tostring(target.UserId)
			playCutsceneClip(slotChar, clipName, false, key)
		end
	end

	-- Pre-parse Drop clips cleanly so ShaftFall/ShaftLand start with zero hitch
	for _, clipName in ipairs(cfg.SlotClips) do
		getCutsceneClip(clipName)
	end
	getCutsceneClip(cfg.Drop.FallClip)
	getCutsceneClip(cfg.Drop.LandClip)

	local now = Workspace:GetServerTimeNow()
	local redGlitchDelay = math.max(0, markers.RedGlitch - math.max(0, now - startedAt))
	trove:Add(task.spawn(function()
		task.wait(redGlitchDelay)
		if _cutsceneTrove ~= trove then
			return
		end
		flickerRoomLightsRed(trove)
	end))

	task.delay(cfg.TotalDuration + 0.5, function()
		if _cutsceneTrove == trove then
			endTrapCutscene()
		end
	end)
end

local function handleStateEvent(payload: unknown)
	if typeof(payload) ~= "table" then
		return
	end
	local data = payload :: { [string]: any }
	applySnapshot(data)

	local ev = data.Event
	local modes = Boss66Config.Texts.ScreenModes
	if typeof(data.ScreenMode) == "string" then
		applyCrtMode(data.ScreenMode)
	end

	if ev == "TrapCutsceneStart" then
		DialogueController.PreloadAtlases({ 3 })
		startTrapCutscene(data)
	elseif ev == "TrapReveal" then
		applyCrtMode(modes.Smug)
		AudioController.PlaySfx("StaticGlitch", { VolumeScale = 0.45 })
	elseif ev == "VirusReveal" then
		applyCrtMode(modes.Glitch)
		AudioController.PlaySfx("StaticGlitch", { VolumeScale = 0.65 })
	elseif ev == "TrapLockClank" then
		AudioController.PlaySfx("BreakerSnap", { VolumeScale = 0.85 })
		AudioController.PlaySfx("LockerSlam", { VolumeScale = 0.45 })
	elseif ev == "TrapDoorsOpened" then
		AudioController.PlaySfx("BossTrapOpen", { VolumeScale = 0.95 })
	elseif ev == "PlayersFalling" then
		AudioController.PlaySfx("MonsterGrowl", { VolumeScale = 0.35 })
		startCutsceneFall()
	elseif ev == "PlayersLanded" then
		-- Keep cutscene camera alive until TrapCutsceneEnd at TotalDuration (10.5s).
		playCutsceneLand()
	elseif ev == "TrapCutsceneEnd" then
		endTrapCutscene()
	elseif ev == "BossIntroReady" then
		applyPhaseArenaLighting(1)
		applyCrtMode(modes.Angry)
		-- Keep boss visually alive during F_BS02 intro speech before first attack.
		playBossRigAnim("ScanSweep", false, false)
		triggerCameraShake(0.28, 0.35)
		AudioController.PlaySfx("StaticGlitch", { VolumeScale = 0.5 })
	elseif ev == "DezhurnyBreakthrough" then
		applyCrtMode(modes.Dezhurny)
		AudioController.PlaySfx("StaticGlitch", { VolumeScale = 0.6 })
		playBossRigAnim("SectorSurge", false, false)
		triggerCameraShake(0.22, 0.25)
	elseif ev == "VirusCounterHijack" then
		applyCrtMode(modes.Virus)
		AudioController.PlaySfx("StaticGlitch", { VolumeScale = 0.75 })
		playBossRigAnim("ScanSweep", false, false)
		triggerCameraShake(0.32, 0.35)
	elseif ev == "FightStart" or ev == "PhaseChanged" then
		_clawSeq += 1
		tryBindCrt()
		ensureBossRigIdle(true)
		applyPhaseArenaLighting(_phase)
		local mode = if typeof(data.ScreenMode) == "string"
			then data.ScreenMode
			elseif _phase == 1 then modes.Angry
			else modes.Glitch
		applyCrtMode(mode)
	elseif ev == "NodeActivated" then
		AudioController.PlaySfx("TurbineSyncLock", { VolumeScale = 0.55 })
	elseif ev == "RelayToggled" then
		AudioController.PlaySfx("BreakerSnap", { VolumeScale = 0.5 })
	elseif ev == "ActionDenied" and typeof(data.Reason) == "string" then
		AudioController.PlaySfx("ShopError", { VolumeScale = 0.75 })
	elseif ev == "Telegraph" then
		local attack = data.Attack
		local dur = if typeof(data.Duration) == "number" then data.Duration else 1.4
		if attack == "ScanSweep" then
			playBossRigAnim("ScanSweep", false, false, data.StartedAt)
			showScanSweepVfx(data)
		elseif attack == "WallBlade" and typeof(data.Position) == "Vector3" then
			showWallBladeTelegraph(data)
		elseif
			(attack == "TentacleSlam" or attack == "FloorHammer" or attack == "ClawGrabThrow")
			and typeof(data.Position) == "Vector3"
		then
			if attack == "ClawGrabThrow" then
				_clawSeq += 1
				local mySeq = _clawSeq
				local myPhase = _phase
				local preWarn = if typeof(data.PreTelegraphSeconds) == "number"
					then data.PreTelegraphSeconds
					else 0
				if preWarn > 0 then
					local animStart = data.StartedAt
					task.delay(preWarn, function()
						if
							_clawSeq == mySeq
							and _active
							and not _stunned
							and _phase == myPhase
							and Workspace:GetAttribute("Boss66Active") == true
						then
							playBossRigAnim("ClawGrabThrow", false, false, animStart)
						end
					end)
				else
					playBossRigAnim("ClawGrabThrow", false, false, data.StartedAt)
				end
			end
			local radius = if typeof(data.Radius) == "number" then data.Radius else 11.5
			local srcType = if typeof(data.SourceType) == "string" then data.SourceType else nil
			local srcPos = if typeof(data.SourcePosition) == "Vector3"
				then data.SourcePosition
				else nil
			showTentacleSlamTelegraph(data.Position, radius, dur, srcType, srcPos)
		elseif attack == "SectorSurge" and typeof(data.SegmentIndex) == "number" then
			playBossRigAnim("SectorSurge", false, false, data.StartedAt)
			if typeof(data.SocketPosition) == "Vector3" then
				local sPos = data.SocketPosition :: Vector3
				local mountPos =
					Vector3.new(sPos.X, Boss66Config.Coordinates.BossArenaFloorY, sPos.Z)
				AudioController.PlaySfx("BossHatchOpen", { Position = mountPos, VolumeScale = 0.8 })
				AudioController.PlaySfx(
					"BossSurgeCharge",
					{ Position = mountPos, VolumeScale = 0.9 }
				)
				local spawned = trySpawnAttackRig(
					"SurgePylon66",
					"RiseAndDischarge",
					CFrame.new(mountPos),
					math.max(dur + 1.0, 2.8),
					data.StartedAt
				)
				if not spawned then
					local pylon = spawnTempPart(
						Vector3.new(2.2, 0.5, 2.2),
						CFrame.new(sPos + Vector3.new(0, 0.3, 0)),
						PALETTE.Amber,
						0.25
					)
					TweenService:Create(
						pylon,
						TweenInfo.new(dur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
						{
							Size = Vector3.new(2.2, 7.5, 2.2),
							CFrame = CFrame.new(sPos + Vector3.new(0, 3.75, 0)),
							Color = PALETTE.SparkBlue,
						}
					):Play()
					task.delay(dur + 0.5, function()
						if pylon.Parent ~= nil then
							pylon:Destroy()
						end
					end)
				end
			end
			showSectorSurgeTelegraph(
				data.SegmentIndex,
				if typeof(data.SegmentName) == "string" then data.SegmentName else nil,
				dur,
				data
			)
		end
	elseif ev == "FloorHammerImpact" and typeof(data.Position) == "Vector3" then
		local radius = if typeof(data.Radius) == "number" then data.Radius else 11.5
		showFloorHammerImpact(data.Position, radius)
	elseif ev == "WallBladeSwipe" then
		local sPos = if typeof(data.SourcePosition) == "Vector3"
			then data.SourcePosition
			else getBossOrigin()
		local fwd = if typeof(data.Forward) == "Vector3" then data.Forward else Vector3.new(0, 0, 1)
		local rng = if typeof(data.Radius) == "number" then data.Radius else 13.5
		local working = if typeof(data.WorkingPosition) == "Vector3"
			then data.WorkingPosition
			else nil
		showWallBladeSwipeFlash(sPos, fwd, rng, working)
	elseif ev == "ClawGrabbed" then
		triggerCameraShake(0.7, 0.25)
		AudioController.PlaySfx("BossClawGrab", { Position = getBossOrigin(), VolumeScale = 0.95 })
		if typeof(data.VictimName) == "string" then
			showBanner(
				"ЗАХВАТ! Дежурный схватил " .. data.VictimName .. "!",
				PALETTE.AlertRed,
				2.0
			)
		end
	elseif ev == "ClawThrown" then
		triggerCameraShake(0.95, 0.3)
		AudioController.PlaySfx("BossClawThrow", { Position = getBossOrigin(), VolumeScale = 0.95 })
	elseif ev == "TentacleSlamImpact" and typeof(data.Position) == "Vector3" then
		local radius = if typeof(data.Radius) == "number" then data.Radius else 11
		showTentacleSlamImpact(data.Position, radius)
	elseif ev == "SectorSurgeDischarge" and typeof(data.SegmentIndex) == "number" then
		showSectorSurgeDischarge(
			data.SegmentIndex,
			if typeof(data.SegmentName) == "string" then data.SegmentName else nil
		)
	elseif ev == "OverloadStunStart" then
		local mode = if typeof(data.ScreenMode) == "string"
			then data.ScreenMode
			else modes.Overloaded
		applyCrtMode(mode)
		playBossRigAnim("OverloadStun", true)
		AudioController.PlaySfx("BossOverload", { Position = getBossOrigin(), VolumeScale = 0.95 })
	elseif ev == "PhaseReset" or ev == "Phase3WindowExpired" then
		if typeof(data.Line) == "string" then
			showBanner(data.Line, PALETTE.AlertRed, 4.0)
		end
	elseif ev == "DefeatShutdown" then
		applyCrtMode(modes.Overloaded)
		playBossRigAnim("DefeatShutdown", false, true)
		AudioController.PlaySfx("BossShutdown", { Position = getBossOrigin(), VolumeScale = 0.95 })
	elseif ev == "Reboot2027" then
		applyCrtMode(modes.Happy2027)
		ensureBossRigIdle(true)
		applyFestiveAtmosphere()
		AudioController.PlaySfx("LiftArriveChime", { VolumeScale = 0.7 })
	elseif ev == "Aborted" then
		endTrapCutscene()
		clearVfx()
		ensureBossRigIdle(true)
		detachCrt()
		local seenCarrier = false
		for _, desc in ipairs(Workspace:GetDescendants()) do
			if desc.Name == "Boss66ScreenCarrier" then
				if seenCarrier then
					desc:Destroy()
				else
					seenCarrier = true
				end
			end
		end
		tryBindCrt()
		applyCrtMode(modes.Smug)
	end

	updateHud()
end

function Boss66Controller.Init()
	if _initialized then
		return
	end
	_initialized = true
	_vfxTrove = Trove.new()
end

function Boss66Controller.Start()
	local localPlayer = Players.LocalPlayer
	local playerGui = SafeWait.WaitForChildWarn(localPlayer, "PlayerGui")
	if playerGui == nil or not playerGui:IsA("PlayerGui") then
		return
	end

	buildGui(playerGui)
	tryBindCrt()
	ensureBossRigIdle(false)

	_trove:Connect(Workspace.DescendantAdded, function(inst: Instance)
		if isBossOrWallScreen(inst) then
			attachCrtTo(inst :: BasePart)
		end
	end)

	_trove:Connect(localPlayer:GetAttributeChangedSignal("IsDowned"), updateHud)
	_trove:Connect(Workspace:GetAttributeChangedSignal("TrueFinaleActive"), updateHud)

	local stateEvt = RemoteNames.GetEvent(RemoteNames.Events.Boss66StateChanged)
	if stateEvt ~= nil then
		_trove:Connect(stateEvt.OnClientEvent, handleStateEvent)
	end

	_trove:Connect(RunService.RenderStepped, function()
		if
			_headBone ~= nil
			and _headBone.Parent ~= nil
			and _headCarrier ~= nil
			and _headCarrier.Parent ~= nil
			and _headBindOffset ~= nil
		then
			_headCarrier.CFrame = _headBone.TransformedWorldCFrame * _headBindOffset
		end
	end)

	-- Animate canonical Kiosk sprite rows (0/1/2), glitch lines, and phase 3 countdown
	_trove:Connect(RunService.Heartbeat, function(dt: number)
		local modes = Boss66Config.Texts.ScreenModes
		local isGlitch = _screenMode == modes.Glitch
			or _screenMode == modes.Overloaded
			or _screenMode == modes.Virus

		-- Sprite animation row tick (faster during glitch/overload)
		local rowPeriod = if isGlitch then 0.16 else 0.55
		_spriteTimer += dt
		if _spriteTimer >= rowPeriod then
			_spriteTimer = 0
			_spriteRow = (_spriteRow + 1) % 3
			applyCrtMode(_screenMode)
		end

		if isGlitch then
			_glitchTimer += dt
			if _glitchTimer >= 0.45 then
				_glitchTimer = 0
				local lines = Boss66Config.Texts.GlitchLines
				_glitchIdx = (_glitchIdx % #lines) + 1
				for part, entry in pairs(_crtEntries) do
					if part.Parent == nil or entry.Surface.Parent == nil then
						releaseCrtEntry(part, entry)
					else
						if _screenMode == modes.Glitch then
							entry.Status.Text = lines[_glitchIdx]
						end
						entry.GlitchBar.Position = UDim2.fromScale(0, 0.10 + math.random() * 0.68)
					end
				end
			end
		end
		if _active and _phase == 3 and _phase3EndsAt ~= nil and countTrue(_nodes) < 3 then
			local rem = math.max(0, math.ceil(_phase3EndsAt - Workspace:GetServerTimeNow()))
			if rem ~= _lastPhase3Sec then
				_lastPhase3Sec = rem
				if _objectiveLabel ~= nil then
					_objectiveLabel.Text = string.format(
						"Узлы: %d/3 · Окно удержания: %d с",
						countTrue(_nodes),
						rem
					)
				end
			end
		else
			_lastPhase3Sec = -1
		end
	end)

	sendAction({ Kind = "RequestState" })
	updateHud()
end

function Boss66Controller.Destroy()
	endTrapCutscene()
	stopCutsceneTracks()
	table.clear(_cutsceneSlots)
	table.clear(_cutsceneClipCache)
	detachCrt()
	clearVfx()
	if _vfxTrove ~= nil then
		_vfxTrove:Clean()
		_vfxTrove = nil
	end
	_trove:Clean()
end

return Boss66Controller
