--!strict

local RunService = game:GetService("RunService")
local storage = game:GetService("ReplicatedStorage")
local event = storage:WaitForChild("Station66TestDriver", 15) :: RemoteEvent?
if not event then
	return
end
event:FireServer(-1, "boot")
task.delay(0.3, function()
	local ok, info = pcall(function()
		return "isStudio="
			.. tostring(RunService:IsStudio())
			.. " args="
			.. tostring(typeof(game:GetService("StudioTestService"):GetTestArgs()))
	end)
	event:FireServer(-1, if ok then info else ("infoerr " .. tostring(info)))
end)
local player = game:GetService("Players").LocalPlayer
local tests = game:GetService("StudioTestService")
local gui = player:WaitForChild("PlayerGui")
local diag = {}
local namesOk, names = pcall(function()
	return require(storage.Shared.Network.RemoteNames)
end)
if not namesOk then
	table.insert(diag, "names:" .. tostring(names))
	names = nil
else
	local wOk, waitRes = pcall(function()
		return names.WaitForRemotes(8)
	end)
	table.insert(diag, "wait=" .. tostring(wOk) .. ":" .. tostring(waitRes))
end
local function safeEvent(name: string)
	if names == nil then
		return nil
	end
	local ok, res = pcall(function()
		return names.GetEvent(name)
	end)
	return if ok then res else nil
end
local minigame = if names ~= nil then safeEvent(names.Events.MinigameAction) else nil
local snapshots = if names ~= nil then safeEvent(names.Events.MinigameStateChanged) else nil
local drive = false
local lastBeat = -1
local beatClock: { [string]: any } = {}
local radioAction = if names ~= nil then safeEvent(names.Events.RadioTowerAction) else nil
local radioState = if names ~= nil then safeEvent(names.Events.RadioTowerStateChanged) else nil
local bossAction = if names ~= nil then safeEvent(names.Events.Boss66Action) else nil
local bossState = if names ~= nil then safeEvent(names.Events.Boss66StateChanged) else nil
local bossAtks: { [string]: number } = {}
local bossClawDur = -1
local bossShutdown = false
local bossReboot = false
if bossState ~= nil then
	bossState.OnClientEvent:Connect(function(p)
		if typeof(p) == "table" then
			if p.Event == "Telegraph" and typeof(p.Attack) == "string" then
				bossAtks[p.Attack] = (bossAtks[p.Attack] or 0) + 1
				if p.Attack == "ClawGrabThrow" and typeof(p.Duration) == "number" then
					bossClawDur = p.Duration
				end
			elseif p.Event == "DefeatShutdown" then
				bossShutdown = true
			elseif p.Event == "Reboot2027" then
				bossReboot = true
			end
		end
	end)
end
table.insert(
	diag,
	"ev="
		.. tostring(minigame ~= nil)
		.. ","
		.. tostring(snapshots ~= nil)
		.. ","
		.. tostring(radioAction ~= nil)
		.. ","
		.. tostring(radioState ~= nil)
)
if radioState ~= nil then
	radioState.OnClientEvent:Connect(function(data)
		if data.Ended then
			drive = false
			lastBeat = -1
			beatClock = {}
		elseif data.BeatOrigin then
			beatClock = data
		end
	end)
end
RunService.Heartbeat:Connect(function()
	if drive and beatClock.OnPump and not workspace:GetAttribute("Paused") then
		local t = workspace:GetServerTimeNow() - beatClock.BeatOrigin
		local i = math.floor(t / beatClock.BeatInterval)
		if i > lastBeat and t - i * beatClock.BeatInterval < beatClock.GoodWindow then
			lastBeat = i
			radioAction:FireServer({ Action = "RadioTower_PumpBeat" })
		end
	end
end)
local current: { [string]: any } = {}
local notices = {}
if snapshots ~= nil then
	snapshots.OnClientEvent:Connect(function(packet)
		if packet.MinigameId == "Warehouse" then
			current = packet
			if packet.Notice then
				table.insert(notices, packet.Notice)
			end
		end
	end)
end

