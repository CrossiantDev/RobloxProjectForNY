--!strict

-- Opt-in Studio-only helper for running a non-blocking continuous 3+1 rehearsal
-- (Lobby -> Rollcall -> Warehouse -> Cabin -> Archive -> Reactor -> FakeFinale ->
-- Trap -> Boss P1-P3 -> TrueFinale -> Cards -> Salute) in Test -> Server & Clients
-- without holding an MCP call open. Never leave this file inside src/server/.
--
-- Usage in Studio:
-- 1. Copy temporarily into src/server/FullRehearsalHelper.server.luau.
-- 2. Launch Test -> Server & Clients with 4 players (1 Host + 3 friends).
-- 3. In Server Command Bar run:
--      workspace:SetAttribute("RunContinuousRehearsal", true)
-- 4. Observe live status in Workspace attribute "RehearsalProgress" (or Output).
-- 5. To stop early:
--      workspace:SetAttribute("StopContinuousRehearsal", true)
-- 6. Delete src/server/FullRehearsalHelper.server.luau after testing.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

if not RunService:IsStudio() then
	return
end

local Server = ServerScriptService:WaitForChild("Server")
local GameStateService = require(Server.Services.GameStateService)
local WarehouseMinigameService = require(Server.Services.WarehouseMinigameService)
local CabinMinigameService = require(Server.Services.CabinMinigameService)
local ArchiveMinigameService = require(Server.Services.ArchiveMinigameService)
local RadioTowerMinigameService = require(Server.Services.RadioTowerMinigameService)
local Boss66Service = require(Server.Services.Boss66Service)
local FinaleService = require(Server.Services.FinaleService)

local function setProgress(stage: string, detail: string?)
	local msg = if detail ~= nil and detail ~= "" then stage .. " | " .. detail else stage
	Workspace:SetAttribute("RehearsalProgress", msg)
	print("[FullRehearsal]", msg)
end

local function shouldStop(): boolean
	return Workspace:GetAttribute("StopContinuousRehearsal") == true
end

local function waitWhile(pred: () -> boolean, label: string, maxSec: number?): boolean
	local t0 = os.clock()
	local limit = maxSec or 600
	while pred() and not shouldStop() and os.clock() - t0 < limit do
		task.wait(1.0)
	end
	if shouldStop() then
		setProgress("STOPPED", label)
		return false
	end
	if os.clock() - t0 >= limit then
		setProgress("TIMEOUT", label)
		return false
	end
	return true
end

local function findFirstActivePlayer(): Player?
	for _, p in ipairs(Players:GetPlayers()) do
		if p:GetAttribute("IsSpectatorHost") ~= true then
			return p
		end
	end
	return nil
end

local function runContinuousSequence()
	Workspace:SetAttribute("StopContinuousRehearsal", false)
	setProgress(
		"WAIT_CREW",
		"Ожидание участников (цель: 3 активных + 1 наблюдатель)"
	)
	if not waitWhile(function()
		return findFirstActivePlayer() == nil
	end, "wait_crew", 120) then
		return
	end

	setProgress(
		"STAGE_1_WAREHOUSE",
		"Естественное прохождение Склада #66"
	)
	GameStateService.SetPhase("Act1")
	if
		not waitWhile(function()
			return Workspace:GetAttribute("CompletedStage_1") ~= true
				and not WarehouseMinigameService.IsActive()
		end, "wait_wh_start", 120)
	then
		return
	end
	if
		not waitWhile(function()
			return Workspace:GetAttribute("CompletedStage_1") ~= true
		end, "warehouse_running", 900)
	then
		return
	end

	setProgress(
		"STAGE_2_CABIN",
		"Ожидание победы в Доме #66 (полные 120 с)"
	)
	if
		not waitWhile(function()
			return Workspace:GetAttribute("CompletedStage_2") ~= true
				and not CabinMinigameService.IsActive()
		end, "wait_cabin_start", 180)
	then
		return
	end
	if
		not waitWhile(function()
			return Workspace:GetAttribute("CompletedStage_2") ~= true
		end, "cabin_running", 600)
	then
		return
	end

	setProgress("STAGE_3_ARCHIVE", "Ожидание победы в Архиве #66")
	if
		not waitWhile(function()
			return Workspace:GetAttribute("ArchiveCompleted") ~= true
				and not ArchiveMinigameService.IsActive()
		end, "wait_archive_start", 180)
	then
		return
	end
	if
		not waitWhile(function()
			return Workspace:GetAttribute("ArchiveCompleted") ~= true
		end, "archive_running", 600)
	then
		return
	end

	setProgress("STAGE_4_REACTOR", "Ожидание победы в Реакторе №66")
	if
		not waitWhile(function()
			return Workspace:GetAttribute("CompletedStage_3") ~= true
				and not RadioTowerMinigameService.IsActive()
		end, "wait_reactor_start", 180)
	then
		return
	end
	if
		not waitWhile(function()
			return Workspace:GetAttribute("CompletedStage_3") ~= true
		end, "reactor_running", 900)
	then
		return
	end

	setProgress(
		"FAKE_FINALE_TRAP",
		"Ожидание ложного финала и ловушки Босса №66"
	)
	if
		not waitWhile(function()
			return Workspace:GetAttribute("Boss66Phase") == 0
				and not Boss66Service.IsCompleted()
				and Workspace:GetAttribute("TrueFinaleActive") ~= true
		end, "wait_trap_boss", 300)
	then
		return
	end

	setProgress("BOSS_66", "Наблюдение за фазами 1–3 Босса №66")
	if
		not waitWhile(function()
			return Workspace:GetAttribute("TrueFinaleActive") ~= true
		end, "boss_running", 900)
	then
		return
	end

	setProgress(
		"TRUE_FINALE_CARDS",
		"Ожидание открытия 3 открыток и салюта"
	)
	if
		not waitWhile(function()
			local st = FinaleService.GetAdminState()
			return not st.SaluteTriggered
		end, "finale_cards", 600)
	then
		return
	end

	setProgress(
		"DONE",
		"Полная непрерывная репетиция 3+1 завершена"
	)
end

setProgress("IDLE", "Ожидает workspace:SetAttribute('RunContinuousRehearsal', true)")
local running = false
Workspace:GetAttributeChangedSignal("RunContinuousRehearsal"):Connect(function()
	if not running and Workspace:GetAttribute("RunContinuousRehearsal") == true then
		running = true
		task.spawn(function()
			local ok, err = xpcall(runContinuousSequence, debug.traceback)
			if not ok then
				setProgress("ERROR", tostring(err))
			end
			running = false
			Workspace:SetAttribute("RunContinuousRehearsal", false)
		end)
	end
end)
