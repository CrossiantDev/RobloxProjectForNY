--!strict
-- Three physical office monitors. Every working fact and every real action of the
-- Dispatcher and the Coordinator lives on the glass: nothing floats over the screen.
-- Canvas is fixed 640x400 (16:10), so text sizes are absolute and readable on a phone.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Trove = require(ReplicatedStorage.Packages.Trove)
local WH_CFG = require(ReplicatedStorage.Shared.Config.MinigameConfig).Warehouse

local Audio = require(script.Parent.Parent.Controllers.AudioController)
local CameraFeed = require(script.Parent.WarehouseCameraFeed)

local Monitors = {}

type SendAction = (payload: { [string]: any }) -> ()
export type Kit = {
	Update: (data: { [string]: any }) -> (),
	Destroy: () -> (),
}
export type Options = {
	SendAction: SendAction,
}

local CANVAS = Vector2.new(640, 400)
local BODY_X, BODY_Y, BODY_W, BODY_H = 12, 40, 616, 292
local MAP_ASPECT = 461 / 760
local CAMERA_COUNT = 8
local PENDING_TIMEOUT = 2

-- Аналоговая аппаратура: янтарь и циан на почти чёрном стекле, высокий контраст.
local C = {
	Glass = Color3.fromRGB(7, 11, 11),
	Plate = Color3.fromRGB(15, 23, 23),
	Key = Color3.fromRGB(22, 34, 34),
	Line = Color3.fromRGB(58, 84, 80),
	Dim = Color3.fromRGB(116, 142, 136),
	Text = Color3.fromRGB(228, 242, 236),
	Ink = Color3.fromRGB(6, 10, 10),
	Amber = Color3.fromRGB(255, 176, 64),
	Cyan = Color3.fromRGB(112, 238, 224),
	Red = Color3.fromRGB(255, 84, 62),
}

local ACCENT: { [string]: Color3 } = {
	Dispatcher = C.Cyan,
	Coordinator = C.Amber,
}

local IDLE_LINE: { [string]: string } = {
	Dispatcher = "Нажми шлюз или камеру",
	Coordinator = "Запроси код, когда бегун у ящика",
}

local GATES: { { Short: string, Link: string, X: number, Y: number } } = {
	[1] = { Short = "В1", Link = "А ↔ Б", X = 0.501, Y = 0.750 },
	[2] = { Short = "В2", Link = "А ↔ В", X = 0.254, Y = 0.500 },
	[3] = { Short = "В3", Link = "Б ↔ Г", X = 0.748, Y = 0.500 },
	[4] = { Short = "В4", Link = "В ↔ Г", X = 0.501, Y = 0.251 },
}

local DECOY_SECTORS: { string } = { "Б", "В", "Г" }

local MONSTER_STATES: { [string]: string } = {
	Patrol = "патруль",
	Investigate = "идёт на шум",
	Chase = "погоня",
	Attacking = "атака",
	Finisher = "захват",
	Stunned = "оглушён",
}

local ALERT_FEEDBACK: { [string]: boolean } = {
	CodeFail = true,
	ClampFail = true,
	DecryptFail = true,
}

-- ------------------------------------------------------------------ примитивы

local function make(parent: Instance, class: string, name: string, props: { [string]: any }): any
	local inst = Instance.new(class)
	inst.Name = name
	for key, value in pairs(props) do
		(inst :: any)[key] = value
	end
	inst.Parent = parent
	return inst
end

local function stroke(parent: Instance, color: Color3, thickness: number)
	make(parent, "UIStroke", "Edge", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = color,
		Thickness = thickness,
	})
end

local function rect(
	parent: Instance,
	name: string,
	x: number,
	y: number,
	w: number,
	h: number,
	color: Color3,
	transparency: number?
): Frame
	return make(parent, "Frame", name, {
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(w, h),
		BackgroundColor3 = color,
		BackgroundTransparency = transparency or 0,
		BorderSizePixel = 0,
	}) :: Frame
end

local function label(
	parent: Instance,
	name: string,
	x: number,
	y: number,
	w: number,
	h: number,
	value: string,
	color: Color3,
	size: number,
	font: Enum.Font?,
	alignX: Enum.TextXAlignment?,
	wrapped: boolean?
): TextLabel
	return make(parent, "TextLabel", name, {
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(w, h),
		BackgroundTransparency = 1,
		Text = value,
		TextColor3 = color,
		TextSize = size,
		Font = font or Enum.Font.Code,
		TextXAlignment = alignX or Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
		TextWrapped = wrapped == true,
	}) :: TextLabel
end

local function key(
	parent: Instance,
	name: string,
	x: number,
	y: number,
	w: number,
	h: number,
	value: string,
	size: number
): TextButton
	local btn = make(parent, "TextButton", name, {
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(w, h),
		BackgroundColor3 = C.Key,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Active = true,
		Text = value,
		TextColor3 = C.Text,
		TextSize = size,
		Font = Enum.Font.GothamBold,
		TextWrapped = true,
	}) :: TextButton
	stroke(btn, C.Line, 2)
	return btn
end

-- ------------------------------------------------------------------ схема склада

type SectorBadge = {
	Box: Frame,
	Tag: TextLabel,
}

local CAM_MAP_POINTS: { { X: number, Y: number, DirX: number, DirY: number } } = {
	{ X = 0.24, Y = 0.87, DirX = 0, DirY = 1 }, -- К1 (А — лифт)
	{ X = 0.37, Y = 0.75, DirX = 1, DirY = 0 }, -- К2 (В1 А↔Б)
	{ X = 0.76, Y = 0.90, DirX = 0, DirY = -1 }, -- К3 (Б — аллея)
	{ X = 0.22, Y = 0.42, DirX = 0, DirY = 1 }, -- К4 (В2 А↔В)
	{ X = 0.22, Y = 0.18, DirX = 0, DirY = 1 }, -- К5 (В — архив)
	{ X = 0.76, Y = 0.42, DirX = 0, DirY = 1 }, -- К6 (В3 Б↔Г)
	{ X = 0.37, Y = 0.25, DirX = 1, DirY = 0 }, -- К7 (В4 В↔Г)
	{ X = 0.76, Y = 0.20, DirX = 0, DirY = 1 }, -- К8 (Г — отгрузка)
}

type MapRefs = {
	Gates: { Frame },
	Crate: Frame,
	CrateTag: TextLabel,
	Runner: Frame,
	SectorBadges: { [string]: SectorBadge },
	SectorFills: { [string]: Frame },
	CamMarker: Frame,
	CamTag: TextLabel,
	Sweep: Frame,
}

