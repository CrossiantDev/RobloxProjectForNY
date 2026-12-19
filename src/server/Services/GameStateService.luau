--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Signal = require(ReplicatedStorage.Packages.Signal)
local Trove = require(ReplicatedStorage.Packages.Trove)
local RoundLifecycle = require(script.Parent.Parent.Util.RoundLifecycle)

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
local _radioTowerCode: string? = nil
local _archiveCompleted = false

local entrances: { [string]: string } = {
	Sorting = "Start_Sorting",
	Warehouse = "Start_Sorting",
	Boiler = "Start_Boiler",
	Cabin = "Start_Boiler",
	Archive = "Start_Archive",
	RadioTower = "Start_RadioTower",
}

local function entrancePrompt(name: string): ProximityPrompt?
	local folder = Workspace:FindFirstChild("Interactables")
	local part = folder and folder:FindFirstChild(name)
	return if part then part:FindFirstChildOfClass("ProximityPrompt") else nil
end

local function refreshEntrances()
	local enabled = RoundLifecycle.CanStart() and _currentPhase ~= "Finale"
	for _, name in pairs(entrances) do
		local prompt = entrancePrompt(name)
		if prompt then
			prompt.Enabled = enabled
		end
	end
end

function GameStateService.CanUseEntrance(player: Player, stage: string): boolean
	if
		not RoundLifecycle.CanStart()
		or player:GetAttribute("IsDowned")
		or player:GetAttribute("IsSpectatorHost")
	then
		return false
	end
	local name = entrances[stage]
	local prompt = name and entrancePrompt(name)
	local part = prompt and prompt.Parent
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	return prompt ~= nil
		and prompt.Enabled
		and part ~= nil
		and part:IsA("BasePart")
		and hum ~= nil
		and hum.Health > 0
		and root ~= nil
		and root:IsA("BasePart")
		and (root.Position - part.Position).Magnitude <= prompt.MaxActivationDistance + 2
end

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

local function broadcastMatch()
	local evt = RemoteNames.GetEvent(RemoteNames.Events.MatchStateChanged)
	if evt then
		evt:FireAllClients({
			Act = _currentAct,
			Phase = _currentPhase,
			CompletedStages = GameStateService.GetCompletedStages(),
			RadioTowerCode = _radioTowerCode,
		})
	end
end

function GameStateService.MarkStageCompleted(stage: number)
	if _completedStages[stage] == true then
		return
	end
	_completedStages[stage] = true
	Workspace:SetAttribute("CompletedStage_" .. tostring(stage), true)
	GameStateService.StageCompleted:Fire(stage)
	broadcastMatch()
end

function GameStateService.GetRadioTowerCode(): string?
	if _radioTowerCode ~= nil then
		return _radioTowerCode
	end
	local attr = Workspace:GetAttribute("RadioTowerCode")
	if typeof(attr) == "string" and attr ~= "" then
		return attr
	end
	return nil
end

function GameStateService.IsArchiveCompleted(): boolean
	return _archiveCompleted or Workspace:GetAttribute("ArchiveCompleted") == true
end

function GameStateService.SetRadioTowerCode(code: string)
	_radioTowerCode = code
	_archiveCompleted = true
	Workspace:SetAttribute("RadioTowerCode", code)
	Workspace:SetAttribute("ArchiveCompleted", true)
	broadcastMatch()
end

function GameStateService.SetPhase(nextPhase: MatchPhase)
	local nextAct: ActId = if nextPhase == "Act1"
		then 1
		elseif nextPhase == "Act2" then 2
		elseif nextPhase == "Act3" then 3
		else _currentAct
	local actChanged = _currentAct ~= nextAct
	if _currentPhase == nextPhase and not actChanged then
		return
	end
	_currentAct = nextAct
	_currentPhase = nextPhase
	Workspace:SetAttribute("FinaleActive", nextPhase == "Finale")
	broadcastMatch()
	if actChanged then
		GameStateService.ActChanged:Fire(nextAct)
	end
	GameStateService.PhaseChanged:Fire(nextPhase)
end

function GameStateService.Init()
	if _initialized then
		return
	end
	_initialized = true
	_currentAct = 1
	_currentPhase = "Lobby"
	_radioTowerCode = nil
	_archiveCompleted = false
	table.clear(_completedStages)
	for stage = 1, 3 do
		Workspace:SetAttribute("CompletedStage_" .. tostring(stage), false)
	end
	Workspace:SetAttribute("RadioTowerCode", "")
	Workspace:SetAttribute("ArchiveCompleted", false)
end

function GameStateService.Start()
	for _, attr in { "ShiftStarted", "Paused", "ActiveRound", "FinaleActive" } do
		_trove:Connect(Workspace:GetAttributeChangedSignal(attr), refreshEntrances)
	end
	-- Prompts are built by the individual services during Start.
	task.defer(refreshEntrances)
	_trove:Add(GameStateService.PhaseChanged)
	_trove:Add(GameStateService.ActChanged)
	_trove:Add(GameStateService.StageCompleted)
end

function GameStateService.Destroy()
	_trove:Clean()
end

return GameStateService
