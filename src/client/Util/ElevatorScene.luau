--!strict
-- Local scenery around the server's shared floor. Positive Z faces the camera.
-- Moving the shaft, not the floor, keeps passengers in sync even on slow phones.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config.ElevatorConfig)
local Mat = Enum.Material
local V = Vector3.new
local CF = CFrame.new
local rot = CFrame.Angles
local rgb = Color3.fromRGB

local dark = rgb(19, 25, 34)
local steel = rgb(99, 113, 123)
local ivory = rgb(255, 239, 195)
local red = rgb(210, 58, 39)
local green = rgb(111, 255, 173)
local copper = rgb(180, 102, 55)
local gold = rgb(204, 160, 89)
local wood = rgb(148, 98, 56)
local Scene = {}

local function box(
	parent: Instance,
	cf: CFrame,
	size: Vector3,
	color: Color3,
	material: Enum.Material?
): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.CastShadow = false
	p.Material = material or Mat.Metal
	p.Color = color
	p.Size = size
	p.CFrame = cf
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function pipe(
	parent: Instance,
	cf: CFrame,
	length: number,
	diameter: number,
	color: Color3,
	material: Enum.Material?
): Part
	local p = box(parent, cf, V(length, diameter, diameter), color, material)
	p.Shape = Enum.PartType.Cylinder
	return p
end

local function lamp(part: BasePart, color: Color3, brightness: number, range: number): PointLight
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = range
	light.Brightness = brightness
	light.Shadows = false
	light.Parent = part
	return light
end

local function label(part: BasePart, text: string, color: Color3, font: Enum.Font?): TextLabel
	local face = Instance.new("SurfaceGui")
	face.Face = Enum.NormalId.Back
	face.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	face.PixelsPerStud = 44
	face.LightInfluence = 0
	face.Brightness = 1.35
	face.Parent = part
	local line = Instance.new("TextLabel")
	line.Size = UDim2.fromScale(0.95, 0.87)
	line.Position = UDim2.fromScale(0.025, 0.065)
	line.BackgroundTransparency = 1
	line.Font = font or Enum.Font.GothamBold
	line.TextColor3 = color
	line.TextScaled = true
	line.Text = text
	line.Parent = face
	local limit = Instance.new("UITextSizeConstraint")
	limit.MaxTextSize = 96
	limit.MinTextSize = 10
	limit.Parent = line
	return line
end

local function stripes(parent: Instance, cf: CFrame, count: number, color: Color3)
	box(parent, cf, V(count * 0.8, 0.42, 0.09), dark)
	for i = 1, count do
		box(
			parent,
			cf * CF((i - (count + 1) / 2) * 0.8, 0, 0.06) * rot(0, 0, -0.48),
			V(0.38, 0.45, 0.055),
			color
		)
	end
end

local function crate(model: Model, cf: CFrame, size: number)
	box(model, cf, V(size, size, size), wood, Mat.WoodPlanks)
	local front = cf * CF(0, 0, size / 2)
	for _, sign in { -1, 1 } do
		box(model, front * CF(sign * size * 0.43, 0, 0.04), V(0.18, size, 0.18), gold, Mat.Wood)
		box(model, front * CF(0, sign * size * 0.45, 0.05), V(size, 0.19, 0.17), gold, Mat.Wood)
	end
	box(model, front * rot(0, 0, 0.78), V(size * 1.18, 0.19, 0.14), gold, Mat.Wood)
	label(box(model, front * CF(0, 0, 0.14), V(1.3, 0.64, 0.05), ivory), "66", dark)
end

