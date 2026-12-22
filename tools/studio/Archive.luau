-- Studio Edit room file. Concatenate DecorKit.luau before this file.
-- Visual additions only. Remove Station66_Archive to revert this pass.
local room = M.Wing3_Archive
local props = room.Props
local shelves = {}
for _, item in props:GetChildren() do
	if item:IsA("BasePart") and (item.Name == "ArchiveShelfL" or item.Name == "ArchiveShelfR") then
		table.insert(shelves, item)
	end
end
assert(#shelves == 4, "Expected four Archive shelves")
table.sort(shelves, function(a, b)
	if a.Position.X == b.Position.X then
		return a.Position.Z < b.Position.Z
	end
	return a.Position.X < b.Position.X
end)
local desk = props.RadioDesk
local floor = room.Structure.Floor
local westWall = room.Structure.Wall_W
assert(
	desk:IsA("BasePart") and floor:IsA("BasePart") and westWall:IsA("BasePart"),
	"Archive anchors changed"
)
assert(desk.Size.X >= 8 and desk.Size.Z >= 2.8, "Radio desk footprint changed")

local g = group("Station66_Archive")
-- Shared rail heights so the spines can never be laid over a ShelfRail.
local function railHeights(height)
	return { -height / 2 + 0.14, -1.30, 0.95, 3.17 }
end
for _, shelf in shelves do
	local width, height, depth = shelf.Size.X, shelf.Size.Y, shelf.Size.Z
	local frame = shelf.CFrame * A(0, math.pi, 0)
	-- Trim attaches to the existing solid cabinet without moving it or covering the binders.
	for _, side in { -1, 1 } do
		box(
			g,
			frame,
			side * (width / 2 - 0.10),
			0,
			-depth / 2,
			0.19,
			height,
			0.13,
			green,
			metal,
			"CabinetStile"
		)
	end
	for _, y in railHeights(height) do
		box(g, frame, 0, y, -depth / 2, width, 0.15, 0.15, green, metal, "ShelfRail")
	end
	box(g, frame, 0, height / 2 - 0.19, -depth / 2, width, 0.33, 0.16, tar, metal, "CabinetCrown")
	box(
		g,
		frame,
		0,
		height / 2 - 0.35,
		-depth / 2 - 0.07,
		width - 0.24,
		0.045,
		0.06,
		brass,
		metal,
		"CabinetKeyline"
	)
end

-- Keep the issuing desk in the shallow west-wall alcove, off the Archive entrance carpet.
local floorY = floor.Position.Y + floor.Size.Y / 2
local wallX = westWall.Position.X + westWall.Size.X / 2
local records = face(wallX + 1.19, floorY, -29.8, -90)
for _, side in { -1, 1 } do
	box(g, records, side * 1.84, 1.49, 0, 0.56, 2.98, 1.96, green, metal, "RecordsPedestal")
end
box(g, records, 0, 3.06, 0, 4.48, 0.23, 2.12, "664331", wood, "RecordsCounter")
box(g, records, 0, 2.59, -0.92, 4.04, 0.72, 0.17, enamel, metal, "RecordsApron")
box(g, records, 0, 2.74, -1.02, 3.82, 0.06, 0.08, brass, metal, "CounterEdge")
local plate = panel(g, records * C(0, 2.38, -1.02), 2.76, 0.46, ink, brass, 0.10)
label(plate, "ВЫДАЧА ДЕЛ", 0.5, 0.5, 0.88, 0.72)
box(g, records, -1.07, 3.17, 0.22, 1.27, 0.17, 0.86, tar, metal, "FileTray")
for i = 1, 3 do
	box(
		g,
		records,
		-1.07 + i * 0.08,
		3.27 + i * 0.04,
		0.19,
		0.90,
		0.07,
		0.60,
		bone,
		nil,
		"CaseFolder"
	)
end
box(g, records, 1.08, 3.26, -0.13, 1.15, 0.17, 0.86, red, wood, "LedgerCover")
box(g, records, 1.13, 3.36, -0.13, 1.06, 0.05, 0.75, cream, nil, "LedgerPages")

-- Leave the original display and interaction points untouched; instruments sit beside the display.
local console = desk.CFrame * A(0, math.pi, 0) * C(0, desk.Size.Y / 2, 0)
for side = -1, 1, 2 do
	local x = side * 3.34
	box(g, console, x, 0.38, 0, 1.38, 0.76, 1.30, enamel, metal, "InstrumentHousing")
	box(g, console, x, 0.41, -0.65, 1.16, 0.54, 0.08, ink, metal, "InstrumentFace")
	local dial = console * C(x - 0.22, 0.42, -0.72)
	disc(g, dial, 0.34, 0.08, brass, metal, "DialBezel")
	disc(g, dial * C(0, 0, -0.051), 0.24, 0.035, tar, metal, "Dial")
	box(g, dial, 0, 0.066, -0.080, 0.037, 0.087, 0.022, bone, nil, "DialIndex")
	for j = 1, 3 do
		box(
			g,
			console,
			x + 0.03 + j * 0.13,
			0.42,
			-0.72,
			0.07,
			0.11,
			0.045,
			if j == 3 then ochre else arctic,
			neon,
			"ChannelLamp"
		)
	end
end

-- The 60 original ArchiveBinders sit inside the solid cabinets, so the shelves read as empty.
-- Thin overlay spines (grouped volumes) are laid on the facade plane between the ShelfRails,
-- clear of the CabinetStiles, without touching the original parts or adding any GUI.
local baseCount = #g:GetDescendants()
local spineTones = { ink, enamel, green, copper, red, "6b5a48" }
local paperTones = { cream, bone }
local spineDepth, labelDepth = 0.06, 0.02
for si, shelf in shelves do
	local height, depth = shelf.Size.Y, shelf.Size.Z
	local frame = shelf.CFrame * A(0, math.pi, 0)
	local rails = railHeights(height)
	local spineZ = -depth / 2 - 0.035
	local labelZ = spineZ - spineDepth / 2 - 0.012
	for oi = 1, #rails - 1 do
		local low = rails[oi] + 0.075
		local clear = rails[oi + 1] - 0.075 - low
		for gi = 1, 3 do
			local k = si + oi + gi
			local w = 1.05 + (k % 3) * 0.16
			local h = clear - 0.24 - (k % 3) * 0.16
			local x = (gi - 2) * 1.62 + ((k % 3) - 1) * 0.05
			local y = low + 0.10 + h / 2
			local tone = spineTones[((si - 1) * 3 + oi * 2 + gi) % #spineTones + 1]
			box(g, frame, x, y, spineZ, w, h, spineDepth, tone, nil, "CaseSpine")
			box(
				g,
				frame,
				x,
				y + h / 2 - 0.30,
				labelZ,
				math.min(w - 0.16, 0.78),
				0.30,
				labelDepth,
				paperTones[k % 2 + 1],
				nil,
				"CaseLabel"
			)
		end
	end
end

for _, item in g:GetDescendants() do
	if item:IsA("BasePart") then
		assert(
			item.Anchored
				and not item.CanCollide
				and not item.CanTouch
				and not item.CanQuery
				and not item.CastShadow,
			item.Name
		)
	end
end
assert(#g:GetDescendants() - baseCount <= 75, "Archive spine budget exceeded")
assert(#g:GetDescendants() <= 141, "Archive decor budget exceeded")
return commit(room, g)
