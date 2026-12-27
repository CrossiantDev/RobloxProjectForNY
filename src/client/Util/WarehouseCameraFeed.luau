--!strict
-- Живые камеры склада для монитора №3 Диспетчера. Кадр рисуется внутри
-- ViewportFrame: лёгкая копия видимой геометрии и силуэты актёров, без
-- переезда основной камеры игрока и без полноэкранного оверлея.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Trove = require(ReplicatedStorage.Packages.Trove)

local CameraFeed = {}

export type Kit = {
	SetCamera: (index: number) -> (),
	SetManual: (enabled: boolean) -> (),
	IsManual: () -> boolean,
	Nudge: (dYawDeg: number, dPitchDeg: number) -> (),
	GetQuality: () -> number,
	Destroy: () -> (),
}

local CAMERA_COUNT = 8
local CCTV_FOV = 78
local PAN_SPEED = 0.45
local PAN_AMPLITUDE = math.rad(18)
local CAMERA_OFFSET = CFrame.new(0, 0, -1.2)
local MANUAL_YAW_LIMIT = math.rad(78)
local MANUAL_PITCH_MIN = math.rad(-42)
local MANUAL_PITCH_MAX = math.rad(24)
local QUALITY_DRAIN_MANUAL = 8.5
local QUALITY_RECOVER_IDLE = 16.0

local MAX_PARTS = 175
local MAX_DISTANCE = 115
local CONE_DOT = 0.05
local NEAREST_FALLBACK = 24
local MIN_PART_SIZE = 1.6
local BIG_CONSTRUCTION_SIZE = 16
local MIN_TRANSPARENT = 0.95

local RETRY_INTERVAL = 0.45
local STREAM_WATCH_DURATION = 3.2

local ACTOR_INTERVAL = 0.1
local ACTOR_RADIUS = 75
local ACTOR_PROXY_TRANSPARENCY = 0.05
local ACTOR_HIDE_TRANSPARENCY = 1

local RENDER_PRIORITY = Enum.RenderPriority.Camera.Value + 12

-- Резервные точки на случай, если деталь камеры ещё не загрузилась (8 проверенных камер Y=17.2).
local FALLBACK: { { Pos: Vector3, Look: Vector3 } } = {
	{ Pos = Vector3.new(-168, 17.2, -375), Look = Vector3.new(-170.8, 11.7, -325.4) },
	{ Pos = Vector3.new(-118, 17.2, -476), Look = Vector3.new(-68.2, 12.9, -476) },
	{ Pos = Vector3.new(48, 17.2, -345), Look = Vector3.new(48, 15, -395) },
	{ Pos = Vector3.new(-180, 17.2, -745), Look = Vector3.new(-180, 14, -695.1) },
	{ Pos = Vector3.new(-180, 17.2, -920), Look = Vector3.new(-180, 14.6, -870.1) },
	{ Pos = Vector3.new(48, 17.2, -745), Look = Vector3.new(48, 14, -695.1) },
	{ Pos = Vector3.new(-118, 17.2, -855), Look = Vector3.new(-68.2, 12.9, -855) },
	{ Pos = Vector3.new(48, 17.2, -900), Look = Vector3.new(48, 14.2, -850.1) },
}

type ProxyPiece = { part: Part, offset: CFrame }
type ActorProxy = { parts: { ProxyPiece }, visible: boolean }
type StaticCandidate = { Part: BasePart, Dist: number, Dot: number, SizeMag: number }

local nextFeedId = 0

local function validIndex(value: unknown): number?
	local n = tonumber(value)
	if n == nil or n ~= n or n % 1 ~= 0 or n < 1 or n > CAMERA_COUNT then
		return nil
	end
	return n
end

local function getWarehouse(): Instance?
	local map = Workspace:FindFirstChild("Map")
	if map == nil then
		return nil
	end
	return map:FindFirstChild("Warehouse")
end

local function getCamPart(index: number): BasePart?
	local warehouse = getWarehouse()
	local cams = if warehouse ~= nil then warehouse:FindFirstChild("SecurityCameras") else nil
	local camPart = if cams ~= nil then cams:FindFirstChild("SecurityCam_" .. index) else nil
	return if camPart ~= nil and camPart:IsA("BasePart") then camPart else nil
end

local function targetCFrame(index: number, yaw: number, pitch: number): CFrame
	local camPart = getCamPart(index)
	local base = if camPart ~= nil
		then camPart.CFrame
		else CFrame.lookAt(FALLBACK[index].Pos, FALLBACK[index].Look)
	return base * CFrame.Angles(0, yaw, 0) * CFrame.Angles(pitch, 0, 0) * CAMERA_OFFSET
end

