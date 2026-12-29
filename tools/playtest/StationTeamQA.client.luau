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
local archiveAction = if names ~= nil then safeEvent(names.Events.ArchiveAction) else nil
local archiveState = if names ~= nil then safeEvent(names.Events.ArchiveStateChanged) else nil
local cabinState = if names ~= nil then safeEvent(names.Events.CabinStateChanged) else nil
local lastCabinSnap: { [string]: any } = {}
local lastArchiveSnap: { [string]: any } = {}
local lastRadioSnap: { [string]: any } = {}
if cabinState ~= nil then
	cabinState.OnClientEvent:Connect(function(d)
		if typeof(d) == "table" then
			lastCabinSnap = d
		end
	end)
end
if archiveState ~= nil then
	archiveState.OnClientEvent:Connect(function(d)
		if typeof(d) == "table" then
			lastArchiveSnap = d
		end
	end)
end
if radioState ~= nil then
	radioState.OnClientEvent:Connect(function(d)
		if typeof(d) == "table" then
			lastRadioSnap = d
		end
	end)
end
local bossAction = if names ~= nil then safeEvent(names.Events.Boss66Action) else nil
local finaleEvent = if names ~= nil then safeEvent(names.Events.FinaleEvent) else nil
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
	elseif action == "FinaleEvent" then
		if finaleEvent ~= nil then
			finaleEvent:FireServer(data)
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
	elseif action == "OfficeCheck" then
		local expected = tostring(data or "None")
		local dispModel = workspace:FindFirstChild("WarehouseOffice_Dispatcher")
		local coordModel = workspace:FindFirstChild("WarehouseOffice_Coordinator")
		local monCount = 0
		local adorned = 0
		for _, ch in gui:GetChildren() do
			if
				ch:IsA("SurfaceGui")
				and (
					ch.Name == "WarehouseMonitor1"
					or ch.Name == "WarehouseMonitor2"
					or ch.Name == "WarehouseMonitor3"
				)
			then
				monCount += 1
				if ch.Adornee ~= nil and ch.Adornee:IsDescendantOf(workspace) then
					adorned += 1
				end
			end
		end
		local cam = workspace.CurrentCamera
		local camType = if cam then cam.CameraType.Name else "None"
		local camY = if cam then cam.CFrame.Position.Y else -999
		if expected == "None" then
			local ok = dispModel == nil
				and coordModel == nil
				and monCount == 0
				and camType == "Custom"
			return string.format(
				"%s disp=%s coord=%s mons=%d cam=%s y=%.1f",
				if ok then "OK" else "BAD",
				tostring(dispModel ~= nil),
				tostring(coordModel ~= nil),
				monCount,
				camType,
				camY
			)
		end
		local targetModel = if expected == "Dispatcher" then dispModel else coordModel
		local otherModel = if expected == "Dispatcher" then coordModel else dispModel
		local hasDesk = targetModel ~= nil and targetModel:FindFirstChild("Desk") ~= nil
		local screens = 0
		if targetModel ~= nil then
			for i = 1, 3 do
				local r = targetModel:FindFirstChild("Receiver" .. i)
				if r ~= nil and r:FindFirstChild("Screen" .. i) ~= nil then
					screens += 1
				end
			end
		end
		local ok = targetModel ~= nil
			and otherModel == nil
			and hasDesk
			and screens == 3
			and monCount == 3
			and adorned == 3
			and camType == "Scriptable"
			and camY > 45
		return string.format(
			"%s model=%s other=%s desk=%s scr=%d mons=%d/%d cam=%s y=%.1f",
			if ok then "OK" else "BAD",
			tostring(targetModel ~= nil),
			tostring(otherModel ~= nil),
			tostring(hasDesk),
			screens,
			adorned,
			monCount,
			camType,
			camY
		)
	elseif action == "CamFeedCheck" then
		local mon3 = gui:FindFirstChild("WarehouseMonitor3")
		local feed = if mon3 then mon3:FindFirstChild("Feed", true) else nil
		local world = if feed then feed:FindFirstChild("CameraWorld") else nil
		local fcam = if feed then feed:FindFirstChild("FeedCamera") else nil
		local parts = 0
		if world ~= nil then
			for _, d in world:GetDescendants() do
				if d:IsA("BasePart") then
					parts += 1
				end
			end
		end
		local proxy = if world then world:FindFirstChild("RunnerFeedProxy") ~= nil else false
		local posStr = "none"
		if fcam ~= nil and fcam:IsA("Camera") then
			local p = fcam.CFrame.Position
			posStr = string.format("%.1f,%.1f,%.1f", p.X, p.Y, p.Z)
		end
		return string.format(
			"cam=%s parts=%d proxy=%s pos=%s",
			tostring(current.ActiveCamera),
			parts,
			tostring(proxy),
			posStr
		)
	elseif action == "ControlsCheck" then
		local char = player.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		local cam = workspace.CurrentCamera
		local ok = hum ~= nil
			and hrp ~= nil
			and hrp:IsA("BasePart")
			and hum.WalkSpeed > 0
			and not hrp.Anchored
			and not hum.PlatformStand
			and hum.AutoRotate
			and cam ~= nil
			and cam.CameraType == Enum.CameraType.Custom
			and player:GetAttribute("IsDowned") ~= true
		return string.format(
			"%s ws=%.1f anch=%s cam=%s down=%s",
			if ok then "OK" else "BAD",
			if hum then hum.WalkSpeed else -1,
			if hrp and hrp:IsA("BasePart") then tostring(hrp.Anchored) else "nil",
			if cam then cam.CameraType.Name else "nil",
			tostring(player:GetAttribute("IsDowned"))
		)
	elseif action == "ListenerCheck" then
		local lv = workspace:FindFirstChild("ListenerVisual")
		local sw = workspace:FindFirstChild("StationWatcher")
		local active = sw ~= nil and sw:GetAttribute("ListenerVisualActive") == true
		local body = sw ~= nil and sw:FindFirstChild("BodyMesh", true)
		local hidden = body ~= nil
			and body:IsA("BasePart")
			and body.LocalTransparencyModifier >= 0.99
		return string.format(
			"lv=%s attr=%s hidden=%s",
			tostring(lv ~= nil),
			tostring(active),
			tostring(hidden)
		)
	elseif action == "ArchiveAction" then
		if archiveAction ~= nil then
			archiveAction:FireServer(data)
			task.wait(0.2)
			return "sent"
		end
		return "missing"
	elseif action == "RadioAction" then
		if radioAction ~= nil then
			radioAction:FireServer(data)
			task.wait(0.2)
			return "sent"
		end
		return "missing"
	elseif action == "PultCheck" then
		local pultGui = gui:FindFirstChild("Station66PultUI")
		if data ~= nil and data.Fire ~= nil then
			local rem = game:GetService("ReplicatedStorage"):FindFirstChild("Remotes")
			local pultCmd = rem and rem:FindFirstChild("PultCommand")
			if pultCmd and pultCmd:IsA("RemoteEvent") then
				pultCmd:FireServer({ ActionId = data.Fire, Args = data.Args or {} })
				task.wait(0.25)
			end
		end
		return "pultGui=" .. tostring(pultGui ~= nil)
	elseif action == "AnimCheck" then
		local targetUid = tonumber(data)
		local targetPlr = if targetUid ~= nil
			then game:GetService("Players"):GetPlayerByUserId(targetUid)
			else player
		if targetPlr == nil then
			return "missing_player"
		end
		local okC, ctrl = pcall(function()
			return require(script.Parent.Controllers.PlayerAnimController)
		end)
		local full, ov = nil, nil
		if okC and ctrl ~= nil and ctrl.GetActiveClip ~= nil then
			full, ov = ctrl.GetActiveClip(targetPlr)
		end
		local ang = 0
		local ch = targetPlr.Character
		if ch ~= nil then
			RunService.Stepped:Wait()
			RunService.RenderStepped:Wait()
			for _, d in ipairs(ch:GetDescendants()) do
				if
					(d:IsA("Motor6D") or d:IsA("AnimationConstraint"))
					and d.Name == "RightShoulder"
				then
					local _, rad = d.Transform:ToAxisAngle()
					ang = math.floor(rad * 100 + 0.5) / 100
					break
				end
			end
		end
		return string.format("OK full=%s ov=%s ang=%.2f", tostring(full), tostring(ov), ang)
	elseif action == "MonsterCheck" then
		local m = workspace:FindFirstChild(tostring(data))
		if m == nil then
			return "missing"
		end
		local meshes = 0
		local bones = 0
		for _, d in m:GetDescendants() do
			if d:IsA("MeshPart") then
				meshes += 1
			elseif d:IsA("Bone") then
				bones += 1
			end
		end
		return string.format(
			"OK state=%s meshes=%d bones=%d",
			tostring(m:GetAttribute("State")),
			meshes,
			bones
		)
	elseif action == "SnapField" then
		local kind = data.Kind
		local key = data.Key
		local tbl = if kind == "Cabin"
			then lastCabinSnap
			elseif kind == "Archive" then lastArchiveSnap
			else lastRadioSnap
		local v = tbl[key]
		if typeof(v) == "table" then
			return "table:" .. tostring(#v)
		end
		return tostring(v)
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
		local targetPos = if obj:IsA("Attachment")
			then obj.WorldPosition
			else (obj :: BasePart).Position
		local camera = workspace.CurrentCamera :: Camera
		local role = player:GetAttribute("WarehouseRole")
		local inOffice = role == "Dispatcher" or role == "Coordinator"
		local old = if inOffice then camera.CameraType else Enum.CameraType.Custom
		camera.CameraType = Enum.CameraType.Scriptable
		local function aim()
			camera.CFrame = CFrame.lookAt(targetPos + Vector3.new(2, 5, -9), targetPos)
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
