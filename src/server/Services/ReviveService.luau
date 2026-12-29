--!strict

local RoundClock = require(script.Parent.Parent.Util.RoundClock)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterPlayer = game:GetService("StarterPlayer")
local Workspace = game:GetService("Workspace")

local AudioConfig = require(ReplicatedStorage.Shared.Config.AudioConfig)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Signal = require(ReplicatedStorage.Packages.Signal)
local Trove = require(ReplicatedStorage.Packages.Trove)

local RoundLifecycle = require(script.Parent.Parent.Util.RoundLifecycle)
local CombatGeometry = require(script.Parent.Parent.Util.CombatGeometry)
local DialogueService = require(script.Parent.DialogueService)
local RagdollService = require(script.Parent.RagdollService)

local ReviveService = {}

ReviveService.AllPlayersDowned = Signal.new()

local IMMUNITY_AFTER_REVIVE_SECONDS = 4
local DEFAULT_WALK_SPEED = 16
local RESCUE_REACH = 8

local _trove = Trove.new()
local _initialized = false
local _frozenUntil: { [Player]: number } = {}
local _immuneUntil: { [Player]: number } = {}
local _rescueTroves: { [Player]: any } = {}
local _pendingRun: number? = nil
local _resetSeq = 0

local function playSfxAt(part: BasePart, sfxId: string, volumeScale: number)
	if part.Parent == nil then
		return
	end
	local spec = AudioConfig.Sfx[sfxId]
	if spec == nil then
		return
	end
	local s = Instance.new("Sound")
	s.SoundId = spec.SoundId
	s.Volume = math.clamp(spec.Volume * volumeScale, 0, 2)
	s.PlaybackSpeed = spec.PlaybackSpeed or 1
	s.RollOffMaxDistance = 55
	s.Parent = part
	s:Play()
	task.delay(2.5, function()
		if s.Parent ~= nil then
			s:Destroy()
		end
	end)
end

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
	local scope = _rescueTroves[player]
	if scope then
		_rescueTroves[player] = nil
		scope:Destroy()
	end
	player:SetAttribute("FrostSeconds", nil)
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
			hum.JumpHeight = 0
		else
			local rawMult = player:GetAttribute("SpeedMultiplier")
			local mult = if typeof(rawMult) == "number" then rawMult else 1
			hum.WalkSpeed = DEFAULT_WALK_SPEED * mult
			hum.JumpPower = StarterPlayer.CharacterJumpPower
			hum.JumpHeight = StarterPlayer.CharacterJumpHeight
			hum.Health = hum.MaxHealth
		end
	end
end

local function inCurrentTeam(player: Player): boolean
	if
		player.Parent ~= Players
		or player:GetAttribute("IsSpectatorHost")
		or player:GetAttribute("ArchiveDead")
		or player:GetAttribute("CabinDead")
	then
		return false
	end
	local round = Workspace:GetAttribute("ActiveRound")
	if round == "Warehouse" then
		local role = player:GetAttribute("WarehouseRole")
		return typeof(role) == "string" and role ~= ""
	end
	if player:GetAttribute("InCabinMinigame") == true then
		return true
	end
	if round == "Cabin" then
		return false
	end
	return typeof(round) ~= "string" or player:GetAttribute("In" .. round .. "Minigame") == true
end

local function allDowned(): boolean
	local anyPlayer = false
	for _, player in ipairs(Players:GetPlayers()) do
		if inCurrentTeam(player) then
			anyPlayer = true
			if not _frozenUntil[player] then
				return false
			end
		end
	end
	return anyPlayer
end

local function bossFightOwnsWipe(): boolean
	return Workspace:GetAttribute("Boss66Active") == true
end

local function checkAllDowned()
	if bossFightOwnsWipe() then
		return
	end
	if _pendingRun == RoundLifecycle.Id() or not allDowned() then
		return
	end
	-- Фиксируем состав команды в момент вайпа: к срабатыванию таймера
	-- атрибуты раунда могут быть уже сброшены finishRound.
	local team = {}
	for _, member in Players:GetPlayers() do
		if inCurrentTeam(member) then
			table.insert(team, member)
		end
	end
	_pendingRun = RoundLifecycle.Id()
	_resetSeq += 1
	local seq = _resetSeq
	RoundLifecycle.Delay(3, function()
		if _resetSeq ~= seq then
			return
		end
		_pendingRun = nil
		if bossFightOwnsWipe() then
			return
		end
		for _, member in team do
			if member.Parent == Players and not _frozenUntil[member] then
				return
			end
		end
		ReviveService.AllPlayersDowned:Fire()
		ReviveService.ResetAllToHub(team)
	end)
end

function ReviveService.IsDowned(player: Player): boolean
	return _frozenUntil[player] ~= nil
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
		if inCurrentTeam(player) and not _frozenUntil[player] and player.Character ~= nil then
			table.insert(alive, player)
		end
	end
	return alive
end

function ReviveService.RevivePlayer(player: Player)
	if not _frozenUntil[player] then
		return
	end
	_resetSeq += 1
	_pendingRun = nil
	_frozenUntil[player] = nil
	_immuneUntil[player] = RoundClock.Now() + IMMUNITY_AFTER_REVIVE_SECONDS
	player:SetAttribute("IsDowned", false)
	clearPrompt(player)
	RagdollService.Unragdoll(player)
	applyMovementState(player, false)
	broadcastDowned(player, false)
end

