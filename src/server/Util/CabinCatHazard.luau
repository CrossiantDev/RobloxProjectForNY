--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local ImageFriendArt = require(ReplicatedStorage.Shared.Util.ImageFriendArt)
local DialogueService = require(script.Parent.Parent.Services.DialogueService)

local CabinCatHazard = {}

local SFX_MEOW = "rbxassetid://76428885925190"
local SFX_MEOW_QUICK = "rbxassetid://71321544740784"
local SFX_MEOW_ANGRY = "rbxassetid://117763222608488"
local SFX_FRIEND_LAUGH = "rbxassetid://137852775420972"

-- Корм стоит на 2-м этаже прямо под постером "buy food / feed ur cat" (64.7, 34.2, 942.0)
local FOOD_POS = Vector3.new(64.7, 26.8, 940.5)
-- Кот и миска на 1-м этаже между печью и кухней (на виду у команды)
local CAT_POS = Vector3.new(27.0, 7.0, 895.0)

local BASE_DRAIN_PER_SEC = 100 / 55 -- ~55 секунд от 100% до 0%
local FRIEND_SPEED = 44
local FRIEND_KILL_DIST = 5.5

local _active = false
local _hunger = 100
local _transformed = false
local _carryingFood: { [Player]: boolean } = {}
local _calmCallback: (() -> ())? = nil

function CabinCatHazard.GetHunger(): number
	return _hunger
end

function CabinCatHazard.IsTransformed(): boolean
	return _transformed
end

function CabinCatHazard.Calm(): boolean
	if not _active then
		return false
	end
	if _calmCallback ~= nil then
		_calmCallback()
	else
		_hunger = 100
	end
	return true
end

local function makePart(props: {
	Name: string,
	Size: Vector3,
	CFrame: CFrame,
	Color: Color3,
	Material: Enum.Material?,
	Shape: Enum.PartType?,
	Transparency: number?,
	CanCollide: boolean?,
	Parent: Instance,
}): Part
	local p = Instance.new("Part")
	p.Name = props.Name
	p.Size = props.Size
	p.CFrame = props.CFrame
	p.Color = props.Color
	p.Material = props.Material or Enum.Material.SmoothPlastic
	if props.Shape ~= nil then
		p.Shape = props.Shape
	end
	p.Transparency = props.Transparency or 0
	p.Anchored = true
	p.CanCollide = if props.CanCollide ~= nil then props.CanCollide else false
	p.CastShadow = false
	p.Parent = props.Parent
	return p
end

local function playSoundOn(
	parent: Instance,
	soundId: string,
	volume: number,
	looped: boolean?
): Sound
	local s = Instance.new("Sound")
	s.SoundId = soundId
	s.Volume = volume
	s.RollOffMaxDistance = 120
	s.RollOffMinDistance = 10
	s.Looped = looped == true
	s.Parent = parent
	s:Play()
	if not s.Looped then
		task.delay(4.5, function()
			if s.Parent ~= nil then
				s:Destroy()
			end
		end)
	end
	return s
end

local function buildFoodStation(parent: Instance): (Model, ProximityPrompt)
	local model = Instance.new("Model")
	model.Name = "CatFoodStation"
	model.Parent = parent

	-- Небольшая коробка-подставка под постером
	local base = makePart({
		Name = "FoodCrate",
		Size = Vector3.new(2.2, 0.9, 1.4),
		CFrame = CFrame.new(FOOD_POS + Vector3.new(0, 0.45, 0)),
		Color = Color3.fromRGB(92, 66, 44),
		Material = Enum.Material.WoodPlanks,
		CanCollide = true,
		Parent = model,
	})
	-- Пачка корма
	makePart({
		Name = "FoodBag",
		Size = Vector3.new(1.0, 1.3, 0.5),
		CFrame = CFrame.new(FOOD_POS + Vector3.new(-0.35, 1.55, 0)) * CFrame.Angles(0, 0.2, 0),
		Color = Color3.fromRGB(48, 108, 156),
		Material = Enum.Material.Fabric,
		Parent = model,
	})
	-- Консервная банка
	makePart({
		Name = "FoodCan",
		Size = Vector3.new(0.55, 0.65, 0.65),
		CFrame = CFrame.new(FOOD_POS + Vector3.new(0.55, 1.18, 0.1))
			* CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(196, 178, 128),
		Material = Enum.Material.Metal,
		Shape = Enum.PartType.Cylinder,
		Parent = model,
	})

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "TakeCatFoodPrompt"
	prompt.ActionText = "Взять корм"
	prompt.ObjectText = "Корм для кота"
	prompt.HoldDuration = 0.35
	prompt.MaxActivationDistance = 9
	prompt.RequiresLineOfSight = false
	prompt.ClickablePrompt = true
	prompt.Parent = base

	return model, prompt
