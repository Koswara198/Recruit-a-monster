---------------------------------------------------------------------
-- BackpackClient
-- Backpack bergaya inventory Minecraft untuk SEMUA monster milik pemain. Menggantikan panel lama
-- Pasukan, Jual, dan Koleksi/Plot Pet.
--  * Grid slot berisi model 3D monster (ViewportFrame, dibuat malas hanya untuk slot yang terlihat)
--  * Klik slot -> panel detail (stat, trait, peluang) + aksi: Hotbar, Pasukan, Ambil dari plot, Kunci, Jual
--  * Hotbar (tombol angka 1..N): seret monster dari Backpack ke slot hotbar, atau klik kanan / tombol "Ke Hotbar"
--  * Menaruh monster ke plot: pilih monster di hotbar -> klik area plot milikmu
--  * "Auto Plot" menaruh monster terbaik ke plot secara otomatis
-- Semua aksi hanyalah permintaan; server yang memvalidasi.
-- Kunci: B = buka/tutup backpack, 1..9 = pilih slot hotbar, Q = batal pilihan.
---------------------------------------------------------------------
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local GuiService = game:GetService("GuiService")
local ContextActionService = game:GetService("ContextActionService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local plotAction = remotes:WaitForChild("PlotPetAction")
local plotSync = remotes:WaitForChild("PlotPetSync")
local armyAction = remotes:WaitForChild("ArmyAction")
local armySync = remotes:WaitForChild("ArmySync")
local sellAction = remotes:WaitForChild("PetSellAction")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local MonsterConfig = require(Shared:WaitForChild("MonsterConfig"))
local MutationConfig = require(Shared:WaitForChild("MutationConfig"))
local TraitUtil = require(Shared:WaitForChild("TraitUtil"))
local PetStats = require(Shared:WaitForChild("PetStats"))
local PetFilter = require(Shared:WaitForChild("PetFilter"))
local UIStyle = require(Shared:WaitForChild("UIStyle"))
local C = UIStyle.Colors

local HOTBAR_SIZE = GameConfig.PlotPets.HotbarSize or 9
local CONFIRM_FROM_RARITY_INDEX = 3 -- Rare ke atas meminta konfirmasi saat dijual satuan
local WHITE = Color3.new(1, 1, 1)
local SLOT_BG = Color3.fromRGB(70, 78, 140)
local PREVIEW_BG = Color3.fromRGB(58, 66, 122)
local FAST = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local OPEN_INFO = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local PLACE_ACTION = "BackpackPlaceMonster"

---------------------------------------------------------------------
-- State dari server
---------------------------------------------------------------------
local owned = {}         -- { {uid, id, size, mutation}, ... }
local ownedByUid = {}    -- [uid] = entri di atas
local infoByUid = {}     -- [uid] = PetStats.Get(...)
local placedList, placedSet, armySet, lockedSet = {}, {}, {}, {}
local hotbar = table.create(HOTBAR_SIZE, "")
local capacity = 0
local nextSlotCost: number? = nil
local gotSync = false

-- State UI
local selectedUid: string? = nil     -- monster yang detailnya sedang dilihat
local selectedHotbar: number? = nil  -- slot hotbar yang sedang dipegang
local placementUid: string? = nil    -- monster siap ditaruh ke plot (slot hotbar terpilih berisi monster)
local lastShown = {}                 -- item yang tampil setelah filter (untuk jual massal)
local suppressClickUntil = 0         -- abaikan klik sesaat setelah seret-lepas
local slots = {}                     -- [uid] = rekaman slot backpack
local hotbarSlots = {}               -- [i] = rekaman slot hotbar

local setOpen, render, refreshHotbar, refreshPlacement, selectUid -- forward declarations

local function num(n: number, d: number?): string
	return PetStats.FormatNumber(n, d or 1)
end
local function rarityColor(info)
	return MonsterConfig.Rarities[info.Rarity].Color
end
local function hotbarIndexOf(uid: string): number?
	return table.find(hotbar, uid)
end
local function fitText(b: TextButton, maxSize: number)
	b.TextScaled = true
	local c = Instance.new("UITextSizeConstraint")
	c.MaxTextSize = maxSize
	c.MinTextSize = 8
	c.Parent = b
end
local function ink(parent: Instance, p)
	p.Color = p.Color or C.Ink
	p.NoStroke = true
	return UIStyle.label(parent, p)
end

---------------------------------------------------------------------
-- Layar: HUD utama + overlay (tooltip, ghost seret)
---------------------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "BackpackHUD"
gui.ResetOnSpawn = false
gui.Parent = playerGui

local overlay = Instance.new("ScreenGui")
overlay.Name = "BackpackOverlay"
overlay.ResetOnSpawn = false
overlay.IgnoreGuiInset = true -- koordinat = posisi mouse (GetMouseLocation)
overlay.DisplayOrder = 60
overlay.Parent = playerGui

local openBtn = UIStyle.button(gui, {
	Name = "OpenBackpack",
	Position = UDim2.fromOffset(16, 278),
	Size = UDim2.fromOffset(250, 38),
	Color = C.Blue,
	TextSize = 17,
})

local function refreshOpenBtn()
	local count = player:GetAttribute("MonsterCount") or #owned
	if UserInputService.KeyboardEnabled then
		openBtn.Text = ("Backpack: %d / %d  [B]"):format(count, MonsterConfig.MaxInventory)
	else
		openBtn.Text = ("Backpack %d/%d"):format(count, MonsterConfig.MaxInventory)
	end
end
refreshOpenBtn()

---------------------------------------------------------------------
-- Jendela Backpack
---------------------------------------------------------------------
local window = UIStyle.window(gui, {
	Name = "BackpackPanel",
	Title = "Backpack",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(780, 470),
	Visible = false,
	OnClose = function()
		setOpen(false)
	end,
})
local body = window.Body

-- Kolom kiri: filter, grid, aksi, status
local filter = PetFilter.new(body, {
	Position = UDim2.fromOffset(12, 8),
	Size = UDim2.fromOffset(462, 32),
	DefaultSort = 1, -- Rarity tertinggi dulu
	OnChanged = function()
		render()
	end,
})

local gridFrame = Instance.new("Frame")
gridFrame.Name = "Grid"
gridFrame.Position = UDim2.fromOffset(12, 46)
gridFrame.Size = UDim2.fromOffset(462, 288)
gridFrame.BackgroundColor3 = C.Dark
gridFrame.BorderSizePixel = 0
gridFrame.Parent = body
UIStyle.corner(gridFrame, 12)
UIStyle.outline(gridFrame, 3)

local scroll = Instance.new("ScrollingFrame")
scroll.Name = "Scroll"
scroll.Size = UDim2.fromScale(1, 1)
scroll.BackgroundTransparency = 1
scroll.BorderSizePixel = 0
scroll.ScrollBarThickness = 8
scroll.ScrollBarImageColor3 = UIStyle.Outline
scroll.ScrollingDirection = Enum.ScrollingDirection.Y
scroll.CanvasSize = UDim2.new()
scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
scroll.Parent = gridFrame

local grid = Instance.new("UIGridLayout")
grid.CellSize = UDim2.fromOffset(64, 64)
grid.CellPadding = UDim2.fromOffset(6, 6)
grid.SortOrder = Enum.SortOrder.LayoutOrder
grid.FillDirection = Enum.FillDirection.Horizontal
grid.HorizontalAlignment = Enum.HorizontalAlignment.Left
grid.Parent = scroll

local gridPad = Instance.new("UIPadding")
gridPad.PaddingTop = UDim.new(0, 8)
gridPad.PaddingBottom = UDim.new(0, 8)
gridPad.PaddingLeft = UDim.new(0, 8)
gridPad.PaddingRight = UDim.new(0, 8)
gridPad.Parent = scroll

local emptyGridLabel = UIStyle.label(gridFrame, {
	Position = UDim2.fromOffset(20, 90),
	Size = UDim2.new(1, -40, 0, 100),
	TextSize = 18,
	AlignX = Enum.TextXAlignment.Center,
	Wrap = true,
	Visible = false,
})

local actionsRow = Instance.new("Frame")
actionsRow.Name = "Actions"
actionsRow.BackgroundTransparency = 1
actionsRow.Position = UDim2.fromOffset(12, 342)
actionsRow.Size = UDim2.fromOffset(462, 34)
actionsRow.Parent = body
local actionsLayout = Instance.new("UIListLayout")
actionsLayout.FillDirection = Enum.FillDirection.Horizontal
actionsLayout.Padding = UDim.new(0, 4)
actionsLayout.SortOrder = Enum.SortOrder.LayoutOrder
actionsLayout.Parent = actionsRow

local function actionButton(text: string, color: Color3, width: number, order: number): TextButton
	local b = UIStyle.button(actionsRow, {
		Text = text, Size = UDim2.fromOffset(width, 34), Color = color, TextSize = 14, LayoutOrder = order,
	})
	fitText(b, 14)
	return b
end
local autoBtn = actionButton("Auto Plot", C.Green, 80, 1)
local clearBtn = actionButton("Kosongkan Plot", C.Orange, 96, 2)
local unequipBtn = actionButton("Lepas Pasukan", C.Blue, 94, 3)
local slotBtn = actionButton("Slot +1", C.Cyan, 92, 4)
local bulkBtn = actionButton("Jual Massal", C.Red, 80, 5)

local statusLabel = ink(body, {
	Name = "Status",
	Position = UDim2.fromOffset(12, 384),
	Size = UDim2.fromOffset(462, 26),
	TextSize = 13,
	Wrap = true,
})

-- Kolom kanan: panel detail
local detail = UIStyle.panel(body, {
	Name = "Detail",
	Position = UDim2.fromOffset(486, 8),
	Size = UDim2.fromOffset(282, 402),
})
local detailEmpty = ink(detail, {
	Text = "Pilih monster di backpack\nuntuk melihat detailnya.\n\nSeret monster ke hotbar,\nlalu klik area plot untuk\nmenaruhnya.",
	TextSize = 17,
	Position = UDim2.fromOffset(16, 70),
	Size = UDim2.new(1, -32, 0, 220),
	AlignX = Enum.TextXAlignment.Center,
	AlignY = Enum.TextYAlignment.Top,
	Wrap = true,
})
local content = Instance.new("Frame")
content.Name = "Content"
content.BackgroundTransparency = 1
content.Size = UDim2.fromScale(1, 1)
content.Visible = false
content.Parent = detail

local previewBox = Instance.new("Frame")
previewBox.Name = "Preview"
previewBox.Position = UDim2.fromOffset(10, 10)
previewBox.Size = UDim2.fromOffset(262, 128)
previewBox.BackgroundColor3 = PREVIEW_BG
previewBox.BorderSizePixel = 0
previewBox.ClipsDescendants = true
previewBox.Parent = content
UIStyle.corner(previewBox, 12)
UIStyle.outline(previewBox, 3)

local infoList = Instance.new("Frame")
infoList.Name = "Info"
infoList.BackgroundTransparency = 1
infoList.Position = UDim2.fromOffset(12, 146)
infoList.Size = UDim2.fromOffset(258, 100)
infoList.Parent = content
local infoLayout = Instance.new("UIListLayout")
infoLayout.SortOrder = Enum.SortOrder.LayoutOrder
infoLayout.Parent = infoList

local function infoLine(h: number, size: number, order: number, stroke: boolean)
	local l = UIStyle.label(infoList, {
		Size = UDim2.new(1, 0, 0, h), TextSize = size, LayoutOrder = order,
		NoStroke = not stroke, Color = stroke and WHITE or C.Ink,
	})
	return l
end
-- Urutan baris: nama monster, mutasi, ukuran, rarity, peluang trait
local nameLine = infoLine(26, 22, 1, true)
local mutLine = infoLine(18, 14, 2, true)
local sizeLine = infoLine(18, 14, 3, true)
local rarityLine = infoLine(18, 14, 4, false)
local oddsLine = infoLine(18, 13, 5, false)

local statList = Instance.new("Frame")
statList.Name = "Stats"
statList.BackgroundTransparency = 1
statList.Position = UDim2.fromOffset(12, 250)
statList.Size = UDim2.fromOffset(258, 76)
statList.Parent = content
local statLayout = Instance.new("UIListLayout")
statLayout.SortOrder = Enum.SortOrder.LayoutOrder
statLayout.Parent = statList
local function statLine(order: number)
	return ink(statList, { Size = UDim2.new(1, 0, 0, 18), TextSize = 13, LayoutOrder = order })
end
local atkLine, incomeLine, priceLine, statusLine = statLine(1), statLine(2), statLine(3), statLine(4)

local function detailButton(color: Color3): TextButton
	local b = UIStyle.button(content, { Color = color, TextSize = 14, Size = UDim2.fromOffset(80, 32) })
	fitText(b, 14)
	return b
end
local hotbarBtn = detailButton(C.Orange)
local armyBtn = detailButton(C.Blue)
local takeBtn = detailButton(C.Red)
local lockBtn = detailButton(C.Gray)
local sellBtn = detailButton(C.Green)

-- Dialog konfirmasi (menutupi jendela)
local confirmOverlay = Instance.new("Frame")
confirmOverlay.Name = "ConfirmOverlay"
confirmOverlay.Size = UDim2.fromScale(1, 1)
confirmOverlay.BackgroundColor3 = Color3.new(0, 0, 0)
confirmOverlay.BackgroundTransparency = 0.45
confirmOverlay.BorderSizePixel = 0
confirmOverlay.Active = true -- menahan klik agar tidak tembus
confirmOverlay.Visible = false
confirmOverlay.ZIndex = 30
confirmOverlay.Parent = body

local confirmBox = UIStyle.panel(confirmOverlay, {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(370, 180),
	ZIndex = 31,
})
local confirmText = ink(confirmBox, {
	Position = UDim2.fromOffset(16, 14), Size = UDim2.new(1, -32, 0, 100),
	TextSize = 18, AlignX = Enum.TextXAlignment.Center, Wrap = true, ZIndex = 32,
})
local yesBtn = UIStyle.button(confirmBox, {
	Text = "Ya, Jual", Position = UDim2.new(0.5, -150, 1, -60), Size = UDim2.fromOffset(140, 44),
	Color = C.Green, TextSize = 18, ZIndex = 32,
})
local noBtn = UIStyle.button(confirmBox, {
	Text = "Batal", Position = UDim2.new(0.5, 10, 1, -60), Size = UDim2.fromOffset(140, 44),
	Color = C.Red, TextSize = 18, ZIndex = 32,
})
local pendingYes: (() -> ())? = nil
local function confirm(message: string, onYes: () -> ())
	confirmText.Text = message
	pendingYes = onYes
	confirmOverlay.Visible = true
end
yesBtn.Activated:Connect(function()
	confirmOverlay.Visible = false
	local fn = pendingYes
	pendingYes = nil
	if fn then
		fn()
	end
end)
noBtn.Activated:Connect(function()
	confirmOverlay.Visible = false
	pendingYes = nil
end)

---------------------------------------------------------------------
-- Hotbar (selalu tampil, tengah bawah) + petunjuk menaruh ke plot
---------------------------------------------------------------------
local hotbarFrame = Instance.new("Frame")
hotbarFrame.Name = "Hotbar"
hotbarFrame.AnchorPoint = Vector2.new(0.5, 1)
hotbarFrame.Position = UDim2.new(0.5, 0, 1, -16)
hotbarFrame.Size = UDim2.fromOffset(HOTBAR_SIZE * 54 + 8, 66)
hotbarFrame.BackgroundColor3 = C.Dark
hotbarFrame.BorderSizePixel = 0
hotbarFrame.Parent = gui
UIStyle.corner(hotbarFrame, 14)
UIStyle.outline(hotbarFrame, 3)

local hint = UIStyle.label(gui, {
	Name = "PlaceHint",
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -150),
	Size = UDim2.fromOffset(520, 26),
	TextSize = 17,
	AlignX = Enum.TextXAlignment.Center,
	Visible = false,
})
local hintFlash = 0

