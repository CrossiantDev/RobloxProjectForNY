local room = M.Wing2_Boiler
local p = room.Props
local g = group("Station66_Boiler")
local tank = group("Furnace", g)
paint(p.BoilerBody, "394749", metal)
paint(p.BoilerFirebox, "fc8a32", neon)
p.MainPipe.Shape = Enum.PartType.Cylinder
paint(p.MainPipe, copper, metal)
p.MainPipe.Position = V(58, 18.4, 2.20)
rod(g, V(69, 18.4, -4), V(69, 18.4, 2.20), 1.07, copper)
rod(g, V(69, 18.4, -3.03), V(69, 18.4, -2.72), 1.42, brass)
local pipeColor = "884638"
for _, a in
	{
		{ 6.47, 7.95, 0.53, tar },
		{ 6.92, 7.49, 0.28, brass },
		{ 10.51, 7.32, 0.13, copper },
		{ 13.77, 7.53, 0.21, copper },
		{ 14.59, 7.62, 0.5, tar },
		{ 14.97, 6.73, 0.32, copper },
		{ 15.27, 5.71, 0.32, "394749" },
		{ 15.48, 3.35, 0.21, tar },
		{ 15.72, 2.27, 0.36, brass },
		{ 17.21, 1.58, 2.81, tar },
		{ 18.21, 2.04, 0.23, copper },
		{ 19.51, 1.73, 2.96, tar },
		{ 20.63, 2.62, 0.64, ink },
	}
do
	rod(tank, V(69, a[1] - a[3] / 2, -4), V(69, a[1] + a[3] / 2, -4), a[2], a[4])
end
for _, y in { 7.42, 13.35 } do
	for j = 0, 11 do
		disc(tank, C(69, y, -4) * A(0, rad(30 * j), 0) * C(0, 0, -3.62), 0.22, 0.13, brass, metal)
	end
end
local fire = face(64.87, 8.6, -4, 90)
for _, k in { -1, 1 } do
	box(tank, fire, k * 1.66, 0, 0.19, 0.39, 2.85, 1.17, tar, metal)
	box(tank, fire, 0, k * 1.23, 0.19, 3.87, 0.33, 1.17, tar, metal)
	box(tank, fire, 0, k * 1.15, -0.45, 3.56, 0.12, 0.12, copper, metal)
	for j = -1, 1 do
		disc(tank, fire * C(k * 1.67, j * 0.81, -0.46), 0.18, 0.11, brass, metal)
	end
end
for j = -3, 3 do
	box(tank, fire, j * 0.44, 0, -0.16, 0.13, 2.24, 0.20, tar, metal)
	box(
		tank,
		fire,
		j * 0.44,
		-0.8,
		-0.07,
		0.42,
		0.44 + 0.25 * math.sin(j * 2.4),
		0.08,
		"ffe05d",
		neon
	)
end
local coal = box(tank, fire, 0, -0.9, -0.39, 2.95, 0.09, 0.44, "ff823b", neon)
light(coal, "ff7e3e", 19, 1.64)
gauge(tank, face(65.22, 12.1, -4, 90), 2.53, 47)
for k = -1, 1, 2 do
	local z = -4 + 4.65 * k
	rod(tank, V(69, 6.26, z), V(69, 12.06, z), 0.68, pipeColor)
	rod(tank, V(69, 11.96, z), V(69, 11.96, -4), 0.7, pipeColor)
	for _, y in { 6.49, 10.96, 11.92 } do
		rod(tank, V(69, y - 0.13, z), V(69, y + 0.13, z), 1, brass)
	end
	rod(tank, V(69, 10.26, z), V(67.31, 10.26, z), 0.28, brass)
	local wheel = face(67.31, 10.26, z, 90)
	for j = 0, 9 do
		box(tank, wheel * A(0, 0, rad(j * 36)), 0, 0.83, 0, 0.62, 0.17, 0.20, "bf4736", metal)
	end
	for j = 0, 2 do
		box(tank, wheel * A(0, 0, rad(j * 60)), 0, 0, 0, 1.67, 0.12, 0.15, red, metal)
	end
	disc(tank, wheel, 0.46, 0.27, brass, metal)
end
for _, x in { 44.28, 71.72 } do
	rod(g, V(x - 0.28, 18.4, 2.20), V(x + 0.28, 18.4, 2.20), 1.32, tar)
end
for j = 1, 2 do
	local z = j == 1 and -19.12 or 11.15
	rod(g, V(32, 17.54, z), V(75.12, 17.54, z), 0.86, pipeColor)
	rod(g, V(32, 16.25, z), V(74, 16.25, z), 0.44, enamel)
	for _, x in { 32, 37, 42, 47, 52, 57, 62, 67, 72 } do
		rod(g, V(x - 0.14, 17.54, z), V(x + 0.14, 17.54, z), 1.11, copper)
		rod(g, V(x - 0.10, 16.25, z), V(x + 0.10, 16.25, z), 0.66, brass)
		box(g, C(), x, 16.91, z, 0.12, 2.47, 0.13, tar, metal)
	end
	rod(g, V(75.12, 17.54, z), V(75.12, 17.54, -4), 0.83, pipeColor)
	rod(g, V(32, 6.2, z), V(32, 17.69, z), 0.81, pipeColor)