local function buildMap(parent: Instance, height: number): MapRefs
	local width = math.floor(height * MAP_ASPECT)
	local map = rect(parent, "Map", 0, 0, width, height, Color3.fromRGB(8, 16, 16))
	map.ClipsDescendants = true
	stroke(map, C.Cyan, 2)

	-- Тонкая тактическая сетка (4×5)
	for gx = 1, 3 do
		make(map, "Frame", "GridX" .. gx, {
			Position = UDim2.fromScale(gx * 0.25, 0),
			Size = UDim2.fromScale(0.004, 1),
			BackgroundColor3 = Color3.fromRGB(22, 46, 46),
			BackgroundTransparency = 0.35,
			BorderSizePixel = 0,
		})
	end
	for gy = 1, 4 do
		make(map, "Frame", "GridY" .. gy, {
			Position = UDim2.fromScale(0, gy * 0.2),
			Size = UDim2.fromScale(1, 0.004),
			BackgroundColor3 = Color3.fromRGB(22, 46, 46),
			BackgroundTransparency = 0.35,
			BorderSizePixel = 0,
		})
	end

	-- Подсветка активного сектора угрозы (заливка всего квадранта)
	local sectorQuads: { [string]: { X: number, Y: number } } = {
		["В"] = { X = 0.01, Y = 0.01 },
		["Г"] = { X = 0.506, Y = 0.01 },
		["А"] = { X = 0.01, Y = 0.505 },
		["Б"] = { X = 0.506, Y = 0.505 },
	}
	local sectorFills: { [string]: Frame } = {}
	for sName, q in pairs(sectorQuads) do
		local fill = make(map, "Frame", "ThreatFill_" .. sName, {
			Visible = false,
			Position = UDim2.fromScale(q.X, q.Y),
			Size = UDim2.fromScale(0.484, 0.485),
			BackgroundColor3 = C.Red,
			BackgroundTransparency = 0.72,
			BorderSizePixel = 0,
			ZIndex = 1,
		}) :: Frame
		stroke(fill, C.Red, 2)
		sectorFills[sName] = fill
	end

	-- Полоса сканирования радара
	local sweep = make(map, "Frame", "RadarSweep", {
		Position = UDim2.fromScale(0, 0),
		Size = UDim2.fromScale(1, 0.025),
		BackgroundColor3 = C.Cyan,
		BackgroundTransparency = 0.72,
		BorderSizePixel = 0,
		ZIndex = 2,
	}) :: Frame

	make(map, "Frame", "DividerNS", {
		Position = UDim2.fromScale(0.494, 0),
		Size = UDim2.fromScale(0.012, 1),
		BackgroundColor3 = Color3.fromRGB(54, 108, 108),
		BorderSizePixel = 0,
		ZIndex = 2,
	})
	make(map, "Frame", "DividerEW", {
		Position = UDim2.fromScale(0, 0.495),
		Size = UDim2.fromScale(1, 0.01),
		BackgroundColor3 = Color3.fromRGB(54, 108, 108),
		BorderSizePixel = 0,
		ZIndex = 2,
	})

	local sectorLetters = {
		{ Name = "В", X = 0.05, Y = 0.06 },
		{ Name = "Г", X = 0.55, Y = 0.06 },
		{ Name = "А", X = 0.05, Y = 0.55 },
		{ Name = "Б", X = 0.55, Y = 0.55 },
	}
	local sectorBadges: { [string]: SectorBadge } = {}
	for _, sector in ipairs(sectorLetters) do
		make(map, "TextLabel", "Sector" .. sector.Name, {
			Position = UDim2.fromScale(sector.X, sector.Y),
			Size = UDim2.fromScale(0.38, 0.08),
			BackgroundTransparency = 1,
			Text = "СЕКТОР " .. sector.Name,
			TextColor3 = Color3.fromRGB(122, 174, 170),
			TextSize = 14,
			Font = Enum.Font.Code,
			TextXAlignment = Enum.TextXAlignment.Left,
			ZIndex = 3,
		})

		-- Метка Дежурного живёт на своём секторе: координат монстра сервер не отдаёт,
		-- поэтому точка не выдумывается, а помечается квадрат сектора.
		local badge = make(map, "Frame", "Monster" .. sector.Name, {
			Visible = false,
			Position = UDim2.fromScale(sector.X - 0.02, sector.Y + 0.085),
			Size = UDim2.fromScale(0.45, 0.072),
			BackgroundColor3 = C.Glass,
			BorderSizePixel = 0,
			ZIndex = 5,
		}) :: Frame
		stroke(badge, C.Red, 2)
		local badgeTag = make(badge, "TextLabel", "Tag", {
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Text = "",
			TextColor3 = C.Red,
			TextSize = 13,
			Font = Enum.Font.GothamBold,
			ZIndex = 6,
		}) :: TextLabel
		sectorBadges[sector.Name] = { Box = badge, Tag = badgeTag }
	end

	-- Постоянные комнаты: диспетчерская (ЮЗ), координаторская (СВ), лифт (низ А).
	local rooms = {
		{ Name = "RoomDispatcher", Tag = "Д", X = 0.015, Y = 0.90, W = 0.14, H = 0.085 },
		{ Name = "RoomCoordinator", Tag = "К", X = 0.845, Y = 0.015, W = 0.14, H = 0.085 },
		{ Name = "Lift", Tag = "ЛИФТ", X = 0.18, Y = 0.925, W = 0.21, H = 0.06 },
	}
	for _, room in ipairs(rooms) do
		local box = make(map, "Frame", room.Name, {
			Position = UDim2.fromScale(room.X, room.Y),
			Size = UDim2.fromScale(room.W, room.H),
			BackgroundColor3 = C.Plate,
			BorderSizePixel = 0,
			ZIndex = 3,
		}) :: Frame
		stroke(box, C.Line, 1)
		make(box, "TextLabel", "Tag", {
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Text = room.Tag,
			TextColor3 = C.Text,
			TextSize = 12,
			Font = Enum.Font.Code,
			ZIndex = 4,
		})
	end

	local gates: { Frame } = {}
	for i, spec in ipairs(GATES) do
		local gate = make(map, "Frame", "Gate" .. i, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(spec.X, spec.Y),
			Size = UDim2.fromScale(0.17, 0.064),
			BackgroundColor3 = C.Cyan,
			BorderSizePixel = 0,
			ZIndex = 4,
		}) :: Frame
		stroke(gate, C.Ink, 1)
		make(gate, "TextLabel", "Tag", {
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Text = spec.Short,
			TextColor3 = C.Ink,
			TextSize = 13,
			Font = Enum.Font.GothamBold,
			ZIndex = 5,
		})
		gates[i] = gate
	end

	local camMarker = make(map, "Frame", "ActiveCam", {
		Visible = false,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.22, 0.92),
		Size = UDim2.fromScale(0.15, 0.056),
		BackgroundColor3 = Color3.fromRGB(22, 54, 48),
		BorderSizePixel = 0,
		ZIndex = 4,
	}) :: Frame
	stroke(camMarker, C.Amber, 2)
	local camTag = make(camMarker, "TextLabel", "Tag", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "К1",
		TextColor3 = C.Amber,
		TextSize = 12,
		Font = Enum.Font.Code,
		ZIndex = 5,
	}) :: TextLabel

	local crate = make(map, "Frame", "Crate", {
		Visible = false,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.15, 0.068),
		BackgroundColor3 = C.Amber,
		BorderSizePixel = 0,
		ZIndex = 6,
	}) :: Frame
	stroke(crate, C.Ink, 1)
	local crateTag = make(crate, "TextLabel", "Tag", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "Я",
		TextColor3 = C.Ink,
		TextSize = 13,
		Font = Enum.Font.GothamBold,
		ZIndex = 7,
	}) :: TextLabel

	-- Бегун отмечен точкой, Дежурный — меткой на секторе (координат монстра нет).
	local runner = make(map, "Frame", "Runner", {
		Visible = false,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.16, 0.082),
		BackgroundColor3 = C.Cyan,
		BorderSizePixel = 0,
		ZIndex = 7,
	}) :: Frame
	stroke(runner, C.Ink, 2)
	make(runner, "TextLabel", "Tag", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "Б",
		TextColor3 = C.Ink,
		TextSize = 14,
		Font = Enum.Font.GothamBold,
		ZIndex = 8,
	})

	return {
		Gates = gates,
		Crate = crate,
		CrateTag = crateTag,
		Runner = runner,
		SectorBadges = sectorBadges,
		SectorFills = sectorFills,
		CamMarker = camMarker,
		CamTag = camTag,
		Sweep = sweep,
	}
