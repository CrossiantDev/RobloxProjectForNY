--!strict

local GameTypes = require(script.Parent.Parent.Types.GameTypes)

export type FriendProfile = GameTypes.FriendProfile
export type FriendKey = GameTypes.FriendKey

export type ActMeta = {
	Id: GameTypes.ActId,
	Title: string,
	Objective: string,
	EstimatedMinutes: string,
}

local StoryConfig = {}

-- Для каждого игрока вставь свою картинку-открытку в GiftImageId ("rbxassetid://...")
-- Пока GiftImageId == "", клиент показывает стилизованную новогоднюю заглушку с GiftMessage.
StoryConfig.Friends = {
	Host = {
		Key = "Host" :: FriendKey,
		DisplayName = "Хост",
		RobloxUsername = "HostPlaceholder",
		Nickname = "",
		InsideJoke = "",
		GiftTitle = "Подарок для Хоста",
		GiftMessage = "С Новым 2027 годом! Спасибо, что довёл смену №66 до полуночи!",
		GiftImageId = "",
	},
	Friend1 = {
		Key = "Friend1" :: FriendKey,
		DisplayName = "Игрок 2",
		RobloxUsername = "Friend1Placeholder",
		Nickname = "",
		InsideJoke = "",
		GiftTitle = "Подарок для Игрока 2",
		GiftMessage = "С Новым 2027 годом! Твоя персональная открытка скоро будет здесь.",
		GiftImageId = "",
	},
	Friend2 = {
		Key = "Friend2" :: FriendKey,
		DisplayName = "Игрок 3",
		RobloxUsername = "Friend2Placeholder",
		Nickname = "",
		InsideJoke = "",
		GiftTitle = "Подарок для Игрока 3",
		GiftMessage = "С Новым 2027 годом! Твоя персональная открытка скоро будет здесь.",
		GiftImageId = "",
	},
	Friend3 = {
		Key = "Friend3" :: FriendKey,
		DisplayName = "Игрок 4",
		RobloxUsername = "Friend3Placeholder",
		Nickname = "",
		InsideJoke = "",
		GiftTitle = "Подарок для Игрока 4",
		GiftMessage = "С Новым 2027 годом! Твоя персональная открытка скоро будет здесь.",
		GiftImageId = "",
	},
}

StoryConfig.Acts = {
	[1] = {
		Id = 1 :: GameTypes.ActId,
		Title = "Акт 1: Поздняя смена",
		Objective = "Заработать талоны на сортировке и выкупить пропуск в Котельную.",
		EstimatedMinutes = "5–6 мин",
	},
	[2] = {
		Id = 2 :: GameTypes.ActId,
		Title = "Акт 2: Холодный дом",
		Objective = "Удержать огонь в доме и купить у дежурного ключ от Радиорубки.",
		EstimatedMinutes = "6–7 мин",
	},
	[3] = {
		Id = 3 :: GameTypes.ActId,
		Title = "Акт 3: Без пяти двенадцать",
		Objective = "Добыть код в Архиве, провести генератор к Радиовышке и выкупить код ворот.",
		EstimatedMinutes = "7–8 мин",
	},
}

StoryConfig.Finale = {
	Title = "Финал: 00:00",
	RoomName = "Новогодняя комната",
	SummaryBanner = "Смена №66 закрыта! С Новым 2027 годом, {Host}, {Friend1}, {Friend2} и {Friend3}!",
}

function StoryConfig.FormatText(template: string): string
	local result = template
	for key, profile in pairs(StoryConfig.Friends) do
		local token = "{" .. key .. "}"
		local replacement = profile.DisplayName
		local updated = string.gsub(result, token, function(): string
			return replacement
		end)
		result = updated
	end
	return result
end

return StoryConfig
