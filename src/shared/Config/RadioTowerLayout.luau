--!strict
-- Единый источник координат этапа «Радиовышка» (реворк).
-- Все позиции ЛОКАЛЬНЫЕ относительно Workspace.RadioTowerStage.Origin, в studs.
-- В мир переводить так: Origin.CFrame:PointToWorldSpace(localPos).
-- +Z локально — вперёд по маршруту, +Y — вверх. По ходу движения +X — слева.

export type TrackPoint = {
	Name: string,
	Pos: Vector3,
}

export type RubbleDef = {
	Name: string,
	Pos: Vector3,
	Kind: string,
}

export type FuseBoothDef = {
	Name: string,
	Pos: Vector3,
}

export type AntennaDef = {
	Name: string,
	Pos: Vector3,
	Color: Color3,
	Title: string,
}

export type ZoneDef = {
	Id: string,
	Center: Vector3,
	Size: Vector3,
}

export type SpawnPointDef = {
	Name: string,
	Zone: string,
	Kind: string,
	Pos: Vector3,
}

export type CartPointDef = {
	Name: string,
	Offset: Vector3,
}

export type BriefingPosterDef = {
	Title: string,
	ImageId: string,
}

local Layout = {}

-- Rail top + wheel radius + vertical distance from axle to deck centre.
Layout.DeckHeight = 1.03 + 0.825 + 0.55

Layout.Version = 1

Layout.BriefingPosters = {
	{
		Title = "1/3 • Дрезина, предохранители и ЭМП",
		ImageId = "rbxassetid://95642567876930",
	},
	{
		Title = "2/3 • Препятствия на пути",
		ImageId = "rbxassetid://108849518999542",
	},
	{
		Title = "3/3 • Угрозы и Радиовышка",
		ImageId = "rbxassetid://131845662601015",
	},
} :: { BriefingPosterDef }

-- Маршрут = Main + (Short | Long) + Final.
Layout.Track = {
	Main = {
		{ Name = "M_00", Pos = Vector3.new(0, 0, 0) },
		{ Name = "M_01", Pos = Vector3.new(0, 0, 40) },
		{ Name = "M_02", Pos = Vector3.new(0, 0, 140) },
		{ Name = "M_03", Pos = Vector3.new(0, 0, 255) },
		{ Name = "M_04", Pos = Vector3.new(0, 0, 320) },
		{ Name = "M_05", Pos = Vector3.new(0, 0, 365) },
		{ Name = "M_06", Pos = Vector3.new(0, 0, 390) },
		{ Name = "M_07", Pos = Vector3.new(-15, 0, 445) },
		{ Name = "M_08", Pos = Vector3.new(-30, 0, 505) },
		{ Name = "M_09", Pos = Vector3.new(-30, 0, 560) },
	},
	Short = {
		{ Name = "S_01", Pos = Vector3.new(-30, 0, 600) },
		{ Name = "S_02", Pos = Vector3.new(-30, 0, 680) },
	},
	Long = {
		{ Name = "L_01", Pos = Vector3.new(0, 0, 585) },
		{ Name = "L_02", Pos = Vector3.new(40, 0, 610) },
		{ Name = "L_03", Pos = Vector3.new(60, 0, 650) },
		{ Name = "L_04", Pos = Vector3.new(40, 0, 690) },
		{ Name = "L_05", Pos = Vector3.new(0, 0, 712) },
	},
	Final = {
		{ Name = "F_00", Pos = Vector3.new(-30, 0, 720) },
		{ Name = "F_01", Pos = Vector3.new(-30, 0, 770) },
		{ Name = "F_02", Pos = Vector3.new(-25, 0.9, 810) },
		{ Name = "F_03", Pos = Vector3.new(-10, 8.1, 850) },
		{ Name = "F_04", Pos = Vector3.new(0, 15.3, 890) },
		{ Name = "F_05", Pos = Vector3.new(0, 18, 915) },
	},
} :: { [string]: { TrackPoint } }

