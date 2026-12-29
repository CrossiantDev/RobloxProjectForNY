--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Boss66Config = require(ReplicatedStorage.Shared.Config.Boss66Config)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local PultConfig = require(ReplicatedStorage.Shared.Config.PultConfig)
local RemoteNames = require(ReplicatedStorage.Shared.Network.RemoteNames)
local StoryConfig = require(ReplicatedStorage.Shared.Config.StoryConfig)
local Trove = require(ReplicatedStorage.Packages.Trove)
local RoundClock = require(script.Parent.Parent.Util.RoundClock)

local DialogueService = require(script.Parent.DialogueService)
local GameStateService = require(script.Parent.GameStateService)
local ReviveService = require(script.Parent.ReviveService)

type FriendKey = GameTypes.FriendKey

local FinaleService = {}
local GiftLetters = require(script.Parent.Parent.Util.GiftLetters)

local ROLE_KEYS: { FriendKey } = { "Host", "Friend1", "Friend2", "Friend3" }
-- The panel assigns named story roles, but the four boxes keep their stable
-- profile keys. Use the same mapping for name plates and access checks.
local ROLE_BY_PROFILE: { [FriendKey]: PultConfig.StoryRoleId } = {
	Host = "Host",
	Friend1 = PultConfig.RoleOrder[1],
	Friend2 = PultConfig.RoleOrder[2],
	Friend3 = PultConfig.RoleOrder[3],
}
local ROLE_TO_BOX: { [FriendKey]: string } = {
	Host = "GiftBox_Host",
	Friend1 = "GiftBox_Friend1",
	Friend2 = "GiftBox_Friend2",
	Friend3 = "GiftBox_Friend3",
}

local FIREWORK_COLORS = {
	Color3.fromRGB(255, 86, 78),
	Color3.fromRGB(255, 212, 74),
	Color3.fromRGB(72, 224, 255),
	Color3.fromRGB(112, 245, 142),
	Color3.fromRGB(255, 118, 218),
}

local _serviceTrove = Trove.new()
local _finaleTrove: any = nil
local _fakeRoomTrove: any = nil
local _trueFinaleTrove: any = nil
local _initialized = false
local _trueCelebrationActive = false
local _openedGifts: { [FriendKey]: boolean } = {}
local _closedGifts: { [FriendKey]: boolean } = {}
local _giftsUnlocked = false
local _readingSilence = false
local _saluteHeld = false
local _finalSaluteTriggered = false
local _fakeTrapTriggered = false
local _fakeProximitySpoken = false
local _giftBillboards: { [FriendKey]: TextLabel } = {}
local _activeRoles: { FriendKey } = {}
local _rolePlayer: { [FriendKey]: Player } = {}
local _playerRole: { [Player]: FriendKey } = {}
local _boxes: { [FriendKey]: BasePart } = {}
local _boxPrompts: { [FriendKey]: ProximityPrompt } = {}
local _spawnedBoxes: { [FriendKey]: Model } = {}
local _connectedGiftPrompts: { [ProximityPrompt]: boolean } = {}

local _trapHandler: ((Player) -> ())? = nil
local _fakeGiftPromptsWired: { [ProximityPrompt]: boolean } = {}
local _fakeGiftCooldown: { [Player]: number } = {}

local function findFirst(name: string): Instance?
	return Workspace:FindFirstChild(name, true)
end

local function toBasePart(instance: Instance?): BasePart?
	if instance == nil then
		return nil
	end
	if instance:IsA("BasePart") then
		return instance
	end
	if instance:IsA("Model") then
		if instance.PrimaryPart ~= nil then
			return instance.PrimaryPart
		end
		for _, descendant in ipairs(instance:GetDescendants()) do
			if descendant:IsA("BasePart") then
				return descendant
			end
		end
	end
	return nil
end

local function getActivePlayers(includeDead: boolean?): { Player }
	local active: { Player } = {}
	for _, player in ipairs(Players:GetPlayers()) do
		if
			player.Parent == Players
			and player:GetAttribute("IsSpectatorHost") ~= true
			and (includeDead or player:GetAttribute("ArchiveDead") ~= true)
		then
			table.insert(active, player)
			if #active >= Boss66Config.MaxGiftBoxes then
				break
			end
		end
	end
	return active
end

-- Only participating players receive gifts, including a playing host in Studio.
local function refreshRoleAssignments()
	table.clear(_rolePlayer)
	table.clear(_playerRole)
	table.clear(_activeRoles)
	local used: { [FriendKey]: boolean } = {}
	local activePlayers = getActivePlayers()

	for _, player in ipairs(activePlayers) do
		local assigned = player:GetAttribute("StoryRole")
		if typeof(assigned) == "string" then
			for _, key in ipairs(ROLE_KEYS) do
				if assigned == ROLE_BY_PROFILE[key] and not used[key] then
					used[key] = true
					_rolePlayer[key] = player
					_playerRole[player] = key
					break
				end
			end
		end
	end

	local unassigned: { Player } = {}
	for _, player in ipairs(activePlayers) do
		if _playerRole[player] == nil then
			table.insert(unassigned, player)
		end
	end
	local unassignedIndex = 1
	for _, key in ipairs(ROLE_KEYS) do
		local player = unassigned[unassignedIndex]
		if not used[key] and player ~= nil then
			unassignedIndex += 1
			used[key] = true
			_rolePlayer[key] = player
			_playerRole[player] = key
		end
	end

	for _, key in ipairs(ROLE_KEYS) do
		if _rolePlayer[key] ~= nil then
			table.insert(_activeRoles, key)
		end
	end
end

