-- The original exterior drifts cut across both later wings.
local lobby = M.Hub_Lobby
for _, p in lobby.Snow_Outside:GetChildren() do
	if p.Name == "Snow" and math.abs(p.Position.X) == 31.5 then
		if p.Position.X > 0 then
			p.Size = V(3, 2.4, 10)
			p.Position = V(31.5, 7.2, 19)
		else
			local side = math.sign(p.Position.Z)
			p.Size = V(3, 2.4, 8)
			p.Position = V(-31.5, 7.2, side * 22)
		end
	end
end
for _, p in lobby.Structure:GetChildren() do
	if p.Name == "SnowSill" and math.abs(p.Position.X) > 29 then
		p.Transparency = 1
		p.CanCollide, p.CanTouch, p.CanQuery = false, false, false
	end
end
local zone = workspace.Zones.Zone_Wing2_Boiler
zone.Position = V(53, 13.7, -4)
zone.Size = V(46, 15, 32)
return "Drifts and boiler zone aligned"
