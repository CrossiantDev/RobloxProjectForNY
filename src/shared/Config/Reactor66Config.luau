--!strict
-- Unified configuration for the reworked Reactor Block #66:
-- sequential 3-zone progression (Boiler -> Cooling -> Switchgear), Doors-style lifts,
-- diegetic 3-monitor console helpers (0-2 operators), and 5 tactile hand-motor minigames.

local Reactor66Config = {}

Reactor66Config.Art = {
	ValveWheel = "rbxassetid://77116268525776",
	FreqGauge = "rbxassetid://137988259296568",
	SwitchPanelBg = "rbxassetid://110667938019363",
	FuseCartridge = "rbxassetid://125452716069550",
}

Reactor66Config.DeskAssetId = 86234700249734

Reactor66Config.ZoneOrder = {
	"Zone2_Boiler",
	"Zone1_Cooling",
	"Zone3_Switchgear",
}

export type ZoneMeta = {
	Id: string,
	Order: number,
	Title: string,
	ShortTitle: string,
	DepthMeters: number,
	LiftPrompt: string,
	MonsterName: string,
	AnimFolder: string,
	RigCandidates: { string },
	FallbackColor: Color3,
	IsUnderwater: boolean,
	SafeEntryPos: Vector3,
	Tier1: { Id: string, Title: string, Desc: string, Cooldown: number },
	Tier2: { Id: string, Title: string, Desc: string, Cooldown: number },
}

Reactor66Config.Zones = {
	Zone2_Boiler = {
		Id = "Zone2_Boiler",
		Order = 1,
		Title = "КОТЕЛЬНАЯ",
		ShortTitle = "01 КОТ.",
		DepthMeters = -32,
		LiftPrompt = "Лифт 1 • Котельная",
		MonsterName = "BoilerStalker66",
		AnimFolder = "BoilerStalker66Animations",
		RigCandidates = { "BoilerStalker66", "CabinMonster", "StationWatcher" },
		FallbackColor = Color3.fromRGB(82, 46, 36),
		IsUnderwater = false,
		SafeEntryPos = Vector3.new(1966, 238.5, 26),
		Tier1 = {
			Id = "BoilerHorn",
			Title = "ГУДОК + СБРОС ПАРА",
			Desc = "Убирает пар и отвлекает Кочегара на 7 с.",
			Cooldown = 18,
		},
		Tier2 = {
			Id = "BoilerBeaconBoost",
			Title = "МАЯКИ + НАПОР",
			Desc = "Подсвечивает все узлы и ускоряет ремонт на 15 с.",
			Cooldown = 28,
		},
	},
	Zone1_Cooling = {
		Id = "Zone1_Cooling",
		Order = 2,
		Title = "БАССЕЙН ОХЛАЖДЕНИЯ",
		ShortTitle = "02 ОХЛ.",
		DepthMeters = -64,
		LiftPrompt = "Лифт 2 • Охлаждение",
		MonsterName = "CoolantEel66",
		AnimFolder = "CoolantEel66Animations",
		RigCandidates = { "CoolantEel66" },
		FallbackColor = Color3.fromRGB(54, 86, 82),
		IsUnderwater = true,
		SafeEntryPos = Vector3.new(2000, 150.5, 26),
		Tier1 = {
			Id = "CoolingSonar",
			Title = "СОНАР + ПРОЖЕКТОР",
			Desc = "На 10 с пробивает подводную мглу и подсвечивает угря и стержни.",
			Cooldown = 18,
		},
		Tier2 = {
			Id = "CoolingShock",
			Title = "РАЗРЯД ПО ВОДЕ",
			Desc = "Через 2.5 с бьёт током в воде и оглушает угря на 8 с. Вылезай из воды или в карман!",
			Cooldown = 30,
		},
	},
	Zone3_Switchgear = {
		Id = "Zone3_Switchgear",
		Order = 3,
		Title = "ЭЛЕКТРОЩИТОВАЯ",
		ShortTitle = "03 ЩИТ.",
		DepthMeters = -96,
		LiftPrompt = "Лифт 3 • Электрощитовая",
		MonsterName = "Beacon66",
		AnimFolder = "Beacon66Animations",
		RigCandidates = { "Beacon66", "Archivist66", "StationWatcher" },
		FallbackColor = Color3.fromRGB(98, 62, 42),
		IsUnderwater = false,
		SafeEntryPos = Vector3.new(2034, 14.5, 26),
		Tier1 = {
			Id = "SwitchgearFlash",
			Title = "ВСПЫШКА ЛАМП",
			Desc = "Аварийный строб ослепляет Маяк на 6 с.",
			Cooldown = 20,
		},
		Tier2 = {
			Id = "SwitchgearPhaseAssist",
			Title = "ФАЗОВАЯ ПОДДЕРЖКА",
			Desc = "Расширяет сектор 50 Гц на 18 с и даёт точный пеленг Маяка.",
			Cooldown = 28,
		},
	},
} :: { [string]: ZoneMeta }

