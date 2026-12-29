--!strict

local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local DialogueConfig = require(ReplicatedStorage.Shared.Config.DialogueConfig)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local SafeWait = require(ReplicatedStorage.Shared.Util.SafeWait)
local StoryConfig = require(ReplicatedStorage.Shared.Config.StoryConfig)
local Trove = require(ReplicatedStorage.Packages.Trove)
local VoiceAtlasConfig = require(ReplicatedStorage.Shared.Config.VoiceAtlasConfig)

local AudioController = require(script.Parent.AudioController)

local DialogueController = {}

local PIXEL_FONT = Font.fromName("PressStart2P", Enum.FontWeight.Regular, Enum.FontStyle.Normal)

local COLORS = {
	Black = Color3.fromRGB(0, 0, 0),
	White = Color3.fromRGB(255, 255, 255),
	FrameBorder = Color3.fromRGB(220, 226, 240),
	KioskName = Color3.fromRGB(114, 255, 190),
	KioskCreepyName = Color3.fromRGB(255, 92, 92),
	KioskHappyName = Color3.fromRGB(255, 238, 68),
	PlayerName = Color3.fromRGB(255, 238, 68),
	ChoiceHover = Color3.fromRGB(255, 238, 68),
	Muted = Color3.fromRGB(165, 175, 190),
	Danger = Color3.fromRGB(255, 102, 102),
}

local MAX_DIALOGUE_DISTANCE = GameConfig.PROMPT_MAX_DISTANCE + 9
local TYPEWRITER_CPS = 44
local BASE_PORTRAIT_POS = UDim2.fromScale(0.115, 0.5)
local BASE_PORTRAIT_SIZE = UDim2.fromScale(0.21, 0.88)

local _trove = Trove.new()
local _initialized = false
local _introPlayed = false

local _gui: ScreenGui? = nil
local _boxWrapper: Frame? = nil
local _boxFrame: ImageLabel? = nil
local _portraitImage: ImageLabel? = nil
local _portraitCorner: UICorner? = nil
local _speakerLabel: TextLabel? = nil
local _bodyLabel: TextLabel? = nil
local _continueHint: TextLabel? = nil
local _closeBtn: TextButton? = nil
local _choicesBar: Frame? = nil
local _playerBadgeImg: ImageLabel? = nil

-- Компактная угловая мини-плашка (не мешает геймплею и не перехватывает клики)
local _cornerFrame: ImageLabel? = nil
local _cornerPortrait: ImageLabel? = nil
local _cornerSpeaker: TextLabel? = nil
local _cornerBody: TextLabel? = nil
local _cornerSeq = 0
local _cornerPosShown = UDim2.fromScale(0.015, 0.15)
local _cornerPosHidden = UDim2.fromScale(-0.42, 0.15)

-- Компактная плашка субтитров для боя с боссом (PA-режим) и важных реплик
local _bossSubFrame: Frame? = nil
local _bossSubStroke: UIStroke? = nil
local _bossSubSpeaker: TextLabel? = nil
local _bossSubBody: TextLabel? = nil
local _bossSubSeq = 0

-- Короткий текстовый тост без озвучки (F_QA01, F_QA06, F_QA12, Phase 1 F_BS03)
local _textCueFrame: Frame? = nil
local _textCueLabel: TextLabel? = nil
local _textCueSeq = 0

type QueuedVoiceItem = {
	Mode: string?,
	VoiceId: string?,
	Text: string,
	Actor: string?,
	Speaker: string?,
	Portrait: GameTypes.DialoguePortrait?,
	Priority: number,
	Duration: number?,
	CutStaticAtEnd: boolean?,
	KeepAcrossTransition: boolean?,
	SentAt: number?,
	MaxDelaySec: number?,
}

local _activePriority = 0
local _activeVoiceEndsAt = 0
local _activeVoiceKeep = false
local _voiceDucked = false
local _voiceQueue: { QueuedVoiceItem } = {}
local _previewSound: Sound? = nil
local _previewSeq = 0
local _previewWatchConn: RBXScriptConnection? = nil
local _finaleDoneSent = false

local _activeTree: GameTypes.DialogueTree? = nil
local _currentNode: GameTypes.DialogueNode? = nil
local _activeAnchor: BasePart? = nil
local _activeVoiceSound: Sound? = nil
local _atlasSounds: { [number]: Sound } = {}
local _voiceSeq = 0
local _voiceWatchConn: RBXScriptConnection? = nil
local _visitedNodes: { [string]: boolean } = {}
local showBossSubtitle: (
	text: string,
	actor: string?,
	speakerOverride: string?,
	mood: GameTypes.DialoguePortrait?,
	durationSec: number
) -> ()
local playQueuedNext: () -> ()

local _typewriterSeq = 0
local _isTyping = false
local _pendingChoices: { GameTypes.DialogueChoice }? = nil
local _pendingNextNodeId: string? = nil
local _pendingAutoCloseSeq = 0
local _isQuickQuip = false
local _isPlayerEcho = false

local _currentPortraitMood: GameTypes.DialoguePortrait = "Kiosk"
local _portraitAnimSeq = 0
local _moodTransitionActive = false

local _localAvatarUrl = ""

local function getFrameSpecForLocalPlayer(): DialogueConfig.CustomFrameSpec
	local plr = Players.LocalPlayer
	local custom = DialogueConfig.Visuals.CustomFramesByUser
	local byId = custom[plr.UserId]
	if byId ~= nil then
		return byId
	end
	local byName = custom[string.lower(plr.Name)]
	if byName ~= nil then
		return byName
	end
	return DialogueConfig.Visuals.DefaultFrame
end

local function addTextConstraint(obj: TextLabel | TextButton, minSize: number, maxSize: number)
	local c = Instance.new("UITextSizeConstraint")
	c.MinTextSize = minSize
	c.MaxTextSize = maxSize
	c.Parent = obj
end

local function ensureVoiceAtlasSounds()
	local voiceGroup = SoundService:FindFirstChild("Voice")
	local parent: Instance = if voiceGroup ~= nil then voiceGroup else SoundService
	local toPreload: { Instance } = {}

	for atlasIdx, assetId in pairs(VoiceAtlasConfig.AtlasSoundIds) do
		if typeof(assetId) == "string" and assetId ~= "" then
			local snd = _atlasSounds[atlasIdx]
			if snd == nil or snd.Parent == nil then
				snd = Instance.new("Sound")
				snd.Name = "DezhurnyVoiceAtlas_" .. tostring(atlasIdx)
				snd.Looped = false
				snd.Volume = VoiceAtlasConfig.VoiceVolume
				if voiceGroup ~= nil and voiceGroup:IsA("SoundGroup") then
					snd.SoundGroup = voiceGroup
				end
				snd.Parent = parent
				_atlasSounds[atlasIdx] = snd
				_trove:Add(snd)
			end
			if snd.SoundId ~= assetId then
				snd.SoundId = assetId
			end
			table.insert(toPreload, snd)
		end
	end

	if #toPreload > 0 then
		task.spawn(function()
			pcall(function()
				ContentProvider:PreloadAsync(toPreload)
			end)
		end)
	end
end

local function isBossPaOnlyMode(): boolean
	return (
		Workspace:GetAttribute("Boss66Active") == true
		or Workspace:GetAttribute("Boss66ArenaActive") == true
	) and Workspace:GetAttribute("Boss66Defeated") ~= true
end

local function setLocalDuck(active: boolean)
	if active and not _voiceDucked then
		_voiceDucked = true
		AudioController.SetVoiceDucking(true)
	elseif not active and _voiceDucked then
		_voiceDucked = false
		AudioController.SetVoiceDucking(false)
	end
end

local function resolveSpeakerVisual(
	actor: string?,
	speakerOverride: string?,
	mood: GameTypes.DialoguePortrait?
): (string, Color3, Color3)
	if speakerOverride ~= nil and speakerOverride ~= "" then
		return string.upper(speakerOverride),
			Color3.fromRGB(245, 192, 68),
			Color3.fromRGB(245, 192, 68)
	end
	local bossRevealed = Workspace:GetAttribute("Boss66ArenaActive") == true
		or Workspace:GetAttribute("Boss66Active") == true
		or Workspace:GetAttribute("Boss66Defeated") == true
	if bossRevealed and Workspace:GetAttribute("Boss66Defeated") ~= true then
		if actor == "Joe" then
			return "ВИРУС США-99", Color3.fromRGB(255, 92, 82), Color3.fromRGB(220, 52, 42)
		end
		return "ДЕЖУРНЫЙ №66", COLORS.KioskName, Color3.fromRGB(114, 255, 190)
	end
	if mood == "KioskCreepy" or mood == "KioskAnnoyed" then
		return "ДЕЖУРНЫЙ", COLORS.KioskCreepyName, COLORS.FrameBorder
	elseif mood == "KioskHappy" then
		return "ДЕЖУРНЫЙ", COLORS.KioskHappyName, COLORS.FrameBorder
	end
	return "ДЕЖУРНЫЙ", COLORS.KioskName, COLORS.FrameBorder
end

local function stopActiveVoice(clearQueue: boolean?)
	_voiceSeq += 1
	_activePriority = 0
	_activeVoiceEndsAt = 0
	_activeVoiceKeep = false
	if clearQueue then
		table.clear(_voiceQueue)
	end
	if _voiceWatchConn ~= nil then
		_voiceWatchConn:Disconnect()
		_voiceWatchConn = nil
	end
	AudioController.StopBossPaSound()
	for _, snd in pairs(_atlasSounds) do
		if snd.IsPlaying then
			snd:Stop()
		end
	end
	if _activeVoiceSound ~= nil then
		_activeVoiceSound:Stop()
		_activeVoiceSound:Destroy()
		_activeVoiceSound = nil
	end
	setLocalDuck(false)
end

