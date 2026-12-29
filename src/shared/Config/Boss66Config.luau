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

Boss66Config.TrueFinale = {
	RoomName = "TrueFinaleRoom",
	ZoneName = "Zone_TrueFinale",
	Center = Vector3.new(-420, 40, -78),
	FloorY = 40,
	GiftSlotPrefix = "TrueGiftSlot_",
	SummaryBoardName = "TrueSummaryBoard",
	SpawnPrefix = "TrueSpawn_",
	FireworkOrigin = Vector3.new(-420, 52, -118),
	SnowOrigin = Vector3.new(-420, 62, -112),
	TransitionFadeSeconds = 0.65,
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
	ScreenSpriteRectSize = Vector2.new(68, 54),
	ScreenSpriteOffset = Vector2.new(14, 18),
}

export type AttackMountDef = {
	Name: string,
	FallbackPosition: Vector3,
	Sector: number?,
}

-- Physical grounded attack origins in BossArena66 (center (-17, -50, -78), floor Y=-50).
-- Server prefers live scene instances by Name and falls back to FallbackPosition if not imported yet.
Boss66Config.AttackMounts = {
	BossCloseZThreshold = -82,
	FloorHatches = {
		{ Name = "FloorHatch_1", FallbackPosition = Vector3.new(-8.2, -50.0, -93.0), Sector = 1 },
		{ Name = "FloorHatch_2", FallbackPosition = Vector3.new(1.4, -50.0, -74.0), Sector = 1 },
		{ Name = "FloorHatch_3", FallbackPosition = Vector3.new(-25.8, -50.0, -93.0), Sector = 2 },
		{ Name = "FloorHatch_4", FallbackPosition = Vector3.new(-35.4, -50.0, -74.0), Sector = 2 },
		{ Name = "FloorHatch_5", FallbackPosition = Vector3.new(-25.8, -50.0, -63.0), Sector = 3 },
		{ Name = "FloorHatch_6", FallbackPosition = Vector3.new(-8.2, -50.0, -63.0), Sector = 3 },
	} :: { AttackMountDef },
	WallHatches = {
		{
			Name = "WallHatch_1",
			FallbackPosition = Vector3.new(-49.2441, -36.55, -110.2441),
			Sector = 2,
		},
		{ Name = "WallHatch_2", FallbackPosition = Vector3.new(-62.6, -36.55, -78.0), Sector = 2 },
		{
			Name = "WallHatch_3",
			FallbackPosition = Vector3.new(-49.2441, -36.55, -45.7559),
			Sector = 3,
		},
		{
			Name = "WallHatch_4",
			FallbackPosition = Vector3.new(15.2441, -36.55, -45.7559),
			Sector = 3,
		},
		{ Name = "WallHatch_5", FallbackPosition = Vector3.new(28.6, -36.55, -78.0), Sector = 1 },
		{
			Name = "WallHatch_6",
			FallbackPosition = Vector3.new(15.2441, -36.55, -110.244),
			Sector = 1,
		},
	} :: { AttackMountDef },
	TurretMounts = {
		{
			Name = "TurretMount_1",
			FallbackPosition = Vector3.new(-17.0, -17.0, -94.95),
			Sector = 1,
		},
		{ Name = "TurretMount_2", FallbackPosition = Vector3.new(-0.05, -17.0, -78.0), Sector = 1 },
		{
			Name = "TurretMount_3",
			FallbackPosition = Vector3.new(-17.0, -17.0, -61.05),
			Sector = 3,
		},
		{
			Name = "TurretMount_4",
			FallbackPosition = Vector3.new(-33.95, -17.0, -78.0),
			Sector = 2,
		},
	} :: { AttackMountDef },
	SurgeSockets = {
		{ Name = "SurgeSocket_A", FallbackPosition = Vector3.new(9.15, -50.0, -93.1), Sector = 1 },
		{
			Name = "SurgeSocket_B",
			FallbackPosition = Vector3.new(-43.15, -50.0, -93.1),
			Sector = 2,
		},
		{ Name = "SurgeSocket_C", FallbackPosition = Vector3.new(-17.0, -50.0, -48.4), Sector = 3 },
	} :: { AttackMountDef },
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
		AttackInterval = 5.2,
		AttackPattern = { "TentacleSlam", "ScanSweep" },
		IntroLine = "Дежурный №66 заражён импортным американским вирусом с дискеты США-99. Смена не сдана — смена захвачена!",
	},
	{
		Index = 2,
		Title = "Сбой 64 КБ",
		HpStart = 66,
		HpEnd = 33,
		NodesRequired = 3,
		RequiresRelayReset = true,
		AttackInterval = 4.6,
		AttackPattern = { "TentacleSlam", "SectorSurge", "TentacleSlam" },
		IntroLine = "ОШИБКА: ИМПОРТНЫЙ ВИРУС. ДИСКЕТА США-99 требует ещё данных. Сбросьте реле и включите три энергоузла.",
	},
	{
		Index = 3,
		Title = "Вечная смена",
		HpStart = 33,
		HpEnd = 0,
		NodesRequired = 3,
		RequiresRelayReset = false,
		AttackInterval = 4.0,
		AttackPattern = { "TentacleSlam", "ScanSweep", "SectorSurge" },
		IntroLine = "Вечная смена! Все три энергоузла — и жмите: АНТИВИРУС ГОСТ-99 · СБРОС 2027.",
	},
} :: { PhaseDef }

