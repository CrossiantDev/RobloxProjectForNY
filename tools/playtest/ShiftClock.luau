-- Studio Play, Server command bar. Start before the host starts a fresh shift.
-- Read the report in Output or return workspace:GetAttribute("Station66QATimes").
local run = game:GetService("RunService")
assert(run:IsStudio() and run:IsServer() and run:IsRunning(), "Studio Play server only")
assert(not workspace:GetAttribute("ShiftStarted"), "Start with a fresh server")
assert(not workspace:GetAttribute("Station66QATimes"), "Clock already installed")

local lines = {}
local connections = {}
local started, pausedAt, pausedSeconds = nil, nil, 0
local round = nil
local function record(label)
	local now = os.clock()
	local wall = now - started
	local active = wall - pausedSeconds - (if pausedAt then now - pausedAt else 0)
	local line = string.format("%.1fs (%.1fs active) %s", wall, active, label)
	table.insert(lines, line)
	print("[ShiftClock] " .. line)
	workspace:SetAttribute("Station66QATimes", table.concat(lines, "\n"))
end

local function watch(name, callback)
	table.insert(
		connections,
		workspace:GetAttributeChangedSignal(name):Connect(function()
			callback(workspace:GetAttribute(name))
		end)
	)
end

watch("ShiftStarted", function(value)
	if value and not started then
		started = os.clock()
		pausedAt = if workspace:GetAttribute("Paused") then started else nil
		record("START")
	end
end)
watch("Paused", function(value)
	if not started then
		return
	end
	if value and not pausedAt then
		pausedAt = os.clock()
		record("pause")
	elseif not value and pausedAt then
		pausedSeconds += os.clock() - pausedAt
		pausedAt = nil
		record("resume")
	end
end)
watch("ActiveRound", function(value)
	if not started then
		return
	end
	if round then
		record("exit " .. round)
	end
	round = value
	if round then
		record("enter " .. round)
	end
end)
for _, name in
	{
		"CompletedStage_1",
		"Access_BoilerPass",
		"CompletedStage_2",
		"Access_ArchiveKey",
		"ArchiveCompleted",
		"RadioTowerUnlocked",
		"CompletedStage_3",
		"Access_GarageCode",
	}
do
	watch(name, function(value)
		if started and value then
			record(name)
		end
	end)
end
watch("FinaleActive", function(value)
	if value then
		if started then
			record("FINALE")
		else
			workspace:SetAttribute("Station66QATimes", "No shift start; invalid run")
		end
		for _, connection in connections do
			connection:Disconnect()
		end
	end
end)
workspace:SetAttribute("Station66QATimes", "Ready")
return "Ready"