Layout.Stops = {
	BlackoutStart = "M_03",
	TunnelGate = "M_05",
	TunnelExit = "M_06",
	Switch = "M_09",
	Merge = "F_00",
	Rubble = "F_01",
	Stowaway = "F_03",
	Dock = "F_05",
}

Layout.Tunnel = {
	Z0 = 260,
	Z1 = 380,
	HalfWidth = 12,
	Height = 18,
	GateZ = 372,
	Breaker = Vector3.new(-10.5, 3, 352),
	LampStep = 20,
}

Layout.Switch = {
	Lever = Vector3.new(-40, 0, 548),
	SignShort = Vector3.new(-36, 0, 572),
	SignLong = Vector3.new(-18, 0, 570),
}

Layout.Ravine = {
	X0 = -75,
	X1 = -5,
	Z0 = 600,
	Z1 = 680,
	FloorY = -40,
}

Layout.Rubble = {
	{ Name = "RubblePiece_1", Pos = Vector3.new(-31, 0, 780), Kind = "Log" },
	{ Name = "RubblePiece_2", Pos = Vector3.new(-27, 0, 784), Kind = "Crate" },
	{ Name = "RubblePiece_3", Pos = Vector3.new(-33, 0, 787), Kind = "Crate" },
} :: { RubbleDef }

Layout.FuseBooths = {
	{ Name = "FuseBooth_1", Pos = Vector3.new(8, 0, 20) },
	{ Name = "FuseBooth_2", Pos = Vector3.new(22, 0, 185) },
	{ Name = "FuseBooth_3", Pos = Vector3.new(-16, 0, 245) },
	{ Name = "FuseBooth_4", Pos = Vector3.new(-50, 0, 480) },
	{ Name = "FuseBooth_5", Pos = Vector3.new(74, 0, 650) },
	{ Name = "FuseBooth_6", Pos = Vector3.new(-50, 0, 760) },
	{ Name = "FuseBooth_7", Pos = Vector3.new(22, 18, 925) },
} :: { FuseBoothDef }

Layout.Tower = {
	Center = Vector3.new(0, 18, 965),
	PlateauCenter = Vector3.new(0, 18, 960),
	PlateauRadius = 60,
	PlateauY = 18,
	RampZ0 = 805,
	RampZ1 = 905,
}

Layout.Antennas = {
	{
		Name = "Antenna_1",
		Pos = Vector3.new(-34, 18, 965),
		Color = Color3.fromHex("#35E0FF"),
		Title = "Бирюзовая",
	},
	{
		Name = "Antenna_2",
		Pos = Vector3.new(0, 18, 999),
		Color = Color3.fromHex("#FFB23A"),
		Title = "Янтарная",
	},
	{
		Name = "Antenna_3",
		Pos = Vector3.new(34, 18, 965),
		Color = Color3.fromHex("#FF4FD8"),
		Title = "Малиновая",
	},
} :: { AntennaDef }

Layout.Zones = {
	{ Id = "Depot", Center = Vector3.new(0, 15, 15), Size = Vector3.new(120, 130, 90) },
	{ Id = "Embankment", Center = Vector3.new(0, 15, 157.5), Size = Vector3.new(160, 130, 195) },
	{ Id = "Tunnel", Center = Vector3.new(0, 10, 322.5), Size = Vector3.new(28, 30, 135) },
	{ Id = "Clearing", Center = Vector3.new(-20, 15, 475), Size = Vector3.new(160, 130, 170) },
	{ Id = "Bridge", Center = Vector3.new(-47.5, 15, 640), Size = Vector3.new(85, 130, 160) },
	{ Id = "Dachas", Center = Vector3.new(52.5, 15, 640), Size = Vector3.new(115, 130, 160) },
	{ Id = "Rubble", Center = Vector3.new(-25, 15, 762.5), Size = Vector3.new(130, 130, 85) },
	{ Id = "Climb", Center = Vector3.new(0, 15, 860), Size = Vector3.new(140, 130, 110) },
	{ Id = "Tower", Center = Vector3.new(0, 15, 972.5), Size = Vector3.new(140, 130, 115) },
} :: { ZoneDef }

