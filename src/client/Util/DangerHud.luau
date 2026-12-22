--!strict
-- Field instrument skin. A round owns the decorations, not the HUD values.

local GuiService = game:GetService("GuiService")
local TweenService = game:GetService("TweenService")

local DangerHud = {}

local PALETTE = {
	Glass = Color3.fromRGB(13, 16, 18),
	GlassRaised = Color3.fromRGB(24, 29, 31),
	Etch = Color3.fromRGB(92, 106, 102),
	Pale = Color3.fromRGB(216, 224, 216),
	PaleDim = Color3.fromRGB(150, 162, 156),
	Amber = Color3.fromRGB(236, 172, 62),
	AmberDim = Color3.fromRGB(126, 88, 32),
	Shadow = Color3.fromRGB(4, 6, 7),
}
DangerHud.Palette = table.freeze(PALETTE)

local GLASS_TRANSPARENCY = 0.12
local OVERLAY_NAME = "DangerHudFx"

-- ---------------------------------------------------------------- утилиты

local function find(parent: Instance?, name: string): Instance?
	if parent == nil then
		return nil
	end
	return parent:FindFirstChild(name)
end

local function asFrame(instance: Instance?): Frame?
	if instance ~= nil and instance:IsA("Frame") then
		return instance
	end
	return nil
end

local function asText(instance: Instance?): TextLabel?
	if instance ~= nil and instance:IsA("TextLabel") then
		return instance
	end
	return nil
end

local function asImage(instance: Instance?): ImageLabel?
	if instance ~= nil and instance:IsA("ImageLabel") then
		return instance
	end
	return nil
end

local function asButton(instance: Instance?): TextButton?
	if instance ~= nil and instance:IsA("TextButton") then
		return instance
	end
	return nil
end

-- Записывает исходное значение перед присваиванием, чтобы вернуть его при Clean().
local function makeSetter()
	local records: { { Instance: Instance, Property: string, Value: any } } = {}

	local function set(instance: Instance, property: string, value: any)
		local target = instance :: any
		local previous = target[property]
		target[property] = value
		table.insert(records, { Instance = instance, Property = property, Value = previous })
	end

	local function restore()
		for index = #records, 1, -1 do
			local record = records[index]
			local target = record.Instance :: any
			if target.Parent then
				target[record.Property] = record.Value
			end
		end
		table.clear(records)
	end

	return set, restore
end

-- Фабрика декоративных Frame: всё созданное уходит в scope и удаляется при Clean().
local function makePart(scope: any)
	local function part(
		parent: Instance,
		name: string,
		position: UDim2,
		size: UDim2,
		color: Color3,
		transparency: number
	): Frame
		local frame = Instance.new("Frame")
		frame.Name = name
		frame.BackgroundColor3 = color
		frame.BackgroundTransparency = transparency
		frame.BorderSizePixel = 0
		frame.AnchorPoint = Vector2.new(0, 0)
		frame.Position = position
		frame.Size = size
		frame.Active = false
		frame.Parent = parent
		scope:Add(frame)
		return frame
	end
	return part
end

-- Тонкие угловые скобы: толщина 1px (не раздувается на узком экране), длина — в долях.
local function addBrackets(part: any, parent: Instance, color: Color3, transparency: number)
	part(
		parent,
		"DangerBracketTLH",
		UDim2.new(0, 0, 0, 0),
		UDim2.new(0.16, 0, 0, 1),
		color,
		transparency
	)
	part(
		parent,
		"DangerBracketTLV",
		UDim2.new(0, 0, 0, 0),
		UDim2.new(0, 1, 0.42, 0),
		color,
		transparency
	)
	part(
		parent,
		"DangerBracketBRH",
		UDim2.new(0.84, 0, 1, -1),
		UDim2.new(0.16, 0, 0, 1),
		color,
		transparency
	)
	part(
		parent,
		"DangerBracketBRV",
		UDim2.new(1, -1, 0.58, 0),
		UDim2.new(0, 1, 0.42, 0),
		color,
		transparency
	)
end

