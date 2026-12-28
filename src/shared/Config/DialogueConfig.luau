--!strict

local GameTypes = require(script.Parent.Parent.Types.GameTypes)

export type CustomFrameSpec = {
	Image: string,
	SliceCenter: Rect,
	SliceScale: number?,
}

export type PokeEntry = {
	Text: string,
	Portrait: GameTypes.DialoguePortrait,
	VoiceId: string?,
}

export type QuipEntry = {
	Text: string,
	Portrait: GameTypes.DialoguePortrait,
	VoiceId: string?,
}

local DialogueConfig = {}

DialogueConfig.Visuals = {
	KioskSpriteSheet = {
		Image = "rbxassetid://106270428960960",
		CellSize = Vector2.new(96, 96),
		MoodColumns = {
			Kiosk = 0,
			KioskSmug = 1,
			KioskCreepy = 2,
			KioskAnnoyed = 3,
			KioskGlitch = 4,
			KioskHappy = 5,
		} :: { [string]: number },
	},
	DefaultFrame = {
		Image = "rbxassetid://73544395710981",
		SliceCenter = Rect.new(88, 88, 168, 168),
		SliceScale = 0.55,
	} :: CustomFrameSpec,
	-- Персональные рамки по Username (в нижнем регистре) или UserId.
	-- Например: ["alisa_username"] = { Image = "rbxassetid://...", SliceCenter = Rect.new(...) }
	CustomFramesByUser = {} :: { [string | number]: CustomFrameSpec },
}

-- 0. Завязка (титры перед Вестибюлем, STORY_01..STORY_06)
DialogueConfig.IntroCredits = {
	'Включение… Память: <font color="#FFEE44">64 килобайта</font>. На всех хватит.',
	"31 декабря. Ночная смена — ваша. Поздравляю.",
	"Начальник станции уехал в шесть. Сказал: «Дежурный всё объяснит». Дежурный — это я.",
	"Связи нет, электричек нет, пути замело по колено. Это не я, это метель.",
	'Ворота к перрону откроются ровно в <font color="#FFEE44">00:00</font>. Не раньше. Приказ не мой.',
	'И ещё. Кроме вас на станции <font color="#FF6666">Петрович</font>. Сменщик. С восемьдесят седьмого года на смену не выходил… но ходит.',
}

DialogueConfig.IntroCreditVoiceIds = {
	"STORY_01",
	"STORY_02",
	"STORY_03",
	"STORY_04",
	"STORY_05",
	"STORY_06",
}

-- 6. Тыки в Киоск без дела
DialogueConfig.RandomPokes = {
	{
		Text = "Нажатие засчитано. Пользы от него не обнаружено.",
		Portrait = "Kiosk",
		VoiceId = "POKE_01",
	},
	{
		Text = "Не стучите по экрану, он и так всё видит.",
		Portrait = "KioskAnnoyed",
		VoiceId = "POKE_02",
	},
	{
		Text = "Ожидайте… Можно не ожидать.",
		Portrait = "KioskSmug",
		VoiceId = "POKE_03",
	},
	{
		Text = "Запрос обрабатывается с девяносто девятого года. Вы в очереди сорок первые.",
		Portrait = "KioskGlitch",
		VoiceId = "POKE_04",
	},
	{
		Text = "Я автомат, а не ёлка. Огоньки не зажигаю.",
		Portrait = "KioskAnnoyed",
		VoiceId = "POKE_05",
	},
	{
		Text = "Ещё раз нажмёте — спишу талон. Шучу. Или нет.",
		Portrait = "KioskSmug",
		VoiceId = "POKE_06",
	},
} :: { PokeEntry }

-- 7. Комментарии Дежурного при покупках в магазине
DialogueConfig.PurchaseQuips = {
	ProFlashlight = {
		Text = "Свет теперь ваш, темнота — его. Батарейки отдельно.",
		Portrait = "KioskSmug",
		VoiceId = "SHOP_FLASHLIGHT",
	},
	Firecracker = {
		Text = "Громко. Петрович такого не любит. Я тоже.",
		Portrait = "KioskCreepy",
		VoiceId = "SHOP_FIRECRACKER",
	},
	HotThermos = {
		Text = "Пейте маленькими глотками, второго не будет.",
		Portrait = "Kiosk",
		VoiceId = "SHOP_THERMOS",
	},
	DetectorRadio = {
		Text = "Пищит — значит, работает. К сожалению.",
		Portrait = "KioskCreepy",
		VoiceId = "SHOP_DETECTOR",
	},
	FriendHat = {
		Text = "Не защищает. Зато погибать будете нарядными.",
		Portrait = "KioskSmug",
		VoiceId = "SHOP_HAT",
	},
} :: { [string]: QuipEntry }

