--!strict
-- Diegetic 3-monitor Soviet CRT glass UI on the physical ReactorDispatchDesk (Zone0_Hub).
-- Fixed 640x400 canvas (16:10) matching WarehouseMonitors: crisp amber/cyan/emerald phosphor,
-- zero screen-space floating panels!

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local AudioConfig = require(ReplicatedStorage.Shared.Config.AudioConfig)
local Trove = require(ReplicatedStorage.Packages.Trove)
local CameraFeed = require(script.Parent.ReactorCameraFeed)

local function playClick()
	local spec = AudioConfig.Sfx.ButtonClick
	if spec == nil then
		return
	end
	local s = Instance.new("Sound")
	s.SoundId = spec.SoundId
	s.Volume = spec.Volume
	s.PlaybackSpeed = 0.96 + math.random() * 0.08
	local sfxGroup = SoundService:FindFirstChild("SFX")
	if sfxGroup ~= nil and sfxGroup:IsA("SoundGroup") then
		s.SoundGroup = sfxGroup
	end
	s.Parent = SoundService
	s:Play()
	task.delay(1.2, function()
		if s.Parent ~= nil then
			s:Destroy()
		end
	end)
end

local Monitors = {}

export type Options = {
	SendAction: (payload: { [string]: any }) -> (),
	OnExit: () -> (),
	OnFocus: (index: number) -> (),
}

export type Kit = {
	Update: (data: { [string]: any }) -> (),
	Destroy: () -> (),
}

local CANVAS = Vector2.new(640, 400)

local C = {
	Glass = Color3.fromRGB(7, 12, 11),
	Plate = Color3.fromRGB(15, 24, 22),
	Key = Color3.fromRGB(22, 34, 32),
	KeyLocked = Color3.fromRGB(18, 18, 20),
	Line = Color3.fromRGB(58, 86, 80),
	Dim = Color3.fromRGB(118, 144, 138),
	Text = Color3.fromRGB(232, 242, 232),
	Amber = Color3.fromRGB(246, 178, 74),
	Cyan = Color3.fromRGB(108, 234, 218),
	Green = Color3.fromRGB(106, 228, 142),
	Red = Color3.fromRGB(242, 82, 66),
}

local ZONE_LABEL: { [string]: string } = {
	Zone2_Boiler = "01 КОТЕЛЬНАЯ",
	Zone1_Cooling = "02 ОХЛАЖДЕНИЕ",
	Zone3_Switchgear = "03 ЩИТОВАЯ",
}

local function make(
	parent: Instance,
	className: string,
	name: string,
	props: { [string]: any }
): any
	local inst = Instance.new(className)
	inst.Name = name
	for k, v in pairs(props) do
		(inst :: any)[k] = v
	end
	inst.Parent = parent
	return inst
end

local function stroke(parent: Instance, col: Color3, thick: number): UIStroke
	return make(parent, "UIStroke", "Edge", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = col,
		Thickness = thick,
	}) :: UIStroke
end

local function rect(
	parent: Instance,
	name: string,
	x: number,
	y: number,
	w: number,
	h: number,
	col: Color3,
	transp: number?
): Frame
	return make(parent, "Frame", name, {
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(w, h),
		BackgroundColor3 = col,
		BackgroundTransparency = transp or 0,
		BorderSizePixel = 0,
	}) :: Frame
end

local function lbl(
	parent: Instance,
	name: string,
	x: number,
	y: number,
	w: number,
	h: number,
	text: string,
	col: Color3,
	size: number,
	font: Enum.Font?,
	alignX: Enum.TextXAlignment?,
	wrapped: boolean?
): TextLabel
	return make(parent, "TextLabel", name, {
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(w, h),
		BackgroundTransparency = 1,
		Text = text,
		TextColor3 = col,
		TextSize = size,
		Font = font or Enum.Font.Code,
		TextXAlignment = alignX or Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
		TextWrapped = wrapped == true,
	}) :: TextLabel
end