local function gauge(model: Model, cf: CFrame, accent: Color3)
	pipe(model, cf * rot(0, math.pi / 2, 0), 0.3, 1.7, dark)
	pipe(model, cf * CF(0, 0, 0.18) * rot(0, math.pi / 2, 0), 0.1, 1.44, ivory, Mat.SmoothPlastic)
	for i = -3, 3 do
		box(
			model,
			cf * rot(0, 0, i * 0.63) * CF(0, 0.56, 0.25),
			V(0.06, 0.16, 0.04),
			if i < -1 then red else dark
		)
	end
	box(model, cf * rot(0, 0, -0.85) * CF(0, 0.21, 0.3), V(0.085, 0.75, 0.06), accent)
end

-- The four lower landings are visible through the open doors and during the walk.
local function landing(model: Model, base: CFrame, key: string, stop: Config.Stop)
	local back = base * CF(0, 0, -29)
	box(model, back * CF(0, 6, 0), V(30, 14, 1), stop.Wall, Mat.Concrete)
	box(model, back * CF(0, 12, 11), V(30, 0.6, 23), dark)
	box(
		model,
		back * CF(0, -0.22, 11),
		V(30, 0.5, 23),
		stop.Wall,
		if key == "Cabin" then Mat.WoodPlanks else Mat.Concrete
	)
	for _, s in { -1, 1 } do
		box(model, back * CF(13 * s, 5.8, 11), V(1, 12, 23), stop.Wall, Mat.Concrete)
		box(model, back * CF(5.35 * s, 0.045, 11), V(0.17, 0.035, 22), stop.Accent, Mat.Neon)
		for i = 1, 3 do
			local arch = back * CF(8.3 * s, 5.4, i * 6.5)
			box(model, arch, V(0.85, 11, 0.84), stop.Trim)
			box(model, arch * CF(-s * 0.46, 1.8, 0), V(0.08, 3.6, 0.42), stop.Lamp, Mat.Neon)
		end
	end
	for i = 1, 3 do
		box(model, back * CF(0, 10.6, i * 6.5), V(17, 0.7, 0.8), stop.Trim)
		box(model, back * CF(0, 10.15, i * 6.5), V(5, 0.18, 0.52), stop.Lamp, Mat.Neon)
	end
	local sign = box(model, back * CF(0, 8.1, 0.78), V(13, 2.0, 0.32), dark)
	label(sign, stop.Sign, stop.Lamp)
	lamp(box(model, back * CF(0, 8.9, 7), V(6, 0.16, 0.3), stop.Lamp, Mat.Neon), stop.Lamp, 2.5, 22)
	if key == "Warehouse" then
		for _, s in { -1, 1 } do
			for i = 1, 3 do
				crate(model, back * CF(s * 6.2, 1.65, i * 4.3), 3.3)
			end
			crate(model, back * CF(s * 6.2, 4.85, if s == 1 then 4.3 else 8.6), 3.1)
		end
		for i = 1, 10 do
			box(model, back * CF(0, i * 0.59, 0.7), V(8, 0.53, 0.25), steel)
		end
		stripes(model, back * CF(0, 1.1, 1), 10, stop.Accent)
	elseif key == "Cabin" then
		-- Brick hearth with glowing firebox, flue and a pair of log racks.
		box(model, back * CF(0, 3, 1.9), V(7, 6, 2.8), rgb(109, 57, 45), Mat.Brick)
		box(model, back * CF(0, 2.1, 3.4), V(4.7, 3.9, 0.4), dark)
		local fire =
			box(model, back * CF(0, 1.7, 3.64), V(4, 2.5, 0.15), rgb(249, 103, 34), Mat.Neon)
		lamp(fire, stop.Accent, 2.5, 12)
		for i = -3, 3 do
			box(model, back * CF(i * 0.54, 1.7, 3.8), V(0.15, 2.9, 0.2), dark)
		end
		box(model, back * CF(0, 5.4, 2), V(8, 0.6, 3.8), wood, Mat.Wood)
		for _, s in { -1, 1 } do
			for i = 0, 7 do
				pipe(
					model,
					back
						* CF(s * (5.5 + (i % 3) * 0.85), 0.44 + math.floor(i / 3) * 0.86, 6.5)
						* rot(0, 1.57, 0),
					5.5,
					0.82,
					wood,
					Mat.Wood
				)
			end
			pipe(model, back * CF(s * 9, 5, 5) * rot(0, 0, 1.57), 10, 1.25, copper)
		end
	elseif key == "Archive" then
		for _, s in { -1, 1 } do
			for i = 1, 4 do
				local unit = back * CF(s * 6.65, 0, i * 4.3) * rot(0, -s * 1.1, 0)
				box(model, unit * CF(0, 4, 0), V(4, 8, 0.9), dark, Mat.Wood)
				for j = 1, 4 do
					local drawer = unit * CF(0, j * 1.86 - 0.6, 0.56)
					box(model, drawer, V(3.78, 1.69, 0.24), stop.Wall)
					box(model, drawer * CF(0, 0.14, 0.16), V(1.24, 0.39, 0.12), ivory)
					box(model, drawer * CF(0, -0.28, 0.21), V(1.54, 0.14, 0.22), gold)
				end
			end
		end
		for _, s in { -1, 1 } do
			box(model, back * CF(2.1 * s, 3.25, 0.8), V(4.05, 6.5, 0.35), stop.Trim, Mat.Wood)
			box(model, back * CF(2.1 * s, 3.25, 1.05), V(3.6, 6, 0.16), dark)
			pipe(model, back * CF(s * 0.68, 3, 1.32) * rot(0, 0, 1.57), 1.6, 0.2, gold)
		end
	else
		for i = 0, 10 do
			box(model, back * CF(0, 0.095, i * 1.95 + 1), V(6.4, 0.14, 0.65), wood, Mat.Wood)
		end
		for _, s in { -1, 1 } do
			box(model, back * CF(s * 2.2, 0.25, 11), V(0.28, 0.25, 22), steel)
			local signal = back * CF(5.8 * s, 0, 6)
			pipe(model, signal * CF(0, 3, 0) * rot(0, 0, 1.57), 6, 0.38, steel)
			box(model, signal * CF(0, 6, 0), V(2, 4.4, 1), dark)
			for i = 1, 3 do
				pipe(
					model,
					signal * CF(0, 8.6 - i * 1.3, 0.61) * rot(0, 1.57, 0),
					0.25,
					1.04,
					if i == 3 then green else steel,
					if i == 3 then Mat.Neon else Mat.Metal
				)
			end
		end
		box(model, back * CF(0, 1.55, 4), V(6.7, 1.3, 5), stop.Wall)
		stripes(model, back * CF(0, 1.55, 6.6), 8, red)
		pipe(model, back * CF(0, 3.5, 4) * rot(0, 0, 1.57), 3.5, 0.32, steel)
		pipe(model, back * CF(0, 5, 4), 6, 0.38, stop.Accent)
	end
