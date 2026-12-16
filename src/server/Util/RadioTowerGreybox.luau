--!strict
-- Собирает атмосферную зимнюю локацию этапа «Радиовышка» (Workspace.RadioTowerStage)
-- строго по координатам RadioTowerLayout. Идемпотентен, оптимизирован под смартфоны.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Layout = require(ReplicatedStorage.Shared.Config.RadioTowerLayout)

local Greybox = {}

local SCENE_VERSION = 7

local COLORS = {
	Snow = Color3.fromRGB(208, 222, 238),
	SnowBright = Color3.fromRGB(228, 238, 248),
	Ice = Color3.fromRGB(115, 165, 205),
	Ballast = Color3.fromRGB(72, 68, 66),
	Rail = Color3.fromRGB(82, 88, 96),
	Sleeper = Color3.fromRGB(64, 46, 34),
	Concrete = Color3.fromRGB(98, 104, 112),
	ConcreteDark = Color3.fromRGB(68, 74, 82),
	Brick = Color3.fromRGB(128, 58, 44),
	Wood = Color3.fromRGB(98, 68, 44),
	WoodDark = Color3.fromRGB(62, 44, 30),
	Pine = Color3.fromRGB(28, 58, 44),
	PineDark = Color3.fromRGB(20, 44, 34),
	Booth = Color3.fromRGB(214, 162, 44),
	BoothStripe = Color3.fromRGB(168, 42, 34),
	Rust = Color3.fromRGB(122, 62, 40),
	Copper = Color3.fromRGB(186, 108, 54),
	LampWarm = Color3.fromRGB(255, 178, 96),
	Red = Color3.fromRGB(220, 44, 40),
	WhiteTower = Color3.fromRGB(224, 228, 234),
	HazardYellow = Color3.fromRGB(235, 188, 46),
	Gate = Color3.fromRGB(154, 40, 36),
	Ravine = Color3.fromRGB(32, 40, 56),
	RavineMist = Color3.fromRGB(62, 108, 154),
	Window = Color3.fromRGB(255, 198, 108),
	Coil = Color3.fromRGB(58, 224, 255),
	CoilBright = Color3.fromRGB(170, 248, 255),
	DarkMetal = Color3.fromRGB(40, 46, 54),
}

local DEFAULT_ORIGIN_CF = CFrame.new(0, 6, 3000)

local _origin: BasePart

local function W(localCFrame: CFrame): CFrame
	return _origin.CFrame * localCFrame
end

local function getOrCreate(parent: Instance, className: string, name: string): Instance
	local inst = parent:FindFirstChild(name)
	if inst ~= nil then
		return inst
	end
	inst = Instance.new(className)
	inst.Name = name
	inst.Parent = parent
	return inst
end

local function makePart(
	parent: Instance,
	name: string,
	size: Vector3,
	worldCFrame: CFrame,
	color: Color3?,
	material: Enum.Material?,
	props: { [string]: any }?
): Part
	local existing = parent:FindFirstChild(name)
	if existing ~= nil and existing:IsA("Part") then
		return existing
	end
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CastShadow = false
	p.Size = size
	p.CFrame = worldCFrame
	p.Color = color or COLORS.Concrete
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if props ~= nil then
		for key, value in pairs(props) do
			(p :: any)[key] = value
		end
	end
	p.Parent = parent
	return p
end

local function makeMarker(parent: Instance, name: string, worldCFrame: CFrame, size: Vector3?): Part
	return makePart(
		parent,
		name,
		size or Vector3.new(1, 1, 1),
		worldCFrame,
		COLORS.Red,
		Enum.Material.SmoothPlastic,
		{
			Transparency = 1,
			CanCollide = false,
			CanQuery = false,
			CanTouch = false,
			CastShadow = false,
		}
	)
end

local function makePrompt(
	parent: Instance,
	actionText: string,
	objectText: string?,
	holdDuration: number?
): ProximityPrompt
	local existing = parent:FindFirstChild("Prompt")
	if existing ~= nil and existing:IsA("ProximityPrompt") then
		existing.ActionText = actionText
		existing.ObjectText = objectText or ""
		existing.HoldDuration = holdDuration or 0
		existing.ClickablePrompt = true
		existing.RequiresLineOfSight = false
		return existing
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "Prompt"
	prompt.ActionText = actionText
	prompt.ObjectText = objectText or ""
	prompt.HoldDuration = holdDuration or 0
	prompt.MaxActivationDistance = 12
	prompt.ClickablePrompt = true
	prompt.RequiresLineOfSight = false
	prompt.Parent = parent
	return prompt
end

local function makeLight(parent: Instance, color: Color3, range: number, brightness: number)
	if parent:FindFirstChildOfClass("PointLight") ~= nil then
		return
	end
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = range
	light.Brightness = brightness
	light.Shadows = false
	light.Parent = parent
end

-- The Blender kit uses centred, forward-facing pivots. Older places keep
-- their original model pivots and placement while the kit is being imported.
local function kitTemplate(name: string): Model?
	local assets = ServerStorage:FindFirstChild("Assets")
	local kit = assets and assets:FindFirstChild("RadioTowerKit")
	local tpl = kit and kit:FindFirstChild(name)
	return if tpl and tpl:IsA("Model") and tpl.PrimaryPart then tpl else nil
end

local function attachProp(
	parent: Instance,
	propName: string,
	targetCF: CFrame,
	targetMaxExtent: number,
	cloneName: string?,
	kitCF: CFrame?
): Model?
	local assets = ServerStorage:FindFirstChild("Assets")
	local propsFolder = if assets ~= nil then assets:FindFirstChild("RadioTowerProps") else nil
	local kit = kitTemplate(propName)
	local tpl = kit or (if propsFolder then propsFolder:FindFirstChild(propName) else nil)
	if tpl == nil or not tpl:IsA("Model") then
		return nil
	end

	local clone = tpl:Clone()
	clone.Name = cloneName or (propName .. "_Visual")
	local _, curSize = clone:GetBoundingBox()
	local maxDim = math.max(curSize.X, curSize.Y, curSize.Z, 0.01)
	clone:ScaleTo(clone:GetScale() * (targetMaxExtent / maxDim))
	for _, desc in ipairs(clone:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.Anchored = true
			desc.CanCollide = false
			desc.CanTouch = false
			desc.CanQuery = false
			desc.CastShadow = false
		end
	end
	clone:PivotTo(if kit and kitCF then kitCF else targetCF)
	clone.Parent = parent
	return clone
end

local function addSurfaceSign(
	part: Part,
	text: string,
	bgColor: Color3,
	textColor: Color3,
	faces: { Enum.NormalId }?
)
	if part:FindFirstChild("SurfaceGui") ~= nil then
		return
	end
	for idx, face in ipairs(faces or { Enum.NormalId.Front, Enum.NormalId.Back }) do
		local gui = Instance.new("SurfaceGui")
		gui.Name = if idx == 1 then "SurfaceGui" else "SurfaceGui_" .. idx
		gui.Face = face
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = 42
		gui.LightInfluence = 0.25
		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundColor3 = bgColor
		label.BackgroundTransparency = 0.08
		label.TextScaled = true
		label.Font = Enum.Font.Code
		label.TextColor3 = textColor
		label.Text = text
		label.Parent = gui
		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0, 8)
		pad.PaddingRight = UDim.new(0, 8)
		pad.PaddingTop = UDim.new(0, 4)
		pad.PaddingBottom = UDim.new(0, 4)
		pad.Parent = label
		gui.Parent = part
	end
end

local function makeSign(parent: Instance, name: string, localPos: Vector3, text: string): Part
	local sign = makePart(
		parent,
		name,
		Vector3.new(8.2, 3.6, 0.45),
		W(CFrame.new(localPos + Vector3.new(0, 5.4, 0))),
		COLORS.DarkMetal,
		Enum.Material.Metal
	)
	makePart(
		parent,
		name .. "_Post",
		Vector3.new(0.5, 5.4, 0.5),
		W(CFrame.new(localPos + Vector3.new(0, 2.7, 0))),
		COLORS.WoodDark,
		Enum.Material.Wood
	)
	addSurfaceSign(sign, text, Color3.fromRGB(30, 34, 42), Color3.fromRGB(255, 236, 185))
	return sign
end

local function makeBeamPart(
	parent: Instance,
	name: string,
	a: Vector3,
	b: Vector3,
	thickness: number,
	color: Color3,
	material: Enum.Material,
	canCollide: boolean?
): Part
	local mid = (a + b) / 2
	local len = (b - a).Magnitude
	return makePart(
		parent,
		name,
		Vector3.new(thickness, thickness, len),
		W(CFrame.lookAt(mid, b)),
		color,
		material,
		if canCollide == false then { CanCollide = false } else nil
	)
end