end

local function gateOpen(data: { [string]: any }, index: number): boolean
	local gates = data.Gates
	if typeof(gates) ~= "table" then
		return true
	end
	return (gates :: { boolean })[index] ~= false
end

-- Чёткая тактическая 2D-карта со сканирующей полосой, подсветкой сектора угрозы
-- и маркером активной камеры Диспетчера.
local function buildMapPanel(
	body: Frame,
	showRunner: boolean,
	scope: any
): (data: { [string]: any }) -> ()
	local refs = buildMap(body, BODY_H)
	local mapWidth = math.floor(BODY_H * MAP_ASPECT)
	local sweepPhase = 0
	local activeMonsterSector = ""
	local activeDelayed = false

	scope:Connect(RunService.Heartbeat, function(dt: number)
		sweepPhase = (sweepPhase + dt * 0.28) % 1
		refs.Sweep.Position = UDim2.fromScale(0, sweepPhase)
		local pulse = 0.5 + 0.5 * math.sin(sweepPhase * math.pi * 6)
		for sectorName, fill in pairs(refs.SectorFills) do
			if sectorName == activeMonsterSector then
				fill.Visible = true
				fill.BackgroundTransparency = if activeDelayed
					then 0.78 + pulse * 0.1
					else 0.58 + pulse * 0.16
			else
				fill.Visible = false
			end
		end
	end)

	local x = mapWidth + 16
	local w = BODY_W - x

	local cargoLine = label(body, "Cargo", x, 0, w, 92, "ГРУЗ", C.Text, 22, nil, nil, true)
	local runnerLine =
		label(body, "Runner", x, 100, w, 92, "БЕГУН", C.Cyan, 22, nil, nil, true)
	local monsterLine =
		label(body, "Monster", x, 200, w, 92, "ДЕЖУРНЫЙ", C.Amber, 22, nil, nil, true)

	return function(data: { [string]: any })
		for i, gate in ipairs(refs.Gates) do
			local open = gateOpen(data, i)
			gate.BackgroundColor3 = if open then C.Cyan else C.Red
		end

		local crateX = tonumber(data.CrateNormX)
		local crateY = tonumber(data.CrateNormY)
		local showCrate = data.SomeoneCarrying ~= true and crateX ~= nil and crateY ~= nil
		refs.Crate.Visible = showCrate
		if showCrate then
			refs.Crate.Position = UDim2.fromScale(crateX :: number, crateY :: number)
			refs.CrateTag.Text = "Я" .. tostring(tonumber(data.CrateIndex) or 0)
		end

		local runnerX = tonumber(data.RunnerNormX)
		local runnerY = tonumber(data.RunnerNormY)
		local showRunnerMark = showRunner and runnerX ~= nil and runnerY ~= nil
		refs.Runner.Visible = showRunnerMark
		if showRunnerMark then
			refs.Runner.Position = UDim2.fromScale(
				math.clamp(runnerX :: number, 0.08, 0.92),
				math.clamp(runnerY :: number, 0.05, 0.95)
			)
		end

		local camIdx = tonumber(data.ActiveCamera) or 0
		if showRunner and camIdx >= 1 and camIdx <= #CAM_MAP_POINTS then
			local pt = CAM_MAP_POINTS[camIdx]
			refs.CamMarker.Visible = true
			refs.CamMarker.Position = UDim2.fromScale(pt.X, pt.Y)
			refs.CamTag.Text = "К" .. tostring(camIdx)
		else
			refs.CamMarker.Visible = false
		end

		local crateIndex = tonumber(data.CrateIndex) or 0
		local crateSector = tostring(data.CrateSector or "?")
		local hasRunnerInfo = data.RunnerSector ~= nil
		local runnerSector = tostring(data.RunnerSector or "")
		local runnerStatus = tostring(data.RunnerStatus or "")
		local hasMonsterInfo = data.MonsterSector ~= nil
		local monsterSector = tostring(data.MonsterSector or "")
		local monsterState = tostring(data.MonsterState or "")

		cargoLine.Text =
			string.format("ГРУЗ\nЯщик №%d · сектор %s", crateIndex, crateSector)
		if hasRunnerInfo then
			runnerLine.Text =
				string.format("БЕГУН\nсектор %s · %s", runnerSector, runnerStatus)
			runnerLine.TextColor3 = C.Cyan
		else
			runnerLine.Text = "БЕГУН\nнет сигнала"
			runnerLine.TextColor3 = C.Dim
		end

		-- У координатора снимок шестисекундной давности: метка полая и подписана «СЛЕД».
		-- У диспетчера данных о Дежурном нет (только Бегун на камерах и карте).
		local delayed = data.MonsterDelayed == true
		local delaySeconds = tonumber(data.MonsterDelaySeconds) or (if delayed then 6 else 0)
		activeMonsterSector = if hasMonsterInfo then monsterSector else ""
		activeDelayed = delayed
		local markerText = if delayed
			then string.format("СЛЕД · %d с", math.max(1, delaySeconds))
			else "СЕЙЧАС"
		for sectorName, badge in pairs(refs.SectorBadges) do
			local here = hasMonsterInfo and sectorName == monsterSector
			badge.Box.Visible = here
			if here then
				badge.Box.BackgroundColor3 = if delayed then C.Glass else C.Red
				badge.Tag.TextColor3 = if delayed then C.Red else C.Ink
				badge.Tag.Text = markerText
			end
		end

		if hasMonsterInfo then
			monsterLine.Text = string.format(
				"ДЕЖУРНЫЙ\n%s\nсектор %s · %s",
				markerText,
				monsterSector,
				MONSTER_STATES[monsterState] or "—"
			)
			local hunting = monsterState == "Chase"
				or monsterState == "Attacking"
				or monsterState == "Finisher"
			monsterLine.TextColor3 = if hunting then C.Red else C.Amber
		else
			monsterLine.Text = "ДЕЖУРНЫЙ\nнет сигнала"
			monsterLine.TextColor3 = C.Dim
		end
	end
end

-- ------------------------------------------------------------------ пульты

