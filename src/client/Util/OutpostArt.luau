--!strict
-- OutpostArt — визуальный слой аванпостов The Station #66: дом, архив, радиовышка.
-- Контроллер сам обходит видимые детали и источники света и следит за стримингом,
-- поэтому Apply только перекрашивает статичное окружение и приглушает лампы.
-- Вызов идемпотентен: повторный проход по той же детали даёт тот же результат.
-- Модуль ничего не создаёт, не удаляет и не трогает игровое состояние.

local OutpostArt = {}

local Mat = Enum.Material

-- Холодная грязь, к которой сводятся все оттенки: выцветшее, а не «цветное».
local COLD_GREY = Color3.fromRGB(92, 96, 102)

-- Папки, которые принадлежат игре, а не декорации.
local BLOCKED_EXACT: { [string]: boolean } = {
	Interactables = true,
	NavModifiers = true,
	PlayerSpawns = true,
	MonsterSpawns = true,
	HidingSpots = true,
	ClueSpots = true,
	SupplyTerminals = true,
	ActiveMinigameProps = true,
	MaskPreviewProps = true,
	MonsterWaypoints = true,
	Spawns = true,
	Zones = true,
	Windows = true,
}

-- Подстроки имён: ловят служебные детали и папки, добавленные позже.
local BLOCKED_HINTS = {
	"waypoint",
	"spawn",
	"interact",
	"navmodifier",
	"hidingspot",
	"cluespot",
	"supplyterminal",
	"trigger",
	"hitbox",
	"collision",
	"window",
	"zone",
}

local GAMEPLAY_CLASSES = { "ProximityPrompt", "ClickDetector", "Humanoid", "Seat", "Tool" }

-- Лампы-индикаторы состояния: их цвет читает игрок, поэтому не трогаем.
local INDICATOR_NAMES: { [string]: boolean } = {
	LeverBeacon = true,
	SemaphoreLamp = true,
	CRTScreen = true,
	RadioDialGlow = true,
	DockStatusGlow = true,
	TowerBeaconCore = true,
	Headlight = true,
	EmpEmitter = true,
	ExitLamp = true,
	FireboxEmbers = true,
}

local DECORATIVE_LIGHTS: { [string]: boolean } = {
	Bulb = true,
	PorchLampBulb = true,
	DeskLampShade = true,
	DepotLamp = true,
	StationLamp = true,
	TunnelLamp = true,
}

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

-- Детерминированный разброс по имени: одинаковый результат при каждом вызове.
local function hash(name: string): number
	local total = 0
	for i = 1, #name do
		total = (total * 31 + string.byte(name, i)) % 997
	end
	return total / 997
end

local function vary(color: Color3, name: string, spread: number): Color3
	local k = 1 + (hash(name) - 0.5) * 2 * spread
	return Color3.new(
		math.clamp(color.R * k, 0, 1),
		math.clamp(color.G * k, 0, 1),
		math.clamp(color.B * k, 0, 1)
	)
end

local function isBlockedName(name: string): boolean
	if BLOCKED_EXACT[name] then
		return true
	end
	local lower = string.lower(name)
	for _, hint in ipairs(BLOCKED_HINTS) do
		if string.find(lower, hint, 1, true) then
			return true
		end
	end
	return false
end

local function isStatic(item: Instance): boolean
	local node: Instance? = item
	while node do
		if isBlockedName(node.Name) then
			return false
		end
		node = node.Parent
	end
	return true
end

local function hasGameplayChild(item: Instance): boolean
	for _, className in ipairs(GAMEPLAY_CLASSES) do
		if item:FindFirstChildWhichIsA(className, true) then
			return true
		end
	end
	return false
end

local function normalizeStage(stage: string): string?
	local lower = string.lower(stage)
	if string.find(lower, "cabin", 1, true) then
		return "Cabin"
	elseif string.find(lower, "archive", 1, true) then
		return "Archive"
	elseif string.find(lower, "radio", 1, true) or string.find(lower, "tower", 1, true) then
		return "RadioTower"
	end
	return nil
end

-- Выцветшая бумага и корешки: один ряд книг — один оттенок, ряды не совпадают.
local function bookColor(part: BasePart): Color3
	local spines = {
		rgb(86, 62, 58),
		rgb(58, 66, 74),
		rgb(74, 78, 62),
		rgb(96, 84, 70),
		rgb(66, 58, 70),
	}
	local index = math.floor(math.abs(part.Position.X) * 2 + math.abs(part.Position.Z) * 3)
		% #spines
	return spines[index + 1]
end

