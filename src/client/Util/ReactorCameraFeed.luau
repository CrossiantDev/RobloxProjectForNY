--!strict
-- Diegetic live CCTV ViewportFrame feed for Reactor Monitor 2.
-- Renders lightweight geometry snapshots from the active zone plus real-time
-- teammate (cyan) and monster (crimson) silhouettes, with pan sweep and Scan ping.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")

local AudioConfig = require(ReplicatedStorage.Shared.Config.AudioConfig)
local Trove = require(ReplicatedStorage.Packages.Trove)

local CameraFeed = {}

export type Kit = {
	SetZone: (zoneName: string?) -> (),
	SetCamera: (index: number) -> (),
	GetCamera: () -> number,
	GetCameraLabel: () -> string,
	Scan: () -> (boolean, string),
	Destroy: () -> (),
}

type CamSpec = {
	Label: string,
	Pos: Vector3,
	Look: Vector3,
}

type ActorProxy = {
	Torso: Part,
	Head: Part,
	Visible: boolean,
	Target: CFrame?,
	HeadOffset: number,
}

local MAX_PARTS = 140
local MAX_DIST = 185
local PAN_AMP = math.rad(16)
local PAN_SPEED = 0.42
local INTERP_RATE = 14
local FOV = 74

local ZONE_NAMES_SHORT: { [string]: string } = {
	Zone2_Boiler = "КОТ",
	Zone1_Cooling = "ОХЛ",
	Zone3_Switchgear = "ЩИТ",
}

local function buildZoneCameras(zoneName: string): { CamSpec }
	local map = Workspace:FindFirstChild("Map")
	local arena = if map ~= nil then map:FindFirstChild("RadioTowerArena") else nil
	local zv = if arena ~= nil then arena:FindFirstChild("ZoneVolumes") else nil
	local vol = if zv ~= nil then zv:FindFirstChild(zoneName) else nil
	local prefix = ZONE_NAMES_SHORT[zoneName] or "ЗОН"

	if vol == nil or not vol:IsA("BasePart") then
		return {
			{
				Label = prefix .. "-1",
				Pos = Vector3.new(2000, 318, 25),
				Look = Vector3.new(2000, 308, 10),
			},
		}
	end

	local c = vol.Position
	local sx = vol.Size.X * 0.34
	local sz = vol.Size.Z * 0.34
	local camY = if zoneName == "Zone1_Cooling"
		then (c.Y + vol.Size.Y * 0.30)
		else (vol.Position.Y + vol.Size.Y * 0.32)
	local lookY = if zoneName == "Zone1_Cooling" then (c.Y - 4) else (vol.Position.Y - 2)

	return {
		{
			Label = prefix .. "-1 СЕВЕР",
			Pos = Vector3.new(c.X - sx, camY, c.Z - sz),
			Look = Vector3.new(c.X + sx * 0.2, lookY, c.Z + sz * 0.2),
		},
		{
			Label = prefix .. "-2 ВОСТОК",
			Pos = Vector3.new(c.X + sx, camY, c.Z - sz),
			Look = Vector3.new(c.X - sx * 0.2, lookY, c.Z + sz * 0.2),
		},
		{
			Label = prefix .. "-3 ЮГ",
			Pos = Vector3.new(c.X + sx, camY, c.Z + sz),
			Look = Vector3.new(c.X - sx * 0.2, lookY, c.Z - sz * 0.2),
		},
		{
			Label = prefix .. "-4 ЦЕНТР",
			Pos = Vector3.new(c.X - sx, camY, c.Z + sz),
			Look = Vector3.new(c.X + sx * 0.2, lookY, c.Z - sz * 0.2),
		},
	}
end

local function makeProxy(worldModel: WorldModel, name: string, color: Color3): ActorProxy
	local torso = Instance.new("Part")
	torso.Name = name .. "_T"
	torso.Size = Vector3.new(2.2, 3.2, 1.3)
	torso.Color = color
	torso.Material = Enum.Material.Neon
	torso.Anchored = true
	torso.CanCollide = false
	torso.CastShadow = false
	torso.Transparency = 1
	torso.Parent = worldModel

	local head = Instance.new("Part")
	head.Name = name .. "_H"
	head.Shape = Enum.PartType.Ball
	head.Size = Vector3.new(1.5, 1.5, 1.5)
	head.Color = color
	head.Material = Enum.Material.Neon
	head.Anchored = true
	head.CanCollide = false
	head.CastShadow = false
	head.Transparency = 1
	head.Parent = worldModel

	return { Torso = torso, Head = head, Visible = false, Target = nil, HeadOffset = 0 }
end

local function applyProxyPos(proxy: ActorProxy, cf: CFrame)
	proxy.Torso.CFrame = cf
	proxy.Head.CFrame = cf * CFrame.new(0, proxy.HeadOffset, 0)
end