-- Диспетчер, экран 1: четыре шлюза, реальное действие ToggleGate.
local function buildGatePanel(
	body: Frame,
	send: SendAction,
	scope: any
): (data: { [string]: any }) -> ()
	local buttons: { TextButton } = {}
	local lastGateToggleAt = 0
	for i, spec in ipairs(GATES) do
		local col = (i - 1) % 2
		local row = math.floor((i - 1) / 2)
		local btn = key(body, "Gate" .. i, col * 314, row * 152, 302, 140, spec.Short, 26)
		scope:Connect(btn.Activated, function()
			local now = os.clock()
			if now - lastGateToggleAt < WH_CFG.GateToggleCooldownSeconds then
				Audio.PlaySfx("ShopError", { VolumeScale = 0.55, PlaybackSpeed = 1.15 })
				return
			end
			lastGateToggleAt = now
			send({ Action = "ToggleGate", GateIndex = i })
		end)
		buttons[i] = btn
	end

	return function(data: { [string]: any })
		for i, btn in ipairs(buttons) do
			local open = gateOpen(data, i)
			btn.BackgroundColor3 = if open then C.Cyan else C.Red
			btn.TextColor3 = C.Ink
			btn.Text = string.format(
				"%s  ·  %s\n%s",
				GATES[i].Short,
				GATES[i].Link,
				if open then "ОТКРЫТЫ" else "ЗАКРЫТЫ"
			)
		end
	end
end

local function validCameraIndex(value: unknown): number?
	local n = tonumber(value)
	if n == nil or n ~= n or n % 1 ~= 0 or n < 1 or n > CAMERA_COUNT then
		return nil
	end
	return n
end