local function playVoiceClip(
	voiceRef: string?,
	cutStaticAtEnd: boolean?,
	onEnded: (() -> ())?
): number
	-- Do NOT stop the currently playing voice if the incoming cue has no valid voice clip.
	if voiceRef == nil or voiceRef == "" then
		return 0
	end

	local spec = VoiceAtlasConfig.Clips[voiceRef]
	local isRawAsset = string.sub(voiceRef, 1, 13) == "rbxassetid://"
	if spec == nil and not isRawAsset then
		return 0
	end

	stopActiveVoice(false)
	local seq = _voiceSeq
	local paOnly = isBossPaOnlyMode()

	local function finishClip(playStatic: boolean)
		if _voiceSeq ~= seq then
			return
		end
		if _voiceWatchConn ~= nil then
			_voiceWatchConn:Disconnect()
			_voiceWatchConn = nil
		end
		setLocalDuck(false)
		_activePriority = 0
		_activeVoiceEndsAt = 0
		if playStatic then
			AudioController.PlaySfx("StaticGlitch", { VolumeScale = 0.45 })
		end
		if onEnded ~= nil then
			onEnded()
		end
	end

	if spec ~= nil then
		local assetId = VoiceAtlasConfig.GetAtlasSoundId(spec.Atlas)
		if assetId == "" then
			-- Text-only fallback when atlas ID is not configured.
			local fallbackDur = math.max(0.4, spec.Duration)
			_activeVoiceEndsAt = os.clock() + fallbackDur
			task.delay(fallbackDur, function()
				finishClip(cutStaticAtEnd == true)
			end)
			return fallbackDur
		end
		local clipDur = math.max(0.2, spec.End - spec.Start)
		_activeVoiceEndsAt = os.clock() + clipDur + 0.15
		if paOnly then
			AudioController.PlayBossPaSound(
				assetId,
				spec.Start,
				spec.End,
				VoiceAtlasConfig.VoiceVolume,
				function()
					finishClip(cutStaticAtEnd == true)
				end
			)
			return clipDur
		end
		ensureVoiceAtlasSounds()
		local atlasSound = _atlasSounds[spec.Atlas]
		if atlasSound == nil then
			task.delay(clipDur, function()
				finishClip(cutStaticAtEnd == true)
			end)
			return clipDur
		end

		local function startAtOffset()
			if _voiceSeq ~= seq or atlasSound.Parent == nil then
				return
			end
			setLocalDuck(true)
			atlasSound:Stop()
			atlasSound.Volume = VoiceAtlasConfig.VoiceVolume
			atlasSound.TimePosition = spec.Start
			atlasSound:Play()

			local startedAt = os.clock()
			local maxWait = clipDur + 0.08
			_activeVoiceEndsAt = startedAt + clipDur + 0.15
			_voiceWatchConn = RunService.Heartbeat:Connect(function()
				if _voiceSeq ~= seq then
					if _voiceWatchConn ~= nil then
						_voiceWatchConn:Disconnect()
						_voiceWatchConn = nil
					end
					return
				end
				if
					not atlasSound.IsPlaying
					or atlasSound.TimePosition >= (spec.End - 0.02)
					or (os.clock() - startedAt) >= maxWait
				then
					if atlasSound.IsPlaying then
						atlasSound:Stop()
					end
					finishClip(cutStaticAtEnd == true)
				end
			end)
		end

		if atlasSound.IsLoaded then
			startAtOffset()
		else
			task.spawn(function()
				local waitStart = os.clock()
				while
					not atlasSound.IsLoaded
					and _voiceSeq == seq
					and (os.clock() - waitStart) < 1.5
				do
					task.wait(0.05)
				end
				if _voiceSeq ~= seq then
					return
				end
				if atlasSound.IsLoaded then
					startAtOffset()
				else
					-- Bounded timeout: keep subtitle visible without stalling gameplay.
					task.delay(clipDur, function()
						finishClip(cutStaticAtEnd == true)
					end)
				end
			end)
		end

		return clipDur
	end

	-- Raw rbxassetid:// fallback
	if paOnly then
		AudioController.PlayBossPaSound(voiceRef, 0, nil, VoiceAtlasConfig.VoiceVolume, function()
			finishClip(cutStaticAtEnd == true)
		end)
		return 3.0
	end
	setLocalDuck(true)
	local snd = Instance.new("Sound")
	snd.Name = "DialogueVoice"
	snd.SoundId = voiceRef
	snd.Volume = VoiceAtlasConfig.VoiceVolume
	local voiceGroup = SoundService:FindFirstChild("Voice")
	if voiceGroup ~= nil and voiceGroup:IsA("SoundGroup") then
		snd.SoundGroup = voiceGroup
	end
	snd.Parent = _gui or SoundService
	snd:Play()
	_activeVoiceSound = snd
	_activeVoiceEndsAt = os.clock() + 3.0
	task.delay(3.2, function()
		if _voiceSeq == seq then
			finishClip(cutStaticAtEnd == true)
		end
	end)
	return 3.0
end

function DialogueController.PreloadAtlases(atlasIndices: { number }?)
	ensureVoiceAtlasSounds()
	local list: { Instance } = {}
	if atlasIndices == nil then
		for _, snd in pairs(_atlasSounds) do
			table.insert(list, snd)
		end
	else
		for _, idx in ipairs(atlasIndices) do
			local snd = _atlasSounds[idx]
			if snd ~= nil then
				table.insert(list, snd)
			end
		end
	end
	if #list > 0 then
		task.spawn(function()
			pcall(function()
				ContentProvider:PreloadAsync(list)
			end)
		end)
	end
end

function DialogueController.PreviewVoiceLocal(voiceId: string)
	_previewSeq += 1
	local seq = _previewSeq
	if _previewWatchConn ~= nil then
		_previewWatchConn:Disconnect()
		_previewWatchConn = nil
	end
	if _previewSound ~= nil then
		_previewSound:Stop()
		_previewSound:Destroy()
		_previewSound = nil
	end
	local spec = VoiceAtlasConfig.GetClip(voiceId)
	if spec == nil then
		return
	end
	local assetId = VoiceAtlasConfig.GetAtlasSoundId(spec.Atlas)
	if assetId == "" then
		return
	end
	local hostPreview = SoundService:FindFirstChild("HostPreview")
	if hostPreview == nil or not hostPreview:IsA("SoundGroup") then
		local created = Instance.new("SoundGroup")
		created.Name = "HostPreview"
		created.Volume = 1
		created.Parent = SoundService
		hostPreview = created
	end
	local snd = Instance.new("Sound")
	snd.Name = "PultVoicePreview"
	snd.SoundId = assetId
	snd.Volume = 0.72
	if hostPreview ~= nil and hostPreview:IsA("SoundGroup") then
		snd.SoundGroup = hostPreview
	end
	snd.Parent = SoundService
	_previewSound = snd
	local clipDur = math.max(0.2, spec.End - spec.Start)
	task.spawn(function()
		local t0 = os.clock()
		while not snd.IsLoaded and _previewSeq == seq and os.clock() - t0 < 1.5 do
			task.wait(0.05)
		end
		if _previewSeq ~= seq or snd.Parent == nil or not snd.IsLoaded then
			if snd.Parent ~= nil then
				snd:Destroy()
			end
			return
		end
		snd.TimePosition = spec.Start
		snd:Play()
		local playStart = os.clock()
		_previewWatchConn = RunService.Heartbeat:Connect(function()
			if _previewSeq ~= seq then
				if _previewWatchConn ~= nil then
					_previewWatchConn:Disconnect()
					_previewWatchConn = nil
				end
				return
			end
			if
				not snd.IsPlaying
				or snd.TimePosition >= (spec.End - 0.02)
				or (os.clock() - playStart) >= clipDur + 0.08
			then
				if _previewWatchConn ~= nil then
					_previewWatchConn:Disconnect()
					_previewWatchConn = nil
				end
				if snd.Parent ~= nil then
					snd:Stop()
					snd:Destroy()
				end
				if _previewSound == snd then
					_previewSound = nil
				end
			end
		end)
	end)
end

local function clearChoices()
	if _choicesBar == nil then
		return
	end
	for _, child in ipairs(_choicesBar:GetChildren()) do
		if child:IsA("TextButton") or (child:IsA("Frame") and child.Name == "ChoiceRow") then
			child:Destroy()
		end
	end
	_choicesBar.Visible = false
end

local function applyKioskSheetCellTo(img: ImageLabel?, mood: string, row: number, corner: UICorner?)
	if img == nil then
		return
	end
	local sheet = DialogueConfig.Visuals.KioskSpriteSheet
	local col = sheet.MoodColumns[mood]
	if col == nil then
		col = 0
	end
	img.Image = sheet.Image
	img.ImageRectSize = sheet.CellSize
	img.ImageRectOffset = Vector2.new(col * sheet.CellSize.X, row * sheet.CellSize.Y)
	img.ResampleMode = Enum.ResamplerMode.Pixelated
	img.BackgroundTransparency = 1
	if corner ~= nil then
		corner.CornerRadius = UDim.new(0, 0)
	end
end

local function applyKioskSheetCell(mood: string, row: number)
	applyKioskSheetCellTo(_portraitImage, mood, row, _portraitCorner)
end

local function closeDialogue()
	_typewriterSeq += 1
	_portraitAnimSeq += 1
	_pendingAutoCloseSeq += 1
	_isTyping = false
	_isQuickQuip = false
	_isPlayerEcho = false
	_moodTransitionActive = false
	local wasFinaleTree = _activeTree ~= nil and _activeTree.Id == "KioskFinale"
	_activeTree = nil
	_currentNode = nil
	_activeAnchor = nil
	_pendingChoices = nil
	_pendingNextNodeId = nil
	stopActiveVoice(false)
	clearChoices()
	if _boxWrapper ~= nil then
		_boxWrapper.Visible = false
	end
	if wasFinaleTree and not _finaleDoneSent then
		_finaleDoneSent = true
		local finaleEvt = RemoteNames.GetEvent(RemoteNames.Events.FinaleEvent)
		if finaleEvt ~= nil then
			finaleEvt:FireServer({ Kind = "FinaleDialogueDone" })
		end
	end
end