local function decrypt(): string
	local untilTime = os.clock() + 19
	local lastKey = ""
	local lastAt = 0
	while os.clock() < untilTime do
		if current.CanSeeCode then
			return "decoded"
		end
		if not current.DecryptOpen then
			return "closed"
		end
		local mode = tostring(current.DecryptMode or "Signal")
		local cell = 0
		local key = ""
		if mode == "Sequence" then
			local seq = current.DecryptSeqCells
			local progress = tonumber(current.DecryptProgress) or 0
			if typeof(seq) == "table" then
				cell = tonumber(seq[progress + 1]) or 0
			end
			key = ("Sequence:%d:%d"):format(progress, cell)
		elseif mode == "Relays" then
			local state = current.DecryptRelayState
			local target = current.DecryptRelayTarget
			local mismatch = 0
			if typeof(state) == "table" and typeof(target) == "table" then
				for i = 1, #target do
					if state[i] ~= target[i] then
						cell = i
						mismatch = state[i] or 0
						break
					end
				end
			end
			key = ("Relays:%d:%d"):format(cell, mismatch)
		else
			cell = tonumber(current.DecryptGreen) or 0
			key = ("Signal:%d"):format(cell)
		end
		if cell > 0 and (key ~= lastKey or os.clock() - lastAt > 1.5) then
			lastKey = key
			lastAt = os.clock()
			minigame:FireServer({ Action = "DecryptTap", Channel = cell })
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

local function clampOne(): string
	local panel = (gui :: any).WarehouseMinigameUI.LockpickPanel
	local bar = panel.ClampSection.BarTrack
	local untilTime = os.clock() + 6
	while os.clock() < untilTime do
		if current.Carrying then
			return "carrying"
		end
		if current.ClampId and panel.Visible then
			local delta = bar.Cursor.Position.X.Scale
				- bar.GreenZone.Position.X.Scale
				- bar.GreenZone.Size.X.Scale / 2
			if math.abs(delta) < 0.065 then
				minigame:FireServer({
					Action = "ClampAttempt",
					ClampId = current.ClampId,
					Hit = false,
				})
				return "attempted"
			end
		end
		RunService.RenderStepped:Wait()
	end
	return "no attempt"
end

