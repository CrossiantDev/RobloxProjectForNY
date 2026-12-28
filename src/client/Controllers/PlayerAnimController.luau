--!strict

local KeyframeSequenceProvider = game:GetService("KeyframeSequenceProvider")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Trove = require(ReplicatedStorage.Packages.Trove)

local PlayerAnimController = {}

local CLIP_NAMES = {
	"FlashlightHold",
	"CarryHeavy",
	"SwimIdle",
	"SwimForward",
	"FrostDowned",
	"ReviveKneel",
	"RepairWork",
	"ConsoleOperate",
	"LockerHide",
}

local FLASHLIGHT_NAMES = {
	"Flashlight",
	"ProFlashlight",
}

local REPAIR_KEYWORDS = {
	"repair",
	"valve",
	"panel",
	"window",
	"clue",
	"furnace",
}

local FADE_SECONDS = 0.18
local SWIM_SPEED_THRESHOLD = 3
local FULL_PRIORITY = Enum.AnimationPriority.Action3
local OVERLAY_PRIORITY = Enum.AnimationPriority.Action2

local _trove = Trove.new()
local _charTrove = Trove.new()
local _initialized = false
local _started = false
local _clipsLoaded = false

local _animations: { [string]: Animation } = {}
local _tracks: { [string]: AnimationTrack } = {}
local _fullTrack: AnimationTrack? = nil
local _fullClip: string? = nil
local _overlayTrack: AnimationTrack? = nil
local _overlayClip: string? = nil
local _heldPrompt: ProximityPrompt? = nil

local _character: Model? = nil
local _humanoid: Humanoid? = nil
local _animator: Animator? = nil

local function loadAnimations()
	local okFolder, folderValue = pcall(function()
		return ReplicatedStorage:WaitForChild("PlayerAnimations", 10)
	end)
	if not okFolder then
		_clipsLoaded = true
		return
	end
	local folderInstance: Instance? = folderValue
	if folderInstance == nil or not folderInstance:IsA("Folder") then
		_clipsLoaded = true
		return
	end
	local folder = folderInstance :: Folder

	for _, clipName in ipairs(CLIP_NAMES) do
		local kfs = folder:FindFirstChild(clipName)
		if kfs ~= nil and kfs:IsA("KeyframeSequence") then
			local okReg, contentId = pcall(function()
				return KeyframeSequenceProvider:RegisterKeyframeSequenceAsync(kfs)
			end)
			if okReg and typeof(contentId) == "string" and contentId ~= "" then
				local animation = Instance.new("Animation")
				animation.Name = clipName
				animation.AnimationId = contentId
				_animations[clipName] = animation
				_trove:Add(animation)
			end
		end
	end
	_clipsLoaded = true
end

local function clearCharacter()
	_charTrove:Clean()
	table.clear(_tracks)
	_fullTrack = nil
	_fullClip = nil
	_overlayTrack = nil
	_overlayClip = nil
	_heldPrompt = nil
	_character = nil
	_humanoid = nil
	_animator = nil
end

local function bindCharacter(character: Model?)
	clearCharacter()
	if character == nil then
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid == nil then
		return
	end
	local animator = humanoid:FindFirstChildOfClass("Animator")
	if animator == nil then
		animator = Instance.new("Animator")
		animator.Parent = humanoid
	end
	_character = character
	_humanoid = humanoid
	_animator = animator
end

local function ensureTrack(clipName: string, priority: Enum.AnimationPriority): AnimationTrack?
	local existing = _tracks[clipName]
	if existing ~= nil then
		return existing
	end
	local animator = _animator
	local animation = _animations[clipName]
	if animator == nil or animation == nil then
		return nil
	end
	local ok, track = pcall(function()
		return animator:LoadAnimation(animation)
	end)
	if not ok or track == nil then
		return nil
	end
	track.Looped = true
	track.Priority = priority
	_tracks[clipName] = track
	local ownedTrack = track
	_charTrove:Add(function()
		pcall(function()
			ownedTrack:Stop(0)
		end)
		pcall(function()
			ownedTrack:Destroy()
		end)
	end)
	return track
end

local function setFullClip(clipName: string?)
	if clipName == _fullClip then
		return
	end
	local previous = _fullTrack
	if previous ~= nil then
		previous:Stop(FADE_SECONDS)
	end
	_fullTrack = nil
	_fullClip = clipName
	if clipName == nil then
		return
	end
	local track = ensureTrack(clipName, FULL_PRIORITY)
	if track == nil then
		return
	end
	track.Priority = FULL_PRIORITY
	track.Looped = true
	track:Play(FADE_SECONDS)
	_fullTrack = track
end

local function setOverlayClip(clipName: string?)
	if clipName == _overlayClip then
		return
	end
	local previous = _overlayTrack
	if previous ~= nil then
		previous:Stop(FADE_SECONDS)
	end
	_overlayTrack = nil
	_overlayClip = clipName
	if clipName == nil then
		return
	end
	local track = ensureTrack(clipName, OVERLAY_PRIORITY)
	if track == nil then
		return
	end
	track.Priority = OVERLAY_PRIORITY
	track.Looped = true
	track:Play(FADE_SECONDS)
	_overlayTrack = track
