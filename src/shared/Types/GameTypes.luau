--!strict

export type ActId = number

export type MatchPhase = "Lobby" | "Act1" | "Act2" | "Act3" | "Finale" | "FailedReset"

export type ShopCategory = "Gear" | "Defense" | "Survival" | "Info" | "Progress" | "Cosmetic"

export type ShopItem = {
	Id: string,
	Title: string,
	Description: string,
	Category: ShopCategory,
	Price: number,
	RequiredAct: ActId,
	RequiredCompletedStage: number?,
	Icon: string,
	MaxOwned: number?,
	IsConsumable: boolean,
}

export type MinigameId = "Sorting" | "FuseBox" | "Boiler" | "RadioTower"

export type MinigameDefinition = {
	Id: MinigameId,
	Title: string,
	Description: string,
	WingName: string,
	UnlockedAtAct: ActId,
	DurationSeconds: number,
	BaseReward: number,
	FailureNoisePenalty: number,
	MinPlayersRequired: number,
}

export type FriendKey = "Host" | "Friend1" | "Friend2" | "Friend3"

export type FriendProfile = {
	Key: FriendKey,
	DisplayName: string,
	RobloxUsername: string,
	Nickname: string,
	InsideJoke: string,
	GiftTitle: string,
	GiftMessage: string,
	GiftImageId: string?,
}

export type DialoguePortrait =
	"Kiosk"
	| "KioskSmug"
	| "KioskCreepy"
	| "KioskAnnoyed"
	| "KioskGlitch"
	| "KioskHappy"
	| "Player"

export type DialogueChoice = {
	Label: string,
	NextNodeId: string?,
	Once: boolean?,
	RequiresVisited: string?,
}

export type DialogueNode = {
	Id: string,
	Speaker: string,
	Text: string,
	Portrait: DialoguePortrait?,
	VoiceId: string?,
	VoiceCue: string?,
	SoundId: string?,
	NextNodeId: string?,
	Choices: { DialogueChoice }?,
}

export type DialogueTree = {
	Id: string,
	StartNodeId: string,
	Nodes: { [string]: DialogueNode },
}

export type NoteEntry = {
	Id: string,
	Act: ActId,
	WingName: string,
	Title: string,
	Body: { string },
	VoiceCue: string?,
}

return nil
