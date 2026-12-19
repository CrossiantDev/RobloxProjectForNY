--!strict

-- Simulation time excludes technical breaks. Midnight and host commands use real time.
local Workspace = game:GetService("Workspace")

local RoundClock = {}
local pausedAt: number? = nil
local pausedSeconds = 0

function RoundClock.Now(): number
	return (pausedAt or os.clock()) - pausedSeconds
end

function RoundClock.IsPaused(): boolean
	return pausedAt ~= nil
end

function RoundClock.SetPaused(value: boolean)
	if value == RoundClock.IsPaused() then
		return
	end
	local start = pausedAt
	if start then
		pausedSeconds += os.clock() - start
		pausedAt = nil
	else
		pausedAt = os.clock()
	end
	Workspace:SetAttribute("Paused", value)
end

function RoundClock.Wait(seconds: number)
	local deadline = RoundClock.Now() + seconds
	repeat
		if pausedAt then
			Workspace:GetAttributeChangedSignal("Paused"):Wait()
		else
			task.wait(math.max(0, deadline - RoundClock.Now()))
		end
	until not pausedAt and RoundClock.Now() >= deadline
end

function RoundClock.Delay(seconds: number, callback: () -> ()): thread
	return task.spawn(function()
		RoundClock.Wait(seconds)
		callback()
	end)
end

return RoundClock
