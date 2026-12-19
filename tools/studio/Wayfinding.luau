local room = M.Hub_Lobby
local g = group("Station66_Routes")
-- Frames start at floor level. Red and green are reserved for the real lock lamps.
local routes = {
	{ face(-28, 6.20, 0, -90), 10, 11, "01", "СОРТИРОВКА", ochre },
	{
		face(28, 6.20, -4, 90),
		10,
		11,
		"02",
		"КОТЕЛЬНАЯ",
		"eba682",
		I.Door_Wing2,
		Enum.NormalId.Left,
		"НУЖЕН ПРОПУСК",
	},
	{
		face(20, 6.20, -24, 180),
		10,
		11,
		"03",
		"АРХИВ",
		"90d1e0",
		I.Door_Wing3,
		Enum.NormalId.Back,
		"НУЖЕН КЛЮЧ",
	},
	{ face(-17, 6.20, -24, 180), 14, 12, "Г", "ГАРАЖ", bone },
}
for _, a in routes do
	local f, w, h, id, title, accent, door, side, hint = table.unpack(a)
	local frame = group(title, g)
	local garage = (id == "Г")
	for _, k in { -1, 1 } do
		local x = k * (w / 2 + 0.34)
		box(frame, f, x, h / 2, -0.12, 0.69, h, 0.47, ink, metal, "Post")
		box(frame, f, x, 0.6, -0.17, 0.90, 1.2, 0.61, enamel, metal, "Boot")
		box(frame, f, x, 6.17, -0.365, 0.17, 9.48, 0.06, accent, metal)
		box(frame, f, x, 4.92, -0.44, 0.86, 1.63, 0.14, accent, metal)
		for j = -1, 1 do
			box(
				frame,
				f * C(x, 4.92 + 0.48 * j, -0.532) * A(0, 0, rad(18)),
				0,
				0,
				0,
				0.84,
				0.19,
				0.038,
				tar,
				metal
			)
		end
	end
	box(frame, f, 0, h + 0.16, -0.08, w + 1.7, 0.32, 0.67, tar, metal)
	box(frame, f, 0, h + 0.29, -0.43, w + 1.34, 0.13, 0.1, accent, metal)
	if id == "01" then
		light(box(frame, f, 0, h + 0.77, -0.33, 2.4, 0.32, 0.19, "ffdf9c", neon), "ffce83", 13, 0.6)
	else
		box(frame, f, 0, h + 0.73, -0.10, 2.14, 1.07, 0.38, tar, metal, "SignalBox")
	end
	local sy = garage and 14.55 or 13.95
	route(
		frame,
		f * C(0, sy, -0.55),
		id,
		title,
		accent,
		garage and 11 or 10.6,
		garage and 2.18 or 2.85
	)
	box(frame, f, 0, 0.027, -0.60, w, 0.048, 1.08, tar, Enum.Material.DiamondPlate)
	for _, z in { -0.13, -1.08 } do
		box(frame, f, 0, 0.06, z, w, 0.04, 0.09, accent)
	end
	-- Print directly on solid doors. The inventory service turns the print off as they open.
	if door then
		paint(door, enamel, metal)
		local old = door:FindFirstChild("StationPrint")
		if old then
			old:Destroy()
		end
		local s = surface(door, side, 70, 36)
		s.Enabled = door:GetAttribute("IsLocked") == true
		for _, k in { -1, 1 } do
			rect(s, 0.5 + 0.455 * k, 0.5, 0.017, 1, ink)
			rect(s, 0.5 + 0.415 * k, 0.5, 0.007, 1, bone)
			rect(s, 0.5, 0.5 + 0.371 * k, 1, 0.025, ink)
			for n = 0, 2 do
				rect(s, 0.50, 0.5 + k * (0.30 - 0.038 * n), 0.40, 0.017, ink)
			end
		end
		rect(s, 0.5, 0.50, 0.68, 0.298, ink)
		rect(s, 0.5, 0.50, 0.66, 0.283, accent)
		label(s, id .. "   /   " .. title, 0.50, 0.45, 0.595, 0.118, ink, Enum.Font.GothamBlack)
		label(s, hint, 0.50, 0.56, 0.56, 0.07, ink, Enum.Font.RobotoMono)
	end
end
for _, p in room.Details_Doors:GetChildren() do
	if p.Name == "Sign" then
		p.SurfaceGui.Enabled = false
		p.Transparency = 1
		p.CanCollide = false
	end
end
paint(I.Door_Garage, "425561", metal)
for _, v in I.Door_Garage:GetChildren() do
	if v.Name == "GateStripe" then
		paint(v, ochre, metal)
	elseif v.Name == "GateRib" then
		paint(v, ink, metal)
	end
end
local kp = face(-8.60, 11.2, -23.35, 180)
for n = 1, 3 do
	for m = 1, 3 do
		box(
			g,
			kp,
			(2 - m) * 0.48,
			-n * 0.43,
			-0.05,
			0.35,
			0.29,
			0.15,
			if n == 3 and m == 3 then red else bone,
			metal
		)
	end
end
local b = I.ObjectiveBoard
local u = b.SurfaceGui:FindFirstChildOfClass("TextLabel")
paint(b, "254c48", wood)
b.SurfaceGui.LightInfluence = 0.1
u.Font = Enum.Font.GothamBold
u.BackgroundTransparency = 1
u.TextScaled = true
u.TextWrapped = true
u.Size = UDim2.fromScale(0.9, 0.86)
u.AnchorPoint = Vector2.new(0.5, 0.5)
u.Position = UDim2.fromScale(0.5, 0.5)
u.TextColor3 = color(cream)
for _, k in { -1, 1 } do
	box(g, b.CFrame, 0, k * 2.5, -0.22, 7.43, 0.21, 0.38, "5b3d28", wood)
	box(g, b.CFrame, k * 3.56, 0, -0.22, 0.2, 5, 0.38, "5b3d28", wood)
end
box(g, b.CFrame, 0, -2.52, -0.5, 5.3, 0.15, 0.55, copper, wood)
box(g, b.CFrame, 1.2, -2.39, -0.51, 0.69, 0.11, 0.12, cream)
local q = face(0, 6.2, 24, 0)
local s = panel(g, q * C(0, 13.42, -0.49), 10.85, 2.54, red, brass)
label(s, "ВХОД ЗАВАЛЕН", 0.5, 0.5, 0.91, 0.59)
for _, k in { -1, 1 } do
	box(g, q, k * 5.31, 5.6, -0.16, 0.58, 11.2, 0.72, "4a3024", wood)
	for _, x in { 0.55, 4.48 } do
		box(g, q, k * x, 5.5, -0.07, 0.19, 10.97, 0.41, copper, wood)
	end
	for _, y in { 0.49, 4, 6.17, 10.55 } do
		box(g, q, k * 2.5, y, -0.09, 4.92, 0.27, 0.3, "5e3925", wood)
	end
	box(g, q, k * 2.51, 8.38, -0.028, 3.42, 3.65, 0.12, "b6cccf", Enum.Material.Ice)
end
box(g, q, 0, 11.38, -0.12, 11.56, 0.60, 0.7, "4a3024", wood)
return commit(room, g)
