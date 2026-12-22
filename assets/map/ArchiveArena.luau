local B = game.ServerStorage
local old = workspace.Map.ArchiveArena
local K = B.Fonds66
local V, C, R = Vector3.new, CFrame.new, CFrame.Angles
local function F(parent, n, cl)
	local o = Instance.new(cl or "Folder")
	o.Name = n
	o.Parent = parent
	return o
end
local root = F(nil, "ArchiveArena")
local st = F(root, "Structure")
local dec = F(root, "ReadingRooms")
local books = F(root, "Bookshelves")
local hide = F(root, "HidingSpots")
local clues = F(root, "ClueSpots")
local phones = F(root, "DecoyPhones")
local traps = F(root, "NoiseTraps")
local way = F(root, "ArchiveWaypoints")
local sp = F(root, "PlayerSpawns")
local lights = F(root, "Luminaires")
local door = F(F(root, "Interactables"), "ExitDoor", "Model")
local function cf(x, y, z, a)
	return C(620 + x, y, z) * R(0, math.rad(a or 0), 0)
end
local function col(s)
	return Color3.fromHex(s)
end
local function phys(p, solid)
	p.Anchored = true
	p.CanCollide = solid == true
	p.CanQuery = p.CanCollide
	p.CanTouch = false
	p.CastShadow = solid == true
end
local function box(n, c, w, h, d, t, mat, solid, g)
	local p = Instance.new("Part")
	p.Name = n
	p.Size = V(w, h, d)
	p.CFrame = c
	p.Color = col(t or "363637")
	p.Material = Enum.Material[mat or "Metal"]
	phys(p, solid)
	p.Parent = g or st
	return p
end
local function marker(g, n, c, w, h, d)
	local p = box(n, c, w or 1, h or 0.25, d or 1, nil, nil, false, g)
	p.Transparency = 1
	return p
end
local src = {}
for _, o in K:GetDescendants() do
	if o:IsA("MeshPart") then
		src[o.Name] = o
	end
end
local function mesh(n, c, g, scale, solid)
	local p = assert(src[n], n):Clone()
	p.Size = p.Size / 0.28 * (scale or 1)
	p.CFrame = c * R(0, math.pi, 0)
	p.PivotOffset = C()
	p.Color = Color3.fromRGB(201, 197, 189)
	p.SurfaceAppearance.Color = Color3.fromRGB(205, 197, 188)

	phys(p, solid)

	p.Parent = g or dec
	return p
end
local function lamp(c, color, bright, r, shadow)
	local b = box("Filament", c, 1.38, 0.12, 0.83, color, "Neon", false, lights)
	local l = F(b, "Pool", "PointLight")
	l.Color = col(color)
	l.Brightness = bright * (if r >= 24 then 0.21 elseif r >= 18 then 0.38 else 0.49)
	l.Range = r
	l.Shadows = shadow or false
	return b
end
local function sign(c, w, h, txt, back, fg)
	local p = box("Enamel", c, w, h, 0.13, back or "273735", "Metal", false, dec)
	local gui = F(p, "Face", "SurfaceGui")
	gui.Face = Enum.NormalId.Back
	gui.CanvasSize = Vector2.new(w * 36, h * 36)
	gui.LightInfluence = 0.34
	gui.MaxDistance = 112
	local l = F(gui, "Letterpress", "TextLabel")
	l.BackgroundTransparency = 1
	l.Size = UDim2.fromScale(0.96, 0.89)
	l.Position = UDim2.fromScale(0.02, 0.04)
	l.TextColor3 = col(fg or "f6dfab")
	l.TextScaled = true
	l.Font = Enum.Font.RobotoCondensed
	l.Text = txt
	return p
end
local function post(x, y, z)
	local p = cf(x, y, z)
	mesh("Pier", p * C(0, 8, 0))
	local b = marker(st, "PierCore", p * C(0, 8, 0), 3.06, 16, 3.06)
	b.CanCollide = true
	b.CanQuery = true
end
local function rail(c, len)
	local n = math.ceil(len / 12)
	for i = 1, n do
		mesh("Rail", c * C((i - 0.5) * len / n - len / 2, 1.925, 0), dec, V(len / 12 / n, 1, 1))
	end
	local p = marker(st, "RailGuard", c * C(0, 1.88, 0), len, 3.76, 0.34)
	p.CanCollide = true
	p.CanQuery = true