local function makeBox(
	parent: Instance,
	name: string,
	x0: number,
	x1: number,
	y0: number,
	y1: number,
	z0: number,
	z1: number,
	color: Color3?,
	material: Enum.Material?,
	props: { [string]: any }?
): Part
	local size = Vector3.new(math.abs(x1 - x0), math.abs(y1 - y0), math.abs(z1 - z0))
	local center = Vector3.new((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2)
	return makePart(parent, name, size, W(CFrame.new(center)), color, material, props)
end

-- Заснеженная таёжная ель (ствол + 4 сдвоенных яруса хвои под 45° со снежными шапками)
local function makePineTree(parent: Instance, name: string, localPos: Vector3, scale: number)
	local trunkH = 5.5 * scale
	makePart(
		parent,
		name .. "_Trunk",
		Vector3.new(trunkH, 1.25 * scale, 1.25 * scale),
		W(
			CFrame.new(localPos + Vector3.new(0, trunkH * 0.5, 0))
				* CFrame.Angles(0, 0, math.rad(90))
		),
		COLORS.WoodDark,
		Enum.Material.Wood,
		{ Shape = Enum.PartType.Cylinder, CanCollide = false }
	)
	local tiers = {
		{ Y = 4.6, W = 7.4, H = 2.8, Col = COLORS.PineDark },
		{ Y = 7.2, W = 5.8, H = 2.6, Col = COLORS.Pine },
		{ Y = 9.6, W = 4.1, H = 2.3, Col = COLORS.Pine },
		{ Y = 11.6, W = 2.2, H = 2.0, Col = COLORS.PineDark },
	}
	for i, t in ipairs(tiers) do
		for sub = 0, 1 do
			local rotY = math.rad((i * 19 + sub * 45) % 90)
			local suffix = i .. "_" .. sub
			makePart(
				parent,
				name .. "_Leaf_" .. suffix,
				Vector3.new(t.W * scale, t.H * scale, t.W * scale),
				W(CFrame.new(localPos + Vector3.new(0, t.Y * scale, 0)) * CFrame.Angles(0, rotY, 0)),
				t.Col,
				Enum.Material.Grass,
				{ CanCollide = false }
			)
			makePart(
				parent,
				name .. "_Snow_" .. suffix,
				Vector3.new(t.W * 0.92 * scale, 0.45 * scale, t.W * 0.92 * scale),
				W(
					CFrame.new(localPos + Vector3.new(0, (t.Y + t.H * 0.5 + 0.08) * scale, 0))
						* CFrame.Angles(0, rotY, 0)
				),
				COLORS.SnowBright,
				Enum.Material.Snow,
				{ CanCollide = false }
			)
		end
	end
end

-- Советский деревянный фонарный столб с тёплым янтарным плафоном
local function makeStreetLamp(
	parent: Instance,
	name: string,
	localPos: Vector3,
	armDirX: number,
	lightRange: number?
): Part
	local poleH = 15
	makePart(
		parent,
		name .. "_Pole",
		Vector3.new(0.8, poleH, 0.8),
		W(CFrame.new(localPos + Vector3.new(0, poleH * 0.5, 0))),
		COLORS.WoodDark,
		Enum.Material.Wood
	)
	makePart(
		parent,
		name .. "_Crossbar",
		Vector3.new(4.2, 0.35, 0.35),
		W(CFrame.new(localPos + Vector3.new(armDirX * 1.8, poleH - 0.8, 0))),
		COLORS.DarkMetal,
		Enum.Material.Metal,
		{ CanCollide = false }
	)
	makePart(
		parent,
		name .. "_Hood",
		Vector3.new(1.8, 0.5, 1.8),
		W(CFrame.new(localPos + Vector3.new(armDirX * 3.5, poleH - 1.15, 0))),
		COLORS.DarkMetal,
		Enum.Material.Metal,
		{ CanCollide = false }
	)
	local bulb = makePart(
		parent,
		name .. "_Bulb",
		Vector3.new(1.1, 0.8, 1.1),
		W(CFrame.new(localPos + Vector3.new(armDirX * 3.5, poleH - 1.65, 0))),
		COLORS.LampWarm,
		Enum.Material.Neon,
		{ Shape = Enum.PartType.Ball, CanCollide = false }
	)
	makeLight(bulb, COLORS.LampWarm, lightRange or 32, 1.0)
	return bulb
end

local function buildSegment(
	folder: Instance,
	prefix: string,
	a: Layout.TrackPoint,
	b: Layout.TrackPoint
)
	local mid = (a.Pos + b.Pos) / 2
	local len = (b.Pos - a.Pos).Magnitude
	local cf = CFrame.lookAt(mid, b.Pos)
	local base = prefix .. "_" .. a.Name .. "_" .. b.Name
	makePart(
		folder,
		base .. "_Bed",
		Vector3.new(8.2, 0.65, len + 1.4),
		W(cf * CFrame.new(0, 0.3, 0)),
		COLORS.Ballast,
		Enum.Material.Slate
	)
	makePart(
		folder,
		base .. "_RailL",
		Vector3.new(0.35, 0.42, len + 1.2),
		W(cf * CFrame.new(-2.4, 0.82, 0)),
		COLORS.Rail,
		Enum.Material.Metal,
		{ CanCollide = false }
	)
	makePart(
		folder,
		base .. "_RailR",
		Vector3.new(0.35, 0.42, len + 1.2),
		W(cf * CFrame.new(2.4, 0.82, 0)),
		COLORS.Rail,
		Enum.Material.Metal,
		{ CanCollide = false }
	)

	-- Деревянные шпалы вдоль всего пути (шаг 6 studs)
	local sleeperStep = 6
	local count = math.max(1, math.floor(len / sleeperStep))
	for i = 0, count do
		local frac = i / math.max(1, count)
		local zOff = -len * 0.5 + frac * len
		makePart(
			folder,
			base .. "_Tie_" .. i,
			Vector3.new(6.8, 0.25, 0.75),
			W(cf * CFrame.new(0, 0.64, zOff)),
			COLORS.Sleeper,
			Enum.Material.Wood,
			{ CanCollide = false }
		)
	end
end

local function buildTrack(stage: Instance, greybox: Instance)
	local trackMarkers = getOrCreate(stage, "Folder", "Track")
	local rails = getOrCreate(greybox, "Folder", "Rails")

	for branchName, points in pairs(Layout.Track) do
		local branchFolder = getOrCreate(trackMarkers, "Folder", branchName)
		for index, wp in ipairs(points) do
			local marker = makeMarker(branchFolder, wp.Name, W(CFrame.new(wp.Pos)))
			marker:SetAttribute("Order", index)
			marker:SetAttribute("Branch", branchName)
		end
	end

	local main = Layout.Track.Main
	local final = Layout.Track.Final
	local split = main[#main]
	local merge = final[1]

	local function chain(prefix: string, points: { Layout.TrackPoint })
		for i = 1, #points - 1 do
			buildSegment(rails, prefix, points[i], points[i + 1])
		end
	end

	-- Continue the rails under the rear axle without extending the playable route.
	buildSegment(
		rails,
		"Depot",
		{ Name = "Stop", Pos = main[1].Pos - Vector3.new(0, 0, 8) },
		main[1]
	)
	chain("Main", main)
	chain("Final", final)

	for _, branchName in ipairs({ "Short", "Long" }) do
		local pts: { Layout.TrackPoint } = { split }
		for _, wp in ipairs(Layout.Track[branchName]) do
			table.insert(pts, wp)
		end
		table.insert(pts, merge)
		chain(branchName, pts)
	end
end

local function buildDachaHouse(parent: Instance, idx: number, pos: Vector3, yawDeg: number)
	local baseCF = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local tag = "Dacha_" .. idx

	-- Сруб
	makePart(
		parent,
		tag .. "_Body",
		Vector3.new(14, 9.5, 11),
		W(baseCF * CFrame.new(0, 4.75, 0)),
		COLORS.Wood,
		Enum.Material.WoodPlanks
	)
	-- Угловые брёвна
	for cxIdx, cx in ipairs({ -7.1, 7.1 }) do
		for czIdx, cz in ipairs({ -5.6, 5.6 }) do
			makePart(
				parent,
				tag .. "_Post_" .. cxIdx .. "_" .. czIdx,
				Vector3.new(0.8, 9.8, 0.8),
				W(baseCF * CFrame.new(cx, 4.9, cz)),
				COLORS.WoodDark,
				Enum.Material.Wood,
				{ CanCollide = false }
			)
		end
	end
	-- Двускатная заснеженная крыша
	makePart(
		parent,
		tag .. "_RoofL",
		Vector3.new(16, 0.9, 7.6),
		W(baseCF * CFrame.new(0, 11.1, -3.2) * CFrame.Angles(math.rad(-26), 0, 0)),
		COLORS.SnowBright,
		Enum.Material.Snow,
		{ CanCollide = false }
	)
	makePart(
		parent,
		tag .. "_RoofR",
		Vector3.new(16, 0.9, 7.6),
		W(baseCF * CFrame.new(0, 11.1, 3.2) * CFrame.Angles(math.rad(26), 0, 0)),
		COLORS.SnowBright,
		Enum.Material.Snow,
		{ CanCollide = false }
	)
	-- Кирпичная труба с лёгким дымком
	local chimney = makePart(
		parent,
		tag .. "_Chimney",
		Vector3.new(1.8, 4.5, 1.8),
		W(baseCF * CFrame.new(3.8, 12.6, 1.2)),
		COLORS.Brick,
		Enum.Material.Brick,
		{ CanCollide = false }
	)
	if chimney:FindFirstChildOfClass("ParticleEmitter") == nil then
		local smoke = Instance.new("ParticleEmitter")
		smoke.Color = ColorSequence.new(Color3.fromRGB(190, 200, 215))
		smoke.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.9),
			NumberSequenceKeypoint.new(1, 3.4),
		})
		smoke.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.45),
			NumberSequenceKeypoint.new(1, 1),
		})
		smoke.Lifetime = NumberRange.new(3.5, 5.5)
		smoke.Rate = 4
		smoke.Speed = NumberRange.new(2.2, 4.0)
		smoke.EmissionDirection = Enum.NormalId.Top
		smoke.Parent = chimney
	end
	-- Тёплые светящиеся окна с переплётом
	for wIdx, wx in ipairs({ -3.2, 3.2 }) do
		local win = makePart(
			parent,
			tag .. "_Win_" .. wIdx,
			Vector3.new(3.0, 2.8, 0.35),
			W(baseCF * CFrame.new(wx, 5.0, -5.6)),
			COLORS.Window,
			Enum.Material.Neon,
			{ CanCollide = false }
		)
		if wIdx == 1 then
			makeLight(win, COLORS.Window, 26, 1.35)
		end
		makePart(
			parent,
			tag .. "_FrameH_" .. wIdx,
			Vector3.new(3.3, 0.22, 0.48),
			W(baseCF * CFrame.new(wx, 5.0, -5.65)),
			COLORS.WoodDark,
			Enum.Material.Wood,
			{ CanCollide = false }
		)
		makePart(
			parent,
			tag .. "_FrameV_" .. wIdx,
			Vector3.new(0.22, 3.1, 0.48),
			W(baseCF * CFrame.new(wx, 5.0, -5.65)),
			COLORS.WoodDark,
			Enum.Material.Wood,
			{ CanCollide = false }
		)
	end
	-- Заборчик перед домиком
	makePart(
		parent,
		tag .. "_Fence",
		Vector3.new(16, 2.6, 0.5),
		W(baseCF * CFrame.new(0, 1.3, -9.2)),
		COLORS.WoodDark,
		Enum.Material.WoodPlanks
	)
end

