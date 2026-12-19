-- Postal counter. Existing prompt anchors, bars and screen remain in the booth.
local room = M.Shop_Kiosk
local b = room.Booth
local g = group("Station66_Counter")
local f = face(3.5, 6.2, -14.50, 180)
local h = panel(g, f * C(0, 12.96, 0), 16.9, 3.25, enamel, brass, 0.50)
-- Winged envelope. All artwork is printable at any scale, no external decals.
local badge = rect(h, 0.164, 0.5, 0.128, 0.458, cream)
rect(badge, 0.253, 0.31, 0.62, 0.085, enamel, 33)
rect(badge, 0.747, 0.31, 0.62, 0.085, enamel, -33)
for k = 0, 2 do
	local len = 0.061 - 0.012 * k
	for _, side in { -1, 1 } do
		rect(h, 0.164 + side * (0.073 + len / 2), 0.34 + k * 0.16, len, 0.066, brass)
	end
end
label(h, "ПОЧТА", 0.522, 0.5, 0.383, 0.7, cream, Enum.Font.GothamBlack)
rect(h, 0.847, 0.5, 0.236, 0.82, red)
label(h, "№ 66", 0.847, 0.5, 0.22, 0.59, cream, Enum.Font.GothamBlack)
for _, k in { -1, 1 } do
	box(g, f, k * 8.06, 5.59, 0.56, 0.64, 11.18, 0.94, enamel, wood, "Pilaster")
	for _, y in { 0.55, 3.82, 4.52, 9.93, 10.55 } do
		box(g, f, k * 8.06, y, 0.51, 0.82, 0.19, 1, brass, metal)
	end
	for _, z in { 1.25, 7.65 } do
		box(g, f, k * 8.71, 5.55, z, 0.22, 11.1, 0.22, copper, metal)
	end
	local sf = f * C(k * 8.74, 0, 4.85) * A(0, -k * rad(90), 0)
	wainscot(g, sf, 7.8, 4.45)
	local side = panel(g, sf * C(0, 7.55, -0.08), 5.9, 2.64, red, brass)
	label(side, "№ 66", 0.5, 0.39, 0.86, 0.48)
	label(side, "ОТДЕЛЕНИЕ СВЯЗИ", 0.5, 0.765, 0.87, 0.2, cream, Enum.Font.RobotoMono)
	local ck = f * C(k * 3.5, 2.28, 0.53)
	local s = panel(g, ck, 6.34, 1.65, if k > 0 then green else red, brass)
	label(s, if k > 0 then "МАГАЗИН" else "ДЕЖУРНЫЙ", 0.5, 0.5, 0.88, 0.54)
	box(g, f, k * 3.5, 10.17, 0.69, 6.5, 0.28, 0.55, tar, metal)
	local lightBox = box(g, f, k * 3.5, 10, 0.65, 6.18, 0.16, 0.41, "ffdf9f", neon, "Tube")
	light(lightBox, "ffcb86", 12, 0.82)
	-- Brass feet and postage stamp details below glass.
	box(g, f, k * 5.93, 4.66, 0.86, 1.24, 0.15, 0.97, tar, metal)
	box(g, f, k * 5.93, 4.79, 0.86, 0.90, 0.15, 0.66, brass, metal)
	rod(g, (f * V(k * 5.93, 4.79, 0.86)), (f * V(k * 5.93, 5.23, 0.86)), 0.25, "612e26", wood)
	disc(g, f * C(k * 5.93, 5.26, 0.86) * A(rad(90), 0, 0), 0.53, 0.18, red, wood)
end
for _, a in
	{
		{ 0.28, 0.56, tar },
		{ 0.64, 0.09, brass },
		{ 3.88, 0.13, brass },
		{ 4.3, 0.22, copper },
		{ 10.84, 0.63, red },
		{ 11.22, 0.11, brass },
		{ 14.68, 0.16, brass },
	}
do
	box(
		g,
		f,
		0,
		a[1],
		if a[1] > 10 then -0.08 elseif a[1] > 4 then 0.26 else 0.62,
		if a[1] > 10 then 17.52 else 16.15,
		a[2],
		0.22,
		a[3],
		metal
	)
end
for n = -4, 4 do
	local x = n * 1.8
	for _, y in { 6.84, 9.57 } do
		disc(g, f * C(x, y, 0.99), 0.38, 0.16, brass, metal, "Stud")
	end
end
box(g, f, 0, 9.58, 1, 15.65, 0.15, 0.16, brass, metal)
box(g, f, 0, 6.85, 1, 15.65, 0.15, 0.16, brass, metal)
box(g, f, 0, 4.6, 0.3, 3.36, 0.11, 0.14, brass, metal)
-- A small stack of actual envelopes without covering either action.
for i = 1, 4 do
	local sheet = f * C(-2.34, 4.52 + i * 0.073, 0.95) * A(0, rad(i * 5), 0)
	box(g, sheet, 0, 0, 0, 1.7, 0.067, 1.01, if i % 2 == 0 then cream else bone, nil)
	if i == 4 then
		box(g, sheet, -0.55, 0.037, 0.26, 0.25, 0.026, 0.31, red)
		for j = 1, 3 do
			box(g, sheet, 0.11, 0.037, 0.22 - j * 0.15, 0.75, 0.024, 0.045, ink)
		end
	end
end
paint(b.CounterTop, "4d3024", wood)
paint(b.Glass, "b7d5d9")
b.Glass.Transparency = 0.80
b.Fascia.SurfaceGui.Enabled = false
b.Fascia.Transparency = 1
b.Fascia.CanCollide = false
paint(b.Roof, enamel, metal)
for _, child in b:GetChildren() do
	if child.Name == "Bar" or child.Name == "BarTop" then
		paint(child, "734b2f", metal)
	end
	if child.Name == "Parcel" then
		box(g, child.CFrame, -0.43, 0, 0, 0.15, 1.25, 1.25, bone, Enum.Material.Fabric)
		box(g, child.CFrame, 0.27, 0, 0.605, 0.7, 0.42, 0.04, cream)
	end
end
return commit(room, g)