local function getRoleDisplayName(roleKey: FriendKey): string
	local assigned = _rolePlayer[roleKey]
	if assigned ~= nil then
		return assigned.DisplayName
	end
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr:GetAttribute("StoryRole") == ROLE_BY_PROFILE[roleKey] then
			return plr.DisplayName
		end
	end
	local profile = StoryConfig.Friends[roleKey]
	if profile ~= nil and profile.DisplayName ~= "" then
		return profile.DisplayName
	end
	return tostring(roleKey)
end

local function countOpenedGifts(): number
	local count = 0
	for _, key in ipairs(_activeRoles) do
		if _openedGifts[key] == true then
			count += 1
		end
	end
	return count
end

local GIFT_PALETTES = {
	{ Box = Color3.fromRGB(168, 34, 38), Ribbon = Color3.fromRGB(238, 198, 92) },
	{ Box = Color3.fromRGB(32, 108, 62), Ribbon = Color3.fromRGB(240, 206, 108) },
	{ Box = Color3.fromRGB(44, 88, 152), Ribbon = Color3.fromRGB(218, 228, 240) },
	{ Box = Color3.fromRGB(196, 128, 36), Ribbon = Color3.fromRGB(178, 36, 36) },
}

local function getTrueFinaleRoom(): Instance?
	local map = Workspace:FindFirstChild(Boss66Config.Scene.MapName)
	return if map ~= nil then map:FindFirstChild(Boss66Config.TrueFinale.RoomName) else nil
end

local function updateSummaryBoard()
	local trueRoom = getTrueFinaleRoom()
	local board: Instance? = nil
	if trueRoom ~= nil then
		board = trueRoom:FindFirstChild(Boss66Config.TrueFinale.SummaryBoardName, true)
	end
	if board == nil then
		local map = Workspace:FindFirstChild("Map")
		local room = if map ~= nil
			then map:FindFirstChild(Boss66Config.Scene.FinaleRoomName)
			else nil
		local props = if room ~= nil then room:FindFirstChild("Props") else nil
		board = if props ~= nil then props:FindFirstChild("SummaryBoard") else nil
	end
	if board == nil or not board:IsA("BasePart") then
		return
	end

	local gui = board:FindFirstChildOfClass("SurfaceGui")
	if gui == nil then
		local sg = Instance.new("SurfaceGui")
		sg.Name = "SummaryGui"
		sg.Face = Enum.NormalId.Front
		sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		sg.PixelsPerStud = 42
		sg.LightInfluence = 0.12
		sg.Parent = board
		gui = sg
	else
		gui.Face = Enum.NormalId.Front
	end

	local lbl = gui:FindFirstChildOfClass("TextLabel")
	if lbl == nil then
		local tl = Instance.new("TextLabel")
		tl.Size = UDim2.fromScale(1, 1)
		tl.BackgroundColor3 = Color3.fromRGB(40, 26, 20)
		tl.TextColor3 = Color3.fromRGB(255, 238, 198)
		tl.Font = Enum.Font.Code
		tl.TextScaled = true
		tl.TextWrapped = true
		tl.Parent = gui
		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0, 18)
		pad.PaddingRight = UDim.new(0, 18)
		pad.PaddingTop = UDim.new(0, 14)
		pad.PaddingBottom = UDim.new(0, 14)
		pad.Parent = tl
		local stroke = Instance.new("UIStroke")
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Color = Color3.fromRGB(242, 198, 68)
		stroke.Thickness = 4
		stroke.Parent = tl
		lbl = tl
	end

	local stages = GameStateService.GetCompletedStages()
	local completedCount = 0
	for s = 1, 3 do
		if stages[s] == true then
			completedCount += 1
		end
	end
	if GameStateService.IsArchiveCompleted() then
		completedCount += 1
	end

	local names: { string } = {}
	for _, key in ipairs(_activeRoles) do
		table.insert(names, getRoleDisplayName(key))
	end
	local teamText = if #names > 0 then table.concat(names, ", ") else "—"

	lbl.Text = string.format(
		"ДОСКА ПОЧЁТА · СМЕНА №66 ЗАКРЫТА!\nС НОВЫМ 2027 ГОДОМ!\n\nКоманда: %s\nЭтапов пройдено: %d/4  •  Подарков открыто: %d/%d\n\nЗагляни под ёлку за своим подарком!",
		teamText,
		completedCount,
		countOpenedGifts(),
		#_activeRoles
	)
end

local function refreshGiftLabels()
	for _, key in ipairs(_activeRoles) do
		local lbl = _giftBillboards[key]
		if lbl ~= nil and lbl.Parent ~= nil then
			local status = if _openedGifts[key] then " ✓" else ""
			lbl.Text = getRoleDisplayName(key) .. status
		end
	end
	updateSummaryBoard()
end

local function fireFinaleEventAll(payload: { [string]: any })
	local evt = RemoteNames.GetEvent(RemoteNames.Events.FinaleEvent)
	if evt ~= nil then
		evt:FireAllClients(payload)
	end
end

local function fireFinaleEventPlayer(player: Player, payload: { [string]: any })
	local evt = RemoteNames.GetEvent(RemoteNames.Events.FinaleEvent)
	if evt ~= nil then
		evt:FireClient(player, payload)
	end
end

local function canOpenGift(player: Player, roleKey: FriendKey): boolean
	if player:GetAttribute("IsSpectatorHost") then
		return false
	end
	local owner = _rolePlayer[roleKey]
	if owner == player then
		return true
	end
	-- Admins may only open unassigned, still-closed boxes; a playing admin
	-- must not consume a gift assigned to another player.
	if PultConfig.IsAdminPlayer(player) then
		return owner == nil and _openedGifts[roleKey] ~= true
	end
	return false
