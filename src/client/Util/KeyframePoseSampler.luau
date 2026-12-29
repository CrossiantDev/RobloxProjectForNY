--!strict

-- Samples a KeyframeSequence directly onto R15 joints. RegisterAnimationClip /
-- RegisterKeyframeSequence are Studio-only, so the same clip data must play
-- directly via Motor6D.Transform in published Roblox without temporary IDs.

local TweenService = game:GetService("TweenService")

local KeyframePoseSampler = {}

export type BoneKey = {
	Time: number,
	CF: CFrame,
	EasingStyle: Enum.EasingStyle?,
	EasingDirection: Enum.EasingDirection?,
}

export type Track = { BoneKey }

export type Clip = {
	Length: number,
	Loop: boolean,
	Tracks: { [string]: Track },
}

export type Joint = Motor6D | AnimationConstraint

local R15_JOINT_PARTS: { [string]: string } = {
	Root = "LowerTorso",
	RootJoint = "LowerTorso",
	Waist = "UpperTorso",
	Neck = "Head",
	LeftShoulder = "LeftUpperArm",
	RightShoulder = "RightUpperArm",
	LeftElbow = "LeftLowerArm",
	RightElbow = "RightLowerArm",
	LeftWrist = "LeftHand",
	RightWrist = "RightHand",
	LeftHip = "LeftUpperLeg",
	RightHip = "RightUpperLeg",
	LeftKnee = "LeftLowerLeg",
	RightKnee = "RightLowerLeg",
	LeftAnkle = "LeftFoot",
	RightAnkle = "RightFoot",
}

local function toEasingStyle(poseStyle: Enum.PoseEasingStyle): Enum.EasingStyle?
	if poseStyle == Enum.PoseEasingStyle.Linear then
		return Enum.EasingStyle.Linear
	elseif poseStyle == Enum.PoseEasingStyle.Constant then
		return nil -- handled explicitly as step
	elseif poseStyle == Enum.PoseEasingStyle.Elastic then
		return Enum.EasingStyle.Elastic
	elseif poseStyle == Enum.PoseEasingStyle.Cubic then
		return Enum.EasingStyle.Cubic
	elseif poseStyle == Enum.PoseEasingStyle.Bounce then
		return Enum.EasingStyle.Bounce
	elseif poseStyle == Enum.PoseEasingStyle.CubicV2 then
		return Enum.EasingStyle.Cubic
	end
	return Enum.EasingStyle.Linear
end

local function toEasingDirection(poseDir: Enum.PoseEasingDirection): Enum.EasingDirection
	if poseDir == Enum.PoseEasingDirection.Out then
		return Enum.EasingDirection.Out
	elseif poseDir == Enum.PoseEasingDirection.InOut then
		return Enum.EasingDirection.InOut
	end
	return Enum.EasingDirection.In
end

function KeyframePoseSampler.parse(kfs: KeyframeSequence): Clip
	local frames = kfs:GetKeyframes()
	table.sort(frames, function(a: Keyframe, b: Keyframe): boolean
		return a.Time < b.Time
	end)

	local length = 0
	local tracks: { [string]: Track } = {}
	for _, kf in ipairs(frames) do
		if kf.Time > length then
			length = kf.Time
		end
		for _, desc in ipairs(kf:GetDescendants()) do
			if desc:IsA("Pose") and desc.Weight > 0 and desc.Name ~= "HumanoidRootPart" then
				local track = tracks[desc.Name]
				if track == nil then
					track = {}
					tracks[desc.Name] = track
				end
				local style: Enum.EasingStyle? = toEasingStyle(desc.EasingStyle)
				local dir: Enum.EasingDirection? = if style ~= nil
					then toEasingDirection(desc.EasingDirection)
					else nil
				table.insert(track, {
					Time = kf.Time,
					CF = desc.CFrame,
					EasingStyle = style,
					EasingDirection = dir,
				})
			end
		end
	end

	return {
		Length = math.max(length, 0.04),
		Loop = kfs.Loop,
		Tracks = tracks,
	}
end