-- Реакции, насмешки, победы и подсказки в угловой мини-плашке
DialogueConfig.Reactions = {
	-- 8. Насмешки после проигрыша
	Defeat = {
		Warehouse = {
			{
				Text = 'Ящики на складе, у меня ноль, вы на полу. Утешительные <font color="#FFEE44">10 талонов</font> и по 15 за каждый донесённый ящик.',
				Portrait = "KioskSmug",
				VoiceId = "FAIL_WH_01",
			},
			{
				Text = "Петрович просил передать спасибо за шум. Его сто лет никуда не приглашали, а тут аж целый фуршет.",
				Portrait = "KioskCreepy",
				VoiceId = "FAIL_WH_03",
			},
		},
		Cabin = {
			{
				Text = 'Печь погасла: время <font color="#FF6666">вдвое медленнее</font>, холод злее. Даже я, железный, так быстро не остываю.',
				Portrait = "KioskAnnoyed",
				VoiceId = "FAIL_HO_02",
			},
			{
				Text = "Какая гадость эта ваша оборона. Окно пробито, печь холодная, рация молчит — полный комплект.",
				Portrait = "KioskSmug",
				VoiceId = "FAIL_HO_03",
			},
			{
				Text = "С лёгким паром не вышло. Сухие дрова так и лежат на чердаке. Уютно лежат. Прямо как вы.",
				Portrait = "KioskSmug",
				VoiceId = "FAIL_HO_04",
			},
		},
		Archive = {
			{
				Text = 'Я же говорил: в шкафу не дольше <font color="#FFEE44">14 секунд</font>. Шкаф тоже говорил. Вы никого не слушаете.',
				Portrait = "KioskAnnoyed",
				VoiceId = "FAIL_AR_02",
			},
			{
				Text = "На корточках вы были бы почти невидимками. Но нет, надо было ходить в полный рост, как на дискотеке в доме культуры.",
				Portrait = "KioskSmug",
				VoiceId = "FAIL_AR_03",
			},
			{
				Text = "Архив пополнен новыми личными делами. Срок хранения — бессрочно.",
				Portrait = "KioskCreepy",
				VoiceId = "FAIL_AR_04",
			},
		},
		RadioTower = {
			{
				Text = "Питание не подано. Реактор ждёт следующую смену.",
				Portrait = "KioskAnnoyed",
			},
			{
				Text = 'Сбой запуска. <font color="#FF6666">Попробуйте снова</font> и не отходите от ремонта.',
				Portrait = "KioskGlitch",
			},
		},
	} :: { [string]: { QuipEntry } },

	-- 11. Победа на этапе
	Victory = {
		Warehouse = {
			Text = "Ну что же, первая задача есть. Отличная работа.",
			Portrait = "KioskHappy",
			VoiceId = "F_WH10",
		},
		Cabin = {
			Text = "Задача два выполнена. Ещё на шаг ближе. Осталось совсем чуть-чуть.",
			Portrait = "KioskSmug",
			VoiceId = "F_HO10",
		},
		Archive = {
			Text = 'Код верный! <font color="#FFEE44">+95 талонов</font>. Архивариус гордился бы. Если бы Петрович его не… неважно.',
			Portrait = "KioskHappy",
			VoiceId = "WIN_AR",
		},
		RadioTower = {
			Text = "Питание есть. Проверка связи… Раз, два. Теперь меня слышно во всех цехах.",
			Portrait = "KioskGlitch",
			VoiceId = "F_RX17",
		},
	} :: { [string]: QuipEntry },

	-- 9. Реакции в моменте: игрок упал
	PlayerDowned = {
		{
			Text = "Минус один на ногах. Петрович такие цифры обожает.",
			Portrait = "KioskCreepy",
			VoiceId = "DOWN_01",
		},
		{
			Text = "Пункт четвёртый: лежать на смене запрещено. Пункт пятый: умирать тоже. Не нарушайте оба сразу.",
			Portrait = "KioskAnnoyed",
			VoiceId = "DOWN_02",
		},
		{
			Text = "Пульс… ищу… ищу… Нашёл. Запишем: «Товарищ взял несанкционированный перерыв».",
			Portrait = "KioskGlitch",
			VoiceId = "DOWN_03",
		},
	} :: { QuipEntry },

	PlayerDownedNamed = {
		alisa = {
			Text = "Алиса на полу. Петрович, это не тебе. Петрович, положи.",
			Portrait = "KioskCreepy",
			VoiceId = "DOWN_ALISA",
		},
		liza = {
			Text = "Лиза, снег не матрас. Вставай, я тебе ещё сдачу не выдал.",
			Portrait = "KioskAnnoyed",
			VoiceId = "DOWN_LIZA",
		},
		max = {
			Text = "Макс упал. Пишу «пал смертью храбрых». Встанет — сотру.",
			Portrait = "KioskSmug",
			VoiceId = "DOWN_MAX",
		},
	} :: { [string]: QuipEntry },

	-- Союзник поднял упавшего
	PlayerRevived = {
		{
			Text = 'Подняли! Ставлю в журнал галочку «<font color="#FFEE44">взаимовыручка</font>». Первая за всю смену, между прочим.',
			Portrait = "KioskHappy",
			VoiceId = "REVIVE_01",
		},
		{
			Text = "Отряхнитесь и делайте вид, что так и задумано. Я никому не скажу, только журналу.",
			Portrait = "KioskSmug",
			VoiceId = "REVIVE_02",
		},
		{
			Text = "Поднять товарища — правильно. Упасть ещё раз — неправильно. Запомните последовательность.",
			Portrait = "KioskAnnoyed",
			VoiceId = "REVIVE_03",
		},
	} :: { QuipEntry },

	-- Шум и сбои
	Moments = {
		NoiseHigh = {
			Text = '<font color="#FF6666">Шум на пределе</font>. Слышите шарканье? Это Петрович тапки надевает.',
			Portrait = "KioskCreepy",
			VoiceId = "NOISE_01",
		},
		ClampMiss = {
			Text = "Промах по зажиму. Вы ящик снимаете или на барабанах играете?",
			Portrait = "KioskAnnoyed",
			VoiceId = "NOISE_02",
		},
		RedButtonFail = {
			Text = '<font color="#FF6666">Красная кнопка</font>… Зачем. ЗАЧЕМ. Её же специально красным покрасили.',
			Portrait = "KioskGlitch",
			VoiceId = "NOISE_03",
		},
	} :: { [string]: QuipEntry },

	-- 10. Подсказки, если команда застряла
	Hints = {
		Warehouse_Sirens = {
			Text = 'Координатор, у тебя <font color="#FFEE44">три сирены</font>. Не береги их на праздник, перезарядка всего 14 секунд.',
			Portrait = "KioskSmug",
			VoiceId = "HINT_WH_SIREN",
		},
		Warehouse_Gates = {
			Text = 'Диспетчер, шлюзов четыре, а закрыто <font color="#FF6666">ноль</font>. Петрович очень ценит открытые двери.',
			Portrait = "KioskAnnoyed",
			VoiceId = "HINT_WH_GATES",
		},
		Warehouse_Code = {
			Text = "Семь раз отмерь, один раз… Всё. Код истёк.",
			Portrait = "Kiosk",
			VoiceId = "F_WH09",
		},
		Cabin_Radio = {
			Text = 'Рация сломана — время <font color="#FF6666">ползёт еле-еле</font>.',
			Portrait = "KioskGlitch",
			VoiceId = "HINT_HO_RADIO",
		},
		Cabin_Furnace = {
			Text = 'Печка остывает, а вы стоите. Полено со двора — <font color="#FFEE44">+32</font>, дрова с чердака — <font color="#FFEE44">+40</font>.',
			Portrait = "KioskAnnoyed",
			VoiceId = "HINT_HO_STOVE",
		},
		Cabin_Window = {
			Text = "Окно трещит. Досок можно до шести — хватит любоваться, заколачивайте.",
			Portrait = "KioskCreepy",
			VoiceId = "HINT_HO_WINDOW",
		},
		Archive_Locker = {
			Text = 'Душно в шкафу? Через <font color="#FF6666">14 секунд</font> шкаф сам решит, что ты лишний.',
			Portrait = "KioskCreepy",
			VoiceId = "HINT_AR_CLOSET",
		},
		Archive_Crouch = {
			Text = "Пригнись. На корточках тебя почти не слышно, а «почти» лучше, чем «очень».",
			Portrait = "Kiosk",
			VoiceId = "HINT_AR_CROUCH",
		},
		Archive_Code = {
			Text = 'Код вводите аккуратно. Одна ошибка — и <font color="#FF6666">крик на весь Архив</font>.',
			Portrait = "KioskAnnoyed",
		},
		RadioTower_Push = {
			Text = "Дрезина стоит. Рычаг сам себя не качает, я проверял.",
			Portrait = "KioskAnnoyed",
		},
		RadioTower_PumpMiss = {
			Text = "Мимо такта. Дрезина вежливо делает вид, что едет.",
			Portrait = "KioskSmug",
		},
		RadioTower_PumpSync = {
			Text = "Два рычага в такт! Записал. Покажу начальству, если оно найдётся.",
			Portrait = "KioskHappy",
		},
		RadioTower_FuseLow = {
			Text = 'Последний <font color="#FFEE44">предохранитель</font>. Дальше поедем на энтузиазме, а он у вас слабый.',
			Portrait = "KioskAnnoyed",
		},
		RadioTower_FuseEmpty = {
			Text = 'Предохранителей <font color="#FF6666">ноль</font>. Дрезина ползёт на честном слове. Будки у путей.',
			Portrait = "KioskGlitch",
		},
		RadioTower_Blackout = {
			Text = 'Свет в тоннеле отключили за неуплату. <font color="#FFEE44">Щиток</font> у выхода, ему нужен предохранитель.',
			Portrait = "KioskGlitch",
		},
		RadioTower_Watcher = {
			Text = "Тем, в темноте, не нравится, когда на них смотрят. Смотрите. Не моргайте.",
			Portrait = "KioskCreepy",
		},
		RadioTower_Lever = {
			Text = 'Щиток ожил. Ворота откроются через <font color="#FFEE44">8 секунд</font>, не разбегайтесь.',
			Portrait = "Kiosk",
		},
		RadioTower_TunnelExit = {
			Text = "Свет! Счёт за электричество пришлют мне. Я его не открою.",
			Portrait = "KioskHappy",
		},
		RadioTower_Switch = {
			Text = 'Стрелка. Мост — коротко и <font color="#FF6666">шумно</font>. Дачи — долго и тихо.',
			Portrait = "Kiosk",
		},
		RadioTower_SwitchShort = {
			Text = "Мост. Смелый выбор. Записал в графу «последние слова».",
			Portrait = "KioskSmug",
		},
		RadioTower_SwitchLong = {
			Text = "Дачи. Тихо, долго и пахнет прошлогодним шашлыком.",
			Portrait = "KioskHappy",
		},
		RadioTower_SwitchTimeout = {
			Text = "Вы молчали, я выбрал сам. Дачи. Я всегда выбираю дачи.",
			Portrait = "KioskSmug",
		},
		RadioTower_Rubble = {
			Text = 'Завал. Разберите руками или выжгите <font color="#FFEE44">полным разрядом</font>. Руками дольше, зато бесплатно.',
			Portrait = "KioskAnnoyed",
		},
		RadioTower_RubbleClear = {
			Text = "Путь свободен. Ёлку жалко, она была не наша.",
			Portrait = "Kiosk",
		},
		RadioTower_Stowaway = {
			Text = "Безбилетник на крыше! Снимите его, у меня нет ни рук, ни билетов.",
			Portrait = "KioskAnnoyed",
		},
		RadioTower_WireCut = {
			Text = 'Провод перекушен. Катушка обиделась и не копит <font color="#FFEE44">разряд</font>.',
			Portrait = "KioskGlitch",
		},
		RadioTower_WireFixed = {
			Text = "Провод цел. Изолента — лучшее, что вы изобрели.",
			Portrait = "KioskHappy",
		},
		RadioTower_Emp = {
			Text = 'Разряд <font color="#FFEE44">готов</font>! Подпустите их поближе к тележке, будет красиво.',
			Portrait = "KioskHappy",
		},
		RadioTower_EmpWeak = {
			Text = "Слабенько. Но обиделись они по-настоящему.",
			Portrait = "KioskSmug",
		},
		RadioTower_Overheat = {
			Text = "Катушка перегрелась. Три секунды тишины, пожалуйста.",
			Portrait = "KioskAnnoyed",
		},
		RadioTower_Antennas = {
			Text = 'Три антенны, три <font color="#FFEE44">частоты</font>. Ловите волну на всех сразу, иначе эфир не пробить.',
			Portrait = "Kiosk",
		},
		RadioTower_AntennaLost = {
			Text = "Антенна сбилась. Сигнал ждёт, а Петрович — нет.",
			Portrait = "KioskAnnoyed",
		},
		RadioTower_Signal50 = {
			Text = 'Сигнал <font color="#FFEE44">50%</font>. Я что-то слышу. Возможно, это вы кричите.',
			Portrait = "KioskGlitch",
		},
		RadioTower_Signal90 = {
			Text = "Ещё чуть-чуть! Ничего не трогайте. То есть антенны трогайте.",
			Portrait = "KioskHappy",
		},
	} :: { [string]: QuipEntry },
}

