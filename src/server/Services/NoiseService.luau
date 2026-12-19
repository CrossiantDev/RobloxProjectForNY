--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RoundClock = require(script.Parent.Parent.Util.RoundClock)
local RunService = game:GetService("RunService")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Signal = require(ReplicatedStorage.Packages.Signal)
local Trove = require(ReplicatedStorage.Packages.Trove)

local DialogueService = require(script.Parent.DialogueService)

local NoiseService = {}

NoiseService.AlertTriggered = Signal.new()

local ALERT_COOLDOWN_SECONDS = 6

local _trove = Trove.new()
local _initialized = false
local _noiseLevel = 0
local _lastAlertTime = 0
local _lastBroadcastLevel = -1

local function broadcastNoise(force: boolean?)
	local rounded = math.floor(_noiseLevel + 0.5)
	if not force and rounded == _lastBroadcastLevel then
		return
	end
	_lastBroadcastLevel = rounded

	local noiseEvent = RemoteNames.GetEvent(RemoteNames.Events.NoiseChanged)
	if noiseEvent ~= nil then
		noiseEvent:FireAllClients({
			Level = rounded,
			Max = GameConfig.NOISE_ALERT_THRESHOLD,
		})
	end
end

function NoiseService.GetLevel(): number
	return _noiseLevel
end

function NoiseService.Reset()
	_noiseLevel = 0
	broadcastNoise(true)
end

function NoiseService.AddNoise(amount: number, originPosition: Vector3?)
	if amount <= 0 then
		return
	end
	_noiseLevel = math.clamp(_noiseLevel + amount, 0, GameConfig.NOISE_ALERT_THRESHOLD)
	broadcastNoise(true)

	if _noiseLevel >= GameConfig.NOISE_ALERT_THRESHOLD * 0.85 then
		DialogueService.TriggerMoment("NoiseHigh")
	end

	if _noiseLevel >= GameConfig.NOISE_ALERT_THRESHOLD and originPosition ~= nil then
		local now = os.clock()
		if now - _lastAlertTime >= ALERT_COOLDOWN_SECONDS then
			_lastAlertTime = now
			NoiseService.AlertTriggered:Fire(originPosition)
		end
	end
end

function NoiseService.Init()
	if _initialized then
		return
	end
	_initialized = true
	_noiseLevel = 0
end

function NoiseService.Start()
	_trove:Add(NoiseService.AlertTriggered)

	local accumulator = 0
	_trove:Connect(RunService.Heartbeat, function(dt: number)
		if _noiseLevel <= 0 or RoundClock.IsPaused() then
			return
		end
		_noiseLevel = math.max(0, _noiseLevel - GameConfig.NOISE_DECAY_PER_SECOND * dt)
		accumulator += dt
		if accumulator >= 0.5 then
			accumulator = 0
			broadcastNoise(false)
		end
	end)
end

function NoiseService.Destroy()
	_trove:Clean()
end

return NoiseService
