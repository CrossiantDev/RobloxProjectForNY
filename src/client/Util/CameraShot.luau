--!strict

local Workspace = game:GetService("Workspace")

local CameraShot = {}

-- Only borrow the player's normal view. Never snapshot a lift, CCTV or a
-- previous cinematic as the view to return to.
function CameraShot.Take(camera: Camera, fov: number?): (() -> ())?
	if camera ~= Workspace.CurrentCamera or camera.CameraType ~= Enum.CameraType.Custom then
		return nil
	end
	local frame, focus, oldFov = camera.CFrame, camera.Focus, camera.FieldOfView
	camera.CameraType = Enum.CameraType.Scriptable
	if fov then
		camera.FieldOfView = fov
	end
	return function()
		if camera.Parent and camera.CameraType == Enum.CameraType.Scriptable then
			camera.CFrame, camera.Focus = frame, focus
			if fov then
				camera.FieldOfView = oldFov
			end
			camera.CameraType = Enum.CameraType.Custom
		end
	end
end

return CameraShot
