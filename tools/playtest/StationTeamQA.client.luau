--!strict

local RunService = game:GetService("RunService")
if not RunService:IsStudio() then
	return
end
local storage = game:GetService("ReplicatedStorage")
local event = storage:WaitForChild("Station66TestDriver", 45) :: RemoteEvent?
if not event then
	return
end
local player = game:GetService("Players").LocalPlayer
local tests = game:GetService("StudioTestService")
local gui = player:WaitForChild("PlayerGui")
local names = require(storage.Shared.Network.RemoteNames)
assert(names.WaitForRemotes(15))
local minigame = assert(names.GetEvent(names.Events.MinigameAction))
local snapshots = assert(names.GetEvent(names.Events.MinigameStateChanged))
local current: { [string]: any } = {}
local notices = {}
snapshots.OnClientEvent:Connect(function(packet)
	if packet.MinigameId == "Warehouse" then
		current = packet
		if packet.Notice then
			table.insert(notices, packet.Notice)
		end
	end
end)

local function decrypt(): string
	local ui = (gui :: any).WarehouseMinigameUI
	local untilTime = os.clock() + 18
	local last = -1
	local lastAt = 0
	while os.clock() < untilTime do
		if current.CanSeeCode then
			return "decoded"
		end
		if not current.DecryptOpen then
			return "closed"
		end
		local cell = current.DecryptGreen
		if cell and cell > 0 and (last ~= cell or os.clock() - lastAt > 1.5) then
			local button = ui.DecryptPanel.ChannelsBox:FindFirstChild("Cell_" .. cell)
			if ui.DecryptPanel.Visible and button and button.Text == "+" then
				last = cell
				lastAt = os.clock()
				minigame:FireServer({ Action = "DecryptTap", Channel = cell })
			end
		end
		task.wait(0.04)
	end
	return "timeout"
end

local function removeClamps(): string
	local panel = (gui :: any).WarehouseMinigameUI.LockpickPanel
	local bar = panel.ClampSection.BarTrack
	local untilTime = os.clock() + 14
	local last = -1
	local lastAt = 0
	local start = os.clock()
	local frames = 0
	local taps = {}
	while os.clock() < untilTime do
		frames += 1
		if current.Carrying then
			return "carrying"
		end
		if
			current.ClampId
			and (current.ClampId ~= last or os.clock() - lastAt > 1.5)
			and panel.Visible
		then
			local delta = bar.Cursor.Position.X.Scale
				- bar.GreenZone.Position.X.Scale
				- bar.GreenZone.Size.X.Scale / 2
			if math.abs(delta) < 0.065 then
				last = current.ClampId
				lastAt = os.clock()
				table.insert(taps, ("%d/%d/%.2f"):format(last, current.ClampsDone, delta))
				minigame:FireServer({ Action = "ClampAttempt", ClampId = last, Hit = false })
			end
		end
		RunService.RenderStepped:Wait()
	end
	return ("clamps %s, visible %s, downed %s, id %s, %.1f fps, attempts %s"):format(
		tostring(current.ClampsDone),
		tostring(panel.Visible),
		tostring(player:GetAttribute("IsDowned")),
		tostring(current.ClampId),
		frames / (os.clock() - start),
		table.concat(taps, ", ")
	)
end

local function act(action: string, data: any): string
	if action == "Leave" then
		tests:LeaveTest()
		return "leave"
	elseif action == "Warehouse" then
		minigame:FireServer(data)
		task.wait(0.22)
		return "sent"
	elseif action == "Field" then
		return tostring(current[data])
	elseif action == "NoCode" then
		local visible = current.CanSeeCode or current.CrateCode ~= "???"
		local leaked = string.find(table.concat(notices, " "), data, 1, true)
		return if visible or leaked then "leak" else "private"
	elseif action == "Decode" then
		return decrypt()
	elseif action == "Clamps" then
		return removeClamps()
	elseif action == "SealUI" then
		local panel = (gui :: any).WarehouseMinigameUI.LockpickPanel
		return if not panel.Visible
			then "closed"
			elseif panel.CodeSection.Visible then "keypad"
			else "clamps"
	elseif action == "Frost" then
		local card = (gui :: any).FrostbiteUI.Recovery
		return tostring(card.Visible) .. " " .. card.Timer.Text
	elseif action == "Hold" then
		if not data then
			return "not streamed"
		end
		if not data.Enabled then
			return "disabled"
		end
		local obj = data.Parent
		local camera = workspace.CurrentCamera :: Camera
		local old = camera.CameraType
		camera.CameraType = Enum.CameraType.Scriptable
		camera.CFrame = CFrame.lookAt(obj.Position + Vector3.new(2, 5, -9), obj.Position)
		task.wait(0.3)
		data:InputHoldBegin()
		task.wait(data.HoldDuration + 0.2)
		if data.Parent then
			data:InputHoldEnd()
		end
		camera.CameraType = old
		return "held"
	end
	return "unknown"
end
event.OnClientEvent:Connect(function(id, action, data)
	local ok, value = pcall(act, action, data)
	event:FireServer(id, if ok then value else "error " .. tostring(value))
end)
gui:WaitForChild("FrostbiteUI", 20)
gui:WaitForChild("RadioTowerMinigameUI", 20)
event:FireServer(0, true)
