--!strict
-- The package in ServerStorage is an untouched Blender export. Assemble the
-- hall off-tree, preserving the authored shell, puzzles, gate graph and NPCs.
local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ParcelHall = {}
local floor = 7
local turn = math.pi / 2
local v = Vector3.new
local rgb = Color3.fromRGB
local modules = { "PostCage", "DeadMail", "Sorter", "Gantry", "Screen", "Flashlight" }
local legacy = { "ToolboxClutter", "ShelvesAndClutter", "CeilingDucts" }
local sectors = {
	{ x = -180, z = -476, label = "А  /  ПРИЁМ", color = rgb(58, 89, 84) },
	{ x = 48, z = -476, label = "Б  /  СОРТИРОВКА", color = rgb(109, 75, 41) },
	{ x = -180, z = -855, label = "В  /  ХРАНЕНИЕ", color = rgb(57, 72, 87) },
	{ x = 48, z = -855, label = "Г  /  ОТПРАВКА", color = rgb(99, 52, 41) },
}

local function prepare(part: BasePart)
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
end

local function makeKit(source: Instance): { [string]: MeshPart }
	local result: { [string]: MeshPart } = {}
	local scale = 20 / (source:FindFirstChild("Sorter", true) :: MeshPart).Size.Z
	for _, name in modules do
		local original = source:FindFirstChild(name, true)
		assert(
			original and original:IsA("MeshPart") and original.TextureID ~= "",
			"missing " .. name
		)
		local mesh = original:Clone()
		prepare(mesh)
		mesh.Size *= scale
		mesh.PivotOffset = CFrame.identity
		mesh.CFrame = CFrame.Angles(0, math.pi, 0)
		result[name] = mesh
	end
	assert(math.abs(result.Flashlight.Size.Z - 1.45) < 0.02, "unexpected kit units")
	return result
end

