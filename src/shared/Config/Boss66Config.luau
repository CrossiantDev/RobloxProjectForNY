--!strict
-- Boss "Дежурный №66" / fake finale (Finale_NewYearRoom -> shaft -> BossArena66) configuration.
-- All coordinates and timings live here so the server service and the client controller share them.

local Boss66Config = {}

Boss66Config.TeamSize = 3
Boss66Config.MaxGiftBoxes = 4

Boss66Config.Coordinates = {
	FinaleNewYearRoom = Vector3.new(-17, 6, -78),
	FinaleNewYearRoomSize = Vector3.new(32, 19, 30),
	ShaftTopY = 6,
	ShaftBottomY = -46,
	ShaftHeight = 44,
	BossArena = Vector3.new(-17, -50, -78),
	BossArenaFloorY = -50,
	BossArenaCeilingY = -8,
	BossArenaDiameter = 105,
	BossArenaHeight = 42,
	RealGiftRigStartY = -12,
	RealGiftRigEndY = -47.5,
}

Boss66Config.Scene = {
	MapName = "Map",
	FinaleRoomName = "Finale_NewYearRoom",
	ArenaName = "BossArena66",
	InteractablesName = "Interactables",
	Trapdoors = { "TrapdoorLeft", "TrapdoorRight" },
	TrapdoorSlide = 6,
	FakeGiftName = "FakeGift",
	FakeGiftPromptName = "FakeGiftPrompt",
	RealGiftRig = "RealGiftRig",
	BossRig = "DezhurnyBoss66",
	BossScreenPart = "BossScreenPart",
	ArenaWallScreenPrefix = "ArenaWallScreen_",
	ArenaWallScreens = {
		"ArenaWallScreen_1",
		"ArenaWallScreen_2",
		"ArenaWallScreen_3",
		"ArenaWallScreen_4",
		"ArenaWallScreen_5",
		"ArenaWallScreen_6",
	},
	CoverNames = { "Cover_1", "Cover_2", "Cover_3", "Cover_4", "Cover_5", "Cover_6" },
	PowerNodes = { "PowerNode_1", "PowerNode_2", "PowerNode_3" },
	RelayNames = { "RelayToggle_1", "RelayToggle_2", "RelayToggle_3" },
	FloorSegments = { "FloorSegment_A", "FloorSegment_B", "FloorSegment_C" },
	OverloadLever = "OverloadLever",
	FestivalLights = "FestivalLights",
}

export type PhaseDef = {
	Index: number,
	Title: string,
	HpStart: number,
	HpEnd: number,
	NodesRequired: number,
	RequiresRelayReset: boolean,
	AttackInterval: number,
	AttackPattern: { string },
	IntroLine: string,
}

Boss66Config.Phases = {
	{
		Index = 1,
		Title = "Регламент",
		HpStart = 100,
		HpEnd = 66,
		NodesRequired = 2,
		RequiresRelayReset = false,
		AttackInterval = 6.5,
		AttackPattern = { "ScanSweep", "TentacleSlam" },
		IntroLine = "Дежурный №66 заражён импортным американским вирусом с дискеты США-99. Смена не сдана — смена захвачена!",
	},
	{
		Index = 2,
		Title = "Сбой 64 КБ",
		HpStart = 66,
		HpEnd = 33,
		NodesRequired = 2,
		RequiresRelayReset = true,
		AttackInterval = 5.5,
		AttackPattern = { "TentacleSlam", "TentacleSlam", "SectorSurge" },
		IntroLine = "ОШИБКА: ИМПОРТНЫЙ ВИРУС. ДИСКЕТА США-99 требует ещё данных. Сбросьте реле и включите два энергоузла.",
	},
	{
		Index = 3,
		Title = "Вечная смена",
		HpStart = 33,
		HpEnd = 0,
		NodesRequired = 3,
		RequiresRelayReset = false,
		AttackInterval = 4.6,
		AttackPattern = { "ScanSweep", "TentacleSlam", "SectorSurge" },
		IntroLine = "Вечная смена! Все три энергоузла — и жмите: АНТИВИРУС ГОСТ-99 · СБРОС 2027.",
	},
} :: { PhaseDef }

