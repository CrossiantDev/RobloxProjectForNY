--!strict

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local SafeWait = require(ReplicatedStorage.Shared.Util.SafeWait)

local ArchiveMinigameService = require(script.Services.ArchiveMinigameService)
local ArchiveMonsterService = require(script.Services.ArchiveMonsterService)
local Boss66Service = require(script.Services.Boss66Service)
local DialogueService = require(script.Services.DialogueService)
local EconomyService = require(script.Services.EconomyService)
local ElevatorService = require(script.Services.ElevatorService)
local FuseBoxService = require(script.Services.FuseBoxService)
local FinaleService = require(script.Services.FinaleService)
local GameStateService = require(script.Services.GameStateService)
local InventoryService = require(script.Services.InventoryService)
local ItemService = require(script.Services.ItemService)
local CabinMonsterService = require(script.Services.CabinMonsterService)
local MonsterService = require(script.Services.MonsterService)
local NoiseService = require(script.Services.NoiseService)
local PultService = require(script.Services.PultService)
local RadioTowerHordeService = require(script.Services.RadioTowerHordeService)
local RadioTowerMinigameService = require(script.Services.RadioTowerMinigameService)
local RagdollService = require(script.Services.RagdollService)
local ReviveService = require(script.Services.ReviveService)
local CabinMinigameService = require(script.Services.CabinMinigameService)
local WarehouseMinigameService = require(script.Services.WarehouseMinigameService)
local ZoneService = require(script.Services.ZoneService)
local RadioTowerGreybox = require(script.Util.RadioTowerGreybox)

local function verifyModule(label: string, moduleInstance: Instance?)
	assert(
		moduleInstance ~= nil and moduleInstance:IsA("ModuleScript"),
		string.format("[Station66 Server] Модуль '%s' не найден", label)
	)
	local ok, result = pcall(require, moduleInstance :: any)
	assert(
		ok and result ~= nil,
		string.format(
			"[Station66 Server] Ошибка загрузки '%s': %s",
			label,
			tostring(result)
		)
	)
end

local function verifyDependencies()
	local packages = SafeWait.WaitForChildWarn(ReplicatedStorage, "Packages")
	assert(
		packages ~= nil,
		"[Station66 Server] Папка ReplicatedStorage.Packages не найдена"
	)

	local serverPackages = SafeWait.WaitForChildWarn(ServerScriptService, "Packages")
	assert(
		serverPackages ~= nil,
		"[Station66 Server] Папка ServerScriptService.Packages не найдена"
	)

	verifyModule("Trove", SafeWait.WaitForChildWarn(packages, "Trove"))
	verifyModule("Signal", SafeWait.WaitForChildWarn(packages, "Signal"))
	verifyModule("ZonePlus", SafeWait.WaitForChildWarn(packages, "ZonePlus"))
	verifyModule("ProfileStore", SafeWait.WaitForChildWarn(serverPackages, "ProfileStore"))
end

RemoteNames.EnsureRemotes()
verifyDependencies()

do
	local ok, result = pcall(RadioTowerGreybox.EnsureBuilt)
	if ok then
		print("[Station66 Server] RadioTowerStage готов")
	else
		warn(
			"[Station66 Server] Не удалось собрать RadioTowerStage: "
				.. tostring(result)
		)
	end
end

local services = {
	GameStateService,
	ElevatorService,
	InventoryService,
	EconomyService,
	DialogueService,
	PultService,
	ZoneService,
	NoiseService,
	RagdollService,
	ReviveService,
	MonsterService,
	CabinMonsterService,
	ArchiveMonsterService,
	RadioTowerHordeService,
	WarehouseMinigameService,
	CabinMinigameService,
	ArchiveMinigameService,
	RadioTowerMinigameService,
	ItemService,
	FuseBoxService,
	FinaleService,
	Boss66Service,
}

for _, service in ipairs(services) do
	service.Init()
end

for _, service in ipairs(services) do
	service.Start()
end

local startFn = RemoteNames.GetFunction(RemoteNames.Functions.RequestMinigameStart)
if startFn ~= nil then
	startFn.OnServerInvoke = function(player: Player, minigameId: unknown)
		if
			typeof(minigameId) ~= "string"
			or not GameStateService.CanUseEntrance(player, minigameId)
		then
			return {
				Success = false,
				Message = "После начала смены подойдите к входу на этап",
			}
		end
		if minigameId == "Sorting" or minigameId == "Warehouse" then
			local started = WarehouseMinigameService.StartRound(player)
			return { Success = started }
		elseif minigameId == "Boiler" or minigameId == "Cabin" then
			local started, msg = CabinMinigameService.StartRound(player)
			return { Success = started, Message = msg }
		elseif minigameId == "Archive" then
			local started, msg = ArchiveMinigameService.StartRound(player)
			return { Success = started, Message = msg }
		elseif minigameId == "RadioTower" then
			local started, msg = RadioTowerMinigameService.StartRound(player)
			return { Success = started, Message = msg }
		end
		return { Success = false, Message = "Миниигра пока недоступна" }
	end
end

local HOLD_REPAIR_KEYWORDS = { "repair", "valve", "panel", "window", "clue", "furnace" }
local _activeHoldPrompts: { [Player]: ProximityPrompt } = {}

local function classifyHoldAction(prompt: ProximityPrompt): string?
	if prompt.Name == "RevivePrompt" then
		return "ReviveKneel"
	end
	local node: Instance? = prompt
	local depth = 0
	while node ~= nil and depth < 5 do
		local lower = string.lower(node.Name)
		for _, kw in ipairs(HOLD_REPAIR_KEYWORDS) do
			if string.find(lower, kw, 1, true) ~= nil then
				return "RepairWork"
			end
		end
		node = node.Parent
		depth += 1
	end
	return nil
end

ProximityPromptService.PromptButtonHoldBegan:Connect(
	function(prompt: ProximityPrompt, player: Player)
		local action = classifyHoldAction(prompt)
		if action ~= nil then
			_activeHoldPrompts[player] = prompt
			player:SetAttribute("PlayerHoldAction", action)
		end
	end
)
ProximityPromptService.PromptButtonHoldEnded:Connect(
	function(prompt: ProximityPrompt, player: Player)
		if _activeHoldPrompts[player] == prompt then
			_activeHoldPrompts[player] = nil
			player:SetAttribute("PlayerHoldAction", nil)
		end
	end
)
Players.PlayerRemoving:Connect(function(player: Player)
	_activeHoldPrompts[player] = nil
end)

print("[Station66 Server] Ready")
