--!strict

local RoundClock = require(script.Parent.Parent.Util.RoundClock)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local AudioConfig = require(ReplicatedStorage.Shared.Config.AudioConfig)
local MinigameConfig = require(ReplicatedStorage.Shared.Config.MinigameConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Trove = require(ReplicatedStorage.Packages.Trove)

local ArchiveMonsterService = require(script.Parent.ArchiveMonsterService)
local DialogueService = require(script.Parent.DialogueService)
local EconomyService = require(script.Parent.EconomyService)
local RoundLifecycle = require(script.Parent.Parent.Util.RoundLifecycle)
local ElevatorService = require(script.Parent.ElevatorService)
local GameStateService = require(script.Parent.GameStateService)
local InventoryService = require(script.Parent.InventoryService)
local RadioTowerMinigameService = require(script.Parent.RadioTowerMinigameService)
local RagdollService = require(script.Parent.RagdollService)
local ReviveService = require(script.Parent.ReviveService)

type LockerState = {
	Index: number,
	Model: Model,
	Body: BasePart,
	InsidePoint: BasePart,
	ExitPoint: BasePart,
	Occupant: Player?,
	Prompt: ProximityPrompt?,
}

type NoiseTrap = {
	Part: BasePart,
	Kind: string,
}

local ArchiveMinigameService = {}

local ARCH_CFG = MinigameConfig.Archive

local _serviceTrove = Trove.new()
local _roundTrove: any = nil
local _initialized = false

local _active = false
local _participants: { Player } = {}
local _deadPlayers: { [Player]: boolean } = {}
local _allyBotModel: Model? = nil
local _codeDigits: { number } = {}
local _codeString = ""
local _foundDigits: { [number]: number? } = {}
local _foundCount = 0
local _lockers: { LockerState } = {}
local _playerLocker: { [Player]: LockerState } = {}
local _hideEnteredAt: { [Player]: number } = {}
local _exitPrompt: ProximityPrompt? = nil
local _noiseTraps: { NoiseTrap } = {}
local _trapCooldownUntil: { [Player]: number } = {}

local function getMaxHideSeconds(): number
	local hideAttr = Workspace:GetAttribute("Bal_S3_HideSeconds")
	if typeof(hideAttr) == "number" and hideAttr >= 4 then
		return hideAttr
	end
	return ARCH_CFG.MaxHideSeconds
end

local function findTrapPart(instance: Instance): BasePart?
	if instance:IsA("BasePart") then
		return instance
	end
	if instance:IsA("Model") and instance.PrimaryPart ~= nil then
		return instance.PrimaryPart
	end
	for _, descendant in ipairs(instance:GetDescendants()) do
		if descendant:IsA("BasePart") then
			return descendant
		end
	end
	return nil
end

local function getArena(): Instance?
	local map = Workspace:FindFirstChild("Map")
	if map == nil then
		return nil
	end
	return map:FindFirstChild("ArchiveArena")
end

local function ensureActivePropsFolder(): Folder
	local existing = Workspace:FindFirstChild("ActiveMinigameProps")
	if existing ~= nil and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = "ActiveMinigameProps"
	folder.Parent = Workspace
	return folder
end

local function isParticipant(player: Player): boolean
	for _, p in ipairs(_participants) do
		if p == player then
			return true
		end
	end
	return false
end

local function getAliveParticipants(): { Player }
	local alive: { Player } = {}
	for _, p in ipairs(_participants) do
		if p.Parent ~= nil and _deadPlayers[p] ~= true then
			table.insert(alive, p)
		end
	end
	return alive
end

local function buildStatePayload(extra: { [string]: any }?): { [string]: any }
	local slots: { number } = {}
	for i = 1, ARCH_CFG.CluesCount do
		slots[i] = _foundDigits[i] or -1
	end
	local aliveIds: { number } = {}
	for _, p in ipairs(getAliveParticipants()) do
		table.insert(aliveIds, p.UserId)
	end
	local hasAllyBot = _allyBotModel ~= nil and _allyBotModel.Parent ~= nil
	local mState = ArchiveMonsterService.GetState()
	local payload: { [string]: any } = {
		Active = _active,
		FoundCount = _foundCount,
		TotalClues = ARCH_CFG.CluesCount,
		FoundSlots = slots,
		AliveUserIds = aliveIds,
		HasAllyBot = hasAllyBot,
		MonsterAlert = mState == "Investigate" or mState == "Hunt",
		MonsterState = mState,
		ListenPulse = Workspace:GetAttribute("ArchiveListenPulse") == true,
	}
	if extra ~= nil then
		for k, v in pairs(extra) do
			payload[k] = v
		end
	end
	return payload
end

local function decoratePerPlayer(base: { [string]: any }, player: Player): { [string]: any }
	local out = table.clone(base)
	local hiding = _playerLocker[player] ~= nil
	out.IsHiding = hiding
	out.IsDead = _deadPlayers[player] == true
	out.IsCrouching = player:GetAttribute("IsCrouching") == true
	if hiding then
		local elapsed = RoundClock.Now() - (_hideEnteredAt[player] or RoundClock.Now())
		local maxHide = Workspace:GetAttribute("Bal_S3_HideSeconds")
		local hideLimit = if typeof(maxHide) == "number" and maxHide >= 4
			then maxHide
			else ARCH_CFG.MaxHideSeconds
		out.HideRemaining = math.max(0, hideLimit - elapsed)
	else
		out.HideRemaining = 0
	end
	return out
end

local function sendPlayerState(player: Player, extra: { [string]: any }?)
	if player.Parent == nil then
		return
	end
	local evt = RemoteNames.GetEvent(RemoteNames.Events.ArchiveStateChanged)
	if evt == nil then
		return
	end
	evt:FireClient(player, decoratePerPlayer(buildStatePayload(extra), player))
end

local function broadcastState(extra: { [string]: any }?)
	local evt = RemoteNames.GetEvent(RemoteNames.Events.ArchiveStateChanged)
	if evt == nil then
		return
	end
	local base = buildStatePayload(extra)
	for _, player in ipairs(_participants) do
		if player.Parent ~= nil then
			evt:FireClient(player, decoratePerPlayer(base, player))
		end
	end
end

local function refreshExitPromptText()
	if _exitPrompt == nil then
		return
	end
	if _foundCount >= ARCH_CFG.CluesCount then
		_exitPrompt.ActionText = "Выйти с кодом (4/4)"
	else
		_exitPrompt.ActionText =
			string.format("Выйти из Архива (%d/%d)", _foundCount, ARCH_CFG.CluesCount)
	end
end

local function playArchiveSfxAt(part: BasePart, sfxKey: string, volMult: number?)
	local spec = AudioConfig.Sfx[sfxKey]
	if spec == nil then
		return
	end
	local s = Instance.new("Sound")
	s.SoundId = spec.SoundId
	s.Volume = spec.Volume * (volMult or 1)
	s.PlaybackSpeed = 0.96 + math.random() * 0.08
	s.RollOffMaxDistance = spec.RollOffMaxDistance or 90
	s.Parent = part
	s:Play()
	task.delay(4.5, function()
		if s.Parent ~= nil then
			s:Destroy()
		end
	end)
end

local function exitLocker(player: Player, silent: boolean?, reasonNotice: string?)
	local locker = _playerLocker[player]
	if locker == nil then
		return
	end
	_playerLocker[player] = nil
	_hideEnteredAt[player] = nil
	if locker.Occupant == player then
		locker.Occupant = nil
	end
	player:SetAttribute("IsHiding", false)

	local char = player.Character
	if char ~= nil then
		local root = char:FindFirstChild("HumanoidRootPart")
		local hum = char:FindFirstChildOfClass("Humanoid")
		if root ~= nil and root:IsA("BasePart") then
			root.Anchored = false
			char:PivotTo(locker.ExitPoint.CFrame)
		end
		if hum ~= nil and not ReviveService.IsDowned(player) then
			hum.WalkSpeed = ARCH_CFG.NormalWalkSpeed
			hum.JumpPower = 50
		end
	end

	if silent ~= true then
		playArchiveSfxAt(locker.Body, "LockerSlam", 0.9)
		ArchiveMonsterService.ReportSound(locker.ExitPoint.Position, ARCH_CFG.LockerNoiseRange)
	end
	if reasonNotice ~= nil then
		sendPlayerState(player, { Notice = reasonNotice })
	else
		sendPlayerState(player, nil)
	end
end

local function enterLocker(player: Player, locker: LockerState)
	if not _active or ReviveService.IsDowned(player) then
		return
	end
	if _playerLocker[player] == locker then
		exitLocker(player, false, nil)
		return
	end
	if _playerLocker[player] ~= nil then
		return
	end
	if locker.Occupant ~= nil and locker.Occupant ~= player then
		sendPlayerState(player, { Notice = "Этот шкаф уже занят!" })
		return
	end

	local char = player.Character
	if char == nil then
		return
	end
	local root = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	if root == nil or not root:IsA("BasePart") or hum == nil then
		return
	end

	locker.Occupant = player
	_playerLocker[player] = locker
	_hideEnteredAt[player] = RoundClock.Now()
	player:SetAttribute("IsCrouching", false)
	player:SetAttribute("IsHiding", true)

	hum.WalkSpeed = 0
	hum.JumpPower = 0
	root.AssemblyLinearVelocity = Vector3.zero
	char:PivotTo(locker.InsidePoint.CFrame)
	root.Anchored = true

	playArchiveSfxAt(locker.Body, "LockerSlam", 0.95)
	ArchiveMonsterService.ReportSound(locker.ExitPoint.Position, ARCH_CFG.LockerNoiseRange)

	local monsterPos = ArchiveMonsterService.GetPosition()
	if monsterPos ~= nil and (monsterPos - locker.ExitPoint.Position).Magnitude <= 38 then
		ArchiveMonsterService.ReportSound(locker.ExitPoint.Position, 65, true)
		DialogueService.PlayVoice("F_AR06", {
			Targets = _participants,
			Priority = DialogueService.Priority.Danger,
			CooldownKey = "Archive_LockerHeard",
			CooldownSec = 25,
			Portrait = "KioskCreepy",
		})
		local maxHide = getMaxHideSeconds()
		local enteredAt = _hideEnteredAt[player] or RoundClock.Now()
		local remaining = math.max(0, maxHide - (RoundClock.Now() - enteredAt))
		local newRemaining = math.max(3, remaining - 4)
		_hideEnteredAt[player] = RoundClock.Now() - (maxHide - newRemaining)
		sendPlayerState(
			player,
			{ Notice = "Архивариус услышал хлопок дверцы шкафа!" }
		)
		return
	end

	sendPlayerState(player, { Notice = "Ты спрятался в шкаф. Тихо..." })
end

local function updateRadioTowerStartPrompt()
	local inter = Workspace:FindFirstChild("Interactables")
	local radioStart = if inter ~= nil then inter:FindFirstChild("Start_RadioTower") else nil
	if radioStart == nil then
		return
	end
	local code = GameStateService.GetRadioTowerCode()
	local unlocked = Workspace:GetAttribute("RadioTowerUnlocked") == true
	local prompt = radioStart:FindFirstChildOfClass("ProximityPrompt")
	if prompt ~= nil then
		if unlocked then
			prompt.ActionText = "Спуститься"
			prompt.ObjectText = "04 · Лифт в депо"
		elseif code ~= nil then
			prompt.ActionText = "Ввести код Радиовышки"
			prompt.ObjectText =
				string.format("Радиовышка (код из Архива: %s)", code)
		else
			prompt.ActionText = "Ввести код Радиовышки"
			prompt.ObjectText = "04 · Лифт в депо · Нужен код"
		end
	end
end

local function finishRound(
	success: boolean,
	reason: string,
	skipTeleport: boolean?,
	returnToWing3: boolean?
)
	if not _active then
		return
	end
	_active = false
	RoundLifecycle.Finish("Archive")
	local enteringFinale = RoundLifecycle.IsClosed()

	ArchiveMonsterService.Deactivate()

	local lossTotal = ARCH_CFG.LossBaseTokens + _foundCount * ARCH_CFG.LossTokensPerClue

	if success then
		GameStateService.SetRadioTowerCode(_codeString)
		updateRadioTowerStartPrompt()
	end

	local hubSpawns: { BasePart } = {}
	local spawnsFolder = Workspace:FindFirstChild("Spawns")
	if spawnsFolder ~= nil then
		for _, child in ipairs(spawnsFolder:GetChildren()) do
			if child:IsA("SpawnLocation") and child.Enabled then
				table.insert(hubSpawns, child)
			end
		end
	end

	local wing3Return = Vector3.new(21, 9.5, -34)

	for idx, player in ipairs(_participants) do
		if player.Parent ~= nil then
			exitLocker(player, true, nil)
			RagdollService.Unragdoll(player)
			_deadPlayers[player] = nil
			player:SetAttribute("ArchiveDead", false)
			player:SetAttribute("IsCrouching", false)
			player:SetAttribute("IsHiding", false)
			player:SetAttribute("InArchiveMinigame", false)

			local combatEvt = RemoteNames.GetEvent(RemoteNames.Events.MonsterCombatEvent)
			if combatEvt ~= nil then
				combatEvt:FireClient(player, {
					Kind = "RagdollEnd",
					TargetUserId = player.UserId,
				})
			end

			if success then
				EconomyService.AddTokens(player, ARCH_CFG.RewardTokens)
			elseif _foundCount > 0 then
				EconomyService.AddTokens(player, lossTotal)
			end

			local char = player.Character
			if char ~= nil then
				local root = char:FindFirstChild("HumanoidRootPart")
				local hum = char:FindFirstChildOfClass("Humanoid")
				if root ~= nil and root:IsA("BasePart") then
					root.Anchored = false
				end
				if hum ~= nil then
					hum.WalkSpeed = ARCH_CFG.NormalWalkSpeed
					hum.JumpPower = 50
					hum.Health = hum.MaxHealth
				end
				if skipTeleport ~= true then
					if success or returnToWing3 == true then
						char:PivotTo(CFrame.new(wing3Return + Vector3.new((idx - 2) * 3, 0, 0)))
					elseif #hubSpawns > 0 then
						local sp = hubSpawns[((idx - 1) % #hubSpawns) + 1]
						char:PivotTo(sp.CFrame + Vector3.new(0, 3, 0))
					else
						char:PivotTo(CFrame.new(Vector3.new((idx - 2) * 3, 9.5, 0)))
					end
				end
			end
		end
	end

	local finalMsg = if success
		then string.format(
			"%s Код Радиовышки: %s (+%d тал.)",
			reason,
			_codeString,
			ARCH_CFG.RewardTokens
		)
		elseif _foundCount > 0 then string.format("%s (+%d тал.)", reason, lossTotal)
		else reason

	local finishedParticipants = table.clone(_participants)
	broadcastState({
		Active = false,
		CloseKeypad = true,
		Result = if enteringFinale then "Aborted" elseif success then "Victory" else "Defeat",
		RadioTowerCode = if success then _codeString else nil,
		Notice = if enteringFinale then nil else finalMsg,
	})
	if success then
		DialogueService.TriggerVictoryQuip("Archive", finishedParticipants)
	elseif not enteringFinale then
		DialogueService.TriggerDefeatTaunt("Archive", finishedParticipants)
	end

	table.clear(_participants)
	table.clear(_deadPlayers)
	table.clear(_lockers)
	table.clear(_playerLocker)
	table.clear(_hideEnteredAt)
	table.clear(_foundDigits)
	table.clear(_noiseTraps)
	table.clear(_trapCooldownUntil)
	_allyBotModel = nil
	_exitPrompt = nil

	if _roundTrove ~= nil then
		_roundTrove:Clean()
		_roundTrove = nil
	end
end

local function parkDeadArchiveCharacter(player: Player, char: Model)
	if player.Parent ~= Players or player.Character ~= char or _deadPlayers[player] ~= true then
		return
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local root = char:FindFirstChild("HumanoidRootPart")
	if hum ~= nil then
		hum.WalkSpeed = 0
		hum.JumpPower = 0
		hum.JumpHeight = 0
	end
	if root ~= nil and root:IsA("BasePart") then
		root.Anchored = true
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
		-- Move body out of corridors/prompts only after finisher ends.
		char:PivotTo(CFrame.new(0, 140, 0))
	end
end

local function killArchivePlayer(player: Player)
	if
		not _active
		or not isParticipant(player)
		or _deadPlayers[player] == true
		or ReviveService.IsDowned(player)
	then
		return
	end

	exitLocker(player, true, nil)
	player:SetAttribute("IsCrouching", false)
	player:SetAttribute("IsDowned", false)
	player:SetAttribute("ArchiveDead", true)
	_deadPlayers[player] = true
	RagdollService.Unragdoll(player)
	DialogueService.TriggerPlayerDowned(player)

	local victimChar = player.Character
	if victimChar ~= nil and _roundTrove ~= nil then
		local scope = _roundTrove
		scope:Add(RoundClock.Delay(1.35, function()
			if _active and scope == _roundTrove then
				parkDeadArchiveCharacter(player, victimChar)
			end
		end))
	end

	local aliveLeft = #getAliveParticipants()
	broadcastState({
		Notice = if aliveLeft > 0
			then string.format(
				"%s погиб! Осталось выживших: %d.",
				player.DisplayName,
				aliveLeft
			)
			else string.format(
				"%s погиб! Выживших не осталось.",
				player.DisplayName
			),
	})

	if aliveLeft == 0 and _roundTrove ~= nil then
		local scope = _roundTrove
		scope:Add(RoundClock.Delay(3.2, function()
			if _active and scope == _roundTrove and #getAliveParticipants() == 0 then
				finishRound(false, "Все участники погибли в Архиве!")
			end
		end))
	end
end

local function spawnClueFolderProp(
	spot: BasePart,
	slotIndex: number,
	digitValue: number,
	propsFolder: Folder
)
	local model = Instance.new("Model")
	model.Name = "ArchiveClue_" .. slotIndex

	local folderPart = Instance.new("Part")
	folderPart.Name = "FolderCover"
	folderPart.Anchored = true
	folderPart.CanCollide = false
	folderPart.Size = Vector3.new(1.5, 0.25, 1.9)
	folderPart.Color = Color3.fromRGB(224, 186, 98)
	folderPart.Material = Enum.Material.SmoothPlastic
	folderPart.CFrame = spot.CFrame * CFrame.Angles(0, math.rad(math.random(-25, 25)), 0)
	folderPart.Parent = model
	model.PrimaryPart = folderPart

	local strip = Instance.new("Part")
	strip.Name = "GlowTab"
	strip.Anchored = true
	strip.CanCollide = false
	strip.Size = Vector3.new(1.1, 0.14, 0.35)
	strip.Color = Color3.fromRGB(255, 215, 95)
	strip.Material = Enum.Material.Neon
	strip.CFrame = folderPart.CFrame * CFrame.new(0, 0.16, -0.65)
	strip.Parent = model

	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 218, 120)
	light.Brightness = 1.8
	light.Range = 12
	light.Shadows = false
	light.Parent = strip

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "ArchiveCluePrompt_" .. slotIndex
	prompt.ActionText = "Взять шифр"
	prompt.ObjectText = "Архивная папка #" .. slotIndex
	prompt.HoldDuration = ARCH_CFG.SearchHoldSeconds
	prompt.MaxActivationDistance = 9.5
	prompt.ClickablePrompt = true
	prompt.RequiresLineOfSight = false
	prompt.Parent = folderPart

	model.Parent = propsFolder
	if _roundTrove ~= nil then
		_roundTrove:Add(model)
	end

	local collected = false
	_roundTrove:Connect(prompt.Triggered, function(player: Player)
		if RoundClock.IsPaused() then
			return
		end
		if
			collected
			or not _active
			or not isParticipant(player)
			or _deadPlayers[player] == true
			or ReviveService.IsDowned(player)
			or _playerLocker[player] ~= nil
		then
			return
		end
		collected = true
		_foundDigits[slotIndex] = digitValue
		_foundCount += 1
		refreshExitPromptText()

		ArchiveMonsterService.ReportSound(folderPart.Position, ARCH_CFG.ClueNoiseRange)
		model:Destroy()

		if _foundCount >= ARCH_CFG.CluesCount then
			DialogueService.PlayVoice("F_AR09", {
				Targets = _participants,
				Priority = DialogueService.Priority.Story,
				Portrait = "Kiosk",
				Force = true,
			})
			broadcastState({
				Notice = string.format(
					"%s нашёл последнюю цифру №%d (%d)! Код собран — возвращайтесь к двери выхода!",
					player.DisplayName,
					slotIndex,
					digitValue
				),
			})
		else
			if ArchiveMonsterService.GetState() ~= "Chase" then
				if _foundCount == 1 then
					DialogueService.PlayVoice("F_AR04", {
						Targets = _participants,
						Priority = DialogueService.Priority.Hint,
						Portrait = "Kiosk",
					})
				elseif _foundCount == 2 then
					DialogueService.PlayVoice("F_AR10", {
						Targets = _participants,
						Priority = DialogueService.Priority.Hint,
						Portrait = "KioskGlitch",
					})
				elseif _foundCount == 3 then
					DialogueService.PlayVoice("F_AR11", {
						Targets = _participants,
						Priority = DialogueService.Priority.Story,
						Portrait = "KioskCreepy",
					})
				end
			end
			broadcastState({
				Notice = string.format(
					"%s нашёл часть кода №%d: цифра %d (%d/%d)",
					player.DisplayName,
					slotIndex,
					digitValue,
					_foundCount,
					ARCH_CFG.CluesCount
				),
			})
		end
	end)
end

local function handleClientAction(player: Player, payload: unknown)
	if RoundClock.IsPaused() then
		return
	end
	if typeof(payload) ~= "table" then
		return
	end
	local data = payload :: { [string]: any }
	local kind = data.Kind

	-- Ввод 4-значного кода на телепорте к 4-й миниигре (Радиовышка) в Крыле 3
	if kind == "SubmitRadioCode" then
		if
			not RoundLifecycle.CanStart()
			or ReviveService.IsDowned(player)
			or player:GetAttribute("IsSpectatorHost")
		then
			return
		end
		local inter = Workspace:FindFirstChild("Interactables")
		local radioStart = if inter ~= nil then inter:FindFirstChild("Start_RadioTower") else nil
		local char = player.Character
		local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
		if
			radioStart == nil
			or not radioStart:IsA("BasePart")
			or root == nil
			or not root:IsA("BasePart")
		then
			return
		end
		if (root.Position - radioStart.Position).Magnitude > 16 then
			sendPlayerState(
				player,
				{ Notice = "Подойди ближе к пульту Радиовышки!" }
			)
			return
		end
		local expected = GameStateService.GetRadioTowerCode()
		if expected == nil or expected == "" then
			sendPlayerState(player, {
				KeypadError = "Сначала найди 4-значный код в Архиве!",
			})
			return
		end
		local submitted = if typeof(data.Code) == "string" then data.Code else ""
		if submitted == expected then
			Workspace:SetAttribute("RadioTowerUnlocked", true)
			updateRadioTowerStartPrompt()
			local evt = RemoteNames.GetEvent(RemoteNames.Events.ArchiveStateChanged)
			if evt ~= nil then
				evt:FireAllClients({
					Active = _active,
					CloseKeypad = true,
					Notice = string.format(
						"%s ввёл код %s! Лифт в депо разблокирован!",
						player.DisplayName,
						expected
					),
				})
			end
		else
			sendPlayerState(player, {
				KeypadError = "Неверный код! Сверься с цифрами из Архива.",
			})
			DialogueService.TriggerHint("Archive_Code", { player }, 35)
		end
		return
	end

	if not _active or not isParticipant(player) then
		return
	end

	if kind == "ToggleCrouch" then
		if
			_deadPlayers[player] == true
			or ReviveService.IsDowned(player)
			or _playerLocker[player] ~= nil
		then
			return
		end
		local nextCrouch = player:GetAttribute("IsCrouching") ~= true
		player:SetAttribute("IsCrouching", nextCrouch)
		local char = player.Character
		local hum = if char ~= nil then char:FindFirstChildOfClass("Humanoid") else nil
		if hum ~= nil then
			local multRaw = player:GetAttribute("SpeedMultiplier")
			local mult = if typeof(multRaw) == "number" then multRaw else 1
			local base = if nextCrouch then ARCH_CFG.CrouchWalkSpeed else ARCH_CFG.NormalWalkSpeed
			hum.WalkSpeed = base * mult
		end
		sendPlayerState(player, nil)
	elseif kind == "ExitLocker" then
		if _playerLocker[player] ~= nil then
			exitLocker(player, false, nil)
		end
	end
end

function ArchiveMinigameService.IsActive(): boolean
	return _active
end

local function spawnSoloTestAllyBot(
	spawns: { BasePart },
	waypoints: { BasePart },
	propsFolder: Folder
)
	local bot = Instance.new("Model")
	bot.Name = "ArchiveAllyBot"

	local hrp = Instance.new("Part")
	hrp.Name = "HumanoidRootPart"
	hrp.Size = Vector3.new(2, 2, 1)
	hrp.Transparency = 1
	hrp.CanCollide = false
	hrp.Anchored = false
	hrp.Parent = bot

	local torso = Instance.new("Part")
	torso.Name = "Torso"
	torso.Size = Vector3.new(2, 2, 1)
	torso.Color = Color3.fromRGB(54, 128, 78)
	torso.Material = Enum.Material.SmoothPlastic
	torso.CanCollide = false
	torso.Parent = bot

	local head = Instance.new("Part")
	head.Name = "Head"
	head.Size = Vector3.new(1.4, 1.4, 1.4)
	head.Color = Color3.fromRGB(235, 200, 165)
	head.Material = Enum.Material.SmoothPlastic
	head.CanCollide = false
	head.Parent = bot

	local function weld(a: BasePart, b: BasePart, offset: CFrame)
		b.CFrame = a.CFrame * offset
		local w = Instance.new("WeldConstraint")
		w.Part0 = a
		w.Part1 = b
		w.Parent = b
	end
	weld(hrp, torso, CFrame.new(0, 0, 0))
	weld(torso, head, CFrame.new(0, 1.7, 0))

	local hum = Instance.new("Humanoid")
	hum.HipHeight = 2.0
	hum.WalkSpeed = ARCH_CFG.CrouchWalkSpeed
	hum.DisplayName = "Напарник (Бот)"
	hum.Parent = bot
	bot.PrimaryPart = hrp

	local startCf = if #spawns > 0
		then spawns[#spawns].CFrame + Vector3.new(4, 3, 0)
		else CFrame.new(624, 9, 80)
	bot:PivotTo(startCf)
	bot.Parent = propsFolder
	_allyBotModel = bot
	if _roundTrove ~= nil then
		_roundTrove:Add(bot)
		_roundTrove:Add(task.spawn(function()
			while _active and bot.Parent ~= nil do
				if #waypoints > 0 then
					local wp = waypoints[math.random(1, #waypoints)]
					hum:MoveTo(wp.Position)
				end
				RoundClock.Wait(3.2)
			end
		end))
	end
end

function ArchiveMinigameService.StartRound(
	initiator: Player?,
	spawnTestAlly: boolean?
): (boolean, string?)
	if _active then
		return false, "Миниигра в Архиве уже идёт"
	end
	if
		initiator ~= nil
		and GameStateService.GetCurrentAct() < 3
		and not InventoryService.HasItem(initiator, "ArchiveKey")
	then
		return false, "Нужен ключ от Радиорубки (купи в Киоске)"
	end

	local arena = getArena()
	if arena == nil then
		return false, "Локация ArchiveArena не найдена в Workspace.Map"
	end

	local cluesFolder = arena:FindFirstChild("ClueSpots")
	local hidingFolder = arena:FindFirstChild("HidingSpots")
	local wpFolder = arena:FindFirstChild("ArchiveWaypoints")
	local spawnsFolder = arena:FindFirstChild("PlayerSpawns")
	local interFolder = arena:FindFirstChild("Interactables")
	if
		cluesFolder == nil
		or hidingFolder == nil
		or wpFolder == nil
		or spawnsFolder == nil
		or interFolder == nil
	then
		return false, "В ArchiveArena не хватает обязательных папок"
	end

	local waypoints: { BasePart } = {}
	for _, c in ipairs(wpFolder:GetChildren()) do
		if c:IsA("BasePart") then
			table.insert(waypoints, c)
		end
	end

	local spawns: { BasePart } = {}
	for _, c in ipairs(spawnsFolder:GetChildren()) do
		if c:IsA("BasePart") then
			table.insert(spawns, c)
		end
	end
	table.sort(spawns, function(a, b)
		return a.Name < b.Name
	end)

	local clueSpots: { BasePart } = {}
	for _, c in ipairs(cluesFolder:GetChildren()) do
		if c:IsA("BasePart") then
			table.insert(clueSpots, c)
		end
	end
	if #clueSpots < ARCH_CFG.CluesCount then
		return false, "В ArchiveArena меньше 4 точек шифров"
	end

	local playersList = ElevatorService.Descend("Archive", spawns, initiator)
	if #playersList == 0 then
		return false, "Спуск отменён"
	end

	if _roundTrove ~= nil then
		_roundTrove:Clean()
	end
	_roundTrove = Trove.new()

	_active = true
	_participants = playersList
	table.clear(_deadPlayers)
	table.clear(_codeDigits)
	table.clear(_foundDigits)
	table.clear(_lockers)
	table.clear(_playerLocker)
	table.clear(_hideEnteredAt)
	table.clear(_noiseTraps)
	table.clear(_trapCooldownUntil)
	_foundCount = 0

	-- Генерируем 4-значный код для телепорта к 4-й игре (Радиовышка)
	local parts: { string } = {}
	for i = 1, ARCH_CFG.CluesCount do
		local d = math.random(0, 9)
		_codeDigits[i] = d
		table.insert(parts, tostring(d))
	end
	_codeString = table.concat(parts, "")

	-- Раскладываем 4 архивные папки (часть на 1-м этаже, минимум 1 на 2-м ярусе)
	local floor1Spots: { BasePart } = {}
	local floor2Spots: { BasePart } = {}
	for _, sp in ipairs(clueSpots) do
		if sp.Position.Y >= 20 then
			table.insert(floor2Spots, sp)
		else
			table.insert(floor1Spots, sp)
		end
	end
	local function shuffleList(list: { BasePart })
		for i = #list, 2, -1 do
			local j = math.random(1, i)
			list[i], list[j] = list[j], list[i]
		end
	end
	shuffleList(floor1Spots)
	shuffleList(floor2Spots)

	local chosenSpots: { BasePart } = {}
	if #floor2Spots >= 2 and #floor1Spots >= 2 then
		table.insert(chosenSpots, floor1Spots[1])
		table.insert(chosenSpots, floor1Spots[2])
		table.insert(chosenSpots, floor2Spots[1])
		table.insert(chosenSpots, if math.random() < 0.5 then floor2Spots[2] else floor1Spots[3])
	else
		local allShuffled = table.clone(clueSpots)
		shuffleList(allShuffled)
		for i = 1, ARCH_CFG.CluesCount do
			table.insert(chosenSpots, allShuffled[i])
		end
	end
	shuffleList(chosenSpots)

	local propsFolder = ensureActivePropsFolder()
	for i = 1, ARCH_CFG.CluesCount do
		spawnClueFolderProp(chosenSpots[i], i, _codeDigits[i], propsFolder)
	end

	-- Подключаем шкафы для пряток
	local lockerModels = hidingFolder:GetChildren()
	table.sort(lockerModels, function(a, b)
		return a.Name < b.Name
	end)
	for idx, lm in ipairs(lockerModels) do
		if lm:IsA("Model") then
			local body = lm:FindFirstChild("Body")
			local insidePt = lm:FindFirstChild("InsidePoint")
			local exitPt = lm:FindFirstChild("ExitPoint")
			if
				body ~= nil
				and body:IsA("BasePart")
				and insidePt ~= nil
				and insidePt:IsA("BasePart")
				and exitPt ~= nil
				and exitPt:IsA("BasePart")
			then
				local lPrompt = Instance.new("ProximityPrompt")
				lPrompt.Name = "ArchiveLockerPrompt_" .. idx
				lPrompt.ActionText = "Спрятаться в шкаф"
				lPrompt.ObjectText = "Архивный шкаф"
				lPrompt.HoldDuration = ARCH_CFG.LockerHoldSeconds
				lPrompt.MaxActivationDistance = 9
				lPrompt.ClickablePrompt = true
				lPrompt.RequiresLineOfSight = false
				lPrompt.Parent = body
				_roundTrove:Add(lPrompt)

				local lockerState: LockerState = {
					Index = idx,
					Model = lm,
					Body = body,
					InsidePoint = insidePt,
					ExitPoint = exitPt,
					Occupant = nil,
					Prompt = lPrompt,
				}
				table.insert(_lockers, lockerState)

				_roundTrove:Connect(lPrompt.Triggered, function(player: Player)
					if RoundClock.IsPaused() then
						return
					end
					if isParticipant(player) and _deadPlayers[player] ~= true then
						enterLocker(player, lockerState)
					end
				end)
			end
		end
	end

	-- Свободная дверь выхода (без замка — команда может уйти в любой момент)
	local exitDoor = interFolder:FindFirstChild("ExitDoor")
	local exitAnchor: BasePart? = nil
	if exitDoor ~= nil then
		local leaf = exitDoor:FindFirstChild("DoorLeaf")
		if leaf ~= nil and leaf:IsA("BasePart") then
			exitAnchor = leaf
		elseif exitDoor:IsA("BasePart") then
			exitAnchor = exitDoor
		end
	end
	if exitAnchor ~= nil then
		local promptHost: Instance = exitAnchor
		if exitAnchor.Size.Y > 7 then
			local att = Instance.new("Attachment")
			att.Name = "ExitDoorPromptAttachment"
			att.Position = Vector3.new(0, -(exitAnchor.Size.Y * 0.5) + 3.4, 0)
			att.Parent = exitAnchor
			_roundTrove:Add(att)
			promptHost = att
		end
		local ePrompt = Instance.new("ProximityPrompt")
		ePrompt.Name = "ArchiveExitDoorPrompt"
		ePrompt.ActionText = "Выйти из Архива (0/4)"
		ePrompt.ObjectText = "Выход из Архива"
		ePrompt.HoldDuration = 0.4
		ePrompt.MaxActivationDistance = 12
		ePrompt.ClickablePrompt = true
		ePrompt.RequiresLineOfSight = false
		ePrompt.Parent = promptHost
		_roundTrove:Add(ePrompt)
		_exitPrompt = ePrompt
		refreshExitPromptText()

		_roundTrove:Connect(ePrompt.Triggered, function(player: Player)
			if RoundClock.IsPaused() then
				return
			end
			if
				not _active
				or not isParticipant(player)
				or _deadPlayers[player] == true
				or ReviveService.IsDowned(player)
				or _playerLocker[player] ~= nil
			then
				return
			end
			if _foundCount >= ARCH_CFG.CluesCount then
				finishRound(
					true,
					"Команда вышла из Архива с полным кодом!",
					false,
					true
				)
			else
				finishRound(
					false,
					string.format(
						"Команда ушла из Архива раньше (собрано %d/%d цифр)",
						_foundCount,
						ARCH_CFG.CluesCount
					),
					false,
					true
				)
			end
		end)
	end

	-- Телефоны-приманки: громкий звонок уводит Архивариуса
	local decoyFolder = arena:FindFirstChild("DecoyPhones")
	if decoyFolder ~= nil then
		for _, child in ipairs(decoyFolder:GetChildren()) do
			if child:IsA("Model") or child:IsA("BasePart") then
				local phonePart = findTrapPart(child)
				if phonePart ~= nil then
					local dPrompt = Instance.new("ProximityPrompt")
					dPrompt.Name = "ArchiveDecoyPhonePrompt"
					dPrompt.ActionText = "Позвонить (приманка)"
					dPrompt.ObjectText = "Архивный телефон"
					dPrompt.HoldDuration = 0.35
					dPrompt.MaxActivationDistance = 9
					dPrompt.RequiresLineOfSight = false
					dPrompt.ClickablePrompt = true
					dPrompt.Parent = phonePart
					_roundTrove:Add(dPrompt)

					local ringSound = Instance.new("Sound")
					ringSound.Name = "DecoyRing"
					ringSound.SoundId = AudioConfig.Sfx.RotaryPhone.SoundId
					ringSound.Volume = AudioConfig.Sfx.RotaryPhone.Volume
					ringSound.PlaybackSpeed = 1.0
					ringSound.RollOffMaxDistance = 140
					ringSound.Parent = phonePart
					_roundTrove:Add(ringSound)

					local lastRingAt = -math.huge
					_roundTrove:Connect(dPrompt.Triggered, function(player: Player)
						if RoundClock.IsPaused() or not _active then
							return
						end
						if
							not isParticipant(player)
							or _deadPlayers[player] == true
							or ReviveService.IsDowned(player)
						then
							return
						end
						local now = RoundClock.Now()
						if now - lastRingAt < 16 then
							return
						end
						lastRingAt = now
						ringSound:Play()
						ArchiveMonsterService.ReportSound(phonePart.Position, 160, true)
						DialogueService.PlayVoice("F_AR08", {
							Targets = _participants,
							Priority = DialogueService.Priority.Hint,
							CooldownKey = "Archive_PhoneDecoy",
							CooldownSec = 30,
							Portrait = "KioskSmug",
						})
						broadcastState({
							Notice = "Звонок телефона! Архивариус идёт на звук.",
						})
					end)
				end
			end
		end
	end

	-- Шумовые ловушки на полу: стекло и бумаги
	local trapsFolder = arena:FindFirstChild("NoiseTraps")
	if trapsFolder ~= nil then
		for _, child in ipairs(trapsFolder:GetChildren()) do
			if child:IsA("Model") or child:IsA("BasePart") then
				local trapPart = findTrapPart(child)
				if trapPart ~= nil then
					local kindAttr = trapPart:GetAttribute("Kind")
					if kindAttr == nil then
						kindAttr = child:GetAttribute("Kind")
					end
					table.insert(_noiseTraps, {
						Part = trapPart,
						Kind = if typeof(kindAttr) == "string" then kindAttr else "Papers",
					})
				end
			end
		end
	end

	-- Переносим игроков ко входу в Архив
	for idx, player in ipairs(playersList) do
		player:SetAttribute("ArchiveDead", false)
		player:SetAttribute("IsCrouching", false)
		player:SetAttribute("IsHiding", false)
		player:SetAttribute("InArchiveMinigame", true)
		if #spawns > 0 and player.Character ~= nil then
			local sp = spawns[((idx - 1) % #spawns) + 1]
			player.Character:PivotTo(sp.CFrame + Vector3.new(0, 3, 0))
		end
	end

	-- Запускаем слепого монстра в северной части зала (инстакилл -> наблюдатель)
	ArchiveMonsterService.Activate(waypoints, function(player: Player): boolean
		return isParticipant(player) and _deadPlayers[player] ~= true
	end, killArchivePlayer)

	if spawnTestAlly == true then
		spawnSoloTestAllyBot(spawns, waypoints, propsFolder)
	end

	broadcastState({
		Notice = "Найдите 4 части кода Радиовышки (на 1-м и 2-м этажах) и выходите через дверь! Уйти можно в любой момент.",
	})

	-- Основной тик: таймер пряток в шкафах, подсказка приседания и синхронизация тревоги монстра
	_roundTrove:Add(task.spawn(function()
		local standingWalkSec: { [Player]: number } = {}
		while _active do
			RoundClock.Wait(0.25)
			if not _active then
				break
			end
			local now = RoundClock.Now()
			for _, player in ipairs(_participants) do
				if player.Parent ~= nil then
					if _playerLocker[player] ~= nil then
						standingWalkSec[player] = 0
						local hideAttr = Workspace:GetAttribute("Bal_S3_HideSeconds")
						local maxHide = if typeof(hideAttr) == "number" and hideAttr >= 4
							then hideAttr
							else ARCH_CFG.MaxHideSeconds
						local warnAt = math.max(3.5, maxHide - 5.5)
						local elapsed = now - (_hideEnteredAt[player] or now)
						if elapsed >= warnAt and elapsed < warnAt + 0.5 then
							DialogueService.TriggerHint("Archive_Locker", { player }, 40)
						end
						if elapsed >= maxHide then
							DialogueService.PlayVoice("F_AR07", {
								Targets = { player },
								Priority = DialogueService.Priority.Story,
								Portrait = "KioskAnnoyed",
							})
							exitLocker(
								player,
								false,
								"Закончился воздух! Тебя вытолкнуло из шкафа!"
							)
						end
					elseif ReviveService.IsDowned(player) or _deadPlayers[player] == true then
						standingWalkSec[player] = 0
						player:SetAttribute("IsCrouching", false)
					else
						local char = player.Character
						local root = if char ~= nil
							then char:FindFirstChild("HumanoidRootPart")
							else nil
						if
							root ~= nil
							and root:IsA("BasePart")
							and player:GetAttribute("IsCrouching") ~= true
						then
							local vel = root.AssemblyLinearVelocity
							local flatSpeed = math.sqrt(vel.X * vel.X + vel.Z * vel.Z)
							if flatSpeed >= 6.0 then
								local acc = (standingWalkSec[player] or 0) + 0.25
								if acc >= 3.5 then
									standingWalkSec[player] = 0
									DialogueService.TriggerHint("Archive_Crouch", { player }, 45)
								else
									standingWalkSec[player] = acc
								end
							else
								standingWalkSec[player] = 0
							end
							if flatSpeed >= 4.5 and #_noiseTraps > 0 then
								local lastTrapAt = _trapCooldownUntil[player] or 0
								if now - lastTrapAt >= 2.8 then
									local pos = root.Position
									for _, trap in ipairs(_noiseTraps) do
										local tp = trap.Part.Position
										local sz = trap.Part.Size
										if
											math.abs(pos.X - tp.X) <= sz.X * 0.5 + 0.8
											and math.abs(pos.Z - tp.Z) <= sz.Z * 0.5 + 0.8
											and math.abs(pos.Y - tp.Y) <= 5
										then
											_trapCooldownUntil[player] = now
											playArchiveSfxAt(
												trap.Part,
												if trap.Kind == "Glass"
													then "GlassCrunch"
													else "PaperRustle",
												1.0
											)
											ArchiveMonsterService.ReportSound(pos, 95, true)
											sendPlayerState(player, {
												Notice = if trap.Kind == "Glass"
													then "Хруст стекла под ногами! Присядь, чтобы не шуметь!"
													else "Шорох бумаг! Присядь, чтобы не шуметь!",
											})
											break
										end
									end
								end
							end
						else
							standingWalkSec[player] = 0
						end
					end
				end
			end
			broadcastState(nil)
		end
	end))

	return true, nil
end

function ArchiveMinigameService.Abort()
	finishRound(false, "Поиск в Архиве прерван")
end

function ArchiveMinigameService.ForceComplete()
	if _active then
		finishRound(true, "Код Архива засчитан начальником смены!")
	end
end

function ArchiveMinigameService.GetSafePosition(): Vector3
	local map = Workspace:FindFirstChild("Map")
	local arena = if map ~= nil then map:FindFirstChild("ArchiveArena") else nil
	local spawns = if arena ~= nil then arena:FindFirstChild("PlayerSpawns") else nil
	if spawns ~= nil then
		for _, c in ipairs(spawns:GetChildren()) do
			if c:IsA("BasePart") then
				return c.Position + Vector3.new(0, 3.2, 0)
			end
		end
	end
	return Vector3.new(620, 12, 24)
end

function ArchiveMinigameService.GetAdminState(): { [string]: any }
	local deadIds: { number } = {}
	for p, dead in pairs(_deadPlayers) do
		if dead then
			table.insert(deadIds, p.UserId)
		end
	end
	local occupiedLockers = 0
	for _, lk in ipairs(_lockers) do
		if lk.Occupant ~= nil then
			occupiedLockers += 1
		end
	end
	local slots: { number } = {}
	for i = 1, ARCH_CFG.CluesCount do
		slots[i] = _foundDigits[i] or -1
	end
	return {
		Active = _active,
		FoundCount = _foundCount,
		CluesTotal = ARCH_CFG.CluesCount,
		CodeString = _codeString,
		FoundDigits = slots,
		DeadUserIds = deadIds,
		LockersOccupied = occupiedLockers,
		MonsterState = ArchiveMonsterService.GetState(),
	}
end

function ArchiveMinigameService.ResurrectPlayer(player: Player): boolean
	if player.Parent ~= Players then
		return false
	end
	local wasDead = _deadPlayers[player] == true or player:GetAttribute("ArchiveDead") == true
	if not wasDead and not ReviveService.IsDowned(player) then
		return false
	end
	_deadPlayers[player] = nil
	player:SetAttribute("ArchiveDead", false)
	ReviveService.RevivePlayer(player)
	RagdollService.Unragdoll(player)
	local char = player.Character
	if char ~= nil then
		local root = char:FindFirstChild("HumanoidRootPart")
		if root ~= nil and root:IsA("BasePart") then
			root.Anchored = false
			root.AssemblyLinearVelocity = Vector3.zero
			root.AssemblyAngularVelocity = Vector3.zero
		end
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum ~= nil then
			hum.PlatformStand = false
			hum.WalkSpeed = 16
			hum.Health = hum.MaxHealth
		end
		if _active then
			char:PivotTo(CFrame.new(ArchiveMinigameService.GetSafePosition()))
		end
	end
	broadcastState({
		Notice = player.DisplayName .. " возвращён в смену.",
	})
	return true
end

function ArchiveMinigameService.DistractMonster(): boolean
	if not _active then
		return false
	end
	ArchiveMonsterService.ResetToFarWaypoint()
	local farPos = ArchiveMinigameService.GetSafePosition() + Vector3.new(90, 0, -90)
	ArchiveMonsterService.ReportSound(farPos, 220, true)
	return true
end

function ArchiveMinigameService.Init()
	if _initialized then
		return
	end
	_initialized = true
	Workspace:SetAttribute("ArchiveMinigameActive", false)
end

function ArchiveMinigameService.Start()
	local ServerScriptService = game:GetService("ServerScriptService")
	local bridge = ServerScriptService:FindFirstChild("_ArchiveRoundBridge")
	if bridge == nil or not bridge:IsA("BindableFunction") then
		local bf = Instance.new("BindableFunction")
		bf.Name = "_ArchiveRoundBridge"
		bf.Parent = ServerScriptService
		_serviceTrove:Add(bf)
		bridge = bf
	end
	(bridge :: BindableFunction).OnInvoke = function(action: string, arg1: any, arg2: any)
		if action == "Start" then
			return ArchiveMinigameService.StartRound(arg1, arg2)
		elseif action == "Abort" then
			ArchiveMinigameService.Abort()
			return true
		end
		return false
	end

	local actionEvt = RemoteNames.GetEvent(RemoteNames.Events.ArchiveAction)
	if actionEvt ~= nil then
		_serviceTrove:Connect(actionEvt.OnServerEvent, handleClientAction)
	end

	local inter = Workspace:FindFirstChild("Interactables")
	local startArchive = if inter ~= nil then inter:FindFirstChild("Start_Archive") else nil
	if startArchive ~= nil then
		local prompt = startArchive:FindFirstChildOfClass("ProximityPrompt")
		if prompt == nil then
			local p = Instance.new("ProximityPrompt")
			p.HoldDuration = 0
			p.MaxActivationDistance = 10
			p.ClickablePrompt = true
			p.Parent = startArchive
			prompt = p
		end
		if prompt ~= nil then
			prompt.ActionText = "Спуститься"
			prompt.ObjectText = "03 · Архивный лифт"
			prompt.RequiresLineOfSight = false
			prompt.ClickablePrompt = true
			_serviceTrove:Connect(prompt.Triggered, function(player: Player)
				if RoundClock.IsPaused() then
					return
				end
				if not _active and GameStateService.CanUseEntrance(player, "Archive") then
					local ok, msg = ArchiveMinigameService.StartRound(player)
					if not ok and msg ~= nil then
						local fb = RemoteNames.GetEvent(RemoteNames.Events.ShopFeedback)
						if fb ~= nil then
							fb:FireClient(player, {
								Success = false,
								ItemId = "Archive",
								Message = msg,
							})
						end
					end
				end
			end)
		end
	end

	-- Кодовый пульт телепорта к 4-й миниигре (Радиовышка) в Крыле 3
	local radioStart = if inter ~= nil then inter:FindFirstChild("Start_RadioTower") else nil
	if radioStart ~= nil then
		local rPrompt = radioStart:FindFirstChildOfClass("ProximityPrompt")
		if rPrompt == nil then
			local p = Instance.new("ProximityPrompt")
			p.ActionText = "Ввести код Радиовышки"
			p.ObjectText = "04 · Лифт в депо · Нужен код"
			p.HoldDuration = 0
			p.MaxActivationDistance = 10
			p.ClickablePrompt = true
			p.Parent = radioStart
			rPrompt = p
		end
		updateRadioTowerStartPrompt()
		_serviceTrove:Connect(
			Workspace:GetAttributeChangedSignal("RadioTowerUnlocked"),
			updateRadioTowerStartPrompt
		)
		if rPrompt ~= nil then
			_serviceTrove:Connect(rPrompt.Triggered, function(player: Player)
				if RoundClock.IsPaused() then
					return
				end
				if not GameStateService.CanUseEntrance(player, "RadioTower") then
					return
				end
				if Workspace:GetAttribute("RadioTowerUnlocked") == true then
					local okStart, errStart = RadioTowerMinigameService.StartRound(player)
					if not okStart and errStart ~= nil then
						local fb = RemoteNames.GetEvent(RemoteNames.Events.ShopFeedback)
						if fb ~= nil then
							fb:FireClient(player, {
								Success = false,
								ItemId = "RadioTower",
								Message = errStart,
							})
						end
					end
				else
					local code = GameStateService.GetRadioTowerCode()
					sendPlayerState(player, {
						OpenRadioKeypad = true,
						RadioHintCode = code,
					})
				end
			end)
		end
	end

	_serviceTrove:Connect(ReviveService.AllPlayersDowned, function()
		if _active then
			finishRound(false, "Все игроки обморожены в Архиве!", true)
		end
	end)

	_serviceTrove:Connect(Players.PlayerRemoving, function(player: Player)
		if not _active then
			return
		end
		exitLocker(player, true, nil)
		_deadPlayers[player] = nil
		player:SetAttribute("ArchiveDead", false)
		player:SetAttribute("IsCrouching", false)
		player:SetAttribute("InArchiveMinigame", false)
		for idx, p in ipairs(_participants) do
			if p == player then
				table.remove(_participants, idx)
				break
			end
		end
		if #_participants == 0 then
			finishRound(false, "Все участники покинули Архив")
		elseif #getAliveParticipants() == 0 then
			finishRound(false, "Выживших в Архиве не осталось")
		end
	end)
end

function ArchiveMinigameService.Destroy()
	if _roundTrove ~= nil then
		_roundTrove:Clean()
		_roundTrove = nil
	end
	_serviceTrove:Clean()
end

return ArchiveMinigameService
