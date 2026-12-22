--!strict
local WarehouseArt = {}
local rgb = Color3.fromRGB
local mat = Enum.Material
local cf = CFrame.new
local size = Vector3.new
local rust = rgb(92, 62, 45)
local iron = rgb(50, 55, 53)
local ochre = rgb(184, 129, 52)
local tungsten = rgb(255, 173, 91)
local tube = rgb(185, 213, 204)

local function finish(part: BasePart, material: Enum.Material, color: Color3)
	if part.Material ~= material then
		if part.CanCollide and not part.CustomPhysicalProperties then
			part.CustomPhysicalProperties = part.CurrentPhysicalProperties
		end
		part.Material = material
	end
	part.Color = color
end

-- All dressing belongs to the streamed fixture, not a second permanent map.
local function piece(
	group: Folder,
	frame: CFrame,
	dimensions: Vector3,
	color: Color3,
	material: Enum.Material
): Part
	local part = Instance.new("Part")
	part.Name = "Detail"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.CFrame = frame
	part.Size = dimensions
	part.Color = color
	part.Material = material
	part.Parent = group
	return part
end

local function dressing(): Folder
	local folder = Instance.new("Folder")
	folder.Name = "StationDressing"
	return folder
end

local function cable(group: Folder, start: Vector3, finishAt: Vector3, sag: number)
	local previous = start
	for i = 1, 6 do
		local t = i / 6
		local point = start:Lerp(finishAt, t) - size(0, sag * 4 * t * (1 - t), 0)
		piece(
			group,
			CFrame.lookAt((point + previous) * 0.5, point),
			size(0.14, 0.14, (point - previous).Magnitude + 0.07),
			rgb(26, 27, 24),
			mat.Metal
		)
		previous = point
	end
end

local function light(part: BasePart, color: Color3, radius: number, power: number)
	local glow = Instance.new("PointLight")
	glow.Color = color
	glow.Range = radius
	glow.Brightness = power
	glow.Shadows = false
	glow.Parent = part
end

local function stock(plank: BasePart)
	-- Keep some racks picked clean. Others still carry the remains of a
	-- consignment; the boxes sit inside the shelf's existing footprint.
	local pos = plank.Position
	local rng = Random.new(math.floor(pos.X * 71 + pos.Z * 23 + pos.Y * 101))
	if rng:NextNumber() < 0.32 or plank.Size.Z < 6 then
		return
	end
	local group = dressing()
	for i = 1, rng:NextInteger(1, 3) do
		local h = rng:NextNumber(0.76, 1.62)
		local width = rng:NextNumber(1.26, 1.96)
		local frame = plank.CFrame
			* cf(0, (plank.Size.Y + h) / 2, (i - 2) * 2.28)
			* CFrame.Angles(0, rng:NextNumber(-0.1, 0.1), 0)
		local card = rgb(128, 101, 66):Lerp(rgb(77, 67, 57), rng:NextNumber())
		piece(group, frame, size(1.64, h, width), card, mat.Cardboard)
		if i == 1 then
			piece(group, frame, size(1.66, h + 0.02, 0.21), rgb(158, 138, 105), mat.Fabric)
		end
	end
	group.Parent = plank
end

local function bay(lamp: BasePart)
	local group = dressing()
	local origin = cf(lamp.Position)
	local middle = lamp.Name:sub(-2) == "_0"
	local tone = if middle then tungsten else tube
	finish(lamp, mat.Metal, iron)
	-- Joists, a cable tray and twin fluorescent strips. One failed tube
	-- per alternate bay; keep the remaining one steady (no strobing).
	piece(group, origin * cf(0, 2, 0), size(224, 1.45, 0.6), iron, mat.CorrodedMetal)
	piece(group, origin * cf(0, 1.2, 0), size(224, 0.18, 1.9), iron, mat.Metal)
	piece(group, origin * cf(0, 1.4, 3.5), size(0.75, 0.8, 110), rust, mat.CorrodedMetal)
	for _, side in { -1, 1 } do
		piece(group, origin * cf(3 * side, 0.8, 0), size(0.1, 1, 0.1), iron, mat.Metal)
		local working = side == 1 or middle or lamp.Position.X > 0
		piece(
			group,
			origin * cf(0, -0.58, side * 0.74),
			size(7.5, 0.18, 0.44),
			if working then tone else rgb(89, 84, 74),
			if working then mat.Neon else mat.Metal
		)
	end
	-- Broken paint along the two forklift lanes. Surface of the slab is y=7.
	local floor = cf(lamp.Position.X, 7.015, lamp.Position.Z)
	local rng = Random.new(math.floor(-lamp.Position.Z * 13 + lamp.Position.X))
	local left = if rng:NextNumber() < 0.5 then -1 else 1
	cable(
		group,
		lamp.Position + size(left * 3, 0, 0),
		lamp.Position + size(left * 45, 1, 0),
		rng:NextNumber(3, 7)
	)
	-- Discarded waybills beside the aisle. No collision
	-- or raycast surfaces: the pathing and interaction checks see the old map.
	local spill = floor * cf(left * 11, 0, rng:NextNumber(-5, 7))
	-- Shallow irregular oil stain; dark metal catches the flashlight.
	local leak = floor * cf(-left * 5, 0, rng:NextNumber(-22, -9))
	for i = 1, 5 do
		local radius = 3.7 / i
		local stain = piece(
			group,
			leak
				* cf(rng:NextNumber(-2, 2), i * 0.003, rng:NextNumber(-2, 2))
				* CFrame.Angles(0, i, math.pi / 2),
			size(0.018, radius * 1.9, radius),
			rgb(40, 39, 34),
			mat.Metal
		)
		stain.Shape = Enum.PartType.Cylinder
	end
	for i = 1, 7 do
		local scrap = spill
			* cf(rng:NextNumber(-2, 2), 0.012 + i * 0.004, rng:NextNumber(-3, 3))
			* CFrame.Angles(0, rng:NextNumber(-2, 2), 0)
		piece(
			group,
			scrap,
			size(0.68, 0.015, rng:NextNumber(0.52, 1.03)),
			if i % 3 == 0 then rgb(103, 79, 51) else rgb(147, 140, 116),
			mat.Cardboard
		)
	end
	for _, side in { -1, 1 } do
		for index = -2, 2 do
			local paint = piece(
				group,
				floor * cf(9 * side, 0, index * 22 + rng:NextNumber(-2, 2)),
				size(0.33, 0.025, rng:NextNumber(8, 19)),
				ochre,
				mat.Concrete
			)
			paint.Color = ochre:Lerp(rgb(77, 76, 70), rng:NextNumber(0.12, 0.48))
		end
	end
	group.Parent = lamp
