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

	-- Мобильные настройки интеракции и камеры
	PROMPT_MAX_DISTANCE = 9,
	CAMERA_MIN_ZOOM = 4,
	CAMERA_MAX_ZOOM = 10,
	STARTING_TOKENS = 20,
}

table.freeze(GameConfig)

return GameConfig