-- Ukuran hotbar: di layar pendek (HP) dibuat lebih kecil & disembunyikan saat Backpack terbuka
local HB = { Slot = 50, Pitch = 54, Pad = 6, Top = 8, Lift = 6 }
local backpackOpen = false
local function isCompactScreen(): boolean
	local h = gui.AbsoluteSize.Y
	return h > 0 and h < 500
end
local function updateHotbarVisibility()
	hotbarFrame.Visible = not (backpackOpen and isCompactScreen())
end
local function applyHotbarLayout()
	local compact = isCompactScreen()
	if compact then
		HB.Slot, HB.Pitch, HB.Pad, HB.Top, HB.Lift = 34, 37, 4, 5, 3
	else
		HB.Slot, HB.Pitch, HB.Pad, HB.Top, HB.Lift = 50, 54, 6, 8, 6
	end
	hotbarFrame.Size = UDim2.fromOffset((HOTBAR_SIZE - 1) * HB.Pitch + HB.Slot + HB.Pad * 2, HB.Top * 2 + HB.Slot)
	hotbarFrame.Position = UDim2.new(0.5, 0, 1, compact and -6 or -16)
	hint.Position = UDim2.new(0.5, 0, 1, compact and -98 or -150)
	for i, rec in hotbarSlots do
		rec.Button.Size = UDim2.fromOffset(HB.Slot, HB.Slot)
		rec.Button.Position = UDim2.fromOffset(HB.Pad + (i - 1) * HB.Pitch, selectedHotbar == i and HB.Top - HB.Lift or HB.Top)
	end
	updateHotbarVisibility()