end
rod(g, V(75.12, 17.64, -4), V(75.12, 6.24, -4), 0.91, pipeColor)
for _, x in { 44.19, 49, 52.5, 55.3, 61, 66.4, 71.85 } do
	rod(g, V(x - 0.15, 18.4, 2.20), V(x + 0.15, 18.4, 2.20), 1.52, brass)
end
rod(g, V(50.65, 18.4, 2.20), V(50.65, 18.4, 9.7), 1.06, copper)
rod(g, V(50.65, 18.42, 9.7), V(50.65, 6.21, 9.7), 1.06, copper)
for _, y in { 6.47, 9.12, 14.49, 18.26 } do
	rod(g, V(50.65, y - 0.23, 9.7), V(50.65, y + 0.23, 9.7), 1.34, tar)
end
for _, w in
	{
		{ face(53, 6.2, 12), 46 },
		{ face(53, 6.2, -20, 180), 46 },
		{ face(76, 6.2, -4, 90), 32 },
		{ face(30, 6.2, 6.5, -90), 11 },
		{ face(30, 6.2, -14.5, -90), 11 },
	}
do
	wainscot(g, w[1], w[2], 5.17, "315156")
end
for _, side in { -1, 1 } do
	local portal =
		face(if side == -1 then 53.20 else 54.80, 6.20, -4, if side == -1 then 90 else -90)
	for _, k in { -1, 1 } do
		wainscot(g, portal * C(k * 10.55, 0, 0), 11, 5.16, "315156")
		box(g, portal, k * 5.42, 5.73, -0.17, 0.81, 11.46, 0.44, tar, metal)
		box(g, portal, k * 5.42, 5.54, -0.44, 0.27, 10.48, 0.11, ochre, metal)
		for j = 0, 5 do
			box(
				g,
				portal * C(k * 5.42, 1.08 + j * 0.75, -0.54) * A(0, 0, rad(22 * k)),
				0,
				0,
				0,
				0.78,
				0.31,
				0.07,
				tar,
				metal
			)
		end
	end
	box(g, portal, 0, 11.28, -0.17, 11.65, 0.48, 0.44, tar, metal)
	route(
		g,
		portal * C(0, 12.93, -0.31),
		if side == -1 then "02" else "66",
		if side == -1 then "ТОПКА" else "ВЕСТИБЮЛЬ",
		"eba682",
		9.92,
		2.40
	)
end
local l = panel(g, face(61.63, 13.69, -19.45, 180), 10.26, 3.59, red, brass)
label(l, "ОГНЕОПАСНО", 0.5, 0.32, 0.90, 0.44)
label(l, "СЛЕДИ ЗА ДАВЛЕНИЕМ", 0.5, 0.74, 0.89, 0.22, bone, Enum.Font.RobotoMono)
for _, v in p:GetChildren() do
	if v.Name == "LampBulb" then
		v.Shape = Enum.PartType.Ball
		v.Size = V(0.89, 0.89, 0.89)
		v.CanCollide = false
		shade(g, C(v.Position + V(0, 0.12, 0)), 0.96)
	end
end
local rng = Random.new(66)
local pile = face(68, 7.3, 8.5)
for k = -1, 1, 2 do
	box(g, pile, 0, 0, k * 2.48, 6.5, 2.35, 0.28, enamel, metal)
	box(g, pile, 0, 1.28, k * 2.48, 6.5, 0.19, 0.34, copper, metal)
	box(g, pile, k * 2.96, 0, 0, 0.29, 2.44, 5.1, enamel, metal)
end
for j = 1, 23 do
	local a, b = rng:NextNumber(-2.17, 2.17), rng:NextNumber(-1.68, 1.68)
	local s = rng:NextNumber(0.72, 1.48)
	part(
		g,
		"Coal",
		V(s, s * 0.84, s),
		pile * C(a, 1.70 - 0.19 * (math.abs(a) + math.abs(b)), b) * A(j, 3 * j, -j),
		if j % 3 == 1 then "32383f" else tar,
		Enum.Material.Slate
	)
end
local guide = panel(g, face(43, 13.42, 11.45), 12.47, 3.4, enamel, brass)
label(guide, "ДЕЖУРСТВО В ДОМЕ", 0.5, 0.31, 0.91, 0.38)
label(
	guide,
	"ТОПИТЕ ПЕЧЬ  /  ЧИНИТЕ ОКНА",
	0.5,
	0.718,
	0.88,
	0.22,
	bone,
	Enum.Font.RobotoMono
)
return commit(room, g)
