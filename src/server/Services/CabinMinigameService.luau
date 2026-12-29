--!strict

local RoundClock = require(script.Parent.Parent.Util.RoundClock)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local MinigameConfig = require(ReplicatedStorage.Shared.Config.MinigameConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Trove = require(ReplicatedStorage.Packages.Trove)

local DialogueService = require(script.Parent.DialogueService)
local EconomyService = require(script.Parent.EconomyService)
local RoundLifecycle = require(script.Parent.Parent.Util.RoundLifecycle)
local ElevatorService = require(script.Parent.ElevatorService)
local GameStateService = require(script.Parent.GameStateService)
local InventoryService = require(script.Parent.InventoryService)
local CabinMonsterService = require(script.Parent.CabinMonsterService)
local CabinCatHazard = require(script.Parent.Parent.Util.CabinCatHazard)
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
local _deadPlayers: { [Player]: boolean } = {}
local _carryingWood: { [Player]: boolean } = {}
local _carryingDryWood: { [Player]: boolean } = {}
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

local _radioOnline = true
local _radioFailuresCount = 0
local _nextRadioFailureAt = 0
local _radioPrompt: ProximityPrompt? = nil
local _radioDialGlow: BasePart? = nil
local _radioBeaconLight: PointLight? = nil
local _atticPrompt: ProximityPrompt? = nil
local _atticCooldownUntil = 0
local _furnaceOutWarned = false
local _furnaceWasExtinguished = false
local _radioInterceptDone = false
local _radioInterceptActive = false
local _radioBrokenEpoch = 0
local _windowWarnSpokenFor: { [number]: boolean } = {}
local _furnaceLowWarned = false
local _furnaceRef: Instance? = nil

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

local function isPositionInsideCabin(worldPos: Vector3): boolean
	if #_indoorZones == 0 then
		return true
	end
	for _, zone in ipairs(_indoorZones) do
		if isPointInsidePart(zone, worldPos) then
			return true
		end
	end
	return false
end

local function isNearWindowInside(worldPos: Vector3): boolean
	for _, win in ipairs(_windows) do
		if win.Active then
			local inPos = win.InsidePoint.Position
			local outPos = win.OutsidePoint.Position
			local inward = Vector3.new(inPos.X - outPos.X, 0, inPos.Z - outPos.Z)
			local flat = Vector3.new(worldPos.X - inPos.X, 0, worldPos.Z - inPos.Z)
			if math.abs(worldPos.Y - inPos.Y) <= 8.0 and flat.Magnitude <= 6.5 then
				if inward.Magnitude <= 0.05 or flat:Dot(inward.Unit) >= -0.75 then
					return true
				end
			end
		end
	end
	return false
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
	local rootPos = root.Position
	return isPositionInsideCabin(rootPos) or isNearWindowInside(rootPos)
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
		if p.Parent == Players and _deadPlayers[p] ~= true then
			table.insert(alive, p)
		end
	end
	return alive
end

local function buildStatePayload(extra: { [string]: any }?): { [string]: any }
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

	local aliveIds: { number } = {}
	for _, p in ipairs(getAliveParticipants()) do
		table.insert(aliveIds, p.UserId)
	end

	local timerSlow = (not _radioOnline) or (_furnaceHeat <= 0)
	local payload: { [string]: any } = {
		Active = _active,
		RemainingSeconds = math.max(0, math.ceil(_remainingSeconds)),
		DurationSeconds = CABIN_CFG.DurationSeconds,
		FurnaceHeat = math.floor(_furnaceHeat + 0.5),
		IndoorWoodLeft = _indoorWoodLeft,
		Breached = _breached,
		TargetWindow = _targetWindowIndex,
		RadioOnline = _radioOnline,
		TimerSlowed = timerSlow,
		FurnaceOut = _furnaceHeat <= 0,
		Windows = winSummary,
		AliveUserIds = aliveIds,
	}
	if extra ~= nil then
		for k, v in pairs(extra) do
			payload[k] = v
		end
	end
	return payload
end

local function sendPlayerNotice(player: Player, notice: string)
	if player.Parent == nil then
		return
	end
	local evt = RemoteNames.GetEvent(RemoteNames.Events.CabinStateChanged)
	if evt == nil then
		return
	end
	local perPlayer = buildStatePayload({ Notice = notice })
	perPlayer.IsDead = _deadPlayers[player] == true
	perPlayer.CarryingWood = _carryingWood[player] == true
	perPlayer.CarryingDryWood = _carryingDryWood[player] == true
	for k, v in pairs(CabinCatHazard.GetStateForPlayer(player)) do
		perPlayer[k] = v
	end
	evt:FireClient(player, perPlayer)
end

local function broadcastState(extra: { [string]: any }?)
	local evt = RemoteNames.GetEvent(RemoteNames.Events.CabinStateChanged)
	if evt == nil then
		return
	end

	local payload = buildStatePayload(extra)

	for _, player in ipairs(_participants) do
		if player.Parent ~= nil then
			local perPlayer = table.clone(payload)
			perPlayer.IsDead = _deadPlayers[player] == true
			perPlayer.CarryingWood = _carryingWood[player] == true
			perPlayer.CarryingDryWood = _carryingDryWood[player] == true
			for k, v in pairs(CabinCatHazard.GetStateForPlayer(player)) do
				perPlayer[k] = v
			end
			evt:FireClient(player, perPlayer)
		end
	end
end

local function updateFurnaceVisuals(furnace: Instance?, heat: number)
	if furnace == nil then
		return
	end
	local stateMode = if heat <= 0
		then "Out"
		elseif heat <= CABIN_CFG.ColdHeatThreshold then "Low"
		else "Warm"

	for _, desc in ipairs(furnace:GetDescendants()) do
		if desc:IsA("BasePart") and desc.Name == "FireboxEmbers" then
			if stateMode == "Out" then
				desc.Color = Color3.fromRGB(48, 44, 48)
				desc.Material = Enum.Material.Slate
			elseif stateMode == "Low" then
				desc.Color = Color3.fromRGB(175, 52, 18)
				desc.Material = Enum.Material.Neon
			else
				desc.Color = Color3.fromRGB(255, 118, 35)
				desc.Material = Enum.Material.Neon
			end
		elseif desc:IsA("PointLight") then
			if stateMode == "Out" then
				desc.Brightness = 0.15
				desc.Range = 18
				desc.Color = Color3.fromRGB(130, 75, 50)
			elseif stateMode == "Low" then
				desc.Brightness = 0.75
				desc.Range = 30
				desc.Color = Color3.fromRGB(235, 105, 40)
			else
				desc.Brightness = 2.3
				desc.Range = 46
				desc.Color = Color3.fromRGB(255, 145, 65)
			end
		end
	end
end

local function updateRadioVisuals(online: boolean)
	local glow = _radioDialGlow
	if glow ~= nil then
		if online then
			glow.Color = Color3.fromRGB(90, 210, 125)
		else
			local blink = math.floor(RoundClock.Now() * 2.5) % 2 == 0
			glow.Color = if blink then Color3.fromRGB(245, 55, 45) else Color3.fromRGB(240, 175, 45)
		end
	end
	local light = _radioBeaconLight
	if light ~= nil then
		if online then
			light.Color = Color3.fromRGB(115, 220, 145)
			light.Brightness = 0.8
			light.Range = 14
		else
			local blink = math.floor(RoundClock.Now() * 2.5) % 2 == 0
			light.Color = Color3.fromRGB(255, 60, 45)
			light.Brightness = if blink then 3.2 else 0.8
			light.Range = 36
		end
	end
	if _radioPrompt ~= nil then
		_radioPrompt.Enabled = not online
	end
end

local function setCarryingWood(player: Player, carrying: boolean, isDry: boolean?)
	_carryingWood[player] = carrying
	_carryingDryWood[player] = carrying and (isDry == true)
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
			log.Color = if isDry == true
				then Color3.fromRGB(172, 118, 62)
				else Color3.fromRGB(124, 82, 48)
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
	if _roundTrove then
		_roundTrove:Add(falling)
	end
	falling.AssemblyLinearVelocity = outDir * 8
		+ Vector3.new(math.random(-3, 3), 4, math.random(-3, 3))
	falling.AssemblyAngularVelocity =
		Vector3.new(math.random(-6, 6), math.random(-6, 6), math.random(-6, 6))
	RoundLifecycle.Delay(2.5, function()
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
	local outVec = win.OutsidePoint.Position - win.Frame.Position
	local flatOut = Vector3.new(outVec.X, 0, outVec.Z)
	if flatOut.Magnitude > 0.05 and baseCf.LookVector:Dot(flatOut.Unit) < 0 then
		baseCf = baseCf * CFrame.Angles(0, math.pi, 0)
	end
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

	-- 4 горизонтальные доски внутри проёма + 2 диагональные крест-накрест снаружи (отваливаются наружу)
	local plankSpecs = {
		{ x = 0, y = -2.15, z = 0.05, len = spanWidth + 0.35, h = 1.05, rotDeg = -1.5 },
		{ x = 0, y = -0.72, z = -0.05, len = spanWidth + 0.4, h = 1.05, rotDeg = 2.0 },
		{ x = 0, y = 0.72, z = 0.05, len = spanWidth + 0.35, h = 1.05, rotDeg = -2.0 },
		{ x = 0, y = 2.15, z = -0.05, len = spanWidth + 0.4, h = 1.05, rotDeg = 1.5 },
		{ x = 0, y = 0, z = -0.32, len = spanWidth * 1.12, h = 1.05, rotDeg = 38 },
		{ x = 0, y = 0, z = -0.58, len = spanWidth * 1.12, h = 1.05, rotDeg = -38 },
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

local function assignTargetWindow(win: WindowState, _announceSwitch: boolean?)
	_targetWindowIndex = win.Index
	_strikesDoneOnWindow = 0
	_strikesLeftOnWindow =
		math.random(CABIN_CFG.WindowMinStrikesPerVisit, CABIN_CFG.WindowMaxStrikesPerVisit)
	_targetAssignedAt = RoundClock.Now()
	_breachAt = 0
	CabinMonsterService.SetScriptedMoveGoal(win.OutsidePoint.Position, win.Frame.Position)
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

local function syncActiveWindowsToPlayerCount(): boolean
	if not _active then
		return false
	end
	local desired = CABIN_CFG.WindowsByPlayerCount[math.clamp(#_participants, 1, 4)] or 3
	local quota = math.min(desired, #_windows)
	local activeWindows: { WindowState } = {}
	for _, w in ipairs(_windows) do
		if w.Active then
			table.insert(activeWindows, w)
		end
	end
	if quota >= #activeWindows then
		return false
	end
	-- Оставляем окно-цель монстра и самые заколоченные окна, остальные отключаем
	table.sort(activeWindows, function(a, b)
		local aTarget = a.Index == _targetWindowIndex
		local bTarget = b.Index == _targetWindowIndex
		if aTarget ~= bTarget then
			return aTarget
		end
		if a.BoardsCount ~= b.BoardsCount then
			return a.BoardsCount > b.BoardsCount
		end
		return a.Index < b.Index
	end)
	for i = quota + 1, #activeWindows do
		local w = activeWindows[i]
		w.Active = false
		w.BoardsCount = 0
		refreshWindowBoardVisuals(w)
		if w.RepairPrompt ~= nil then
			w.RepairPrompt.Enabled = false
		end
	end
	return true
end

local function getNearestAliveParticipant(fromPos: Vector3): Player?
	local best: Player? = nil
	local bestDist = math.huge
	for _, p in ipairs(_participants) do
		if p.Parent ~= nil and _deadPlayers[p] ~= true and not ReviveService.IsDowned(p) then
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

local function allParticipantsDead(): boolean
	if #_participants == 0 then
		return false
	end
	for _, p in ipairs(_participants) do
		if p.Parent == Players and _deadPlayers[p] ~= true and not ReviveService.IsDowned(p) then
			return false
		end
	end
	return true
end

local finishRound: (success: boolean, reason: string, skipTeleport: boolean?) -> ()

local function parkDeadCabinCharacter(player: Player, char: Model)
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
		char:PivotTo(CFrame.new(0, 140, 0))
	end
end

local function killCabinPlayer(player: Player, deferParkSeconds: number?)
	if not _active or not isParticipant(player) or _deadPlayers[player] == true then
		return
	end
	_deadPlayers[player] = true
	player:SetAttribute("IsDowned", false)
	player:SetAttribute("CabinDead", true)
	player:SetAttribute("CabinColdActive", false)
	setCarryingWood(player, false)
	DialogueService.TriggerPlayerDowned(player)

	local victimChar = player.Character
	local parkDelay = deferParkSeconds or 1.45
	if victimChar ~= nil and _roundTrove ~= nil then
		local scope = _roundTrove
		scope:Add(RoundClock.Delay(parkDelay, function()
			if _active and scope == _roundTrove then
				parkDeadCabinCharacter(player, victimChar)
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
				finishRound(false, "Все участники погибли в доме!")
			end
		end))
	end
end

finishRound = function(success: boolean, reason: string, skipTeleport: boolean?)
	if not _active then
		return
	end
	_active = false
	RoundLifecycle.Finish("Cabin")
	local enteringFinale = RoundLifecycle.IsClosed()

	CabinMonsterService.Deactivate()

	local timeTokens = math.floor(_elapsedSeconds / CABIN_CFG.LossSecondsPerToken)
	local actionTokens =
		math.min(_actionsDone * CABIN_CFG.LossTokensPerAction, CABIN_CFG.LossActionBonusCap)
	local lossTotal = CABIN_CFG.LossBaseTokens + timeTokens + actionTokens

	local hubSpawns: { BasePart } = {}
	local spawnsFolder = Workspace:FindFirstChild("Spawns")
	if spawnsFolder ~= nil then
		for _, child in ipairs(spawnsFolder:GetChildren()) do
			if child:IsA("SpawnLocation") and child.Enabled then
				table.insert(hubSpawns, child)
			end
		end
	end
	local fallbackReturnPos = Vector3.new(0, 9.5, 0)

	if success then
		GameStateService.MarkStageCompleted(2)
	end

	for idx, player in ipairs(_participants) do
		if player.Parent ~= nil then
			setCarryingWood(player, false)
			_deadPlayers[player] = nil
			player:SetAttribute("CabinDead", false)
			player:SetAttribute("CabinColdActive", false)
			player:SetAttribute("CabinColdRateMultiplier", 1)
			player:SetAttribute("InCabinMinigame", false)
			local char = player.Character
			if char ~= nil then
				local root = char:FindFirstChild("HumanoidRootPart")
				local hum = char:FindFirstChildOfClass("Humanoid")
				if root ~= nil and root:IsA("BasePart") then
					root.Anchored = false
					root.AssemblyLinearVelocity = Vector3.zero
					root.AssemblyAngularVelocity = Vector3.zero
				end
				if hum ~= nil then
					hum.WalkSpeed = 16
					hum.JumpPower = 50
					hum.JumpHeight = 7.2
					hum.Health = hum.MaxHealth
				end
			end
			if success then
				EconomyService.AddTokens(player, CABIN_CFG.RewardTokens)
			else
				EconomyService.AddTokens(player, lossTotal)
			end
			if skipTeleport ~= true and char ~= nil then
				if #hubSpawns > 0 then
					local sp = hubSpawns[((idx - 1) % #hubSpawns) + 1]
					char:PivotTo(sp.CFrame + Vector3.new(0, 3, 0))
				else
					char:PivotTo(CFrame.new(fallbackReturnPos + Vector3.new((idx - 2) * 3, 0, 0)))
				end
			end
		end
	end

	updateFurnaceVisuals(_furnaceRef, 100)
	updateRadioVisuals(true)

	local finalMsg = if success
		then string.format("%s (+%d тал.)", reason, CABIN_CFG.RewardTokens)
		else string.format("%s (+%d тал. за стойкость)", reason, lossTotal)

	local finishedParticipants = table.clone(_participants)
	broadcastState({
		Active = false,
		Result = if enteringFinale then "Aborted" elseif success then "Victory" else "Defeat",
		Notice = if enteringFinale then nil else finalMsg,
	})
	if success then
		DialogueService.TriggerVictoryQuip("Cabin", finishedParticipants)
	elseif not enteringFinale then
		DialogueService.TriggerDefeatTaunt("Cabin", finishedParticipants)
	end

	table.clear(_participants)
	table.clear(_deadPlayers)
	table.clear(_carryingWood)
	table.clear(_carryingDryWood)
	table.clear(_carryProps)
	table.clear(_windows)
	_indoorWoodPrompt = nil
	_radioPrompt = nil
	_radioDialGlow = nil
	_radioBeaconLight = nil
	_atticPrompt = nil
	_furnaceRef = nil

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
		if not allParticipantsDead() then
			return false, "Миниигра в доме уже идёт"
		end
		finishRound(
			false,
			"Все игроки упали! Оборона дома провалена",
			true
		)
	end
	if
		initiator ~= nil
		and GameStateService.GetCurrentAct() < 2
		and not InventoryService.HasItem(initiator, "BoilerPass")
	then
		return false, "Нужен пропуск в Котельную (купи в Киоске)"
	end

	local okArena, errMsg, spawns, arena = collectArenaGeometry()
	if not okArena or arena == nil then
		return false, errMsg
	end

	local playersList = ElevatorService.Descend("Cabin", spawns, initiator)
	if #playersList == 0 then
		return false, "Спуск отменён"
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
	if Workspace:GetAttribute("CircuitOnline") then
		_furnaceHeat = math.min(100, _furnaceHeat + MinigameConfig.FuseBox.HeatBonus)
	end
	_furnaceOutWarned = false
	_furnaceLowWarned = false
	_indoorWoodLeft = CABIN_CFG.BaseIndoorWood + #playersList
	_actionsDone = 0
	_breached = false
	_targetWindowIndex = 0
	_strikesLeftOnWindow = 0
	_strikesDoneOnWindow = 0
	_targetAssignedAt = RoundClock.Now()
	_prevMonsterState = "Patrol"
	_breachAt = 0
	_nextStrikeAt = RoundClock.Now() + 5.0
	_nextBreachChaseAt = 0
	_radioOnline = true
	_radioFailuresCount = 0
	_nextRadioFailureAt = CABIN_CFG.RadioFirstFailureElapsed
	_radioPrompt = nil
	_radioDialGlow = nil
	_radioBeaconLight = nil
	_atticPrompt = nil
	_atticCooldownUntil = 0
	_furnaceOutWarned = false
	_furnaceWasExtinguished = false
	_radioInterceptDone = false
	_radioInterceptActive = false
	_radioBrokenEpoch += 1
	table.clear(_windowWarnSpokenFor)
	table.clear(_deadPlayers)
	table.clear(_carryingWood)
	table.clear(_carryingDryWood)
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
					if RoundClock.IsPaused() then
						return
					end
					if
						not _active
						or not isParticipant(player)
						or _deadPlayers[player] == true
						or ReviveService.IsDowned(player)
					then
						return
					end
					if _carryingWood[player] ~= true then
						sendPlayerNotice(
							player,
							"Возьми полено, чтобы забить окно!"
						)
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
	CabinCatHazard.Start(
		_roundTrove,
		propsFolder,
		_participants,
		sendPlayerNotice,
		function(msg: string)
			broadcastState({ Notice = msg })
		end,
		function(victim: Player)
			if not _active or not isParticipant(victim) or _deadPlayers[victim] == true then
				return
			end
			local evt = RemoteNames.GetEvent(RemoteNames.Events.CabinStateChanged)
			if evt ~= nil and victim.Parent ~= nil then
				evt:FireClient(victim, {
					Active = _active,
					FriendScare = true,
					Notice = "IMAGE_FRIEND добрался до тебя!",
				})
			end
			local combatEvt = RemoteNames.GetEvent(RemoteNames.Events.MonsterCombatEvent)
			if combatEvt ~= nil and victim.Parent ~= nil then
				combatEvt:FireClient(victim, {
					Kind = "FinisherImpact",
					TargetUserId = victim.UserId,
					Instakill = true,
					ShowDeathScreen = true,
				})
			end
			killCabinPlayer(victim, 1.25)
		end
	)
	local interactables = arena:FindFirstChild("Interactables") :: Instance
	local furnace = interactables:FindFirstChild("Furnace")
	_furnaceRef = furnace
	updateFurnaceVisuals(furnace, _furnaceHeat)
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
			if RoundClock.IsPaused() then
				return
			end
			if
				not _active
				or not isParticipant(player)
				or _deadPlayers[player] == true
				or ReviveService.IsDowned(player)
			then
				return
			end
			if _carryingWood[player] ~= true then
				sendPlayerNotice(player, "Возьми полено из поленницы!")
				return
			end
			local isDry = _carryingDryWood[player] == true
			local woodGainAttr = Workspace:GetAttribute("Bal_S2_WoodGain")
			local normalWoodGain = if typeof(woodGainAttr) == "number"
				then woodGainAttr
				else CABIN_CFG.WoodHeatGain
			local heatGain = if isDry then CABIN_CFG.DryWoodHeatGain else normalWoodGain
			setCarryingWood(player, false)
			_furnaceHeat = math.min(100, _furnaceHeat + heatGain)
			if _furnaceHeat > 0 then
				if _furnaceWasExtinguished then
					_furnaceWasExtinguished = false
					DialogueService.PlayVoice("F_HO07", {
						Targets = _participants,
						Priority = DialogueService.Priority.Hint,
						CooldownKey = "Cabin_Relight",
						CooldownSec = 35,
						Portrait = "KioskHappy",
					})
				end
				_furnaceOutWarned = false
			end
			updateFurnaceVisuals(_furnaceRef, _furnaceHeat)
			_actionsDone += 1
			broadcastState({
				Notice = string.format(
					"%s подкинул %s! Тепло: %d%%",
					player.DisplayName,
					if isDry then "сухие дрова с чердака" else "дров",
					math.floor(_furnaceHeat + 0.5)
				),
			})
		end)
	end

	-- Подключаем 2-й этаж: Радиокомната (аварийная рация) и Чердак (сухие дрова)
	local radioArchive = arena:FindFirstChild("F2_RadioArchive", true)
	if radioArchive ~= nil then
		local radioConsole = radioArchive:FindFirstChild("RadioConsole", true)
		local dialGlow = radioArchive:FindFirstChild("RadioDialGlow", true)
		if dialGlow ~= nil and dialGlow:IsA("BasePart") then
			_radioDialGlow = dialGlow
			local bLight = Instance.new("PointLight")
			bLight.Name = "CabinRadioBeaconLight"
			bLight.Shadows = false
			bLight.Parent = dialGlow
			_roundTrove:Add(bLight)
			_radioBeaconLight = bLight
		end
		if radioConsole ~= nil then
			local rPrompt = Instance.new("ProximityPrompt")
			rPrompt.Name = "CabinRadioPrompt"
			rPrompt.ActionText = "Настроить рацию"
			rPrompt.ObjectText = "Рация (2 этаж)"
			rPrompt.HoldDuration = CABIN_CFG.RadioFixHoldSeconds
			rPrompt.MaxActivationDistance = 10
			rPrompt.ClickablePrompt = true
			rPrompt.RequiresLineOfSight = false
			rPrompt.Enabled = false
			rPrompt.Parent = radioConsole
			_roundTrove:Add(rPrompt)
			_radioPrompt = rPrompt

			_roundTrove:Connect(rPrompt.Triggered, function(player: Player)
				if RoundClock.IsPaused() then
					return
				end
				if
					not _active
					or _radioOnline
					or not isParticipant(player)
					or _deadPlayers[player] == true
					or ReviveService.IsDowned(player)
				then
					return
				end
				_radioOnline = true
				_radioBrokenEpoch += 1
				_actionsDone += 2
				_nextRadioFailureAt = _elapsedSeconds + CABIN_CFG.RadioNextFailureDelay
				updateRadioVisuals(true)
				broadcastState(nil)
				DialogueService.PlayVoice("F_HO06", {
					Targets = _participants,
					Priority = DialogueService.Priority.Story,
					Portrait = "KioskSmug",
				})
				-- One-shot story intercept F_HO12 -> F_HO08 during a calm pause after first repair.
				if not _radioInterceptDone and _roundTrove ~= nil then
					_radioInterceptDone = true
					local scope = _roundTrove
					scope:Add(task.spawn(function()
						RoundClock.Wait(4.6)
						local deadline = os.clock() + 25
						while _active and scope == _roundTrove and os.clock() < deadline do
							if
								not _breached
								and CabinMonsterService.GetState() ~= "Chase"
								and not DialogueService.IsStoryOrAlertBusy()
							then
								break
							end
							RoundClock.Wait(0.5)
						end
						if not _active or scope ~= _roundTrove or _breached then
							return
						end
						_radioInterceptActive = true
						DialogueService.PlayVoice("F_HO12", {
							Targets = _participants,
							Priority = DialogueService.Priority.Story,
							SpeakerOverride = "РАЦИЯ · ПОМЕХИ",
							Portrait = "KioskGlitch",
							CutStaticAtEnd = true,
						})
						-- Pause-aware wait so F_HO12 (4.77s) always finishes and triggers cut static.
						local startedAt = RoundClock.Now()
						while RoundClock.Now() - startedAt < 5.6 do
							RoundClock.Wait(0.25)
							local av = DialogueService.GetActiveVoiceInfo()
							if
								not _active
								or scope ~= _roundTrove
								or _breached
								or (av ~= nil and av.Id ~= "F_HO12")
							then
								_radioInterceptActive = false
								return
							end
						end
						_radioInterceptActive = false
						DialogueService.PlayVoice("F_HO08", {
							Targets = _participants,
							Priority = DialogueService.Priority.Story,
							Portrait = "KioskAnnoyed",
						})
					end))
				end
			end)
		end
		updateRadioVisuals(true)
	end

	local atticPile = interactables:FindFirstChild("AtticWoodPile")
	local atticRoom = arena:FindFirstChild("F2_AtticRoom", true)
	local storageTrunk = if atticRoom ~= nil
		then atticRoom:FindFirstChild("StorageTrunk", true)
		else nil
	local atticSource = atticPile or storageTrunk
	if atticSource ~= nil then
		local aTarget: Instance = if atticSource:IsA("Model")
			then (
				atticSource.PrimaryPart
				or atticSource:FindFirstChildWhichIsA("BasePart")
				or atticSource
			)
			else atticSource
		local aPrompt = Instance.new("ProximityPrompt")
		aPrompt.Name = "CabinAtticWoodPrompt"
		aPrompt.ActionText = "Взять сухое полено (+40% тепла)"
		aPrompt.ObjectText = "Поленница (2 этаж)"
		aPrompt.HoldDuration = CABIN_CFG.AtticWoodHoldSeconds
		aPrompt.MaxActivationDistance = 11
		aPrompt.ClickablePrompt = true
		aPrompt.RequiresLineOfSight = false
		aPrompt.Parent = aTarget
		_roundTrove:Add(aPrompt)
		_atticPrompt = aPrompt

		_roundTrove:Connect(aPrompt.Triggered, function(player: Player)
			if RoundClock.IsPaused() then
				return
			end
			if
				not _active
				or not isParticipant(player)
				or _deadPlayers[player] == true
				or ReviveService.IsDowned(player)
			then
				return
			end
			if _carryingWood[player] == true then
				sendPlayerNotice(player, "Ты уже несёшь полено!")
				return
			end
			if RoundClock.Now() < _atticCooldownUntil then
				return
			end
			_atticCooldownUntil = RoundClock.Now() + CABIN_CFG.AtticWoodCooldownSeconds
			aPrompt.Enabled = false
			setCarryingWood(player, true, true)
			broadcastState({
				Notice = string.format(
					"%s взял сухие дрова с чердака!",
					player.DisplayName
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
			if RoundClock.IsPaused() then
				return
			end
			if
				not _active
				or not isParticipant(player)
				or _deadPlayers[player] == true
				or ReviveService.IsDowned(player)
			then
				return
			end
			if _carryingWood[player] == true then
				sendPlayerNotice(player, "Ты уже несёшь полено!")
				return
			end
			if _indoorWoodLeft <= 0 then
				sendPlayerNotice(
					player,
					"Запас пуст — бери дрова во дворе или на 2-м этаже!"
				)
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
				if RoundClock.IsPaused() then
					return
				end
				if
					not _active
					or not isParticipant(player)
					or _deadPlayers[player] == true
					or ReviveService.IsDowned(player)
				then
					return
				end
				if _carryingWood[player] == true then
					sendPlayerNotice(player, "Ты уже несёшь полено!")
					return
				end
				if RoundClock.Now() < cooldownUntil then
					return
				end
				cooldownUntil = RoundClock.Now() + 3.5
				sPrompt.Enabled = false
				RoundLifecycle.Delay(3.5, function()
					if _active and sPrompt.Parent ~= nil then
						sPrompt.Enabled = true
					end
				end)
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
		player:SetAttribute("CabinDead", false)
		player:SetAttribute("CabinColdActive", false)
		player:SetAttribute("CabinColdRateMultiplier", 1)
		player:SetAttribute("InCabinMinigame", true)
		setCarryingWood(player, false)
		if #spawns > 0 and player.Character ~= nil then
			local sp = spawns[((idx - 1) % #spawns) + 1]
			player.Character:PivotTo(sp.CFrame + Vector3.new(0, 3, 0))
		end
	end

	-- Запускаем отдельный ИИ второго монстра на дворе дома
	CabinMonsterService.Activate(_yardWaypoints, function(player: Player): boolean
		if not isParticipant(player) or _deadPlayers[player] == true then
			return false
		end
		if _breached then
			return true
		end
		return not isPlayerInsideCabin(player)
	end, killCabinPlayer)

	local firstWin = pickSmartTargetWindow(nil, CabinMonsterService.GetPosition())
	if firstWin ~= nil then
		assignTargetWindow(firstWin, false)
	end

	_roundTrove:Connect(CabinMonsterService.Stunned, function()
		if not _active then
			return
		end
		_breached = false
		_breachAt = 0
		CabinMonsterService.SetAllowDoors(false)
		CabinMonsterService.SetWaypoints(_yardWaypoints)
		CabinMonsterService.SetScriptedMoveGoal(nil, nil)
		broadcastState(nil)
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
	_roundTrove:Add(task.spawn(function()
		while _active do
			RoundClock.Wait(tickStep)
			if not _active then
				break
			end
			if Workspace:GetAttribute("Paused") == true then
				continue
			end

			local heatDelta = Workspace:GetAttribute("Pult_HeatDelta")
			if typeof(heatDelta) == "number" and heatDelta ~= 0 then
				Workspace:SetAttribute("Pult_HeatDelta", 0)
				_furnaceHeat = math.clamp(_furnaceHeat + heatDelta, 0, 100)
			end
			local timerDelta = Workspace:GetAttribute("Pult_CabinTimerDelta")
			if typeof(timerDelta) == "number" and timerDelta ~= 0 then
				Workspace:SetAttribute("Pult_CabinTimerDelta", 0)
				_remainingSeconds = math.max(1, _remainingSeconds - timerDelta)
			end

			local pressure = Workspace:GetAttribute("Bal_Pressure")
			local pMult = if typeof(pressure) == "number" then pressure else 1.0
			local decayAttr = Workspace:GetAttribute("Bal_S2_HeatDecay")
			local dMult = if typeof(decayAttr) == "number" then decayAttr else 1.0

			_elapsedSeconds += tickStep
			local heatDecayPerPlayer = CABIN_CFG.BaseHeatDecayPerSec
				+ CABIN_CFG.ExtraHeatDecayPerPlayer * math.max(0, #_participants - 1)
			_furnaceHeat = math.max(0, _furnaceHeat - heatDecayPerPlayer * pMult * dMult * tickStep)
			updateFurnaceVisuals(_furnaceRef, _furnaceHeat)

			local furnaceOut = _furnaceHeat <= 0
			if _furnaceHeat > 45 then
				_furnaceLowWarned = false
			elseif not furnaceOut and _furnaceHeat <= 30 and not _furnaceLowWarned then
				_furnaceLowWarned = true
				DialogueService.TriggerHint("Cabin_Furnace", _participants, 40)
			end
			if furnaceOut and not _furnaceOutWarned then
				_furnaceOutWarned = true
				_furnaceWasExtinguished = true
				broadcastState({
					Notice = "ПЕЧЬ ПОГАСЛА! Началось обморожение, а рассвет задерживается!",
				})
				DialogueService.TriggerHint("Cabin_Furnace", _participants, 40)
			end

			-- Периодический сбой рации на 2-м этаже без всплывающей надписи на экране
			if
				_radioPrompt ~= nil
				and _radioOnline
				and _radioFailuresCount < CABIN_CFG.RadioMaxFailuresPerRound
				and _elapsedSeconds >= _nextRadioFailureAt
				and _remainingSeconds > 15
			then
				_radioOnline = false
				_radioFailuresCount += 1
				_radioBrokenEpoch += 1
				local myEpoch = _radioBrokenEpoch
				broadcastState(nil)
				if _radioFailuresCount == 1 then
					-- Play F_QA04 once on first break; do NOT overlap with HINT_HO_RADIO.
					DialogueService.PlayVoice("F_QA04", {
						Targets = _participants,
						Priority = DialogueService.Priority.Danger,
						Portrait = "KioskGlitch",
					})
					if _roundTrove ~= nil then
						_roundTrove:Add(task.delay(16.0, function()
							if _active and not _radioOnline and _radioBrokenEpoch == myEpoch then
								DialogueService.TriggerHint("Cabin_Radio", _participants, 40)
							end
						end))
					end
				else
					DialogueService.TriggerHint("Cabin_Radio", _participants, 35)
				end
			end
			if _radioPrompt ~= nil then
				updateRadioVisuals(_radioOnline)
			end
			if
				_atticPrompt ~= nil
				and not _atticPrompt.Enabled
				and RoundClock.Now() >= _atticCooldownUntil
			then
				_atticPrompt.Enabled = true
			end

			local timerScale = 1.0
			if not _radioOnline then
				timerScale = math.min(timerScale, CABIN_CFG.RadioOfflineTimerScale)
			end
			if furnaceOut then
				timerScale = math.min(timerScale, CABIN_CFG.FurnaceOutTimerScale)
			end
			_remainingSeconds -= tickStep * timerScale

			local coldRateMult = if furnaceOut then CABIN_CFG.FurnaceOutColdRateMult else 1
			for _, player in ipairs(_participants) do
				if player.Parent ~= nil then
					if _carryingWood[player] == true and ReviveService.IsDowned(player) then
						setCarryingWood(player, false)
					end
					local freezing = (not isPlayerInsideCabin(player))
						or (_furnaceHeat <= CABIN_CFG.ColdHeatThreshold)
					player:SetAttribute("CabinColdActive", freezing)
					player:SetAttribute("CabinColdRateMultiplier", coldRateMult)
				end
			end

			if allParticipantsDead() then
				break
			end

			if
				_remainingSeconds <= 0
				and not ReviveService.IsAllDownedPending()
				and getNearestAliveParticipant(Vector3.zero) ~= nil
			then
				finishRound(
					true,
					"Дом устоял до рассвета! Печь согрела станцию"
				)
				break
			end

			local now = RoundClock.Now()
			local mState = CabinMonsterService.GetState()
			local mPos = CabinMonsterService.GetPosition()

			if mState ~= "Stunned" and not CabinMonsterService.IsDriven() then
				if _breached then
					-- Если монстр выбежал во двор, а все окна успели заколотить — сбрасываем пролом
					if mPos ~= nil and not isPositionInsideCabin(mPos) then
						local anyOpenWindow = false
						for _, w in ipairs(_windows) do
							if w.Active and w.BoardsCount <= 0 then
								anyOpenWindow = true
								break
							end
						end
						if not anyOpenWindow then
							_breached = false
							_breachAt = 0
							CabinMonsterService.SetAllowDoors(false)
							CabinMonsterService.SetWaypoints(_yardWaypoints)
							local nextWin = pickSmartTargetWindow(nil, mPos)
							if nextWin ~= nil then
								assignTargetWindow(nextWin, false)
							end
						end
					end
				end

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
					-- Если монстр вернулся в Patrol после погони во дворе или стана — добиваем начатое окно или выбираем ближайшее слабое
					if
						mState == "Patrol"
						and (_prevMonsterState == "Chase" or _prevMonsterState == "Stunned")
					then
						local curTarget = getWindowByIndex(_targetWindowIndex)
						if
							curTarget == nil
							or not curTarget.Active
							or curTarget.BoardsCount >= CABIN_CFG.MaxWindowBoards
						then
							local nextWin = pickSmartTargetWindow(nil, mPos)
							if nextWin ~= nil then
								assignTargetWindow(nextWin, false)
							end
						else
							CabinMonsterService.SetScriptedMoveGoal(
								curTarget.OutsidePoint.Position,
								curTarget.Frame.Position
							)
							_targetAssignedAt = now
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

						if
							mState == "Chase"
							and distToWindow <= CabinMonsterService.WindowReach(6.5)
							and CabinMonsterService.HasBlockedChase()
						then
							-- Монстр упёрся в окно/стену в погоне: возвращаем Patrol,
							-- чтобы в этом же тике сработала ветка удара/краула по окну.
							CabinMonsterService.ReleaseChase()
							mState = CabinMonsterService.GetState()
						end

						if win.BoardsCount <= 0 then
							-- Досок не осталось: идём именно к пробитому окну и потом прорываемся внутрь
							CabinMonsterService.SetScriptedMoveGoal(
								win.OutsidePoint.Position,
								win.Frame.Position
							)
							if
								distToWindow <= CabinMonsterService.WindowReach(8)
								and mState == "Patrol"
							then
								if _breachAt == 0 then
									_breachAt = now + CABIN_CFG.BreachDelaySeconds
									if not _windowWarnSpokenFor[win.Index] then
										_windowWarnSpokenFor[win.Index] = true
										DialogueService.PlayVoice("F_HO04", {
											Targets = _participants,
											Priority = DialogueService.Priority.Danger,
											Portrait = "KioskCreepy",
										})
									end
								elseif now >= _breachAt then
									_breachAt = 0
									_breached = true
									-- Stop F_HO04 immediately on entry and announce F_HO05.
									DialogueService.PlayVoice("F_HO05", {
										Targets = _participants,
										Priority = DialogueService.Priority.Danger,
										Portrait = "KioskCreepy",
										Force = true,
									})
									CabinMonsterService.SetAllowDoors(true)
									CabinMonsterService.SetTeleportYardOnUnstun(true)
									CabinMonsterService.SetScriptedMoveGoal(nil, nil)
									CabinMonsterService.SetWaypoints(_indoorWaypoints)
									broadcastState(nil)
									CabinMonsterService.PlayWindowCrawl(
										win.OutsidePoint.Position,
										win.InsidePoint.Position,
										function()
											if not _active then
												return
											end
											local prey =
												getNearestAliveParticipant(win.InsidePoint.Position)
											if prey ~= nil then
												CabinMonsterService.ForceChase(prey)
											end
										end
									)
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
								and distToWindow > CabinMonsterService.WindowReach(6.5)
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
							elseif
								mState == "Patrol"
								and distToWindow <= CabinMonsterService.WindowReach(6.5)
							then
								if now >= _nextStrikeAt then
									local baseInterval = if _remainingSeconds
												<= CABIN_CFG.PanicRemainingSeconds
											or _furnaceHeat <= 0
										then CABIN_CFG.PanicMonsterStrikeInterval
										else CABIN_CFG.BaseMonsterStrikeInterval
									local atkAttr = Workspace:GetAttribute("Bal_S2_AttackRate")
									local atkMult = if typeof(atkAttr) == "number"
										then atkAttr
										else 1.0
									local pAttr = Workspace:GetAttribute("Bal_Pressure")
									local pScale = if typeof(pAttr) == "number" then pAttr else 1.0
									local interval = baseInterval
										/ math.clamp(atkMult * pScale, 0.4, 2.2)
									_nextStrikeAt = now + interval

									CabinMonsterService.PlayWindowStrike(win.Frame.Position)
									local struck = win
									local scope = _roundTrove
									scope:Add(RoundClock.Delay(10 / 30, function()
										if
											not _active
											or scope ~= _roundTrove
											or CabinMonsterService.GetState() ~= "Patrol"
											or struck.BoardsCount <= 0
											or _targetWindowIndex ~= struck.Index
										then
											return
										end
										local brokenBoard = struck.BoardParts[struck.BoardsCount]
										struck.BoardsCount = math.max(0, struck.BoardsCount - 1)
										if struck.BoardsCount <= 3 then
											DialogueService.TriggerHint(
												"Cabin_Window",
												_participants,
												38
											)
										end
										_strikesDoneOnWindow += 1
										_strikesLeftOnWindow -= 1
										if brokenBoard ~= nil then
											local outDir = (
												struck.OutsidePoint.Position
												- struck.Frame.Position
											)
											outDir = Vector3.new(outDir.X, 0, outDir.Z)
											if outDir.Magnitude > 0.05 then
												outDir = outDir.Unit
											else
												outDir = Vector3.new(0, 0, 1)
											end
											spawnFallingPlank(brokenBoard, outDir)
										end
										refreshWindowBoardVisuals(struck)

										if
											struck.BoardsCount
												>= CABIN_CFG.WindowRelocateHoldBoards
											and _strikesLeftOnWindow <= 0
										then
											local alt = pickSmartTargetWindow(struck.Index, mPos)
											if alt ~= nil and alt.Index ~= struck.Index then
												assignTargetWindow(alt, false)
											end
										end
										broadcastState(nil)
									end))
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

	DialogueService.PlayVoice("F_HO01", {
		Targets = _participants,
		Priority = DialogueService.Priority.Story,
		Portrait = "Kiosk",
		Force = true,
	})

	return true, nil
end

function CabinMinigameService.KillByCold(player: Player)
	if not _active or not isParticipant(player) or _deadPlayers[player] == true then
		return
	end
	local combatEvt = RemoteNames.GetEvent(RemoteNames.Events.MonsterCombatEvent)
	if combatEvt ~= nil and player.Parent ~= nil then
		combatEvt:FireClient(player, {
			Kind = "FinisherImpact",
			TargetUserId = player.UserId,
			Instakill = true,
			ShowDeathScreen = true,
		})
	end
	killCabinPlayer(player, 0.25)
end

function CabinMinigameService.Abort()
	finishRound(false, "Оборона дома прервана")
end

function CabinMinigameService.ForceComplete()
	if _active then
		finishRound(
			true,
			"Оборона дома засчитана начальником смены!"
		)
	end
end

function CabinMinigameService.GetSafePosition(): Vector3
	local arena = getArena()
	local spawns = if arena ~= nil then arena:FindFirstChild("PlayerSpawns") else nil
	if spawns ~= nil then
		for _, c in ipairs(spawns:GetChildren()) do
			if c:IsA("BasePart") then
				return c.Position + Vector3.new(0, 3.2, 0)
			end
		end
	end
	for _, w in ipairs(_windows) do
		if w.Active then
			return w.InsidePoint.Position + Vector3.new(0, 3.2, 0)
		end
	end
	return Vector3.new(32, 10.5, 912)
end

function CabinMinigameService.GetAdminState(): { [string]: any }
	local brokenWins = 0
	local totalWins = 0
	for _, w in ipairs(_windows) do
		if w.Active then
			totalWins += 1
			if w.BoardsCount <= 0 then
				brokenWins += 1
			end
		end
	end
	local deadIds: { number } = {}
	for p, dead in pairs(_deadPlayers) do
		if dead then
			table.insert(deadIds, p.UserId)
		end
	end
	return {
		Active = _active,
		TimeLeft = math.max(0, math.ceil(_remainingSeconds)),
		Duration = CABIN_CFG.DurationSeconds,
		Heat = math.floor(_furnaceHeat + 0.5),
		CatHunger = math.floor(CabinCatHazard.GetHunger() + 0.5),
		CatTransformed = CabinCatHazard.IsTransformed(),
		RadioOnline = _radioOnline,
		BrokenWindows = brokenWins,
		TotalWindows = totalWins,
		Breached = _breached,
		DeadUserIds = deadIds,
		MonsterState = CabinMonsterService.GetState(),
	}
end

function CabinMinigameService.ResurrectPlayer(player: Player): boolean
	if player.Parent ~= Players then
		return false
	end
	local wasDead = _deadPlayers[player] == true or player:GetAttribute("CabinDead") == true
	if not wasDead and not ReviveService.IsDowned(player) then
		return false
	end
	_deadPlayers[player] = nil
	player:SetAttribute("CabinDead", false)
	player:SetAttribute("CabinColdActive", false)
	player:SetAttribute("ColdLevel", 0)
	ReviveService.RevivePlayer(player)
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
			char:PivotTo(CFrame.new(CabinMinigameService.GetSafePosition()))
		end
	end
	broadcastState({
		Notice = player.DisplayName .. " возвращён в смену.",
	})
	return true
end

function CabinMinigameService.RepairRadio(): boolean
	if not _active then
		return false
	end
	if _radioOnline then
		return false
	end
	_radioOnline = true
	_radioBrokenEpoch += 1
	_nextRadioFailureAt = _elapsedSeconds + CABIN_CFG.RadioNextFailureDelay
	if _radioPrompt ~= nil then
		updateRadioVisuals(true)
	end
	broadcastState(nil)
	return true
end

function CabinMinigameService.RepairAllWindows(): number
	if not _active then
		return 0
	end
	local repaired = 0
	for _, win in ipairs(_windows) do
		if win.Active and win.BoardsCount < CABIN_CFG.MaxWindowBoards then
			win.BoardsCount = CABIN_CFG.MaxWindowBoards
			refreshWindowBoardVisuals(win)
			repaired += 1
		end
	end
	if _breached then
		_breached = false
		_breachAt = 0
		CabinMonsterService.SetAllowDoors(false)
		CabinMonsterService.SetWaypoints(_yardWaypoints)
	end
	broadcastState(nil)
	return repaired
end

function CabinMinigameService.CalmCat(): boolean
	if not _active then
		return false
	end
	local ok = CabinCatHazard.Calm()
	broadcastState(nil)
	return ok
end

function CabinMinigameService.DelayNextFailure(seconds: number): boolean
	if not _active then
		return false
	end
	local sec = math.clamp(seconds, 5, 60)
	_nextRadioFailureAt = math.max(_nextRadioFailureAt, _elapsedSeconds) + sec
	_nextStrikeAt = math.max(_nextStrikeAt, RoundClock.Now()) + sec
	broadcastState(nil)
	return true
end

function CabinMinigameService.AdjustTime(deltaSeconds: number): number
	if not _active then
		return 0
	end
	_remainingSeconds = math.clamp(_remainingSeconds + deltaSeconds, 5, CABIN_CFG.DurationSeconds)
	broadcastState(nil)
	return math.ceil(_remainingSeconds)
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
			p.ActionText = "Спуститься"
			p.ObjectText = "02 · Лифт в дом"
			p.HoldDuration = 0
			p.MaxActivationDistance = 10
			p.ClickablePrompt = true
			p.Parent = startBoiler
			prompt = p
		else
			prompt.ActionText = "Спуститься"
			prompt.ObjectText = "02 · Лифт в дом"
			prompt.ClickablePrompt = true
		end
		if prompt ~= nil then
			_serviceTrove:Connect(prompt.Triggered, function(player: Player)
				if RoundClock.IsPaused() then
					return
				end
				if not _active and not ReviveService.IsDowned(player) then
					if not GameStateService.CanUseEntrance(player, "Cabin") then
						return
					end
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
				"Все игроки упали! Оборона дома провалена",
				true
			)
		end
	end)

	_serviceTrove:Connect(Players.PlayerRemoving, function(player: Player)
		if not _active then
			return
		end
		_deadPlayers[player] = nil
		player:SetAttribute("CabinDead", false)
		player:SetAttribute("InCabinMinigame", false)
		player:SetAttribute("CabinColdActive", false)
		player:SetAttribute("CabinColdRateMultiplier", 1)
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
		elseif #getAliveParticipants() == 0 then
			finishRound(false, "Выживших в доме не осталось")
		elseif syncActiveWindowsToPlayerCount() then
			broadcastState(nil)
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