end

local function isRepairPromptName(text: string): boolean
	local lower = string.lower(text)
	for _, keyword in ipairs(REPAIR_KEYWORDS) do
		if string.find(lower, keyword, 1, true) ~= nil then
			return true
		end
	end
	return false
end

local function isRepairPrompt(prompt: ProximityPrompt?): boolean
	if prompt == nil or prompt.Parent == nil then
		return false
	end
	local node: Instance? = prompt
	local depth = 0
	while node ~= nil and depth < 5 do
		if isRepairPromptName(node.Name) then
			return true
		end
		node = node.Parent
		depth += 1
	end
	return false
end

local function isRevivePrompt(prompt: ProximityPrompt?): boolean
	return prompt ~= nil and prompt.Parent ~= nil and prompt.Name == "RevivePrompt"
end

local function hasActiveFlashlight(player: Player, character: Model): boolean
	if player:GetAttribute("FlashlightOn") == true then
		return true
	end
	for _, child in ipairs(character:GetChildren()) do
		if
			child:IsA("Tool")
			and string.find(string.lower(child.Name), "flashlight", 1, true) ~= nil
		then
			return true
		end
	end
	for _, name in ipairs(FLASHLIGHT_NAMES) do
		local item = character:FindFirstChild(name)
		if item ~= nil and (item:IsA("BasePart") or item:IsA("Model") or item:IsA("Accessory")) then
			return true
		end
	end
	return false
end

local function swimClipFor(humanoid: Humanoid): string
	local speed = 0
	local root = humanoid.RootPart
	if root ~= nil then
		local velocity = root.AssemblyLinearVelocity
		local horizontalSpeed = Vector2.new(velocity.X, velocity.Z).Magnitude
		speed = math.max(velocity.Magnitude, horizontalSpeed)
	end
	if speed > SWIM_SPEED_THRESHOLD then
		return "SwimForward"
	end
	return "SwimIdle"
end

local function resolveState(): (string?, string?)
	local player = Players.LocalPlayer
	if player == nil then
		return nil, nil
	end
	if player:GetAttribute("IsCrouching") == true then
		return nil, nil
	end
	if
		player:GetAttribute("Boss66CutsceneActive") == true
		or Workspace:GetAttribute("Boss66CutsceneActive") == true
	then
		return nil, nil
	end

	local character = _character
	local humanoid = _humanoid
	local animator = _animator
	if character == nil or humanoid == nil or animator == nil or humanoid.Health <= 0 then
		return nil, nil
	end

	local heldPrompt = _heldPrompt
	if heldPrompt ~= nil and heldPrompt.Parent == nil then
		_heldPrompt = nil
		heldPrompt = nil
	end

	if player:GetAttribute("IsDowned") == true then
		return "FrostDowned", nil
	end
	if player:GetAttribute("IsHiding") == true then
		return "LockerHide", nil
	end
	if isRevivePrompt(heldPrompt) then
		return "ReviveKneel", nil
	end
	if isRepairPrompt(heldPrompt) then
		return "RepairWork", nil
	end

	local role = player:GetAttribute("WarehouseRole")
	if humanoid.SeatPart ~= nil or role == "Dispatcher" or role == "Coordinator" then
		return "ConsoleOperate", nil
	end

	if player:GetAttribute("ReactorUnderwater") == true then
		return swimClipFor(humanoid), nil
	end

	if
		player:GetAttribute("IsCarryingCargo") == true
		or player:GetAttribute("CarryingWood") == true
		or player:GetAttribute("CarryingFuse") == true
	then
		return nil, "CarryHeavy"
	end
	if hasActiveFlashlight(player, character) then
		return nil, "FlashlightHold"
	end
	return nil, nil
end

local function update()
	if not _clipsLoaded then
		return
	end
	local fullClip, overlayClip = resolveState()
	setFullClip(fullClip)
	setOverlayClip(overlayClip)
end

function PlayerAnimController.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function PlayerAnimController.Start()
	if _started then
		return
	end
	_started = true

	local localPlayer = Players.LocalPlayer
	_trove:Connect(RunService.RenderStepped, function(_dt: number)
		update()
	end)
	_trove:Connect(ProximityPromptService.PromptButtonHoldBegan, function(prompt: ProximityPrompt)
		_heldPrompt = prompt
	end)
	_trove:Connect(ProximityPromptService.PromptButtonHoldEnded, function(prompt: ProximityPrompt)
		if _heldPrompt == prompt then
			_heldPrompt = nil
		end
	end)
	_trove:Connect(localPlayer.CharacterAdded, function(character: Model)
		bindCharacter(character)
	end)
	_trove:Connect(localPlayer.CharacterRemoving, function()
		clearCharacter()
	end)
	bindCharacter(localPlayer.Character)
	task.spawn(loadAnimations)
end

return PlayerAnimController
