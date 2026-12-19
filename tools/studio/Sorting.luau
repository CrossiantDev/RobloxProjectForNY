local room = M.Wing1_Sorting
local p = room.Props
local lift = p.FreightLift
local g = group("Station66_Sorting")
local l = group("FreightLift", g)
local f = face(-61, 6.2, 0, -90)
for _, k in { -1, 1 } do
	local wall = face(-52, 6.2, 16 * k, if k == 1 then 0 else 180)
	wainscot(g, wall, 44, 5.46, "385763")
	box(g, wall, 0, 11.94, -0.15, 43.96, 0.38, 0.3, enamel, metal)
	rod(g, V(-73, 17.29, k * 15.34), V(-30, 17.29, k * 15.34), 0.50, if k == 1 then red else enamel)
	for _, x in { -34, -44, -54, -64, -72 } do
		local z = k * 15.34
		rod(g, V(x - 0.12, 17.29, z), V(x + 0.12, 17.29, z), 0.66, copper)
		box(g, C(x, 18.09, z), 0, 0, 0, 0.24, 1.6, 0.23, tar, metal)
	end
	for _, x in { -35, -51, -66 } do
		box(g, C(x, 13.13, k * 15.77), 0, 0, 0, 0.51, 13.86, 0.42, enamel, metal)
		box(g, C(x, 19.49, k * 14.22) * A(rad(k * 42), 0, 0), 0, 0, 0, 0.42, 4.5, 0.39, tar, metal)
	end
	-- Slip guards, protective mesh, guide channels and cage handrails.
	local x = k * 6.5
	for _, y in { 1, 5.12, 9.75 } do
		box(l, f, x, y, 5.9, 0.5, 0.21, 11.32, ochre, metal)
	end
	for plane = 0, 10 do
		box(l, f, x, 7.48, 0.9 + plane, 0.16, 4.4, 0.17, tar, metal)
	end
	for _, y in { 1.23, 10.12, 12.76 } do
		box(l, f, x, y, 0.5, 1.16, 0.27, 1.19, copper, metal)
	end
	box(l, f, x, 5.57, -0.07, 0.81, 8.33, 0.18, ochre, metal)
	for n = 1, 9 do
		box(
			l,
			f * C(x, 1.1 + n * 0.89, -0.18) * A(0, 0, rad(24 * k)),
			0,
			0,
			0,
			0.83,
			0.33,
			0.05,
			tar,
			metal
		)
	end
	for _, j in { -1, 1 } do
		box(l, f, k * 4.88 + j * 0.27, 6.70, 11.33, 0.19, 12.75, 0.4, brass, metal)
	end
end
for _, x in { -35, -51, -66 } do
	box(g, C(), x, 19.80, 0, 0.61, 0.64, 31.9, tar, metal)
end
for _, x in { -40, -56 } do
	box(g, C(), x, 19.92, 0, 3.45, 0.37, 1.67, tar, metal)
	for _, j in { -1, 1 } do
		box(g, C(), x + 1.47 * j, 19.56, 0, 0.15, 0.53, 1.4, brass, metal)
	end
end
lift.LiftSignBoard.SurfaceGui.Enabled = false
route(l, f * C(0, 11.93, -0.6), "01", "ГРУЗОВОЙ ЛИФТ", ochre, 12.21, 2.35)
local s = panel(l, f * C(0, 6.54, 11.13), 8.12, 6.74, enamel, tar)
label(s, "СКЛАД", 0.5, 0.241, 0.8, 0.23, cream)
label(s, "66", 0.5, 0.643, 0.75, 0.46, ochre, Enum.Font.GothamBlack)
rect(s, 0.5, 0.378, 0.81, 0.013, brass)
for i = -5, 5 do
	box(l, f, i * 1.16, 0.475, -0.38, 0.55, 0.13, 0.77, tar, metal)
end
local call = panel(l, f * C(8.53, 6.54, -0.78), 2.98, 2.46, green, brass)
label(call, "ВЫЗОВ", 0.5, 0.32, 0.87, 0.38)
rect(call, 0.415, 0.68, 0.25, 0.076, cream, 33)
rect(call, 0.585, 0.68, 0.25, 0.076, cream, -33)
box(l, f, 8.53, 4.54, -0.78, 0.29, 3, 0.31, green, metal)
paint(p.LiftConsolePost, ochre, metal)
paint(p.LiftConsoleHead, tar, metal)
local control = face(-59.18, 9.12, 8.50, -90)
disc(l, control, 1.2, 0.26, tar, metal)
local b = disc(l, control * C(0, 0, -0.16), 0.84, 0.2, "49e7a2", neon)
light(b, "7cffca", 7, 0.39)
for _, k in { -1, 1 } do
	box(l, control, 0, -1.82 + k * 0.32, 0, 1.94, 0.24, 0.19, tar, metal)
