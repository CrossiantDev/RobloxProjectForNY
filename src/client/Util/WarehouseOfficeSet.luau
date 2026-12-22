--!strict
-- Seat faces -Z. The door has its own frame: +Z runs from the passage to the seat.
local Set = {}
local cf, rot, v = CFrame.new, CFrame.Angles, Vector3.new
local rgb, mat = Color3.fromRGB, Enum.Material
local rubber = rgb(26, 30, 31)
local steel = rgb(69, 78, 78)
local tarnish = rgb(122, 84, 56)
local nickel = rgb(167, 169, 151)
local enamel = rgb(55, 96, 96)
local ivory = rgb(191, 173, 134)
local brass = rgb(190, 127, 57)
local walnut = rgb(96, 56, 37)
local amber = rgb(255, 169, 70)
local mint = rgb(135, 230, 209)
local face = rot(0, math.pi, 0)
local spindle = rot(0, math.pi / 2, 0)

export type Room = {
	model: Model,
	base: CFrame,
	screens: { BasePart },
	passage: CFrame,
	side: number,
	door: Model,
	hinge: CFrame,
	workLight: PointLight,
	alarm: PointLight,
	backlight: PointLight,
}

local function part(
	parent: Model,
	name: string,
	frame: CFrame,
	size: Vector3,
	color: Color3,
	material: Enum.Material?,
	round: boolean?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.CastShadow = false
	if round then
		p.Shape = Enum.PartType.Cylinder
	end
	p.Size = size
	p.CFrame = frame
	p.Color = color
	p.Material = material or mat.Metal
	p.Parent = parent
	return p
end

local function light(p: Part, color: Color3, power: number, reach: number): PointLight
	local lamp = Instance.new("PointLight")
	lamp.Color = color
	lamp.Shadows = false
	lamp.Range = reach
	lamp.Brightness = power
	lamp.Parent = p
	return lamp
end

local function monitor(room: Model, frame: CFrame, index: number, dispatch: boolean): BasePart
	local body = if dispatch then enamel else ivory
	local trim = if dispatch then steel else walnut
	local phosphor = if dispatch then mint else amber
	local box = Instance.new("Model")
	box.Name = "Receiver" .. index
	-- Local origin on the outer glass. The weight of the CRT sits behind the lip.
	part(box, "Foot", frame * cf(0, -1.565, -0.61), v(2.58, 0.17, 1.48), rubber)
	part(box, "Neck", frame * cf(0, -1.45, -0.61), v(1.72, 0.06, 1.1), trim)
	part(box, "Case", frame * cf(0, -0.12, -0.76), v(3.6, 2.6, 1.24), body)
	part(box, "Seal", frame * cf(0, 0, -0.11), v(3.36, 2.15, 0.06), rubber, mat.Rubber)
	local screen =
		part(box, "Screen" .. index, frame * cf(0, 0, -0.04) * face, v(3.2, 2, 0.08), rubber)
	screen.CanQuery = true -- SurfaceGui input; all surrounding parts stay out of raycasts.
	part(box, "Rail", frame * cf(0, -1.244, -0.08), v(3.4, 0.32, 0.12), trim)
	for i = 1, 2 do
		local x = 0.94 + 0.29 * i
		part(
			box,
			"Tuner",
			frame * cf(x, -1.24, 0.056) * spindle,
			v(0.16, 0.22, 0.22),
			rubber,
			mat.Rubber,
			true
		)
		part(
			box,
			"Index",
			frame * cf(x, -1.2, 0.143) * rot(0, 0, i * 0.4),
			v(0.022, 0.09, 0.016),
			ivory
		)
	end
	for i = 1, 5 do
		part(
			box,
			"Vent",
			frame * cf(-1.13 + i * 0.084, -1.24, -0.005),
			v(0.042, 0.17, 0.035),
			rubber
		)
	end
	part(box, "Pilot", frame * cf(-1.43, -1.24, 0), v(0.25, 0.09, 0.04), phosphor, mat.Neon)
	-- Physical return key below the interactive area. No transparent GUI above the glass.
	part(box, "Return", frame * cf(0, -1.215, 0.014), v(0.88, 0.247, 0.076), rubber)
	for _, sign in { -1, 1 } do
		part(
			box,
			"Chevron",
			frame * cf(0.09 * sign, -1.21, 0.06) * rot(0, 0, 0.45 * sign),
			v(0.215, 0.04, 0.02),
			phosphor,
			mat.Neon
		)
	end
	box.WorldPivot = frame * cf(0, -1.65, -0.61)
	box.Parent = room
	return screen
end

-- Dispatcher: a shuttered inspection window, exposed conduit and a selector bank.
local function switchingBay(room: Model, base: CFrame)
	local window = base * cf(0, 7.02, -9.39)
	part(room, "InspectionPort", window, v(13.7, 3.7, 0.22), steel, mat.CorrodedMetal)
	part(room, "Frost", window * cf(0, 0, 0.12), v(13.3, 3.33, 0.04), rgb(64, 103, 113), mat.Neon)
	for i = -2, 2 do
		part(room, "Mullion", window * cf(3.24 * i, 0, 0.21), v(0.15, 3.45, 0.14), rubber)
	end
	for i = -3, 3 do
		part(
			room,
			"Blind",
			window * cf(0, i * 0.46, 0.51) * rot(-0.53, 0, 0),
			v(13.4, 0.06, 0.53),
			steel
		)
	end
	for _, x in { -5.4, 1.7 } do
		part(room, "Stay", window * cf(x, 0, 0.79), v(0.045, 3.55, 0.04), rubber)
	end
	for i = 1, 2 do
		part(
			room,
			"Feed",
			base * cf(0, 9 + i * 0.4, -8.97),
			v(17, 0.32, 0.32),
			if i == 1 then tarnish else steel,
			mat.CorrodedMetal,
			true
		)
	end
	for _, sign in { -1, 1 } do
		local rack = base * cf(sign * 7.17, 3.62, -7.76)
		part(room, "Relays", rack, v(2.28, 7.24, 2.55), enamel)
		for i = -2, 2 do
			local row = rack * cf(0, 0.56 + i * 1.13, 1.34)
			part(room, "Drawer", row, v(2.02, 1.01, 0.15), steel, mat.DiamondPlate)
			part(room, "Pull", row * cf(0, -0.21, 0.15), v(0.82, 0.095, 0.15), nickel)
			part(
				room,
				"Fuse",
				row * cf(-0.71, 0.23, 0.1),
				v(0.16, 0.12, 0.06),
				if i == sign then amber else rubber,
				mat.Neon
			)
		end
	end
	local keys = base * cf(0, 2.47, -3.92)
	part(room, "Selector", keys, v(5.34, 0.18, 1.23), steel)
	for i = 0, 11 do
		local key = keys * cf((i - 5.5) * 0.42, 0.09, 0)
		part(room, "Slide", key * cf(0, 0.017, 0), v(0.1, 0.034, 0.86), rubber)
		part(
			room,
			"Thumb",
			key * cf(0, 0.095, math.sin(i * 2.2) * 0.28),
			v(0.28, 0.13, 0.2),
			if i % 4 == 0 then brass else ivory
		)
	end
end

-- Coordinator: two tape spools, a pinboard of routed envelopes and a punched waybill.
local function telegraphBay(room: Model, base: CFrame)
	local board = base * cf(2.75, 6.72, -9.38)
	part(room, "BoardFrame", board, v(9.3, 4.64, 0.24), walnut, mat.Wood)
	part(room, "Cork", board * cf(0, 0, 0.16), v(8.93, 4.28, 0.09), rgb(133, 95, 65), mat.Fabric)
	local last: Vector3? = nil
	for i = 0, 5 do
		local x, y = (i - 2.5) * 1.39, if i % 2 == 0 then 0.89 else -0.24
		local slip = board * cf(x, y, 0.225) * rot(0, 0, 0.17 * math.sin(7 * i))
		part(
			room,
			"Manifest",
			slip,
			v(1.22, 1.79, 0.04),
			if i == 2 then rgb(141, 158, 144) else ivory,
			mat.Cardboard
		)
		for j = 1, 3 do
			part(
				room,
				"Ink",
				slip * cf(-0.12, 0.45 - j * 0.19, 0.029),
				v(0.57 + 0.1 * j, 0.054, 0.018),
				tarnish
			)
		end
		local pin = (slip * cf(0, 0.71, 0.092)).Position
		if last then
			part(
				room,
				"Thread",
				CFrame.lookAt((pin + last) * 0.5, pin),
				v(0.048, 0.048, (pin - last).Magnitude),
				rgb(164, 54, 30),
				mat.Fabric
			)
		end
		part(
			room,
			"Pin",
			cf(pin) * board.Rotation * spindle,
			v(0.16, 0.16, 0.16),
			brass,
			mat.Metal,
			true
		)
		last = pin
	end
	local tape = base * cf(-4.91, 6.92, -8.95)
	part(room, "Recorder", tape, v(5.28, 4.42, 1.1), walnut, mat.Wood)
	part(room, "Faceplate", tape * cf(0, 0, 0.58), v(4.96, 4.08, 0.08), steel)
	for _, sign in { -1, 1 } do
		local reel = tape * cf(sign * 1.18, 0.39, 0.71)
		part(room, "Spool", reel * spindle, v(0.18, 2.04, 2.04), nickel, mat.Metal, true)
		for i = 1, 3 do
			local hole = reel * rot(0, 0, sign + i * math.pi * 2 / 3) * cf(0, 0.57, 0.1)
			part(room, "Tape", hole * spindle, v(0.025, 0.58, 0.58), rubber, mat.Rubber, true)
		end
		part(
			room,
			"Hub",
			reel * cf(0, 0, 0.16) * spindle,
			v(0.14, 0.36, 0.36),
			brass,
			mat.Metal,
			true
		)
	end
	part(room, "Transport", tape * cf(0, -0.92, 0.77), v(3.81, 0.42, 0.3), rubber)
	part(room, "Dial", tape * cf(0, -0.91, 0.94), v(2.16, 0.16, 0.05), amber, mat.Neon)
	local paper = base * cf(0.5, 2.4, -4.19) * rot(0, 0.16, 0)
	part(room, "Waybill", paper, v(3.5, 0.04, 1.7), ivory, mat.Cardboard)
	for i = -5, 5 do
		part(room, "Punch", paper * cf(i * 0.3, 0.026, 0.57), v(0.11, 0.012, 0.13), walnut)
	end
	part(
		room,
		"Pencil",
		paper * cf(0.24, 0.065, -0.1) * rot(0, -0.31, 0),
		v(2.3, 0.09, 0.09),
		brass,
		mat.Wood
	)
end

local function entrance(
	room: Model,
	door: Model,
	gate: CFrame,
	side: number
): (PointLight, PointLight)
	local dispatch = side < 0
	local paint = if dispatch then enamel else walnut
	local skin = if dispatch then mat.DiamondPlate else mat.WoodPlanks
	-- The opening is real. The hinge is on the rear jamb so the leaf clears the desk.
	for _, sign in { -1, 1 } do
		local width = if sign == side then 2.15 else 6.25
		part(
			room,
			"Reveal",
			gate * cf(sign * (3.65 + width / 2), 5.2, -0.15),
			v(width, 10.4, 0.3),
			steel,
			mat.Concrete
		)
		part(
			room,
			"Jamb",
			gate * cf(sign * 3.83, 4.8, 0.12),
			v(0.36, 9.6, 0.24),
			tarnish,
			mat.CorrodedMetal
		)
		part(
			room,
			"Tunnel",
			gate * cf(sign * 3.8, 4.8, -5.15),
			v(0.3, 9.6, 9.7),
			steel,
			mat.Concrete
		)
		for i = 1, 3 do
			part(room, "Rib", gate * cf(3.54 * sign, 4.8, -i * 2.85), v(0.22, 9.6, 0.28), tarnish)
		end
		part(room, "Track", gate * cf(2.8 * sign, 0.013, -5), v(0.15, 0.026, 10), brass)
	end
	part(room, "Header", gate * cf(0, 10, -0.03), v(8.04, 0.8, 0.56), steel)
	part(room, "PassageFloor", gate * cf(0, -0.15, -5), v(7.6, 0.3, 10), rubber, mat.DiamondPlate)
	part(room, "PassageRoof", gate * cf(0, 9.75, -5), v(7.6, 0.3, 10), steel, mat.Concrete)
	part(room, "Bulkhead", gate * cf(0, 4.8, -10.15), v(7.9, 9.6, 0.3), rubber, mat.CorrodedMetal)
	local rim = part(room, "PassageTube", gate * cf(0, 9.46, -5), v(5, 0.28, 0.36), mint, mat.Neon)
	local pilot = part(room, "Alarm", gate * cf(0, 10, 0.4), v(2.38, 0.34, 0.3), amber, mat.Neon)
	part(door, "Leaf", gate * cf(0, 4.79, 0), v(7.26, 9.54, 0.36), paint, skin)
	for _, h in { 0.7, 4.36, 8.82 } do
		part(door, "Brace", gate * cf(0, h, 0.25), v(7.24, 0.35, 0.14), steel)
		part(
			door,
			"Knuckle",
			gate * cf(side * 3.59, h, 0.26) * rot(0, 0, math.pi / 2),
			v(0.87, 0.26, 0.26),
			nickel,
			mat.Metal,
			true
		)
	end
	part(door, "Viewport", gate * cf(0, 6.51, 0.26), v(4.3, 2.5, 0.16), rubber)
	part(
		door,
		"FrostedPane",
		gate * cf(0, 6.51, 0.35),
		v(3.86, 2.07, 0.04),
		rgb(74, 118, 122),
		mat.Neon
	)
	for i = -2, 2 do
		part(door, "Guard", gate * cf(0.71 * i, 6.51, 0.43), v(0.085, 2.38, 0.12), steel)
	end
	part(
		door,
		"Latch",
		gate * cf(-side * 2.82, 4.34, 0.43),
		v(0.67, 1.37, 0.24),
		tarnish,
		mat.CorrodedMetal
	)
	part(door, "Lever", gate * cf(-side * 2.33, 4.48, 0.67), v(1.36, 0.2, 0.24), brass)
	return light(pilot, amber, 1.55, 13), light(rim, mint, 0, 16)
end

function Set.Build(base: CFrame, role: string): Room
	local room = Instance.new("Model")
	room.Name = "WarehouseOffice_" .. role
	local dispatch = role == "Dispatcher"
	local side = if dispatch then -1 else 1
	local wall = if dispatch then rgb(77, 98, 98) else rgb(133, 107, 77)
	local finish = if dispatch then mat.Concrete else mat.WoodPlanks
	local lampColor = if dispatch then rgb(181, 229, 236) else rgb(255, 211, 142)
	part(room, "Floor", base * cf(0, -0.15, -1.65), v(17, 0.3, 15.7), steel, mat.DiamondPlate)
	part(room, "Roof", base * cf(0, 10.55, -1.65), v(17, 0.3, 15.7), steel, mat.Concrete)
	part(room, "Front", base * cf(0, 5.2, -9.65), v(17, 10.4, 0.3), wall, finish)
	part(room, "Back", base * cf(0, 5.2, 6.35), v(17, 10.4, 0.3), wall, finish)
	part(room, "Side", base * cf(-side * 8.65, 5.2, -1.65), v(0.3, 10.4, 15.7), wall, finish)
	for _, sign in { -1, 1 } do
		part(room, "Stand", base * cf(sign * 4.5, 1.07, -5.73), v(2.3, 2.14, 4.4), steel)
		part(room, "Pendant", base * cf(sign * 2.51, 9.44, -5.77), v(0.08, 1.92, 0.08), rubber)
	end
	part(
		room,
		"Shade",
		base * cf(0, 8.37, -5.77),
		v(6.46, 0.22, 1.04),
		if dispatch then steel else brass
	)
	local tube =
		part(room, "WorkLamp", base * cf(0, 8.15, -5.77), v(6, 0.22, 0.51), lampColor, mat.Neon)
	local top = if dispatch then mat.DiamondPlate else mat.Wood
	part(
		room,
		"Desk",
		base * cf(0, 2.26, -5.75),
		v(11.92, 0.24, 5.8),
		if dispatch then steel else walnut,
		top
	)
	part(room, "Bullnose", base * cf(0, 2.26, -2.78), v(11.92, 0.24, 0.14), rubber, mat.Rubber)
	if dispatch then
		switchingBay(room, base)
	else
		telegraphBay(room, base)
	end
	local screens: { BasePart } = {}
	for i = -1, 1 do
		local frame = base * cf(i * 3.67, 4.03, -6.65 + math.abs(i) * 0.64) * rot(0, -i * 0.37, 0)
		table.insert(screens, monitor(room, frame, i + 2, dispatch))
	end
	local passage = base * cf(side * 8.5, 0, 0.4) * rot(0, -side * math.pi / 2, 0)
	local door = Instance.new("Model")
	door.Name = "ServiceDoor"
	local alarm, backlight = entrance(room, door, passage, side)
	local hinge = passage * cf(side * 3.59, 0, 0.26)
	door.WorldPivot = hinge
	door.Parent = room
	room.WorldPivot = base
	return {
		model = room,
		base = base,
		screens = screens,
		passage = passage,
		side = side,
		door = door,
		hinge = hinge,
		workLight = light(tube, lampColor, 2.5, 16),
		alarm = alarm,
		backlight = backlight,
	}
end

return Set