-- Диспетчер, экран 3: чистый живой монитор камер. Весь кадр — ViewportFrame,
-- поверх только строка-индикатор, стрелки и прозрачная зона тапа.
local function buildCameraPanel(
	body: Frame,
	send: SendAction,
	scope: any
): (data: { [string]: any }) -> ()
	local viewport = make(body, "ViewportFrame", "Feed", {
		Position = UDim2.fromScale(0, 0),
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(16, 24, 22),
		BackgroundTransparency = 0,
		BorderSizePixel = 0,
		ZIndex = 1,
	}) :: ViewportFrame
	stroke(viewport, C.Line, 2)

	local feed = CameraFeed.Create(viewport, scope)

	-- Слой помех (усиливается, когда качество сигнала падает в ручном режиме)
	local glitchOverlay = make(body, "Frame", "GlitchOverlay", {
		Visible = false,
		Position = UDim2.fromScale(0, 0),
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(14, 20, 18),
		BackgroundTransparency = 0.85,
		BorderSizePixel = 0,
		ZIndex = 2,
	}) :: Frame
	local glitchBars: { Frame } = {}
	for b = 1, 6 do
		glitchBars[b] = make(glitchOverlay, "Frame", "Bar" .. b, {
			Position = UDim2.fromScale(0, (b - 1) * 0.16),
			Size = UDim2.fromScale(1, 0.055),
			BackgroundColor3 = Color3.fromRGB(185, 215, 205),
			BackgroundTransparency = 0.75,
			BorderSizePixel = 0,
			ZIndex = 2,
		}) :: Frame
	end

	local indicator = make(body, "Frame", "Indicator", {
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.new(1, 0, 0, 62),
		BackgroundColor3 = C.Glass,
		BackgroundTransparency = 0.15,
		BorderSizePixel = 0,
		ZIndex = 4,
	}) :: Frame
	local indicatorLabel = label(
		indicator,
		"CameraIndex",
		10,
		0,
		180,
		28,
		"КАМ 1 / 8 · LIVE",
		C.Cyan,
		15,
		Enum.Font.GothamBold
	)
	indicatorLabel.ZIndex = 5
	indicatorLabel.TextStrokeColor3 = C.Ink
	indicatorLabel.TextStrokeTransparency = 0.25

	local signalLabel = label(
		indicator,
		"SignalQuality",
		190,
		0,
		190,
		28,
		"СИГНАЛ 100%",
		C.Cyan,
		14,
		Enum.Font.Code,
		Enum.TextXAlignment.Center
	)
	signalLabel.ZIndex = 5

	-- Общий индикатор скана сверху справа
	local scanBadge = make(indicator, "Frame", "ScanBadge", {
		Visible = false,
		Position = UDim2.new(1, -228, 0, 2),
		Size = UDim2.fromOffset(220, 24),
		BackgroundColor3 = C.Plate,
		BorderSizePixel = 0,
		ZIndex = 5,
	}) :: Frame
	stroke(scanBadge, C.Cyan, 2)
	local scanBadgeLabel = make(scanBadge, "TextLabel", "Text", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		TextColor3 = C.Cyan,
		TextSize = 13,
		Font = Enum.Font.GothamBold,
		ZIndex = 6,
	}) :: TextLabel

	-- Верхняя полоса всех 8 камер: быстрый переход + значки сканирования (⚠ / ●) на каждой!
	local camStrip = make(indicator, "Frame", "CamStrip", {
		Position = UDim2.fromOffset(6, 30),
		Size = UDim2.new(1, -12, 0, 28),
		BackgroundTransparency = 1,
		ZIndex = 5,
	}) :: Frame
	local camTabs: { TextButton } = {}
	local tabW = math.floor((BODY_W - 12 - (CAMERA_COUNT - 1) * 4) / CAMERA_COUNT)
	for i = 1, CAMERA_COUNT do
		local tab = key(camStrip, "CamTab" .. i, (i - 1) * (tabW + 4), 0, tabW, 28, "К" .. i, 14)
		tab.ZIndex = 6
		camTabs[i] = tab
	end

	local tap = make(body, "TextButton", "NextTap", {
		Position = UDim2.fromOffset(0, 62),
		Size = UDim2.new(1, 0, 1, -108),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Active = true,
		Text = "",
		ZIndex = 3,
	}) :: TextButton

	local function arrowButton(name: string, x: UDim2, glyph: string): TextButton
		local btn = make(body, "TextButton", name, {
			Position = x,
			Size = UDim2.new(0, 56, 1, -108),
			BackgroundColor3 = C.Plate,
			BackgroundTransparency = 0.28,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Active = true,
			Text = glyph,
			TextColor3 = C.Cyan,
			TextSize = 34,
			Font = Enum.Font.GothamBold,
			TextStrokeColor3 = C.Ink,
			TextStrokeTransparency = 0.25,
			ZIndex = 5,
		}) :: TextButton
		stroke(btn, C.Line, 2)
		return btn
	end

	local left = arrowButton("Prev", UDim2.fromOffset(0, 62), "◀")
	local right = arrowButton("Next", UDim2.new(1, -56, 0, 62), "▶")

	-- Нижняя панель инструментов: СКАН + РУЧН + PTZ-кнопки поворота
	local toolbar = make(body, "Frame", "CamToolbar", {
		Position = UDim2.new(0, 0, 1, -46),
		Size = UDim2.new(1, 0, 0, 46),
		BackgroundColor3 = C.Glass,
		BackgroundTransparency = 0.12,
		BorderSizePixel = 0,
		ZIndex = 5,
	}) :: Frame

	local scanBtn = key(toolbar, "ScanBtn", 6, 4, 136, 38, "СКАН", 18)
	scanBtn.ZIndex = 6
	scanBtn.BackgroundColor3 = C.Amber
	scanBtn.TextColor3 = C.Ink

	local manualBtn = key(toolbar, "ManualBtn", 150, 4, 146, 38, "РУЧН: ВЫКЛ", 16)
	manualBtn.ZIndex = 6

	local ptzPanel = make(toolbar, "Frame", "PtzControls", {
		Visible = false,
		Position = UDim2.fromOffset(306, 4),
		Size = UDim2.fromOffset(304, 38),
		BackgroundTransparency = 1,
		ZIndex = 6,
	}) :: Frame
	local ptzL = key(ptzPanel, "PtzL", 0, 0, 70, 38, "◀", 22)
	local ptzU = key(ptzPanel, "PtzU", 76, 0, 70, 38, "▲", 20)
	local ptzD = key(ptzPanel, "PtzD", 152, 0, 70, 38, "▼", 20)
	local ptzR = key(ptzPanel, "PtzR", 228, 0, 70, 38, "▶", 22)
	for _, b in ipairs({ ptzL, ptzU, ptzD, ptzR }) do
		b.ZIndex = 7
	end

	local selected = 1
	local pending: number? = nil
	local pendingAt = 0
	local destroyed = false
	local lastScanSeq = 0
	local scanRunnerMap: { [number]: boolean } = {}
	local scanMonsterMap: { [number]: boolean } = {}
	local hasActiveScan = false

	local function refreshScanBadge()
		local anyM, anyR = false, false
		local mList: { string } = {}
		local rList: { string } = {}
		for i = 1, CAMERA_COUNT do
			local hasM = scanMonsterMap[i] == true
			local hasR = scanRunnerMap[i] == true
			if hasM then
				anyM = true
				table.insert(mList, "К" .. tostring(i))
			end
			if hasR then
				anyR = true
				table.insert(rList, "К" .. tostring(i))
			end
			local tab = camTabs[i]
			if tab ~= nil then
				local suffix = if hasM and hasR
					then " ⚠●"
					elseif hasM then " ⚠"
					elseif hasR then " ●"
					else ""
				tab.Text = "К" .. tostring(i) .. suffix
				if hasM then
					tab.BackgroundColor3 = C.Red
					tab.TextColor3 = C.Ink
				elseif hasR then
					tab.BackgroundColor3 = C.Cyan
					tab.TextColor3 = C.Ink
				elseif i == selected then
					tab.BackgroundColor3 = C.Amber
					tab.TextColor3 = C.Ink
				else
					tab.BackgroundColor3 = C.Key
					tab.TextColor3 = C.Text
				end
			end
		end

		if not hasActiveScan then
			scanBadge.Visible = false
			return
		end
		scanBadge.Visible = true
		if anyM and anyR then
			scanBadge.BackgroundColor3 = C.Red
			scanBadgeLabel.TextColor3 = C.Ink
			scanBadgeLabel.Text = "⚠ "
				.. table.concat(mList, ",")
				.. " · ● "
				.. table.concat(rList, ",")
		elseif anyM then
			scanBadge.BackgroundColor3 = C.Red
			scanBadgeLabel.TextColor3 = C.Ink
			scanBadgeLabel.Text = "⚠ ДЕЖУРНЫЙ: " .. table.concat(mList, ",")
		elseif anyR then
			scanBadge.BackgroundColor3 = C.Cyan
			scanBadgeLabel.TextColor3 = C.Ink
			scanBadgeLabel.Text = "● БЕГУН: " .. table.concat(rList, ",")
		else
			scanBadge.BackgroundColor3 = C.Plate
			scanBadgeLabel.TextColor3 = C.Dim
			scanBadgeLabel.Text = "○ ВСЕ ЧИСТО"
		end
	end

	local function refreshManualUi()
		local m = feed.IsManual()
		manualBtn.Text = if m then "РУЧН: ВКЛ" else "РУЧН: ВЫКЛ"
		manualBtn.BackgroundColor3 = if m then C.Cyan else C.Key
		manualBtn.TextColor3 = if m then C.Ink else C.Text
		ptzPanel.Visible = m
	end

	local function applyCamera(index: number, request: boolean)
		selected = index
		indicatorLabel.Text = string.format("КАМ %d / %d · LIVE", index, CAMERA_COUNT)
		feed.SetCamera(index)
		refreshScanBadge()
		if request then
			pending = index
			pendingAt = os.clock()
			send({ Action = "SelectCamera", CameraIndex = index })
		end
	end

	for i, tab in ipairs(camTabs) do
		scope:Connect(tab.Activated, function()
			if not destroyed then
				applyCamera(i, true)
			end
		end)
	end

	local function stepCamera(delta: number)
		if destroyed then
			return
		end
		local nextIndex = ((selected - 1 + delta) % CAMERA_COUNT) + 1
		applyCamera(nextIndex, true)
	end

	scope:Connect(tap.Activated, function()
		if not feed.IsManual() then
			stepCamera(1)
		end
	end)
	scope:Connect(left.Activated, function()
		stepCamera(-1)
	end)
	scope:Connect(right.Activated, function()
		stepCamera(1)
	end)
	scope:Connect(scanBtn.Activated, function()
		if destroyed then
			return
		end
		Audio.PlaySfx("ButtonClick", { VolumeScale = 0.65, PlaybackSpeed = 1.25 })
		send({ Action = "ScanCamera", CameraIndex = selected })
	end)
	scope:Connect(manualBtn.Activated, function()
		if destroyed then
			return
		end
		feed.SetManual(not feed.IsManual())
		refreshManualUi()
	end)
	scope:Connect(ptzL.Activated, function()
		feed.Nudge(16, 0)
	end)
	scope:Connect(ptzR.Activated, function()
		feed.Nudge(-16, 0)
	end)
	scope:Connect(ptzU.Activated, function()
		feed.Nudge(0, 12)
	end)
	scope:Connect(ptzD.Activated, function()
		feed.Nudge(0, -12)
	end)

	-- Живое обновление индикатора качества сигнала и помех
	local glitchT = 0
	scope:Connect(RunService.Heartbeat, function(dt: number)
		if destroyed then
			return
		end
		glitchT += dt
		local q = math.floor(feed.GetQuality() + 0.5)
		if q <= 18 then
			signalLabel.Text = string.format("ПОМЕХИ %d%%!", q)
			signalLabel.TextColor3 = C.Red
		elseif q <= 55 then
			signalLabel.Text = string.format("СИГНАЛ %d%%", q)
			signalLabel.TextColor3 = C.Amber
		else
			signalLabel.Text = string.format("СИГНАЛ %d%%", q)
			signalLabel.TextColor3 = C.Cyan
		end

		if q < 75 then
			glitchOverlay.Visible = true
			local severity = math.clamp((75 - q) / 75, 0, 1)
			glitchOverlay.BackgroundTransparency = 0.92 - severity * 0.72
			for i, bar in ipairs(glitchBars) do
				local y = (glitchT * (0.4 + i * 0.17) + i * 0.19) % 1
				bar.Position = UDim2.fromScale(0, y)
				bar.BackgroundTransparency = 0.92 - severity * 0.65
			end
		else
			glitchOverlay.Visible = false
		end
	end)

	-- Клавиатура: стрелки меняют камеры (или вертят PTZ в ручном режиме), Space/E — скан
	scope:Connect(UserInputService.InputBegan, function(input: InputObject, processed: boolean)
		if destroyed or processed then
			return
		end
		if UserInputService:GetFocusedTextBox() ~= nil then
			return
		end
		if Workspace:GetAttribute("Paused") == true then
			return
		end
		if feed.IsManual() then
			if input.KeyCode == Enum.KeyCode.Left or input.KeyCode == Enum.KeyCode.A then
				feed.Nudge(14, 0)
				return
			elseif input.KeyCode == Enum.KeyCode.Right or input.KeyCode == Enum.KeyCode.D then
				feed.Nudge(-14, 0)
				return
			elseif input.KeyCode == Enum.KeyCode.Up or input.KeyCode == Enum.KeyCode.W then
				feed.Nudge(0, 10)
				return
			elseif input.KeyCode == Enum.KeyCode.Down or input.KeyCode == Enum.KeyCode.S then
				feed.Nudge(0, -10)
				return
			end
		else
			if input.KeyCode == Enum.KeyCode.Left then
				stepCamera(-1)
				return
			elseif input.KeyCode == Enum.KeyCode.Right then
				stepCamera(1)
				return
			end
		end
		if input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.E then
			Audio.PlaySfx("ButtonClick", { VolumeScale = 0.65, PlaybackSpeed = 1.25 })
			send({ Action = "ScanCamera", CameraIndex = selected })
		end
	end)

	scope:Add({
		Destroy = function()
			destroyed = true
			feed.Destroy()
			send({ Action = "SelectCamera", CameraIndex = 0 })
		end,
	})

	-- Кадр и локальный выбор готовы сразу; запрос серверу отправляет контроллер
	-- после присвоения _monitors, чтобы ответ не пересоздал кабинет.
	applyCamera(1, false)
	refreshManualUi()
	pending = 1
	pendingAt = os.clock()

	return function(data: { [string]: any })
		if destroyed then
			return
		end
		table.clear(scanRunnerMap)
		table.clear(scanMonsterMap)
		if typeof(data.CameraScan) == "table" then
			hasActiveScan = true
			local sc = data.CameraScan :: { [string]: any }
			local seq = tonumber(sc.Seq) or 0
			local foundM, foundR = false, false
			if typeof(sc.RunnerCams) == "table" then
				for _, idx in ipairs(sc.RunnerCams :: { number }) do
					if typeof(idx) == "number" then
						scanRunnerMap[idx] = true
						foundR = true
					end
				end
			end
			if typeof(sc.MonsterCams) == "table" then
				for _, idx in ipairs(sc.MonsterCams :: { number }) do
					if typeof(idx) == "number" then
						scanMonsterMap[idx] = true
						foundM = true
					end
				end
			end
			if seq > lastScanSeq then
				lastScanSeq = seq
				if foundM then
					Audio.PlaySfx("MonsterGrowl", { VolumeScale = 0.5, PlaybackSpeed = 1.45 })
					Audio.PlaySfx("ButtonClick", { VolumeScale = 0.9, PlaybackSpeed = 1.85 })
				elseif foundR then
					Audio.PlaySfx("ButtonClick", { VolumeScale = 0.85, PlaybackSpeed = 1.55 })
				end
			end
		else
			hasActiveScan = false
		end
		refreshScanBadge()

		local active = validCameraIndex(data.ActiveCamera)
		if active == nil then
			-- 0 от сервера — устаревшее эхо: открытый кабинет камеру не сбрасывает.
			return
		end
		local waiting = pending
		if waiting ~= nil then
			if active == waiting or os.clock() - pendingAt >= PENDING_TIMEOUT then
				pending = nil
			else
				return
			end
		end
		if active ~= selected then
			applyCamera(active, false)
		end
	end