Boss66Config.Attacks = {
	ScanSweep = {
		TelegraphSeconds = 1.0,
		SweepEnd = 3.2,
		Retract = 3.6,
		DurationSeconds = 4,
		AdapterDrop = 4.36,
		LensOffset = 0.214,
	},
	TentacleSlam = {
		TelegraphSeconds = 1.4,
		DurationSeconds = 2.0,
		Radius = 11.5,
	},
	FloorHammer = {
		TelegraphSeconds = 1.4,
		DurationSeconds = 3.2,
		DeckHeight = 0.163,
		Reach = 4.89877,
		Radius = 11.5,
		KnockbackHorizontal = 64,
		KnockbackUp = 28,
	},
	WallBlade = {
		TelegraphSeconds = 1.4,
		DurationSeconds = 3.0,
		LowerSeconds = 0.4,
		RaiseAt = 2.7,
		WorkingHeight = 4.5,
		HeightTolerance = 3,
		-- Frames 36..44: Drive01 + distributed bend, Knuckle yaw (weapons.py).
		SwipeStart = 36 / 30,
		SwipeEnd = 44 / 30,
		SwipeYaw = { -67.5, -65.5, -58, -45, -28, -9, 12, 41, 67.5 },
		EdgeReach = 11.955,
		Range = 13.5,
		ArcHalfAngleDeg = 68,
		SwipeKnockback = 52,
		SwipeUp = 22,
	},
	ClawGrabThrow = {
		-- The Studio marker rounds to frame 25; the source grab is at 25.5.
		-- PreTelegraphSeconds gives mobile players a fair 1.20s total warning before grab frame 25.5.
		PreTelegraphSeconds = 0.35,
		TelegraphSeconds = 0.85,
		ThrowAt = 1.5,
		GripOffset = 0.85,
		CaptureSeconds = 0.14,
		DurationSeconds = 2.6,
		GrabRadius = 9.5,
		ThrowHorizontal = 76,
		ThrowUp = 34,
		-- Sources: assets/boss66/model/manifest.json and ClawGrabThrow.json.
		FallbackPivot = Vector3.new(-17, -8, -100),
		FallbackGrab = Vector3.new(10.88, -40.5444, -17),
		FallbackRelease = Vector3.new(7.9329, -21.7983, -18.7823),
		InwardBias = 0.15,
	},
	SectorSurge = {
		Peak = 1.5,
		TelegraphSeconds = 1.8,
		DurationSeconds = 2.4,
		PylonDuration = 2.8,
		-- Grille vertices from arena/build.py (Blender +Y maps to world -Z).
		InnerRadius = 9.54,
		OuterRadius = 35,
		HalfAngle = 60,
		HeightTolerance = 8,
	},
}

Boss66Config.Overload = {
	StunSeconds = 3.5,
	HpDamage = 34,
	PowerNodesRequired = { 2, 3, 3 },
	FirstAttackDelaySeconds = 1.6,
	Phase3HoldWindowSeconds = 14,
	Phase3TeamSyncSeconds = 6.0,
	Phase3AliveMarginSeconds = 1.0,
	Phase3SoloBaseMarginSeconds = 5.0,
	Phase3PostSyncHoldSeconds = 10.0,
	ActionCooldownSeconds = 0.2,
	NodeCooldownSeconds = 0.75,
	RelayDebounceSeconds = 0.6,
	PromptReach = 14,
}

Boss66Config.Trap = {
	LineDelaySeconds = 0.5,
	DoorsOpenSeconds = 0.8,
	FallSeconds = 1.2,
	ShaftSlotOffset = 1.85,
	LandingRadius = 8,
	MatHeight = 0.2,
	RootHeight = 3,
	EntryFraction = 0.12,
	PromptCooldownSeconds = 1.0,
}

