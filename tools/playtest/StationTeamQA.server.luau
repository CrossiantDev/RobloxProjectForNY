--!strict

-- Только для StudioTestService. Сценарии не входят в default.project.json.
local RunService = game:GetService("RunService")
if not RunService:IsStudio() then
	return
end
local tests = game:GetService("StudioTestService")
local args = tests:GetTestArgs()
if typeof(args) ~= "table" or args.game ~= "Station66-QA" then
	return
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Server = game:GetService("ServerScriptService").Server
local World = game:GetService("Workspace")
local log = {}
local done = false
local failures = 0
local function record(message: string)
	table.insert(log, message)
	print("[66QA] " .. message)
end
local function finish(result: string)
	if done then
		return
	end
	done = true
	record(result)
	tests:EndTest(table.concat(log, " | "))
end
task.delay(args.timeout or 110, function()
	finish("TIMEOUT")
end)
local event = Instance.new("RemoteEvent")
event.Name = "Station66TestDriver"
event.Parent = ReplicatedStorage
local ready: { [Player]: boolean } = {}
local replies: { [number]: string } = {}
local seq = 0
event.OnServerEvent:Connect(function(player, id, value)
	if id == 0 then
		ready[player] = true
	elseif type(id) == "number" then
		replies[id] = tostring(value)
	end
end)
local function eventually(label: string, timeout: number, check: () -> boolean): boolean
	local deadline = os.clock() + timeout
	repeat
		if check() then
			return true
		end
		task.wait(0.1)
	until os.clock() > deadline
	record("FAIL waiting for " .. label)
	return false
end
local function check(ok: boolean, label: string)
	if not ok then
		failures += 1
	end
	record((if ok then "PASS " else "FAIL ") .. label)
