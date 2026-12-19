--!strict

-- Игровое препятствие — твёрдая геометрия. Метки, зоны, частицы и
-- неконтактные детали декора не должны скрывать стену за собой.
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local CombatGeometry = {}

function CombatGeometry.SolidParams(
	source: Instance?,
	target: Instance?,
	ignorePlayers: boolean?
): RaycastParams
	local ignore: { Instance } = {}
	if source then
		table.insert(ignore, source)
	end
	if target then
		table.insert(ignore, target)
	end
	if ignorePlayers then
		for _, player in Players:GetPlayers() do
			if player.Character then
				table.insert(ignore, player.Character)
			end
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	params.IgnoreWater = true
	params.RespectCanCollide = true
	return params
end

function CombatGeometry.Clear(
	from: Vector3,
	to: Vector3,
	source: Instance?,
	target: Instance?
): boolean
	local delta = to - from
	return delta.Magnitude < 0.01
		or Workspace:Raycast(from, delta, CombatGeometry.SolidParams(source, target, true))
			== nil
end

-- При захвате не выталкиваем жертву сквозь стеллаж, дверь или за край площадки.
-- Если нет места для постановки анимации, разворачиваем персонажа на месте.
function CombatGeometry.FinisherPosition(
	root: BasePart,
	victim: BasePart,
	dir: Vector3,
	spacing: number
): Vector3
	local start = victim.Position
	local goal = Vector3.new(root.Position.X, start.Y, root.Position.Z) + dir * spacing
	local delta = goal - start
	local params = CombatGeometry.SolidParams(root.Parent, victim.Parent)
	if
		delta.Magnitude < 0.01
		or Workspace:Blockcast(CFrame.new(start), Vector3.new(1.9, 3.5, 1.9), delta, params)
		or not Workspace:Raycast(goal, Vector3.new(0, -5, 0), params)
	then
		return start
	end
	return goal
end

return CombatGeometry