end

local function buildCatModel(
	parent: Instance
): (Model, BasePart, BasePart, BasePart, BasePart, ProximityPrompt)
	local model = Instance.new("Model")
	model.Name = "CabinCat"
	model.Parent = parent

	local root = makePart({
		Name = "CatRoot",
		Size = Vector3.new(1.2, 1.4, 1.5),
		CFrame = CFrame.new(CAT_POS + Vector3.new(0, 0.8, 0)) * CFrame.Angles(0, math.rad(35), 0),
		Color = Color3.fromRGB(18, 18, 22),
		Material = Enum.Material.SmoothPlastic,
		Parent = model,
	})
	model.PrimaryPart = root

	local baseCf = root.CFrame
	-- Голова
	makePart({
		Name = "Head",
		Size = Vector3.new(1.05, 0.95, 1.0),
		CFrame = baseCf * CFrame.new(0, 0.95, -0.35),
		Color = Color3.fromRGB(18, 18, 22),
		Parent = model,
	})
	-- Ушки
	makePart({
		Name = "EarL",
		Size = Vector3.new(0.32, 0.45, 0.25),
		CFrame = baseCf * CFrame.new(-0.34, 1.52, -0.32) * CFrame.Angles(0, 0, math.rad(14)),
		Color = Color3.fromRGB(22, 22, 26),
		Parent = model,
	})
	makePart({
		Name = "EarR",
		Size = Vector3.new(0.32, 0.45, 0.25),
		CFrame = baseCf * CFrame.new(0.34, 1.52, -0.32) * CFrame.Angles(0, 0, math.rad(-14)),
		Color = Color3.fromRGB(22, 22, 26),
		Parent = model,
	})
	-- Хвост
	makePart({
		Name = "Tail",
		Size = Vector3.new(0.24, 0.24, 1.35),
		CFrame = baseCf
			* CFrame.new(0.35, -0.15, 0.95)
			* CFrame.Angles(math.rad(28), math.rad(25), 0),
		Color = Color3.fromRGB(18, 18, 22),
		Parent = model,
	})
	-- Глаза (жёлтый и розовый — пасхалка к IMAGE_FRIEND)
	local eyeYellow = makePart({
		Name = "EyeYellow",
		Size = Vector3.new(0.22, 0.22, 0.12),
		CFrame = baseCf * CFrame.new(-0.24, 1.0, -0.84),
		Color = Color3.fromRGB(255, 232, 66),
		Material = Enum.Material.SmoothPlastic,
		Parent = model,
	})
	local eyePink = makePart({
		Name = "EyePink",
		Size = Vector3.new(0.22, 0.22, 0.12),
		CFrame = baseCf * CFrame.new(0.24, 1.0, -0.84),
		Color = Color3.fromRGB(255, 152, 204),
		Material = Enum.Material.SmoothPlastic,
		Parent = model,
	})

	-- Миска перед котом
	makePart({
		Name = "CatBowl",
		Size = Vector3.new(0.32, 1.25, 1.25),
		CFrame = baseCf * CFrame.new(0, -0.62, -1.35) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(145, 58, 48),
		Material = Enum.Material.Metal,
		Shape = Enum.PartType.Cylinder,
		Parent = model,
	})
	local foodFill = makePart({
		Name = "BowlFood",
		Size = Vector3.new(0.18, 1.0, 1.0),
		CFrame = baseCf * CFrame.new(0, -0.52, -1.35) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(154, 102, 54),
		Material = Enum.Material.Pebble,
		Shape = Enum.PartType.Cylinder,
		Parent = model,
	})

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "FeedCatPrompt"
	prompt.ActionText = "Покормить кота"
	prompt.ObjectText = "Кот Поста №66"
	prompt.HoldDuration = 0.4
	prompt.MaxActivationDistance = 9
	prompt.RequiresLineOfSight = false
	prompt.ClickablePrompt = true
	prompt.Parent = root

	return model, root, eyeYellow, eyePink, foodFill, prompt
