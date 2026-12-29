--!strict

local RoundClock = require(script.Parent.Parent.Util.RoundClock)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local MinigameConfig = require(ReplicatedStorage.Shared.Config.MinigameConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Trove = require(ReplicatedStorage.Packages.Trove)

local ArchiveMonsterService = require(script.Parent.ArchiveMonsterService)
local CabinMinigameService = require(script.Parent.CabinMinigameService)
local CabinMonsterService = require(script.Parent.CabinMonsterService)
local InventoryService = require(script.Parent.InventoryService)
local MonsterService = require(script.Parent.MonsterService)
local RadioTowerHordeService = require(script.Parent.RadioTowerHordeService)
local RadioTowerMinigameService = require(script.Parent.RadioTowerMinigameService)
local ReviveService = require(script.Parent.ReviveService)
local ZoneService = require(script.Parent.ZoneService)

local ItemService = {}

local USE_COOLDOWN_SECONDS = 0.4
local TICK_INTERVAL = 0.25
local RADAR_INTERVAL = 0.25

local _trove = Trove.new()
local _initialized = false

local _battery: { [Player]: number } = {}
local _flashlightOn: { [Player]: boolean } = {}
local _coldLevel: { [Player]: number } = {}
local _thermosUntil: { [Player]: number } = {}
local _lastSpeedMultiplier: { [Player]: number } = {}
local _lastColdDamageAt: { [Player]: number } = {}
local _wasDowned: { [Player]: boolean } = {}
local _wasInCabin: { [Player]: boolean } = {}
local _lastUseTime: { [Player]: number } = {}

local function getShopPropTemplate(name: string): Instance?
	local assets = ServerStorage:FindFirstChild("Assets")
	local shopProps = if assets ~= nil then assets:FindFirstChild("ShopProps") else nil
	if shopProps == nil then
		return nil
	end
	return shopProps:FindFirstChild(name)
end

local function syncFlashlightAccessory(player: Player)
	local char = player.Character
	if char == nil then
		return
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum == nil then
		return
	end

	local existing = char:FindFirstChild("ProFlashlight")
	local shouldEquip = InventoryService.HasItem(player, "ProFlashlight")
		and _flashlightOn[player] == true

	if shouldEquip then
		if existing == nil then
			local template = getShopPropTemplate("ProFlashlight")
			if template ~= nil and template:IsA("Accessory") then
				hum:AddAccessory(template:Clone())
			end
		end
	elseif existing ~= nil then
		existing:Destroy()
	end
end

local function computeSpeedMultiplier(player: Player): number
	local now = RoundClock.Now()
	if now < (_thermosUntil[player] or 0) then
		return GameConfig.THERMOS_SPEED_MULTIPLIER
	end
	local cold = _coldLevel[player] or 0
	if cold >= GameConfig.BOILER_COLD_SLOW_THRESHOLD then
		return GameConfig.BOILER_COLD_SLOW_MULTIPLIER
	end
	if cold >= GameConfig.BOILER_COLD_CHILL_THRESHOLD then
		return GameConfig.BOILER_COLD_CHILL_MULTIPLIER
	end
	return 1
end

local function applyPlayerWalkSpeed(player: Player)
	local mult = computeSpeedMultiplier(player)
	local prev = _lastSpeedMultiplier[player]
	_lastSpeedMultiplier[player] = mult
	player:SetAttribute("SpeedMultiplier", mult)

	if
		ReviveService.IsDowned(player)
		or player:GetAttribute("IsRagdolled") == true
		or player:GetAttribute("IsHiding") == true
		or player:GetAttribute("ArchiveDead") == true
	then
		return
	end

	local char = player.Character
	local hum = if char ~= nil then char:FindFirstChildOfClass("Humanoid") else nil
	if hum == nil then
		return
	end

	local baseSpeed = if player:GetAttribute("IsCrouching") == true
		then MinigameConfig.Archive.CrouchWalkSpeed
		elseif
			player:GetAttribute("IsCarryingCargo") == true
		then MinigameConfig.Warehouse.CarryWalkSpeed
		else MinigameConfig.Warehouse.DefaultWalkSpeed

	if prev ~= mult or math.abs(hum.WalkSpeed - baseSpeed * mult) > 0.25 then
		hum.WalkSpeed = baseSpeed * mult
	end
end

local function setBattery(player: Player, value: number)
	local clamped = math.clamp(value, 0, GameConfig.FLASHLIGHT_MAX_BATTERY)
	_battery[player] = clamped
	local rounded = math.floor(clamped + 0.5)
	if player:GetAttribute("FlashlightBattery") ~= rounded then
		player:SetAttribute("FlashlightBattery", rounded)
	end
end

local function setColdLevel(player: Player, value: number)
	local clamped = math.clamp(value, 0, 100)
	_coldLevel[player] = clamped
	local rounded = math.floor(clamped + 0.5)
	if player:GetAttribute("ColdLevel") ~= rounded then
		player:SetAttribute("ColdLevel", rounded)
	end
end

local function setFlashlightState(player: Player, enabled: boolean)
	if
		enabled
		and (_battery[player] or 0) <= 0
		and player:GetAttribute("ReactorSubZone") ~= "Zone3_Switchgear"
	then
		enabled = false
	end
	if _flashlightOn[player] == enabled then
		return
	end
	_flashlightOn[player] = enabled
	player:SetAttribute("FlashlightOn", enabled)
	syncFlashlightAccessory(player)
end

local function broadcastItemEffect(payload: { [string]: any })
	local evt = RemoteNames.GetEvent(RemoteNames.Events.ItemEffect)
	if evt ~= nil then
		evt:FireAllClients(payload)
	end
end

local function getThrowTarget(origin: Vector3, lookVec: Vector3): Vector3
	local flat = Vector3.new(lookVec.X, 0, lookVec.Z)
	local dir = if flat.Magnitude > 0.05 then flat.Unit else Vector3.new(0, 0, -1)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local hit = Workspace:Raycast(origin + Vector3.new(0, 0.5, 0), dir * 9, params)
	if hit ~= nil then
		return hit.Position - dir * 1.2
	end
	return origin + dir * 8.5
end

local function spawnFirecrackerProp(originPos: Vector3, targetPos: Vector3, fuseSeconds: number)
	local template = getShopPropTemplate("Firecracker")
	if template == nil or not template:IsA("Model") then
		return
	end
	local clone = template:Clone()
	local primary = clone.PrimaryPart
	if primary == nil then
		clone:Destroy()
		return
	end

	primary.Anchored = true
	for _, desc in ipairs(clone:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.CanCollide = false
			desc.Anchored = desc == primary
		end
	end

	local startCf = CFrame.new(originPos + Vector3.new(0, 1.2, 0))
	local endCf = CFrame.new(targetPos + Vector3.new(0, 0.35, 0))
		* CFrame.Angles(math.rad(75), math.rad(math.random(0, 360)), 0)
	clone:PivotTo(startCf)
	clone.Parent = Workspace

	local sparkTip = clone:FindFirstChild("SparkTip")
	if sparkTip ~= nil and sparkTip:IsA("BasePart") then
		local emitter = Instance.new("ParticleEmitter")
		emitter.Name = "FuseSparks"
		emitter.Rate = 45
		emitter.Lifetime = NumberRange.new(0.2, 0.4)
		emitter.Speed = NumberRange.new(3, 7)
		emitter.Size = NumberSequence.new(0.18, 0.02)
		emitter.Color =
			ColorSequence.new(Color3.fromRGB(255, 225, 110), Color3.fromRGB(255, 95, 35))
		emitter.LightEmission = 1
		emitter.Parent = sparkTip

		local glow = Instance.new("PointLight")
		glow.Color = Color3.fromRGB(255, 165, 70)
		glow.Range = 10
		glow.Brightness = 2
		glow.Shadows = false
		glow.Parent = sparkTip
	end

	TweenService:Create(
		primary,
		TweenInfo.new(fuseSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ CFrame = endCf }
	):Play()

	RoundClock.Delay(fuseSeconds, function()
		if clone.Parent ~= nil then
			clone:Destroy()
		end
	end)
end

local function getActiveMonsterPosition(referencePos: Vector3?): Vector3?
	if RadioTowerHordeService.IsActive() then
		return RadioTowerHordeService.GetNearestMonsterPosition(referencePos or Vector3.zero)
	end
	if ArchiveMonsterService.IsActive() then
		return ArchiveMonsterService.GetPosition()
	end
	if CabinMonsterService.IsActive() then
		return CabinMonsterService.GetPosition()
	end
	return MonsterService.GetPosition()
end

local function stunActiveMonster(
	targetPos: Vector3,
	range: number,
	durationSeconds: number
): boolean
	if RadioTowerHordeService.IsActive() then
		local hits = RadioTowerHordeService.StunInRange(targetPos, range, durationSeconds, 28)
		return #hits > 0
	end
	if
		RadioTowerMinigameService.IsActive()
		and RadioTowerMinigameService.StunActiveMonster(durationSeconds)
	then
		return true
	end
	local singlePos = getActiveMonsterPosition(targetPos)
	if singlePos == nil or (singlePos - targetPos).Magnitude > range then
		return false
	end
	if ArchiveMonsterService.IsActive() then
		ArchiveMonsterService.Stun(durationSeconds)
	elseif CabinMonsterService.IsActive() then
		CabinMonsterService.Stun(durationSeconds)
	else
		MonsterService.Stun(durationSeconds)
	end
	return true
end

local function useFirecracker(player: Player): (boolean, string)
	if not InventoryService.HasItem(player, "Firecracker") then
		return false, "Нет петард в инвентаре"
	end
	local char = player.Character
	local root = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
	if root == nil or not root:IsA("BasePart") then
		return false, "Персонаж не готов"
	end

	if not InventoryService.ConsumeItem(player, "Firecracker") then
		return false, "Не удалось использовать петарду"
	end

	local fuse = GameConfig.FIRECRACKER_FUSE_SECONDS
	local targetPos = getThrowTarget(root.Position, root.CFrame.LookVector)
	spawnFirecrackerProp(root.Position, targetPos, fuse)
	broadcastItemEffect({
		Kind = "FirecrackerThrow",
		UserId = player.UserId,
		Position = targetPos,
		FuseSeconds = fuse,
	})

	RoundClock.Delay(fuse, function()
		local stunned = stunActiveMonster(
			targetPos,
			GameConfig.FIRECRACKER_STUN_RANGE,
			GameConfig.PETARD_STUN_DURATION
		)
		if stunned then
			if player.Parent ~= nil then
				local feedbackEvt = RemoteNames.GetEvent(RemoteNames.Events.ShopFeedback)
				if feedbackEvt ~= nil then
					feedbackEvt:FireClient(player, {
						Success = true,
						ItemId = "Firecracker",
						Message = string.format(
							"Петарда! Оглушение на %dс",
							GameConfig.PETARD_STUN_DURATION
						),
					})
				end
			end
		elseif ArchiveMonsterService.IsActive() then
			ArchiveMonsterService.ReportSound(targetPos, 110, true)
		end
		broadcastItemEffect({
			Kind = "FirecrackerBlast",
			Position = targetPos,
			Stunned = stunned,
		})
	end)

	return true, "Новогодняя петарда запущена!"
end

function ItemService.WarmPlayer(player: Player, duration: number)
	local expires = math.max(_thermosUntil[player] or 0, RoundClock.Now() + duration)
	_thermosUntil[player] = expires
	player:SetAttribute("ThermosUntil", Workspace:GetServerTimeNow() + expires - RoundClock.Now())
	setColdLevel(player, 0)
	applyPlayerWalkSpeed(player)
end

function ItemService.RestoreBattery(player: Player)
	if player.Parent ~= Players then
		return
	end
	setBattery(player, GameConfig.FLASHLIGHT_MAX_BATTERY)
end

local function useHotThermos(player: Player): (boolean, string)
	if not InventoryService.HasItem(player, "HotThermos") then
		return false, "Нет термоса с чаем"
	end
	if not InventoryService.ConsumeItem(player, "HotThermos") then
		return false, "Не удалось использовать термос"
	end

	ItemService.WarmPlayer(player, GameConfig.THERMOS_DURATION_SECONDS)

	broadcastItemEffect({
		Kind = "HotThermos",
		UserId = player.UserId,
		Duration = GameConfig.THERMOS_DURATION_SECONDS,
	})
	return true,
		string.format(
			"Горячий чай! +25%% скорости на %dс",
			GameConfig.THERMOS_DURATION_SECONDS
		)
end

local function useBatteryPack(player: Player): (boolean, string)
	if not InventoryService.HasItem(player, "BatteryPack") then
		return false, "Нет запасных батареек"
	end
	if (_battery[player] or 0) >= GameConfig.FLASHLIGHT_MAX_BATTERY - 0.5 then
		return false, "Фонарик уже полностью заряжен"
	end
	if not InventoryService.ConsumeItem(player, "BatteryPack") then
		return false, "Не удалось заменить батарейки"
	end

	setBattery(player, GameConfig.FLASHLIGHT_MAX_BATTERY)
	broadcastItemEffect({
		Kind = "BatteryPack",
		UserId = player.UserId,
	})
	return true, "Заряд фонарика восстановлен до 100%"
end

function ItemService.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function ItemService.Start()
	_trove:Connect(Workspace:GetAttributeChangedSignal("Paused"), function()
		if not RoundClock.IsPaused() then
			for player, expires in _thermosUntil do
				local remaining = expires - RoundClock.Now()
				if remaining > 0 then
					player:SetAttribute("ThermosUntil", Workspace:GetServerTimeNow() + remaining)
				end
			end
		end
	end)
	local function onPlayerAdded(player: Player)
		_battery[player] = GameConfig.FLASHLIGHT_MAX_BATTERY
		_flashlightOn[player] = false
		_coldLevel[player] = 0
		_thermosUntil[player] = 0
		_lastSpeedMultiplier[player] = 1
		_lastColdDamageAt[player] = 0
		_wasDowned[player] = false
		_wasInCabin[player] = false

		player:SetAttribute("FlashlightBattery", GameConfig.FLASHLIGHT_MAX_BATTERY)
		player:SetAttribute("FlashlightOn", false)
		player:SetAttribute("ColdLevel", 0)
		player:SetAttribute("ThermosUntil", 0)
		player:SetAttribute("SpeedMultiplier", 1)

		_trove:Connect(player.CharacterAdded, function()
			RoundClock.Wait(0.25)
			syncFlashlightAccessory(player)
			applyPlayerWalkSpeed(player)
		end)
	end

	_trove:Connect(Players.PlayerAdded, onPlayerAdded)
	_trove:Connect(Players.PlayerRemoving, function(player: Player)
		_battery[player] = nil
		_flashlightOn[player] = nil
		_coldLevel[player] = nil
		_thermosUntil[player] = nil
		_lastSpeedMultiplier[player] = nil
		_lastColdDamageAt[player] = nil
		_wasDowned[player] = nil
		_wasInCabin[player] = nil
		_lastUseTime[player] = nil
	end)

	for _, player in ipairs(Players:GetPlayers()) do
		onPlayerAdded(player)
	end

	_trove:Connect(InventoryService.ItemGranted, function(player: Player, itemId: string)
		if itemId == "ProFlashlight" then
			setBattery(player, GameConfig.FLASHLIGHT_MAX_BATTERY)
			syncFlashlightAccessory(player)
		end
	end)

	local flashEvt = RemoteNames.GetEvent(RemoteNames.Events.FlashlightState)
	if flashEvt ~= nil then
		_trove:Connect(flashEvt.OnServerEvent, function(player: Player, desiredOn: unknown)
			if typeof(desiredOn) ~= "boolean" then
				return
			end
			if ReviveService.IsDowned(player) then
				setFlashlightState(player, false)
				return
			end
			setFlashlightState(player, desiredOn)
		end)
	end

	local useFn = RemoteNames.GetFunction(RemoteNames.Functions.UseItem)
	if useFn ~= nil then
		useFn.OnServerInvoke = function(player: Player, rawItemId: unknown)
			local now = RoundClock.Now()
			if now - (_lastUseTime[player] or 0) < USE_COOLDOWN_SECONDS then
				return {
					Success = false,
					Message = "Подожди немного",
				}
			end
			_lastUseTime[player] = now

			if RoundClock.IsPaused() then
				return { Success = false, Message = "Технический перерыв" }
			end
			if typeof(rawItemId) ~= "string" then
				return {
					Success = false,
					Message = "Некорректный предмет",
				}
			end
			if
				player:GetAttribute("IsSpectatorHost") == true
				or player:GetAttribute("ArchiveDead") == true
				or ReviveService.IsDowned(player)
			then
				return {
					Success = false,
					Message = "Сейчас нельзя использовать предметы",
				}
			end

			local ok = false
			local msg = "Предмет нельзя использовать"
			if rawItemId == "Firecracker" then
				ok, msg = useFirecracker(player)
			elseif rawItemId == "HotThermos" then
				ok, msg = useHotThermos(player)
			elseif rawItemId == "BatteryPack" then
				ok, msg = useBatteryPack(player)
			end

			return {
				Success = ok,
				Message = msg,
			}
		end
	end

	local radarEvt = RemoteNames.GetEvent(RemoteNames.Events.MonsterRadarUpdate)
	local radarAcc = 0

	_trove:Add(task.spawn(function()
		while true do
			RoundClock.Wait(TICK_INTERVAL)
			local now = RoundClock.Now()
			radarAcc += TICK_INTERVAL
			local sendRadar = radarAcc >= RADAR_INTERVAL
			if sendRadar then
				radarAcc = 0
			end

			for _, player in ipairs(Players:GetPlayers()) do
				if _flashlightOn[player] == true then
					if ReviveService.IsDowned(player) then
						setFlashlightState(player, false)
					elseif
						not ZoneService.IsPlayerInHub(player)
						and player:GetAttribute("ReactorSubZone") ~= "Zone3_Switchgear"
					then
						local drainRate = if InventoryService.HasItem(player, "ProFlashlight")
							then GameConfig.PRO_FLASHLIGHT_DRAIN_PER_SEC
							else GameConfig.FLASHLIGHT_DRAIN_PER_SEC
						local balDrain = tonumber(Workspace:GetAttribute("Bal_S4_BatteryDrain"))
							or 1.0
						if player:GetAttribute("InRadioTowerMinigame") == true then
							drainRate *= math.clamp(balDrain, 0.2, 2.5)
						end
						local nextBat = (_battery[player] or 0) - drainRate * TICK_INTERVAL
						setBattery(player, nextBat)
						if nextBat <= 0 then
							setFlashlightState(player, false)
						end
					end
				end

				local inCabin = player:GetAttribute("InCabinMinigame") == true
				if inCabin ~= (_wasInCabin[player] == true) then
					_wasInCabin[player] = inCabin
					setColdLevel(player, 0)
				end

				local downedNow = ReviveService.IsDowned(player)
				if _wasDowned[player] and not downedNow then
					setColdLevel(player, math.min(_coldLevel[player] or 0, 35))
				end
				_wasDowned[player] = downedNow

				local cabinCold = player:GetAttribute("CabinColdActive") == true
				-- The powered auxiliary circuit heats the boiler wing only. The cabin still
				-- depends on its own stove and the players' positions.
				local coldRoom = not inCabin
					and ZoneService.GetPlayerZone(player) == "Zone_Wing2_Boiler"
					and not Workspace:GetAttribute("CircuitOnline")
					and not player:GetAttribute("AtSwitchboard")
				if (cabinCold or coldRoom) and now >= (_thermosUntil[player] or 0) then
					local rawRateMult = player:GetAttribute("CabinColdRateMultiplier")
					local rateMult = if typeof(rawRateMult) == "number" and rawRateMult > 0
						then rawRateMult
						else 1
					setColdLevel(
						player,
						(_coldLevel[player] or 0)
							+ GameConfig.BOILER_COLD_RATE_PER_SEC * rateMult * TICK_INTERVAL
					)
				else
					setColdLevel(
						player,
						(_coldLevel[player] or 0)
							- GameConfig.BOILER_WARM_DECAY_PER_SEC * TICK_INTERVAL
					)
				end

				if (_thermosUntil[player] or 0) > 0 and now >= (_thermosUntil[player] or 0) then
					_thermosUntil[player] = 0
					player:SetAttribute("ThermosUntil", 0)
				end

				-- Урон здоровью и обморожение от сильного мороза в миниигре дома
				local coldNow = _coldLevel[player] or 0
				if
					cabinCold
					and not downedNow
					and not ReviveService.IsImmune(player)
					and now >= (_thermosUntil[player] or 0)
				then
					if coldNow >= 99.5 then
						if Workspace:GetAttribute("ActiveRound") == "Cabin" then
							CabinMinigameService.KillByCold(player)
						else
							ReviveService.DownPlayer(player)
						end
					elseif
						coldNow >= GameConfig.BOILER_COLD_DAMAGE_THRESHOLD
						and now - (_lastColdDamageAt[player] or 0)
							>= GameConfig.BOILER_COLD_DAMAGE_INTERVAL
					then
						_lastColdDamageAt[player] = now
						local char = player.Character
						local hum = if char ~= nil
							then char:FindFirstChildOfClass("Humanoid")
							else nil
						if hum ~= nil and hum.Health > 0 then
							local nextHp = hum.Health - GameConfig.BOILER_COLD_DAMAGE_PER_TICK
							if nextHp <= 1 then
								hum.Health = 1
								if Workspace:GetAttribute("ActiveRound") == "Cabin" then
									CabinMinigameService.KillByCold(player)
								else
									ReviveService.DownPlayer(player)
								end
							else
								hum.Health = nextHp
							end
						end
					end
				end

				applyPlayerWalkSpeed(player)

				if
					sendRadar
					and radarEvt ~= nil
					and InventoryService.HasItem(player, "DetectorRadio")
				then
					local char = player.Character
					local root = if char ~= nil
						then char:FindFirstChild("HumanoidRootPart")
						else nil
					if root ~= nil and root:IsA("BasePart") then
						local nearestMonsterPos = getActiveMonsterPosition(root.Position)
						if nearestMonsterPos ~= nil then
							local dist =
								math.floor((nearestMonsterPos - root.Position).Magnitude + 0.5)
							radarEvt:FireClient(player, dist)
						else
							radarEvt:FireClient(player, -1)
						end
					else
						radarEvt:FireClient(player, -1)
					end
				end
			end
		end
	end))
end

function ItemService.Destroy()
	_trove:Clean()
end

return ItemService
