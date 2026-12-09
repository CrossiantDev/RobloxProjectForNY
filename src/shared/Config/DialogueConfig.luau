--!strict

local GameTypes = require(script.Parent.Parent.Types.GameTypes)

local DialogueConfig = {}

DialogueConfig.Trees = {
	KioskIntro = {
		Id = "KioskIntro",
		StartNodeId = "intro_1",
		Nodes = {
			intro_1 = {
				Id = "intro_1",
				Speaker = "Киоск «Дежурный»",
				Text = "Доброй метели, стажёры! Смена №66 открыта. На часах 22:40.",
				VoiceCue = "[ровный ретро-голос автомата, лёгкие помехи]",
				NextNodeId = "intro_2",
			},
			intro_2 = {
				Id = "intro_2",
				Speaker = "Киоск «Дежурный»",
				Text = "Прошу к стойке: {Host}, {Friend1}, {Friend2} и {Friend3}. Ворота гаража заперты до выполнения плана.",
				VoiceCue = "[пауза 0.4с, чёткое перечисление]",
				NextNodeId = "intro_3",
			},
			intro_3 = {
				Id = "intro_3",
				Speaker = "Киоск «Дежурный»",
				Text = "Какая справка требуется перед выходом на склад?",
				Choices = {
					{
						Label = "Откуда вы знаете наши имена?",
						NextNodeId = "intro_lore",
					},
					{
						Label = "Как открыть ворота гаража?",
						NextNodeId = "intro_plan",
					},
				},
			},
			intro_lore = {
				Id = "intro_lore",
				Speaker = "Киоск «Дежурный»",
				Text = "Список смены утверждён заранее. Прошлой зимой никто не ушёл без подарка... Почти никто.",
				VoiceCue = "[тихий щелчок кассеты]",
				NextNodeId = "intro_plan",
			},
			intro_plan = {
				Id = "intro_plan",
				Speaker = "Киоск «Дежурный»",
				Text = "Склад посылок открыт. Несите целые коробки в желоба, берите снаряжение за талоны и не шумите.",
				NextNodeId = nil,
			},
		},
	} :: GameTypes.DialogueTree,
	KioskAct2 = {
		Id = "KioskAct2",
		StartNodeId = "act2_1",
		Nodes = {
			act2_1 = {
				Id = "act2_1",
				Speaker = "Киоск «Дежурный»",
				Text = "План по складу закрыт. Теперь за стеной буран и Дом #66 — там держится холод.",
				VoiceCue = "[треск реле и лёгкий свист ветра в динамике]",
				NextNodeId = "act2_2",
			},
			act2_2 = {
				Id = "act2_2",
				Speaker = "Киоск «Дежурный»",
				Text = "О чём напомнить смене перед входом?",
				Choices = {
					{
						Label = "Как выжить в Доме?",
						NextNodeId = "act2_tips",
					},
					{
						Label = "Кто стучит в окна?",
						NextNodeId = "act2_monster",
					},
				},
			},
			act2_tips = {
				Id = "act2_tips",
				Speaker = "Киоск «Дежурный»",
				Text = "Подкидывайте поленья в котёл и чините рацию. Берите термос: если {Friend1} или кто-то замёрзнет, вытаскивайте его сразу.",
				NextNodeId = nil,
			},
			act2_monster = {
				Id = "act2_monster",
				Speaker = "Киоск «Дежурный»",
				Text = "Светите фонарём прямо в окно, когда оно трещит. Если {Friend2} снова рванёт в угол — прикрывайте друг друга.",
				NextNodeId = nil,
			},
		},
	} :: GameTypes.DialogueTree,
	KioskAct3 = {
		Id = "KioskAct3",
		StartNodeId = "act3_1",
		Nodes = {
			act3_1 = {
				Id = "act3_1",
				Speaker = "Киоск «Дежурный»",
				Text = "Без пяти двенадцать, смена. До новогоднего прорыва остался Архив и вышка на улице.",
				VoiceCue = "[прерывистая радиосвязь, хрип кассеты]",
				NextNodeId = "act3_2",
			},
			act3_2 = {
				Id = "act3_2",
				Speaker = "Киоск «Дежурный»",
				Text = "Что проверить по инструкции?",
				Choices = {
					{
						Label = "Как пройти Архив?",
						NextNodeId = "act3_archive",
					},
					{
						Label = "Как довезти тележку к вышке?",
						NextNodeId = "act3_tower",
					},
				},
			},
			act3_archive = {
				Id = "act3_archive",
				Speaker = "Киоск «Дежурный»",
				Text = "Ищите 4 цифры на полках тихо, на корточках. {Friend3}, шкафы вдоль стен — ваше единственное укрытие.",
				NextNodeId = "act3_tower",
			},
			act3_tower = {
				Id = "act3_tower",
				Speaker = "Киоск «Дежурный»",
				Text = "На путях держитесь рядом с дрезиной: чем вас больше у тележки, тем быстрее она едет. Зарядите ЭМП против орды.",
				NextNodeId = nil,
			},
		},
	} :: GameTypes.DialogueTree,
	KioskFinale = {
		Id = "KioskFinale",
		StartNodeId = "fin_1",
		Nodes = {
			fin_1 = {
				Id = "fin_1",
				Speaker = "Киоск «Дежурный»",
				Text = "Сигнал пробит, метель отступила! Смена №66 официально закрыта в 00:00.",
				VoiceCue = "[тёплый перезвон курантов, чистый сигнал]",
				NextNodeId = "fin_2",
			},
			fin_2 = {
				Id = "fin_2",
				Speaker = "Киоск «Дежурный»",
				Text = "{Host}, {Friend1}, {Friend2} и {Friend3} — заберите свои новогодние коробки под ёлкой.",
				NextNodeId = nil,
			},
		},
	} :: GameTypes.DialogueTree,
}

