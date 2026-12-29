--!strict

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")
local Workspace = game:GetService("Workspace")

local Boss66Config = require(ReplicatedStorage.Shared.Config.Boss66Config)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local PultConfig = require(ReplicatedStorage.Shared.Config.PultConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Trove = require(ReplicatedStorage.Packages.Trove)
local VoiceAtlasConfig = require(ReplicatedStorage.Shared.Config.VoiceAtlasConfig)

local Drive = require(script.Parent.Parent.Util.MonsterDrive)
local RoundClock = require(script.Parent.Parent.Util.RoundClock)
local RoundLifecycle = require(script.Parent.Parent.Util.RoundLifecycle)

local ArchiveMinigameService = require(script.Parent.ArchiveMinigameService)
local ArchiveMonsterService = require(script.Parent.ArchiveMonsterService)
local Boss66Service = require(script.Parent.Boss66Service)
local CabinMinigameService = require(script.Parent.CabinMinigameService)
local CabinMonsterService = require(script.Parent.CabinMonsterService)
local DialogueService = require(script.Parent.DialogueService)
local EconomyService = require(script.Parent.EconomyService)
local ElevatorService = require(script.Parent.ElevatorService)
local FinaleService = require(script.Parent.FinaleService)
local GameStateService = require(script.Parent.GameStateService)
local InventoryService = require(script.Parent.InventoryService)
local ItemService = require(script.Parent.ItemService)
local MonsterService = require(script.Parent.MonsterService)
local NoiseService = require(script.Parent.NoiseService)
local RadioTowerMinigameService = require(script.Parent.RadioTowerMinigameService)
local RagdollService = require(script.Parent.RagdollService)
local ReviveService = require(script.Parent.ReviveService)
local WarehouseMinigameService = require(script.Parent.WarehouseMinigameService)

local PultService = {}

type FeedbackInfo = {
	Ok: boolean,
	Code: string,
	Reason: string,
	At: number,
}

type VoiceHistoryEntry = {
	Id: string,
	Title: string,
	TargetName: string,
	TimeStr: string,
}

local _trove = Trove.new()
local _playerTroves: { [Player]: any } = {}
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
local _voiceHistory: { VoiceHistoryEntry } = {}
local _balanceUndo: { { Name: string, Value: number } } = {}
local _smoothTokens: { [string]: {} } = {}
local _lastFeedback: { [number]: FeedbackInfo } = {}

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
local _stageStartedAt = 0
local _prevTrackedStage = -1

-- Observation & StreamingEnabled replication focus state (per host UserId)
local observerId: number? = nil
local _focusPartByHost: { [number]: BasePart? } = {}
local _tempFocusPartByHost: { [number]: BasePart? } = {}
local _observeModeByHost: { [number]: string } = {}
local _lastFocusUpdateByHost: { [number]: number } = {}
local _lastSwitch = 0

local _lastDownedAt = 0
local _lastAutoDirCheckAt = 0
local pausedRoots: { [BasePart]: boolean } = {}

local broadcastSnapshotToHosts: () -> ()

local function isHost(player: Player): boolean
	if RunService:IsStudio() then
		return true
	end
	return PultConfig.IsAdminPlayer(player)
end

local function isRealAdmin(player: Player): boolean
	if RunService:IsStudio() then
		return true
	end
	return PultConfig.IsAdminPlayer(player)
end

local function addLog(text: string)
	local stamp = os.date("%H:%M:%S")
	table.insert(_actionLog, 1, string.format("%s %s", tostring(stamp), text))
	while #_actionLog > 24 do
		table.remove(_actionLog)
	end
end

local function setFeedback(host: Player, ok: boolean, code: string, reason: string)
	_lastFeedback[host.UserId] = {
		Ok = ok,
		Code = code,
		Reason = reason,
		At = os.clock(),
	}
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

local function clearHostFocus(host: Player)
	local uid = host.UserId
	local prev = _focusPartByHost[uid]
	if prev ~= nil then
		pcall(function()
			host:RemoveReplicationFocus(prev)
		end)
		_focusPartByHost[uid] = nil
	end
end

local function setHostFocusPart(host: Player, nextPart: BasePart?)
	local uid = host.UserId
	local prev = _focusPartByHost[uid]
	if prev == nextPart then
		return
	end
	if prev ~= nil then
		pcall(function()
			host:RemoveReplicationFocus(prev)
		end)
	end
	_focusPartByHost[uid] = nextPart
	if nextPart ~= nil and nextPart:IsDescendantOf(Workspace) then
		pcall(function()
			host:AddReplicationFocus(nextPart)
		end)
	end
end

local function getOrCreateTempFocusPart(host: Player, pos: Vector3): BasePart
	local uid = host.UserId
	local existing = _tempFocusPartByHost[uid]
	if existing ~= nil and existing.Parent ~= nil then
		existing.Position = pos
		return existing
	end
	local p = Instance.new("Part")
	p.Name = "_PultObserverFocus_" .. tostring(uid)
	p.Size = Vector3.new(1, 1, 1)
	p.Position = pos
	p.Transparency = 1
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.CastShadow = false
	p.Parent = Workspace
	_tempFocusPartByHost[uid] = p
	return p
end

local function destroyTempFocusPart(uid: number)
	local existing = _tempFocusPartByHost[uid]
	if existing ~= nil then
		if existing.Parent ~= nil then
			existing:Destroy()
		end
		_tempFocusPartByHost[uid] = nil
	end
end

local function setObserverPlayer(target: Player)
	if observerId ~= nil and observerId ~= target.UserId then
		local prev = Players:GetPlayerByUserId(observerId)
		if prev ~= nil and prev.Parent == Players then
			clearHostFocus(prev)
			prev:SetAttribute("IsSpectatorHost", false)
			prev:SetAttribute("ObservingUserId", nil)
			if prev:GetAttribute("StoryRole") == "Host" then
				assignRole(prev, nil)
			end
		end
	end
	observerId = target.UserId
	target:SetAttribute("IsSpectatorHost", true)
	assignRole(target, "Host")
end

local function followCrew(cycle: boolean, explicitUserId: number?)
	local observer = if observerId ~= nil then Players:GetPlayerByUserId(observerId) else nil
	if observer == nil then
		return
	end
	local mode = _observeModeByHost[observer.UserId] or "Auto"
	if
		not cycle
		and explicitUserId == nil
		and (mode == "Location" or mode == "FreeCam" or mode == "Off")
	then
		return
	end

	local options: { Player } = {}
	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= observer and p:GetAttribute("IsSpectatorHost") ~= true then
			table.insert(options, p)
		end
	end
	table.sort(options, function(a, b)
		return a.UserId < b.UserId
	end)

	local target: Player? = nil
	if explicitUserId ~= nil then
		for _, p in ipairs(options) do
			if p.UserId == explicitUserId then
				target = p
				break
			end
		end
	else
		local curId = observer:GetAttribute("ObservingUserId")
		target = options[1]
		for i, p in ipairs(options) do
			if p.UserId == curId then
				target = if cycle then options[(i % #options) + 1] else p
				break
			end
		end
	end

	local root = if target ~= nil and target.Character ~= nil
		then target.Character:FindFirstChild("HumanoidRootPart")
		else nil
	if root ~= nil and root:IsA("BasePart") then
		setHostFocusPart(observer, root)
	end
	if target ~= nil then
		observer:SetAttribute("ObservingUserId", target.UserId)
		_observeModeByHost[observer.UserId] = "Player"
	elseif explicitUserId ~= nil or cycle then
		clearHostFocus(observer)
		observer:SetAttribute("ObservingUserId", nil)
	end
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
	if #_balanceUndo > 20 then
		table.remove(_balanceUndo, 1)
	end

	local token = {}
	_smoothTokens[name] = token
	if not smooth then
		Workspace:SetAttribute("Bal_" .. name, clamped)
		return
	end
	task.spawn(function()
		local steps = 16
		for i = 1, steps do
			if _smoothTokens[name] ~= token then
				return
			end
			local interp = prevVal + (clamped - prevVal) * (i / steps)
			Workspace:SetAttribute("Bal_" .. name, interp)
			task.wait(0.2)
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

local function freezeActor(actor: Instance, npc: boolean)
	local root = actor:FindFirstChild("HumanoidRootPart")
	if root ~= nil and root:IsA("BasePart") and not root.Anchored then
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
		for _, enemy in ipairs(CollectionService:GetTagged("StationEnemy")) do
			freezeActor(enemy, true)
		end
		for _, player in ipairs(Players:GetPlayers()) do
			if player.Character ~= nil and player:GetAttribute("IsSpectatorHost") ~= true then
				freezeActor(player.Character, false)
			end
		end
	else
		for root, npc in pairs(pausedRoots) do
			if root:IsDescendantOf(Workspace) then
				root.Anchored = false
				if npc and root:CanSetNetworkOwnership() then
					root:SetNetworkOwner(nil)
				end
			end
		end
		table.clear(pausedRoots)
	end
	addLog(if paused then "ПАУЗА ВКЛ" else "ПАУЗА ВЫКЛ")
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

local function resolveTargets(targetUserId: unknown): ({ Player }?, Player?, string)
	if typeof(targetUserId) == "number" and targetUserId > 0 then
		local plr = Players:GetPlayerByUserId(targetUserId)
		if plr ~= nil then
			return { plr }, plr, getRoleDisplay(plr)
		end
	end
	return nil, nil, "Вся команда"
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

local function sendRecoverToPlayer(target: Player?)
	local evt = RemoteNames.GetEvent(RemoteNames.Events.PultState)
	if evt == nil then
		return
	end
	local function fixServerSide(p: Player)
		local char = p.Character
		if char ~= nil then
			local root = char:FindFirstChild("HumanoidRootPart")
			if root ~= nil and root:IsA("BasePart") then
				if
					p:GetAttribute("CabinDead") ~= true
					and p:GetAttribute("ArchiveDead") ~= true
					and not RoundClock.IsPaused()
				then
					root.Anchored = false
				end
				root.AssemblyLinearVelocity = Vector3.zero
				root.AssemblyAngularVelocity = Vector3.zero
			end
			local hum = char:FindFirstChildOfClass("Humanoid")
			if hum ~= nil then
				hum.PlatformStand = false
				if
					hum.WalkSpeed <= 0.1
					and p:GetAttribute("IsDowned") ~= true
					and p:GetAttribute("IsHiding") ~= true
				then
					hum.WalkSpeed = 16
				end
			end
		end
	end

	if target ~= nil then
		fixServerSide(target)
		evt:FireClient(target, { Kind = "RecoverClient" })
	else
		for _, p in ipairs(Players:GetPlayers()) do
			if p:GetAttribute("IsSpectatorHost") ~= true then
				fixServerSide(p)
			end
			evt:FireClient(p, { Kind = "RecoverClient" })
		end
	end
end

local function resurrectAllStates(target: Player)
	if target.Parent ~= Players then
		return
	end
	RagdollService.Unragdoll(target)
	ReviveService.RevivePlayer(target)
	if CabinMinigameService.IsActive() or target:GetAttribute("CabinDead") == true then
		CabinMinigameService.ResurrectPlayer(target)
	end
	if ArchiveMinigameService.IsActive() or target:GetAttribute("ArchiveDead") == true then
		ArchiveMinigameService.ResurrectPlayer(target)
	end
	if WarehouseMinigameService.IsActive() then
		WarehouseMinigameService.RestoreRunner(target)
	end
	local char = target.Character
	local hum = if char ~= nil then char:FindFirstChildOfClass("Humanoid") else nil
	if hum ~= nil then
		hum.PlatformStand = false
		hum.Health = hum.MaxHealth
		if hum.WalkSpeed <= 0.1 then
			hum.WalkSpeed = 16
		end
	end
	local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
	if root ~= nil and root:IsA("BasePart") then
		root.Anchored = false
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
	end
	target:SetAttribute("ColdLevel", 0)
	sendRecoverToPlayer(target)
end

local function getSafeStagePos(player: Player): Vector3
	if Boss66Service.IsActive() or Workspace:GetAttribute("Boss66ArenaActive") == true then
		local c = Boss66Config.Coordinates.BossArena
		return Vector3.new(c.X, Boss66Config.Coordinates.BossArenaFloorY + 4.5, c.Z + 12)
	end
	if Workspace:GetAttribute("TrueFinaleActive") == true then
		local c = Boss66Config.TrueFinale.Center
		return Vector3.new(c.X, Boss66Config.TrueFinale.FloorY + 4.0, c.Z + 10)
	end
	if GameStateService.GetCurrentPhase() == "Finale" then
		local c = Boss66Config.Coordinates.FinaleNewYearRoom
		return Vector3.new(c.X, c.Y + 4.0, c.Z + 6)
	end
	if WarehouseMinigameService.IsActive() then
		return WarehouseMinigameService.GetSafePosition(player)
	end
	if CabinMinigameService.IsActive() then
		return CabinMinigameService.GetSafePosition()
	end
	if ArchiveMinigameService.IsActive() then
		return ArchiveMinigameService.GetSafePosition()
	end
	if RadioTowerMinigameService.IsActive() then
		return RadioTowerMinigameService.GetSafePosition(player)
	end
	local spawns = Workspace:FindFirstChild("Spawns")
	local sp = if spawns ~= nil then spawns:FindFirstChild("Hub_Spawn_1") else nil
	if sp ~= nil and sp:IsA("BasePart") then
		return sp.Position + Vector3.new(0, 3.2, 0)
	end
	return Vector3.new(0, 10, 12)
end

local function unstuckPlayer(target: Player)
	if target.Parent ~= Players or target:GetAttribute("IsSpectatorHost") == true then
		return
	end
	RagdollService.Unragdoll(target)
	local pos = getSafeStagePos(target)
	local char = target.Character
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
			if hum.WalkSpeed <= 0.1 and target:GetAttribute("IsDowned") ~= true then
				hum.WalkSpeed = 16
			end
		end
		char:PivotTo(CFrame.new(pos))
	end
	sendRecoverToPlayer(target)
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
	if
		Boss66Service.IsActive()
		or Workspace:GetAttribute("Boss66ArenaActive") == true
		or GameStateService.GetCurrentPhase() == "Finale"
	then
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
		if p:GetAttribute("IsSpectatorHost") == true then
			continue
		end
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

local function teleportTeamToFakeGift()
	local map = Workspace:FindFirstChild(Boss66Config.Scene.MapName)
	local room = if map ~= nil then map:FindFirstChild(Boss66Config.Scene.FinaleRoomName) else nil
	local fakeGift = if room ~= nil
		then room:FindFirstChild(Boss66Config.Scene.FakeGiftName, true)
		else nil
	local giftPart = if fakeGift ~= nil and fakeGift:IsA("BasePart")
		then fakeGift
		elseif fakeGift ~= nil then fakeGift:FindFirstChildWhichIsA("BasePart", true)
		else nil
	if room == nil or giftPart == nil then
		return
	end
	local lookTarget = giftPart.Position
	local idx = 0
	for _, player in ipairs(Players:GetPlayers()) do
		if
			idx < #FAKE_GIFT_X
			and player.Parent == Players
			and player:GetAttribute("IsSpectatorHost") ~= true
		then
			idx += 1
			local target =
				CFrame.lookAt(Vector3.new(FAKE_GIFT_X[idx], FAKE_GIFT_Y, FAKE_GIFT_Z), lookTarget)
			local char = player.Character
			if char ~= nil then
				char:PivotTo(target)
			end
		end
	end
end

local _restartSeq = 0

local function abortAllMinigames()
	_restartSeq += 1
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
end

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
		local garage = if inter ~= nil then inter:FindFirstChild("Door_Garage") else nil
		_garageWasOpen = garage ~= nil and garage:GetAttribute("IsLocked") == false
		_rehearsalUntil = os.time() + 20
	else
		_finaleStarted = true
		_rehearsalUntil = 0
		autoAssignRoles()
	end
	RoundLifecycle.Close()
	abortAllMinigames()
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

local function restartStage(host: Player, abort: () -> (), start: (Player?) -> (any, any)): boolean
	if Workspace:GetAttribute("Paused") then
		setFeedback(host, false, "PAUSED", "Сначала снимите паузу")
		return false
	end
	_restartSeq += 1
	local restartSeq = _restartSeq
	abort()
	for _, player in ipairs(Players:GetPlayers()) do
		if player:GetAttribute("IsSpectatorHost") ~= true then
			resurrectAllStates(player)
		end
	end
	task.delay(0.65, function()
		if restartSeq ~= _restartSeq or host.Parent ~= Players then
			return
		end
		if Workspace:GetAttribute("ShiftStarted") ~= true then
			return
		end
		local initiator: Player? = if host:GetAttribute("IsSpectatorHost") == true
			then nil
			else host
		if initiator == nil then
			for _, player in ipairs(Players:GetPlayers()) do
				if player:GetAttribute("IsSpectatorHost") ~= true then
					initiator = player
					break
				end
			end
		end
		start(initiator)
		broadcastSnapshotToHosts()
	end)
	return true
end

local function handleStageAction(host: Player, actionId: string, args: { [string]: any })
	local meta = PultConfig.GetActionMeta(actionId)
	if meta == nil then
		setFeedback(
			host,
			false,
			"UNKNOWN_ACTION",
			"Неизвестная команда: " .. actionId
		)
		return
	end
	local now = os.clock()
	if _lastActionUse[actionId] ~= nil and now - _lastActionUse[actionId] < meta.Cooldown then
		local left = math.ceil(meta.Cooldown - (now - _lastActionUse[actionId]))
		setFeedback(
			host,
			false,
			"COOLDOWN",
			string.format("Перезарядка: ещё %d с", left)
		)
		return
	end
	if meta.Limit ~= nil and (_stageActionUses[actionId] or 0) >= meta.Limit then
		setFeedback(host, false, "LIMIT", "Лимит использований исчерпан")
		return
	end

	local targets, singleTarget = resolveTargets(args.TargetUserId)
	if meta.Troll == true and singleTarget ~= nil then
		if (_trollBlockedUntil[singleTarget.UserId] or 0) > now then
			setFeedback(
				host,
				false,
				"TROLL_BLOCKED",
				"У игрока высокий уровень стресса"
			)
			return
		end
		bumpNerves(singleTarget, 1)
	end

	local ok = true
	local reason = meta.Label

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
	elseif actionId == "S1_LIFE_PLUS" then
		local left = WarehouseMinigameService.AdjustLives(1)
		reason = "Жизни склада: " .. tostring(left)
	elseif actionId == "S1_LIFE_MINUS" then
		local left = WarehouseMinigameService.AdjustLives(-1)
		reason = "Жизни склада: " .. tostring(left)
	elseif actionId == "S1_ROTATE" then
		ok = WarehouseMinigameService.ForceRotateRoles()
		reason = if ok
			then "Роли склада поменяны"
			else "Склад не активен или идёт прорыв"
	elseif actionId == "S1_STUN" then
		MonsterService.Stun(8)
		reason = "Петрович оглушён на 8 с"
	elseif actionId == "S1_EXTEND_CODE" then
		ok = WarehouseMinigameService.ExtendCodeTimer(10)
		reason = if ok
			then "Код продлён на +10 с"
			else "Склад не активен"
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
		ok = restartStage(host, WarehouseMinigameService.Abort, WarehouseMinigameService.StartRound)

	-- Этап 2: Дом / Котельная
	elseif actionId == "S2_A1" then
		Workspace:SetAttribute(
			"Pult_HeatDelta",
			(tonumber(Workspace:GetAttribute("Pult_HeatDelta")) or 0) + 25
		)
	elseif actionId == "S2_A2" then
		for _, p in ipairs(Players:GetPlayers()) do
			ItemService.WarmPlayer(p, 25)
		end
	elseif actionId == "S2_FIX_RADIO" then
		ok = CabinMinigameService.RepairRadio()
		reason = if ok
			then "Рация починена"
			else "Рация уже работает или Дом не активен"
	elseif actionId == "S2_FIX_WINDOWS" then
		local cnt = CabinMinigameService.RepairAllWindows()
		reason = string.format("Окон починено: %d", cnt)
	elseif actionId == "S2_CALM_CAT" then
		ok = CabinMinigameService.CalmCat()
		reason = if ok then "Кот накормлен (100%)" else "Дом не активен"
	elseif actionId == "S2_DELAY_EVENT" then
		ok = CabinMinigameService.DelayNextFailure(15)
		reason = if ok
			then "Следующая авария сдвинута на +15 с"
			else "Дом не активен"
	elseif actionId == "S2_STUN" then
		CabinMonsterService.Stun(8)
		reason = "Монстр Дома оглушён на 8 с"
	elseif actionId == "S2_TIME_PLUS" then
		local left = CabinMinigameService.AdjustTime(20)
		reason = string.format("Таймер Дома: %d с", left)
	elseif actionId == "S2_TIME_MINUS" then
		local left = CabinMinigameService.AdjustTime(-20)
		reason = string.format("Таймер Дома: %d с", left)
	elseif actionId == "S2_A3" then
		local left = CabinMinigameService.AdjustTime(-15)
		reason = string.format("Таймер Дома: %d с", left)
	elseif actionId == "S2_B1" then
		Workspace:SetAttribute(
			"Pult_HeatDelta",
			(tonumber(Workspace:GetAttribute("Pult_HeatDelta")) or 0) - 10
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
		ok = restartStage(host, CabinMinigameService.Abort, CabinMinigameService.StartRound)

	-- Этап 3: Архив #66
	elseif actionId == "S3_A1" then
		NoiseService.Reset()
		ArchiveMonsterService.Stun(12)
	elseif actionId == "S3_DISTRACT" then
		ok = ArchiveMinigameService.DistractMonster()
		reason = if ok
			then "Архивариус отвлечён в дальний угол"
			else "Архив не активен"
	elseif actionId == "S3_STUN" then
		ArchiveMonsterService.Stun(8)
		reason = "Архивариус оглушён на 8 с"
	elseif actionId == "S3_RELOCATE" then
		ArchiveMonsterService.ResetToFarWaypoint()
		reason = "Архивариус перенесён на дальнюю точку"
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
		ok = restartStage(host, ArchiveMinigameService.Abort, ArchiveMinigameService.StartRound)

	-- Этап 4: Реактор №66
	elseif actionId == "S4_A1" then
		local restored = 0
		for _, p in ipairs(Players:GetPlayers()) do
			if p:GetAttribute("IsSpectatorHost") ~= true then
				ItemService.RestoreBattery(p)
				restored += 1
			end
		end
		reason = string.format("Фонари заряжены (%d)", restored)
	elseif actionId == "S4_A2" then
		ok = RadioTowerMinigameService.StunActiveMonster(8)
		reason = if ok
			then "Монстр Реактора оглушён на 8 с"
			else "Нет активного монстра в зоне"
	elseif actionId == "S4_A3" then
		ok = RadioTowerMinigameService.DelayHazard(12)
		reason = if ok
			then "Угроза Реактора сдвинута на 12 с"
			else "Реактор не активен"
	elseif actionId == "S4_B1" then
		ok = RadioTowerMinigameService.EvacuateSafe()
		reason = if ok
			then "Полевая пара эвакуирована в Хаб"
			else "Сейчас никто не в зоне"
	elseif actionId == "S4_B2" then
		RadioTowerMinigameService.DebugCompleteCurrentZone()
		reason = "Текущая зона Реактора закрыта"
	elseif actionId == "S4_C1" then
		if RadioTowerMinigameService.IsActive() then
			RadioTowerMinigameService.ForceComplete()
		else
			GameStateService.MarkStageCompleted(3)
		end
	elseif actionId == "S4_C2" then
		ok = restartStage(
			host,
			RadioTowerMinigameService.Abort,
			RadioTowerMinigameService.StartRound
		)

	-- Этап 5: Босс №66
	elseif actionId == "S5_DELAY_ATTACK" then
		ok = Boss66Service.DelayNextAttack(8)
		reason = if ok
			then "Следующая атака Босса отложена на +8 с"
			else "Бой с Боссом не активен"
	elseif actionId == "S5_RESTART_PHASE" then
		ok = Boss66Service.RestartCurrentPhase()
		reason = if ok
			then "Фаза Босса перезапущена"
			else "Бой с Боссом не активен"
	end

	if ok then
		_lastActionUse[actionId] = now
		_stageActionUses[actionId] = (_stageActionUses[actionId] or 0) + 1
		addLog(string.format("[%s] %s", meta.Code, reason))
		setFeedback(host, true, "OK", reason)
		if meta.Troll == true and _invisibleHand and meta.KioskComment ~= nil then
			sendKioskVoice(meta.KioskComment, meta.KioskEmotion or "KioskSmug", targets, false)
		end
	else
		setFeedback(host, false, "UNAVAILABLE", reason)
	end
end

local function liveMonster(): BasePart?
	if Boss66Service.IsActive() then
		return nil
	end
	if ArchiveMinigameService.IsActive() then
		return ArchiveMonsterService.DriveRoot()
	end
	if CabinMinigameService.IsActive() then
		return CabinMonsterService.DriveRoot()
	end
	if RadioTowerMinigameService.IsActive() then
		return RadioTowerMinigameService.DriveRoot()
	end
	if WarehouseMinigameService.IsActive() then
		return MonsterService.DriveRoot()
	end
	return nil
end

-- Only include combat feedback in the controlling observer's existing snapshot.
local function driveStatus(stage: number): (string, number)
	if stage == 1 then
		return MonsterService.DriveStatus()
	elseif stage == 2 then
		return CabinMonsterService.DriveStatus()
	elseif stage == 3 then
		return ArchiveMonsterService.DriveStatus()
	elseif stage == 4 then
		return RadioTowerMinigameService.DriveStatus()
	end
	return "Busy", 0
end

local function releaseDrive()
	local host = Drive.owner()
	if not host then
		return
	end
	Drive.finish()
	clearHostFocus(host)
	_observeModeByHost[host.UserId] = "Off"
end

local function directorAllowed(host: Player): boolean
	return host:GetAttribute("IsSpectatorHost") == true
		and (
			PultConfig.IsAdminPlayer(host) or (RunService:IsStudio() and observerId == host.UserId)
		)
end

local function driveTick()
	local host = Drive.owner()
	if not host then
		return
	end
	local part = liveMonster()
	if
		not part
		or not part:IsDescendantOf(Workspace)
		or not Drive.matches(part)
		or not directorAllowed(host)
		or Drive.expired()
		or RoundClock.IsPaused()
	then
		releaseDrive()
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

	if actionId == "DRIVE_INPUT" then
		Drive.input(player, args.Id, args.Move, args.Strike)
		return
	elseif actionId == "DRIVE_STOP" then
		if player == Drive.owner() and args.Id == Drive.token() then
			releaseDrive()
		end
		return
	elseif actionId == "DRIVE_START" then
		local part = liveMonster()
		if
			not directorAllowed(player)
			or not part
			or not part.Parent
			or args.Model ~= part.Parent.Name
			or Drive.owner()
			or RoundClock.IsPaused()
		then
			setFeedback(
				player,
				false,
				actionId,
				"Нужны активный монстр и режим наблюдателя"
			)
			return
		end
		destroyTempFocusPart(player.UserId)
		_observeModeByHost[player.UserId] = "Off"
		player:SetAttribute("ObservingUserId", nil)
		setHostFocusPart(player, part)
		Drive.begin(player, part)
		broadcastSnapshotToHosts()
		return
	elseif actionId == "DIRECT_BOSS" then
		if
			directorAllowed(player)
			and typeof(args.Name) == "string"
			and typeof(args.Phase) == "number"
		then
			local ok = Boss66Service.QueueAttack(args.Name, args.Phase)
			setFeedback(
				player,
				ok,
				actionId,
				if not ok
					then "Сейчас атака недоступна"
					elseif args.Name == "" then "Обычная очередь"
					else "Следующая атака выбрана"
			)
			broadcastSnapshotToHosts()
		end
		return
	end
	if
		player == Drive.owner()
		and (
			actionId:sub(1, 4) == "OBS_"
			or actionId:sub(1, 4) == "REH_"
			or actionId == "SYS_NEXT_CAMERA"
			or actionId == "G_RESET_SHIFT"
			or actionId == "G_PAUSE"
		)
	then
		releaseDrive()
	end

	-- Observation commands (never physically teleport host!)
	if actionId == "SYS_NEXT_CAMERA" then
		if os.clock() - _lastSwitch > 0.25 then
			_lastSwitch = os.clock()
			if observerId == nil then
				observerId = player.UserId
			end
			followCrew(true)
			setFeedback(
				player,
				true,
				"OBS_NEXT",
				"Переключена камера наблюдения"
			)
		end
	elseif actionId == "OBS_PLAYER" then
		local uid = tonumber(args.UserId)
		if uid ~= nil then
			observerId = player.UserId
			followCrew(false, uid)
			local t = Players:GetPlayerByUserId(uid)
			setFeedback(
				player,
				t ~= nil,
				"OBS_PLAYER",
				if t ~= nil
					then "Наблюдение: " .. getRoleDisplay(t)
					else "Игрок не найден"
			)
		end
	elseif actionId == "OBS_LOCATION" then
		local locId = args.LocationId
		local found: PultConfig.LocationCameraDef? = nil
		for _, loc in ipairs(PultConfig.LocationCameras) do
			if loc.Id == locId then
				found = loc
				break
			end
		end
		if found ~= nil then
			_observeModeByHost[player.UserId] = "Location"
			player:SetAttribute("ObservingUserId", nil)
			local focusPart = getOrCreateTempFocusPart(player, found.Position)
			setHostFocusPart(player, focusPart)
			local targetPos = found.Position
			task.spawn(function()
				pcall(function()
					player:RequestStreamAroundAsync(targetPos)
				end)
			end)
			setFeedback(player, true, "OBS_LOC", "Камера: " .. found.Label)
		end
	elseif actionId == "OBS_FREECAM_FOCUS" then
		local pos = args.Position
		if typeof(pos) == "Vector3" then
			local now = os.clock()
			if now - (_lastFocusUpdateByHost[player.UserId] or 0) >= 0.45 then
				_lastFocusUpdateByHost[player.UserId] = now
				_observeModeByHost[player.UserId] = "FreeCam"
				local fp = getOrCreateTempFocusPart(player, pos)
				setHostFocusPart(player, fp)
			end
		end
		return
	elseif actionId == "OBS_CLEAR" then
		_observeModeByHost[player.UserId] = "Off"
		player:SetAttribute("ObservingUserId", nil)
		clearHostFocus(player)
		destroyTempFocusPart(player.UserId)
		setFeedback(player, true, "OBS_CLEAR", "Возврат к камере ведущего")

	-- Role / shift setup
	elseif actionId == "SYS_ROLE" then
		local uid = tonumber(args.UserId)
		local target = if uid ~= nil then Players:GetPlayerByUserId(uid) else nil
		if target == nil or target:GetAttribute("IsSpectatorHost") then
			setFeedback(
				player,
				false,
				"ROLE_SKIP",
				"Нельзя сменить роль наблюдателя"
			)
			return
		end
		local wanted = args.Role
		if typeof(wanted) == "string" and PultConfig.Roles[wanted :: PultConfig.StoryRoleId] then
			assignRole(target, wanted :: PultConfig.StoryRoleId)
			addLog(string.format("Роль %s -> %s", target.DisplayName, wanted))
			setFeedback(player, true, "ROLE_SET", target.DisplayName .. " → " .. wanted)
		else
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
			local nextRole = PultConfig.RoleOrder[nextIdx]
			assignRole(target, nextRole)
			addLog(string.format("Роль %s -> %s", target.DisplayName, nextRole))
			setFeedback(player, true, "ROLE_SET", target.DisplayName .. " → " .. nextRole)
		end
	elseif actionId == "SYS_AUTO_ROLES" then
		autoAssignRoles()
		addLog("Авто-раздача ролей")
		setFeedback(player, true, "ROLES_AUTO", "Роли распределены")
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
		setFeedback(
			player,
			true,
			"SOUND_CHECK",
			"Запрос проверки связи отправлен"
		)
	elseif actionId == "SYS_START" then
		if not RoundLifecycle.IsIdle() then
			setFeedback(player, false, "BUSY", "Сейчас уже идёт раунд")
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
			setFeedback(
				player,
				false,
				"NO_CREW",
				"Нет игроков вне режима наблюдателя. Для соло-проверки включите режим «Я играю» в разделе 9."
			)
			addLog("Старт отклонён: нет активных игроков")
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
		setFeedback(
			player,
			true,
			"STARTED",
			"Смена запущена с этапа " .. tostring(startStage)
		)
	elseif actionId == "SYS_MIDNIGHT" then
		local sec = tonumber(args.Seconds)
		if sec and sec >= 0 and sec <= 86400 and (_clockHost == nil or _clockHost == player) then
			_clockHost = player
			local now = os.time()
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
		setFeedback(player, true, "SCREAMER", "Скримеры: " .. nextMode)

	-- Emergency & crew
	elseif actionId == "G_PAUSE" then
		local nextPaused = not RoundClock.IsPaused()
		setPaused(nextPaused)
		setFeedback(
			player,
			true,
			"PAUSE",
			if nextPaused then "Пауза включена" else "Игра продолжена"
		)
	elseif actionId == "G_PANIC" then
		for _, p in ipairs(Players:GetPlayers()) do
			if p:GetAttribute("IsSpectatorHost") == true then
				continue
			end
			resurrectAllStates(p)
		end
		NoiseService.Reset()
		MonsterService.Stun(15)
		CabinMonsterService.Stun(15)
		ArchiveMonsterService.Stun(15)
		RadioTowerMinigameService.StunActiveMonster(15)
		Boss66Service.DelayNextAttack(12)
		addLog("АВАРИЙНОЕ СПАСЕНИЕ КОМАНДЫ")
		setFeedback(
			player,
			true,
			"PANIC",
			"Все игроки восстановлены, монстры оглушены"
		)
	elseif actionId == "G_TOKENS" then
		local delta = tonumber(args.Delta) or 50
		local uid = tonumber(args.UserId)
		if uid ~= nil then
			local target = Players:GetPlayerByUserId(uid)
			if target ~= nil and target:GetAttribute("IsSpectatorHost") ~= true then
				EconomyService.AddTokens(target, delta)
				addLog(string.format("%+d тал.: %s", delta, target.DisplayName))
				setFeedback(
					player,
					true,
					"TOKENS",
					string.format("%s: %+d талонов", target.DisplayName, delta)
				)
			end
		else
			for _, p in ipairs(Players:GetPlayers()) do
				if p:GetAttribute("IsSpectatorHost") ~= true then
					EconomyService.AddTokens(p, delta)
				end
			end
			addLog(string.format("%+d талонов всем", delta))
			setFeedback(
				player,
				true,
				"TOKENS",
				string.format("Всем выдано %+d талонов", delta)
			)
		end
	elseif actionId == "G_REVIVE" then
		local uid = tonumber(args.UserId)
		if uid ~= nil then
			local target = Players:GetPlayerByUserId(uid)
			if target ~= nil and target:GetAttribute("IsSpectatorHost") ~= true then
				resurrectAllStates(target)
				addLog("Воскрешён: " .. getRoleDisplay(target))
				setFeedback(
					player,
					true,
					"REVIVE",
					"Воскрешён: " .. getRoleDisplay(target)
				)
			else
				setFeedback(player, false, "NO_TARGET", "Игрок не найден")
			end
		else
			local cnt = 0
			for _, p in ipairs(Players:GetPlayers()) do
				if p:GetAttribute("IsSpectatorHost") ~= true then
					resurrectAllStates(p)
					cnt += 1
				end
			end
			addLog("Воскрешены все (" .. tostring(cnt) .. ")")
			setFeedback(
				player,
				true,
				"REVIVE_ALL",
				"Воскрешено игроков: " .. tostring(cnt)
			)
		end
	elseif actionId == "G_UNSTUCK" then
		local uid = tonumber(args.UserId)
		local target = if uid ~= nil then Players:GetPlayerByUserId(uid) else nil
		if target ~= nil and target:GetAttribute("IsSpectatorHost") ~= true then
			unstuckPlayer(target)
			addLog("Вытащен из застревания: " .. getRoleDisplay(target))
			setFeedback(
				player,
				true,
				"UNSTUCK",
				"Возвращён в безопасную точку этапа: "
					.. getRoleDisplay(target)
			)
		else
			setFeedback(player, false, "NO_TARGET", "Выберите участника")
		end
	elseif actionId == "G_RECOVER_CLIENT" then
		local uid = tonumber(args.UserId)
		local target = if uid ~= nil then Players:GetPlayerByUserId(uid) else nil
		sendRecoverToPlayer(target)
		addLog(
			"Сброс UI/камеры/фейда: "
				.. (if target ~= nil then getRoleDisplay(target) else "все")
		)
		setFeedback(
			player,
			true,
			"RECOVER",
			"Камера, управление и экраны восстановлены ("
				.. (if target ~= nil then getRoleDisplay(target) else "всем")
				.. ")"
		)
	elseif actionId == "G_RECOVER_TRANSITION" then
		ElevatorService.Abort()
		sendRecoverToPlayer(nil)
		addLog("Аварийный сброс лифта и переходов")
		setFeedback(player, true, "RECOVER_TR", "Лифт и затемнения сброшены")
	elseif actionId == "G_REPLAY_TRAP" then
		local ok = Boss66Service.AdminReplayTrapCutscene(player)
		addLog(
			if ok
				then "Повтор катсцены ловушки"
				else "Ошибка повтора катсцены"
		)
		setFeedback(
			player,
			ok,
			"REPLAY_TRAP",
			if ok
				then "Катсцена ловушки запущена"
				else "Нет активного игрока для катсцены"
		)
	elseif actionId == "G_BOSS_RESTART_PHASE" then
		local ok = Boss66Service.RestartCurrentPhase()
		addLog(
			if ok
				then "Перезапуск фазы Босса"
				else "Босс не активен"
		)
		setFeedback(
			player,
			ok,
			"BOSS_PHASE",
			if ok
				then "Текущая фаза Босса перезапущена"
				else "Бой с Боссом не активен"
		)
	elseif actionId == "G_TP_TO_HOST" then
		if Workspace:GetAttribute("ElevatorDestination") then
			setFeedback(
				player,
				false,
				"ELEVATOR",
				"Идёт лифт — ТП заблокирован"
			)
			return
		end
		local uid = tonumber(args.UserId)
		local target = if uid ~= nil then Players:GetPlayerByUserId(uid) else nil
		local hChar = player.Character
		local hRoot = if hChar ~= nil then hChar:FindFirstChild("HumanoidRootPart") else nil
		if
			target ~= nil
			and target:GetAttribute("IsSpectatorHost") ~= true
			and target.Character ~= nil
			and hRoot ~= nil
			and hRoot:IsA("BasePart")
		then
			target.Character:PivotTo(hRoot.CFrame * CFrame.new(0, 0, -4))
			addLog("ТП к хосту: " .. getRoleDisplay(target))
			setFeedback(
				player,
				true,
				"TP_HOST",
				"Телепортирован к ведущему: " .. getRoleDisplay(target)
			)
		end
	elseif actionId == "G_RESET_SHIFT" then
		if Workspace:GetAttribute("Paused") == true then
			setPaused(false)
		end
		abortAllMinigames()
		Boss66Service.Abort()
		FinaleService.CancelTrueCelebration()
		_finaleStarted = false
		_rehearsalUntil = 0
		Workspace:SetAttribute("ShiftStarted", false)
		GameStateService.SetPhase("Lobby")
		ReviveService.ResetAllToHub()
		sendRecoverToPlayer(nil)
		addLog("ПОЛНЫЙ СБРОС СМЕНЫ В ЛОББИ")
		setFeedback(player, true, "RESET", "Смена сброшена в Лобби")

	-- Finale controls
	elseif actionId == "G_FINALE_NOW" then
		startFinale(false)
		setFeedback(player, true, "FINALE", "Переход в ложный финал")
	elseif actionId == "G_FINALE_SALUTE" or actionId == "FIN_LAUNCH_SALUTE" then
		FinaleService.ForceFinishCards()
		addLog("Запущен салют и F_FN09")
		setFeedback(player, true, "SALUTE", "Салют и F_FN09 запущены")
	elseif actionId == "FIN_HOLD_SALUTE" then
		local held = args.Held == true
		FinaleService.SetSaluteHold(held)
		addLog(
			if held
				then "Салют придержан"
				else "Удержание салюта снято"
		)
		setFeedback(
			player,
			true,
			"SALUTE_HOLD",
			if held
				then "Салют ждёт команды ведущего"
				else "Салют разрешён по закрытию открыток"
		)
	elseif actionId == "FIN_UNLOCK_GIFTS" then
		local ok = FinaleService.UnlockGiftsNow()
		setFeedback(
			player,
			ok,
			"FIN_UNLOCK",
			if ok
				then "Подарки разблокированы"
				else "Истинный финал не активен"
		)
	elseif actionId == "FIN_REPLAY_CELEBRATION" then
		local ok = FinaleService.ReplayCelebration()
		addLog(
			if ok
				then "Повтор финального салюта"
				else "Истинный финал не активен"
		)
		setFeedback(
			player,
			ok,
			"FIN_REPLAY",
			if ok
				then "Праздничный салют перезапущен"
				else "Истинный финал не активен"
		)
	elseif actionId == "FIN_RETURN_ROOM" then
		local ok = FinaleService.ReturnAllToTrueFinale()
		setFeedback(
			player,
			ok,
			"FIN_ROOM",
			if ok
				then "Команда собрана в TrueFinaleRoom"
				else "Комната финала не найдена"
		)
	elseif actionId == "G_REHEARSE" then
		startFinale(true)

	-- Balance
	elseif actionId == "BAL_PRESSURE" then
		local delta = tonumber(args.Delta) or 0
		setPressureLevel(_pressureLevel + delta)
		setFeedback(player, true, "PRESSURE", PultConfig.PressureLevels[_pressureLevel].Label)
	elseif actionId == "BAL_SET" then
		if typeof(args.Name) == "string" and typeof(args.Value) == "number" then
			setBalanceValue(args.Name, args.Value, _smoothBalance)
			addLog(string.format("Баланс %s = %.2f", args.Name, args.Value))
			setFeedback(player, true, "BAL_SET", string.format("%s = %.2f", args.Name, args.Value))
		end
	elseif actionId == "BAL_RESET" then
		if typeof(args.Name) == "string" then
			local def = PultConfig.BalanceDefs[args.Name]
			if def ~= nil then
				setBalanceValue(args.Name, def.Default, false)
				setFeedback(player, true, "BAL_RESET", def.Label .. " сброшен")
			end
		end
	elseif actionId == "BAL_UNDO" then
		local last = table.remove(_balanceUndo)
		if last ~= nil then
			_smoothTokens[last.Name] = {}
			Workspace:SetAttribute("Bal_" .. last.Name, last.Value)
			addLog("Отмена баланса: " .. last.Name)
			setFeedback(player, true, "BAL_UNDO", "Откат параметра " .. last.Name)
		else
			setFeedback(player, false, "BAL_EMPTY", "История изменений пуста")
		end
	elseif actionId == "BAL_TOGGLE_AUTO" then
		_autoDirector = not _autoDirector
		Workspace:SetAttribute("AutoDirector", _autoDirector)
	elseif actionId == "BAL_TOGGLE_SMOOTH" then
		_smoothBalance = not _smoothBalance
		Workspace:SetAttribute("SmoothBalance", _smoothBalance)

	-- Voiceover (27 manual lines + custom text)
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
			setFeedback(
				player,
				false,
				"VOICE_UNKNOWN",
				"Неизвестный ID реплики: " .. tostring(voiceId)
			)
			return
		end
		local force = args.Force == true
		if not force then
			if Workspace:GetAttribute("Boss66CutsceneActive") == true then
				setFeedback(
					player,
					false,
					"CUTSCENE_BUSY",
					"Идёт катсцена Босса — ручная реплика заблокирована, чтобы не сбить тайминги"
				)
				return
			end
			if entry.SceneOnly == "Cabin" and not CabinMinigameService.IsActive() then
				setFeedback(
					player,
					false,
					"SCENE_LOCK",
					"Реплика "
						.. voiceId
						.. " доступна только во время Дома"
				)
				return
			end
			if
				entry.SceneOnly == "FakeFinale"
				and (
					GameStateService.GetCurrentPhase() ~= "Finale"
					or Workspace:GetAttribute("TrueFinaleActive") == true
					or Workspace:GetAttribute("Boss66ArenaActive") == true
				)
			then
				setFeedback(
					player,
					false,
					"SCENE_LOCK",
					"Реплика "
						.. voiceId
						.. " доступна только в ложном финале до ловушки"
				)
				return
			end
			if entry.Kind == "Quip" and DialogueService.IsStoryOrAlertBusy() then
				local av = DialogueService.GetActiveVoiceInfo()
				local rem = if av ~= nil then math.max(0.5, av.EndsAt - os.clock()) else 0
				setFeedback(
					player,
					false,
					"STORY_BUSY",
					string.format(
						"Сейчас идёт сюжетная реплика (осталось %.1f с) — шутка отложена",
						rem
					)
				)
				return
			end
			local nowClock = os.clock()
			local clipCd = if entry.Kind == "Quip" then 2.5 else 6.0
			if (_lastVoiceIdUse[voiceId] or 0) + clipCd > nowClock then
				local left = math.ceil((_lastVoiceIdUse[voiceId] + clipCd) - nowClock)
				setFeedback(
					player,
					false,
					"VOICE_CD",
					string.format(
						"Повтор %s будет доступен через %d с",
						voiceId,
						left
					)
				)
				return
			end
			if entry.Kind == "Quip" and (_lastQuipVoiceAt + 12) > nowClock then
				local left = math.ceil((_lastQuipVoiceAt + 12) - nowClock)
				setFeedback(
					player,
					false,
					"QUIP_CD",
					string.format(
						"Общая пауза между шутками: ещё %d с",
						left
					)
				)
				return
			end
		end

		local targets, _, targetName = resolveTargets(args.TargetUserId)
		local prio = if entry.Kind == "Scene"
			then DialogueService.Priority.Story
			elseif entry.Kind == "Help" then DialogueService.Priority.Hint
			else DialogueService.Priority.Reaction
		local ok = DialogueService.PlayVoice(voiceId, {
			Targets = targets,
			Priority = prio,
			Portrait = entry.Emotion,
			Large = args.Large == true,
			IsManual = true,
			DurationOverride = math.max(clipSpec.Duration + 0.7, 3.0),
			Force = force or entry.Kind ~= "Quip",
		})
		if ok then
			local nowClock = os.clock()
			_lastVoiceIdUse[voiceId] = nowClock
			if entry.Kind == "Quip" then
				_lastQuipVoiceAt = nowClock
			end
			table.insert(_voiceHistory, 1, {
				Id = voiceId,
				Title = entry.Title,
				TargetName = targetName,
				TimeStr = tostring(os.date("%H:%M:%S")),
			})
			while #_voiceHistory > 15 do
				table.remove(_voiceHistory)
			end
			addLog("Озвучка: " .. voiceId .. " → " .. targetName)
			setFeedback(
				player,
				true,
				"VOICE_OK",
				string.format("%s отправлена (%s)", voiceId, targetName)
			)
		else
			setFeedback(
				player,
				false,
				"VOICE_REJECTED",
				"DialogueService отклонил реплику (приоритет выше)"
			)
		end
	elseif actionId == "V_PRESET" then
		if DialogueService.IsStoryOrAlertBusy() then
			setFeedback(
				player,
				false,
				"STORY_BUSY",
				"Сейчас идёт сюжет/катсцена — текстовый подкол отложен"
			)
			return
		end
		local rawText = args.Text
		local emotion = (args.Emotion or "Kiosk") :: GameTypes.DialoguePortrait
		if typeof(rawText) == "string" and rawText ~= "" then
			local targets, single = resolveTargets(args.TargetUserId)
			local formatted = formatVoiceVariables(rawText, single)
			sendKioskVoice(formatted, emotion, targets, args.Large == true)
			addLog("Подкол: " .. string.sub(formatted, 1, 24))
			setFeedback(
				player,
				true,
				"PRESET_OK",
				"Текстовая реплика отправлена"
			)
		end
	elseif actionId == "V_FREE" then
		if DialogueService.IsStoryOrAlertBusy() and args.Force ~= true then
			setFeedback(
				player,
				false,
				"STORY_BUSY",
				"Сейчас идёт сюжет/катсцена — текст отложен"
			)
			return
		end
		local rawText = args.Text
		local emotion = (args.Emotion or "Kiosk") :: GameTypes.DialoguePortrait
		if typeof(rawText) ~= "string" then
			return
		end
		local len = utf8.len(rawText)
		if len == nil or len == 0 or len > 80 then
			setFeedback(
				player,
				false,
				"TEXT_LEN",
				"Текст пуст или длиннее 80 символов"
			)
			return
		end
		local targets, single = resolveTargets(args.TargetUserId)
		local formatted = formatVoiceVariables(rawText, single)
		task.spawn(function()
			local ok, filterObj = pcall(function()
				return TextService:FilterStringAsync(formatted, player.UserId)
			end)
			if not ok or filterObj == nil then
				setFeedback(
					player,
					false,
					"FILTER_ERR",
					"Фильтр Roblox отклонил текст"
				)
				return
			end
			local ok2, safe = pcall(function()
				return filterObj:GetNonChatStringForBroadcastAsync()
			end)
			if ok2 and typeof(safe) == "string" and safe ~= "" then
				sendKioskVoice(safe, emotion, targets, args.Large == true)
				addLog("Свой текст: " .. string.sub(safe, 1, 22))
				setFeedback(player, true, "FREE_OK", "Свой текст отправлен")
			else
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
				setFeedback(
					player,
					sentAny,
					"FREE_CHAT",
					if sentAny
						then "Отправлено через чат-фильтр"
						else "Ошибка фильтра Roblox"
				)
			end
		end)
	elseif actionId == "V_MUTE" or actionId == "V_CANCEL_OWN" then
		DialogueService.CancelAll("AdminMute")
		addLog("Речь остановлена")
		setFeedback(player, true, "MUTE", "Активная речь отменена")

	-- Owner-only Live Rehearsal & Single-Account Diagnostic Mode
	elseif string.sub(actionId, 1, 4) == "REH_" then
		if not isRealAdmin(player) then
			return
		end
		if actionId == "REH_TOGGLE_PLAY_MODE" then
			local playMode = args.Play == true
			player:SetAttribute("OwnerRehearsalPlay", playMode)
			if playMode then
				if observerId == player.UserId then
					clearHostFocus(player)
					observerId = nil
				end
				player:SetAttribute("IsSpectatorHost", false)
				player:SetAttribute("ObservingUserId", nil)
				assignRole(player, "Alisa")
				addLog("РЕПЕТИЦИЯ: владелец играет (соло)")
				setFeedback(
					player,
					true,
					"REH_PLAY",
					"Режим проверки: вы участвуете как игрок (Алиса)"
				)
			else
				setObserverPlayer(player)
				addLog(
					"РЕПЕТИЦИЯ: владелец вернулся в наблюдатели"
				)
				setFeedback(
					player,
					true,
					"REH_OBS",
					"Режим смены: вы снова наблюдатель (3+1)"
				)
			end
		elseif actionId == "REH_LAUNCH_STAGE" then
			local stageNum = math.clamp(math.floor(tonumber(args.Stage) or 1), 1, 4)
			if Workspace:GetAttribute("Paused") == true then
				setPaused(false)
			end
			abortAllMinigames()
			Boss66Service.Abort()
			FinaleService.CancelTrueCelebration()
			_finaleStarted = false
			Workspace:SetAttribute("ShiftStarted", true)
			local okStart = false
			local errMsg = ""
			if stageNum == 1 then
				GameStateService.SetPhase("Act1")
				okStart = WarehouseMinigameService.StartRound(player)
				errMsg =
					"Не удалось запустить Склад (проверьте, что вы не наблюдатель)"
			elseif stageNum == 2 then
				GameStateService.MarkStageCompleted(1)
				GameStateService.SetPhase("Act2")
				local ok, e = CabinMinigameService.StartRound(player)
				okStart = ok
				errMsg = tostring(e or "")
			elseif stageNum == 3 then
				GameStateService.MarkStageCompleted(1)
				GameStateService.MarkStageCompleted(2)
				GameStateService.SetPhase("Act3")
				local ok, e = ArchiveMinigameService.StartRound(player)
				okStart = ok
				errMsg = tostring(e or "")
			elseif stageNum == 4 then
				GameStateService.MarkStageCompleted(1)
				GameStateService.MarkStageCompleted(2)
				GameStateService.SetRadioTowerCode("6699")
				Workspace:SetAttribute("RadioTowerUnlocked", true)
				GameStateService.SetPhase("Act3")
				local ok, e = RadioTowerMinigameService.StartRound(player)
				okStart = ok
				errMsg = tostring(e or "")
			end
			addLog(
				if okStart
					then "Репетиция: запуск этапа " .. tostring(stageNum)
					else "Репетиция: ошибка запуска"
			)
			setFeedback(
				player,
				okStart,
				"REH_STAGE",
				if okStart then "Запущен этап " .. tostring(stageNum) else errMsg
			)
		elseif actionId == "REH_LAUNCH_TRAP" then
			abortAllMinigames()
			local ok = Boss66Service.AdminReplayTrapCutscene(player)
			setFeedback(
				player,
				ok,
				"REH_TRAP",
				if ok
					then "Запущена катсцена ловушки"
					else "Включите режим «Я играю» или дождитесь участников"
			)
		elseif actionId == "REH_LAUNCH_BOSS" then
			abortAllMinigames()
			local ok = Boss66Service.AdminStartFightDirect(player)
			setFeedback(
				player,
				ok,
				"REH_BOSS",
				if ok
					then "Бой с Боссом №66 запущен"
					else "Включите режим «Я играю» (нет активных участников)"
			)
		elseif actionId == "REH_LAUNCH_TRUE_FINALE" then
			abortAllMinigames()
			Boss66Service.Abort()
			GameStateService.SetPhase("Finale")
			FinaleService.StartTrueCelebration()
			setFeedback(player, true, "REH_FINALE", "Истинный финал запущен")
		elseif actionId == "REH_SIM_COOP" then
			local ok = false
			local msg = "Нет активной сцены с кооп-механикой"
			if Boss66Service.IsActive() then
				ok, msg = Boss66Service.AdminSimulateCoopNode(player)
			elseif WarehouseMinigameService.IsActive() then
				ok, msg = WarehouseMinigameService.SimulateCoopHelper(player)
			elseif RadioTowerMinigameService.IsActive() then
				ok, msg = RadioTowerMinigameService.SimulateCoopHelper(player)
			elseif Workspace:GetAttribute("TrueFinaleActive") == true then
				ok, msg = FinaleService.AdminSimulateOpenCloseAllCards()
			end
			addLog("Кооп-сим: " .. msg)
			setFeedback(player, ok, "REH_SIM", msg)
		end
	else
		handleStageAction(player, actionId, args)
	end

	broadcastSnapshotToHosts()
end

local function buildObjectivesSummary(stage: number): (string, string)
	if Boss66Service.IsActive() then
		local bs = Boss66Service.GetAdminState()
		return string.format("Босс №66 · Фаза %d/3", bs.Phase),
			string.format(
				"ОЗ %d/%d · Узлы %d/%d · Реле %d/%d",
				bs.Hp,
				bs.MaxHp,
				bs.NodesDone,
				bs.NodesNeeded,
				bs.RelaysDone,
				bs.RelaysNeeded
			)
	end
	if Workspace:GetAttribute("TrueFinaleActive") == true then
		local fs = FinaleService.GetAdminState()
		return "Истинный финал · Открытки",
			if fs.SaluteTriggered
				then "Салют запущен"
				elseif fs.AllClosedReady then "Все закрыли — ждёт салюта"
				elseif fs.GiftsUnlocked then "Подарки открыты для чтения"
				else "Идёт поздравление Дежурного"
	end
	if GameStateService.GetCurrentPhase() == "Finale" then
		return "Ложный финал",
			"Игроки осматривают подарок под ёлкой"
	end
	if stage == 1 and WarehouseMinigameService.IsActive() then
		local ws = WarehouseMinigameService.GetAdminState()
		return "Склад #66 · Доставка груза",
			string.format(
				"Грузов %d/%d · Жизней %d/%d",
				ws.Delivered,
				ws.TargetDeliveries,
				ws.Lives,
				ws.MaxLives
			)
	elseif stage == 2 and CabinMinigameService.IsActive() then
		local cs = CabinMinigameService.GetAdminState()
		return "Дом #66 · Оборона до рассвета",
			string.format(
				"Осталось %d с · Печь %d%% · Кот %d%%",
				cs.TimeLeft,
				cs.Heat,
				cs.CatHunger
			)
	elseif stage == 3 and ArchiveMinigameService.IsActive() then
		local ars = ArchiveMinigameService.GetAdminState()
		return "Архив #66 · Поиск кода",
			string.format(
				"Улик %d/%d · В шкафах %d",
				ars.FoundCount,
				ars.CluesTotal,
				ars.LockersOccupied
			)
	elseif stage == 4 and RadioTowerMinigameService.IsActive() then
		local rs = RadioTowerMinigameService.GetAdminState()
		return "Реактор №66 · " .. tostring(rs.ActiveZone or rs.Phase),
			string.format("Зон закрыто %d/%d", rs.CompletedCount, rs.TotalZones)
	end
	return "Лобби / Ожидание",
		"Команда готовится к запуску этапа"
end

local function buildThreatState(): string
	if Boss66Service.IsActive() then
		local bs = Boss66Service.GetAdminState()
		if bs.Stunned then
			return "Босс: ОГЛУШЁН"
		elseif bs.ActiveAttack ~= "" then
			return "Босс: " .. bs.ActiveAttack
		end
		return string.format("Босс: атака через %d с", bs.NextAttackIn)
	elseif WarehouseMinigameService.IsActive() then
		return "Петрович: " .. tostring(MonsterService.GetState())
	elseif CabinMinigameService.IsActive() then
		return "Монстр Дома: " .. tostring(CabinMonsterService.GetState())
	elseif ArchiveMinigameService.IsActive() then
		return "Архивариус: " .. tostring(ArchiveMonsterService.GetState())
	elseif RadioTowerMinigameService.IsActive() then
		local rs = RadioTowerMinigameService.GetAdminState()
		if rs.MonsterName ~= nil then
			return tostring(rs.MonsterName)
				.. (
					if rs.MonsterStunRemaining > 0
						then string.format(" (стан %d с)", rs.MonsterStunRemaining)
						else ""
				)
		end
		return "Реактор: в Хабе"
	end
	return "Спокойно"
end

local function buildStageDetail(stage: number): { [string]: any }
	if stage == 1 then
		return WarehouseMinigameService.GetAdminState()
	elseif stage == 2 then
		return CabinMinigameService.GetAdminState()
	elseif stage == 3 then
		return ArchiveMinigameService.GetAdminState()
	elseif stage == 4 then
		return RadioTowerMinigameService.GetAdminState()
	elseif stage == 5 then
		return Boss66Service.GetAdminState()
	end
	return {}
end

local function buildSnapshotFor(host: Player): { [string]: any }
	local nextStage = detectActiveStage()
	if nextStage ~= _prevTrackedStage then
		_prevTrackedStage = nextStage
		_stageStartedAt = os.clock()
	end
	_activeStage = nextStage

	local playersInfo = {}
	local now = os.clock()
	for _, p in ipairs(Players:GetPlayers()) do
		local char = p.Character
		local hum = if char ~= nil then char:FindFirstChildOfClass("Humanoid") else nil
		local isSpec = p:GetAttribute("IsSpectatorHost") == true
		local cabinDead = p:GetAttribute("CabinDead") == true
		local archiveDead = p:GetAttribute("ArchiveDead") == true
		local downed = p:GetAttribute("IsDowned") == true
		local alive = not isSpec
			and not cabinDead
			and not archiveDead
			and not downed
			and hum ~= nil
			and hum.Health > 0
		local tokens = p:GetAttribute("Tokens") or 0
		table.insert(playersInfo, {
			UserId = p.UserId,
			Name = p.Name,
			DisplayName = p.DisplayName,
			Role = p:GetAttribute("StoryRole"),
			IsSpectator = isSpec,
			Alive = alive,
			Downed = downed,
			CabinDead = cabinDead,
			ArchiveDead = archiveDead,
			Ragdolled = RagdollService.IsRagdolled(p),
			Zone = p:GetAttribute("CurrentZone") or "Exterior",
			WarehouseRole = p:GetAttribute("WarehouseRole") or "",
			ReactorSubZone = p:GetAttribute("ReactorSubZone") or "",
			Health = if hum ~= nil then math.floor(hum.Health + 0.5) else 0,
			MaxHealth = if hum ~= nil then math.floor(hum.MaxHealth + 0.5) else 100,
			Tokens = tonumber(tokens) or 0,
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

	local voiceCdLeft: { [string]: number } = {}
	for _, entry in ipairs(PultConfig.ManualVoiceLines) do
		local last = _lastVoiceIdUse[entry.Id]
		if last ~= nil then
			local cd = if entry.Kind == "Quip" then 2.5 else 6.0
			local rem = cd - (now - last)
			if rem > 0 then
				voiceCdLeft[entry.Id] = math.ceil(rem)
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
	local quipCdLeft = math.max(0, math.ceil((_lastQuipVoiceAt + 12) - now))
	local objTitle, objProg = buildObjectivesSummary(_activeStage)
	local roundTime = if _stageStartedAt > 0 then math.floor(now - _stageStartedAt) else 0
	local monster = if directorAllowed(host) then liveMonster() else nil
	local driving = host == Drive.owner() and Drive.matches(monster)
	local driveState, driveDelay = "Move", 0
	if driving then
		driveState, driveDelay = driveStatus(_activeStage)
	end
	local fb = _lastFeedback[host.UserId]

	return {
		Kind = "Snapshot",
		MonsterName = if monster and monster.Parent then monster.Parent.Name else nil,
		DriveId = if driving then Drive.token() else nil,
		DriveRoot = if driving then monster else nil,
		DriveState = if driving then driveState else nil,
		DriveDelay = if driving then driveDelay else nil,
		ShiftStarted = Workspace:GetAttribute("ShiftStarted") == true,
		Paused = Workspace:GetAttribute("Paused") == true,
		Stage = _activeStage,
		Phase = GameStateService.GetCurrentPhase(),
		RoundTime = roundTime,
		Objectives = objTitle,
		ProgressText = objProg,
		ThreatState = buildThreatState(),
		StageDetail = buildStageDetail(_activeStage),
		FinaleStatus = FinaleService.GetAdminState(),
		TrueFinaleActive = Workspace:GetAttribute("TrueFinaleActive") == true,
		Boss66CutsceneActive = Workspace:GetAttribute("Boss66CutsceneActive") == true,
		OwnerRehearsalPlay = host:GetAttribute("OwnerRehearsalPlay") == true,
		IsSpectatorHost = host:GetAttribute("IsSpectatorHost") == true,
		ObserveMode = _observeModeByHost[host.UserId] or "Auto",
		ObservingUserId = host:GetAttribute("ObservingUserId"),
		ActiveVoice = if activeVoice ~= nil
			then {
				Id = activeVoice.Id,
				Text = activeVoice.Text,
				Actor = activeVoice.Actor,
				Priority = activeVoice.Priority,
				RemainingSec = math.max(0, math.ceil((activeVoice.EndsAt - now) * 10) / 10),
				IsManual = activeVoice.IsManual == true,
			}
			else nil,
		VoiceCooldowns = voiceCdLeft,
		VoiceHistory = table.clone(_voiceHistory),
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
		LastFeedback = fb,
	}
end

broadcastSnapshotToHosts = function()
	local stateEvt = RemoteNames.GetEvent(RemoteNames.Events.PultState)
	if stateEvt == nil then
		return
	end
	for _, p in ipairs(Players:GetPlayers()) do
		if isHost(p) then
			stateEvt:FireClient(p, buildSnapshotFor(p))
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
		local pTrove = Trove.new()
		_playerTroves[player] = pTrove

		pTrove:Connect(player.CharacterAdded, function(char: Model)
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

		pTrove:Connect(player:GetAttributeChangedSignal("IsDowned"), function()
			if player:GetAttribute("IsDowned") == true then
				_lastDownedAt = os.clock()
				_deathsByUser[player.UserId] = (_deathsByUser[player.UserId] or 0) + 1
				bumpNerves(player, 1)
			end
		end)
	end

	_trove:Connect(Players.PlayerRemoving, function(player: Player)
		if player == Drive.owner() then
			releaseDrive()
		end
		local pTrove = _playerTroves[player]
		if pTrove ~= nil then
			pTrove:Clean()
			_playerTroves[player] = nil
		end
		clearHostFocus(player)
		destroyTempFocusPart(player.UserId)
		_observeModeByHost[player.UserId] = nil
		_lastFeedback[player.UserId] = nil
		_lastFocusUpdateByHost[player.UserId] = nil
		if player.UserId == observerId then
			observerId = nil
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

	_trove:Connect(RunService.Heartbeat, driveTick)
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
	releaseDrive()
	for _, pTrove in pairs(_playerTroves) do
		pTrove:Clean()
	end
	table.clear(_playerTroves)
	for uid in pairs(_tempFocusPartByHost) do
		destroyTempFocusPart(uid)
	end
	_trove:Clean()
end

return PultService