local function buildTerrainAndNature(greybox: Instance)
	local ground = getOrCreate(greybox, "Folder", "Ground")
	local r = Layout.Ravine
	local T = Layout.Tower
	local snow = Enum.Material.Snow

	makeBox(ground, "Ground_A", -125, 145, -4, 0, -45, r.Z0, COLORS.Snow, snow)
	makeBox(ground, "Ground_B", -125, r.X0, -4, 0, r.Z0, r.Z1, COLORS.Snow, snow)
	makeBox(ground, "Ground_C", r.X1, 145, -4, 0, r.Z0, r.Z1, COLORS.Snow, snow)
	makeBox(ground, "Ground_D", -125, 145, -4, 0, r.Z1, T.RampZ0, COLORS.Snow, snow)

	-- Глубокий овраг под мостом с ледяными скалами и синим туманом внизу
	makeBox(
		ground,
		"Ravine_Floor",
		r.X0,
		r.X1,
		r.FloorY - 4,
		r.FloorY,
		r.Z0,
		r.Z1,
		COLORS.Ravine,
		Enum.Material.Rock
	)
	local mist = makeBox(
		ground,
		"Ravine_Mist",
		r.X0 + 1,
		r.X1 - 1,
		r.FloorY + 6,
		r.FloorY + 8,
		r.Z0 + 1,
		r.Z1 - 1,
		COLORS.RavineMist,
		Enum.Material.Neon,
		{ Transparency = 0.72, CanCollide = false }
	)
	makeLight(mist, COLORS.RavineMist, 65, 1.4)

	makeBox(
		ground,
		"Ravine_WallStart",
		r.X0,
		r.X1,
		r.FloorY,
		0,
		r.Z0 - 1.5,
		r.Z0,
		COLORS.Ravine,
		Enum.Material.Slate
	)
	makeBox(
		ground,
		"Ravine_WallEnd",
		r.X0,
		r.X1,
		r.FloorY,
		0,
		r.Z1,
		r.Z1 + 1.5,
		COLORS.Ravine,
		Enum.Material.Slate
	)
	makeBox(
		ground,
		"Ravine_WallLeft",
		r.X0 - 1.5,
		r.X0,
		r.FloorY,
		0,
		r.Z0,
		r.Z1,
		COLORS.Ravine,
		Enum.Material.Slate
	)
	makeBox(
		ground,
		"Ravine_WallRight",
		r.X1,
		r.X1 + 1.5,
		r.FloorY,
		0,
		r.Z0,
		r.Z1,
		COLORS.Ravine,
		Enum.Material.Slate
	)

	-- Подъём на плато
	local run = T.RampZ1 - T.RampZ0
	local rise = T.PlateauY
	local slopeLen = math.sqrt(run * run + rise * rise)
	local angle = math.atan2(rise, run)
	local rampCenter = Vector3.new(0, rise / 2, (T.RampZ0 + T.RampZ1) / 2)
	makePart(
		ground,
		"Ramp",
		Vector3.new(145, 4, slopeLen + 2),
		W(CFrame.new(rampCenter) * CFrame.Angles(-angle, 0, 0) * CFrame.new(0, -2, 0)),
		COLORS.Snow,
		snow
	)

	-- Плато у вышки
	local pc = T.PlateauCenter
	makePart(
		ground,
		"Plateau",
		Vector3.new(4, T.PlateauRadius * 2, T.PlateauRadius * 2),
		W(CFrame.new(pc.X, T.PlateauY - 2, pc.Z) * CFrame.Angles(0, 0, math.rad(90))),
		COLORS.Snow,
		snow,
		{ Shape = Enum.PartType.Cylinder }
	)
	makeBox(
		ground,
		"Plateau_Apron",
		-62,
		62,
		T.PlateauY - 4,
		T.PlateauY,
		T.RampZ1,
		T.RampZ1 + 26,
		COLORS.Snow,
		snow
	)

	-- Снежные сугробы вдоль насыпи (ломают плоскость земли)
	local nature = getOrCreate(greybox, "Folder", "WinterNature")
	for i, drift in ipairs({
		{ P = Vector3.new(-22, 1.2, 75), S = Vector3.new(14, 3.2, 26) },
		{ P = Vector3.new(25, 1.4, 120), S = Vector3.new(18, 3.6, 30) },
		{ P = Vector3.new(-26, 1.5, 175), S = Vector3.new(16, 4.0, 28) },
		{ P = Vector3.new(24, 1.3, 225), S = Vector3.new(14, 3.4, 24) },
		{ P = Vector3.new(-52, 1.4, 430), S = Vector3.new(18, 3.8, 34) },
		{ P = Vector3.new(18, 1.6, 480), S = Vector3.new(20, 4.2, 36) },
		{ P = Vector3.new(-56, 1.4, 735), S = Vector3.new(18, 3.6, 26) },
		{ P = Vector3.new(12, 1.6, 775), S = Vector3.new(20, 4.0, 32) },
	}) do
		makePart(
			nature,
			"Snowdrift_" .. i,
			drift.S,
			W(CFrame.new(drift.P) * CFrame.Angles(0, math.rad(i * 19), 0)),
			COLORS.SnowBright,
			snow,
			{ CanCollide = false }
		)
	end

	-- Таёжные заснеженные ели по всей длине маршрута (безопасно вдали от путей и будок)
	local treeCoords: { { Vector3 | number } } = {
		-- Насыпь (слева и справа)
		{ Vector3.new(-26, 0, 58), 1.1 },
		{ Vector3.new(-38, 0, 74), 1.35 },
		{ Vector3.new(-22, 0, 108), 1.05 },
		{ Vector3.new(-46, 0, 145), 1.45 },
		{ Vector3.new(-25, 0, 165), 1.15 },
		{ Vector3.new(-36, 0, 200), 1.3 },
		{ Vector3.new(-28, 0, 236), 1.2 },
		{ Vector3.new(28, 0, 62), 1.25 },
		{ Vector3.new(44, 0, 88), 1.4 },
		{ Vector3.new(26, 0, 118), 1.1 },
		{ Vector3.new(38, 0, 152), 1.35 },
		{ Vector3.new(36, 0, 205), 1.25 },
		{ Vector3.new(28, 0, 238), 1.15 },
		-- Холм/лес над входом и выходом тоннеля
		{ Vector3.new(-22, 18, 285), 1.2 },
		{ Vector3.new(20, 18, 305), 1.3 },
		{ Vector3.new(-18, 18, 345), 1.15 },
		{ Vector3.new(22, 18, 365), 1.25 },
		-- Просека и стрелка
		{ Vector3.new(-48, 0, 410), 1.35 },
		{ Vector3.new(-62, 0, 445), 1.45 },
		{ Vector3.new(-64, 0, 515), 1.3 },
		{ Vector3.new(16, 0, 415), 1.25 },
		{ Vector3.new(26, 0, 465), 1.4 },
		{ Vector3.new(24, 0, 518), 1.2 },
		{ Vector3.new(38, 0, 550), 1.35 },
		-- Окружение дач и оврага
		{ Vector3.new(-88, 0, 615), 1.4 },
		{ Vector3.new(-92, 0, 670), 1.5 },
		{ Vector3.new(102, 0, 628), 1.35 },
		{ Vector3.new(98, 0, 705), 1.25 },
		{ Vector3.new(16, 0, 668), 1.15 },
		-- Зона завала и подъёма
		{ Vector3.new(-62, 0, 750), 1.35 },
		{ Vector3.new(-58, 0, 792), 1.25 },
		{ Vector3.new(14, 0, 755), 1.3 },
		{ Vector3.new(28, 0, 795), 1.4 },
		{ Vector3.new(-52, 4.5, 830), 1.2 },
		{ Vector3.new(42, 6.2, 840), 1.35 },
		{ Vector3.new(-44, 12.6, 875), 1.25 },
		{ Vector3.new(44, 13.5, 880), 1.3 },
		-- Край плато (строго внутри радиуса 52, чтобы ели не висели в воздухе)
		{ Vector3.new(-42, 18, 932), 1.15 },
		{ Vector3.new(42, 18, 932), 1.2 },
		{ Vector3.new(-36, 18, 996), 1.25 },
		{ Vector3.new(36, 18, 996), 1.25 },
	}
	for idx, entry in ipairs(treeCoords) do
		makePineTree(nature, "Pine_" .. idx, entry[1] :: Vector3, entry[2] :: number)
	end

	-- Советские фонарные столбы вдоль всего пути + натянутые провода
	local polesFolder = getOrCreate(greybox, "Folder", "TrackLamps")
	local lampSpecs = {
		{ P = Vector3.new(13, 0, 72), Dir = -1 },
		{ P = Vector3.new(-13, 0, 125), Dir = 1 },
		{ P = Vector3.new(13, 0, 178), Dir = -1 },
		{ P = Vector3.new(-13, 0, 232), Dir = 1 },
		{ P = Vector3.new(-2, 0, 418), Dir = -1 },
		{ P = Vector3.new(-44, 0, 470), Dir = 1 },
		{ P = Vector3.new(-16, 0, 535), Dir = -1 },
		{ P = Vector3.new(52, 0, 615), Dir = 1 },
		{ P = Vector3.new(52, 0, 685), Dir = 1 },
		{ P = Vector3.new(-16, 0, 755), Dir = -1 },
		{ P = Vector3.new(14, 7.5, 848), Dir = -1 },
		{ P = Vector3.new(-18, 14.8, 888), Dir = 1 },
	}
	local prevAtt: Attachment? = nil
	for idx, ls in ipairs(lampSpecs) do
		local bulb = makeStreetLamp(polesFolder, "Lamp_" .. idx, ls.P, ls.Dir, 32)
		local att = Instance.new("Attachment")
		att.Position = Vector3.new(0, 1.4, 0)
		att.Parent = bulb
		if prevAtt ~= nil and idx ~= 5 and idx ~= 8 and idx ~= 10 then
			local wire = Instance.new("Beam")
			wire.Name = "PowerWire_" .. idx
			wire.Attachment0 = prevAtt
			wire.Attachment1 = att
			wire.Color = ColorSequence.new(Color3.fromRGB(28, 32, 38))
			wire.Width0 = 0.14
			wire.Width1 = 0.14
			wire.CurveSize0 = -2.2
			wire.CurveSize1 = -2.2
			wire.Segments = 8
			wire.Parent = polesFolder
		end
		prevAtt = att
	end

	-- 4 атмосферных зимних дачи на длинной ветке
	local dachas = getOrCreate(greybox, "Folder", "DachasDecor")
	buildDachaHouse(dachas, 1, Vector3.new(84, 0, 608), -20)
	buildDachaHouse(dachas, 2, Vector3.new(88, 0, 678), 15)
	buildDachaHouse(dachas, 3, Vector3.new(26, 0, 622), 145)
	buildDachaHouse(dachas, 4, Vector3.new(34, 0, 706), -145)
end

