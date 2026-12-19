local room = M.Hub_Lobby
local g = group("Station66_Winter")
local details = room.Details
for _, wall in
	{
		{ face(-28, 6.2, 14.5, -90), 19 },
		{ face(-28, 6.2, -14.5, -90), 19 },
		{ face(28, 6.2, -16.5, 90), 15 },
		{ face(28, 6.2, 12.5, 90), 23 },
		{ face(16.5, 6.2, 24), 23 },
		{ face(-16.5, 6.2, 24), 23 },
		{ face(-26, 6.2, -24, 180), 4 },
		{ face(-7.4, 6.2, -24, 180), 5.2 },
		{ face(13.5, 6.2, -24, 180), 3 },
		{ face(26.5, 6.2, -24, 180), 3 },
	}
do
	wainscot(g, wall[1], wall[2], 4.65)
end
for _, k in { -1, 1 } do
	for _, z in { -23.67, 23.67 } do
		box(g, C(), 27.7 * k, 14.2, z, 0.62, 16, 0.66, enamel, wood)
	end
	for _, z in { 14, 4, -8 } do
		box(g, C(), k * 26.76, 20.91, z, 2.5, 0.35, 1.58, tar, metal)
		box(g, C(), k * 25.88, 21.55, z, 0.31, 1.33, 1.55, copper, metal)
	end
	box(g, C(), 27.75 * k, 21.65, 0, 0.5, 0.74, 48, "4e3529", wood)
	box(g, C(), 27.61 * k, 21.2, 0, 0.34, 0.19, 48, brass, metal)
	shade(g, C(k * 17, 19.18, 9), 1.22)
	rod(g, V(k * 17, 18.28, 9), V(k * 17, 18.5, 9), 0.62, brass)
end
-- Painted winter landscape seen through a recess. No view into adjacent play spaces.
for index, f in
	{
		face(16, 14.2, 24),
		face(-16, 14.2, 24),
		face(-28, 14.2, 14, -90),
		face(-28, 14.2, -14, -90),
		face(28, 14.2, 14, 90),
		face(28, 14.2, -18, 90),
	}
do
	local window = group("Window" .. index, g)
	local pane = box(window, f, 0, 0, 0.57, 6, 6, 0.08, "5097ba", nil, "WinterSky")
	local gui = surface(pane, nil, 68, 30)
	gui.LightInfluence = 0.05
	gui.Brightness = 0.82
	local sky = rect(gui, 0.5, 0.5, 1, 1, "ffffff")
	local gradient = Instance.new("UIGradient")
	gradient.Rotation = 90
	gradient.Color = ColorSequence.new(color("163854"), color("a3d9ea"))
	gradient.Parent = sky
	local rng = Random.new(index * 661)
	for i = 1, 5 do
		local x, ht = i * 0.21 - 0.13, rng:NextNumber(0.19, 0.48)
		rect(gui, x, 1 - ht / 2, 0.215, ht, "3c5b72")
		for _, k in { -1, 1 } do
			rect(
				gui,
				x + k * 0.039,
				1.059 - ht,
				0.032,
				0.046,
				if i % 2 == 1 then "ffdf98" else "88a1b0"
			)
		end
	end
	for i = 1, 12 do
		rect(gui, rng:NextNumber(0.02, 0.98), rng:NextNumber(0, 0.93), 0.011, 0.019, "def3ff", 18)
	end
	rect(gui, 0.5, 0.955, 1.10, 0.18, "c3e5f0", if index % 2 == 0 then -5 else 5)
	for _, k in { -1, 1 } do
		box(window, f, k * 3.08, 0, -0.07, 0.27, 6.6, 0.34, tar, wood)
		box(window, f, 0, k * 3.08, -0.07, 6.78, 0.28, 0.36, tar, wood)
		box(window, f, k * 2.88, 0, 0.01, 0.11, 6.1, 0.28, brass, wood)
	end
	box(window, f, 0, 0, 0.13, 0.21, 6, 0.34, enamel, wood)
	box(window, f, 0, 0.53, 0.13, 6, 0.20, 0.34, enamel, wood)
	box(window, f, 0, -3.15, -0.23, 7, 0.29, 0.87, "674432", wood)
	box(window, f, 0, -2.90, 0.04, 5.78, 0.24, 0.61, "ccdfed", Enum.Material.Snow)
end
-- Circular railway clock at the corner of the counter.
local clock = details.WallClockFace
local cf = face(clock.Position.X, clock.Position.Y, clock.Position.Z, 180)
clock.SurfaceGui.Enabled = false
for n = 1, 12 do
	box(
		g,
		cf * A(0, 0, rad(n * 30)),
		0,
		1.35,
		-0.267,
		if n % 3 == 0 then 0.16 else 0.085,
		0.30,
		0.04,
		ink
	)
end
for _, a in
	{ { "HourHand", 320, 0.17, 1.06, -0.31, tar }, { "MinuteHand", 240, 0.095, 1.56, -0.37, red } }
do
	box(g, cf * A(0, 0, rad(a[2])), 0, a[4] * 0.36, a[5], a[3], a[4], 0.065, a[6], metal, a[1])
end
disc(g, cf * C(0, 0, -0.42), 0.27, 0.13, brass, metal)
-- Period wall calendar by the mailboxes.
local cal = panel(g, face(-27.52, 15.55, 8.1, -90), 4, 5.05, "d5c6a1", ink)
rect(cal, 0.5, 0.18, 0.94, 0.255, red)
label(cal, "ДЕКАБРЬ", 0.5, 0.18, 0.81, 0.164, cream)
label(cal, "31", 0.5, 0.556, 0.88, 0.46, red, Enum.Font.GothamBlack)
label(cal, "КОНЕЦ СМЕНЫ  /  00:00", 0.5, 0.865, 0.88, 0.11, ink, Enum.Font.RobotoMono)
for _, p in details:GetChildren() do
	if p.Name == "MailboxDoor" then
		paint(p, "245357", metal)
		local pos = p.Position
		disc(g, face(pos.X + 0.135, pos.Y - 0.37, pos.Z, -90), 0.21, 0.15, brass, metal)
	elseif p.Name == "LampBulb" then
		p.CanCollide = false
	elseif p.Name == "Bulb" then
		p.Size = V(0.38, 0.48, 0.38)
		local pos = p.Position
		rod(g, pos + V(0, 0.18, 0), V(pos.X, 20.75, pos.Z), 0.095, tar)
		p.CanCollide = false
		local colors = { "ffd588", "fe6b4e", "47dcbc", "fce482" }
		paint(p, colors[1 + math.round((pos.X + 26) / 3.47) % 4], neon)
	end
end
return commit(room, g)