Layout.SpawnPoints = {
	{ Name = "SP_01", Zone = "Embankment", Kind = "Ground", Pos = Vector3.new(-42, 0, 90) },
	{ Name = "SP_02", Zone = "Embankment", Kind = "Ground", Pos = Vector3.new(42, 0, 90) },
	{ Name = "SP_03", Zone = "Embankment", Kind = "Ground", Pos = Vector3.new(-42, 0, 130) },
	{ Name = "SP_04", Zone = "Embankment", Kind = "Ground", Pos = Vector3.new(42, 0, 130) },
	{ Name = "SP_05", Zone = "Embankment", Kind = "Ground", Pos = Vector3.new(-42, 0, 170) },
	{ Name = "SP_06", Zone = "Embankment", Kind = "Ground", Pos = Vector3.new(42, 0, 170) },
	{ Name = "SP_07", Zone = "Embankment", Kind = "Ground", Pos = Vector3.new(-42, 0, 210) },
	{ Name = "SP_08", Zone = "Embankment", Kind = "Ground", Pos = Vector3.new(42, 0, 210) },
	{ Name = "SP_09", Zone = "Embankment", Kind = "Ground", Pos = Vector3.new(-42, 0, 240) },
	{ Name = "SP_10", Zone = "Embankment", Kind = "Ground", Pos = Vector3.new(42, 0, 240) },
	{ Name = "SP_11", Zone = "Tunnel", Kind = "Niche", Pos = Vector3.new(-11, 1, 280) },
	{ Name = "SP_12", Zone = "Tunnel", Kind = "Niche", Pos = Vector3.new(11, 1, 280) },
	{ Name = "SP_13", Zone = "Tunnel", Kind = "Niche", Pos = Vector3.new(-11, 1, 300) },
	{ Name = "SP_14", Zone = "Tunnel", Kind = "Niche", Pos = Vector3.new(11, 1, 300) },
	{ Name = "SP_15", Zone = "Tunnel", Kind = "Niche", Pos = Vector3.new(-11, 1, 320) },
	{ Name = "SP_16", Zone = "Tunnel", Kind = "Niche", Pos = Vector3.new(11, 1, 320) },
	{ Name = "SP_17", Zone = "Tunnel", Kind = "Niche", Pos = Vector3.new(-11, 1, 340) },
	{ Name = "SP_18", Zone = "Tunnel", Kind = "Niche", Pos = Vector3.new(11, 1, 340) },
	{ Name = "SP_19", Zone = "Clearing", Kind = "Ground", Pos = Vector3.new(-60, 0, 420) },
	{ Name = "SP_20", Zone = "Clearing", Kind = "Ground", Pos = Vector3.new(25, 0, 430) },
	{ Name = "SP_21", Zone = "Clearing", Kind = "Ground", Pos = Vector3.new(-75, 0, 500) },
	{ Name = "SP_22", Zone = "Clearing", Kind = "Ground", Pos = Vector3.new(10, 0, 520) },
	{ Name = "SP_23", Zone = "Clearing", Kind = "Ground", Pos = Vector3.new(-70, 0, 545) },
	{ Name = "SP_24", Zone = "Bridge", Kind = "UnderBridge", Pos = Vector3.new(-45, -40, 620) },
	{ Name = "SP_25", Zone = "Bridge", Kind = "UnderBridge", Pos = Vector3.new(-15, -40, 640) },
	{ Name = "SP_26", Zone = "Bridge", Kind = "UnderBridge", Pos = Vector3.new(-45, -40, 660) },
	{ Name = "SP_27", Zone = "Bridge", Kind = "UnderBridge", Pos = Vector3.new(-15, -40, 670) },
	{ Name = "SP_28", Zone = "Bridge", Kind = "Ground", Pos = Vector3.new(-85, 0, 640) },
	{ Name = "SP_29", Zone = "Bridge", Kind = "Ground", Pos = Vector3.new(-85, 0, 700) },
	{ Name = "SP_30", Zone = "Dachas", Kind = "Ground", Pos = Vector3.new(95, 0, 600) },
	{ Name = "SP_31", Zone = "Dachas", Kind = "Ground", Pos = Vector3.new(100, 0, 660) },
	{ Name = "SP_32", Zone = "Dachas", Kind = "Ground", Pos = Vector3.new(90, 0, 710) },
	{ Name = "SP_33", Zone = "Dachas", Kind = "Ground", Pos = Vector3.new(20, 0, 650) },
	{ Name = "SP_34", Zone = "Rubble", Kind = "Ground", Pos = Vector3.new(-75, 0, 735) },
	{ Name = "SP_35", Zone = "Rubble", Kind = "Ground", Pos = Vector3.new(15, 0, 740) },
	{ Name = "SP_36", Zone = "Rubble", Kind = "Ground", Pos = Vector3.new(-75, 0, 795) },
	{ Name = "SP_37", Zone = "Rubble", Kind = "Ground", Pos = Vector3.new(20, 0, 795) },
	{ Name = "SP_38", Zone = "Climb", Kind = "Ground", Pos = Vector3.new(-55, 4.5, 830) },
	{ Name = "SP_39", Zone = "Climb", Kind = "Ground", Pos = Vector3.new(45, 6.3, 840) },
	{ Name = "SP_40", Zone = "Climb", Kind = "Ground", Pos = Vector3.new(-50, 13.5, 880) },
	{ Name = "SP_41", Zone = "Climb", Kind = "Ground", Pos = Vector3.new(50, 14.4, 885) },
	{ Name = "SP_42", Zone = "Tower", Kind = "Ring", Pos = Vector3.new(55, 18, 965) },
	{ Name = "SP_43", Zone = "Tower", Kind = "Ring", Pos = Vector3.new(38.9, 18, 1003.9) },
	{ Name = "SP_44", Zone = "Tower", Kind = "Ring", Pos = Vector3.new(0, 18, 1020) },
	{ Name = "SP_45", Zone = "Tower", Kind = "Ring", Pos = Vector3.new(-38.9, 18, 1003.9) },
	{ Name = "SP_46", Zone = "Tower", Kind = "Ring", Pos = Vector3.new(-55, 18, 965) },
	{ Name = "SP_47", Zone = "Tower", Kind = "Ring", Pos = Vector3.new(-38.9, 18, 926.1) },
	{ Name = "SP_48", Zone = "Tower", Kind = "Ring", Pos = Vector3.new(38.9, 18, 926.1) },
} :: { SpawnPointDef }

