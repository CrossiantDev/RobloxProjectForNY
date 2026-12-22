--!strict
-- Оверлей живого CCTV: корпус монитора поверх кадра камеры. Центральное окно
-- полностью прозрачно — сквозь него видна живая картинка с SecurityCam_N.
-- Кнопки камер и «НАЗАД · Q» лежат в нижней панели, чтобы не закрывать кадр.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Trove = require(ReplicatedStorage.Packages.Trove)

local CctvUI = {}

export type Callbacks = {
	OnSelectCamera: (index: number) -> (),
	OnBack: () -> (),
}

export type Kit = {
	SetOpen: (open: boolean, data: { [string]: any }?) -> (),
	IsOpen: () -> boolean,
	Update: (data: { [string]: any }) -> (),
	Destroy: () -> (),
}

local CAMERAS: { { Short: string, Title: string, Tag: string } } = {
	{ Short = "К1", Title = "Сектор А · лифт", Tag = "Сектор А" },
	{ Short = "К2", Title = "Ворота 1 · А ↔ Б", Tag = "А ↔ Б" },
	{ Short = "К3", Title = "Сектор Б", Tag = "Сектор Б" },
	{ Short = "К4", Title = "Сектор В", Tag = "Сектор В" },
	{ Short = "К5", Title = "Ворота 4 · В ↔ Г", Tag = "В ↔ Г" },
	{ Short = "К6", Title = "Сектор Г", Tag = "Сектор Г" },
}

local PENDING_TIMEOUT = 2

-- Та же аналоговая палитра, что на мониторах склада: янтарь и циан на тёмном стекле.
local C = {
	Glass = Color3.fromRGB(7, 11, 11),
	Plate = Color3.fromRGB(15, 23, 23),
	Key = Color3.fromRGB(22, 34, 34),
	Line = Color3.fromRGB(58, 84, 80),
	Dim = Color3.fromRGB(116, 142, 136),
	Text = Color3.fromRGB(228, 242, 236),
	Ink = Color3.fromRGB(6, 10, 10),
	Amber = Color3.fromRGB(255, 176, 64),
	Cyan = Color3.fromRGB(112, 238, 224),
	Red = Color3.fromRGB(255, 84, 62),
}

local function make(parent: Instance, class: string, name: string, props: { [string]: any }): any
	local inst = Instance.new(class)
	inst.Name = name
	for key, value in pairs(props) do
		(inst :: any)[key] = value
	end
	inst.Parent = parent
	return inst
end

local function stroke(parent: Instance, color: Color3, thickness: number)
	make(parent, "UIStroke", "Edge", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = color,
		Thickness = thickness,
	})
end

local function textConstraint(label: TextLabel | TextButton, minSize: number, maxSize: number)
	local constraint = Instance.new("UITextSizeConstraint")
	constraint.MinTextSize = minSize
	constraint.MaxTextSize = maxSize
	constraint.Parent = label
end

local function validIndex(value: unknown): number?
	local n = tonumber(value)
	if n == nil or n ~= n or n % 1 ~= 0 or n < 1 or n > #CAMERAS then
		return nil
	end
	return n
end

