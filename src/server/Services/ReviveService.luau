--!strict

local RoundClock = require(script.Parent.Parent.Util.RoundClock)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Signal = require(ReplicatedStorage.Packages.Signal)
local Trove = require(ReplicatedStorage.Packages.Trove)

local RoundLifecycle = require(script.Parent.Parent.Util.RoundLifecycle)
local DialogueService = require(script.Parent.DialogueService)
local RagdollService = require(script.Parent.RagdollService)

local ReviveService = {}

ReviveService.AllPlayersDowned = Signal.new()

local IMMUNITY_AFTER_REVIVE_SECONDS = 4
local DEFAULT_WALK_SPEED = 16
local DEFAULT_JUMP_POWER = 50

local _trove = Trove.new()
local _initialized = false
local _downed: { [Player]: boolean } = {}
local _immuneUntil: { [Player]: number } = {}
local _prompts: { [Player]: ProximityPrompt } = {}
local _pendingRun: number? = nil
local _resetSeq = 0

local function broadcastDowned(player: Player, isDowned: boolean)
	local evt = RemoteNames.GetEvent(RemoteNames.Events.PlayerDownedChanged)
	if evt ~= nil then
		evt:FireAllClients({
			UserId = player.UserId,
			DisplayName = player.DisplayName,
			IsDowned = isDowned,
		})
	end
end

local function clearPrompt(player: Player)
	local prompt = _prompts[player]
	if prompt ~= nil then
		prompt:Destroy()
		_prompts[player] = nil
	end
end

local function setFrostVisual(char: Model, enabled: boolean)
	local existingHighlight = char:FindFirstChild("FrostbiteHighlight")
	if enabled then
		if existingHighlight == nil then
			local hl = Instance.new("Highlight")
			hl.Name = "FrostbiteHighlight"
			hl.FillColor = Color3.fromRGB(130, 210, 255)
			hl.FillTransparency = 0.45
			hl.OutlineColor = Color3.fromRGB(220, 245, 255)
			hl.OutlineTransparency = 0.1
			hl.Parent = char
		end
	else
		if existingHighlight ~= nil then
			existingHighlight:Destroy()
		end
	end
end

local function applyMovementState(player: Player, isDowned: boolean)
	local char = player.Character
	if char == nil then
		return
	end
	setFrostVisual(char, isDowned)
	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum ~= nil then
		if isDowned then
			hum.WalkSpeed = 0
			hum.JumpPower = 0
		else
			local rawMult = player:GetAttribute("SpeedMultiplier")
			local mult = if typeof(rawMult) == "number" then rawMult else 1
			hum.WalkSpeed = DEFAULT_WALK_SPEED * mult
			hum.JumpPower = DEFAULT_JUMP_POWER
			hum.Health = hum.MaxHealth
		end
	end
end

local function allDowned(): boolean
	local anyPlayer = false
	for _, player in ipairs(Players:GetPlayers()) do
		if player:GetAttribute("IsSpectatorHost") ~= true then
			anyPlayer = true
			if not _downed[player] then
				return false
			end
		end
	end
	return anyPlayer
end

local function checkAllDowned()
	if _pendingRun == RoundLifecycle.Id() or not allDowned() then
		return
	end
	_pendingRun = RoundLifecycle.Id()
	_resetSeq += 1
	local seq = _resetSeq
	RoundLifecycle.Delay(3, function()
		if _resetSeq ~= seq then
			return
		end
		_pendingRun = nil
		if not allDowned() then
			return
		end
		ReviveService.AllPlayersDowned:Fire()
		ReviveService.ResetAllToHub()
	end)
end

function ReviveService.IsDowned(player: Player): boolean
	return _downed[player] == true
end

function ReviveService.IsAllDownedPending(): boolean
	return _pendingRun == RoundLifecycle.Id()
end

function ReviveService.IsImmune(player: Player): boolean
	return RoundClock.Now() < (_immuneUntil[player] or 0)