end

local startArenaFireworks: (trove: any) -> ()
local unlockGiftsForReading: () -> ()
local teleportTeamToTrueFinale: () -> boolean

local function triggerFinalSaluteAndFireworks()
	if _finalSaluteTriggered or not _trueCelebrationActive then
		return
	end
	local trove = _trueFinaleTrove
	if trove == nil then
		return
	end
	_finalSaluteTriggered = true
	_readingSilence = false
	DialogueService.PlayVoice("F_FN09", {
		Priority = DialogueService.Priority.Cutscene,
		Portrait = "KioskHappy",
		Force = true,
	})
	-- Fire first rocket strictly after "Заслужили!" near the end of F_FN09 (8.08s).
	trove:Add(task.delay(7.8, function()
		if not _trueCelebrationActive or trove ~= _trueFinaleTrove then
			return
		end
		fireFinaleEventAll({
			Kind = "Toast",
			Text = Boss66Config.Texts.AllGiftsOpened,
		})
		startArenaFireworks(trove)
	end))
end

local function checkAllGiftsClosed()
	if not _trueCelebrationActive or _finalSaluteTriggered or #_activeRoles == 0 then
		return
	end
	-- Count only currently present non-spectator recipients.
	local presentRequired = 0
	local closedPresent = 0
	for _, key in ipairs(_activeRoles) do
		local owner = _rolePlayer[key]
		if
			owner ~= nil
			and owner.Parent == Players
			and owner:GetAttribute("IsSpectatorHost") ~= true
		then
			presentRequired += 1
			if _closedGifts[key] == true then
				closedPresent += 1
			end
		end
	end
	if presentRequired > 0 and closedPresent >= presentRequired then
		if not _saluteHeld then
			triggerFinalSaluteAndFireworks()
		end
	end
end

local function isAllClosedReady(): boolean
	if not _trueCelebrationActive or #_activeRoles == 0 then
		return false
	end
	local presentRequired = 0
	local closedPresent = 0
	for _, key in ipairs(_activeRoles) do
		local owner = _rolePlayer[key]
		if
			owner ~= nil
			and owner.Parent == Players
			and owner:GetAttribute("IsSpectatorHost") ~= true
		then
			presentRequired += 1
			if _closedGifts[key] == true then
				closedPresent += 1
			end
		end
	end
	return presentRequired > 0 and closedPresent >= presentRequired
end

function FinaleService.SetSaluteHold(held: boolean)
	_saluteHeld = held
	if not held and _trueCelebrationActive and not _finalSaluteTriggered and isAllClosedReady() then
		triggerFinalSaluteAndFireworks()
	end
end

function FinaleService.UnlockGiftsNow(): boolean
	if not _trueCelebrationActive then
		return false
	end
	unlockGiftsForReading()
	return true
end

function FinaleService.ReplayCelebration(): boolean
	if not _trueCelebrationActive then
		return false
	end
	local trove = _trueFinaleTrove
	if trove == nil then
		return false
	end
	_finalSaluteTriggered = false
	triggerFinalSaluteAndFireworks()
	return true
end

function FinaleService.ReturnAllToTrueFinale(): boolean
	if getTrueFinaleRoom() == nil then
		return false
	end
	return teleportTeamToTrueFinale()
end

function FinaleService.AdminSimulateOpenCloseAllCards(): (boolean, string)
	if not _trueCelebrationActive then
		return false, "Истинный финал не активен"
	end
	if not _giftsUnlocked then
		unlockGiftsForReading()
	end
	for _, key in ipairs(_activeRoles) do
		_openedGifts[key] = true
		_closedGifts[key] = true
	end
	refreshGiftLabels()
	checkAllGiftsClosed()
	return true,
		"Кооп-симуляция: все открытки открыты и закрыты"
end

function FinaleService.GetAdminState(): { [string]: any }
	local cards = {}
	for _, key in ipairs(ROLE_KEYS) do
		local owner = _rolePlayer[key]
		local opened = _openedGifts[key] == true
		local closed = _closedGifts[key] == true
		table.insert(cards, {
			RoleKey = key,
			Name = getRoleDisplayName(key),
			UserId = if owner ~= nil then owner.UserId else nil,
			Assigned = owner ~= nil,
			Opened = opened,
			Reading = opened and not closed,
			Closed = closed,
		})
	end
	return {
		TrueCelebrationActive = _trueCelebrationActive,
		FakeRoomActive = GameStateService.GetCurrentPhase() == "Finale"
			and not _trueCelebrationActive,
		GiftsUnlocked = _giftsUnlocked,
		ReadingSilence = _readingSilence,
		SaluteHeld = _saluteHeld,
		SaluteTriggered = _finalSaluteTriggered,
		AllClosedReady = isAllClosedReady(),
		Cards = cards,
	}
end

function FinaleService.ForceFinishCards()
	if not _trueCelebrationActive then
		return
	end
	for _, key in ipairs(_activeRoles) do
		_closedGifts[key] = true
	end
	_saluteHeld = false
	triggerFinalSaluteAndFireworks()
end

function FinaleService.CancelFakeRoomLines()
	_fakeTrapTriggered = true
	if _fakeRoomTrove ~= nil then
		_fakeRoomTrove:Clean()
		_fakeRoomTrove = nil
	end
end

unlockGiftsForReading = function()
	if _giftsUnlocked or not _trueCelebrationActive then
		return
	end
	_giftsUnlocked = true
	_readingSilence = true
	DialogueService.CancelAll("ReadingGiftsSilence")
	refreshGiftLabels()
	fireFinaleEventAll({
		Kind = "Toast",
		Text = "Подарки под ёлкой можно открывать!",
	})
