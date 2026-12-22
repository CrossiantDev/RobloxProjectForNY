-- Studio Play, Client command bar. Run with the camera stationary in the archive.
-- Hide only the local copy of the decor for the baseline; always restore it.
local run = game:GetService("RunService")
assert(run:IsStudio() and run:IsRunning() and run:IsClient(), "Studio Play client only")
local stats = game:GetService("Stats")
local room = workspace.Map.Wing3_Archive
local decor = room.Station66_Archive
assert(decor:GetAttribute("StationDecor") == true, "Unexpected archive group")
local counts = {}
local starts = { workspace.Interactables.Start_Archive, workspace.Interactables.Start_RadioTower }
for _, start in starts do
	assert(start:FindFirstChildWhichIsA("ProximityPrompt", true), start.Name .. " missing prompt")
end
for _, item in decor:GetDescendants() do
	if item:IsA("BasePart") then
		assert(
			item.Anchored
				and not (item.CanCollide or item.CanTouch or item.CanQuery or item.CastShadow),
			item:GetFullName()
		)
		counts[item.Name] = (counts[item.Name] or 0) + 1
		for _, start in starts do
			local offset = item.CFrame:PointToObjectSpace(start.Position):Abs() - item.Size / 2
			assert(offset:Max(Vector3.zero).Magnitude > 1, item.Name .. " obscures " .. start.Name)
		end
	end
end
assert(counts.CabinetCrown == 4 and counts.RecordsCounter == 1, "Incomplete archive")
assert(counts.CaseSpine == 36 and counts.CaseLabel == 36, "Incomplete archive files")
assert(counts.InstrumentHousing == 2 and counts.ChannelLamp == 6, "Incomplete radio desk")

local function sample()
	task.wait(0.5)
	local triangles, calls, frames = {}, {}, {}
	for i = 1, 31 do
		run.RenderStepped:Wait()
		triangles[i] = stats.SceneTriangleCount
		calls[i] = stats.SceneDrawcallCount
		frames[i] = stats.FrameTime * 1000
	end
	table.sort(triangles)
	table.sort(calls)
	table.sort(frames)
	return {
		triangles = triangles[16],
		drawCalls = calls[16],
		frameMs = math.round(frames[16] * 100) / 100,
	}
end

local origin = workspace.CurrentCamera.CFrame
decor.Parent = nil
local ok, baseline = pcall(sample)
decor.Parent = room
assert(ok, baseline)
local decorated = sample()
assert(
	origin:FuzzyEq(workspace.CurrentCamera.CFrame, 0.001),
	"Camera moved; repeat with a fixed view"
)
return { before = baseline, after = decorated, objects = #decor:GetDescendants() }