end
gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(applyHotbarLayout)
local function flashHint(text: string)
	hintFlash += 1
	local mine = hintFlash
	hint.Text = text
	hint.TextColor3 = C.Red
	task.delay(1.6, function()
		if mine == hintFlash then
			hint.TextColor3 = WHITE
			refreshPlacement()
		end
	end)
end

-- Tooltip (nama monster saat disorot) di overlay
local tip = Instance.new("TextLabel")
tip.Name = "Tooltip"
tip.AutomaticSize = Enum.AutomaticSize.XY
tip.BackgroundColor3 = C.Dark
tip.BorderSizePixel = 0
tip.Font = UIStyle.Font
tip.TextSize = 15
tip.TextColor3 = WHITE
tip.Visible = false
tip.ZIndex = 100
tip.Parent = overlay
UIStyle.corner(tip, 8)
UIStyle.outline(tip, 2)
local tipPad = Instance.new("UIPadding")
tipPad.PaddingLeft = UDim.new(0, 8)
tipPad.PaddingRight = UDim.new(0, 8)
tipPad.PaddingTop = UDim.new(0, 4)
tipPad.PaddingBottom = UDim.new(0, 4)
tipPad.Parent = tip
local function moveTip()
	local m = UserInputService:GetMouseLocation()
	tip.Position = UDim2.fromOffset(m.X + 14, m.Y + 16)
end
local function showTip(text: string)
	if not UserInputService.MouseEnabled then
		return
	end
	tip.Text = text
	tip.Visible = true
	moveTip()
end
local function hideTip()
	tip.Visible = false
end

---------------------------------------------------------------------
-- Ikon 3D (ViewportFrame)
---------------------------------------------------------------------
local iconsFolder = ReplicatedStorage:FindFirstChild("MonsterIcons")
local function getTemplate(monsterId: string): Model?
	iconsFolder = iconsFolder or ReplicatedStorage:FindFirstChild("MonsterIcons")
	local t = iconsFolder and iconsFolder:FindFirstChild(monsterId)
	return t and t:IsA("Model") and t or nil
end

