--!strict
-- Compact, observer-only controls. Server snapshots own the selection and phase.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Boss66Config = require(ReplicatedStorage.Shared.Config.Boss66Config)
local names: { [string]: string } = {
	[""] = "Авто",
	TentacleSlam = "Удар",
	ScanSweep = "Сканер",
	SectorSurge = "Разряд",
}
local colors = {
	ink = Color3.fromHex("0C141B"),
	idle = Color3.fromHex("213644"),
	paper = Color3.fromHex("F4F5EF"),
	amber = Color3.fromHex("FFC061"),
	muted = Color3.fromHex("A5BCC9"),
	stop = Color3.fromHex("FF9784"),
}
local function round(obj: GuiObject, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = obj
end
local function state(snap: { [string]: any })
	local d = snap.StageDetail
	return if snap.Stage == 5
			and snap.IsSpectatorHost
			and d
			and d.Active
			and Boss66Config.Phases[d.Phase]
		then d
		else nil
end
local function lock(snap: { [string]: any }): string?
	local d = state(snap)
	if not d then
		return "Бой завершён"
	end
	if snap.Paused then
		return "Пауза"
	end
	if d.IntroLocked then
		return "Вступление"
	end
	if d.Stunned then
		return "Оглушение"
	end
	if d.WipeRecovering then
		return "Восстановление"
	end
	return nil
end
local function summary(snap: { [string]: any }): string
	local d = state(snap)
	if not d then
		return ""
	end
	local timing = lock(snap)
		or (if d.NextAttackIn > 0 then "через " .. d.NextAttackIn .. " с" else "атака")
	return string.format(
		"Фаза %d   /   %s   ·   %s",
		d.Phase,
		names[d.QueuedAttack or ""] or "Авто",
		timing
	)
end
local function new()
	local root: Frame? = nil
	local status: TextLabel? = nil
	local buttons: { [string]: TextButton } = {}
	local pinned = false
	local shownPhase = 0
	local api = { names = names, state = state, lock = lock, summary = summary }
	function api.mount(parent: ScreenGui, send: (string, { [string]: any }) -> ())
		local panel = Instance.new("Frame")
		panel.Name = "BossControls"
		panel.AnchorPoint = Vector2.new(0.5, 1)
		panel.Size = UDim2.new(1, -20, 0, 96)
		panel.BackgroundColor3 = colors.ink
		panel.BackgroundTransparency = 0.06
		panel.BorderSizePixel = 0
		panel.ZIndex = 38
		panel.Visible = false
		panel.Parent = parent
		round(panel, 12)
		local limit = Instance.new("UISizeConstraint")
		limit.MaxSize = Vector2.new(486, 96)
		limit.Parent = panel
		local stroke = Instance.new("UIStroke")
		stroke.Color = Color3.fromHex("80603A")
		stroke.Parent = panel
		local title = Instance.new("TextLabel")
		title.Name = "Next"
		title.Position = UDim2.fromOffset(12, 0)
		title.Size = UDim2.new(1, -68, 0, 40)
		title.Font = Enum.Font.GothamBold
		title.TextSize = 13
		title.TextColor3 = colors.amber
		title.TextXAlignment = Enum.TextXAlignment.Left
		title.BackgroundTransparency = 1
		title.Text = ""
		title.Parent = panel
		local close = Instance.new("TextButton")
		close.Name = "Unpin"
		close.AnchorPoint = Vector2.new(1, 0)
		close.Position = UDim2.new(1, -2, 0, 0)
		close.Size = UDim2.fromOffset(50, 44)
		close.BackgroundTransparency = 1
		close.Text = "×"
		close.Font = Enum.Font.GothamBold
		close.TextSize = 22
		close.TextColor3 = colors.muted
		close.Parent = panel
		close.Activated:Connect(function()
			pinned = false
			panel.Visible = false
		end)
		for _, id in { "", "TentacleSlam", "ScanSweep", "SectorSurge" } do
			local btn = Instance.new("TextButton")
			btn.Name = if id == "" then "Auto" else id
			btn.Text = names[id]
			btn.Font = Enum.Font.GothamBold
			btn.TextSize = 13
			btn.BorderSizePixel = 0
			btn.Parent = panel
			round(btn, 7)
			buttons[id] = btn
			btn.Activated:Connect(function()
				if panel.Visible and btn.Visible and btn.Interactable then
					send("DIRECT_BOSS", { Name = id, Phase = shownPhase })
				end
			end)
		end
		root = panel
		status = title
		pinned = false
	end
	function api.pin()
		pinned = true
	end
	function api.refresh(
		snap: { [string]: any }?,
		expanded: boolean,
		portrait: boolean,
		freeCam: boolean
	): boolean
		local panel = root
		local label = status
		if not panel or not label or not snap then
			return false
		end
		local d = state(snap)
		if not d then
			pinned = false
		end
		panel.Visible = pinned and not expanded and not freeCam
		if not panel.Visible or not d then
			return false
		end
		panel.Position = UDim2.new(0.5, 0, 1, if portrait then -74 else -10)
		local blocked = lock(snap)
		label.Text = summary(snap)
		label.TextColor3 = if blocked then colors.stop else colors.amber
		local pattern = Boss66Config.Phases[d.Phase].AttackPattern
		shownPhase = d.Phase
		local choices = { "" }
		for _, id in pattern do
			if buttons[id] and not table.find(choices, id) then
				table.insert(choices, id)
			end
		end
		for id, btn in buttons do
			local pos = table.find(choices, id)
			btn.Visible = pos ~= nil
			if pos then
				local selected = (d.QueuedAttack or "") == id
				local n = #choices
				btn.Size = UDim2.new(1 / n, -6 - 10 / n, 0, 46)
				btn.Position = UDim2.new((pos - 1) / n, 8 - 10 * (pos - 1) / n, 0, 42)
				btn.BackgroundColor3 = if selected then colors.amber else colors.idle
				btn.TextColor3 = if selected then colors.ink else colors.paper
				btn.Interactable = not blocked
				btn.BackgroundTransparency = if blocked then 0.48 else 0
			end
		end
		return true
	end
	return api
end
return { new = new }
