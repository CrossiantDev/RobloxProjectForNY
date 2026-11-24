--!strict

local GameConfig = {
	PROJECT_NAME = "The Station #66",
	DISPLAY_TITLE_RU = "Станция 66: Ночная смена",
	MAX_PLAYERS = 4,
	ACT_COUNT = 3,

	-- Баланс выживания и монстра
	FROSTBITE_DURATION = 25,
	REVIVE_HOLD_DURATION = 3,
	PETARD_STUN_DURATION = 6,
	NOISE_ALERT_THRESHOLD = 100,
	NOISE_DECAY_PER_SECOND = 4,

	-- Боевые параметры монстра («Запоздавший Дежурный»)
	MONSTER_PATROL_SPEED = 10.5,
	MONSTER_INVESTIGATE_SPEED = 13.5,
	MONSTER_CHASE_SPEED = 16.5,
	MONSTER_VISION_RANGE = 56,
	MONSTER_ATTACK_RANGE = 7.2,
	MONSTER_ATTACK_DAMAGE = 35,
	MONSTER_ATTACK_COOLDOWN = 2.1,
	MONSTER_KNOCKBACK_SPEED = 56,
	MONSTER_KNOCKBACK_UP = 24,
	MONSTER_RAGDOLL_DURATION = 1.6,
	MONSTER_FINISHER_HP_THRESHOLD = 40,
	MONSTER_FINISHER_IMPACT_DELAY = 1.15,
	MONSTER_FINISHER_DURATION = 1.85,
	MONSTER_MEMORY_SECONDS = 5.5,

	-- Опциональные опубликованные AnimationId (если пусто — берутся локальные KeyframeSequence)
	MONSTER_ANIMATION_IDS = {
		Walk = "",
		Run = "",
		Attack = "",
		Recover = "",
		Finisher = "",
	},

	-- Настройки интеракции и камеры (разблокированы 1-е и 3-е лицо)
	PROMPT_MAX_DISTANCE = 9,
	CAMERA_MIN_ZOOM = 0.5,
	CAMERA_MAX_ZOOM = 12,
	STARTING_TOKENS = 20,

	-- Баланс предметов магазина
	FLASHLIGHT_MAX_BATTERY = 100,
	FLASHLIGHT_DRAIN_PER_SEC = 0.75,
	PRO_FLASHLIGHT_DRAIN_PER_SEC = 0.45,
	FIRECRACKER_STUN_RANGE = 45,
	FIRECRACKER_FUSE_SECONDS = 0.45,
	THERMOS_SPEED_MULTIPLIER = 1.25,
	THERMOS_DURATION_SECONDS = 12,
	BOILER_COLD_RATE_PER_SEC = 4.5,
	BOILER_WARM_DECAY_PER_SEC = 14,
	BOILER_COLD_SLOW_THRESHOLD = 70,
	BOILER_COLD_SLOW_MULTIPLIER = 0.75,
	DETECTOR_RADIO_MAX_RANGE = 140,

	-- Загруженные Decal ID картонных масок (assets/mask_variant1_drawn.png и assets/mask_variant2_pixel.png)
	FRIEND_MASK_TEXTURE_ID = "rbxassetid://95039548387378",
	FRIEND_MASK_ALT_TEXTURE_ID = "rbxassetid://70423259115856",
}

table.freeze(GameConfig)

return GameConfig
