--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local Signal = require(ReplicatedStorage.Packages.Signal)
local Trove = require(ReplicatedStorage.Packages.Trove)

export type ActId = GameTypes.ActId
export type MatchPhase = GameTypes.MatchPhase

local GameStateService = {}

GameStateService.PhaseChanged = Signal.new()
GameStateService.ActChanged = Signal.new()

local _trove = Trove.new()
local _initialized = false
local _currentAct: ActId = 1
local _currentPhase: MatchPhase = "Lobby"

function GameStateService.GetCurrentAct(): ActId
	return _currentAct
end

function GameStateService.GetCurrentPhase(): MatchPhase
	return _currentPhase
end

function GameStateService.SetPhase(nextPhase: MatchPhase)
	if _currentPhase == nextPhase then
		return
	end
	_currentPhase = nextPhase
	GameStateService.PhaseChanged:Fire(nextPhase)
end

function GameStateService.SetAct(nextAct: ActId)
	if _currentAct == nextAct then
		return
	end
	_currentAct = nextAct
	GameStateService.ActChanged:Fire(nextAct)
end

function GameStateService.Init()
	if _initialized then
		return
	end
	_initialized = true
	_currentAct = 1
	_currentPhase = "Lobby"
end

function GameStateService.Start()
	_trove:Add(GameStateService.PhaseChanged)
	_trove:Add(GameStateService.ActChanged)
end

function GameStateService.Destroy()
	_trove:Clean()
end

return GameStateService