end
paint(p.FloorGuideLine, "55442f", Enum.Material.DiamondPlate)
for _, k in { -1, 1 } do
	box(g, C(), -45.96, 6.27, k * 0.56, 28.02, 0.034, 0.12, ochre)
	for i = 0, 6 do
		box(
			g,
			C(-33.6 - i * 4, 6.276, k * 0.188) * A(0, rad(-k * 42), 0),
			0,
			0,
			0,
			0.64,
			0.028,
			0.15,
			ochre
		)
	end
end
-- Offset the induction board out of the wall and above the cartons.
local memo = p.ShiftMemoBoard
memo.CFrame = C(-49, 13.69, -15.50)
memo.Size = V(13.5, 6.36, 0.34)
memo.SurfaceGui.Enabled = false
local info = panel(g, face(-49, 13.69, -15.22, 180), 13.65, 6.55, ink, brass)
label(info, "БРИГАДА СКЛАДА", 0.5, 0.171, 0.89, 0.19, cream)
for i, a in
	{
		{ "БЕГУН", "Ящики и зажимы" },
		{ "КООРДИНАТОР", "Код и приманки" },
		{ "ДИСПЕТЧЕР", "Ворота секторов" },
	}
do
	local y = 0.175 + 0.215 * i
	rect(info, 0.245, y, 0.426, 0.162, ochre)
	label(info, a[1], 0.245, y, 0.405, 0.132, ink)
	label(info, a[2], 0.72, y, 0.471, 0.12)
end
-- Crates retain their existing physics. Everything added is decoration.
for _, v in p:GetChildren() do
	if not v.Name:match("^SideCrate") then
		continue
	end
	local cf = v.CFrame * A(0, if v.Position.Z > 0 then 0 else math.pi, 0)
	local w, h, d = v.Size.X, v.Size.Y, v.Size.Z
	for _, k in { -1, 1 } do
		box(g, cf, w * k * 0.37, 0, 0, 0.22, h + 0.1, d + 0.12, tar, metal)
		box(g, cf, 0, k * (h / 2 - 0.23), -d / 2, w, 0.31, 0.23, "b78a53", wood)
	end
	box(g, cf, 0, 0, -d / 2, 1.7, 1.13, 0.07, cream)
	box(g, cf, 0, -0.16, -d / 2 - 0.055, 1.41, 0.28, 0.042, ink)
	box(g, cf, -0.46, 0.27, -d / 2 - 0.055, 0.36, 0.24, 0.042, red)
end
parcel(g, face(-42.4, 10.64, -14.2, 174), 3.82, 1.62, 2.72)
parcel(g, face(-56.8, 11.14, -14, 176), 3.62, 1.86, 2.6, "845b36")
parcel(g, face(-56.8, 12.91, -14.1, 186), 2.79, 1.66, 2.15, "b39162")
-- A small parcel roller table between bay 66 and the dispatch bench.
local belt = C(-47, 10.65, 13.5)
local support = box(g, belt, 0, -0.34, 0, 16.7, 0.43, 3.09, tar, metal, "Bench")
support.CanCollide = true
support.CanQuery = true
for _, k in { -1, 1 } do
	box(g, belt, 0, 0, 1.58 * k, 16.8, 0.69, 0.26, enamel, metal)
	box(g, belt, 0, 0.18, 1.58 * k, 16.85, 0.12, 0.31, ochre, metal)
	for _, x in { -7.5, -1, 7.5 } do
		box(g, belt, x, -2.18, k * 1.53, 0.34, 4.43, 0.34, tar, metal)
	end
end
for i = 1, 24 do
	local x = -55.25 + i * 0.666
	rod(g, V(x, 10.65, 11.98), V(x, 10.65, 15.02), 0.52, "858785")
end
parcel(g, face(-52, 11.82, 13.5, 3), 3.2, 1.85, 2.48)
parcel(g, face(-48.38, 11.55, 13.61, -6), 2.33, 1.29, 1.8, "855537")
parcel(g, face(-43.74, 12.2, 13.44, 4), 3.34, 2.58, 2.46, "c69b59")
local back = panel(g, face(-46, 15.64, 15.3), 14.04, 2.88, red, brass)
label(back, "ПРИЁМ ПОСЫЛОК", 0.5, 0.5, 0.9, 0.6)
route(g, face(-30.41, 19, 0, 90), "66", "ВЕСТИБЮЛЬ", bone, 10.68, 2.04)
return commit(room, g)