-- Анимация портрета: смена настроения (CRT-глитч + упругий поп), разговор (рот в такт) и живой idle!
local function startPortraitAnimation(nextMood: GameTypes.DialoguePortrait, didMoodChange: boolean)
	if _portraitImage == nil then
		return
	end

	_portraitAnimSeq += 1
	local seq = _portraitAnimSeq
	_currentPortraitMood = nextMood
	_moodTransitionActive = false

	_portraitImage.Position = BASE_PORTRAIT_POS
	_portraitImage.Size = BASE_PORTRAIT_SIZE
	_portraitImage.Rotation = 0

	if nextMood == "Player" then
		_portraitImage.Image = _localAvatarUrl
		_portraitImage.ImageRectSize = Vector2.zero
		_portraitImage.ImageRectOffset = Vector2.zero
		_portraitImage.ResampleMode = Enum.ResamplerMode.Default
		_portraitImage.BackgroundTransparency = 0
		_portraitImage.BackgroundColor3 = Color3.fromRGB(22, 26, 36)
		if _portraitCorner ~= nil then
			_portraitCorner.CornerRadius = UDim.new(0.5, 0)
		end
		-- Лёгкий поп-эффект появления аватарки игрока
		_portraitImage.Size = UDim2.fromScale(0.18, 0.78)
		TweenService:Create(
			_portraitImage,
			TweenInfo.new(0.16, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Size = BASE_PORTRAIT_SIZE }
		):Play()
		return
	end

	task.spawn(function()
		-- 1. Короткий CRT-глитч переход при смене настроения Дежурного
		if didMoodChange then
			_moodTransitionActive = true
			if nextMood == "KioskCreepy" or nextMood == "KioskGlitch" then
				AudioController.PlaySfx("StaticGlitch", { VolumeScale = 0.24 })
			end

			applyKioskSheetCell("KioskGlitch", 0)
			if _portraitImage ~= nil then
				_portraitImage.Rotation = if math.random() > 0.5 then 5 else -5
				_portraitImage.Size = UDim2.fromScale(0.23, 0.94)
			end
			task.wait(0.07)
			if _portraitAnimSeq ~= seq then
				return
			end

			applyKioskSheetCell("KioskGlitch", 1)
			if _portraitImage ~= nil then
				_portraitImage.Rotation = -_portraitImage.Rotation * 0.7
			end
			task.wait(0.07)
			if _portraitAnimSeq ~= seq then
				return
			end

			_moodTransitionActive = false
			applyKioskSheetCell(nextMood, 0)
			if _portraitImage ~= nil then
				TweenService:Create(
					_portraitImage,
					TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
					{ Rotation = 0, Size = BASE_PORTRAIT_SIZE }
				):Play()
			end
		else
			applyKioskSheetCell(nextMood, 0)
		end

		-- 2. Основной цикл Talk + Idle пока открыто окно
		local talkOpen = false
		local idlePhase = 0
		local nextIdleSwitchAt = os.clock() + 1.4

		while _portraitAnimSeq == seq do
			if _boxWrapper == nil or not _boxWrapper.Visible or _portraitImage == nil then
				return
			end

			local now = os.clock()
			if _isTyping then
				-- Анимация речи: рот щёлкает + лёгкий подскок ЭЛТ-экрана
				talkOpen = not talkOpen
				applyKioskSheetCell(nextMood, if talkOpen then 2 else 0)
				local shakeX = if nextMood == "KioskCreepy" or nextMood == "KioskGlitch"
					then (math.random() - 0.5) * 0.012
					else 0
				local bobY = if talkOpen then -0.025 else 0
				_portraitImage.Position = UDim2.fromScale(
					BASE_PORTRAIT_POS.X.Scale + shakeX,
					BASE_PORTRAIT_POS.Y.Scale + bobY
				)
				_portraitImage.Rotation = if nextMood == "KioskCreepy"
					then (math.random() - 0.5) * 4
					elseif talkOpen then 1.5
					else -1.2
				task.wait(0.11)
			else
				-- Живой Idle-цикл в зависимости от настроения
				if nextMood == "KioskCreepy" or nextMood == "KioskGlitch" then
					idlePhase = 1 - idlePhase
					applyKioskSheetCell(nextMood, idlePhase)
					_portraitImage.Position = UDim2.fromScale(
						BASE_PORTRAIT_POS.X.Scale + (math.random() - 0.5) * 0.01,
						BASE_PORTRAIT_POS.Y.Scale + (math.random() - 0.5) * 0.015
					)
					_portraitImage.Rotation = (math.random() - 0.5) * 3.2
					task.wait(if nextMood == "KioskGlitch" then 0.14 else 0.22)
				elseif nextMood == "KioskHappy" or nextMood == "KioskSmug" then
					if now >= nextIdleSwitchAt then
						idlePhase = 1 - idlePhase
						applyKioskSheetCell(nextMood, idlePhase)
						nextIdleSwitchAt = now
							+ (if idlePhase == 1 then 0.45 else 1.2 + math.random() * 0.6)
					else
						applyKioskSheetCell(nextMood, idlePhase)
					end
					local sway = math.sin(now * 3.6) * 2.2
					local bob = math.sin(now * 3.6) * 0.014
					_portraitImage.Position =
						UDim2.fromScale(BASE_PORTRAIT_POS.X.Scale, BASE_PORTRAIT_POS.Y.Scale + bob)
					_portraitImage.Rotation = sway
					task.wait(0.06)
				else
					-- Neutral / Annoyed: спокойное дыхание + редкое моргание
					if now >= nextIdleSwitchAt then
						idlePhase = 1 - idlePhase
						applyKioskSheetCell(nextMood, idlePhase)
						nextIdleSwitchAt = now
							+ (if idlePhase == 1 then 0.18 else 2.2 + math.random() * 1.4)
					else
						applyKioskSheetCell(nextMood, idlePhase)
					end
					local sway = math.sin(now * 2.0) * 1.2
					_portraitImage.Position = BASE_PORTRAIT_POS
					_portraitImage.Rotation = sway
					task.wait(0.07)
				end
			end
		end
	end)
end

local function stripRichTags(richText: string): string
	return (string.gsub(richText, "<[^>]+>", ""))
end

local showNode: (nodeId: string?) -> ()
local startTypewriter: (
	speaker: string,
	richText: string,
	portrait: GameTypes.DialoguePortrait?,
	voiceSoundId: string?,
	choices: { GameTypes.DialogueChoice }?,
	nextNodeId: string?,
	onChoicePicked: ((choice: GameTypes.DialogueChoice) -> ())?
) -> ()

local function filterChoices(
	rawChoices: { GameTypes.DialogueChoice }?
): { GameTypes.DialogueChoice }?
	if rawChoices == nil then
		return nil
	end
	local filtered: { GameTypes.DialogueChoice } = {}
	for _, choice in ipairs(rawChoices) do
		local hiddenByOnce = choice.Once == true
			and choice.NextNodeId ~= nil
			and _visitedNodes[choice.NextNodeId] == true
		local missingReq = choice.RequiresVisited ~= nil
			and _visitedNodes[choice.RequiresVisited] ~= true
		if not hiddenByOnce and not missingReq then
			table.insert(filtered, choice)
		end
	end
	if #filtered == 0 then
		return nil
	end
	return filtered
end

local function createChoiceButton(
	choice: GameTypes.DialogueChoice,
	idx: number,
	widthScale: number,
	heightScale: number,
	parent: Instance,
	onChoicePicked: ((choice: GameTypes.DialogueChoice) -> ())?
)
	local btn = Instance.new("TextButton")
	btn.Name = "Choice_" .. tostring(idx)
	btn.LayoutOrder = idx
	btn.AutomaticSize = Enum.AutomaticSize.None
	btn.Size = UDim2.fromScale(widthScale, heightScale)
	btn.BackgroundColor3 = COLORS.Black
	btn.FontFace = PIXEL_FONT
	btn.TextScaled = true
	btn.TextWrapped = true
	btn.TextColor3 = COLORS.ChoiceHover
	btn.Text = "▶ " .. StoryConfig.FormatText(choice.Label)
	btn.Parent = parent

	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = COLORS.FrameBorder
	stroke.Thickness = 2
	stroke.Parent = btn

	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 8)
	pad.PaddingRight = UDim.new(0, 8)
	pad.PaddingTop = UDim.new(0, 4)
	pad.PaddingBottom = UDim.new(0, 4)
	pad.Parent = btn

	addTextConstraint(btn, 8, 13)

	btn.Activated:Connect(function()
		AudioController.PlaySfx("FlashlightClick", { VolumeScale = 0.65 })
		clearChoices()
		if onChoicePicked ~= nil then
			onChoicePicked(choice)
		else
			_isPlayerEcho = true
			startTypewriter(
				Players.LocalPlayer.DisplayName,
				StoryConfig.FormatText(choice.Label),
				"Player",
				nil,
				nil,
				choice.NextNodeId,
				nil
			)
		end
	end)
end

local function renderChoices(
	choices: { GameTypes.DialogueChoice },
	onChoicePicked: ((choice: GameTypes.DialogueChoice) -> ())?
)
	clearChoices()
	if _choicesBar == nil or #choices == 0 then
		return
	end

	if _playerBadgeImg ~= nil then
		_playerBadgeImg.Image = _localAvatarUrl
	end

	local layout = _choicesBar:FindFirstChildWhichIsA("UIListLayout")
	local badgeHolder = _choicesBar:FindFirstChild("PlayerAvatarBadge")
	local count = #choices

	if count <= 3 then
		_choicesBar.Position = UDim2.fromScale(0.5, 0)
		_choicesBar.Size = UDim2.fromScale(1, 0.27)
		if layout ~= nil then
			layout.FillDirection = Enum.FillDirection.Horizontal
		end
		if badgeHolder ~= nil and badgeHolder:IsA("GuiObject") then
			badgeHolder.Visible = true
		end
		local availWidth = 0.86 - (count - 1) * 0.015
		local w = availWidth / count
		for idx, choice in ipairs(choices) do
			createChoiceButton(choice, idx, w, 0.92, _choicesBar, onChoicePicked)
		end
	else
		_choicesBar.Position = UDim2.fromScale(0.5, -0.17)
		_choicesBar.Size = UDim2.fromScale(1, 0.44)
		if layout ~= nil then
			layout.FillDirection = Enum.FillDirection.Vertical
		end
		if badgeHolder ~= nil and badgeHolder:IsA("GuiObject") then
			badgeHolder.Visible = false
		end
		local topCount = math.ceil(count / 2)
		local rowRanges = {
			{ startIdx = 1, endIdx = topCount, order = 1 },
			{ startIdx = topCount + 1, endIdx = count, order = 2 },
		}
		for _, r in ipairs(rowRanges) do
			local rowCount = r.endIdx - r.startIdx + 1
			if rowCount > 0 then
				local row = Instance.new("Frame")
				row.Name = "ChoiceRow"
				row.LayoutOrder = r.order
				row.Size = UDim2.fromScale(1, 0.46)
				row.BackgroundTransparency = 1
				row.Parent = _choicesBar

				local rowLayout = Instance.new("UIListLayout")
				rowLayout.FillDirection = Enum.FillDirection.Horizontal
				rowLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
				rowLayout.VerticalAlignment = Enum.VerticalAlignment.Center
				rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
				rowLayout.Padding = UDim.new(0.015, 0)
				rowLayout.Parent = row

				local w = (0.98 - (rowCount - 1) * 0.015) / rowCount
				for idx = r.startIdx, r.endIdx do
					createChoiceButton(choices[idx], idx, w, 0.94, row, onChoicePicked)
				end
			end
		end
	end

	_choicesBar.Visible = true
	if _continueHint ~= nil then
		_continueHint.Visible = false
	end
