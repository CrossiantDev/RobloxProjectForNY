--!strict

local RoundClock = require(script.Parent.Parent.Util.RoundClock)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local Trove = require(ReplicatedStorage.Packages.Trove)

local RagdollService = {}

type RagdollRecord = {
	Token: number,
	DisabledMotors: { Motor6D },
	DisabledAnimConstraints: { Instance },
	CreatedInstances: { Instance },
	ModifiedParts: { { Part: BasePart, OriginalCanCollide: boolean } },
	Persistent: boolean,
}

local COLLIDING_LIMBS: { [string]: boolean } = {
	Head = true,
	UpperTorso = true,
	LowerTorso = true,
	Torso = true,
	LeftLowerArm = true,
	RightLowerArm = true,
	LeftLowerLeg = true,
	RightLowerLeg = true,
	["Left Arm"] = true,
	["Right Arm"] = true,
	["Left Leg"] = true,
	["Right Leg"] = true,
}

local NO_COLLIDE_PAIRS: { { string } } = {
	{ "Head", "UpperTorso" },
	{ "UpperTorso", "LowerTorso" },
	{ "UpperTorso", "LeftUpperArm" },
	{ "UpperTorso", "RightUpperArm" },
	{ "UpperTorso", "LeftLowerArm" },
	{ "UpperTorso", "RightLowerArm" },
	{ "LowerTorso", "LeftUpperLeg" },
	{ "LowerTorso", "RightUpperLeg" },
	{ "LowerTorso", "LeftLowerLeg" },
	{ "LowerTorso", "RightLowerLeg" },
	{ "Head", "Torso" },
	{ "Torso", "Left Arm" },
	{ "Torso", "Right Arm" },
	{ "Torso", "Left Leg" },
	{ "Torso", "Right Leg" },
}

local _trove = Trove.new()
local _initialized = false
local _records: { [Player]: RagdollRecord } = {}
local _tokenCounter = 0

local function fireRagdollEnd(player: Player)
	local evt = RemoteNames.GetEvent(RemoteNames.Events.MonsterCombatEvent)
	if evt ~= nil then
		evt:FireClient(player, {
			Kind = "RagdollEnd",
			TargetUserId = player.UserId,
		})
	end
end

local function createNoCollide(p0: BasePart, p1: BasePart, parent: Instance): NoCollisionConstraint
	local nc = Instance.new("NoCollisionConstraint")
	nc.Name = "RagdollNoCollide"
	nc.Part0 = p0
	nc.Part1 = p1
	nc.Parent = parent
	return nc
end

local function cleanupRecord(player: Player, restoreCharacter: boolean)
	local record = _records[player]
	if record == nil then
		return
	end
	_records[player] = nil

	for _, inst in ipairs(record.CreatedInstances) do
		if inst.Parent ~= nil then
			inst:Destroy()
		end
	end

	if restoreCharacter then
		for _, entry in ipairs(record.ModifiedParts) do
			if entry.Part.Parent ~= nil then
				entry.Part.CanCollide = entry.OriginalCanCollide
			end
		end

		for _, motor in ipairs(record.DisabledMotors) do
			if motor.Parent ~= nil then
				motor.Enabled = true
			end
		end

		for _, animConstraint in ipairs(record.DisabledAnimConstraints) do
			if animConstraint.Parent ~= nil then
				(animConstraint :: any).Enabled = true
			end
		end

		local char = player.Character
		if char ~= nil then
			local root = char:FindFirstChild("HumanoidRootPart")
			local hum = char:FindFirstChildOfClass("Humanoid")
			if root ~= nil and root:IsA("BasePart") then
				root.CanCollide = true
				root.AssemblyLinearVelocity = Vector3.zero
				root.AssemblyAngularVelocity = Vector3.zero
				-- Поднимаем и ставим вертикально, чтобы не застревал в полу после падения
				local uprightPos = root.Position + Vector3.new(0, 2.0, 0)
				local look = root.CFrame.LookVector
				local flatLook = Vector3.new(look.X, 0, look.Z)
				if flatLook.Magnitude < 0.05 then
					flatLook = Vector3.new(0, 0, -1)
				end
				char:PivotTo(CFrame.lookAt(uprightPos, uprightPos + flatLook.Unit))
			end
			if hum ~= nil then
				hum.PlatformStand = false
				hum.AutoRotate = true
				hum:ChangeState(Enum.HumanoidStateType.GettingUp)
			end
		end
	end

	player:SetAttribute("IsRagdolled", false)
	if restoreCharacter then
		fireRagdollEnd(player)
	end
end

function RagdollService.IsRagdolled(player: Player): boolean
	return _records[player] ~= nil
end

function RagdollService.Unragdoll(player: Player)
	cleanupRecord(player, true)
end

