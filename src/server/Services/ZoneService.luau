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
	"Zone_TrueFinale",
	"Zone_Warehouse",
	"Zone_Cabin",
	"Zone_ArchiveArena",
	"Zone_RadioTower",
}

local _trove = Trove.new()
local _initialized = false
local _playersInHub: { [Player]: boolean } = {}
local _playerZones: { [Player]: string } = {}
local _zoneParts: { [string]: BasePart } = {}

local function isPointInsidePart(part: BasePart, worldPos: Vector3): boolean
	local localPos = part.CFrame:PointToObjectSpace(worldPos)
	local half = part.Size * 0.5
	return math.abs(localPos.X) <= half.X
		and math.abs(localPos.Y) <= half.Y
		and math.abs(localPos.Z) <= half.Z
end

local function syncPlayerZoneByPosition(player: Player)
	local char = player.Character
	local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
	if root == nil or not root:IsA("BasePart") then
		return
	end
	local pos = root.Position

	local hubPart = _zoneParts["Zone_HubLobby"]
	local inHubNow = if hubPart ~= nil then isPointInsidePart(hubPart, pos) else false
	if _playersInHub[player] ~= inHubNow then
		_playersInHub[player] = inHubNow
		player:SetAttribute("InHub", inHubNow)
		if inHubNow then
			ZoneService.PlayerEnteredHub:Fire(player)
		else
			ZoneService.PlayerExitedHub:Fire(player)
		end
	end

	local matchedZone: string? = nil
	for _, zoneName in ipairs(TRACKED_ZONES) do
		local part = _zoneParts[zoneName]
		if part ~= nil and isPointInsidePart(part, pos) then
			matchedZone = zoneName
			break
		end
	end

	local effectiveZone = matchedZone or "Exterior"
	if _playerZones[player] ~= effectiveZone then
		_playerZones[player] = effectiveZone
		player:SetAttribute("CurrentZone", effectiveZone)
		ZoneService.PlayerZoneChanged:Fire(player, effectiveZone)
	end
end

function ZoneService.IsPlayerInHub(player: Player): boolean
	local char = player.Character
	local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
	local hubPart = _zoneParts["Zone_HubLobby"]
	if root ~= nil and root:IsA("BasePart") and hubPart ~= nil then
		local inside = isPointInsidePart(hubPart, root.Position)
		if _playersInHub[player] ~= inside then
			_playersInHub[player] = inside
			player:SetAttribute("InHub", inside)
		end
		return inside
	end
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
			if zonePart:IsA("BasePart") then
				_zoneParts[zoneName] = zonePart
			end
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
					elseif _playersInHub[player] then
						_playersInHub[player] = false
						player:SetAttribute("InHub", false)
						ZoneService.PlayerExitedHub:Fire(player)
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
					syncPlayerZoneByPosition(player)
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

	-- Резервная синхронизация зон после телепортов (лифт, респавн, PivotTo)
	_trove:Add(task.spawn(function()
		while true do
			task.wait(0.2)
			for _, player in ipairs(Players:GetPlayers()) do
				syncPlayerZoneByPosition(player)
			end
		end
	end))
end

function ZoneService.Destroy()
	_trove:Clean()
end

return ZoneService
