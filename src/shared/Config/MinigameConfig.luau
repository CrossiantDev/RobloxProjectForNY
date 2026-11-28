--!strict

local GameTypes = require(script.Parent.Parent.Types.GameTypes)

export type MinigameDefinition = GameTypes.MinigameDefinition
export type MinigameId = GameTypes.MinigameId

local MinigameConfig = {}

MinigameConfig.Definitions = {
	Sorting = {
		Id = "Sorting" :: MinigameId,
		Title = "Сортировка посылок",
		Description = "Раскладывай целые коробки по символам и сбрасывай дрожащий брак в утиль.",
		WingName = "Wing1_Sorting",
		UnlockedAtAct = 1 :: GameTypes.ActId,
		DurationSeconds = 75,
		BaseReward = 35,
		FailureNoisePenalty = 25,
		MinPlayersRequired = 1,
	},
	FuseBox = {
		Id = "FuseBox" :: MinigameId,
		Title = "Калибровка щитка",
		Description = "Повтори короткий световой код на рубильниках, пока команда держит коридор.",
		WingName = "Wing2_Boiler",
		UnlockedAtAct = 1 :: GameTypes.ActId,
		DurationSeconds = 60,
		BaseReward = 40,
		FailureNoisePenalty = 35,
		MinPlayersRequired = 1,
	},
	Boiler = {
		Id = "Boiler" :: MinigameId,
		Title = "Топка котла",
		Description = "Носи уголь в котёл в условиях холода и не роняй пустые вагонетки.",
		WingName = "Wing2_Boiler",
		UnlockedAtAct = 2 :: GameTypes.ActId,
		DurationSeconds = 85,
		BaseReward = 55,
		FailureNoisePenalty = 30,
		MinPlayersRequired = 1,
	},
	RadioTower = {
		Id = "RadioTower" :: MinigameId,
		Title = "Запуск радиовышки",
		Description = "Удерживай точки питания по сигналу на экране, пока Дежурный бродит в вестибюле.",
		WingName = "Wing3_Archive",
		UnlockedAtAct = 3 :: GameTypes.ActId,
		DurationSeconds = 90,
		BaseReward = 110,
		FailureNoisePenalty = 45,
		MinPlayersRequired = 1,
	},
} :: { [MinigameId]: MinigameDefinition }

MinigameConfig.Warehouse = {
	TargetDeliveries = 3,
	CodeLength = 3,
	CodeVisibleSeconds = 10,
	DecryptGridSize = 9,
	DecryptTapsRequired = 5,
	DecryptLitSeconds = 1.0,
	DecryptOffSeconds = 0.28,
	DecryptRedChance = 0.35,
	ClampsRequired = 3,
	DecoyCooldownSeconds = 14,
	GateToggleCooldownSeconds = 0.5,
	WrongCodeNoise = 55,
	ClampMissNoise = 65,
	ClampHitNoise = 15,
	CarryWalkSpeed = 14.5,
	DefaultWalkSpeed = 16,
	RewardTokens = 75,
	LossBaseTokens = 10,
	LossTokensPerDelivery = 15,
	MaxInteractDistance = 14,
}

