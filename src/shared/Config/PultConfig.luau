--!strict

local GameTypes = require(script.Parent.Parent.Types.GameTypes)

export type StoryRoleId = "Alisa" | "Liza" | "Max" | "Host"

export type RoleMeta = {
	Id: StoryRoleId,
	Label: string,
	Color: Color3,
}

export type PressureLevel = {
	Level: number,
	Label: string,
	Multiplier: number,
}

export type BalanceDef = {
	Id: string,
	Stage: number, -- 0 = global, 1..4 = specific stage
	Label: string,
	Default: number,
	Min: number,
	Max: number,
	Step: number,
	Unit: string,
}

export type PultActionMeta = {
	Id: string,
	Code: string,
	Stage: number, -- 0 = global, 1..4 = specific stage
	Category: "Help" | "Troll" | "Service",
	Label: string,
	Sub: string,
	Cooldown: number,
	Limit: number?,
	HoldSec: number?,
	Troll: boolean?,
	KioskComment: string?,
	KioskEmotion: GameTypes.DialoguePortrait?,
}

export type VoicePreset = {
	Category: string,
	Emotion: GameTypes.DialoguePortrait,
	Text: string,
}

local PultConfig = {}

-- Доступ к пульту: оба аккаунта владельца (в нижнем регистре) + CreatorId + Studio
PultConfig.AdminUsernames = {
	pushing_forward = true,
	monretty1 = true,
} :: { [string]: boolean }

PultConfig.RoleOrder = { "Alisa", "Liza", "Max", "Host" } :: { StoryRoleId }

PultConfig.Roles = {
	Alisa = {
		Id = "Alisa",
		Label = "АЛИСА",
		Color = Color3.fromRGB(255, 126, 182),
	},
	Liza = {
		Id = "Liza",
		Label = "ЛИЗА",
		Color = Color3.fromRGB(79, 224, 200),
	},
	Max = {
		Id = "Max",
		Label = "МАКС",
		Color = Color3.fromRGB(255, 154, 60),
	},
	Host = {
		Id = "Host",
		Label = "ХОСТ",
		Color = Color3.fromRGB(255, 225, 79),
	},
} :: { [StoryRoleId]: RoleMeta }

PultConfig.PressureLevels = {
	[1] = { Level = 1, Label = "1 · ЛЬГОТНАЯ", Multiplier = 0.6 },
	[2] = { Level = 2, Label = "2 · ДНЕВНАЯ", Multiplier = 0.8 },
	[3] = { Level = 3, Label = "3 · ШТАТНАЯ", Multiplier = 1.0 },
	[4] = { Level = 4, Label = "4 · НОЧНАЯ", Multiplier = 1.2 },
	[5] = { Level = 5, Label = "5 · ПЕТРОВИЧ ЗОЛ", Multiplier = 1.4 },
} :: { [number]: PressureLevel }

PultConfig.BalanceDefs = {
	-- Этап 1: Склад
	S1_MonsterSpeed = {
		Id = "S1_MonsterSpeed",
		Stage = 1,
		Label = "Скорость Петровича",
		Default = 1.0,
		Min = 0.6,
		Max = 1.4,
		Step = 0.1,
		Unit = "x",
	},
	S1_SirenCooldown = {
		Id = "S1_SirenCooldown",
		Stage = 1,
		Label = "КД сирен",
		Default = 1.0,
		Min = 0.5,
		Max = 2.0,
		Step = 0.25,
		Unit = "x",
	},
	S1_CarrySpeed = {
		Id = "S1_CarrySpeed",
		Stage = 1,
		Label = "Скорость с ящиком",
		Default = 1.0,
		Min = 0.8,
		Max = 1.4,
		Step = 0.1,
		Unit = "x",
	},
	-- Этап 2: Дом / Котельная
	S2_HeatDecay = {
		Id = "S2_HeatDecay",
		Stage = 2,
		Label = "Остывание печи",
		Default = 1.0,
		Min = 0.5,
		Max = 1.5,
		Step = 0.1,
		Unit = "x",
	},
	S2_WoodGain = {
		Id = "S2_WoodGain",
		Stage = 2,
		Label = "Тепло за полено",
		Default = 32,
		Min = 15,
		Max = 50,
		Step = 5,
		Unit = "",
	},
	S2_AttackRate = {
		Id = "S2_AttackRate",
		Stage = 2,
		Label = "Частота атак окон",
		Default = 1.0,
		Min = 0.5,
		Max = 1.5,
		Step = 0.1,
		Unit = "x",
	},
	-- Этап 3: Архив
	S3_HideSeconds = {
		Id = "S3_HideSeconds",
		Stage = 3,
		Label = "Воздух в шкафу",
		Default = 14,
		Min = 8,
		Max = 24,
		Step = 2,
		Unit = "с",
	},
	S3_MonsterSpeed = {
		Id = "S3_MonsterSpeed",
		Stage = 3,
		Label = "Скорость патруля",
		Default = 1.0,
		Min = 0.6,
		Max = 1.4,
		Step = 0.1,
		Unit = "x",
	},
	-- Этап 4: Радиовышка
	S4_CartSpeed = {
		Id = "S4_CartSpeed",
		Stage = 4,
		Label = "Скорость дрезины",
		Default = 1.0,
		Min = 0.6,
		Max = 1.6,
		Step = 0.1,
		Unit = "x",
	},
	S4_EmpCooldown = {
		Id = "S4_EmpCooldown",
		Stage = 4,
		Label = "Интервал ЭМП",
		Default = 14,
		Min = 8,
		Max = 30,
		Step = 2,
		Unit = "с",
	},
	S4_HordeSpeed = {
		Id = "S4_HordeSpeed",
		Stage = 4,
		Label = "Скорость орды",
		Default = 1.0,
		Min = 0.6,
		Max = 1.4,
		Step = 0.1,
		Unit = "x",
	},
} :: { [string]: BalanceDef }

