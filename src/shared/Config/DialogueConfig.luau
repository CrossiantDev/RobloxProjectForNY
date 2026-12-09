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
}

export type QuipEntry = {
	Text: string,
	Portrait: GameTypes.DialoguePortrait,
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

-- Завязка (титры перед Вестибюлем)
DialogueConfig.IntroCredits = {
	'31 декабря. <font color="#FFEE44">Станция №66</font>. Последняя электричка ушла в 21:40.',
	"Вас втроём оставили на ночную смену. В праздник, да.",
	"Начальник станции уехал в шесть. Сказал: «Киоск всё объяснит».",
	"Связи нет. Пути замело по колено.",
	'Ворота к перрону заперты до <font color="#FFEE44">полуночи</font>. Ключа ни у кого нет.',
	'В журнале смены три фамилии. На полях кто-то нацарапал: <font color="#FF6666">«Окна не открывать»</font>.',
	'В углу щёлкает и загорается старый автомат. На табличке написано <font color="#FFEE44">«Дежурный»</font>.',
}

-- Если просто тыкать в Киоск после прослушанного инструктажа
DialogueConfig.RandomPokes = {
	{
		Text = "Нажатие засчитано. Пользы от него не обнаружено.",
		Portrait = "Kiosk",
	},
	{
		Text = "Не стучите по экрану, он и так всё видит.",
		Portrait = "KioskAnnoyed",
	},
	{ Text = "Ожидайте… Можно не ожидать.", Portrait = "KioskSmug" },
	{
		Text = 'Запрос обрабатывается с <font color="#FFEE44">1999 года</font>. Вы в очереди сорок первые.',
		Portrait = "KioskSmug",
	},
	{
		Text = "Я автомат, а не ёлка. Огоньки не зажигаю.",
		Portrait = "KioskAnnoyed",
	},
	{
		Text = "Ещё раз нажмёте, и я спишу талон. Шучу. Или нет.",
		Portrait = "KioskCreepy",
	},
} :: { PokeEntry }

-- Комментарии Дежурного при покупках в магазине
DialogueConfig.PurchaseQuips = {
	ProFlashlight = {
		Text = "Свет теперь ваш, темнота — его. Батарейки отдельно.",
		Portrait = "KioskSmug",
	},
	Firecracker = {
		Text = "Громко. Он такого не любит, я тоже.",
		Portrait = "KioskAnnoyed",
	},
	HotThermos = {
		Text = "Пейте маленькими глотками, второго не будет.",
		Portrait = "Kiosk",
	},
	DetectorRadio = {
		Text = "Пищит — значит, работает. К сожалению.",
		Portrait = "KioskCreepy",
	},
	FriendHat = {
		Text = "Не защищает. Зато погибать будете нарядными.",
		Portrait = "KioskSmug",
	},
} :: { [string]: QuipEntry }

DialogueConfig.Trees = {
	-- 1. Перед Складом
	KioskIntro = {
		Id = "KioskIntro",
		StartNodeId = "i_1",
		Nodes = {
			i_1 = {
				Id = "i_1",
				Speaker = "Дежурный",
				Text = 'Включение… Память: <font color="#FFEE44">64 килобайта</font>. На всех хватит.',
				Portrait = "KioskGlitch",
				NextNodeId = "i_2",
			},
			i_2 = {
				Id = "i_2",
				Speaker = "Дежурный",
				Text = "Вижу трёх человек. Или двух человек и нечто похожее на человека.",
				Portrait = "KioskSmug",
				Choices = {
					{ Label = "Ты кто такой?", NextNodeId = "i_2a" },
					{ Label = "Мы тут застряли", NextNodeId = "i_2b" },
					{ Label = "Открой ворота", NextNodeId = "i_2c" },
				},
			},
			i_2a = {
				Id = "i_2a",
				Speaker = "Дежурный",
				Text = 'Киоск <font color="#FFEE44">«Дежурный»</font>, выпуск 1999 года. Гарантия кончилась, а я нет.',
				Portrait = "KioskSmug",
				NextNodeId = "i_3",
			},
			i_2b = {
				Id = "i_2b",
				Speaker = "Дежурный",
				Text = '«Застряли» — это не статус. Ваш статус — <font color="#FFEE44">«На ночной смене»</font>.',
				Portrait = "Kiosk",
				NextNodeId = "i_3",
			},
			i_2c = {
				Id = "i_2c",
				Speaker = "Дежурный",
				Text = 'Функции «открыть ворота» у меня нет. Есть <font color="#FF6666">«выдать штраф»</font>, могу предложить её.',
				Portrait = "KioskAnnoyed",
				NextNodeId = "i_3",
			},
			i_3 = {
				Id = "i_3",
				Speaker = "Дежурный",
				Text = "Перекличка. Отвечайте «здесь», «тут» тоже приму.",
				Portrait = "Kiosk",
				NextNodeId = "i_4",
			},
			i_4 = {
				Id = "i_4",
				Speaker = "Дежурный",
				Text = '<font color="#FFEE44">Алиса</font> — есть. Пропуск просрочен, делаю вид, что не заметил.',
				Portrait = "KioskSmug",
				NextNodeId = "i_5",
			},
			i_5 = {
				Id = "i_5",
				Speaker = "Дежурный",
				Text = '<font color="#FFEE44">Лиза</font> — есть. Лица нет в базе. Видимо, вас записали на работу не по вашей воле. Ничего, потерпите.',
				Portrait = "Kiosk",
				NextNodeId = "i_6",
			},
			i_6 = {
				Id = "i_6",
				Speaker = "Дежурный",
				Text = '<font color="#FFEE44">Макс</font> — есть. Пульс высокий. Для этой станции это не норма. Обычно он нулевой.',
				Portrait = "KioskCreepy",
				NextNodeId = "i_7",
			},
			i_7 = {
				Id = "i_7",
				Speaker = "Дежурный",
				Text = 'Ворота откроются в <font color="#FFEE44">00:00</font>. Приказ не мой. Мой был бы «не выключать Дежурного».',
				Portrait = "Kiosk",
				Choices = {
					{ Label = "А до полуночи что?", NextNodeId = "i_7a" },
					{ Label = "А если не пойдём?", NextNodeId = "i_7b" },
					{ Label = "Кто «он»?", NextNodeId = "i_7c" },
				},
			},
			i_7a = {
				Id = "i_7a",
				Speaker = "Дежурный",
				Text = "Работа на складе, товарищ. Один бегает, двое жмут кнопки — как в любой конторе… наверное.",
				Portrait = "KioskSmug",
				NextNodeId = "i_8",
			},
			i_7b = {
				Id = "i_7b",
				Speaker = "Дежурный",
				Text = "Тогда ждите у ёлки. Тот, от кого бегают, потом тоже сюда придёт.",
				Portrait = "KioskCreepy",
				NextNodeId = "i_8",
			},
			i_7c = {
				Id = "i_7c",
				Speaker = "Дежурный",
				Text = "В штатном расписании его нет, а на складе есть. Жалобу я уже писал. Но никто не пришёл…",
				Portrait = "KioskAnnoyed",
				NextNodeId = "i_8",
			},
			i_8 = {
				Id = "i_8",
				Speaker = "Дежурный",
				Text = "На пульте шлюзы, камеры и сирены. Подписаны все кнопки, кроме одной.",
				Portrait = "Kiosk",
				Choices = {
					{
						Label = "А неподписанная что делает?",
						NextNodeId = "i_8a",
					},
					{ Label = "Как его отвлечь?", NextNodeId = "i_8b" },
				},
			},
			i_8a = {
				Id = "i_8a",
				Speaker = "Дежурный",
				Text = "Не знаю. Последний, кто её нажал, так и не рассказал.",
				Portrait = "KioskCreepy",
				NextNodeId = "i_9",
			},
			i_8b = {
				Id = "i_8b",
				Speaker = "Дежурный",
				Text = '<font color="#FFEE44">Сиреной</font>. Секунд десять она работает, потом ему становится любопытно.',
				Portrait = "Kiosk",
				NextNodeId = "i_9",
			},
			i_9 = {
				Id = "i_9",
				Speaker = "Дежурный",
				Text = "Камера 4 иногда показывает лишнее. В 1999-м это называлось не баг, а особенность.",
				Portrait = "KioskSmug",
				NextNodeId = "i_10",
			},
			i_10 = {
				Id = "i_10",
				Speaker = "Дежурный",
				Text = "Талоны дам за грузы. Сдачи нет, чеков нет, чувство юмора только по праздникам.",
				Portrait = "Kiosk",
				Choices = {
					{ Label = "Пошли", NextNodeId = "i_10a" },
					{ Label = "Можно ещё вопрос?", NextNodeId = "i_10b" },
				},
			},
			i_10a = {
				Id = "i_10a",
				Speaker = "Дежурный",
				Text = 'Смена приступила в <font color="#FFEE44">22:07</font>. Удачи в ассортименте нет, так что желаю бесплатно.',
				Portrait = "KioskSmug",
				NextNodeId = nil,
			},
			i_10b = {
				Id = "i_10b",
				Speaker = "Дежурный",
				Text = "Можно. Ответ: нет.",
				Portrait = "KioskAnnoyed",
				NextNodeId = nil,
			},
		},
	} :: GameTypes.DialogueTree,

	-- 2. Перед Домом #66 / Котельной
	KioskAct2 = {
		Id = "KioskAct2",
		StartNodeId = "a2_1",
		Nodes = {
			a2_1 = {
				Id = "a2_1",
				Speaker = "Дежурный",
				Text = "Груз принят. Один ящик тикает, его я тоже принял.",
				Portrait = "KioskSmug",
				NextNodeId = "a2_2",
			},
			a2_2 = {
				Id = "a2_2",
				Speaker = "Дежурный",
				Text = "Талоны начислены. Тратьте сразу — после девяносто восьмого года копить не советую.",
				Portrait = "Kiosk",
				Choices = {
					{ Label = "Куда теперь?", NextNodeId = "a2_2a" },
					{ Label = "Можно просто погреться?", NextNodeId = "a2_2b" },
				},
			},
			a2_2a = {
				Id = "a2_2a",
				Speaker = "Дежурный",
				Text = 'В <font color="#FFEE44">Дом №66</font>, в котельную. Там тепло, пока печь горит.',
				Portrait = "Kiosk",
				NextNodeId = "a2_3",
			},
			a2_2b = {
				Id = "a2_2b",
				Speaker = "Дежурный",
				Text = 'Можно, в <font color="#FFEE44">Доме №66</font>. Только топить будете сами.',
				Portrait = "KioskSmug",
				NextNodeId = "a2_3",
			},
			a2_3 = {
				Id = "a2_3",
				Speaker = "Дежурный",
				Text = "На улице минус тридцать один. Дальше датчик просит не уточнять, у него тоже нервы.",
				Portrait = "KioskAnnoyed",
				NextNodeId = "a2_4",
			},
			a2_4 = {
				Id = "a2_4",
				Speaker = "Дежурный",
				Text = 'Котёл не должен погаснуть. Поленья на улице, <font color="#FF6666">оно</font> тоже на улице.',
				Portrait = "KioskCreepy",
				Choices = {
					{ Label = "А если погаснет?", NextNodeId = "a2_4a" },
					{ Label = "А если кто-то замёрзнет?", NextNodeId = "a2_4b" },
				},
			},
			a2_4a = {
				Id = "a2_4a",
				Speaker = "Дежурный",
				Text = "Дом остынет за минуту, вы за две. Я никогда — у меня нет чувств. Почти.",
				Portrait = "KioskSmug",
				NextNodeId = "a2_5",
			},
			a2_4b = {
				Id = "a2_4b",
				Speaker = "Дежурный",
				Text = "Поднимайте сразу. Лежачих он любит больше всего. Естественно, есть.",
				Portrait = "KioskCreepy",
				NextNodeId = "a2_5",
			},
			a2_5 = {
				Id = "a2_5",
				Speaker = "Дежурный",
				Text = "Рация в доме сломана. Схема на крышке, правда от другой рации.",
				Portrait = "Kiosk",
				NextNodeId = "a2_6",
			},
			a2_6 = {
				Id = "a2_6",
				Speaker = "Дежурный",
				Text = "В окна будут стучать.",
				Portrait = "KioskCreepy",
				Choices = {
					{ Label = "Не открывать?", NextNodeId = "a2_6a" },
					{ Label = "А если это Дед Мороз?", NextNodeId = "a2_6b" },
					{ Label = "Чем отгонять?", NextNodeId = "a2_6c" },
				},
			},
			a2_6a = {
				Id = "a2_6a",
				Speaker = "Дежурный",
				Text = "Не открывать, даже если голос знакомый. Особенно если знакомый.",
				Portrait = "KioskCreepy",
				NextNodeId = "a2_7",
			},
			a2_6b = {
				Id = "a2_6b",
				Speaker = "Дежурный",
				Text = "Дед Мороз ходит через дверь. И здесь он не появлялся с 1991-го.",
				Portrait = "KioskSmug",
				NextNodeId = "a2_7",
			},
			a2_6c = {
				Id = "a2_6c",
				Speaker = "Дежурный",
				Text = '<font color="#FFEE44">Петарды</font> прямо через стекло. Он, как и я, не любит, когда в него кидают булыги.',
				Portrait = "KioskAnnoyed",
				NextNodeId = "a2_7",
			},
			a2_7 = {
				Id = "a2_7",
				Speaker = "Дежурный",
				Text = 'Рекомендую <font color="#FFEE44">термос</font>. Он горячий, я проверял, было больно.',
				Portrait = "Kiosk",
				NextNodeId = "a2_8",
			},
			a2_8 = {
				Id = "a2_8",
				Speaker = "Дежурный",
				Text = "И ещё. Если стук прекратится — пересчитайте друг друга.",
				Portrait = "KioskCreepy",
				Choices = {
					{ Label = "Зачем?", NextNodeId = "a2_8a" },
					{ Label = "Понятно", NextNodeId = "a2_8b" },
				},
			},
			a2_8a = {
				Id = "a2_8a",
				Speaker = "Дежурный",
				Text = "Для отчётности.",
				Portrait = "Kiosk",
				NextNodeId = nil,
			},
			a2_8b = {
				Id = "a2_8b",
				Speaker = "Дежурный",
				Text = "Пока нет. Но будет. При результате больше 0.",
				Portrait = "KioskSmug",
				NextNodeId = nil,
			},
		},
	} :: GameTypes.DialogueTree,

	-- 3. Перед Архивом
	KioskAct3 = {
		Id = "KioskAct3",
		StartNodeId = "a3_1",
		Nodes = {
			a3_1 = {
				Id = "a3_1",
				Speaker = "Дежурный",
				Text = "Дом устоял. Пересчитал вас дважды — оба раза трое. Неожиданно.",
				Portrait = "KioskSmug",
				Choices = {
					{ Label = "Ты что, ставил на нас?", NextNodeId = "a3_1a" },
					{ Label = "Что дальше?", NextNodeId = "a3_1b" },
				},
			},
			a3_1a = {
				Id = "a3_1a",
				Speaker = "Дежурный",
				Text = "В Советском Союзе азартные игры запрещены. Но я бы выиграл.",
				Portrait = "KioskSmug",
				NextNodeId = "a3_2",
			},
			a3_1b = {
				Id = "a3_1b",
				Speaker = "Дежурный",
				Text = '<font color="#FFEE44">Радиорубка</font>, связь с миром. Хотя с миром у меня связь плохая и без неё.',
				Portrait = "Kiosk",
				NextNodeId = "a3_2",
			},
			a3_2 = {
				Id = "a3_2",
				Speaker = "Дежурный",
				Text = "Рубка заперта на код из четырёх цифр. Это не 1234, я проверял.",
				Portrait = "Kiosk",
				Choices = {
					{ Label = "Где код?", NextNodeId = "a3_2a" },
					{ Label = "Может, 0000?", NextNodeId = "a3_2b" },
				},
			},
			a3_2a = {
				Id = "a3_2a",
				Speaker = "Дежурный",
				Text = 'В <font color="#FFEE44">Архиве</font>. Архивариус разложил цифры по папкам и ушёл без пропуска.',
				Portrait = "Kiosk",
				NextNodeId = "a3_3",
			},
			a3_2b = {
				Id = "a3_2b",
				Speaker = "Дежурный",
				Text = "Тоже нет. Вы предсказуемы, как прошлая смена.",
				Portrait = "KioskAnnoyed",
				NextNodeId = "a3_3",
			},
			a3_3 = {
				Id = "a3_3",
				Speaker = "Дежурный",
				Text = 'В Архиве не бегать, не шуметь, двигаться на корточках. Как в библиотеке, только библиотекарь там <font color="#FF6666">не человек</font>.',
				Portrait = "KioskCreepy",
				NextNodeId = "a3_4",
			},
			a3_4 = {
				Id = "a3_4",
				Speaker = "Дежурный",
				Text = "Шкафы стоят для документов. И для вас, если услышите шаги.",
				Portrait = "Kiosk",
				Choices = {
					{ Label = "А если найдёт в шкафу?", NextNodeId = "a3_4a" },
					{ Label = "Детектор поможет?", NextNodeId = "a3_4b" },
				},
			},
			a3_4a = {
				Id = "a3_4a",
				Speaker = "Дежурный",
				Text = "Тогда вас оставят храниться в Архиве. Бессрочно.",
				Portrait = "KioskCreepy",
				NextNodeId = nil,
			},
			a3_4b = {
				Id = "a3_4b",
				Speaker = "Дежурный",
				Text = "Пищит — он рядом, пищит без остановки — не дышите. Если пищит голосом — выбросьте.",
				Portrait = "KioskCreepy",
				NextNodeId = nil,
			},
		},
	} :: GameTypes.DialogueTree,

	-- 3б. После того как получили код в Архиве (перед Радиовышкой)
	KioskAct3_Code = {
		Id = "KioskAct3_Code",
		StartNodeId = "c_1",
		Nodes = {
			c_1 = {
				Id = "c_1",
				Speaker = "Дежурный",
				Text = 'С кодом выходите на пути. В депо стоит <font color="#FFEE44">дрезина</font>.',
				Portrait = "Kiosk",
				NextNodeId = "c_2",
			},
			c_2 = {
				Id = "c_2",
				Speaker = "Дежурный",
				Text = "На ней катушка Теслы — голыми руками не трогать. Перчаток не продаю, недосмотр снабжения.",
				Portrait = "KioskAnnoyed",
				Choices = {
					{ Label = "Как она едет?", NextNodeId = "c_2a" },
					{ Label = "Зачем ЭМП?", NextNodeId = "c_2b" },
				},
			},
			c_2a = {
				Id = "c_2a",
				Speaker = "Дежурный",
				Text = "Толкает один — ползёт, толкают трое — едет. Мотор у неё есть, это вы.",
				Portrait = "KioskSmug",
				NextNodeId = "c_3",
			},
			c_2b = {
				Id = "c_2b",
				Speaker = "Дежурный",
				Text = "Катушка копит разряд и бьёт всех вокруг, кроме своих. Обычно.",
				Portrait = "KioskSmug",
				Choices = {
					{ Label = "Что значит «обычно»?!", NextNodeId = "c_2b2" },
				},
			},
			c_2b2 = {
				Id = "c_2b2",
				Speaker = "Дежурный",
				Text = "Это значит: отойдите на шаг.",
				Portrait = "Kiosk",
				NextNodeId = "c_3",
			},
			c_3 = {
				Id = "c_3",
				Speaker = "Дежурный",
				Text = 'Их будет <font color="#FF6666">много</font>. Раньше я не говорил.',
				Portrait = "KioskCreepy",
				Choices = {
					{ Label = "Почему?!", NextNodeId = "c_3a" },
					{ Label = "Сколько — много?", NextNodeId = "c_3b" },
				},
			},
			c_3a = {
				Id = "c_3a",
				Speaker = "Дежурный",
				Text = "Вы не спрашивали. Отвечать на незаданные вопросы регламент не требует.",
				Portrait = "KioskSmug",
				NextNodeId = "c_4",
			},
			c_3b = {
				Id = "c_3b",
				Speaker = "Дежурный",
				Text = "Счётчик дошёл до 99 и обнулился. Так что, может, ни одного.",
				Portrait = "KioskGlitch",
				NextNodeId = "c_4",
			},
			c_4 = {
				Id = "c_4",
				Speaker = "Дежурный",
				Text = "Вышке нужно время, чтобы пробить сигнал. Дайте ей его, а я пока загружу финальную реплику.",
				Portrait = "Kiosk",
				NextNodeId = nil,
			},
		},
	} :: GameTypes.DialogueTree,

	-- 4. Финал (00:00, буран прошёл)
	KioskFinale = {
		Id = "KioskFinale",
		StartNodeId = "f_1",
		Nodes = {
			f_1 = {
				Id = "f_1",
				Speaker = "Дежурный",
				Text = "23:59:58… 23:59:59…",
				Portrait = "Kiosk",
				NextNodeId = "f_2",
			},
			f_2 = {
				Id = "f_2",
				Speaker = "Дежурный",
				Text = '<font color="#FFEE44">00:00</font>.',
				Portrait = "KioskHappy",
				NextNodeId = "f_3",
			},
			f_3 = {
				Id = "f_3",
				Speaker = "Дежурный",
				Text = 'Дата: <font color="#FFEE44">01.01.00</font>. Такой в регламенте нет. Конца света не наблюдаю, принимаю.',
				Portrait = "KioskGlitch",
				Choices = {
					{ Label = "Мы справились?", NextNodeId = "f_3a" },
					{ Label = "Ты сломался?", NextNodeId = "f_3b" },
				},
			},
			f_3a = {
				Id = "f_3a",
				Speaker = "Дежурный",
				Text = "Вы справились, а я выдавал талоны. Засчитываю как мой успех.",
				Portrait = "KioskSmug",
				NextNodeId = "f_4",
			},
			f_3b = {
				Id = "f_3b",
				Speaker = "Дежурный",
				Text = "Проверяю… Нет. Просто вы впервые видите меня в хорошем настроении.",
				Portrait = "KioskHappy",
				NextNodeId = "f_4",
			},
			f_4 = {
				Id = "f_4",
				Speaker = "Дежурный",
				Text = "Буран прошёл, видно до горизонта. Горизонт на месте.",
				Portrait = "Kiosk",
				NextNodeId = "f_5",
			},
			f_5 = {
				Id = "f_5",
				Speaker = "Дежурный",
				Text = "Ворота открыты. Смена окончена… На сегодня.",
				Portrait = "KioskSmug",
				Choices = {
					{ Label = "Пойдёшь с нами?", NextNodeId = "f_5a" },
					{ Label = "Что напишешь в журнал?", NextNodeId = "f_5b" },
				},
			},
			f_5a = {
				Id = "f_5a",
				Speaker = "Дежурный",
				Text = "Ног нет, розетка здесь. Пришлите открытку.",
				Portrait = "Kiosk",
				NextNodeId = "f_6",
			},
			f_5b = {
				Id = "f_5b",
				Speaker = "Дежурный",
				Text = "«Нарушений много, потерь нет». Первую часть сотру.",
				Portrait = "KioskHappy",
				NextNodeId = "f_6",
			},
			f_6 = {
				Id = "f_6",
				Speaker = "Дежурный",
				Text = '<font color="#FFEE44">Алиса, Макс и Лиза</font> — смену сдали.',
				Portrait = "KioskHappy",
				NextNodeId = "f_7",
			},
			f_7 = {
				Id = "f_7",
				Speaker = "Дежурный",
				Text = "Подарки под ёлкой открылись. В накладных их нет, так что считайте, что это не по моей части.",
				Portrait = "KioskSmug",
				Choices = {
					{ Label = "Можно открывать?", NextNodeId = "f_7a" },
					{ Label = "Спасибо, Дежурный", NextNodeId = "f_7b" },
				},
			},
			f_7a = {
				Id = "f_7a",
				Speaker = "Дежурный",
				Text = "Можно. Сегодня это единственное, что можно без талонов.",
				Portrait = "KioskHappy",
				NextNodeId = "f_8",
			},
			f_7b = {
				Id = "f_7b",
				Speaker = "Дежурный",
				Text = "Благодарность принята. Не знаю, куда её деть, положу к талонам.",
				Portrait = "KioskHappy",
				NextNodeId = "f_8",
			},
			f_8 = {
				Id = "f_8",
				Speaker = "Дежурный",
				Text = '<font color="#FFEE44">С Новым годом</font>. Этого в регламенте нет, дописал от руки. Рук у меня тоже нет.',
				Portrait = "KioskHappy",
				NextNodeId = "f_9",
			},
			f_9 = {
				Id = "f_9",
				Speaker = "Дежурный",
				Text = "До следующей смены. Она тоже выпадет на 31-е.",
				Portrait = "KioskSmug",
				NextNodeId = nil,
			},
		},
	} :: GameTypes.DialogueTree,
}

return DialogueConfig
