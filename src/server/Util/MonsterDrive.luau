--!strict
-- One server-owned rig, one observer. No client-supplied targets, damage or positions.
local RoundClock = require(script.Parent.RoundClock)
local Drive = {}
local owner: Player? = nil
local root: BasePart? = nil
local direction = Vector3.zero
local lastInput = 0
local strikeUntil = 0
local token = 0

function Drive.owner(): Player?
	return owner
end
function Drive.token(): number
	return token
end
function Drive.matches(part: BasePart?): boolean
	return part ~= nil and root == part
end
function Drive.begin(host: Player, part: BasePart)
	owner = host
	root = part
	token += 1
	direction = Vector3.zero
	lastInput = os.clock()
	strikeUntil = 0
end
function Drive.finish()
	local part = root
	root = nil
	owner = nil
	direction = Vector3.zero
	strikeUntil = 0
	if part and part.Parent then
		local hum = part.Parent:FindFirstChildOfClass("Humanoid")
		if hum then
			hum:Move(Vector3.zero)
		end
	end
end
function Drive.expired(): boolean
	return os.clock() - lastInput > 2.5
end
function Drive.input(host: Player, id: unknown, value: unknown, attack: unknown)
	if host ~= owner or id ~= token or typeof(value) ~= "Vector3" then
		return
	end
	local now = os.clock()
	if now - lastInput < 0.032 or not (value.Magnitude <= 1.01) then
		return
	end
	lastInput = now
	direction = if RoundClock.IsPaused() then Vector3.zero else value
	if attack == true and not RoundClock.IsPaused() then
		strikeUntil = now + 0.55
	end
end
function Drive.allowAttack(part: BasePart?): boolean
	return not Drive.matches(part) or os.clock() < strikeUntil
end
function Drive.vector(): Vector3
	if RoundClock.IsPaused() or os.clock() - lastInput > 0.42 then
		return Vector3.zero
	end
	return direction
end
function Drive.walk(hum: Humanoid, walk: number, run: number, scale: number): string?
	local d = Drive.vector() * Vector3.new(1, 0, 1)
	local fast = d.Magnitude > 0.76
	hum.WalkSpeed = (if fast then run else walk) * scale
	hum:Move(if d.Magnitude > 0.08 then d.Unit else Vector3.zero, false)
	return if d.Magnitude <= 0.08 then nil elseif fast then "Run" else "Walk"
end
return Drive