end

local function doors(
	model: Model,
	base: CFrame,
	key: string,
	stop: Config.Stop,
	side: number
): (number) -> ()
	local leaf = Instance.new("Model")
	leaf.Name = if side > 0 then "Right" else "Left"
	local panel = base * CF(side * 2.95, 0, -6.7)
	local accent = stop.Accent
	local wall = stop.Wall
	local trim = stop.Trim
	local travel = V(side * 6, 0, 0)
	if key == "RadioTower" then
		-- One vertically retracting roller shutter with a wide vision slit.
		for i = 1, 11 do
			if i < 7 or i > 8 then
				box(
					leaf,
					panel * CF(0, i * 0.75 - 0.32, 0),
					V(5.9, 0.72, 0.42),
					if i == 2 then accent else wall
				)
			end
		end
		for i = -2, 2 do
			box(leaf, panel * CF(i * 1.15, 5.25, 0), V(0.12, 1.6, 0.25), steel)
		end
		for i = 1, 3 do
			box(
				leaf,
				panel * CF(-side * 1.3, 1.5 + i * 0.68, 0.26) * rot(0, 0, -side * 0.52),
				V(2.55, 0.28, 0.1),
				accent,
				Mat.Neon
			)
		end
		travel = V(0, 8.6, 0)
	elseif key == "Archive" then
		-- A lattice with nested brass diamonds and solid kick plates.
		box(leaf, panel * CF(0, 1.2, 0), V(5.87, 2.4, 0.32), wall)
		for x = -2, 2 do
			box(leaf, panel * CF(x * 1.16, 5.3, 0), V(0.09, 5.88, 0.14), trim)
		end
		for _, d in { -1, 1 } do
			box(leaf, panel * CF(d * 2.85, 4.14, 0.05), V(0.18, 8.27, 0.3), gold)
			for i = 0, 1 do
				for _, n in { -1, 1 } do
					box(
						leaf,
						panel * CF(1.36 * d, 3.78 + 2.91 * i, 0.18) * rot(0, 0, n * 0.8),
						V(3.92, 0.115, 0.1),
						gold
					)
				end
			end
		end
		for _, y in { 0.24, 2.37, 5.24, 8.1 } do
			box(leaf, panel * CF(0, y, 0.22), V(5.8, 0.13, 0.12), gold)
		end
		label(
			box(leaf, panel * CF(0, 1.36, 0.21), V(2.6, 1.35, 0.15), dark),
			if side == 1 then "Я" else "А",
			accent,
			Enum.Font.Antique
		)
	elseif key == "Cabin" then
		box(leaf, panel * CF(0, 1.9, 0), V(5.9, 3.8, 0.32), wall, Mat.WoodPlanks)
		box(leaf, panel * CF(0, 7.61, 0), V(5.9, 1.32, 0.32), wall, Mat.WoodPlanks)
		for _, d in { -1, 1 } do
			box(leaf, panel * CF(d * 2.58, 5.37, 0), V(0.74, 3.2, 0.32), wall, Mat.Wood)
			box(leaf, panel * CF(d * 2.8, 4.08, 0.22), V(0.22, 8.16, 0.14), trim, Mat.Wood)
			box(leaf, panel * CF(d * 0.74, 5.37, 0), V(0.16, 3.2, 0.25), trim)
		end
		for _, y in { 0.4, 3.55, 5.37, 7.05 } do
			box(leaf, panel * CF(0, y, 0.21), V(5.76, 0.22, 0.14), trim)
		end
		box(
			leaf,
			panel * CF(0, 1.98, 0.25) * rot(0, 0, 0.5 * side),
			V(5.9, 0.38, 0.17),
			wood,
			Mat.Wood
		)
		pipe(leaf, panel * CF(-side * 2.27, 3.35, 0.46) * rot(0, 0, 1.57), 1.55, 0.2, copper)
	else
		box(leaf, panel * CF(0, 1.8, 0), V(5.9, 3.6, 0.35), wall, Mat.DiamondPlate)
		for i = -3, 3 do
			box(leaf, panel * CF(i * 0.78, 5.75, 0), V(0.13, 4.6, 0.18), steel)
		end
		for _, d in { -1, 1 } do
			box(leaf, panel * CF(d * 2.8, 4.1, 0), V(0.25, 8.2, 0.46), accent)
			box(leaf, panel * CF(0, 1.72, 0.22) * rot(0, 0, 0.45 * d), V(5.68, 0.2, 0.18), steel)
		end
		for _, y in { 3.3, 5.73, 8 } do
			box(leaf, panel * CF(0, y, 0.16), V(5.9, 0.23, 0.17), dark)
		end
		stripes(leaf, panel * CF(0, 3.32, 0.3), 7, accent)
		stripes(leaf, panel * CF(0, 7.98, 0.3), 7, accent)
	end
	leaf.Parent = model
	local closed = leaf:GetPivot()
	local last = -1
	return function(open: number)
		if last ~= open then
			leaf:PivotTo(closed + travel * open)
			last = open
		end
	end