local function setProxyPos(proxy: ActorProxy, cf: CFrame?, isMonster: boolean, snap: boolean)
	if cf == nil then
		proxy.Target = nil
		if proxy.Visible then
			proxy.Visible = false
			proxy.Torso.Transparency = 1
			proxy.Head.Transparency = 1
		end
		return
	end
	local hOff = if isMonster then 2.8 else 1.8
	proxy.HeadOffset = hOff
	if not proxy.Visible then
		proxy.Visible = true
		proxy.Torso.Transparency = 0.08
		proxy.Head.Transparency = 0.08
		proxy.Target = cf
		applyProxyPos(proxy, cf)
		return
	end
	proxy.Target = cf
	if snap then
		applyProxyPos(proxy, cf)
	end
end

local function playBeep(pitch: number)
	local spec = AudioConfig.Sfx.RadarBeep
	if spec == nil then
		return
	end
	local s = Instance.new("Sound")
	s.SoundId = spec.SoundId
	s.Volume = spec.Volume * 0.9
	s.PlaybackSpeed = pitch
	local sfxGroup = SoundService:FindFirstChild("SFX")
	if sfxGroup ~= nil and sfxGroup:IsA("SoundGroup") then
		s.SoundGroup = sfxGroup
	end
	s.Parent = SoundService
	s:Play()
	task.delay(2.0, function()
		if s.Parent ~= nil then
			s:Destroy()
		end
	end)
end