Boss66Config.Attacks = {
	ScanSweep = {
		TelegraphSeconds = 1.0,
		DurationSeconds = 2.2,
	},
	TentacleSlam = {
		TelegraphSeconds = 1.4,
		DurationSeconds = 2.0,
		Radius = 11,
	},
	SectorSurge = {
		TelegraphSeconds = 1.8,
		DurationSeconds = 2.4,
	},
}

Boss66Config.Overload = {
	StunSeconds = 3.5,
	HpDamage = 34,
	PowerNodesRequired = { 2, 2, 3 },
	Phase3HoldWindowSeconds = 14,
	Phase3TeamSyncSeconds = 2.0,
	ActionCooldownSeconds = 0.2,
	NodeCooldownSeconds = 0.75,
	RelayDebounceSeconds = 0.6,
	PromptReach = 14,
}

Boss66Config.Trap = {
	LineDelaySeconds = 0.5,
	DoorsOpenSeconds = 0.8,
	FallSeconds = 1.2,
	LandedHeightAboveFloor = 5,
	PromptCooldownSeconds = 1.0,
}

Boss66Config.Victory = {
	DefeatShutdownSeconds = 4.0,
	Reboot2027Seconds = 3.2,
	SilenceSeconds = 2.0,
}

Boss66Config.Progress = {
	TeamWipeResetDelaySeconds = 2.0,
	RigDescentSeconds = 6.0,
	CelebrationFireworkInterval = 3.2,
}

Boss66Config.Prompts = {
	PowerNodeAction = "Включить энергоузел",
	PowerNodeObject = "Энергоузел",
	PowerNodeHold = 1.5,
	PowerNodeRange = 12,
	RelayAction = "Переключить реле",
	RelayObject = "Реле",
	RelayHold = 0.1,
	RelayRange = 11,
	OverloadAction = "Дёрнуть рубильник",
	OverloadObject = "Рубильник перегрузки",
	OverloadHold = 0.8,
	FinalButtonObject = "Дежурный №66",
	FinalButtonHold = 1.2,
	LeverRange = 12,
	FakeGiftAction = "Открыть подарок",
	FakeGiftObject = "Подарок под ёлкой",
	FakeGiftHold = 0.6,
	FakeGiftRange = 9,
}

Boss66Config.Texts = {
	FinalButton = "АНТИВИРУС ГОСТ-99 · СБРОС 2027",
	TrapReveal = "Ещё рано радоваться...",
	VirusReveal = "Импортный американский вирус с дискеты США-99 перехватил управление. Держитесь, товарищи!",
	OverloadLine = "Перегрузка! Реле выбивает, катушки искрят...",
	PhaseReset = "Вся команда обморожена! Дежурный откатывает только текущую фазу.",
	Phase3WindowExpired = "Окно удержания 14 секунд истекло — энергоузлы сброшены!",
	FinalButtonHint = "Все энергоузлы замкнуты! Жмите: АНТИВИРУС ГОСТ-99 · СБРОС 2027!",
	RebootApology = "Простите, товарищи... Импортная американская дискета США-99 чуть не сорвала смену. Вирус удалён. С Новым 2027 годом!",
	AllGiftsOpened = "Все подарки открыты! С Новым 2027 годом!",
	GlitchLines = {
		"ОШИБКА: ИМПОРТНЫЙ ВИРУС",
		"ДИСКЕТА США-99",
		"СБОЙ 64 КБ",
	},
	ScreenModes = {
		Smug = "Smug",
		Angry = "Angry",
		Glitch = "Glitch",
		Overloaded = "Overloaded",
		Happy2027 = "Happy2027",
	},
}

return Boss66Config