end

local _activeOnChoicePicked: ((choice: GameTypes.DialogueChoice) -> ())? = nil

local function finishTypingImmediately()
	if not _isTyping or _bodyLabel == nil then
		return
	end
	_typewriterSeq += 1
	_isTyping = false
	_bodyLabel.MaxVisibleGraphemes = -1
	if _pendingChoices ~= nil and #_pendingChoices > 0 then
		renderChoices(_pendingChoices, _activeOnChoicePicked)
	elseif _continueHint ~= nil then
		_continueHint.Visible = true
		_continueHint.Text = if _pendingNextNodeId ~= nil or _isPlayerEcho
			then "▼ ДАЛЬШЕ"
			else "✓ ЗАКРЫТЬ"
	end
end

startTypewriter = function(
	speaker: string,
	richText: string,
	portrait: GameTypes.DialoguePortrait?,
	voiceSoundId: string?,
	choices: { GameTypes.DialogueChoice }?,
	nextNodeId: string?,
	onChoicePicked: ((choice: GameTypes.DialogueChoice) -> ())?
)
	if _boxWrapper == nil or _bodyLabel == nil or _speakerLabel == nil then
		return
	end

	if voiceSoundId ~= nil and voiceSoundId ~= "" then
		stopActiveVoice(false)
	end
	clearChoices()

	local wasVisible = _boxWrapper.Visible
	local nextMood: GameTypes.DialoguePortrait = portrait or "Kiosk"
	local didMoodChange = wasVisible
		and _currentPortraitMood ~= "Player"
		and nextMood ~= "Player"
		and _currentPortraitMood ~= nextMood

	_boxWrapper.Visible = true
	_typewriterSeq += 1
	local seq = _typewriterSeq
	_isTyping = true
	_pendingChoices = choices
	_pendingNextNodeId = nextNodeId
	_activeOnChoicePicked = onChoicePicked

	startPortraitAnimation(nextMood, didMoodChange)

	_speakerLabel.Text = string.upper(StoryConfig.FormatText(speaker))
	if nextMood == "Player" then
		_speakerLabel.TextColor3 = COLORS.PlayerName
	elseif nextMood == "KioskCreepy" or nextMood == "KioskAnnoyed" then
		_speakerLabel.TextColor3 = COLORS.KioskCreepyName
	elseif nextMood == "KioskHappy" then
		_speakerLabel.TextColor3 = COLORS.KioskHappyName
	else
		_speakerLabel.TextColor3 = COLORS.KioskName
	end

	local formatted = "* " .. StoryConfig.FormatText(richText)
	_bodyLabel.Text = formatted
	_bodyLabel.MaxVisibleGraphemes = 0

	if _continueHint ~= nil then
		_continueHint.Visible = false
	end

	local voiceDur = playVoiceClip(voiceSoundId, false, nil)
	local hasVoice = voiceDur > 0

	local plainLen = utf8.len(stripRichTags(formatted)) or #formatted
	local stepDelay = 1 / TYPEWRITER_CPS
	local isPlayerSpeak = nextMood == "Player"
	local voicePitch = if isPlayerSpeak
		then 1.85
		elseif nextMood == "KioskCreepy" then 0.95
		elseif nextMood == "KioskHappy" then 1.6
		else 1.4

	task.spawn(function()
		for i = 1, plainLen do
			if _typewriterSeq ~= seq then
				return
			end
			if _bodyLabel ~= nil then
				_bodyLabel.MaxVisibleGraphemes = i
			end
			if i % 3 == 1 and not hasVoice then
				AudioController.PlaySfx("FlashlightClick", {
					VolumeScale = 0.18,
					PlaybackSpeed = voicePitch,
				})
			end
			task.wait(stepDelay)
		end

		if _typewriterSeq ~= seq then
			return
		end
		_isTyping = false
		if _bodyLabel ~= nil then
			_bodyLabel.MaxVisibleGraphemes = -1
		end
		if choices ~= nil and #choices > 0 then
			renderChoices(choices, onChoicePicked)
		elseif _continueHint ~= nil then
			_continueHint.Visible = true
			_continueHint.Text = if nextNodeId ~= nil or _isPlayerEcho
				then "▼ ДАЛЬШЕ"
				else "✓ ЗАКРЫТЬ"
		end
	end)
end

showNode = function(nodeId: string?)
	_isPlayerEcho = false
	_isQuickQuip = false
	if _activeTree == nil or nodeId == nil then
		closeDialogue()
		return
	end
	local node = _activeTree.Nodes[nodeId]
	if node == nil then
		closeDialogue()
		return
	end
	local alreadyVisited = _visitedNodes[nodeId] == true
	_visitedNodes[nodeId] = true
	_currentNode = node
	local visibleChoices = filterChoices(node.Choices)
	local voiceRef: string? = if alreadyVisited then nil else (node.VoiceId or node.SoundId)
	startTypewriter(
		node.Speaker,
		node.Text,
		node.Portrait or "Kiosk",
		voiceRef,
		visibleChoices,
		node.NextNodeId,
		nil
	)
	if alreadyVisited and visibleChoices ~= nil and #visibleChoices > 0 then
		finishTypingImmediately()
	end
end

local function handleBoxTap()
	if _boxWrapper == nil or not _boxWrapper.Visible then
		return
	end
	if _isTyping then
		finishTypingImmediately()
		return
	end
	if _choicesBar ~= nil and _choicesBar.Visible then
		return
	end

	AudioController.PlaySfx("FlashlightClick", { VolumeScale = 0.55 })

	if _isQuickQuip then
		closeDialogue()
		return
	end
	if _isPlayerEcho then
		local target = _pendingNextNodeId
		showNode(target)
		return
	end
	if _currentNode ~= nil then
		showNode(_currentNode.NextNodeId)
	else
		closeDialogue()
	end
end

local function openTree(treeId: string, anchor: BasePart?)
	local tree = DialogueConfig.Trees[treeId]
	if tree == nil then
		return
	end
	if treeId == "KioskFinale" then
		_finaleDoneSent = false
	end
	if isBossPaOnlyMode() then
		local firstNode = tree.Nodes[tree.StartNodeId]
		if firstNode ~= nil then
			local vId = firstNode.VoiceId or firstNode.SoundId
			local clipDur = VoiceAtlasConfig.GetDuration(vId)
			showBossSubtitle(
				firstNode.Text,
				nil,
				nil,
				firstNode.Portrait,
				math.max(clipDur + 0.65, 4.0)
			)
			playVoiceClip(vId, false, playQueuedNext)
		end
		return
	end
	_pendingAutoCloseSeq += 1
	_activeTree = tree
	_activeAnchor = anchor
	_visitedNodes = {}
	_isQuickQuip = false
	AudioController.PlaySfx("StaticGlitch", { VolumeScale = 0.28 })
	showNode(tree.StartNodeId)
end

local function openPoke(
	text: string,
	portrait: GameTypes.DialoguePortrait?,
	repeatTreeId: string?,
	anchor: BasePart?,
	voiceId: string?
)
	if isBossPaOnlyMode() then
		local clipDur = VoiceAtlasConfig.GetDuration(voiceId)
		showBossSubtitle(text, nil, nil, portrait, math.max(clipDur + 0.65, 3.2))
		playVoiceClip(voiceId, false, playQueuedNext)
		return
	end
	_pendingAutoCloseSeq += 1
	_activeTree = nil
	_currentNode = nil
	_activeAnchor = anchor
	_isQuickQuip = false
	_isPlayerEcho = false

	local choices: { GameTypes.DialogueChoice } = {}
	if repeatTreeId ~= nil and DialogueConfig.Trees[repeatTreeId] ~= nil then
		table.insert(
			choices,
			{ Label = "Повторить инструктаж", NextNodeId = repeatTreeId }
		)
	end
	table.insert(choices, { Label = "Ладно, ухожу", NextNodeId = nil })

	AudioController.PlaySfx("StaticGlitch", { VolumeScale = 0.22 })
	startTypewriter(
		"Дежурный",
		text,
		portrait or "Kiosk",
		voiceId,
		choices,
		nil,
		function(choice)
			if choice.NextNodeId ~= nil then
				openTree(choice.NextNodeId, anchor)
			else
				closeDialogue()
			end
		end
	)
end

local function showTextCue(text: string, durationSec: number?, color: Color3?, sfxId: string?)
	if sfxId ~= nil and sfxId ~= "" then
		AudioController.PlaySfx(sfxId, { VolumeScale = 0.72 })
	end
	if _textCueFrame == nil or _textCueLabel == nil then
		return
	end
	_textCueSeq += 1
	local seq = _textCueSeq
	_textCueLabel.Text = StoryConfig.FormatText(text)
	_textCueLabel.TextColor3 = color or COLORS.White
	_textCueFrame.Visible = true
	task.delay(durationSec or 2.8, function()
		if _textCueSeq == seq and _textCueFrame ~= nil then
			_textCueFrame.Visible = false
		end
	end)
end