local function assemble(hall: Folder, kit: { [string]: MeshPart })
	local function solid(
		name: string,
		at: CFrame,
		dimensions: Vector3,
		color: Color3,
		material: Enum.Material
	): Part
		local part = Instance.new("Part")
		part.Name = name
		prepare(part)
		part.Size = dimensions
		part.CFrame = at
		part.Color = color
		part.Material = material
		part.Parent = hall
		return part
	end
	local function prop(name: string, x: number, z: number, yaw: number, height: number?): MeshPart
		local mesh = kit[name]:Clone()
		local y = height or floor
		mesh.CFrame = CFrame.new(x, y + mesh.Size.Y / 2, z) * CFrame.Angles(0, yaw + math.pi, 0)
		mesh.Parent = hall
		if not height then
			-- Simple sealed footprints keep the monster out of the wirework.
			local hit = solid(
				"Footprint",
				mesh.CFrame,
				mesh.Size,
				rgb(0, 0, 0),
				Enum.Material.SmoothPlastic
			)
			hit.Transparency = 1
			hit.CanQuery = true
			hit.CanCollide = true
			hit.CastShadow = false
		end
		return mesh
	end
	local function marker(x: number, z: number, label: string, color: Color3)
		local plaque = solid(
			"Route",
			CFrame.new(x, 20, z),
			v(18, 3.6, 0.36),
			color,
			Enum.Material.CorrodedMetal
		)
		for _, side in { Enum.NormalId.Front, Enum.NormalId.Back } do
			local sign = Instance.new("SurfaceGui")
			sign.Face = side
			sign.CanvasSize = Vector2.new(720, 144)
			sign.LightInfluence = 0.42
			sign.MaxDistance = 100
			local text = Instance.new("TextLabel")
			text.Size = UDim2.fromScale(0.94, 0.76)
			text.Position = UDim2.fromScale(0.03, 0.12)
			text.BackgroundTransparency = 1
			text.Font = Enum.Font.RobotoMono
			text.TextColor3 = rgb(226, 213, 175)
			text.Text = label
			text.TextScaled = true
			text.Parent = sign
			sign.Parent = plaque
		end
		for _, dx in { -7, 7 } do
			solid(
				"Hanger",
				CFrame.new(x + dx, 30, z),
				v(0.11, 17, 0.11),
				rgb(46, 48, 43),
				Enum.Material.Metal
			)
		end
	end
	for index, sector in sectors do
		local cx, cz = sector.x, sector.z
		local function place(name: string, dx: number, dz: number, angle: number)
			prop(name, cx + dx, cz + dz, angle)
		end
		-- Two uninterrupted cross aisles per sector. The opposite short aisles
		-- are offset; avoid the eight cargo marks and both glass control rooms.
		for row, dz in { -144, -76, -31, 31, 76, 144 } do
			for col, dx in { -89, -58, -25, 25, 58, 89 } do
				if
					(index == 1 and row == 6 and col <= 2) or (index == 4 and row == 1 and col >= 5)
				then
					continue
				end
				local kind = (row * 3 + col * 5 + index) % 7
				local offset = if dx < 0 then -1 else 1
				if index == 2 and col >= 2 and col <= 5 then
					place("Sorter", dx, dz - 10, 0)
					place("Sorter", dx, dz + 10, math.pi)
					if kind < 3 then
						place("PostCage", dx + offset * 6, dz - 5, 0)
					end
				elseif (index == 4 and kind < 5) or (index == 1 and kind == 4) then
					for i = -1, 1 do
						place("Screen", dx, dz + 12 * i, turn)
					end
					place("PostCage", dx + offset * 4, dz - 6, turn)
					place("PostCage", dx + offset * 4, dz + 1, turn)
				elseif (index == 1 and kind < 4) or kind == 6 then
					for i = -1, 1 do
						place("PostCage", dx, dz + i * 6, math.pi * (i % 2))
					end
					place("DeadMail", dx, dz + 15, turn)
				else
					for i = -1, 1 do
						place("DeadMail", dx, dz + 12.15 * i, turn * offset)
					end
				end
			end
		end
		-- Short transverse returns break long sightlines. Leave the centre
		-- and the cargo approaches clear, not just mathematically connected.
		for _, dz in { -111, 111 } do
			for _, dx in { -80, -21, 21, 80 } do
				if index == 1 and dz > 0 and dx == -80 or index == 4 and dz < 0 and dx == 80 then
					continue
				end
				place(if index == 4 then "Screen" else "DeadMail", dx, dz, 0)
			end
			marker(cx, cz + dz, sector.label, sector.color)
		end
		for arch, dz in { -131, -55, 55, 131 } do
			for col = -3, 3 do
				prop("Gantry", cx + col * 32, cz + dz, 0, 30.4)
			end
			for _, dx in { -96, -32, 32, 96 } do
				if
					(index == 1 and dx == -96 and dz == 131)
					or (index == 4 and dx == 96 and dz == -131)
				then
					continue
				end
				local column = solid(
					"Pier",
					CFrame.new(cx + dx, 18.7, cz + dz),
					v(3.8, 23.4, 3.8),
					rgb(86, 84, 76),
					Enum.Material.Concrete
				)
				column.CanCollide = true
				column.CanQuery = true
				if (dx < 0) == (arch % 2 == 0) and math.abs(dx) == 32 then
					local side = if dx < 0 then 1 else -1
					local bulkhead = solid(
						"Pilot",
						CFrame.new(cx + dx + 2.16 * side, 15.6, cz + dz),
						v(0.56, 2.1, 0.72),
						rgb(178, 209, 195),
						Enum.Material.Neon
					)
					local glow = Instance.new("PointLight")
					glow.Range = 31
					glow.Brightness = 1.3
					glow.Color = bulkhead.Color
					glow.Parent = bulkhead
				end
				solid(
					"Primer",
					CFrame.new(cx + dx, 10.2, cz + dz),
					v(3.84, 6.4, 3.84),
					sector.color,
					Enum.Material.Concrete
				)
				solid(
					"Band",
					CFrame.new(cx + dx, 13.5, cz + dz),
					v(3.86, 0.33, 3.86),
					rgb(171, 132, 73),
					Enum.Material.Metal
				)
			end
		end
		-- A near obstacle is visible straight out of the freight lift.
		for _, side in { -1, 1 } do
			local flip = if index <= 2 then 1 else -1
			place("PostCage", side * 12, flip * 141, side * 0.23)
			place("Screen", side * 16, flip * 129, 0)
			place("DeadMail", side * 10, flip * 65, 0)
			if index == 2 then
				prop("Sorter", cx + side * 10, cz + 34, turn, 18.5)
			end
		end
	end
end

function ParcelHall.Start(warehouse: Instance, scope: any)
	local source = ServerStorage:FindFirstChild("W66Kit")
	if
		not source
		or warehouse:GetAttribute("UseLegacyWarehouse")
		or warehouse:FindFirstChild("ParcelHall")
	then
		return
	end
	local hall = Instance.new("Folder")
	hall.Name = "ParcelHall"
	local ok, kit = pcall(function()
		local assets = makeKit(source)
		-- Studio builds with the permanent four-sector floor already contain the scenery.
		-- Keep the shared flashlight available without adding the original prop grid.
		if not warehouse:FindFirstChild("Understation") then
			assemble(hall, assets)
		end
		return assets
	end)
	if not ok then
		hall:Destroy()
		warn("[ParcelHall] Keeping original map:", kit)
		return
	end
	local art = Instance.new("Folder")
	art.Name = "StationArt"
	local lamp = Instance.new("Model")
	lamp.Name = "Flashlight"
	kit.Flashlight.Parent = lamp
	lamp.WorldPivot = CFrame.identity
	lamp.Parent = art
	art.Parent = ReplicatedStorage
	local previous = Instance.new("Folder")
	previous.Name = "OriginalWarehouse"
	previous.Parent = ServerStorage
	for _, name in legacy do
		local group = warehouse:FindFirstChild(name)
		if group then
			group.Parent = previous
		end
	end
	hall.Parent = warehouse
	scope:Add(function()
		hall:Destroy()
		art:Destroy()
		for _, group in previous:GetChildren() do
			group.Parent = warehouse
		end
		previous:Destroy()
	end)
end

return ParcelHall