end

local function onGiftTriggered(player: Player, box: BasePart, roleKey: FriendKey)
	if not _giftsUnlocked then
		fireFinaleEventPlayer(player, {
			Kind = "Toast",
			Text = "Сначала дослушайте поздравление Дежурного!",
		})
		return
	end
	local recipient = getRoleDisplayName(roleKey)
	if not canOpenGift(player, roleKey) then
		fireFinaleEventPlayer(player, {
			Kind = "Toast",
			Text = "Это подарок для "
				.. recipient
				.. "! Найди коробку со своим именем.",
		})
		return
	end
	if _openedGifts[roleKey] == true then
		return
	end

	_openedGifts[roleKey] = true
	local bow = box:FindFirstChild("Bow")
	if bow ~= nil and bow:IsA("BasePart") then
		bow.Color = Color3.fromRGB(255, 240, 140)
	end

	refreshGiftLabels()

	local profile = StoryConfig.Friends[roleKey]
	local letter = GiftLetters.ByRole[ROLE_BY_PROFILE[roleKey]]
	local title = if profile ~= nil and profile.GiftTitle ~= ""
		then profile.GiftTitle
		else ("Подарок для " .. recipient)
	local message = if profile ~= nil and profile.GiftMessage ~= ""
		then profile.GiftMessage
		else "С Новым 2027 годом! Спасибо за смену на Станции #66!"
	local imageId = if profile ~= nil and typeof(profile.GiftImageId) == "string"
		then profile.GiftImageId
		else ""

	-- Silence during postcard reading; fireworks trigger only after all recipients close their cards.
	fireFinaleEventPlayer(player, {
		Kind = "OpenGift",
		RoleKey = roleKey,
		RecipientName = recipient,
		GiftTitle = if letter then letter.Title else title,
		GiftMessage = if letter then letter.Message else message,
		GiftImageId = if letter then letter.ImageId else imageId,
		Signature = if letter then GiftLetters.Signature else "",
	})
end

local function getGiftSlotPosition(slotIndex: number): Vector3
	local trueRoom = getTrueFinaleRoom()
	if trueRoom ~= nil then
		local trueSlot = toBasePart(
			trueRoom:FindFirstChild(
				Boss66Config.TrueFinale.GiftSlotPrefix .. tostring(slotIndex),
				true
			)
		)
		if trueSlot ~= nil then
			return Vector3.new(trueSlot.Position.X, trueSlot.Position.Y + 1.3, trueSlot.Position.Z)
		end
		local tfCenter = Boss66Config.TrueFinale.Center
		local angle = ((slotIndex - 1) / 4) * math.pi * 1.15 - 0.15
		return Vector3.new(
			tfCenter.X - 11 + math.cos(angle) * 5.2,
			Boss66Config.TrueFinale.FloorY + 1.3,
			tfCenter.Z - 10 + math.sin(angle) * 5.2
		)
	end

	local floorY = Boss66Config.Coordinates.BossArenaFloorY
	local arenaCenter = Boss66Config.Coordinates.BossArena
	local slotPart = toBasePart(findFirst("GiftSlot_" .. tostring(slotIndex)))
	if slotPart ~= nil then
		return Vector3.new(slotPart.Position.X, floorY + 3.2, slotPart.Position.Z)
	end
	local rigPart = toBasePart(findFirst(Boss66Config.Scene.RealGiftRig))
	if rigPart ~= nil then
		return Vector3.new(
			rigPart.Position.X + (slotIndex - 2) * 5,
			floorY + 3.2,
			rigPart.Position.Z
		)
	end
	local map = Workspace:FindFirstChild("Map")
	local hasArena = map ~= nil and map:FindFirstChild(Boss66Config.Scene.ArenaName) ~= nil
	if not hasArena then
		local room = Boss66Config.Coordinates.FinaleNewYearRoom
		return Vector3.new(room.X + (slotIndex - 2) * 4, room.Y + 3.2, room.Z + 4)
	end
	return Vector3.new(arenaCenter.X + (slotIndex - 2) * 5, floorY + 3.2, arenaCenter.Z + 8)
end

