--!strict

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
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

local AudioController = {}

local _trove = Trove.new()
local _initialized = false
local _musicGroup: SoundGroup? = nil
local _sfxGroup: SoundGroup? = nil
local _musicSounds: { [string]: Sound } = {}
local _sfxTemplates: { [string]: Sound } = {}
local _activeTweens: { [string]: Tween } = {}
local _fadeGen = 0
local _currentTrackId: string? = nil
local _chaseOverrideUntil = 0
local _zoneTrackId = "Lobby"
local _trackOverride: string? = nil
local _isFinale = false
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
	ensureSoundGroup("Voice", 1)

	_musicGroup = musicGroup
	_sfxGroup = sfxGroup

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

	local function bindCharacter(character: Model)
		_chaseOverrideUntil = 0
		local zoneVal = localPlayer:GetAttribute("CurrentZone")
		AudioController.SetZoneMusic(if typeof(zoneVal) == "string" then zoneVal else nil)

		local hum = character:FindFirstChildOfClass("Humanoid")
		if hum ~= nil then
			_trove:Connect(hum.Died, function()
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
	_trove:Clean()
end

return AudioController
