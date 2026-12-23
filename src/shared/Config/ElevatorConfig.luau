--!strict
-- Seconds on RoundClock. Doors and signs animate locally on the same timeline
-- as the server's boarding, walk through the threshold and handoff to the arena.
local ElevatorConfig = {
	Board = 0.55,
	Close = 1.45,
	Descend = 2.35,
	Arrive = 5.75,
	Open = 6.12,
	Walk = 7.12,
	Fade = 8.72,
	Finish = 9.14,
	ExitSpeed = 12,
	ExitZ = -17,
}

export type Stop = {
	Number: string,
	Title: string,
	Sign: string,
	Accent: Color3,
	Wall: Color3,
	Trim: Color3,
	Lamp: Color3,
}

ElevatorConfig.Stops = {
	Warehouse = {
		Number = "01",
		Title = "СКЛАД",
		Sign = "ПРИЁМ ГРУЗА",
		Accent = Color3.fromRGB(250, 178, 48),
		Wall = Color3.fromRGB(54, 82, 81),
		Trim = Color3.fromRGB(31, 47, 52),
		Lamp = Color3.fromRGB(255, 217, 140),
	},
	Cabin = {
		Number = "02",
		Title = "ДОМ",
		Sign = "КОТЕЛЬНАЯ",
		Accent = Color3.fromRGB(250, 123, 64),
		Wall = Color3.fromRGB(125, 72, 48),
		Trim = Color3.fromRGB(64, 42, 35),
		Lamp = Color3.fromRGB(255, 181, 103),
	},
	Archive = {
		Number = "03",
		Title = "АРХИВ",
		Sign = "ХРАНИЛИЩЕ",
		Accent = Color3.fromRGB(137, 229, 191),
		Wall = Color3.fromRGB(39, 85, 71),
		Trim = Color3.fromRGB(153, 117, 66),
		Lamp = Color3.fromRGB(180, 255, 212),
	},
	RadioTower = {
		Number = "04",
		Title = "РЕАКТОРНЫЙ БЛОК",
		Sign = "БЛОК 66",
		Accent = Color3.fromRGB(240, 174, 88),
		Wall = Color3.fromRGB(54, 48, 42),
		Trim = Color3.fromRGB(32, 28, 24),
		Lamp = Color3.fromRGB(255, 198, 122),
	},
} :: { [string]: Stop }

return ElevatorConfig
