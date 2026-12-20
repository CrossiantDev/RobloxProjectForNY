--!strict

local settings = require(script.Parent.Parent.Config.MinigameConfig).Warehouse
local ClampTiming = {}

-- Координата центра бегунка. После разворота сохраняем весь остаток
-- пройденного пути, чтобы FPS не менял момент попадания.
function ClampTiming.Center(elapsed: number): number
	local length = 1 - settings.ClampCursorWidth
	local travelled = (math.max(elapsed, 0) * settings.ClampSpeed) % (2 * length)
	return settings.ClampCursorWidth / 2 + length - math.abs(length - travelled)
end

return ClampTiming