end
local function floor(x, y, z, w, d)
	box("Parquet", cf(x, y - 0.68, z), w, 1.36, d, "675142", "WoodPlanks", true)
end
floor(0, 7, 0, 164, 148)
for _, s in { -1, 1 } do
	floor(60 * s, 24, 0, 44, 148)
	floor(0, 24, 58 * s, 76, 32)
end
box("Coffer", cf(0, 45, 0), 165, 2, 149, "595955", "Concrete", true)
for _, side in { { 0, -74, 0 }, { 0, 74, 180 }, { 82, 0, -90 }, { -82, 0, 90 } } do
	local c = cf(side[1], 7, side[2], side[3])
	local w = if side[1] == 0 then 166 else 148
	box("Shell", c * C(0, 18.5, 0), w, 37, 1.1, "989283", "Concrete", true)
	for _, h in { 0, 17 } do
		box("Distemper", c * C(0, h + 3.56, 0.65), w, 7.12, 0.25, "3e5958", "Concrete")
		for _, z in { 0.46, 7.16, 15.98 } do
			box("Dado", c * C(0, h + z, 0.86), w, 0.33, 0.33, "393635")
		end
	end
end
for _, s in { -1, 1 } do
	for _, x in { 38, 60 } do
		for _, z in { -42, -14, 14, 42 } do
			post(s * x, 7, z)
			post(s * x, 24, z)
		end
	end
	for _, y in { 22.6, 39.7 } do
		box("Girder", cf(s * 38, y, 0), 1.6, 1.38, 146, "383634")
		box("Cross", cf(0, y, s * 42), 162, 1.38, 1.56, "383634")
		for _, z in { -14, 14 } do
			box("Joist", cf(60 * s, y, z), 43, 1.05, 1.13, "45403b")
		end
	end
	rail(cf(s * 38, 24, 0, 90), 84)
end
rail(cf(0, 24, 42), 76)
rail(cf(0, 24, -42), 46)
for _, s in { -1, 1 } do
	rail(cf(s * 36.5, 24, -42), 3)
	local x = 29 * s
	-- 34 treads. Ramp carries the humanoid and navmesh.
	for i = 1, 34 do
		box("Tread", cf(x, 6.65 + i * 0.5, -7.5 - i), 11.9, 0.65, 1.025, "735944", "Wood")
		box("Wear", cf(x, 6.985 + i * 0.5, -7.08 - i), 11.94, 0.054, 0.14, "967754")
	end
	local mid = cf(x, 15.5, -25) * R(math.atan(0.5), 0, 0)
	local ramp = marker(st, "StairRamp", mid * C(0, -0.39, 0), 12, 0.74, 38.06)
	ramp.CanCollide = true
	ramp.CanQuery = true
	for _, u in { -5.87, 5.87 } do
		box("Stringer", mid * C(u, -0.4, 0), 0.34, 1.29, 38.6, "3a3937")
		box("Balustrade", mid * C(u, 1.54, 0), 0.18, 3.28, 38, "373638", "Metal", true).Transparency =
			1
		box("Handrail", mid * C(u, 3.19, 0), 0.33, 0.28, 38.4, "986943", "Wood")
		for i = 0, 17 do
			box("Spindle", cf(x + u, 8.76 + i, -8 - i * 2), 0.14, 3.53, 0.14, "413938")
		end
	end
end
for _, z in { -56, -28, 0, 28, 56 } do
	for i = -3, 3 do
		mesh("Truss", cf(i * 23, 41.53, z), dec, V(23 / 24, 1, 1))
	end
	for _, x in { -48, -24, 0, 24, 48 } do
		box("Beam", cf(x, 43.02, z), 1.14, 1.26, 28, "444441")
	end
end
for _, z in { -28, 0, 28 } do
	local c = cf(0, 43.73, z + 10)
	box("Skylight", c, 21, 0.22, 9, "9fbcc3", "Neon")
	for i = -5, 5 do
		box("Louver", c * C(i * 2, -0.25, 0), 0.36, 0.55, 9.32, "474d4c")
	end
	for _, i in { -4.5, 0, 4.5 } do
		box("Vent", c * C(0, -0.25, i), 21, 0.55, 0.23, "494b49")
	end
	lamp(c * C(0, -0.46, 0), "bee1fc", 2.2, 53, z == 0).Transparency = 1