local function buildDepot(stage: Instance, greybox: Instance)
	local depot = getOrCreate(greybox, "Folder", "Depot")
	makeBox(depot, "Wall_Left", 12, 13.8, 0, 14, -15, 40, COLORS.Brick, Enum.Material.Brick)
	makeBox(depot, "Wall_Right", -13.8, -12, 0, 14, -15, 40, COLORS.Brick, Enum.Material.Brick)
	makeBox(depot, "Wall_Back", -13.8, 13.8, 0, 14, -16.8, -15, COLORS.Brick, Enum.Material.Brick)
	makeBox(
		depot,
		"Roof",
		-15.5,
		15.5,
		14,
		15.6,
		-18,
		41.5,
		COLORS.Rust,
		Enum.Material.CorrodedMetal
	)
	makeBox(
		depot,
		"Roof_Snow",
		-15.4,
		15.4,
		15.6,
		16.4,
		-17.8,
		41.2,
		COLORS.SnowBright,
		Enum.Material.Snow,
		{ CanCollide = false }
	)

	-- Вывеска ДЕПО №66 над выездом
	local signBoard = makePart(
		depot,
		"DepotSign",
		Vector3.new(18, 3.2, 0.8),
		W(CFrame.new(0, 15.8, 41.8)),
		COLORS.DarkMetal,
		Enum.Material.Metal
	)
	addSurfaceSign(
		signBoard,
		"ДЕПО №66 · ПУТЬ К РАДИОВЫШКЕ",
		Color3.fromRGB(36, 28, 24),
		Color3.fromRGB(255, 224, 140),
		{ Enum.NormalId.Front, Enum.NormalId.Back }
	)

	-- Тёплые промышленные светильники внутри депо
	for idx, zPos in ipairs({ -4, 14, 32 }) do
		local lamp = makePart(
			depot,
			"DepotLight_" .. idx,
			Vector3.new(2.8, 0.6, 2.8),
			W(CFrame.new(0, 13.6, zPos)),
			COLORS.LampWarm,
			Enum.Material.Neon,
			{ CanCollide = false }
		)
		makeLight(lamp, COLORS.LampWarm, 21, 0.64)
	end

	-- Декор внутри депо: деревянные ящики, красные бочки и тёплое окно диспетчера без пересвета
	local win = makePart(
		depot,
		"DispatchWindow",
		Vector3.new(0.4, 3.6, 7.5),
		W(CFrame.new(11.8, 6.2, 12)),
		Color3.fromRGB(228, 178, 102),
		Enum.Material.Glass,
		{ CanCollide = false }
	)
	makeLight(win, COLORS.Window, 12, 0.42)

	for i, crate in ipairs({
		{ P = Vector3.new(-10.2, 1.5, 16), S = Vector3.new(3, 3, 3) },
		{ P = Vector3.new(-10.2, 1.5, 20), S = Vector3.new(2.8, 2.8, 2.8) },
		{ P = Vector3.new(-10.2, 4.1, 18), S = Vector3.new(2.4, 2.4, 2.4) },
		{ P = Vector3.new(10.0, 1.6, 26), S = Vector3.new(3.2, 3.2, 3.2) },
	}) do
		makePart(
			depot,
			"Crate_" .. i,
			crate.S,
			W(CFrame.new(crate.P) * CFrame.Angles(0, math.rad(i * 11), 0)),
			COLORS.Wood,
			Enum.Material.WoodPlanks
		)
	end
	for i, barrelPos in ipairs({
		Vector3.new(10.2, 2.1, -8),
		Vector3.new(10.2, 2.1, -5.2),
		Vector3.new(-10.4, 2.1, 30),
	}) do
		makePart(
			depot,
			"Barrel_" .. i,
			Vector3.new(4.2, 2.2, 2.2),
			W(CFrame.new(barrelPos) * CFrame.Angles(0, 0, math.rad(90))),
			COLORS.Red,
			Enum.Material.Metal,
			{ Shape = Enum.PartType.Cylinder }
		)
	end

	-- Три больших плаката инструктажа на стенах Депо (лицом внутрь зала)
	local posterSpecs = {
		{
			Name = "PosterBoard_1",
			Pos = Vector3.new(-11.75, 7.6, 2),
			Yaw = -90,
			Face = Enum.NormalId.Front,
			Poster = Layout.BriefingPosters[1],
		},
		{
			Name = "PosterBoard_2",
			Pos = Vector3.new(-11.75, 7.6, 20),
			Yaw = -90,
			Face = Enum.NormalId.Front,
			Poster = Layout.BriefingPosters[2],
		},
		{
			Name = "PosterBoard_3",
			Pos = Vector3.new(11.75, 7.6, 28),
			Yaw = 90,
			Face = Enum.NormalId.Front,
			Poster = Layout.BriefingPosters[3],
		},
	}
	for _, spec in ipairs(posterSpecs) do
		if spec.Poster ~= nil then
			local board = makePart(
				depot,
				spec.Name,
				Vector3.new(12.8, 7.2, 0.35),
				W(CFrame.new(spec.Pos) * CFrame.Angles(0, math.rad(spec.Yaw), 0)),
				COLORS.DarkMetal,
				Enum.Material.Metal,
				{ CanCollide = false }
			)
			if board:FindFirstChild("PosterGui") == nil then
				local gui = Instance.new("SurfaceGui")
				gui.Name = "PosterGui"
				gui.Face = spec.Face
				gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
				gui.PixelsPerStud = 48
				gui.LightInfluence = 0.15
				local img = Instance.new("ImageLabel")
				img.Size = UDim2.fromScale(1, 1)
				img.BackgroundTransparency = 1
				img.ScaleType = Enum.ScaleType.Fit
				img.Image = spec.Poster.ImageId
				img.Parent = gui
				gui.Parent = board
			end
		end
	end

	-- Праздничная гирлянда над воротами депо
	local garland = getOrCreate(depot, "Folder", "Garland")
	local palette = {
		Color3.fromRGB(255, 72, 62),
		Color3.fromRGB(68, 255, 132),
		Color3.fromRGB(255, 220, 70),
		Color3.fromRGB(85, 185, 255),
	}
	local idx = 0
	for x = -11, 11, 2 do
		idx += 1
		local dead = (idx % 4 == 0)
		local col = if dead then Color3.fromRGB(58, 60, 66) else palette[(idx % #palette) + 1]
		local sag = -math.cos((x / 11) * math.pi * 0.5) * 1.1
		local bulb = makePart(
			garland,
			"Bulb_" .. idx,
			Vector3.new(0.75, 0.75, 0.75),
			W(CFrame.new(x, 13.4 + sag, 40.8)),
			col,
			if dead then Enum.Material.Glass else Enum.Material.Neon,
			{ Shape = Enum.PartType.Ball, CanCollide = false }
		)
		if idx == 4 or idx == 8 then
			makeLight(bulb, col, 20, 1.1)
		end
	end

	-- 4 точки спавна игроков в депо
	local spawns = getOrCreate(stage, "Folder", "PlayerSpawns")
	for i, offset in ipairs({
		Vector3.new(-7.5, 0.5, -4),
		Vector3.new(7.5, 0.5, -4),
		Vector3.new(-7.5, 0.5, 5),
		Vector3.new(7.5, 0.5, 5),
	}) do
		makeMarker(spawns, "Spawn_" .. i, W(CFrame.new(offset)), Vector3.new(2, 0.5, 2))
	end
end

local function buildTunnel(stage: Instance, greybox: Instance)
	local t = Layout.Tunnel
	local shell = getOrCreate(greybox, "Folder", "TunnelShell")
	local hw = t.HalfWidth

	makeBox(
		shell,
		"Wall_PlusX",
		hw,
		hw + 2.5,
		0,
		t.Height,
		t.Z0,
		t.Z1,
		COLORS.ConcreteDark,
		Enum.Material.Concrete
	)
	makeBox(
		shell,
		"Wall_MinusX",
		-hw - 2.5,
		-hw,
		0,
		t.Height,
		t.Z0,
		t.Z1,
		COLORS.ConcreteDark,
		Enum.Material.Concrete
	)
	makeBox(
		shell,
		"Roof",
		-hw - 2.5,
		hw + 2.5,
		t.Height,
		t.Height + 2.2,
		t.Z0,
		t.Z1,
		COLORS.ConcreteDark,
		Enum.Material.Concrete
	)
	makeBox(
		shell,
		"Roof_SnowCap",
		-hw - 4,
		hw + 4,
		t.Height + 2.2,
		t.Height + 3.4,
		t.Z0 + 1,
		t.Z1 - 1,
		COLORS.Snow,
		Enum.Material.Snow,
		{ CanCollide = false }
	)

	-- Порталы входа и выхода с жёлто-чёрной разметкой
	for _, spec in ipairs({
		{
			Name = "Portal_In",
			Z0 = t.Z0 - 2.5,
			Z1 = t.Z0,
			Label = "ТОННЕЛЬ №4 · ОПАСНО",
		},
		{ Name = "Portal_Out", Z0 = t.Z1, Z1 = t.Z1 + 2.5, Label = "ВЫЕЗД К ПРОСЕКЕ" },
	}) do
		makeBox(
			shell,
			spec.Name,
			-hw - 4.5,
			hw + 4.5,
			t.Height,
			t.Height + 6.5,
			spec.Z0,
			spec.Z1,
			COLORS.Concrete,
			Enum.Material.Concrete
		)
		local signZ = if spec.Name == "Portal_In" then spec.Z0 - 0.35 else spec.Z1 + 0.35
		local sign = makePart(
			shell,
			spec.Name .. "_Sign",
			Vector3.new(16, 3.0, 0.5),
			W(CFrame.new(0, t.Height + 3.2, signZ)),
			COLORS.HazardYellow,
			Enum.Material.Metal
		)
		addSurfaceSign(sign, spec.Label, COLORS.HazardYellow, Color3.fromRGB(22, 20, 18))
	end

	-- Бетонные рёбра жёсткости и ржавые трубы внутри тоннеля
	local ribIdx = 0
	for z = t.Z0 + 12, t.Z1 - 10, 18 do
		ribIdx += 1
		makeBox(
			shell,
			"RibL_" .. ribIdx,
			-hw,
			-hw + 1.2,
			0,
			t.Height,
			z - 0.8,
			z + 0.8,
			COLORS.Concrete,
			Enum.Material.Concrete,
			{ CanCollide = false }
		)
		makeBox(
			shell,
			"RibR_" .. ribIdx,
			hw - 1.2,
			hw,
			0,
			t.Height,
			z - 0.8,
			z + 0.8,
			COLORS.Concrete,
			Enum.Material.Concrete,
			{ CanCollide = false }
		)
		makeBox(
			shell,
			"RibTop_" .. ribIdx,
			-hw,
			hw,
			t.Height - 1.2,
			t.Height,
			z - 0.8,
			z + 0.8,
			COLORS.Concrete,
			Enum.Material.Concrete,
			{ CanCollide = false }
		)
	end
	makePart(
		shell,
		"TunnelPipe_L",
		Vector3.new(0.6, 0.6, t.Z1 - t.Z0),
		W(CFrame.new(-hw + 0.4, 9.5, (t.Z0 + t.Z1) * 0.5)),
		COLORS.Rust,
		Enum.Material.CorrodedMetal,
		{ CanCollide = false }
	)
	makePart(
		shell,
		"TunnelPipe_R",
		Vector3.new(0.6, 0.6, t.Z1 - t.Z0),
		W(CFrame.new(hw - 0.4, 9.5, (t.Z0 + t.Z1) * 0.5)),
		COLORS.Rust,
		Enum.Material.CorrodedMetal,
		{ CanCollide = false }
	)

	local events = getOrCreate(stage, "Folder", "Events")
	local tunnel = getOrCreate(events, "Folder", "Tunnel")
	local lights = getOrCreate(tunnel, "Folder", "Lights")
	local n = 0
	for z = t.Z0 + 10, t.Z1 - 1, t.LampStep do
		n += 1
		local side = if n % 2 == 0 then 1 else -1
		local lamp = makePart(
			lights,
			"Lamp_" .. n,
			Vector3.new(1.0, 1.0, 2.6),
			W(CFrame.new(side * (hw - 0.6), 12.2, z)),
			COLORS.LampWarm,
			Enum.Material.Neon,
			{ CanCollide = false }
		)
		makeLight(lamp, COLORS.LampWarm, 26, 1.6)
	end

	-- Силовой щиток тоннеля + светящийся кабель до ворот
	local breaker = makePart(
		tunnel,
		"BreakerPanel",
		Vector3.new(1.5, 4.4, 3.2),
		W(CFrame.new(t.Breaker)),
		Color3.fromRGB(54, 72, 62),
		Enum.Material.Metal
	)
	addSurfaceSign(
		breaker,
		"ЩИТОК\nВОРОТ",
		Color3.fromRGB(40, 56, 48),
		Color3.fromRGB(255, 224, 120),
		{ Enum.NormalId.Right }
	)
	if breaker:FindFirstChild("FuseSlot") == nil then
		local slot = Instance.new("Attachment")
		slot.Name = "FuseSlot"
		slot.Position = Vector3.new(0.75, 0.5, 0)
		slot.Parent = breaker
	end
	makePrompt(
		breaker,
		"Вставить предохранитель",
		"Щиток тоннеля",
		0.8
	)
	if
		attachProp(
			tunnel,
			"BreakerBoxMesh",
			breaker.CFrame,
			4.4,
			"BreakerPanel_Mesh",
			CFrame.lookAt(breaker.Position, breaker.Position + _origin.CFrame.RightVector)
		) ~= nil
	then
		breaker.Transparency = 1
		if kitTemplate("BreakerBoxMesh") then
			for _, sign in breaker:GetChildren() do
				if sign:IsA("SurfaceGui") then
					sign.Enabled = false
				end
			end
		end
	end

	local bLamp = makePart(
		tunnel,
		"BreakerLamp",
		Vector3.new(1.0, 1.0, 1.0),
		W(CFrame.new(t.Breaker + Vector3.new(0.85, 2.7, 0))),
		COLORS.Red,
		Enum.Material.Neon,
		{ Shape = Enum.PartType.Ball, CanCollide = false }
	)
	makeLight(bLamp, COLORS.Red, 12, 0.65)

	makeBeamPart(
		shell,
		"BreakerCable",
		t.Breaker + Vector3.new(0.2, 2.2, 0),
		Vector3.new(-hw + 0.6, 8, t.GateZ),
		0.32,
		COLORS.HazardYellow,
		Enum.Material.Neon,
		false
	)

	-- Тяжёлые ворота тоннеля
	if tunnel:FindFirstChild("TrackGate") == nil then
		local gate = makePart(
			tunnel,
			"TrackGate",
			Vector3.new(hw * 2, 16, 1.4),
			W(CFrame.new(0, 8, t.GateZ)),
			COLORS.Gate,
			Enum.Material.DiamondPlate
		)
		addSurfaceSign(
			gate,
			"СТОП · ВОРОТА ЗАБЛОКИРОВАНЫ\nВСТАВЬ ПРЕДОХРАНИТЕЛЬ В ЩИТОК",
			Color3.fromRGB(122, 26, 22),
			Color3.fromRGB(255, 232, 140),
			{ Enum.NormalId.Front, Enum.NormalId.Back }
		)
		gate:SetAttribute("CreatedByGreybox", true)
	end
end

local function buildSwitchAndBridge(stage: Instance, greybox: Instance)
	local events = getOrCreate(stage, "Folder", "Events")
	local switch = getOrCreate(events, "Folder", "Switch")
	local s = Layout.Switch

	makePart(
		switch,
		"SwitchBase",
		Vector3.new(2.6, 1.6, 2.6),
		W(CFrame.new(s.Lever + Vector3.new(0, 0.8, 0))),
		COLORS.DarkMetal,
		Enum.Material.CorrodedMetal
	)
	local lever = makePart(
		switch,
		"SwitchLever",
		Vector3.new(0.55, 4.2, 0.55),
		W(CFrame.new(s.Lever + Vector3.new(0, 3.1, 0)) * CFrame.Angles(0, 0, math.rad(25))),
		COLORS.Red,
		Enum.Material.Metal
	)
	local knob = makePart(
		switch,
		"SwitchKnob",
		Vector3.new(1.3, 1.3, 1.3),
		W(CFrame.new(s.Lever + Vector3.new(-0.9, 5.0, 0))),
		COLORS.HazardYellow,
		Enum.Material.Neon,
		{ Shape = Enum.PartType.Ball, CanCollide = false }
	)
	makeLight(knob, COLORS.LampWarm, 12, 1.1)
	makePrompt(
		lever,
		"Перевести стрелку (МОСТ / ДАЧИ)",
		"Стрелка",
		0
	)
	if
		attachProp(
			switch,
			"SwitchMesh",
			W(CFrame.new(s.Lever + Vector3.new(0, 2.2, 0))),
			4.6,
			"Switch_Mesh",
			W(CFrame.new(s.Lever + Vector3.new(0, 2.3, 0)))
		) ~= nil
	then
		lever.Transparency = 1
		if kitTemplate("SwitchMesh") then
			knob.Transparency = 1
			knob.CFrame = W(CFrame.new(s.Lever + Vector3.new(0, 4.9, -2.5)))
			local base = switch:FindFirstChild("SwitchBase")
			if base and base:IsA("BasePart") then
				base.Transparency = 1
			end
		end
	end
	makeSign(switch, "SignShort", s.SignShort, "МОСТ\nКОРОТКО · ЗАСАДА")
	makeSign(
		switch,
		"SignLong",
		s.SignLong,
		"ДАЧИ\nДЛИННЕЕ · ПРЕДОХРАНИТЕЛИ"
	)

	-- Стальной ферменный мост над оврагом
	local bridge = getOrCreate(greybox, "Folder", "Bridge")
	local a: Vector3? = nil
	local b: Vector3? = nil
	for _, wp in ipairs(Layout.Track.Short) do
		if wp.Name == "S_01" then
			a = wp.Pos
		elseif wp.Name == "S_02" then
			b = wp.Pos
		end
	end
	if a ~= nil and b ~= nil then
		local len = (b - a).Magnitude
		local mid = (a + b) / 2
		local cf = CFrame.lookAt(mid, b)
		makePart(
			bridge,
			"Deck",
			Vector3.new(13, 1.2, len + 10),
			W(cf * CFrame.new(0, -0.6, 0)),
			COLORS.DarkMetal,
			Enum.Material.DiamondPlate
		)
		-- Боковые фермы: нижний и верхний пояс + вертикальные стойки + порталы
		for sIdx, sideX in ipairs({ -6.2, 6.2 }) do
			makePart(
				bridge,
				"TopChord_" .. sIdx,
				Vector3.new(0.9, 0.9, len + 10),
				W(cf * CFrame.new(sideX, 11.5, 0)),
				COLORS.Rust,
				Enum.Material.CorrodedMetal,
				{ CanCollide = false }
			)
			makePart(
				bridge,
				"MidRail_" .. sIdx,
				Vector3.new(0.7, 1.8, len + 10),
				W(cf * CFrame.new(sideX, 1.6, 0)),
				COLORS.Rust,
				Enum.Material.CorrodedMetal
			)
			for pIdx = 0, 4 do
				local zOff = -len * 0.5 + (pIdx / 4) * len
				makePart(
					bridge,
					"Stanchion_" .. sIdx .. "_" .. pIdx,
					Vector3.new(0.85, 12.2, 0.85),
					W(cf * CFrame.new(sideX, 5.8, zOff)),
					COLORS.Rust,
					Enum.Material.CorrodedMetal,
					{ CanCollide = false }
				)
				if sIdx == 1 then
					-- Верхняя перекладина портала + сигнальный фонарь
					makePart(
						bridge,
						"PortalBeam_" .. pIdx,
						Vector3.new(13.2, 0.85, 0.85),
						W(cf * CFrame.new(0, 11.8, zOff)),
						COLORS.Rust,
						Enum.Material.CorrodedMetal,
						{ CanCollide = false }
					)
					if pIdx == 0 or pIdx == 2 or pIdx == 4 then
						local bLamp = makePart(
							bridge,
							"BridgeLamp_" .. pIdx,
							Vector3.new(1.2, 1.2, 1.2),
							W(cf * CFrame.new(0, 10.9, zOff)),
							COLORS.Red,
							Enum.Material.Neon,
							{ Shape = Enum.PartType.Ball, CanCollide = false }
						)
						makeLight(bLamp, COLORS.Red, 28, 1.8)
					end
				end
			end
		end

		local depth = -Layout.Ravine.FloorY
		for _, pSpec in ipairs({
			{ Name = "Pillar_FL", X = -5.4, Z = -len * 0.25 },
			{ Name = "Pillar_FR", X = 5.4, Z = -len * 0.25 },
			{ Name = "Pillar_BL", X = -5.4, Z = len * 0.25 },
			{ Name = "Pillar_BR", X = 5.4, Z = len * 0.25 },
		}) do
			makePart(
				bridge,
				pSpec.Name,
				Vector3.new(2.4, depth, 2.4),
				W(cf * CFrame.new(pSpec.X, -depth * 0.5 - 1, pSpec.Z)),
				COLORS.ConcreteDark,
				Enum.Material.Concrete
			)
		end
	end
end

local function buildRubble(stage: Instance)
	local events = getOrCreate(stage, "Folder", "Events")
	local rubble = getOrCreate(events, "Folder", "Rubble")
	for index, piece in ipairs(Layout.Rubble) do
		local p: Part
		if piece.Kind == "Log" then
			p = makePart(
				rubble,
				piece.Name,
				Vector3.new(17, 3.4, 3.4),
				W(
					CFrame.new(piece.Pos + Vector3.new(0, 1.7, 0))
						* CFrame.Angles(0, math.rad(14), 0)
				),
				COLORS.WoodDark,
				Enum.Material.Wood,
				{ Shape = Enum.PartType.Cylinder }
			)
			-- Аварийный маячок на бревне, чтобы завал был виден издалека
			local flare = makePart(
				rubble,
				"RubbleFlare",
				Vector3.new(1.0, 1.0, 1.0),
				W(CFrame.new(piece.Pos + Vector3.new(0, 3.6, -1.2))),
				COLORS.Red,
				Enum.Material.Neon,
				{ Shape = Enum.PartType.Ball, CanCollide = false }
			)
			makeLight(flare, COLORS.Red, 24, 1.9)
		else
			p = makePart(
				rubble,
				piece.Name,
				Vector3.new(4.4, 4.0, 4.4),
				W(
					CFrame.new(piece.Pos + Vector3.new(0, 2.0, 0))
						* CFrame.Angles(0, math.rad(index * 23), 0)
				),
				COLORS.Rust,
				Enum.Material.WoodPlanks
			)
		end
		p:SetAttribute("RubbleKind", piece.Kind)
		makePrompt(p, "Разобрать завал", "Завал на путях", 2.5)
	end

	local stowawayName = Layout.Stops.Stowaway
	for _, wp in ipairs(Layout.Track.Final) do
		if wp.Name == stowawayName then
			makeMarker(
				events,
				"StowawayTrigger",
				W(CFrame.new(wp.Pos + Vector3.new(0, 4, 0))),
				Vector3.new(14, 8, 2)
			)
		end
	end
end

local function buildFuseBooths(stage: Instance)
	local booths = getOrCreate(stage, "Folder", "FuseBooths")
	for _, booth in ipairs(Layout.FuseBooths) do
		local model = getOrCreate(booths, "Model", booth.Name) :: Model
		local hut = makePart(
			model,
			"Hut",
			Vector3.new(6.4, 7.2, 6.4),
			W(CFrame.new(booth.Pos + Vector3.new(0, 3.6, 0))),
			COLORS.Booth,
			Enum.Material.Metal
		)
		-- Красная полоса и цоколь советской стрелочной будки
		makePart(
			model,
			"Stripe",
			Vector3.new(6.55, 1.1, 6.55),
			W(CFrame.new(booth.Pos + Vector3.new(0, 1.4, 0))),
			COLORS.BoothStripe,
			Enum.Material.Metal,
			{ CanCollide = false }
		)
		makePart(
			model,
			"Roof",
			Vector3.new(7.6, 0.8, 7.6),
			W(CFrame.new(booth.Pos + Vector3.new(0, 7.6, 0))),
			COLORS.DarkMetal,
			Enum.Material.CorrodedMetal
		)
		makePart(
			model,
			"RoofSnow",
			Vector3.new(7.4, 0.55, 7.4),
			W(CFrame.new(booth.Pos + Vector3.new(0, 8.2, 0))),
			COLORS.SnowBright,
			Enum.Material.Snow,
			{ CanCollide = false }
		)
		-- Сигнальный маяк на крыше будки (виден издали сквозь метель)
		local beacon = makePart(
			model,
			"RoofBeacon",
			Vector3.new(1.2, 1.2, 1.2),
			W(CFrame.new(booth.Pos + Vector3.new(0, 9.0, 0))),
			COLORS.Coil,
			Enum.Material.Neon,
			{ Shape = Enum.PartType.Ball, CanCollide = false }
		)
		makeLight(beacon, COLORS.Coil, 13, 0.6)

		-- Стеклянное окошко сбоку (мягкий тёплый тон без ослепляющего неона)
		makePart(
			model,
			"Window",
			Vector3.new(0.25, 2.2, 2.8),
			W(CFrame.new(booth.Pos + Vector3.new(-3.25, 4.6, 0))),
			Color3.fromRGB(224, 176, 102),
			Enum.Material.Glass,
			{ CanCollide = false }
		)
		local dispenser = makePart(
			model,
			"Dispenser",
			Vector3.new(2.2, 2.2, 0.8),
			W(CFrame.new(booth.Pos + Vector3.new(0, 3.8, -3.4))),
			COLORS.Coil,
			Enum.Material.Neon,
			{ CanCollide = false }
		)
		makeLight(dispenser, COLORS.Coil, 9, 0.55)
		makePrompt(
			dispenser,
			"Взять предохранитель",
			"Будка предохранителей",
			0.5
		)
		attachProp(
			model,
			"BreakerBoxMesh",
			dispenser.CFrame * CFrame.new(0, 0, -0.2),
			2.6,
			"Breaker_Mesh",
			dispenser.CFrame * CFrame.new(0, 0, -0.46)
		)
		if kitTemplate("BreakerBoxMesh") then
			-- Keep the live stock indicator and prompt just above the cabinet.
			dispenser.Size = Vector3.new(1.45, 0.25, 0.38)
			dispenser.CFrame *= CFrame.new(0, 1.55, -0.24)
		end
		if model.PrimaryPart == nil then
			model.PrimaryPart = hut
		end
	end
end

local function buildTower(stage: Instance, greybox: Instance)
	local T = Layout.Tower
	local c = T.Center
	local tower = getOrCreate(stage, "Folder", "Tower")
	local lattice = getOrCreate(greybox, "Folder", "TowerLattice")
	local height = 120

	local corners = {
		Vector3.new(8.5, 0, 8.5),
		Vector3.new(-8.5, 0, 8.5),
		Vector3.new(-8.5, 0, -8.5),
		Vector3.new(8.5, 0, -8.5),
	}

	-- Секции красно-белой решётчатой телевышки с кольцами и раскосами
	local levels = { 0, 24, 48, 72, 96, height }
	local function ringCorner(corner: Vector3, y: number): Vector3
		local t = y / height
		local shrink = 1 - t * 0.82
		return c + Vector3.new(corner.X * shrink, y, corner.Z * shrink)
	end

	for seg = 1, #levels - 1 do
		local y0 = levels[seg]
		local y1 = levels[seg + 1]
		local col = if seg % 2 == 1 then COLORS.Red else COLORS.WhiteTower
		for i = 1, 4 do
			local nextI = (i % 4) + 1
			local a0 = ringCorner(corners[i], y0)
			local a1 = ringCorner(corners[i], y1)
			local b1 = ringCorner(corners[nextI], y1)

			makeBeamPart(
				lattice,
				"Leg_" .. seg .. "_" .. i,
				a0,
				a1,
				1.15,
				col,
				Enum.Material.Metal,
				false
			)
			makeBeamPart(
				lattice,
				"Ring_" .. seg .. "_" .. i,
				a1,
				b1,
				0.7,
				col,
				Enum.Material.Metal,
				false
			)
			makeBeamPart(
				lattice,
				"Brace_" .. seg .. "_" .. i,
				a0,
				b1,
				0.48,
				col,
				Enum.Material.Metal,
				false
			)
		end
	end

	-- Шпиль и авиационные огни
	makeBeamPart(
		lattice,
		"Spire",
		c + Vector3.new(0, height, 0),
		c + Vector3.new(0, height + 22, 0),
		0.65,
		COLORS.WhiteTower,
		Enum.Material.Metal,
		false
	)
	for _, h in ipairs({ 48, 96, height + 22 }) do
		local lamp = makePart(
			lattice,
			"AviationLamp_" .. h,
			Vector3.new(2.2, 2.2, 2.2),
			W(CFrame.new(c + Vector3.new(0, h, 0))),
			COLORS.Red,
			Enum.Material.Neon,
			{ Shape = Enum.PartType.Ball, CanCollide = false }
		)
		makeLight(lamp, COLORS.Red, 36, 2.4)
	end

	-- Аппаратная будка у подножия вышки
	makeBox(
		lattice,
		"BaseHut",
		c.X - 7.5,
		c.X + 7.5,
		c.Y,
		c.Y + 8.5,
		c.Z - 7.5,
		c.Z + 7.5,
		COLORS.Concrete,
		Enum.Material.Concrete
	)
	makeBox(
		lattice,
		"BaseHutRoof",
		c.X - 8.2,
		c.X + 8.2,
		c.Y + 8.5,
		c.Y + 9.4,
		c.Z - 8.2,
		c.Z + 8.2,
		COLORS.SnowBright,
		Enum.Material.Snow,
		{ CanCollide = false }
	)
	local towerSign = makePart(
		lattice,
		"TowerSign",
		Vector3.new(13, 2.6, 0.5),
		W(CFrame.new(c + Vector3.new(0, 6.8, -7.8))),
		COLORS.DarkMetal,
		Enum.Material.Metal
	)
	addSurfaceSign(
		towerSign,
		"РАДИОВЫШКА №66 · ПЕРЕДАТЧИК",
		Color3.fromRGB(32, 38, 48),
		Color3.fromRGB(165, 245, 255)
	)
	local hutWin = makePart(
		lattice,
		"BaseHutWindow",
		Vector3.new(5.5, 2.6, 0.3),
		W(CFrame.new(c + Vector3.new(0, 3.6, -7.65))),
		COLORS.Window,
		Enum.Material.Neon,
		{ CanCollide = false }
	)
	makeLight(hutWin, COLORS.Window, 30, 1.5)

	-- 4 мачты прожекторов по периметру плато для читаемой картинки на телефонах
	for i, flPos in ipairs({
		Vector3.new(-42, 18, 932),
		Vector3.new(42, 18, 932),
		Vector3.new(-38, 18, 998),
		Vector3.new(38, 18, 998),
	}) do
		local dirX = if flPos.X < 0 then 1 else -1
		makeStreetLamp(lattice, "PlateauFlood_" .. i, flPos, dirX, 42)
	end

	-- Ядро вышки + вертикальный луч сигнала в небо (разгорается в финале)
	if tower:FindFirstChild("TowerBeaconCore") == nil then
		local core = makePart(
			tower,
			"TowerBeaconCore",
			Vector3.new(4.6, 4.6, 4.6),
			W(CFrame.new(c + Vector3.new(0, 12.2, 0))),
			COLORS.Coil,
			Enum.Material.Neon,
			{ Shape = Enum.PartType.Ball, CanCollide = false }
		)
		makeLight(core, COLORS.Coil, 52, 2.8)

		local a0 = Instance.new("Attachment")
		a0.Name = "SkyAtt0"
		a0.Position = Vector3.zero
		a0.Parent = core

		local a1 = Instance.new("Attachment")
		a1.Name = "SkyAtt1"
		a1.Position = Vector3.new(0, 180, 0)
		a1.Parent = core

		local skyBeam = Instance.new("Beam")
		skyBeam.Name = "SkySignalBeam"
		skyBeam.Attachment0 = a0
		skyBeam.Attachment1 = a1
		skyBeam.Color = ColorSequence.new(COLORS.CoilBright, COLORS.Coil)
		skyBeam.LightEmission = 1
		skyBeam.Width0 = 2.0
		skyBeam.Width1 = 4.5
		skyBeam.FaceCamera = true
		skyBeam.Enabled = false
		skyBeam.Parent = core

		core:SetAttribute("CreatedByGreybox", true)
	end

	for _, wp in ipairs(Layout.Track.Final) do
		if wp.Name == Layout.Stops.Dock then
			makeMarker(
				tower,
				"TowerDock",
				W(CFrame.new(wp.Pos + Vector3.new(0, 2, 0))),
				Vector3.new(8, 4, 12)
			)
		end
	end

	-- 3 цветные антенные станции на плато
	local antennas = getOrCreate(tower, "Folder", "Antennas")
	for _, a in ipairs(Layout.Antennas) do
		local model = getOrCreate(antennas, "Model", a.Name) :: Model
		makePart(
			model,
			"BasePad",
			Vector3.new(6.4, 0.8, 6.4),
			W(CFrame.new(a.Pos + Vector3.new(0, 0.4, 0))),
			COLORS.ConcreteDark,
			Enum.Material.Concrete
		)
		local mast = makePart(
			model,
			"Mast",
			Vector3.new(1.35, 24, 1.35),
			W(CFrame.new(a.Pos + Vector3.new(0, 12, 0))),
			COLORS.DarkMetal,
			Enum.Material.Metal
		)
		makePart(
			model,
			"StatusStrip",
			Vector3.new(0.45, 16, 0.45),
			W(CFrame.new(a.Pos + Vector3.new(0, 12, -0.75))),
			a.Color,
			Enum.Material.Neon,
			{ CanCollide = false }
		)
		makePart(
			model,
			"Dish",
			Vector3.new(0.7, 7.8, 7.8),
			W(
				CFrame.lookAt(a.Pos + Vector3.new(0, 21.5, 0), c + Vector3.new(0, 62, 0))
					* CFrame.Angles(0, math.rad(90), 0)
			),
			Color3.fromRGB(210, 218, 228),
			Enum.Material.Metal,
			{ Shape = Enum.PartType.Cylinder }
		)
		local lamp = makePart(
			model,
			"Lamp",
			Vector3.new(2.2, 2.2, 2.2),
			W(CFrame.new(a.Pos + Vector3.new(0, 25.2, 0))),
			a.Color,
			Enum.Material.Neon,
			{ Shape = Enum.PartType.Ball, CanCollide = false }
		)
		makeLight(lamp, a.Color, 16, 0.9)

		local toCenter = Vector3.new(c.X - a.Pos.X, 0, c.Z - a.Pos.Z)
		if toCenter.Magnitude > 0.01 then
			toCenter = toCenter.Unit
		end
		local panelPos = a.Pos + toCenter * 3.2 + Vector3.new(0, 2.5, 0)
		local panel = makePart(
			model,
			"Panel",
			Vector3.new(3.6, 4.4, 1.2),
			W(CFrame.lookAt(panelPos, panelPos + toCenter)),
			COLORS.DarkMetal,
			Enum.Material.Metal
		)
		addSurfaceSign(
			panel,
			string.upper(a.Title) .. "\nЧАСТОТА",
			Color3.fromRGB(26, 30, 38),
			a.Color
		)
		makePart(
			model,
			"Knob",
			Vector3.new(0.65, 1.3, 1.3),
			panel.CFrame * CFrame.new(0, 0.5, -0.75),
			a.Color,
			Enum.Material.Neon,
			{ Shape = Enum.PartType.Cylinder, CanCollide = false }
		)
		makePrompt(panel, "Настроить частоту", a.Title .. " антенна", 0)
		attachProp(
			model,
			"AntennaDishMesh",
			W(CFrame.lookAt(a.Pos + Vector3.new(0, 21.5, 0), c + Vector3.new(0, 62, 0))),
			9.0,
			"Dish_Mesh",
			W(CFrame.lookAt(a.Pos, a.Pos + toCenter) * CFrame.new(0, 22.5, -1.5))
		)
		attachProp(
			model,
			"RadioConsoleMesh",
			panel.CFrame * CFrame.new(0, -0.4, 0),
			4.6,
			"Console_Mesh",
			panel.CFrame * CFrame.new(0, 0.415, 0)
		)
		if kitTemplate("AntennaDishMesh") then
			local dish = model:FindFirstChild("Dish")
			if dish and dish:IsA("BasePart") then
				dish:Destroy()
			end
			mast.Size = Vector3.new(1.35, 18, 1.35)
			mast.CFrame = W(CFrame.new(a.Pos + Vector3.new(0, 9, 0)))
			-- The status lamp sits on the mast, below the dish mounting plate.
			lamp.CFrame = W(CFrame.new(a.Pos + Vector3.new(0, 17, 0) + toCenter * 1.05))
			lamp.Size = Vector3.one
			local strip = model:FindFirstChild("StatusStrip")
			if strip and strip:IsA("BasePart") then
				strip.Size = Vector3.new(0.45, 14, 0.45)
				strip.CFrame = W(CFrame.new(a.Pos + Vector3.new(0, 11, 0) + toCenter * 0.75))
			end
		end
		if kitTemplate("RadioConsoleMesh") then
			panel.Transparency = 1
			local taskLamp = makePart(
				model,
				"DialLight",
				Vector3.one * 0.2,
				panel.CFrame * CFrame.new(0, 3.4, -3.2),
				COLORS.LampWarm,
				Enum.Material.SmoothPlastic,
				{ CanCollide = false, Transparency = 1 }
			)
			makeLight(taskLamp, COLORS.LampWarm, 9, 1.1)
			makePart(
				model,
				"ConsoleFooting",
				Vector3.new(4.8, 0.8, 3.2),
				panel.CFrame * CFrame.new(0, -2.1, 0),
				COLORS.ConcreteDark,
				Enum.Material.Concrete,
				{ CanCollide = false }
			)
			local knob = model:FindFirstChild("Knob")
			if knob then
				knob:Destroy()
			end
			for _, sign in panel:GetChildren() do
				if sign:IsA("SurfaceGui") then
					sign.Enabled = false
				end
			end
		end

		model:SetAttribute("AntennaColor", a.Color)
		model:SetAttribute("AntennaTitle", a.Title)
		if model.PrimaryPart == nil then
			model.PrimaryPart = mast
		end
	end
end

local function buildZonesAndSpawns(stage: Instance)
	local zones = getOrCreate(stage, "Folder", "Zones")
	for _, z in ipairs(Layout.Zones) do
		local part = makeMarker(zones, "Zone_" .. z.Id, W(CFrame.new(z.Center)), z.Size)
		part:SetAttribute("ZoneId", z.Id)
	end

	local spawns = getOrCreate(stage, "Folder", "SpawnPoints")
	for _, sp in ipairs(Layout.SpawnPoints) do
		local part = makeMarker(
			spawns,
			sp.Name,
			W(CFrame.new(sp.Pos + Vector3.new(0, 0.1, 0))),
			Vector3.new(2, 0.2, 2)
		)
		part:SetAttribute("ZoneId", sp.Zone)
		part:SetAttribute("Kind", sp.Kind)
	end
end

local function buildSupplyTerminals(stage: Model)
	local origin = stage:FindFirstChild("Origin") :: BasePart
	local folder = getOrCreate(stage, "Folder", "SupplyTerminals")
	local map = Workspace:FindFirstChild("Map")
	local arena = map and map:FindFirstChild("RadioTowerArena")
	local templates = arena and arena:FindFirstChild("SupplyTerminals")
	for i, pos in ipairs({ Vector3.new(-10, 2.6, 175), Vector3.new(12, 20.6, 914) }) do
		local name = "SupplyTerminal_" .. i
		local template = templates and templates:FindFirstChild(name)
		local cf = origin.CFrame * CFrame.new(pos)
		local terminal = folder:FindFirstChild(name)
		if not terminal and template and template:IsA("BasePart") then
			local clone = template:Clone()
			for _, child in ipairs(clone:GetDescendants()) do
				if child:IsA("BasePart") then
					child.CFrame = cf * template.CFrame:ToObjectSpace(child.CFrame)
					child.Anchored = true
					child.CanCollide = false
				end
			end
			clone.CFrame = cf
			clone.Anchored = true
			clone.Parent = folder
			terminal = clone
		end
		if not terminal then
			terminal = makePart(
				folder,
				name,
				Vector3.new(3.6, 5.2, 2.6),
				cf,
				Color3.fromRGB(42, 77, 82),
				Enum.Material.Metal
			)
		end
		local prompt = makePrompt(terminal, "Снабжение", "Магазин", 0)
		prompt.MaxActivationDistance = 9
	end
end

-- Детализированная советская дрезина с катушкой Теслы, дугами молний, 3 лампами предохранителей и искрящими проводами
local function buildRailCart(stage: Instance)
	local existing = stage:FindFirstChild("RailCart")
	if existing ~= nil then
		existing:Destroy()
	end

	local cart = Instance.new("Model")
	cart.Name = "RailCart"

	-- Платформа: локальный -Z = вперёд (в мире это +Z Origin, поэтому разворачиваем на 180° вокруг Y)
	local cartCF = W(CFrame.new(0, Layout.DeckHeight, 0) * CFrame.Angles(0, math.rad(180), 0))

	local deck = Instance.new("Part")
	deck.Name = "Deck"
	deck.Anchored = true
	deck.Size = Vector3.new(7.4, 0.9, 13.6)
	deck.CFrame = cartCF
	deck.Color = COLORS.Wood
	deck.Material = Enum.Material.WoodPlanks
	deck.CastShadow = false
	deck.Parent = cart
	cart.PrimaryPart = deck

	local cartVisual = attachProp(
		cart,
		"RailCartMesh",
		cartCF * CFrame.new(0, 2.2, 0),
		14.5,
		nil,
		cartCF * CFrame.new(0, -0.1375, 0)
	)
	if cartVisual ~= nil then
		deck.Transparency = 1
	end

	-- Стальная рама-отбойник по периметру дрезины
	for idx, frameSpec in ipairs({
		{ S = Vector3.new(7.8, 0.65, 0.6), CF = CFrame.new(0, 0.05, -6.9) },
		{ S = Vector3.new(7.8, 0.65, 0.6), CF = CFrame.new(0, 0.05, 6.9) },
		{ S = Vector3.new(0.5, 0.65, 13.8), CF = CFrame.new(-3.8, 0.05, 0) },
		{ S = Vector3.new(0.5, 0.65, 13.8), CF = CFrame.new(3.8, 0.05, 0) },
	}) do
		local beam = Instance.new("Part")
		beam.Name = "FrameBeam_" .. idx
		if kitTemplate("RailCartMesh") then
			beam.Transparency = 1
		end
		beam.Anchored = true
		beam.CanCollide = false
		beam.CastShadow = false
		beam.Size = frameSpec.S
		beam.CFrame = cartCF * frameSpec.CF
		beam.Color = COLORS.DarkMetal
		beam.Material = Enum.Material.Metal
		beam.Parent = cart
	end

	-- Красные габаритные огни сзади
	for idx, tx in ipairs({ -2.8, 2.8 }) do
		local tail = Instance.new("Part")
		tail.Name = "TailLamp_" .. idx
		tail.Anchored = true
		tail.CanCollide = false
		tail.CastShadow = false
		tail.Shape = Enum.PartType.Ball
		tail.Size = Vector3.new(0.75, 0.75, 0.75)
		tail.CFrame = cartCF * CFrame.new(tx, 0.5, 7.1)
		tail.Color = COLORS.Red
		tail.Material = Enum.Material.Neon
		tail.Parent = cart
	end

	-- 4 железных колеса с ободом (крутятся при езде)
	for _, offset in ipairs({
		Vector3.new(-2.4, -0.55, -4.4),
		Vector3.new(2.4, -0.55, -4.4),
		Vector3.new(-2.4, -0.55, 4.4),
		Vector3.new(2.4, -0.55, 4.4),
	}) do
		local w = Instance.new("Part")
		w.Name = "Wheel"
		w.Shape = Enum.PartType.Cylinder
		w.Anchored = true
		w.CanCollide = false
		w.CastShadow = false
		w.Size = Vector3.new(0.65, 1.65, 1.65)
		w.CFrame = cartCF * CFrame.new(offset)
		w.Color = COLORS.DarkMetal
		w.Material = Enum.Material.Metal
		w.Parent = cart
	end

	-- Катушка Теслы по центру дрезины с медной обмоткой и дугами молний
	local coilBase = Instance.new("Part")
	coilBase.Name = "CoilBase"
	coilBase.Anchored = true
	coilBase.CastShadow = false
	coilBase.Size = Vector3.new(3.4, 2.2, 3.4)
	coilBase.CFrame = cartCF * CFrame.new(0, 1.55, 0)
	coilBase.Color = COLORS.DarkMetal
	coilBase.Material = Enum.Material.DiamondPlate
	coilBase.Parent = cart

	local coilMast = Instance.new("Part")
	coilMast.Name = "CoilMast"
	coilMast.Shape = Enum.PartType.Cylinder
	coilMast.Anchored = true
	coilMast.CastShadow = false
	coilMast.Size = Vector3.new(4.2, 1.65, 1.65)
	coilMast.CFrame = cartCF * CFrame.new(0, 4.4, 0) * CFrame.Angles(0, 0, math.rad(90))
	coilMast.Color = COLORS.Copper
	coilMast.Material = Enum.Material.Metal
	coilMast.Parent = cart

	for rIdx, ry in ipairs({ 3.2, 4.2, 5.2 }) do
		local ring = Instance.new("Part")
		ring.Name = "CoilRing_" .. rIdx
		ring.Shape = Enum.PartType.Cylinder
		ring.Anchored = true
		ring.CanCollide = false
		ring.CastShadow = false
		ring.Size = Vector3.new(0.35, 2.4, 2.4)
		ring.CFrame = cartCF * CFrame.new(0, ry, 0) * CFrame.Angles(0, 0, math.rad(90))
		ring.Color = COLORS.DarkMetal
		ring.Material = Enum.Material.Metal
		ring.Parent = cart
	end

	local emitter = Instance.new("Part")
	emitter.Name = "EmpEmitter"
	emitter.Shape = Enum.PartType.Ball
	emitter.Anchored = true
	emitter.CanCollide = false
	emitter.CastShadow = false
	emitter.Size = Vector3.new(2.3, 2.3, 2.3)
	emitter.CFrame = cartCF * CFrame.new(0, 6.7, 0)
	emitter.Color = COLORS.Coil
	emitter.Material = Enum.Material.Neon
	emitter.Parent = cart
	makeLight(emitter, COLORS.Coil, 14, 0.85)

	-- 3 анимированные дуги молний катушки Тесла (управляются клиентом)
	local centerAtt = Instance.new("Attachment")
	centerAtt.Name = "TeslaCenterAtt"
	centerAtt.Position = Vector3.zero
	centerAtt.Parent = emitter

	for idx = 1, 3 do
		local ringAtt = Instance.new("Attachment")
		ringAtt.Name = "TeslaRingAtt_" .. idx
		ringAtt.Position = Vector3.new(1.3, -2.0, 0)
		ringAtt.Parent = emitter

		local arc = Instance.new("Beam")
		arc.Name = "TeslaArc_" .. idx
		arc.Attachment0 = centerAtt
		arc.Attachment1 = ringAtt
		arc.Color = ColorSequence.new(COLORS.CoilBright, COLORS.Coil)
		arc.LightEmission = 1
		arc.Width0 = 0.24
		arc.Width1 = 0.12
		arc.Segments = 8
		arc.FaceCamera = true
		arc.Parent = emitter
	end

	-- Два рычага качалки (передний и задний, качаются при езде)
	for _, spec in ipairs({
		{
			Name = "PumpHandle_Front",
			Pos = Vector3.new(0, 2.5, -4.6),
			Title = "Передний рычаг",
		},
		{
			Name = "PumpHandle_Back",
			Pos = Vector3.new(0, 2.5, 4.6),
			Title = "Задний рычаг",
		},
	}) do
		local post = Instance.new("Part")
		post.Name = spec.Name .. "_Post"
		post.Anchored = true
		post.CanCollide = false
		post.CastShadow = false
		post.Size = Vector3.new(0.5, 2.5, 0.5)
		post.CFrame = cartCF * CFrame.new(spec.Pos.X, 1.55, spec.Pos.Z)
		post.Color = COLORS.DarkMetal
		post.Material = Enum.Material.Metal
		post.Parent = cart

		local bar = Instance.new("Part")
		bar.Name = spec.Name
		bar.Anchored = true
		bar.CanCollide = false
		bar.CastShadow = false
		bar.Size = Vector3.new(4.6, 0.42, 0.42)
		bar.CFrame = cartCF * CFrame.new(spec.Pos)
		bar.Color = COLORS.HazardYellow
		bar.Material = Enum.Material.Metal
		bar.Parent = cart
		makePrompt(bar, "Встать на рычаг", spec.Title, 0)
		if
			attachProp(
				cart,
				"PumpLeverMesh",
				bar.CFrame,
				4.8,
				spec.Name .. "_Mesh",
				bar.CFrame * CFrame.new(0, -0.883, 0)
			) ~= nil
		then
			bar.Transparency = 1
			if kitTemplate("PumpLeverMesh") then
				post.Transparency = 1
			end
		end
	end

	-- Блок предохранителей с 3 светящимися колбами (FuseBulb_1..3)
	local fuseBox = Instance.new("Part")
	fuseBox.Name = "FuseSocket"
	fuseBox.Anchored = true
	fuseBox.CanCollide = false
	fuseBox.CastShadow = false
	fuseBox.Size = Vector3.new(1.3, 1.8, 2.2)
	fuseBox.CFrame = cartCF * CFrame.new(-3.2, 1.35, -1.8)
	fuseBox.Color = COLORS.Booth
	fuseBox.Material = Enum.Material.Metal
	fuseBox.Parent = cart
	makePrompt(
		fuseBox,
		"Предохранители",
		"Слот предохранителей",
		0.5
	)

	for i = 1, 3 do
		local bulb = Instance.new("Part")
		bulb.Name = "FuseBulb_" .. i
		bulb.Shape = Enum.PartType.Cylinder
		bulb.Anchored = true
		bulb.CanCollide = false
		bulb.CastShadow = false
		bulb.Size = Vector3.new(0.85, 0.35, 0.35)
		bulb.CFrame = cartCF
			* CFrame.new(-3.2, 2.55, -2.4 + (i - 1) * 0.6)
			* CFrame.Angles(0, 0, math.rad(90))
		bulb.Color = if i <= 2 then COLORS.Coil else Color3.fromRGB(52, 56, 64)
		bulb.Material = if i <= 2 then Enum.Material.Neon else Enum.Material.SmoothPlastic
		bulb.Parent = cart
	end

	-- Кнопка ЭМП (справа спереди)
	local empBtn = Instance.new("Part")
	empBtn.Name = "EmpButton"
	empBtn.Anchored = true
	empBtn.CanCollide = false
	empBtn.CastShadow = false
	empBtn.Size = Vector3.new(1.3, 1.5, 1.5)
	empBtn.CFrame = cartCF * CFrame.new(3.2, 1.3, -1.8)
	empBtn.Color = COLORS.Coil
	empBtn.Material = Enum.Material.Neon
	empBtn.Parent = cart
	makePrompt(empBtn, "ЭМП-РАЗРЯД", "Катушка Теслы", 0)

	-- Две точки провода с эмиттером искр при повреждении
	for _, spec in ipairs({
		{ Name = "WireSocket_L", X = -3.45 },
		{ Name = "WireSocket_R", X = 3.45 },
	}) do
		local wire = Instance.new("Part")
		wire.Name = spec.Name
		wire.Anchored = true
		wire.CanCollide = false
		wire.CastShadow = false
		wire.Size = Vector3.new(0.9, 1.2, 1.8)
		wire.CFrame = cartCF * CFrame.new(spec.X, 1.0, 2.2)
		wire.Color = Color3.fromRGB(90, 220, 130)
		wire.Material = Enum.Material.Neon
		wire.Parent = cart

		local sparks = Instance.new("ParticleEmitter")
		sparks.Name = "CutSparks"
		sparks.Color = ColorSequence.new(Color3.fromRGB(255, 220, 90), Color3.fromRGB(255, 80, 40))
		sparks.LightEmission = 1
		sparks.Size = NumberSequence.new(0.32, 0.05)
		sparks.Lifetime = NumberRange.new(0.25, 0.55)
		sparks.Speed = NumberRange.new(8, 16)
		sparks.SpreadAngle = Vector2.new(90, 90)
		sparks.Rate = 28
		sparks.Enabled = false
		sparks.Parent = wire

		makePrompt(wire, "Починить провод", "Силовой провод", 2.0)
	end

	-- Прожектор спереди дрезины + объёмный конус света
	local lamp = Instance.new("Part")
	lamp.Name = "HeadLamp"
	lamp.Anchored = true
	lamp.CanCollide = false
	lamp.CastShadow = false
	lamp.Size = Vector3.new(1.6, 1.2, 0.8)
	lamp.CFrame = cartCF * CFrame.new(0, 1.5, -6.9)
	lamp.Color = Color3.fromRGB(255, 244, 200)
	lamp.Material = Enum.Material.Neon
	lamp.Parent = cart

	local spot = Instance.new("SpotLight")
	spot.Name = "Beam"
	spot.Face = Enum.NormalId.Front
	spot.Angle = 58
	spot.Range = 58
	spot.Brightness = 1.25
	spot.Color = Color3.fromRGB(255, 238, 190)
	spot.Shadows = false
	spot.Parent = lamp

	local lAtt0 = Instance.new("Attachment")
	lAtt0.Position = Vector3.new(0, 0, -0.5)
	lAtt0.Parent = lamp
	local lAtt1 = Instance.new("Attachment")
	lAtt1.Position = Vector3.new(0, -0.6, -24)
	lAtt1.Parent = lamp

	local coneBeam = Instance.new("Beam")
	coneBeam.Name = "HeadLampCone"
	coneBeam.Attachment0 = lAtt0
	coneBeam.Attachment1 = lAtt1
	coneBeam.Color = ColorSequence.new(Color3.fromRGB(255, 238, 195))
	coneBeam.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.72),
		NumberSequenceKeypoint.new(1, 1),
	})
	coneBeam.LightEmission = 0.8
	coneBeam.Width0 = 1.4
	coneBeam.Width1 = 14
	coneBeam.FaceCamera = true
	coneBeam.Parent = lamp

	-- Место безбилетника на корме
	local stowSeat = Instance.new("Part")
	stowSeat.Name = "StowawaySeat"
	stowSeat.Anchored = true
	stowSeat.CanCollide = false
	stowSeat.CastShadow = false
	stowSeat.Transparency = 1
	stowSeat.Size = Vector3.new(2, 2, 2)
	stowSeat.CFrame = cartCF * CFrame.new(0, 3.6, 2.8)
	stowSeat.Parent = cart

	-- Attachment-точки на PrimaryPart по Layout.CartPoints
	for _, point in ipairs(Layout.CartPoints) do
		local att = Instance.new("Attachment")
		att.Name = point.Name
		att.Position = point.Offset
		att.Parent = deck
	end

	cart.Parent = stage