local function createDynamicGiftBox(roleKey: FriendKey, slotIndex: number): (Model, BasePart)
	local position = getGiftSlotPosition(slotIndex)
	local palette = GIFT_PALETTES[((slotIndex - 1) % #GIFT_PALETTES) + 1]
	local model = Instance.new("Model")
	model.Name = "GiftBox_Dynamic_" .. tostring(roleKey)
	model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent

	local box = Instance.new("Part")
	box.Name = "Box"
	box.Size = Vector3.new(2.8, 2.6, 2.8)
	box.Position = position
	box.Anchored = true
	box.CanCollide = true
	box.Color = palette.Box
	box.Material = Enum.Material.SmoothPlastic
	box.TopSurface = Enum.SurfaceType.Smooth
	box.BottomSurface = Enum.SurfaceType.Smooth
	box.Parent = model

	local ribbonA = Instance.new("Part")
	ribbonA.Name = "RibbonA"
	ribbonA.Size = Vector3.new(0.48, 2.68, 2.88)
	ribbonA.Position = position
	ribbonA.Anchored = true
	ribbonA.CanCollide = false
	ribbonA.Color = palette.Ribbon
	ribbonA.Material = Enum.Material.Metal
	ribbonA.Parent = box

	local ribbonB = Instance.new("Part")
	ribbonB.Name = "RibbonB"
	ribbonB.Size = Vector3.new(2.88, 2.68, 0.48)
	ribbonB.Position = position
	ribbonB.Anchored = true
	ribbonB.CanCollide = false
	ribbonB.Color = palette.Ribbon
	ribbonB.Material = Enum.Material.Metal
	ribbonB.Parent = box

	local bow = Instance.new("Part")
	bow.Name = "Bow"
	bow.Size = Vector3.new(1.25, 0.55, 1.25)
	bow.Position = position + Vector3.new(0, 1.56, 0)
	bow.Anchored = true
	bow.CanCollide = false
	bow.Color = palette.Ribbon
	bow.Material = Enum.Material.Neon
	bow.Parent = box

	model.PrimaryPart = box
	model.Parent = Workspace
	return model, box
end

local function setupGiftBox(roleKey: FriendKey, box: BasePart)
	local displayName = getRoleDisplayName(roleKey)
	local prompt = box:FindFirstChildOfClass("ProximityPrompt")
	if prompt == nil then
		local p = Instance.new("ProximityPrompt")
		p.Name = "GiftPrompt"
		p.ActionText = "Открыть подарок"
		p.ObjectText = displayName
		p.HoldDuration = 0
		p.MaxActivationDistance = 9
		p.ClickablePrompt = true
		p.RequiresLineOfSight = false
		p.Parent = box
		prompt = p
	end
	if prompt ~= nil then
		prompt.ActionText = "Открыть подарок"
		prompt.ObjectText = displayName
		prompt.ClickablePrompt = true
		prompt.RequiresLineOfSight = false
		_boxPrompts[roleKey] = prompt
	end

	local oldBb = box:FindFirstChild("GiftNameBillboard")
	if oldBb ~= nil then
		oldBb:Destroy()
	end
	local bb = Instance.new("BillboardGui")
	bb.Name = "GiftNameBillboard"
	bb.Size = UDim2.fromScale(3.1, 0.85)
	bb.StudsOffset = Vector3.new(0, 1.65, 0)
	bb.MaxDistance = 30
	bb.AlwaysOnTop = true
	bb.Parent = box

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundColor3 = Color3.fromRGB(38, 28, 22)
	lbl.BackgroundTransparency = 0.2
	lbl.Font = Enum.Font.GothamBold
	lbl.TextScaled = true
	lbl.TextColor3 = Color3.fromRGB(255, 236, 180)
	lbl.Text = displayName
	lbl.Parent = bb
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = lbl
	_giftBillboards[roleKey] = lbl

	if prompt ~= nil and not _connectedGiftPrompts[prompt] then
		_connectedGiftPrompts[prompt] = true
		_serviceTrove:Connect(prompt.Triggered, function(plr: Player)
			onGiftTriggered(plr, box, roleKey)
		end)
	end
end

local function setBoxVisibility(box: BasePart, visible: boolean)
	local transparency = if visible then 0 else 1
	box.Transparency = transparency
	for _, descendant in ipairs(box:GetDescendants()) do
		if descendant:IsA("BasePart") then
			descendant.Transparency = transparency
		end
	end
end

local function ensureGiftBox(roleKey: FriendKey): BasePart?
	local existing = _boxes[roleKey]
	if existing ~= nil and existing.Parent ~= nil then
		return existing
	end
	local map = Workspace:FindFirstChild("Map")
	local hasBossArena = map ~= nil and map:FindFirstChild(Boss66Config.Scene.ArenaName) ~= nil
	if not hasBossArena then
		local inter = Workspace:FindFirstChild("Interactables")
		local oldBox = if inter ~= nil then inter:FindFirstChild(ROLE_TO_BOX[roleKey]) else nil
		if oldBox ~= nil and oldBox:IsA("BasePart") then
			_boxes[roleKey] = oldBox
			return oldBox
		end
	end
	local slotIndex = 1
	for index, key in ipairs(ROLE_KEYS) do
		if key == roleKey then
			slotIndex = index
			break
		end
	end
	local model, box = createDynamicGiftBox(roleKey, slotIndex)
	_serviceTrove:Add(model)
	_spawnedBoxes[roleKey] = model
	_boxes[roleKey] = box
	return box
end

local function deactivateGiftBox(roleKey: FriendKey)
	local spawned = _spawnedBoxes[roleKey]
	if spawned ~= nil then
		_serviceTrove:Remove(spawned)
		spawned:Destroy()
		_spawnedBoxes[roleKey] = nil
		_boxes[roleKey] = nil
		_giftBillboards[roleKey] = nil
		_boxPrompts[roleKey] = nil
	end
	local box = _boxes[roleKey]
	if box ~= nil and box.Parent ~= nil then
		local prompt = box:FindFirstChildOfClass("ProximityPrompt")
		if prompt ~= nil then
			prompt.Enabled = false
		end
		local bb = box:FindFirstChild("GiftNameBillboard")
		if bb ~= nil and bb:IsA("BillboardGui") then
			bb.Enabled = false
		end
		setBoxVisibility(box, false)
	end
end

local function refreshActiveGiftBoxes()
	refreshRoleAssignments()
	local hasBossOrTrue = false
	local map = Workspace:FindFirstChild(Boss66Config.Scene.MapName)
	if map ~= nil then
		hasBossOrTrue = map:FindFirstChild(Boss66Config.Scene.ArenaName) ~= nil
			or map:FindFirstChild(Boss66Config.TrueFinale.RoomName) ~= nil
	end
	if hasBossOrTrue and not _trueCelebrationActive then
		for _, key in ipairs(ROLE_KEYS) do
			deactivateGiftBox(key)
		end
		refreshGiftLabels()
		return
	end
	for _, key in ipairs(ROLE_KEYS) do
		if _rolePlayer[key] ~= nil then
			local box = ensureGiftBox(key)
			if box ~= nil then
				setBoxVisibility(box, true)
				setupGiftBox(key, box)
				local prompt = _boxPrompts[key]
				if prompt ~= nil and prompt.Parent ~= nil then
					prompt.Enabled = true
				end
			end
		else
			deactivateGiftBox(key)
		end
	end
	refreshGiftLabels()
end

-- ---------------------------------------------------------------------------
-- Fake gift trap hook (FinaleService -> Boss66Service without cyclic require)
-- ---------------------------------------------------------------------------

function FinaleService.SetBossTrapHandler(handler: ((Player) -> ())?)
	_trapHandler = handler
end

local function findFakeGiftPrompt(): ProximityPrompt?
	local map = Workspace:FindFirstChild(Boss66Config.Scene.MapName)
	local scope: Instance = if map ~= nil then map else Workspace
	local direct = scope:FindFirstChild(Boss66Config.Scene.FakeGiftPromptName, true)
	if direct ~= nil and direct:IsA("ProximityPrompt") then
		return direct
	end
	return nil
end

local function ensureFakeGiftPrompt(): ProximityPrompt?
	local existing = findFakeGiftPrompt()
	if existing ~= nil then
		return existing
	end
	local map = Workspace:FindFirstChild(Boss66Config.Scene.MapName)
	local scope: Instance = if map ~= nil then map else Workspace
	local fakeGift = scope:FindFirstChild(Boss66Config.Scene.FakeGiftName, true)
	local host = toBasePart(fakeGift)
	if host == nil then
		return nil
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = Boss66Config.Scene.FakeGiftPromptName
	prompt.ActionText = Boss66Config.Prompts.FakeGiftAction
	prompt.ObjectText = Boss66Config.Prompts.FakeGiftObject
	prompt.HoldDuration = Boss66Config.Prompts.FakeGiftHold
	prompt.MaxActivationDistance = Boss66Config.Prompts.FakeGiftRange
	prompt.ClickablePrompt = true
	prompt.RequiresLineOfSight = false
	prompt.Parent = host
	_serviceTrove:Add(prompt)
	return prompt
end

local function tryWireFakeGiftPrompt(): boolean
	local prompt = ensureFakeGiftPrompt()
	if prompt == nil then
		return false
	end
	prompt.HoldDuration = Boss66Config.Prompts.FakeGiftHold
	prompt.MaxActivationDistance = Boss66Config.Prompts.FakeGiftRange
	prompt.ClickablePrompt = true
	prompt.RequiresLineOfSight = false
	if not _fakeGiftPromptsWired[prompt] then
		_fakeGiftPromptsWired[prompt] = true
		_serviceTrove:Connect(prompt.Triggered, function(player: Player)
			if player:GetAttribute("IsSpectatorHost") or RoundClock.IsPaused() then
				return
			end
			local now = RoundClock.Now()
			local last = _fakeGiftCooldown[player]
			if last ~= nil and now - last < Boss66Config.Trap.PromptCooldownSeconds then
				return
			end
			_fakeGiftCooldown[player] = now
			local handler = _trapHandler
			if handler ~= nil then
				handler(player)
			end
		end)
	end
	return true
end

-- ---------------------------------------------------------------------------
-- Celebrations
-- ---------------------------------------------------------------------------

local function getCelebrationBurstPos(): Vector3
	if getTrueFinaleRoom() ~= nil then
		return Boss66Config.TrueFinale.FireworkOrigin
			+ Vector3.new(math.random(-22, 22), math.random(-2, 10), math.random(-14, 6))
	end
	local map = Workspace:FindFirstChild(Boss66Config.Scene.MapName)
	local arena = if map ~= nil then map:FindFirstChild(Boss66Config.Scene.ArenaName) else nil
	local anchor: Vector3
	if arena ~= nil then
		local part = toBasePart(arena)
		anchor = if part ~= nil then part.Position else Boss66Config.Coordinates.BossArena
	else
		anchor = Boss66Config.Coordinates.FinaleNewYearRoom
	end
	return anchor + Vector3.new(math.random(-10, 10), 16 + math.random(0, 4), math.random(-10, 10))
end

startArenaFireworks = function(trove: any)
	trove:Add(task.spawn(function()
		while _trueCelebrationActive do
			fireFinaleEventAll({
				Kind = "Firework",
				Position = getCelebrationBurstPos(),
				Color = FIREWORK_COLORS[math.random(1, #FIREWORK_COLORS)],
				Small = false,
			})
			task.wait(Boss66Config.Progress.CelebrationFireworkInterval)
		end
	end))
end

local function revealRealGiftRig(trove: any)
	local rig = findFirst(Boss66Config.Scene.RealGiftRig)
	if rig == nil then
		return
	end
	local targetY = Boss66Config.Coordinates.RealGiftRigEndY
	local duration = Boss66Config.Progress.RigDescentSeconds
	if rig:IsA("Model") then
		local model = rig
		local startPivot = model:GetPivot()
		local targetPivot = startPivot + Vector3.new(0, targetY - startPivot.Position.Y, 0)
		trove:Add(task.spawn(function()
			local elapsed = 0
			local step = 1 / 30
			while elapsed < duration do
				if not _trueCelebrationActive or model.Parent == nil then
					return
				end
				elapsed += step
				local alpha = math.clamp(elapsed / duration, 0, 1)
				local eased = 1 - (1 - alpha) * (1 - alpha)
				model:PivotTo(startPivot:Lerp(targetPivot, eased))
				task.wait(step)
			end
			if model.Parent ~= nil then
				model:PivotTo(targetPivot)
			end
		end))
	elseif rig:IsA("BasePart") then
		local part = rig
		local startCf = part.CFrame
		local targetCf = CFrame.new(Vector3.new(startCf.X, targetY, startCf.Z))
			* (startCf - startCf.Position)
		trove:Add(task.spawn(function()
			local elapsed = 0
			local step = 1 / 30
			while elapsed < duration do
				if not _trueCelebrationActive or part.Parent == nil then
					return
				end
				elapsed += step
				local alpha = math.clamp(elapsed / duration, 0, 1)
				local eased = 1 - (1 - alpha) * (1 - alpha)
				part.CFrame = startCf:Lerp(targetCf, eased)
				task.wait(step)
			end
			if part.Parent ~= nil then
				part.CFrame = targetCf
			end
		end))
	end
end

teleportTeamToTrueFinale = function(): boolean
	local trueRoom = getTrueFinaleRoom()
	if trueRoom == nil then
		return false
	end
	local activePlayers = getActivePlayers()
	if #activePlayers == 0 then
		activePlayers = getActivePlayers(true)
	end
	local tfCenter = Boss66Config.TrueFinale.Center
	local tfFloor = Boss66Config.TrueFinale.FloorY
	for idx, player in ipairs(activePlayers) do
		if player.Parent == Players then
			ReviveService.RevivePlayer(player)
			local char = player.Character
			if char ~= nil then
				local hum = char:FindFirstChildOfClass("Humanoid")
				if hum ~= nil then
					hum.PlatformStand = false
					hum.Health = hum.MaxHealth
				end
				local root = char:FindFirstChild("HumanoidRootPart")
				if root ~= nil and root:IsA("BasePart") then
					root.Anchored = false
					root.AssemblyLinearVelocity = Vector3.zero
					root.AssemblyAngularVelocity = Vector3.zero
				end
				local spawnPart = toBasePart(
					trueRoom:FindFirstChild(
						Boss66Config.TrueFinale.SpawnPrefix .. tostring(idx),
						true
					)
				)
				local targetPos = if spawnPart ~= nil
					then Vector3.new(
						spawnPart.Position.X,
						spawnPart.Position.Y + 3.2,
						spawnPart.Position.Z
					)
					else Vector3.new(
						tfCenter.X + ((idx - 2.5) * 4.0),
						tfFloor + 3.2,
						tfCenter.Z + 11.0
					)
				task.spawn(function()
					pcall(function()
						player:RequestStreamAroundAsync(targetPos)
					end)
				end)
				char:PivotTo(CFrame.lookAt(targetPos, targetPos + Vector3.new(0, 0, -1)))
			end
		end
	end
	return true
end

-- Called by Boss66Service after DefeatShutdown + Reboot2027.
function FinaleService.StartTrueCelebration()
	FinaleService.CancelFakeRoomLines()
	_trueCelebrationActive = true
	_giftsUnlocked = false
	_readingSilence = false
	_finalSaluteTriggered = false
	table.clear(_openedGifts)
	table.clear(_closedGifts)

	if _finaleTrove ~= nil then
		_finaleTrove:Clean()
		_finaleTrove = nil
	end
	if _trueFinaleTrove ~= nil then
		_trueFinaleTrove:Clean()
	end
	local trove = Trove.new()
	_trueFinaleTrove = trove

	Workspace:SetAttribute("Boss66ArenaActive", false)
	Workspace:SetAttribute("TrueFinaleActive", true)

	local function beginTrueDialogueAndBoxes()
		refreshActiveGiftBoxes()
		refreshGiftLabels()
		-- Fireworks intentionally wait until all recipients close their cards and F_FN09 finishes!
		fireFinaleEventAll({
			Kind = "TrueCelebration",
		})
		for _, p in ipairs(Players:GetPlayers()) do
			if p.Parent == Players and p:GetAttribute("IsSpectatorHost") ~= true then
				DialogueService.TriggerForPlayer(p, "KioskFinale", nil, false)
			end
		end
		-- Safety unlock if everyone closes/skips dialog early or waits too long.
		trove:Add(task.delay(65, function()
			if _trueCelebrationActive and not _giftsUnlocked and trove == _trueFinaleTrove then
				unlockGiftsForReading()
			end
		end))
	end

	local hasTrueRoom = getTrueFinaleRoom() ~= nil
	if hasTrueRoom then
		fireFinaleEventAll({ Kind = "TrueFinaleTransition" })
		trove:Add(task.spawn(function()
			task.wait(Boss66Config.TrueFinale.TransitionFadeSeconds)
			if not _trueCelebrationActive or trove ~= _trueFinaleTrove then
				return
			end
			teleportTeamToTrueFinale()
			beginTrueDialogueAndBoxes()
		end))
		return
	end

	revealRealGiftRig(trove)
	beginTrueDialogueAndBoxes()
end

local function startFinaleCelebration()
	if _trueCelebrationActive then
		return
	end
	if _finaleTrove ~= nil then
		_finaleTrove:Clean()
	end
	if _fakeRoomTrove ~= nil then
		_fakeRoomTrove:Clean()
	end
	_fakeTrapTriggered = false
	_fakeProximitySpoken = false
	_finaleTrove = Trove.new()
	local fakeTrove = Trove.new()
	_fakeRoomTrove = fakeTrove
	refreshGiftLabels()

	-- NO fireworks and NO FIN_01 in the fake New Year room!
	-- Play atmospheric welcome F_FK01 immediately, F_FK02 after 8s, F_FK04 once near FakeGift.
	fakeTrove:Add(task.spawn(function()
		task.wait(0.6)
		if _fakeTrapTriggered or _trueCelebrationActive or _fakeRoomTrove ~= fakeTrove then
			return
		end
		DialogueService.PlayVoice("F_FK01", {
			Priority = DialogueService.Priority.Story,
			Portrait = "KioskSmug",
			Force = true,
		})
		task.wait(8.2)
		if _fakeTrapTriggered or _trueCelebrationActive or _fakeRoomTrove ~= fakeTrove then
			return
		end
		DialogueService.PlayVoice("F_FK02", {
			Priority = DialogueService.Priority.Reaction,
			Portrait = "Kiosk",
		})
	end))

	fakeTrove:Add(task.spawn(function()
		local giftPos = Boss66Config.Cutscene.FakeGift
		local earliestAt = os.clock() + 8.4
		while
			not _fakeTrapTriggered
			and not _trueCelebrationActive
			and _fakeRoomTrove == fakeTrove
		do
			task.wait(0.35)
			if os.clock() < earliestAt or _fakeProximitySpoken then
				continue
			end
			for _, p in ipairs(Players:GetPlayers()) do
				if p.Parent == Players and p:GetAttribute("IsSpectatorHost") ~= true then
					local root = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
					if root ~= nil and root:IsA("BasePart") then
						if (root.Position - giftPos).Magnitude <= 11.0 then
							_fakeProximitySpoken = true
							DialogueService.PlayVoice("F_FK04", {
								Priority = DialogueService.Priority.Hint,
								Portrait = "KioskSmug",
							})
							break
						end
					end
				end
			end
		end
	end))
end

local function stopFinaleCelebration()
	_trueCelebrationActive = false
	_giftsUnlocked = false
	_readingSilence = false
	_saluteHeld = false
	_finalSaluteTriggered = false
	table.clear(_openedGifts)
	table.clear(_closedGifts)
	Workspace:SetAttribute("TrueFinaleActive", false)
	for _, key in ipairs(ROLE_KEYS) do
		deactivateGiftBox(key)
	end
	fireFinaleEventAll({ Kind = "ResetTrueFinale" })
	if _fakeRoomTrove ~= nil then
		_fakeRoomTrove:Clean()
		_fakeRoomTrove = nil
	end
	if _finaleTrove ~= nil then
		_finaleTrove:Clean()
		_finaleTrove = nil
	end
	if _trueFinaleTrove ~= nil then
		_trueFinaleTrove:Clean()
		_trueFinaleTrove = nil
	end
end

function FinaleService.CancelTrueCelebration()
	if not _trueCelebrationActive and _trueFinaleTrove == nil then
		return
	end
	stopFinaleCelebration()
end

function FinaleService.Init()
	if _initialized then
		return
	end
	_initialized = true
end

function FinaleService.Start()
	refreshActiveGiftBoxes()
	tryWireFakeGiftPrompt()
	_serviceTrove:Add(task.spawn(function()
		while not tryWireFakeGiftPrompt() do
			task.wait(1.0)
		end
	end))

	_serviceTrove:Connect(GameStateService.PhaseChanged, function(phase: string)
		if phase == "Finale" then
			startFinaleCelebration()
		else
			stopFinaleCelebration()
		end
	end)

	local function bindPlayerRole(player: Player)
		if player:GetAttribute("IsSpectatorHost") == true then
			return
		end
		_serviceTrove:Connect(player:GetAttributeChangedSignal("StoryRole"), function()
			refreshActiveGiftBoxes()
		end)
		refreshActiveGiftBoxes()
	end

	for _, p in ipairs(Players:GetPlayers()) do
		if p:GetAttribute("IsSpectatorHost") ~= true then
			bindPlayerRole(p)
		end
	end
	_serviceTrove:Connect(Players.PlayerAdded, function(player: Player)
		bindPlayerRole(player)
		refreshActiveGiftBoxes()
	end)
	local finaleEvt = RemoteNames.GetEvent(RemoteNames.Events.FinaleEvent)
	if finaleEvt ~= nil then
		_serviceTrove:Connect(finaleEvt.OnServerEvent, function(player: Player, payload: unknown)
			if typeof(payload) ~= "table" or not _trueCelebrationActive then
				return
			end
			if player:GetAttribute("IsSpectatorHost") == true then
				return
			end
			local data = payload :: { [string]: any }
			if data.Kind == "FinaleDialogueDone" then
				unlockGiftsForReading()
			elseif data.Kind == "GiftClosed" and typeof(data.RoleKey) == "string" then
				local roleKey = data.RoleKey :: FriendKey
				if
					_rolePlayer[roleKey] == player
					or (PultConfig.IsAdminPlayer(player) and _rolePlayer[roleKey] == nil)
				then
					_closedGifts[roleKey] = true
					checkAllGiftsClosed()
				end
			end
		end)
	end

	_serviceTrove:Connect(Players.PlayerRemoving, function(player: Player)
		_fakeGiftCooldown[player] = nil
		task.defer(function()
			refreshActiveGiftBoxes()
			checkAllGiftsClosed()
		end)
	end)

	if GameStateService.GetCurrentPhase() == "Finale" then
		startFinaleCelebration()
	end
end

function FinaleService.Destroy()
	stopFinaleCelebration()
	_serviceTrove:Clean()
	table.clear(_connectedGiftPrompts)
	table.clear(_fakeGiftPromptsWired)
	table.clear(_spawnedBoxes)
	table.clear(_boxes)
	table.clear(_boxPrompts)
	table.clear(_giftBillboards)
end

return FinaleService