function CctvUI.Create(callbacks: Callbacks): Kit?
	local playerGui = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
	if playerGui == nil then
		return nil
	end

	local scope = Trove.new()
	local destroyed = false
	local shown = 0
	local pending: number? = nil
	local pendingAt = 0
	local applyActive: (index: number) -> ()

	local gui = make(playerGui, "ScreenGui", "WarehouseCctvUI", {
		IgnoreGuiInset = true,
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 60,
		Enabled = false,
	}) :: ScreenGui
	scope:Add(gui)

	local root = make(gui, "Frame", "Root", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	}) :: Frame

	-- Клики по кадру не должны уходить в мир и в физические мониторы кабинета.
	make(root, "Frame", "Blocker", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Active = true,
	})

	local leftBar = make(root, "Frame", "LeftBar", {
		BackgroundColor3 = C.Glass,
		BorderSizePixel = 0,
	}) :: Frame
	local rightBar = make(root, "Frame", "RightBar", {
		BackgroundColor3 = C.Glass,
		BorderSizePixel = 0,
	}) :: Frame

	local topBar = make(root, "Frame", "TopBar", {
		BackgroundColor3 = C.Plate,
		BorderSizePixel = 0,
	}) :: Frame
	make(topBar, "Frame", "Accent", {
		Position = UDim2.new(0, 0, 1, -2),
		Size = UDim2.new(1, 0, 0, 2),
		BackgroundColor3 = C.Amber,
		BorderSizePixel = 0,
	})

	local title = make(topBar, "TextLabel", "Title", {
		Position = UDim2.fromScale(0.02, 0),
		Size = UDim2.fromScale(0.38, 1),
		BackgroundTransparency = 1,
		Text = "СКЛАД №66 · CCTV",
		TextColor3 = C.Amber,
		Font = Enum.Font.GothamBold,
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Left,
	}) :: TextLabel
	textConstraint(title, 13, 24)

	local cameraLabel = make(topBar, "TextLabel", "Camera", {
		Position = UDim2.fromScale(0.40, 0),
		Size = UDim2.fromScale(0.38, 1),
		BackgroundTransparency = 1,
		Text = "КАМЕРА НЕ ВЫБРАНА",
		TextColor3 = C.Cyan,
		Font = Enum.Font.GothamBold,
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Center,
	}) :: TextLabel
	textConstraint(cameraLabel, 13, 24)

	local rec = make(topBar, "TextLabel", "Rec", {
		Position = UDim2.fromScale(0.78, 0),
		Size = UDim2.fromScale(0.20, 1),
		BackgroundTransparency = 1,
		Text = "● ЗАПИСЬ",
		TextColor3 = C.Red,
		Font = Enum.Font.GothamBold,
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Right,
	}) :: TextLabel
	textConstraint(rec, 12, 22)

	local bottomBar = make(root, "Frame", "BottomBar", {
		BackgroundColor3 = C.Plate,
		BorderSizePixel = 0,
	}) :: Frame
	make(bottomBar, "Frame", "Accent", {
		Size = UDim2.new(1, 0, 0, 2),
		BackgroundColor3 = C.Amber,
		BorderSizePixel = 0,
	})

	local grid = make(bottomBar, "Frame", "Grid", {
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	}) :: Frame
	local gridLayout = make(grid, "UIGridLayout", "Layout", {
		FillDirection = Enum.FillDirection.Horizontal,
		FillDirectionMaxCells = 6,
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		CellSize = UDim2.new(1 / 6, -6, 1, 0),
		CellPadding = UDim2.fromOffset(6, 0),
	}) :: UIGridLayout

	local buttons: { TextButton } = {}
	for i, spec in ipairs(CAMERAS) do
		local btn = make(grid, "TextButton", "Camera" .. i, {
			LayoutOrder = i,
			BackgroundColor3 = C.Key,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Modal = true,
			Text = spec.Short .. "\n" .. spec.Tag,
			TextColor3 = C.Text,
			Font = Enum.Font.GothamBold,
			TextScaled = true,
		}) :: TextButton
		stroke(btn, C.Line, 2)
		textConstraint(btn, 11, 24)
		buttons[i] = btn
		scope:Connect(btn.Activated, function()
			if destroyed then
				return
			end
			pending = i
			pendingAt = os.clock()
			applyActive(i)
			callbacks.OnSelectCamera(i)
		end)
	end

	local back = make(bottomBar, "TextButton", "Back", {
		BackgroundColor3 = C.Red,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Modal = true,
		Text = "НАЗАД · Q",
		TextColor3 = C.Ink,
		Font = Enum.Font.GothamBold,
		TextScaled = true,
	}) :: TextButton
	textConstraint(back, 14, 28)
	scope:Connect(back.Activated, function()
		if destroyed then
			return
		end
		callbacks.OnBack()
	end)

	-- Угловые скобки центрального окна: рамка кадра без перекрытия картинки.
	local corners: { { Box: Frame, H: Frame, V: Frame } } = {}
	for i = 1, 4 do
		local box = make(root, "Frame", "Corner" .. i, {
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Size = UDim2.fromOffset(26, 26),
		}) :: Frame
		local hBar = make(box, "Frame", "H", {
			BackgroundColor3 = C.Cyan,
			BorderSizePixel = 0,
			Size = UDim2.new(1, 0, 0, 2),
		}) :: Frame
		local vBar = make(box, "Frame", "V", {
			BackgroundColor3 = C.Cyan,
			BorderSizePixel = 0,
			Size = UDim2.new(0, 2, 1, 0),
		}) :: Frame
		corners[i] = { Box = box, H = hBar, V = vBar }
	end

	applyActive = function(index: number)
		shown = index
		for i, btn in ipairs(buttons) do
			local active = i == index
			btn.BackgroundColor3 = if active then C.Cyan else C.Key
			btn.TextColor3 = if active then C.Ink else C.Text
		end
		local spec = CAMERAS[index]
		cameraLabel.Text = if spec ~= nil
			then string.format("%s · %s", spec.Short, spec.Title)
			else "КАМЕРА НЕ ВЫБРАНА"
	end

	local function applyLayout()
		local camera = Workspace.CurrentCamera
		local viewport = if camera ~= nil then camera.ViewportSize else Vector2.new(1280, 720)
		local portrait = viewport.Y > viewport.X
		local topH = math.max(56, math.floor(viewport.Y * (if portrait then 0.09 else 0.11)))
		local bottomH = math.max(
			if portrait then 190 else 96,
			math.floor(viewport.Y * (if portrait then 0.24 else 0.20))
		)
		local sideW = if portrait then 0 else math.max(12, math.floor(viewport.X * 0.03))

		topBar.Size = UDim2.new(1, 0, 0, topH)
		bottomBar.Position = UDim2.new(0, 0, 1, -bottomH)
		bottomBar.Size = UDim2.new(1, 0, 0, bottomH)
		leftBar.Visible = not portrait
		rightBar.Visible = not portrait
		leftBar.Size = UDim2.new(0, sideW, 1, 0)
		rightBar.Position = UDim2.new(1, -sideW, 0, 0)
		rightBar.Size = UDim2.new(0, sideW, 1, 0)

		if portrait then
			local backH = 60
			grid.Position = UDim2.fromOffset(8, 8)
			grid.Size = UDim2.new(1, -16, 1, -(backH + 20))
			gridLayout.FillDirectionMaxCells = 3
			gridLayout.CellSize = UDim2.new(1 / 3, -6, 0.5, -5)
			gridLayout.CellPadding = UDim2.fromOffset(6, 6)
			back.AnchorPoint = Vector2.new(0.5, 1)
			back.Position = UDim2.new(0.5, 0, 1, -8)
			back.Size = UDim2.new(1, -16, 0, backH)
		else
			local backW = math.max(150, math.floor(viewport.X * 0.16))
			grid.Position = UDim2.fromOffset(8, 8)
			grid.Size = UDim2.new(1, -(backW + 24), 1, -16)
			gridLayout.FillDirectionMaxCells = 6
			gridLayout.CellSize = UDim2.new(1 / 6, -6, 1, 0)
			gridLayout.CellPadding = UDim2.fromOffset(6, 0)
			back.AnchorPoint = Vector2.new(1, 0.5)
			back.Position = UDim2.new(1, -8, 0.5, 0)
			back.Size = UDim2.new(0, backW, 1, -16)
		end

		local x0, y0 = sideW, topH
		local x1, y1 = viewport.X - sideW, viewport.Y - bottomH
		local inset = 10
		local arm = 26
		local tl = corners[1]
		local tr = corners[2]
		local bl = corners[3]
		local br = corners[4]
		if tl ~= nil and tr ~= nil and bl ~= nil and br ~= nil then
			tl.Box.Position = UDim2.fromOffset(x0 + inset, y0 + inset)
			tl.H.Position = UDim2.fromOffset(0, 0)
			tl.V.Position = UDim2.fromOffset(0, 0)

			tr.Box.Position = UDim2.fromOffset(x1 - inset - arm, y0 + inset)
			tr.H.Position = UDim2.fromOffset(0, 0)
			tr.V.Position = UDim2.new(1, -2, 0, 0)

			bl.Box.Position = UDim2.fromOffset(x0 + inset, y1 - inset - arm)
			bl.H.Position = UDim2.new(0, 0, 1, -2)
			bl.V.Position = UDim2.fromOffset(0, 0)

			br.Box.Position = UDim2.fromOffset(x1 - inset - arm, y1 - inset - arm)
			br.H.Position = UDim2.new(0, 0, 1, -2)
			br.V.Position = UDim2.new(1, -2, 0, 0)
		end
	end

	local function resetPending()
		pending = nil
		pendingAt = 0
	end

	local function update(data: { [string]: any })
		if destroyed then
			return
		end
		applyLayout()
		local active = validIndex(data.ActiveCamera)
		if active == nil then
			-- 0 от сервера — устаревшее эхо: открытый кадр не сбрасываем.
			return
		end
		local wait = pending
		if wait ~= nil then
			if active == wait or os.clock() - pendingAt >= PENDING_TIMEOUT then
				pending = nil
			else
				return
			end
		end
		if active ~= shown then
			applyActive(active)
		end
	end

	local function setOpen(open: boolean, data: { [string]: any }?)
		if destroyed then
			return
		end
		-- Защита выбора живёт только внутри одного сеанса: иначе повторное
		-- открытие в течение 2 с игнорировало бы актуальный ActiveCamera.
		resetPending()
		if open then
			if data ~= nil then
				update(data)
				if validIndex(data.ActiveCamera) == nil then
					applyActive(1)
				end
			end
			applyLayout()
			if shown == 0 then
				applyActive(1)
			end
		elseif shown ~= 0 then
			-- Закрытый оверлей не хранит выбранную камеру до следующего сеанса.
			applyActive(0)
		end
		gui.Enabled = open
	end

	scope:Connect(Workspace:GetPropertyChangedSignal("CurrentCamera"), function()
		if not destroyed and gui.Enabled then
			applyLayout()
		end
	end)

	applyActive(0)
	applyLayout()

	local kit: Kit = {
		SetOpen = setOpen,
		IsOpen = function(): boolean
			return gui.Enabled
		end,
		Update = update,
		Destroy = function()
			if destroyed then
				return
			end
			destroyed = true
			scope:Destroy()
		end,
	}
	return kit
end

return CctvUI
