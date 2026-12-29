--!strict

local ArchiveMinigameController = require(script.Controllers.ArchiveMinigameController)
local AudioController = require(script.Controllers.AudioController)
local BootController = require(script.Controllers.BootController)
local Boss66Controller = require(script.Controllers.Boss66Controller)
local CabinMinigameController = require(script.Controllers.CabinMinigameController)
local CombatFeedbackController = require(script.Controllers.CombatFeedbackController)
local DialogueController = require(script.Controllers.DialogueController)
local ElevatorController = require(script.Controllers.ElevatorController)
local FuseBoxController = require(script.Controllers.FuseBoxController)
local FinaleController = require(script.Controllers.FinaleController)
local HudController = require(script.Controllers.HudController)
local InputController = require(script.Controllers.InputController)
local ItemController = require(script.Controllers.ItemController)
local LightingController = require(script.Controllers.LightingController)
local MonsterAnimatorController = require(script.Controllers.MonsterAnimatorController)
local PlayerAnimController = require(script.Controllers.PlayerAnimController)
local PultController = require(script.Controllers.PultController)
local RadioTowerMinigameController = require(script.Controllers.RadioTowerMinigameController)
local RecoveryController = require(script.Controllers.RecoveryController)
local ShopController = require(script.Controllers.ShopController)
local WarehouseMinigameController = require(script.Controllers.WarehouseMinigameController)

local controllers = {
	AudioController,
	ElevatorController,
	BootController,
	LightingController,
	InputController,
	HudController,
	DialogueController,
	ItemController,
	ShopController,
	CombatFeedbackController,
	RecoveryController,
	PultController,
	PlayerAnimController,
	MonsterAnimatorController,
	WarehouseMinigameController,
	CabinMinigameController,
	ArchiveMinigameController,
	RadioTowerMinigameController,
	FuseBoxController,
	Boss66Controller,
	FinaleController,
}

for _, controller in ipairs(controllers) do
	controller.Init()
end

for _, controller in ipairs(controllers) do
	controller.Start()
end

print("[Station66 Client] Ready")
