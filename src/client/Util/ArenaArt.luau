--!strict
-- Replicated map geometry stays authoritative. Dress only the pieces streamed
-- to this client, including the landing being prefetched during the ride.
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local OutpostArt = require(script.Parent.OutpostArt)
local WarehouseArt = require(script.Parent.WarehouseArt)
local Listener = require(script.Parent.Listener)

local ArenaArt = {}
local stages: { [string]: string } = {
	Warehouse = "Warehouse",
	-- CabinArena (v306), ArchiveArena (v324, Fonds66) и RadioTowerArena (v341, Реакторный блок V2)
	-- оформлены PBR-мешами и авторским светом, поэтому OutpostArt их не перекрашивает.
}

local function bind(scope: any, map: Instance)
	local seen: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any
	local pending: { Instance } = {}
	local cursor = 1
	local function enqueue(item: Instance)
		if not seen[item] and (item:IsA("BasePart") or item:IsA("Light")) then
			table.insert(pending, item)
		end
	end
	scope:Connect(map.DescendantAdded, enqueue)
	for _, item in map:GetDescendants() do
		enqueue(item)
	end
	local function apply(item: Instance)
		if seen[item] then
			return
		end
		local arena: Instance? = item.Parent
		while arena and arena.Parent ~= map do
			if arena.Name == "StationDressing" then
				return
			end
			arena = arena.Parent
		end
		local stage = if arena then stages[arena.Name] else nil
		if stage then
			seen[item] = true
			if stage == "Warehouse" then
				WarehouseArt.Apply(item)
			else
				OutpostArt.Apply(stage, item)
			end
		end
	end
	-- Large props can arrive in a single packet. Don't stall the camera.
	scope:Connect(RunService.Heartbeat, function()
		if #pending == 0 then
			return
		end
		local untilTime = os.clock() + 0.0015
		repeat
			local item = pending[cursor]
			cursor += 1
			apply(item)
		until cursor > #pending or os.clock() >= untilTime
		if cursor > #pending then
			table.clear(pending)
			cursor = 1
		end
	end)
end

function ArenaArt.Start(scope: any)
	Listener.Start(scope)
	local active = scope:Extend()
	local current: Instance? = nil
	local function onMap(child: Instance)
		if child.Name == "Map" and current ~= child then
			active:Clean()
			current = child
			bind(active, child)
		end
	end
	scope:Connect(Workspace.ChildAdded, onMap)
	scope:Connect(Workspace.ChildRemoved, function(child: Instance)
		if child == current then
			active:Clean()
			current = nil
		end
	end)
	local map = Workspace:FindFirstChild("Map")
	if map then
		onMap(map)
	end
end

return ArenaArt
