--!strict

local BootController = require(script.Controllers.BootController)
local CombatFeedbackController = require(script.Controllers.CombatFeedbackController)
local HudController = require(script.Controllers.HudController)
local InputController = require(script.Controllers.InputController)
local LightingController = require(script.Controllers.LightingController)
local ShopController = require(script.Controllers.ShopController)

local controllers = {
	BootController,
	LightingController,
	InputController,
	HudController,
	ShopController,
	CombatFeedbackController,
}

for _, controller in ipairs(controllers) do
	controller.Init()
end

for _, controller in ipairs(controllers) do
	controller.Start()
end

print("[Station66 Client] Ready")