function CameraFeed.Create(viewport: ViewportFrame): Kit
	local scope = Trove.new()
	local snapScope = Trove.new()
	scope:Add(snapScope)

	local world = Instance.new("WorldModel")
	world.Name = "ReactorCamWorld"
	world.Parent = viewport
	scope:Add(world)

	local cam = Instance.new("Camera")
	cam.FieldOfView = FOV
	cam.Parent = viewport
	viewport.CurrentCamera = cam
	viewport.Ambient = Color3.fromRGB(115, 138, 128)
	viewport.LightColor = Color3.fromRGB(185, 224, 210)
	viewport.LightDirection = Vector3.new(-0.3, -1, -0.4)
	viewport.BackgroundColor3 = Color3.fromRGB(6, 12, 11)
	scope:Add(cam)

	local playerProxies: { [Player]: ActorProxy } = {}
	local monsterProxy = makeProxy(world, "Monster", Color3.fromRGB(255, 62, 52))

	local activeZone: string? = nil
	local specs: { CamSpec } = {}
	local camIdx = 1
	local baseCf = CFrame.new(2000, 318, 25)
	local tAccum = 0

	local function rebuildSnapshot()
		snapScope:Clean()
		if activeZone == nil or #specs == 0 then
			return
		end
		local spec = specs[camIdx] or specs[1]
		baseCf = CFrame.lookAt(spec.Pos, spec.Look)

		local map = Workspace:FindFirstChild("Map")
		local arena = if map ~= nil then map:FindFirstChild("RadioTowerArena") else nil
		local zoneFolder = if arena ~= nil then arena:FindFirstChild(activeZone) else nil
		if zoneFolder == nil then
			return
		end

		local cands: { { Part: BasePart, Dist: number } } = {}
		local fwd = baseCf.LookVector
		local origin = baseCf.Position
		for _, desc in ipairs(zoneFolder:GetDescendants()) do
			if not desc:IsA("BasePart") then
				continue
			end
			if
				desc.ClassName ~= "Part"
				and desc.ClassName ~= "MeshPart"
				and desc.ClassName ~= "WedgePart"
			then
				continue
			end
			if desc.Transparency >= 0.92 or desc.Size.Magnitude < 2.2 then
				continue
			end
			local delta = desc.Position - origin
			local d = delta.Magnitude
			local edgeDist = math.max(0, d - desc.Size.Magnitude * 0.5)
			if edgeDist > MAX_DIST then
				continue
			end
			if d > 1 and fwd:Dot(delta / d) < -0.15 and edgeDist > 22 then
				continue
			end
			table.insert(cands, { Part = desc, Dist = edgeDist })
		end

		table.sort(cands, function(a, b)
			return a.Dist < b.Dist
		end)

		local limit = math.min(#cands, MAX_PARTS)
		for i = 1, limit do
			local src = cands[i].Part
			local clone = src:Clone()
			for _, ch in ipairs(clone:GetChildren()) do
				if not (ch:IsA("SurfaceAppearance") or ch:IsA("Texture") or ch:IsA("Decal")) then
					ch:Destroy()
				end
			end
			clone.Anchored = true
			clone.CanCollide = false
			clone.CanQuery = false
			clone.CanTouch = false
			clone.CastShadow = false
			clone.Parent = world
			snapScope:Add(clone)
		end
	end

	local function getZoneMonster(): Model?
		if activeZone == nil then
			return nil
		end
		local m = Workspace:FindFirstChild("ReactorMonster_" .. activeZone)
		return if m ~= nil and m:IsA("Model") then m else nil
	end

	local function syncActors(snap: boolean)
		if activeZone == nil then
			setProxyPos(monsterProxy, nil, true, snap)
			for _, pr in pairs(playerProxies) do
				setProxyPos(pr, nil, false, snap)
			end
			return
		end
		local m = getZoneMonster()
		local mRoot = if m ~= nil
			then (m.PrimaryPart or m:FindFirstChild("HumanoidRootPart"))
			else nil
		if mRoot ~= nil and mRoot:IsA("BasePart") then
			setProxyPos(monsterProxy, mRoot.CFrame, true, snap)
		else
			setProxyPos(monsterProxy, nil, true, snap)
		end

		local seen: { [Player]: boolean } = {}
		for _, p in ipairs(Players:GetPlayers()) do
			seen[p] = true
			local pr = playerProxies[p]
			local hrp: Instance? = nil
			if p:GetAttribute("ReactorSubZone") == activeZone and p.Character ~= nil then
				hrp = p.Character:FindFirstChild("HumanoidRootPart")
			end
			if hrp ~= nil and hrp:IsA("BasePart") then
				if pr == nil then
					pr = makeProxy(world, "P_" .. p.Name, Color3.fromRGB(98, 240, 224))
					playerProxies[p] = pr
				end
				setProxyPos(pr, hrp.CFrame, false, snap)
			elseif pr ~= nil then
				-- Ragdoll/смерть/перереспавн без HumanoidRootPart: не оставляем
				-- силуэт висеть на последней позиции в чужой зоне.
				setProxyPos(pr, nil, false, snap)
			end
		end
		for p, pr in pairs(playerProxies) do
			if not seen[p] then
				pr.Torso:Destroy()
				pr.Head:Destroy()
				playerProxies[p] = nil
			end
		end
	end

	local function stepProxies(proxy: ActorProxy, alpha: number)
		local target = proxy.Target
		if target == nil or not proxy.Visible then
			return
		end
		local cf = proxy.Torso.CFrame:Lerp(target, alpha)
		applyProxyPos(proxy, cf)
	end

	local actorTimer = 0
	scope:Connect(RunService.RenderStepped, function(dt: number)
		tAccum += dt
		local yaw = math.sin(tAccum * PAN_SPEED) * PAN_AMP
		cam.CFrame = baseCf * CFrame.Angles(0, yaw, 0)
		actorTimer += dt
		if actorTimer >= 0.14 then
			actorTimer = 0
			syncActors(false)
		end
		local alpha = 1 - math.exp(-dt * INTERP_RATE)
		stepProxies(monsterProxy, alpha)
		for _, pr in pairs(playerProxies) do
			stepProxies(pr, alpha)
		end
	end)

	local kit: Kit = {
		SetZone = function(zoneName: string?)
			if activeZone == zoneName then
				return
			end
			activeZone = zoneName
			camIdx = 1
			specs = if zoneName ~= nil then buildZoneCameras(zoneName) else {}
			rebuildSnapshot()
			syncActors(true)
		end,
		SetCamera = function(index: number)
			if #specs == 0 then
				return
			end
			camIdx = ((index - 1) % #specs) + 1
			rebuildSnapshot()
		end,
		GetCamera = function(): number
			return camIdx
		end,
		GetCameraLabel = function(): string
			local s = specs[camIdx]
			return if s ~= nil then s.Label else "НЕТ СИГНАЛА"
		end,
		Scan = function(): (boolean, string)
			if activeZone == nil then
				return false, "ОЖИДАНИЕ СПУСКА"
			end
			local m = getZoneMonster()
			local mRoot = if m ~= nil
				then (m.PrimaryPart or m:FindFirstChild("HumanoidRootPart"))
				else nil
			if mRoot ~= nil and mRoot:IsA("BasePart") then
				-- Check across all cameras in active zone which camera sees the monster closest
				local bestIdx = camIdx
				local bestDist = math.huge
				for i, sp in ipairs(specs) do
					local d = (mRoot.Position - sp.Pos).Magnitude
					if d < bestDist then
						bestDist = d
						bestIdx = i
					end
				end
				if bestIdx == camIdx and bestDist < 85 then
					playBeep(1.35)
					return true, "УГРОЗА В КАДРЕ!"
				end
				playBeep(1.05)
				local label = specs[bestIdx] and specs[bestIdx].Label or ("КАМ " .. bestIdx)
				return true, "КОНТАКТ: " .. label
			end
			playBeep(0.75)
			return false, "ЧИСТО"
		end,
		Destroy = function()
			monsterProxy.Target = nil
			for _, pr in pairs(playerProxies) do
				pr.Target = nil
			end
			table.clear(playerProxies)
			scope:Clean()
		end,
	}

	return kit
end

return CameraFeed