end

local function sideWall(
	model: Model,
	base: CFrame,
	key: string,
	stop: Config.Stop,
	s: number,
	signals: { { Part } }
)
	local wall = base * CF(s * 9, 0, 2.5)
	local material = if key == "Cabin" then Mat.WoodPlanks else Mat.Metal
	box(model, wall * CF(0, 1.7, 0), V(0.45, 3.4, 19), stop.Wall, material)
	box(model, wall * CF(0, 9.55, 0), V(0.45, 2.9, 19), stop.Wall, material)
	for i = -2, 2 do
		box(model, wall * CF(0, 5.5, i * 4.35), V(0.6, 11, 0.48), stop.Trim)
	end
	for _, y in { 0.32, 3.4, 8.15, 10.6 } do
		box(model, wall * CF(-0.24 * s, y, 0), V(0.28, 0.21, 19), stop.Trim)
	end
	pipe(
		model,
		wall * CF(-0.58 * s, 3.1, 0) * rot(0, 1.57, 0),
		18.6,
		0.2,
		if key == "Archive" then gold else steel
	)
	local jamb = base * CF(s * 7.47, 0, -6.16)
	box(model, jamb * CF(0, 5.5, 0), V(3.18, 11, 0.72), stop.Wall, material)
	box(model, jamb * CF(-1.48 * s, 4.16, 0.4), V(0.29, 8.32, 0.26), stop.Trim)
	box(model, jamb * CF(-1.24 * s, 4.16, 0.4), V(0.11, 8.32, 0.14), stop.Accent, Mat.Neon)
	if key == "Cabin" then
		for i = 1, 2 do
			local tube = jamb * CF((i - 1.5) * 0.83, 4.24, 0.67)
			pipe(model, tube * rot(0, 0, 1.57), 8.48, 0.55, copper)
			for _, y in { -3.67, -1, 2.76, 4.09 } do
				pipe(model, tube * CF(0, y, 0) * rot(0, 0, 1.57), 0.26, 0.75, gold)
			end
		end
		gauge(model, jamb * CF(0, 5.1, 1.08), red)
		for i = -2, 2 do
			box(model, wall * CF(-s * 0.15, 5.7, i * 4.35 + 1.9), V(0.18, 5, 0.21), wood)
		end
		box(model, wall * CF(0, 5.9, 0), V(0.3, 0.22, 19), wood)
	elseif key == "Archive" then
		for i = 1, 5 do
			local drawer = jamb * CF(0, 0.8 + i * 1.45, 0.43)
			box(model, drawer, V(1.94, 1.34, 0.28), dark, Mat.Wood)
			box(model, drawer * CF(0, 0, 0.16), V(1.78, 1.18, 0.12), stop.Wall)
			label(
				box(model, drawer * CF(0, 0.21, 0.25), V(1.09, 0.45, 0.08), ivory),
				tostring(60 + i + 3 * s),
				dark
			)
			box(model, drawer * CF(0, -0.25, 0.3), V(0.86, 0.13, 0.19), gold)
		end
		for i = -2, 1 do
			box(
				model,
				wall * CF(0, 6, i * 4.35 + 2.16) * rot(0.785, 0, 0),
				V(0.18, 2.82, 2.82),
				stop.Trim
			)
			box(
				model,
				wall * CF(-s * 0.13, 6, i * 4.35 + 2.16) * rot(0.785, 0, 0),
				V(0.18, 2.48, 2.48),
				stop.Wall
			)
		end
	elseif key == "Warehouse" then
		for i = -2, 1 do
			box(
				model,
				wall * CF(0, 5.8, i * 4.35 + 2.16) * rot(0.735, 0, 0),
				V(0.36, 6.25, 0.29),
				steel
			)
		end
		for _, y in { 1, 7.4 } do
			stripes(model, jamb * CF(0, y, 0.43), 3, stop.Accent)
		end
		label(box(model, jamb * CF(0, 4.4, 0.43), V(2, 2, 0.15), stop.Accent), "66", dark)
		crate(model, base * CF(7.37 * s, 1.27, -2.8) * rot(0, -s * 0.19, 0), 2.54)
	else
		box(model, jamb * CF(0, 5.2, 0.47), V(2.1, 4.45, 0.25), dark)
		local lamps = {}
		table.insert(signals, lamps)
		for i = 1, 3 do
			lamps[i] = pipe(
				model,
				jamb * CF(0, 7.84 - i * 1.29, 0.78) * rot(0, 1.57, 0),
				0.36,
				1.03,
				steel
			)
		end
		for i = 1, 4 do
			box(model, jamb * CF(0, 0.64 + i * 0.41, 0.42), V(1.91, 0.14, 0.12), steel)
		end
		for _, y in { 4.3, 6.1, 7.95 } do
			box(model, wall * CF(0, y, 0), V(0.24, 0.13, 18.9), stop.Accent)
		end
	end