end

-- Координатор, экран 2: перехват кода. OpenDecrypt, DecryptTap, CloseDecrypt.
local function buildDecryptPanel(
	body: Frame,
	send: SendAction,
	scope: any
): (data: { [string]: any }) -> ()
	local idle = rect(body, "Idle", 0, 0, BODY_W, BODY_H, C.Glass, 1)
	local request = key(idle, "Request", 108, 16, 400, 120, "ПОЛУЧИТЬ КОД", 30)
	local codeBig = label(
		idle,
		"CodeBig",
		0,
		142,
		BODY_W,
		76,
		"— — —",
		C.Dim,
		46,
		Enum.Font.Code,
		Enum.TextXAlignment.Center
	)
	local idleNote = label(idle, "IdleNote", 0, 224, BODY_W, 64, "", C.Dim, 20, nil, nil, true)
	scope:Connect(request.Activated, function()
		send({ Action = "OpenDecrypt" })
	end)

	local live = rect(body, "Live", 0, 0, BODY_W, BODY_H, C.Glass, 1)
	local gridBox = rect(live, "GridBox", 0, 0, 388, BODY_H, C.Glass, 1)
	local cells: { TextButton } = {}
	for channel = 1, 9 do
		local col = (channel - 1) % 3
		local row = math.floor((channel - 1) / 3)
		local cell = key(gridBox, "Cell" .. channel, col * 132, row * 96, 120, 84, "", 36)
		scope:Connect(cell.Activated, function()
			send({ Action = "DecryptTap", Channel = channel })
		end)
		cells[channel] = cell
	end

	-- Режим «Relays»: 4 крупных тумблера + целевой шаблон 0/1
	local relayBox = rect(live, "RelayBox", 0, 0, 388, BODY_H, C.Glass, 1)
	relayBox.Visible = false
	local relayTargetLbl = label(
		relayBox,
		"Target",
		0,
		8,
		388,
		56,
		"ЦЕЛЬ: 1  0  1  0",
		C.Amber,
		28,
		Enum.Font.Code,
		Enum.TextXAlignment.Center
	)
	local relayBtns: { TextButton } = {}
	for r = 1, 4 do
		local rb = key(relayBox, "Relay" .. r, (r - 1) * 98, 86, 88, 178, "Р" .. r .. "\n0", 28)
		scope:Connect(rb.Activated, function()
			send({ Action = "DecryptTap", Channel = r })
		end)
		relayBtns[r] = rb
	end

	local progress = label(
		live,
		"Progress",
		396,
		0,
		220,
		88,
		"0 / 5",
		C.Amber,
		34,
		nil,
		Enum.TextXAlignment.Center
	)
	local close = key(live, "Close", 396, 100, 220, 84, "ЗАКРЫТЬ", 24)
	scope:Connect(close.Activated, function()
		send({ Action = "CloseDecrypt" })
	end)
	local liveNote = label(
		live,
		"LiveNote",
		396,
		200,
		220,
		92,
		"Жми +",
		C.Dim,
		20,
		nil,
		Enum.TextXAlignment.Center,
		true
	)

	return function(data: { [string]: any })
		local open = data.DecryptOpen == true
		idle.Visible = not open
		live.Visible = open

		local solved = data.CodeSolved == true
		local armed = solved or data.ClampReady == true
		local busy = data.DecryptBusy == true
		local canSee = data.CanSeeCode == true
		local needsCode = data.NeedsCode == true
		local burned = data.CodeBurned == true
		local issued = data.CodeIssued == true
		local timeLeft = tonumber(data.CodeTimeLeft) or 0

		-- Код нужен перед каждым зажимом: кнопка оживает, как только зажим не взведён
		-- и никто не расшифровывает.
		local active = not (armed or busy or canSee)
		request.Interactable = active
		request.BackgroundColor3 = if active then C.Amber else C.Key
		request.TextColor3 = if active then C.Ink else C.Dim
		request.Text = if armed
			then "ЗАЖИМ ВЗВЕДЁН"
			elseif busy then "ЗАНЯТО"
			elseif canSee then "КОД У ТЕБЯ"
			elseif issued then "ЗАПРОСИТЬ НОВЫЙ КОД"
			else "ПОЛУЧИТЬ КОД"

		if canSee then
			codeBig.Text = string.format("КОД %s", tostring(data.CrateCode or "???"))
			codeBig.TextColor3 = C.Amber
		elseif burned then
			codeBig.Text = "КОД СГОРЕЛ"
			codeBig.TextColor3 = C.Red
		elseif armed then
			codeBig.Text = "ЗАЖИМ ВЗВЕДЁН"
			codeBig.TextColor3 = C.Cyan
		else
			codeBig.Text = "— — —"
			codeBig.TextColor3 = C.Dim
		end

		if armed then
			idleNote.Text =
				"Бегун снимает зажим · после попытки нужен новый код"
		elseif busy then
			idleNote.Text = "Напарник расшифровывает код"
		elseif canSee then
			idleNote.Text = string.format("Передай бегуну · %d с", timeLeft)
		elseif burned then
			idleNote.Text = "ЗАПРОСИ ЗАНОВО"
		elseif needsCode then
			idleNote.Text = "БЕГУН У ЯЩИКА — НУЖЕН КОД"
		else
			idleNote.Text = "Код нужен бегуну у ящика"
		end

		if not open then
			return
		end

		local mode = tostring(data.DecryptMode or "Signal")
		local prog = tonumber(data.DecryptProgress) or 0
		local req = tonumber(data.DecryptRequired) or (if mode == "Signal" then 5 else 4)
		progress.Text = string.format("%d / %d", prog, req)

		if mode == "Relays" then
			gridBox.Visible = false
			relayBox.Visible = true
			liveNote.Text = "Выстави 0/1\nпо цели"
			local st = if typeof(data.DecryptRelayState) == "table"
				then data.DecryptRelayState :: { number }
				else { 0, 0, 0, 0 }
			local tg = if typeof(data.DecryptRelayTarget) == "table"
				then data.DecryptRelayTarget :: { number }
				else { 1, 0, 1, 0 }
			relayTargetLbl.Text = string.format(
				"ЦЕЛЬ:  %d   %d   %d   %d",
				tg[1] or 0,
				tg[2] or 0,
				tg[3] or 0,
				tg[4] or 0
			)
			for r = 1, 4 do
				local cur = st[r] or 0
				local want = tg[r] or 0
				local matched = cur == want
				relayBtns[r].Text = string.format("Р%d\n%d", r, cur)
				relayBtns[r].BackgroundColor3 = if matched then C.Cyan else C.Key
				relayBtns[r].TextColor3 = if matched then C.Ink else C.Text
			end
			return
		end

		gridBox.Visible = true
		relayBox.Visible = false
		if mode == "Sequence" then
			liveNote.Text = "Нажми по порядку\n1 → 2 → 3 → 4"
			local seqMap: { [number]: number } = {}
			if typeof(data.DecryptSeqCells) == "table" then
				for stepIdx, ch in ipairs(data.DecryptSeqCells :: { number }) do
					if typeof(ch) == "number" then
						seqMap[ch] = stepIdx
					end
				end
			end
			for channel, cell in ipairs(cells) do
				local stepNum = seqMap[channel]
				if stepNum ~= nil then
					cell.Text = tostring(stepNum)
					if stepNum <= prog then
						cell.BackgroundColor3 = C.Cyan
						cell.TextColor3 = C.Ink
					elseif stepNum == prog + 1 then
						cell.BackgroundColor3 = C.Amber
						cell.TextColor3 = C.Ink
					else
						cell.BackgroundColor3 = C.Key
						cell.TextColor3 = C.Text
					end
				else
					cell.Text = ""
					cell.BackgroundColor3 = C.Plate
					cell.TextColor3 = C.Dim
				end
			end
			return
		end

		liveNote.Text = "Жми зелёный +\nизбегай ×"
		local green = tonumber(data.DecryptGreen) or 0
		local reds: { [number]: boolean } = {}
		if typeof(data.DecryptReds) == "table" then
			for _, cellIndex in ipairs(data.DecryptReds :: { number }) do
				if typeof(cellIndex) == "number" then
					reds[cellIndex] = true
				end
			end
		end
		for channel, cell in ipairs(cells) do
			if green > 0 and channel == green then
				cell.Text = "+"
				cell.BackgroundColor3 = C.Cyan
				cell.TextColor3 = C.Ink
			elseif reds[channel] then
				cell.Text = "×"
				cell.BackgroundColor3 = C.Red
				cell.TextColor3 = C.Ink
			else
				cell.Text = ""
				cell.BackgroundColor3 = C.Key
				cell.TextColor3 = C.Text
			end
		end
	end
