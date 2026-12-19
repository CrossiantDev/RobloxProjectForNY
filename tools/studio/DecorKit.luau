-- Studio Edit command prelude. Concatenate with exactly one room file.
assert(not game:GetService("RunService"):IsRunning(), "Use Edit mode")
local M = workspace.Map
local I = workspace.Interactables
local V, C, A, rad = Vector3.new, CFrame.new, CFrame.Angles, math.rad
local metal, wood, neon = Enum.Material.Metal, Enum.Material.Wood, Enum.Material.Neon
local ink, enamel, green = "152734", "214854", "33635b"
local brass, copper, bone, cream = "d6ab63", "a3643c", "cbb98c", "fff0c8"
local tar, red, ochre, arctic = "20262b", "993b30", "dc9c42", "7ec5d5"
local function color(hex)
	return Color3.fromHex(hex)
end
local function group(name, parent)
	local g = Instance.new("Folder")
	g.Name = name
	g.Parent = parent
	return g
end
local function commit(room, g)
	local n = #g:GetDescendants()
	assert(n <= 760, "Split the installation into smaller sections")
	local prior = room:FindFirstChild(g.Name)
	if prior then
		assert(prior:GetAttribute("StationDecor"), "Name collision")
		prior:Destroy()
	end
	g:SetAttribute("StationDecor", true)
	g.Parent = room
	task.wait()
	return string.format("%s / %s   %d", room.Name, g.Name, n)
end

local function part(parent, name, size, frame, hex, material, shape)
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide, p.CanTouch, p.CanQuery, p.CastShadow = false, false, false, false
	if shape then
		p.Shape = shape
	end
	p.Size, p.CFrame = size, frame
	p.Color = color(hex)
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end
local function face(x, y, z, yaw)
	return C(x, y, z) * A(0, rad(yaw or 0), 0)
end
-- Local -Z points at the viewer, local -X appears on the viewer's right.
local function box(g, f, x, y, z, w, h, d, hex, mat, name)
	return part(g, name or "Trim", V(w, h, d), f * C(x, y, z), hex, mat)
end
local function disc(g, f, diameter, depth, hex, mat, name)
	return part(
		g,
		name or "Cap",
		V(depth, diameter, diameter),
		f * A(0, rad(90), 0),
		hex,
		mat,
		Enum.PartType.Cylinder
	)
end
local function rod(g, a, b, d, hex, mat, name)
	return disc(
		g,
		CFrame.lookAt((a + b) * 0.5, b),
		d,
		(b - a).Magnitude,
		hex,
		mat or metal,
		name or "Pipe"
	)
end
local function bulb(g, p, d, hex)
	return part(g, "Glass", V(d, d, d), C(p), hex, neon, Enum.PartType.Ball)
end
local function light(p, hex, range, power)
	local l = Instance.new("PointLight")
	l.Color, l.Range, l.Brightness, l.Shadows = color(hex), range, power, false
	l.Parent = p
	return l
end
local function paint(p, hex, mat)
	p.Color = color(hex)
	if mat then
		p.Material = mat
	end
end
local function surface(p, side, distance, px)
	local s = Instance.new("SurfaceGui")
	s.Name = "StationPrint"
	s.Face = side or Enum.NormalId.Front
	s.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	s.PixelsPerStud = px or 48
	s.Brightness, s.LightInfluence, s.MaxDistance = 1.1, 0.12, distance or 85
	s.Active, s.AlwaysOnTop = false, false
	s.Parent = p
	return s
end
local function rect(s, x, y, w, h, hex, rot)
	local u = Instance.new("Frame")
	u.BorderSizePixel = 0
	u.BackgroundColor3 = color(hex)
	u.AnchorPoint = Vector2.new(0.5, 0.5)
	u.Size = UDim2.fromScale(w, h)
	u.Position = UDim2.fromScale(x, y)
	u.Rotation = rot or 0
	u.Parent = s
	return u
end
local function label(s, str, x, y, w, h, hex, font)
	local u = Instance.new("TextLabel")
	u.Name = "Ink"
	u.BackgroundTransparency = 1
	u.AnchorPoint = Vector2.new(0.5, 0.5)
	u.Size = UDim2.fromScale(w, h)
	u.Position = UDim2.fromScale(x, y)
	u.Font = font or Enum.Font.GothamBold
	u.TextScaled = true
	u.TextColor3 = color(hex or cream)
	u.Text = str
	u.Parent = s
	return u