end
for _, s in { -1, 1 } do
	local c = cf(0, 7, s * 72.4, if s == 1 then 180 else 0)
	mesh("Vault", c * C(0, 6.11, 0.61), if s == -1 then door else dec, 1, true).Name = if s
			== -1
		then "DoorLeaf"
		else "Lift"
	sign(
		c * C(0, 13.83, 0.86),
		13,
		2.18,
		if s == -1 then "В Ы Х О Д" else "Л И Ф Т   /   03",
		"642f24"
	)
	for _, x in { -7.6, 7.6 } do
		box("Portal", c * C(x, 7, 0), 2, 14, 2.2, "726e66", "Concrete", true)
		lamp(c * C(x, 10, 1.39), "ffd897", 1.38, 18)
	end
end
mesh("Dial", cf(0, 30, -42.2), dec, 1.24)
sign(cf(0, 21.61, -40.96), 30, 3.23, "А Р Х И В    •    6 6")
for _, s in { -1, 1 } do
	post(16 * s, 7, -42)
	post(16 * s, 7, 42)
	sign(cf(s * 29, 21, 41, 180), 13, 2, "Ф О Н Д   /   0" .. (s + 2))
	for _, z in { -42, -14, 14, 42 } do
		sign(
			cf(s * 38, 16, z, -s * 90) * C(0, 0, 1.55),
			2.52,
			2.43,
			if s == -1 then "А" else "Б",
			"733931"
		)
	end
end
task.wait()
for _, side in { -1, 1 } do
	local x = side * 6.9
	box("WornStrip", cf(x, 7.013, 0), 4.67, 0.025, 95, "49332e", "Fabric")
	for _, u in { -2.14, 2.14 } do
		box("Border", cf(x + u, 7.032, 0), 0.085, 0.018, 95, "957445")
	end
	for _, z in { -40, -12, 12, 40 } do
		local c = cf(59 * side, 7, z)
		for _, y in { 0, 17 } do
			box("Ventilation", c * C(0, 14.6 + y, 0), 0.48, 0.5, 26, "504438")
		end
	end
end
local rng = Random.new(66)
local function stack(x, y, z, a)
	local c = cf(x, y, z, a)
	local p = mesh("Stack" .. rng:NextInteger(0, 2), c * C(0, 5.535, 0), books)
	local b = marker(books, "StackCore", c * C(0, 5.49, 0), 12.32, 10.98, 3.25)
	b.CanCollide = true
	b.CanQuery = true
	p.CastShadow = true
end
local function locker(x, y, z, a)
	local c = cf(x, y, z, a)
	local index = #hide:GetChildren() + 1
	local g = F(hide, "Locker_" .. index, "Model")
	local body = mesh("Locker", c * C(0, 4.66, 0.16), g)
	body.Name = "Body"
	body.CanQuery = true
	for _, i in { -1, 1 } do
		local p = marker(g, "Side", c * C(2.39 * i, 4.55, 0), 0.23, 9.1, 4.3)
		p.CanCollide = true
		p.CanQuery = true
	end
	local p = marker(g, "Back", c * C(0, 4.55, -1.94), 4.8, 9.1, 0.17)
	p.CanCollide = true
	p.CanQuery = true
	marker(g, "InsidePoint", c * C(0, 3.12, 0) * R(0, math.pi, 0))
	marker(g, "ExitPoint", c * C(0, 3.12, 5.8) * R(0, math.pi, 0))
	sign(c * C(0, 6.23, 2.33), 1.55, 0.63, string.format("%03d", index), "d4b782", "2d2524").Parent =
		g