-- Риски шкалы: 1px в ширину, высота — доля от высоты карточки.
local function addTicks(
	part: any,
	parent: Instance,
	top: number,
	height: number,
	count: number,
	color: Color3,
	transparency: number
)
	local step = 0.88 / math.max(count - 1, 1)
	for index = 1, count do
		local tall = if index % 2 == 1 then height else height * 0.55
		part(
			parent,
			"DangerTick",
			UDim2.fromScale(0.06 + (index - 1) * step, top),
			UDim2.new(0, 1, tall, 0),
			color,
			transparency
		)
	end
end

-- Матовое стекло: тёмная подложка, радиус 3px, тонкий травленый контур.
local function applyGlass(instance: Instance, set: any, scope: any)
	set(instance, "BackgroundColor3", PALETTE.Glass)
	set(instance, "BackgroundTransparency", GLASS_TRANSPARENCY)
	set(instance, "BorderSizePixel", 0)

	local corner = instance:FindFirstChildOfClass("UICorner")
	if corner ~= nil then
		set(corner, "CornerRadius", UDim.new(0, 3))
	else
		local newCorner = Instance.new("UICorner")
		newCorner.CornerRadius = UDim.new(0, 3)
		newCorner.Parent = instance
		scope:Add(newCorner)
	end

	local stroke = instance:FindFirstChildOfClass("UIStroke")
	if stroke ~= nil then
		set(stroke, "ApplyStrokeMode", Enum.ApplyStrokeMode.Border)
		set(stroke, "Color", PALETTE.Etch)
		set(stroke, "Thickness", 1)
		set(stroke, "Transparency", 0.35)
	else
		local newStroke = Instance.new("UIStroke")
		newStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		newStroke.Color = PALETTE.Etch
		newStroke.Thickness = 1
		newStroke.Transparency = 0.35
		newStroke.Parent = instance
		scope:Add(newStroke)
	end
end

-- Бледный крупный текст: цвет задаём только там, где он не динамический.
local function applyPaleText(
	label: TextLabel,
	set: any,
	font: Enum.Font,
	color: Color3?,
	maxSize: number?
)
	if color ~= nil then
		set(label, "TextColor3", color)
	end
	set(label, "Font", font)
	if maxSize ~= nil then
		local constraint = label:FindFirstChildOfClass("UITextSizeConstraint")
		if constraint ~= nil and constraint.MaxTextSize < maxSize then
			set(constraint, "MaxTextSize", maxSize)
		end
	end
end

-- Светлый контур вокруг динамического цвета: сам цвет не трогаем, но читаемость на
-- тёмном стекле сохраняется.
local function applyHalo(label: TextLabel, set: any, transparency: number)
	set(label, "TextStrokeColor3", PALETTE.Pale)
	set(label, "TextStrokeTransparency", transparency)
end

local function applyImageTint(image: ImageLabel, set: any, color: Color3)
	set(image, "ImageColor3", color)
end

-- ---------------------------------------------------------------- оверлей

local function buildOverlay(playerGui: PlayerGui, scope: any): ScreenGui
	local stale = playerGui:FindFirstChild(OVERLAY_NAME)
	if stale ~= nil then
		stale:Destroy()
	end

	local overlay = Instance.new("ScreenGui")
	overlay.Name = OVERLAY_NAME
	overlay.ResetOnSpawn = false
	overlay.IgnoreGuiInset = true
	overlay.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	overlay.DisplayOrder = 1
	overlay.Parent = playerGui
	scope:Add(overlay)
	return overlay
end