end
local function boot(n: number): { Player }
	assert(eventually("clients " .. n, 34, function()
		local count = 0
		for _, player in Players:GetPlayers() do
			if
				ready[player]
				and player.Character
				and player.Character:FindFirstChild("HumanoidRootPart")
			then
				count += 1
			end
		end
		return count >= n
	end))
	local list = Players:GetPlayers()
	table.sort(list, function(a, b)
		return a.Name < b.Name
	end)
	record("clients " .. #list)
	return list
end
local function rpc(player: Player, action: string, data: any?): string
	seq += 1
	local id = seq
	event:FireClient(player, id, action, data)
	if action == "Leave" then
		return "requested"
	end
	eventually(action, if action == "Decode" or action == "Clamps" then 20 else 10, function()
		return replies[id] ~= nil
	end)
	local response = replies[id] or "no response"
	replies[id] = nil
	return response
end
local function position(player: Player, cf: CFrame)
	local root = (player.Character :: Model):FindFirstChild("HumanoidRootPart") :: BasePart
	root.Anchored = true
	root.CFrame = cf
	root.AssemblyLinearVelocity = Vector3.zero
end
local function leave(player: Player)
	rpc(player, "Leave")
	assert(eventually("leave " .. player.Name, 8, function()
		return player.Parent == nil
	end))
	task.wait(0.3)
end

local function warehouseTest(list: { Player })
	assert(#list == 4, "warehouse test needs four clients")
	local warehouse = require(Server.Services.WarehouseMinigameService)
	local clock = require(Server.Util.RoundClock)
	local monster = require(Server.Services.MonsterService)
	require(Server.Services.GameStateService).SetPhase("Act1")
	assert(warehouse.StartRound(list[1]))
	task.wait(0.8)
	local function role(name: string, except: Player?): Player
		for _, player in list do
			if
				player.Parent
				and player ~= except
				and player:GetAttribute("WarehouseRole") == name
			then
				return player
			end
		end
		error("missing role " .. name)
	end
	local function field(p: Player, name: string): string
		return rpc(p, "Field", name)
	end
	local function send(p: Player, data: any)
		assert(rpc(p, "Warehouse", data) == "sent", data.Action)
	end
	local function approach(p: Player, obj: BasePart, offset: Vector3)
		position(p, CFrame.lookAt(obj.Position + offset, obj.Position))
		task.wait(1)
		local prompt = assert(obj:FindFirstChildOfClass("ProximityPrompt"))
		assert(eventually("prompt " .. obj.Name, 7, function()
			return rpc(p, "Hold", prompt) == "held"
		end))
		task.wait(0.2)
	end
	local function openBox(p: Player)
		monster.Stun(50)
		local box = assert(World.ActiveMinigameProps:FindFirstChild("CrateBody", true)) :: BasePart
		approach(p, box, Vector3.new(0, 1.1, 5))
	end
	local function deliver(p: Player)
		local drop = World.Map.Warehouse.WarehouseInteractables.CargoDropoff
		approach(p, drop, Vector3.new(0, 3, -3))
		task.wait(3.2)
	end
	local function solve(p: Player, decoder: Player, dispatcher: Player)
		send(decoder, { Action = "OpenDecrypt" })
		local result = rpc(decoder, "Decode")
		assert(result == "decoded", result)
		local code = field(decoder, "CrateCode")
		check(code == warehouse.GetActiveCode() and #code == 3, "coordinator reads three digits")
		check(
			rpc(p, "NoCode", code) == "private" and rpc(dispatcher, "NoCode", code) == "private",
			"runner and dispatcher cannot read seal"
		)
		send(p, { Action = "SubmitCode", Code = code })
		check(
			rpc(p, "SealUI") == "clamps" and field(decoder, "ClampId") == "nil",
			"clamp state private"
		)
		local clamps = rpc(p, "Clamps")
		if clamps ~= "carrying" then
			record(clamps)
		end
		check(clamps == "carrying", "three client-timed clamps")
		assert(p:GetAttribute("IsCarryingCargo"), "no cargo")
		check(field(p, "RouteTarget") ~= "nil", "return route available")
	end
	local runner = role("Runner")
	local dispatch = role("Dispatcher")
	local a = role("Coordinator")
	local b = role("Coordinator", a)
	check(runner == list[1] and a ~= b, "four roles")
	check(
		field(runner, "RouteTarget") == "nil"
			and field(runner, "CrateNormX") == "nil"
			and field(a, "CrateNormX") ~= "nil",
		"co-op map stays on tablets"
	)
	local gate = World.Map.Warehouse.Gates.WarehouseGate_1
	send(runner, { Action = "ToggleGate", GateIndex = 1 })
	check(not gate.CanCollide, "no gate from runner")
	send(dispatch, { Action = "ToggleGate", GateIndex = 1 })
	check(gate.CanCollide, "dispatcher gate")
	send(dispatch, { Action = "SelectCamera", CameraIndex = 6 })
	check(
		dispatch.ReplicationFocus ~= nil and field(dispatch, "ActiveCamera") == "6",
		"camera focus"
	)
	openBox(runner)
	check(rpc(runner, "SealUI") == "keypad", "runner sees keypad")
	send(a, { Action = "OpenDecrypt" })
	send(b, { Action = "OpenDecrypt" })
	check(
		field(a, "DecryptOpen") == "true"
			and field(b, "DecryptBusy") == "true"
			and field(b, "DecryptGreen") == "0",
		"exclusive decrypt"
	)
	send(b, { Action = "CloseDecrypt" })
	check(field(a, "DecryptOpen") == "true", "only owner closes")
	send(a, { Action = "CloseDecrypt" })
	send(b, { Action = "OpenDecrypt" })
	assert(rpc(b, "Decode") == "decoded", "decoder session restart")
	local old = field(b, "CrateCode")
	clock.SetPaused(true)
	local remaining = field(b, "CodeTimeLeft")
	task.wait(1.3)
	check(field(b, "CodeTimeLeft") == remaining, "timer pauses")
	clock.SetPaused(false)
	task.wait(10.5)
	send(runner, { Action = "SubmitCode", Code = old })
	check(
		field(b, "CrateCode") == "???" and rpc(runner, "SealUI") == "keypad",
		"expired code refused"
	)
	solve(runner, a, dispatch)
	deliver(runner)
	local nextRunner = role("Runner")
	check(nextRunner ~= runner and field(nextRunner, "Delivered") == "1", "rotation after delivery")
	check(
		dispatch.ReplicationFocus == nil and not gate.CanCollide,
		"camera cleared and gates reset"
	)
	openBox(nextRunner)
	dispatch = role("Dispatcher")
	solve(nextRunner, role("Coordinator"), dispatch)
	leave(nextRunner)
	local replacement = role("Runner")
	check(
		replacement ~= nextRunner
			and World.ActiveMinigameProps:FindFirstChild("CrateBody", true) ~= nil
			and field(replacement, "SomeoneCarrying") == "false",
		"carrier departure restores crate"
	)
	dispatch = role("Dispatcher")
	send(dispatch, { Action = "ToggleGate", GateIndex = 1 })
	check(gate.CanCollide, "gate closed before departure")
	local last = role("Coordinator")
	send(last, { Action = "OpenDecrypt" })
	leave(dispatch)
	check(
		not gate.CanCollide and field(last, "DecryptOpen") == "true",
		"two players keep decrypt and open gates"
	)
	openBox(replacement)
	leave(last)
	check(
		field(replacement, "CodeSolved") == "true" and rpc(replacement, "SealUI") == "clamps",
		"solo fallback in open keypad"
	)
	check(rpc(replacement, "Clamps") == "carrying", "solo recovery cargo")
	deliver(replacement)
	check(
		field(replacement, "Delivered") == "2" and field(replacement, "RouteTarget") ~= "nil",
		"solo route after rotation"
	)
	openBox(replacement)
	check(rpc(replacement, "Clamps") == "carrying", "third shipment")
	local currency = require(Server.Services.EconomyService)
	local before = currency.GetBalance(replacement)
	deliver(replacement)
	check(
		not warehouse.IsActive() and World:GetAttribute("ActiveRound") == nil,
		"warehouse completion"
	)
	check(
		World:GetAttribute("CompletedStage_1") == true and field(replacement, "Result") == "Victory",
		"stage recorded and victory sent"
	)
	check(
		replacement:GetAttribute("WarehouseRole") == ""
			and not replacement:GetAttribute("IsCarryingCargo")
			and rpc(replacement, "SealUI") == "closed",
		"role, cargo and UI clear"
	)
	local reward = require(ReplicatedStorage.Shared.Config.MinigameConfig).Warehouse.RewardTokens
	check(currency.GetBalance(replacement) == before + reward, "one reward for last player")
	check(
		(replacement.Character :: Model):GetPivot().Position.Magnitude < 140,
		"return to sorting hall"
	)
end

local function main()
	local pair = boot(args.players or 2)
	task.wait(0.7)
	local state = require(Server.Services.GameStateService)
	local radio = require(Server.Services.RadioTowerMinigameService)
	local revive = require(Server.Services.ReviveService)
	local clock = require(Server.Util.RoundClock)
	World:SetAttribute("ShiftStarted", true)
	if args.mode == "warehouse" then
		warehouseTest(pair)
		return
	end
	assert(args.mode == "frost", "unknown scenario")
	state.SetPhase("Act3")
	World:SetAttribute("RadioTowerUnlocked", true)
	assert(radio.StartRound(nil))
	task.wait(0.75)
	local a, b = pair[1], pair[2]
	local cart = World.RadioTowerStage.RailCart
	local prompt = cart.PumpHandle_Front.Prompt
	position(a, cart.Deck.CFrame * CFrame.new(-1.4, 3.5, -3.8))
	position(b, cart.Deck.CFrame * CFrame.new(1.4, 3.5, -3.8))
	task.wait(0.55)
	record("front " .. rpc(a, "Hold", prompt))
	task.wait(0.25)
	check(a:GetAttribute("OnPumpHandle") == "Front" and not prompt.Enabled, "front owned")
	record("competing " .. rpc(b, "Hold", prompt))
	check(
		a:GetAttribute("OnPumpHandle") == "Front" and b:GetAttribute("OnPumpHandle") == nil,
		"exclusive"
	)
	local base = cart.Deck.Position + Vector3.new(-11, 0.6, -1)
	position(a, CFrame.new(base + Vector3.xAxis * 2))
	position(b, CFrame.new(base - Vector3.xAxis * 2))
	task.wait(0.45)
	check(prompt.Enabled and a:GetAttribute("OnPumpHandle") == nil, "step off releases")
	revive.DownPlayer(a)
	local victim = a.Character :: Model
	local down = victim:FindFirstChildOfClass("Humanoid") :: Humanoid
	local rescue = (victim:FindFirstChild("HumanoidRootPart") :: BasePart):FindFirstChild(
		"RevivePrompt"
	)
	task.wait(0.45)
	check(
		revive.IsDowned(a) and down.WalkSpeed == 0 and down.JumpHeight == 0,
		"frost blocks movement"
	)
	record("frost card " .. rpc(a, "Frost"))
	clock.SetPaused(true)
	local seconds = a:GetAttribute("FrostSeconds")
	task.wait(1.6)
	check(seconds == a:GetAttribute("FrostSeconds"), "frost pauses")
	clock.SetPaused(false)
	local wall = Instance.new("Part")
	wall.Name = "QA_Wall"
	wall.Size = Vector3.new(0.3, 10, 8)
	wall.Position = base
	wall.Anchored = true
	wall.Parent = World
	record("blocked revive " .. rpc(b, "Hold", rescue))
	check(revive.IsDowned(a), "solid cover blocks revive")
	wall:Destroy()
	record("revive " .. rpc(b, "Hold", rescue))
	task.wait(0.4)
	check(
		not revive.IsDowned(a) and revive.IsImmune(a) and down.WalkSpeed > 0 and down.JumpHeight > 0,
		"partner rescue + immunity"
	)
	revive.DownPlayer(a)
	check(not revive.IsDowned(a), "no refreeze during immunity")
	revive.DownPlayer(b)
	check(revive.IsDowned(b), "start auto-recovery")
	local t = clock.Now()
	tests:AddPlayers(2)
	local all = boot(4)
	for _, plr in all do
		if plr ~= a and plr ~= b then
			check(plr:GetAttribute("InRadioTowerMinigame") ~= true, "late join isolated")
		end
	end
	eventually("thaw", 28, function()
		return not revive.IsDowned(b)
	end)
	local elapsed = clock.Now() - t
	check(
		not revive.IsDowned(b) and elapsed >= 24.95 and elapsed <= 26,
		("automatic thaw %.2fs"):format(elapsed)
	)
	revive.DownPlayer(a)
	task.wait(0.2)
	local bystander = if all[3] ~= a and all[3] ~= b then all[3] else all[4]
	local far = Vector3.new(50, 15, 42)
	position(bystander, CFrame.new(far))
	local leftAt = clock.Now()
	rpc(b, "Leave")
	check(
		eventually("departure", 8, function()
			return b.Parent == nil
		end),
		"client departure"
	)
	check(
		eventually("end", 7, function()
			return not radio.IsActive()
		end),
		"wipe with late joiners"
	)
	check(clock.Now() - leftAt >= 2.9, "wipe delay")
	task.wait(0.4)
	check(
		not revive.IsDowned(a)
			and World:GetAttribute("ActiveRound") == nil
			and (victim:GetPivot().Position).Magnitude < 100,
		"back to lobby"
	)
	check(
		((bystander.Character :: Model):GetPivot().Position - far).Magnitude < 2,
		"bystander not teleported"
	)
end
local ok, err = xpcall(main, debug.traceback)
finish(
	if not ok
		then "ERROR " .. tostring(err)
		elseif failures > 0 then "FAILED " .. failures
		else "DONE"
)