local function btn(
	parent: Instance,
	name: string,
	x: number,
	y: number,
	w: number,
	h: number,
	text: string,
	size: number,
	bgCol: Color3?
): (TextButton, UIStroke)
	local b = make(parent, "TextButton", name, {
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(w, h),
		BackgroundColor3 = bgCol or C.Key,
		BorderSizePixel = 0,
		AutoButtonColor = true,
		Active = true,
		Text = text,
		TextColor3 = C.Text,
		TextSize = size,
		Font = Enum.Font.GothamBold,
		TextWrapped = true,
	}) :: TextButton
	local st = stroke(b, C.Line, 2)
	return b, st
end

local function buildSurface(screen: BasePart, name: string, scope: any): (SurfaceGui, Frame)
	local lp = Players.LocalPlayer
	local pg = lp:WaitForChild("PlayerGui") :: PlayerGui
	local old = pg:FindFirstChild(name)
	if old ~= nil then
		old:Destroy()
	end
	local oldOnPart = screen:FindFirstChild(name)
	if oldOnPart ~= nil then
		oldOnPart:Destroy()
	end
	local gui = Instance.new("SurfaceGui")
	gui.Name = name
	gui.ResetOnSpawn = false
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = CANVAS
	gui.LightInfluence = 0.0
	gui.Brightness = 1.65
	gui.AlwaysOnTop = false
	gui.Adornee = screen
	gui.Parent = pg
	scope:Add(gui)

	local root = rect(gui, "Root", 0, 0, 640, 400, C.Glass)
	root.ClipsDescendants = true
	-- Subtle CRT scanlines
	for sy = 0, 396, 8 do
		local ln = rect(root, "Scan", 0, sy, 640, 1, Color3.fromRGB(0, 0, 0), 0.88)
		ln.ZIndex = 1
	end
	return gui, root
end

