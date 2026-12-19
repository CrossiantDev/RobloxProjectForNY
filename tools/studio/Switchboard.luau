local room = M.Wing2_Boiler
local p = room.Props
local g = group("Station66_Switchboard")
for _, q in p:GetChildren() do
	if q.Name ~= "ElecCabinet" then
		continue
	end
	local x = q.Position.X
	local f = face(x, 9.95, -17.62, 180)
	local center = x == 42
	paint(q, if center then green else enamel, metal)
	box(g, f, 0, -3.53, 0, 4.35, 0.41, 0.32, tar, metal)
	for k = -1, 1, 2 do
		box(g, f, k * 1.89, 0, 0, 0.10, 7.06, 0.11, brass, metal)
		box(g, f, 0, k * 3.40, 0, 3.76, 0.10, 0.11, brass, metal)
		rod(g, V(x + k * 0.82, 13.69, -18.54), V(x + k * 0.82, 19.92, -18.54), 0.28, tar)
		box(g, f, 1.96, k * 2.46, -0.13, 0.23, 0.65, 0.2, copper, metal)
	end
	for j = 0, 3 do
		box(g, f, 0, -2.91 + j * 0.26, -0.062, 2.31, 0.135, 0.15, tar, metal)
	end
	local s = panel(g, f * C(0, 2.82, -0.06), 3.23, 0.71, bone, nil, 0.11)
	label(
		s,
		if center then "РЕЗЕРВ" elseif x == 37 then "СЕТЬ" else "НАГРЕВ",
		0.50,
		0.5,
		0.88,
		0.74,
		ink
	)
	if center then
		paint(p.FuseIndicator, ink, metal)
		p.FuseIndicator.CanCollide = false
		p.FuseIndicator.Size = V(3.18, 1.35, 0.22)
		local status = panel(g, f * C(0, 1.45, -0.26), 3.24, 1.49, tar, brass)
		label(status, "ОЖИДАНИЕ", 0.5, 0.5, 0.89, 0.47, ochre, Enum.Font.RobotoMono).Name =
			"CircuitStatus"
		for i = 1, 4 do
			local dx = (2.5 - i) * 0.79
			box(g, f, dx, -0.46, -0.16, 0.63, 1.25, 0.21, tar, metal)
			box(g, f, dx, 0.18, -0.17, 0.58, 0.29, 0.26, "395660", metal, "Relay" .. i)
			box(g, f, dx, -0.86, -0.48, 0.54, 0.27, 0.58, red, metal)
			local plate = panel(g, f * C(dx, -1.59, -0.11), 0.63, 0.53, bone, nil, 0.06)
			label(plate, tostring(i), 0.5, 0.5, 0.93, 0.85, ink)
		end
	else
		gauge(g, f * C(0, 1.18, -0.19), 1.92, if x < 42 then 22 else -64)
		for _, k in { -1, 1 } do
			box(g, f, k * 0.67, -0.84, -0.13, 0.97, 1.58, 0.27, tar, metal)
			box(g, f, k * 0.67, -0.84, -0.31, 0.18, 1.12, 0.14, brass, metal)
			box(g, f, k * 0.67, -0.84 + 0.38 * k, -0.59, 0.84, 0.37, 0.56, red, metal)
		end
	end
end
local s = panel(g, face(42, 14.99, -17.50, 180), 14.67, 2.22, ink, brass)
label(s, "ЩИТОВАЯ", 0.25, 0.5, 0.426, 0.55, cream)
rect(s, 0.49, 0.5, 0.009, 0.74, brass)
label(s, "РЕЗЕРВНЫЙ НАГРЕВ", 0.743, 0.5, 0.45, 0.43, ochre)
local fill = box(g, C(), 42, 13.63, -17.22, 8.94, 0.12, 0.4, "c2ede9", neon)
light(fill, "a4e3ed", 14, 0.8)
for _, k in { -1, 1 } do
	box(g, C(), 42 + 7.5 * k, 6.24, -15.64, 0.15, 0.04, 4.16, ochre)
	box(g, C(), 42, 6.24, -15.64 + 2.06 * k, 15, 0.04, 0.14, ochre)
end
local trigger = I.Start_FuseBox
trigger.CFrame = face(42, 10.84, -16.99, 180)
trigger.Prompt.ObjectText = "Щитовая • резервный нагрев"
trigger.Prompt.ActionText = "Повторить код"
trigger.Prompt.ClickablePrompt = true
trigger.Prompt.HoldDuration = 0.2
trigger.Prompt.MaxActivationDistance = 10
return commit(room, g)