end

local function shaft(model: Model, base: CFrame, key: string, stop: Config.Stop): (number) -> ()
	local world = Instance.new("Model")
	world.Name = "Shaft"
	local distance = 72
	for _, s in { -1, 1 } do
		box(world, base * CF(12 * s, -30, 1), V(1, 114, 32), dark, Mat.Concrete)
		for i = -1, 1 do
			pipe(world, base * CF(10 * s, -30, i * 7) * rot(0, 0, 1.57), 114, 0.42, steel)
		end
		for i = -1, 10 do
			box(world, base * CF(11 * s, 6 - i * 8, 1), V(0.72, 1, 27), steel)
			box(world, base * CF(10.5 * s, 6 - i * 8, 1), V(0.19, 0.32, 12), stop.Lamp, Mat.Neon)
		end
	end
	-- Hub at the upper stop, service levels in between and the themed landing below.
	local top = base * CF(0, 0, -14)
	box(world, top * CF(0, 5, 0), V(24, 12, 1), rgb(52, 78, 77), Mat.Brick)
	box(world, top * CF(0, 0, 3.5), V(22, 0.2, 7), dark)
	box(world, top * CF(0, 5.2, 0.62), V(12.5, 2.88, 0.28), gold)
	label(
		box(world, top * CF(0, 5.2, 0.81), V(12.2, 2.61, 0.19), dark),
		"СТАНЦИЯ  №66",
		ivory
	)
	for _, s in { -1, 1 } do
		box(world, top * CF(s * 7.4, 5.25, 0.7), V(0.4, 5, 0.38), ivory, Mat.Neon)
	end
	box(world, base * CF(0, -30, -11), V(26, 60, 1), dark, Mat.Concrete)
	for i = 1, 6 do
		local floor = base * CF(0, -10 * i + 4, -9.9)
		box(world, floor, V(24, 1.3, 0.95), steel)
		box(world, floor * CF(0, 0.42, 0.57), V(22, 0.13, 0.24), stop.Lamp, Mat.Neon)
		for _, s in { -1, 1 } do
			box(
				world,
				floor * CF(s * 5.6, 4.7, 0) * rot(0, 0, -s * 0.74),
				V(13.6, 0.41, 0.49),
				steel
			)
			box(world, floor * CF(s * 4.2, 3.85, 0.24), V(0.62, 3, 0.2), stop.Accent, Mat.Neon)
		end
	end
	landing(world, base * CF(0, -distance, 0), key, stop)
	world.Parent = model
	local original = world:GetPivot()
	local last = -1
	return function(progress: number)
		if last ~= progress then
			world:PivotTo(original + V(0, distance * progress, 0))
			last = progress
		end
	end