-- Цвет детали по сцене и материалу. nil — материал оставляем авторским.
local function partColor(stage: string, part: BasePart): Color3?
	local material = part.Material

	if stage == "Cabin" then
		if material == Mat.WoodPlanks then
			return rgb(89, 80, 70)
		elseif material == Mat.Wood then
			return rgb(94, 80, 70)
		elseif material == Mat.Brick then
			return rgb(85, 75, 69)
		elseif material == Mat.Slate then
			return rgb(64, 68, 76)
		elseif material == Mat.Snow then
			return rgb(206, 214, 224)
		elseif material == Mat.Fabric then
			return rgb(96, 84, 80)
		elseif material == Mat.Metal then
			return rgb(80, 78, 78)
		elseif material == Mat.SmoothPlastic then
			return rgb(138, 134, 124)
		elseif material == Mat.Grass then
			return rgb(52, 60, 56)
		end
		return nil
	elseif stage == "Archive" then
		if material == Mat.Concrete then
			return rgb(96, 98, 102)
		elseif material == Mat.WoodPlanks then
			return rgb(102, 88, 76)
		elseif material == Mat.Wood then
			return rgb(84, 68, 58)
		elseif material == Mat.Fabric then
			return rgb(90, 62, 60)
		elseif material == Mat.Metal then
			return rgb(62, 60, 60)
		elseif material == Mat.SmoothPlastic then
			return bookColor(part)
		end
		return nil
	else
		if material == Mat.Concrete then
			return rgb(91, 97, 105)
		elseif material == Mat.Metal then
			return rgb(90, 102, 116)
		elseif material == Mat.Slate then
			return rgb(82, 90, 100)
		elseif material == Mat.WoodPlanks then
			return rgb(76, 72, 72)
		elseif material == Mat.Wood then
			return rgb(70, 66, 66)
		elseif material == Mat.Rock then
			return rgb(62, 70, 82)
		elseif material == Mat.Snow then
			return rgb(157, 175, 192)
		end
		return nil
	end
end

-- Материал меняем только там, где авторский пластик ломает образ выцветшего дерева.
local function partMaterial(stage: string, part: BasePart): Enum.Material?
	if stage == "Cabin" and part.Material == Mat.SmoothPlastic then
		local name = part.Name
		if string.find(name, "Wall", 1, true) then
			return Mat.WoodPlanks
		end
	end
	return nil
end

-- Тон и потолок яркости практической лампы. nil — лампу не трогаем.
local function lightTone(stage: string, lampName: string): (Color3?, number?)
	local lower = string.lower(lampName)

	if stage == "Cabin" then
		if string.find(lower, "porch", 1, true) then
			return rgb(213, 182, 142), 1.15
		elseif string.find(lower, "yard", 1, true) then
			return rgb(212, 168, 126), 1.6
		end
		return rgb(235, 183, 127), 0.7
	elseif stage == "Archive" then
		if string.find(lower, "desk", 1, true) then
			return rgb(250, 190, 114), 1.2
		end
		return rgb(216, 213, 177), 0.72
	else
		if string.find(lower, "depot", 1, true) or string.find(lower, "station", 1, true) then
			return rgb(236, 192, 144), 0.85
		end
		return rgb(190, 210, 234), 0.86
	end
end

local function isDecorativeLight(name: string): boolean
	return DECORATIVE_LIGHTS[name] == true
		or name:match("^ChandelierBulb_") ~= nil
		or name:match("^YardLanternBulb_") ~= nil
		or name:match("^PoleLamp_") ~= nil
end

local function stylePart(stage: string, part: BasePart): boolean
	if
		INDICATOR_NAMES[part.Name]
		or part:IsA("MeshPart")
		or not part.Anchored
		or part.Transparency > 0.4
	then
		return false
	end
	if hasGameplayChild(part) then
		return false
	end

	local target = partColor(stage, part)
	if target then
		part.Color = vary(target:Lerp(COLD_GREY, 0.12), part.Name, 0.05)
	end

	local material = partMaterial(stage, part)
	if material then
		if part.CanCollide and not part.CustomPhysicalProperties then
			part.CustomPhysicalProperties = part.CurrentPhysicalProperties
		end
		part.Material = material
	end

	return target ~= nil or material ~= nil
end

local function styleLight(stage: string, light: Light): boolean
	local lamp = light.Parent
	if not lamp then
		return false
	end
	if not isDecorativeLight(lamp.Name) then
		return false
	end

	local color, cap = lightTone(stage, lamp.Name)
	if color then
		light.Color = color
	end
	-- Только приглушаем: повторный вызов не накапливает изменение яркости.
	if cap and light.Brightness > cap then
		light.Brightness = cap
	end
	if light:IsA("PointLight") then
		if stage == "Cabin" and lamp.Name == "Bulb" then
			light.Range = math.min(light.Range, 34)
		elseif stage == "Archive" and lamp.Name:find("ChandelierBulb", 1, true) then
			light.Range = math.min(light.Range, 46)
		elseif stage == "RadioTower" and lamp.Name == "DepotLamp" then
			light.Range = math.min(light.Range, 37)
		end
	end

	return color ~= nil
end

-- Вызывается контроллером для каждой видимой детали или источника света.
function OutpostArt.Apply(stage: string, item: Instance): boolean
	local resolved = normalizeStage(stage)
	if not resolved or not isStatic(item) then
		return false
	end

	if item:IsA("BasePart") then
		return stylePart(resolved, item :: BasePart)
	elseif item:IsA("Light") then
		return styleLight(resolved, item :: Light)
	end

	return false
end

return OutpostArt
