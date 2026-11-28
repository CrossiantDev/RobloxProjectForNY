--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local MinigameConfig = require(ReplicatedStorage.Shared.Config.MinigameConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Trove = require(ReplicatedStorage.Packages.Trove)

local ArchiveMonsterService = require(script.Parent.ArchiveMonsterService)
local EconomyService = require(script.Parent.EconomyService)
local GameStateService = require(script.Parent.GameStateService)
local InventoryService = require(script.Parent.InventoryService)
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

local ArchiveMinigameService = {}

local ARCH_CFG = MinigameConfig.Archive

local _serviceTrove = Trove.new()
local _roundTrove: any = nil
local _initialized = false

local _active = false
local _doorUnlocked = false
local _participants: { Player } = {}
local _codeDigits: { number } = {}
local _codeString = ""
local _foundDigits: { [number]: number? } = {}
local _foundCount = 0
local _lockers: { LockerState } = {}
local _playerLocker: { [Player]: LockerState } = {}
local _hideEnteredAt: { [Player]: number } = {}
local _keypadPart: BasePart? = nil
local _doorLeaf: BasePart? = nil
local _doorOrigCFrame: CFrame? = nil
local _exitLamp: BasePart? = nil
local _keypadPrompt: ProximityPrompt? = nil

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

local function buildStatePayload(extra: { [string]: any }?): { [string]: any }
	local slots: { number } = {}
	for i = 1, ARCH_CFG.CluesCount do
		slots[i] = _foundDigits[i] or -1
	end
	local mState = ArchiveMonsterService.GetState()
	local payload: { [string]: any } = {
		Active = _active,
		FoundCount = _foundCount,
		TotalClues = ARCH_CFG.CluesCount,
		FoundSlots = slots,
		DoorUnlocked = _doorUnlocked,
		MonsterAlert = mState == "Investigate" or mState == "Hunt",
		MonsterState = mState,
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
	out.IsCrouching = player:GetAttribute("IsCrouching") == true
	if hiding then
		local elapsed = os.clock() - (_hideEnteredAt[player] or os.clock())
		out.HideRemaining = math.max(0, ARCH_CFG.MaxHideSeconds - elapsed)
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

local function setDoorVisuals(unlocked: boolean)
	if _exitLamp ~= nil then
		_exitLamp.Color = if unlocked
			then Color3.fromRGB(65, 225, 110)
			else Color3.fromRGB(220, 45, 40)
		local light = _exitLamp:FindFirstChildOfClass("PointLight")
		if light ~= nil then
			light.Color = if unlocked
				then Color3.fromRGB(90, 245, 130)
				else Color3.fromRGB(255, 70, 55)
		end
	end
	if _doorLeaf ~= nil and _doorOrigCFrame ~= nil then
		if unlocked then
			_doorLeaf.CanCollide = false
			_doorLeaf.CFrame = _doorOrigCFrame * CFrame.new(11.5, 0, 0)
		else
			_doorLeaf.CanCollide = true
			_doorLeaf.CFrame = _doorOrigCFrame
		end
	end
	if _keypadPrompt ~= nil then
		_keypadPrompt.Enabled = not unlocked
	end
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
	_hideEnteredAt[player] = os.clock()
	player:SetAttribute("IsCrouching", false)
	player:SetAttribute("IsHiding", true)

	hum.WalkSpeed = 0
	hum.JumpPower = 0
	root.AssemblyLinearVelocity = Vector3.zero
	char:PivotTo(locker.InsidePoint.CFrame)
	root.Anchored = true

	ArchiveMonsterService.ReportSound(locker.ExitPoint.Position, ARCH_CFG.LockerNoiseRange)
	sendPlayerState(player, { Notice = "Ты спрятался в шкаф. Тихо..." })
end

local function updateRadioTowerStartPrompt()
	local inter = Workspace:FindFirstChild("Interactables")
	local radioStart = if inter ~= nil then inter:FindFirstChild("Start_RadioTower") else nil
	if radioStart == nil then
		return
	end
	local code = GameStateService.GetRadioTowerCode()
	local prompt = radioStart:FindFirstChildOfClass("ProximityPrompt")
	if prompt ~= nil and code ~= nil then
		prompt.ObjectText = string.format("Радиовышка (код: %s)", code)
	end
end

local function finishRound(success: boolean, reason: string, skipTeleport: boolean?)
	if not _active then
		return
	end
	_active = false
	Workspace:SetAttribute("ArchiveMinigameActive", false)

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

	-- При победе возвращаем в Крыло 3 (у входа в Радиовышку), при поражении — в хаб
	local wing3Return = Vector3.new(21, 9.5, -34)

	for idx, player in ipairs(_participants) do
		if player.Parent ~= nil then
			exitLocker(player, true, nil)
			player:SetAttribute("IsCrouching", false)
			player:SetAttribute("IsHiding", false)
			player:SetAttribute("InArchiveMinigame", false)

			if success then
				EconomyService.AddTokens(player, ARCH_CFG.RewardTokens)
			else
				EconomyService.AddTokens(player, lossTotal)
			end

			if skipTeleport ~= true then
				local char = player.Character
				if char ~= nil then
					if success then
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

	setDoorVisuals(false)

	local finalMsg = if success
		then string.format(
			"%s Код Радиовышки: %s (+%d тал.)",
			reason,
			_codeString,
			ARCH_CFG.RewardTokens
		)
		else string.format("%s (+%d тал.)", reason, lossTotal)

	broadcastState({
		Active = false,
		CloseKeypad = true,
		Result = if success then "Victory" else "Defeat",
		RadioTowerCode = if success then _codeString else nil,
		Notice = finalMsg,
	})

	table.clear(_participants)
	table.clear(_lockers)
	table.clear(_playerLocker)
	table.clear(_hideEnteredAt)
	table.clear(_foundDigits)
	_keypadPart = nil
	_doorLeaf = nil
	_doorOrigCFrame = nil
	_exitLamp = nil
	_keypadPrompt = nil

	if _roundTrove ~= nil then
		_roundTrove:Clean()
		_roundTrove = nil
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
		if
			collected
			or not _active
			or not isParticipant(player)
			or ReviveService.IsDowned(player)
			or _playerLocker[player] ~= nil
		then
			return
		end
		collected = true
		_foundDigits[slotIndex] = digitValue
		_foundCount += 1

		ArchiveMonsterService.ReportSound(folderPart.Position, ARCH_CFG.ClueNoiseRange)
		model:Destroy()

		if _foundCount >= ARCH_CFG.CluesCount then
			broadcastState({
				Notice = string.format(
					"%s нашёл цифру №%d (%d)! Все части кода собраны — бегом к замку двери!",
					player.DisplayName,
					slotIndex,
					digitValue
				),
			})
		else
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
	if not _active or not isParticipant(player) or typeof(payload) ~= "table" then
		return
	end
	local data = payload :: { [string]: any }
	local kind = data.Kind

	if kind == "ToggleCrouch" then
		if ReviveService.IsDowned(player) or _playerLocker[player] ~= nil then
			return
		end
		local nextCrouch = player:GetAttribute("IsCrouching") ~= true
		player:SetAttribute("IsCrouching", nextCrouch)
		sendPlayerState(player, nil)
	elseif kind == "ExitLocker" then
		if _playerLocker[player] ~= nil then
			exitLocker(player, false, nil)
		end
	elseif kind == "SubmitCode" then
		if _doorUnlocked or ReviveService.IsDowned(player) or _playerLocker[player] ~= nil then
			return
		end
		local kp = _keypadPart
		local char = player.Character
		local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
		if kp == nil or root == nil or not root:IsA("BasePart") then
			return
		end
		if (root.Position - kp.Position).Magnitude > 16 then
			sendPlayerState(
				player,
				{ Notice = "Подойди ближе к замку двери!" }
			)
			return
		end
		local submitted = if typeof(data.Code) == "string" then data.Code else ""
		if submitted == _codeString then
			_doorUnlocked = true
			setDoorVisuals(true)
			broadcastState({
				CloseKeypad = true,
				Notice = string.format(
					"%s открыл дверь Архива! Код Радиовышки: %s",
					player.DisplayName,
					_codeString
				),
			})
			task.delay(1.6, function()
				if _active and _doorUnlocked then
					finishRound(true, "Выбрались из Архива!")
				end
			end)
		else
			ArchiveMonsterService.ReportSound(kp.Position, ARCH_CFG.WrongCodeNoiseRange, true)
			sendPlayerState(player, {
				KeypadError = "Неверный код! Сигнализация привлекла монстра!",
				Notice = "ТРЕВОГА! Неверный код — монстр бежит к двери!",
			})
		end
	end
end

function ArchiveMinigameService.IsActive(): boolean
	return _active
end

function ArchiveMinigameService.StartRound(initiator: Player?): (boolean, string?)
	if _active then
		return false, "Миниигра в Архиве уже идёт"
	end
	if Workspace:GetAttribute("WarehouseMinigameActive") == true then
		return false, "Сначала завершите смену на складе"
	end
	if Workspace:GetAttribute("CabinMinigameActive") == true then
		return false, "Сначала завершите оборону дома"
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

	local playersList: { Player } = {}
	for _, p in ipairs(Players:GetPlayers()) do
		if
			p:GetAttribute("IsSpectatorHost") ~= true
			and not ReviveService.IsDowned(p)
			and p.Character ~= nil
		then
			table.insert(playersList, p)
		end
	end
	if #playersList == 0 then
		return false, "Нет активных игроков"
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

	if _roundTrove ~= nil then
		_roundTrove:Clean()
	end
	_roundTrove = Trove.new()

	_active = true
	Workspace:SetAttribute("ArchiveMinigameActive", true)
	_doorUnlocked = false
	_participants = playersList
	table.clear(_codeDigits)
	table.clear(_foundDigits)
	table.clear(_lockers)
	table.clear(_playerLocker)
	table.clear(_hideEnteredAt)
	_foundCount = 0

	-- Генерируем 4-значный код для двери Архива и 4-й игры (Радиовышка)
	local parts: { string } = {}
	for i = 1, ARCH_CFG.CluesCount do
		local d = math.random(0, 9)
		_codeDigits[i] = d
		table.insert(parts, tostring(d))
	end
	_codeString = table.concat(parts, "")

	-- Перемешиваем точки и раскладываем 4 архивные папки
	local shuffled = table.clone(clueSpots)
	for i = #shuffled, 2, -1 do
		local j = math.random(1, i)
		shuffled[i], shuffled[j] = shuffled[j], shuffled[i]
	end
	local propsFolder = ensureActivePropsFolder()
	for i = 1, ARCH_CFG.CluesCount do
		spawnClueFolderProp(shuffled[i], i, _codeDigits[i], propsFolder)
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
					if isParticipant(player) then
						enterLocker(player, lockerState)
					end
				end)
			end
		end
	end

	-- Подключаем выходную дверь и кодовый замок
	local exitDoor = interFolder:FindFirstChild("ExitDoor")
	if exitDoor ~= nil then
		local leaf = exitDoor:FindFirstChild("DoorLeaf")
		if leaf ~= nil and leaf:IsA("BasePart") then
			_doorLeaf = leaf
			_doorOrigCFrame = leaf.CFrame
		end
		local lamp = exitDoor:FindFirstChild("ExitLamp")
		if lamp ~= nil and lamp:IsA("BasePart") then
			_exitLamp = lamp
		end
	end

	local keypad = interFolder:FindFirstChild("ExitKeypad")
	if keypad ~= nil and keypad:IsA("BasePart") then
		_keypadPart = keypad
		local kpPrompt = Instance.new("ProximityPrompt")
		kpPrompt.Name = "ArchiveKeypadPrompt"
		kpPrompt.ActionText = "Ввести код выхода"
		kpPrompt.ObjectText = "Замок Архива"
		kpPrompt.HoldDuration = 0
		kpPrompt.MaxActivationDistance = 10
		kpPrompt.ClickablePrompt = true
		kpPrompt.RequiresLineOfSight = false
		kpPrompt.Parent = keypad
		_roundTrove:Add(kpPrompt)
		_keypadPrompt = kpPrompt

		_roundTrove:Connect(kpPrompt.Triggered, function(player: Player)
			if
				not _active
				or _doorUnlocked
				or not isParticipant(player)
				or ReviveService.IsDowned(player)
				or _playerLocker[player] ~= nil
			then
				return
			end
			sendPlayerState(player, { OpenKeypad = true })
		end)
	end
	setDoorVisuals(false)

	-- Переносим игроков ко входу в Архив
	for idx, player in ipairs(playersList) do
		player:SetAttribute("IsCrouching", false)
		player:SetAttribute("IsHiding", false)
		player:SetAttribute("InArchiveMinigame", true)
		if #spawns > 0 and player.Character ~= nil then
			local sp = spawns[((idx - 1) % #spawns) + 1]
			player.Character:PivotTo(sp.CFrame + Vector3.new(0, 3, 0))
		end
	end

	-- Запускаем слепого монстра в северной части зала
	ArchiveMonsterService.Activate(waypoints, function(player: Player): boolean
		return isParticipant(player)
	end)

	broadcastState({
		Notice = "Архив закрыт! Соберите 4 части кода и откройте дверь. Приседайте — монстр слеп, но отлично слышит!",
	})

	-- Основной тик: таймер пряток в шкафах и синхронизация состояния тревоги монстра
	_roundTrove:Add(task.spawn(function()
		while _active do
			task.wait(0.25)
			if not _active then
				break
			end
			local now = os.clock()
			for _, player in ipairs(_participants) do
				if player.Parent ~= nil then
					if _playerLocker[player] ~= nil then
						local elapsed = now - (_hideEnteredAt[player] or now)
						if elapsed >= ARCH_CFG.MaxHideSeconds then
							exitLocker(
								player,
								false,
								"Закончился воздух! Тебя вытолкнуло из шкафа!"
							)
						end
					elseif ReviveService.IsDowned(player) then
						player:SetAttribute("IsCrouching", false)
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

function ArchiveMinigameService.Init()
	if _initialized then
		return
	end
	_initialized = true
	Workspace:SetAttribute("ArchiveMinigameActive", false)
end

function ArchiveMinigameService.Start()
	local inter = Workspace:FindFirstChild("Interactables")
	local startArchive = if inter ~= nil then inter:FindFirstChild("Start_Archive") else nil
	if startArchive ~= nil then
		local prompt = startArchive:FindFirstChildOfClass("ProximityPrompt")
		if prompt == nil then
			local p = Instance.new("ProximityPrompt")
			p.ActionText = "Войти в Архив (Акт 3)"
			p.ObjectText = "Архив (Код Радиовышки)"
			p.HoldDuration = 0
			p.MaxActivationDistance = 10
			p.ClickablePrompt = true
			p.Parent = startArchive
			prompt = p
		end
		if prompt ~= nil then
			_serviceTrove:Connect(prompt.Triggered, function(player: Player)
				if not _active and not ReviveService.IsDowned(player) then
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

	local actionEvt = RemoteNames.GetEvent(RemoteNames.Events.ArchiveAction)
	if actionEvt ~= nil then
		_serviceTrove:Connect(actionEvt.OnServerEvent, handleClientAction)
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