MinigameConfig.Cabin = {
	-- Общее время раунда
	DurationSeconds = 120,
	-- Максимум досок на окно (4 горизонтальных + 2 крест-накрест)
	MaxWindowBoards = 6,
	-- Тепло при старте: немного ниже центра, чтобы сразу давило
	StartingHeat = 60,
	-- Базовая скорость охлаждения (в секунду)
	BaseHeatDecayPerSec = 1.0,
	-- Дополнительный штраф за каждого игрока снаружи
	ExtraHeatDecayPerPlayer = 0.18,
	-- Прирост тепла от одного полена
	WoodHeatGain = 32,
	-- Порог «холодно» — ниже него игроки мёрзнут (при потухшей или почти пустой печке)
	ColdHeatThreshold = 5,
	-- Интервал удара монстра по окну (сек): 6 досок × 3.2 с ≈ 19 с на пролом
	BaseMonsterStrikeInterval = 3.2,
	-- В панике (последние PanicRemainingSeconds) удары быстрее
	PanicMonsterStrikeInterval = 2.0,
	PanicRemainingSeconds = 35,
	-- Задержка перед тем как монстр ворвётся через пробитое окно
	BreachDelaySeconds = 2.0,
	-- Скорость взаимодействий — чуть быстрее для мобильных пальцев
	GatherWoodHoldSeconds = 0.65,
	RepairBoardHoldSeconds = 0.65,
	FurnaceFeedHoldSeconds = 0.4,
	-- Запас дров внутри дома в начале раунда
	BaseIndoorWood = 4,
	-- 2-й этаж: сухие дрова на чердаке и сбои рации
	DryWoodHeatGain = 40,
	AtticWoodCooldownSeconds = 5,
	AtticWoodHoldSeconds = 0.55,
	RadioFirstFailureElapsed = 28,
	RadioNextFailureDelay = 38,
	RadioMaxFailuresPerRound = 2,
	RadioFixHoldSeconds = 0.85,
	RadioOfflineTimerScale = 0.2,
	-- Наказание за потухшую печь
	FurnaceOutTimerScale = 0.5,
	FurnaceOutColdRateMult = 1.45,
	-- Ротация окон и тактика ИИ (монстр дожимает окно до пролома, а не уходит через 2 удара)
	WindowMinStrikesPerVisit = 5,
	WindowMaxStrikesPerVisit = 6,
	WindowRelocateHoldBoards = 5,
	WindowRepairSwitchThreshold = 5,
	WindowApproachTimeoutSeconds = 14,
	WindowsByPlayerCount = {
		[1] = 3,
		[2] = 4,
		[3] = 5,
		[4] = 6,
	},
	RewardTokens = 100,
	LossBaseTokens = 15,
	LossSecondsPerToken = 5,
	LossTokensPerAction = 3,
	LossActionBonusCap = 35,
	MaxInteractDistance = 14,
}

MinigameConfig.Archive = {
	CluesCount = 4,
	SearchHoldSeconds = 0.75,
	LockerHoldSeconds = 0.35,
	MaxHideSeconds = 14.0,
	CrouchWalkSpeed = 8.5,
	NormalWalkSpeed = 16.0,
	WalkHearRange = 36,
	SprintHearRange = 52,
	ClueNoiseRange = 46,
	LockerNoiseRange = 28,
	WrongCodeNoiseRange = 130,
	BumpDetectRange = 4.6,
	MonsterPatrolSpeed = 9.8,
	MonsterInvestigateSpeed = 14.8,
	MonsterHuntSpeed = 17.2,
	RewardTokens = 95,
	LossBaseTokens = 12,
	LossTokensPerClue = 14,
}

MinigameConfig.RadioTower = {
	StartX = 1035,
	Station1X = 1440,
	Station2X = 1840,
	TowerDockX = 2192,
	PushRadius = 18,
	BasePushSpeed = 10.5,
	SpeedMultipliersByPushers = {
		[1] = 1.0,
		[2] = 1.38,
		[3] = 1.72,
		[4] = 2.05,
	},
	StationHoldSeconds = 12,
	TowerChargeSeconds = 48,
	EmpChargeSeconds = 22,
	EmpRadius = 38,
	EmpStunSeconds = 5.5,
	EmpPushSpeed = 48,
	EmpInteractRadius = 24,
	MaxHordeAlive = 5,
	HordeSpawnInterval = 7.5,
	DefenseHordeInterval = 5.5,
	RewardTokens = 110,
	LossBaseTokens = 15,
	LossSegmentTokens = 18,
}

function MinigameConfig.Get(id: MinigameId): MinigameDefinition?
	return MinigameConfig.Definitions[id]
end

return MinigameConfig
