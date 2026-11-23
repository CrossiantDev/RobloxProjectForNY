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
ZoneService.PlayerZoneChanged = Signal.new()

local TRACKED_ZONES = {
	"Zone_HubLobby",
	"Zone_Wing1_Sorting",
	"Zone_Wing2_Boiler",
	"Zone_Wing3_Archive",
	"Zone_Garage",
	"Zone_Finale",
}

local _trove = Trove.new()
local _initialized = false
local _playersInHub: { [Player]: boolean } = {}
local _playerZones: { [Player]: string } = {}

function ZoneService.IsPlayerInHub(player: Player): boolean
	return _playersInHub[player] == true
end

function ZoneService.GetPlayerZone(player: Player): string
	return _playerZones[player] or "Zone_HubLobby"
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
	_trove:Add(ZoneService.PlayerZoneChanged)

	local zonesFolder = SafeWait.WaitForChildWarn(Workspace, "Zones")
	if zonesFolder == nil then
		return
	end

	for _, zoneName in ipairs(TRACKED_ZONES) do
		local zonePart = zonesFolder:FindFirstChild(zoneName)
		if zonePart ~= nil then
			local zone = ZonePlus.new(zonePart)
			_trove:Add(zone, "destroy")

			_trove:Add(
				zone.playerEntered:Connect(function(player: Player)
					_playerZones[player] = zoneName
					player:SetAttribute("CurrentZone", zoneName)
					ZoneService.PlayerZoneChanged:Fire(player, zoneName)

					if zoneName == "Zone_HubLobby" then
						_playersInHub[player] = true
						player:SetAttribute("InHub", true)
						ZoneService.PlayerEnteredHub:Fire(player)
					end
				end),
				"Disconnect"
			)

			_trove:Add(
				zone.playerExited:Connect(function(player: Player)
					if zoneName == "Zone_HubLobby" then
						_playersInHub[player] = false
						player:SetAttribute("InHub", false)
						ZoneService.PlayerExitedHub:Fire(player)
					end
				end),
				"Disconnect"
			)
		end
	end

	_trove:Connect(Players.PlayerAdded, function(player: Player)
		_playersInHub[player] = true
		_playerZones[player] = "Zone_HubLobby"
		player:SetAttribute("InHub", true)
		player:SetAttribute("CurrentZone", "Zone_HubLobby")
	end)

	_trove:Connect(Players.PlayerRemoving, function(player: Player)
		_playersInHub[player] = nil
		_playerZones[player] = nil
	end)

	for _, player in ipairs(Players:GetPlayers()) do
		_playersInHub[player] = true
		_playerZones[player] = "Zone_HubLobby"
		player:SetAttribute("InHub", true)
		player:SetAttribute("CurrentZone", "Zone_HubLobby")
	end
end

function ZoneService.Destroy()
	_trove:Clean()
end

return ZoneService
