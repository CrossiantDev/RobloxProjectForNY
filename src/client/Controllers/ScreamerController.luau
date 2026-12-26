--!strict

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local AudioController = require(script.Parent.AudioController)

local ScreamerController = {}

export type Mode = "Off" | "Soft" | "Full"

function ScreamerController.Mode(): Mode
	local mode = Workspace:GetAttribute("ScreamerMode")
	if mode == "Off" then
		return "Off"
	end
	if mode == "Soft" or GuiService.ReducedMotionEnabled then
		return "Soft"
	end
	-- The current console calls Full "Normal".
	return "Full"
end

function ScreamerController.Volume(): number
	local mode = ScreamerController.Mode()
	return if mode == "Off" then 0 elseif mode == "Soft" then 0.35 else 1
end

-- Keep the victim's local sound separate from the shared audio templates.
-- FinisherCancel can then stop just this scream, including during a pause.
function ScreamerController.PlayScream(scope: any)
	local char = Players.LocalPlayer.Character
	local head = char and char:FindFirstChild("Head")
	local volume = ScreamerController.Volume()
	if not head or not head:IsA("BasePart") or volume == 0 then
		return
	end
	AudioController.PlaySfx("JumpscareScream", { Parent = head, VolumeScale = volume })
	local sound = head:FindFirstChild("JumpscareScream")
	if sound and sound:IsA("Sound") then
		scope:Add(sound)
		scope:Connect(Workspace:GetAttributeChangedSignal("Paused"), function()
			if not sound.Parent then
				return
			end
			if Workspace:GetAttribute("Paused") then
				sound:Pause()
			elseif sound.IsPaused then
				sound:Resume()
			end
		end)
	end
end

return ScreamerController
