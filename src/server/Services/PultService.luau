--!strict

local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")
local Workspace = game:GetService("Workspace")

local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local Boss66Config = require(ReplicatedStorage.Shared.Config.Boss66Config)
local PultConfig = require(ReplicatedStorage.Shared.Config.PultConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Trove = require(ReplicatedStorage.Packages.Trove)
local VoiceAtlasConfig = require(ReplicatedStorage.Shared.Config.VoiceAtlasConfig)

local RoundLifecycle = require(script.Parent.Parent.Util.RoundLifecycle)
local RoundClock = require(script.Parent.Parent.Util.RoundClock)
local DialogueService = require(script.Parent.DialogueService)
local FinaleService = require(script.Parent.FinaleService)
local InventoryService = require(script.Parent.InventoryService)
local ItemService = require(script.Parent.ItemService)
local ArchiveMinigameService = require(script.Parent.ArchiveMinigameService)
local ArchiveMonsterService = require(script.Parent.ArchiveMonsterService)
local CabinMinigameService = require(script.Parent.CabinMinigameService)
local EconomyService = require(script.Parent.EconomyService)
local ElevatorService = require(script.Parent.ElevatorService)
local GameStateService = require(script.Parent.GameStateService)
local MonsterService = require(script.Parent.MonsterService)
local NoiseService = require(script.Parent.NoiseService)
local RadioTowerMinigameService = require(script.Parent.RadioTowerMinigameService)
local ReviveService = require(script.Parent.ReviveService)
local WarehouseMinigameService = require(script.Parent.WarehouseMinigameService)

local PultService = {}

local _trove = Trove.new()
local _initialized = false

local _savedRoles: { [number]: PultConfig.StoryRoleId } = {}
local _soundReady: { [number]: boolean } = {}
local _deathsByUser: { [number]: number } = {}
local _nervesByUser: { [number]: number } = {}
local _trollBlockedUntil: { [number]: number } = {}
local _lastActionUse: { [string]: number } = {}
local _stageActionUses: { [string]: number } = {}
local _lastVoiceIdUse: { [string]: number } = {}
local _lastQuipVoiceAt = 0
local _actionLog: { string } = {}
local _balanceUndo: { { Name: string, Value: number } } = {}
local _smoothTokens: { [string]: {} } = {}

local _pressureLevel = 3
local _autoDirector = true
local _smoothBalance = true
local _invisibleHand = true
local _kioskAutoReply = true
local _screamerMode = "Normal"
local _midnightAt = 0
local _clockHost: Player? = nil
local _rehearsalUntil = 0
local _previousPhase: GameTypes.MatchPhase = "Lobby"
local _garageWasOpen = false
local _finaleStarted = false
local _activeStage = 1
local observerId: number? = nil
local focus: BasePart? = nil
local lastSwitch = 0

local _lastDownedAt = 0
local _lastAutoDirCheckAt = 0

local broadcastSnapshotToHosts: () -> ()

local function isHost(player: Player): boolean
	if RunService:IsStudio() then
		return true
	end
	return PultConfig.IsAdminPlayer(player)
end

-- Studio grants everyone panel access, so IsPultAdmin alone cannot identify the observer.
local function followCrew(cycle: boolean)
	local observer = observerId and Players:GetPlayerByUserId(observerId)
	if not observer then
		return
	end
	local stage = Workspace:GetAttribute("ActiveRound")
	local options: { Player } = {}
	if typeof(stage) == "string" then
		for _, p in Players:GetPlayers() do
			local riding = stage == "Elevator" and p:GetAttribute("InElevator") ~= nil
			local working = stage == "Warehouse" and (p:GetAttribute("WarehouseRole") or "") ~= ""
			if
				p ~= observer and (riding or working or p:GetAttribute("In" .. stage .. "Minigame"))
			then
				table.insert(options, p)
			end
		end
	end
	table.sort(options, function(a, b)
		return a.UserId < b.UserId
	end)
	local id = observer:GetAttribute("ObservingUserId")
	local target = options[1]
	for i, p in options do
		if p.UserId == id then
			target = if cycle then options[i % #options + 1] else p
			break
		end
	end
	local root = target and target.Character and target.Character:FindFirstChild("HumanoidRootPart")
	if root ~= focus then
		if focus then
			observer:RemoveReplicationFocus(focus)
			focus = nil
		end
		if root and root:IsA("BasePart") then
			observer:AddReplicationFocus(root)
			focus = root
		end
	end
	observer:SetAttribute("ObservingUserId", if target then target.UserId else nil)
end

local function addLog(text: string)
	local stamp = os.date("%H:%M:%S")
	table.insert(_actionLog, 1, string.format("%s %s", tostring(stamp), text))
	while #_actionLog > 10 do
		table.remove(_actionLog)
	end
end

local function getRoleDisplay(player: Player): string
	local role = player:GetAttribute("StoryRole")
	if typeof(role) == "string" then
		local meta = PultConfig.Roles[role :: PultConfig.StoryRoleId]
		if meta ~= nil then
			return meta.Label
		end
	end
	return player.DisplayName
end

local function assignRole(player: Player, nextRole: PultConfig.StoryRoleId?)
	local prevRole = player:GetAttribute("StoryRole")
	if nextRole ~= nil then
		for _, other in ipairs(Players:GetPlayers()) do
			if other ~= player and other:GetAttribute("StoryRole") == nextRole then
				other:SetAttribute("StoryRole", prevRole)
				if typeof(prevRole) == "string" then
					_savedRoles[other.UserId] = prevRole :: PultConfig.StoryRoleId
				else
					_savedRoles[other.UserId] = nil
				end
			end
		end
		player:SetAttribute("StoryRole", nextRole)
		_savedRoles[player.UserId] = nextRole
	else
		player:SetAttribute("StoryRole", nil)
		_savedRoles[player.UserId] = nil
	end
end

local function setObserverPlayer(target: Player)
	if observerId ~= nil and observerId ~= target.UserId then
		local prev = Players:GetPlayerByUserId(observerId)
		if prev ~= nil and prev.Parent == Players then
			prev:SetAttribute("IsSpectatorHost", false)
			if prev:GetAttribute("StoryRole") == "Host" then
				assignRole(prev, nil)
			end
		end
		focus = nil
	end
	observerId = target.UserId
	target:SetAttribute("IsSpectatorHost", true)
	assignRole(target, "Host")
end

local function autoAssignRoles()
	local taken: { [string]: boolean } = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		local r = plr:GetAttribute("StoryRole")
		if typeof(r) == "string" then
			taken[r] = true
		end
	end
	local allowHost = RunService:IsStudio() and observerId == nil
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr:GetAttribute("StoryRole") == nil then
			if plr:GetAttribute("IsSpectatorHost") then
				continue
			elseif allowHost and isHost(plr) and not taken["Host"] then
				assignRole(plr, "Host")
				taken["Host"] = true
			else
				for _, roleId in ipairs(PultConfig.RoleOrder) do
					if roleId == "Host" and not allowHost then
						continue
					end
					if not taken[roleId] then
						assignRole(plr, roleId)
						taken[roleId] = true
						break
					end
				end
			end
		end
	end
end

local function setBalanceValue(name: string, value: number, smooth: boolean)
	local def = PultConfig.BalanceDefs[name]
	if def == nil then
		return
	end
	local clamped = math.clamp(value, def.Min, def.Max)
	local current = Workspace:GetAttribute("Bal_" .. name)
	local prevVal = if typeof(current) == "number" then current else def.Default
	table.insert(_balanceUndo, { Name = name, Value = prevVal })
	if #_balanceUndo > 15 then
		table.remove(_balanceUndo, 1)
	end

	local token = {}
	_smoothTokens[name] = token
	if not smooth then
		Workspace:SetAttribute("Bal_" .. name, clamped)
		return
	end
	task.spawn(function()
		local steps = 20
		for i = 1, steps do
			if _smoothTokens[name] ~= token then
				return
			end
			local interp = prevVal + (clamped - prevVal) * (i / steps)
			Workspace:SetAttribute("Bal_" .. name, interp)
			task.wait(0.25)
		end
	end)
end

local function setPressureLevel(level: number)
	local clamped = math.clamp(math.floor(level), 1, 5)
	_pressureLevel = clamped
	local info = PultConfig.PressureLevels[clamped]
	Workspace:SetAttribute("PressureLevel", clamped)
	Workspace:SetAttribute("Bal_Pressure", info.Multiplier)
	addLog("Давление: " .. info.Label)
end

-- Keep existing holds (lockers, finishers, archive spectators) intact on resume.
local pausedRoots: { [BasePart]: boolean } = {}

local function freezeActor(actor: Instance, npc: boolean)
	local root = actor:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") and not root.Anchored then
		pausedRoots[root] = npc
		root.Anchored = true
	end
end

local function setPaused(paused: boolean)
	RoundClock.SetPaused(paused)
	if Workspace:GetAttribute("Paused") ~= paused then
		Workspace:SetAttribute("Paused", paused)
	end
	if paused then
		for _, enemy in CollectionService:GetTagged("StationEnemy") do
			freezeActor(enemy, true)
		end
		for _, player in Players:GetPlayers() do
			if player.Character then
				freezeActor(player.Character, false)
			end
		end
	else
		for root, npc in pausedRoots do
			if root:IsDescendantOf(Workspace) then
				root.Anchored = false
				if npc and root:CanSetNetworkOwnership() then
					root:SetNetworkOwner(nil)
				end
			end
		end
		table.clear(pausedRoots)
	end
	addLog(if paused then "ТЕХПЕРЕРЫВ ВКЛ" else "ТЕХПЕРЕРЫВ ВЫКЛ")
end

local function formatVoiceVariables(raw: string, targetPlayer: Player?): string
	local targetName = if targetPlayer ~= nil then getRoleDisplay(targetPlayer) else "смена"
	local deaths = if targetPlayer ~= nil then (_deathsByUser[targetPlayer.UserId] or 0) else 0
	local leaderName = "никто"
	local maxDeaths = -1
	for _, p in ipairs(Players:GetPlayers()) do
		local d = _deathsByUser[p.UserId] or 0
		if d > maxDeaths then
			maxDeaths = d
			leaderName = getRoleDisplay(p)
		end
	end
	local remMin = if _midnightAt > 0
		then math.max(0, math.floor((_midnightAt - os.time()) / 60))
		else 0
	local toMidnight = string.format("%d мин", remMin)

	local out = raw
	out = string.gsub(out, "{имя}", targetName)
	out = string.gsub(out, "{смерти}", tostring(deaths))
	out = string.gsub(out, "{этап}", tostring(_activeStage))
	out = string.gsub(out, "{до_полуночи}", toMidnight)
	out = string.gsub(out, "{лидер}", leaderName)
	return out
end

local function resolveTargets(targetUserId: unknown): ({ Player }?, Player?)
	if typeof(targetUserId) == "number" and targetUserId > 0 then
		local plr = Players:GetPlayerByUserId(targetUserId)
		if plr ~= nil then
			return { plr }, plr
		end
	end
	return nil, nil
end

local function sendKioskVoice(
	text: string,
	emotion: GameTypes.DialoguePortrait,
	targets: { Player }?,
	large: boolean?
)
	local evt = RemoteNames.GetEvent(RemoteNames.Events.DialogueTrigger)
	if evt == nil then
		return
	end
	local payload = {
		Mode = if large == true then "LargeVoice" else "Corner",
		Text = text,
		Portrait = emotion,
		Duration = if large == true then 6.0 else 5.2,
	}
	if targets ~= nil then
		for _, p in ipairs(targets) do
			if p.Parent == Players then
				evt:FireClient(p, payload)
			end
		end
	else
		evt:FireAllClients(payload)
	end
end

local function playSfxForTargets(sfxId: string, targets: { Player }?, volScale: number?)
	local evt = RemoteNames.GetEvent(RemoteNames.Events.PultState)
	if evt == nil then
		return
	end
	local payload = {
		Kind = "PlaySfx",
		SfxId = sfxId,
		VolumeScale = volScale or 0.9,
	}
	if targets ~= nil then
		for _, p in ipairs(targets) do
			if p.Parent == Players then
				evt:FireClient(p, payload)
			end
		end
	else
		evt:FireAllClients(payload)
	end
end

local function bumpNerves(player: Player, delta: number)
	local uid = player.UserId
	local nextVal = math.clamp((_nervesByUser[uid] or 0) + delta, 0, 5)
	_nervesByUser[uid] = nextVal
	if nextVal >= 4 and delta > 0 then
		_trollBlockedUntil[uid] = os.clock() + 60
	end
end

local function detectActiveStage(): number
	if GameStateService.GetCurrentPhase() == "Finale" then
		return 5
	end
	if WarehouseMinigameService.IsActive() then
		return 1
	elseif CabinMinigameService.IsActive() then
		return 2
	elseif ArchiveMinigameService.IsActive() then
		return 3
	elseif RadioTowerMinigameService.IsActive() then
		return 4
	end
	for _, p in ipairs(Players:GetPlayers()) do
		local z = p:GetAttribute("CurrentZone")
		if z == "Zone_Warehouse" then
			return 1
		elseif z == "Zone_Cabin" then
			return 2
		elseif z == "Zone_ArchiveArena" then
			return 3
		elseif z == "Zone_RadioTower" then
			return 4
		end
	end
	if GameStateService.IsArchiveCompleted() then
		return 4
	elseif GameStateService.IsStageCompleted(2) then
		return 3
	elseif GameStateService.IsStageCompleted(1) then
		return 2
	end
	return 1
end

local FAKE_GIFT_X = { -21.8, -18.6, -15.4, -12.2 }
local FAKE_GIFT_Y = 9.2
local FAKE_GIFT_Z = -71.2
local FAKE_GIFT_WAIT_SECONDS = 5

local function isBossOrTrapActive(room: Instance): boolean
	if
		Workspace:GetAttribute("Boss66ArenaActive") == true
		or Workspace:GetAttribute("Boss66Active") == true
		or Workspace:GetAttribute("TrueFinaleActive") == true
	then
		return true
	end
	local phase = Workspace:GetAttribute("Boss66Phase")
	if typeof(phase) == "number" and phase > 0 then
		return true
	end
	-- openTrapdoors disables collision immediately; Boss66ArenaActive only
	-- appears after the fall delay, and Boss66Active even later.
	for _, name in ipairs(Boss66Config.Scene.Trapdoors) do
		local door = room:FindFirstChild(name, true)
		if door ~= nil then
			if door:IsA("BasePart") then
				if not door.CanCollide then
					return true
				end
			else
				for _, desc in ipairs(door:GetDescendants()) do
					if desc:IsA("BasePart") and not desc.CanCollide then
						return true
					end
				end
			end
		end
	end
	return false
end

local function teleportTeamToFakeGift()
	local map = Workspace:FindFirstChild(Boss66Config.Scene.MapName)
	local room = map and map:FindFirstChild(Boss66Config.Scene.FinaleRoomName)
	local fakeGift = room and room:FindFirstChild(Boss66Config.Scene.FakeGiftName, true)
	local giftPart = if fakeGift and fakeGift:IsA("BasePart")
		then fakeGift
		elseif fakeGift then fakeGift:FindFirstChildWhichIsA("BasePart", true)
		else nil
	if room == nil or giftPart == nil then
		return
	end
	local lookTarget = giftPart.Position
	local runId = RoundLifecycle.Id()
	local index = 0
	local pending: { { player: Player, target: CFrame } } = {}
	for _, player in ipairs(Players:GetPlayers()) do
		if
			index < #FAKE_GIFT_X
			and player.Parent == Players
			and player:GetAttribute("IsSpectatorHost") ~= true
		then
			index += 1
			local target =
				CFrame.lookAt(Vector3.new(FAKE_GIFT_X[index], FAKE_GIFT_Y, FAKE_GIFT_Z), lookTarget)
			local char = player.Character
			local root = char and char:FindFirstChild("HumanoidRootPart")
			if char ~= nil and root ~= nil and root:IsA("BasePart") then
				char:PivotTo(target)
			else
				table.insert(pending, { player = player, target = target })
			end
		end
	end
	if #pending == 0 then
		return
	end
	task.spawn(function()
		local deadline = os.clock() + FAKE_GIFT_WAIT_SECONDS
		local finalePhaseArmed = false
		while os.clock() < deadline and #pending > 0 do
			local phase = GameStateService.GetCurrentPhase()
			if phase == "Finale" then
				finalePhaseArmed = true
			elseif finalePhaseArmed then
				return
			end
			if
				room.Parent == nil
				or RoundLifecycle.Id() ~= runId
				or Workspace:GetAttribute("ActiveRound") ~= nil
				or not RoundLifecycle.IsClosed()
				or isBossOrTrapActive(room)
			then
				return
			end
			for i = #pending, 1, -1 do
				local entry = pending[i]
				local player = entry.player
				if player.Parent ~= Players then
					table.remove(pending, i)
				else
					local char = player.Character
					local root = char and char:FindFirstChild("HumanoidRootPart")
					if char ~= nil and root ~= nil and root:IsA("BasePart") then
						char:PivotTo(entry.target)
						table.remove(pending, i)
					end
				end
			end
			if #pending > 0 then
				task.wait(0.1)
			end
		end
	end)
end

-- Both the host and the clock enter through this path. Rehearsals run
-- between rounds and restore the gate and phase after the preview.
local function startFinale(rehearsal: boolean)
	if _finaleStarted then
		return
	end
	if rehearsal then
		if not RoundLifecycle.IsIdle() or Workspace:GetAttribute("Paused") == true then
			addLog(
				"Репетиция доступна между этапами без паузы"
			)
			return
		end
		_previousPhase = GameStateService.GetCurrentPhase()
		local inter = Workspace:FindFirstChild("Interactables")
		local garage = inter and inter:FindFirstChild("Door_Garage")
		_garageWasOpen = garage ~= nil and garage:GetAttribute("IsLocked") == false
		_rehearsalUntil = os.time() + 20
	else
		_finaleStarted = true
		_rehearsalUntil = 0
		autoAssignRoles()
	end
	RoundLifecycle.Close()
	ElevatorService.Abort()
	for _, service in ipairs({
		WarehouseMinigameService,
		CabinMinigameService,
		ArchiveMinigameService,
		RadioTowerMinigameService,
	}) do
		if service.IsActive() then
			service.Abort()
		end
	end
	if Workspace:GetAttribute("Paused") == true then
		setPaused(false)
	end
	ReviveService.ResetAllToHub()
	if not rehearsal then
		teleportTeamToFakeGift()
	end
	InventoryService.SetGarageOpen(true)
	GameStateService.SetPhase("Finale")
	addLog(if rehearsal then "Репетиция финала · 20 с" else "ФИНАЛ 00:00")
end

local function tickFinale(now: number)
	if _finaleStarted then
		return
	end
	if _midnightAt > 0 and now >= _midnightAt then
		startFinale(false)
	elseif _rehearsalUntil > 0 and now >= _rehearsalUntil then
		_rehearsalUntil = 0
		ReviveService.ResetAllToHub()
		InventoryService.SetGarageOpen(_garageWasOpen)
		RoundLifecycle.EndRehearsal()
		GameStateService.SetPhase(_previousPhase)
		addLog("Репетиция завершена")
	end
end

local function restartStage(host: Player, abort: () -> (), start: (Player) -> boolean): boolean
	if Workspace:GetAttribute("Paused") or not Workspace:GetAttribute("ShiftStarted") then
		return false
	end
	abort()
	if not RoundLifecycle.IsIdle() then
		return false
	end
	-- Aborting the old round cancels its team wipe timer.
	for _, player in ipairs(Players:GetPlayers()) do
		ReviveService.RevivePlayer(player)
	end
	RoundLifecycle.Delay(0.6, function()
		if host.Parent == Players then
			start(host)
		end
	end)
	return true
end

local function handleStageAction(host: Player, actionId: string, args: { [string]: any })
	if _finaleStarted or _rehearsalUntil > 0 or Workspace:GetAttribute("ElevatorDestination") then
		return
	end
	local meta = PultConfig.GetActionMeta(actionId)
	if meta == nil then
		return
	end
	local now = os.clock()
	if _lastActionUse[actionId] ~= nil and now - _lastActionUse[actionId] < meta.Cooldown then
		return
	end
	if meta.Limit ~= nil and (_stageActionUses[actionId] or 0) >= meta.Limit then
		return
	end

	local targets, singleTarget = resolveTargets(args.TargetUserId)
	if meta.Troll == true and singleTarget ~= nil then
		if (_trollBlockedUntil[singleTarget.UserId] or 0) > now then
			return
		end
		bumpNerves(singleTarget, 1)
	end

	-- Этап 1: Склад #66
	if actionId == "S1_A1" then
		MonsterService.ResetToFarWaypoint()
		MonsterService.Stun(15)
	elseif actionId == "S1_A2" then
		NoiseService.Reset()
	elseif actionId == "S1_A3" then
		local list = targets or Players:GetPlayers()
		for _, p in ipairs(list) do
			if p:GetAttribute("IsSpectatorHost") == true then
				continue
			end
			local char = p.Character
			local hum = if char ~= nil then char:FindFirstChildOfClass("Humanoid") else nil
			if hum ~= nil then
				hum.WalkSpeed = 21
				RoundLifecycle.RestoreAfter(hum, 20, function()
					if hum.Parent ~= nil and hum.WalkSpeed == 21 then
						hum.WalkSpeed = 16
					end
				end)
			end
		end
	elseif actionId == "S1_B1" then
		playSfxForTargets("MonsterGrowl", targets, 0.9)
	elseif actionId == "S1_B2" then
		playSfxForTargets("StaticGlitch", targets, 0.9)
	elseif actionId == "S1_C1" then
		if WarehouseMinigameService.IsActive() then
			WarehouseMinigameService.ForceComplete()
		else
			GameStateService.MarkStageCompleted(1)
			GameStateService.SetPhase("Act2")
		end
	elseif actionId == "S1_C2" then
		if
			not restartStage(
				host,
				WarehouseMinigameService.Abort,
				WarehouseMinigameService.StartRound
			)
		then
			return
		end

	-- Этап 2: Дом / Котельная
	elseif actionId == "S2_A1" then
		Workspace:SetAttribute(
			"Pult_HeatDelta",
			(Workspace:GetAttribute("Pult_HeatDelta") or 0) + 25
		)
	elseif actionId == "S2_A2" then
		for _, p in ipairs(Players:GetPlayers()) do
			ItemService.WarmPlayer(p, 25)
		end
	elseif actionId == "S2_A3" then
		Workspace:SetAttribute(
			"Pult_CabinTimerDelta",
			(Workspace:GetAttribute("Pult_CabinTimerDelta") or 0) + 15
		)
	elseif actionId == "S2_B1" then
		Workspace:SetAttribute(
			"Pult_HeatDelta",
			(Workspace:GetAttribute("Pult_HeatDelta") or 0) - 10
		)
		playSfxForTargets("MetalDoorOpen", targets, 0.95)
	elseif actionId == "S2_B2" then
		playSfxForTargets("MonsterImpact", targets, 0.75)
	elseif actionId == "S2_C1" then
		if CabinMinigameService.IsActive() then
			CabinMinigameService.ForceComplete()
		else
			GameStateService.MarkStageCompleted(2)
			GameStateService.SetPhase("Act3")
		end
	elseif actionId == "S2_C2" then
		if not restartStage(host, CabinMinigameService.Abort, CabinMinigameService.StartRound) then
			return
		end

	-- Этап 3: Архив #66
	elseif actionId == "S3_A1" then
		NoiseService.Reset()
		ArchiveMonsterService.Stun(12)
	elseif actionId == "S3_A2" then
		ArchiveMonsterService.ResetToFarWaypoint()
		playSfxForTargets("RadarBeep", targets, 0.7)
	elseif actionId == "S3_B1" then
		playSfxForTargets("Heartbeat", targets, 0.95)
	elseif actionId == "S3_B2" then
		playSfxForTargets("Defeat", targets, 0.7)
	elseif actionId == "S3_C1" then
		if ArchiveMinigameService.IsActive() then
			ArchiveMinigameService.ForceComplete()
		else
			GameStateService.SetRadioTowerCode("6699")
			Workspace:SetAttribute("RadioTowerUnlocked", true)
		end
	elseif actionId == "S3_C2" then
		if
			not restartStage(host, ArchiveMinigameService.Abort, ArchiveMinigameService.StartRound)
		then
			return
		end

	-- Этап 4: Радиовышка
	elseif actionId == "S4_A1" then
		local previous = Workspace:GetAttribute("Bal_S4_CartSpeed")
		setBalanceValue("S4_CartSpeed", 1.5, false)
		local token = _smoothTokens.S4_CartSpeed
		RoundLifecycle.RestoreAfter(Workspace, 15, function()
			if _smoothTokens.S4_CartSpeed == token then
				Workspace:SetAttribute("Bal_S4_CartSpeed", previous)
			end
		end)
	elseif actionId == "S4_A2" then
		Workspace:SetAttribute("Pult_ForceEmpReady", os.clock())
	elseif actionId == "S4_B1" then
		playSfxForTargets("MonsterGrowl", targets, 0.85)
	elseif actionId == "S4_B2" then
		playSfxForTargets("EmpBlast", targets, 0.75)
	elseif actionId == "S4_C1" then
		if RadioTowerMinigameService.IsActive() then
			RadioTowerMinigameService.ForceComplete()
		else
			GameStateService.MarkStageCompleted(3)
		end
	elseif actionId == "S4_C2" then
		if
			not restartStage(
				host,
				RadioTowerMinigameService.Abort,
				RadioTowerMinigameService.StartRound
			)
		then
			return
		end
	end

	_lastActionUse[actionId] = now
	_stageActionUses[actionId] = (_stageActionUses[actionId] or 0) + 1
	addLog(string.format("[%s] %s", meta.Code, meta.Label))

	if meta.Troll == true and _invisibleHand and meta.KioskComment ~= nil then
		sendKioskVoice(meta.KioskComment, meta.KioskEmotion or "KioskSmug", targets, false)
	end
end

local function handleCommand(player: Player, payload: unknown)
	if typeof(payload) ~= "table" then
		return
	end
	local data = payload :: { ActionId: string?, Args: { [string]: any }? }
	local actionId = data.ActionId
	if typeof(actionId) ~= "string" then
		return
	end
	local args = if typeof(data.Args) == "table" then data.Args else {}

	if actionId == "SYS_SOUND_ACK" then
		_soundReady[player.UserId] = true
		return
	end

	if not isHost(player) then
		return
	end

	if actionId == "SYS_NEXT_CAMERA" then
		if player.UserId == observerId and os.clock() - lastSwitch > 0.35 then
			lastSwitch = os.clock()
			followCrew(true)
		end
		return
	elseif actionId == "SYS_ROLE" then
		local uid = tonumber(args.UserId)
		local target = if uid ~= nil then Players:GetPlayerByUserId(uid) else nil
		if target == nil or target:GetAttribute("IsSpectatorHost") then
			return
		end
		local cur = target:GetAttribute("StoryRole")
		local nextIdx = 1
		for idx, rId in ipairs(PultConfig.RoleOrder) do
			if rId == cur then
				nextIdx = (idx % #PultConfig.RoleOrder) + 1
				break
			end
		end
		if observerId and PultConfig.RoleOrder[nextIdx] == "Host" then
			nextIdx = 1
		end
		assignRole(target, PultConfig.RoleOrder[nextIdx])
		addLog(string.format("Роль %s -> %s", target.Name, PultConfig.RoleOrder[nextIdx]))
	elseif actionId == "SYS_AUTO_ROLES" then
		autoAssignRoles()
		addLog("Авто-раздача ролей")
	elseif actionId == "SYS_SOUND_CHECK" then
		table.clear(_soundReady)
		local evt = RemoteNames.GetEvent(RemoteNames.Events.PultState)
		if evt ~= nil then
			evt:FireAllClients({ Kind = "SoundCheck" })
		end
		sendKioskVoice(
			"Проверка связи. Если слышите — нажмите «СЛЫШУ».",
			"Kiosk",
			nil,
			false
		)
		addLog("Проверка связи")
	elseif actionId == "SYS_START" then
		if not RoundLifecycle.IsIdle() then
			return
		end
		local startStage = math.clamp(math.floor(tonumber(args.StartStage) or 1), 1, 5)
		local startFresh = Workspace:GetAttribute("ShiftStarted") ~= true
		local crewCount = 0
		for _, p in ipairs(Players:GetPlayers()) do
			if
				p ~= player
				and not PultConfig.IsObserverOnly(p)
				and p:GetAttribute("IsSpectatorHost") ~= true
			then
				crewCount += 1
			end
		end
		local spectate = if startFresh
			then if PultConfig.IsObserverOnly(player)
				then true
				elseif typeof(args.Observe) == "boolean" then args.Observe
				else crewCount >= 3
			else PultConfig.IsObserverOnly(player) or player:GetAttribute("IsSpectatorHost") == true
		if not spectate then
			crewCount += 1
		end
		if crewCount < 1 then
			addLog(
				player.Name
					.. ": старт отклонён — нет игроков вне режима наблюдателя"
			)
			return
		end
		if startFresh and spectate then
			setObserverPlayer(player)
		end
		if startStage == 5 then
			startFinale(false)
			return
		end
		autoAssignRoles()
		Workspace:SetAttribute("ShiftStarted", true)
		if startStage >= 3 then
			GameStateService.MarkStageCompleted(1)
			GameStateService.MarkStageCompleted(2)
			GameStateService.SetPhase("Act3")
			if startStage == 4 then
				GameStateService.SetRadioTowerCode("6699")
				Workspace:SetAttribute("RadioTowerUnlocked", true)
			end
		elseif startStage == 2 then
			GameStateService.MarkStageCompleted(1)
			GameStateService.SetPhase("Act2")
		else
			GameStateService.SetPhase("Act1")
		end
		local evt = RemoteNames.GetEvent(RemoteNames.Events.PultState)
		if evt ~= nil then
			evt:FireAllClients({ Kind = "ShiftStarted", StartStage = startStage })
		end
		addLog("СТАРТ СМЕНЫ (Этап " .. tostring(startStage) .. ")")
	elseif actionId == "SYS_MIDNIGHT" then
		local sec = tonumber(args.Seconds)
		if sec and sec >= 0 and sec <= 86400 and (_clockHost == nil or _clockHost == player) then
			_clockHost = player
			local now = os.time()
			-- Do not replace tonight's deadline with tomorrow's when the phone rolls over.
			if _midnightAt == 0 or now + sec < _midnightAt then
				_midnightAt = now + math.floor(sec)
			end
			tickFinale(now)
		end
	elseif actionId == "SYS_SCREAMER_MODE" then
		local nextMode = if _screamerMode == "Normal"
			then "Soft"
			elseif _screamerMode == "Soft" then "Off"
			else "Normal"
		_screamerMode = nextMode
		Workspace:SetAttribute("ScreamerMode", nextMode)
		addLog("Скримеры: " .. nextMode)
	elseif actionId == "G_PAUSE" then
		setPaused(not RoundClock.IsPaused())
	elseif actionId == "G_PANIC" then
		for _, p in ipairs(Players:GetPlayers()) do
			if p:GetAttribute("IsSpectatorHost") == true then
				continue
			end
			ReviveService.RevivePlayer(p)
			p:SetAttribute("ColdLevel", 0)
			local char = p.Character
			local hum = if char ~= nil then char:FindFirstChildOfClass("Humanoid") else nil
			if hum ~= nil then
				hum.Health = hum.MaxHealth
			end
		end
		NoiseService.Reset()
		MonsterService.Stun(15)
		ArchiveMonsterService.Stun(15)
		sendKioskVoice(
			"Аварийный протокол! Всем поднять головы, 15 секунд передышки.",
			"KioskHappy",
			nil,
			false
		)
		addLog("ВСЁ ПЛОХО! Спасение команды")
	elseif actionId == "G_TOKENS" then
		for _, p in ipairs(Players:GetPlayers()) do
			if p:GetAttribute("IsSpectatorHost") == true then
				continue
			end
			EconomyService.AddTokens(p, 50)
		end
		addLog("+50 талонов всем")
	elseif actionId == "G_REVIVE" then
		local uid = tonumber(args.UserId)
		local target = if uid ~= nil then Players:GetPlayerByUserId(uid) else nil
		if target ~= nil then
			ReviveService.RevivePlayer(target)
			addLog("Воскрешён: " .. getRoleDisplay(target))
		end
	elseif actionId == "G_TP_TO_HOST" then
		if Workspace:GetAttribute("ElevatorDestination") then
			return
		end
		local uid = tonumber(args.UserId)
		local target = if uid ~= nil then Players:GetPlayerByUserId(uid) else nil
		local hChar = player.Character
		local hRoot = if hChar ~= nil then hChar:FindFirstChild("HumanoidRootPart") else nil
		if
			target
			and not target:GetAttribute("IsSpectatorHost")
			and target.Character
			and hRoot
			and hRoot:IsA("BasePart")
		then
			target.Character:PivotTo(hRoot.CFrame * CFrame.new(0, 0, -4))
			addLog("ТП к хосту: " .. getRoleDisplay(target))
		end
	elseif actionId == "G_FINALE_NOW" then
		startFinale(false)
	elseif actionId == "G_FINALE_SALUTE" then
		FinaleService.ForceFinishCards()
		addLog("Салют и F_FN09 (финал)")
	elseif actionId == "G_REHEARSE" then
		startFinale(true)
	elseif actionId == "BAL_PRESSURE" then
		local delta = tonumber(args.Delta) or 0
		setPressureLevel(_pressureLevel + delta)
	elseif actionId == "BAL_SET" then
		if typeof(args.Name) == "string" and typeof(args.Value) == "number" then
			setBalanceValue(args.Name, args.Value, _smoothBalance)
			addLog(string.format("Баланс %s = %.2f", args.Name, args.Value))
		end
	elseif actionId == "BAL_RESET" then
		if typeof(args.Name) == "string" then
			local def = PultConfig.BalanceDefs[args.Name]
			if def ~= nil then
				setBalanceValue(args.Name, def.Default, false)
			end
		end
	elseif actionId == "BAL_UNDO" then
		local last = table.remove(_balanceUndo)
		if last ~= nil then
			_smoothTokens[last.Name] = {}
			Workspace:SetAttribute("Bal_" .. last.Name, last.Value)
			addLog("Отмена: " .. last.Name)
		end
	elseif actionId == "BAL_TOGGLE_AUTO" then
		_autoDirector = not _autoDirector
		Workspace:SetAttribute("AutoDirector", _autoDirector)
	elseif actionId == "BAL_TOGGLE_SMOOTH" then
		_smoothBalance = not _smoothBalance
		Workspace:SetAttribute("SmoothBalance", _smoothBalance)
	elseif actionId == "V_TOGGLE_AUTO" then
		_kioskAutoReply = not _kioskAutoReply
		Workspace:SetAttribute("KioskAutoReply", _kioskAutoReply)
	elseif actionId == "V_TOGGLE_INVISIBLE" then
		_invisibleHand = not _invisibleHand
		Workspace:SetAttribute("InvisibleHand", _invisibleHand)
	elseif actionId == "V_VOICE_ID" then
		local voiceId = args.VoiceId
		if typeof(voiceId) ~= "string" then
			return
		end
		local entry = PultConfig.ManualVoiceById[voiceId]
		local clipSpec = VoiceAtlasConfig.GetClip(voiceId)
		if entry == nil or clipSpec == nil then
			addLog("Неизвестный ID: " .. tostring(voiceId))
			return
		end
		if entry.SceneOnly == "Cabin" and not CabinMinigameService.IsActive() then
			addLog(voiceId .. ": только в Доме")
			return
		end
		if
			entry.SceneOnly == "FakeFinale"
			and (
				GameStateService.GetCurrentPhase() ~= "Finale"
				or Workspace:GetAttribute("TrueFinaleActive") == true
				or Workspace:GetAttribute("Boss66ArenaActive") == true
				or Workspace:GetAttribute("Boss66CutsceneActive") == true
			)
		then
			addLog(voiceId .. ": только в ложном финале")
			return
		end
		if entry.Kind == "Quip" and DialogueService.IsStoryOrAlertBusy() then
			addLog("Идёт сюжет/тревога — шутка отложена")
			return
		end
		local nowClock = os.clock()
		if (_lastVoiceIdUse[voiceId] or 0) + 2.5 > nowClock then
			return
		end
		if entry.Kind == "Quip" and (_lastQuipVoiceAt + 45) > nowClock then
			local left = math.ceil((_lastQuipVoiceAt + 45) - nowClock)
			addLog("КД комментариев: " .. tostring(left) .. "с")
			return
		end
		if entry.Kind ~= "Quip" and (_lastVoiceIdUse[voiceId] or 0) + 8 > nowClock then
			return
		end
		local targets = resolveTargets(args.TargetUserId)
		local prio = if entry.Kind == "Scene"
			then DialogueService.Priority.Story
			elseif entry.Kind == "Help" then DialogueService.Priority.Hint
			else DialogueService.Priority.Reaction
		local ok = DialogueService.PlayVoice(voiceId, {
			Targets = targets,
			Priority = prio,
			Portrait = entry.Emotion,
			Large = args.Large == true,
			DurationOverride = math.max(clipSpec.Duration + 0.7, 3.0),
			Force = entry.Kind ~= "Quip",
		})
		if ok then
			_lastVoiceIdUse[voiceId] = nowClock
			if entry.Kind == "Quip" then
				_lastQuipVoiceAt = nowClock
			end
			addLog("Озвучка: " .. entry.Title)
		end
	elseif actionId == "V_PRESET" then
		local rawText = args.Text
		local emotion = (args.Emotion or "Kiosk") :: GameTypes.DialoguePortrait
		if typeof(rawText) == "string" and rawText ~= "" then
			local targets, single = resolveTargets(args.TargetUserId)
			local formatted = formatVoiceVariables(rawText, single)
			sendKioskVoice(formatted, emotion, targets, args.Large == true)
			addLog("Голос: " .. string.sub(formatted, 1, 24))
		end
	elseif actionId == "V_FREE" then
		local rawText = args.Text
		local emotion = (args.Emotion or "Kiosk") :: GameTypes.DialoguePortrait
		if typeof(rawText) ~= "string" then
			return
		end
		local len = utf8.len(rawText)
		if len == nil or len == 0 or len > 80 then
			addLog("Текст пуст или >80 симв.")
			return
		end
		local targets, single = resolveTargets(args.TargetUserId)
		local formatted = formatVoiceVariables(rawText, single)
		task.spawn(function()
			local ok, filterObj = pcall(function()
				return TextService:FilterStringAsync(formatted, player.UserId)
			end)
			if not ok or filterObj == nil then
				addLog("Фильтр Roblox отклонил текст")
				return
			end
			local ok2, safe = pcall(function()
				return filterObj:GetNonChatStringForBroadcastAsync()
			end)
			if ok2 and typeof(safe) == "string" and safe ~= "" then
				sendKioskVoice(safe, emotion, targets, args.Large == true)
				addLog("Свой текст: " .. string.sub(safe, 1, 22))
			else
				-- Запасной вариант по конкретному игроку, если Broadcast вернул ошибку
				local recipList = targets or Players:GetPlayers()
				local sentAny = false
				for _, recip in ipairs(recipList) do
					local ok3, chatStr = pcall(function()
						return filterObj:GetChatForUserAsync(recip.UserId)
					end)
					if ok3 and typeof(chatStr) == "string" and chatStr ~= "" then
						sendKioskVoice(chatStr, emotion, { recip }, args.Large == true)
						sentAny = true
					end
				end
				addLog(
					if sentAny
						then "Свой текст (чат-фильтр)"
						else "Ошибка фильтра Roblox"
				)
			end
		end)
	elseif actionId == "V_MUTE" then
		DialogueService.CancelAll("AdminMute")
		addLog("Речь отменена")
	else
		handleStageAction(player, actionId, args)
	end

	broadcastSnapshotToHosts()
end

local function buildSnapshot(): { [string]: any }
	_activeStage = detectActiveStage()
	local playersInfo = {}
	local now = os.clock()
	for _, p in ipairs(Players:GetPlayers()) do
		if p:GetAttribute("IsSpectatorHost") == true then
			continue
		end
		local char = p.Character
		local hum = if char ~= nil then char:FindFirstChildOfClass("Humanoid") else nil
		local alive = hum ~= nil and hum.Health > 0 and p:GetAttribute("IsDowned") ~= true
		table.insert(playersInfo, {
			UserId = p.UserId,
			Name = p.Name,
			DisplayName = p.DisplayName,
			Role = p:GetAttribute("StoryRole"),
			Alive = alive,
			Downed = p:GetAttribute("IsDowned") == true,
			SoundReady = _soundReady[p.UserId] == true,
			Nerves = _nervesByUser[p.UserId] or 0,
			TrollBlocked = (_trollBlockedUntil[p.UserId] or 0) > now,
		})
	end

	local cdRemaining: { [string]: number } = {}
	for _, meta in ipairs(PultConfig.StageActions) do
		local last = _lastActionUse[meta.Id]
		if last ~= nil then
			local rem = meta.Cooldown - (now - last)
			if rem > 0 then
				cdRemaining[meta.Id] = math.ceil(rem)
			end
		end
	end

	local balValues: { [string]: number } = {}
	for id, def in pairs(PultConfig.BalanceDefs) do
		local v = Workspace:GetAttribute("Bal_" .. id)
		balValues[id] = if typeof(v) == "number" then v else def.Default
	end

	local remMidnight = if _midnightAt > 0 then math.max(0, _midnightAt - os.time()) else -1
	local activeVoice = DialogueService.GetActiveVoiceInfo()
	local quipCdLeft = math.max(0, math.ceil((_lastQuipVoiceAt + 45) - now))

	return {
		Kind = "Snapshot",
		ShiftStarted = Workspace:GetAttribute("ShiftStarted") == true,
		Paused = Workspace:GetAttribute("Paused") == true,
		Stage = _activeStage,
		Phase = GameStateService.GetCurrentPhase(),
		TrueFinaleActive = Workspace:GetAttribute("TrueFinaleActive") == true,
		ActiveVoice = if activeVoice ~= nil
			then {
				Id = activeVoice.Id,
				Text = activeVoice.Text,
				RemainingSec = math.max(0, math.ceil((activeVoice.EndsAt - now) * 10) / 10),
			}
			else nil,
		QuipCooldownRemaining = quipCdLeft,
		PressureLevel = _pressureLevel,
		PressureMult = PultConfig.PressureLevels[_pressureLevel].Multiplier,
		AutoDirector = _autoDirector,
		SmoothBalance = _smoothBalance,
		InvisibleHand = _invisibleHand,
		KioskAutoReply = _kioskAutoReply,
		ScreamerMode = _screamerMode,
		Players = playersInfo,
		Cooldowns = cdRemaining,
		Uses = table.clone(_stageActionUses),
		BalanceValues = balValues,
		Log = table.clone(_actionLog),
		MidnightRemainingSec = remMidnight,
		RehearsalSeconds = math.max(0, _rehearsalUntil - os.time()),
	}
end

broadcastSnapshotToHosts = function()
	local stateEvt = RemoteNames.GetEvent(RemoteNames.Events.PultState)
	if stateEvt == nil then
		return
	end
	local snap = buildSnapshot()
	for _, p in ipairs(Players:GetPlayers()) do
		if isHost(p) then
			stateEvt:FireClient(p, snap)
		end
	end
end

function PultService.Init()
	if _initialized then
		return
	end
	_initialized = true

	Workspace:SetAttribute("ShiftStarted", false)
	Workspace:SetAttribute("Paused", RoundClock.IsPaused())
	Workspace:SetAttribute("PressureLevel", _pressureLevel)
	Workspace:SetAttribute("Bal_Pressure", 1.0)
	Workspace:SetAttribute("AutoDirector", _autoDirector)
	Workspace:SetAttribute("SmoothBalance", _smoothBalance)
	Workspace:SetAttribute("InvisibleHand", _invisibleHand)
	Workspace:SetAttribute("KioskAutoReply", _kioskAutoReply)
	Workspace:SetAttribute("ScreamerMode", _screamerMode)

	for id, def in pairs(PultConfig.BalanceDefs) do
		Workspace:SetAttribute("Bal_" .. id, def.Default)
	end
end

function PultService.Start()
	_trove:Connect(
		CollectionService:GetInstanceAddedSignal("StationEnemy"),
		function(actor: Instance)
			if RoundClock.IsPaused() then
				freezeActor(actor, true)
			end
		end
	)
	local function onPlayerAdded(player: Player)
		_trove:Connect(player.CharacterAdded, function(char: Model)
			char:WaitForChild("HumanoidRootPart", 10)
			if RoundClock.IsPaused() and player.Character == char then
				freezeActor(char, false)
			end
		end)
		local saved = _savedRoles[player.UserId]
		if isHost(player) then
			player:SetAttribute("IsPultAdmin", true)
			if PultConfig.IsObserverOnly(player) then
				setObserverPlayer(player)
			elseif observerId == player.UserId then
				player:SetAttribute("IsSpectatorHost", true)
				assignRole(player, "Host")
			end
			if observerId == player.UserId then
				addLog(player.Name .. " — ведущий, вне игровой команды")
			end
			autoAssignRoles()
		end
		if saved ~= nil and not player:GetAttribute("IsSpectatorHost") then
			player:SetAttribute("StoryRole", saved)
			addLog("Вернулся: " .. player.Name .. " (" .. saved .. ")")
		end
		_trove:Connect(player:GetAttributeChangedSignal("IsDowned"), function()
			if player:GetAttribute("IsDowned") == true then
				_lastDownedAt = os.clock()
				_deathsByUser[player.UserId] = (_deathsByUser[player.UserId] or 0) + 1
				bumpNerves(player, 1)
			end
		end)
	end

	_trove:Connect(Players.PlayerRemoving, function(player: Player)
		if player.UserId == observerId then
			observerId = nil
			focus = nil
			if _savedRoles[player.UserId] == "Host" then
				_savedRoles[player.UserId] = nil
			end
		end
		if isHost(player) and RoundClock.IsPaused() then
			setPaused(false)
		end
		if _clockHost == player then
			_clockHost = nil
		end
	end)
	_trove:Connect(Players.PlayerAdded, onPlayerAdded)
	for _, p in ipairs(Players:GetPlayers()) do
		onPlayerAdded(p)
	end

	local cmdEvt = RemoteNames.GetEvent(RemoteNames.Events.PultCommand)
	if cmdEvt ~= nil then
		_trove:Connect(cmdEvt.OnServerEvent, handleCommand)
	end

	local lastNerveDecay = os.clock()
	_trove:Add(task.spawn(function()
		while true do
			task.wait(0.5)
			tickFinale(os.time())
			followCrew(false)
			local now = os.clock()
			if now - lastNerveDecay >= 60 then
				lastNerveDecay = now
				for uid, val in pairs(_nervesByUser) do
					if val > 0 then
						_nervesByUser[uid] = val - 1
					end
				end
			end

			if
				_autoDirector
				and Workspace:GetAttribute("ShiftStarted") == true
				and Workspace:GetAttribute("Paused") ~= true
				and now - _lastAutoDirCheckAt >= 20
			then
				_lastAutoDirCheckAt = now
				local downedCount = 0
				for _, p in ipairs(Players:GetPlayers()) do
					if p:GetAttribute("IsDowned") == true then
						downedCount += 1
					end
				end
				if downedCount >= 2 and _pressureLevel > 1 then
					setPressureLevel(_pressureLevel - 1)
					addLog("Авто-режиссёр: давление снижено")
				elseif
					downedCount == 0
					and _pressureLevel < 3
					and _lastDownedAt > 0
					and (now - _lastDownedAt) >= 75
				then
					setPressureLevel(_pressureLevel + 1)
					addLog("Авто-режиссёр: давление к штатному")
				end
			end

			broadcastSnapshotToHosts()
		end
	end))
end

function PultService.Destroy()
	_trove:Clean()
end

return PultService
