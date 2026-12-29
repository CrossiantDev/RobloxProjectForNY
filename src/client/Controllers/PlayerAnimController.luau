--!strict

-- Live-compatible R15 player animation driver. Uses KeyframePoseSampler directly
-- on Motor6D.Transform / AnimationConstraint.Transform instead of Studio-only
-- KeyframeSequenceProvider:RegisterKeyframeSequence. Runs for every player in
-- the session using replicated attributes so all clients see custom poses.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Trove = require(ReplicatedStorage.Packages.Trove)
local KeyframePoseSampler = require(script.Parent.Parent.Util.KeyframePoseSampler)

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

type PlayerSlot = {
	Player: Player,
	Character: Model?,
	Humanoid: Humanoid?,
	Joints: { [string]: KeyframePoseSampler.Joint },
	FullClip: string?,
	FullTime: number,
	FullWeight: number,
	OverlayClip: string?,
	OverlayTime: number,
	OverlayWeight: number,
	PrevFullClip: string?,
	PrevFullTime: number,
	PrevFullWeight: number,
	PrevOverlayClip: string?,
	PrevOverlayTime: number,
	PrevOverlayWeight: number,
}

local _trove = Trove.new()
local _initialized = false
local _started = false
local _clipsLoaded = false

local _clips: { [string]: KeyframePoseSampler.Clip } = {}
local _slots: { [Player]: PlayerSlot } = {}
local _heldPrompt: ProximityPrompt? = nil
local _localPreviewClip: string? = nil

local function loadClips()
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
			local okParse, parsed = pcall(KeyframePoseSampler.parse, kfs)
			if okParse and parsed ~= nil and next(parsed.Tracks) ~= nil then
				if parsed.Loop then
					KeyframePoseSampler.closeCycle(parsed)
				end
				_clips[clipName] = parsed
			end
		end
	end
	_clipsLoaded = true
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

local function resolveStateForPlayer(
	player: Player,
	character: Model,
	humanoid: Humanoid,
	isLocal: boolean
): (string?, string?)
	if player:GetAttribute("IsSpectatorHost") == true then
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
	if
		player:GetAttribute("ArchiveDead") == true
		or player:GetAttribute("CabinDead") == true
		or player:GetAttribute("IsRagdolled") == true
	then
		return nil, nil
	end
	if humanoid.Health <= 0 then
		return nil, nil
	end

	if isLocal and _localPreviewClip ~= nil then
		if _localPreviewClip == "FlashlightHold" or _localPreviewClip == "CarryHeavy" then
			return nil, _localPreviewClip
		end
		return _localPreviewClip, nil
	end

	if player:GetAttribute("IsDowned") == true then
		return "FrostDowned", nil
	end
	if player:GetAttribute("IsHiding") == true then
		return "LockerHide", nil
	end

	if isLocal then
		local heldPrompt = _heldPrompt
		if heldPrompt ~= nil and heldPrompt.Parent == nil then
			_heldPrompt = nil
			heldPrompt = nil
		end
		if isRevivePrompt(heldPrompt) then
			return "ReviveKneel", nil
		end
		if isRepairPrompt(heldPrompt) then
			return "RepairWork", nil
		end
	end

	local replicatedHold = player:GetAttribute("PlayerHoldAction")
	if replicatedHold == "ReviveKneel" or replicatedHold == "RepairWork" then
		return replicatedHold, nil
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

local function clearSlot(slot: PlayerSlot)
	slot.Character = nil
	slot.Humanoid = nil
	table.clear(slot.Joints)
	slot.FullClip = nil
	slot.FullTime = 0
	slot.FullWeight = 0
	slot.OverlayClip = nil
	slot.OverlayTime = 0
	slot.OverlayWeight = 0
	slot.PrevFullClip = nil
	slot.PrevFullTime = 0
	slot.PrevFullWeight = 0
	slot.PrevOverlayClip = nil
	slot.PrevOverlayTime = 0
	slot.PrevOverlayWeight = 0
end