function ReviveService.DownPlayer(player: Player)
	-- Frostbite and rescue exist only in Reactor and Boss66.
	-- Warehouse, Cabin, and Archive use instant death + death screen + spectate.
	local activeRound = Workspace:GetAttribute("ActiveRound")
	if activeRound == "Warehouse" or activeRound == "Cabin" or activeRound == "Archive" then
		return
	end
	if not inCurrentTeam(player) or _frozenUntil[player] or ReviveService.IsImmune(player) then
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

	clearPrompt(player)
	_frozenUntil[player] = RoundClock.Now() + GameConfig.FROSTBITE_DURATION
	player:SetAttribute("FrostSeconds", GameConfig.FROSTBITE_DURATION)
	player:SetAttribute("IsDowned", true)
	applyMovementState(player, true)
	broadcastDowned(player, true)
	DialogueService.TriggerPlayerDowned(player)

	local scope = Trove.new()
	_rescueTroves[player] = scope
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "RevivePrompt"
	prompt.ActionText = "Поднять"
	prompt.ObjectText = player.DisplayName
	prompt.HoldDuration = GameConfig.REVIVE_HOLD_DURATION
	prompt.MaxActivationDistance = RESCUE_REACH
	prompt.ClickablePrompt = true
	prompt.RequiresLineOfSight = false
	if player:GetAttribute("InRadioTowerMinigame") then
		-- The newly released pump is right next to its former operator.
		-- Give rescue a separate button so it stays available during the hold.
		prompt.KeyboardKeyCode = Enum.KeyCode.H
		prompt.GamepadKeyCode = Enum.KeyCode.ButtonB
		prompt.UIOffset = Vector2.new(0, -82)
	end
	prompt.Parent = root
	scope:Add(prompt)

	scope:Connect(prompt.Triggered, function(rescuer: Player)
		if
			RoundClock.IsPaused()
			or _rescueTroves[player] ~= scope
			or player.Character ~= char
			or not inCurrentTeam(player)
			or not inCurrentTeam(rescuer)
			or rescuer == player
			or _frozenUntil[rescuer]
			or rescuer:GetAttribute("IsHiding")
			or rescuer:GetAttribute("IsRagdolled")
		then
			return
		end
		local helper = rescuer.Character
		local helperRoot = helper and helper:FindFirstChild("HumanoidRootPart")
		local hum = helper and helper:FindFirstChildOfClass("Humanoid")
		if
			not helperRoot
			or not helperRoot:IsA("BasePart")
			or not hum
			or hum.Health <= 0
			or (helperRoot.Position - root.Position).Magnitude > RESCUE_REACH
		then
			return
		end
		if not CombatGeometry.Clear(helperRoot.Position, root.Position, helper, char) then
			playSfxAt(root, "ShopError", 0.45)
			DialogueService.ShowTextCue("Обойди стеллаж.", {
				Targets = { rescuer },
				Duration = 2.4,
			})
			return
		end
		ReviveService.RevivePlayer(player)
		DialogueService.TriggerPlayerRevived()
	end)

	checkAllDowned()
end

function ReviveService.ResetAllToHub(team: { Player }?)
	local spawnsFolder = Workspace:FindFirstChild("Spawns")
	local spawnPoints: { BasePart } = {}
	if spawnsFolder ~= nil then
		for _, child in ipairs(spawnsFolder:GetChildren()) do
			if child:IsA("SpawnLocation") and child.Enabled then
				table.insert(spawnPoints, child)
			end
		end
	end

	for index, player in ipairs(team or Players:GetPlayers()) do
		if player.Parent ~= Players or player:GetAttribute("IsSpectatorHost") then
			continue
		end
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
		player:SetAttribute("IsDowned", false)
		_trove:Connect(player.CharacterAdded, function()
			_frozenUntil[player] = nil
			_immuneUntil[player] = nil
			player:SetAttribute("IsDowned", false)
			clearPrompt(player)
		end)
	end

	_trove:Connect(Players.PlayerAdded, onPlayerAdded)
	_trove:Connect(Players.PlayerRemoving, function(player: Player)
		_frozenUntil[player] = nil
		_immuneUntil[player] = nil
		clearPrompt(player)
		_trove:Add(task.defer(checkAllDowned))
	end)

	for _, player in ipairs(Players:GetPlayers()) do
		onPlayerAdded(player)
	end

	-- Один таймер на смену. При общем поражении приоритет у возврата в холл,
	-- даже если одному участнику до оттаивания оставалась доля секунды.
	_trove:Add(task.spawn(function()
		while true do
			RoundClock.Wait(0.25)
			if next(_frozenUntil) == nil then
				continue
			end
			checkAllDowned()
			local now = RoundClock.Now()
			local wipe = not bossFightOwnsWipe()
				and ReviveService.IsAllDownedPending()
				and allDowned()
			for player, deadline in _frozenUntil do
				local left = math.max(0, math.ceil(deadline - now))
				if wipe then
					left = 0
				elseif left == 0 then
					ReviveService.RevivePlayer(player)
					continue
				end
				if player:GetAttribute("FrostSeconds") ~= left then
					player:SetAttribute("FrostSeconds", left)
				end
			end
		end
	end))
end

function ReviveService.Destroy()
	for player in _rescueTroves do
		clearPrompt(player)
	end
	table.clear(_frozenUntil)
	table.clear(_immuneUntil)
	_trove:Clean()
end

return ReviveService