end

local function portal(sign: BasePart)
	local group = dressing()
	-- Anchor to the fixed lintel, never to a moving gate or its collision box.
	local base = sign.CFrame * cf(0, -14.7, 2)
	for _, side in { -1, 1 } do
		local frame = base * cf(10.35 * side, 0, 0)
		piece(group, frame * cf(0, 9, 0), size(2.35, 18, 5.2), iron, mat.CorrodedMetal)
		for _, face in { -1, 1 } do
			local strip = frame * cf(0, 0, face * 2.63)
			for i = 0, 3 do
				piece(
					group,
					strip * cf(0, 1.2 + i * 2.1, 0) * CFrame.Angles(0, 0, side * 0.39),
					size(2.1, 0.88, 0.09),
					ochre,
					mat.Metal
				)
			end
			local bulb = piece(
				group,
				strip * cf(0, 13, 0.3 * face),
				size(0.52, 2.25, 0.52),
				tungsten,
				mat.Neon
			)
			if side == face then
				light(bulb, tungsten, 32, 1.65)
			end
		end
	end
	piece(group, base * cf(0, 17, 0), size(23, 1.4, 5), rust, mat.CorrodedMetal)
	group.Parent = sign
end

local function clutter(part: BasePart)
	local model = part.Parent
	while model and model.Parent do
		local parent = model.Parent.Name
		if
			parent == "ToolboxClutter"
			or parent:match("^Sec%d_") and model.Name:match("^Sec%d_")
		then
			break
		end
		model = model.Parent
	end
	if not model then
		return
	end
	local name = model.Name
	local p = part.Position
	local weather = math.noise(p.X * 0.16, p.Y * 0.22, p.Z * 0.16)
	local fade = math.clamp(0.19 + weather * 0.32, 0, 0.52)
	if
		name:find("Crate", 1, true)
		or name == "Pallet"
		or name:find("_Pallet_")
		or name == "Box"
	then
		finish(part, mat.Wood, part.Color:Lerp(rgb(108, 95, 72), 0.35 + fade))
	elseif name:find("Shipping Container", 1, true) then
		local paint = if name:find("Olive")
			then rgb(84, 86, 58)
			elseif name:find("Teal") then rgb(47, 81, 77)
			else rgb(65, 79, 89)
		finish(part, if fade > 0.31 then mat.CorrodedMetal else mat.Metal, paint:Lerp(rust, fade))
	elseif name:find("Shelf", 1, true) then
		finish(
			part,
			if fade > 0.26 then mat.CorrodedMetal else mat.Metal,
			rgb(83, 87, 85):Lerp(rust, fade)
		)
	elseif name:find("Drums", 1, true) then
		if part.Color:ToHex() == "7c5c46" then
			finish(part, mat.Wood, rgb(103, 79, 56))
		else
			finish(part, mat.Metal, part.Color:Lerp(rgb(84, 78, 66), 0.46 + fade))
		end
	elseif name:find("[Ff]orklift") or name == "Pallet Mover" or name:find("Hazmat", 1, true) then
		if part.Material ~= mat.Glass and part.Material ~= mat.Neon then
			part.Color = part.Color:Lerp(iron, 0.13 + fade)
		end
	end
end

function WarehouseArt.Apply(item: Instance)
	if item:FindFirstAncestor("Understation") then
		return
	end
	local parent = item.Parent
	if not parent then
		return
	end
	if item:IsA("PointLight") and parent.Parent and parent.Parent.Name == "WarehouseLights" then
		local middle = parent.Name:sub(-2) == "_0"
		item.Color = if middle then tungsten else tube
		item.Range = if middle then 58 else 54
		item.Brightness = if middle then 2.5 else 2.15
		return
	end
	if not item:IsA("BasePart") or item.Transparency >= 1 or not item.Anchored then
		return
	end
	if item:FindFirstChild("StationDressing") then
		return
	elseif parent.Name == "WarehouseLights" then
		bay(item)
	elseif
		parent.Name == "Gates"
		and item.Name == "Sign"
		and not parent.Parent:FindFirstChild("Understation")
	then
		portal(item)
	elseif parent.Name == "Warehouse" and item.Material == mat.Slate then
		finish(item, mat.Concrete, rgb(77, 76, 70))
	elseif parent.Name == "Structure_Dividers" then
		item.Color = rgb(93, 92, 82)
	elseif parent.Name == "TallRack" and item.Material == mat.Metal then
		finish(item, mat.CorrodedMetal, rgb(88, 75, 63))
	elseif item:FindFirstAncestor("ToolboxClutter") then
		clutter(item)
		if
			item.Name == "Meshes/ShelfArray_secondplank"
			or item.Name == "Meshes/ShelfArray_fourthplank"
		then
			stock(item)
		end
	end
end

return WarehouseArt