DialogueConfig.Trees = {
	-- 1. KioskIntro — перекличка и Склад №66
	KioskIntro = {
		Id = "KioskIntro",
		StartNodeId = "INTRO_01",
		Nodes = {
			INTRO_01 = {
				Id = "INTRO_01",
				Speaker = "Дежурный",
				Text = "Перекличка. Отвечайте «здесь», «тут» тоже приму.",
				Portrait = "Kiosk",
				VoiceId = "INTRO_01",
				NextNodeId = "INTRO_02",
			},
			INTRO_02 = {
				Id = "INTRO_02",
				Speaker = "Дежурный",
				Text = "Алиса — есть. Пропуск просрочен, делаю вид, что не заметил.",
				Portrait = "KioskSmug",
				VoiceId = "INTRO_02",
				NextNodeId = "INTRO_03",
			},
			INTRO_03 = {
				Id = "INTRO_03",
				Speaker = "Дежурный",
				Text = "Лиза — есть. Лица нет в базе. База на дискете, так что ничего удивительного.",
				Portrait = "Kiosk",
				VoiceId = "INTRO_03",
				NextNodeId = "INTRO_04",
			},
			INTRO_04 = {
				Id = "INTRO_04",
				Speaker = "Дежурный",
				Text = "Макс — есть. Пульс высокий. Для этой станции это не норма. Обычно он равен нулю.",
				Portrait = "KioskAnnoyed",
				VoiceId = "INTRO_04",
				NextNodeId = "F_LB02",
			},
			F_LB02 = {
				Id = "F_LB02",
				Speaker = "Дежурный",
				Text = "Трое. Полный состав. Великолепно. Теперь можно приступать.",
				Portrait = "KioskHappy",
				VoiceId = "F_LB02",
				NextNodeId = "INTRO_05",
			},
			INTRO_05 = {
				Id = "INTRO_05",
				Speaker = "Дежурный",
				Text = 'Талоны выдаю за работу. Работа — на <font color="#FFEE44">Складе №66</font>.',
				Portrait = "Kiosk",
				VoiceId = "INTRO_05",
				Choices = {
					{ Label = "Что за работа?", NextNodeId = "INTRO_06", Once = true },
					{
						Label = "А если не пойдём?",
						NextNodeId = "INTRO_07",
						Once = true,
					},
					{
						Label = "Кто такой Петрович?",
						NextNodeId = "INTRO_08",
						Once = true,
					},
					{ Label = "Где начальник?", NextNodeId = "F_LB04", Once = true },
					{ Label = "Ты вообще кто?", NextNodeId = "INTRO_09", Once = true },
					{ Label = "Ладно. Что на пульте?", NextNodeId = "INTRO_10" },
				},
			},
			F_LB04 = {
				Id = "F_LB04",
				Speaker = "Дежурный",
				Text = "Уехал в шесть. Ни ответа ни привета.",
				Portrait = "KioskAnnoyed",
				VoiceId = "F_LB04",
				NextNodeId = "INTRO_05",
			},
			INTRO_06 = {
				Id = "INTRO_06",
				Speaker = "Дежурный",
				Text = "Один бегает по складу за ящиками, остальные сидят за пультом и жмут кнопки. Как в любой конторе… наверное.",
				Portrait = "KioskSmug",
				VoiceId = "INTRO_06",
				NextNodeId = "INTRO_05",
			},
			INTRO_07 = {
				Id = "INTRO_07",
				Speaker = "Дежурный",
				Text = "Тогда сидите у ёлки до полуночи. Петрович ёлки тоже любит. А ещё больше он любит есть.",
				Portrait = "KioskCreepy",
				VoiceId = "INTRO_07",
				NextNodeId = "INTRO_05",
			},
			INTRO_08 = {
				Id = "INTRO_08",
				Speaker = "Дежурный",
				Text = "В штатном расписании его нет, а на складе есть. Жалобу я писал, ответа жду до сих пор.",
				Portrait = "KioskCreepy",
				VoiceId = "INTRO_08",
				NextNodeId = "INTRO_05",
			},
			INTRO_09 = {
				Id = "INTRO_09",
				Speaker = "Дежурный",
				Text = "Автомат «Дежурный», выпуск девяносто девятого года. Гарантия кончилась, а я нет.",
				Portrait = "KioskSmug",
				VoiceId = "INTRO_09",
				NextNodeId = "INTRO_05",
			},
			INTRO_10 = {
				Id = "INTRO_10",
				Speaker = "Дежурный",
				Text = "На пульте шлюзы, камеры и сирены. Подписаны все кнопки, кроме одной.",
				Portrait = "Kiosk",
				VoiceId = "INTRO_10",
				NextNodeId = "INTRO_11",
			},
			INTRO_11 = {
				Id = "INTRO_11",
				Speaker = "Дежурный",
				Text = 'Главное: Петрович идёт <font color="#FF6666">на шум</font>. Ошиблись в коде, промахнулись по зажиму — он уже в пути.',
				Portrait = "KioskCreepy",
				VoiceId = "INTRO_11",
				Choices = {
					{
						Label = "А неподписанная что делает?",
						NextNodeId = "INTRO_12",
						Once = true,
					},
					{
						Label = "Как его отвлечь?",
						NextNodeId = "INTRO_13",
						Once = true,
					},
					{
						Label = "Можно ещё вопрос?",
						NextNodeId = "INTRO_15",
						Once = true,
					},
					{ Label = "Пошли", NextNodeId = "INTRO_16" },
				},
			},
			INTRO_12 = {
				Id = "INTRO_12",
				Speaker = "Дежурный",
				Text = "Не знаю. Последний, кто её нажал, так и не рассказал.",
				Portrait = "KioskCreepy",
				VoiceId = "INTRO_12",
				NextNodeId = "INTRO_11",
			},
			INTRO_13 = {
				Id = "INTRO_13",
				Speaker = "Дежурный",
				Text = "Сиреной. Он идёт на неё, а вы в это время делаете вид, что вас нет.",
				Portrait = "Kiosk",
				VoiceId = "INTRO_13",
				NextNodeId = "INTRO_11",
			},
			INTRO_15 = {
				Id = "INTRO_15",
				Speaker = "Дежурный",
				Text = "Можно. Ответ: нет.",
				Portrait = "KioskAnnoyed",
				VoiceId = "INTRO_15",
				NextNodeId = "INTRO_11",
			},
			INTRO_16 = {
				Id = "INTRO_16",
				Speaker = "Дежурный",
				Text = "Смена приступила. Удачи в ассортименте нет, так что желаю бесплатно.",
				Portrait = "KioskHappy",
				VoiceId = "INTRO_16",
				NextNodeId = nil,
			},
		},
	} :: GameTypes.DialogueTree,

	-- 2. KioskAct2 — Дом №66 / Котельная
	KioskAct2 = {
		Id = "KioskAct2",
		StartNodeId = "ACT2_01",
		Nodes = {
			ACT2_01 = {
				Id = "ACT2_01",
				Speaker = "Дежурный",
				Text = "Груз принят. Один ящик тикает — его я тоже принял.",
				Portrait = "KioskSmug",
				VoiceId = "ACT2_01",
				NextNodeId = "ACT2_02",
			},
			ACT2_02 = {
				Id = "ACT2_02",
				Speaker = "Дежурный",
				Text = "Талоны начислены. Тратьте сразу: после девяносто восьмого года копить не советую.",
				Portrait = "Kiosk",
				VoiceId = "ACT2_02",
				NextNodeId = "ACT2_03",
			},
			ACT2_03 = {
				Id = "ACT2_03",
				Speaker = "Дежурный",
				Text = 'Следующий объект — <font color="#FFEE44">Дом №66</font>. На улице минус тридцать один, дальше датчик просит не уточнять.',
				Portrait = "KioskAnnoyed",
				VoiceId = "ACT2_03",
				NextNodeId = "ACT2_04",
			},
			ACT2_04 = {
				Id = "ACT2_04",
				Speaker = "Дежурный",
				Text = 'Задача: продержаться в доме <font color="#FFEE44">две минуты</font>. Печь остывает сама, а если кто-то вышел во двор — ещё быстрее.',
				Portrait = "Kiosk",
				VoiceId = "ACT2_04",
				NextNodeId = "ACT2_05",
			},
			ACT2_05 = {
				Id = "ACT2_05",
				Speaker = "Дежурный",
				Text = 'Полено со двора — <font color="#FFEE44">+32 тепла</font>. Сухие дрова на чердаке — <font color="#FFEE44">+40</font>, но за ними на второй этаж.',
				Portrait = "Kiosk",
				VoiceId = "ACT2_05",
				NextNodeId = "ACT2_06",
			},
			ACT2_06 = {
				Id = "ACT2_06",
				Speaker = "Дежурный",
				Text = 'Погаснет печь — время пойдёт <font color="#FF6666">вдвое медленнее</font>, а мёрзнуть будете быстрее. Плохой обмен.',
				Portrait = "KioskCreepy",
				VoiceId = "ACT2_06",
				NextNodeId = "ACT2_07",
			},
			ACT2_07 = {
				Id = "ACT2_07",
				Speaker = "Дежурный",
				Text = 'Рация в доме <font color="#FF6666">ломается</font>. Пока она молчит, время еле ползёт. Схема на крышке, правда от другой рации.',
				Portrait = "KioskAnnoyed",
				VoiceId = "ACT2_07",
				Choices = {
					{
						Label = "Может, открыть и посмотреть?",
						NextNodeId = "ACT2_10",
						Once = true,
					},
					{
						Label = "А если это Дед Мороз?",
						NextNodeId = "ACT2_11",
						Once = true,
					},
					{ Label = "Понятно, идём", NextNodeId = nil },
				},
			},
			ACT2_10 = {
				Id = "ACT2_10",
				Speaker = "Дежурный",
				Text = "Не открывать. Даже если голос знакомый. Особенно если знакомый.",
				Portrait = "KioskCreepy",
				VoiceId = "ACT2_10",
				NextNodeId = "ACT2_07",
			},
			ACT2_11 = {
				Id = "ACT2_11",
				Speaker = "Дежурный",
				Text = "Дед Мороз ходит через дверь. И здесь он не появлялся с девяносто первого года.",
				Portrait = "KioskSmug",
				VoiceId = "ACT2_11",
				NextNodeId = "ACT2_07",
			},
		},
	} :: GameTypes.DialogueTree,

	-- 3. KioskAct3 — Архив №66
	KioskAct3 = {
		Id = "KioskAct3",
		StartNodeId = "ACT3_01",
		Nodes = {
			ACT3_01 = {
				Id = "ACT3_01",
				Speaker = "Дежурный",
				Text = "Дом устоял. Пересчитал вас дважды — цифры сошлись. Неожиданно.",
				Portrait = "KioskSmug",
				VoiceId = "ACT3_01",
				Choices = {
					{
						Label = "Ты что, ставил на нас?",
						NextNodeId = "ACT3_02",
						Once = true,
					},
					{ Label = "Что дальше?", NextNodeId = "ACT3_03" },
				},
			},
			ACT3_02 = {
				Id = "ACT3_02",
				Speaker = "Дежурный",
				Text = "В Советском Союзе азартные игры запрещены. Но я бы выиграл.",
				Portrait = "KioskSmug",
				VoiceId = "ACT3_02",
				NextNodeId = "ACT3_01",
			},
			ACT3_03 = {
				Id = "ACT3_03",
				Speaker = "Дежурный",
				Text = 'Радиорубка заперта на <font color="#FFEE44">четырёхзначный код</font>. Цифры разбросаны по полкам и папкам Архива.',
				Portrait = "Kiosk",
				VoiceId = "ACT3_03",
				NextNodeId = "F_AR01",
			},
			F_AR01 = {
				Id = "F_AR01",
				Speaker = "Дежурный",
				Text = "Тут Архивариус. Видит плохо. Зато слышит, как вы передумали идти на цыпочках.",
				Portrait = "KioskCreepy",
				VoiceId = "F_AR01",
				NextNodeId = "ACT3_05",
			},
			ACT3_05 = {
				Id = "ACT3_05",
				Speaker = "Дежурный",
				Text = 'На корточках вы почти бесшумны. В шкафах прятаться можно, но не дольше <font color="#FF6666">14 секунд</font> — кончится воздух.',
				Portrait = "Kiosk",
				VoiceId = "ACT3_05",
				Choices = {
					{ Label = "Может, код 1234?", NextNodeId = "ACT3_07", Once = true },
					{ Label = "А если 0000?", NextNodeId = "ACT3_08", Once = true },
					{
						Label = "А если он поймает?",
						NextNodeId = "F_AR02",
						Once = true,
					},
					{
						Label = "Детектор поможет?",
						NextNodeId = "ACT3_10",
						Once = true,
					},
					{ Label = "Идём", NextNodeId = "F_AR03" },
				},
			},
			ACT3_07 = {
				Id = "ACT3_07",
				Speaker = "Дежурный",
				Text = "Нет. Я проверял.",
				Portrait = "KioskSmug",
				VoiceId = "ACT3_07",
				NextNodeId = "ACT3_05",
			},
			ACT3_08 = {
				Id = "ACT3_08",
				Speaker = "Дежурный",
				Text = "Нет. Вы предсказуемы, как прошлая смена.",
				Portrait = "KioskAnnoyed",
				VoiceId = "ACT3_08",
				NextNodeId = "ACT3_05",
			},
			F_AR02 = {
				Id = "F_AR02",
				Speaker = "Дежурный",
				Text = "Поднять товарища можно. Только сперва отведите от него Архивариуса.",
				Portrait = "KioskCreepy",
				VoiceId = "F_AR02",
				NextNodeId = "ACT3_05",
			},
			ACT3_10 = {
				Id = "ACT3_10",
				Speaker = "Дежурный",
				Text = "Пищит — он рядом. Пищит без остановки — не дышите. Пищит голосом — выбросьте.",
				Portrait = "KioskCreepy",
				VoiceId = "ACT3_10",
				NextNodeId = "ACT3_05",
			},
			F_AR03 = {
				Id = "F_AR03",
				Speaker = "Дежурный",
				Text = "Код в четырёх кусках, на двух этажах. Так засекретили, что сам не нашёл.",
				Portrait = "KioskSmug",
				VoiceId = "F_AR03",
				NextNodeId = "ACT3_11",
			},
			ACT3_11 = {
				Id = "ACT3_11",
				Speaker = "Дежурный",
				Text = "Тихо. Как в библиотеке. Только библиотекарь здесь не человек.",
				Portrait = "Kiosk",
				VoiceId = "ACT3_11",
				NextNodeId = nil,
			},
		},
	} :: GameTypes.DialogueTree,

	-- 4. KioskAct3_Code — Реактор №66 (вместо устаревшей Радиовышки)
	KioskAct3_Code = {
		Id = "KioskAct3_Code",
		StartNodeId = "F_RX01",
		Nodes = {
			F_RX01 = {
				Id = "F_RX01",
				Speaker = "Дежурный",
				Text = "Лифт открыт. Внизу ток для ваших ворот. Музыка приличная, больше приличного ничего.",
				Portrait = "KioskSmug",
				VoiceId = "F_RX01",
				Choices = {
					{
						Label = "Почему раньше не сказал?!",
						NextNodeId = "TOWER_07",
						Once = true,
					},
					{ Label = "Спускаемся в Реактор", NextNodeId = nil },
				},
			},
			TOWER_07 = {
				Id = "TOWER_07",
				Speaker = "Дежурный",
				Text = "Вы не спрашивали. Отвечать на незаданные вопросы регламент не требует.",
				Portrait = "KioskSmug",
				VoiceId = "TOWER_07",
				NextNodeId = "F_RX01",
			},
		},
	} :: GameTypes.DialogueTree,

	-- 5. KioskFinale — настоящий Новый год (только после победы над Боссом №66)
	KioskFinale = {
		Id = "KioskFinale",
		StartNodeId = "F_FN01",
		Nodes = {
			F_FN01 = {
				Id = "F_FN01",
				Speaker = "Дежурный",
				Text = "Шестьдесят шестая на связи. Так… До полуночи две секунды.",
				Portrait = "Kiosk",
				VoiceId = "F_FN01",
				NextNodeId = "FIN_01",
			},
			FIN_01 = {
				Id = "FIN_01",
				Speaker = "Дежурный",
				Text = "Пятьдесят восемь… пятьдесят девять…",
				Portrait = "KioskGlitch",
				VoiceId = "FIN_01",
				NextNodeId = "FIN_02",
			},
			FIN_02 = {
				Id = "FIN_02",
				Speaker = "Дежурный",
				Text = '<font color="#FFEE44">Полночь</font>.',
				Portrait = "KioskGlitch",
				VoiceId = "FIN_02",
				NextNodeId = "FIN_03",
			},
			FIN_03 = {
				Id = "FIN_03",
				Speaker = "Дежурный",
				Text = 'Дата: <font color="#FFEE44">01.01.00</font>. Такой в регламенте нет… Сверяюсь с внешними часами.',
				Portrait = "KioskGlitch",
				VoiceId = "FIN_03",
				NextNodeId = "FIN_04",
			},
			FIN_04 = {
				Id = "FIN_04",
				Speaker = "Дежурный",
				Text = 'Поправка: на дворе <font color="#FFEE44">2027 год</font>. Выходит, я двадцать восемь лет встречал не тот Новый год.',
				Portrait = "KioskHappy",
				VoiceId = "FIN_04",
				NextNodeId = "F_FN02",
			},
			F_FN02 = {
				Id = "F_FN02",
				Speaker = "Дежурный",
				Text = "Нашёл вашу ведомость. Исправляю. «Здесь» — это «здесь». Акт недействителен.",
				Portrait = "KioskHappy",
				VoiceId = "F_FN02",
				Choices = {
					{ Label = "Мы справились?", NextNodeId = "FIN_05", Once = true },
					{ Label = "Ты сломался?", NextNodeId = "FIN_06", Once = true },
					{ Label = "Что теперь?", NextNodeId = "FIN_07" },
				},
			},
			FIN_05 = {
				Id = "FIN_05",
				Speaker = "Дежурный",
				Text = "Вы справились, а я выдавал талоны. Засчитываю как мой успех.",
				Portrait = "KioskSmug",
				VoiceId = "FIN_05",
				NextNodeId = "F_FN02",
			},
			FIN_06 = {
				Id = "FIN_06",
				Speaker = "Дежурный",
				Text = "Проверяю… Нет. Просто вы впервые видите меня в хорошем настроении.",
				Portrait = "KioskHappy",
				VoiceId = "FIN_06",
				NextNodeId = "F_FN02",
			},
			FIN_07 = {
				Id = "FIN_07",
				Speaker = "Дежурный",
				Text = "Буран прошёл, видно до горизонта. Горизонт на месте, отмечаю.",
				Portrait = "Kiosk",
				VoiceId = "FIN_07",
				NextNodeId = "FIN_08",
			},
			FIN_08 = {
				Id = "FIN_08",
				Speaker = "Дежурный",
				Text = 'Ворота открыты. Алиса, Лиза, Макс — <font color="#FFEE44">смену сдали</font>.',
				Portrait = "KioskHappy",
				VoiceId = "FIN_08",
				Choices = {
					{
						Label = "Что напишешь в журнал?",
						NextNodeId = "FIN_10",
						Once = true,
					},
					{ Label = "Пошли к ёлке", NextNodeId = "FIN_11" },
				},
			},
			FIN_10 = {
				Id = "FIN_10",
				Speaker = "Дежурный",
				Text = "«Нарушений много, потерь нет». Первую часть сотру.",
				Portrait = "KioskSmug",
				VoiceId = "FIN_10",
				NextNodeId = "FIN_08",
			},
			FIN_11 = {
				Id = "FIN_11",
				Speaker = "Дежурный",
				Text = "Подарки под ёлкой открылись. В накладных их нет, так что это не по моей части.",
				Portrait = "Kiosk",
				VoiceId = "FIN_11",
				Choices = {
					{
						Label = "Можно открывать?",
						NextNodeId = "FIN_12",
						Once = true,
					},
					{
						Label = "Спасибо, Дежурный",
						NextNodeId = "FIN_13",
						Once = true,
					},
					{
						Label = "К письмам!",
						NextNodeId = "F_FN03",
					},
				},
			},
			FIN_12 = {
				Id = "FIN_12",
				Speaker = "Дежурный",
				Text = "Можно. Сегодня это единственное, что можно без талонов.",
				Portrait = "KioskHappy",
				VoiceId = "FIN_12",
				NextNodeId = "FIN_11",
			},
			FIN_13 = {
				Id = "FIN_13",
				Speaker = "Дежурный",
				Text = "Благодарность принята. Не знаю, куда её деть… положу к талонам.",
				Portrait = "KioskHappy",
				VoiceId = "FIN_13",
				NextNodeId = "FIN_11",
			},
			F_FN03 = {
				Id = "F_FN03",
				Speaker = "Дежурный",
				Text = "Алиса, Лиза, Макс. У каждого своё письмо. Я пока выключу громкую связь.",
				Portrait = "KioskHappy",
				VoiceId = "F_FN03",
				NextNodeId = nil,
			},
		},
	} :: GameTypes.DialogueTree,
}

return DialogueConfig
