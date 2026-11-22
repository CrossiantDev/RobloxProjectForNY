--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local SafeWait = require(ReplicatedStorage.Shared.Util.SafeWait)
local Signal = require(ReplicatedStorage.Packages.Signal)
local Trove = require(ReplicatedStorage.Packages.Trove)
local ZonePlus = require(ReplicatedStorage.Packages.ZonePlus)

local ZoneService = {}

ZoneService.PlayerEnteredHub = Signal.new()
ZoneService.PlayerExitedHub = Signal.new()

local _trove = Trove.new()
local _initialized = false
local _playersInHub: { [Player]: boolean } = {}
local _hubZone: any = nil

function ZoneService.IsPlayerInHub(player: Player): boolean
	return _playersInHub[player] == true
end

function ZoneService.GetPlayersInHub(): { Player }
	local list: { Player } = {}
	for player, inside in pairs(_playersInHub) do
		if inside then
			table.insert(list, player)
		end
	end
	return list
end

function ZoneService.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function ZoneService.Start()
	_trove:Add(ZoneService.PlayerEnteredHub)
	_trove:Add(ZoneService.PlayerExitedHub)

	local zonesFolder = SafeWait.WaitForChildWarn(Workspace, "Zones")
	if zonesFolder == nil then
		return
	end
	local hubZonePart = SafeWait.WaitForChildWarn(zonesFolder, "Zone_HubLobby")
	if hubZonePart == nil then
		return
	end

	local zone = ZonePlus.new(hubZonePart)
	_hubZone = zone
	_trove:Add(zone, "destroy")

	_trove:Add(
		zone.playerEntered:Connect(function(player: Player)
			_playersInHub[player] = true
			player:SetAttribute("InHub", true)
			ZoneService.PlayerEnteredHub:Fire(player)
		end),
		"Disconnect"
	)

	_trove:Add(
		zone.playerExited:Connect(function(player: Player)
			_playersInHub[player] = false
			player:SetAttribute("InHub", false)
			ZoneService.PlayerExitedHub:Fire(player)
		end),
		"Disconnect"
	)

	_trove:Connect(Players.PlayerAdded, function(player: Player)
		player:SetAttribute("InHub", true)
	end)

	_trove:Connect(Players.PlayerRemoving, function(player: Player)
		_playersInHub[player] = nil
	end)

	for _, player in ipairs(Players:GetPlayers()) do
		player:SetAttribute("InHub", true)
	end
end

function ZoneService.Destroy()
	_hubZone = nil
	_trove:Clean()
end

return ZoneService
