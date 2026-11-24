--!strict

local GameTypes = require(script.Parent.Parent.Types.GameTypes)

export type ShopItem = GameTypes.ShopItem

local ShopCatalog: { ShopItem } = {
	{
		Id = "ProFlashlight",
		Title = "Улучшенный фонарь",
		Description = "Широкий и мягкий луч света для тёмных крыльев станции.",
		Category = "Gear",
		Price = 40,
		RequiredAct = 1,
		Icon = "flashlight",
		MaxOwned = 1,
		IsConsumable = false,
	},
	{
		Id = "BatteryPack",
		Title = "Батарейки",
		Description = "Полностью восстанавливают заряд фонарика.",
		Category = "Gear",
		Price = 15,
		RequiredAct = 1,
		Icon = "battery-charging",
		MaxOwned = 3,
		IsConsumable = true,
	},
	{
		Id = "Firecracker",
		Title = "Новогодняя петарда",
		Description = "Оглушает Дежурного на 6 секунд и отгоняет в дальний коридор.",
		Category = "Defense",
		Price = 30,
		RequiredAct = 1,
		Icon = "sparkles",
		MaxOwned = 2,
		IsConsumable = true,
	},
	{
		Id = "HotThermos",
		Title = "Термос с чаем",
		Description = "Ускоряет шаг на 25% на 12 секунд и снимает холод в Котельной.",
		Category = "Survival",
		Price = 25,
		RequiredAct = 1,
		Icon = "cup-soda",
		MaxOwned = 2,
		IsConsumable = true,
	},
	{
		Id = "DetectorRadio",
		Title = "Рация-детектор",
		Description = "Показывает на экране близость монстра без необходимости в наушниках.",
		Category = "Info",
		Price = 45,
		RequiredAct = 2,
		Icon = "radio",
		MaxOwned = 1,
		IsConsumable = false,
	},
	{
		Id = "BoilerPass",
		Title = "Пропуск в Котельную",
		Description = "Открывает дверь во второе крыло и запускает Акт 2.",
		Category = "Progress",
		Price = 80,
		RequiredAct = 1,
		Icon = "key",
		MaxOwned = 1,
		IsConsumable = false,
	},
	{
		Id = "ArchiveKey",
		Title = "Ключ от Радиорубки",
		Description = "Открывает архив, радиовышку и переводит смену в Акт 3.",
		Category = "Progress",
		Price = 140,
		RequiredAct = 2,
		Icon = "key",
		MaxOwned = 1,
		IsConsumable = false,
	},
	{
		Id = "GarageCode",
		Title = "Код ворот гаража",
		Description = "Снимает блокировку ворот и ведёт команду к финалу 00:00.",
		Category = "Progress",
		Price = 200,
		RequiredAct = 3,
		Icon = "star",
		MaxOwned = 1,
		IsConsumable = false,
	},
	{
		Id = "FriendHat",
		Title = "Маска смены (Арт)",
		Description = "Картонная новогодняя маска с рисунком друга и красным колпаком.",
		Category = "Cosmetic",
		Price = 20,
		RequiredAct = 1,
		Icon = "crown",
		MaxOwned = 1,
		IsConsumable = false,
	},
	{
		Id = "FriendHat_Alt",
		Title = "Маска смены (Пиксель)",
		Description = "Второй вариант маски с пиксельным артом и зелёным колпаком.",
		Category = "Cosmetic",
		Price = 20,
		RequiredAct = 1,
		Icon = "sparkles",
		MaxOwned = 1,
		IsConsumable = false,
	},
}

local CatalogById: { [string]: ShopItem } = {}
for _, item in ipairs(ShopCatalog) do
	CatalogById[item.Id] = item
end

local Module = {}
Module.Items = ShopCatalog
Module.ById = CatalogById

function Module.GetItem(itemId: string): ShopItem?
	return CatalogById[itemId]
end

return Module
