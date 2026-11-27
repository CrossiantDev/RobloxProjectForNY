--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Signal = require(ReplicatedStorage.Packages.Signal)
local Trove = require(ReplicatedStorage.Packages.Trove)

export type ActId = GameTypes.ActId
export type MatchPhase = GameTypes.MatchPhase

local GameStateService = {}

GameStateService.PhaseChanged = Signal.new()
GameStateService.ActChanged = Signal.new()
GameStateService.StageCompleted = Signal.new()

local _trove = Trove.new()
local _initialized = false
local _currentAct: ActId = 1
local _currentPhase: MatchPhase = "Lobby"
local _completedStages: { [number]: boolean } = {}

function GameStateService.GetCurrentAct(): ActId
	return _currentAct
end

function GameStateService.GetCurrentPhase(): MatchPhase
	return _currentPhase
end

function GameStateService.IsStageCompleted(stage: number): boolean
	return _completedStages[stage] == true
		or Workspace:GetAttribute("CompletedStage_" .. tostring(stage)) == true
end

function GameStateService.GetCompletedStages(): { [number]: boolean }
	local out = table.clone(_completedStages)
	for stage = 1, 3 do
		if Workspace:GetAttribute("CompletedStage_" .. tostring(stage)) == true then
			out[stage] = true
		end
	end
	return out
end

function GameStateService.MarkStageCompleted(stage: number)
	if _completedStages[stage] == true then
		return
	end
	_completedStages[stage] = true
	Workspace:SetAttribute("CompletedStage_" .. tostring(stage), true)
	GameStateService.StageCompleted:Fire(stage)
	local evt = RemoteNames.GetEvent(RemoteNames.Events.MatchStateChanged)
	if evt ~= nil then
		evt:FireAllClients({
			Act = _currentAct,
			Phase = _currentPhase,
			CompletedStages = table.clone(_completedStages),
		})
	end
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
	table.clear(_completedStages)
	for stage = 1, 3 do
		Workspace:SetAttribute("CompletedStage_" .. tostring(stage), false)
	end
end

function GameStateService.Start()
	_trove:Add(GameStateService.PhaseChanged)
	_trove:Add(GameStateService.ActChanged)
	_trove:Add(GameStateService.StageCompleted)
end

function GameStateService.Destroy()
	_trove:Clean()
end

return GameStateService