local function act(action: string, data: any): string
	if action == "Leave" then
		tests:LeaveTest()
		return "leave"
	elseif action == "Drive" then
		drive = data == true
		return "set"
	elseif action == "Panel" then
		assert(names.GetEvent(names.Events.PultCommand)):FireServer(data)
		return "sent"
	elseif action == "Entrance" then
		local start = assert(names.GetFunction(names.Functions.RequestMinigameStart))
		task.spawn(function()
			start:InvokeServer(data)
		end)
		return "sent"
	elseif action == "CabinView" then
		local cam = workspace.CurrentCamera
		local room = workspace:FindFirstChild("StationElevator_" .. data)
		local modal = gui:FindFirstChild("ElevatorUI")
		local prompts = game:GetService("ProximityPromptService")
		if
			room
			and modal
			and cam
			and cam.CameraType == Enum.CameraType.Scriptable
			and not prompts.Enabled
		then
			local count = 0
			for _, p in game:GetService("Players"):GetPlayers() do
				local root = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
				if
					root
					and root:IsA("BasePart")
					and (root.Position - cam.CFrame.Position).Magnitude < 30
				then
					count += 1
				end
			end
			return "riders " .. count
		end
		return if not room
				and not modal
				and prompts.Enabled
				and cam
				and cam.CameraType == Enum.CameraType.Custom
			then "released"
			else "incomplete"
	elseif action == "Perspective" then
		local head = player.Character and player.Character:FindFirstChild("Head")
		local cam = workspace.CurrentCamera
		if player.CameraMinZoomDistance >= 4 and player.CameraMaxZoomDistance >= 10 then
			return "classic"
		end
		return if cam
				and head
				and head:IsA("BasePart")
				and player.CameraMaxZoomDistance <= 0.5
				and (cam.CFrame.Position - head.Position).Magnitude < 1.75
			then "first"
			else "transition"
	elseif action == "ArenaGrade" then
		local grade = game:GetService("Lighting"):FindFirstChild("StationArenaGrade")
		if not grade or not grade:IsA("ColorCorrectionEffect") or not grade.Enabled then
			return "missing"
		end
		return if grade.Saturation < -0.2
			then "arena"
			elseif math.abs(grade.Saturation) < 0.001 then "neutral"
			else "transition"
	elseif action == "Subject" then
		local cam = workspace.CurrentCamera
		local subject = cam and cam.CameraSubject
		return if subject and subject.Parent then subject.Parent.Name else "none"
	elseif action == "GiftView" then
		return if (gui :: any).FinaleGiftUI.GiftModal.Visible then "open" else "closed"
	elseif action == "FinaleUi" then
		local panel = gui:FindFirstChild("PultAdminUI")
		local panelOn = false
		if panel ~= nil and panel:IsA("ScreenGui") then
			panelOn = panel.Enabled
		end
		local fadeGui = gui:FindFirstChild("TrueFinaleFadeUI")
		local fade = if fadeGui ~= nil then fadeGui:FindFirstChild("TransitionFade") else nil
		local fadeOn = false
		if fade ~= nil and fade:IsA("Frame") then
			fadeOn = fade.Visible and fade.BackgroundTransparency < 0.5
		end
		local giftUi = gui:FindFirstChild("FinaleGiftUI")
		local modal = if giftUi ~= nil then giftUi:FindFirstChild("GiftModal") else nil
		local modalOn = false
		if modal ~= nil and modal:IsA("Frame") then
			modalOn = modal.Visible
		end
		return "panel="
			.. tostring(panelOn)
			.. ";fade="
			.. tostring(fadeOn)
			.. ";modal="
			.. tostring(modalOn)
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
	elseif action == "ClampOne" then
		return clampOne()
	elseif action == "SealUI" then
		local panel = (gui :: any).WarehouseMinigameUI.LockpickPanel
		return if not panel.Visible
			then "closed"
			elseif panel.CodeSection.Visible then "keypad"
			else "clamps"
	elseif action == "Frost" then
		local card = (gui :: any).FrostbiteUI.Recovery
		return tostring(card.Visible) .. " " .. card.Timer.Text
	elseif action == "BossAction" then
		if bossAction ~= nil then
			bossAction:FireServer(data)
			return "sent"
		end
		return "missing"
	elseif action == "WalkTo" then
		local char = player.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		if hum == nil or hrp == nil or not hrp:IsA("BasePart") or typeof(data) ~= "Vector3" then
			return "nochar"
		end
		hum:MoveTo(data)
		local dl = os.clock() + 6.5
		while os.clock() < dl and (hrp.Position - data).Magnitude > 8.5 do
			if player:GetAttribute("IsDowned") == true then
				return "downed"
			end
			task.wait(0.08)
		end
		if player:GetAttribute("IsDowned") == true then
			return "downed"
		end
		return if (hrp.Position - data).Magnitude <= 11.5 then "arrived" else "far"
	elseif action == "BossStats" then
		local parts = {}
		for k, v in pairs(bossAtks) do
			table.insert(parts, k .. "=" .. tostring(v))
		end
		table.sort(parts)
		return string.format(
			"atks=[%s];claw=%.2f;sd=%s;rb=%s",
			table.concat(parts, ","),
			bossClawDur,
			tostring(bossShutdown),
			tostring(bossReboot)
		)
	elseif action == "Hold" then
		if not data then
			return "not streamed"
		end
		if not data.Enabled then
			return "disabled"
		end
		local obj = data.Parent
		if obj == nil then
			return "orphan"
		end
		local camera = workspace.CurrentCamera :: Camera
		local old = camera.CameraType
		camera.CameraType = Enum.CameraType.Scriptable
		local function aim()
			camera.CFrame = CFrame.lookAt(obj.Position + Vector3.new(2, 5, -9), obj.Position)
		end
		aim()
		local tracking = RunService.RenderStepped:Connect(aim)
		task.wait(0.3)
		data:InputHoldBegin()
		task.wait(data.HoldDuration + 0.2)
		if data.Parent then
			data:InputHoldEnd()
		end
		tracking:Disconnect()
		camera.CameraType = old
		return "held"
	end
	return "unknown"
end
event.OnClientEvent:Connect(function(id, action, data)
	local ok, value = pcall(act, action, data)
	event:FireServer(id, if ok then value else "error " .. tostring(value))
end)
local frostUi = gui:WaitForChild("FrostbiteUI", 3)
local radioUi = gui:WaitForChild("RadioTowerMinigameUI", 3)
table.insert(diag, "ui=" .. tostring(frostUi ~= nil) .. "," .. tostring(radioUi ~= nil))
event:FireServer(0, table.concat(diag, ";"))
