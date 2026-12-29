--!strict

-- Shared warehouse round rules: three team lives, breach deadline and
-- post-lethal safety window. Kept separate from the minigame service so other
-- services (the monster) can query it without a circular require.

local Workspace = game:GetService("Workspace")
local RoundClock = require(script.Parent.RoundClock)

local WarehouseLives = {}

WarehouseLives.MaxLives = 3
WarehouseLives.BreachDuration = 6
WarehouseLives.BriefingSeconds = 9
WarehouseLives.SafeSeconds = 4

local _active = false
local _lives = 0
local _breached = false
local _spent: { [any]: boolean } = {}
local _safeUntil: { [Player]: number } = {}
local _lethalHandler: ((Player, any) -> boolean)? = nil

local function syncAttributes()
	Workspace:SetAttribute("WarehouseLives", _lives)
end

function WarehouseLives.BeginRound()
	_active = true
	_breached = false
	_lives = WarehouseLives.MaxLives
	table.clear(_spent)
	table.clear(_safeUntil)
	syncAttributes()
	Workspace:SetAttribute("WarehouseBreachAt", nil)
end

function WarehouseLives.EndRound()
	_active = false
	_breached = false
	_lives = 0
	table.clear(_spent)
	table.clear(_safeUntil)
	syncAttributes()
	Workspace:SetAttribute("WarehouseBreachAt", nil)
	Workspace:SetAttribute("WarehouseBriefingUntil", nil)
end

function WarehouseLives.IsActive(): boolean
	return _active
end

function WarehouseLives.GetLives(): number
	return _lives
end

function WarehouseLives.IsBreached(): boolean
	return _breached
end

function WarehouseLives.GetBreachAt(): number?
	local value = Workspace:GetAttribute("WarehouseBreachAt")
	return if typeof(value) == "number" then value else nil
end

function WarehouseLives.BeginBriefing(): number
	local untilTime = Workspace:GetServerTimeNow() + WarehouseLives.BriefingSeconds
	Workspace:SetAttribute("WarehouseBriefingUntil", untilTime)
	return untilTime
end

function WarehouseLives.EndBriefing()
	Workspace:SetAttribute("WarehouseBriefingUntil", nil)
end

-- Returns lives left, whether this deduction started the breach, and whether
-- the token was newly spent. One token (a lethal event) can only cost one life.
function WarehouseLives.Deduct(token: any): (number, boolean, boolean)
	if not _active or _lives <= 0 then
		return _lives, _breached, false
	end
	if _spent[token] then
		return _lives, false, false
	end
	_spent[token] = true
	_lives -= 1
	syncAttributes()
	local breachedNow = false
	if _lives <= 0 then
		_breached = true
		breachedNow = true
		Workspace:SetAttribute("WarehouseBreachAt", Workspace:GetServerTimeNow())
	end
	return _lives, breachedNow, true
end

-- A character that was restored alive can be lethally hit again later.
function WarehouseLives.ReleaseToken(token: any)
	_spent[token] = nil
end

function WarehouseLives.AdjustLives(delta: number): number
	if not _active then
		return _lives
	end
	local nextLives = math.clamp(_lives + math.round(delta), 1, WarehouseLives.MaxLives)
	_lives = nextLives
	if nextLives > 0 and _breached then
		_breached = false
		Workspace:SetAttribute("WarehouseBreachAt", nil)
	end
	syncAttributes()
	return _lives
end

function WarehouseLives.GrantSafe(player: Player, seconds: number?)
	_safeUntil[player] = RoundClock.Now() + (seconds or WarehouseLives.SafeSeconds)
end

function WarehouseLives.IsSafe(player: Player): boolean
	local untilTime = _safeUntil[player]
	if untilTime == nil then
		return false
	end
	if RoundClock.Now() >= untilTime then
		_safeUntil[player] = nil
		return false
	end
	return true
end

function WarehouseLives.ClearSafe(player: Player?)
	if player ~= nil then
		_safeUntil[player] = nil
	else
		table.clear(_safeUntil)
	end
end

function WarehouseLives.SetLethalHandler(handler: ((Player, any) -> boolean)?)
	_lethalHandler = handler
end

function WarehouseLives.ReportLethal(player: Player, token: any): boolean
	if not _active or _lethalHandler == nil then
		return false
	end
	return _lethalHandler(player, token)
end

return WarehouseLives
