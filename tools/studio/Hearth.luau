local room = M.Hub_Lobby
local details = room.Details
local g = group("Station66_Hearth")
local f = face(15, 9, 5.13, 180)
paint(details.StoveBody, "343f40", metal)
paint(details.StoveTopRim, "2c383d", metal)
paint(details.StoveEmbers, "f78339", neon)
details.StoveEmbers.PointLight.Range = 24
details.StoveEmbers.PointLight.Brightness = 1.32
for _, a in
	{
		{ 7.62, 4.14, 0.3, tar },
		{ 7.81, 4.11, 0.08, copper },
		{ 10.72, 4.04, 0.15, copper },
		{ 11.49, 4.06, 0.17, copper },
		{ 12.12, 1.64, 0.24, tar },
		{ 12.44, 1.2, 0.13, copper },
		{ 16.48, 1.12, 0.20, brass },
		{ 21.68, 1.6, 0.43, tar },
	}
do
	rod(g, V(15, a[1] - a[3] * 0.5, 3), V(15, a[1] + a[3] * 0.5, 3), a[2], a[4])
end
for _, k in { -1, 1 } do
	box(g, f, 0, 0.75 * k, 0, 2.94, 0.29, 0.34, copper, metal)
	box(g, f, k * 1.24, 0, 0, 0.28, 1.5, 0.37, copper, metal)
	for _, y in { -0.73, 0.73 } do
		disc(g, f * C(k * 1.23, y, -0.20), 0.16, 0.08, brass, metal)
	end
end
for k = -2, 2 do
	box(g, f, 0.35 * k, 1.25, 0.14, 0.21, 0.34, 0.24, tar, metal)
end
rod(g, V(16.75, 9, 5.17), V(16.75, 9, 5.68), 0.13, copper)
rod(g, V(16.75, 9, 5.68), V(17.33, 9, 5.68), 0.26, "623423", wood)
-- Kettle with a hinged handle, lid and rising spout.
local pot = V(14, 12.10, 3.71)
for _, a in
	{
		{ 0.05, 1.46, 0.11, tar },
		{ 0.46, 1.36, 0.74, "957053" },
		{ 0.85, 1.39, 0.12, brass },
		{ 0.99, 1.07, 0.19, copper },
		{ 1.14, 0.30, 0.18, tar },
	}
do
	rod(g, pot + V(0, a[1] - a[3] / 2, 0), pot + V(0, a[1] + a[3] / 2, 0), a[2], a[4])
end
for _, k in { -1, 1 } do
	rod(g, pot + V(0.66 * k, 0.55, 0), pot + V(0.56 * k, 1.6, 0), 0.09, tar)
end
rod(g, pot + V(-0.56, 1.6, 0), pot + V(0.56, 1.6, 0), 0.17, tar, wood)
rod(g, pot + V(0, 0.36, 0.44), pot + V(0, 0.99, 1.25), 0.29, brass)
rod(g, pot + V(0, 0.99, 1.25), pot + V(0, 1.14, 1.47), 0.35, copper)
-- Woven borders. Each pair of overlapping diamonds has a distinct elevation.
local rug = C(15, 6.35, 3)
local cloth = Enum.Material.Fabric
paint(details.RugOuter, "5a2925")
paint(details.RugInner, "7d3834")
for _, k in { -1, 1 } do
	for _, a in
		{ { 5.19, 0.12, bone }, { 4.54, 0.094, ochre }, { 4.18, 0.20, ink }, { 3.91, 0.071, bone } }
	do
		local v = a[1]
		box(g, rug, 0, 0, k * v, 2 * v + 5, a[2] * 0.1 + 0.025, a[2], a[3], cloth)
		box(g, rug, k * (v + 2.5), 0, 0, a[2], 0.029, 2 * v, a[3], cloth)
	end
	for j = -5, 5 do
		local pattern = rug * C(1.15 * j, 0, k * 3.35) * A(0, rad(45), 0)
		box(g, pattern, 0, 0, 0, 0.51, 0.032, 0.51, bone, cloth)
		box(g, pattern, 0, 0.022, 0, 0.27, 0.029, 0.27, ink, cloth)
	end
	for j = -2, 2 do
		local pattern = rug * C(k * 5.7, 0, 1.12 * j) * A(0, rad(45), 0)
		box(g, pattern, 0, 0, 0, 0.56, 0.032, 0.56, ochre, cloth)
	end
end
local mat = C(3.5, 6.24, -11.86)
box(g, mat, 0, 0, 0, 15.4, 0.063, 4.46, "2b4345", cloth)
for _, k in { -1, 1 } do
	box(g, mat, 0, 0.03, 1.85 * k, 14.75, 0.04, 0.11, brass, cloth)
	box(g, mat, 7.35 * k, 0.03, 0, 0.11, 0.04, 3.7, brass, cloth)
end
-- Shipping bench and loose freight near the blocked entry.
for _, p in details:GetChildren() do
	if p.Name:match("^Crate%d") then
		for _, k in { -1, 1 } do
			box(
				g,
				p.CFrame,
				k * p.Size.X * 0.31,
				0,
				0,
				0.16,
				p.Size.Y + 0.07,
				p.Size.Z + 0.08,
				tar,
				metal
			)
		end
		box(g, p.CFrame, 0, 0, -0.5 * p.Size.Z, 1.02, 0.68, 0.05, cream)
		box(g, p.CFrame, 0, -0.09, -0.5 * p.Size.Z - 0.04, 0.87, 0.15, 0.05, ink)
	end
end
parcel(g, face(-12, 8.99, 19.46, 11), 2.65, 1.34, 1.82)
parcel(g, face(-14.45, 8.77, 19.82, -7), 1.67, 0.89, 1.24, "896143")
parcel(g, face(-12.41, 10.08, 19.45, -4), 1.55, 0.84, 1.23, "a56135")
local notice = panel(g, face(-22, 14.32, 23.66, 0), 4.88, 6.47, "c6b791", tar)
rect(notice, 0.5, 0.51, 0.926, 0.921, cream)
rect(notice, 0.5, 0.292, 0.851, 0.37, red)
label(notice, "66", 0.5, 0.29, 0.8, 0.35, cream, Enum.Font.GothamBlack)
label(notice, "ПОСЛЕДНЯЯ", 0.5, 0.586, 0.83, 0.171, ink)
label(notice, "СМЕНА", 0.5, 0.758, 0.79, 0.16, ink, Enum.Font.GothamBlack)
rect(notice, 0.5, 0.886, 0.85, 0.043, red)
return commit(room, g)
