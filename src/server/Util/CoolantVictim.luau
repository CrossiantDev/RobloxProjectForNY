--!strict
-- Sparse R15 reaction. All displacement belongs to the server's swept grip.
local Config = require(game:GetService("ReplicatedStorage").Shared.Config.Reactor66Config)
local t = Config.Motion.Eel

local function pose(parent: Instance, name: string, x: number, z: number): Pose
	local p = Instance.new("Pose")
	p.Name = name
	p.CFrame = CFrame.Angles(math.rad(x), 0, math.rad(z))
	p.Parent = parent
	return p
end

return function(folder: Instance)
	if folder:FindFirstChild("VictimKill") then
		return
	end
	local clip = Instance.new("KeyframeSequence")
	clip.Name = "VictimKill"
	clip.Loop = false
	clip.Priority = Enum.AnimationPriority.Action4
	-- time, spine curl, reach, elbow, leg scissor, knee, twist
	for _, k in
		{
			{ 0, 0, 0, 0, 0, 0, 0 },
			{ t.Grab, 8, 26, 15, 12, 12, 6 },
			{ 0.21, 22, 102, 44, -23, 33, -12 },
			{ t.Kill, -16, 148, 65, 42, 51, 15 },
			{ 0.48, -23, 120, 32, -36, 42, -14 },
			{ 0.61, -8, 144, 28, 26, 35, 10 },
			{ 0.78, -21, 157, 18, -12, 19, -6 },
			{ t.Release, -13, 128, 31, 8, 16, 7 },
			{ 1.22, 18, 61, 27, -16, 30, -15 },
			{ t.Length, 0, 0, 0, 0, 0, 0 },
		}
	do
		local frame = Instance.new("Keyframe")
		frame.Time = k[1]
		local root = pose(frame, "HumanoidRootPart", 0, 0)
		local hips = pose(root, "LowerTorso", 0, -k[7] / 2)
		local chest = pose(hips, "UpperTorso", k[2], k[7])
		pose(chest, "Head", -k[2] * 0.7, -k[7])
		for side, sign in { Left = -1, Right = 1 } do
			local arm = pose(chest, side .. "UpperArm", k[3] + sign * k[7], sign * k[3] * 0.22)
			pose(arm, side .. "LowerArm", k[4], 0)
			local thigh = pose(hips, side .. "UpperLeg", sign * k[5], sign * k[6] / 4)
			pose(thigh, side .. "LowerLeg", -k[6], 0)
		end
		clip:AddKeyframe(frame)
	end
	clip.Parent = folder
end
