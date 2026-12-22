--!strict
-- Пиксельный спрайт IMAGE_FRIEND (16x16), отрисованный нативными Frame-ами,
-- чтобы рожица гарантированно была видна даже при сбое загрузки CDN/PNG.

local ImageFriendArt = {}

local YELLOW = Color3.fromRGB(255, 240, 40)
local PINK = Color3.fromRGB(255, 168, 204)
local WHITE = Color3.fromRGB(248, 248, 248)
local BLACK = Color3.fromRGB(0, 0, 0)

-- Прямоугольники в сетке 16x16: { x, y, w, h, color }
local PIXELS: { { any } } = {
	-- Жёлтый левый глаз (4x4 с чёрным зрачком 1x1)
	{ 3, 2, 4, 4, YELLOW },
	{ 4, 3, 2, 2, BLACK },
	{ 3, 2, 1, 1, BLACK },
	{ 6, 2, 1, 1, BLACK },
	{ 3, 5, 1, 1, BLACK },
	{ 6, 5, 1, 1, BLACK },
	-- Розовый правый глаз (4x4 с чёрным зрачком 1x1)
	{ 9, 2, 4, 4, PINK },
	{ 10, 3, 2, 2, BLACK },
	{ 9, 2, 1, 1, BLACK },
	{ 12, 2, 1, 1, BLACK },
	{ 9, 5, 1, 1, BLACK },
	{ 12, 5, 1, 1, BLACK },
	-- Широкая белая пиксельная улыбка с чёрными прорезями между зубами
	{ 2, 7, 1, 3, WHITE },
	{ 3, 8, 1, 3, WHITE },
	{ 4, 9, 2, 3, WHITE },
	{ 6, 9, 4, 4, WHITE },
	{ 10, 9, 2, 3, WHITE },
	{ 12, 8, 1, 3, WHITE },
	{ 13, 7, 1, 3, WHITE },
	-- Прорези между зубами (чёрные вертикальные полоски)
	{ 4, 10, 1, 2, BLACK },
	{ 8, 9, 1, 4, BLACK },
	{ 11, 10, 1, 2, BLACK },
}

function ImageFriendArt.Build(
	parent: Instance,
	zIndexBase: number?,
	withBackground: boolean?
): Frame
	local z = zIndexBase or 1
	local root = Instance.new("Frame")
	root.Name = "ImageFriendPixelArt"
	root.AnchorPoint = Vector2.new(0.5, 0.5)
	root.Position = UDim2.fromScale(0.5, 0.5)
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundColor3 = BLACK
	root.BackgroundTransparency = if withBackground == false then 1 else 0
	root.BorderSizePixel = 0
	root.ZIndex = z
	root.Parent = parent

	local ratio = Instance.new("UIAspectRatioConstraint")
	ratio.AspectRatio = 1
	ratio.Parent = root

	for idx, rect in ipairs(PIXELS) do
		local px = Instance.new("Frame")
		px.Name = "Px_" .. idx
		px.Position = UDim2.fromScale((rect[1] :: number) / 16, (rect[2] :: number) / 16)
		px.Size = UDim2.fromScale((rect[3] :: number) / 16, (rect[4] :: number) / 16)
		px.BackgroundColor3 = rect[5] :: Color3
		px.BorderSizePixel = 0
		px.ZIndex = z + 1
		px.Parent = root
	end

	return root
end

return ImageFriendArt