function KeyframePoseSampler.closeCycle(clip: Clip)
	for _, keys in clip.Tracks do
		local n = #keys
		if n < 5 then
			continue
		end
		local first, last = keys[1], keys[n]
		local _, angle = first.CF:ToObjectSpace(last.CF):ToAxisAngle()
		local edge = (first.CF.Position - last.CF.Position).Magnitude
		local _, before = keys[n - 1].CF:ToObjectSpace(last.CF):ToAxisAngle()
		local _, after = first.CF:ToObjectSpace(keys[2].CF):ToAxisAngle()
		if math.max(angle, before, after) < math.rad(3) and edge < 0.005 then
			last.CF = first.CF
			continue
		end
		local lo, hi = n - 1, 2
		while lo > 2 and keys[lo].Time > clip.Length - 0.12 do
			lo -= 1
		end
		while hi < lo and keys[hi].Time < 0.12 do
			hi += 1
		end
		local a, b = keys[lo], keys[hi]
		local span = math.max(clip.Length - a.Time + b.Time, 0.001)
		for i, key in keys do
			if i > lo or i < hi then
				local t = if i > lo then key.Time else key.Time + clip.Length
				key.CF = a.CF:Lerp(b.CF, math.clamp((t - a.Time) / span, 0, 1))
			end
		end
	end
end

function KeyframePoseSampler.sample(keys: Track, timePos: number): CFrame
	local n = #keys
	if n == 0 then
		return CFrame.identity
	elseif n == 1 or timePos <= keys[1].Time then
		return keys[1].CF
	elseif timePos >= keys[n].Time then
		return keys[n].CF
	end

	local lo = 1
	local hi = n
	while hi - lo > 1 do
		local mid = math.floor((lo + hi) * 0.5)
		if keys[mid].Time <= timePos then
			lo = mid
		else
			hi = mid
		end
	end

	local a = keys[lo]
	local b = keys[hi]
	local span = b.Time - a.Time
	if span <= 0.0001 then
		return b.CF
	end
	if a.EasingStyle == nil and b.EasingStyle == nil then
		-- Constant step hold
		return a.CF
	end
	local rawAlpha = math.clamp((timePos - a.Time) / span, 0, 1)
	local style = a.EasingStyle
	if style == nil then
		return a.CF
	elseif style == Enum.EasingStyle.Linear then
		return a.CF:Lerp(b.CF, rawAlpha)
	end
	local dir = a.EasingDirection or Enum.EasingDirection.In
	local shaped = TweenService:GetValue(rawAlpha, style, dir)
	return a.CF:Lerp(b.CF, shaped)
end

function KeyframePoseSampler.collectR15Joints(
	char: Model,
	tracks: { [string]: Track }?
): { [string]: Joint }
	local joints: { [string]: Joint } = {}
	for _, desc in ipairs(char:GetDescendants()) do
		if desc:IsA("Motor6D") or desc:IsA("AnimationConstraint") then
			local partName = R15_JOINT_PARTS[desc.Name]
			if partName == nil and desc:IsA("Motor6D") and desc.Part1 ~= nil then
				partName = desc.Part1.Name
			end
			if partName ~= nil and (tracks == nil or tracks[partName] ~= nil) then
				joints[partName] = desc :: Joint
			end
		end
	end
	return joints
end

function KeyframePoseSampler.apply(joints: { [string]: Joint }, clip: Clip, timePos: number)
	for partName, joint in joints do
		local track = clip.Tracks[partName]
		if track ~= nil and joint.Parent ~= nil then
			joint.Transform = KeyframePoseSampler.sample(track, timePos)
		end
	end
end

function KeyframePoseSampler.applyBlended(
	joints: { [string]: Joint },
	clip: Clip,
	timePos: number,
	weight: number
)
	if weight <= 0.001 then
		return
	end
	local w = math.clamp(weight, 0, 1)
	for partName, joint in joints do
		local track = clip.Tracks[partName]
		if track ~= nil and joint.Parent ~= nil then
			local target = KeyframePoseSampler.sample(track, timePos)
			if w >= 0.999 then
				joint.Transform = target
			else
				joint.Transform = joint.Transform:Lerp(target, w)
			end
		end
	end
end

function KeyframePoseSampler.reset(joints: { [string]: Joint })
	for _, joint in joints do
		if joint.Parent ~= nil then
			joint.Transform = CFrame.identity
		end
	end
end

return KeyframePoseSampler