local function underActor(
	part: BasePart,
	warehouse: Instance,
	actors: { [Instance]: boolean }
): boolean
	local node: Instance? = part
	while node ~= nil and node ~= warehouse do
		if actors[node] == true or node:HasTag("StationEnemy") then
			return true
		end
		node = node.Parent
	end
	return false
end

local function selectStaticParts(warehouse: Instance, camCF: CFrame): { BasePart }
	local cameras = warehouse:FindFirstChild("SecurityCameras")
	local descendants = warehouse:GetDescendants()

	local actors: { [Instance]: boolean } = {}
	for _, player in ipairs(Players:GetPlayers()) do
		local character = player.Character
		if character ~= nil then
			actors[character] = true
		end
	end
	for _, tagged in ipairs(CollectionService:GetTagged("StationEnemy")) do
		actors[tagged] = true
	end
	for _, desc in ipairs(descendants) do
		if desc:IsA("Humanoid") and desc.Parent ~= nil then
			actors[desc.Parent] = true
		end
	end

	local camPos = camCF.Position
	local forward = camCF.LookVector
	local candidates: { StaticCandidate } = {}

	for _, desc in ipairs(descendants) do
		if not desc:IsA("BasePart") then
			continue
		end
		local class = desc.ClassName
		if class ~= "Part" and class ~= "WedgePart" and class ~= "MeshPart" then
			continue
		end
		local part = desc :: BasePart
		if cameras ~= nil and part:IsDescendantOf(cameras) then
			continue
		end
		if part.Transparency >= MIN_TRANSPARENT then
			continue
		end
		local sizeMag = part.Size.Magnitude
		if sizeMag < MIN_PART_SIZE then
			continue
		end
		if underActor(part, warehouse, actors) then
			continue
		end
		local delta = part.Position - camPos
		local centerDist = delta.Magnitude
		-- Учитываем габарит: крупные полы, стены и ворота могут иметь центр
		-- дальше радиуса, но всё равно видны с камеры.
		local dist = math.max(0, centerDist - sizeMag * 0.5)
		if dist > MAX_DISTANCE then
			continue
		end
		local dot = 1
		if centerDist > 0.05 then
			dot = forward:Dot(delta / centerDist)
		end
		table.insert(candidates, {
			Part = part,
			Dist = dist,
			Dot = dot,
			SizeMag = sizeMag,
		})
	end

	table.sort(candidates, function(a: StaticCandidate, b: StaticCandidate): boolean
		return a.Dist < b.Dist
	end)

	local result: { BasePart } = {}
	for rank, candidate in ipairs(candidates) do
		if
			rank <= NEAREST_FALLBACK
			or candidate.Dot > CONE_DOT
			or candidate.SizeMag >= BIG_CONSTRUCTION_SIZE
		then
			table.insert(result, candidate.Part)
			if #result >= MAX_PARTS then
				break
			end
		end
	end
	return result
end

local function cloneLightPart(source: BasePart): BasePart?
	local class = source.ClassName
	if class ~= "Part" and class ~= "WedgePart" and class ~= "MeshPart" then
		return nil
	end
	local clone = source:Clone()
	if not clone:IsA("BasePart") then
		clone:Destroy()
		return nil
	end
	-- Оставляем только визуальные материалы/текстуры (SurfaceAppearance, Texture,
	-- Decal, SpecialMesh), убирая скрипты, звуки, Light, Prompt и GUI.
	for _, child in ipairs(clone:GetChildren()) do
		if
			not (
				child:IsA("SurfaceAppearance")
				or child:IsA("Texture")
				or child:IsA("Decal")
				or child:IsA("SpecialMesh")
				or child:IsA("BlockMesh")
				or child:IsA("CylinderMesh")
			)
		then
			child:Destroy()
		end
	end
	clone.Anchored = true
	clone.CanCollide = false
	clone.CanQuery = false
	clone.CanTouch = false
	clone.CastShadow = false
	return clone
end

local function createProxy(
	name: string,
	color: Color3,
	worldModel: WorldModel,
	feedScope: any
): ActorProxy
	local specs: { { Name: string, Size: Vector3, Offset: CFrame } } = {
		{ Name = "Torso", Size = Vector3.new(2.0, 2.2, 1.0), Offset = CFrame.new(0, 0, 0) },
		{ Name = "Head", Size = Vector3.new(1.2, 1.2, 1.2), Offset = CFrame.new(0, 1.75, 0) },
		{ Name = "Legs", Size = Vector3.new(1.7, 2.2, 0.9), Offset = CFrame.new(0, -2.05, 0) },
	}
	local pieces: { ProxyPiece } = {}
	for _, spec in ipairs(specs) do
		local part = Instance.new("Part")
		part.Name = name .. "_" .. spec.Name
		part.Size = spec.Size
		part.Color = color
		part.Material = Enum.Material.SmoothPlastic
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.Transparency = ACTOR_HIDE_TRANSPARENCY
		part.Parent = worldModel
		feedScope:Add(part)
		table.insert(pieces, { part = part, offset = spec.Offset })
	end
	return { parts = pieces, visible = false }