end
local function desk(x, y, z, a, phone)
	local c = cf(x, y, z, a)
	if phone then
		sign(c * C(-3.55, 2.37, 2.12), 1.55, 0.76, "ТЕЛ.", "7d3328")
	end
	mesh("Bureau", c * C(0, 2.3688, 0))
	box("Umbra", c * C(0, 0.027, 0), 9.5, 0.038, 4.45, "130f0b", "SmoothPlastic", false, dec).Transparency =
		0.52
	local p = marker(st, "DeskCore", c * C(0, 1.63, 0), 9.32, 3.26, 4.2)
	p.CanCollide = true
	p.CanQuery = true
	mesh("Chair", c * C(phone and 0.91 or -1, 2.425, 3.42) * R(0, 0.33, 0))
	mesh("Banker", c * C(3, 4.7, 0.38))
	lamp(c * C(3, 5.26, 0.65), "ffdf94", 1.29, 14)
	box("Emerald", c * C(3, 5.59, 0.65), 2.03, 0.26, 1.25, "4cb673", "Neon", false, lights)
	if phone then
		local ph = mesh("Rotary", c * C(-2.28, 4.03, 0.99), phones)
		ph.Name = "Phone_" .. #phones:GetChildren()
		ph.CanQuery = true
	end
	local spot = marker(
		clues,
		"Spot_" .. (#clues:GetChildren() + 1),
		c * C(0.24, 3.63, -0.36),
		1.6,
		0.26,
		1.35
	)
	spot.CanQuery = true
end
for _, y in { 7, 24 } do
	for _, s in { -1, 1 } do
		for _, z in { -48, 0, 48 } do
			stack(78 * s, y, z, 90)
		end
		-- sealed windows to the service tunnels
		for _, z in { -61, -25, 25, 61 } do
			local c = cf(80 * s, y, z, -s * 90)
			local w = if math.abs(z) == 25 then 24 else 11
			box("Frost", c * C(0, 8.36, 0), w, 9.6, 0.28, "3b535c", "Glass")
			for _, h in { 3.52, 6.48, 10.21, 13.18 } do
				box("Frame", c * C(0, h, 0.3), w + 0.4, 0.29, 0.53, "343433")
			end
			local n = if w == 24 then 6 else 3
			for i = 0, n do
				box("Mullion", c * C(-w / 2 + i * w / n, 8.31, 0.3), 0.26, 9.66, 0.45, "363538")
			end
			box("Sill", c * C(0, 3.36, 0.48), w + 0.4, 0.26, 1.43, "70695f", "Concrete")
			for _, h in { 1.15, 1.88 } do
				box("ReturnPipe", c * C(0, h, 0.59), w, 0.29, 0.4, "573c2c")
			end
		end
		for _, z in { -53, -27, 0, 27, 53 } do
			stack(53 * s, y, z, 90)
			if z ~= 0 and math.abs(z) < 50 then
				stack(65 * s, y, z, 90)
			end
		end
		for _, z in { -70, 70 } do
			for _, x in { 19, 45 } do
				stack(x * s, y, z, 0)
			end
			for _, x in { 32, 58 } do
				local c = cf(x * s, y, z, z > 0 and 180 or 0)
				box("Grille", c * C(0, 5.95, 0), 11.8, 11.9, 2.1, "373a38", "DiamondPlate", true)
				for i = -2, 2 do
					box("Division", c * C(i * 2.3, 5.91, 1.15), 0.21, 11.9, 0.36, "5a5347")
				end
				for _, h in { 1, 9, 11.91 } do
					box("Sash", c * C(0, h, 1.32), 11.9, 0.32, 0.46, "76654c")
				end
				sign(
					c * C(0, 7.13, 1.51),
					6.61,
					1.96,
					"С Е К Т О Р  " .. (x == 32 and "12" or "18")
				)
			end
		end
		for _, z in { -54, 54 } do
			stack(27 * s, y, z, 0)
		end
		for _, z in { -34, 0, 34 } do
			local c = cf(s * 71, y + 10.53, z)
			mesh("Pendant", c * C(0, 2.72, 0))
			lamp(c * C(0, -0.18, 0), "ffdeaa", 1.53, 20)
			local b = cf(s * 45, y + 10.53, z)
			mesh("Pendant", b * C(0, 2.72, 0))
			lamp(b * C(0, -0.21, 0), "cde4e5", 1.24, 22)
		end
		for _, z in { -59, 59 } do
			local c = cf(s * 11, y + 10.53, z)
			mesh("Pendant", c * C(0, 2.72, 0))
			lamp(c * C(0, -0.22, 0), "ffd498", 1.64, 24)
		end
		locker(65 * s, y, 0, -90 * s)
		locker(40 * s, y, -55, 180)
		if y == 7 then
			locker(40 * s, y, 55, 0)
		end
		desk(s * 14, y, -55, 0, y == 24 and s == 1)
		desk(s * 13, y, 55, 180, false)
		desk(s * 53, y, 10, 0, y == 7)
	end
	task.wait()
end
for _, s in { -1, 1 } do
	for _, z in { -31, -18, 30 } do
		stack(45 * s, 7, z, 90)
	end
	for _, z in { -27, 0, 27 } do
		if z ~= -27 then
			stack(s * 23, 7, z, 0)
		end
		mesh("Catalogue", cf(14 * s, 10.14, z, -90 * s))
		local b = marker(st, "FilingCore", cf(14 * s, 10, z, 90), 8, 6, 3.8)
		b.CanCollide = true
		b.CanQuery = true
	end
	for _, z in { -15, 15 } do
		desk(13 * s, 7, z, -90 * s, false)
	end
	for _, z in { -30, 0, 30 } do
		local c = cf(s * 12, 25.62, z)
		mesh("Pendant", c * C(0, 2.72, 0))
		box("Cord", c * C(0, 11.81, 0), 0.081, 13, 0.081, "24221e")
		lamp(c * C(0, -0.23, 0), "ffdeac", 2.22, 32)
	end
	for _, y in { 7, 24 } do
		for _, z in { -13, 26 } do
			local c = cf(s * (if z > 0 then 59 else 71), y, z, 90)
			local n = if (y == 24) == (z > 0) then "Shards" else "Scatter"
			local t = marker(
				traps,
				"Trap_" .. (#traps:GetChildren() + 1),
				c * C(0, 0.09, 0),
				6,
				0.17,
				4.3
			)
			t:SetAttribute("Kind", n)
			t.CanTouch = true
			t.CanQuery = true
			mesh(n, c * C(0, 0.09, 0), dec, 1.12)
		end
	end
end
for _, z in { -29, 1, 31 } do
	desk(0, 7, z, 0, false)
	mesh("Scatter", cf(4, 7.077, z + 1, 15))
end
for _, s in { -1, 1 } do
	for _, z in { -15, 15 } do
		mesh("Scatter", cf(17 * s, 7.09, z - 3, 35))
		if z > 0 then
			stack(34 * s, 7, 25, 90)
		end
	end
	for _, x in { 20, 46 } do
		for _, y in { 7, 24 } do
			for _, z in { -47, 47 } do
				mesh("Scatter", cf(s * x, y + 0.078, z, rng:NextInteger(0, 360)))
			end
		end
	end
	for _, z in { -32, 32 } do
		mesh("Catalogue", cf(46 * s, 27.14, z, -90 * s))
		box("FileCore", cf(46 * s, 27, z, 90), 7.94, 6, 3.72, "423428", "Wood", true)
	end
end
for i = 1, 4 do
	marker(sp, "Spawn_" .. i, cf((i - 2.5) * 5, 7.25, 63), 3, 0.5, 3)
end
local function wp(x, y, z)
	marker(way, "Archive_WP_" .. (#way:GetChildren() + 1), cf(x, y + 0.55, z), 2, 0.5, 2)
end
for _, y in { 7, 24 } do
	for _, s in { -1, 1 } do
		for _, z in { -62, -40, -14, 14, 40, 62 } do
			wp(71 * s, y, z)
		end
		for _, z in { -46, 46 } do
			wp(42 * s, y, z)
			wp(8 * s, y, z)
		end
		for _, z in { -13, 14 } do
			wp(s * 59, y, z + 6)
		end
		wp(s * 46, y, -8)
	end
end
for _, s in { -1, 1 } do
	for _, z in { -35, -10, 11, 36 } do
		wp(7 * s, 7, z)
	end
	wp(s * 31, 7, -4.5)
	wp(s * 29, 24, -47)
end
-- staged, then swap
assert(B.BeforeArchiveRedesign and #B.BeforeArchiveRedesign:GetDescendants() == 419)
old.Parent = nil
root.Parent = workspace.Map
game:GetService("ChangeHistoryService"):SetWaypoint("Archive | reading rooms")
return #root:GetDescendants()
