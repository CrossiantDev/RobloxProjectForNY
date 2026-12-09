--!strict

export type MusicTrackSpec = {
	Id: string,
	SoundId: string,
	Volume: number,
	Looped: boolean,
}

export type SfxSpec = {
	Id: string,
	SoundId: string,
	Volume: number,
	PlaybackSpeed: number?,
	RollOffMaxDistance: number?,
}

local AudioConfig = {}

AudioConfig.DEFAULT_MUSIC_VOLUME = 0.42
AudioConfig.DEFAULT_SFX_VOLUME = 0.85
AudioConfig.MUSIC_FADE_SECONDS = 0.35

AudioConfig.Music = {
	Lobby = {
		Id = "Lobby",
		SoundId = "rbxassetid://119905618569591",
		Volume = 0.38,
		Looped = true,
	},
	Warehouse = {
		Id = "Warehouse",
		SoundId = "rbxassetid://139935905572584",
		Volume = 0.44,
		Looped = true,
	},
	Cabin = {
		Id = "Cabin",
		SoundId = "rbxassetid://139332710701596",
		Volume = 0.44,
		Looped = true,
	},
	Archive = {
		Id = "Archive",
		SoundId = "rbxassetid://138001651207846",
		Volume = 0.46,
		Looped = true,
	},
	RadioTower = {
		Id = "RadioTower",
		SoundId = "rbxassetid://9044580478",
		Volume = 0.48,
		Looped = true,
	},
	Chase = {
		Id = "Chase",
		SoundId = "rbxassetid://97549415332187",
		Volume = 0.52,
		Looped = true,
	},
	Finale = {
		Id = "Finale",
		SoundId = "rbxassetid://116076001115009",
		Volume = 0.45,
		Looped = true,
	},
} :: { [string]: MusicTrackSpec }

AudioConfig.ZoneToMusic = {
	Zone_HubLobby = "Lobby",
	Zone_Wing1_Sorting = "Warehouse",
	Zone_Warehouse = "Warehouse",
	Zone_Wing2_Boiler = "Cabin",
	Zone_Cabin = "Cabin",
	Zone_Wing3_Archive = "Archive",
	Zone_ArchiveArena = "Archive",
	Zone_Garage = "RadioTower",
	Zone_RadioTower = "RadioTower",
	Zone_Finale = "Finale",
} :: { [string]: string }

AudioConfig.Sfx = {
	JumpscareScream = {
		Id = "JumpscareScream",
		SoundId = "rbxassetid://93093877629089",
		Volume = 0.95,
		PlaybackSpeed = 1,
	},
	MonsterImpact = {
		Id = "MonsterImpact",
		SoundId = "rbxassetid://81230707337516",
		Volume = 0.9,
		PlaybackSpeed = 1,
	},
	MonsterHit = {
		Id = "MonsterHit",
		SoundId = "rbxassetid://105320373533455",
		Volume = 0.85,
		PlaybackSpeed = 1,
	},
	MonsterGrowl = {
		Id = "MonsterGrowl",
		SoundId = "rbxassetid://9113980319",
		Volume = 0.8,
		PlaybackSpeed = 1,
		RollOffMaxDistance = 95,
	},
	Heartbeat = {
		Id = "Heartbeat",
		SoundId = "rbxassetid://6556968450",
		Volume = 0.65,
		PlaybackSpeed = 1,
	},
	FirecrackerBlast = {
		Id = "FirecrackerBlast",
		SoundId = "rbxassetid://18412266536",
		Volume = 0.95,
		PlaybackSpeed = 1,
		RollOffMaxDistance = 120,
	},
	EmpBlast = {
		Id = "EmpBlast",
		SoundId = "rbxassetid://93664018931780",
		Volume = 0.95,
		PlaybackSpeed = 1,
		RollOffMaxDistance = 140,
	},
	EmpCharge = {
		Id = "EmpCharge",
		SoundId = "rbxassetid://112638971195468",
		Volume = 0.75,
		PlaybackSpeed = 1,
	},
	FlashlightClick = {
		Id = "FlashlightClick",
		SoundId = "rbxassetid://110948579458469",
		Volume = 0.55,
		PlaybackSpeed = 1.05,
	},
	ThermosDrink = {
		Id = "ThermosDrink",
		SoundId = "rbxassetid://85188102085028",
		Volume = 0.7,
		PlaybackSpeed = 1.1,
	},
	RadarBeep = {
		Id = "RadarBeep",
		SoundId = "rbxassetid://94964245942654",
		Volume = 0.42,
		PlaybackSpeed = 1,
	},
	ShopBuy = {
		Id = "ShopBuy",
		SoundId = "rbxassetid://1319346243",
		Volume = 0.75,
		PlaybackSpeed = 1,
	},
	ShopError = {
		Id = "ShopError",
		SoundId = "rbxassetid://99919419791856",
		Volume = 0.65,
		PlaybackSpeed = 1,
	},
	MetalDoorOpen = {
		Id = "MetalDoorOpen",
		SoundId = "rbxassetid://7309105153",
		Volume = 0.75,
		PlaybackSpeed = 1,
		RollOffMaxDistance = 90,
	},
	Victory = {
		Id = "Victory",
		SoundId = "rbxassetid://93219962075549",
		Volume = 0.85,
		PlaybackSpeed = 1,
	},
	Defeat = {
		Id = "Defeat",
		SoundId = "rbxassetid://84053376380540",
		Volume = 0.85,
		PlaybackSpeed = 0.95,
	},
	StaticGlitch = {
		Id = "StaticGlitch",
		SoundId = "rbxassetid://9119592127",
		Volume = 0.55,
		PlaybackSpeed = 1,
	},
} :: { [string]: SfxSpec }

return AudioConfig
