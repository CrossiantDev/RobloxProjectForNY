--!strict

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local AudioConfig = require(ReplicatedStorage.Shared.Config.AudioConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Trove = require(ReplicatedStorage.Packages.Trove)

export type PlaySfxOptions = {
	Position: Vector3?,
	Parent: BasePart?,
	VolumeScale: number?,
	PlaybackSpeed: number?,
}

export type HostAudioMode = "Normal" | "VoiceOnly" | "Silent"

local AudioController = {}

local _trove = Trove.new()
local _initialized = false
local _musicGroup: SoundGroup? = nil
local _sfxGroup: SoundGroup? = nil
local _voiceGroup: SoundGroup? = nil
local _hostPreviewGroup: SoundGroup? = nil
local _hostAudioMode: HostAudioMode = "Normal"
local _voiceDuckTween: Tween? = nil
local _voiceDuckCount = 0
local _musicSounds: { [string]: Sound } = {}
local _sfxTemplates: { [string]: Sound } = {}
local _activeTweens: { [string]: Tween } = {}
local _fadeGen = 0
local _currentTrackId: string? = nil
local _chaseOverrideUntil = 0
local _zoneTrackId = "Lobby"
local _trackOverride: string? = nil
local _isFinale = false
local _isBossArena = false
local _isBossActive = false
local _isBossDefeated = false
local _bossPaSeq = 0
local _bossPaSounds: { Sound } = {}
local _bossPaWatchConn: RBXScriptConnection? = nil
local _bossPaDucked = false
local _lastRadarBeepAt = 0
local _radioPressureOverride: number? = nil
local _radioStingerOverride = false

local function ensureSoundGroup(name: string, defaultVolume: number): SoundGroup
	local existing = SoundService:FindFirstChild(name)
	if existing ~= nil and existing:IsA("SoundGroup") then
		existing.Volume = defaultVolume
		return existing
	end
	if existing ~= nil and existing:IsA("Folder") then
		local group = Instance.new("SoundGroup")
		group.Name = name
		group.Volume = defaultVolume
		group.Parent = SoundService
		for _, child in ipairs(existing:GetChildren()) do
			child.Parent = group
		end
		existing:Destroy()
		return group
	end
	local group = Instance.new("SoundGroup")
	group.Name = name
	group.Volume = defaultVolume
	group.Parent = SoundService
	return group
end

local function ensureAudioHierarchy()
	local musicGroup = ensureSoundGroup("Music", AudioConfig.DEFAULT_MUSIC_VOLUME)
	local sfxGroup = ensureSoundGroup("SFX", AudioConfig.DEFAULT_SFX_VOLUME)
	local voiceGroup = ensureSoundGroup("Voice", 1)
	local hostPreviewGroup = ensureSoundGroup("HostPreview", 1)

	_musicGroup = musicGroup
	_sfxGroup = sfxGroup
	_voiceGroup = voiceGroup
	_hostPreviewGroup = hostPreviewGroup

	for trackId, spec in pairs(AudioConfig.Music) do
		local existing = musicGroup:FindFirstChild(trackId)
		local sound: Sound
		if existing ~= nil and existing:IsA("Sound") then
			sound = existing
		else
			sound = Instance.new("Sound")
			sound.Name = trackId
			sound.Parent = musicGroup
		end
		sound.SoundId = spec.SoundId
		sound.Looped = spec.Looped
		sound.Volume = 0
		sound.SoundGroup = musicGroup
		_musicSounds[trackId] = sound
	end

	for sfxId, spec in pairs(AudioConfig.Sfx) do
		local existing = sfxGroup:FindFirstChild(sfxId)
		local sound: Sound
		if existing ~= nil and existing:IsA("Sound") then
			sound = existing
		else
			sound = Instance.new("Sound")
			sound.Name = sfxId
			sound.Parent = sfxGroup
		end
		sound.SoundId = spec.SoundId
		sound.Looped = false
		sound.Volume = spec.Volume
		sound.PlaybackSpeed = spec.PlaybackSpeed or 1
		sound.RollOffMode = Enum.RollOffMode.InverseTapered
		sound.RollOffMinDistance = 12
		sound.RollOffMaxDistance = spec.RollOffMaxDistance or 100
		sound.SoundGroup = sfxGroup
		_sfxTemplates[sfxId] = sound
	end
end

local function crossfadeTo(trackId: string, restart: boolean?)
	local activeSound = _musicSounds[trackId]
	if
		not restart
		and _currentTrackId == trackId
		and activeSound ~= nil
		and activeSound.IsPlaying
	then
		return
	end
	_currentTrackId = trackId
	_fadeGen += 1
	local gen = _fadeGen

	local fadeInfo = TweenInfo.new(
		AudioConfig.MUSIC_FADE_SECONDS,
		Enum.EasingStyle.Sine,
		Enum.EasingDirection.Out
	)

	for id, sound in pairs(_musicSounds) do
		local prevTween = _activeTweens[id]
		if prevTween ~= nil then
			prevTween:Cancel()
			_activeTweens[id] = nil
		end

		local spec = AudioConfig.Music[id]
		if id == trackId then
			if restart then
				sound:Stop()
				sound.TimePosition = 0
				sound.Volume = 0
				sound:Play()
			elseif not sound.IsPlaying then
				sound.Volume = 0
				sound:Play()
			end
			local targetVol = if spec ~= nil then spec.Volume else 0.4
			local tween = TweenService:Create(sound, fadeInfo, { Volume = targetVol })
			_activeTweens[id] = tween
			tween:Play()
		else
			if sound.IsPlaying then
				local tween = TweenService:Create(sound, fadeInfo, { Volume = 0 })
				_activeTweens[id] = tween
				tween:Play()
				task.delay(AudioConfig.MUSIC_FADE_SECONDS + 0.05, function()
					if _fadeGen == gen and _currentTrackId ~= id then
						sound:Stop()
					end
				end)
			end
		end
	end
end

local function applyRadioTowerMix()
	local pressure = _radioPressureOverride
	if pressure == nil then
		return
	end
	local fadeInfo = TweenInfo.new(0.45, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
	local rtSound = _musicSounds.RadioTower
	local chaseSound = _musicSounds.Chase

	for id, sound in pairs(_musicSounds) do
		local prevTween = _activeTweens[id]
		if prevTween ~= nil then
			prevTween:Cancel()
			_activeTweens[id] = nil
		end
		if id ~= "RadioTower" and id ~= "Chase" and sound.IsPlaying then
			local t = TweenService:Create(sound, fadeInfo, { Volume = 0 })
			_activeTweens[id] = t
			t:Play()
		end
	end

	local rtTargetVol = 0.24
	local rtTargetSpeed = 0.94
	local chaseTargetVol = 0
	local chaseTargetSpeed = 1.0

	if _radioStingerOverride then
		rtTargetVol = 0.04
		chaseTargetVol = 0.02
	elseif pressure <= 0 then
		rtTargetVol = 0.22
		rtTargetSpeed = 0.92
		chaseTargetVol = 0
	elseif pressure == 1 then
		rtTargetVol = 0.42
		rtTargetSpeed = 1.0
		chaseTargetVol = 0
	elseif pressure == 2 then
		rtTargetVol = 0.46
		rtTargetSpeed = 1.05
		chaseTargetVol = 0.20
		chaseTargetSpeed = 0.96
	else
		rtTargetVol = 0.24
		rtTargetSpeed = 1.08
		chaseTargetVol = 0.56
		chaseTargetSpeed = 1.04
	end

	if rtSound ~= nil then
		if not rtSound.IsPlaying then
			rtSound.Volume = 0
			rtSound:Play()
		end
		local t = TweenService:Create(
			rtSound,
			fadeInfo,
			{ Volume = rtTargetVol, PlaybackSpeed = rtTargetSpeed }
		)
		_activeTweens.RadioTower = t
		t:Play()
	end
	if chaseSound ~= nil then
		if chaseTargetVol > 0 and not chaseSound.IsPlaying then
			chaseSound.Volume = 0
			chaseSound:Play()
		end
		local t = TweenService:Create(
			chaseSound,
			fadeInfo,
			{ Volume = chaseTargetVol, PlaybackSpeed = chaseTargetSpeed }
		)
		_activeTweens.Chase = t
		t:Play()
	end
end

local function updateDesiredMusic()
	if (_isBossArena or _isBossActive) and not _isBossDefeated then
		_radioPressureOverride = nil
		_radioStingerOverride = false
		_trackOverride = nil
		crossfadeTo("BossAmbience")
		return
	end
	if _isFinale then
		_radioPressureOverride = nil
		_radioStingerOverride = false
		_trackOverride = nil
		crossfadeTo("Finale")
		return
	end
	if _radioPressureOverride ~= nil then
		applyRadioTowerMix()
		return
	end
	if _trackOverride == "ReactorLift" then
		crossfadeTo("ReactorLift")
		return
	end
	if os.clock() < _chaseOverrideUntil then
		crossfadeTo("Chase")
		return
	end
	if _trackOverride ~= nil then
		crossfadeTo(_trackOverride)
		return
	end
	crossfadeTo(_zoneTrackId)
end

function AudioController.SetTrackOverride(trackId: string?, restart: boolean?)
	_trackOverride = trackId
	if restart and trackId ~= nil then
		crossfadeTo(trackId, true)
	else
		updateDesiredMusic()
	end
end

function AudioController.SetRadioTowerMix(pressure: number?, stinger: boolean?)
	local wasActive = _radioPressureOverride ~= nil
	_radioPressureOverride = pressure
	_radioStingerOverride = stinger == true
	if pressure == nil then
		if wasActive then
			for _, id in ipairs({ "RadioTower", "Chase" }) do
				local s = _musicSounds[id]
				if s ~= nil then
					s.PlaybackSpeed = 1
				end
			end
			_currentTrackId = nil
			updateDesiredMusic()
		end
		return
	end
	applyRadioTowerMix()
end

function AudioController.SetZoneMusic(zoneName: string?)
	if zoneName ~= nil and AudioConfig.ZoneToMusic[zoneName] ~= nil then
		_zoneTrackId = AudioConfig.ZoneToMusic[zoneName]
	else
		_zoneTrackId = "Lobby"
	end
	updateDesiredMusic()
end

function AudioController.TriggerChaseMusic(durationSeconds: number?)
	local dur = durationSeconds or 8
	_chaseOverrideUntil = math.max(_chaseOverrideUntil, os.clock() + dur)
	updateDesiredMusic()
	task.delay(dur + 0.1, function()
		updateDesiredMusic()
	end)
end

function AudioController.PlaySfx(sfxId: string, opts: PlaySfxOptions?)
	local template = _sfxTemplates[sfxId]
	local spec = AudioConfig.Sfx[sfxId]
	if template == nil or spec == nil then
		return
	end

	local sound = template:Clone()
	local volScale = if opts ~= nil and opts.VolumeScale ~= nil then opts.VolumeScale else 1
	sound.Volume = math.clamp(spec.Volume * volScale, 0, 2)
	if opts ~= nil and opts.PlaybackSpeed ~= nil then
		sound.PlaybackSpeed = opts.PlaybackSpeed
	end
	sound.SoundGroup = _sfxGroup

	if opts ~= nil and opts.Parent ~= nil and opts.Parent.Parent ~= nil then
		sound.Parent = opts.Parent
		sound:Play()
		Debris:AddItem(sound, 8)
	elseif opts ~= nil and opts.Position ~= nil then
		local anchor = Instance.new("Part")
		anchor.Name = "SfxAnchor_" .. sfxId
		anchor.Anchored = true
		anchor.CanCollide = false
		anchor.CanQuery = false
		anchor.CanTouch = false
		anchor.Transparency = 1
		anchor.Size = Vector3.new(0.5, 0.5, 0.5)
		anchor.Position = opts.Position
		anchor.Parent = Workspace
		sound.Parent = anchor
		sound:Play()
		Debris:AddItem(anchor, 8)
	else
		sound.Parent = _sfxGroup
		sound:Play()
		Debris:AddItem(sound, 8)
	end
end

local function applyHostAudioVolumes()
	if _voiceDuckTween ~= nil then
		_voiceDuckTween:Cancel()
		_voiceDuckTween = nil
	end
	if _hostPreviewGroup ~= nil then
		_hostPreviewGroup.Volume = 1
	end
	if _hostAudioMode == "Silent" then
		if _musicGroup ~= nil then
			_musicGroup.Volume = 0
		end
		if _sfxGroup ~= nil then
			_sfxGroup.Volume = 0
		end
		if _voiceGroup ~= nil then
			_voiceGroup.Volume = 0
		end
	elseif _hostAudioMode == "VoiceOnly" then
		if _musicGroup ~= nil then
			_musicGroup.Volume = 0
		end
		if _sfxGroup ~= nil then
			_sfxGroup.Volume = 0
		end
		if _voiceGroup ~= nil then
			_voiceGroup.Volume = 1
		end
	else
		local targetMusic = if _voiceDuckCount > 0
			then AudioConfig.DEFAULT_MUSIC_VOLUME * 0.48
			else AudioConfig.DEFAULT_MUSIC_VOLUME
		if _musicGroup ~= nil then
			_musicGroup.Volume = targetMusic
		end
		if _sfxGroup ~= nil then
			_sfxGroup.Volume = AudioConfig.DEFAULT_SFX_VOLUME
		end
		if _voiceGroup ~= nil then
			_voiceGroup.Volume = 1
		end
	end
end

function AudioController.SetHostAudioMode(mode: HostAudioMode)
	if mode ~= "Normal" and mode ~= "VoiceOnly" and mode ~= "Silent" then
		return
	end
	_hostAudioMode = mode
	applyHostAudioVolumes()
end

function AudioController.GetHostAudioMode(): HostAudioMode
	return _hostAudioMode
end

function AudioController.SetVoiceDucking(active: boolean)
	if active then
		_voiceDuckCount += 1
	else
		_voiceDuckCount = math.max(0, _voiceDuckCount - 1)
	end
	local musicGroup = _musicGroup
	if musicGroup == nil then
		return
	end
	if _hostAudioMode ~= "Normal" then
		if _voiceDuckTween ~= nil then
			_voiceDuckTween:Cancel()
			_voiceDuckTween = nil
		end
		musicGroup.Volume = 0
		return
	end
	local shouldDuck = _voiceDuckCount > 0
	local targetVol = if shouldDuck
		then AudioConfig.DEFAULT_MUSIC_VOLUME * 0.48
		else AudioConfig.DEFAULT_MUSIC_VOLUME
	if _voiceDuckTween ~= nil then
		_voiceDuckTween:Cancel()
		_voiceDuckTween = nil
	end
	local dur = if shouldDuck then 0.2 else 0.45
	local tween = TweenService:Create(
		musicGroup,
		TweenInfo.new(dur, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
		{ Volume = targetVol }
	)
	_voiceDuckTween = tween
	tween:Play()
end

function AudioController.StopBossPaSound()
	_bossPaSeq += 1
	if _bossPaWatchConn ~= nil then
		_bossPaWatchConn:Disconnect()
		_bossPaWatchConn = nil
	end
	if _bossPaDucked then
		_bossPaDucked = false
		AudioController.SetVoiceDucking(false)
	end
	for _, snd in ipairs(_bossPaSounds) do
		if snd.Parent ~= nil then
			snd:Stop()
			snd:Destroy()
		end
	end
	table.clear(_bossPaSounds)
end

local function findBossSpeakers(): { BasePart }
	local speakers: { BasePart } = {}
	local map = Workspace:FindFirstChild("Map")
	local arena = if map ~= nil then map:FindFirstChild("BossArena66") else nil
	local folder = if arena ~= nil then arena:FindFirstChild("PASpeakers") else nil
	if folder ~= nil then
		for _, child in ipairs(folder:GetDescendants()) do
			if child:IsA("BasePart") and string.sub(child.Name, 1, 12) == "BossSpeaker_" then
				table.insert(speakers, child)
			end
		end
	end
	return speakers
end

function AudioController.PlayBossPaSound(
	soundId: string,
	timePos: number?,
	endTime: number?,
	volume: number?,
	onFinished: (() -> ())?
)
	AudioController.StopBossPaSound()
	if soundId == "" then
		if onFinished ~= nil then
			onFinished()
		end
		return
	end

	local seq = _bossPaSeq
	local voiceGroup = SoundService:FindFirstChild("Voice")
	local speakers = findBossSpeakers()
	local targetVol = if volume ~= nil then volume else 0.92
	local startPos = if timePos ~= nil and timePos > 0 then timePos else 0
	local created: { Sound } = {}

	-- Voice atlases are already pre-processed with PA/virus coloration; avoid stacking heavy EQ.
	local function createPaSound(parent: Instance, isSpatial: boolean): Sound
		local snd = Instance.new("Sound")
		snd.Name = "BossPaVoice"
		snd.SoundId = soundId
		snd.Looped = false
		snd.Volume = targetVol
		if voiceGroup ~= nil and voiceGroup:IsA("SoundGroup") then
			snd.SoundGroup = voiceGroup
		end
		if isSpatial then
			snd.RollOffMode = Enum.RollOffMode.InverseTapered
			snd.RollOffMinDistance = 18
			snd.RollOffMaxDistance = 145
		end
		local reverb = Instance.new("ReverbSoundEffect")
		reverb.DecayTime = 1.1
		reverb.WetLevel = -19
		reverb.Parent = snd
		snd.Parent = parent
		return snd
	end

	if #speakers > 0 then
		for _, spk in ipairs(speakers) do
			table.insert(created, createPaSound(spk, true))
		end
	else
		local fallbackParent: Instance = if voiceGroup ~= nil then voiceGroup else SoundService
		table.insert(created, createPaSound(fallbackParent, false))
	end

	_bossPaSounds = created

	local function finishPa()
		if _bossPaSeq ~= seq then
			return
		end
		AudioController.StopBossPaSound()
		if onFinished ~= nil then
			onFinished()
		end
	end

	local function startAll()
		if _bossPaSeq ~= seq then
			return
		end
		if not _bossPaDucked then
			_bossPaDucked = true
			AudioController.SetVoiceDucking(true)
		end
		local startedAt = os.clock()
		local clipDur = if endTime ~= nil and endTime > startPos then (endTime - startPos) else nil
		for _, snd in ipairs(created) do
			if snd.Parent ~= nil then
				snd:Stop()
				snd.TimePosition = startPos
				snd:Play()
			end
		end

		_bossPaWatchConn = RunService.Heartbeat:Connect(function()
			if _bossPaSeq ~= seq then
				if _bossPaWatchConn ~= nil then
					_bossPaWatchConn:Disconnect()
					_bossPaWatchConn = nil
				end
				return
			end
			local lead = created[1]
			local elapsed = os.clock() - startedAt
			local pastEnd = (
				endTime ~= nil
				and lead ~= nil
				and lead.TimePosition >= (endTime - 0.02)
			) or (clipDur ~= nil and elapsed >= clipDur + 0.08)
			local anyPlaying = false
			for _, snd in ipairs(created) do
				if snd.Parent ~= nil and snd.IsPlaying then
					anyPlaying = true
					break
				end
			end
			if pastEnd or not anyPlaying then
				finishPa()
			end
		end)
	end

	local lead = created[1]
	if lead ~= nil and lead.IsLoaded then
		startAll()
	else
		task.spawn(function()
			local waitStart = os.clock()
			while
				_bossPaSeq == seq
				and lead ~= nil
				and lead.Parent ~= nil
				and not lead.IsLoaded
				and (os.clock() - waitStart) < 1.5
			do
				task.wait(0.05)
			end
			if _bossPaSeq == seq and lead ~= nil and lead.Parent ~= nil then
				if lead.IsLoaded then
					startAll()
				else
					finishPa()
				end
			end
		end)
	end
end

function AudioController.PlayRadarPulse(distance: number)
	local now = os.clock()
	local interval = math.clamp(distance / 45, 0.35, 1.8)
	if now - _lastRadarBeepAt < interval then
		return
	end
	_lastRadarBeepAt = now
	local pitch = math.clamp(1.35 - (distance / 140), 0.85, 1.35)
	AudioController.PlaySfx("RadarBeep", {
		PlaybackSpeed = pitch,
		VolumeScale = math.clamp(1.1 - (distance / 150), 0.35, 1),
	})
end

function AudioController.Init()
	if _initialized then
		return
	end
	_initialized = true
	ensureAudioHierarchy()
end

function AudioController.Start()
	local localPlayer = Players.LocalPlayer
	AudioController.SetZoneMusic(localPlayer:GetAttribute("CurrentZone") :: string?)

	local _charTrove = Trove.new()
	_trove:Add(function()
		_charTrove:Clean()
	end)
	local function bindCharacter(character: Model)
		_charTrove:Clean()
		_chaseOverrideUntil = 0
		local zoneVal = localPlayer:GetAttribute("CurrentZone")
		AudioController.SetZoneMusic(if typeof(zoneVal) == "string" then zoneVal else nil)

		local hum = character:FindFirstChildOfClass("Humanoid")
		if hum ~= nil then
			_charTrove:Connect(hum.Died, function()
				_chaseOverrideUntil = 0
				updateDesiredMusic()
			end)
		end
	end

	_trove:Connect(localPlayer.CharacterAdded, bindCharacter)
	if localPlayer.Character ~= nil then
		bindCharacter(localPlayer.Character)
	end

	_trove:Connect(localPlayer:GetAttributeChangedSignal("CurrentZone"), function()
		local zoneVal = localPlayer:GetAttribute("CurrentZone")
		AudioController.SetZoneMusic(if typeof(zoneVal) == "string" then zoneVal else nil)
	end)

	local function syncBossAttrs()
		_isBossArena = Workspace:GetAttribute("Boss66ArenaActive") == true
		_isBossActive = Workspace:GetAttribute("Boss66Active") == true
		_isBossDefeated = Workspace:GetAttribute("Boss66Defeated") == true
		updateDesiredMusic()
	end
	syncBossAttrs()
	_trove:Connect(Workspace:GetAttributeChangedSignal("Boss66ArenaActive"), syncBossAttrs)
	_trove:Connect(Workspace:GetAttributeChangedSignal("Boss66Active"), syncBossAttrs)
	_trove:Connect(Workspace:GetAttributeChangedSignal("Boss66Defeated"), syncBossAttrs)

	local matchEvent = RemoteNames.GetEvent(RemoteNames.Events.MatchStateChanged)
	if matchEvent ~= nil then
		_trove:Connect(matchEvent.OnClientEvent, function(payload: unknown)
			if typeof(payload) ~= "table" then
				return
			end
			local data = payload :: { [string]: any }
			local wasFinale = _isFinale
			_isFinale = data.Phase == "Finale"
			if _isFinale and not wasFinale then
				AudioController.PlaySfx("Victory")
			end
			updateDesiredMusic()
		end)
	end
end

function AudioController.Destroy()
	AudioController.StopBossPaSound()
	_voiceDuckCount = 0
	_hostAudioMode = "Normal"
	if _voiceDuckTween ~= nil then
		_voiceDuckTween:Cancel()
		_voiceDuckTween = nil
	end
	applyHostAudioVolumes()
	_trove:Clean()
end

return AudioController