end

function Scene.Build(model: Model, base: CFrame, key: string): (number, number, number) -> ()
	local stop = Config.Stops[key]
	local mat = if key == "Cabin"
		then Mat.WoodPlanks
		elseif key == "Archive" then Mat.Wood
		else Mat.DiamondPlate
	box(model, base * CF(0, -0.22, 2.5), V(18, 0.45, 19), stop.Trim, mat)
	box(model, base * CF(0, 11.2, 2.5), V(18.5, 0.45, 19), stop.Wall)
	box(model, base * CF(0, 5.5, 12.3), V(18.5, 11, 0.5), stop.Wall)
	local signals: { { Part } } = {}
	for _, s in { -1, 1 } do
		sideWall(model, base, key, stop, s, signals)
		box(model, base * CF(5.35 * s, 0.029, 2.5), V(0.15, 0.035, 18.9), stop.Accent)
		box(model, base * CF(5 * s, 10.85, 2.5), V(0.44, 0.18, 18.8), stop.Lamp, Mat.Neon)
	end
	local header = base * CF(0, 9.58, -6.05)
	box(model, header, V(12, 2.82, 0.89), stop.Trim)
	box(model, header * CF(0, 0, 0.46), V(11.6, 2.42, 0.16), stop.Accent)
	label(
		box(model, header * CF(0, 0, 0.59), V(11.4, 2.21, 0.14), dark),
		stop.Number .. "   " .. stop.Title,
		stop.Lamp
	)
	local progress = {}
	for i = 1, 6 do
		progress[i] =
			box(model, header * CF((i - 3.5) * 1.88, -1.32, 0.55), V(1.62, 0.12, 0.17), steel)
	end
	for _, s in { -1, 1 } do
		box(model, base * CF(7.27 * s, 9.58, -5.57), V(2.35, 1.89, 0.33), dark)
	end
	local indicator = label(
		box(model, base * CF(7.27, 9.58, -5.37), V(2.12, 1.51, 0.1), dark),
		"00",
		stop.Accent,
		Enum.Font.Code
	)
	local arrow = label(
		box(model, base * CF(-7.27, 9.58, -5.37), V(2.12, 1.51, 0.1), dark),
		"▼",
		stop.Accent
	)
	local fixture = box(model, base * CF(0, 10.61, 0), V(6, 0.28, 1.4), stop.Lamp, Mat.Neon)
	local keyLight = lamp(fixture, stop.Lamp, 2.15, 19)
	lamp(box(model, base * CF(0, 8.1, 9.7), V(5, 0.3, 0.5), ivory, Mat.Neon), ivory, 1.65, 22)
	local left = doors(model, base, key, stop, -1)
	local right = doors(model, base, key, stop, 1)
	local move = shaft(model, base, key, stop)
	local last = -1
	return function(open: number, descent: number, time: number)
		left(open)
		right(open)
		move(descent)
		local step = math.floor(descent * 6)
		if step ~= last then
			last = step
			local arrived = step == 6
			local active = if arrived then 3 elseif step == 5 then 2 else 1
			for _, lamps in signals do
				for index, bulb in lamps do
					bulb.Color = if index ~= active
						then steel
						elseif index == 3 then green
						elseif index == 2 then gold
						else red
					bulb.Material = if index == active then Mat.Neon else Mat.Metal
				end
			end
			for i, p in progress do
				p.Material = if i <= step then Mat.Neon else Mat.Metal
				p.Color = if arrived then green elseif i <= step then stop.Accent else steel
			end
			arrow.Text = if arrived then "●" else "▼"
			arrow.TextColor3 = if arrived then green else stop.Accent
			indicator.Text = if step == 0 then "00" else string.format("−%02d", step)
			indicator.TextColor3 = arrow.TextColor3
		end
		local dip = time - Config.Descend
		local flicker = dip > 0 and dip < 0.46 and math.sin(dip * 43) > 0
		keyLight.Brightness = if flicker then 0.52 else 2.15
		fixture.Material = if flicker then Mat.Metal else Mat.Neon
	end
end

return Scene
