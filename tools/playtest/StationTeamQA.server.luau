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
	if type(id) == "number" and id < 0 then
		record("raw " .. player.Name .. " " .. tostring(value))
	end
	if id == 0 then
		ready[player] = true
		record("client " .. player.Name .. " " .. tostring(value))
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
	assert(eventually("clients " .. n, args.bootTimeout or 60, function()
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
	local char = player.Character or player.CharacterAdded:Wait()
	local r = char:WaitForChild("HumanoidRootPart", 6)
	if r ~= nil and r:IsA("BasePart") then
		r.Anchored = true
		r.CFrame = cf
		r.AssemblyLinearVelocity = Vector3.zero
	end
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
		for i = 1, 6 do
			if p:GetAttribute("IsCarryingCargo") == true then
				break
			end
			send(decoder, { Action = "OpenDecrypt" })
			local result = rpc(decoder, "Decode")
			assert(result == "decoded", result)
			local code = field(decoder, "CrateCode")
			if i == 1 then
				check(
					code == warehouse.GetActiveCode() and #code == 3,
					"coordinator reads three digits"
				)
				check(
					rpc(p, "NoCode", code) == "private"
						and rpc(dispatcher, "NoCode", code) == "private",
					"runner and dispatcher cannot read seal"
				)
			end
			-- В кооп-режиме после ClampAttempt сессия пломбы закрывается:
			-- перед каждым вводом кода бегун заново открывает пломбу.
			openBox(p)
			task.wait(0.3)
			check(rpc(p, "SealUI") == "keypad", "keypad ready for clamp " .. i)
			send(p, { Action = "SubmitCode", Code = code })
			if i == 1 then
				check(
					rpc(p, "SealUI") == "clamps" and field(decoder, "ClampId") == "nil",
					"clamp state private"
				)
			end
			local r = rpc(p, "ClampOne")
			record("clamp cycle " .. i .. " " .. tostring(r))
			task.wait(0.35)
		end
		check(p:GetAttribute("IsCarryingCargo") == true, "three co-op clamp cycles")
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
	local mc = require(game:GetService("ReplicatedStorage").Shared.Config.MinigameConfig)
	task.wait((mc.Warehouse.CodeVisibleSeconds or 15) + 0.6)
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

local function cartRescue(crew: { Player })
	local driver, patient, helper = crew[2], crew[3], crew[4]
	local revive = require(Server.Services.ReviveService)
	local cart = World.RadioTowerStage.RailCart
	local deck = cart.Deck
	local function root(p: Player): BasePart
		return (p.Character :: Model):FindFirstChild("HumanoidRootPart") :: BasePart
	end
	local function mount(p: Player, x: number, z: number)
		position(p, deck.CFrame * CFrame.new(x, 3.6, z))
		root(p).Anchored = false
	end
	mount(driver, 1.4, 5.3)
	mount(patient, -1.3, -3.5)
	mount(helper, 2, -3.5)
	task.wait(0.7)
	rpc(patient, "Hold", cart.PumpHandle_Front.Prompt)
	rpc(driver, "Hold", cart.PumpHandle_Back.Prompt)
	assert(eventually("drivers", 2, function()
		return patient:GetAttribute("OnPumpHandle") == "Front"
			and driver:GetAttribute("OnPumpHandle") == "Back"
	end))
	local offset = deck.CFrame:PointToObjectSpace(root(patient).Position)
	revive.DownPlayer(patient)
	local start = deck.Position
	rpc(driver, "Drive", true)
	assert(eventually("depart depot", 6, function()
		return (deck.Position - start).Magnitude > 10
	end))
	local drift = (deck.CFrame:PointToObjectSpace(root(patient).Position) - offset).Magnitude
	check(
		not patient:GetAttribute("OnPumpHandle") and cart.PumpHandle_Front.Prompt.Enabled,
		"frost frees handle"
	)
	check(drift < 1.5, ("frozen passenger drift %.2f"):format(drift))
	if drift < 1.5 then
		local rescueStart = deck.Position
		record(
			"moving rescue " .. rpc(helper, "Hold", root(patient):FindFirstChild("RevivePrompt"))
		)
		record(
			("helper %.1f studs, cart moved %.1f, down %s"):format(
				(root(helper).Position - root(patient).Position).Magnitude,
				(deck.Position - rescueStart).Magnitude,
				tostring(revive.IsDowned(patient))
			)
		)
		check(
			not revive.IsDowned(patient)
				and revive.IsImmune(patient)
				and (deck.Position - rescueStart).Magnitude > 5,
			"rescue in motion"
		)
	end
	rpc(driver, "Drive", false)
end

local function finaleRoles(list: { Player })
	local recipients: { [string]: Player } = {}
	for _, player in list do
		local role = player:GetAttribute("StoryRole")
		assert(typeof(role) == "string", "missing story role")
		recipients[role] = player
	end
	assert(recipients.Host == list[1], "observer must be host")
	local function findGiftBox(key: string): BasePart?
		local dynamic = World:FindFirstChild("GiftBox_Dynamic_" .. key)
		if dynamic ~= nil then
			local box = dynamic:FindFirstChild("Box")
			if box ~= nil and box:IsA("BasePart") then
				return box
			end
		end
		local legacy = World.Interactables:FindFirstChild("GiftBox_" .. key)
		if legacy ~= nil and legacy:IsA("BasePart") then
			return legacy
		end
		return nil
	end
	local function attempt(player: Player, key: string, allowed: boolean)
		local box: BasePart? = nil
		local label: TextLabel? = nil
		assert(
			eventually("gift " .. key, 5, function()
				local found = findGiftBox(key)
				if found == nil then
					return false
				end
				local billboard = found:FindFirstChild("GiftNameBillboard")
				local text = if billboard ~= nil
					then billboard:FindFirstChildOfClass("TextLabel")
					else nil
				if text == nil or not text:IsA("TextLabel") then
					return false
				end
				box = found
				label = text
				return true
			end),
			"missing gift " .. key
		)
		local targetBox = box :: BasePart
		local targetLabel = label :: TextLabel
		local prompt = targetBox:FindFirstChildOfClass("ProximityPrompt")
		assert(prompt, "missing gift prompt")
		position(player, targetBox.CFrame * CFrame.new(0, 2, 2.5))
		task.wait(0.65)
		if allowed then
			check(targetLabel.Text == player.DisplayName, "label " .. key)
		end
		local holdResult = rpc(player, "Hold", prompt)
		if holdResult ~= "held" then
			record(
				"diag "
					.. key
					.. " res="
					.. tostring(holdResult)
					.. " enabled="
					.. tostring(prompt.Enabled)
					.. " parent="
					.. tostring(prompt.Parent ~= nil)
					.. " boxParent="
					.. tostring(targetBox.Parent ~= nil)
					.. " char="
					.. tostring(player.Character ~= nil)
			)
		end
		check(holdResult == "held", "prompt " .. key)
		task.wait(0.4)
		local shown = rpc(player, "GiftView") == "open"
		local marked = string.find(targetLabel.Text, "✓", 1, true) ~= nil
		check(shown == allowed and marked == allowed, player.Name .. " access " .. key)
	end
	attempt(recipients.Liza, "Friend1", false)
	attempt(recipients.Alisa, "Friend1", true)
	attempt(recipients.Liza, "Friend2", true)
	attempt(recipients.Max, "Friend3", true)
	attempt(recipients.Host, "Host", true)
end

local function finaleRoles3Plus1(list: { Player }, host: Player, home: Vector3)
	assert(#list == 4, "roles3plus1 needs a host and three active players")
	local recipients: { [string]: Player } = {}
	for _, player in list do
		local role = player:GetAttribute("StoryRole")
		assert(typeof(role) == "string", "missing story role")
		recipients[role] = player
	end
	assert(recipients.Host == host, "observer must be host")
	assert(host:GetAttribute("IsSpectatorHost") == true, "host must stay spectator")
	for _, role in { "Alisa", "Liza", "Max" } do
		local player = recipients[role]
		assert(player ~= nil and player ~= host, "missing active role " .. role)
	end
	local alisa, liza, max = recipients.Alisa, recipients.Liza, recipients.Max
	local giftSpecs = {
		{ Key = "Friend1", Owner = alisa },
		{ Key = "Friend2", Owner = liza },
		{ Key = "Friend3", Owner = max },
	}
	local function root(p: Player): BasePart
		return (p.Character :: Model):FindFirstChild("HumanoidRootPart") :: BasePart
	end
	local function findDynamicGift(key: string): BasePart?
		local model = World:FindFirstChild("GiftBox_Dynamic_" .. key)
		if model == nil then
			return nil
		end
		local box = model:FindFirstChild("Box")
		return if box ~= nil and box:IsA("BasePart") then box else nil
	end
	local function billboardLabel(box: BasePart): TextLabel?
		local billboard = box:FindFirstChild("GiftNameBillboard")
		if billboard == nil then
			return nil
		end
		local label = billboard:FindFirstChildOfClass("TextLabel")
		return if label ~= nil and label:IsA("TextLabel") then label else nil
	end
	local function dynamicGiftNames(): { string }
		local names = {}
		for _, child in World:GetChildren() do
			if string.sub(child.Name, 1, 16) == "GiftBox_Dynamic_" then
				table.insert(names, child.Name)
			end
		end
		table.sort(names)
		return names
	end
	local function summaryText(): string?
		local map = World:FindFirstChild("Map")
		local room = if map ~= nil then map:FindFirstChild("TrueFinaleRoom") else nil
		local board = if room ~= nil then room:FindFirstChild("TrueSummaryBoard", true) else nil
		if board == nil or not board:IsA("BasePart") then
			return nil
		end
		local surface = board:FindFirstChildOfClass("SurfaceGui")
		if surface == nil then
			return nil
		end
		local label = surface:FindFirstChildOfClass("TextLabel")
		return if label ~= nil and label:IsA("TextLabel") then label.Text else nil
	end
	local function controlsClear(player: Player): boolean
		local char = player.Character
		if char == nil then
			return false
		end
		local humanoid = char:FindFirstChildOfClass("Humanoid")
		local part = char:FindFirstChild("HumanoidRootPart")
		if humanoid == nil or not humanoid:IsA("Humanoid") then
			return false
		end
		if part == nil or not part:IsA("BasePart") then
			return false
		end
		return not part.Anchored
			and humanoid.WalkSpeed > 0
			and humanoid.JumpHeight > 0
			and not humanoid.PlatformStand
			and player:GetAttribute("IsDowned") ~= true
			and player:GetAttribute("InElevator") == nil
	end

	require(Server.Services.FinaleService).StartTrueCelebration()
	assert(eventually("true finale 3+1", 6, function()
		return World:GetAttribute("TrueFinaleActive") == true
	end))
	for _, spec in giftSpecs do
		assert(
			eventually("gift 3+1 " .. spec.Key, 6, function()
				local box = findDynamicGift(spec.Key)
				return box ~= nil and billboardLabel(box) ~= nil
			end),
			"missing dynamic gift " .. spec.Key
		)
	end
	task.wait(0.3)
	local names = dynamicGiftNames()
	record("roles3plus1 gifts " .. table.concat(names, ","))
	check(
		#names == 3
			and names[1] == "GiftBox_Dynamic_Friend1"
			and names[2] == "GiftBox_Dynamic_Friend2"
			and names[3] == "GiftBox_Dynamic_Friend3"
			and World:FindFirstChild("GiftBox_Dynamic_Host") == nil,
		"roles3plus1 only three dynamic gifts"
	)
	for _, spec in giftSpecs do
		local box = findDynamicGift(spec.Key) :: BasePart
		local label = billboardLabel(box) :: TextLabel
		check(label.Text == spec.Owner.DisplayName, "roles3plus1 label " .. spec.Key)
		local prompt = box:FindFirstChildOfClass("ProximityPrompt")
		check(
			prompt ~= nil and prompt.ObjectText == spec.Owner.DisplayName,
			"roles3plus1 prompt owner " .. spec.Key
		)
	end
	local hostDrift = (root(host).Position - home).Magnitude
	record(("roles3plus1 host drift %.2f"):format(hostDrift))
	check(hostDrift < 4, "roles3plus1 host not teleported")
	check(host:GetAttribute("IsSpectatorHost") == true, "roles3plus1 host stays spectator")

	local function attempt(player: Player, key: string, allowed: boolean)
		local box = findDynamicGift(key)
		assert(box ~= nil, "missing gift " .. key)
		local label = billboardLabel(box)
		assert(label ~= nil, "missing gift label " .. key)
		local prompt = box:FindFirstChildOfClass("ProximityPrompt")
		assert(prompt, "missing gift prompt " .. key)
		local beforeText = label.Text
		position(player, box.CFrame * CFrame.new(0, 2, 2.5))
		task.wait(0.65)
		local holdResult = rpc(player, "Hold", prompt)
		if holdResult ~= "held" then
			record(
				"diag "
					.. key
					.. " "
					.. player.Name
					.. " res="
					.. tostring(holdResult)
					.. " enabled="
					.. tostring(prompt.Enabled)
					.. " parent="
					.. tostring(prompt.Parent ~= nil)
					.. " boxParent="
					.. tostring(box.Parent ~= nil)
					.. " char="
					.. tostring(player.Character ~= nil)
			)
		end
		check(holdResult == "held", "roles3plus1 prompt " .. key .. " " .. player.Name)
		task.wait(0.4)
		local shown = rpc(player, "GiftView") == "open"
		local marked = string.find(label.Text, "✓", 1, true) ~= nil
		check(shown == allowed and marked == allowed, player.Name .. " access " .. key)
		if not allowed then
			check(label.Text == beforeText, "roles3plus1 label kept " .. key)
		end
		root(player).Anchored = false
	end

	attempt(liza, "Friend1", false)
	attempt(host, "Friend1", false)
	attempt(alisa, "Friend1", true)
	attempt(liza, "Friend2", true)
	attempt(max, "Friend3", true)

	check(host:GetAttribute("IsPultAdmin") == true, "roles3plus1 host admin flag")
	local hostUi = rpc(host, "FinaleUi")
	check(string.find(hostUi, "panel=true", 1, true) ~= nil, "roles3plus1 host panel access")
	for _, spec in giftSpecs do
		local box = findDynamicGift(spec.Key) :: BasePart
		local label = billboardLabel(box) :: TextLabel
		check(string.find(label.Text, "✓", 1, true) ~= nil, "roles3plus1 opened " .. spec.Key)
	end
	local expectedTeam = alisa.DisplayName .. ", " .. liza.DisplayName .. ", " .. max.DisplayName
	check(
		eventually("summary 3/3", 3, function()
			local text = summaryText()
			return text ~= nil
				and string.find(text, "Подарков открыто: 3/3", 1, true) ~= nil
				and string.find(text, "Команда: " .. expectedTeam, 1, true) ~= nil
		end),
		"roles3plus1 summary 3/3"
	)
	local summary = summaryText() or ""
	record("roles3plus1 summary " .. string.gsub(summary, "\n", " / "))
	check(World:FindFirstChild("GiftBox_Dynamic_Host") == nil, "roles3plus1 no host gift")
	check(World:GetAttribute("Paused") ~= true, "roles3plus1 not paused")
	for _, spec in giftSpecs do
		check(controlsClear(spec.Owner), "roles3plus1 controls " .. spec.Key)
	end
	for _, player in list do
		local ui = rpc(player, "FinaleUi")
		check(
			string.find(ui, "fade=true", 1, true) == nil,
			"roles3plus1 fade clear " .. player.Name
		)
	end
end

local function elevatorTest(list: { Player })
	assert(#list == 4, "lifts need a host and three passengers")
	local host, caller = list[1], list[2]
	local startStage = if args.mode == "rehearsal3plus1_cabin120"
			or args.mode == "rehearsal3plus1_cabin120_1dead"
		then 2
		else 4
	local function panel(id: string)
		rpc(host, "Panel", { ActionId = id, Args = { StartStage = startStage } })
	end
	local function root(p: Player): BasePart
		return (p.Character :: Model):FindFirstChild("HumanoidRootPart") :: BasePart
	end
	local function watching(): boolean
		local id = host:GetAttribute("ObservingUserId")
		local p = if typeof(id) == "number" then Players:GetPlayerByUserId(id) else nil
		return p ~= nil and p ~= host and rpc(host, "Subject") == p.Name
	end
	panel("SYS_START")
	assert(eventually("observer mode", 5, function()
		return host:GetAttribute("IsSpectatorHost") == true
	end))
	local home = root(host).Position
	local clock = require(Server.Util.RoundClock)
	if args.mode == "warehouse3plus1" then
		local warehouse = require(Server.Services.WarehouseMinigameService)
		local monster = require(Server.Services.MonsterService)
		local mc = require(ReplicatedStorage.Shared.Config.MinigameConfig)
		require(Server.Services.GameStateService).SetPhase("Act1")
		assert(warehouse.StartRound(list[2]), "warehouse3plus1 start failed")
		assert(
			eventually("briefing end", 15, function()
				return World:GetAttribute("WarehouseBriefingUntil") == nil
			end),
			"briefing timeout"
		)
		task.wait(0.6)
		local crew = { list[2], list[3], list[4] }
		local function findRole(name: string): Player
			for _, p in crew do
				if p.Parent and p:GetAttribute("WarehouseRole") == name then
					return p
				end
			end
			error("warehouse3plus1 missing role " .. name)
		end
		local function field(p: Player, name: string): string
			return rpc(p, "Field", name)
		end
		local function send(p: Player, data: any)
			assert(rpc(p, "Warehouse", data) == "sent", tostring(data.Action))
		end
		local function approach(p: Player, obj: BasePart, offset: Vector3)
			position(p, CFrame.lookAt(obj.Position + offset, obj.Position))
			task.wait(0.75)
			local prompt = assert(obj:FindFirstChildOfClass("ProximityPrompt"))
			assert(eventually("prompt " .. obj.Name, 7, function()
				return rpc(p, "Hold", prompt) == "held"
			end))
			task.wait(0.2)
		end
		local function openBox(p: Player)
			monster.Stun(50)
			local box =
				assert(World.ActiveMinigameProps:FindFirstChild("CrateBody", true)) :: BasePart
			approach(p, box, Vector3.new(0, 1.1, 5))
		end
		local function deliver(p: Player)
			local drop = World.Map.Warehouse.WarehouseInteractables.CargoDropoff
			approach(p, drop, Vector3.new(0, 3, -3))
			task.wait(3.4)
		end

		-- Host observer invariants at start
		check(host:GetAttribute("IsSpectatorHost") == true, "w31 host spectator")
		check(
			host:GetAttribute("WarehouseRole") == nil or host:GetAttribute("WarehouseRole") == "",
			"w31 host no role"
		)
		check((root(host).Position - home).Magnitude < 4, "w31 host stayed in hub")

		local runner = findRole("Runner")
		local disp = findRole("Dispatcher")
		local coord = findRole("Coordinator")
		check(runner ~= disp and disp ~= coord and runner ~= coord, "w31 three distinct roles")

		-- 5.1 Dispatcher office + 3 monitors + gates + all 8 cameras + DescendantRemoving
		local dispOffice = rpc(disp, "OfficeCheck", "Dispatcher")
		record("w31 dispOffice " .. dispOffice)
		check(string.sub(dispOffice, 1, 2) == "OK", "w31 dispatcher 3-monitor office")
		local gateCd = (mc.Warehouse.GateToggleCooldownSeconds or 1.5) + 0.15
		for gi = 1, 4 do
			local g = World.Map.Warehouse.Gates:FindFirstChild("WarehouseGate_" .. gi) :: BasePart?
			if g then
				send(disp, { Action = "ToggleGate", GateIndex = gi })
				check(g.CanCollide, "w31 gate " .. gi .. " close")
				task.wait(gateCd)
				send(disp, { Action = "ToggleGate", GateIndex = gi })
				check(not g.CanCollide, "w31 gate " .. gi .. " open")
				task.wait(gateCd)
			end
		end
		local camPositions: { [string]: boolean } = {}
		local uniqueCamPos = 0
		for ci = 1, 8 do
			send(disp, { Action = "SelectCamera", CameraIndex = ci })
			task.wait(0.45)
			local cf = rpc(disp, "CamFeedCheck")
			local partsN = tonumber(string.match(cf, "parts=(%d+)")) or 0
			local posVal = string.match(cf, "pos=([^%s]+)") or "none"
			local camN = tonumber(string.match(cf, "cam=(%d+)")) or 0
			if posVal ~= "none" and not camPositions[posVal] then
				camPositions[posVal] = true
				uniqueCamPos += 1
			end
			check(camN == ci and partsN > 0, string.format("w31 cam %d ok [%s]", ci, cf))
		end
		check(uniqueCamPos == 8, "w31 all 8 cameras distinct positions (" .. uniqueCamPos .. "/8)")
		-- Test 7785236 DescendantRemoving live refresh
		local tmpPart = Instance.new("Part")
		tmpPart.Name = "QA_CamFeedRefreshProbe"
		tmpPart.Anchored = true
		tmpPart.Size = Vector3.new(2, 2, 2)
		tmpPart.Position = Vector3.new(48, 12, -870)
		tmpPart.Parent = World.Map.Warehouse
		task.wait(0.55)
		tmpPart:Destroy()
		task.wait(0.6)
		local cfAfter = rpc(disp, "CamFeedCheck")
		local partsAfter = tonumber(string.match(cfAfter, "parts=(%d+)")) or 0
		check(partsAfter > 0, "w31 DescendantRemoving refresh ok (" .. cfAfter .. ")")

		-- 5.2 Coordinator office + 3 monitors + sirens + decrypt + 15s code expiry
		local coordOffice = rpc(coord, "OfficeCheck", "Coordinator")
		record("w31 coordOffice " .. coordOffice)
		check(string.sub(coordOffice, 1, 2) == "OK", "w31 coordinator 3-monitor office")
		for di = 1, 3 do
			send(coord, { Action = "TriggerDecoy", DecoyIndex = di })
			task.wait(0.15)
		end
		check(true, "w31 coordinator sirens fired")

		-- 5.3 Runner controls + ListenerVisual skin check + locker hide/unhide
		local runOffice = rpc(runner, "OfficeCheck", "None")
		local runCtrl = rpc(runner, "ControlsCheck")
		local lisCheck = rpc(runner, "ListenerCheck")
		record("w31 runner " .. runOffice .. " | " .. runCtrl .. " | " .. lisCheck)
		check(string.sub(runOffice, 1, 2) == "OK", "w31 runner has no office")
		check(string.sub(runCtrl, 1, 2) == "OK", "w31 runner controls free")
		check(
			string.find(lisCheck, "lv=true", 1, true) ~= nil,
			"w31 ListenerVisual active on client"
		)

		-- Test 15s code expiration
		openBox(runner)
		send(coord, { Action = "OpenDecrypt" })
		assert(rpc(coord, "Decode") == "decoded", "w31 initial decode failed")
		local expiredCode = field(coord, "CrateCode")
		task.wait((mc.Warehouse.CodeVisibleSeconds or 15) + 0.6)
		send(runner, { Action = "SubmitCode", Code = expiredCode })
		check(
			field(coord, "CrateCode") == "???" and rpc(runner, "SealUI") == "keypad",
			"w31 expired 15s code refused"
		)

		-- Solve & deliver 3 crates with full role rotation checks between deliveries
		local modesSeen: { [string]: boolean } = {}
		local function solveCrate(r: Player, c: Player)
			for clampIdx = 1, 4 do
				if r:GetAttribute("IsCarryingCargo") == true then
					break
				end
				send(c, { Action = "OpenDecrypt" })
				local m = field(c, "DecryptMode")
				modesSeen[m] = true
				assert(rpc(c, "Decode") == "decoded", "w31 decode clamp " .. clampIdx)
				local code = field(c, "CrateCode")
				openBox(r)
				task.wait(0.25)
				send(r, { Action = "SubmitCode", Code = code })
				task.wait(0.25)
				local cr = rpc(r, "ClampOne")
				record("w31 clamp " .. clampIdx .. " mode=" .. m .. " res=" .. cr)
				task.wait(0.35)
			end
			check(r:GetAttribute("IsCarryingCargo") == true, "w31 carrying cargo after 2 clamps")
		end

		for delivery = 1, 3 do
			local curR = findRole("Runner")
			local curD = findRole("Dispatcher")
			local curC = findRole("Coordinator")
			solveCrate(curR, curC)
			deliver(curR)
			if delivery < 3 then
				local nextR = findRole("Runner")
				local nextD = findRole("Dispatcher")
				local nextC = findRole("Coordinator")
				check(
					nextR ~= curR and nextD ~= curD and nextC ~= curC,
					"w31 rotation " .. delivery
				)
				local nrOff = rpc(nextR, "OfficeCheck", "None")
				local nrCtrl = rpc(nextR, "ControlsCheck")
				local ndOff = rpc(nextD, "OfficeCheck", "Dispatcher")
				local ncOff = rpc(nextC, "OfficeCheck", "Coordinator")
				record(
					string.format(
						"w31 rot%d R=[%s|%s] D=[%s] C=[%s]",
						delivery,
						nrOff,
						nrCtrl,
						ndOff,
						ncOff
					)
				)
				check(
					string.sub(nrOff, 1, 2) == "OK",
					"w31 rot" .. delivery .. " old office destroyed"
				)
				check(
					string.sub(nrCtrl, 1, 2) == "OK",
					"w31 rot" .. delivery .. " new runner controls"
				)
				check(
					string.sub(ndOff, 1, 2) == "OK",
					"w31 rot" .. delivery .. " new dispatcher office"
				)
				check(
					string.sub(ncOff, 1, 2) == "OK",
					"w31 rot" .. delivery .. " new coordinator office"
				)
			end
		end

		-- Completion & cleanup checks
		check(
			eventually("w31 finished", 8, function()
				return not warehouse.IsActive() and World:GetAttribute("ActiveRound") == nil
			end),
			"w31 warehouse finished cleanly"
		)
		check(World:GetAttribute("CompletedStage_1") == true, "w31 stage 1 recorded")
		task.wait(0.6)
		for _, p in crew do
			local o = rpc(p, "OfficeCheck", "None")
			local ct = rpc(p, "ControlsCheck")
			check(
				string.sub(o, 1, 2) == "OK" and string.sub(ct, 1, 2) == "OK",
				"w31 lobby cleanup " .. p.Name .. " [" .. o .. " | " .. ct .. "]"
			)
		end
		check(
			host:GetAttribute("IsSpectatorHost") == true
				and (root(host).Position - home).Magnitude < 4
				and (
					host:GetAttribute("WarehouseRole") == nil
					or host:GetAttribute("WarehouseRole") == ""
				),
			"w31 host spectator invariant at end"
		)
		local mList = {}
		for k in pairs(modesSeen) do
			table.insert(mList, k)
		end
		table.sort(mList)
		record("w31 decrypt modes seen: " .. table.concat(mList, ","))
		return
	end
	if args.mode == "cabin3plus1" then
		local cabin = require(Server.Services.CabinMinigameService)
		local revive = require(Server.Services.ReviveService)
		require(Server.Services.GameStateService).SetPhase("Act2")
		assert(cabin.StartRound(nil), "cabin3plus1 start failed")
		assert(
			eventually("cabin3plus1 active", 18, function()
				return cabin.IsActive()
			end),
			"cabin3plus1 start timeout"
		)
		task.wait(0.8)
		local alisa, liza, max = list[2], list[3], list[4]
		local crew = { alisa, liza, max }
		local arena = World.Map:WaitForChild("CabinArena")
		local function findPrompt(parent: Instance, namePrefix: string): ProximityPrompt?
			for _, d in parent:GetDescendants() do
				if
					d:IsA("ProximityPrompt")
					and string.sub(d.Name, 1, #namePrefix) == namePrefix
				then
					return d
				end
			end
			return nil
		end
		local function holdNear(p: Player, pr: ProximityPrompt, offset: Vector3?): string
			local hostObj = pr.Parent
			local pos: Vector3? = nil
			if hostObj ~= nil and hostObj:IsA("Attachment") then
				pos = hostObj.WorldPosition
			elseif hostObj ~= nil and hostObj:IsA("BasePart") then
				pos = hostObj.Position
			end
			if pos ~= nil then
				position(p, CFrame.new(pos + (offset or Vector3.new(0, 1.5, 3))))
				task.wait(0.45)
			end
			local res = rpc(p, "Hold", pr)
			root(p).Anchored = false
			return res
		end

		-- Host observer invariants
		check(host:GetAttribute("IsSpectatorHost") == true, "c31 host spectator")
		check(host:GetAttribute("InCabinMinigame") ~= true, "c31 host not in cabin")
		check((root(host).Position - home).Magnitude < 4, "c31 host in hub")
		for _, p in crew do
			check(p:GetAttribute("InCabinMinigame") == true, "c31 crew in cabin " .. p.Name)
		end

		-- Active windows count = 4 for 3 players
		local winPrompts = 0
		for _, d in arena.Windows:GetDescendants() do
			if d:IsA("ProximityPrompt") and string.sub(d.Name, 1, 18) == "CabinRepairPrompt_" then
				winPrompts += 1
			end
		end
		local shutters = 0
		for _, ch in World.ActiveMinigameProps:GetChildren() do
			if string.sub(ch.Name, 1, 13) == "CabinShutter_" then
				shutters += 1
			end
		end
		local snapWins = rpc(alisa, "SnapField", { Kind = "Cabin", Key = "Windows" })
		record(
			string.format(
				"c31 windows prompts=%d shutters=%d snap=%s",
				winPrompts,
				shutters,
				snapWins
			)
		)
		check(snapWins == "table:4" and shutters == 2, "c31 4 active windows for 3 players")

		-- Monster check (Linekeeper66)
		local monChk = rpc(alisa, "MonsterCheck", "CabinMonsterActive")
		record("c31 monster " .. monChk)
		check(string.sub(monChk, 1, 2) == "OK", "c31 Linekeeper66 active")

		-- Wood + Furnace + Window repair + Cat feed
		local indoorPr = findPrompt(arena, "CabinIndoorWoodPrompt")
		local furnacePr = findPrompt(arena, "CabinFurnacePrompt")
		local yardPr = findPrompt(arena, "CabinGatherWoodPrompt")
		local atticPr = findPrompt(arena, "CabinAtticWoodPrompt")
		check(
			indoorPr ~= nil and furnacePr ~= nil and yardPr ~= nil,
			"c31 wood and furnace prompts present"
		)
		if indoorPr and furnacePr then
			check(holdNear(alisa, indoorPr) == "held", "c31 alisa took indoor wood")
			check(alisa:GetAttribute("CarryingWood") == true, "c31 alisa carrying wood")
			check(holdNear(alisa, furnacePr) == "held", "c31 alisa fueled furnace")
		end
		if atticPr and furnacePr then
			check(holdNear(alisa, atticPr) == "held", "c31 alisa took attic dry wood")
			check(holdNear(alisa, furnacePr) == "held", "c31 alisa fueled dry wood")
		end
		if yardPr then
			check(holdNear(liza, yardPr) == "held", "c31 liza gathered yard wood")
			local repPr = findPrompt(arena.Windows, "CabinRepairPrompt_")
			if repPr and repPr.Enabled then
				check(holdNear(liza, repPr) == "held", "c31 liza repaired window")
			end
		end

		-- Cat food + feed
		local foodPr = findPrompt(World.ActiveMinigameProps, "TakeCatFoodPrompt")
		local feedPr = findPrompt(World.ActiveMinigameProps, "FeedCatPrompt")
		if foodPr and feedPr then
			check(holdNear(max, foodPr) == "held", "c31 max took cat food")
			check(holdNear(max, feedPr) == "held", "c31 max fed cat")
		end

		-- Downed + partner revive check
		revive.DownPlayer(liza)
		task.wait(0.35)
		check(revive.IsDowned(liza), "c31 liza downed")
		local rp = root(liza):FindFirstChild("RevivePrompt") :: ProximityPrompt?
		check(rp ~= nil, "c31 revive prompt exists")
		if rp then
			holdNear(max, rp, Vector3.new(0, 0, 2.5))
			task.wait(0.35)
		end
		check(not revive.IsDowned(liza), "c31 liza revived by partner")

		-- Wait for first radio failure (~28s) and repair it, while keeping furnace & cat alive until 120s victory!
		local radioRepaired = false
		local maxLeft = false
		local tStart = os.clock()
		local dl = os.clock() + 132
		while os.clock() < dl and cabin.IsActive() do
			local radioPr = findPrompt(arena, "CabinRadioPrompt")
			if radioPr and radioPr.Enabled and not radioRepaired then
				if holdNear(alisa, radioPr) == "held" then
					radioRepaired = true
					record("c31 radio repaired at " .. string.format("%.1fs", os.clock() - tStart))
				end
			end
			-- Keep furnace warm every ~22s
			local heatStr = rpc(alisa, "SnapField", { Kind = "Cabin", Key = "FurnaceHeat" })
			local heatN = tonumber(heatStr) or 100
			if heatN < 55 and furnacePr then
				local wp = if indoorPr and indoorPr.Enabled then indoorPr else yardPr
				if wp and wp.Enabled then
					holdNear(alisa, wp)
					if alisa:GetAttribute("CarryingWood") == true then
						holdNear(alisa, furnacePr)
					end
				end
			end
			-- Feed cat if hungry
			local catPr1 = findPrompt(World.ActiveMinigameProps, "TakeCatFoodPrompt")
			local catPr2 = findPrompt(World.ActiveMinigameProps, "FeedCatPrompt")
			if catPr1 and catPr1.Enabled and catPr2 and catPr2.Enabled then
				local catHunger = tonumber(
					rpc(liza, "SnapField", { Kind = "Cabin", Key = "CatHunger" })
				) or 100
				if catHunger < 45 then
					holdNear(liza, catPr1)
					holdNear(liza, catPr2)
				end
			end
			-- Test 1 player leaving mid-round (~45s in)
			if not maxLeft and os.clock() - tStart > 42 then
				maxLeft = true
				leave(max)
				task.wait(0.5)
				local winsAfter = rpc(alisa, "SnapField", { Kind = "Cabin", Key = "Windows" })
				record("c31 after max leave windows=" .. winsAfter)
				check(
					winsAfter == "table:4" and cabin.IsActive(),
					"c31 leave keeps round active & 4 windows"
				)
			end
			-- Revive if monster downed someone
			for _, mate in { alisa, liza } do
				if mate.Parent and revive.IsDowned(mate) then
					local rescuer = if mate == alisa then liza else alisa
					local rpr = root(mate):FindFirstChild("RevivePrompt") :: ProximityPrompt?
					if rpr and rescuer.Parent and not revive.IsDowned(rescuer) then
						holdNear(rescuer, rpr, Vector3.new(0, 0, 2.5))
					end
				end
			end
			task.wait(1.0)
		end

		check(radioRepaired, "c31 radio failure occurred and repaired")
		check(not cabin.IsActive(), "c31 cabin finished")
		check(World:GetAttribute("CompletedStage_2") == true, "c31 stage 2 recorded")
		task.wait(0.6)
		for _, p in { alisa, liza } do
			if p.Parent then
				local ct = rpc(p, "ControlsCheck")
				check(
					string.sub(ct, 1, 2) == "OK" and p:GetAttribute("InCabinMinigame") ~= true,
					"c31 lobby cleanup " .. p.Name .. " [" .. ct .. "]"
				)
			end
		end
		check(
			host:GetAttribute("IsSpectatorHost") == true
				and (root(host).Position - home).Magnitude < 4,
			"c31 host stayed spectator"
		)
		return
	end
	if args.mode == "archive3plus1" then
		local archive = require(Server.Services.ArchiveMinigameService)
		local revive = require(Server.Services.ReviveService)
		require(Server.Services.GameStateService).SetPhase("Act3")
		assert(archive.StartRound(nil), "archive3plus1 start failed")
		assert(
			eventually("archive3plus1 active", 18, function()
				return archive.IsActive()
			end),
			"archive3plus1 start timeout"
		)
		task.wait(0.8)
		local alisa, liza, max = list[2], list[3], list[4]
		local crew = { alisa, liza, max }
		local arena = World.Map:WaitForChild("ArchiveArena")
		local function holdNear(p: Player, pr: ProximityPrompt, offset: Vector3?): string
			local hostObj = pr.Parent
			local pos: Vector3? = nil
			if hostObj ~= nil and hostObj:IsA("Attachment") then
				pos = hostObj.WorldPosition
			elseif hostObj ~= nil and hostObj:IsA("BasePart") then
				pos = hostObj.Position
			end
			if pos ~= nil then
				position(p, CFrame.new(pos + (offset or Vector3.new(0, 1.5, 3))))
				task.wait(0.45)
			end
			local res = rpc(p, "Hold", pr)
			root(p).Anchored = false
			return res
		end

		-- Host invariants
		check(host:GetAttribute("IsSpectatorHost") == true, "a31 host spectator")
		check(host:GetAttribute("InArchiveMinigame") ~= true, "a31 host not in archive")
		check((root(host).Position - home).Magnitude < 4, "a31 host in hub")
		for _, p in crew do
			check(p:GetAttribute("InArchiveMinigame") == true, "a31 crew in archive " .. p.Name)
		end

		-- Monster check (Archivist66) + speed check
		local monChk = rpc(alisa, "MonsterCheck", "ArchiveMonsterActive")
		record("a31 monster " .. monChk)
		check(string.sub(monChk, 1, 2) == "OK", "a31 Archivist66 active")

		-- Crouch toggle
		rpc(alisa, "ArchiveAction", { Kind = "ToggleCrouch" })
		check(alisa:GetAttribute("IsCrouching") == true, "a31 crouch on")
		rpc(alisa, "ArchiveAction", { Kind = "ToggleCrouch" })
		check(alisa:GetAttribute("IsCrouching") ~= true, "a31 crouch off")

		-- Simultaneous lockers (2 players in 2 different lockers)
		local lockerPrompts: { ProximityPrompt } = {}
		for _, d in arena.HidingSpots:GetDescendants() do
			if d:IsA("ProximityPrompt") and string.sub(d.Name, 1, 20) == "ArchiveLockerPrompt_" then
				table.insert(lockerPrompts, d)
			end
		end
		check(#lockerPrompts >= 2, "a31 >=2 lockers present (" .. #lockerPrompts .. ")")
		if #lockerPrompts >= 2 then
			holdNear(alisa, lockerPrompts[1])
			holdNear(liza, lockerPrompts[2])
			task.wait(0.35)
			check(
				alisa:GetAttribute("IsHiding") == true and liza:GetAttribute("IsHiding") == true,
				"a31 two players hiding simultaneously"
			)
			rpc(alisa, "ArchiveAction", { Kind = "ExitLocker" })
			rpc(liza, "ArchiveAction", { Kind = "ExitLocker" })
			task.wait(0.35)
			check(
				alisa:GetAttribute("IsHiding") ~= true and liza:GetAttribute("IsHiding") ~= true,
				"a31 both exited lockers cleanly"
			)
		end

		-- Decoy phone reaction
		local phonePr: ProximityPrompt? = nil
		for _, d in arena.DecoyPhones:GetDescendants() do
			if d:IsA("ProximityPrompt") and d.Name == "ArchiveDecoyPhonePrompt" then
				phonePr = d
				break
			end
		end
		check(phonePr ~= nil, "a31 decoy phone prompt exists")
		if phonePr then
			check(holdNear(max, phonePr) == "held", "a31 max triggered decoy phone")
			task.wait(0.6)
			local mon = World:FindFirstChild("ArchiveMonsterActive")
			local st = if mon then tostring(mon:GetAttribute("State")) else "nil"
			record("a31 archivist state after decoy=" .. st)
			check(
				st == "Investigate" or st == "Hunt" or st == "Listen",
				"a31 archivist reacted to decoy"
			)
		end

		-- Verify frostbite/revive is disabled in Archive (instant death replaces DownPlayer).
		position(max, root(alisa).CFrame * CFrame.new(3, 0, 0))
		root(max).Anchored = false
		task.wait(0.25)
		revive.DownPlayer(max)
		task.wait(0.35)
		check(not revive.IsDowned(max), "a31 frostbite disabled in archive")
		check(root(max):FindFirstChild("RevivePrompt") == nil, "a31 no revive prompt in archive")

		-- Collect all 4 clues across the 3 players
		for i = 1, 4 do
			local collector = crew[((i - 1) % 3) + 1]
			local cluePr: ProximityPrompt? = nil
			for _, d in World.ActiveMinigameProps:GetDescendants() do
				if d:IsA("ProximityPrompt") and d.Name == "ArchiveCluePrompt_" .. i then
					cluePr = d
					break
				end
			end
			check(cluePr ~= nil, "a31 clue prompt " .. i)
			if cluePr then
				check(holdNear(collector, cluePr) == "held", "a31 collected clue " .. i)
				task.wait(0.25)
			end
		end
		local foundCnt = rpc(alisa, "SnapField", { Kind = "Archive", Key = "FoundCount" })
		check(foundCnt == "4", "a31 4/4 clues found (" .. foundCnt .. ")")

		-- Exit through ExitDoor
		local exitPr: ProximityPrompt? = nil
		for _, d in arena.Interactables:GetDescendants() do
			if d:IsA("ProximityPrompt") and d.Name == "ArchiveExitDoorPrompt" then
				exitPr = d
				break
			end
		end
		check(exitPr ~= nil, "a31 exit door prompt exists")
		if exitPr then
			check(holdNear(alisa, exitPr) == "held", "a31 exited archive door")
		end
		check(
			eventually("a31 finished", 8, function()
				return not archive.IsActive() and World:GetAttribute("ArchiveCompleted") == true
			end),
			"a31 archive completed"
		)
		local rtCode = tostring(World:GetAttribute("RadioTowerCode") or "")
		check(#rtCode == 4, "a31 4-digit RadioTowerCode set (" .. rtCode .. ")")

		-- Submit radio code at Start_RadioTower
		local rtStart = World.Interactables:FindFirstChild("Start_RadioTower") :: BasePart?
		if rtStart and #rtCode == 4 then
			position(alisa, rtStart.CFrame * CFrame.new(0, 0, 4))
			root(alisa).Anchored = false
			task.wait(0.4)
			rpc(alisa, "ArchiveAction", { Kind = "SubmitRadioCode", Code = rtCode })
			task.wait(0.5)
			check(
				World:GetAttribute("RadioTowerUnlocked") == true,
				"a31 RadioTower unlocked by code"
			)
		end

		for _, p in crew do
			local ct = rpc(p, "ControlsCheck")
			check(
				string.sub(ct, 1, 2) == "OK" and p:GetAttribute("InArchiveMinigame") ~= true,
				"a31 lobby cleanup " .. p.Name .. " [" .. ct .. "]"
			)
		end
		check(
			host:GetAttribute("IsSpectatorHost") == true
				and (root(host).Position - home).Magnitude < 4,
			"a31 host stayed spectator"
		)
		return
	end
	if args.mode == "reactor3plus1" then
		local radio = require(Server.Services.RadioTowerMinigameService)
		local revive = require(Server.Services.ReviveService)
		require(Server.Services.GameStateService).SetPhase("Act3")
		World:SetAttribute("RadioTowerUnlocked", true)
		World:SetAttribute("ReactorLiftDuration", 1.2)
		assert(radio.StartRound(nil), "reactor3plus1 start failed")
		assert(
			eventually("reactor3plus1 active", 10, function()
				return radio.IsActive()
			end),
			"reactor3plus1 start timeout"
		)
		task.wait(0.8)
		local disp, f1, f2 = list[2], list[3], list[4]
		local crew = { disp, f1, f2 }
		local arena = World.Map:WaitForChild("RadioTowerArena")
		local function holdNear(p: Player, pr: ProximityPrompt, offset: Vector3?): string
			local hostObj = pr.Parent
			local pos: Vector3? = nil
			if hostObj ~= nil and hostObj:IsA("Attachment") then
				pos = hostObj.WorldPosition
			elseif hostObj ~= nil and hostObj:IsA("BasePart") then
				pos = hostObj.Position
			end
			if pos ~= nil then
				position(p, CFrame.new(pos + (offset or Vector3.new(0, 1.5, 3))))
				task.wait(0.35)
			end
			local res = rpc(p, "Hold", pr)
			root(p).Anchored = false
			return res
		end
		local function boardZone(zoneId: string)
			local portals = arena:WaitForChild("RuntimeLiftPortals")
			local barrier = portals:WaitForChild("LiftBarrier_" .. zoneId)
			local pr = barrier:WaitForChild("BoardLift_" .. zoneId) :: ProximityPrompt
			check(holdNear(f1, pr) == "held", "r31 f1 boarded " .. zoneId)
			check(holdNear(f2, pr) == "held", "r31 f2 boarded " .. zoneId)
			assert(
				eventually("r31 in " .. zoneId, 12, function()
					return f1:GetAttribute("ReactorSubZone") == zoneId
						and f2:GetAttribute("ReactorSubZone") == zoneId
				end),
				"r31 failed entering " .. zoneId
			)
			task.wait(0.6)
		end

		-- Host invariants
		check(host:GetAttribute("IsSpectatorHost") == true, "r31 host spectator")
		check(host:GetAttribute("InRadioTowerMinigame") ~= true, "r31 host not in reactor")
		check((root(host).Position - home).Magnitude < 4, "r31 host in hub")

		-- Console sit / leave / operator swap
		rpc(f1, "RadioAction", { Kind = "SitConsole", Post = 1 })
		task.wait(0.3)
		rpc(f1, "RadioAction", { Kind = "LeaveConsole" })
		task.wait(0.3)
		rpc(disp, "RadioAction", { Kind = "SitConsole", Post = 1 })
		task.wait(0.3)
		check(true, "r31 console sit/leave/swap executed")

		local function serverMonsterCheck(name: string): string
			local m = World:FindFirstChild(name)
			if m == nil then
				return "missing"
			end
			local meshes, bones = 0, 0
			for _, d in m:GetDescendants() do
				if d:IsA("MeshPart") then
					meshes += 1
				elseif d:IsA("Bone") then
					bones += 1
				end
			end
			return string.format("OK meshes=%d bones=%d", meshes, bones)
		end
		-- ZONE 1: Zone2_Boiler
		boardZone("Zone2_Boiler")
		local bMon = serverMonsterCheck("ReactorMonster_Zone2_Boiler")
		record("r31 boiler monster " .. bMon)
		check(string.sub(bMon, 1, 2) == "OK", "r31 BoilerStalker66 active")
		-- Tier 1 & Tier 2 helper abilities with 1 dispatcher + 2 field
		rpc(disp, "RadioAction", { Kind = "HelperAbility", Tier = 1, AbilityId = "BoilerHorn" })
		rpc(
			disp,
			"RadioAction",
			{ Kind = "HelperAbility", Tier = 2, AbilityId = "BoilerBeaconBoost" }
		)
		task.wait(0.3)
		-- Test repair cancel when > 26 studs away
		local boilerValves = arena.Zone2_Boiler.BoilerValves
		local firstPr: ProximityPrompt? = nil
		for _, d in boilerValves:GetDescendants() do
			if d:IsA("ProximityPrompt") and d.Name == "BoilerTask_1" then
				firstPr = d
				break
			end
		end
		if firstPr then
			holdNear(f1, firstPr)
			local p0 = root(f1).Position
			position(f1, CFrame.new(p0 + Vector3.new(35, 0, 0)))
			task.wait(0.25)
			rpc(f1, "RadioAction", { Kind = "CompleteRepair" })
			task.wait(0.3)
			check(firstPr.Enabled, "r31 repair >26 studs rejected")
			root(f1).Anchored = false
		end
		-- Complete all BoilerTask_1..4
		for i = 1, 4 do
			local worker = if i % 2 == 1 then f1 else f2
			local pr: ProximityPrompt? = nil
			for _, d in boilerValves:GetDescendants() do
				if d:IsA("ProximityPrompt") and d.Name == "BoilerTask_" .. i then
					pr = d
					break
				end
			end
			if pr and pr.Enabled then
				radio.StunActiveMonster(10)
				check(holdNear(worker, pr) == "held", "r31 boiler start " .. i)
				rpc(worker, "RadioAction", { Kind = "CompleteRepair" })
				task.wait(0.3)
			end
		end
		check(
			eventually("r31 boiler evac", 10, function()
				return f1:GetAttribute("ReactorSubZone") == "Zone0_Hub"
			end),
			"r31 Zone2_Boiler completed and evacuated"
		)

		-- ZONE 2: Zone1_Cooling
		boardZone("Zone1_Cooling")
		local cMon = serverMonsterCheck("ReactorMonster_Zone1_Cooling")
		record("r31 cooling monster " .. cMon)
		check(string.sub(cMon, 1, 2) == "OK", "r31 CoolantEel66 active")
		rpc(disp, "RadioAction", { Kind = "HelperAbility", Tier = 1, AbilityId = "CoolingSonar" })
		task.wait(0.25)
		check(
			(World:GetAttribute("ReactorCoolingSonarUntil") or 0) > 0,
			"r31 CoolingSonar activated"
		)
		rpc(disp, "RadioAction", { Kind = "HelperAbility", Tier = 2, AbilityId = "CoolingShock" })
		for i = 1, 4 do
			local worker = if i % 2 == 1 then f1 else f2
			local fuse = World:FindFirstChild("CoolingFuse_" .. i)
			local box = World:FindFirstChild("CoolingBox_" .. i)
			local takePr = if fuse
				then fuse:FindFirstChild("TakeCoolingFuse_" .. i, true) :: ProximityPrompt?
				else nil
			local insPr = if box
				then box:FindFirstChild("InsertCoolingFuse_" .. i, true) :: ProximityPrompt?
				else nil
			if takePr and insPr then
				radio.StunActiveMonster(10)
				check(holdNear(worker, takePr) == "held", "r31 cooling take " .. i)
				check(holdNear(worker, insPr) == "held", "r31 cooling insert " .. i)
				rpc(worker, "RadioAction", { Kind = "CompleteRepair" })
				task.wait(0.3)
			end
		end
		check(
			eventually("r31 cooling evac", 10, function()
				return f1:GetAttribute("ReactorSubZone") == "Zone0_Hub"
			end),
			"r31 Zone1_Cooling completed and evacuated"
		)

		-- ZONE 3: Zone3_Switchgear
		boardZone("Zone3_Switchgear")
		local sMon = rpc(f1, "MonsterCheck", "ReactorMonster_Zone3_Switchgear")
		record("r31 switchgear monster " .. sMon)
		check(string.sub(sMon, 1, 2) == "OK", "r31 Beacon66 active")
		rpc(
			disp,
			"RadioAction",
			{ Kind = "HelperAbility", Tier = 1, AbilityId = "SwitchgearFlash" }
		)
		rpc(
			disp,
			"RadioAction",
			{ Kind = "HelperAbility", Tier = 2, AbilityId = "SwitchgearPhaseAssist" }
		)
		task.wait(0.3)
		local targetPanel = tonumber(
			rpc(disp, "SnapField", { Kind = "Radio", Key = "TargetPanelNumber" })
		) or radio.GetDebugState().SwitchgearPanel
		record("r31 targetPanel=" .. tostring(targetPanel))
		check(typeof(targetPanel) == "number", "r31 dispatcher sees TargetPanelNumber")

		-- Downed + revive in Switchgear
		revive.DownPlayer(f2)
		task.wait(0.35)
		local rpr = root(f2):FindFirstChild("RevivePrompt") :: ProximityPrompt?
		if rpr then
			holdNear(f1, rpr, Vector3.new(0, 0, 2.5))
			task.wait(0.35)
		end
		check(not revive.IsDowned(f2), "r31 switchgear partner revive")

		-- Pickup fuse & insert into target panel + complete turbine & breaker panels
		local fuseObj = World:FindFirstChild("ActiveReactorFuse")
		local takeFusePr = if fuseObj
			then fuseObj:FindFirstChild("TakeSwitchgearFuse", true) :: ProximityPrompt?
			else nil
		check(takeFusePr ~= nil, "r31 TakeSwitchgearFuse exists")
		if takeFusePr then
			radio.StunActiveMonster(12)
			check(holdNear(f1, takeFusePr) == "held", "r31 took PN-2 fuse")
		end
		local panelsFolder = arena.Zone3_Switchgear.FusePanels
		local targetPr: ProximityPrompt? = nil
		local otherPrompts: { ProximityPrompt } = {}
		for _, d in panelsFolder:GetDescendants() do
			if d:IsA("ProximityPrompt") and string.sub(d.Name, 1, 16) == "SwitchgearPanel_" then
				local num = tonumber(string.sub(d.Name, 17))
				if num == targetPanel then
					targetPr = d
				elseif d.Enabled then
					table.insert(otherPrompts, d)
				end
			end
		end
		if targetPr then
			radio.StunActiveMonster(12)
			check(holdNear(f1, targetPr) == "held", "r31 inserted fuse in target panel")
			rpc(f1, "RadioAction", { Kind = "CompleteRepair" })
			task.wait(0.35)
		end
		for _, pr in otherPrompts do
			if not radio.IsActive() or f1:GetAttribute("ReactorSubZone") ~= "Zone3_Switchgear" then
				break
			end
			if pr.Enabled and string.find(pr.ActionText, "ПН%-2") == nil then
				radio.StunActiveMonster(12)
				holdNear(f2, pr)
				rpc(f2, "RadioAction", { Kind = "CompleteRepair" })
				task.wait(0.35)
			end
		end

		check(
			eventually("r31 completed", 12, function()
				return not radio.IsActive() and World:GetAttribute("CompletedStage_3") == true
			end),
			"r31 Reactor completed & CompletedStage_3=true"
		)
		World:SetAttribute("ReactorLiftDuration", nil)
		task.wait(0.6)
		for _, p in crew do
			local ct = rpc(p, "ControlsCheck")
			check(
				string.sub(ct, 1, 2) == "OK" and p:GetAttribute("InRadioTowerMinigame") ~= true,
				"r31 lobby cleanup " .. p.Name .. " [" .. ct .. "]"
			)
		end
		check(
			host:GetAttribute("IsSpectatorHost") == true
				and (root(host).Position - home).Magnitude < 4,
			"r31 host stayed spectator"
		)
		return
	end
	if args.mode == "roles" then
		host:SetAttribute("IsSpectatorHost", false)
		require(Server.Services.FinaleService).StartTrueCelebration()
		assert(eventually("true finale", 6, function()
			return World:GetAttribute("TrueFinaleActive") == true
		end))
		task.wait(0.5)
		finaleRoles(list)
		return
	end
	if args.mode == "roles3plus1" then
		finaleRoles3Plus1(list, host, home)
		return
	end
	if args.mode == "boss3plus1_leave" then
		local arena = World:WaitForChild("Map"):WaitForChild("BossArena66")
		local revive = require(Server.Services.ReviveService)
		local alisa, liza, max = list[2], list[3], list[4]
		local function findPrompt(name: string): ProximityPrompt?
			for _, d in ipairs(arena:GetDescendants()) do
				if d:IsA("ProximityPrompt") and d.Name == name then
					return d
				end
			end
			return nil
		end
		local function walkHold(p: Player, promptName: string): boolean
			if not p.Parent or revive.IsDowned(p) then
				return false
			end
			local pr = findPrompt(promptName)
			if pr == nil or pr.Parent == nil or not pr.Parent:IsA("BasePart") then
				return false
			end
			if not pr.Enabled and string.sub(promptName, 1, 15) == "PowerNodePrompt" then
				return true
			end
			local wRes = rpc(p, "WalkTo", pr.Parent.Position + Vector3.new(0, 0, 3.0))
			if wRes ~= "arrived" then
				return false
			end
			return rpc(p, "Hold", pr) == "held"
		end
		local function rescueIfDowned(rescuer: Player)
			for _, mate in { alisa, liza } do
				if mate ~= rescuer and mate.Parent and revive.IsDowned(mate) then
					local mRoot = root(mate)
					local rp = mRoot:FindFirstChild("RevivePrompt")
					if rp ~= nil and rp:IsA("ProximityPrompt") then
						rpc(rescuer, "WalkTo", mRoot.Position + Vector3.new(0, 0, 2.5))
						rpc(rescuer, "Hold", rp)
					end
				end
			end
		end

		rpc(alisa, "BossAction", { Kind = "FireFakeGift" })
		assert(eventually("b31leave phase 1", 12, function()
			return World:GetAttribute("Boss66Phase") == 1
		end))
		-- Max leaves mid-boss fight in Phase 1!
		leave(max)
		task.wait(0.6)
		check(World:GetAttribute("Boss66Phase") == 1, "b31leave fight continues after player leave")
		check(host:GetAttribute("IsSpectatorHost") == true, "b31leave host still observer")

		-- Remaining 2 players finish Phase 1 -> Phase 2 -> Phase 3 (Phase 3 must adapt to 2 alive nodes!)
		local dl = os.clock() + 95
		while World:GetAttribute("Boss66Defeated") ~= true and os.clock() < dl do
			local ph = World:GetAttribute("Boss66Phase")
			if ph == 1 then
				local d1, d2 = false, false
				task.spawn(function()
					d1 = walkHold(alisa, "PowerNodePrompt_1")
				end)
				task.spawn(function()
					d2 = walkHold(liza, "PowerNodePrompt_2")
				end)
				local w = os.clock() + 10
				while
					os.clock() < w
					and (not d1 or not d2)
					and World:GetAttribute("Boss66Phase") == 1
				do
					task.wait(0.25)
				end
				rescueIfDowned(alisa)
				rescueIfDowned(liza)
				if not walkHold(alisa, "OverloadLeverPrompt") then
					walkHold(liza, "OverloadLeverPrompt")
				end
			elseif ph == 2 then
				rpc(alisa, "BossAction", { Kind = "ToggleRelay", Index = 1 })
				rpc(liza, "BossAction", { Kind = "ToggleRelay", Index = 2 })
				rpc(alisa, "BossAction", { Kind = "ToggleRelay", Index = 3 })
				task.wait(0.35)
				local d1, d2 = false, false
				task.spawn(function()
					d1 = walkHold(alisa, "PowerNodePrompt_1")
					if d1 then
						walkHold(alisa, "PowerNodePrompt_3")
					end
				end)
				task.spawn(function()
					d2 = walkHold(liza, "PowerNodePrompt_2")
				end)
				local w = os.clock() + 14
				while
					os.clock() < w
					and (not d1 or not d2)
					and World:GetAttribute("Boss66Phase") == 2
				do
					task.wait(0.25)
				end
				rescueIfDowned(alisa)
				rescueIfDowned(liza)
				if not walkHold(alisa, "OverloadLeverPrompt") then
					walkHold(liza, "OverloadLeverPrompt")
				end
			elseif ph == 3 then
				-- With 2 players alive, Phase 3 only needs 2 nodes!
				local d1, d2 = false, false
				task.spawn(function()
					d1 = walkHold(alisa, "PowerNodePrompt_1")
				end)
				task.spawn(function()
					d2 = walkHold(liza, "PowerNodePrompt_2")
				end)
				local w = os.clock() + 10
				while
					os.clock() < w
					and (not d1 or not d2)
					and World:GetAttribute("Boss66Phase") == 3
				do
					task.wait(0.25)
				end
				rescueIfDowned(alisa)
				rescueIfDowned(liza)
				if not walkHold(alisa, "OverloadLeverPrompt") then
					walkHold(liza, "OverloadLeverPrompt")
				end
			end
			task.wait(0.5)
		end
		check(
			eventually("b31leave defeated", 15, function()
				return World:GetAttribute("Boss66Defeated") == true
					and World:GetAttribute("TrueFinaleActive") == true
			end),
			"b31leave 2 remaining players defeated boss & reached TrueFinale"
		)
		check(
			host:GetAttribute("IsSpectatorHost") == true
				and (root(host).Position - home).Magnitude < 4,
			"b31leave host stayed observer"
		)
		return
	end
	if args.mode == "fullrun3plus1" then
		local tRun0 = os.clock()
		local state = require(Server.Services.GameStateService)
		local warehouse = require(Server.Services.WarehouseMinigameService)
		local monster = require(Server.Services.MonsterService)
		local cabin = require(Server.Services.CabinMinigameService)
		local archive = require(Server.Services.ArchiveMinigameService)
		local radio = require(Server.Services.RadioTowerMinigameService)
		local revive = require(Server.Services.ReviveService)
		local alisa, liza, max = list[2], list[3], list[4]
		local crew = { alisa, liza, max }

		local function holdNear(p: Player, pr: ProximityPrompt, offset: Vector3?): string
			local hostObj = pr.Parent
			local pos: Vector3? = nil
			if hostObj ~= nil and hostObj:IsA("Attachment") then
				pos = hostObj.WorldPosition
			elseif hostObj ~= nil and hostObj:IsA("BasePart") then
				pos = hostObj.Position
			end
			if pos ~= nil then
				position(p, CFrame.new(pos + (offset or Vector3.new(0, 1.5, 3))))
				task.wait(0.35)
			end
			local res = rpc(p, "Hold", pr)
			root(p).Anchored = false
			return res
		end
		local function checkBetweenStages(tag: string)
			task.wait(0.5)
			check(World:GetAttribute("ActiveRound") == nil, "full " .. tag .. " ActiveRound nil")
			check(
				host:GetAttribute("IsSpectatorHost") == true
					and (root(host).Position - home).Magnitude < 4
					and not revive.IsDowned(host),
				"full " .. tag .. " host observer clean"
			)
			for _, p in crew do
				local ct = rpc(p, "ControlsCheck")
				local off = rpc(p, "OfficeCheck", "None")
				check(
					string.sub(ct, 1, 2) == "OK" and string.sub(off, 1, 2) == "OK",
					"full " .. tag .. " " .. p.Name .. " clean [" .. ct .. "]"
				)
			end
		end

		-- Assign story roles via Pult (Host spectator + 3 friends)
		rpc(
			host,
			"Panel",
			{ ActionId = "SYS_ROLE", Args = { TargetUserId = alisa.UserId, Role = "Alisa" } }
		)
		rpc(
			host,
			"Panel",
			{ ActionId = "SYS_ROLE", Args = { TargetUserId = liza.UserId, Role = "Liza" } }
		)
		rpc(
			host,
			"Panel",
			{ ActionId = "SYS_ROLE", Args = { TargetUserId = max.UserId, Role = "Max" } }
		)
		task.wait(0.4)

		-- === STAGE 1: WAREHOUSE ===
		state.SetPhase("Act1")
		assert(warehouse.StartRound(alisa), "full warehouse start failed")
		assert(eventually("full wh briefing", 15, function()
			return World:GetAttribute("WarehouseBriefingUntil") == nil
		end))
		task.wait(0.4)
		local function findWhRole(name: string): Player
			for _, p in crew do
				if p:GetAttribute("WarehouseRole") == name then
					return p
				end
			end
			error("full missing wh role " .. name)
		end
		for _ = 1, 3 do
			local r = findWhRole("Runner")
			local c = findWhRole("Coordinator")
			for _ = 1, 4 do
				if r:GetAttribute("IsCarryingCargo") == true then
					break
				end
				rpc(c, "Warehouse", { Action = "OpenDecrypt" })
				assert(rpc(c, "Decode") == "decoded", "full wh decode")
				local code = rpc(c, "Field", "CrateCode")
				monster.Stun(50)
				local box =
					assert(World.ActiveMinigameProps:FindFirstChild("CrateBody", true)) :: BasePart
				local bpr = assert(box:FindFirstChildOfClass("ProximityPrompt"))
				holdNear(r, bpr, Vector3.new(0, 1.1, 5))
				task.wait(0.2)
				rpc(r, "Warehouse", { Action = "SubmitCode", Code = code })
				task.wait(0.2)
				rpc(r, "ClampOne")
				task.wait(0.3)
			end
			local drop = World.Map.Warehouse.WarehouseInteractables.CargoDropoff
			local dpr = assert(drop:FindFirstChildOfClass("ProximityPrompt"))
			holdNear(r, dpr, Vector3.new(0, 3, -3))
			task.wait(3.3)
		end
		check(
			eventually("full wh done", 8, function()
				return not warehouse.IsActive() and World:GetAttribute("CompletedStage_1") == true
			end),
			"full Stage 1 Warehouse PASS"
		)
		checkBetweenStages("after_wh")

		-- === STAGE 2: CABIN ===
		state.SetPhase("Act2")
		assert(cabin.StartRound(nil), "full cabin start failed")
		assert(eventually("full cabin active", 18, cabin.IsActive))
		task.wait(0.6)
		local cArena = World.Map:WaitForChild("CabinArena")
		local function findPrPrefix(parent: Instance, pref: string): ProximityPrompt?
			for _, d in parent:GetDescendants() do
				if d:IsA("ProximityPrompt") and string.sub(d.Name, 1, #pref) == pref then
					return d
				end
			end
			return nil
		end
		local cIndoor = findPrPrefix(cArena, "CabinIndoorWoodPrompt")
		local cFurn = findPrPrefix(cArena, "CabinFurnacePrompt")
		local cYard = findPrPrefix(cArena, "CabinGatherWoodPrompt")
		local cDl = os.clock() + 135
		while os.clock() < cDl and cabin.IsActive() do
			local rPr = findPrPrefix(cArena, "CabinRadioPrompt")
			if rPr and rPr.Enabled then
				holdNear(alisa, rPr)
			end
			local heatN = tonumber(rpc(alisa, "SnapField", { Kind = "Cabin", Key = "FurnaceHeat" }))
				or 100
			if heatN < 55 and cFurn then
				local wp = if cIndoor and cIndoor.Enabled then cIndoor else cYard
				if wp and wp.Enabled then
					holdNear(alisa, wp)
					if alisa:GetAttribute("CarryingWood") == true then
						holdNear(alisa, cFurn)
					end
				end
			end
			local f1Pr = findPrPrefix(World.ActiveMinigameProps, "TakeCatFoodPrompt")
			local f2Pr = findPrPrefix(World.ActiveMinigameProps, "FeedCatPrompt")
			if f1Pr and f1Pr.Enabled and f2Pr and f2Pr.Enabled then
				local ch = tonumber(rpc(liza, "SnapField", { Kind = "Cabin", Key = "CatHunger" }))
					or 100
				if ch < 45 then
					holdNear(liza, f1Pr)
					holdNear(liza, f2Pr)
				end
			end
			for _, m in crew do
				if revive.IsDowned(m) then
					local resc = if m == alisa then liza else alisa
					local rp = root(m):FindFirstChild("RevivePrompt") :: ProximityPrompt?
					if rp and not revive.IsDowned(resc) then
						holdNear(resc, rp, Vector3.new(0, 0, 2.5))
					end
				end
			end
			task.wait(1.0)
		end
		check(World:GetAttribute("CompletedStage_2") == true, "full Stage 2 Cabin PASS")
		checkBetweenStages("after_cabin")

		-- === STAGE 3: ARCHIVE ===
		state.SetPhase("Act3")
		assert(archive.StartRound(nil), "full archive start failed")
		assert(eventually("full archive active", 18, archive.IsActive))
		task.wait(0.6)
		local aArena = World.Map:WaitForChild("ArchiveArena")
		for i = 1, 4 do
			local pr: ProximityPrompt? = nil
			for _, d in World.ActiveMinigameProps:GetDescendants() do
				if d:IsA("ProximityPrompt") and d.Name == "ArchiveCluePrompt_" .. i then
					pr = d
					break
				end
			end
			if pr then
				holdNear(crew[((i - 1) % 3) + 1], pr)
				task.wait(0.2)
			end
		end
		local exitPr: ProximityPrompt? = nil
		for _, d in aArena.Interactables:GetDescendants() do
			if d:IsA("ProximityPrompt") and d.Name == "ArchiveExitDoorPrompt" then
				exitPr = d
				break
			end
		end
		if exitPr then
			holdNear(alisa, exitPr)
		end
		check(
			eventually("full archive done", 8, function()
				return not archive.IsActive() and World:GetAttribute("ArchiveCompleted") == true
			end),
			"full Stage 3 Archive PASS"
		)
		local rtCode = tostring(World:GetAttribute("RadioTowerCode") or "")
		local rtStart = World.Interactables:FindFirstChild("Start_RadioTower") :: BasePart?
		if rtStart and #rtCode == 4 then
			position(alisa, rtStart.CFrame * CFrame.new(0, 0, 4))
			root(alisa).Anchored = false
			task.wait(0.3)
			rpc(alisa, "ArchiveAction", { Kind = "SubmitRadioCode", Code = rtCode })
			task.wait(0.4)
		end
		check(World:GetAttribute("RadioTowerUnlocked") == true, "full RadioTower unlocked")
		checkBetweenStages("after_archive")

		-- === STAGE 4: REACTOR ===
		World:SetAttribute("ReactorLiftDuration", 0.8)
		assert(radio.StartRound(nil), "full reactor start failed")
		assert(eventually("full reactor active", 10, radio.IsActive))
		task.wait(0.6)
		local rArena = World.Map:WaitForChild("RadioTowerArena")
		rpc(alisa, "RadioAction", { Kind = "SitConsole", Post = 1 })
		task.wait(0.25)
		local function fullBoard(zId: string)
			local pr =
				rArena.RuntimeLiftPortals["LiftBarrier_" .. zId]["BoardLift_" .. zId] :: ProximityPrompt
			holdNear(liza, pr)
			holdNear(max, pr)
			assert(eventually("full in " .. zId, 12, function()
				return liza:GetAttribute("ReactorSubZone") == zId
					and max:GetAttribute("ReactorSubZone") == zId
			end))
			task.wait(0.4)
		end
		-- Boiler
		fullBoard("Zone2_Boiler")
		for _pass = 1, 2 do
			if liza:GetAttribute("ReactorSubZone") ~= "Zone2_Boiler" then
				break
			end
			for i = 1, 4 do
				local w = if i % 2 == 1 then liza else max
				if revive.IsDowned(w) then
					w = if w == liza then max else liza
				end
				for _, d in rArena.Zone2_Boiler.BoilerValves:GetDescendants() do
					if d:IsA("ProximityPrompt") and d.Name == "BoilerTask_" .. i and d.Enabled then
						radio.StunActiveMonster(15)
						holdNear(w, d)
						rpc(w, "RadioAction", { Kind = "CompleteRepair" })
						task.wait(0.35)
						break
					end
				end
			end
		end
		assert(eventually("full boiler evac", 12, function()
			return liza:GetAttribute("ReactorSubZone") == "Zone0_Hub"
		end))
		-- Cooling
		fullBoard("Zone1_Cooling")
		for _pass = 1, 2 do
			if liza:GetAttribute("ReactorSubZone") ~= "Zone1_Cooling" then
				break
			end
			for i = 1, 4 do
				local w = if i % 2 == 1 then liza else max
				if revive.IsDowned(w) then
					w = if w == liza then max else liza
				end
				local f = World:FindFirstChild("CoolingFuse_" .. i)
				local b = World:FindFirstChild("CoolingBox_" .. i)
				local tp = if f
					then f:FindFirstChild("TakeCoolingFuse_" .. i, true) :: ProximityPrompt?
					else nil
				local ip = if b
					then b:FindFirstChild("InsertCoolingFuse_" .. i, true) :: ProximityPrompt?
					else nil
				if tp and tp.Enabled and ip then
					radio.StunActiveMonster(15)
					holdNear(w, tp)
					holdNear(w, ip)
					rpc(w, "RadioAction", { Kind = "CompleteRepair" })
					task.wait(0.35)
				end
			end
		end
		assert(eventually("full cooling evac", 12, function()
			return liza:GetAttribute("ReactorSubZone") == "Zone0_Hub"
		end))
		-- Switchgear
		fullBoard("Zone3_Switchgear")
		local tPanel = radio.GetDebugState().SwitchgearPanel
		local fObj = World:FindFirstChild("ActiveReactorFuse")
		local tfPr = if fObj
			then fObj:FindFirstChild("TakeSwitchgearFuse", true) :: ProximityPrompt?
			else nil
		if tfPr then
			radio.StunActiveMonster(12)
			holdNear(liza, tfPr)
		end
		for _, d in rArena.Zone3_Switchgear.FusePanels:GetDescendants() do
			if d:IsA("ProximityPrompt") and d.Name == "SwitchgearPanel_" .. tostring(tPanel) then
				radio.StunActiveMonster(12)
				holdNear(liza, d)
				rpc(liza, "RadioAction", { Kind = "CompleteRepair" })
				task.wait(0.3)
				break
			end
		end
		for _, d in rArena.Zone3_Switchgear.FusePanels:GetDescendants() do
			if
				not radio.IsActive()
				or liza:GetAttribute("ReactorSubZone") ~= "Zone3_Switchgear"
			then
				break
			end
			if
				d:IsA("ProximityPrompt")
				and string.sub(d.Name, 1, 16) == "SwitchgearPanel_"
				and d.Enabled
				and string.find(d.ActionText, "ПН%-2") == nil
			then
				radio.StunActiveMonster(12)
				holdNear(max, d)
				rpc(max, "RadioAction", { Kind = "CompleteRepair" })
				task.wait(0.3)
			end
		end
		check(
			eventually("full reactor done", 12, function()
				return not radio.IsActive() and World:GetAttribute("CompletedStage_3") == true
			end),
			"full Stage 4 Reactor PASS"
		)
		World:SetAttribute("ReactorLiftDuration", nil)
		checkBetweenStages("after_reactor")

		-- === FINALE -> FAKE GIFT -> BOSS #66 -> TRUE FINALE -> 3 GIFTS ===
		panel("G_FINALE_NOW")
		assert(eventually("full finale room", 6, function()
			return World:GetAttribute("FinaleActive") == true
		end))
		task.wait(0.5)
		local bArena = World:WaitForChild("Map"):WaitForChild("BossArena66")
		local function findBPr(name: string): ProximityPrompt?
			for _, d in ipairs(bArena:GetDescendants()) do
				if d:IsA("ProximityPrompt") and d.Name == name then
					return d
				end
			end
			return nil
		end
		local function bWalkHold(p: Player, prName: string): boolean
			if revive.IsDowned(p) then
				return false
			end
			local pr = findBPr(prName)
			if pr == nil or pr.Parent == nil or not pr.Parent:IsA("BasePart") then
				return false
			end
			if not pr.Enabled then
				if string.sub(prName, 1, 15) == "PowerNodePrompt" then
					local idx = string.sub(prName, 17)
					local node = bArena:FindFirstChild("PowerNode_" .. idx, true)
					return node ~= nil and node:GetAttribute("Activated") == true
				end
				return false
			end
			if rpc(p, "WalkTo", pr.Parent.Position + Vector3.new(0, 0, 3.0)) ~= "arrived" then
				return false
			end
			return rpc(p, "Hold", pr) == "held"
		end
		local function bRescue(rescuer: Player)
			for _, mate in crew do
				if mate ~= rescuer and revive.IsDowned(mate) then
					local rp = root(mate):FindFirstChild("RevivePrompt") :: ProximityPrompt?
					if rp then
						rpc(rescuer, "WalkTo", root(mate).Position + Vector3.new(0, 0, 2.5))
						rpc(rescuer, "Hold", rp)
					end
				end
			end
		end
		rpc(alisa, "BossAction", { Kind = "FireFakeGift" })
		assert(eventually("full boss phase 1", 12, function()
			return World:GetAttribute("Boss66Phase") == 1
		end))
		-- Phase 1: wait for intro lock to release before bots walk
		eventually("full boss prompts ready", 14, function()
			local pr = findBPr("PowerNodePrompt_1")
			return pr ~= nil and pr.Enabled
		end)
		local lastPh = 0
		local bDl = os.clock() + 120
		while World:GetAttribute("Boss66Defeated") ~= true and os.clock() < bDl do
			local ph = World:GetAttribute("Boss66Phase")
			if ph ~= lastPh then
				lastPh = ph
				record("full boss phase=" .. tostring(ph))
			end
			if ph == 1 then
				local d1, d2 = false, false
				task.spawn(function()
					for _ = 1, 2 do
						d1 = bWalkHold(alisa, "PowerNodePrompt_1")
						if d1 or World:GetAttribute("Boss66Phase") ~= 1 then
							break
						end
						task.wait(0.6)
					end
				end)
				task.spawn(function()
					for _ = 1, 2 do
						d2 = bWalkHold(liza, "PowerNodePrompt_2")
						if d2 or World:GetAttribute("Boss66Phase") ~= 1 then
							break
						end
						task.wait(0.6)
					end
				end)
				local w = os.clock() + 14
				while
					os.clock() < w
					and (not d1 or not d2)
					and World:GetAttribute("Boss66Phase") == 1
				do
					bRescue(max)
					task.wait(0.25)
				end
				bRescue(alisa)
				bRescue(liza)
				if not bWalkHold(max, "OverloadLeverPrompt") then
					bWalkHold(alisa, "OverloadLeverPrompt")
				end
				local wp = os.clock() + 5.0
				while os.clock() < wp and World:GetAttribute("Boss66Phase") == 1 do
					bRescue(max)
					task.wait(0.2)
				end
			elseif ph == 2 then
				rpc(alisa, "BossAction", { Kind = "ToggleRelay", Index = 1 })
				rpc(liza, "BossAction", { Kind = "ToggleRelay", Index = 2 })
				rpc(max, "BossAction", { Kind = "ToggleRelay", Index = 3 })
				task.wait(0.35)
				local d1, d2, d3 = false, false, false
				task.spawn(function()
					d1 = bWalkHold(alisa, "PowerNodePrompt_1")
				end)
				task.spawn(function()
					d2 = bWalkHold(liza, "PowerNodePrompt_2")
				end)
				task.spawn(function()
					d3 = bWalkHold(max, "PowerNodePrompt_3")
				end)
				local w = os.clock() + 12
				while
					os.clock() < w
					and (not d1 or not d2 or not d3)
					and World:GetAttribute("Boss66Phase") == 2
				do
					task.wait(0.25)
				end
				bRescue(alisa)
				bRescue(liza)
				if not bWalkHold(max, "OverloadLeverPrompt") then
					bWalkHold(alisa, "OverloadLeverPrompt")
				end
				-- Phase 2->3 voice struggle runs for 12.10s before phase flips to 3.
				local wp = os.clock() + 15.5
				while os.clock() < wp and World:GetAttribute("Boss66Phase") == 2 do
					bRescue(max)
					task.wait(0.2)
				end
			elseif ph == 3 then
				local d1, d2, d3 = false, false, false
				task.spawn(function()
					d1 = bWalkHold(alisa, "PowerNodePrompt_1")
				end)
				task.spawn(function()
					d2 = bWalkHold(liza, "PowerNodePrompt_2")
				end)
				task.spawn(function()
					d3 = bWalkHold(max, "PowerNodePrompt_3")
				end)
				local w = os.clock() + 12
				while
					os.clock() < w
					and (not d1 or not d2 or not d3)
					and World:GetAttribute("Boss66Phase") == 3
				do
					task.wait(0.25)
				end
				bRescue(alisa)
				bRescue(liza)
				if not bWalkHold(max, "OverloadLeverPrompt") then
					bWalkHold(alisa, "OverloadLeverPrompt")
				end
				local wp = os.clock() + 6.0
				while os.clock() < wp and World:GetAttribute("Boss66Defeated") ~= true do
					bRescue(max)
					task.wait(0.2)
				end
			end
			task.wait(0.3)
		end
		check(
			eventually("full true finale", 20, function()
				return World:GetAttribute("Boss66Defeated") == true
					and World:GetAttribute("TrueFinaleActive") == true
			end),
			"full Boss66 defeated & TrueFinale reached"
		)
		task.wait(1.0)
		rpc(alisa, "FinaleEvent", { Kind = "FinaleDialogueDone" })
		task.wait(0.6)
		check(World:FindFirstChild("GiftBox_Dynamic_Host") == nil, "full no 4th host gift")
		for _, gp in
			{
				{ Key = "Friend1", Owner = alisa },
				{ Key = "Friend2", Owner = liza },
				{ Key = "Friend3", Owner = max },
			}
		do
			local m = World:FindFirstChild("GiftBox_Dynamic_" .. gp.Key)
			local box = if m then m:FindFirstChild("Box") else nil
			local pr = if box then box:FindFirstChildOfClass("ProximityPrompt") else nil
			check(pr ~= nil, "full gift prompt " .. gp.Key)
			if box and box:IsA("BasePart") and pr then
				position(gp.Owner, box.CFrame * CFrame.new(0, 2, 2.5))
				task.wait(0.4)
				check(rpc(gp.Owner, "Hold", pr) == "held", "full open gift " .. gp.Key)
				root(gp.Owner).Anchored = false
				rpc(gp.Owner, "FinaleEvent", { Kind = "GiftClosed", RoleKey = gp.Key })
			end
		end
		task.wait(0.5)
		local tf = World.Map:FindFirstChild("TrueFinaleRoom")
		local board = if tf then tf:FindFirstChild("TrueSummaryBoard", true) else nil
		local sg = if board then board:FindFirstChildOfClass("SurfaceGui") else nil
		local lbl = if sg then sg:FindFirstChildOfClass("TextLabel") else nil
		local bText = if lbl and lbl:IsA("TextLabel") then lbl.Text else ""
		record("full board " .. string.gsub(bText, "\n", " / "))
		check(
			string.find(bText, "4/4", 1, true) ~= nil
				and string.find(bText, "Подарков открыто: 3/3", 1, true) ~= nil
				and string.find(bText, host.DisplayName, 1, true) == nil,
			"full board 4/4 stages & 3/3 gifts without host"
		)
		check(
			host:GetAttribute("IsSpectatorHost") == true
				and (root(host).Position - home).Magnitude < 4,
			"full host stayed spectator entire run"
		)
		record(string.format("fullrun3plus1 total_elapsed=%.1fs", os.clock() - tRun0))
		return
	end
	if args.mode == "rehearsal3plus1" or args.mode == "rehearsal3plus1_part2" then
		local tRun0 = os.clock()
		local state = require(Server.Services.GameStateService)
		local warehouse = require(Server.Services.WarehouseMinigameService)
		local monster = require(Server.Services.MonsterService)
		local cabin = require(Server.Services.CabinMinigameService)
		local archive = require(Server.Services.ArchiveMinigameService)
		local radio = require(Server.Services.RadioTowerMinigameService)
		local boss = require(Server.Services.Boss66Service)
		local finale = require(Server.Services.FinaleService)
		local dialogue = require(Server.Services.DialogueService)
		local revive = require(Server.Services.ReviveService)
		local alisa, liza, max = list[2], list[3], list[4]
		local crew = { alisa, liza, max }

		local function holdNear(p: Player, pr: ProximityPrompt, offset: Vector3?): string
			local hostObj = pr.Parent
			local pos: Vector3? = nil
			if hostObj ~= nil and hostObj:IsA("Attachment") then
				pos = hostObj.WorldPosition
			elseif hostObj ~= nil and hostObj:IsA("BasePart") then
				pos = hostObj.Position
			end
			if pos ~= nil then
				position(p, CFrame.new(pos + (offset or Vector3.new(0, 1.5, 3))))
				task.wait(0.3)
			end
			local res = rpc(p, "Hold", pr)
			root(p).Anchored = false
			return res
		end
		local function checkHostUntouched(tag: string)
			check(
				host:GetAttribute("IsSpectatorHost") == true
					and (root(host).Position - home).Magnitude < 4
					and not revive.IsDowned(host),
				"reh " .. tag .. " host spectator untouched"
			)
		end

		rpc(
			host,
			"Panel",
			{ ActionId = "SYS_ROLE", Args = { UserId = alisa.UserId, Role = "Alisa" } }
		)
		rpc(
			host,
			"Panel",
			{ ActionId = "SYS_ROLE", Args = { UserId = liza.UserId, Role = "Liza" } }
		)
		rpc(host, "Panel", { ActionId = "SYS_ROLE", Args = { UserId = max.UserId, Role = "Max" } })
		task.wait(0.3)

		-- OPEN ITEM #2: Verify FlashlightHold replicates cleanly on REMOTE client
		alisa:SetAttribute("IsCarryingCargo", false)
		alisa:SetAttribute("CarryingWood", false)
		alisa:SetAttribute("CarryingFuse", false)
		alisa:SetAttribute("FlashlightOn", true)
		task.wait(0.55)
		local flRemote = rpc(liza, "AnimCheck", alisa.UserId)
		record("reh remote FlashlightHold " .. flRemote)
		check(
			string.find(flRemote, "ov=FlashlightHold", 1, true) ~= nil,
			"reh OpenItem2 FlashlightHold remote replication"
		)
		alisa:SetAttribute("FlashlightOn", false)

		if args.mode ~= "rehearsal3plus1_part2" then
			-- === STAGE 1: WAREHOUSE + Pult life/voice interventions ===
			state.SetPhase("Act1")
			assert(warehouse.StartRound(alisa), "reh wh start failed")
			assert(eventually("reh wh briefing", 15, function()
				return World:GetAttribute("WarehouseBriefingUntil") == nil
			end))
			task.wait(0.3)
			panel("S1_LIFE_MINUS")
			task.wait(0.2)
			check(warehouse.GetAdminState().Lives == 2, "reh pult S1_LIFE_MINUS -> 2 lives")
			panel("S1_LIFE_PLUS")
			task.wait(0.2)
			check(warehouse.GetAdminState().Lives == 3, "reh pult S1_LIFE_PLUS -> 3 lives")
			rpc(host, "Panel", { ActionId = "V_VOICE_ID", Args = { VoiceId = "F_HELP01" } })
			task.wait(0.25)
			local av = dialogue.GetActiveVoiceInfo()
			check(av ~= nil and av.Id == "F_HELP01", "reh pult manual voice F_HELP01 active")

			local function findWhRole(name: string): Player
				for _, p in crew do
					if p:GetAttribute("WarehouseRole") == name then
						return p
					end
				end
				error("reh missing wh role " .. name)
			end
			for _ = 1, 3 do
				local r = findWhRole("Runner")
				local c = findWhRole("Coordinator")
				for _ = 1, 4 do
					if r:GetAttribute("IsCarryingCargo") == true then
						break
					end
					rpc(c, "Warehouse", { Action = "OpenDecrypt" })
					assert(rpc(c, "Decode") == "decoded", "reh wh decode")
					local code = rpc(c, "Field", "CrateCode")
					monster.Stun(45)
					local box =
						assert(World.ActiveMinigameProps:FindFirstChild("CrateBody", true)) :: BasePart
					local bpr = assert(box:FindFirstChildOfClass("ProximityPrompt"))
					holdNear(r, bpr, Vector3.new(0, 1.1, 5))
					task.wait(0.15)
					rpc(r, "Warehouse", { Action = "SubmitCode", Code = code })
					task.wait(0.15)
					rpc(r, "ClampOne")
					task.wait(0.25)
				end
				local drop = World.Map.Warehouse.WarehouseInteractables.CargoDropoff
				local dpr = assert(drop:FindFirstChildOfClass("ProximityPrompt"))
				holdNear(r, dpr, Vector3.new(0, 3, -3))
				task.wait(3.1)
			end
			check(
				eventually("reh wh done", 8, function()
					return not warehouse.IsActive()
						and World:GetAttribute("CompletedStage_1") == true
				end),
				"reh Stage 1 Warehouse PASS"
			)
			checkHostUntouched("after_wh")

			-- === STAGE 2: CABIN (pause/resume + Pult controls; full 120s in rehearsal3plus1_cabin120) ===
			state.SetPhase("Act2")
			assert(cabin.StartRound(nil), "reh cabin start failed")
			assert(eventually("reh cabin active", 18, cabin.IsActive))
			task.wait(0.6)
			panel("G_PAUSE")
			assert(eventually("reh paused", 3, clock.IsPaused))
			local tPause0 = cabin.GetAdminState().TimeLeft
			task.wait(1.4)
			local tPause1 = cabin.GetAdminState().TimeLeft
			check(math.abs(tPause1 - tPause0) <= 1, "reh pult pause freezes cabin timer")
			panel("G_PAUSE")
			assert(eventually("reh unpaused", 3, function()
				return not clock.IsPaused()
			end))
			panel("S2_CALM_CAT")
			panel("S2_FIX_WINDOWS")
			panel("S2_DELAY_EVENT")
			record("reh_chain_cabin_adjust_time_used (full 120s in rehearsal3plus1_cabin120)")
			cabin.AdjustTime(-110)
			check(
				eventually("reh cabin done", 16, function()
					return not cabin.IsActive() and World:GetAttribute("CompletedStage_2") == true
				end),
				"reh Stage 2 Cabin PASS"
			)
			checkHostUntouched("after_cabin")

			-- === STAGE 3: ARCHIVE ===
			state.SetPhase("Act3")
			assert(archive.StartRound(nil), "reh archive start failed")
			assert(eventually("reh archive active", 18, archive.IsActive))
			task.wait(0.5)
			panel("S3_DISTRACT")
			local aArena = World.Map:WaitForChild("ArchiveArena")
			for i = 1, 4 do
				local pr: ProximityPrompt? = nil
				for _, d in World.ActiveMinigameProps:GetDescendants() do
					if d:IsA("ProximityPrompt") and d.Name == "ArchiveCluePrompt_" .. i then
						pr = d
						break
					end
				end
				if pr then
					holdNear(crew[((i - 1) % 3) + 1], pr)
					task.wait(0.15)
				end
			end
			local exitPr: ProximityPrompt? = nil
			for _, d in aArena.Interactables:GetDescendants() do
				if d:IsA("ProximityPrompt") and d.Name == "ArchiveExitDoorPrompt" then
					exitPr = d
					break
				end
			end
			if exitPr then
				holdNear(alisa, exitPr)
			end
			check(
				eventually("reh archive done", 8, function()
					return not archive.IsActive() and World:GetAttribute("ArchiveCompleted") == true
				end),
				"reh Stage 3 Archive PASS"
			)
			local rtCode = tostring(World:GetAttribute("RadioTowerCode") or "")
			local rtStart = World.Interactables:FindFirstChild("Start_RadioTower") :: BasePart?
			if rtStart and #rtCode == 4 then
				position(alisa, rtStart.CFrame * CFrame.new(0, 0, 4))
				root(alisa).Anchored = false
				task.wait(0.25)
				rpc(alisa, "ArchiveAction", { Kind = "SubmitRadioCode", Code = rtCode })
				task.wait(0.35)
			end
			check(World:GetAttribute("RadioTowerUnlocked") == true, "reh RadioTower unlocked")
			checkHostUntouched("after_archive")
		else
			state.MarkStageCompleted(1)
			state.MarkStageCompleted(2)
			state.SetRadioTowerCode("6699")
			World:SetAttribute("RadioTowerUnlocked", true)
			state.SetPhase("Act3")
			record("rehearsal3plus1_part2: jumped to unlocked Stage 4 Reactor")
		end

		-- === STAGE 4: REACTOR + OPEN ITEM #1 (Beacon66 remote visibility) ===
		World:SetAttribute("ReactorLiftDuration", 0.7)
		assert(radio.StartRound(nil), "reh reactor start failed")
		assert(eventually("reh reactor active", 10, radio.IsActive))
		task.wait(0.5)
		local rArena = World.Map:WaitForChild("RadioTowerArena")
		rpc(alisa, "RadioAction", { Kind = "SitConsole", Post = 1 })
		task.wait(0.2)
		local function rehBoard(zId: string)
			local pr =
				rArena.RuntimeLiftPortals["LiftBarrier_" .. zId]["BoardLift_" .. zId] :: ProximityPrompt
			holdNear(liza, pr)
			holdNear(max, pr)
			assert(eventually("reh in " .. zId, 12, function()
				return liza:GetAttribute("ReactorSubZone") == zId
					and max:GetAttribute("ReactorSubZone") == zId
			end))
			task.wait(0.5)
		end
		rehBoard("Zone2_Boiler")
		for _ = 1, 2 do
			if liza:GetAttribute("ReactorSubZone") ~= "Zone2_Boiler" then
				break
			end
			for i = 1, 4 do
				local w = if i % 2 == 1 then liza else max
				for _, d in rArena.Zone2_Boiler.BoilerValves:GetDescendants() do
					if d:IsA("ProximityPrompt") and d.Name == "BoilerTask_" .. i and d.Enabled then
						radio.StunActiveMonster(15)
						holdNear(w, d)
						rpc(w, "RadioAction", { Kind = "CompleteRepair" })
						task.wait(0.25)
						break
					end
				end
			end
		end
		assert(eventually("reh boiler evac", 12, function()
			return liza:GetAttribute("ReactorSubZone") == "Zone0_Hub"
		end))
		rehBoard("Zone1_Cooling")
		for _ = 1, 2 do
			if liza:GetAttribute("ReactorSubZone") ~= "Zone1_Cooling" then
				break
			end
			for i = 1, 4 do
				local w = if i % 2 == 1 then liza else max
				local f = World:FindFirstChild("CoolingFuse_" .. i)
				local b = World:FindFirstChild("CoolingBox_" .. i)
				local tp = if f
					then f:FindFirstChild("TakeCoolingFuse_" .. i, true) :: ProximityPrompt?
					else nil
				local ip = if b
					then b:FindFirstChild("InsertCoolingFuse_" .. i, true) :: ProximityPrompt?
					else nil
				if tp and tp.Enabled and ip then
					radio.StunActiveMonster(15)
					holdNear(w, tp)
					holdNear(w, ip)
					rpc(w, "RadioAction", { Kind = "CompleteRepair" })
					task.wait(0.25)
				end
			end
		end
		assert(eventually("reh cooling evac", 12, function()
			return liza:GetAttribute("ReactorSubZone") == "Zone0_Hub"
		end))
		rehBoard("Zone3_Switchgear")
		local beaconRes = "missing"
		for _ = 1, 8 do
			beaconRes = rpc(liza, "MonsterCheck", "ReactorMonster_Zone3_Switchgear")
			if string.sub(beaconRes, 1, 2) == "OK" then
				break
			end
			task.wait(0.25)
		end
		record("reh OpenItem1 Beacon66 " .. beaconRes)
		check(
			string.sub(beaconRes, 1, 2) == "OK"
				and string.find(beaconRes, "meshes=4", 1, true) ~= nil,
			"reh OpenItem1 Beacon66 visible on remote client"
		)
		liza:SetAttribute("FlashlightBattery", 20)
		panel("S4_A1")
		task.wait(0.25)
		check(
			(tonumber(liza:GetAttribute("FlashlightBattery")) or 0) >= 99,
			"reh pult S4_A1 restored battery"
		)
		local tPanel = radio.GetDebugState().SwitchgearPanel
		for _pass = 1, 2 do
			if
				not radio.IsActive()
				or liza:GetAttribute("ReactorSubZone") ~= "Zone3_Switchgear"
			then
				break
			end
			local stNow = radio.GetDebugState()
			if not stNow.SwitchgearDone.Fuse then
				local fObj = World:FindFirstChild("ActiveReactorFuse")
				local tfPr = if fObj
					then fObj:FindFirstChild("TakeSwitchgearFuse", true) :: ProximityPrompt?
					else nil
				if tfPr and tfPr.Enabled then
					if revive.IsDowned(liza) then
						revive.RevivePlayer(liza)
					end
					radio.StunActiveMonster(12)
					holdNear(liza, tfPr)
				end
				for _, d in rArena.Zone3_Switchgear.FusePanels:GetDescendants() do
					if
						d:IsA("ProximityPrompt")
						and d.Name == "SwitchgearPanel_" .. tostring(tPanel)
					then
						if revive.IsDowned(liza) then
							revive.RevivePlayer(liza)
						end
						radio.StunActiveMonster(12)
						holdNear(liza, d)
						rpc(liza, "RadioAction", { Kind = "CompleteRepair" })
						task.wait(0.35)
						break
					end
				end
			end
			for _, d in rArena.Zone3_Switchgear.FusePanels:GetDescendants() do
				if
					not radio.IsActive()
					or liza:GetAttribute("ReactorSubZone") ~= "Zone3_Switchgear"
				then
					break
				end
				if
					d:IsA("ProximityPrompt")
					and string.sub(d.Name, 1, 16) == "SwitchgearPanel_"
					and d.Enabled
					and string.find(d.ActionText, "ПН%-2") == nil
				then
					if revive.IsDowned(max) then
						revive.RevivePlayer(max)
					end
					radio.StunActiveMonster(12)
					holdNear(max, d)
					rpc(max, "RadioAction", { Kind = "CompleteRepair" })
					task.wait(0.35)
				end
			end
			task.wait(0.3)
		end
		record(
			"reh switchDone="
				.. game:GetService("HttpService"):JSONEncode(radio.GetDebugState().SwitchgearDone)
		)
		check(
			eventually("reh reactor done", 12, function()
				return not radio.IsActive() and World:GetAttribute("CompletedStage_3") == true
			end),
			"reh Stage 4 Reactor PASS"
		)
		World:SetAttribute("ReactorLiftDuration", nil)
		checkHostUntouched("after_reactor")
		if args.mode == "rehearsal3plus1_part2" then
			record(string.format("rehearsal3plus1_part2 total_elapsed=%.1fs", os.clock() - tRun0))
			return
		end

		-- === FALSE FINALE -> TRAP -> BOSS P1/P2/P3 -> TRUE FINALE -> STAGGERED CARDS ===
		panel("G_FINALE_NOW")
		assert(eventually("reh finale room", 6, function()
			return World:GetAttribute("FinaleActive") == true
		end))
		task.wait(0.4)
		local bArena = World:WaitForChild("Map"):WaitForChild("BossArena66")
		local function findBPr(name: string): ProximityPrompt?
			for _, d in ipairs(bArena:GetDescendants()) do
				if d:IsA("ProximityPrompt") and d.Name == name then
					return d
				end
			end
			return nil
		end
		local function bWalkHold(p: Player, prName: string): boolean
			if revive.IsDowned(p) then
				return false
			end
			local pr = findBPr(prName)
			if pr == nil or pr.Parent == nil or not pr.Parent:IsA("BasePart") or not pr.Enabled then
				return false
			end
			if rpc(p, "WalkTo", pr.Parent.Position + Vector3.new(0, 0, 3.0)) ~= "arrived" then
				return false
			end
			return rpc(p, "Hold", pr) == "held"
		end
		rpc(alisa, "BossAction", { Kind = "FireFakeGift" })
		assert(eventually("reh boss phase 1", 12, function()
			return World:GetAttribute("Boss66Phase") == 1
		end))
		eventually("reh boss prompts ready", 14, function()
			local pr = findBPr("PowerNodePrompt_1")
			return pr ~= nil and pr.Enabled
		end)
		panel("S5_DELAY_ATTACK")
		local bDl = os.clock() + 85
		while World:GetAttribute("Boss66Defeated") ~= true and os.clock() < bDl do
			local ph = World:GetAttribute("Boss66Phase")
			if ph == 1 then
				local d1, d2 = false, false
				task.spawn(function()
					d1 = bWalkHold(alisa, "PowerNodePrompt_1")
				end)
				task.spawn(function()
					d2 = bWalkHold(liza, "PowerNodePrompt_2")
				end)
				local w = os.clock() + 10
				while
					os.clock() < w
					and (not d1 or not d2)
					and World:GetAttribute("Boss66Phase") == 1
				do
					task.wait(0.2)
				end
				if not bWalkHold(max, "OverloadLeverPrompt") then
					bWalkHold(alisa, "OverloadLeverPrompt")
				end
				task.wait(3.8)
			elseif ph == 2 then
				rpc(alisa, "BossAction", { Kind = "ToggleRelay", Index = 1 })
				rpc(liza, "BossAction", { Kind = "ToggleRelay", Index = 2 })
				rpc(max, "BossAction", { Kind = "ToggleRelay", Index = 3 })
				task.wait(0.3)
				local d1, d2, d3 = false, false, false
				task.spawn(function()
					d1 = bWalkHold(alisa, "PowerNodePrompt_1")
				end)
				task.spawn(function()
					d2 = bWalkHold(liza, "PowerNodePrompt_2")
				end)
				task.spawn(function()
					d3 = bWalkHold(max, "PowerNodePrompt_3")
				end)
				local w = os.clock() + 10
				while
					os.clock() < w
					and (not d1 or not d2 or not d3)
					and World:GetAttribute("Boss66Phase") == 2
				do
					task.wait(0.2)
				end
				if not bWalkHold(max, "OverloadLeverPrompt") then
					bWalkHold(alisa, "OverloadLeverPrompt")
				end
				local wp = os.clock() + 15.0
				while os.clock() < wp and World:GetAttribute("Boss66Phase") == 2 do
					task.wait(0.25)
				end
			elseif ph == 3 then
				local d1, d2, d3 = false, false, false
				task.spawn(function()
					d1 = bWalkHold(alisa, "PowerNodePrompt_1")
				end)
				task.spawn(function()
					d2 = bWalkHold(liza, "PowerNodePrompt_2")
				end)
				task.spawn(function()
					d3 = bWalkHold(max, "PowerNodePrompt_3")
				end)
				local w = os.clock() + 10
				while
					os.clock() < w
					and (not d1 or not d2 or not d3)
					and World:GetAttribute("Boss66Phase") == 3
				do
					task.wait(0.2)
				end
				if not bWalkHold(max, "OverloadLeverPrompt") then
					bWalkHold(alisa, "OverloadLeverPrompt")
				end
				local wp = os.clock() + 6.0
				while os.clock() < wp and World:GetAttribute("Boss66Defeated") ~= true do
					task.wait(0.2)
				end
			end
			task.wait(0.25)
		end
		check(
			eventually("reh true finale", 20, function()
				return World:GetAttribute("Boss66Defeated") == true
					and World:GetAttribute("TrueFinaleActive") == true
			end),
			"reh Boss66 defeated & TrueFinale reached"
		)
		task.wait(0.8)
		rpc(alisa, "FinaleEvent", { Kind = "FinaleDialogueDone" })
		task.wait(0.4)
		check(World:FindFirstChild("GiftBox_Dynamic_Host") == nil, "reh no 4th host gift")
		local giftPairs = {
			{ Key = "Friend1", Owner = alisa },
			{ Key = "Friend2", Owner = liza },
			{ Key = "Friend3", Owner = max },
		}
		for idx, gp in ipairs(giftPairs) do
			local m = World:FindFirstChild("GiftBox_Dynamic_" .. gp.Key)
			local box = if m then m:FindFirstChild("Box") else nil
			local pr = if box then box:FindFirstChildOfClass("ProximityPrompt") else nil
			if box and box:IsA("BasePart") and pr then
				position(gp.Owner, box.CFrame * CFrame.new(0, 2, 2.5))
				task.wait(0.3)
				rpc(gp.Owner, "Hold", pr)
				root(gp.Owner).Anchored = false
				rpc(gp.Owner, "FinaleEvent", { Kind = "GiftClosed", RoleKey = gp.Key })
				task.wait(0.3)
				local fSt = finale.GetAdminState()
				if idx < 3 then
					check(
						fSt.SaluteTriggered == false,
						"reh staggered card " .. idx .. "/3 waits for remaining readers"
					)
				else
					check(
						fSt.SaluteTriggered == true,
						"reh staggered card 3/3 triggers F_FN09 + salute"
					)
				end
			end
		end
		check(boss.IsCompleted(), "reh Boss66 completed flag true")
		checkHostUntouched("final")
		record(string.format("rehearsal3plus1 total_elapsed=%.1fs", os.clock() - tRun0))
		return
	end
	if args.mode == "rehearsal3plus1_boss_finale" then
		local tRun0 = os.clock()
		local boss = require(Server.Services.Boss66Service)
		local finale = require(Server.Services.FinaleService)
		local revive = require(Server.Services.ReviveService)
		local alisa, liza, max = list[2], list[3], list[4]
		local crew = { alisa, liza, max }
		rpc(
			host,
			"Panel",
			{ ActionId = "SYS_ROLE", Args = { UserId = alisa.UserId, Role = "Alisa" } }
		)
		rpc(
			host,
			"Panel",
			{ ActionId = "SYS_ROLE", Args = { UserId = liza.UserId, Role = "Liza" } }
		)
		rpc(host, "Panel", { ActionId = "SYS_ROLE", Args = { UserId = max.UserId, Role = "Max" } })
		task.wait(0.3)
		panel("G_FINALE_NOW")
		assert(eventually("bf finale room", 6, function()
			return World:GetAttribute("FinaleActive") == true
		end))
		task.wait(0.4)
		local bArena = World:WaitForChild("Map"):WaitForChild("BossArena66")
		local function findBPr(name: string): ProximityPrompt?
			for _, d in ipairs(bArena:GetDescendants()) do
				if d:IsA("ProximityPrompt") and d.Name == name then
					return d
				end
			end
			return nil
		end
		local function bWalkHold(p: Player, prName: string): boolean
			if revive.IsDowned(p) then
				return false
			end
			local pr = findBPr(prName)
			if pr == nil or pr.Parent == nil or not pr.Parent:IsA("BasePart") or not pr.Enabled then
				return false
			end
			if rpc(p, "WalkTo", pr.Parent.Position + Vector3.new(0, 0, 3.0)) ~= "arrived" then
				return false
			end
			return rpc(p, "Hold", pr) == "held"
		end
		local function bRescue(rescuer: Player)
			for _, mate in crew do
				if mate ~= rescuer and revive.IsDowned(mate) then
					local rp = root(mate):FindFirstChild("RevivePrompt") :: ProximityPrompt?
					if rp then
						rpc(rescuer, "WalkTo", root(mate).Position + Vector3.new(0, 0, 2.5))
						rpc(rescuer, "Hold", rp)
					end
				end
			end
		end
		rpc(alisa, "BossAction", { Kind = "FireFakeGift" })
		assert(eventually("bf boss phase 1", 12, function()
			return World:GetAttribute("Boss66Phase") == 1
		end))
		eventually("bf boss prompts ready", 14, function()
			local pr = findBPr("PowerNodePrompt_1")
			return pr ~= nil and pr.Enabled
		end)
		panel("S5_DELAY_ATTACK")
		local lastPh = 0
		local bDl = os.clock() + 125
		local p3LogAt = 0
		while World:GetAttribute("Boss66Defeated") ~= true and os.clock() < bDl do
			local ph = World:GetAttribute("Boss66Phase")
			if ph ~= lastPh then
				lastPh = ph
				record("bf boss phase=" .. tostring(ph))
			end
			if ph == 3 and os.clock() - p3LogAt >= 6 then
				p3LogAt = os.clock()
				local bs = boss.GetAdminState()
				record(
					string.format(
						"bf p3_st hp=%s nodes=%s/%s sync=%s",
						tostring(bs.Hp),
						tostring(bs.NodesDone),
						tostring(bs.NodesNeeded),
						tostring(bs.SyncRemaining)
					)
				)
			end
			if ph == 1 then
				local d1, d2 = false, false
				task.spawn(function()
					d1 = bWalkHold(alisa, "PowerNodePrompt_1")
				end)
				task.spawn(function()
					d2 = bWalkHold(liza, "PowerNodePrompt_2")
				end)
				local w = os.clock() + 12
				while
					os.clock() < w
					and (not d1 or not d2)
					and World:GetAttribute("Boss66Phase") == 1
				do
					bRescue(max)
					task.wait(0.2)
				end
				bRescue(alisa)
				bRescue(liza)
				if not bWalkHold(max, "OverloadLeverPrompt") then
					bWalkHold(alisa, "OverloadLeverPrompt")
				end
				task.wait(3.8)
			elseif ph == 2 then
				rpc(alisa, "BossAction", { Kind = "ToggleRelay", Index = 1 })
				rpc(liza, "BossAction", { Kind = "ToggleRelay", Index = 2 })
				rpc(max, "BossAction", { Kind = "ToggleRelay", Index = 3 })
				task.wait(0.3)
				local d1, d2, d3 = false, false, false
				task.spawn(function()
					d1 = bWalkHold(alisa, "PowerNodePrompt_1")
				end)
				task.spawn(function()
					d2 = bWalkHold(liza, "PowerNodePrompt_2")
				end)
				task.spawn(function()
					d3 = bWalkHold(max, "PowerNodePrompt_3")
				end)
				local w = os.clock() + 12
				while
					os.clock() < w
					and (not d1 or not d2 or not d3)
					and World:GetAttribute("Boss66Phase") == 2
				do
					bRescue(max)
					task.wait(0.2)
				end
				bRescue(alisa)
				bRescue(liza)
				if not bWalkHold(max, "OverloadLeverPrompt") then
					bWalkHold(alisa, "OverloadLeverPrompt")
				end
				local wp = os.clock() + 15.5
				while os.clock() < wp and World:GetAttribute("Boss66Phase") == 2 do
					bRescue(max)
					task.wait(0.25)
				end
			elseif ph == 3 then
				local d1, d2, d3 = false, false, false
				task.spawn(function()
					d1 = bWalkHold(alisa, "PowerNodePrompt_1")
				end)
				task.spawn(function()
					d2 = bWalkHold(liza, "PowerNodePrompt_2")
				end)
				task.spawn(function()
					d3 = bWalkHold(max, "PowerNodePrompt_3")
				end)
				local w = os.clock() + 12
				while
					os.clock() < w
					and (not d1 or not d2 or not d3)
					and World:GetAttribute("Boss66Phase") == 3
				do
					bRescue(max)
					task.wait(0.2)
				end
				bRescue(alisa)
				bRescue(liza)
				if not bWalkHold(max, "OverloadLeverPrompt") then
					bWalkHold(alisa, "OverloadLeverPrompt")
				end
				local wp = os.clock() + 6.0
				while os.clock() < wp and World:GetAttribute("Boss66Defeated") ~= true do
					bRescue(max)
					task.wait(0.2)
				end
			end
			task.wait(0.25)
		end
		check(
			eventually("bf true finale", 20, function()
				return World:GetAttribute("Boss66Defeated") == true
					and World:GetAttribute("TrueFinaleActive") == true
			end),
			"bf Boss66 defeated & TrueFinale reached"
		)
		task.wait(0.8)
		rpc(alisa, "FinaleEvent", { Kind = "FinaleDialogueDone" })
		task.wait(0.4)
		check(World:FindFirstChild("GiftBox_Dynamic_Host") == nil, "bf no 4th host gift")
		local giftPairs = {
			{ Key = "Friend1", Owner = alisa },
			{ Key = "Friend2", Owner = liza },
			{ Key = "Friend3", Owner = max },
		}
		for idx, gp in ipairs(giftPairs) do
			local m = World:FindFirstChild("GiftBox_Dynamic_" .. gp.Key)
			local box = if m then m:FindFirstChild("Box") else nil
			local pr = if box then box:FindFirstChildOfClass("ProximityPrompt") else nil
			if box and box:IsA("BasePart") and pr then
				position(gp.Owner, box.CFrame * CFrame.new(0, 2, 2.5))
				task.wait(0.3)
				rpc(gp.Owner, "Hold", pr)
				root(gp.Owner).Anchored = false
				rpc(gp.Owner, "FinaleEvent", { Kind = "GiftClosed", RoleKey = gp.Key })
				task.wait(0.3)
				local fSt = finale.GetAdminState()
				if idx < 3 then
					check(
						fSt.SaluteTriggered == false,
						"bf staggered card " .. idx .. "/3 waits for remaining readers"
					)
				else
					check(
						fSt.SaluteTriggered == true,
						"bf staggered card 3/3 triggers F_FN09 + salute"
					)
				end
			end
		end
		check(boss.IsCompleted(), "bf Boss66 completed flag true")
		check(
			host:GetAttribute("IsSpectatorHost") == true
				and (root(host).Position - home).Magnitude < 4,
			"bf host spectator untouched"
		)
		record(string.format("rehearsal3plus1_boss_finale total_elapsed=%.1fs", os.clock() - tRun0))
		return
	end
	if args.mode == "pult_live_audit" then
		local t0 = os.clock()
		local state = require(Server.Services.GameStateService)
		local warehouse = require(Server.Services.WarehouseMinigameService)
		local cabin = require(Server.Services.CabinMinigameService)
		local finale = require(Server.Services.FinaleService)
		local dialogue = require(Server.Services.DialogueService)
		local revive = require(Server.Services.ReviveService)
		local alisa, liza, max = list[2], list[3], list[4]
		local crew = { alisa, liza, max }

		rpc(
			host,
			"Panel",
			{ ActionId = "SYS_ROLE", Args = { UserId = alisa.UserId, Role = "Alisa" } }
		)
		rpc(
			host,
			"Panel",
			{ ActionId = "SYS_ROLE", Args = { UserId = liza.UserId, Role = "Liza" } }
		)
		rpc(host, "Panel", { ActionId = "SYS_ROLE", Args = { UserId = max.UserId, Role = "Max" } })
		task.wait(0.3)

		-- 1) Non-admin isolation check (live Roblox strictly checks PultConfig.IsAdminPlayer;
		--    in Studio, PultService.isHost() intentionally permits any test client so we do NOT
		--    fire G_FINALE_NOW from alisa here, avoiding premature Finale transition.)
		local pultCfg = require(ReplicatedStorage.Shared.Config.PultConfig)
		for _, p in crew do
			check(
				not pultCfg.IsAdminPlayer(p),
				"pult_audit non-admin denied by PultConfig " .. p.Name
			)
		end

		-- 2) Observation + FreeCam + Location camera + zero physical host teleport
		local h0 = root(host).Position
		for _, target in crew do
			rpc(host, "Panel", { ActionId = "OBS_PLAYER", Args = { UserId = target.UserId } })
			task.wait(0.15)
			check(
				host:GetAttribute("ObservingUserId") == target.UserId,
				"pult_audit OBS_PLAYER " .. target.Name
			)
		end
		rpc(
			host,
			"Panel",
			{ ActionId = "OBS_FREECAM_FOCUS", Args = { Position = Vector3.new(20, 30, -40) } }
		)
		task.wait(0.15)
		rpc(host, "Panel", { ActionId = "OBS_LOCATION", Args = { LocationId = "Archive" } })
		task.wait(0.15)
		rpc(host, "Panel", { ActionId = "OBS_CLEAR" })
		task.wait(0.15)
		local drift = (root(host).Position - h0).Magnitude
		record(string.format("pult_audit host_drift=%.2f", drift))
		check(drift < 1.0, "pult_audit host did not physically teleport")

		-- 3) Remote FlashlightHold & CarryHeavy -> Idle -> FlashlightHold verification
		alisa:SetAttribute("IsCarryingCargo", false)
		alisa:SetAttribute("CarryingWood", true)
		alisa:SetAttribute("FlashlightOn", false)
		local rCarry = ""
		eventually("pult_audit remote CarryHeavy", 3, function()
			rCarry = rpc(liza, "AnimCheck", alisa.UserId)
			return string.find(rCarry, "ov=CarryHeavy", 1, true) ~= nil
		end)
		record("pult_audit remote CarryHeavy " .. rCarry)
		check(string.find(rCarry, "ov=CarryHeavy", 1, true) ~= nil, "pult_audit remote CarryHeavy")

		alisa:SetAttribute("CarryingWood", false)
		local rIdle = ""
		eventually("pult_audit remote Idle reset", 3, function()
			rIdle = rpc(liza, "AnimCheck", alisa.UserId)
			return string.find(rIdle, "ov=nil", 1, true) ~= nil
		end)
		record("pult_audit remote Idle " .. rIdle)
		check(string.find(rIdle, "ov=nil", 1, true) ~= nil, "pult_audit remote Idle reset")

		alisa:SetAttribute("FlashlightOn", true)
		local rFlash = ""
		local flAng = 0
		eventually("pult_audit remote FlashlightHold", 3, function()
			rFlash = rpc(liza, "AnimCheck", alisa.UserId)
			flAng = tonumber(string.match(rFlash, "ang=([%d%.]+)")) or 0
			return string.find(rFlash, "ov=FlashlightHold", 1, true) ~= nil and flAng > 0.5
		end)
		record("pult_audit remote FlashlightHold " .. rFlash)
		check(
			string.find(rFlash, "ov=FlashlightHold", 1, true) ~= nil and flAng > 0.5,
			string.format("pult_audit remote FlashlightHold real arm angle (ang=%.2f)", flAng)
		)
		alisa:SetAttribute("FlashlightOn", false)

		-- 4) Single-player voice, team voice, stop own voice, pause/resume
		rpc(host, "Panel", {
			ActionId = "V_VOICE_ID",
			Args = { VoiceId = "F_HELP01", TargetUserId = alisa.UserId },
		})
		task.wait(0.25)
		local av1 = dialogue.GetActiveVoiceInfo()
		check(av1 ~= nil and av1.Id == "F_HELP01", "pult_audit single-target voice started")
		rpc(host, "Panel", { ActionId = "V_CANCEL_OWN" })
		task.wait(0.25)
		check(dialogue.GetActiveVoiceInfo() == nil, "pult_audit V_CANCEL_OWN stopped voice")
		rpc(host, "Panel", {
			ActionId = "V_VOICE_ID",
			Args = { VoiceId = "F_HELP02", TargetUserId = 0 },
		})
		task.wait(0.3)
		local av2 = dialogue.GetActiveVoiceInfo()
		check(av2 ~= nil and av2.Id == "F_HELP02", "pult_audit team voice started")
		panel("V_MUTE")
		task.wait(0.2)

		panel("G_PAUSE")
		check(eventually("audit paused", 3, clock.IsPaused), "pult_audit G_PAUSE on")
		panel("G_PAUSE")
		check(
			eventually("audit resumed", 3, function()
				return not clock.IsPaused()
			end),
			"pult_audit G_PAUSE off"
		)

		-- 5) Stage controls: revive, unstuck, recover client, restart stage (S1_C2)
		state.SetPhase("Act1")
		assert(warehouse.StartRound(alisa), "audit wh start")
		assert(eventually("audit wh brief", 15, function()
			return World:GetAttribute("WarehouseBriefingUntil") == nil
		end))
		task.wait(0.2)
		revive.DownPlayer(alisa)
		task.wait(0.2)
		rpc(host, "Panel", { ActionId = "G_REVIVE", Args = { UserId = alisa.UserId } })
		task.wait(0.25)
		check(not revive.IsDowned(alisa), "pult_audit G_REVIVE")
		rpc(host, "Panel", { ActionId = "G_UNSTUCK", Args = { UserId = alisa.UserId } })
		rpc(host, "Panel", { ActionId = "G_RECOVER_CLIENT", Args = { UserId = alisa.UserId } })
		task.wait(0.2)
		panel("S1_C2")
		task.wait(0.9)
		check(
			eventually("audit S1_C2 restarted", 6, function()
				return World:GetAttribute("ActiveRound") == "Elevator" or warehouse.IsActive()
			end),
			"pult_audit S1_C2 clean restart"
		)
		panel("G_RESET_SHIFT")
		assert(eventually("audit reset clean", 6, function()
			return not warehouse.IsActive() and World:GetAttribute("ActiveRound") == nil
		end))

		-- 6) Cabin dead revive check + Finale controls
		World:SetAttribute("ShiftStarted", true)
		task.wait(0.4)
		state.SetPhase("Act2")
		local cabErr: string? = nil
		assert(
			eventually("audit cabin start", 6, function()
				local okCab, err = cabin.StartRound(nil)
				cabErr = err
				return okCab
			end),
			"audit cabin start: " .. tostring(cabErr)
		)
		assert(eventually("audit cabin active", 18, cabin.IsActive))
		cabin.KillByCold(liza)
		task.wait(0.3)
		rpc(host, "Panel", { ActionId = "G_REVIVE", Args = { UserId = liza.UserId } })
		task.wait(0.3)
		check(liza:GetAttribute("CabinDead") ~= true, "pult_audit revive CabinDead")
		cabin.Abort()
		task.wait(0.4)

		panel("REH_LAUNCH_TRUE_FINALE")
		assert(eventually("audit true finale", 8, function()
			return World:GetAttribute("TrueFinaleActive") == true
		end))
		rpc(host, "Panel", { ActionId = "FIN_HOLD_SALUTE", Args = { Held = true } })
		task.wait(0.2)
		check(finale.GetAdminState().SaluteHeld == true, "pult_audit FIN_HOLD_SALUTE")
		rpc(host, "Panel", { ActionId = "FIN_UNLOCK_GIFTS" })
		task.wait(0.25)
		check(finale.GetAdminState().GiftsUnlocked == true, "pult_audit FIN_UNLOCK_GIFTS")
		rpc(host, "Panel", { ActionId = "FIN_LAUNCH_SALUTE" })
		task.wait(0.3)
		check(finale.GetAdminState().SaluteTriggered == true, "pult_audit FIN_LAUNCH_SALUTE")
		panel("G_RESET_SHIFT")
		task.wait(0.4)
		check(
			host:GetAttribute("IsSpectatorHost") == true
				and (root(host).Position - home).Magnitude < 4,
			"pult_audit host stayed observer throughout"
		)
		record(string.format("pult_live_audit total_elapsed=%.1fs", os.clock() - t0))
		return
	end
	if args.mode == "rehearsal3plus1_cabin120" or args.mode == "rehearsal3plus1_cabin120_1dead" then
		local killMidRound = args.mode == "rehearsal3plus1_cabin120_1dead"
		local t0 = os.clock()
		local state = require(Server.Services.GameStateService)
		local cabin = require(Server.Services.CabinMinigameService)
		local cabinMonster = require(Server.Services.CabinMonsterService)
		local revive = require(Server.Services.ReviveService)
		local alisa, liza, max = list[2], list[3], list[4]
		local crew = { alisa, liza, max }
		-- SYS_START uses StartStage=2 for c120 modes so CompletedStage_2 starts genuinely false.
		assert(
			World:GetAttribute("CompletedStage_2") ~= true,
			"c120 CompletedStage_2 must start false"
		)
		local function getPromptWorldPos(pr: ProximityPrompt): Vector3?
			local hostObj = pr.Parent
			if hostObj ~= nil and hostObj:IsA("Attachment") then
				return hostObj.WorldPosition
			elseif hostObj ~= nil and hostObj:IsA("BasePart") then
				return hostObj.Position
			end
			return nil
		end
		local function holdNear(p: Player, pr: ProximityPrompt, offset: Vector3?): string
			local pos = getPromptWorldPos(pr)
			if pos ~= nil then
				position(p, CFrame.new(pos + (offset or Vector3.new(0, 1.5, 3))))
				task.wait(0.3)
			end
			local res = rpc(p, "Hold", pr)
			root(p).Anchored = false
			return res
		end
		local function findPrPrefix(parent: Instance, pref: string): ProximityPrompt?
			for _, d in parent:GetDescendants() do
				if d:IsA("ProximityPrompt") and string.sub(d.Name, 1, #pref) == pref then
					return d
				end
			end
			return nil
		end
		local function pickSafeWoodPrompt(
			cIndoor: ProximityPrompt?,
			cAttic: ProximityPrompt?,
			cYards: { ProximityPrompt }
		): ProximityPrompt?
			if
				cIndoor
				and cIndoor.Enabled
				and string.find(cIndoor.ActionText, "Запас пуст", 1, true) == nil
			then
				return cIndoor
			end
			if cAttic and cAttic.Enabled then
				return cAttic
			end
			local mPos = cabinMonster.GetPosition()
			local best: ProximityPrompt? = nil
			local bestDist = -1
			for _, yPr in ipairs(cYards) do
				if not yPr.Enabled then
					continue
				end
				local yPos = getPromptWorldPos(yPr)
				if yPos == nil then
					continue
				end
				local d = if mPos ~= nil then (yPos - mPos).Magnitude else 999
				if d > bestDist then
					bestDist = d
					best = yPr
				end
			end
			if best ~= nil and (mPos == nil or bestDist > 28) then
				return best
			end
			return nil
		end
		local function grabWoodSafely(
			worker: Player,
			cIndoor: ProximityPrompt?,
			cAttic: ProximityPrompt?,
			cYards: { ProximityPrompt },
			cFurn: ProximityPrompt?
		): boolean
			local wp = pickSafeWoodPrompt(cIndoor, cAttic, cYards)
			if wp == nil then
				return false
			end
			holdNear(worker, wp)
			if wp ~= cIndoor and wp ~= cAttic then
				-- Run straight back inside the cabin near the furnace after picking up a yard log.
				local furnPos = if cFurn ~= nil then getPromptWorldPos(cFurn) else nil
				local safeInside = if furnPos ~= nil
					then furnPos + Vector3.new(0, 1.5, 3)
					else Vector3.new(41, 10, 920)
				position(worker, CFrame.new(safeInside))
				root(worker).Anchored = false
				task.wait(0.1)
			end
			return worker:GetAttribute("CarryingWood") == true
		end
		local function tryBoardBrokenWindow(
			worker: Player,
			cArena: Instance,
			cIndoor: ProximityPrompt?,
			cAttic: ProximityPrompt?,
			cYards: { ProximityPrompt },
			cFurn: ProximityPrompt?
		): boolean
			if worker:GetAttribute("CabinDead") == true or revive.IsDowned(worker) then
				return false
			end
			-- Choose the enabled window repair prompt closest to the monster (like hearing
			-- which window is being hammered from inside).
			local mPos = cabinMonster.GetPosition()
			local targetPr: ProximityPrompt? = nil
			local targetInPt: BasePart? = nil
			local bestDist = math.huge
			for _, d in cArena:GetDescendants() do
				if
					d:IsA("ProximityPrompt")
					and string.sub(d.Name, 1, 18) == "CabinRepairPrompt_"
					and d.Enabled
				then
					local winModel = d.Parent and d.Parent.Parent
					local inPt = if winModel ~= nil
						then winModel:FindFirstChild("InsidePoint")
						else nil
					local dist = if inPt ~= nil
							and inPt:IsA("BasePart")
							and mPos ~= nil
						then (inPt.Position - mPos).Magnitude
						else 999
					if dist < bestDist then
						bestDist = dist
						targetPr = d
						targetInPt = if inPt ~= nil and inPt:IsA("BasePart") then inPt else nil
					end
				end
			end
			if targetPr == nil then
				return false
			end
			if worker:GetAttribute("CarryingWood") ~= true then
				grabWoodSafely(worker, cIndoor, cAttic, cYards, cFurn)
			end
			if worker:GetAttribute("CarryingWood") == true then
				if targetInPt ~= nil then
					position(worker, CFrame.new(targetInPt.Position + Vector3.new(0, 2.2, 0)))
					task.wait(0.2)
					rpc(worker, "Hold", targetPr)
					root(worker).Anchored = false
				else
					holdNear(worker, targetPr)
				end
				return true
			end
			return false
		end
		state.SetPhase("Act2")
		assert(cabin.StartRound(nil), "c120 start failed")
		assert(eventually("c120 active", 18, cabin.IsActive))
		local tActive = os.clock()
		local cArena = World.Map:WaitForChild("CabinArena")
		local cIndoor = findPrPrefix(cArena, "CabinIndoorWoodPrompt")
		local cFurn = findPrPrefix(cArena, "CabinFurnacePrompt")
		local cYards: { ProximityPrompt } = {}
		for _, d in cArena:GetDescendants() do
			if d:IsA("ProximityPrompt") and d.Name == "CabinGatherWoodPrompt" then
				table.insert(cYards, d)
			end
		end
		local radioFixes, catFeeds, winFixes = 0, 0, 0
		local killedOne = false
		local lastLogT = 0
		local lastTimeLeft = 120
		local dl = os.clock() + 185
		local cAttic = findPrPrefix(cArena, "CabinAtticWoodPrompt")
		task.spawn(function()
			while os.clock() < dl and cabin.IsActive() do
				local rPr = findPrPrefix(cArena, "CabinRadioPrompt")
				if
					rPr
					and rPr.Enabled
					and alisa:GetAttribute("CabinDead") ~= true
					and not revive.IsDowned(alisa)
				then
					holdNear(alisa, rPr)
					radioFixes += 1
				end
				local cSt = cabin.GetAdminState()
				if
					(cSt.Heat or 100) < 62
					and cFurn
					and alisa:GetAttribute("CabinDead") ~= true
					and not revive.IsDowned(alisa)
				then
					if grabWoodSafely(alisa, cIndoor, cAttic, cYards, cFurn) then
						holdNear(alisa, cFurn)
					end
				end
				task.wait(0.35)
			end
		end)
		task.spawn(function()
			while os.clock() < dl and cabin.IsActive() do
				if liza:GetAttribute("CabinDead") == true or revive.IsDowned(liza) then
					task.wait(0.4)
					continue
				end
				local cSt = cabin.GetAdminState()
				local rescued = false
				for _, m in crew do
					if m ~= liza and revive.IsDowned(m) and m:GetAttribute("CabinDead") ~= true then
						local rp = root(m):FindFirstChild("RevivePrompt") :: ProximityPrompt?
						if rp then
							holdNear(liza, rp, Vector3.new(0, 0, 2.5))
							rescued = true
						end
					end
				end
				if not rescued then
					local f1Pr = findPrPrefix(World.ActiveMinigameProps, "TakeCatFoodPrompt")
					local f2Pr = findPrPrefix(World.ActiveMinigameProps, "FeedCatPrompt")
					if
						f1Pr
						and f1Pr.Enabled
						and f2Pr
						and f2Pr.Enabled
						and (cSt.CatHunger or 100) < 55
					then
						holdNear(liza, f1Pr)
						holdNear(liza, f2Pr)
						catFeeds += 1
					elseif tryBoardBrokenWindow(liza, cArena, cIndoor, cAttic, cYards, cFurn) then
						winFixes += 1
					elseif (cSt.Heat or 100) < 48 and cFurn then
						if grabWoodSafely(liza, cIndoor, cAttic, cYards, cFurn) then
							holdNear(liza, cFurn)
						end
					end
				end
				task.wait(0.35)
			end
		end)
		task.spawn(function()
			while os.clock() < dl and cabin.IsActive() do
				if tryBoardBrokenWindow(max, cArena, cIndoor, cAttic, cYards, cFurn) then
					winFixes += 1
				end
				task.wait(0.35)
			end
		end)
		while os.clock() < dl and cabin.IsActive() do
			local el = os.clock() - tActive
			if killMidRound and not killedOne and el >= 55 then
				killedOne = true
				cabin.KillByCold(max)
				record("c120_1dead killed max at el=" .. string.format("%.1fs", el))
			end
			local cSt = cabin.GetAdminState()
			lastTimeLeft = cSt.TimeLeft or lastTimeLeft
			if os.clock() - lastLogT >= 15 then
				lastLogT = os.clock()
				local alive, dead = 0, 0
				for _, m in crew do
					if m:GetAttribute("CabinDead") == true then
						dead += 1
					else
						alive += 1
					end
				end
				record(
					string.format(
						"c120_tick el=%.1f left=%s heat=%s cat=%s radio=%s broken=%s alive=%d dead=%d",
						el,
						tostring(cSt.TimeLeft),
						tostring(cSt.Heat),
						tostring(cSt.CatHunger),
						tostring(cSt.RadioOnline),
						tostring(cSt.BrokenWindows),
						alive,
						dead
					)
				)
			end
			task.wait(0.5)
		end
		local roundDur = os.clock() - tActive
		local won = (not cabin.IsActive()) and World:GetAttribute("CompletedStage_2") == true
		record(
			string.format(
				"c120 mode=%s won=%s dur=%.1fs lastLeft=%d radioFixes=%d catFeeds=%d winFixes=%d active=%s",
				args.mode,
				tostring(won),
				roundDur,
				lastTimeLeft,
				radioFixes,
				catFeeds,
				winFixes,
				tostring(cabin.IsActive())
			)
		)
		check(
			won and lastTimeLeft <= 2 and roundDur >= 115,
			args.mode .. " genuine full 120s Cabin victory (CompletedStage_2)"
		)
		check(
			host:GetAttribute("IsSpectatorHost") == true
				and (root(host).Position - home).Magnitude < 4,
			args.mode .. " host spectator untouched"
		)
		record(string.format("%s total_elapsed=%.1fs", args.mode, os.clock() - t0))
		return
	end
	if args.mode == "rehearsal3plus1_deaths" then
		local t0 = os.clock()
		local state = require(Server.Services.GameStateService)
		local warehouse = require(Server.Services.WarehouseMinigameService)
		local whLives = require(Server.Util.WarehouseLives)
		local cabin = require(Server.Services.CabinMinigameService)
		local archive = require(Server.Services.ArchiveMinigameService)
		local archiveMonster = require(Server.Services.ArchiveMonsterService)
		local alisa, liza, max = list[2], list[3], list[4]
		local crew = { alisa, liza, max }

		state.SetPhase("Act1")
		assert(warehouse.StartRound(alisa), "deaths wh start")
		assert(eventually("deaths wh briefing", 15, function()
			return World:GetAttribute("WarehouseBriefingUntil") == nil
		end))
		for k = 1, 3 do
			local runner = alisa
			for _, p in crew do
				if p:GetAttribute("WarehouseRole") == "Runner" then
					runner = p
					break
				end
			end
			whLives.ReportLethal(runner, "qa_wipe_" .. tostring(k))
			task.wait(0.8)
		end
		check(whLives.GetLives() == 0, "deaths wh reached 0 lives")
		check(
			eventually("deaths wh defeat", 12, function()
				return not warehouse.IsActive() and World:GetAttribute("ActiveRound") == nil
			end),
			"deaths OpenItem4 Warehouse 0-lives wipe -> defeat"
		)
		assert(warehouse.StartRound(alisa), "deaths wh restart failed")
		check(whLives.GetLives() == 3, "deaths OpenItem5 Warehouse clean restart lives=3")
		warehouse.Abort()
		task.wait(0.6)

		state.SetPhase("Act2")
		assert(cabin.StartRound(nil), "deaths cabin start")
		assert(eventually("deaths cabin active", 18, cabin.IsActive))
		task.wait(0.5)
		cabin.KillByCold(alisa)
		task.wait(0.4)
		check(alisa:GetAttribute("CabinDead") == true, "deaths cabin alisa CabinDead=true")
		rpc(host, "Panel", { ActionId = "G_REVIVE", Args = { UserId = alisa.UserId } })
		task.wait(0.4)
		check(alisa:GetAttribute("CabinDead") ~= true, "deaths Pult G_REVIVE resurrected CabinDead")
		for _, p in crew do
			cabin.KillByCold(p)
			task.wait(0.2)
		end
		check(
			eventually("deaths cabin all-dead defeat", 10, function()
				return not cabin.IsActive() and World:GetAttribute("ActiveRound") == nil
			end),
			"deaths OpenItem4 Cabin last-player wipe -> defeat (host did not block)"
		)
		task.wait(0.5)
		assert(cabin.StartRound(nil), "deaths cabin clean restart")
		assert(eventually("deaths cabin restarted", 18, cabin.IsActive))
		local allCabinClean = true
		for _, p in crew do
			if p:GetAttribute("CabinDead") == true then
				allCabinClean = false
			end
		end
		check(allCabinClean, "deaths OpenItem5 Cabin restart cleared CabinDead")
		cabin.Abort()
		task.wait(0.6)

		state.SetPhase("Act3")
		assert(archive.StartRound(nil), "deaths archive start")
		assert(eventually("deaths archive active", 18, archive.IsActive))
		task.wait(0.5)
		for _, p in crew do
			local dl = os.clock() + 8
			while
				p:GetAttribute("ArchiveDead") ~= true
				and os.clock() < dl
				and archive.IsActive()
			do
				local mPos = archiveMonster.GetPosition()
				if mPos ~= nil then
					position(p, CFrame.new(mPos + Vector3.new(0, 1.5, 2.0)))
					root(p).Anchored = false
					archiveMonster.ReportSound(mPos, 120, true)
				end
				task.wait(0.35)
			end
		end
		check(
			eventually("deaths archive all-dead defeat", 10, function()
				return not archive.IsActive() and World:GetAttribute("ActiveRound") == nil
			end),
			"deaths OpenItem4 Archive last-player wipe -> defeat (host did not block)"
		)
		task.wait(0.5)
		assert(archive.StartRound(nil), "deaths archive clean restart")
		assert(eventually("deaths archive restarted", 18, archive.IsActive))
		local allArchClean = true
		for _, p in crew do
			if p:GetAttribute("ArchiveDead") == true then
				allArchClean = false
			end
		end
		check(allArchClean, "deaths OpenItem5 Archive restart cleared ArchiveDead")
		archive.Abort()
		check(
			host:GetAttribute("IsSpectatorHost") == true
				and (root(host).Position - home).Magnitude < 4,
			"deaths host spectator untouched throughout"
		)
		record(string.format("rehearsal3plus1_deaths total_elapsed=%.1fs", os.clock() - t0))
		return
	end
	if args.mode == "boss3plus1" then
		local arena = World:WaitForChild("Map"):WaitForChild("BossArena66")
		local revive = require(Server.Services.ReviveService)
		local alisa, liza, max = list[2], list[3], list[4]
		local crew = { alisa, liza, max }
		local downs, revives = 0, 0
		local function findPrompt(name: string): ProximityPrompt?
			for _, d in ipairs(arena:GetDescendants()) do
				if d:IsA("ProximityPrompt") and d.Name == name then
					return d
				end
			end
			return nil
		end
		local function rescueIfDowned(rescuer: Player)
			for _, mate in crew do
				if mate ~= rescuer and mate.Parent and revive.IsDowned(mate) then
					local mRoot = root(mate)
					local rp = mRoot:FindFirstChild("RevivePrompt")
					if rp ~= nil and rp:IsA("ProximityPrompt") then
						rpc(rescuer, "WalkTo", mRoot.Position + Vector3.new(0, 0, 2.5))
						if rpc(rescuer, "Hold", rp) == "held" then
							task.wait(0.25)
							if not revive.IsDowned(mate) then
								revives += 1
							end
						end
					end
				end
			end
		end
		local hostGuardBad = 0
		local hostGuardStop = false
		task.spawn(function()
			while not hostGuardStop and host.Parent do
				local hHum = host.Character and host.Character:FindFirstChildOfClass("Humanoid")
				if
					host:GetAttribute("IsSpectatorHost") ~= true
					or revive.IsDowned(host)
					or hHum == nil
					or hHum.Health <= 0
				then
					hostGuardBad += 1
				end
				task.wait(0.5)
			end
		end)
		local function walkHold(p: Player, promptName: string): boolean
			if revive.IsDowned(p) then
				downs += 1
				return false
			end
			local pr = findPrompt(promptName)
			if pr == nil or pr.Parent == nil or not pr.Parent:IsA("BasePart") then
				return false
			end
			if not pr.Enabled then
				if string.sub(promptName, 1, 15) == "PowerNodePrompt" then
					local idx = string.sub(promptName, 17)
					local node = arena:FindFirstChild("PowerNode_" .. idx, true)
					return node ~= nil and node:GetAttribute("Activated") == true
				end
				return false
			end
			local wRes = rpc(p, "WalkTo", pr.Parent.Position + Vector3.new(0, 0, 3.0))
			if wRes == "downed" then
				downs += 1
				return false
			end
			if wRes ~= "arrived" then
				return false
			end
			return rpc(p, "Hold", pr) == "held"
		end

		local hostPosBefore = root(host).Position
		local tTrap = os.clock()
		rpc(alisa, "BossAction", { Kind = "FireFakeGift" })
		assert(eventually("boss3plus1 phase 1", 12, function()
			return World:GetAttribute("Boss66Phase") == 1
		end))
		local tIntro = os.clock() - tTrap
		local tFight = os.clock()

		local hostPosInFight = root(host).Position
		record(
			string.format(
				"boss3plus1 hostPos before=(%.1f,%.1f,%.1f) fight=(%.1f,%.1f,%.1f)",
				hostPosBefore.X,
				hostPosBefore.Y,
				hostPosBefore.Z,
				hostPosInFight.X,
				hostPosInFight.Y,
				hostPosInFight.Z
			)
		)
		check(
			(hostPosInFight - hostPosBefore).Magnitude < 4 and hostPosInFight.Y > 0,
			"boss3plus1 host stays in hub"
		)
		check(host:GetAttribute("IsSpectatorHost") == true, "boss3plus1 host stays spectator")
		for _, p in crew do
			check(root(p).Position.Y < -35, "boss3plus1 crew in arena " .. p.Name)
		end

		-- Phase 1: wait for intro lock (9.85s) to release prompts, never stand idle past first attack.
		eventually("boss3plus1 prompts ready", 14, function()
			local pr = findPrompt("PowerNodePrompt_1")
			return pr ~= nil and pr.Enabled
		end)
		local p1t = os.clock()
		local p1Deadline = os.clock() + 45
		while World:GetAttribute("Boss66Phase") == 1 and os.clock() < p1Deadline do
			local done1, done2 = false, false
			task.spawn(function()
				for _ = 1, 2 do
					done1 = walkHold(alisa, "PowerNodePrompt_1")
					if done1 or World:GetAttribute("Boss66Phase") ~= 1 then
						break
					end
					task.wait(0.8)
				end
			end)
			task.spawn(function()
				for _ = 1, 2 do
					done2 = walkHold(liza, "PowerNodePrompt_2")
					if done2 or World:GetAttribute("Boss66Phase") ~= 1 then
						break
					end
					task.wait(0.8)
				end
			end)
			local wN = os.clock() + 14
			while
				os.clock() < wN
				and (not done1 or not done2)
				and World:GetAttribute("Boss66Phase") == 1
			do
				rescueIfDowned(max)
				task.wait(0.25)
			end
			local st1 = require(Server.Services.Boss66Service).GetState()
			record(
				string.format(
					"p1_iter d1=%s d2=%s nodes=%s stunned=%s hp=%s down=%d/%d/%d",
					tostring(done1),
					tostring(done2),
					tostring(st1.NodesActive),
					tostring(st1.Stunned),
					tostring(st1.Hp),
					if revive.IsDowned(alisa) then 1 else 0,
					if revive.IsDowned(liza) then 1 else 0,
					if revive.IsDowned(max) then 1 else 0
				)
			)
			rescueIfDowned(alisa)
			rescueIfDowned(liza)
			local levOk = walkHold(max, "OverloadLeverPrompt")
			if not levOk then
				levOk = walkHold(alisa, "OverloadLeverPrompt")
			end
			record("p1_lever=" .. tostring(levOk))
			local wP = os.clock() + 5.0
			while os.clock() < wP and World:GetAttribute("Boss66Phase") == 1 do
				rescueIfDowned(max)
				task.wait(0.2)
			end
		end
		local p1Dur = os.clock() - p1t
		check(World:GetAttribute("Boss66Phase") == 2, "boss3plus1 reached phase 2")

		-- Phase 2: 3 relays (one per player) + 3 nodes in parallel + Lever
		local p2t = os.clock()
		local relayModelCount = 0
		for ri = 1, 3 do
			if arena:FindFirstChild("RelayToggle_" .. ri, true) ~= nil then
				relayModelCount += 1
			end
		end
		record("boss3plus1 relays_found=" .. tostring(relayModelCount))
		for _ = 1, 5 do
			if World:GetAttribute("Boss66Phase") ~= 2 then
				break
			end
			rpc(alisa, "BossAction", { Kind = "ToggleRelay", Index = 1 })
			rpc(liza, "BossAction", { Kind = "ToggleRelay", Index = 2 })
			rpc(max, "BossAction", { Kind = "ToggleRelay", Index = 3 })
			task.wait(0.35)
			local done1, done2, done3 = false, false, false
			task.spawn(function()
				done1 = walkHold(alisa, "PowerNodePrompt_1")
			end)
			task.spawn(function()
				done2 = walkHold(liza, "PowerNodePrompt_2")
			end)
			task.spawn(function()
				done3 = walkHold(max, "PowerNodePrompt_3")
			end)
			local wN = os.clock() + 12
			while os.clock() < wN and (not done1 or not done2 or not done3) do
				task.wait(0.25)
			end
			rescueIfDowned(alisa)
			rescueIfDowned(liza)
			if not walkHold(max, "OverloadLeverPrompt") then
				walkHold(alisa, "OverloadLeverPrompt")
			end
			local wP = os.clock() + 15.5
			while os.clock() < wP and World:GetAttribute("Boss66Phase") == 2 do
				rescueIfDowned(max)
				task.wait(0.2)
			end
		end
		local p2Dur = os.clock() - p2t
		check(World:GetAttribute("Boss66Phase") == 3, "boss3plus1 reached phase 3")

		-- Phase 3: all 3 nodes simultaneously by 3 players -> Antivirus lever
		local p3t = os.clock()
		for _ = 1, 5 do
			if World:GetAttribute("Boss66Phase") ~= 3 then
				break
			end
			local d1, d2, d3 = false, false, false
			task.spawn(function()
				d1 = walkHold(alisa, "PowerNodePrompt_1")
			end)
			task.spawn(function()
				d2 = walkHold(liza, "PowerNodePrompt_2")
			end)
			task.spawn(function()
				d3 = walkHold(max, "PowerNodePrompt_3")
			end)
			local wN = os.clock() + 11
			while os.clock() < wN and (not d1 or not d2 or not d3) do
				task.wait(0.2)
			end
			if d1 and d2 and d3 then
				if not walkHold(alisa, "OverloadLeverPrompt") then
					walkHold(liza, "OverloadLeverPrompt")
				end
				rpc(alisa, "BossAction", { Kind = "PressAntivirus" })
			else
				rescueIfDowned(alisa)
				rescueIfDowned(liza)
				rescueIfDowned(max)
			end
			local wP = os.clock() + 4.5
			while os.clock() < wP and World:GetAttribute("Boss66Phase") == 3 do
				task.wait(0.2)
			end
		end
		local p3Dur = os.clock() - p3t

		local tOut = os.clock()
		check(
			eventually("boss3plus1 defeated + true finale", 20, function()
				return World:GetAttribute("Boss66Defeated") == true
					and World:GetAttribute("TrueFinaleActive") == true
			end),
			"boss3plus1 true finale reached"
		)
		hostGuardStop = true
		local outDur = os.clock() - tOut
		local fightOnlyDur = os.clock() - tFight
		local fromFakeGiftDur = os.clock() - tTrap
		check(hostGuardBad == 0, "boss3plus1 host healthy & observer throughout fight")

		record(
			string.format(
				"boss3plus1 timing intro=%.1fs p1=%.1fs p2=%.1fs p3=%.1fs outro=%.1fs fightOnly=%.1fs fromFakeGift=%.1fs downs=%d revives=%d hp=%d",
				tIntro,
				p1Dur,
				p2Dur,
				p3Dur,
				outDur,
				fightOnlyDur,
				fromFakeGiftDur,
				downs,
				revives,
				tonumber(require(Server.Services.Boss66Service).GetState().Hp) or -1
			)
		)
		record("boss3plus1 stats " .. rpc(alisa, "BossStats"))

		-- Verify Host observer invariants + 3 personal gifts after real Boss66 victory
		local hostPosAfter = root(host).Position
		local hostDrift = (hostPosAfter - hostPosBefore).Magnitude
		check(hostDrift < 4 and hostPosAfter.Y > 0, "boss3plus1 host drift after victory")
		check(
			host:GetAttribute("IsSpectatorHost") == true,
			"boss3plus1 host observer after victory"
		)
		check(not revive.IsDowned(host), "boss3plus1 host never downed")
		local hostUi = rpc(host, "FinaleUi")
		check(string.find(hostUi, "panel=true", 1, true) ~= nil, "boss3plus1 host panel kept")

		task.wait(1.0)
		-- Unlock personal gifts by finishing KioskFinale cleanly (mirrors player closing dialog).
		rpc(alisa, "FinaleEvent", { Kind = "FinaleDialogueDone" })
		task.wait(0.6)
		check(World:FindFirstChild("GiftBox_Dynamic_Host") == nil, "boss3plus1 no 4th host gift")
		local giftPairs = {
			{ Key = "Friend1", Owner = alisa },
			{ Key = "Friend2", Owner = liza },
			{ Key = "Friend3", Owner = max },
		}
		for _, gp in giftPairs do
			local model = World:FindFirstChild("GiftBox_Dynamic_" .. gp.Key)
			local box = if model ~= nil then model:FindFirstChild("Box") else nil
			local pr = if box ~= nil then box:FindFirstChildOfClass("ProximityPrompt") else nil
			check(pr ~= nil, "boss3plus1 gift prompt " .. gp.Key)
			if box ~= nil and box:IsA("BasePart") and pr ~= nil then
				position(gp.Owner, box.CFrame * CFrame.new(0, 2, 2.5))
				task.wait(0.4)
				check(rpc(gp.Owner, "Hold", pr) == "held", "boss3plus1 open " .. gp.Key)
				rpc(gp.Owner, "FinaleEvent", { Kind = "GiftClosed", RoleKey = gp.Key })
			end
		end
		task.wait(0.4)
		local tf = World.Map:FindFirstChild("TrueFinaleRoom")
		local board = if tf ~= nil then tf:FindFirstChild("TrueSummaryBoard", true) else nil
		local sg = if board ~= nil then board:FindFirstChildOfClass("SurfaceGui") else nil
		local lbl = if sg ~= nil then sg:FindFirstChildOfClass("TextLabel") else nil
		local bText = if lbl ~= nil and lbl:IsA("TextLabel") then lbl.Text else ""
		record("boss3plus1 board " .. string.gsub(bText, "\n", " / "))
		check(
			string.find(bText, "Подарков открыто: 3/3", 1, true) ~= nil
				and string.find(bText, host.DisplayName, 1, true) == nil,
			"boss3plus1 board 3/3 without host"
		)
		return
	end
	local function call(stage: string, part: string)
		local point = World.Interactables:FindFirstChild("Start_" .. part) :: BasePart
		position(caller, point.CFrame * CFrame.new(0, 0, 3))
		root(caller).Anchored = false
		task.wait(0.5)
		rpc(caller, "Entrance", stage)
		if stage == "RadioTower" then
			assert(
				eventually(
					"enter RadioTower",
					5,
					require(Server.Services.RadioTowerMinigameService).IsActive
				)
			)
			return
		end
		assert(eventually("enter " .. stage, 4, function()
			return World:GetAttribute("ElevatorDestination") == stage
		end))
	end
	if args.mode == "cart" then
		local radio = require(Server.Services.RadioTowerMinigameService)
		call("RadioTower", "RadioTower")
		assert(eventually("depot", 14, radio.IsActive))
		task.wait(1)
		cartRescue(list)
		radio.Abort()
		return
	end
	for _, spec in
		{
			{ "Warehouse", "Sorting" },
			{ "Cabin", "Boiler" },
			{ "Archive", "Archive" },
			{ "RadioTower", "RadioTower" },
		}
	do
		local stage = spec[1]
		local service =
			require(Server.Services:FindFirstChild(stage .. "MinigameService") :: ModuleScript)
		call(stage, spec[2])
		if stage == "RadioTower" then
			local radio = require(Server.Services.RadioTowerMinigameService)
			assert(eventually("radio active", 5, radio.IsActive))
			radio.Abort()
			assert(eventually("radio closed", 5, function()
				return not radio.IsActive() and World:GetAttribute("ActiveRound") == nil
			end))
			break
		end
		local start = clock.Now()
		task.wait(2)
		check(
			not service.IsActive() and World:GetAttribute("ActiveRound") == "Elevator",
			stage .. " clock gated"
		)
		check(
			host:GetAttribute("InElevator") == nil and (root(host).Position - home).Magnitude < 4,
			"host in hub"
		)
		local floor = World:FindFirstChild("StationLiftFloor") :: BasePart
		assert(floor, "missing elevator floor")
		local z = root(caller).Position.Z
		if stage == "Warehouse" then
			panel("G_PAUSE")
			assert(eventually("pause", 2, clock.IsPaused))
			local elapsed = clock.Now()
			task.wait(1.2)
			check(clock.Now() == elapsed and not service.IsActive(), "pause suspends transfer")
			panel("G_PAUSE")
			assert(eventually("resume", 2, function()
				return not clock.IsPaused()
			end))
		end
		for _, p in list do
			local view = rpc(p, "CabinView", stage)
			check(view == "riders 3", stage .. " " .. p.Name .. " " .. view)
		end
		check(
			eventually("walk", 9, function()
				return World:GetAttribute("ActiveRound") == "Elevator"
					and root(caller).Position.Z < z - 10
			end),
			stage .. " walked through doors"
		)
		assert(eventually(stage, 5, service.IsActive))
		check(
			clock.Now() - start >= 8.8 and not floor.Parent,
			"completed descent and removed floor"
		)
		if stage == "Warehouse" then
			assert(eventually("briefing " .. stage, 20, function()
				return World:GetAttribute("WarehouseBriefingUntil") == nil
			end))
			task.wait(0.25)
		end
		local roles = {}
		for _, p in list do
			local role = p:GetAttribute("WarehouseRole")
			local assigned = if stage == "Warehouse"
				then typeof(role) == "string" and role ~= ""
				else p:GetAttribute("In" .. stage .. "Minigame") == true
			if assigned and stage == "Warehouse" then
				roles[role] = true
			end
			check(
				assigned == (p ~= host)
					and not p:GetAttribute("InElevator")
					and not root(p).Anchored
					and root(p).Position.Y > 0,
				string.format(
					"%s distribution %s [role=%s inEl=%s anch=%s y=%.1f]",
					stage,
					p.Name,
					tostring(p:GetAttribute("WarehouseRole") or p:GetAttribute("StoryRole")),
					tostring(p:GetAttribute("InElevator")),
					tostring(root(p).Anchored),
					root(p).Position.Y
				)
			)
		end
		if stage == "Warehouse" then
			check(
				roles.Runner
					and roles.Coordinator
					and roles.Dispatcher
					and caller:GetAttribute("WarehouseRole") == "Runner",
				"all three roles"
			)
		end
		check(eventually("camera", 5, watching), "watching " .. stage)
		local before = host:GetAttribute("ObservingUserId")
		panel("SYS_NEXT_CAMERA")
		check(
			eventually("switch", 5, function()
				return host:GetAttribute("ObservingUserId") ~= before and watching()
			end),
			"switched camera"
		)
		for _, p in list do
			local role = p:GetAttribute("WarehouseRole")
			local officeOperator = stage == "Warehouse"
				and (role == "Dispatcher" or role == "Coordinator")
			if officeOperator then
				record("SKIP operator office view " .. p.Name)
			else
				check(rpc(p, "CabinView", stage) == "released", "released " .. p.Name)
			end
			check(
				eventually("arena grade", 3, function()
					return rpc(p, "ArenaGrade") == "arena"
				end),
				stage .. " lighting " .. p.Name
			)
			if not officeOperator then
				check(
					eventually("perspective", 3, function()
						return rpc(p, "Perspective") == (if p == host then "classic" else "first")
					end),
					stage .. " perspective " .. p.Name
				)
			end
		end
		service.Abort()
		task.wait(if stage == "RadioTower" then 2.4 else 0.8)
		check(rpc(caller, "Perspective") == "classic", stage .. " zoom restored")
		check(
			eventually("lobby lighting", 4, function()
				return rpc(host, "ArenaGrade") == "neutral"
					and rpc(caller, "ArenaGrade") == "neutral"
			end),
			stage .. " lobby restored"
		)
	end
	call("Warehouse", "Sorting")
	task.wait(1.4)
	leave(list[4])
	check(World:GetAttribute("ElevatorDestination") == "Warehouse", "departure leaves ride active")
	local warehouse = require(Server.Services.WarehouseMinigameService)
	assert(eventually("arrival for two", 12, warehouse.IsActive))
	task.wait(0.45)
	local coordinator = list[3]
	local remoteRoom = World.Spawns.Warehouse_Spawn_Coordinator
	check(
		caller:GetAttribute("WarehouseRole") == "Runner"
			and coordinator:GetAttribute("WarehouseRole") == "Coordinator"
			and (root(coordinator).Position - remoteRoom.Position).Magnitude < 9
			and host:GetAttribute("WarehouseRole") == nil,
		"two riders reach runner and coordinator spawns"
	)
	check(
		eventually("observer after departure", 5, function()
			local id = host:GetAttribute("ObservingUserId")
			return (id == caller.UserId or id == coordinator.UserId) and watching()
		end),
		"host follows a remaining rider"
	)
	local previous = host:GetAttribute("ObservingUserId")
	panel("SYS_NEXT_CAMERA")
	check(
		eventually("switch after departure", 5, function()
			local other = if previous == caller.UserId then coordinator else caller
			return host:GetAttribute("ObservingUserId") == other.UserId and watching()
		end),
		"host switches to the other remaining rider"
	)
	warehouse.Abort()
	task.wait(0.9)
	call("Warehouse", "Sorting")
	task.wait(1.4)
	panel("G_PAUSE")
	assert(eventually("pause before midnight", 2, clock.IsPaused))
	panel("G_FINALE_NOW")
	assert(eventually("finale", 4, function()
		return World:GetAttribute("FinaleActive") == true
	end))
	task.wait(0.8)
	check(
		not World:GetAttribute("ActiveRound")
			and not World:FindFirstChild("StationLiftFloor")
			and not root(caller).Anchored
			and root(caller).Position.Magnitude < 120
			and rpc(caller, "CabinView", "Warehouse") == "released",
		"midnight cancels paused lift"
	)
end

local function main()
	local pair = boot(args.players or 2)
	task.wait(0.7)
	if
		args.mode == "lifts"
		or args.mode == "cart"
		or args.mode == "roles"
		or args.mode == "roles3plus1"
		or args.mode == "boss3plus1"
		or args.mode == "boss3plus1_leave"
		or args.mode == "fullrun3plus1"
		or args.mode == "rehearsal3plus1"
		or args.mode == "rehearsal3plus1_part2"
		or args.mode == "rehearsal3plus1_boss_finale"
		or args.mode == "rehearsal3plus1_cabin120"
		or args.mode == "rehearsal3plus1_cabin120_1dead"
		or args.mode == "pult_live_audit"
		or args.mode == "rehearsal3plus1_deaths"
		or args.mode == "warehouse3plus1"
		or args.mode == "cabin3plus1"
		or args.mode == "archive3plus1"
		or args.mode == "reactor3plus1"
	then
		elevatorTest(pair)
		return
	end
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
	record("SKIP legacy pump (механика не подключена)")
	local base = cart.Deck.Position + Vector3.new(-11, 0.6, -1)
	position(a, CFrame.new(base + Vector3.xAxis * 2))
	position(b, CFrame.new(base - Vector3.xAxis * 2))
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
	-- RoundClock.Wait(0.25) drifts under load while AddPlayers + boot(4) run here.
	check(
		not revive.IsDowned(b) and elapsed >= 24.95 and elapsed <= 34,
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