end

-- Координатор, экран 3: код пломбы и три сирены. TriggerDecoy.
local function buildCodePanel(
	body: Frame,
	send: SendAction,
	scope: any
): (data: { [string]: any }) -> ()
	local codeBox = rect(body, "CodeBox", 0, 0, BODY_W, 132, C.Plate)
	stroke(codeBox, C.Line, 2)
	local code = label(codeBox, "Code", 16, 6, BODY_W - 32, 76, "КОД — — —", C.Dim, 44)
	local timer = label(codeBox, "Timer", 16, 84, BODY_W - 32, 40, "", C.Text, 22)

	local sirens: { TextButton } = {}
	for i, _sector in ipairs(DECOY_SECTORS) do
		local btn = key(body, "Decoy" .. i, (i - 1) * 210, 152, 196, 140, "", 26)
		scope:Connect(btn.Activated, function()
			send({ Action = "TriggerDecoy", DecoyIndex = i })
		end)
		sirens[i] = btn
	end

	return function(data: { [string]: any })
		local armed = data.CodeSolved == true or data.ClampReady == true
		local canSee = data.CanSeeCode == true
		local burned = data.CodeBurned == true
		local needsCode = data.NeedsCode == true
		local timeLeft = tonumber(data.CodeTimeLeft) or 0

		if armed then
			code.Text = "ЗАЖИМ ВЗВЕДЁН"
			code.TextColor3 = C.Cyan
			timer.Text =
				"Бегун снимает зажим · дальше нужен новый код"
		elseif canSee then
			code.Text = string.format("КОД %s", tostring(data.CrateCode or "???"))
			code.TextColor3 = C.Amber
			timer.Text = string.format("Передай бегуну · %d с", timeLeft)
		elseif burned then
			code.Text = "КОД СГОРЕЛ"
			code.TextColor3 = C.Red
			timer.Text = "ЗАПРОСИ ЗАНОВО"
		else
			code.Text = "КОД — — —"
			code.TextColor3 = C.Dim
			timer.Text = if needsCode
				then "Бегун у ящика — нужен код"
				else "Запроси код на экране 2"
		end

		local cooldowns = data.DecoyCooldowns
		for i, btn in ipairs(sirens) do
			local left = 0
			if typeof(cooldowns) == "table" then
				left = tonumber((cooldowns :: { number })[i]) or 0
			end
			btn.Interactable = left <= 0
			btn.BackgroundColor3 = if left <= 0 then C.Cyan else C.Key
			btn.TextColor3 = if left <= 0 then C.Ink else C.Dim
			btn.Text = string.format(
				"СИРЕНА %s\n%s",
				DECOY_SECTORS[i],
				if left > 0 then string.format("%d с", left) else "ГОТОВА"
			)
		end
	end
