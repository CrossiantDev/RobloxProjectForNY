--!strict
-- Все числа баланса реворка «Радиовышки». Значения по умолчанию.
-- Приоритет: атрибуты Bal_RT_* > значения по умолчанию.

local Tuning = {}

-- A lone operator has no second player to cover repairs or revive them.
Tuning.Solo = {
	HordeHitInterval = 3,
	HordeDamageCap = 7,
	HealthPerBeat = 2,
	HealthPerTune = 10,
}

Tuning.Pump = {
	BeatInterval = 0.8, -- сек (= 2 доли при 150 BPM)
	PerfectWindow = 0.11, -- чуть дружелюбнее для сенсорного экрана
	GoodWindow = 0.24,
	ScorePerfect = 1.0,
	ScoreGood = 0.7,
	ScoreMiss = 0,
	DriveBeats = 4,
	PerPumperSpeed = 7.5, -- studs/s при Drive = 1
	SoloPerPumperSpeed = 11.5, -- соло-баланс чтобы забег укладывался в 5–7 мин
	SyncBonus = 1.25,
	Acceleration = 5,
	Deceleration = 4.5,
	MaxInputRewind = 0.35,
	HandleReach = 8,
	ReleaseDistance = 9,
	MissStreakHint = 4,
	IdleHintAfter = 8,
}

Tuning.Cart = {
	SpeedMulNoFuse = 0.35,
	SpeedMulWireCut = 0.6,
	SpeedMulStowaway = 0.5,
	SpeedMulClimb = 0.85,
	MaxSpeed = 19,
}

Tuning.Fuse = {
	Slots = 3,
	StartCount = 2,
	SecondsPerFuse = 45,
	BoothStock = 1,
	BoothStockDachas = 2,
	BoothRestock = 25,
	InsertHold = 0.5,
	TakeFromCartHold = 0.9,
	CarryWalkSpeedMul = 0.88,
	DroppedLifetime = 30,
}

Tuning.Emp = {
	ControlDistance = 22,
	MaxCharge = 100,
	MinToFire = 25,
	ChargePerfect = 4.0,
	ChargeGood = 2.0,
	ChargePerKill = 8,
	PassiveChargePerSec = 1.5, -- лёгкая подзарядка, чтобы не застревать
	KillChargeRadius = 60,
	Tiers = {
		{ Name = "Weak", From = 25, Radius = 18, Damage = 40, Stun = 2.2 },
		{ Name = "Mid", From = 60, Radius = 28, Damage = 75, Stun = 3.5 },
		{ Name = "Full", From = 100, Radius = 40, Damage = 9999, Stun = 0 },
	},
	FullOverheat = 3,
	FullClearsRubbleRadius = 38,
	PlayerKnockbackRadius = 6,
	PlayerKnockbackForce = 45,
	FinalRadiusMul = 1.3,
}

Tuning.Wire = {
	CutTime = 3,
	InterruptDamage = 20,
	RepairHold = 2.0,
	RepairDistance = 9,
}

Tuning.Tunnel = {
	FlashlightRange = 40,
	FlashlightAngle = 52,
	BreakerHold = 0.8,
	GateOpenTime = 8,
	LightsFlickerTime = 0.6,
}

Tuning.Switch = {
	Countdown = 12,
	DefaultBranch = "Long",
}

Tuning.Bridge = {
	ClimbTime = 1.5,
}

Tuning.Rubble = {
	PieceHold = 2.5,
	EscalateAfter = 30,
}

Tuning.Stowaway = {
	Health = 60,
	SwipeInterval = 2.5,
	SwipeDamage = 10,
}

Tuning.Final = {
	SignalSeconds = 48, -- полная зарядка при 3 настроенных антеннах
	FreqMin = 88.0,
	FreqMax = 108.0,
	BandWidth = 1.8, -- МГц (удобно на телефоне)
	BandWobble = 1.1,
	BandPeriod = 6.5,
	NeedleMaxSpeed = 6.5,
	NeedleAccel = 20,
	TuneFillTime = 2.0,
	TuneDrainPerSec = 0.25,
	HoldSeconds = { [1] = 28, [2] = 18, [3] = 12 }, -- 1 игрок дольше держит антенну, чтобы успеть настроить все 3
	RetuneStart = 0.5,
	ArchiveDetuneTime = 2.5,
	KickOutDamage = 20,
	StateSendRate = 10,
	PressureBySignal = {
		{ Below = 0.33, Pressure = 1 },
		{ Below = 0.66, Pressure = 2 },
		{ Below = 1.01, Pressure = 3 },
	},
	HintSignalMid = 0.5,
	HintSignalHigh = 0.9,
}

