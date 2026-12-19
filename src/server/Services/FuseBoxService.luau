--!strict
-- An optional activity at the station. It yields immediately to a team round.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local MinigameConfig = require(ReplicatedStorage.Shared.Config.MinigameConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Trove = require(ReplicatedStorage.Packages.Trove)
local RoundClock = require(script.Parent.Parent.Util.RoundClock)
local RoundLifecycle = require(script.Parent.Parent.Util.RoundLifecycle)
local GameStateService = require(script.Parent.GameStateService)
local EconomyService = require(script.Parent.EconomyService)
local NoiseService = require(script.Parent.NoiseService)

local FuseBoxService = {}
local config = MinigameConfig.FuseBox
local definition = MinigameConfig.Definitions.FuseBox
local service = Trove.new()
local session = service:Extend()
local random = Random.new()
local serial = 0

local function createSequence(length: number): { number }
	local result = {}
	for i = 1, length do
		local pick = random:NextInteger(1, 4)
		if i > 1 and result[i - 1] == pick then
			pick = pick % 4 + 1
		end
		table.insert(result, pick)
	end
	return result
end

function FuseBoxService.Init()
	Workspace:SetAttribute("CircuitOnline", false)
end

function FuseBoxService.Start()
	local event = RemoteNames.GetEvent(RemoteNames.Events.FuseBox)
	local inter = Workspace:FindFirstChild("Interactables")
	local anchor = inter and inter:FindFirstChild("Start_FuseBox")
	local prompt = anchor and anchor:FindFirstChildOfClass("ProximityPrompt")
	if not event or not anchor or not anchor:IsA("BasePart") or not prompt then
		warn("FuseBoxService: missing switchboard or prompt")
		return
	end
	local map = Workspace:FindFirstChild("Map")
	local room = map and map:FindFirstChild("Wing2_Boiler")
	local board = room and room:FindFirstChild("Station66_Switchboard")
	local status = board and board:FindFirstChild("CircuitStatus", true)
	local lamps: { [number]: BasePart } = {}
	for i = 1, 4 do
		local lamp = board and board:FindFirstChild("Relay" .. i)
		if lamp and lamp:IsA("BasePart") then
			lamps[i] = lamp
		end
	end
	local operator: Player? = nil
	local function eligible()
		return RoundLifecycle.IsIdle()
			and Workspace:GetAttribute("ShiftStarted") == true
			and GameStateService.GetCurrentPhase() == "Act2"
			and not Workspace:GetAttribute("CircuitOnline")
	end
	local function inReach(player: Player)
		local c = player.Character
		local root = c and c:FindFirstChild("HumanoidRootPart")
		local hum = c and c:FindFirstChildOfClass("Humanoid")
		return root
			and root:IsA("BasePart")
			and hum
			and hum.Health > 0
			and not player:GetAttribute("IsDowned")
			and not player:GetAttribute("IsSpectatorHost")
			and (root.Position - anchor.Position).Magnitude
				<= prompt.MaxActivationDistance + 1.5
	end
	local function display(text: string, lit: number?)
		local online = Workspace:GetAttribute("CircuitOnline") == true
		if status and status:IsA("TextLabel") then
			status.Text = text
			status.TextColor3 = if online
				then Color3.fromHex("82efd1")
				else Color3.fromHex("ffcf87")
		end
		for i, lamp in lamps do
			lamp.Material = if online or i == lit then Enum.Material.Neon else Enum.Material.Metal
			lamp.Color =
				Color3.fromHex(if online then "4fd9b5" elseif i == lit then "ffdb87" else "395660")
		end
	end
	local function refresh()
		prompt.Enabled = operator == nil and eligible() and not RoundClock.IsPaused()
		if not operator then
			display(
				if Workspace:GetAttribute("CircuitOnline")
					then "В СЕТИ"
					elseif eligible() then "ГОТОВ"
					else "ОЖИДАНИЕ"
			)
		end
	end
	local function close(reason: string)
		local player = operator
		if not player then
			return
		end
		operator = nil
		session:Clean()
		if player.Parent == Players then
			player:SetAttribute("AtSwitchboard", nil)
			event:FireClient(player, { Mode = reason, Id = serial })
		end
		refresh()
	end
	local function stateChanged()
		if operator and not eligible() then
			close("Closed")
		else
			refresh()
		end
	end
	service:Connect(GameStateService.PhaseChanged, stateChanged)
	for _, attr in { "ActiveRound", "Paused", "ShiftStarted", "FinaleActive" } do
		service:Connect(Workspace:GetAttributeChangedSignal(attr), stateChanged)
	end
	service:Connect(Players.PlayerRemoving, function(player)
		if operator == player then
			close("Closed")
		end
	end)
	refresh()
	service:Connect(prompt.Triggered, function(player: Player)
		if
			not prompt.Enabled
			or operator
			or not eligible()
			or RoundClock.IsPaused()
			or not inReach(player)
		then
			return
		end
		operator = player
		serial += 1
		local id = serial
		player:SetAttribute("AtSwitchboard", true)
		refresh()
		local stage = 1
		local sequence = createSequence(config.Lengths[stage])
		local expires = RoundClock.Now() + definition.DurationSeconds
		local nextAt = RoundClock.Now() + 0.85
		local mode = "Ready"
		local index = 0
		local lit = 0
		local remaining = definition.DurationSeconds
		local revision = 1
		local function send()
			event:FireClient(player, {
				Mode = mode,
				Id = id,
				Stage = stage,
				Index = index,
				Count = #sequence,
				Lit = lit,
				Time = remaining,
				Revision = revision,
			})
		end
		local function replay(message: string)
			mode = message
			index, lit = 0, 0
			revision += 1
			nextAt = RoundClock.Now() + 1.10
			display(if mode == "Miss" then "СБОЙ" else "СМОТРИ")
			send()
		end
		display("СМОТРИ")
		send()
		session:Connect(
			event.OnServerEvent,
			function(from: Player, token: unknown, action: unknown, attempt: unknown)
				if player ~= from or player ~= operator or token ~= id then
					return
				end
				if action == "Exit" then
					close("Closed")
					return
				end
				if
					mode ~= "Input"
					or attempt ~= revision
					or RoundClock.IsPaused()
					or not eligible()
					or RoundClock.Now() >= expires
					or not inReach(player)
				then
					return
				end
				if action == "Replay" then
					replay("Ready")
					return
				end
				if typeof(action) ~= "number" or action % 1 ~= 0 or action < 1 or action > 4 then
					return
				end
				if action ~= sequence[index + 1] then
					NoiseService.AddNoise(definition.FailureNoisePenalty, anchor.Position)
					replay("Miss")
					return
				end
				index += 1
				lit = action
				display("ВВОД", lit)
				if index < #sequence then
					send()
					return
				end
				if stage < #config.Lengths then
					stage += 1
					sequence = createSequence(config.Lengths[stage])
					replay("Next")
					return
				end
				-- Take ownership of the single reward before notifying any clients.
				Workspace:SetAttribute("CircuitOnline", true)
				close("Success")
				for _, member in Players:GetPlayers() do
					if not member:GetAttribute("IsSpectatorHost") then
						EconomyService.AddTokens(member, definition.BaseReward)
						if member ~= player then
							event:FireClient(member, { Mode = "Powered" })
						end
					end
				end
			end
		)
		local lastCheck = 0
		session:Connect(RunService.Heartbeat, function()
			local now = RoundClock.Now()
			if operator ~= player or RoundClock.IsPaused() or now - lastCheck < 0.04 then
				return
			end
			lastCheck = now
			if not eligible() or not inReach(player) then
				close("Closed")
				return
			end
			if now >= expires then
				close("Expired")
				return
			end
			local seconds = math.ceil(expires - now)
			local changed = seconds ~= remaining
			remaining = seconds
			if mode ~= "Input" and now >= nextAt then
				if lit > 0 then
					lit = 0
					nextAt = now + config.GapSeconds
				elseif index < #sequence then
					index += 1
					lit = sequence[index]
					mode = "Watch"
					nextAt = now + config.FlashSeconds
				else
					mode = "Input"
					index = 0
				end
				display(if mode == "Input" then "ВВОД" else "СМОТРИ", lit)
				changed = true
			end
			if changed then
				send()
			end
		end)
	end)
end

function FuseBoxService.Destroy()
	service:Clean()
end

return FuseBoxService