end
local function panel(g, f, w, h, hex, rim, depth)
	local d = depth or 0.20
	local panelPart = part(g, "Enamel", V(w, h, d), f, hex, metal)
	local gui = surface(panelPart)
	if rim then
		local t = math.min(0.095, h * 0.055)
		for _, k in { -1, 1 } do
			box(g, f, 0, k * (h - t) / 2, -d / 2, w, t, 0.08, rim, metal)
			box(g, f, k * (w - t) / 2, 0, -d / 2, t, h - 2 * t, 0.08, rim, metal)
		end
	end
	return gui, panelPart
end
local function route(g, f, num, title, accent, w, h)
	local s = panel(g, f, w, h, ink, brass)
	rect(s, 0.126, 0.5, 0.21, 0.82, accent)
	label(s, num, 0.126, 0.5, 0.185, 0.72, ink, Enum.Font.GothamBlack)
	label(s, title, 0.61, 0.5, 0.70, 0.59, cream)
	return s
end

local function shade(g, f, scale)
	for _, a in
		{
			{ 0.81, 0.54, 0.45, tar },
			{ 0.55, 1.16, 0.29, green },
			{ 0.35, 1.85, 0.23, green },
			{ 0.17, 2.52, 0.2, enamel },
			{ 0.04, 2.62, 0.09, brass },
		}
	do
		disc(
			g,
			f * C(0, a[1] * scale, 0) * A(rad(90), 0, 0),
			a[2] * scale,
			a[3] * scale,
			a[4],
			metal,
			"Shade"
		)
	end
end
local function pendant(g, x, y, z, ceiling, hex, range, power)
	rod(g, V(x, y + 0.8, z), V(x, ceiling, z), 0.12, tar)
	shade(g, C(x, y, z), 1)
	local b = bulb(g, V(x, y - 0.2, z), 0.85, hex)
	light(b, hex, range, power)
	return b
end
local function wainscot(g, f, length, height, hex)
	box(g, f, 0, height / 2, -0.08, length, height, 0.18, hex or green, wood, "Wainscot")
	box(g, f, 0, 0.28, -0.17, length, 0.56, 0.28, tar, wood, "Skirting")
	box(g, f, 0, height, -0.19, length, 0.22, 0.28, tar, wood, "Cap")
	box(g, f, 0, height - 0.26, -0.185, length, 0.09, 0.07, brass, metal)
	local n = math.ceil(length / 3.8)
	for i = 1, n - 1 do
		box(
			g,
			f,
			length * (i / n - 0.5),
			height / 2,
			-0.20,
			0.13,
			height - 0.63,
			0.11,
			enamel,
			wood
		)
	end
end
local function parcel(g, f, w, h, d, shadeHex)
	box(g, f, 0, 0, 0, w, h, d, shadeHex or "ad8151", Enum.Material.Cardboard, "Parcel")
	box(g, f, w * 0.18, 0, 0, 0.12, h + 0.035, d + 0.035, bone, Enum.Material.Fabric, "String")
	box(g, f, 0, 0, -d * 0.18, w + 0.045, h + 0.045, 0.12, bone, Enum.Material.Fabric, "String")
	box(g, f, -0.22 * w, 0, -0.5 * d, w * 0.34, h * 0.49, 0.04, cream, nil, "Label")
	box(g, f, -0.22 * w, -0.075 * h, -0.5 * d - 0.026, w * 0.26, h * 0.09, 0.03, tar)
	box(g, f, -0.33 * w, 0.12 * h, -0.5 * d - 0.026, w * 0.075, h * 0.15, 0.03, red)
end
local function gauge(g, f, d, angle)
	disc(g, f, d, 0.3, tar, metal)
	disc(g, f * C(0, 0, -0.15), d * 0.94, 0.10, brass, metal)
	disc(g, f * C(0, 0, -0.21), d * 0.82, 0.06, cream)
	for i = -4, 4 do
		box(
			g,
			f * A(0, 0, rad(i * 29)),
			0,
			0.34 * d,
			-0.25,
			0.02 * d,
			0.081 * d,
			0.035,
			if i > 2 then red else tar
		)
	end
	box(g, f * A(0, 0, rad(angle)), 0, 0.114 * d, -0.28, 0.03 * d, 0.37 * d, 0.04, red)
	disc(g, f * C(0, 0, -0.32), d * 0.09, 0.08, tar)
end