Tuning.Monsters = {
	StationWatcher = {
		Health = 60,
		Speed = 20,
		Damage = 25,
		AttackRange = 4.5,
		AttackCooldown = 1.4,
		ViewDistance = 68,
		ViewDot = 0.78, -- cos(~39°)
		LampCone = { Range = 50, Angle = 38 },
	},
	CabinMonster = {
		Health = 90,
		Speed = 12.5,
		WindupRange = 16,
		Windup = 0.9,
		AimLockAt = 0.6,
		DashSpeed = 48,
		DashTime = 0.45,
		DashHitRadius = 3.5,
		DashDamage = 30,
		DashKnockback = 42,
		RecoverStun = 1.6,
		RecoverDamageMul = 1.5,
		Cooldown = 3.2,
	},
	ArchiveMonster = {
		Health = 70,
		Speed = 13.5,
		SelfDefenseRange = 6,
		SwipeDamage = 10,
		RetargetInterval = 0.3,
	},
}

Tuning.Director = {
	Levels = {
		[0] = { Interval = math.huge, MaxAliveBase = 0, MaxAlivePerPlayer = 0, Group = { 0, 0 } },
		[1] = { Interval = 8, MaxAliveBase = 2, MaxAlivePerPlayer = 1, Group = { 1, 1 } },
		[2] = { Interval = 5, MaxAliveBase = 2, MaxAlivePerPlayer = 2, Group = { 1, 2 } },
		[3] = { Interval = 3.2, MaxAliveBase = 3, MaxAlivePerPlayer = 2, Group = { 2, 2 } },
	},
	SoloMaxAliveMul = 0.65,
	ReliefAfter3 = 12,
	ReliefAfter2 = 8,
	PeakMaxDuration = 22,
	StingerLead = 1.5,
	SpawnMinDist = 32,
	SpawnMaxDist = 85,
	SpawnMinPlayerDist = 24,
	SpawnBehindDot = 0.5,
	DespawnDist = 150,
	ZoneWeights = {
		Depot = { 0, 0, 0 },
		Embankment = { 0, 65, 35 },
		Tunnel = { 80, 20, 0 },
		Clearing = { 20, 50, 30 },
		Bridge = { 0, 40, 60 },
		Dachas = { 40, 60, 0 },
		Rubble = { 20, 50, 30 },
		Climb = { 30, 50, 20 },
		Tower = { 20, 40, 40 },
	},
}

Tuning.Music = {
	Bpm = 150,
	Fade = 1.5,
	Layers = {
		[0] = { L0 = 0.55, L1 = 0, L2 = 0, L3 = 0 },
		[1] = { L0 = 0.45, L1 = 0.48, L2 = 0, L3 = 0 },
		[2] = { L0 = 0.35, L1 = 0.55, L2 = 0.52, L3 = 0 },
		[3] = { L0 = 0.25, L1 = 0.58, L2 = 0.58, L3 = 0.60 },
	},
	StingerDuck = 0.15,
	TunnelLowPass = true,
}

function Tuning.ApplyOverrides(holder: Instance?)
	if holder == nil then
		return
	end
	local tuningAny = Tuning :: { [string]: any }
	for name, value in pairs(holder:GetAttributes()) do
		local section, key = string.match(name, "^Bal_RT_([%a]+)_([%w]+)$")
		if
			section ~= nil
			and key ~= nil
			and typeof(tuningAny[section]) == "table"
			and tuningAny[section][key] ~= nil
		then
			if typeof(tuningAny[section][key]) == typeof(value) then
				tuningAny[section][key] = value
			else
				warn("[RadioTowerTuning] тип не совпал: " .. name)
			end
		end
	end
end

return Tuning