local function bindSlotCharacter(slot: PlayerSlot, character: Model?)
	clearSlot(slot)
	if character == nil then
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid == nil then
		return
	end
	slot.Character = character
	slot.Humanoid = humanoid
	slot.Joints = KeyframePoseSampler.collectR15Joints(character, nil)
end

local function registerPlayer(player: Player)
	if _slots[player] ~= nil then
		return
	end
	local slot: PlayerSlot = {
		Player = player,
		Character = nil,
		Humanoid = nil,
		Joints = {},
		FullClip = nil,
		FullTime = 0,
		FullWeight = 0,
		OverlayClip = nil,
		OverlayTime = 0,
		OverlayWeight = 0,
		PrevFullClip = nil,
		PrevFullTime = 0,
		PrevFullWeight = 0,
		PrevOverlayClip = nil,
		PrevOverlayTime = 0,
		PrevOverlayWeight = 0,
	}
	_slots[player] = slot
	_trove:Connect(player.CharacterAdded, function(char: Model)
		bindSlotCharacter(slot, char)
	end)
	_trove:Connect(player.CharacterRemoving, function()
		clearSlot(slot)
	end)
	bindSlotCharacter(slot, player.Character)
end

local function stepTime(clip: KeyframePoseSampler.Clip, cur: number, dt: number): number
	if clip.Loop then
		return (cur + dt) % clip.Length
	end
	return math.min(cur + dt, clip.Length)
end

local function updateSlot(slot: PlayerSlot, dt: number, paused: boolean, isLocal: boolean)
	local player = slot.Player
	local char = player.Character
	if char ~= slot.Character then
		bindSlotCharacter(slot, char)
	end
	local activeChar = slot.Character
	local hum = slot.Humanoid
	if activeChar == nil or hum == nil or activeChar.Parent == nil then
		return
	end
	if next(slot.Joints) == nil then
		slot.Joints = KeyframePoseSampler.collectR15Joints(activeChar, nil)
		if next(slot.Joints) == nil then
			return
		end
	end

	local desiredFull, desiredOverlay = resolveStateForPlayer(player, activeChar, hum, isLocal)
	if desiredFull ~= nil and _clips[desiredFull] == nil then
		desiredFull = nil
	end
	if desiredOverlay ~= nil and _clips[desiredOverlay] == nil then
		desiredOverlay = nil
	end

	local step = if paused then 0 else math.clamp(dt, 0, 0.1)
	local fadeRate = if FADE_SECONDS > 0 then math.clamp(dt, 0, 0.1) / FADE_SECONDS else 1

	if desiredFull ~= slot.FullClip then
		if slot.FullClip ~= nil and slot.FullWeight > 0.02 then
			slot.PrevFullClip = slot.FullClip
			slot.PrevFullTime = slot.FullTime
			slot.PrevFullWeight = slot.FullWeight
		end
		slot.FullClip = desiredFull
		slot.FullTime = 0
		slot.FullWeight = 0
	end
	if desiredOverlay ~= slot.OverlayClip then
		if slot.OverlayClip ~= nil and slot.OverlayWeight > 0.02 then
			slot.PrevOverlayClip = slot.OverlayClip
			slot.PrevOverlayTime = slot.OverlayTime
			slot.PrevOverlayWeight = slot.OverlayWeight
		end
		slot.OverlayClip = desiredOverlay
		slot.OverlayTime = 0
		slot.OverlayWeight = 0
	end

	local prevFullName = slot.PrevFullClip
	if prevFullName ~= nil then
		local prevClip = _clips[prevFullName]
		slot.PrevFullWeight = math.max(0, slot.PrevFullWeight - fadeRate)
		if prevClip == nil or slot.PrevFullWeight <= 0.001 then
			slot.PrevFullClip = nil
			slot.PrevFullWeight = 0
		else
			slot.PrevFullTime = stepTime(prevClip, slot.PrevFullTime, step)
			KeyframePoseSampler.applyBlended(
				slot.Joints,
				prevClip,
				slot.PrevFullTime,
				slot.PrevFullWeight
			)
		end
	end

	local fullName = slot.FullClip
	if fullName ~= nil then
		local fullClip = _clips[fullName]
		if fullClip ~= nil then
			slot.FullTime = stepTime(fullClip, slot.FullTime, step)
			slot.FullWeight = math.min(1, slot.FullWeight + fadeRate)
			KeyframePoseSampler.applyBlended(slot.Joints, fullClip, slot.FullTime, slot.FullWeight)
		end
	end

	local prevOverlayName = slot.PrevOverlayClip
	if prevOverlayName ~= nil then
		local prevClip = _clips[prevOverlayName]
		slot.PrevOverlayWeight = math.max(0, slot.PrevOverlayWeight - fadeRate)
		if prevClip == nil or slot.PrevOverlayWeight <= 0.001 then
			slot.PrevOverlayClip = nil
			slot.PrevOverlayWeight = 0
		else
			slot.PrevOverlayTime = stepTime(prevClip, slot.PrevOverlayTime, step)
			KeyframePoseSampler.applyBlended(
				slot.Joints,
				prevClip,
				slot.PrevOverlayTime,
				slot.PrevOverlayWeight
			)
		end
	end

	local overlayName = slot.OverlayClip
	if overlayName ~= nil then
		local overlayClip = _clips[overlayName]
		if overlayClip ~= nil then
			slot.OverlayTime = stepTime(overlayClip, slot.OverlayTime, step)
			slot.OverlayWeight = math.min(1, slot.OverlayWeight + fadeRate)
			KeyframePoseSampler.applyBlended(
				slot.Joints,
				overlayClip,
				slot.OverlayTime,
				slot.OverlayWeight
			)
		end
	end
