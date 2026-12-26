--!strict
-- One owner for both kinematic intervals. Abort must release synchronously:
-- Trove may cancel the task which would otherwise restore the character.
local Players = game:GetService("Players")
local Carry = {}
export type Hold = {
	Player: Player,
	Character: Model,
	Root: BasePart,
	Humanoid: Humanoid,
	Start: CFrame,
	Anchored: boolean,
	PlatformStand: boolean,
	AutoRotate: boolean,
}
local held: { [Player]: Hold } = {}

function Carry.Has(player: Player): boolean
	return held[player] ~= nil
end

function Carry.Begin(player: Player): Hold?
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if
		held[player]
		or not char
		or not root
		or not root:IsA("BasePart")
		or not hum
		or hum.Health <= 0
	then
		return nil
	end
	local hold: Hold = {
		Player = player,
		Character = char,
		Root = root,
		Humanoid = hum,
		Start = root.CFrame,
		Anchored = root.Anchored,
		PlatformStand = hum.PlatformStand,
		AutoRotate = hum.AutoRotate,
	}
	held[player] = hold
	root.Anchored = true
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	hum.AutoRotate = false
	hum.PlatformStand = true
	return hold
end

function Carry.Valid(hold: Hold): boolean
	return held[hold.Player] == hold
		and hold.Player.Parent == Players
		and hold.Player.Character == hold.Character
		and hold.Character.Parent ~= nil
		and hold.Root.Parent == hold.Character
		and hold.Humanoid.Parent == hold.Character
		and hold.Humanoid.Health > 0
end

function Carry.Release(hold: Hold, restorePosition: boolean)
	if held[hold.Player] ~= hold then
		return
	end
	held[hold.Player] = nil
	local root = hold.Root
	if root.Parent == hold.Character then
		if restorePosition then
			root.CFrame = hold.Start
		end
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
		root.Anchored = hold.Anchored
	end
	if hold.Humanoid.Parent == hold.Character then
		hold.Humanoid.PlatformStand = hold.PlatformStand
		hold.Humanoid.AutoRotate = hold.AutoRotate
	end
end

function Carry.Cancel(player: Player?)
	local targets: { Hold } = {}
	for owner, hold in held do
		if player == nil or owner == player then
			table.insert(targets, hold)
		end
	end
	for _, hold in targets do
		Carry.Release(hold, true)
	end
end

return table.freeze(Carry)
