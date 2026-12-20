--!strict
-- Run in the server view during Play. No scene changes.
local w = game:GetService("Workspace")
assert(
	game:GetService("RunService"):IsStudio() and game:GetService("RunService"):IsServer(),
	"Use Studio server"
)
local route = require(game:GetService("ServerScriptService").Server.Util.WarehouseRoute)
local gates = w.Map.Warehouse.Gates
local centres = {
	Vector3.new(-180, 10, -476),
	Vector3.new(48, 10, -476),
	Vector3.new(-180, 10, -855),
	Vector3.new(48, 10, -855),
}
local expect = { "А", "Б", "В", "Г" }
local links = { { 1, 2 }, { 1, 3 }, { 2, 4 }, { 3, 4 } }
local passed = 0
local blocked = 0
for m = 0, 15 do
	local states: { boolean } = {}
	local reached: { { boolean } } = {}
	for i = 1, 4 do
		states[i] = bit32.band(m, 2 ^ (i - 1)) ~= 0
		reached[i] = {}
		reached[i][i] = true
		assert(route.Sector(centres[i]) == expect[i], "sector " .. i)
	end
	for i, a in links do
		if states[i] then
			reached[a[1]][a[2]] = true
			reached[a[2]][a[1]] = true
		end
	end
	for k = 1, 4 do
		for i = 1, 4 do
			for j = 1, 4 do
				if reached[i][k] and reached[k][j] then
					reached[i][j] = true
				end
			end
		end
	end
	for i = 1, 4 do
		for j = 1, 4 do
			local pos = centres[i]
			for step = 1, 4 do
				local target, id, closed = route.Next(pos, centres[j], gates, states)
				local key = table.concat({ m, i, j, step }, ",")
				assert((not closed) == (reached[i][j] == true), key)
				if closed then
					blocked += 1
					break
				end
				if not id then
					assert(target == centres[j], key)
					break
				end

				assert(
					target and states[id] and step < 4 and route.Sector(target) ~= route.Sector(pos),
					key
				)
				assert(table.find(links[id], table.find(expect, route.Sector(pos))), key)
				pos = target
			end
			passed += 1
		end
	end
end
return ("Warehouse routes checked = %d, blocked = %d"):format(passed, blocked)