Reactor66Config.Lift = {
	BoardingSeconds = 4.0,
	DefaultDescentSeconds = 12.0,
	ReturnSeconds = 3.0,
	WipeEvacSeconds = 2.6,
}

Reactor66Config.Water = {
	SurfaceY = 5.75,
	SubmergeY = 4.3,
	UnderwaterFogEnd = 28,
	SonarFogEnd = 64,
	HeadlampRange = 26,
	ShockSlowSeconds = 2.5,
}

-- Contact times are in source seconds. VictimKill and Kill share the same clock.
Reactor66Config.Motion = {
	Beacon = {
		Peek = 1.8,
		Click = 92 / 60,
		RunStart = 0.5,
		WalkStride = 5.04,
		RunStride = 9.75,
		Grab = 0.45,
		Kill = 0.90,
		Charred = 2,
		Release = 2.30,
		Length = 3,
	},
	Boiler = { Kill = 10 / 30, Length = 1.8 },
	Eel = {
		Scale = 2,
		Mouth = 4.75, -- forward distance in bind studs, before Model:ScaleTo
		Radius = 1.08,
		BiteRadius = 2.45,
		StrikeRange = 18,
		Windup = 0.25,
		DashEnd = 0.49,
		BiteEnd = 0.55,
		Lunge = 0.8,
		Recovery = 2.2,
		Grab = 0.06,
		Kill = 10 / 30,
		Release = 0.96,
		Length = 1.5,
	},
}

Reactor66Config.Monsters = {
	Zone2_Boiler = {
		PatrolSpeed = 5.6,
		ChaseSpeed = 17.2,
		DetectRange = 62,
		HearingRange = 18,
		NoiseRange = 88,
		KillRange = 6.8,
		PeekDuration = 0,
		RunStartDuration = 0,
		RunStartSpeed = 17.2,
		StalkIdleSeconds = 11,
		OrbitMinDist = 42,
		OrbitMaxDist = 90,
	},
	Zone1_Cooling = {
		PatrolSpeed = 7.2,
		ChaseSpeed = 17.8,
		DetectRange = 54,
		HearingRange = 24,
		NoiseRange = 76,
		KillRange = 7.4,
		PeekDuration = 0,
		RunStartDuration = 0,
		RunStartSpeed = 17.8,
		StalkIdleSeconds = 9,
		OrbitMinDist = 42,
		OrbitMaxDist = 82,
	},
	Zone3_Switchgear = {
		PatrolSpeed = 6.8,
		ChaseSpeed = 18.5,
		DetectRange = 68,
		HearingRange = 20,
		NoiseRange = 96,
		KillRange = 6.8,
		PeekDuration = Reactor66Config.Motion.Beacon.Peek,
		RunStartDuration = Reactor66Config.Motion.Beacon.RunStart,
		RunStartSpeed = 15,
		StalkIdleSeconds = 10,
		OrbitMinDist = 42,
		OrbitMaxDist = 90,
	},
}

Reactor66Config.Tactile = {
	WheelTurns = 3.0,
	LeverPulls = 6,
	CoolingLatchClicks = 2,
	TurbineHoldSeconds = 3.2,
	TurbineGreenMin = 0.40,
	TurbineGreenMax = 0.66,
	BreakerSurges = 6,
	BreakerHoldSeconds = 1.0,
}

Reactor66Config.Rewards = {
	ZoneClearBonus = 25,
}

return Reactor66Config