PultConfig.StageActions = {
	-- Этап 1: Склад #66
	{
		Id = "S1_A1",
		Code = "A1",
		Stage = 1,
		Category = "Help",
		Label = "ПЕРЕКУР ПЕТРОВИЧА",
		Sub = "уходит на 15с · 60с",
		Cooldown = 60,
	},
	{
		Id = "S1_A2",
		Code = "A2",
		Stage = 1,
		Category = "Help",
		Label = "ТИШИНА В ЗАЛЕ",
		Sub = "сброс шума до 0 · 35с",
		Cooldown = 35,
	},
	{
		Id = "S1_A3",
		Code = "A3",
		Stage = 1,
		Category = "Help",
		Label = "ТЕЛЕЖКА БЕГУНА",
		Sub = "скорость +30% 20с · 50с",
		Cooldown = 50,
	},
	{
		Id = "S1_B1",
		Code = "B1",
		Stage = 1,
		Category = "Troll",
		Label = "ПЕТРОВИЧ ЧИХНУЛ",
		Sub = "страшный звук · 25с",
		Cooldown = 25,
		Troll = true,
		KioskComment = "Будь здоров, Петрович.",
		KioskEmotion = "KioskSmug",
	},
	{
		Id = "S1_B2",
		Code = "B2",
		Stage = 1,
		Category = "Troll",
		Label = "ЛОЖНАЯ СИРЕНА",
		Sub = "вой без последствий · 35с",
		Cooldown = 35,
		Troll = true,
		KioskComment = "Это учебная тревога. Наверное.",
		KioskEmotion = "KioskGlitch",
	},
	{
		Id = "S1_C1",
		Code = "C1",
		Stage = 1,
		Category = "Service",
		Label = "ЗАСЧИТАТЬ ЭТАП",
		Sub = "удержание 1с",
		Cooldown = 5,
		HoldSec = 1.0,
	},
	{
		Id = "S1_C2",
		Code = "C2",
		Stage = 1,
		Category = "Service",
		Label = "ПЕРЕЗАПУСК",
		Sub = "удержание 1с",
		Cooldown = 5,
		HoldSec = 1.0,
	},

	-- Этап 2: Дом / Котельная
	{
		Id = "S2_A1",
		Code = "A1",
		Stage = 2,
		Category = "Help",
		Label = "ПОДКИНУТЬ ПОЛЕНО",
		Sub = "печь +25 тепла · 25с",
		Cooldown = 25,
	},
	{
		Id = "S2_A2",
		Code = "A2",
		Stage = 2,
		Category = "Help",
		Label = "СОГРЕТЬ ВСЕХ",
		Sub = "снять мороз · 40с",
		Cooldown = 40,
	},
	{
		Id = "S2_A3",
		Code = "A3",
		Stage = 2,
		Category = "Help",
		Label = "МИНУС 15 СЕКУНД",
		Sub = "таймер −15с · 2/этап",
		Cooldown = 20,
		Limit = 2,
	},
	{
		Id = "S2_B1",
		Code = "B1",
		Stage = 2,
		Category = "Troll",
		Label = "СКВОЗНЯК",
		Sub = "хлопок, печь −10 · 35с",
		Cooldown = 35,
		Troll = true,
		KioskComment = "Кто открыл дверь? Я всё вижу.",
		KioskEmotion = "KioskAnnoyed",
	},
	{
		Id = "S2_B2",
		Code = "B2",
		Stage = 2,
		Category = "Troll",
		Label = "СТУК В ОКНО",
		Sub = "пугающий стук · 20с",
		Cooldown = 20,
		Troll = true,
		KioskComment = "Окна не открывать. Просто напомнил.",
		KioskEmotion = "KioskCreepy",
	},
	{
		Id = "S2_C1",
		Code = "C1",
		Stage = 2,
		Category = "Service",
		Label = "ЗАСЧИТАТЬ ЭТАП",
		Sub = "удержание 1с",
		Cooldown = 5,
		HoldSec = 1.0,
	},
	{
		Id = "S2_C2",
		Code = "C2",
		Stage = 2,
		Category = "Service",
		Label = "ПЕРЕЗАПУСК",
		Sub = "удержание 1с",
		Cooldown = 5,
		HoldSec = 1.0,
	},

	-- Этап 3: Архив #66
	{
		Id = "S3_A1",
		Code = "A1",
		Stage = 3,
		Category = "Help",
		Label = "ТИХИЕ ШАГИ",
		Sub = "сброс шума + буст · 35с",
		Cooldown = 35,
	},
	{
		Id = "S3_A2",
		Code = "A2",
		Stage = 3,
		Category = "Help",
		Label = "ОТВЛЕЧЬ МОНСТРА",
		Sub = "звонок в углу · 45с",
		Cooldown = 45,
	},
	{
		Id = "S3_B1",
		Code = "B1",
		Stage = 3,
		Category = "Troll",
		Label = "ДЫХАНИЕ ЗА СПИНОЙ",
		Sub = "звук над ухом · 25с",
		Cooldown = 25,
		Troll = true,
		KioskComment = "Не оборачивайся. Шучу. Оборачивайся.",
		KioskEmotion = "KioskCreepy",
	},
	{
		Id = "S3_B2",
		Code = "B2",
		Stage = 3,
		Category = "Troll",
		Label = "ШКАФ ЗАНЯТ",
		Sub = "подкол Дежурного · 30с",
		Cooldown = 30,
		Troll = true,
		KioskComment = "Бронь на шкаф заранее, пожалуйста.",
		KioskEmotion = "KioskSmug",
	},
	{
		Id = "S3_C1",
		Code = "C1",
		Stage = 3,
		Category = "Service",
		Label = "КОД ВЕРНЫЙ",
		Sub = "удержание 1с",
		Cooldown = 5,
		HoldSec = 1.0,
	},
	{
		Id = "S3_C2",
		Code = "C2",
		Stage = 3,
		Category = "Service",
		Label = "ПЕРЕЗАПУСК",
		Sub = "удержание 1с",
		Cooldown = 5,
		HoldSec = 1.0,
	},

	-- Этап 4: Радиовышка
	{
		Id = "S4_A1",
		Code = "A1",
		Stage = 4,
		Category = "Help",
		Label = "ТУРБО-ДРЕЗИНА",
		Sub = "скорость ×1.5 15с · 45с",
		Cooldown = 45,
	},
	{
		Id = "S4_A2",
		Code = "A2",
		Stage = 4,
		Category = "Help",
		Label = "ЗАРЯДИТЬ ЭМП",
		Sub = "ЭМП сразу 100% · 40с",
		Cooldown = 40,
	},
	{
		Id = "S4_B1",
		Code = "B1",
		Stage = 4,
		Category = "Troll",
		Label = "ГУДОК ДРЕЗИНЫ",
		Sub = "громкий гудок · 20с",
		Cooldown = 20,
		Troll = true,
		KioskComment = "Вы её не хвалили. Вот и результат.",
		KioskEmotion = "Kiosk",
	},
	{
		Id = "S4_B2",
		Code = "B2",
		Stage = 4,
		Category = "Troll",
		Label = "ЛОЖНЫЙ ЭМП",
		Sub = "звук сбоя · 30с",
		Cooldown = 30,
		Troll = true,
		KioskComment = "С-свет… я тут ни при чём.",
		KioskEmotion = "KioskGlitch",
	},
	{
		Id = "S4_C1",
		Code = "C1",
		Stage = 4,
		Category = "Service",
		Label = "ЗАСЧИТАТЬ ВЫШКУ",
		Sub = "удержание 1с",
		Cooldown = 5,
		HoldSec = 1.0,
	},
	{
		Id = "S4_C2",
		Code = "C2",
		Stage = 4,
		Category = "Service",
		Label = "ПЕРЕЗАПУСК",
		Sub = "удержание 1с",
		Cooldown = 5,
		HoldSec = 1.0,
	},
} :: { PultActionMeta }