-- Тонкая периферическая тень: четыре узких градиента по краям, ввод не перекрывают.
local function buildVignette(overlay: ScreenGui, scope: any)
	local function edge(name: string, position: UDim2, size: UDim2, rotation: number)
		local frame = Instance.new("Frame")
		frame.Name = name
		frame.BackgroundColor3 = PALETTE.Shadow
		frame.BackgroundTransparency = 0
		frame.BorderSizePixel = 0
		frame.AnchorPoint = Vector2.new(0, 0)
		frame.Position = position
		frame.Size = size
		frame.Active = false
		frame.ZIndex = 1
		frame.Parent = overlay

		local gradient = Instance.new("UIGradient")
		gradient.Rotation = rotation
		gradient.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.52),
			NumberSequenceKeypoint.new(1, 1),
		})
		gradient.Parent = frame

		scope:Add(gradient)
		scope:Add(frame)
	end

	edge("ShadowLeft", UDim2.fromScale(0, 0), UDim2.fromScale(0.075, 1), 0)
	edge("ShadowRight", UDim2.fromScale(0.925, 0), UDim2.fromScale(0.075, 1), 180)
	edge("ShadowTop", UDim2.fromScale(0, 0), UDim2.fromScale(1, 0.085), 90)
	edge("ShadowBottom", UDim2.fromScale(0, 0.915), UDim2.fromScale(1, 0.085), 270)
end