Boss66Config.Cutscene = {
	Duration = 7.8,
	TotalDuration = 10.5,
	FakeGift = Vector3.new(-17, 6.01, -78),
	AnimationsFolder = "Boss66CutsceneAnimations",
	ActiveAttribute = "Boss66CutsceneActive",
	RootHeight = 3,
	SlotClips = { "FakeGift_Slot1", "FakeGift_Slot2", "FakeGift_Slot3" },
	Markers = {
		Tug1 = 1.4,
		Tug2 = 2.7,
		RedGlitch = 4.2,
		LockClank = 7.2,
		TrapOpen = 7.8,
	},
	Slots = {
		{
			Name = "Slot1_Opener",
			Clip = "FakeGift_Slot1",
			Offset = Vector3.new(0, 0, 3.3),
			CFrame = CFrame.new(-17, 6.01, -74.7, 1, 0, 0, 0, 1, 0, 0, 0, 1),
		},
		{
			Name = "Slot2_Left",
			Clip = "FakeGift_Slot2",
			Offset = Vector3.new(-3.168, 0, 0.924),
			CFrame = CFrame.new(-20.168, 6.01, -77.076, 0.28, 0, -0.96, 0, 1, 0, 0.96, 0, 0.28),
		},
		{
			Name = "Slot3_Right",
			Clip = "FakeGift_Slot3",
			Offset = Vector3.new(3.168, 0, 0.924),
			CFrame = CFrame.new(-13.832, 6.01, -77.076, 0.28, 0, 0.96, 0, 1, 0, -0.96, 0, 0.28),
		},
	} :: { { Name: string, Clip: string, Offset: Vector3, CFrame: CFrame } },
	Beats = {
		{
			Beat = 1,
			Start = 0,
			End = 4.2,
			Voice = "F_FK05",
			Action = "Gather",
			CameraKeyframes = {
				{
					Time = 0,
					CFrame = CFrame.new(
						-22,
						12,
						-88,
						-0.910366477,
						0.109020931,
						-0.399183308,
						0,
						0.964670053,
						0.263460983,
						0.413802944,
						0.239846047,
						-0.878203278
					),
					Fov = 48,
					Cut = true,
				},
				{
					Time = 1.4,
					CFrame = CFrame.new(
						-20,
						10.6,
						-86,
						-0.941741912,
						0.077078115,
						-0.327385302,
						0,
						0.973386482,
						0.229169712,
						0.336336397,
						0.215818722,
						-0.916678846
					),
					Fov = 45,
					Cut = false,
				},
				{
					Time = 2.7,
					CFrame = CFrame.new(
						-17.8,
						10,
						-85,
						-0.993883735,
						0.022390903,
						-0.108137734,
						0,
						0.979228825,
						0.20275825,
						0.110431526,
						0.201518127,
						-0.973239602
					),
					Fov = 43,
					Cut = false,
				},
				{
					Time = 4.2,
					CFrame = CFrame.new(
						-16,
						10,
						-85,
						-0.99099243,
						-0.026374148,
						0.131295115,
						0,
						0.980415006,
						0.196942672,
						-0.133917896,
						0.195168697,
						-0.97158385
					),
					Fov = 43,
					Cut = false,
				},
			},
		},
		{
			Beat = 2,
			Start = 4.2,
			End = 7.8,
			Voice = "F_FK06",
			Action = "Alarm",
			CameraKeyframes = {
				{
					Time = 4.2,
					CFrame = CFrame.new(
						-14,
						8,
						-86,
						-0.948683298,
						0.036422643,
						0.31412321,
						0,
						0.99334481,
						-0.11517851,
						-0.316227766,
						-0.109267929,
						-0.94236963
					),
					Fov = 51,
					Cut = true,
				},
				{
					Time = 4.8,
					CFrame = CFrame.new(
						-14.5,
						8,
						-86,
						-0.96351791,
						0.05603648,
						0.261711961,
						0,
						0.977836583,
						-0.209369569,
						-0.267643864,
						-0.201731329,
						-0.942163061
					),
					Fov = 49,
					Cut = false,
				},
				{
					Time = 7.2,
					CFrame = CFrame.new(
						-18,
						8.8,
						-86,
						-0.993883735,
						-0.014507319,
						-0.10947447,
						0,
						0.991333491,
						-0.131369364,
						0.110431526,
						-0.130565874,
						-0.985270232
					),
					Fov = 47,
					Cut = false,
				},
				{
					Time = 7.8,
					CFrame = CFrame.new(
						-19,
						12,
						-87,
						-0.980580676,
						0.071611487,
						-0.182574186,
						0,
						0.930949336,
						0.365148372,
						0.196116135,
						0.358057437,
						-0.912870929
					),
					Fov = 55,
					Cut = false,
				},
			},
		},
		{
			Beat = 3,
			Start = 7.8,
			End = 10.5,
			Voice = nil,
			Action = "TrapdoorDrop",
			CameraKeyframes = {
				{
					Time = 7.8,
					CFrame = CFrame.new(
						-17,
						19,
						-81,
						-1,
						0,
						0,
						0,
						0.294085849,
						0.955779009,
						0,
						0.955779009,
						-0.294085849
					),
					Fov = 59,
					Cut = true,
				},
				{
					Time = 8.4,
					CFrame = CFrame.new(
						-17,
						15,
						-80,
						-1,
						0,
						0,
						0,
						0.224859507,
						0.974391196,
						0,
						0.974391196,
						-0.224859507
					),
					Fov = 55,
					Cut = false,
				},
				{
					Time = 8.8,
					CFrame = CFrame.new(
						-17,
						11,
						-79,
						-1,
						0,
						0,
						0,
						0.104684785,
						0.994505453,
						0,
						0.994505453,
						-0.104684785
					),
					Fov = 48,
					Cut = false,
				},
				{
					Time = 8.9,
					CFrame = CFrame.new(
						-21,
						-20,
						-89,
						-0.948683298,
						-0.169030851,
						-0.267261242,
						0,
						0.845154255,
						-0.534522484,
						0.316227766,
						-0.507092553,
						-0.801783726
					),
					Fov = 58,
					Cut = true,
				},
				{
					Time = 9.3,
					CFrame = CFrame.new(
						-20,
						-34,
						-90,
						-0.974391196,
						-0.064575887,
						-0.215387448,
						0,
						0.957875656,
						-0.287183263,
						0.224859507,
						-0.279828843,
						-0.933345606
					),
					Fov = 56,
					Cut = false,
				},
				{
					Time = 9.6,
					CFrame = CFrame.new(
						-19,
						-46,
						-90,
						-0.988371698,
						0.011527425,
						-0.151619609,
						0,
						0.997122296,
						0.075809804,
						0.152057184,
						0.074928265,
						-0.985527457
					),
					Fov = 54,
					Cut = false,
				},
				{
					Time = 9.7,
					CFrame = CFrame.new(
						-19,
						-46.4,
						-90,
						-0.988371698,
						0.013815454,
						-0.151428269,
						0,
						0.995863953,
						0.090856961,
						0.152057184,
						0.089800449,
						-0.984283746
					),
					Fov = 54,
					Cut = false,
				},
				{
					Time = 10.5,
					CFrame = CFrame.new(
						-17,
						-45,
						-89,
						-1,
						0,
						0,
						0,
						0.986393924,
						0.164398987,
						0,
						0.164398987,
						-0.986393924
					),
					Fov = 49,
					Cut = false,
				},
			},
		},
	} :: {
		{
			Beat: number,
			Start: number,
			End: number,
			Voice: string?,
			Action: string,
			CameraKeyframes: { { Time: number, CFrame: CFrame, Fov: number, Cut: boolean } },
		}
	},
	Drop = {
		Start = 7.8,
		FloorY = { 6.01, -50 },
		FallClip = "ShaftFall",
		FallStart = 8.4,
		LandClip = "ShaftLand",
		LandStart = 9.6,
	},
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
	PowerNodeHold = 1.8,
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

Boss66Config.VoiceTiming = {
	IntroLine1At = 0.0,
	IntroLine2At = 5.45,
	IntroUnlockAt = 9.85,
	Phase1To2DezhurnyAt = 2.85,
	Phase1To2FirstAttackDelay = 3.6,
	Phase2QuietLineDelay = 14.0,
	Phase2To3VirusHijackAt = 5.65,
	Phase2To3UnlockAt = 12.1,
	Phase2To3FirstAttackDelay = 3.2,
	WipeRecoverDelay = 4.6,
}

Boss66Config.Texts = {
	FinalButton = "АНТИВИРУС ГОСТ-99 · СБРОС 2027",
	TrapReveal = "Ещё рано радоваться...",
	VirusReveal = "Импортный американский вирус с дискеты США-99 перехватил управление. Держитесь, товарищи!",
	OverloadLine = "Перегрузка! Реле выбивает, катушки искрят...",
	PhaseReset = "Вся команда обморожена! Дежурный откатывает только текущую фазу.",
	Phase3WindowExpired = "Окно удержания истекло — энергоузлы сброшены!",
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
		Virus = "Virus",
		Dezhurny = "Dezhurny",
		Overloaded = "Overloaded",
		Happy2027 = "Happy2027",
	},
}

return Boss66Config