Layout.CartPoints = {
	{ Name = "PumpHandle_Front", Offset = Vector3.new(0, 2.5, -4.5) },
	{ Name = "PumpHandle_Back", Offset = Vector3.new(0, 2.5, 4.5) },
	{ Name = "FuseSocket", Offset = Vector3.new(-3.3, 1.5, -1.8) },
	{ Name = "EmpButton", Offset = Vector3.new(3.3, 1.5, -1.8) },
	{ Name = "WireSocket_L", Offset = Vector3.new(-3.5, 1, 2.2) },
	{ Name = "WireSocket_R", Offset = Vector3.new(3.5, 1, 2.2) },
	{ Name = "HeadLamp", Offset = Vector3.new(0, 2, -7.2) },
	{ Name = "CoilTop", Offset = Vector3.new(0, 6, 0) },
	{ Name = "StowawaySeat", Offset = Vector3.new(0, 4, 3) },
} :: { CartPointDef }

function Layout.GetRoute(branch: string): { TrackPoint }
	local route: { TrackPoint } = {}
	for _, wp in ipairs(Layout.Track.Main) do
		table.insert(route, wp)
	end
	local branchPts = Layout.Track[branch] or Layout.Track.Long
	for _, wp in ipairs(branchPts) do
		table.insert(route, wp)
	end
	for _, wp in ipairs(Layout.Track.Final) do
		table.insert(route, wp)
	end
	return route
end

return Layout
