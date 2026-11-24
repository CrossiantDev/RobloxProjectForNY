--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local SafeWait = require(ReplicatedStorage.Shared.Util.SafeWait)

local EconomyService = require(script.Services.EconomyService)
local GameStateService = require(script.Services.GameStateService)
local InventoryService = require(script.Services.InventoryService)
local ItemService = require(script.Services.ItemService)
local MonsterService = require(script.Services.MonsterService)
local NoiseService = require(script.Services.NoiseService)
local RagdollService = require(script.Services.RagdollService)
local ReviveService = require(script.Services.ReviveService)
local WarehouseMinigameService = require(script.Services.WarehouseMinigameService)
local ZoneService = require(script.Services.ZoneService)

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

local services = {
	GameStateService,
	InventoryService,
	EconomyService,
	ZoneService,
	NoiseService,
	RagdollService,
	ReviveService,
	MonsterService,
	WarehouseMinigameService,
	ItemService,
}

for _, service in ipairs(services) do
	service.Init()
end

for _, service in ipairs(services) do
	service.Start()
end

print("[Station66 Server] Ready")