PultConfig.VoiceCategories = {
	"Подкол",
	"Жуть",
	"Подсказка",
	"Похвала",
	"Сбой",
	"Новый год",
}

PultConfig.VoicePresets = {
	{
		Category = "Подкол",
		Emotion = "KioskSmug",
		Text = "{имя}, ты бежал или позировал?",
	},
	{
		Category = "Подкол",
		Emotion = "KioskSmug",
		Text = "Смерть номер {смерти}. Я веду таблицу.",
	},
	{
		Category = "Подкол",
		Emotion = "KioskAnnoyed",
		Text = "Ты прыгнул в стену. Стена в шоке.",
	},
	{
		Category = "Подкол",
		Emotion = "Kiosk",
		Text = "Возврат жизней не производится.",
	},
	{
		Category = "Подкол",
		Emotion = "KioskSmug",
		Text = "Командная работа! Где-то. Не здесь.",
	},

	{
		Category = "Жуть",
		Emotion = "KioskCreepy",
		Text = "Не оборачивайся. Шучу. Оборачивайся.",
	},
	{
		Category = "Жуть",
		Emotion = "KioskCreepy",
		Text = "Вас было четверо. Я пересчитал. Странно.",
	},
	{
		Category = "Жуть",
		Emotion = "KioskCreepy",
		Text = "Петрович спрашивал про тебя, {имя}.",
	},
	{
		Category = "Жуть",
		Emotion = "KioskCreepy",
		Text = "Тихо. Даже я ничего не слышу. Плохо.",
	},

	{
		Category = "Подсказка",
		Emotion = "Kiosk",
		Text = "Чердак. Просто говорю. Чердак.",
	},
	{
		Category = "Подсказка",
		Emotion = "KioskAnnoyed",
		Text = "Камера четыре. Мне не нравится камера четыре.",
	},
	{
		Category = "Подсказка",
		Emotion = "Kiosk",
		Text = "Код не угадывают. Код ищут.",
	},
	{
		Category = "Подсказка",
		Emotion = "KioskSmug",
		Text = "Дрезина стеснительная. Без вас не поедет.",
	},

	{
		Category = "Похвала",
		Emotion = "KioskHappy",
		Text = "Ого, живые. Я ставил на обратное.",
	},
	{
		Category = "Похвала",
		Emotion = "KioskHappy",
		Text = "Неплохо. Почти как я в девяносто девятом.",
	},
	{
		Category = "Похвала",
		Emotion = "KioskSmug",
		Text = "{имя} — сотрудник смены. Временно.",
	},

	{
		Category = "Сбой",
		Emotion = "KioskGlitch",
		Text = "ПРИЯТНОГО АППЕТ… ой. Не тот файл.",
	},
	{
		Category = "Сбой",
		Emotion = "KioskGlitch",
		Text = "С НОВЫМ 1999-м… нет. Не помню.",
	},
	{
		Category = "Сбой",
		Emotion = "KioskGlitch",
		Text = "ОШИБКА 66. ВЫ ЭТОГО НЕ ВИДЕЛИ.",
	},

	{
		Category = "Новый год",
		Emotion = "Kiosk",
		Text = "До полуночи {до_полуночи}. Шевелитесь.",
	},
	{
		Category = "Новый год",
		Emotion = "KioskSmug",
		Text = "Подарки только живым. Шучу. Наверное.",
	},
	{
		Category = "Новый год",
		Emotion = "KioskHappy",
		Text = "Ёлка ждёт. Я тоже. Я всегда жду.",
	},
} :: { VoicePreset }

function PultConfig.IsAdminPlayer(player: Player): boolean
	if PultConfig.AdminUsernames[string.lower(player.Name)] == true then
		return true
	end
	if game.CreatorId ~= 0 and player.UserId == game.CreatorId then
		return true
	end
	return false
end

-- Три участника и ведущий. В Studio оставляем выбор для соло- и кооп-тестов.
function PultConfig.IsObserverOnly(player: Player): boolean
	return not game:GetService("RunService"):IsStudio() and PultConfig.IsAdminPlayer(player)
end

function PultConfig.GetActionMeta(actionId: string): PultActionMeta?
	for _, meta in ipairs(PultConfig.StageActions) do
		if meta.Id == actionId then
			return meta
		end
	end
	return nil
end

return PultConfig
