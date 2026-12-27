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
	local function panel(id: string)
		rpc(host, "Panel", { ActionId = id, Args = { StartStage = 4 } })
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
				if mate ~= rescuer and revive.IsDowned(mate) then
					local mRoot = root(mate)
					local rp = mRoot:FindFirstChild("RevivePrompt")
					if rp ~= nil and rp:IsA("ProximityPrompt") then
						rpc(rescuer, "WalkTo", mRoot.Position + Vector3.new(0, 0, 2.5))
						if rpc(rescuer, "Hold", rp) == "held" then
							revives += 1
						end
					end
				end
			end
		end
		local function walkHold(p: Player, promptName: string): boolean
			if revive.IsDowned(p) then
				downs += 1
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

		-- Phase 1: Alisa -> Node 1, Liza -> Node 2 in parallel; Max rescues or pulls Lever
		local p1t = os.clock()
		local p1Deadline = os.clock() + 55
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
			rescueIfDowned(alisa)
			rescueIfDowned(liza)
			if not walkHold(max, "OverloadLeverPrompt") then
				walkHold(alisa, "OverloadLeverPrompt")
			end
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
			local wP = os.clock() + 5.5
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
		local outDur = os.clock() - tOut
		local totalDur = os.clock() - tFight

		record(
			string.format(
				"boss3plus1 timing intro=%.1fs p1=%.1fs p2=%.1fs p3=%.1fs outro=%.1fs total=%.1fs downs=%d revives=%d",
				tIntro,
				p1Dur,
				p2Dur,
				p3Dur,
				outDur,
				totalDur,
				downs,
				revives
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
			end
		end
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