end

function Greybox.Build(opts: { Rebuild: boolean?, OriginCFrame: CFrame? }?): Model
	local cfg = opts or {}

	local stageInst = Workspace:FindFirstChild("RadioTowerStage")
	local stage: Model
	if stageInst ~= nil and stageInst:IsA("Model") then
		stage = stageInst
	else
		stage = Instance.new("Model")
		stage.Name = "RadioTowerStage"
		stage.Parent = Workspace
	end

	local origInst = stage:FindFirstChild("Origin")
	if origInst ~= nil and origInst:IsA("BasePart") then
		_origin = origInst
	else
		local cf = cfg.OriginCFrame or DEFAULT_ORIGIN_CF
		local p = Instance.new("Part")
		p.Name = "Origin"
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Transparency = 1
		p.Size = Vector3.new(2, 2, 2)
		p.CFrame = cf
		p.Parent = stage
		_origin = p
	end

	if cfg.Rebuild == true then
		for _, childName in ipairs({
			"Greybox",
			"FuseBooths",
			"Events",
			"Tower",
			"RailCart",
			"SpawnPoints",
			"Zones",
		}) do
			local old = stage:FindFirstChild(childName)
			if old ~= nil then
				old:Destroy()
			end
		end
	end

	local greybox = getOrCreate(stage, "Folder", "Greybox")
	buildTerrainAndNature(greybox)
	buildTrack(stage, greybox)
	buildDepot(stage, greybox)
	buildTunnel(stage, greybox)
	buildSwitchAndBridge(stage, greybox)
	buildRubble(stage)
	buildFuseBooths(stage)
	buildTower(stage, greybox)
	buildZonesAndSpawns(stage)
	buildRailCart(stage)
	buildSupplyTerminals(stage)

	stage:SetAttribute("SceneVersion", SCENE_VERSION)
	return stage
end

function Greybox.EnsureBuilt(): Model
	local existing = Workspace:FindFirstChild("RadioTowerStage")
	if
		existing ~= nil
		and existing:IsA("Model")
		and existing:GetAttribute("SceneVersion") == SCENE_VERSION
		and existing:FindFirstChild("Origin") ~= nil
		and existing:FindFirstChild("RailCart") ~= nil
		and existing:FindFirstChild("Tower") ~= nil
	then
		buildSupplyTerminals(existing)
		return existing
	end
	return Greybox.Build({ Rebuild = existing ~= nil, OriginCFrame = DEFAULT_ORIGIN_CF })
end

return Greybox
