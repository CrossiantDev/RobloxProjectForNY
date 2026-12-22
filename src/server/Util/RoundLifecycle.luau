--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local Trove = require(ReplicatedStorage.Packages.Trove)
local RoundClock = require(script.Parent.RoundClock)

-- One server owns one round. The idle interval has its own generation so
-- a scheduled return or restart cannot affect the next team's spawn.
local RoundLifecycle = {}
local pending = Trove.new()
local restores: { [Instance]: () -> () } = {}
local runId = 0
local owner: string? = nil
local closed = false

local function advance()
	runId += 1
	pending:Clean()
	for key, restore in pairs(restores) do
		restores[key] = nil
		restore()
	end
end

function RoundLifecycle.CanStart(): boolean
	return owner == nil
		and not closed
		and Workspace:GetAttribute("ShiftStarted") == true
		and Workspace:GetAttribute("Paused") ~= true
end

function RoundLifecycle.TryBegin(stage: string): boolean
	if not RoundLifecycle.CanStart() then
		return false
	end
	advance()
	owner = stage
	Workspace:SetAttribute("ActiveRound", stage)
	Workspace:SetAttribute(stage .. "MinigameActive", true)
	return true
end

-- Handoff in one step. Never advertise an idle lobby between the lift and
-- the arena, even to attribute listeners such as the entrance prompts.
function RoundLifecycle.Arrive(stage: string)
	assert(owner == "Elevator" and not closed, "No lift in transit")
	advance()
	owner = stage
	Workspace:SetAttribute("ElevatorMinigameActive", false)
	Workspace:SetAttribute("ActiveRound", stage)
	Workspace:SetAttribute(stage .. "MinigameActive", true)
end

function RoundLifecycle.Finish(stage: string)
	if owner ~= stage then
		return
	end
	owner = nil
	Workspace:SetAttribute("ActiveRound", nil)
	Workspace:SetAttribute(stage .. "MinigameActive", false)
	advance()
end

function RoundLifecycle.IsIdle(): boolean
	return owner == nil and not closed
end

function RoundLifecycle.IsClosed(): boolean
	return closed
end

function RoundLifecycle.Close()
	closed = true
	advance()
end

function RoundLifecycle.EndRehearsal()
	advance()
	closed = false
end

function RoundLifecycle.Id(): number
	return runId
end

function RoundLifecycle.Delay(seconds: number, callback: () -> ())
	if closed then
		return
	end
	local expected = runId
	local timer: thread
	timer = RoundClock.Delay(seconds, function()
		pending:Pop(timer)
		if expected == runId then
			callback()
		end
	end)
	pending:Add(timer)
end

-- Revert temporary boosts on expiry or before another round takes ownership.
function RoundLifecycle.RestoreAfter(key: Instance, seconds: number, restore: () -> ())
	if closed then
		restore()
		return
	end
	restores[key] = restore
	RoundLifecycle.Delay(seconds, function()
		if restores[key] == restore then
			restores[key] = nil
			restore()
		end
	end)
end

return RoundLifecycle
