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
		SafeEntryPos = Vector3.new(1352, 8.5, 23),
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
		SafeEntryPos = Vector3.new(1400, 8.5, -14),
		Tier1 = {
			Id = "CoolingAirSonar",
			Title = "ВОЗДУХ + СОНАР",
			Desc = "Пополняет кислород до 100% и подсвечивает цели и угря.",
			Cooldown = 18,
		},
		Tier2 = {
			Id = "CoolingShock",
			Title = "РАЗРЯД ПО ВОДЕ",
			Desc = "Через 2.5 с бьёт током в воде и оглушает угря на 8 с. Прячься в карманах!",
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
		SafeEntryPos = Vector3.new(1448, 8.5, 23),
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
	OxygenDrainPerSec = 2.6,
	OxygenRefillPerSec = 48.0,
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