showBossSubtitle = function(
	text: string,
	actor: string?,
	speakerOverride: string?,
	mood: GameTypes.DialoguePortrait?,
	durationSec: number
)
	if _bossSubFrame == nil or _bossSubSpeaker == nil or _bossSubBody == nil then
		return
	end
	_bossSubSeq += 1
	local seq = _bossSubSeq
	local speakerTxt, speakerCol, strokeCol = resolveSpeakerVisual(actor, speakerOverride, mood)
	_bossSubSpeaker.Text = speakerTxt
	_bossSubSpeaker.TextColor3 = speakerCol
	if _bossSubStroke ~= nil then
		_bossSubStroke.Color = strokeCol
	end
	_bossSubBody.Text = StoryConfig.FormatText(text)
	_bossSubFrame.Visible = true
	task.delay(math.max(durationSec, 2.2), function()
		if _bossSubSeq == seq and _bossSubFrame ~= nil then
			_bossSubFrame.Visible = false
		end
	end)
end

local function openQuickQuip(
	text: string,
	portrait: GameTypes.DialoguePortrait?,
	durationSec: number?,
	voiceId: string?,
	actor: string?,
	speakerOverride: string?,
	priority: number?,
	cutStaticAtEnd: boolean?,
	keepAcrossTransition: boolean?
)
	local prio = priority or 2
	local clipDur = VoiceAtlasConfig.GetDuration(voiceId)
	local totalHold = math.max(durationSec or 0, if clipDur > 0 then (clipDur + 0.65) else 4.2, 2.5)

	if isBossPaOnlyMode() then
		_cornerSeq += 1
		local seq = _cornerSeq
		_activePriority = prio
		_activeVoiceKeep = keepAcrossTransition == true
		showBossSubtitle(text, actor, speakerOverride, portrait, totalHold)
		local startedDur = playVoiceClip(voiceId, cutStaticAtEnd, function()
			if _cornerSeq ~= seq then
				return
			end
			if _activePriority == prio then
				_activePriority = 0
			end
			playQueuedNext()
		end)
		if startedDur == 0 then
			_activeVoiceEndsAt = os.clock() + totalHold
			task.delay(totalHold, function()
				if _cornerSeq == seq then
					if _activePriority == prio then
						_activePriority = 0
					end
					playQueuedNext()
				end
			end)
		end
		return
	end
	if _cornerFrame == nil or _cornerBody == nil or _cornerSpeaker == nil then
		return
	end
	-- Если открыт большой интерактивный диалог с Киоском — не наслаиваем поверх него
	if _activeTree ~= nil and _boxWrapper ~= nil and _boxWrapper.Visible then
		return
	end

	_cornerSeq += 1
	local seq = _cornerSeq
	local mood: GameTypes.DialoguePortrait = portrait or "Kiosk"
	local moodStr = if mood == "Player" then "Kiosk" else mood
	local spkText, spkColor = resolveSpeakerVisual(actor, speakerOverride, mood)

	applyKioskSheetCellTo(_cornerPortrait, moodStr, 0, nil)
	_cornerSpeaker.Text = spkText
	_cornerSpeaker.TextColor3 = spkColor

	local formatted = StoryConfig.FormatText(text)
	_cornerBody.Text = formatted
	_cornerBody.MaxVisibleGraphemes = 0

	-- Во время раунда по краям находятся игровые панели. В центре
	-- верхней строки оставляем место для короткой реплики Дежурного.
	local round = Workspace:GetAttribute("ActiveRound")
	local centered = round == "RadioTower"
		or round == "Warehouse"
		or round == "Cabin"
		or round == "Archive"
	local shown = if centered then UDim2.fromScale(0.525, 0.005) else _cornerPosShown
	local hidden = if centered then UDim2.fromScale(0.525, -0.32) else _cornerPosHidden
	_cornerFrame.AnchorPoint = if centered then Vector2.new(0.5, 0) else Vector2.zero
	_cornerFrame.Size = if centered
		then UDim2.fromScale(0.50, 0.20)
		else UDim2.fromScale(0.36, 0.145)
	local limit = _cornerFrame:FindFirstChildOfClass("UISizeConstraint")
	if limit then
		limit.MinSize = Vector2.new(220, if centered then 58 else 70)
		limit.MaxSize = Vector2.new(if centered then 510 else 365, 108)
	end
	local inset = _cornerFrame:FindFirstChildOfClass("UIPadding")
	if inset then
		inset.PaddingTop = UDim.new(0, if centered then 6 else 10)
		inset.PaddingBottom = UDim.new(0, 10)
	end
	local left = if centered then 0.18 else 0.26
	_cornerSpeaker.Position = UDim2.fromScale(left, 0)
	_cornerSpeaker.Size = UDim2.fromScale(1 - left, 0.24)
	_cornerBody.Position = UDim2.fromScale(left, 0.25)
	_cornerBody.Size = UDim2.fromScale(1 - left, 0.75)
	if _cornerPortrait then
		_cornerPortrait.Size = UDim2.fromScale(left - 0.02, 0.92)
	end
	_cornerFrame.Visible = true
	_cornerFrame.Position = hidden
	TweenService:Create(
		_cornerFrame,
		TweenInfo.new(
			0.22,
			if centered then Enum.EasingStyle.Quad else Enum.EasingStyle.Back,
			Enum.EasingDirection.Out
		),
		{ Position = shown }
	):Play()

	_activePriority = prio
	_activeVoiceKeep = keepAcrossTransition == true
	local voiceDur = playVoiceClip(voiceId, cutStaticAtEnd, function()
		playQueuedNext()
	end)
	-- Мягкий одиночный щелчок без навязчивого спама бипами в бою
	AudioController.PlaySfx("StaticGlitch", { VolumeScale = 0.14 })

	local plainLen = utf8.len(stripRichTags(formatted)) or #formatted
	local typeSeconds = plainLen / 56
	local holdSeconds = math.max(totalHold - typeSeconds, 1.2)
	if voiceDur > 0 then
		holdSeconds = math.max(holdSeconds, math.max(1.2, voiceDur - typeSeconds + 0.55))
	else
		_activeVoiceEndsAt = os.clock() + totalHold
	end

	task.spawn(function()
		local talkOpen = false
		local stepDelay = 1 / 56
		for i = 1, plainLen do
			if _cornerSeq ~= seq then
				return
			end
			if _cornerBody ~= nil then
				_cornerBody.MaxVisibleGraphemes = i
			end
			if i % 6 == 1 then
				talkOpen = not talkOpen
				applyKioskSheetCellTo(_cornerPortrait, moodStr, if talkOpen then 2 else 0, nil)
			end
			task.wait(stepDelay)
		end

		if _cornerSeq ~= seq then
			return
		end
		if _cornerBody ~= nil then
			_cornerBody.MaxVisibleGraphemes = -1
		end
		applyKioskSheetCellTo(_cornerPortrait, moodStr, 0, nil)

		-- Лёгкий idle-кадр пока висит угловая плашка
		local endAt = os.clock() + holdSeconds
		local idlePhase = 0
		while os.clock() < endAt do
			if _cornerSeq ~= seq then
				return
			end
			idlePhase = 1 - idlePhase
			applyKioskSheetCellTo(_cornerPortrait, moodStr, idlePhase, nil)
			task.wait(if moodStr == "KioskCreepy" or moodStr == "KioskGlitch" then 0.24 else 0.75)
		end

		if _cornerSeq ~= seq or _cornerFrame == nil then
			return
		end
		local hideTween = TweenService:Create(
			_cornerFrame,
			TweenInfo.new(0.24, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
			{ Position = hidden }
		)
		hideTween:Play()
		task.delay(0.26, function()
			if _cornerSeq == seq and _cornerFrame ~= nil then
				_cornerFrame.Visible = false
			end
		end)
		if voiceDur == 0 then
			_activePriority = 0
			playQueuedNext()
		end
	end)
end

playQueuedNext = function()
	if #_voiceQueue == 0 then
		return
	end
	local item = table.remove(_voiceQueue, 1) :: QueuedVoiceItem
	if item.MaxDelaySec ~= nil and item.SentAt ~= nil then
		if (Workspace:GetServerTimeNow() - item.SentAt) > item.MaxDelaySec then
			-- Expired urgent cue: show text without queueing stale voice.
			showTextCue(item.Text, 2.2, Color3.fromRGB(255, 224, 96), nil)
			playQueuedNext()
			return
		end
	end
	openQuickQuip(
		item.Text,
		item.Portrait,
		item.Duration,
		item.VoiceId,
		item.Actor,
		item.Speaker,
		item.Priority,
		item.CutStaticAtEnd,
		item.KeepAcrossTransition
	)
end

local function playIntroCredits(playerGui: PlayerGui)
	if
		_introPlayed
		or Workspace:GetAttribute("ActiveRound")
		or Workspace:GetAttribute("FinaleActive")
	then
		return
	end
	_introPlayed = true

	local lines = DialogueConfig.IntroCredits
	if #lines == 0 then
		return
	end

	local overlay = Instance.new("ScreenGui")
	overlay.Name = "IntroCreditsUI"
	overlay.ResetOnSpawn = false
	overlay.IgnoreGuiInset = true
	overlay.DisplayOrder = 40
	overlay.Parent = playerGui
	_trove:Add(overlay)

	local bg = Instance.new("TextButton")
	bg.Name = "Backdrop"
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = COLORS.Black
	bg.Text = ""
	bg.AutoButtonColor = false
	bg.Parent = overlay

	local lineLabel = Instance.new("TextLabel")
	lineLabel.Name = "CreditLine"
	lineLabel.AnchorPoint = Vector2.new(0.5, 0.5)
	lineLabel.Position = UDim2.fromScale(0.5, 0.48)
	lineLabel.Size = UDim2.fromScale(0.78, 0.34)
	lineLabel.BackgroundTransparency = 1
	lineLabel.FontFace = PIXEL_FONT
	lineLabel.RichText = true
	lineLabel.TextScaled = true
	lineLabel.TextWrapped = true
	lineLabel.TextColor3 = COLORS.White
	lineLabel.Text = ""
	lineLabel.Parent = bg
	addTextConstraint(lineLabel, 12, 24)

	local hint = Instance.new("TextLabel")
	hint.Name = "TapHint"
	hint.AnchorPoint = Vector2.new(0.5, 1)
	hint.Position = UDim2.fromScale(0.5, 0.90)
	hint.Size = UDim2.fromScale(0.6, 0.06)
	hint.BackgroundTransparency = 1
	hint.FontFace = PIXEL_FONT
	hint.TextScaled = true
	hint.TextColor3 = COLORS.Muted
	hint.Text = "[ НАЖМИ, ЧТОБЫ ПРОДОЛЖИТЬ ]"
	hint.Parent = bg
	addTextConstraint(hint, 8, 13)

	local skipBtn = Instance.new("TextButton")
	skipBtn.Name = "SkipButton"
	skipBtn.AnchorPoint = Vector2.new(1, 0)
	skipBtn.Position = UDim2.fromScale(0.96, 0.07)
	skipBtn.Size = UDim2.fromScale(0.22, 0.065)
	local skipSize = Instance.new("UISizeConstraint")
	skipSize.MinSize = Vector2.new(122, 42)
	skipSize.Parent = skipBtn
	skipBtn.BackgroundColor3 = COLORS.Black
	skipBtn.FontFace = PIXEL_FONT
	skipBtn.TextScaled = true
	skipBtn.TextColor3 = COLORS.FrameBorder
	skipBtn.Text = "ПРОПУСТИТЬ >>"
	skipBtn.Parent = bg
	addTextConstraint(skipBtn, 8, 13)

	local skipStroke = Instance.new("UIStroke")
	skipStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	skipStroke.Color = COLORS.FrameBorder
	skipStroke.Thickness = 2
	skipStroke.Parent = skipBtn

	local currentIdx = 0
	local lineSeq = 0
	local lineTyping = false
	local finished = false

	local function finishIntro()
		if finished then
			return
		end
		finished = true
		lineSeq += 1
		stopActiveVoice()
		local fade = TweenService:Create(
			bg,
			TweenInfo.new(0.65, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
			{ BackgroundTransparency = 1 }
		)
		TweenService:Create(
			lineLabel,
			TweenInfo.new(0.4, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
			{ TextTransparency = 1 }
		):Play()
		TweenService:Create(
			hint,
			TweenInfo.new(0.3, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
			{ TextTransparency = 1 }
		):Play()
		skipBtn.Visible = false
		fade:Play()
		task.delay(0.7, function()
			if overlay.Parent ~= nil then
				overlay:Destroy()
			end
		end)
	end

	-- A teammate may enter the lift or the host may start midnight during the credits.
	for _, attr in { "ActiveRound", "FinaleActive" } do
		_trove:Connect(Workspace:GetAttributeChangedSignal(attr), function()
			if Workspace:GetAttribute(attr) then
				finishIntro()
			end
		end)
	end

	local function showCreditLine(idx: number)
		if finished then
			return
		end
		if idx > #lines then
			finishIntro()
			return
		end
		currentIdx = idx
		lineSeq += 1
		local seq = lineSeq
		lineTyping = true

		local raw = StoryConfig.FormatText(lines[idx])
		lineLabel.Text = "* " .. raw
		lineLabel.MaxVisibleGraphemes = 0
		local plainLen = utf8.len(stripRichTags(lineLabel.Text)) or #lineLabel.Text
		local introVoiceId = DialogueConfig.IntroCreditVoiceIds[idx]
		local hasIntroVoice = playVoiceClip(introVoiceId) > 0

		task.spawn(function()
			for i = 1, plainLen do
				if lineSeq ~= seq or finished then
					return
				end
				lineLabel.MaxVisibleGraphemes = i
				if i % 3 == 1 and not hasIntroVoice then
					AudioController.PlaySfx("FlashlightClick", {
						VolumeScale = 0.14,
						PlaybackSpeed = 1.35,
					})
				end
				task.wait(1 / 36)
			end
			if lineSeq == seq and not finished then
				lineTyping = false
				lineLabel.MaxVisibleGraphemes = -1
			end
		end)
	end

	bg.Activated:Connect(function()
		if finished then
			return
		end
		if lineTyping then
			lineSeq += 1
			lineTyping = false
			lineLabel.MaxVisibleGraphemes = -1
		else
			showCreditLine(currentIdx + 1)
		end
	end)

	skipBtn.Activated:Connect(function()
		AudioController.PlaySfx("FlashlightClick", { VolumeScale = 0.55 })
		finishIntro()
	end)

	showCreditLine(1)
end

local function buildGui(playerGui: PlayerGui)
	local existing = playerGui:FindFirstChild("DialogueUI")
	if existing ~= nil then
		existing:Destroy()
	end

	local frameSpec = getFrameSpecForLocalPlayer()

	local gui = Instance.new("ScreenGui")
	gui.Name = "DialogueUI"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.DisplayOrder = 22
	gui.Parent = playerGui
	_trove:Add(gui)
	_gui = gui

	local wrapper = Instance.new("Frame")
	wrapper.Name = "DialogueWrapper"
	wrapper.Visible = false
	wrapper.AnchorPoint = Vector2.new(0.5, 1)
	wrapper.Position = UDim2.fromScale(0.5, 0.97)
	wrapper.Size = UDim2.fromScale(0.88, 0.36)
	wrapper.BackgroundTransparency = 1
	wrapper.Parent = gui
	_boxWrapper = wrapper

	local sizeConstraint = Instance.new("UISizeConstraint")
	sizeConstraint.MaxSize = Vector2.new(820, 290)
	sizeConstraint.MinSize = Vector2.new(300, 155)
	sizeConstraint.Parent = wrapper

	local choicesBar = Instance.new("Frame")
	choicesBar.Name = "ChoicesBar"
	choicesBar.Visible = false
	choicesBar.AnchorPoint = Vector2.new(0.5, 0)
	choicesBar.Position = UDim2.fromScale(0.5, 0)
	choicesBar.Size = UDim2.fromScale(1, 0.27)
	choicesBar.BackgroundTransparency = 1
	choicesBar.Parent = wrapper
	_choicesBar = choicesBar

	local choicesLayout = Instance.new("UIListLayout")
	choicesLayout.FillDirection = Enum.FillDirection.Horizontal
	choicesLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	choicesLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	choicesLayout.SortOrder = Enum.SortOrder.LayoutOrder
	choicesLayout.Padding = UDim.new(0.015, 0)
	choicesLayout.Parent = choicesBar

	local badgeHolder = Instance.new("Frame")
	badgeHolder.Name = "PlayerAvatarBadge"
	badgeHolder.LayoutOrder = 0
	badgeHolder.Size = UDim2.fromScale(0.11, 0.92)
	badgeHolder.BackgroundColor3 = COLORS.Black
	badgeHolder.Parent = choicesBar

	local badgeAspect = Instance.new("UIAspectRatioConstraint")
	badgeAspect.AspectRatio = 1
	badgeAspect.Parent = badgeHolder

	local badgeCorner = Instance.new("UICorner")
	badgeCorner.CornerRadius = UDim.new(0.5, 0)
	badgeCorner.Parent = badgeHolder

	local badgeStroke = Instance.new("UIStroke")
	badgeStroke.Color = COLORS.PlayerName
	badgeStroke.Thickness = 2
	badgeStroke.Parent = badgeHolder

	local badgeImg = Instance.new("ImageLabel")
	badgeImg.Name = "Headshot"
	badgeImg.Size = UDim2.fromScale(1, 1)
	badgeImg.BackgroundTransparency = 1
	badgeImg.Image = _localAvatarUrl
	badgeImg.Parent = badgeHolder

	local badgeImgCorner = Instance.new("UICorner")
	badgeImgCorner.CornerRadius = UDim.new(0.5, 0)
	badgeImgCorner.Parent = badgeImg
	_playerBadgeImg = badgeImg

	local box = Instance.new("ImageLabel")
	box.Name = "DialogueBox"
	box.AnchorPoint = Vector2.new(0.5, 1)
	box.Position = UDim2.fromScale(0.5, 1)
	box.Size = UDim2.fromScale(1, 0.70)
	box.BackgroundTransparency = 1
	box.Image = frameSpec.Image
	box.ScaleType = Enum.ScaleType.Slice
	box.SliceCenter = frameSpec.SliceCenter
	box.SliceScale = frameSpec.SliceScale or 0.55
	box.ResampleMode = Enum.ResamplerMode.Pixelated
	box.Parent = wrapper
	_boxFrame = box

	local tapBtn = Instance.new("TextButton")
	tapBtn.Name = "TapArea"
	tapBtn.Size = UDim2.fromScale(1, 1)
	tapBtn.BackgroundTransparency = 1
	tapBtn.Text = ""
	tapBtn.ZIndex = 2
	tapBtn.Parent = box
	_trove:Connect(tapBtn.Activated, handleBoxTap)

	local innerPad = Instance.new("UIPadding")
	innerPad.PaddingLeft = UDim.new(0, 28)
	innerPad.PaddingRight = UDim.new(0, 28)
	innerPad.PaddingTop = UDim.new(0, 20)
	innerPad.PaddingBottom = UDim.new(0, 20)
	innerPad.Parent = box

	-- Портрет по центру своей колонки (AnchorPoint 0.5, 0.5 — чтобы красиво наклонялся и подскакивал!)
	local portrait = Instance.new("ImageLabel")
	portrait.Name = "Portrait"
	portrait.AnchorPoint = Vector2.new(0.5, 0.5)
	portrait.Position = BASE_PORTRAIT_POS
	portrait.Size = BASE_PORTRAIT_SIZE
	portrait.BackgroundTransparency = 1
	portrait.ScaleType = Enum.ScaleType.Fit
	portrait.ResampleMode = Enum.ResamplerMode.Pixelated
	portrait.ZIndex = 1
	portrait.Parent = box
	_portraitImage = portrait

	local pAspect = Instance.new("UIAspectRatioConstraint")
	pAspect.AspectRatio = 1
	pAspect.Parent = portrait

	local pCorner = Instance.new("UICorner")
	pCorner.CornerRadius = UDim.new(0, 0)
	pCorner.Parent = portrait
	_portraitCorner = pCorner

	applyKioskSheetCell("Kiosk", 0)

	local speaker = Instance.new("TextLabel")
	speaker.Name = "Speaker"
	speaker.Position = UDim2.fromScale(0.24, 0)
	speaker.Size = UDim2.fromScale(0.65, 0.18)
	speaker.BackgroundTransparency = 1
	speaker.FontFace = PIXEL_FONT
	speaker.TextXAlignment = Enum.TextXAlignment.Left
	speaker.TextScaled = true
	speaker.TextColor3 = COLORS.KioskName
	speaker.Text = "ДЕЖУРНЫЙ"
	speaker.ZIndex = 1
	speaker.Parent = box
	addTextConstraint(speaker, 8, 14)
	_speakerLabel = speaker

	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "CloseButton"
	closeBtn.AnchorPoint = Vector2.new(1, 0)
	closeBtn.Position = UDim2.fromScale(1, 0)
	closeBtn.Size = UDim2.fromScale(0.08, 0.22)
	closeBtn.BackgroundColor3 = COLORS.Black
	closeBtn.FontFace = PIXEL_FONT
	closeBtn.TextScaled = true
	closeBtn.TextColor3 = COLORS.Danger
	closeBtn.Text = "X"
	closeBtn.ZIndex = 4
	closeBtn.Parent = box
	addTextConstraint(closeBtn, 9, 15)
	_closeBtn = closeBtn

	local closeStroke = Instance.new("UIStroke")
	closeStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	closeStroke.Color = COLORS.FrameBorder
	closeStroke.Thickness = 1.5
	closeStroke.Parent = closeBtn

	_trove:Connect(closeBtn.Activated, function()
		AudioController.PlaySfx("FlashlightClick", { VolumeScale = 0.6 })
		closeDialogue()
	end)

	local body = Instance.new("TextLabel")
	body.Name = "Body"
	body.Position = UDim2.fromScale(0.24, 0.21)
	body.Size = UDim2.fromScale(0.75, 0.62)
	body.BackgroundTransparency = 1
	body.FontFace = PIXEL_FONT
	body.RichText = true
	body.TextXAlignment = Enum.TextXAlignment.Left
	body.TextYAlignment = Enum.TextYAlignment.Top
	body.TextScaled = true
	body.TextWrapped = true
	body.TextColor3 = COLORS.White
	body.Text = ""
	body.ZIndex = 1
	body.Parent = box
	addTextConstraint(body, 11, 19)
	_bodyLabel = body

	local cont = Instance.new("TextLabel")
	cont.Name = "ContinueHint"
	cont.Visible = false
	cont.AnchorPoint = Vector2.new(1, 1)
	cont.Position = UDim2.fromScale(1, 1)
	cont.Size = UDim2.fromScale(0.32, 0.16)
	cont.BackgroundTransparency = 1
	cont.FontFace = PIXEL_FONT
	cont.TextXAlignment = Enum.TextXAlignment.Right
	cont.TextScaled = true
	cont.TextColor3 = COLORS.PlayerName
	cont.Text = "▼ ДАЛЬШЕ"
	cont.ZIndex = 1
	cont.Parent = box
	addTextConstraint(cont, 8, 12)
	_continueHint = cont

	-- Компактная угловая мини-плашка Дежурного (слева сверху под Topbar, не перехватывает нажатия)
	local corner = Instance.new("ImageLabel")
	corner.Name = "CornerQuip"
	corner.Visible = false
	corner.Active = false
	corner.Position = _cornerPosHidden
	corner.Size = UDim2.fromScale(0.36, 0.145)
	corner.BackgroundTransparency = 1
	corner.Image = frameSpec.Image
	corner.ScaleType = Enum.ScaleType.Slice
	corner.SliceCenter = frameSpec.SliceCenter
	corner.SliceScale = (frameSpec.SliceScale or 0.55) * 0.65
	corner.ResampleMode = Enum.ResamplerMode.Pixelated
	corner.Parent = gui
	_cornerFrame = corner
	_trove:Connect(corner:GetPropertyChangedSignal("Visible"), function()
		playerGui:SetAttribute("CornerQuipVisible", corner.Visible)
	end)
	_trove:Add(function()
		playerGui:SetAttribute("CornerQuipVisible", nil)
	end)

	local cornerLimit = Instance.new("UISizeConstraint")
	cornerLimit.MinSize = Vector2.new(220, 70)
	cornerLimit.MaxSize = Vector2.new(365, 108)
	cornerLimit.Parent = corner

	local cornerPad = Instance.new("UIPadding")
	cornerPad.PaddingLeft = UDim.new(0, 14)
	cornerPad.PaddingRight = UDim.new(0, 14)
	cornerPad.PaddingTop = UDim.new(0, 10)
	cornerPad.PaddingBottom = UDim.new(0, 10)
	cornerPad.Parent = corner

	local cPortrait = Instance.new("ImageLabel")
	cPortrait.Name = "CornerPortrait"
	cPortrait.AnchorPoint = Vector2.new(0, 0.5)
	cPortrait.Position = UDim2.fromScale(0, 0.5)
	cPortrait.Size = UDim2.fromScale(0.24, 0.92)
	cPortrait.BackgroundTransparency = 1
	cPortrait.ScaleType = Enum.ScaleType.Fit
	cPortrait.ResampleMode = Enum.ResamplerMode.Pixelated
	cPortrait.Parent = corner
	_cornerPortrait = cPortrait

	local cAspect = Instance.new("UIAspectRatioConstraint")
	cAspect.AspectRatio = 1
	cAspect.Parent = cPortrait

	local cSpeaker = Instance.new("TextLabel")
	cSpeaker.Name = "CornerSpeaker"
	cSpeaker.Position = UDim2.fromScale(0.26, 0)
	cSpeaker.Size = UDim2.fromScale(0.74, 0.24)
	cSpeaker.BackgroundTransparency = 1
	cSpeaker.FontFace = PIXEL_FONT
	cSpeaker.TextXAlignment = Enum.TextXAlignment.Left
	cSpeaker.TextScaled = true
	cSpeaker.TextColor3 = COLORS.KioskName
	cSpeaker.Text = "ДЕЖУРНЫЙ"
	cSpeaker.Parent = corner
	addTextConstraint(cSpeaker, 7, 11)
	_cornerSpeaker = cSpeaker

	local cBody = Instance.new("TextLabel")
	cBody.Name = "CornerBody"
	cBody.Position = UDim2.fromScale(0.26, 0.25)
	cBody.Size = UDim2.fromScale(0.74, 0.75)
	cBody.BackgroundTransparency = 1
	cBody.FontFace = PIXEL_FONT
	cBody.RichText = true
	cBody.TextXAlignment = Enum.TextXAlignment.Left
	cBody.TextYAlignment = Enum.TextYAlignment.Top
	cBody.TextScaled = true
	cBody.TextWrapped = true
	cBody.TextColor3 = COLORS.White
	cBody.Text = ""
	cBody.Parent = corner
	addTextConstraint(cBody, 8, 12)
	_cornerBody = cBody

	-- Боевые субтитры (PA-режим босса: различение Дежурного №66 и Вируса США-99)
	local bSub = Instance.new("Frame")
	bSub.Name = "BossSubtitle"
	bSub.Visible = false
	bSub.Active = false
	bSub.AnchorPoint = Vector2.new(0.5, 1)
	bSub.Position = UDim2.fromScale(0.5, 0.81)
	bSub.Size = UDim2.fromScale(0.58, 0.11)
	bSub.BackgroundColor3 = Color3.fromRGB(10, 12, 16)
	bSub.BackgroundTransparency = 0.16
	bSub.BorderSizePixel = 0
	bSub.ZIndex = 12
	bSub.Parent = gui
	_bossSubFrame = bSub

	local bCorner = Instance.new("UICorner")
	bCorner.CornerRadius = UDim.new(0, 8)
	bCorner.Parent = bSub

	local bStroke = Instance.new("UIStroke")
	bStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	bStroke.Color = COLORS.KioskName
	bStroke.Thickness = 2
	bStroke.Parent = bSub
	_bossSubStroke = bStroke

	local bLimit = Instance.new("UISizeConstraint")
	bLimit.MinSize = Vector2.new(260, 50)
	bLimit.MaxSize = Vector2.new(590, 80)
	bLimit.Parent = bSub

	local bPad = Instance.new("UIPadding")
	bPad.PaddingLeft = UDim.new(0, 12)
	bPad.PaddingRight = UDim.new(0, 12)
	bPad.PaddingTop = UDim.new(0, 6)
	bPad.PaddingBottom = UDim.new(0, 6)
	bPad.Parent = bSub

	local bSpk = Instance.new("TextLabel")
	bSpk.Name = "Speaker"
	bSpk.Position = UDim2.fromScale(0, 0)
	bSpk.Size = UDim2.fromScale(1, 0.28)
	bSpk.BackgroundTransparency = 1
	bSpk.FontFace = PIXEL_FONT
	bSpk.TextXAlignment = Enum.TextXAlignment.Left
	bSpk.TextScaled = true
	bSpk.TextColor3 = COLORS.KioskName
	bSpk.Text = "ДЕЖУРНЫЙ №66"
	bSpk.ZIndex = 13
	bSpk.Parent = bSub
	addTextConstraint(bSpk, 8, 12)
	_bossSubSpeaker = bSpk

	local bBody = Instance.new("TextLabel")
	bBody.Name = "Body"
	bBody.Position = UDim2.fromScale(0, 0.30)
	bBody.Size = UDim2.fromScale(1, 0.70)
	bBody.BackgroundTransparency = 1
	bBody.Font = Enum.Font.GothamBold
	bBody.RichText = true
	bBody.TextXAlignment = Enum.TextXAlignment.Left
	bBody.TextYAlignment = Enum.TextYAlignment.Center
	bBody.TextScaled = true
	bBody.TextWrapped = true
	bBody.TextColor3 = COLORS.White
	bBody.Text = ""
	bBody.ZIndex = 13
	bBody.Parent = bSub
	addTextConstraint(bBody, 11, 18)
	_bossSubBody = bBody

	-- Лёгкий текстовый тост без озвучки (F_QA01, F_QA06, F_QA12, Phase 1 F_BS03)
	local tCue = Instance.new("Frame")
	tCue.Name = "TextCueToast"
	tCue.Visible = false
	tCue.Active = false
	tCue.AnchorPoint = Vector2.new(0.5, 0)
	tCue.Position = UDim2.fromScale(0.5, 0.21)
	tCue.Size = UDim2.fromScale(0.46, 0.065)
	tCue.BackgroundColor3 = Color3.fromRGB(16, 18, 24)
	tCue.BackgroundTransparency = 0.14
	tCue.BorderSizePixel = 0
	tCue.ZIndex = 14
	tCue.Parent = gui
	_textCueFrame = tCue

	local tCorner = Instance.new("UICorner")
	tCorner.CornerRadius = UDim.new(0, 6)
	tCorner.Parent = tCue

	local tStroke = Instance.new("UIStroke")
	tStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	tStroke.Color = Color3.fromRGB(245, 192, 68)
	tStroke.Thickness = 1.6
	tStroke.Parent = tCue

	local tLimit = Instance.new("UISizeConstraint")
	tLimit.MinSize = Vector2.new(210, 34)
	tLimit.MaxSize = Vector2.new(460, 52)
	tLimit.Parent = tCue

	local tLbl = Instance.new("TextLabel")
	tLbl.Name = "Text"
	tLbl.Size = UDim2.fromScale(1, 1)
	tLbl.BackgroundTransparency = 1
	tLbl.Font = Enum.Font.GothamBold
	tLbl.TextScaled = true
	tLbl.TextWrapped = true
	tLbl.TextColor3 = COLORS.White
	tLbl.Text = ""
	tLbl.ZIndex = 15
	tLbl.Parent = tCue
	addTextConstraint(tLbl, 10, 16)
	_textCueLabel = tLbl
end

function DialogueController.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function DialogueController.Start()
	local localPlayer = Players.LocalPlayer
	local playerGui = SafeWait.WaitForChildWarn(localPlayer, "PlayerGui")
	if playerGui == nil or not playerGui:IsA("PlayerGui") then
		return
	end

	task.spawn(function()
		local ok, content = pcall(function()
			return Players:GetUserThumbnailAsync(
				localPlayer.UserId,
				Enum.ThumbnailType.HeadShot,
				Enum.ThumbnailSize.Size180x180
			)
		end)
		if ok and typeof(content) == "string" then
			_localAvatarUrl = content
			if _playerBadgeImg ~= nil then
				_playerBadgeImg.Image = content
			end
		end
	end)

	buildGui(playerGui)
	ensureVoiceAtlasSounds()

	if Workspace:GetAttribute("ShiftStarted") == true then
		playIntroCredits(playerGui)
	else
		_trove:Connect(Workspace:GetAttributeChangedSignal("ShiftStarted"), function()
			if Workspace:GetAttribute("ShiftStarted") == true then
				playIntroCredits(playerGui)
			end
		end)
	end

	local function onBossModeChanged()
		if isBossPaOnlyMode() then
			closeDialogue()
			_cornerSeq += 1
			if _cornerFrame ~= nil then
				_cornerFrame.Visible = false
			end
		else
			_bossSubSeq += 1
			if _bossSubFrame ~= nil then
				_bossSubFrame.Visible = false
			end
		end
	end
	_trove:Connect(Workspace:GetAttributeChangedSignal("Boss66Active"), onBossModeChanged)
	_trove:Connect(Workspace:GetAttributeChangedSignal("Boss66ArenaActive"), onBossModeChanged)

	_trove:Connect(Workspace:GetAttributeChangedSignal("ActiveRound"), function()
		if Workspace:GetAttribute("ActiveRound") == nil and not _activeVoiceKeep then
			stopActiveVoice(true)
			_cornerSeq += 1
			if _cornerFrame ~= nil then
				_cornerFrame.Visible = false
			end
		end
	end)

	local evt = RemoteNames.GetEvent(RemoteNames.Events.DialogueTrigger)
	if evt ~= nil then
		_trove:Connect(evt.OnClientEvent, function(payload: unknown)
			if typeof(payload) ~= "table" then
				return
			end
			local data = payload :: {
				Mode: string?,
				TreeId: string?,
				RepeatTreeId: string?,
				Text: string?,
				Actor: string?,
				Speaker: string?,
				Portrait: GameTypes.DialoguePortrait?,
				VoiceId: string?,
				Duration: number?,
				Priority: number?,
				QueueIfBusy: boolean?,
				MaxDelaySec: number?,
				CutStaticAtEnd: boolean?,
				KeepAcrossTransition: boolean?,
				SentAt: number?,
				ClearQueue: boolean?,
				SfxId: string?,
				Color: Color3?,
				Anchor: BasePart?,
				ToastOnly: boolean?,
			}

			local anchor = if typeof(data.Anchor) == "Instance"
					and data.Anchor:IsA("BasePart")
				then data.Anchor
				else nil

			if data.Mode == "Mute" then
				stopActiveVoice(data.ClearQueue == true)
				_cornerSeq += 1
				_bossSubSeq += 1
				_textCueSeq += 1
				if _cornerFrame ~= nil then
					_cornerFrame.Visible = false
				end
				if _bossSubFrame ~= nil then
					_bossSubFrame.Visible = false
				end
				if _textCueFrame ~= nil then
					_textCueFrame.Visible = false
				end
				if _isQuickQuip then
					closeDialogue()
				end
			elseif data.Mode == "TextCue" and typeof(data.Text) == "string" then
				showTextCue(data.Text, data.Duration, data.Color, data.SfxId)
			elseif data.Mode == "LargeVoice" and typeof(data.Text) == "string" then
				local clipDur = VoiceAtlasConfig.GetDuration(data.VoiceId)
				local showDur =
					math.max(data.Duration or 0, if clipDur > 0 then (clipDur + 0.65) else 5.5)
				_activePriority = data.Priority or 5
				_activeVoiceKeep = data.KeepAcrossTransition == true
				_activeVoiceEndsAt = os.clock() + showDur
				if isBossPaOnlyMode() then
					showBossSubtitle(data.Text, data.Actor, data.Speaker, data.Portrait, showDur)
					playVoiceClip(data.VoiceId, data.CutStaticAtEnd, playQueuedNext)
					return
				end
				local spkName = resolveSpeakerVisual(data.Actor, data.Speaker, data.Portrait)
				_activeTree = nil
				_currentNode = nil
				_activeAnchor = nil
				_isQuickQuip = true
				_isPlayerEcho = false
				_pendingAutoCloseSeq += 1
				local closeSeq = _pendingAutoCloseSeq
				AudioController.PlaySfx("StaticGlitch", { VolumeScale = 0.25 })
				startTypewriter(
					spkName,
					data.Text,
					data.Portrait or "Kiosk",
					data.VoiceId,
					nil,
					nil,
					nil
				)
				task.delay(showDur, function()
					if _pendingAutoCloseSeq == closeSeq and _isQuickQuip then
						closeDialogue()
					end
				end)
			elseif
				(data.Mode == "Voice" or data.Mode == "Quip" or data.Mode == "Corner")
				and typeof(data.Text) == "string"
			then
				local prio = data.Priority or 2
				local nowClock = os.clock()
				-- Drop expired urgent audio rather than queueing it late (e.g., F_RX05).
				if data.MaxDelaySec ~= nil and data.SentAt ~= nil then
					if (Workspace:GetServerTimeNow() - data.SentAt) > data.MaxDelaySec then
						showTextCue(data.Text, 2.2, Color3.fromRGB(255, 224, 96), nil)
						return
					end
				end
				local busy = nowClock < _activeVoiceEndsAt and _activePriority > 0
				if busy then
					if prio < _activePriority then
						if data.QueueIfBusy == true and #_voiceQueue < 3 then
							table.insert(_voiceQueue, {
								Mode = data.Mode,
								VoiceId = data.VoiceId,
								Text = data.Text,
								Actor = data.Actor,
								Speaker = data.Speaker,
								Portrait = data.Portrait,
								Priority = prio,
								Duration = data.Duration,
								CutStaticAtEnd = data.CutStaticAtEnd,
								KeepAcrossTransition = data.KeepAcrossTransition,
								SentAt = data.SentAt,
								MaxDelaySec = data.MaxDelaySec,
							})
						end
						return
					elseif
						prio == _activePriority
						and data.QueueIfBusy == true
						and #_voiceQueue < 3
					then
						table.insert(_voiceQueue, {
							Mode = data.Mode,
							VoiceId = data.VoiceId,
							Text = data.Text,
							Actor = data.Actor,
							Speaker = data.Speaker,
							Portrait = data.Portrait,
							Priority = prio,
							Duration = data.Duration,
							CutStaticAtEnd = data.CutStaticAtEnd,
							KeepAcrossTransition = data.KeepAcrossTransition,
							SentAt = data.SentAt,
							MaxDelaySec = data.MaxDelaySec,
						})
						return
					end
				end
				openQuickQuip(
					data.Text,
					data.Portrait,
					data.Duration,
					data.VoiceId,
					data.Actor,
					data.Speaker,
					prio,
					data.CutStaticAtEnd,
					data.KeepAcrossTransition
				)
			elseif data.Mode == "Poke" and typeof(data.Text) == "string" then
				openPoke(data.Text, data.Portrait, data.RepeatTreeId, anchor, data.VoiceId)
			elseif typeof(data.TreeId) == "string" then
				if data.TreeId == "KioskFinale" then
					_finaleDoneSent = false
				end
				if data.ToastOnly == true then
					local tree = DialogueConfig.Trees[data.TreeId]
					local firstNode = if tree ~= nil then tree.Nodes[tree.StartNodeId] else nil
					if firstNode ~= nil then
						openQuickQuip(
							firstNode.Text,
							firstNode.Portrait,
							5.5,
							firstNode.VoiceId or firstNode.SoundId,
							nil,
							nil,
							4,
							false,
							false
						)
					end
				else
					openTree(data.TreeId, anchor)
				end
			end
		end)
	end

	_trove:Connect(RunService.Heartbeat, function()
		if _boxWrapper == nil or not _boxWrapper.Visible or _activeAnchor == nil then
			return
		end
		local char = localPlayer.Character
		local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
		if root == nil or not root:IsA("BasePart") then
			closeDialogue()
			return
		end
		if (root.Position - _activeAnchor.Position).Magnitude > MAX_DIALOGUE_DISTANCE then
			closeDialogue()
		end
	end)
end

function DialogueController.Destroy()
	_portraitAnimSeq += 1
	stopActiveVoice(true)
	if _previewSound ~= nil then
		_previewSound:Stop()
		_previewSound:Destroy()
		_previewSound = nil
	end
	if _previewWatchConn ~= nil then
		_previewWatchConn:Disconnect()
		_previewWatchConn = nil
	end
	_trove:Clean()
end

return DialogueController
