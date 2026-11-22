--!strict

local BootController = require(script.Controllers.BootController)

local controllers = {
	BootController,
}

for _, controller in ipairs(controllers) do
	controller.Init()
end

for _, controller in ipairs(controllers) do
	controller.Start()
end

print("[Station66 Client] Ready")
