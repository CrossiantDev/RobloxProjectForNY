--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

export type ClipSpec = {
	Name: string,
	Loop: boolean,
	Priority: Enum.AnimationPriority,
	PublishedId: string?,
}

export type AnimHandle = {
	SetLocomotion: (self: AnimHandle, clipName: string?, speed: number?) -> (),
	GetLocomotion: (self: AnimHandle) -> string?,
	PlayAction: (self: AnimHandle, clipName: string, speed: number?) -> boolean,
	StopAction: (self: AnimHandle, clipName: string) -> (),
}

local MonsterAnimHelper = {}

function MonsterAnimHelper.Create(
	model: Model,
	humanoid: Humanoid,
	animFolderName: string,
	specs: { ClipSpec }
): AnimHandle
	local animFolder = ReplicatedStorage:FindFirstChild(animFolderName)
	local publishedTracks: { [string]: AnimationTrack } = {}
	local kfsClips: { [string]: { Loop: boolean } } = {}
	local hasPublished = false
	local hasKfs = false

	local animator = humanoid:FindFirstChildOfClass("Animator")

	for _, spec in ipairs(specs) do
		local pubId = if spec.PublishedId ~= nil then spec.PublishedId else ""
		local entry: Instance? = if animFolder ~= nil
			then animFolder:FindFirstChild(spec.Name)
			else nil

		if pubId == "" and entry ~= nil and entry:IsA("Animation") and entry.AnimationId ~= "" then
			pubId = entry.AnimationId
		end

		if pubId ~= "" then
			if animator == nil then
				animator = Instance.new("Animator")
				animator.Parent = humanoid
			end
			local anim = Instance.new("Animation")
			anim.Name = "RigAnim_" .. spec.Name
			anim.AnimationId = pubId
			local okLoad, track = pcall(function()
				return (animator :: Animator):LoadAnimation(anim)
			end)
			anim:Destroy()
			if okLoad and track ~= nil then
				track.Looped = spec.Loop
				track.Priority = spec.Priority
				publishedTracks[spec.Name] = track
				hasPublished = true
			end
		elseif entry ~= nil and entry:IsA("KeyframeSequence") then
			kfsClips[spec.Name] = { Loop = spec.Loop }
			hasKfs = true
		end
	end

	if hasKfs and animFolderName == "Linekeeper66Animations" then
		-- Idle is derived from the authored window poses when the client parses the folder.
		kfsClips.Idle = { Loop = true }
	end

	-- Если модель использует локальные KeyframeSequence (без опубликованных AnimationId),
	-- убираем серверный Animator, чтобы клиентский MonsterAnimatorController без помех
	-- управлял Bone.Transform и в лайв-игре.
	if hasKfs and not hasPublished then
		if animator ~= nil then
			animator:Destroy()
		end
		model:SetAttribute("KfsAnimFolder", animFolderName)
		model:SetAttribute("KfsLocoClip", "")
		model:SetAttribute("KfsLocoSpeed", 1)
		model:SetAttribute("KfsActionClip", "")
		model:SetAttribute("KfsActionSeq", 0)
		model:SetAttribute("KfsActionLoop", false)
		model:SetAttribute("KfsActionSpeed", 1)
	end

	local activeLoco: string? = nil
	local activeLocoSpeed = 1
	local activeAction: string? = nil
	local actionSeq = 0

	local handle: AnimHandle = {} :: any

	function handle:GetLocomotion(): string?
		return activeLoco
	end

	function handle:SetLocomotion(clipName: string?, speed: number?)
		local targetSpeed = if speed ~= nil then speed else 1
		if activeLoco == clipName then
			if clipName ~= nil then
				local track = publishedTracks[clipName]
				if track ~= nil and math.abs(activeLocoSpeed - targetSpeed) > 0.02 then
					track:AdjustSpeed(targetSpeed)
				elseif
					kfsClips[clipName] ~= nil and math.abs(activeLocoSpeed - targetSpeed) > 0.02
				then
					model:SetAttribute("KfsLocoSpeed", targetSpeed)
				end
				activeLocoSpeed = targetSpeed
			end
			return
		end

		if activeLoco ~= nil and publishedTracks[activeLoco] ~= nil then
			publishedTracks[activeLoco]:Stop(0.18)
		end

		activeLoco = clipName
		activeLocoSpeed = targetSpeed

		if clipName ~= nil then
			local track = publishedTracks[clipName]
			if track ~= nil then
				track:Play(0.18)
				track:AdjustSpeed(targetSpeed)
			elseif kfsClips[clipName] ~= nil then
				model:SetAttribute("KfsLocoSpeed", targetSpeed)
				model:SetAttribute("KfsLocoClip", clipName)
			elseif hasKfs then
				model:SetAttribute("KfsLocoClip", "")
			end
		elseif hasKfs then
			model:SetAttribute("KfsLocoClip", "")
		end
	end

	function handle:PlayAction(clipName: string, speed: number?): boolean
		local targetSpeed = if speed ~= nil then speed else 1
		local track = publishedTracks[clipName]
		if track ~= nil then
			track:Play(0.1)
			track:AdjustSpeed(targetSpeed)
			activeAction = clipName
			return true
		end

		local kfsInfo = kfsClips[clipName]
		if kfsInfo ~= nil then
			actionSeq += 1
			activeAction = clipName
			model:SetAttribute("KfsActionStartedAt", workspace:GetServerTimeNow())
			model:SetAttribute("KfsPauseBase", workspace:GetAttribute("RoundPausedSeconds") or 0)
			model:SetAttribute("KfsActionLoop", kfsInfo.Loop)
			model:SetAttribute("KfsActionSpeed", targetSpeed)
			model:SetAttribute("KfsActionClip", clipName)
			model:SetAttribute("KfsActionSeq", actionSeq)
			return true
		end

		return false
	end

	function handle:StopAction(clipName: string)
		local track = publishedTracks[clipName]
		if track ~= nil and track.IsPlaying then
			track:Stop(0.15)
		end
		if activeAction == clipName then
			activeAction = nil
			if hasKfs and model:GetAttribute("KfsActionClip") == clipName then
				model:SetAttribute("KfsActionClip", "")
			end
		end
	end

	return handle
end

return MonsterAnimHelper
