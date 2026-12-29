--!strict

-- Lightweight always-on listener for server-issued emergency recovery commands.
-- Shows zero UI to regular players; only clears stuck blackouts/fades and restores camera/controls.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Trove = require(ReplicatedStorage.Packages.Trove)

local ListenerBlackout = require(script.Parent.Parent.Util.ListenerBlackout)

local RecoveryController = {}

local _trove = Trove.new()
local _initialized = false

local function recoverLocalPlayer()
	pcall(function()
		ListenerBlackout.Clear()
	end)

	local player = Players.LocalPlayer
	if player == nil then
		return
	end

	local playerGui = player:FindFirstChildOfClass("PlayerGui")
	if playerGui ~= nil then
		local fade = playerGui:FindFirstChild("TrueFinaleFadeUI")
		if fade ~= nil then
			fade:Destroy()
		end
	end

	local cam = Workspace.CurrentCamera
	local char = player.Character
	local hum = if char ~= nil then char:FindFirstChildOfClass("Humanoid") else nil
	if cam ~= nil then
		cam.CameraType = Enum.CameraType.Custom
		if hum ~= nil then
			cam.CameraSubject = hum
		end
	end

	if hum ~= nil then
		hum.PlatformStand = false
		if
			hum.WalkSpeed <= 0.1
			and player:GetAttribute("IsDowned") ~= true
			and player:GetAttribute("CabinDead") ~= true
			and player:GetAttribute("ArchiveDead") ~= true
			and player:GetAttribute("IsHiding") ~= true
		then
			hum.WalkSpeed = 16
		end
	end
end

function RecoveryController.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function RecoveryController.Start()
	local evt = RemoteNames.GetEvent(RemoteNames.Events.PultState)
	if evt == nil then
		return
	end
	_trove:Connect(evt.OnClientEvent, function(payload: unknown)
		if typeof(payload) ~= "table" then
			return
		end
		local data = payload :: { [string]: any }
		if data.Kind == "RecoverClient" then
			recoverLocalPlayer()
		end
	end)
end

function RecoveryController.Destroy()
	_trove:Clean()
end

return RecoveryController
