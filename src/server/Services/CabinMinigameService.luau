--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local MinigameConfig = require(ReplicatedStorage.Shared.Config.MinigameConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Trove = require(ReplicatedStorage.Packages.Trove)

local EconomyService = require(script.Parent.EconomyService)
local CabinMonsterService = require(script.Parent.CabinMonsterService)
local ReviveService = require(script.Parent.ReviveService)

type WindowState = {
	Index: number,
	Active: boolean,
	Frame: BasePart,
	OutsidePoint: BasePart,
	InsidePoint: BasePart,
	BoardsCount: number,
	BoardParts: { BasePart },
	RepairPrompt: ProximityPrompt?,
}

local CabinMinigameService = {}

local CABIN_CFG = MinigameConfig.Cabin

local _serviceTrove = Trove.new()
local _roundTrove: any = nil
local _initialized = false

local _active = false
local _participants: { Player } = {}
local _carryingWood: { [Player]: boolean } = {}
local _carryProps: { [Player]: BasePart } = {}

local _windows: { WindowState } = {}
local _yardWaypoints: { BasePart } = {}
local _indoorWaypoints: { BasePart } = {}
local _indoorZones: { BasePart } = {}

local _remainingSeconds = 0
local _elapsedSeconds = 0
local _furnaceHeat = 0
local _indoorWoodLeft = 0
local _actionsDone = 0
local _breached = false
local _targetWindowIndex = 0
local _strikesLeftOnWindow = 0
local _strikesDoneOnWindow = 0
local _targetAssignedAt = 0
local _prevMonsterState = "Patrol"
local _nextStrikeAt = 0
local _breachAt = 0
local _nextBreachChaseAt = 0
local _indoorWoodPrompt: ProximityPrompt? = nil

local function getArena(): Instance?
	local map = Workspace:FindFirstChild("Map")
	if map == nil then
		return nil
	end
	return map:FindFirstChild("CabinArena")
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

local function isPointInsidePart(part: BasePart, worldPos: Vector3): boolean
	local localPos = part.CFrame:PointToObjectSpace(worldPos)
	local half = part.Size * 0.5
	return math.abs(localPos.X) <= half.X
		and math.abs(localPos.Y) <= half.Y
		and math.abs(localPos.Z) <= half.Z
end

local function isPlayerInsideCabin(player: Player): boolean
	if #_indoorZones == 0 then
		return true
	end
	local char = player.Character
	local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
	if root == nil or not root:IsA("BasePart") then
		return true
	end
	for _, zone in ipairs(_indoorZones) do
		if isPointInsidePart(zone, root.Position) then
			return true
		end
	end
	return false
end

local function isParticipant(player: Player): boolean
	for _, p in ipairs(_participants) do
		if p == player then
			return true
		end
	end
	return false
end

local function broadcastState(extra: { [string]: any }?)
	local evt = RemoteNames.GetEvent(RemoteNames.Events.CabinStateChanged)
	if evt == nil then
		return
	end

	local winSummary: { { Index: number, Boards: number, Active: boolean } } = {}
	for _, w in ipairs(_windows) do
		if w.Active then
			table.insert(winSummary, {
				Index = w.Index,
				Boards = w.BoardsCount,
				Active = true,
			})
		end
	end

	local payload: { [string]: any } = {
		Active = _active,
		RemainingSeconds = math.max(0, math.ceil(_remainingSeconds)),
		DurationSeconds = CABIN_CFG.DurationSeconds,
		FurnaceHeat = math.floor(_furnaceHeat + 0.5),
		IndoorWoodLeft = _indoorWoodLeft,
		Breached = _breached,
		TargetWindow = _targetWindowIndex,
		Windows = winSummary,
	}
	if extra ~= nil then
		for k, v in pairs(extra) do
			payload[k] = v
		end
	end

	for _, player in ipairs(_participants) do
		if player.Parent ~= nil then
			local perPlayer = table.clone(payload)
			perPlayer.CarryingWood = _carryingWood[player] == true
			evt:FireClient(player, perPlayer)
		end
	end
end

local function setCarryingWood(player: Player, carrying: boolean)
	_carryingWood[player] = carrying
	player:SetAttribute("CarryingWood", carrying)

	local existingProp = _carryProps[player]
	if existingProp ~= nil then
		existingProp:Destroy()
		_carryProps[player] = nil
	end

	if carrying then
		local char = player.Character
		local torso = if char ~= nil
			then (char:FindFirstChild("UpperTorso") or char:FindFirstChild("Torso"))
			else nil
		if torso ~= nil and torso:IsA("BasePart") then
			local log = Instance.new("Part")
			log.Name = "CarriedWoodLog_" .. tostring(player.UserId)
			log.Shape = Enum.PartType.Cylinder
			log.Size = Vector3.new(2.2, 0.75, 0.75)
			log.Color = Color3.fromRGB(124, 82, 48)
			log.Material = Enum.Material.Wood
			log.CanCollide = false
			log.Massless = true
			log.CFrame = torso.CFrame
				* CFrame.new(0, 0.15, 0.85)
				* CFrame.Angles(0, 0, math.rad(18))
			log.Parent = ensureActivePropsFolder()

			local wc = Instance.new("WeldConstraint")
			wc.Part0 = torso
			wc.Part1 = log
			wc.Parent = log

			_carryProps[player] = log
			if _roundTrove ~= nil then
				_roundTrove:Add(log)
			end
		end
	end
end

local function refreshIndoorWoodPrompt()
	if _indoorWoodPrompt == nil then
		return
	end
	if _indoorWoodLeft > 0 then
		_indoorWoodPrompt.ActionText =
			string.format("Взять полено (%d)", _indoorWoodLeft)
		_indoorWoodPrompt.Enabled = true
	else
		_indoorWoodPrompt.ActionText = "Запас пуст — иди во двор"
		_indoorWoodPrompt.Enabled = true
	end
end

local function spawnFallingPlank(sourceBoard: BasePart, outDir: Vector3)
	local propsFolder = ensureActivePropsFolder()
	local falling = sourceBoard:Clone()
	falling.Name = "FallingPlankDebris"
	falling.Transparency = 0
	falling.CanCollide = true
	falling.CanQuery = false
	falling.CanTouch = false
	falling.Anchored = false
	falling.CFrame = sourceBoard.CFrame
	falling.Parent = propsFolder
	falling.AssemblyLinearVelocity = outDir * 8
		+ Vector3.new(math.random(-3, 3), 4, math.random(-3, 3))
	falling.AssemblyAngularVelocity =
		Vector3.new(math.random(-6, 6), math.random(-6, 6), math.random(-6, 6))
	task.delay(2.5, function()
		if falling.Parent ~= nil then
			falling:Destroy()
		end
	end)
end

local function refreshWindowBoardVisuals(win: WindowState)
	for idx, board in ipairs(win.BoardParts) do
		local intact = idx <= win.BoardsCount
		board.Transparency = if intact then 0 else 1
		board.CanCollide = intact
		board.CanQuery = intact
	end
	if win.RepairPrompt ~= nil then
		if win.BoardsCount < CABIN_CFG.MaxWindowBoards then
			win.RepairPrompt.Enabled = true
			win.RepairPrompt.ActionText = string.format(
				"Забить доску (%d/%d)",
				win.BoardsCount,
				CABIN_CFG.MaxWindowBoards
			)
		else
			win.RepairPrompt.Enabled = false
		end
	end
end

local function buildWindowPlanks(win: WindowState, propsFolder: Folder)
	table.clear(win.BoardParts)
	local fSize = win.Frame.Size
	local alongZ = fSize.Z > fSize.X
	local baseCf = if alongZ
		then win.Frame.CFrame * CFrame.Angles(0, math.rad(90), 0)
		else win.Frame.CFrame
	local spanWidth = math.max(if alongZ then fSize.Z else fSize.X, 4.8)

	if not win.Active then
		local shutter = Instance.new("Part")
		shutter.Name = "CabinShutter_" .. win.Index
		shutter.Anchored = true
		shutter.CanCollide = true
		shutter.Material = Enum.Material.WoodPlanks
		shutter.Color = Color3.fromRGB(74, 54, 40)
		shutter.Size = Vector3.new(spanWidth, math.max(fSize.Y, 5.5), 0.8)
		shutter.CFrame = baseCf
		shutter.Parent = propsFolder
		if _roundTrove ~= nil then
			_roundTrove:Add(shutter)
		end
		return
	end

	-- 4 горизонтальные доски внутри проёма + 2 диагональные крест-накрест спереди (отваливаются сверху/спереди назад)
	local plankSpecs = {
		{ x = 0, y = -2.15, z = 0.05, len = spanWidth + 0.35, h = 1.05, rotDeg = -1.5 },
		{ x = 0, y = -0.72, z = -0.05, len = spanWidth + 0.4, h = 1.05, rotDeg = 2.0 },
		{ x = 0, y = 0.72, z = 0.05, len = spanWidth + 0.35, h = 1.05, rotDeg = -2.0 },
		{ x = 0, y = 2.15, z = -0.05, len = spanWidth + 0.4, h = 1.05, rotDeg = 1.5 },
		{ x = 0, y = 0, z = -0.35, len = spanWidth * 1.28, h = 1.1, rotDeg = 40 },
		{ x = 0, y = 0, z = -0.62, len = spanWidth * 1.28, h = 1.1, rotDeg = -40 },
	}
	for i, spec in ipairs(plankSpecs) do
		local board = Instance.new("Part")
		board.Name = string.format("CabinBoard_%d_%d", win.Index, i)
		board.Anchored = true
		board.CanCollide = true
		board.Material = Enum.Material.WoodPlanks
		board.Color = if i % 2 == 0
			then Color3.fromRGB(138, 92, 52)
			else Color3.fromRGB(118, 76, 42)
		board.Size = Vector3.new(spec.len, spec.h, 0.42)
		board.CFrame = baseCf
			* CFrame.new(spec.x, spec.y, spec.z)
			* CFrame.Angles(0, 0, math.rad(spec.rotDeg))
		board.Parent = propsFolder
		table.insert(win.BoardParts, board)
		if _roundTrove ~= nil then
			_roundTrove:Add(board)
		end
	end
	refreshWindowBoardVisuals(win)
end

local function getNearestPlayerDistance(worldPos: Vector3): number
	local best = math.huge
	for _, p in ipairs(_participants) do
		if p.Parent ~= nil and not ReviveService.IsDowned(p) then
			local char = p.Character
			local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
			if root ~= nil and root:IsA("BasePart") then
				local d = (root.Position - worldPos).Magnitude
				if d < best then
					best = d
				end
			end
		end
	end
	return best
end

local function pickSmartTargetWindow(excludeIdx: number?, fromPos: Vector3?): WindowState?
	local candidates: { WindowState } = {}
	local activeCount = 0
	for _, w in ipairs(_windows) do
		if w.Active then
			activeCount += 1
			if w.Index ~= excludeIdx then
				table.insert(candidates, w)
			end
		end
	end
	if #candidates == 0 then
		for _, w in ipairs(_windows) do
			if w.Active then
				table.insert(candidates, w)
			end
		end
	end
	if #candidates == 0 then
		return nil
	end

	-- 1. Если есть уже пробитое окно — стремимся именно к ближайшему пролому
	local bestBreach: WindowState? = nil
	local bestBreachDist = math.huge
	for _, w in ipairs(candidates) do
		if w.BoardsCount <= 0 then
			local d = if fromPos ~= nil then (w.OutsidePoint.Position - fromPos).Magnitude else 0
			if bestBreach == nil or d < bestBreachDist then
				bestBreach = w
				bestBreachDist = d
			end
		end
	end
	if bestBreach ~= nil then
		return bestBreach
	end

	-- 2. Иначе оцениваем окна: слабые доски, фланг вдали от защитников, смена стороны
	local prevWin: WindowState? = if excludeIdx ~= nil
		then (function(): WindowState?
			for _, w in ipairs(_windows) do
				if w.Index == excludeIdx then
					return w
				end
			end
			return nil
		end)()
		else nil

	local bestWin: WindowState = candidates[1]
	local bestScore = -math.huge
	for _, w in ipairs(candidates) do
		local missingBoards = CABIN_CFG.MaxWindowBoards - w.BoardsCount
		local score = missingBoards * 30
		local playerDist = getNearestPlayerDistance(w.InsidePoint.Position)
		if playerDist < 16 then
			score -= 22
		elseif playerDist > 38 then
			score += 16
		end
		if prevWin ~= nil and activeCount > 1 then
			local wallShift = (w.OutsidePoint.Position - prevWin.OutsidePoint.Position).Magnitude
			if wallShift > 55 then
				score += 10
			end
		end
		if fromPos ~= nil then
			local travelDist = (w.OutsidePoint.Position - fromPos).Magnitude
			score -= math.min(travelDist * 0.12, 16)
		end
		score += math.random(0, 14)
		if score > bestScore then
			bestScore = score
			bestWin = w
		end
	end
	return bestWin
end

local function assignTargetWindow(win: WindowState, announceSwitch: boolean?)
	_targetWindowIndex = win.Index
	_strikesDoneOnWindow = 0
	_strikesLeftOnWindow =
		math.random(CABIN_CFG.WindowMinStrikesPerVisit, CABIN_CFG.WindowMaxStrikesPerVisit)
	_targetAssignedAt = os.clock()
	_breachAt = 0
	CabinMonsterService.SetScriptedMoveGoal(win.OutsidePoint.Position, win.Frame.Position)
	if announceSwitch then
		broadcastState({
			Notice = "Лесной Хозяин уходит вдоль стены — берегите другие окна!",
		})
	end
end

local function selectActiveWindowSet(quota: number, total: number): { [number]: boolean }
	local selected: { [number]: boolean } = {}
	if total == 6 then
		local presets: { [number]: { number } } = {
			[1] = { 1 },
			[2] = { 1, 5 },
			[3] = { 1, 4, 5 },
			[4] = { 1, 3, 4, 6 },
			[5] = { 1, 2, 3, 4, 5 },
			[6] = { 1, 2, 3, 4, 5, 6 },
		}
		local list = presets[math.clamp(quota, 1, 6)] or presets[3]
		for _, idx in ipairs(list) do
			selected[idx] = true
		end
		return selected
	end
	for i = 1, math.min(quota, total) do
		selected[i] = true
	end
	return selected
end

local function getWindowByIndex(index: number): WindowState?
	for _, w in ipairs(_windows) do
		if w.Index == index then
			return w
		end
	end
	return nil
end

local function getNearestAliveParticipant(fromPos: Vector3): Player?
	local best: Player? = nil
	local bestDist = math.huge
	for _, p in ipairs(_participants) do
		if p.Parent ~= nil and not ReviveService.IsDowned(p) then
			local char = p.Character
			local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
			if root ~= nil and root:IsA("BasePart") then
				local d = (root.Position - fromPos).Magnitude
				if d < bestDist then
					bestDist = d
					best = p
				end
			end
		end
	end
	return best
end

local function finishRound(success: boolean, reason: string)
	if not _active then
		return
	end
	_active = false

	CabinMonsterService.Deactivate()

	local timeTokens = math.floor(_elapsedSeconds / CABIN_CFG.LossSecondsPerToken)
	local actionTokens =
		math.min(_actionsDone * CABIN_CFG.LossTokensPerAction, CABIN_CFG.LossActionBonusCap)
	local lossTotal = CABIN_CFG.LossBaseTokens + timeTokens + actionTokens

	local returnPos = Vector3.new(60, 9.5, -4)
	local interactables = Workspace:FindFirstChild("Interactables")
	local startBoiler = if interactables ~= nil
		then interactables:FindFirstChild("Start_Boiler")
		else nil
	if startBoiler ~= nil and startBoiler:IsA("BasePart") then
		returnPos = startBoiler.Position + Vector3.new(-4, 3.5, 0)
	end

	for idx, player in ipairs(_participants) do
		if player.Parent ~= nil then
			setCarryingWood(player, false)
			player:SetAttribute("CabinColdActive", false)
			if success then
				EconomyService.AddTokens(player, CABIN_CFG.RewardTokens)
			else
				EconomyService.AddTokens(player, lossTotal)
			end
			local char = player.Character
			if char ~= nil then
				char:PivotTo(CFrame.new(returnPos + Vector3.new(0, 0, (idx - 2) * 3)))
			end
		end
	end

	local finalMsg = if success
		then string.format("%s (+%d тал.)", reason, CABIN_CFG.RewardTokens)
		else string.format("%s (+%d тал. за стойкость)", reason, lossTotal)

	broadcastState({
		Active = false,
		Result = if success then "Victory" else "Defeat",
		Notice = finalMsg,
	})

	table.clear(_participants)
	table.clear(_carryingWood)
	table.clear(_carryProps)
	table.clear(_windows)
	_indoorWoodPrompt = nil

	if _roundTrove ~= nil then
		_roundTrove:Clean()
		_roundTrove = nil
	end
end

local function collectArenaGeometry(): (boolean, string?, { BasePart }, Instance?)
	local arena = getArena()
	if arena == nil then
		return false,
			"Локация дома (CabinArena) ещё не создана в Studio",
			{},
			nil
	end

	local windowsFolder = arena:FindFirstChild("Windows")
	local interactables = arena:FindFirstChild("Interactables")
	local spawnsFolder = arena:FindFirstChild("PlayerSpawns")
	local yardFolder = arena:FindFirstChild("YardWaypoints")
	local indoorWpFolder = arena:FindFirstChild("IndoorWaypoints")
	local indoorZone = arena:FindFirstChild("IndoorZone")

	if windowsFolder == nil or interactables == nil or spawnsFolder == nil or yardFolder == nil then
		return false,
			"В CabinArena не хватает Windows/Interactables/PlayerSpawns/YardWaypoints",
			{},
			nil
	end

	table.clear(_yardWaypoints)
	for _, child in ipairs(yardFolder:GetChildren()) do
		if child:IsA("BasePart") then
			table.insert(_yardWaypoints, child)
		end
	end
	if #_yardWaypoints == 0 then
		return false, "В CabinArena.YardWaypoints нет точек двора", {}, nil
	end

	table.clear(_indoorWaypoints)
	if indoorWpFolder ~= nil then
		for _, child in ipairs(indoorWpFolder:GetChildren()) do
			if child:IsA("BasePart") then
				table.insert(_indoorWaypoints, child)
			end
		end
	end
	if #_indoorWaypoints == 0 then
		_indoorWaypoints = table.clone(_yardWaypoints)
	end

	table.clear(_indoorZones)
	local function addIndoorZonesFrom(root: Instance?)
		if root == nil then
			return
		end
		if root:IsA("BasePart") then
			table.insert(_indoorZones, root)
		end
		for _, desc in ipairs(root:GetDescendants()) do
			if desc:IsA("BasePart") then
				table.insert(_indoorZones, desc)
			end
		end
	end
	addIndoorZonesFrom(indoorZone)
	addIndoorZonesFrom(arena:FindFirstChild("IndoorZones"))

	local spawns: { BasePart } = {}
	for _, child in ipairs(spawnsFolder:GetChildren()) do
		if child:IsA("BasePart") then
			table.insert(spawns, child)
		end
	end
	table.sort(spawns, function(a, b)
		return a.Name < b.Name
	end)

	return true, nil, spawns, arena
end

function CabinMinigameService.IsActive(): boolean
	return _active
end

function CabinMinigameService.StartRound(initiator: Player?): (boolean, string?)
	if _active then
		return false, "Миниигра в доме уже идёт"
	end

	local okArena, errMsg, spawns, arena = collectArenaGeometry()
	if not okArena or arena == nil then
		return false, errMsg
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

	if _roundTrove ~= nil then
		_roundTrove:Clean()
	end
	_roundTrove = Trove.new()

	_active = true
	_participants = playersList
	_remainingSeconds = CABIN_CFG.DurationSeconds
	_elapsedSeconds = 0
	_furnaceHeat = CABIN_CFG.StartingHeat
	_indoorWoodLeft = CABIN_CFG.BaseIndoorWood + #playersList
	_actionsDone = 0
	_breached = false
	_targetWindowIndex = 0
	_strikesLeftOnWindow = 0
	_strikesDoneOnWindow = 0
	_targetAssignedAt = os.clock()
	_prevMonsterState = "Patrol"
	_breachAt = 0
	_nextStrikeAt = os.clock() + 5.0
	_nextBreachChaseAt = 0
	table.clear(_carryingWood)
	table.clear(_carryProps)
	table.clear(_windows)

	local propsFolder = ensureActivePropsFolder()
	local windowsFolder = arena:FindFirstChild("Windows") :: Folder
	local rawWindows: { Instance } = windowsFolder:GetChildren()
	table.sort(rawWindows, function(a, b)
		return a.Name < b.Name
	end)

	local desiredWindows = CABIN_CFG.WindowsByPlayerCount[math.clamp(#playersList, 1, 4)] or 3
	local activeQuota = math.min(desiredWindows, #rawWindows)
	local activeSet = selectActiveWindowSet(activeQuota, #rawWindows)

	for idx, winModel in ipairs(rawWindows) do
		local frame = winModel:FindFirstChild("Frame")
		local outPt = winModel:FindFirstChild("OutsidePoint")
		local inPt = winModel:FindFirstChild("InsidePoint")
		if
			frame ~= nil
			and frame:IsA("BasePart")
			and outPt ~= nil
			and outPt:IsA("BasePart")
			and inPt ~= nil
			and inPt:IsA("BasePart")
		then
			local isActiveWin = activeSet[idx] == true
			local winState: WindowState = {
				Index = idx,
				Active = isActiveWin,
				Frame = frame,
				OutsidePoint = outPt,
				InsidePoint = inPt,
				BoardsCount = if isActiveWin then CABIN_CFG.MaxWindowBoards else 0,
				BoardParts = {},
				RepairPrompt = nil,
			}

			if isActiveWin then
				local prompt = Instance.new("ProximityPrompt")
				prompt.Name = "CabinRepairPrompt_" .. idx
				prompt.ActionText = "Забить доску"
				prompt.ObjectText = "Окно №" .. idx
				prompt.HoldDuration = CABIN_CFG.RepairBoardHoldSeconds
				prompt.MaxActivationDistance = 9
				prompt.ClickablePrompt = true
				prompt.RequiresLineOfSight = false
				prompt.Enabled = false
				prompt.Parent = inPt
				_roundTrove:Add(prompt)
				winState.RepairPrompt = prompt

				_roundTrove:Connect(prompt.Triggered, function(player: Player)
					if
						not _active
						or not isParticipant(player)
						or ReviveService.IsDowned(player)
						or _carryingWood[player] ~= true
					then
						return
					end
					if winState.BoardsCount >= CABIN_CFG.MaxWindowBoards then
						return
					end
					setCarryingWood(player, false)
					winState.BoardsCount += 1
					_actionsDone += 1
					refreshWindowBoardVisuals(winState)
					broadcastState({
						Notice = string.format(
							"%s забил доску на Окне №%d!",
							player.DisplayName,
							idx
						),
					})
					if
						not _breached
						and _targetWindowIndex == idx
						and winState.BoardsCount >= CABIN_CFG.WindowRepairSwitchThreshold
						and _strikesDoneOnWindow >= 2
					then
						local mPosNow = CabinMonsterService.GetPosition()
						local alt = pickSmartTargetWindow(idx, mPosNow)
						if alt ~= nil and alt.Index ~= idx then
							assignTargetWindow(alt, true)
						end
					end
				end)
			end

			buildWindowPlanks(winState, propsFolder)
			table.insert(_windows, winState)
		end
	end

	-- Подключаем печь, домашнюю поленницу и уличные источники дров
	local interactables = arena:FindFirstChild("Interactables") :: Instance
	local furnace = interactables:FindFirstChild("Furnace")
	if furnace ~= nil then
		local fTarget: Instance = if furnace:IsA("Model")
			then (furnace.PrimaryPart or furnace:FindFirstChildWhichIsA("BasePart") or furnace)
			else furnace
		local fPrompt = Instance.new("ProximityPrompt")
		fPrompt.Name = "CabinFurnacePrompt"
		fPrompt.ActionText = "Подбросить дрова в печь"
		fPrompt.ObjectText = "Печь"
		fPrompt.HoldDuration = CABIN_CFG.FurnaceFeedHoldSeconds
		fPrompt.MaxActivationDistance = 10
		fPrompt.ClickablePrompt = true
		fPrompt.RequiresLineOfSight = false
		fPrompt.Parent = fTarget
		_roundTrove:Add(fPrompt)

		_roundTrove:Connect(fPrompt.Triggered, function(player: Player)
			if
				not _active
				or not isParticipant(player)
				or ReviveService.IsDowned(player)
				or _carryingWood[player] ~= true
			then
				return
			end
			setCarryingWood(player, false)
			_furnaceHeat = math.min(100, _furnaceHeat + CABIN_CFG.WoodHeatGain)
			_actionsDone += 1
			broadcastState({
				Notice = string.format(
					"%s подкинул дров! Тепло: %d%%",
					player.DisplayName,
					math.floor(_furnaceHeat + 0.5)
				),
			})
		end)
	end

	local indoorPile = interactables:FindFirstChild("IndoorWoodPile")
	if indoorPile ~= nil then
		local pTarget: Instance = if indoorPile:IsA("Model")
			then (indoorPile.PrimaryPart or indoorPile:FindFirstChildWhichIsA("BasePart") or indoorPile)
			else indoorPile
		local iPrompt = Instance.new("ProximityPrompt")
		iPrompt.Name = "CabinIndoorWoodPrompt"
		iPrompt.ObjectText = "Стартовый запас дров"
		iPrompt.HoldDuration = 0.25
		iPrompt.MaxActivationDistance = 9
		iPrompt.ClickablePrompt = true
		iPrompt.RequiresLineOfSight = false
		iPrompt.Parent = pTarget
		_roundTrove:Add(iPrompt)
		_indoorWoodPrompt = iPrompt
		refreshIndoorWoodPrompt()

		_roundTrove:Connect(iPrompt.Triggered, function(player: Player)
			if
				not _active
				or not isParticipant(player)
				or ReviveService.IsDowned(player)
				or _carryingWood[player] == true
			then
				return
			end
			if _indoorWoodLeft <= 0 then
				broadcastState({
					Notice = "Стартовый запас пуст — неси дрова со двора!",
				})
				return
			end
			_indoorWoodLeft -= 1
			refreshIndoorWoodPrompt()
			setCarryingWood(player, true)
			broadcastState(nil)
		end)
	end

	local woodSources = interactables:FindFirstChild("WoodSources")
	if woodSources ~= nil then
		for _, src in ipairs(woodSources:GetChildren()) do
			local sTarget: Instance = if src:IsA("Model")
				then (src.PrimaryPart or src:FindFirstChildWhichIsA("BasePart") or src)
				else src
			local sPrompt = Instance.new("ProximityPrompt")
			sPrompt.Name = "CabinGatherWoodPrompt"
			sPrompt.ActionText = "Взять дрова со двора"
			sPrompt.ObjectText = "Поленница"
			sPrompt.HoldDuration = CABIN_CFG.GatherWoodHoldSeconds
			sPrompt.MaxActivationDistance = 10
			sPrompt.ClickablePrompt = true
			sPrompt.RequiresLineOfSight = false
			sPrompt.Parent = sTarget
			_roundTrove:Add(sPrompt)

			local cooldownUntil = 0
			_roundTrove:Connect(sPrompt.Triggered, function(player: Player)
				if
					not _active
					or not isParticipant(player)
					or ReviveService.IsDowned(player)
					or _carryingWood[player] == true
				then
					return
				end
				if os.clock() < cooldownUntil then
					return
				end
				cooldownUntil = os.clock() + 3.5
				setCarryingWood(player, true)
				broadcastState({
					Notice = string.format(
						"%s добыл дрова во дворе!",
						player.DisplayName
					),
				})
			end)
		end
	end

	-- Переносим команду внутрь дома
	for idx, player in ipairs(playersList) do
		player:SetAttribute("CabinColdActive", false)
		setCarryingWood(player, false)
		if #spawns > 0 and player.Character ~= nil then
			local sp = spawns[((idx - 1) % #spawns) + 1]
			player.Character:PivotTo(sp.CFrame + Vector3.new(0, 3, 0))
		end
	end

	-- Запускаем отдельный ИИ второго монстра на дворе дома
	CabinMonsterService.Activate(_yardWaypoints, function(player: Player): boolean
		if not isParticipant(player) then
			return false
		end
		if _breached then
			return true
		end
		return not isPlayerInsideCabin(player)
	end)

	local firstWin = pickSmartTargetWindow(nil, CabinMonsterService.GetPosition())
	if firstWin ~= nil then
		assignTargetWindow(firstWin, false)
	end

	_roundTrove:Connect(CabinMonsterService.Stunned, function()
		if not _active then
			return
		end
		local wasBreached = _breached
		_breached = false
		_breachAt = 0
		CabinMonsterService.SetAllowDoors(false)
		CabinMonsterService.SetWaypoints(_yardWaypoints)
		CabinMonsterService.SetScriptedMoveGoal(nil, nil)
		broadcastState({
			Notice = if wasBreached
				then "Петарда оглушила Лесного Хозяина и выгнала его во двор!"
				else "Петарда ошеломила Лесного Хозяина!",
		})
	end)

	broadcastState({
		Notice = if initiator ~= nil
			then string.format(
				"%s начал оборону дома! Держитесь и топите печь.",
				initiator.DisplayName
			)
			else "Оборона дома началась! Держитесь и топите печь.",
	})

	local tickStep = 0.25
	local heatDecayPerPlayer = CABIN_CFG.BaseHeatDecayPerSec
		+ CABIN_CFG.ExtraHeatDecayPerPlayer * math.max(0, #playersList - 1)

	_roundTrove:Add(task.spawn(function()
		while _active do
			task.wait(tickStep)
			if not _active then
				break
			end

			_remainingSeconds -= tickStep
			_elapsedSeconds += tickStep
			_furnaceHeat = math.max(0, _furnaceHeat - heatDecayPerPlayer * tickStep)

			for _, player in ipairs(_participants) do
				if player.Parent ~= nil then
					local freezing = (not isPlayerInsideCabin(player))
						or (_furnaceHeat <= CABIN_CFG.ColdHeatThreshold)
					player:SetAttribute("CabinColdActive", freezing)
				end
			end

			if _remainingSeconds <= 0 then
				finishRound(
					true,
					"Дом устоял до рассвета! Печь согрела станцию"
				)
				break
			end

			local now = os.clock()
			local mState = CabinMonsterService.GetState()
			local mPos = CabinMonsterService.GetPosition()

			if mState ~= "Stunned" then
				if _breached then
					-- Внутри дома активно преследуем живых участников
					if mState == "Patrol" and now >= _nextBreachChaseAt and mPos ~= nil then
						_nextBreachChaseAt = now + 2.2
						local target = getNearestAliveParticipant(mPos)
						if target ~= nil then
							CabinMonsterService.ForceChase(target)
						end
					end
				else
					-- Если монстр вернулся в Patrol после погони во дворе или стана — перевыбираем окно от текущей позиции
					if
						mState == "Patrol"
						and (_prevMonsterState == "Chase" or _prevMonsterState == "Stunned")
					then
						local nextWin = pickSmartTargetWindow(_targetWindowIndex, mPos)
						if nextWin ~= nil then
							assignTargetWindow(nextWin, false)
						end
					end

					local win = getWindowByIndex(_targetWindowIndex)
					if win == nil then
						win = pickSmartTargetWindow(nil, mPos)
						if win ~= nil then
							assignTargetWindow(win, false)
						end
					end

					if win ~= nil then
						local distToWindow = if mPos ~= nil
							then (Vector3.new(mPos.X, 0, mPos.Z) - Vector3.new(
								win.OutsidePoint.Position.X,
								0,
								win.OutsidePoint.Position.Z
							)).Magnitude
							else math.huge

						if win.BoardsCount <= 0 then
							-- Досок не осталось: идём именно к пробитому окну и потом прорываемся внутрь
							CabinMonsterService.SetScriptedMoveGoal(
								win.OutsidePoint.Position,
								win.Frame.Position
							)
							if distToWindow <= 8.0 and mState == "Patrol" then
								if _breachAt == 0 then
									_breachAt = now + CABIN_CFG.BreachDelaySeconds
									broadcastState({
										Notice = string.format(
											"Окно №%d без досок! Лесной Хозяин лезет внутрь!",
											win.Index
										),
									})
								elseif now >= _breachAt then
									_breachAt = 0
									_breached = true
									CabinMonsterService.PlayWindowStrike(win.Frame.Position)
									CabinMonsterService.SetAllowDoors(true)
									CabinMonsterService.SetTeleportYardOnUnstun(true)
									CabinMonsterService.SetScriptedMoveGoal(nil, nil)
									CabinMonsterService.SetWaypoints(_indoorWaypoints)
									CabinMonsterService.TeleportTo(
										win.InsidePoint.CFrame + Vector3.new(0, 3.5, 0)
									)
									local prey =
										getNearestAliveParticipant(win.InsidePoint.Position)
									if prey ~= nil then
										CabinMonsterService.ForceChase(prey)
									end
									broadcastState({
										Notice = string.format(
											"ПРОРЫВ через Окно №%d! Используй петарду!",
											win.Index
										),
									})
								end
							else
								_breachAt = 0
							end
						else
							_breachAt = 0
							CabinMonsterService.SetScriptedMoveGoal(
								win.OutsidePoint.Position,
								win.Frame.Position
							)
							if
								mState == "Patrol"
								and distToWindow > 8.0
								and _strikesDoneOnWindow == 0
								and (now - _targetAssignedAt)
									>= CABIN_CFG.WindowApproachTimeoutSeconds
							then
								local fallbackWin = pickSmartTargetWindow(win.Index, mPos)
								if fallbackWin ~= nil and fallbackWin.Index ~= win.Index then
									assignTargetWindow(fallbackWin, false)
								else
									_targetAssignedAt = now
								end
							elseif mState == "Patrol" and distToWindow <= 6.5 then
								if now >= _nextStrikeAt then
									local interval = if _remainingSeconds
												<= CABIN_CFG.PanicRemainingSeconds
											or _furnaceHeat <= 0
										then CABIN_CFG.PanicMonsterStrikeInterval
										else CABIN_CFG.BaseMonsterStrikeInterval
									_nextStrikeAt = now + interval

									CabinMonsterService.PlayWindowStrike(win.Frame.Position)
									local brokenBoard = win.BoardParts[win.BoardsCount]
									win.BoardsCount = math.max(0, win.BoardsCount - 1)
									_strikesDoneOnWindow += 1
									_strikesLeftOnWindow -= 1
									if brokenBoard ~= nil then
										local outDir = (
											win.OutsidePoint.Position - win.Frame.Position
										)
										outDir = Vector3.new(outDir.X, 0, outDir.Z)
										if outDir.Magnitude > 0.05 then
											outDir = outDir.Unit
										else
											outDir = Vector3.new(0, 0, 1)
										end
										spawnFallingPlank(brokenBoard, outDir)
									end
									refreshWindowBoardVisuals(win)

									if win.BoardsCount == 0 then
										broadcastState({
											Notice = string.format(
												"Окно №%d пробито! Срочно забей доской!",
												win.Index
											),
										})
									elseif
										win.BoardsCount >= CABIN_CFG.WindowRelocateHoldBoards
										and _strikesLeftOnWindow <= 0
									then
										local alt = pickSmartTargetWindow(win.Index, mPos)
										if alt ~= nil and alt.Index ~= win.Index then
											assignTargetWindow(alt, true)
										else
											broadcastState({
												Notice = string.format(
													"Лесной Хозяин бьёт в Окно №%d (%d/%d досок)",
													win.Index,
													win.BoardsCount,
													CABIN_CFG.MaxWindowBoards
												),
											})
										end
									else
										broadcastState({
											Notice = string.format(
												"Лесной Хозяин бьёт в Окно №%d (%d/%d досок)",
												win.Index,
												win.BoardsCount,
												CABIN_CFG.MaxWindowBoards
											),
										})
									end
								end
							end
						end
					end
				end
			end

			_prevMonsterState = mState
			broadcastState(nil)
		end
	end))

	return true, nil
end

function CabinMinigameService.Abort()
	finishRound(false, "Оборона дома прервана")
end

function CabinMinigameService.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function CabinMinigameService.Start()
	local interactables = Workspace:FindFirstChild("Interactables")
	local startBoiler = if interactables ~= nil
		then interactables:FindFirstChild("Start_Boiler")
		else nil
	if startBoiler ~= nil then
		local prompt = startBoiler:FindFirstChildOfClass("ProximityPrompt")
		if prompt == nil then
			local p = Instance.new("ProximityPrompt")
			p.ActionText = "Оборонять дом (Акт 2)"
			p.ObjectText = "Котельная / Дом"
			p.HoldDuration = 0
			p.MaxActivationDistance = 10
			p.ClickablePrompt = true
			p.Parent = startBoiler
			prompt = p
		else
			prompt.ActionText = "Оборонять дом (Акт 2)"
			prompt.ObjectText = "Котельная / Дом"
			prompt.ClickablePrompt = true
		end
		if prompt ~= nil then
			_serviceTrove:Connect(prompt.Triggered, function(player: Player)
				if not _active and not ReviveService.IsDowned(player) then
					local ok, msg = CabinMinigameService.StartRound(player)
					if not ok and msg ~= nil then
						local feedbackEvt = RemoteNames.GetEvent(RemoteNames.Events.ShopFeedback)
						if feedbackEvt ~= nil then
							feedbackEvt:FireClient(player, {
								Success = false,
								ItemId = "Boiler",
								Message = msg,
							})
						end
					end
				end
			end)
		end
	end

	_serviceTrove:Connect(ReviveService.AllPlayersDowned, function()
		if _active then
			finishRound(
				false,
				"Все игроки упали! Оборона дома провалена"
			)
		end
	end)

	_serviceTrove:Connect(Players.PlayerRemoving, function(player: Player)
		if not _active then
			return
		end
		_carryingWood[player] = nil
		if _carryProps[player] ~= nil then
			_carryProps[player]:Destroy()
			_carryProps[player] = nil
		end
		for idx, p in ipairs(_participants) do
			if p == player then
				table.remove(_participants, idx)
				break
			end
		end
		if #_participants == 0 then
			finishRound(false, "Все участники покинули дом")
		end
	end)
end

function CabinMinigameService.Destroy()
	if _roundTrove ~= nil then
		_roundTrove:Clean()
		_roundTrove = nil
	end
	_serviceTrove:Clean()
end

return CabinMinigameService