end

local function setProxyVisible(proxy: ActorProxy, visible: boolean)
	if proxy.visible == visible then
		return
	end
	proxy.visible = visible
	local transparency = if visible then ACTOR_PROXY_TRANSPARENCY else ACTOR_HIDE_TRANSPARENCY
	for _, piece in ipairs(proxy.parts) do
		piece.part.Transparency = transparency
	end
end

local function updateProxy(proxy: ActorProxy, rootCF: CFrame?, camPos: Vector3)
	if rootCF == nil or (rootCF.Position - camPos).Magnitude > ACTOR_RADIUS then
		setProxyVisible(proxy, false)
		return
	end
	setProxyVisible(proxy, true)
	for _, piece in ipairs(proxy.parts) do
		piece.part.CFrame = rootCF * piece.offset
	end
end

local function playerRootCFrame(player: Player): CFrame?
	local character = player.Character
	if character == nil then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if root ~= nil and root:IsA("BasePart") then
		return root.CFrame
	end
	if character.PrimaryPart ~= nil then
		return character.PrimaryPart.CFrame
	end
	return character:GetPivot()
end

local function getRunnerCFrame(): CFrame?
	for _, player in ipairs(Players:GetPlayers()) do
		if player:GetAttribute("WarehouseRole") == "Runner" then
			return playerRootCFrame(player)
		end
	end
	return nil
end

