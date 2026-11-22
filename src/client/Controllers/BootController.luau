--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local StoryConfig = require(ReplicatedStorage.Shared.Config.StoryConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local SafeWait = require(ReplicatedStorage.Shared.Util.SafeWait)

local Lucide = require(ReplicatedStorage.Packages.Lucide)
local Signal = require(ReplicatedStorage.Packages.Signal)
local TopbarPlus = require(ReplicatedStorage.Packages.TopbarPlus)
local Trove = require(ReplicatedStorage.Packages.Trove)
local ZonePlus = require(ReplicatedStorage.Packages.ZonePlus)

local BootController = {}

local _trove = Trove.new()
local _initialized = false

function BootController.Init()
	if _initialized then
		return
	end
	_initialized = true

	local remotesFolder = RemoteNames.WaitForRemotes()
	assert(
		remotesFolder ~= nil,
		"[Station66 Client] Папка ReplicatedStorage.Remotes не найдена"
	)

	local packages = SafeWait.WaitForChildWarn(ReplicatedStorage, "Packages")
	assert(
		packages ~= nil and Signal ~= nil and TopbarPlus ~= nil and ZonePlus ~= nil,
		"[Station66 Client] Не загружены базовые пакеты"
	)

	local snowflakeAsset = Lucide.GetAsset("snowflake", 48)
	assert(
		snowflakeAsset ~= nil and snowflakeAsset.Url ~= "",
		"[Station66 Client] Не удалось получить иконку Lucide"
	)
end

function BootController.Start()
	local introPreview = StoryConfig.FormatText(StoryConfig.Finale.SummaryBanner)
	assert(#introPreview > 0, "[Station66 Client] Пустая строка приветствия")

	local bootSignal = Signal.new()
	_trove:Add(bootSignal)
	bootSignal:Fire(GameConfig.PROJECT_NAME)
end

function BootController.Destroy()
	_trove:Clean()
end

return BootController
