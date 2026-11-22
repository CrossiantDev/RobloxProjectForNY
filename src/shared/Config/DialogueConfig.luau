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
