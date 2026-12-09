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

StoryConfig.Friends = {
	Host = {
		Key = "Host" :: FriendKey,
		DisplayName = "Макс",
		RobloxUsername = "HostPlaceholder",
		Nickname = "Шеф смены",
		InsideJoke = "Пульс высокий — для этой станции не норма",
		GiftTitle = "Золотой пропуск организатора",
		GiftMessage = "С Новым годом, {Host}! Без тебя смена бы не собралась.",
	},
	Friend1 = {
		Key = "Friend1" :: FriendKey,
		DisplayName = "Алиса",
		RobloxUsername = "Friend1Placeholder",
		Nickname = "Главный разведчик",
		InsideJoke = "Пропуск просрочен, но Дежурный сделал вид, что не заметил",
		GiftTitle = "Вечная батарейка",
		GiftMessage = "С праздником, {Friend1}! Пусть свет в твоём фонаре не садится.",
	},
	Friend2 = {
		Key = "Friend2" :: FriendKey,
		DisplayName = "Лиза",
		RobloxUsername = "Friend2Placeholder",
		Nickname = "Вне базы",
		InsideJoke = "Лица нет в базе, зато смена сдана без потерь",
		GiftTitle = "Термос с двойным эспрессо",
		GiftMessage = "С Новым годом, {Friend2}! Медаль за самый быстрый отход в хаб.",
	},
	Friend3 = {
		Key = "Friend3" :: FriendKey,
		DisplayName = "Гость смены",
		RobloxUsername = "Friend3Placeholder",
		Nickname = "Запасной стажёр",
		InsideJoke = "Заглянул на огонёк к полуночи",
		GiftTitle = "Идеальная посылка без брака",
		GiftMessage = "С праздником, {Friend3}! В этой коробке точно нет сюрприза с зубами.",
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
		Title = "Акт 2: Холодный архив",
		Objective = "Удержать котёл и щитовую, накопить на ключ от Радиорубки.",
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