DialogueConfig.Notes = {
	Note1_Sorting = {
		Id = "Note1_Sorting",
		Act = 1 :: GameTypes.ActId,
		WingName = "Wing1_Sorting",
		Title = "Журнал сортировщика",
		Body = {
			"Если кто-то всё-таки пробился сквозь буран: Киоск врёт про обычную смену.",
			"Шум щитков и падающие коробки будят Того, кто остался здесь в старой шинели.",
			"Держите петарды под рукой, особенно если {Friend3} снова начнёт хватать всё подряд.",
		},
		VoiceCue = "[усталый шёпот, на фоне гул люминесцентной лампы]",
	} :: GameTypes.NoteEntry,
	Note2_Boiler = {
		Id = "Note2_Boiler",
		Act = 2 :: GameTypes.ActId,
		WingName = "Wing2_Boiler",
		Title = "Замёрзший термостат",
		Body = {
			"Котёл остывает за минуты. Без горячего чая из киоска ноги перестают слушаться.",
			"Не ходите поодиночке: если обморозит, один в коридоре уже не поднимется.",
			"Говорят, {Friend1} всегда лезет проверять тёмные углы первым. Без фонаря туда нельзя.",
		},
		VoiceCue = "[дрожащий голос, треск рации]",
	} :: GameTypes.NoteEntry,
	Note3_Archive = {
		Id = "Note3_Archive",
		Act = 3 :: GameTypes.ActId,
		WingName = "Wing3_Archive",
		Title = "Последняя отправка",
		Body = {
			"Радиовышка пробивает глушилку, но на последнем рубильнике гаснет весь вестибюль.",
			"Прикрывайте друг друга, пока над воротами не загорится зелёный свет.",
			"Даже {Friend2} придётся перестать убегать в угол и дотянуть до полуночи.",
		},
		VoiceCue = "[взволнованный голос, на фоне обрывок музыкальной шкатулки]",
	} :: GameTypes.NoteEntry,
}

return DialogueConfig