function CameraFeed.Create(viewport: ViewportFrame, scope: any): Kit
	nextFeedId += 1
	local bindName = "WarehouseCameraFeed_" .. tostring(nextFeedId)
	local feedScope = Trove.new()
	scope:Add(feedScope)

	local destroyed = false
	local currentIndex = 0
	local panTime = 0
	local manualMode = false
	local manualYaw = 0
	local manualPitch = 0
	local qualities: { number } = {}
	for i = 1, CAMERA_COUNT do
		qualities[i] = 100
	end
	local actorElapsed = 0
	local streamWatchUntil = 0
	local lastCachedCount = 0
	local lastBuildAttempt = 0
	local dirtyFromStream = false
	local forceCacheRefresh = false
	local cacheTrove: any = nil

	local whWatch = getWarehouse()
	if whWatch ~= nil then
		feedScope:Connect(whWatch.DescendantAdded, function(inst: Instance)
			if not destroyed and currentIndex > 0 and inst:IsA("BasePart") then
				dirtyFromStream = true
			end
		end)
		feedScope:Connect(whWatch.DescendantRemoving, function(inst: Instance)
			if not destroyed and currentIndex > 0 and inst:IsA("BasePart") then
				dirtyFromStream = true
				forceCacheRefresh = true
			end
		end)
	end

	local worldModel = Instance.new("WorldModel")
	worldModel.Name = "CameraWorld"
	worldModel.Parent = viewport
	feedScope:Add(worldModel)

	local camera = Instance.new("Camera")
	camera.Name = "FeedCamera"
	camera.FieldOfView = CCTV_FOV
	camera.CFrame = CFrame.new(0, 30, 0)
	camera.Parent = viewport
	feedScope:Add(camera)

	viewport.BackgroundColor3 = Color3.fromRGB(16, 24, 22)
	viewport.BackgroundTransparency = 0
	viewport.Ambient = Color3.fromRGB(175, 195, 185)
	viewport.LightColor = Color3.fromRGB(235, 245, 235)
	viewport.LightDirection = Vector3.new(-0.4, -1, -0.5)
	viewport.CurrentCamera = camera

	local runnerProxy =
		createProxy("RunnerFeedProxy", Color3.fromRGB(112, 238, 224), worldModel, feedScope)

	feedScope:Add({
		Destroy = function()
			destroyed = true
			currentIndex = 0
			local trove = cacheTrove
			cacheTrove = nil
			if trove ~= nil then
				trove:Clean()
			end
			if viewport.CurrentCamera == camera then
				viewport.CurrentCamera = nil
			end
		end,
	})

	local function clearCache()
		local trove = cacheTrove
		cacheTrove = nil
		if trove ~= nil then
			trove:Clean()
			feedScope:Pop(trove)
		end
	end

	local function buildCache(index: number, onlyIfMore: boolean?): number
		local warehouse = getWarehouse()
		if warehouse == nil then
			return 0
		end
		local okSelect, selected = pcall(selectStaticParts, warehouse, targetCFrame(index, 0, 0))
		if not okSelect then
			return 0
		end
		if onlyIfMore and #selected <= lastCachedCount + 3 then
			return lastCachedCount
		end
		clearCache()
		local trove = Trove.new()
		local count = 0
		for _, part in ipairs(selected) do
			local okClone, clone = pcall(cloneLightPart, part)
			if okClone and clone ~= nil then
				clone.Parent = worldModel
				trove:Add(clone)
				count += 1
			end
		end
		if count > 0 then
			feedScope:Add(trove)
			cacheTrove = trove
		else
			trove:Clean()
		end
		lastCachedCount = count
		return count
	end

	local function updateActors(camPos: Vector3)
		-- На камерах Диспетчера виден только Бегун; Дежурный скрыт для командной асимметрии.
		updateProxy(runnerProxy, getRunnerCFrame(), camPos)
	end

	local function render(dt: number)
		if destroyed or currentIndex <= 0 then
			return
		end
		-- Восстанавливаем качество на неактивных камерах; в ручном режиме активная деградирует.
		for i = 1, CAMERA_COUNT do
			if i == currentIndex and manualMode then
				qualities[i] = math.max(0, qualities[i] - QUALITY_DRAIN_MANUAL * dt)
			elseif i ~= currentIndex then
				qualities[i] = math.min(100, qualities[i] + QUALITY_RECOVER_IDLE * dt)
			end
		end

		local q = qualities[currentIndex] or 100
		local qFactor = 0.28 + 0.72 * (q / 100)
		viewport.Ambient = Color3.fromRGB(
			math.floor(175 * qFactor),
			math.floor(195 * qFactor),
			math.floor(185 * qFactor)
		)

		panTime += dt
		local yaw = if manualMode then manualYaw else math.sin(panTime * PAN_SPEED) * PAN_AMPLITUDE
		local pitch = if manualMode then manualPitch else 0
		local camCF = targetCFrame(currentIndex, yaw, pitch)
		camera.CFrame = camCF
		camera.Focus = camCF * CFrame.new(0, 0, -4)
		local nowClock = os.clock()
		if
			(nowClock <= streamWatchUntil or dirtyFromStream)
			and nowClock - lastBuildAttempt >= RETRY_INTERVAL
		then
			lastBuildAttempt = nowClock
			dirtyFromStream = false
			local force = forceCacheRefresh
			forceCacheRefresh = false
			buildCache(currentIndex, not force)
		end
		actorElapsed += dt
		if actorElapsed >= ACTOR_INTERVAL then
			actorElapsed = actorElapsed % ACTOR_INTERVAL
			updateActors(camCF.Position)
		end
	end
	feedScope:BindToRenderStep(bindName, RENDER_PRIORITY, render)

	local function setCamera(index: number)
		if destroyed then
			return
		end
		local target = validIndex(index)
		if target == nil or target == currentIndex then
			return
		end
		currentIndex = target
		panTime = 0
		manualYaw = 0
		manualPitch = 0
		lastCachedCount = 0
		dirtyFromStream = false
		forceCacheRefresh = false
		local camCF = targetCFrame(target, 0, 0)
		camera.CFrame = camCF
		camera.Focus = camCF * CFrame.new(0, 0, -4)
		local nowClock = os.clock()
		lastBuildAttempt = nowClock
		streamWatchUntil = nowClock + STREAM_WATCH_DURATION
		buildCache(target, false)
		actorElapsed = 0
		updateActors(camCF.Position)
	end

	local function setManual(enabled: boolean)
		manualMode = enabled
		if not enabled then
			manualYaw = 0
			manualPitch = 0
		end
	end

	local function isManual(): boolean
		return manualMode
	end

	local function nudge(dYawDeg: number, dPitchDeg: number)
		if not manualMode then
			manualMode = true
		end
		manualYaw = math.clamp(manualYaw + math.rad(dYawDeg), -MANUAL_YAW_LIMIT, MANUAL_YAW_LIMIT)
		manualPitch =
			math.clamp(manualPitch + math.rad(dPitchDeg), MANUAL_PITCH_MIN, MANUAL_PITCH_MAX)
	end

	local function getQuality(): number
		return if currentIndex >= 1 then (qualities[currentIndex] or 100) else 100
	end

	local function destroy()
		if destroyed then
			return
		end
		feedScope:Clean()
	end

	return {
		SetCamera = setCamera,
		SetManual = setManual,
		IsManual = isManual,
		Nudge = nudge,
		GetQuality = getQuality,
		Destroy = destroy,
	}
end

return CameraFeed