end

local function update(dt: number)
	if not _clipsLoaded then
		return
	end
	local paused = Workspace:GetAttribute("Paused") == true
	local localPlayer = Players.LocalPlayer
	for player, slot in pairs(_slots) do
		if player.Parent ~= Players then
			clearSlot(slot)
			_slots[player] = nil
		else
			updateSlot(slot, dt, paused, player == localPlayer)
		end
	end
end

function PlayerAnimController.SetLocalPreviewClip(clipName: string?)
	if clipName == nil or clipName == "" then
		_localPreviewClip = nil
		return
	end
	if _clips[clipName] ~= nil then
		_localPreviewClip = clipName
	end
end

function PlayerAnimController.GetActiveClip(player: Player?): (string?, string?)
	local target = player or Players.LocalPlayer
	local slot = if target ~= nil then _slots[target] else nil
	if slot == nil then
		return nil, nil
	end
	return slot.FullClip, slot.OverlayClip
end

function PlayerAnimController.GetLoadedClipCount(): number
	local n = 0
	for _ in pairs(_clips) do
		n += 1
	end
	return n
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

	_trove:Connect(Players.PlayerAdded, registerPlayer)
	_trove:Connect(Players.PlayerRemoving, function(player: Player)
		local slot = _slots[player]
		if slot ~= nil then
			clearSlot(slot)
			_slots[player] = nil
		end
	end)
	for _, player in ipairs(Players:GetPlayers()) do
		registerPlayer(player)
	end

	_trove:Connect(ProximityPromptService.PromptButtonHoldBegan, function(prompt: ProximityPrompt)
		_heldPrompt = prompt
	end)
	_trove:Connect(ProximityPromptService.PromptButtonHoldEnded, function(prompt: ProximityPrompt)
		if _heldPrompt == prompt then
			_heldPrompt = nil
		end
	end)

	-- Apply on Stepped (PreSimulation, after Roblox's Animator) so Motor6D.Transform sticks.
	_trove:Connect(RunService.Stepped, function(_time: number, dt: number)
		update(dt)
	end)
	task.spawn(loadClips)
end

function PlayerAnimController.Destroy()
	for _, slot in pairs(_slots) do
		clearSlot(slot)
	end
	table.clear(_slots)
	_heldPrompt = nil
	_started = false
	_trove:Clean()
end

return PlayerAnimController