end

local function spawnImageFriend(parent: Instance, startPos: Vector3): Part
	local carrier = makePart({
		Name = "ImageFriendEntity",
		Size = Vector3.new(1, 1, 1),
		CFrame = CFrame.new(startPos + Vector3.new(0, 3.8, 0)),
		Color = Color3.new(0, 0, 0),
		Transparency = 1,
		CanCollide = false,
		Parent = parent,
	})

	local bb = Instance.new("BillboardGui")
	bb.Name = "FriendBillboard"
	bb.Size = UDim2.fromScale(8, 8)
	bb.AlwaysOnTop = false
	bb.LightInfluence = 0
	bb.MaxDistance = 220
	bb.Adornee = carrier
	bb.Parent = carrier

	ImageFriendArt.Build(bb, 2, true)

	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 220, 120)
	light.Brightness = 1.6
	light.Range = 18
	light.Shadows = false
	light.Parent = carrier

	return carrier
end

function CabinCatHazard.GetStateForPlayer(player: Player): { [string]: any }
	return {
		CatActive = _active,
		CatHunger = math.floor(_hunger + 0.5),
		CatTransformed = _transformed,
		CarryingCatFood = _carryingFood[player] == true,
	}
end

function CabinCatHazard.Start(
	trove: any,
	propsFolder: Instance,
	participants: { Player },
	sendNotice: (Player, string) -> (),
	broadcastNotice: (string) -> (),
	onFriendKill: (Player) -> ()
)
	if Workspace:GetAttribute("CabinCatDisabled") == true then
		_active = false
		return
	end

	_active = true
	_hunger = 100
	_transformed = false
	table.clear(_carryingFood)

	local foodModel, takePrompt = buildFoodStation(propsFolder)
	local catModel, catRoot, eyeYellow, eyePink, foodFill, feedPrompt = buildCatModel(propsFolder)
	trove:Add(foodModel)
	trove:Add(catModel)

	local function setFoodCarry(player: Player, hasFood: boolean)
		_carryingFood[player] = if hasFood then true else nil
		player:SetAttribute("CarryingCatFood", hasFood)
	end

	_calmCallback = function()
		_hunger = 100
		foodFill.Transparency = 0
		eyeYellow.Material = Enum.Material.SmoothPlastic
		eyePink.Material = Enum.Material.SmoothPlastic
	end

	trove:Add(function()
		_active = false
		_transformed = false
		_calmCallback = nil
		for _, p in ipairs(Players:GetPlayers()) do
			p:SetAttribute("CarryingCatFood", false)
		end
		table.clear(_carryingFood)
	end)

	trove:Connect(takePrompt.Triggered, function(player: Player)
		if not _active or _transformed then
			return
		end
		if _carryingFood[player] then
			sendNotice(
				player,
				"Корм уже в руках — отнеси коту на 1-й этаж!"
			)
			return
		end
		setFoodCarry(player, true)
		sendNotice(
			player,
			"Взят корм для кота! Отнеси к миске на 1-м этаже."
		)
	end)

	trove:Connect(feedPrompt.Triggered, function(player: Player)
		if not _active or _transformed then
			return
		end
		if not _carryingFood[player] then
			sendNotice(
				player,
				"Нет корма! Возьми на 2-м этаже под плакатом с котом."
			)
			return
		end
		setFoodCarry(player, false)
		_hunger = 100
		foodFill.Transparency = 0
		eyeYellow.Material = Enum.Material.SmoothPlastic
		eyePink.Material = Enum.Material.SmoothPlastic
		playSoundOn(catRoot, SFX_MEOW, 0.9, false)
		broadcastNotice("Кот накормлен и успокоился!")
	end)

	local friendPart: Part? = nil
	local nextMeowAt = os.clock() + 12
	local nextLaughAt = 0
	local hungryWarned = false
	local killedPlayers: { [Player]: number } = {}

	local function findNearestAliveTarget(fromPos: Vector3): (Player?, BasePart?)
		local bestP: Player? = nil
		local bestRoot: BasePart? = nil
		local bestDist = math.huge
		for _, p in ipairs(participants) do
			if
				p.Parent == Players
				and p:GetAttribute("IsSpectatorHost") ~= true
				and p:GetAttribute("IsDowned") ~= true
				and p:GetAttribute("CabinDead") ~= true
			then
				local lastKill = killedPlayers[p] or 0
				if os.clock() - lastKill > 3.5 then
					local char = p.Character
					local hum = char and char:FindFirstChildOfClass("Humanoid")
					local hrp = char and char:FindFirstChild("HumanoidRootPart")
					if hum and hum.Health > 0 and hrp and hrp:IsA("BasePart") then
						local d = (hrp.Position - fromPos).Magnitude
						if d < bestDist then
							bestDist = d
							bestP = p
							bestRoot = hrp
						end
					end
				end
			end
		end
		return bestP, bestRoot
	end

	trove:Connect(RunService.Heartbeat, function(dt: number)
		if not _active or Workspace:GetAttribute("Paused") == true then
			return
		end

		if not _transformed then
			local drainMult = tonumber(Workspace:GetAttribute("Bal_CatDrain")) or 1.0
			_hunger = math.max(0, _hunger - BASE_DRAIN_PER_SEC * drainMult * dt)

			-- Визуал миски и глаз по степени голода
			foodFill.Transparency = if _hunger > 55 then 0 else 1
			if _hunger > 50 then
				hungryWarned = false
			elseif _hunger < 40 and _hunger > 0 and not hungryWarned then
				hungryWarned = true
				DialogueService.PlayVoice("F_HO02", {
					Targets = participants,
					Priority = DialogueService.Priority.Hint,
					CooldownKey = "Cabin_CatHungry",
					CooldownSec = 30,
					Portrait = "KioskCreepy",
				})
			end
			local furious = _hunger <= 25
			local eyeMat = if furious then Enum.Material.Neon else Enum.Material.SmoothPlastic
			if eyeYellow.Material ~= eyeMat then
				eyeYellow.Material = eyeMat
				eyePink.Material = eyeMat
			end

			local now = os.clock()
			if now >= nextMeowAt and _hunger > 0 then
				if _hunger <= 25 then
					playSoundOn(catRoot, SFX_MEOW_ANGRY, 1.35, false)
					nextMeowAt = now + 3.8
				elseif _hunger <= 55 then
					playSoundOn(catRoot, SFX_MEOW_QUICK, 1.05, false)
					nextMeowAt = now + 6.5
				else
					playSoundOn(catRoot, SFX_MEOW, 0.75, false)
					nextMeowAt = now + 18.0
				end
			end

			if _hunger <= 0 then
				_transformed = true
				feedPrompt.Enabled = false
				takePrompt.Enabled = false
				catModel:Destroy()
				local fp = spawnImageFriend(propsFolder, CAT_POS)
				trove:Add(fp)
				friendPart = fp
				playSoundOn(fp, SFX_FRIEND_LAUGH, 1.6, false)
				nextLaughAt = os.clock() + 2.4
				broadcastNotice("ВЫ НЕ ПОКОРМИЛИ КОТА...")
				DialogueService.PlayVoice("F_HO03", {
					Targets = participants,
					Priority = DialogueService.Priority.Danger,
					Portrait = "KioskCreepy",
					Force = true,
				})
			end
		else
			local fp = friendPart
			if fp == nil or fp.Parent == nil then
				return
			end
			local now = os.clock()
			if now >= nextLaughAt then
				playSoundOn(fp, SFX_FRIEND_LAUGH, 1.5, false)
				nextLaughAt = now + 2.6
			end

			local targetP, targetRoot = findNearestAliveTarget(fp.Position)
			if targetP ~= nil and targetRoot ~= nil then
				local toTarget = targetRoot.Position + Vector3.new(0, 1.2, 0) - fp.Position
				local dist = toTarget.Magnitude
				if dist <= FRIEND_KILL_DIST then
					killedPlayers[targetP] = now
					playSoundOn(fp, SFX_FRIEND_LAUGH, 1.8, false)
					onFriendKill(targetP)
				else
					local step = math.min(dist, FRIEND_SPEED * dt)
					fp.CFrame = CFrame.new(fp.Position + toTarget.Unit * step)
				end
			end
		end
	end)
end

return CabinCatHazard
