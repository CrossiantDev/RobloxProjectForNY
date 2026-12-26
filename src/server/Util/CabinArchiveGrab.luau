--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local CombatGeometry = require(script.Parent.CombatGeometry)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)

export type GrabTimeline = {
	Name: string,
	Duration: number,
	GrabTime: number,
	ImpactTime: number,
	ReleaseTime: number,
	StartSpacing: number,
	ImpactForward: number,
	ImpactUp: number,
	ReleaseForward: number,
	ReleaseUp: number,
}

local CabinArchiveGrab = {}

-- Единые тайминги новых Kill в общем контроллере (1.8 с).
CabinArchiveGrab.Linekeeper = (
	{
		Name = "Linekeeper",
		Duration = 1.8,
		GrabTime = 0.32,
		ImpactTime = 0.82,
		ReleaseTime = 1.13,
		StartSpacing = 4.8,
		ImpactForward = 2.8,
		ImpactUp = -0.3,
		ReleaseForward = 3.5,
		ReleaseUp = 0.3,
	} :: any
) :: GrabTimeline

CabinArchiveGrab.Archivist = (
	{
		Name = "Archivist",
		Duration = 1.8,
		GrabTime = 0.62,
		ImpactTime = 1.21,
		ReleaseTime = 1.44,
		StartSpacing = 4.6,
		ImpactForward = 2.9,
		ImpactUp = -0.2,
		ReleaseForward = 3.0,
		ReleaseUp = -0.9,
	} :: any
) :: GrabTimeline

local function smoothAlpha(alpha: number): number
	local clamped = math.clamp(alpha, 0, 1)
	return clamped * clamped * (3 - 2 * clamped)
end

local function localHoldCF(monsterRoot: BasePart, forward: number, up: number): CFrame
	return monsterRoot.CFrame * CFrame.new(0, up, -forward) * CFrame.Angles(0, math.pi, 0)
end

-- Позиция корня жертвы: до GrabTime жертва стоит на месте, затем её подтягивает
-- к монстру к моменту удара и удерживает до ReleaseTime (бросок/отпускание).
function CabinArchiveGrab.ComputeVictimCF(
	timeline: GrabTimeline,
	monsterRoot: BasePart,
	startCf: CFrame,
	elapsed: number
): CFrame
	if elapsed <= timeline.GrabTime then
		return startCf
	end
	if elapsed < timeline.ImpactTime then
		local span = math.max(timeline.ImpactTime - timeline.GrabTime, 0.001)
		local alpha = smoothAlpha((elapsed - timeline.GrabTime) / span)
		local hold = localHoldCF(monsterRoot, timeline.ImpactForward, timeline.ImpactUp)
		return startCf:Lerp(hold, alpha)
	end
	local releaseSpan = math.max(timeline.ReleaseTime - timeline.ImpactTime, 0.001)
	local releaseAlpha = smoothAlpha((elapsed - timeline.ImpactTime) / releaseSpan)
	local impactCf = localHoldCF(monsterRoot, timeline.ImpactForward, timeline.ImpactUp)
	local releaseCf = localHoldCF(monsterRoot, timeline.ReleaseForward, timeline.ReleaseUp)
	return impactCf:Lerp(releaseCf, releaseAlpha)
end

function CabinArchiveGrab.ContactClear(
	monsterModel: Model,
	monsterRoot: BasePart,
	victimModel: Model,
	victimRoot: BasePart
): boolean
	local delta = victimRoot.Position - monsterRoot.Position
	if delta.Magnitude > GameConfig.MONSTER_ATTACK_RANGE then
		return false
	end
	return CombatGeometry.Clear(
		monsterRoot.Position,
		victimRoot.Position,
		monsterModel,
		victimModel
	)
end

function CabinArchiveGrab.BuildStartPayload(
	timeline: GrabTimeline,
	target: Player,
	monsterRoot: BasePart,
	monsterModel: Model
): { [string]: any }
	return {
		Kind = "FinisherStart",
		TargetUserId = target.UserId,
		MonsterRoot = monsterRoot,
		Monster = monsterModel,
		Duration = timeline.Duration,
		ImpactDelay = timeline.ImpactTime,
		ImpactTime = timeline.ImpactTime,
		GrabTime = timeline.GrabTime,
		ReleaseTime = timeline.ReleaseTime,
		StartedAt = Workspace:GetServerTimeNow(),
	}
end

function CabinArchiveGrab.BuildCancelPayload(target: Player): { [string]: any }
	return {
		Kind = "FinisherCancel",
		TargetUserId = target.UserId,
	}
end

function CabinArchiveGrab.ThrowVelocity(dir: Vector3): Vector3
	return dir * (GameConfig.MONSTER_KNOCKBACK_SPEED * 0.5)
		+ Vector3.new(0, GameConfig.MONSTER_KNOCKBACK_UP * 0.5, 0)
end

return CabinArchiveGrab
