--!strict
-- Секторы склада образуют кольцо А → Б → Г → В → А.
-- Выбираем доступный путь через шлюзы и даём только ближайший ориентир.
local WarehouseRoute = {}

local sectors = { "А", "Б", "Г", "В" }
local clockwise = { 1, 3, 4, 2 }

local function quadrant(pos: Vector3): number
	if pos.Z < -666 then
		return if pos.X > -66 then 3 else 4
	end
	return if pos.X > -66 then 2 else 1
end

function WarehouseRoute.Sector(pos: Vector3): string
	return sectors[quadrant(pos)]
end

local function horizontal(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

function WarehouseRoute.Next(
	from: Vector3,
	destination: Vector3,
	gates: Instance?,
	open: { boolean }
): (Vector3?, number?, boolean)
	local start = quadrant(from)
	local goal = quadrant(destination)
	if start == goal then
		return destination, nil, false
	end
	if not gates then
		return nil, nil, false
	end

	local bestDistance = math.huge
	local bestGate: number? = nil
	local marker: Vector3? = nil
	local blocked = true
	for _, step in { 1, -1 } do
		local sector = start
		local prev = from
		local distance = 0
		local firstGate: number? = nil
		local firstMarker: Vector3? = nil
		local closed = false
		while sector ~= goal do
			local nextSector = (sector - 1 + step) % 4 + 1
			local id = clockwise[if step == 1 then sector else nextSector]
			local door = gates:FindFirstChild("WarehouseGate_" .. id)
			if not door or not door:IsA("BasePart") then
				break
			end
			if not firstGate then
				firstGate = id
				-- Цель чуть за порогом, чтобы стрелка не разворачивалась перед проходом.
				local vertical = id == 1 or id == 4
				local across = if vertical
					then Vector3.new(if nextSector == 2 or nextSector == 3 then 1 else -1, 0, 0)
					else Vector3.new(0, 0, if nextSector >= 3 then -1 else 1)
				firstMarker = door.Position + across * 5
			end
			closed = closed or open[id] == false
			distance += horizontal(door.Position - prev).Magnitude
			prev = door.Position
			sector = nextSector
		end
		distance += horizontal(destination - prev).Magnitude
		if
			sector == goal
			and ((blocked and not closed) or (closed == blocked and distance < bestDistance))
		then
			bestDistance = distance
			bestGate = firstGate
			marker = firstMarker
			blocked = closed
		end
	end
	return marker, bestGate, blocked
end

return WarehouseRoute
