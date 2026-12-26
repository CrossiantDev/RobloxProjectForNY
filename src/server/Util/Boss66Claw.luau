--!strict
-- The client animates Bone.Transform; the server reconstructs only the FL
-- wrist chain from the same KeyframeSequence. No client pose is trusted.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config.Boss66Config)
local cfg = Config.Attacks.ClawGrabThrow
local Claw = {}
type Key = { Time: number, CF: CFrame }
type Link = { Bind: CFrame, Keys: { Key } }

local function sample(keys: { Key }, t: number): CFrame
	if #keys == 0 then
		return CFrame.identity
	end
	local previous = keys[1]
	for i = 2, #keys do
		local nextKey = keys[i]
		if nextKey.Time >= t then
			local fraction =
				math.clamp((t - previous.Time) / math.max(nextKey.Time - previous.Time, 1e-5), 0, 1)
			return previous.CF:Lerp(nextKey.CF, fraction)
		end
		previous = nextKey
	end
	return previous.CF
end

function Claw.GetPath(rig: Instance?): ((number) -> Vector3)?
	local folder = ReplicatedStorage:FindFirstChild("DezhurnyBoss66Animations")
	local clip = folder and folder:FindFirstChild("ClawGrabThrow")
	local wrist = rig and rig:FindFirstChild("Arm_FL_07", true)
	if not clip or not clip:IsA("KeyframeSequence") or not wrist or not wrist:IsA("Bone") then
		return nil
	end
	local upper, lower = wrist:FindFirstChild("Upper_FL"), wrist:FindFirstChild("Lower_FL")
	if not upper or not upper:IsA("Bone") or not lower or not lower:IsA("Bone") then
		return nil
	end
	-- film.py: the sleeve is 0.85 studs beyond the midpoint of the jaw
	-- pivots. Opening/closing rotates the teeth around these fixed pivots.
	local mid = (upper.Position + lower.Position) * 0.5
	if mid.Magnitude < 0.001 then
		return nil
	end
	local grip = mid + mid.Unit * cfg.GripOffset
	local chain: { Link } = {}
	local tracks: { [string]: { Key } } = {}
	local bone: Instance? = wrist
	while bone and bone:IsA("Bone") do
		local keys: { Key } = {}
		tracks[bone.Name] = keys
		table.insert(chain, 1, { Bind = bone.CFrame, Keys = keys })
		bone = bone.Parent
	end
	if not bone or not bone:IsA("BasePart") then
		return nil
	end
	local base = bone.CFrame
	local frames = clip:GetKeyframes()
	table.sort(frames, function(a, b)
		return a.Time < b.Time
	end)
	local moving = false
	for _, frame in frames do
		for _, pose in frame:GetDescendants() do
			local keys = tracks[pose.Name]
			if keys and pose:IsA("Pose") and pose.Weight > 0 then
				table.insert(keys, { Time = frame.Time, CF = pose.CFrame })
				moving = moving or #keys > 1
			end
		end
	end
	if not moving then
		return nil
	end
	return function(t: number): Vector3
		local world = base
		for _, link in chain do
			world *= link.Bind * sample(link.Keys, t)
		end
		return world:PointToWorldSpace(grip)
	end
end

return table.freeze(Claw)