-- Короткая помеха при входе: тонкие полосы, гаснут за ~0.5с, экран и ввод не закрывают.
function DangerHud.Interference(overlay: ScreenGui, scope: any)
	if GuiService.ReducedMotionEnabled then
		return
	end
	local rows = { 0.08, 0.21, 0.34, 0.47, 0.63, 0.78, 0.91 }
	for index, y in ipairs(rows) do
		local band = Instance.new("Frame")
		band.Name = "GlitchBand"
		band.BackgroundColor3 = if index % 3 == 0 then PALETTE.Amber else PALETTE.Pale
		band.BackgroundTransparency = 0.72
		band.BorderSizePixel = 0
		band.AnchorPoint = Vector2.new(0, 0)
		band.Position = UDim2.fromScale(0, y)
		band.Size = UDim2.new(1, 0, 0, if index % 2 == 0 then 2 else 1)
		band.Active = false
		band.ZIndex = 2
		band.Parent = overlay
		scope:Add(band)

		local tween = TweenService:Create(
			band,
			TweenInfo.new(
				0.5,
				Enum.EasingStyle.Quad,
				Enum.EasingDirection.Out,
				0,
				false,
				(index - 1) * 0.04
			),
			{ BackgroundTransparency = 1 }
		)
		scope:Add(tween)
		tween:Play()
	end

	local sweep = Instance.new("Frame")
	sweep.Name = "GlitchSweep"
	sweep.BackgroundColor3 = PALETTE.Amber
	sweep.BackgroundTransparency = 0.78
	sweep.BorderSizePixel = 0
	sweep.AnchorPoint = Vector2.new(0, 0)
	sweep.Position = UDim2.fromScale(-0.35, 0.12)
	sweep.Size = UDim2.new(0.35, 0, 0, 1)
	sweep.Active = false
	sweep.ZIndex = 2
	sweep.Parent = overlay
	scope:Add(sweep)

	local sweepTween = TweenService:Create(
		sweep,
		TweenInfo.new(0.45, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
		{
			Position = UDim2.fromScale(1.05, 0.12),
			BackgroundTransparency = 1,
		}
	)
	scope:Add(sweepTween)
	sweepTween:Play()
end

-- ---------------------------------------------------------------- HUD_Mobile

local function styleHudMobile(hud: Instance, set: any, part: any, scope: any)
	local tokensCard = asFrame(find(hud, "TokensCard"))
	if tokensCard ~= nil then
		applyGlass(tokensCard, set, scope)
		addBrackets(part, tokensCard, PALETTE.Etch, 0.3)
		addTicks(part, tokensCard, 0.86, 0.12, 5, PALETTE.AmberDim, 0.25)

		local icon = asImage(find(tokensCard, "TokenIcon"))
		if icon ~= nil then
			applyImageTint(icon, set, PALETTE.Amber)
		end

		local label = asText(find(tokensCard, "TokensLabel"))
		if label ~= nil then
			applyPaleText(label, set, Enum.Font.Code, PALETTE.Pale, 34)
		end
	end

	local zoneLabel = asText(find(hud, "ZoneLabel"))
	if zoneLabel ~= nil then
		applyGlass(zoneLabel, set, scope)
		applyPaleText(zoneLabel, set, Enum.Font.Code, PALETTE.Amber, 19)
		set(zoneLabel, "TextStrokeTransparency", 1)
		part(
			zoneLabel,
			"DangerAccent",
			UDim2.fromScale(0.06, 0.9),
			UDim2.new(0.34, 0, 0, 1),
			PALETTE.Amber,
			0.2
		)
		part(
			zoneLabel,
			"DangerAccentDot",
			UDim2.fromScale(0.9, 0.86),
			UDim2.fromOffset(3, 3),
			PALETTE.Amber,
			0.15
		)
	end

	local objectiveCard = asFrame(find(hud, "ObjectiveCard"))
	if objectiveCard ~= nil then
		applyGlass(objectiveCard, set, scope)
		addBrackets(part, objectiveCard, PALETTE.Etch, 0.3)

		local actLabel = asText(find(objectiveCard, "ActLabel"))
		if actLabel ~= nil then
			applyPaleText(actLabel, set, Enum.Font.Code, PALETTE.Amber, nil)
		end

		local objectiveLabel = asText(find(objectiveCard, "ObjectiveLabel"))
		if objectiveLabel ~= nil then
			applyPaleText(objectiveLabel, set, Enum.Font.GothamMedium, PALETTE.Pale, nil)
		end

		local thumbtack = find(objectiveCard, "Thumbtack")
		if thumbtack ~= nil then
			local pinImage = asImage(thumbtack)
			if pinImage ~= nil then
				applyImageTint(pinImage, set, PALETTE.Amber)
			end
			local pinText = asText(thumbtack)
			if pinText ~= nil then
				applyPaleText(pinText, set, Enum.Font.Code, PALETTE.Amber, nil)
			end
		end
	end
end

-- ---------------------------------------------------------------- ItemsHudUI

local function styleItemsHud(itemsGui: Instance, set: any, part: any, scope: any)
	local flashlight = asFrame(find(itemsGui, "FlashlightCard"))
	if flashlight ~= nil then
		applyGlass(flashlight, set, scope)
		addBrackets(part, flashlight, PALETTE.Etch, 0.3)
		addTicks(part, flashlight, 0.9, 0.1, 7, PALETTE.AmberDim, 0.25)

		-- Keep the zone above and reserve a full line of text on short screens.
		-- Move both rows below by the same amount, even when the radar is hidden.
		set(flashlight, "Size", UDim2.new(0.18, 0, 0.04, 12))

		local batteryLabel = asText(find(flashlight, "BatteryLabel"))
		if batteryLabel ~= nil then
			applyPaleText(batteryLabel, set, Enum.Font.Code, PALETTE.Pale, 18)
			-- Доля высоты поднята, чтобы «ФОНАРЬ 100%» укладывался в 11–12px.
			set(batteryLabel, "Position", UDim2.fromScale(0.06, 0.08))
			set(batteryLabel, "Size", UDim2.fromScale(0.88, 0.54))
			local sizeLimit = batteryLabel:FindFirstChildOfClass("UITextSizeConstraint")
			if sizeLimit ~= nil then
				set(sizeLimit, "MinTextSize", 11)
			end
		end

		local track = asFrame(find(flashlight, "BarTrack"))
		if track ~= nil then
			set(track, "BackgroundColor3", PALETTE.GlassRaised)
			set(track, "BorderSizePixel", 0)
			set(track, "Position", UDim2.fromScale(0.06, 0.66))
			set(track, "Size", UDim2.fromScale(0.88, 0.24))
		end
		-- BarFill.BackgroundColor3 не трогаем: цвет выставляет ItemController.
	end

	local radar = asFrame(find(itemsGui, "RadarCard"))
	if radar ~= nil then
		set(radar, "Position", UDim2.new(0.985, 0, 0.245, 12))
		applyGlass(radar, set, scope)
		addBrackets(part, radar, PALETTE.Etch, 0.3)

		local icon = asImage(find(radar, "Icon"))
		if icon ~= nil then
			applyImageTint(icon, set, PALETTE.Pale)
		end

		local status = asText(find(radar, "Status"))
		if status ~= nil then
			applyPaleText(status, set, Enum.Font.Code, PALETTE.PaleDim, 13)
		end

		local distance = asText(find(radar, "Distance"))
		if distance ~= nil then
			-- TextColor3 динамический (уровень тревоги) — только контур и размер.
			applyPaleText(distance, set, Enum.Font.Code, nil, 20)
			applyHalo(distance, set, 0.6)
		end
		-- SignalBar_* BackgroundColor3 не трогаем: цвет выставляет ItemController.
	end

	local statusCard = asFrame(find(itemsGui, "StatusCard"))
	if statusCard ~= nil then
		set(statusCard, "Position", UDim2.new(0.985, 0, 0.323, 12))
		-- BackgroundColor3 динамический (чай/холод/обморожение) — не трогаем.
		local corner = statusCard:FindFirstChildOfClass("UICorner")
		if corner ~= nil then
			set(corner, "CornerRadius", UDim.new(0, 3))
		end
		local stroke = statusCard:FindFirstChildOfClass("UIStroke")
		if stroke ~= nil then
			set(stroke, "Color", PALETTE.Etch)
			set(stroke, "Thickness", 1)
			set(stroke, "Transparency", 0.3)
		end
		local statusText = asText(find(statusCard, "StatusText"))
		if statusText ~= nil then
			applyPaleText(statusText, set, Enum.Font.Code, PALETTE.Pale, 17)
			applyHalo(statusText, set, 0.5)
		end
	end

	local toast = asText(find(itemsGui, "ItemToast"))
	if toast ~= nil then
		-- BackgroundColor3 динамический — не трогаем.
		local corner = toast:FindFirstChildOfClass("UICorner")
		if corner ~= nil then
			set(corner, "CornerRadius", UDim.new(0, 3))
		end
		local stroke = toast:FindFirstChildOfClass("UIStroke")
		if stroke ~= nil then
			set(stroke, "Color", PALETTE.Etch)
			set(stroke, "Thickness", 1)
			set(stroke, "Transparency", 0.3)
		end
		applyPaleText(toast, set, Enum.Font.Code, PALETTE.Pale, 19)
		applyHalo(toast, set, 0.5)
	end

	local hotbar = asFrame(find(itemsGui, "ItemsHotbar"))
	if hotbar ~= nil then
		for _, child in ipairs(hotbar:GetChildren()) do
			local button = asButton(child)
			if button == nil then
				continue
			end
			applyGlass(button, set, scope)
			local buttonStroke = button:FindFirstChildOfClass("UIStroke")
			if buttonStroke ~= nil then
				set(buttonStroke, "Thickness", 1.5)
				set(buttonStroke, "Transparency", 0.15)
			end

			local title = asText(find(button, "Title"))
			if title ~= nil then
				applyPaleText(title, set, Enum.Font.Code, PALETTE.Pale, 15)
			end

			local keyHint = asText(find(button, "KeyHint"))
			if keyHint ~= nil then
				set(keyHint, "BackgroundColor3", PALETTE.GlassRaised)
				applyPaleText(keyHint, set, Enum.Font.Code, PALETTE.PaleDim, 12)
			end

			local countBadge = asText(find(button, "CountBadge"))
			if countBadge ~= nil then
				applyPaleText(countBadge, set, Enum.Font.Code, PALETTE.Pale, 14)
				applyHalo(countBadge, set, 0.5)
			end
			-- Icon.ImageColor3 и CountBadge.BackgroundColor3 не трогаем: это цвет предмета.
		end
	end
end

-- ---------------------------------------------------------------- API

function DangerHud.Apply(playerGui: PlayerGui, scope: any)
	if playerGui == nil or scope == nil then
		return
	end

	local set, restore = makeSetter()
	local part = makePart(scope)
	scope:Add(restore)

	local overlay = buildOverlay(playerGui, scope)
	buildVignette(overlay, scope)

	local hud = find(playerGui, "HUD_Mobile")
	if hud ~= nil then
		styleHudMobile(hud, set, part, scope)
	end

	local itemsGui = find(playerGui, "ItemsHudUI")
	if itemsGui ~= nil then
		styleItemsHud(itemsGui, set, part, scope)
	end

	DangerHud.Interference(overlay, scope)
end

return DangerHud