function RagdollService.ApplyKnockbackRagdoll(
	player: Player,
	knockbackVelocity: Vector3,
	durationSeconds: number?,
	persistent: boolean?
)
	local char = player.Character
	if char == nil then
		return
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local root = char:FindFirstChild("HumanoidRootPart")
	if hum == nil or root == nil or not root:IsA("BasePart") then
		return
	end

	if _records[player] ~= nil then
		cleanupRecord(player, true)
	end

	_tokenCounter += 1
	local myToken = _tokenCounter

	local disabledMotors: { Motor6D } = {}
	local disabledAnimConstraints: { Instance } = {}
	local createdInstances: { Instance } = {}
	local modifiedParts: { { Part: BasePart, OriginalCanCollide: boolean } } = {}

	hum.BreakJointsOnDeath = false
	hum.AutoRotate = false
	hum.PlatformStand = true
	hum:ChangeState(Enum.HumanoidStateType.Physics)

	-- Отключаем коллизию у HumanoidRootPart, чтобы его коробка не толкалась с торсом и полом
	table.insert(modifiedParts, {
		Part = root,
		OriginalCanCollide = root.CanCollide,
	})
	root.CanCollide = false

	-- Анти-самопересечение смежных частей (из проверенного подхода Arsenal Ragdoll)
	for _, pair in ipairs(NO_COLLIDE_PAIRS) do
		local p0 = char:FindFirstChild(pair[1])
		local p1 = char:FindFirstChild(pair[2])
		if p0 ~= nil and p0:IsA("BasePart") and p1 ~= nil and p1:IsA("BasePart") then
			table.insert(createdInstances, createNoCollide(p0, p1, p0))
		end
	end

	for _, desc in ipairs(char:GetDescendants()) do
		if desc:IsA("AnimationConstraint") then
			local isRoot = desc.Name == "Root" or desc.Name == "RootJoint"
			if not isRoot and (desc :: any).Enabled then
				(desc :: any).Enabled = false
				table.insert(disabledAnimConstraints, desc)
			end
		elseif desc:IsA("Motor6D") then
			local part0 = desc.Part0
			local part1 = desc.Part1
			local isRootJoint = desc.Name == "Root" or desc.Name == "RootJoint"
			if not isRootJoint and part0 ~= nil and part1 ~= nil then
				local att0 = Instance.new("Attachment")
				att0.Name = "RagdollAtt0"
				att0.CFrame = desc.C0
				att0.Parent = part0

				local att1 = Instance.new("Attachment")
				att1.Name = "RagdollAtt1"
				att1.CFrame = desc.C1
				att1.Parent = part1

				local socket = Instance.new("BallSocketConstraint")
				socket.Name = "RagdollSocket"
				socket.Attachment0 = att0
				socket.Attachment1 = att1
				socket.LimitsEnabled = true
				socket.UpperAngle = 45
				socket.TwistLimitsEnabled = true
				socket.TwistLowerAngle = -35
				socket.TwistUpperAngle = 35
				socket.Parent = part0

				desc.Enabled = false
				table.insert(disabledMotors, desc)
				table.insert(createdInstances, att0)
				table.insert(createdInstances, att1)
				table.insert(createdInstances, socket)
			end
		elseif desc:IsA("BasePart") and desc ~= root and desc.Parent == char then
			table.insert(modifiedParts, {
				Part = desc,
				OriginalCanCollide = desc.CanCollide,
			})
			desc.CanCollide = COLLIDING_LIMBS[desc.Name] == true
		end
	end

	-- Мягко отрываем от пола вверх на 0.4 стада перед импульсом, чтобы не зацепиться за пол
	root.CFrame = root.CFrame + Vector3.new(0, 0.4, 0)
	root.AssemblyLinearVelocity = knockbackVelocity
	root.AssemblyAngularVelocity =
		Vector3.new(math.random(-2, 2), math.random(-2, 2), math.random(-2, 2))

	local isPersistent = persistent == true
	_records[player] = {
		Token = myToken,
		DisabledMotors = disabledMotors,
		DisabledAnimConstraints = disabledAnimConstraints,
		CreatedInstances = createdInstances,
		ModifiedParts = modifiedParts,
		Persistent = isPersistent,
	}
	player:SetAttribute("IsRagdolled", true)

	if not isPersistent then
		local dur = durationSeconds or 1.6
		RoundClock.Delay(dur, function()
			local current = _records[player]
			if current ~= nil and current.Token == myToken and not current.Persistent then
				if player:GetAttribute("IsDowned") ~= true then
					cleanupRecord(player, true)
				end
			end
		end)
	end
end

function RagdollService.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function RagdollService.Start()
	local function hookPlayer(player: Player)
		player:SetAttribute("IsRagdolled", false)
		_trove:Connect(player.CharacterAdded, function()
			cleanupRecord(player, false)
		end)
	end

	_trove:Connect(Players.PlayerAdded, hookPlayer)
	_trove:Connect(Players.PlayerRemoving, function(player: Player)
		cleanupRecord(player, false)
	end)

	for _, player in ipairs(Players:GetPlayers()) do
		hookPlayer(player)
	end
end

function RagdollService.Destroy()
	for player in pairs(_records) do
		cleanupRecord(player, true)
	end
	_trove:Clean()
end

return RagdollService