end

function ReviveService.GetAlivePlayers(): { Player }
	local alive: { Player } = {}
	for _, player in ipairs(Players:GetPlayers()) do
		if
			player:GetAttribute("IsSpectatorHost") ~= true
			and not _downed[player]
			and player.Character ~= nil
		then
			table.insert(alive, player)
		end
	end
	return alive
end

function ReviveService.RevivePlayer(player: Player)
	if not _downed[player] then
		return
	end
	_resetSeq += 1
	_pendingRun = nil
	_downed[player] = false
	_immuneUntil[player] = RoundClock.Now() + IMMUNITY_AFTER_REVIVE_SECONDS
	player:SetAttribute("IsDowned", false)
	clearPrompt(player)
	RagdollService.Unragdoll(player)
	applyMovementState(player, false)
	broadcastDowned(player, false)
end

function ReviveService.DownPlayer(player: Player)
	if _downed[player] or ReviveService.IsImmune(player) then
		return
	end
	local char = player.Character
	if char == nil then
		return
	end
	local root = char:FindFirstChild("HumanoidRootPart")
	if root == nil or not root:IsA("BasePart") then
		return
	end

	_downed[player] = true
	player:SetAttribute("IsDowned", true)
	applyMovementState(player, true)
	broadcastDowned(player, true)
	DialogueService.TriggerPlayerDowned(player)

	clearPrompt(player)
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "RevivePrompt"
	prompt.ActionText = "Поднять"
	prompt.ObjectText = player.DisplayName
	prompt.HoldDuration = GameConfig.REVIVE_HOLD_DURATION
	prompt.MaxActivationDistance = 8
	prompt.ClickablePrompt = true
	prompt.RequiresLineOfSight = false
	prompt.Parent = root
	_prompts[player] = prompt

	prompt.Triggered:Connect(function(rescuer: Player)
		if RoundClock.IsPaused() then
			return
		end
		if rescuer ~= player and not _downed[rescuer] then
			ReviveService.RevivePlayer(player)
			DialogueService.TriggerPlayerRevived()
		end
	end)

	checkAllDowned()
end

function ReviveService.ResetAllToHub()
	local spawnsFolder = Workspace:FindFirstChild("Spawns")
	local spawnPoints: { BasePart } = {}
	if spawnsFolder ~= nil then
		for _, child in ipairs(spawnsFolder:GetChildren()) do
			if child:IsA("SpawnLocation") and child.Enabled then
				table.insert(spawnPoints, child)
			end
		end
	end

	for index, player in ipairs(Players:GetPlayers()) do
		ReviveService.RevivePlayer(player)
		RagdollService.Unragdoll(player)
		local char = player.Character
		if char ~= nil and char.PrimaryPart ~= nil and #spawnPoints > 0 then
			local targetSpawn = spawnPoints[((index - 1) % #spawnPoints) + 1]
			char:PivotTo(targetSpawn.CFrame + Vector3.new(0, 3, 0))
		end
	end
end

function ReviveService.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function ReviveService.Start()
	_trove:Add(ReviveService.AllPlayersDowned)

	local function onPlayerAdded(player: Player)
		_downed[player] = false
		player:SetAttribute("IsDowned", false)
		_trove:Connect(player.CharacterAdded, function()
			_downed[player] = false
			player:SetAttribute("IsDowned", false)
			clearPrompt(player)
		end)
	end

	_trove:Connect(Players.PlayerAdded, onPlayerAdded)
	_trove:Connect(Players.PlayerRemoving, function(player: Player)
		_downed[player] = nil
		_immuneUntil[player] = nil
		clearPrompt(player)
		_trove:Add(task.defer(checkAllDowned))
	end)

	for _, player in ipairs(Players:GetPlayers()) do
		onPlayerAdded(player)
	end
end

function ReviveService.Destroy()
	_trove:Clean()
end

return ReviveService