end

-- ------------------------------------------------------------------ сборка

local function buildChrome(
	surface: SurfaceGui,
	title: string,
	index: number,
	accent: Color3
): (Frame, TextLabel, TextLabel, TextLabel)
	local root = rect(surface, "Glass", 0, 0, CANVAS.X, CANVAS.Y, C.Glass)
	local head = rect(root, "Header", 0, 0, CANVAS.X, 32, C.Plate)
	rect(head, "Accent", 0, 30, CANVAS.X, 2, accent)
	label(head, "Title", 12, 0, 460, 32, title, accent, 20, Enum.Font.GothamBold)
	label(
		head,
		"Index",
		480,
		0,
		148,
		32,
		string.format("ЭКРАН %d/3", index),
		C.Dim,
		16,
		nil,
		Enum.TextXAlignment.Right
	)

	local body = rect(root, "Body", BODY_X, BODY_Y, BODY_W, BODY_H, C.Glass, 1)
	local status = label(root, "Status", BODY_X, 336, BODY_W, 28, "", C.Dim, 18)
	status.TextTruncate = Enum.TextTruncate.AtEnd

	local footer = rect(root, "Footer", BODY_X, 368, BODY_W, 28, C.Plate)
	local lives = label(footer, "Lives", 10, 0, 250, 28, "ЖИЗНИ —", C.Text, 18)
	local cargo = label(
		footer,
		"Cargo",
		266,
		0,
		340,
		28,
		"ПОСЫЛКИ —",
		C.Text,
		18,
		nil,
		Enum.TextXAlignment.Right
	)

	return body, status, lives, cargo
end

function Monitors.Build(screens: { BasePart }, role: string, options: Options): Kit?
	if role ~= "Dispatcher" and role ~= "Coordinator" then
		return nil
	end
	local playerGui = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
	if playerGui == nil or #screens < 3 then
		return nil
	end
	for index = 1, 3 do
		local screen = screens[index]
		if screen == nil or not screen:IsA("BasePart") then
			return nil
		end
	end

	-- Строго один набор мониторов: подчищаем осиротевшие SurfaceGui прошлых сборок.
	for index = 1, 3 do
		local stale = playerGui:FindFirstChild("WarehouseMonitor" .. index)
		if stale ~= nil then
			stale:Destroy()
		end
	end

	local scope = Trove.new()
	local accent = ACCENT[role]
	local idleLine = IDLE_LINE[role]
	local updaters: { (data: { [string]: any }) -> () } = {}
	local statuses: { TextLabel } = {}
	local livesLabels: { TextLabel } = {}
	local cargoLabels: { TextLabel } = {}

	-- Производные от серверного payload факты о коде: выдавался ли он в этом ящике
	-- и сгорел ли по таймеру (сервер отдаёт только CanSeeCode/CodeTimeLeft).
	local codeCrate = -1
	local codeIssued = false
	local codeLive = false
	local codeBurned = false

	local titles = if role == "Dispatcher"
		then { "ШЛЮЗЫ", "СХЕМА СКЛАДА", "КАМЕРЫ" }
		else {
			"КАРТА СКЛАДА",
			"ПЕРЕХВАТ КОДА",
			"КОД И СИРЕНЫ",
		}

	for index = 1, 3 do
		local surface = make(playerGui, "SurfaceGui", "WarehouseMonitor" .. index, {
			Face = Enum.NormalId.Front,
			SizingMode = Enum.SurfaceGuiSizingMode.FixedSize,
			CanvasSize = CANVAS,
			LightInfluence = 0,
			Brightness = 1,
			MaxDistance = 40,
			ResetOnSpawn = false,
			ClipsDescendants = true,
			ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		}) :: SurfaceGui
		surface.Adornee = screens[index]
		scope:Add(surface)

		local body, status, lives, cargo = buildChrome(surface, titles[index], index, accent)
		table.insert(statuses, status)
		table.insert(livesLabels, lives)
		table.insert(cargoLabels, cargo)

		local updater: ((data: { [string]: any }) -> ())? = nil
		if role == "Dispatcher" then
			if index == 1 then
				updater = buildGatePanel(body, options.SendAction, scope)
			elseif index == 2 then
				updater = buildMapPanel(body, true, scope)
			else
				updater = buildCameraPanel(body, options.SendAction, scope)
			end
		else
			if index == 1 then
				updater = buildMapPanel(body, false, scope)
			elseif index == 2 then
				updater = buildDecryptPanel(body, options.SendAction, scope)
			else
				updater = buildCodePanel(body, options.SendAction, scope)
			end
		end
		if updater ~= nil then
			table.insert(updaters, updater)
		end
	end

	local kit: Kit = {
		Update = function(data: { [string]: any })
			local lives = tonumber(data.Lives) or 0
			local maxLives = tonumber(data.MaxLives) or 3
			local delivered = tonumber(data.Delivered) or 0
			local target = tonumber(data.TargetDeliveries) or 3
			for _, livesLabel in ipairs(livesLabels) do
				livesLabel.Text = string.format("ЖИЗНИ %d / %d", lives, maxLives)
				livesLabel.TextColor3 = if lives <= 1 then C.Red else C.Text
			end
			for _, cargoLabel in ipairs(cargoLabels) do
				cargoLabel.Text = string.format("ПОСЫЛКИ %d / %d", delivered, target)
			end

			local notice = if typeof(data.Notice) == "string" then data.Notice :: string else ""
			local alert = ALERT_FEEDBACK[tostring(data.Feedback or "")] == true
			for _, status in ipairs(statuses) do
				status.Text = if notice ~= "" then notice else idleLine
				status.TextColor3 = if notice == "" then C.Dim elseif alert then C.Red else accent
			end

			local crateIndex = tonumber(data.CrateIndex) or 0
			if crateIndex ~= codeCrate then
				codeCrate = crateIndex
				codeIssued = false
				codeLive = false
				codeBurned = false
			end
			if data.CanSeeCode == true then
				codeIssued = true
				codeLive = true
				codeBurned = false
			elseif data.CodeSolved == true then
				codeIssued = true
				codeLive = false
				codeBurned = false
			elseif codeLive then
				codeLive = false
				codeBurned = true
			end

			local view: { [string]: any } = table.clone(data)
			view.CodeIssued = codeIssued
			view.CodeBurned = codeBurned

			for _, updater in ipairs(updaters) do
				updater(view)
			end
		end,
		Destroy = function()
			scope:Destroy()
		end,
	}

	return kit
end

return Monitors