function Monitors.Build(screens: { BasePart }, opts: Options): Kit
	local scope = Trove.new()

	-- MONITOR 1: Status, Zone Progress & Live Tactical Map
	local _, r1 = buildSurface(screens[1], "ReactorMonitor1", scope)
	local m1Hdr = rect(r1, "Header", 0, 0, 640, 38, C.Plate)
	rect(m1Hdr, "Rule", 0, 36, 640, 2, C.Amber)
	lbl(
		r1,
		"M1Title",
		14,
		2,
		340,
		34,
		"СХЕМА РЕАКТОРА №66",
		C.Amber,
		20,
		Enum.Font.GothamBold
	)
	local m1OpsLbl = lbl(
		r1,
		"M1Ops",
		356,
		2,
		270,
		34,
		"ОПЕРАТОРОВ: 1",
		C.Cyan,
		16,
		Enum.Font.Code,
		Enum.TextXAlignment.Right
	)

	-- Progress strip (3 sequential zones)
	local zBadges: { [string]: Frame } = {}
	local zBadgeTxts: { [string]: TextLabel } = {}
	local zOrder = { "Zone2_Boiler", "Zone1_Cooling", "Zone3_Switchgear" }
	for i, zId in ipairs(zOrder) do
		local x = 14 + (i - 1) * 206
		local box = rect(r1, "Badge_" .. zId, x, 48, 198, 34, C.Plate)
		stroke(box, C.Line, 1.5)
		local t = lbl(
			box,
			"Txt",
			6,
			0,
			186,
			34,
			ZONE_LABEL[zId],
			C.Dim,
			14,
			Enum.Font.GothamBold,
			Enum.TextXAlignment.Center
		)
		zBadges[zId] = box
		zBadgeTxts[zId] = t
	end

	-- Tactical radar map frame (left)
	local mapBox = rect(r1, "MapBox", 14, 92, 290, 248, Color3.fromRGB(6, 15, 14))
	mapBox.ClipsDescendants = true
	stroke(mapBox, C.Cyan, 2)
	for gx = 1, 3 do
		rect(mapBox, "GX" .. gx, math.floor(gx * 290 * 0.25), 0, 1, 248, Color3.fromRGB(20, 44, 42))
	end
	for gy = 1, 3 do
		rect(mapBox, "GY" .. gy, 0, math.floor(gy * 248 * 0.25), 290, 1, Color3.fromRGB(20, 44, 42))
	end
	local mapHdr = lbl(
		mapBox,
		"MapHdr",
		8,
		4,
		274,
		20,
		"НЕТ АКТИВНОЙ ВЫЛАЗКИ",
		C.Dim,
		13,
		Enum.Font.Code,
		Enum.TextXAlignment.Left
	)
	local mapDynamic = make(mapBox, "Folder", "DynamicDots", {})

	-- Right column: Team status & Big Red Switchgear Panel Code
	local infoBox = rect(r1, "InfoBox", 316, 92, 310, 152, C.Plate)
	stroke(infoBox, C.Line, 1.5)
	lbl(
		infoBox,
		"IHdr",
		12,
		6,
		286,
		22,
		"ОТПРАВНАЯ ГРУППА",
		C.Amber,
		15,
		Enum.Font.GothamBold
	)
	local teamLines = lbl(
		infoBox,
		"TeamLines",
		12,
		32,
		286,
		112,
		"Ожидание спуска на лифте...",
		C.Text,
		15,
		Enum.Font.Code,
		Enum.TextXAlignment.Left,
		true
	)
	teamLines.TextYAlignment = Enum.TextYAlignment.Top

	local codeBox = rect(r1, "CodeBox", 316, 254, 310, 86, Color3.fromRGB(24, 14, 12))
	stroke(codeBox, C.Red, 2)
	lbl(
		codeBox,
		"CodeHdr",
		12,
		6,
		286,
		20,
		"НОМЕР ЩИТКА (ЗОНА 3)",
		C.Dim,
		13,
		Enum.Font.GothamBold,
		Enum.TextXAlignment.Center
	)
	local codeVal = lbl(
		codeBox,
		"CodeVal",
		12,
		26,
		286,
		54,
		"№ —",
		C.Dim,
		36,
		Enum.Font.GothamBlack,
		Enum.TextXAlignment.Center
	)

	-- Bottom navigation rail on Monitor 1
	local m1Back = btn(r1, "OverviewBtn", 14, 350, 180, 40, "◄ ОБЗОР", 16)
	scope:Connect(m1Back.Activated, function()
		playClick()
		opts.OnFocus(0)
	end)
	local m1ToCam = btn(r1, "ToCamBtn", 206, 350, 200, 40, "КАМЕРЫ [2] ►", 16)
	scope:Connect(m1ToCam.Activated, function()
		playClick()
		opts.OnFocus(2)
	end)
	local m1Exit = btn(
		r1,
		"ExitBtn1",
		418,
		350,
		208,
		40,
		"ВСТАТЬ С ПУЛЬТА",
		15,
		Color3.fromRGB(64, 24, 20)
	)
	scope:Connect(m1Exit.Activated, function()
		playClick()
		opts.OnExit()
	end)

	-- MONITOR 2: Live CCTV ViewportFrame + Camera Switch + Scan
	local _, r2 = buildSurface(screens[2], "ReactorMonitor2", scope)
	local m2Hdr = rect(r2, "Header", 0, 0, 640, 38, C.Plate)
	rect(m2Hdr, "Rule", 0, 36, 640, 2, C.Cyan)
	lbl(
		r2,
		"M2Title",
		14,
		2,
		310,
		34,
		"ВИДЕОКОНТРОЛЬ ЗОНЫ",
		C.Cyan,
		20,
		Enum.Font.GothamBold
	)
	local camNameLbl = lbl(
		r2,
		"CamLabel",
		326,
		2,
		300,
		34,
		"НЕТ СИГНАЛА",
		C.Text,
		16,
		Enum.Font.Code,
		Enum.TextXAlignment.Right
	)

	local vpFrame = make(r2, "ViewportFrame", "CameraViewport", {
		Position = UDim2.fromOffset(14, 48),
		Size = UDim2.fromOffset(612, 248),
		BackgroundColor3 = Color3.fromRGB(6, 12, 11),
		BorderSizePixel = 0,
	}) :: ViewportFrame
	stroke(vpFrame, C.Cyan, 2)
	local camStatus = lbl(
		r2,
		"CamStatus",
		14,
		302,
		612,
		34,
		"КАМЕРЫ ГОТОВЫ • НАЖМИ СКАН ДЛЯ ПОИСКА УГРОЗЫ",
		C.Cyan,
		16,
		Enum.Font.Code,
		Enum.TextXAlignment.Center
	)

	local feed = CameraFeed.Create(vpFrame)
	scope:Add(feed.Destroy)

	local prevBtn = btn(r2, "PrevCam", 14, 344, 150, 44, "◄ КАМ", 18)
	local scanBtn, scanSt =
		btn(r2, "ScanCam", 174, 344, 180, 44, "СКАН", 18, Color3.fromRGB(22, 48, 42))
	local nextBtn = btn(r2, "NextCam", 364, 344, 150, 44, "КАМ ►", 18)
	local m2Back = btn(r2, "OverviewBtn2", 524, 344, 102, 44, "ОБЗОР", 14)

	scope:Connect(prevBtn.Activated, function()
		playClick()
		feed.SetCamera(feed.GetCamera() - 1)
		camNameLbl.Text = feed.GetCameraLabel()
	end)
	scope:Connect(nextBtn.Activated, function()
		playClick()
		feed.SetCamera(feed.GetCamera() + 1)
		camNameLbl.Text = feed.GetCameraLabel()
	end)
	scope:Connect(scanBtn.Activated, function()
		playClick()
		local found, msg = feed.Scan()
		camStatus.Text = msg
		camStatus.TextColor3 = if found then C.Red else C.Green
		scanSt.Color = if found then C.Red else C.Green
		task.delay(2.5, function()
			if scanSt.Parent ~= nil then
				scanSt.Color = C.Line
			end
		end)
	end)
	scope:Connect(m2Back.Activated, function()
		playClick()
		opts.OnFocus(0)
	end)

	-- MONITOR 3: Tier 1 & Tier 2 Helper Ability Desk
	local _, r3 = buildSurface(screens[3], "ReactorMonitor3", scope)
	local m3Hdr = rect(r3, "Header", 0, 0, 640, 38, C.Plate)
	rect(m3Hdr, "Rule", 0, 36, 640, 2, C.Green)
	lbl(
		r3,
		"M3Title",
		14,
		2,
		340,
		34,
		"ПУЛЬТ ПОМОЩИ ГРУППЕ",
		C.Green,
		20,
		Enum.Font.GothamBold
	)
	local m3TierBadge = lbl(
		r3,
		"TierBadge",
		356,
		2,
		270,
		34,
		"ДОСТУП: ТИР 1",
		C.Amber,
		16,
		Enum.Font.Code,
		Enum.TextXAlignment.Right
	)

	local t1Box = rect(r3, "Tier1Box", 14, 52, 612, 128, C.Plate)
	stroke(t1Box, C.Cyan, 2)
	lbl(
		t1Box,
		"T1Tag",
		16,
		8,
		580,
		22,
		"ТИР 1 • ДОСТУПНО ОТ 1 ОПЕРАТОРА",
		C.Cyan,
		14,
		Enum.Font.GothamBold
	)
	local t1Desc = lbl(
		t1Box,
		"T1Desc",
		16,
		32,
		370,
		48,
		"Ожидание спуска группы в зону...",
		C.Text,
		16,
		Enum.Font.Gotham,
		Enum.TextXAlignment.Left,
		true
	)
	local t1Btn, t1BtnSt = btn(
		t1Box,
		"Tier1Btn",
		400,
		24,
		196,
		68,
		"НЕАКТИВНО",
		17,
		Color3.fromRGB(24, 52, 54)
	)
	local t1CdBg = rect(t1Box, "T1CdBg", 16, 98, 580, 14, Color3.fromRGB(10, 16, 16))
	local t1CdFill = rect(t1CdBg, "Fill", 0, 0, 580, 14, C.Cyan)

	local t2Box = rect(r3, "Tier2Box", 14, 194, 612, 134, C.Plate)
	local t2St = stroke(t2Box, C.Line, 2)
	local t2Tag = lbl(
		t2Box,
		"T2Tag",
		16,
		8,
		580,
		22,
		"ТИР 2 • НУЖЕН 2-Й ОПЕРАТОР В ХАБЕ",
		C.Dim,
		14,
		Enum.Font.GothamBold
	)
	local t2Desc = lbl(
		t2Box,
		"T2Desc",
		16,
		32,
		370,
		54,
		"Посадите второго игрока за пульт для доступа к усиленной поддержке.",
		C.Dim,
		16,
		Enum.Font.Gotham,
		Enum.TextXAlignment.Left,
		true
	)
	local t2Btn, t2BtnSt =
		btn(t2Box, "Tier2Btn", 400, 24, 196, 68, "ЗАКРЫТО (1/2)", 16, C.KeyLocked)
	local t2CdBg = rect(t2Box, "T2CdBg", 16, 102, 580, 14, Color3.fromRGB(10, 16, 16))
	local t2CdFill = rect(t2CdBg, "Fill", 0, 0, 0, 14, C.Amber)

	local m3Back = btn(r3, "OverviewBtn3", 14, 344, 210, 44, "◄ ОБЗОР", 16)
	scope:Connect(m3Back.Activated, function()
		playClick()
		opts.OnFocus(0)
	end)
	local m3Exit = btn(
		r3,
		"ExitBtn3",
		418,
		344,
		208,
		44,
		"ВСТАТЬ С ПУЛЬТА",
		15,
		Color3.fromRGB(64, 24, 20)
	)
	scope:Connect(m3Exit.Activated, function()
		playClick()
		opts.OnExit()
	end)

	local lastTier1Id = ""
	local lastTier2Id = ""

	scope:Connect(t1Btn.Activated, function()
		if lastTier1Id ~= "" then
			playClick()
			opts.SendAction({ Kind = "HelperAbility", Tier = 1, AbilityId = lastTier1Id })
		end
	end)
	scope:Connect(t2Btn.Activated, function()
		if lastTier2Id ~= "" then
			playClick()
			opts.SendAction({ Kind = "HelperAbility", Tier = 2, AbilityId = lastTier2Id })
		end
	end)

	local function drawMapDots(data: { [string]: any })
		mapDynamic:ClearAllChildren()
		local activeZone = if typeof(data.ActiveZone) == "string" then data.ActiveZone else nil
		if activeZone == nil then
			mapHdr.Text = "ГРУППА В ХАБЕ"
			mapHdr.TextColor3 = C.Dim
			return
		end
		mapHdr.Text = ZONE_LABEL[activeZone] or activeZone
		mapHdr.TextColor3 = C.Cyan

		local dots = data.MapDots
		if typeof(dots) == "table" then
			for _, d in ipairs(dots) do
				local nx = math.clamp(tonumber(d.X) or 0.5, 0.04, 0.96)
				local ny = math.clamp(tonumber(d.Y) or 0.5, 0.08, 0.94)
				local px = math.floor(nx * 290)
				local py = math.floor(ny * 248)
				local col = if d.Kind == "Monster"
					then C.Red
					elseif d.Kind == "Player" then C.Cyan
					elseif d.Kind == "Fuse" then C.Green
					else C.Amber
				local sz = if d.Kind == "Monster" then 14 elseif d.Kind == "Player" then 12 else 10
				local dot = rect(
					mapDynamic,
					"Dot_" .. tostring(d.Kind),
					px - sz // 2,
					py - sz // 2,
					sz,
					sz,
					col
				)
				make(dot, "UICorner", "R", { CornerRadius = UDim.new(1, 0) })
				if typeof(d.Tag) == "string" and d.Tag ~= "" then
					lbl(
						mapDynamic,
						"Tag",
						px - 30,
						py + sz // 2,
						60,
						14,
						d.Tag,
						col,
						11,
						Enum.Font.Code,
						Enum.TextXAlignment.Center
					)
				end
			end
		end
	end

	local function update(data: { [string]: any })
		local helperCount = tonumber(data.HelperCount) or 0
		m1OpsLbl.Text = string.format("ОПЕРАТОРОВ: %d/2", helperCount)
		m1OpsLbl.TextColor3 = if helperCount >= 2 then C.Green else C.Cyan

		local completed = if typeof(data.CompletedZones) == "table" then data.CompletedZones else {}
		local activeZone = if typeof(data.ActiveZone) == "string" then data.ActiveZone else nil
		for _, zId in ipairs(zOrder) do
			local box = zBadges[zId]
			local txt = zBadgeTxts[zId]
			if completed[zId] == true then
				box.BackgroundColor3 = Color3.fromRGB(20, 48, 30)
				txt.TextColor3 = C.Green
				txt.Text = ZONE_LABEL[zId] .. " ✓"
			elseif activeZone == zId then
				box.BackgroundColor3 = Color3.fromRGB(54, 38, 16)
				txt.TextColor3 = C.Amber
				txt.Text = ZONE_LABEL[zId] .. " •"
			else
				box.BackgroundColor3 = C.Plate
				txt.TextColor3 = C.Dim
				txt.Text = ZONE_LABEL[zId]
			end
		end

		-- Team status text
		local rows: { string } = {}
		if typeof(data.FieldTeam) == "table" and #data.FieldTeam > 0 then
			for _, m in ipairs(data.FieldTeam) do
				local tag = if m.Downed == true
					then "ОБМОРОЖЕН!"
					elseif m.Underwater == true then (if m.Carrying == true
						then "ПОД ВОДОЙ (СТЕРЖЕНЬ)"
						else "ПОД ВОДОЙ")
					elseif m.Carrying == true then "НЕСЁТ СТЕРЖЕНЬ"
					else "В СТРОЮ"
				table.insert(rows, string.format("• %s — %s", tostring(m.Name), tag))
			end
		else
			table.insert(rows, "Вся команда в хабе.")
			table.insert(rows, "Подойдите к открытому лифту.")
		end
		teamLines.Text = table.concat(rows, "\n")

		local pNum = tonumber(data.TargetPanelNumber)
		if pNum ~= nil then
			codeVal.Text = "№ " .. tostring(pNum)
			codeVal.TextColor3 = C.Red
		else
			codeVal.Text = "№ —"
			codeVal.TextColor3 = C.Dim
		end

		drawMapDots(data)

		-- Monitor 2 camera feed zone sync
		feed.SetZone(if data.Phase == "InZone" then activeZone else nil)
		camNameLbl.Text = feed.GetCameraLabel()

		local abilities = if typeof(data.HelperAbilities) == "table"
			then data.HelperAbilities
			else nil
		local t1 = if abilities ~= nil then abilities.Tier1 else nil
		local t2 = if abilities ~= nil then abilities.Tier2 else nil
		local tier2Unlocked = (t2 ~= nil and t2.Unlocked == true) or helperCount >= 2

		-- Monitor 3 Helper Tier 1 & Tier 2
		m3TierBadge.Text = if tier2Unlocked
			then "ДОСТУП: ТИР 1 + ТИР 2"
			else "ДОСТУП: ТИР 1"
		m3TierBadge.TextColor3 = if tier2Unlocked then C.Green else C.Amber

		if data.Phase == "InZone" and t1 ~= nil then
			lastTier1Id = tostring(t1.Id or "")
			local cd = math.max(0, tonumber(t1.Cooldown) or 0)
			local maxCd = math.max(1, tonumber(t1.MaxCooldown) or 18)
			t1Desc.Text = tostring(t1.Desc or "")
			if cd > 0 then
				t1Btn.Text = string.format("ЗАРЯД %d с", math.ceil(cd))
				t1Btn.BackgroundColor3 = C.KeyLocked
				t1BtnSt.Color = C.Line
				t1CdFill.Size = UDim2.fromOffset(math.floor(580 * (1 - cd / maxCd)), 14)
				t1CdFill.BackgroundColor3 = C.Amber
			else
				t1Btn.Text = tostring(t1.Title or "ПУСК")
				t1Btn.BackgroundColor3 = Color3.fromRGB(22, 62, 60)
				t1BtnSt.Color = C.Cyan
				t1CdFill.Size = UDim2.fromOffset(580, 14)
				t1CdFill.BackgroundColor3 = C.Cyan
			end
		else
			lastTier1Id = ""
			t1Desc.Text = "Ожидание спуска выездной группы в зону."
			t1Btn.Text = "ОЖИДАНИЕ"
			t1Btn.BackgroundColor3 = C.KeyLocked
			t1BtnSt.Color = C.Line
			t1CdFill.Size = UDim2.fromOffset(0, 14)
		end

		if data.Phase == "InZone" and t2 ~= nil then
			local unlocked = tier2Unlocked
			lastTier2Id = if unlocked then tostring(t2.Id or "") else ""
			t2Tag.Text = if unlocked
				then (if helperCount >= 2
					then "ТИР 2 • УСИЛЕННАЯ ПОДДЕРЖКА (2/2 АКТИВНО)"
					else "ТИР 2 • УСИЛЕННАЯ ПОДДЕРЖКА (ОПЕРАТОР + 2 В ПОЛЕ)")
				else "ТИР 2 • НУЖЕН 2-Й ОПЕРАТОР В ХАБЕ (1/2)"
			t2Tag.TextColor3 = if unlocked then C.Green else C.Dim
			t2St.Color = if unlocked then C.Amber else C.Line
			t2Desc.Text = tostring(t2.Desc or "")
			t2Desc.TextColor3 = if unlocked then C.Text else C.Dim
			local cd = math.max(0, tonumber(t2.Cooldown) or 0)
			local maxCd = math.max(1, tonumber(t2.MaxCooldown) or 28)
			if not unlocked then
				t2Btn.Text = "ЗАКРЫТО\n(1/2)"
				t2Btn.BackgroundColor3 = C.KeyLocked
				t2BtnSt.Color = C.Line
				t2CdFill.Size = UDim2.fromOffset(0, 14)
			elseif cd > 0 then
				t2Btn.Text = string.format("ЗАРЯД %d с", math.ceil(cd))
				t2Btn.BackgroundColor3 = C.KeyLocked
				t2BtnSt.Color = C.Line
				t2CdFill.Size = UDim2.fromOffset(math.floor(580 * (1 - cd / maxCd)), 14)
				t2CdFill.BackgroundColor3 = C.Amber
			else
				t2Btn.Text = tostring(t2.Title or "ПУСК")
				t2Btn.BackgroundColor3 = Color3.fromRGB(68, 48, 16)
				t2BtnSt.Color = C.Amber
				t2CdFill.Size = UDim2.fromOffset(580, 14)
				t2CdFill.BackgroundColor3 = C.Green
			end
		else
			lastTier2Id = ""
			t2Tag.Text = if tier2Unlocked
				then "ТИР 2 • ГОТОВО (ОЖИДАНИЕ СПУСКА)"
				else "ТИР 2 • НУЖЕН 2-Й ОПЕРАТОР В ХАБЕ"
			t2Btn.Text = if tier2Unlocked then "ОЖИДАНИЕ" else "ЗАКРЫТО"
			t2Btn.BackgroundColor3 = C.KeyLocked
			t2CdFill.Size = UDim2.fromOffset(0, 14)
		end
	end

	return {
		Update = update,
		Destroy = function()
			scope:Clean()
		end,
	}
end

return Monitors