-- Tampilan mutasi di ikon (sama seperti di dunia): bagian dibagi bergantian di antara mutasi
local function applyMutationLook(model: Model, mutKey: string?)
	local mut = MutationConfig.Get(mutKey)
	if not mut then
		return
	end
	local styles = mut.Styles
	local i = 0
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d.Name ~= "HumanoidRootPart" and d.Transparency < 0.9 then
			local n = d.Name:lower()
			if not (n:find("eye", 1, true) or n:find("pupil", 1, true)) then
				local style = styles[i % #styles + 1]
				i += 1
				local tint = style.Tint
				if style.Rainbow then
					tint = Color3.fromHSV((i * 0.17) % 1, 0.75, 1)
				end
				local textured = d:IsA("MeshPart") and (d.TextureID ~= "" or d:FindFirstChildOfClass("SurfaceAppearance") ~= nil)
				if textured then -- sama seperti di dunia: tekstur dilepas agar warna mutasi terlihat
					d.TextureID = ""
					local sa = d:FindFirstChildOfClass("SurfaceAppearance")
					if sa then
						sa:Destroy()
					end
					d.Color = tint
				else
					d.Color = d.Color:Lerp(tint, style.TintAmount)
				end
				d.Material = style.Material
				d.Reflectance = style.Reflectance
			end
		end
	end
end

local function camParams(model: Model)
	local cf, size = model:GetBoundingBox()
	return { Center = cf.Position, Radius = size.Magnitude / 2, Look = cf.LookVector, Right = cf.RightVector }
end
-- Kamera dihitung dari bounding box (bukan offset tetap) agar model kecil/besar sama-sama pas
local function placeCam(cam: Camera, p, angle: number?)
	local dist = p.Radius / math.sin(math.rad(cam.FieldOfView) / 2) * 1.05
	local dir = (p.Look * 0.9 + p.Right * 0.55 + Vector3.new(0, 0.55, 0)).Unit
	if angle then
		dir = CFrame.Angles(0, angle, 0):VectorToWorldSpace(dir)
	end
	cam.CFrame = CFrame.lookAt(p.Center + dir * dist, p.Center)
end

local function makeViewport(parent: Instance, monsterId: string, mutKey: string?)
	local template = getTemplate(monsterId)
	if not template then
		return nil
	end
	local vf = Instance.new("ViewportFrame")
	vf.Name = "Icon"
	vf.BackgroundTransparency = 1
	vf.Size = UDim2.fromScale(1, 1)
	vf.Ambient = Color3.fromRGB(170, 170, 185)
	vf.LightColor = WHITE
	vf.LightDirection = Vector3.new(-0.5, -1, -0.6)
	local cam = Instance.new("Camera")
	cam.FieldOfView = 35
	cam.Parent = vf
	vf.CurrentCamera = cam
	local model = template:Clone()
	model:PivotTo(CFrame.identity)
	applyMutationLook(model, mutKey)
	model.Parent = vf
	local params = camParams(model)
	placeCam(cam, params)
	vf.Parent = parent
	return vf, model, cam, params
end

---------------------------------------------------------------------
-- Slot backpack
---------------------------------------------------------------------
local function makeChip(parent: Instance, letter: string, color: Color3, order: number): Frame
	local f = Instance.new("Frame")
	f.Name = letter
	f.Size = UDim2.fromOffset(16, 16)
	f.BackgroundColor3 = color
	f.BorderSizePixel = 0
	f.LayoutOrder = order
	f.Visible = false
	f.ZIndex = 6
	UIStyle.corner(f, 4)
	UIStyle.outline(f, 1.5)
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1
	t.Size = UDim2.fromScale(1, 1)
	t.Font = UIStyle.Font
	t.Text = letter
	t.TextSize = 12
	t.TextColor3 = WHITE
	t.ZIndex = 7
	t.Parent = f
	f.Parent = parent
	return f
end

local function statusText(uid: string): string
	local parts = {}
	if placedSet[uid] then
		table.insert(parts, "Di Plot")
	end
	if armySet[uid] then
		table.insert(parts, "Di Pasukan")
	end
	local h = hotbarIndexOf(uid)
	if h then
		table.insert(parts, "Hotbar " .. h)
	end
	if lockedSet[uid] then
		table.insert(parts, "Terkunci")
	end
	return table.concat(parts, "  •  ")
end

local function updateSlotStatus(slot)
	local uid = slot.Uid
	slot.Chips.P.Visible = placedSet[uid] == true
	slot.Chips.A.Visible = armySet[uid] == true
	slot.Chips.H.Visible = hotbarIndexOf(uid) ~= nil
	slot.Chips.L.Visible = lockedSet[uid] == true
	slot.Dim.Visible = placedSet[uid] == true
	slot.Selected.Visible = selectedUid == uid
end

local beginPress -- forward (seret)
local function toggleHotbar(uid: string)
	local idx = hotbarIndexOf(uid)
	if idx then
		plotAction:FireServer("Hotbar", idx, "")
	else
		plotAction:FireServer("HotbarAdd", uid)
	end
end

local function createBagSlot(uid: string, info)
	local rc = rarityColor(info)
	local b = Instance.new("TextButton")
	b.Name = uid
	b.AutoButtonColor = false
	b.Text = ""
	b.BackgroundColor3 = SLOT_BG
	b.BorderSizePixel = 0
	UIStyle.corner(b, 8)
	local stroke = UIStyle.outline(b, 3, rc)
	local scale = Instance.new("UIScale")
	scale.Parent = b

	local fallback = UIStyle.label(b, {
		Text = info.Name:sub(1, 1), TextSize = 28, Color = rc, AlignX = Enum.TextXAlignment.Center, ZIndex = 1,
	})
	local holder = Instance.new("Frame")
	holder.Name = "IconHolder"
	holder.BackgroundTransparency = 1
	holder.Size = UDim2.fromScale(1, 1)
	holder.ZIndex = 2
	holder.Parent = b

	local dim = Instance.new("Frame")
	dim.Name = "Dim"
	dim.Size = UDim2.fromScale(1, 1)
	dim.BackgroundColor3 = Color3.new(0, 0, 0)
	dim.BackgroundTransparency = 0.55
	dim.BorderSizePixel = 0
	dim.Visible = false
	dim.ZIndex = 4
	dim.Parent = b
	UIStyle.corner(dim, 8)

	-- Penanda status (kiri atas): P = di plot, A = di pasukan, H = di hotbar, L = terkunci
	local chipsRow = Instance.new("Frame")
	chipsRow.Name = "Chips"
	chipsRow.BackgroundTransparency = 1
	chipsRow.Position = UDim2.fromOffset(3, 3)
	chipsRow.Size = UDim2.fromOffset(40, 16)
	chipsRow.ZIndex = 6
	chipsRow.Parent = b
	local chipsLayout = Instance.new("UIListLayout")
	chipsLayout.FillDirection = Enum.FillDirection.Horizontal
	chipsLayout.Padding = UDim.new(0, 2)
	chipsLayout.SortOrder = Enum.SortOrder.LayoutOrder
	chipsLayout.Parent = chipsRow
	local chips = {
		P = makeChip(chipsRow, "P", C.Green, 1),
		A = makeChip(chipsRow, "A", C.Blue, 2),
		H = makeChip(chipsRow, "H", C.Orange, 3),
		L = makeChip(chipsRow, "L", C.Purple, 4),
	}

	-- Mutasi: satu titik berwarna per mutasi (kanan atas)
	local mut = MutationConfig.Get(info.Mutation)
	if mut then
		for i, name in mut.Names do
			local dot = Instance.new("Frame")
			dot.Name = "Mut" .. name
			dot.AnchorPoint = Vector2.new(1, 0)
			dot.Position = UDim2.new(1, -4 - (i - 1) * 11, 0, 4)
			dot.Size = UDim2.fromOffset(9, 9)
			dot.BackgroundColor3 = MutationConfig.Mutations[name].Color
			dot.BorderSizePixel = 0
			dot.ZIndex = 6
			UIStyle.corner(dot, 5)
			UIStyle.outline(dot, 1.5)
			dot.Parent = b
		end
	end

	-- Ukuran: tulisan kecil di bawah slot
	if info.Size then
		UIStyle.label(b, {
			Text = info.SizeText, TextSize = 11, Color = info.SizeColor, AlignX = Enum.TextXAlignment.Center,
			Position = UDim2.new(0, 0, 1, -16), Size = UDim2.new(1, 0, 0, 14), ZIndex = 6, Stroke = 2,
		})
	end

	local selected = Instance.new("Frame")
	selected.Name = "Selected"
	selected.Size = UDim2.fromScale(1, 1)
	selected.BackgroundTransparency = 1
	selected.Visible = false
	selected.ZIndex = 8
	selected.Parent = b
	UIStyle.corner(selected, 8)
	UIStyle.outline(selected, 3, WHITE)

	local slot = {
		Uid = uid, Button = b, Stroke = stroke, Holder = holder, Fallback = fallback, Dim = dim, Chips = chips,
		Selected = selected, Built = false, MonsterId = info.Id, MutKey = info.Mutation,
	}

	b.Activated:Connect(function()
		if os.clock() < suppressClickUntil then
			return
		end
		selectUid(uid)
	end)
	b.MouseButton2Click:Connect(function()
		toggleHotbar(uid) -- klik kanan = masuk/keluar hotbar
	end)
	b.MouseButton1Down:Connect(function()
		beginPress(uid, nil)
	end)
	b.MouseEnter:Connect(function()
		TweenService:Create(scale, FAST, { Scale = 1.06 }):Play()
		showTip(info.DisplayName)
	end)
	b.MouseLeave:Connect(function()
		TweenService:Create(scale, FAST, { Scale = 1 }):Play()
		hideTip()
	end)

	b.Parent = scroll
	slots[uid] = slot
	return slot
end

local function ensureIcon(slot)
	if slot.Built then
		return
	end
	local vf = makeViewport(slot.Holder, slot.MonsterId, slot.MutKey)
	if vf then
		slot.Built = true
		slot.Fallback.Visible = false
	end
end

-- Buat ikon 3D hanya untuk slot yang sedang terlihat di area gulir (hemat; backpack bisa 200 slot)
local function updateVisibleIcons()
	if not window.Root.Visible then
		return
	end
	local top = scroll.AbsolutePosition.Y
	local bottom = top + scroll.AbsoluteSize.Y
	local margin = scroll.AbsoluteSize.Y * 0.5
	for _, slot in slots do
		if not slot.Built and slot.Button.Visible then
			local y = slot.Button.AbsolutePosition.Y
			if y + slot.Button.AbsoluteSize.Y >= top - margin and y <= bottom + margin then
				ensureIcon(slot)
			end
		end
	end
end
local function scheduleIconUpdate()
	task.defer(function()
		RunService.Heartbeat:Wait() -- tunggu tata letak grid selesai dihitung
		updateVisibleIcons()
	end)
end
scroll:GetPropertyChangedSignal("CanvasPosition"):Connect(updateVisibleIcons)
scroll:GetPropertyChangedSignal("AbsoluteSize"):Connect(scheduleIconUpdate)

---------------------------------------------------------------------
-- Slot hotbar
---------------------------------------------------------------------
local function createHotbarSlot(i: number)
	local b = Instance.new("TextButton")
	b.Name = "Slot" .. i
	b.AutoButtonColor = false
	b.Text = ""
	b.Position = UDim2.fromOffset(6 + (i - 1) * 54, 8)
	b.Size = UDim2.fromOffset(50, 50)
	b.BackgroundColor3 = SLOT_BG
	b.BorderSizePixel = 0
	UIStyle.corner(b, 8)
	local stroke = UIStyle.outline(b, 3)
	b.Parent = hotbarFrame

	local fallback = UIStyle.label(b, { Text = "", TextSize = 24, AlignX = Enum.TextXAlignment.Center, ZIndex = 1 })
	local holder = Instance.new("Frame")
	holder.Name = "IconHolder"
	holder.BackgroundTransparency = 1
	holder.Size = UDim2.fromScale(1, 1)
	holder.ZIndex = 2
	holder.Parent = b
	UIStyle.label(b, {
		Text = tostring(i), TextSize = 12, Position = UDim2.fromOffset(4, 1), Size = UDim2.fromOffset(16, 14), ZIndex = 6, Stroke = 2,
	})
	local selected = Instance.new("Frame")
	selected.Name = "Selected"
	selected.Size = UDim2.fromScale(1, 1)
	selected.BackgroundTransparency = 1
	selected.Visible = false
	selected.ZIndex = 8
	selected.Parent = b
	UIStyle.corner(selected, 8)
	UIStyle.outline(selected, 3, WHITE)

	local rec = { Index = i, Button = b, Stroke = stroke, Holder = holder, Fallback = fallback, Selected = selected, Uid = "" }
	hotbarSlots[i] = rec

	b.Activated:Connect(function()
		if os.clock() < suppressClickUntil then
			return
		end
		if selectedHotbar == i then
			selectedHotbar = nil
		else
			selectedHotbar = i
			local uid = hotbar[i]
			if uid ~= "" and ownedByUid[uid] and window.Root.Visible then
				selectUid(uid)
			end
		end
		refreshHotbar()
		refreshPlacement()
	end)
	b.MouseButton2Click:Connect(function()
		if hotbar[i] ~= "" then
			plotAction:FireServer("Hotbar", i, "") -- klik kanan = kosongkan slot
		end
	end)
	b.MouseButton1Down:Connect(function()
		if hotbar[i] ~= "" then
			beginPress(hotbar[i], i)
		end
	end)
	b.MouseEnter:Connect(function()
		local info = infoByUid[hotbar[i]]
		if info then
			showTip(info.DisplayName)
		end
	end)
	b.MouseLeave:Connect(hideTip)
end
for i = 1, HOTBAR_SIZE do
	createHotbarSlot(i)
end
applyHotbarLayout()

refreshHotbar = function()
	for i, rec in hotbarSlots do
		local uid = hotbar[i]
		local info = uid ~= "" and ownedByUid[uid] and infoByUid[uid] or nil
		if info then
			if rec.Uid ~= uid then
				rec.Uid = uid
				local old = rec.Holder:FindFirstChild("Icon")
				if old then
					old:Destroy()
				end
				local vf = makeViewport(rec.Holder, info.Id, info.Mutation)
				rec.Fallback.Text = vf and "" or info.Name:sub(1, 1)
			end
			rec.Fallback.TextColor3 = rarityColor(info)
			rec.Stroke.Color = rarityColor(info)
		else
			if rec.Uid ~= "" then
				rec.Uid = ""
				local old = rec.Holder:FindFirstChild("Icon")
				if old then
					old:Destroy()
				end
				rec.Fallback.Text = ""
			end
			rec.Stroke.Color = UIStyle.Outline
		end
		local isSel = selectedHotbar == i
		rec.Selected.Visible = isSel
		TweenService:Create(rec.Button, FAST, { Position = UDim2.fromOffset(HB.Pad + (i - 1) * HB.Pitch, isSel and HB.Top - HB.Lift or HB.Top) }):Play()
	end
end

---------------------------------------------------------------------
-- Seret & lepas (mouse): Backpack -> hotbar, antar slot hotbar, hotbar -> backpack / plot
---------------------------------------------------------------------
local drag = nil -- { Uid, From, Start, Active, Ghost }

local function pointIn(guiObj: GuiObject, point: Vector2): boolean
	local p, s = guiObj.AbsolutePosition, guiObj.AbsoluteSize
	return point.X >= p.X and point.X <= p.X + s.X and point.Y >= p.Y and point.Y <= p.Y + s.Y
end

beginPress = function(uid: string, fromHotbar: number?)
	if not UserInputService.MouseEnabled then
		return -- layar sentuh: gulir dipakai untuk menggeser daftar; pakai tombol "Ke Hotbar"
	end
	drag = { Uid = uid, From = fromHotbar, Start = UserInputService:GetMouseLocation(), Active = false }
end

local tryPlaceAt -- forward (menaruh ke plot)

local function startDrag()
	local info = infoByUid[drag.Uid]
	if not info then
		drag = nil
		return
	end
	drag.Active = true
	hideTip()
	local ghost = Instance.new("Frame")
	ghost.Name = "DragGhost"
	ghost.AnchorPoint = Vector2.new(0.5, 0.5)
	ghost.Size = UDim2.fromOffset(54, 54)
	ghost.BackgroundColor3 = SLOT_BG
	ghost.BackgroundTransparency = 0.1
	ghost.BorderSizePixel = 0
	ghost.ZIndex = 90
	UIStyle.corner(ghost, 8)
	UIStyle.outline(ghost, 3, rarityColor(info))
	makeViewport(ghost, info.Id, info.Mutation)
	ghost.Parent = overlay
	drag.Ghost = ghost
	local m = UserInputService:GetMouseLocation()
	ghost.Position = UDim2.fromOffset(m.X, m.Y)
end

local function finishDrag(d)
	local mouse = UserInputService:GetMouseLocation()
	local point = mouse - GuiService:GetGuiInset() -- koordinat GUI (sama dengan AbsolutePosition)
	local target
	for i, rec in hotbarSlots do
		if pointIn(rec.Button, point) then
			target = i
			break
		end
	end
	if target then
		if d.From then
			if d.From ~= target then
				plotAction:FireServer("HotbarSwap", d.From, target)
			end
		else
			plotAction:FireServer("Hotbar", target, d.Uid)
		end
	elseif d.From then
		if window.Root.Visible and pointIn(window.Root, point) then
			plotAction:FireServer("Hotbar", d.From, "") -- diseret kembali ke backpack = keluar hotbar
		else
			local cam = workspace.CurrentCamera
			if cam then
				tryPlaceAt(cam:ViewportPointToRay(mouse.X, mouse.Y), d.Uid) -- dilepas di dunia = taruh di plot
			end
		end
	end
end

UserInputService.InputChanged:Connect(function(input)
	if input.UserInputType ~= Enum.UserInputType.MouseMovement then
		return
	end
	if tip.Visible then
		moveTip()
	end
	if drag then
		local pos = UserInputService:GetMouseLocation()
		if not drag.Active and (pos - drag.Start).Magnitude > 8 then
			startDrag()
		end
		if drag and drag.Active then
			drag.Ghost.Position = UDim2.fromOffset(pos.X, pos.Y)
		end
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType ~= Enum.UserInputType.MouseButton1 or not drag then
		return
	end
	local d = drag
	drag = nil
	if d.Active then
		suppressClickUntil = os.clock() + 0.2
		if d.Ghost then
			d.Ghost:Destroy()
		end
		finishDrag(d)
	end
end)

---------------------------------------------------------------------
-- Menaruh monster ke plot: pilih di hotbar -> klik area plot
---------------------------------------------------------------------
local function getPlot()
	local cf = player:GetAttribute("PlotCFrame")
	local size = player:GetAttribute("PlotSize")
	local groundY = player:GetAttribute("PlotGroundY")
	if typeof(cf) ~= "CFrame" or type(size) ~= "number" or type(groundY) ~= "number" then
		return nil
	end
	return cf, size, groundY
end

-- Titik potong sinar kamera dengan bidang lantai plot (tanpa raycast: tidak terhalang apa pun)
local function aimOnPlot(ray: Ray): (Vector3?, boolean)
	local cf, size, groundY = getPlot()
	if not cf or math.abs(ray.Direction.Y) < 1e-4 then
		return nil, false
	end
	local t = (groundY - ray.Origin.Y) / ray.Direction.Y
	if t <= 0 or t > 3000 then
		return nil, false
	end
	local hit = ray.Origin + ray.Direction * t
	local lp = cf:PointToObjectSpace(hit)
	local limit = size / 2 - 3
	return hit, math.abs(lp.X) <= limit and math.abs(lp.Z) <= limit
end

tryPlaceAt = function(ray: Ray?, uid: string?): boolean
	if not ray or not uid then
		return false
	end
	local hit, inside = aimOnPlot(ray)
	if not hit then
		return false
	end
	if not inside then
		flashHint("Klik di dalam area plot milikmu.")
		return false
	end
	plotAction:FireServer("PlaceAt", uid, hit)
	return true
end

-- Penanda plot (area hijau tipis) + cincin di kursor, hanya saat siap menaruh
local marker: Part? = nil
local ring: Part? = nil
local function ensureMarkers()
	if not marker then
		marker = Instance.new("Part")
		marker.Name = "PlotPlaceMarker"
		marker.Anchored = true
		marker.CanCollide = false
		marker.CanQuery = false
		marker.CanTouch = false
		marker.CastShadow = false
		marker.Material = Enum.Material.Neon
		marker.Color = C.Green
		marker.Transparency = 0.88
	end
	if not ring then
		ring = Instance.new("Part")
		ring.Name = "PlotPlaceRing"
		ring.Anchored = true
		ring.CanCollide = false
		ring.CanQuery = false
		ring.CanTouch = false
		ring.CastShadow = false
		ring.Shape = Enum.PartType.Cylinder
		ring.Size = Vector3.new(0.3, 7, 7)
		ring.Material = Enum.Material.Neon
		ring.Color = C.Green
		ring.Transparency = 0.2
	end
end

local function updatePlacementVisuals()
	if not placementUid then
		return
	end
	ensureMarkers()
	local cf, size, groundY = getPlot()
	if cf and marker then
		marker.Size = Vector3.new(size - 6, 0.3, size - 6)
		marker.CFrame = CFrame.new(cf.Position.X, groundY + 0.2, cf.Position.Z) * cf.Rotation
		marker.Parent = workspace
	end
	local cam = workspace.CurrentCamera
	if ring and cam and UserInputService.MouseEnabled then
		local m = UserInputService:GetMouseLocation()
		local hit, inside = aimOnPlot(cam:ViewportPointToRay(m.X, m.Y))
		if hit and inside then
			ring.CFrame = CFrame.new(hit.X, groundY + 0.25, hit.Z) * CFrame.Angles(0, 0, math.pi / 2)
			ring.Parent = workspace
		else
			ring.Parent = nil
		end
	end
end

local placeBound = false
local function onPlaceAction(_, state: Enum.UserInputState, _input)
	if state ~= Enum.UserInputState.Begin or not placementUid then
		return Enum.ContextActionResult.Pass
	end
	local m = UserInputService:GetMouseLocation()
	local cam = workspace.CurrentCamera
	if cam and tryPlaceAt(cam:ViewportPointToRay(m.X, m.Y), placementUid) then
		return Enum.ContextActionResult.Sink -- klik dipakai untuk menaruh, bukan menyerang
	end
	return Enum.ContextActionResult.Pass -- di luar plot: biarkan klik berjalan normal
end

refreshPlacement = function()
	local uid = nil
	local i = selectedHotbar
	if i and hotbar[i] ~= "" and ownedByUid[hotbar[i]] and not placedSet[hotbar[i]] then
		uid = hotbar[i]
	end
	placementUid = uid
	local active = uid ~= nil

	hint.Visible = active
	if active then
		local info = infoByUid[uid]
		local verb = UserInputService.MouseEnabled and "klik" or "ketuk"
		hint.Text = ("%s  —  %s area plot untuk menaruh   [Q] batal"):format(info and info.DisplayName or "Monster", verb)
		hint.TextColor3 = WHITE
	end

	local wantBind = active and UserInputService.MouseEnabled
	if wantBind and not placeBound then
		ContextActionService:BindActionAtPriority(PLACE_ACTION, onPlaceAction, false, 3000, Enum.UserInputType.MouseButton1)
		placeBound = true
	elseif not wantBind and placeBound then
		ContextActionService:UnbindAction(PLACE_ACTION)
		placeBound = false
	end

	if not active then
		if marker then
			marker.Parent = nil
		end
		if ring then
			ring.Parent = nil
		end
	else
		updatePlacementVisuals()
	end
end

-- Ketukan di dunia (layar sentuh)
UserInputService.TouchTapInWorld:Connect(function(position: Vector2, processedByUI: boolean)
	if processedByUI or not placementUid then
		return
	end
	local cam = workspace.CurrentCamera
	if cam then
		tryPlaceAt(cam:ScreenPointToRay(position.X, position.Y), placementUid)
	end
end)

---------------------------------------------------------------------
-- Panel detail
---------------------------------------------------------------------
local detailUid: string? = nil
local detailModel: Model? = nil
local detailCam: Camera? = nil
local detailParams = nil
local orbit = 0

local function layoutRow(buttons, y: number, h: number)
	local vis = {}
	for _, b in buttons do
		if b.Visible then
			table.insert(vis, b)
		end
	end
	local n = #vis
	if n == 0 then
		return
	end
	local gap = 4
	local w = (262 - gap * (n - 1)) / n
	for i, b in vis do
		b.Position = UDim2.fromOffset(10 + (i - 1) * (w + gap), y)
		b.Size = UDim2.fromOffset(w, h)
	end
end

local function setPreview(uid: string?)
	if detailUid == uid then
		return
	end
	detailUid = uid
	detailModel, detailCam, detailParams = nil, nil, nil
	local old = previewBox:FindFirstChild("Icon")
	if old then
		old:Destroy()
	end
	local info = uid and infoByUid[uid]
	if info then
		local vf, model, cam, params = makeViewport(previewBox, info.Id, info.Mutation)
		if vf then
			detailModel, detailCam, detailParams = model, cam, params
		end
	end
end

local function sellable(uid: string, info): boolean
	return not placedSet[uid] and not armySet[uid] and not lockedSet[uid] and not info.Size and not info.Mutation
end

local function refreshDetail()
	local uid = selectedUid
	local info = uid and ownedByUid[uid] and infoByUid[uid] or nil
	if not info then
		content.Visible = false
		detailEmpty.Visible = true
		setPreview(nil)
		return
	end
	content.Visible = true
	detailEmpty.Visible = false
	setPreview(uid)

	nameLine.Text = info.Name
	nameLine.TextColor3 = rarityColor(info)
	mutLine.Visible = info.Mutation ~= nil
	mutLine.Text = info.MutationText or ""
	mutLine.TextColor3 = info.MutationColor or WHITE
	sizeLine.Visible = info.Size ~= nil
	sizeLine.Text = info.SizeText or ""
	sizeLine.TextColor3 = info.SizeColor or WHITE
	rarityLine.Text = ("%s  •  %s"):format(info.Rarity, info.Role)
	local hasTraits = info.Size ~= nil or info.Mutation ~= nil
	oddsLine.Visible = hasTraits
	if hasTraits then
		oddsLine.Text = ("Peluang trait: %s"):format(TraitUtil.Format(TraitUtil.Chance(info.Size, info.Mutation)))
	end

	atkLine.Text = ("ATK %s     HP %s"):format(num(info.Atk, 0), num(info.Hp, 0))
	incomeLine.Text = ("Gold %s/dtk     Diamond %s/dtk"):format(num(info.Gps, 1), num(info.Dps, 3))
	priceLine.Text = ("Harga jual: %s Gold"):format(PetStats.FormatGold(info.SellPrice))
	local st = statusText(uid)
	statusLine.Text = st ~= "" and st or "Di backpack"

	-- Tombol aksi
	local inHotbar = hotbarIndexOf(uid)
	local placed = placedSet[uid] == true
	local inArmy = armySet[uid] == true
	local locked = lockedSet[uid] == true

	hotbarBtn.Text = inHotbar and "Keluar Hotbar" or "Ke Hotbar"
	hotbarBtn.BackgroundColor3 = placed and C.Gray or C.Orange
	armyBtn.Text = inArmy and "Lepas Pasukan" or "Pasang Pasukan"
	takeBtn.Visible = placed
	takeBtn.Text = "Ambil dari Plot"
	lockBtn.Text = locked and "Buka Kunci" or "Kunci"
	lockBtn.BackgroundColor3 = locked and C.Orange or C.Gray
	local canSell = not placed and not inArmy and not locked
	sellBtn.Text = ("Jual  %s"):format(PetStats.FormatGold(info.SellPrice))
	sellBtn.BackgroundColor3 = canSell and C.Green or C.Gray

	layoutRow({ hotbarBtn, armyBtn, takeBtn }, 330, 32)
	layoutRow({ lockBtn, sellBtn }, 366, 30)
end

selectUid = function(uid: string?)
	local old = selectedUid
	selectedUid = uid
	if old and slots[old] then
		updateSlotStatus(slots[old])
	end
	if uid and slots[uid] then
		updateSlotStatus(slots[uid])
	end
	refreshDetail()
end

hotbarBtn.Activated:Connect(function()
	if selectedUid then
		toggleHotbar(selectedUid)
	end
end)
armyBtn.Activated:Connect(function()
	local uid = selectedUid
	if uid then
		armyAction:FireServer(armySet[uid] and "Unequip" or "Equip", uid)
	end
end)
takeBtn.Activated:Connect(function()
	if selectedUid then
		plotAction:FireServer("Remove", selectedUid)
	end
end)
lockBtn.Activated:Connect(function()
	if selectedUid then
		sellAction:FireServer("Lock", selectedUid)
	end
end)
sellBtn.Activated:Connect(function()
	local uid = selectedUid
	local info = uid and infoByUid[uid]
	if not uid or not info then
		return
	end
	local blocked = placedSet[uid] or armySet[uid] or lockedSet[uid]
	if blocked or (info.RarityIndex < CONFIRM_FROM_RARITY_INDEX and not info.Size and not info.Mutation) then
		sellAction:FireServer("Sell", uid) -- server menolak & memberi alasan jika tidak boleh
	else
		confirm(
			("Jual %s (%s)?\n+%s Gold"):format(info.DisplayName, info.Rarity, PetStats.FormatGold(info.SellPrice)),
			function()
				sellAction:FireServer("Sell", uid)
			end
		)
	end
end)

---------------------------------------------------------------------
-- Render
---------------------------------------------------------------------
local statusFlashId = 0
local function refreshStatus()
	local gps = player:GetAttribute("GoldPerSecond") or 0
	local dpm = player:GetAttribute("DiamondsPerMinute") or 0
	statusLabel.Text = ("Pasukan %d/%d  •  Plot %d/%d  •  +%s Gold/dtk  +%s Diamond/mnt"):format(
		player:GetAttribute("ArmyCount") or 0, player:GetAttribute("ArmyCapacity") or 0,
		#placedList, capacity, num(gps), num(dpm)
	)
end
local function flashStatus(text: string)
	statusFlashId += 1
	local mine = statusFlashId
	statusLabel.Text = text
	task.delay(2.5, function()
		if mine == statusFlashId then
			refreshStatus()
		end
	end)
end

local sellCount, sellTotal = 0, 0
local function refreshActions()
	if nextSlotCost then
		local enough = (player:GetAttribute("Diamonds") or 0) >= nextSlotCost
		slotBtn.Text = ("Slot +1 (%d)"):format(nextSlotCost)
		slotBtn.BackgroundColor3 = enough and C.Cyan or C.Gray
	else
		slotBtn.Text = "Slot Maks"
		slotBtn.BackgroundColor3 = C.Gray
	end

	sellCount, sellTotal = 0, 0
	if filter.Rarity == "All" then
		bulkBtn.Text = "Jual Massal"
		bulkBtn.BackgroundColor3 = C.Gray
	else
		for _, it in lastShown do
			if sellable(it.Uid, it.Info) then
				sellCount += 1
				sellTotal += it.Info.SellPrice
			end
		end
		bulkBtn.Text = ("Jual %s (%d)"):format(filter.Rarity, sellCount)
		bulkBtn.BackgroundColor3 = sellCount > 0 and C.Red or C.Gray
	end
end

render = function()
	-- Daftar & info per monster
	ownedByUid, infoByUid = {}, {}
	local items = {}
	for _, m in owned do
		local info = PetStats.Get(m[2], m[3], m[4])
		if info then
			ownedByUid[m[1]] = m
			infoByUid[m[1]] = info
			table.insert(items, { Uid = m[1], Info = info })
		end
	end
	if selectedUid and not ownedByUid[selectedUid] then
		selectedUid = nil
	end

	lastShown = filter:Apply(items)
	local shownSet = {}
	for order, it in lastShown do
		shownSet[it.Uid] = true
		local slot = slots[it.Uid] or createBagSlot(it.Uid, it.Info)
		slot.Button.LayoutOrder = order
		slot.Button.Visible = true
		updateSlotStatus(slot)
	end
	for uid, slot in slots do
		if not ownedByUid[uid] then
			slot.Button:Destroy()
			slots[uid] = nil
		elseif not shownSet[uid] then
			slot.Button.Visible = false
		end
	end

	emptyGridLabel.Visible = #lastShown == 0
	if #lastShown == 0 then
		if #items == 0 then
			emptyGridLabel.Text = "Backpack kosong.\nKalahkan monster liar untuk merekrutnya!"
		else
			emptyGridLabel.Text = ("Tidak ada monster %s.\nUbah filter rarity untuk melihat yang lain."):format(filter.Rarity)
		end
	end

	window.Title.Text = ("Backpack  %d / %d"):format(#items, MonsterConfig.MaxInventory)
	refreshStatus()
	refreshActions()
	refreshDetail()
	refreshHotbar()
	refreshPlacement()
	scheduleIconUpdate()
end

-- Hotbar & petunjuk tetap diperbarui walau backpack tertutup
local function refreshOutsideWindow()
	ownedByUid, infoByUid = {}, {}
	for _, m in owned do
		local info = PetStats.Get(m[2], m[3], m[4])
		if info then
			ownedByUid[m[1]] = m
			infoByUid[m[1]] = info
		end
	end
	refreshOpenBtn()
	refreshHotbar()
	refreshPlacement()
end

---------------------------------------------------------------------
-- Buka / tutup
---------------------------------------------------------------------
local openTween: Tween? = nil
setOpen = function(open: boolean)
	if open == window.Root.Visible then
		return
	end
	backpackOpen = open
	player:SetAttribute("BackpackOpen", open) -- dipakai ArmyClient untuk menyembunyikan bar perintah di HP
	updateHotbarVisibility()
	if openTween then
		openTween:Cancel()
	end
	if open then
		-- Hanya satu panel besar yang terbuka sekaligus
		local skill = playerGui:FindFirstChild("SkillPanel", true)
		if skill and skill:IsA("GuiObject") then
			skill.Visible = false
		end
		confirmOverlay.Visible = false
		window.Root.GroupTransparency = 1
		window.Root.Visible = true
		openTween = TweenService:Create(window.Root, OPEN_INFO, { GroupTransparency = 0 })
		openTween:Play()
		plotAction:FireServer("Sync")
		armyAction:FireServer("Sync")
		render()
	else
		hideTip()
		openTween = TweenService:Create(window.Root, OPEN_INFO, { GroupTransparency = 1 })
		openTween.Completed:Connect(function(state)
			if state == Enum.PlaybackState.Completed then
				window.Root.Visible = false
			end
		end)
		openTween:Play()
	end
end

openBtn.Activated:Connect(function()
	setOpen(not window.Root.Visible)
end)

-- Jika Skill Tree dibuka, tutup backpack
task.spawn(function()
	local skill
	for _ = 1, 60 do
		skill = playerGui:FindFirstChild("SkillPanel", true)
		if skill then
			break
		end
		task.wait(0.5)
	end
	if skill and skill:IsA("GuiObject") then
		skill:GetPropertyChangedSignal("Visible"):Connect(function()
			if skill.Visible and window.Root.Visible then
				setOpen(false)
			end
		end)
	end
end)

---------------------------------------------------------------------
-- Tombol aksi
---------------------------------------------------------------------
autoBtn.Activated:Connect(function()
	plotAction:FireServer("AutoFill")
end)
clearBtn.Activated:Connect(function()
	plotAction:FireServer("RemoveAll")
end)
unequipBtn.Activated:Connect(function()
	armyAction:FireServer("UnequipAll")
end)
slotBtn.Activated:Connect(function()
	if nextSlotCost then
		plotAction:FireServer("BuySlot")
	end
end)
bulkBtn.Activated:Connect(function()
	if filter.Rarity == "All" then
		flashStatus("Pilih rarity dulu pada filter untuk jual massal.")
		return
	end
	if sellCount == 0 then
		flashStatus(("Tidak ada monster %s yang bisa dijual sekarang."):format(filter.Rarity))
		return
	end
	local rarityName = filter.Rarity
	confirm(
		("Jual %d monster %s sekaligus?\nTotal +%s Gold\n(Yang terkunci, bertrait, di pasukan, atau di plot tidak ikut)"):format(sellCount, rarityName, PetStats.FormatGold(sellTotal)),
		function()
			sellAction:FireServer("SellRarity", rarityName)
		end
	)
end)

---------------------------------------------------------------------
-- Sinkronisasi dari server
---------------------------------------------------------------------
local function applyOwnedChange()
	if window.Root.Visible then
		render()
	else
		refreshOutsideWindow()
	end
end

plotSync.OnClientEvent:Connect(function(payload)
	if type(payload) ~= "table" or type(payload.Owned) ~= "table" then
		return
	end
	gotSync = true
	owned = payload.Owned
	placedList = payload.Placed or {}
	capacity = payload.Capacity or 0
	nextSlotCost = payload.NextSlotCost

	placedSet, armySet, lockedSet = {}, {}, {}
	for _, uid in placedList do
		placedSet[uid] = true
	end
	for _, uid in payload.Army or {} do
		armySet[uid] = true
	end
	for _, uid in payload.Locked or {} do
		lockedSet[uid] = true
	end
	hotbar = table.create(HOTBAR_SIZE, "")
	for i = 1, HOTBAR_SIZE do
		local uid = payload.Hotbar and payload.Hotbar[i]
		if type(uid) == "string" then
			hotbar[i] = uid
		end
	end
	applyOwnedChange()
end)

armySync.OnClientEvent:Connect(function(payload)
	if type(payload) ~= "table" then
		return
	end
	armySet = {}
	for _, uid in payload.Army or {} do
		armySet[uid] = true
	end
	if window.Root.Visible then
		render()
	end
end)

player:GetAttributeChangedSignal("MonsterCount"):Connect(function()
	refreshOpenBtn()
	if window.Root.Visible then
		plotAction:FireServer("Sync")
	end
end)
for _, attr in { "GoldPerSecond", "DiamondsPerMinute", "Diamonds", "ArmyCount", "ArmyCapacity" } do
	player:GetAttributeChangedSignal(attr):Connect(function()
		if window.Root.Visible then
			refreshStatus()
			refreshActions()
		end
	end)
end

-- Ikon 3D baru tiba dari server (ReplicatedStorage.MonsterIcons): bangun ulang yang belum ada
local function hookIcons()
	local folder = ReplicatedStorage:FindFirstChild("MonsterIcons")
	if folder then
		iconsFolder = folder
		folder.ChildAdded:Connect(function()
			task.defer(function()
				updateVisibleIcons()
				for i, rec in hotbarSlots do
					rec.Uid = "" -- paksa hotbar membangun ikon ulang
				end
				refreshHotbar()
			end)
		end)
	end
end
ReplicatedStorage.ChildAdded:Connect(function(c)
	if c.Name == "MonsterIcons" then
		hookIcons()
		task.defer(function()
			updateVisibleIcons()
			for _, rec in hotbarSlots do
				rec.Uid = ""
			end
			refreshHotbar()
		end)
	end
end)
hookIcons()

task.spawn(function()
	for _ = 1, 6 do
		plotAction:FireServer("Sync")
		armyAction:FireServer("Sync")
		task.wait(2)
		if gotSync then
			return
		end
	end
end)

---------------------------------------------------------------------
-- Per frame: putar model di panel detail & cincin penaruh plot (hanya saat dibutuhkan)
---------------------------------------------------------------------
RunService.RenderStepped:Connect(function(dt)
	if detailModel and detailCam and window.Root.Visible then
		orbit += dt * 0.7
		placeCam(detailCam, detailParams, orbit)
	end
	if placementUid then
		updatePlacementVisuals()
	end
end)

---------------------------------------------------------------------
-- Keyboard
---------------------------------------------------------------------
local NUMBER_KEYS = {
	[Enum.KeyCode.One] = 1, [Enum.KeyCode.Two] = 2, [Enum.KeyCode.Three] = 3, [Enum.KeyCode.Four] = 4,
	[Enum.KeyCode.Five] = 5, [Enum.KeyCode.Six] = 6, [Enum.KeyCode.Seven] = 7, [Enum.KeyCode.Eight] = 8,
	[Enum.KeyCode.Nine] = 9,
}

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.B then
		setOpen(not window.Root.Visible)
		return
	end
	if input.KeyCode == Enum.KeyCode.Q then
		if selectedHotbar then
			selectedHotbar = nil
			refreshHotbar()
			refreshPlacement()
		end
		return
	end
	local n = NUMBER_KEYS[input.KeyCode]
	if n and n <= HOTBAR_SIZE then
		if selectedHotbar == n then
			selectedHotbar = nil
		else
			selectedHotbar = n
			local uid = hotbar[n]
			if uid ~= "" and ownedByUid[uid] and window.Root.Visible then
				selectUid(uid)
			end
		end
		refreshHotbar()
		refreshPlacement()
	end
end)

---------------------------------------------------------------------
-- Hook uji khusus Studio (tidak aktif di game live): dipakai untuk mengotomatiskan tes UI lewat atribut
---------------------------------------------------------------------
if RunService:IsStudio() then
	gui:GetAttributeChangedSignal("DebugOpen"):Connect(function()
		setOpen(gui:GetAttribute("DebugOpen") == true)
	end)
	gui:GetAttributeChangedSignal("DebugSelectUid"):Connect(function()
		local uid = gui:GetAttribute("DebugSelectUid")
		selectUid(type(uid) == "string" and uid ~= "" and uid or nil)
	end)
	gui:GetAttributeChangedSignal("DebugSelectHotbar"):Connect(function()
		local n = gui:GetAttribute("DebugSelectHotbar")
		selectedHotbar = (type(n) == "number" and n > 0) and n or nil
		refreshHotbar()
		refreshPlacement()
	end)
	gui:GetAttributeChangedSignal("DebugAim"):Connect(function()
		local p = gui:GetAttribute("DebugAim")
		local cam = workspace.CurrentCamera
		if typeof(p) == "Vector2" and cam then
			gui:SetAttribute("DebugAimResult", tryPlaceAt(cam:ViewportPointToRay(p.X, p.Y), placementUid))
		end
	end)
end
