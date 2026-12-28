---------------------------------------------------------------------
-- BackpackClient (v2)
-- Satu window dengan 3 tab: Monster, Inventory, Plot (mengikuti wireframe).
--  * Tab MONSTER : baris "Monster Equip" (slot pasukan + slot AEON biru), daftar kartu monster (3D),
--                  Filter by + urutan naik/turun, tombol Equip Best / Unequip All / Sell / Lock, kapasitas "n/max +".
--                  Sell & Lock adalah MODE: klik monster untuk memilih (jual) atau mengunci/membuka kunci.
--  * Tab INVENTORY: kerangka daftar item (belum ada sistem item di game; kosong sampai ada).
--  * Tab PLOT    : monster yang sedang di plot + Equip Best for Plot (Auto Plot) / Unequip All for Plot / Slot +1.
--  * Panel DETAIL di kanan: model 3D berputar, trait, peluang, stat, tombol Equip/Unequip + Sell, Hotbar, Kunci.
--  * Hotbar (angka 1..N) + klik area plot untuk menaruh monster tetap ada (HUD bawah layar).
-- Semua aksi hanya permintaan ke server; server yang memvalidasi.
-- Kunci: B = buka/tutup, 1..9 = hotbar, Q = batal pilihan hotbar. Seret kartu ke slot equip/hotbar.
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
local itemAction = remotes:WaitForChild("ItemAction")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local MonsterConfig = require(Shared:WaitForChild("MonsterConfig"))
local MutationConfig = require(Shared:WaitForChild("MutationConfig"))
local TraitUtil = require(Shared:WaitForChild("TraitUtil"))
local PetStats = require(Shared:WaitForChild("PetStats"))
local UIStyle = require(Shared:WaitForChild("UIStyle"))
local ItemConfig = require(Shared:WaitForChild("ItemConfig"))
local Sidebar = require(Shared:WaitForChild("Sidebar"))
local C = UIStyle.Colors

local HOTBAR_SIZE = GameConfig.PlotPets.HotbarSize or 9
local AEON = GameConfig.Army.AeonRarity or "AEON"
local CONFIRM_FROM_RARITY_INDEX = 3 -- Rare ke atas meminta konfirmasi saat dijual satuan
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)
local SLOT_BG = Color3.fromRGB(70, 78, 140)
local LIST_BG = Color3.fromRGB(52, 56, 104)
local PREVIEW_BG = Color3.fromRGB(58, 66, 122)
local TITLE_COLOR = Color3.fromRGB(255, 186, 50)
local FAST = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local OPEN_INFO = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local PLACE_ACTION = "BackpackPlaceMonster"

-- Ukuran desain (px; seluruh panel di-skala otomatis oleh ResponsiveUI)
local CARD_W, CARD_H = 150, 128
local LIST_MONSTER = { Y = 214, H = 260 } -- tab Monster (ada baris equip + filter di atasnya)
local LIST_FULL = { Y = 62, H = 412 }     -- tab Plot / Inventory

---------------------------------------------------------------------
-- State dari server
---------------------------------------------------------------------
local owned = {}         -- { {uid, id, size, mutation}, ... }
local ownedByUid = {}
local infoByUid = {}     -- [uid] = PetStats.Get(...)
local placedList, placedSet, armySet, lockedSet = {}, {}, {}, {}
local armyList = {}      -- urutan pasukan dari server
local hotbar = table.create(HOTBAR_SIZE, "")
local capacity = 0       -- kapasitas plot
local nextSlotCost: number? = nil
local gotSync = false

-- State UI
local tab = "Monster"                -- "Monster" | "Inventory" | "Plot"
local mode: string? = nil            -- nil | "Sell" | "Lock" (hanya di tab Monster)
local sellSet = {}                   -- uid terpilih di mode Sell
local filterState = { Rarity = "All", SortIndex = 1, Descending = true }
local selectedUid: string? = nil
local selectedItem: string? = nil     -- key item terpilih di tab Inventory
local selectedHotbar: number? = nil
local placementUid: string? = nil
local lastShown = {}
local suppressClickUntil = 0
local slots = {}                     -- [uid] = kartu di daftar
local hotbarSlots = {}               -- [i]
local equipSlots = {}                -- slot baris Monster Equip

local setOpen, render, refreshHotbar, refreshPlacement, selectUid, setTab, setMode -- forward

local function num(n: number, d: number?): string
	return PetStats.FormatNumber(n, d or 1)
end
local function rarityColor(info)
	return MonsterConfig.Rarities[info.Rarity].Color
end
local function traitColor(info)
	return info.MutationColor or info.SizeColor or rarityColor(info)
end
local function hotbarIndexOf(uid: string): number?
	return table.find(hotbar, uid)
end
local function fitText(b: GuiObject, maxSize: number)
	(b :: any).TextScaled = true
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
local function maxInventory(): number
	return player:GetAttribute("MaxInventory") or MonsterConfig.MaxInventory
end
local function countText(): string
	local mx = maxInventory()
	return ("%d/%s"):format(#owned, mx >= 100000 and "∞" or tostring(mx))
end

-- Item (tab Inventory): jumlah & buff dibaca dari attribute yang disinkronkan ItemService
local function itemOwned(key: string): number
	return player:GetAttribute("Item_" .. key) or 0
end
local function buffEnds(key: string): number
	local v = player:GetAttribute("Buff_" .. key)
	return type(v) == "number" and v or 0
end
local function fmtTimeLeft(sec: number): string
	sec = math.max(0, math.floor(sec))
	local h = sec // 3600
	local m = (sec % 3600) // 60
	if h > 0 then
		return ("%d:%02d:%02d"):format(h, m, sec % 60)
	end
	return ("%d:%02d"):format(m, sec % 60)
end

---------------------------------------------------------------------
-- Layar
---------------------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "BackpackHUD"
gui.ResetOnSpawn = false
gui.Parent = playerGui

local overlay = Instance.new("ScreenGui")
overlay.Name = "BackpackOverlay"
overlay.ResetOnSpawn = false
overlay.IgnoreGuiInset = true
overlay.DisplayOrder = 60
overlay.Parent = playerGui

-- Tombol pembuka kini baris di Sidebar (ikon tetap terlihat saat dilipat)
local openRow = Sidebar.row({
	Name = "OpenBackpack",
	LayoutOrder = Sidebar.Order.Backpack,
	Button = true,
	Color = C.Blue,
	Icon = { Image = "rbxassetid://89883901514922" },
	Text = "",
	TextSize = 17,
	Tip = "",
})
local openBtn = openRow.Root
local function refreshOpenBtn()
	local txt
	if UserInputService.KeyboardEnabled then
		txt = ("Backpack: %s  [B]"):format(countText())
	else
		txt = ("Backpack %s"):format(countText())
	end
	openRow.Label.Text = txt
	openRow.SetTip(txt)
end
refreshOpenBtn()

---------------------------------------------------------------------
-- Root (jendela + tab + detail jadi satu kesatuan yang di-skala bersama)
---------------------------------------------------------------------
local root = Instance.new("CanvasGroup")
root.Name = "BackpackPanel"
root.AnchorPoint = Vector2.new(0.5, 0.5)
root.Position = UDim2.fromScale(0.5, 0.5)
root.Size = UDim2.fromOffset(1060, 600)
root.BackgroundTransparency = 1
root.Visible = false
root.Parent = gui

local window = UIStyle.panel(root, {
	Name = "Window", Position = UDim2.fromOffset(96, 52), Size = UDim2.fromOffset(690, 548),
})
-- Tata letak v3: satu bingkai utuh (header berstud + tab + isi + detail). "window" hanya wadah isi.
do
	window.BackgroundTransparency = 1
	window.Outline:Destroy()
	window.Pattern:Destroy()
	local back = UIStyle.panel(root, {
		Name = "Backdrop", Position = UDim2.fromOffset(4, 4), Size = UDim2.fromOffset(1052, 592), Radius = 18, ZIndex = 0,
	})
	local header = UIStyle.tile(back, { Name = "Header", Color = C.Blue, Size = UDim2.new(1, 0, 0, 60), Radius = 18 })
	header.BackgroundColor3 = Color3.fromRGB(40, 100, 205)
end
local titleLabel = UIStyle.label(window, {
	Name = "Title", Text = "Backpack", TextSize = 36, Color = TITLE_COLOR,
	Position = UDim2.fromOffset(-96, -44), Size = UDim2.fromOffset(1060, 52), AlignX = Enum.TextXAlignment.Center, ZIndex = 5,
})

local closeBtn = UIStyle.button(root, {
	Name = "Close", Text = "X", Position = UDim2.fromOffset(996, 10), Size = UDim2.fromOffset(48, 48),
	Color = C.Red, TextSize = 32, Radius = 14, ZIndex = 30,
})
closeBtn.Activated:Connect(function()
	setOpen(false)
end)

-- Tab di sisi kiri (menempel ke window)
local TAB_DEFS = {
	{ Id = "Monster", Glyph = "🐾", Label = "Monster", Title = "Backpack" },
	{ Id = "Inventory", Glyph = "🎒", Label = "Item", Title = "Inventory" },
	{ Id = "Plot", Glyph = "🏡", Label = "Plot", Title = "Monster di Plot" },
}
local tabButtons = {}
for i, def in TAB_DEFS do
	local b = UIStyle.button(root, {
		Name = "Tab" .. def.Id, Position = UDim2.fromOffset(16, 76 + (i - 1) * 100), Size = UDim2.fromOffset(92, 90),
		Color = C.Gray, Radius = 16, ZIndex = 8,
	})
	UIStyle.label(b, {
		Text = def.Glyph, TextSize = 30, AlignX = Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(0, 4), Size = UDim2.new(1, 0, 0, 46), ZIndex = 9, NoStroke = true,
	})
	UIStyle.label(b, {
		Text = def.Label, TextSize = 13, AlignX = Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(0, 54), Size = UDim2.new(1, 0, 0, 22), ZIndex = 9,
	})
	b.Activated:Connect(function()
		setTab(def.Id)
	end)
	tabButtons[def.Id] = b
end

---------------------------------------------------------------------
-- Tab MONSTER: baris Monster Equip + filter
---------------------------------------------------------------------
local equipLabel = ink(window, {
	Name = "EquipLabel", Text = "Monster Equip", TextSize = 15,
	Position = UDim2.fromOffset(26, 54), Size = UDim2.fromOffset(300, 20),
})
local equipScroll = Instance.new("ScrollingFrame")
equipScroll.Name = "EquipRow"
equipScroll.Position = UDim2.fromOffset(22, 74)
equipScroll.Size = UDim2.fromOffset(646, 100)
equipScroll.BackgroundTransparency = 1
equipScroll.BorderSizePixel = 0
equipScroll.ScrollBarThickness = 6
equipScroll.ScrollBarImageColor3 = UIStyle.Outline
equipScroll.ScrollingDirection = Enum.ScrollingDirection.X
equipScroll.CanvasSize = UDim2.new()
equipScroll.AutomaticCanvasSize = Enum.AutomaticSize.X
equipScroll.Parent = window
local equipLayout = Instance.new("UIListLayout")
equipLayout.FillDirection = Enum.FillDirection.Horizontal
equipLayout.Padding = UDim.new(0, 10)
equipLayout.SortOrder = Enum.SortOrder.LayoutOrder
equipLayout.Parent = equipScroll
local equipPad = Instance.new("UIPadding")
equipPad.PaddingLeft = UDim.new(0, 4)
equipPad.PaddingTop = UDim.new(0, 4)
equipPad.Parent = equipScroll

local modeHint = ink(window, {
	Name = "ModeHint", Text = "", TextSize = 14,
	Position = UDim2.fromOffset(446, 42), Size = UDim2.fromOffset(226, 30), Wrap = true,
})
local filterBtn = UIStyle.button(window, {
	Name = "FilterBy", Text = "Filter by", Position = UDim2.fromOffset(470, 177), Size = UDim2.fromOffset(150, 30),
	Color = C.Blue, TextSize = 15, ZIndex = 6,
})
local dirBtn = UIStyle.button(window, {
	Name = "SortDir", Text = "▼", Position = UDim2.fromOffset(626, 177), Size = UDim2.fromOffset(46, 30),
	Color = C.Blue, TextSize = 16, ZIndex = 6,
})

---------------------------------------------------------------------
-- Daftar (kartu) -- dipakai tab Monster & Plot; tab Inventory memakai invScroll
---------------------------------------------------------------------
local listPanel = Instance.new("Frame")
listPanel.Name = "List"
listPanel.Position = UDim2.fromOffset(18, LIST_MONSTER.Y)
listPanel.Size = UDim2.fromOffset(654, LIST_MONSTER.H)
listPanel.BackgroundColor3 = LIST_BG
listPanel.BorderSizePixel = 0
listPanel.Parent = window
UIStyle.corner(listPanel, 14)
UIStyle.outline(listPanel, 3)

local function makeScroll(name: string): ScrollingFrame
	local s = Instance.new("ScrollingFrame")
	s.Name = name
	s.Size = UDim2.fromScale(1, 1)
	s.BackgroundTransparency = 1
	s.BorderSizePixel = 0
	s.ScrollBarThickness = 8
	s.ScrollBarImageColor3 = UIStyle.Outline
	s.ScrollingDirection = Enum.ScrollingDirection.Y
	s.CanvasSize = UDim2.new()
	s.AutomaticCanvasSize = Enum.AutomaticSize.Y
	s.Parent = listPanel
	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.fromOffset(CARD_W, CARD_H)
	grid.CellPadding = UDim2.fromOffset(8, 8)
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.FillDirection = Enum.FillDirection.Horizontal
	grid.HorizontalAlignment = Enum.HorizontalAlignment.Left
	grid.Parent = s
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 8)
	pad.PaddingBottom = UDim.new(0, 8)
	pad.PaddingLeft = UDim.new(0, 8)
	pad.PaddingRight = UDim.new(0, 8)
	pad.Parent = s
	return s
end
local scroll = makeScroll("Scroll")      -- kartu monster
local invScroll = makeScroll("InvScroll") -- item (kosong sampai ada sistem item)
invScroll.Visible = false

-- Kotak cari monster (tab Monster). Dibungkus do-end agar tidak menambah local di level atas.
do
	filterState.Search = ""
	local box = Instance.new("TextBox")
	box.Name = "SearchBox"
	box.Position = UDim2.fromOffset(22, 177)
	box.Size = UDim2.fromOffset(300, 30)
	box.BackgroundColor3 = LIST_BG
	box.BorderSizePixel = 0
	box.ClearTextOnFocus = false
	box.Font = Enum.Font.GothamBold
	box.TextSize = 14
	box.TextColor3 = WHITE
	box.PlaceholderText = "Cari nama monster..."
	box.PlaceholderColor3 = Color3.fromRGB(190, 195, 230)
	box.Text = ""
	box.TextXAlignment = Enum.TextXAlignment.Left
	box.TextTruncate = Enum.TextTruncate.AtEnd
	box.ZIndex = 6
	box.Parent = window
	UIStyle.corner(box, 10)
	UIStyle.outline(box, 2)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 10)
	pad.PaddingRight = UDim.new(0, 30)
	pad.Parent = box

	local clear = Instance.new("TextButton")
	clear.Name = "SearchClear"
	clear.AnchorPoint = Vector2.new(1, 0)
	clear.Position = UDim2.new(1, 28, 0, 0)
	clear.Size = UDim2.fromOffset(28, 30)
	clear.BackgroundTransparency = 1
	clear.Font = Enum.Font.GothamBold
	clear.TextSize = 16
	clear.TextColor3 = WHITE
	clear.Text = "X"
	clear.Visible = false
	clear.ZIndex = 7
	clear.Parent = box
	clear.Activated:Connect(function()
		box.Text = ""
	end)

	box:GetPropertyChangedSignal("Text"):Connect(function()
		clear.Visible = box.Text ~= ""
		filterState.Search = string.lower((string.match(box.Text, "^%s*(.-)%s*$")))
		scroll.CanvasPosition = Vector2.zero
		render()
	end)
end

local emptyLabel = UIStyle.label(listPanel, {
	Position = UDim2.fromOffset(30, 70), Size = UDim2.new(1, -60, 0, 120), TextSize = 19,
	AlignX = Enum.TextXAlignment.Center, Wrap = true, Visible = false,
})

---------------------------------------------------------------------
-- Bar tombol bawah
---------------------------------------------------------------------
local function bar(name: string): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.BackgroundTransparency = 1
	f.Position = UDim2.fromOffset(18, 484)
	f.Size = UDim2.fromOffset(654, 52)
	f.Parent = window
	return f
end
local monsterBar, plotBar = bar("MonsterBar"), bar("PlotBar")

local function barButton(parent: Instance, text: string, color: Color3, x: number, w: number): TextButton
	local b = UIStyle.button(parent, {
		Text = text, Position = UDim2.fromOffset(x, 3), Size = UDim2.fromOffset(w, 46), Color = color, TextSize = 17, Radius = 16,
	})
	fitText(b, 17)
	return b
end
local equipBestBtn = barButton(monsterBar, "Equip Best", C.Green, 0, 128)
local unequipAllBtn = barButton(monsterBar, "Unequip All", C.Orange, 136, 128)
local sellBtn = barButton(monsterBar, "Sell", C.Red, 272, 92)
local lockBtn = barButton(monsterBar, "Lock", C.Gray, 372, 92)

-- Pil kapasitas "n/max" + tombol + (membuka Shop)
-- UIStyle.pill mengembalikan tabel { Root, Label }; pakai .Root (Frame) sebagai induk
local capPill = UIStyle.pill(monsterBar, {
	Name = "Capacity", Position = UDim2.fromOffset(476, 3), Size = UDim2.fromOffset(178, 46), Text = "",
}).Root
local capLabel = UIStyle.label(capPill, {
	Text = "0/200", TextSize = 20, AlignX = Enum.TextXAlignment.Center,
	Position = UDim2.fromOffset(8, 0), Size = UDim2.new(1, -62, 1, 0), ZIndex = 3,
})
local capPlus = UIStyle.button(capPill, {
	Name = "Plus", Text = "+", Position = UDim2.new(1, -50, 0.5, -19), Size = UDim2.fromOffset(38, 38),
	Color = C.Green, TextSize = 28, Radius = 12, ZIndex = 4,
})

local autoPlotBtn = barButton(plotBar, "Equip Best for Plot", C.Green, 0, 176)
local clearPlotBtn = barButton(plotBar, "Unequip All for Plot", C.Orange, 184, 176)
local slotBtn = barButton(plotBar, "Slot +1", C.Cyan, 368, 104)
local plotPill = UIStyle.pill(plotBar, {
	Name = "PlotCount", Position = UDim2.fromOffset(480, 3), Size = UDim2.fromOffset(174, 46), Text = "",
}).Root
local plotCountLabel = UIStyle.label(plotPill, {
	Text = "Plot 0/0", TextSize = 18, AlignX = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1), ZIndex = 3,
})

---------------------------------------------------------------------
-- Panel detail (kanan)
---------------------------------------------------------------------
local detail = UIStyle.panel(root, { Name = "Detail", Position = UDim2.fromOffset(782, 72), Size = UDim2.fromOffset(264, 516) })
local detailEmpty = ink(detail, {
	Text = "Detail Monster\n\nPilih monster di daftar\nuntuk melihat detailnya.\n\nSeret ke slot Equip / Hotbar,\natau tekan Equip.",
	TextSize = 18, Position = UDim2.fromOffset(16, 120), Size = UDim2.new(1, -32, 0, 260),
	AlignX = Enum.TextXAlignment.Center, AlignY = Enum.TextYAlignment.Top, Wrap = true,
})
local content = Instance.new("Frame")
content.Name = "Content"
content.BackgroundTransparency = 1
content.Size = UDim2.fromScale(1, 1)
content.Visible = false
content.Parent = detail

local nameLine = UIStyle.label(content, { Position = UDim2.fromOffset(14, 8), Size = UDim2.new(1, -28, 0, 28), TextSize = 22 })
nameLine.TextXAlignment = Enum.TextXAlignment.Left
fitText(nameLine, 22)
local ribbon = Instance.new("Frame")
ribbon.Name = "Ribbon"
ribbon.AnchorPoint = Vector2.new(1, 0)
ribbon.Position = UDim2.new(1, -12, 0, 52)
ribbon.Size = UDim2.fromOffset(78, 22)
ribbon.BackgroundColor3 = C.Gray
ribbon.BorderSizePixel = 0
ribbon.Parent = content
UIStyle.corner(ribbon, 8)
UIStyle.outline(ribbon, 2)
local ribbonLabel = UIStyle.label(ribbon, { TextSize = 13, AlignX = Enum.TextXAlignment.Center })
fitText(ribbonLabel, 13)
local mutLine = UIStyle.label(content, { Position = UDim2.fromOffset(14, 38), Size = UDim2.fromOffset(244, 18), TextSize = 14 })
local sizeLine = UIStyle.label(content, { Position = UDim2.fromOffset(14, 56), Size = UDim2.fromOffset(244, 18), TextSize = 14 })

local previewBox = Instance.new("Frame")
previewBox.Name = "Preview"
previewBox.Position = UDim2.fromOffset(12, 78)
previewBox.Size = UDim2.fromOffset(248, 160)
previewBox.BackgroundColor3 = Color3.fromRGB(48, 55, 120)
previewBox.BorderSizePixel = 0
previewBox.ClipsDescendants = true
previewBox.Parent = content
UIStyle.corner(previewBox, 14)
UIStyle.outline(previewBox, 3)
local previewGradient = Instance.new("UIGradient")
previewGradient.Rotation = 90
previewGradient.Parent = previewBox

local oddsLine = ink(content, { Position = UDim2.fromOffset(14, 242), Size = UDim2.fromOffset(244, 20), TextSize = 14, AlignX = Enum.TextXAlignment.Center })
local function statRow(y: number, label: string)
	ink(content, { Text = label, Position = UDim2.fromOffset(18, y), Size = UDim2.fromOffset(110, 22), TextSize = 15 })
	return ink(content, { Position = UDim2.fromOffset(112, y), Size = UDim2.fromOffset(142, 22), TextSize = 16, AlignX = Enum.TextXAlignment.Right })
end
local atkVal = statRow(268, "ATK")
local hpVal = statRow(290, "HP")
local goldVal = statRow(312, "Gold/dtk")
local diaVal = statRow(334, "Diamond/dtk")
local priceVal = statRow(356, "Harga jual")
local statusLine = ink(content, { Position = UDim2.fromOffset(14, 382), Size = UDim2.fromOffset(244, 20), TextSize = 13, AlignX = Enum.TextXAlignment.Center })

local function detailButton(color: Color3, x: number, y: number, w: number, h: number): TextButton
	local b = UIStyle.button(content, { Color = color, TextSize = 18, Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h), Radius = 14 })
	fitText(b, 18)
	return b
end
local primaryBtn = detailButton(C.Green, 12, 410, 150, 52)
local sellOneBtn = detailButton(C.Red, 170, 410, 82, 52)
sellOneBtn.Text = "Jual"
local hotbarBtn = detailButton(C.Orange, 12, 470, 122, 40)
local lockOneBtn = detailButton(C.Gray, 140, 470, 112, 40)

-- Dialog konfirmasi (menutupi seluruh panel)
local confirmOverlay = Instance.new("Frame")
confirmOverlay.Name = "ConfirmOverlay"
confirmOverlay.Size = UDim2.fromScale(1, 1)
confirmOverlay.BackgroundColor3 = BLACK
confirmOverlay.BackgroundTransparency = 0.45
confirmOverlay.BorderSizePixel = 0
confirmOverlay.Active = true
confirmOverlay.Visible = false
confirmOverlay.ZIndex = 50
confirmOverlay.Parent = root
local confirmBox = UIStyle.panel(confirmOverlay, {
	AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(380, 210), ZIndex = 51,
})
local confirmText = ink(confirmBox, {
	Position = UDim2.fromOffset(16, 14), Size = UDim2.new(1, -32, 0, 120), TextSize = 19,
	AlignX = Enum.TextXAlignment.Center, Wrap = true, ZIndex = 52,
})
local yesBtn = UIStyle.button(confirmBox, {
	Text = "Ya, Jual", Position = UDim2.new(0.5, -160, 1, -62), Size = UDim2.fromOffset(150, 46), Color = C.Green, TextSize = 18, ZIndex = 52,
})
local noBtn = UIStyle.button(confirmBox, {
	Text = "Batal", Position = UDim2.new(0.5, 10, 1, -62), Size = UDim2.fromOffset(150, 46), Color = C.Red, TextSize = 18, ZIndex = 52,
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
-- Popup "Filter by"
---------------------------------------------------------------------
local filterCatcher = Instance.new("TextButton")
filterCatcher.Name = "FilterCatcher"
filterCatcher.Text = ""
filterCatcher.AutoButtonColor = false
filterCatcher.BackgroundTransparency = 1
filterCatcher.Size = UDim2.fromScale(1, 1)
filterCatcher.Visible = false
filterCatcher.ZIndex = 40
filterCatcher.Parent = root
local filterPopup = UIStyle.panel(root, {
	Name = "FilterPopup", Position = UDim2.fromOffset(430, 262), Size = UDim2.fromOffset(340, 300), Visible = false, ZIndex = 41,
})
local function closeFilterPopup()
	filterPopup.Visible = false
	filterCatcher.Visible = false
end
filterCatcher.Activated:Connect(closeFilterPopup)

local sortButtons, rarityButtons = {}, {}
local function refreshFilterVisuals()
	local key = PetStats.SortKeys[filterState.SortIndex]
	filterBtn.Text = ("Filter: %s"):format(key.Label)
	fitText(filterBtn, 15)
	dirBtn.Text = filterState.Descending and "▼" or "▲"
	for i, b in sortButtons do
		b.BackgroundColor3 = (i == filterState.SortIndex) and C.Blue or C.Gray
	end
	for name, b in rarityButtons do
		b.BackgroundColor3 = (name == filterState.Rarity) and C.Green or C.Gray
	end
end
do
	local function section(text: string, y: number)
		ink(filterPopup, { Text = text, TextSize = 15, Position = UDim2.fromOffset(16, y), Size = UDim2.fromOffset(300, 20), ZIndex = 42 })
	end
	section("Urutkan berdasarkan", 10)
	for i, key in PetStats.SortKeys do
		local col, row = (i - 1) % 3, (i - 1) // 3
		local b = UIStyle.button(filterPopup, {
			Text = key.Label, Position = UDim2.fromOffset(14 + col * 108, 34 + row * 36), Size = UDim2.fromOffset(102, 30),
			Color = C.Gray, TextSize = 13, ZIndex = 42,
		})
		fitText(b, 13)
		b.Activated:Connect(function()
			filterState.SortIndex = i
			refreshFilterVisuals()
			closeFilterPopup()
			render()
		end)
		sortButtons[i] = b
	end
	local sortRows = math.ceil(#PetStats.SortKeys / 3)
	local rarityY = 34 + sortRows * 36 + 10
	section("Rarity", rarityY)
	local names = { "All" }
	for _, r in MonsterConfig.RarityOrder do
		table.insert(names, r)
	end
	for i, name in names do
		local col, row = (i - 1) % 3, (i - 1) // 3
		local b = UIStyle.button(filterPopup, {
			Text = name == "All" and "Semua" or name, Position = UDim2.fromOffset(14 + col * 108, rarityY + 24 + row * 36), Size = UDim2.fromOffset(102, 30),
			Color = C.Gray, TextSize = 13, ZIndex = 42,
		})
		fitText(b, 13)
		b.Activated:Connect(function()
			filterState.Rarity = name
			refreshFilterVisuals()
			closeFilterPopup()
			render()
		end)
		rarityButtons[name] = b
	end
	local rarityRows = math.ceil(#names / 3)
	filterPopup.Size = UDim2.fromOffset(340, rarityY + 24 + rarityRows * 36 + 10)
end
filterBtn.Activated:Connect(function()
	local show = not filterPopup.Visible
	filterPopup.Visible = show
	filterCatcher.Visible = show
end)
dirBtn.Activated:Connect(function()
	filterState.Descending = not filterState.Descending
	refreshFilterVisuals()
	render()
end)

local function applyFilter(items)
	local key = PetStats.SortKeys[filterState.SortIndex].Key
	local descending = filterState.Descending
	local out = {}
	for _, it in items do
		local nameMatches = tab ~= "Monster" or filterState.Search == ""
			or string.find(string.lower(it.Info.Name), filterState.Search, 1, true) ~= nil
		if nameMatches and (filterState.Rarity == "All" or it.Info.Rarity == filterState.Rarity) then
			table.insert(out, it)
		end
	end
	local function value(info)
		if key == "Rarity" then
			return info.RarityIndex
		end
		return info[key]
	end
	table.sort(out, function(a, b)
		local av, bv = value(a.Info), value(b.Info)
		if av ~= bv then
			if descending then
				return av > bv
			end
			return av < bv
		end
		if a.Info.RarityIndex ~= b.Info.RarityIndex then
			return a.Info.RarityIndex > b.Info.RarityIndex
		end
		if a.Info.Gps ~= b.Info.Gps then
			return a.Info.Gps > b.Info.Gps
		end
		if a.Info.Name ~= b.Info.Name then
			return a.Info.Name < b.Info.Name
		end
		return a.Uid < b.Uid
	end)
	return out
end

---------------------------------------------------------------------
-- Hotbar (HUD bawah) + petunjuk menaruh ke plot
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
	Name = "PlaceHint", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -150),
	Size = UDim2.fromOffset(520, 26), TextSize = 17, AlignX = Enum.TextXAlignment.Center, Visible = false,
})
local hintFlash = 0

-- Ukuran hotbar: di layar pendek (HP) dibuat lebih kecil & disembunyikan saat Backpack terbuka
-- (panel Backpack di-skala memenuhi layar HP, jadi hotbar akan menutupi tombol bagian bawahnya).
local HB = { Slot = 50, Pitch = 54, Pad = 6, Top = 8, Lift = 6 }
local backpackOpen = false
local function isCompactScreen(): boolean
	local h = gui.AbsoluteSize.Y
	return h > 0 and h < 500
end
local watchedPanels = {} -- panel besar lain (Shop, Skill Tree) yang juga tidak boleh tertimpa hotbar
local function overlaps(a: GuiObject, b: GuiObject): boolean
	local ap, as = a.AbsolutePosition, a.AbsoluteSize
	local bp, bs = b.AbsolutePosition, b.AbsoluteSize
	return ap.X < bp.X + bs.X and ap.X + as.X > bp.X and ap.Y < bp.Y + bs.Y and ap.Y + as.Y > bp.Y
end
local function updateHotbarVisibility()
	-- Sembunyikan hotbar hanya jika ada panel (Backpack / Shop / Skill Tree) yang benar-benar menimpanya
	local hide = backpackOpen and overlaps(hotbarFrame, root)
	local menuOpen = backpackOpen
	for _, p in watchedPanels do
		if p.Visible then
			menuOpen = true
			if overlaps(hotbarFrame, p) then
				hide = true
			end
		end
	end
	hotbarFrame.Visible = not hide
	if player:GetAttribute("MenuOpen") ~= menuOpen then
		player:SetAttribute("MenuOpen", menuOpen) -- dipakai ArmyClient untuk menyembunyikan bar perintah
	end
end
local function applyHotbarLayout()
	if isCompactScreen() then
		HB.Slot, HB.Pitch, HB.Pad, HB.Top, HB.Lift = 38, 41, 4, 5, 3
	else
		HB.Slot, HB.Pitch, HB.Pad, HB.Top, HB.Lift = 50, 54, 6, 8, 6
	end
	hotbarFrame.Size = UDim2.fromOffset((HOTBAR_SIZE - 1) * HB.Pitch + HB.Slot + HB.Pad * 2, HB.Top * 2 + HB.Slot)
	for i, rec in hotbarSlots do
		rec.Button.Size = UDim2.fromOffset(HB.Slot, HB.Slot)
		rec.Button.Position = UDim2.fromOffset(HB.Pad + (i - 1) * HB.Pitch, selectedHotbar == i and HB.Top - HB.Lift or HB.Top)
	end
	updateHotbarVisibility()
end
gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(applyHotbarLayout)
root:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateHotbarVisibility)
root:GetPropertyChangedSignal("AbsolutePosition"):Connect(updateHotbarVisibility)

-- Geser panel sedikit ke kanan bila ada ruang, supaya tab di sisi kiri tidak menutupi kolom HUD kiri
local function recenterPanel()
	local us = root.Parent and root.Parent:FindFirstChildOfClass("UIScale")
	local ps = us and us.Scale or 1
	local spare = gui.AbsoluteSize.X - root.AbsoluteSize.X
	-- di tengah layar; geser ke kanan hanya sebesar yang perlu agar kolom HUD kiri tidak tertutup
	local shift = math.clamp(230 - spare / 2, 0, math.clamp(spare / 2 - 8, 0, 90))
	root.Position = UDim2.new(0.5, shift / ps, 0.5, 0)
end
root:GetPropertyChangedSignal("AbsoluteSize"):Connect(recenterPanel)
gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(recenterPanel)
task.defer(recenterPanel)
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

-- Tampilan mutasi di ikon (sama dengan di dunia): mesh bertekstur dilepas teksturnya agar warna terlihat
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
				if textured then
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
local function placeCam(cam: Camera, p, angle: number?)
	local dist = p.Radius / math.sin(math.rad(cam.FieldOfView) / 2) * 1.05
	local dir = (p.Look * 0.9 + p.Right * 0.55 + Vector3.new(0, 0.55, 0)).Unit
	if angle then
		dir = CFrame.Angles(0, angle, 0):VectorToWorldSpace(dir)
	end
	cam.CFrame = CFrame.lookAt(p.Center + dir * dist, p.Center)
end

-- Potret kartu (kepala-pundak): { titik tengah, tinggi potongan } sebagai pecahan tinggi model (0 = kaki, 1 = puncak)
local PORTRAIT = {
	AbyssHorror = { 0.56, 0.42 }, AvatarOfBabylon = { 0.74, 0.5 }, AvatarOfEmptiness = { 0.74, 0.52 },
	AvatarOfJudgement = { 0.74, 0.5 }, AvatarOfRebellion = { 0.75, 0.52 }, BoneDragon = { 0.73, 0.54 },
	DesertScorpion = { 0.5, 0.75 }, Dryad = { 0.69, 0.42 }, ElderDragon = { 0.68, 0.64 },
	ElderTreant = { 0.66, 0.52 }, EmpyreanSandstorm = { 0.62, 0.62 }, FireImp = { 0.7, 0.58 },
	GlitchCube = { 0.5, 1 }, GoblinArcher = { 0.74, 0.54 }, GoldenSlime = { 0.46, 0.72 },
	LavaCrab = { 0.52, 0.95 }, LostSoul = { 0.72, 0.54 }, MagmaDrake = { 0.66, 0.68 },
	Mummy = { 0.77, 0.48 }, Phoenix = { 0.75, 0.52 }, SandGolem = { 0.76, 0.48 },
	SandMage = { 0.66, 0.46 }, SavageOrc = { 0.71, 0.56 }, ShadowReaper = { 0.75, 0.48 },
	Slime = { 0.47, 0.72 }, Sprite = { 0.63, 0.16 }, SunSphinx = { 0.68, 0.62 },
	Thanatos = { 0.7, 0.46 }, VoidWarGod = { 0.65, 0.62 }, VoidWraith = { 0.79, 0.44 },
	WildBoar = { 0.69, 0.6 }, Wolf = { 0.72, 0.56 },
}
local function placePortraitCam(cam: Camera, model: Model, monsterId: string)
	local cf, size = model:GetBoundingBox()
	local focus = PORTRAIT[monsterId] or { 0.72, 0.55 }
	local target = cf.Position + Vector3.new(0, size.Y * (focus[1] - 0.5), 0)
	local dist = (size.Y * focus[2] / 2) / math.tan(math.rad(cam.FieldOfView) / 2) + size.Z * 0.35
	local dir = (cf.LookVector + cf.RightVector * 0.18 + Vector3.new(0, 0.08, 0)).Unit
	cam.CFrame = CFrame.lookAt(target + dir * dist, target)
end

local function makeViewport(parent: Instance, monsterId: string, mutKey: string?, portrait: boolean?)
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
	if portrait then
		placePortraitCam(cam, model, monsterId)
	else
		placeCam(cam, params)
	end
	vf.Parent = parent
	return vf, model, cam, params
end

---------------------------------------------------------------------
-- Status monster
---------------------------------------------------------------------
local function statusText(uid: string): string
	local parts = {}
	if armySet[uid] then
		table.insert(parts, "Di Pasukan")
	end
	if placedSet[uid] then
		table.insert(parts, "Di Plot")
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

local function sellable(uid: string, info): boolean -- untuk jual massal per-rarity (tidak dipakai lagi di UI ini)
	return not placedSet[uid] and not armySet[uid] and not lockedSet[uid] and not info.Size and not info.Mutation
end

---------------------------------------------------------------------
-- Kartu monster (daftar)
---------------------------------------------------------------------
local function makeChip(parent: Instance, letter: string, color: Color3, order: number): Frame
	local f = Instance.new("Frame")
	f.Name = letter
	f.Size = UDim2.fromOffset(18, 18)
	f.BackgroundColor3 = color
	f.BorderSizePixel = 0
	f.LayoutOrder = order
	f.Visible = false
	f.ZIndex = 6
	UIStyle.corner(f, 5)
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

local function updateCardStatus(slot)
	local uid = slot.Uid
	slot.Chips.E.Visible = armySet[uid] == true
	slot.Chips.P.Visible = placedSet[uid] == true
	slot.Chips.H.Visible = hotbarIndexOf(uid) ~= nil
	slot.LockChip.Visible = lockedSet[uid] == true
	slot.Selected.Visible = (selectedUid == uid) and mode == nil
	slot.SellMark.Visible = sellSet[uid] == true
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

local flashHintLabel -- forward
local function onCardClick(uid: string)
	if mode == "Sell" then
		if lockedSet[uid] then
			flashHintLabel("Monster terkunci tidak bisa dijual. Buka kunci dulu.")
			return
		end
		if sellSet[uid] then
			sellSet[uid] = nil
		else
			sellSet[uid] = true
		end
		render()
	elseif mode == "Lock" then
		sellAction:FireServer("Lock", uid)
	else
		selectUid(uid)
	end
end

local function createCard(uid: string, info)
	local base = traitColor(info)
	local b = Instance.new("TextButton")
	b.Name = uid
	b.AutoButtonColor = false
	b.Text = ""
	b.BackgroundColor3 = WHITE
	b.BorderSizePixel = 0
	UIStyle.corner(b, 12)
	local stroke = UIStyle.outline(b, 3, base:Lerp(WHITE, 0.3))
	local grad = Instance.new("UIGradient")
	grad.Color = ColorSequence.new(base:Lerp(WHITE, 0.12), base:Lerp(BLACK, 0.55))
	grad.Rotation = 90
	grad.Parent = b
	local scale = Instance.new("UIScale")
	scale.Parent = b

	-- Nama + peluang (seperti kartu referensi: nama di atas, "1 in N" di bawahnya)
	local nameL = UIStyle.label(b, {
		Text = info.Name, TextSize = 16, AlignX = Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(4, 3), Size = UDim2.new(1, -8, 0, 20), ZIndex = 5,
	})
	fitText(nameL, 16)
	local hasTraits = info.Size ~= nil or info.Mutation ~= nil
	local oddsText = hasTraits and ("1 in %s"):format(TraitUtil.Format(TraitUtil.Chance(info.Size, info.Mutation)):sub(3)) or info.Rarity
	local oddsL = UIStyle.label(b, {
		Text = oddsText, TextSize = 12, Color = hasTraits and WHITE or rarityColor(info):Lerp(WHITE, 0.4),
		AlignX = Enum.TextXAlignment.Center, Position = UDim2.fromOffset(4, 22), Size = UDim2.new(1, -8, 0, 14), ZIndex = 5,
	})
	fitText(oddsL, 12)

	local fallback = UIStyle.label(b, {
		Text = info.Name:sub(1, 1), TextSize = 36, Color = WHITE, AlignX = Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(0, 36), Size = UDim2.new(1, 0, 1, -62), ZIndex = 1,
	})
	local holder = Instance.new("Frame")
	holder.Name = "IconHolder"
	holder.BackgroundTransparency = 1
	holder.Position = UDim2.fromOffset(0, 36)
	holder.Size = UDim2.new(1, 0, 1, -40)
	holder.ZIndex = 2
	holder.Parent = b

	UIStyle.label(b, {
		Text = ("ATK %s"):format(num(info.Atk, 0)), TextSize = 15, AlignX = Enum.TextXAlignment.Left,
		Position = UDim2.new(0, 7, 1, -24), Size = UDim2.fromOffset(96, 20), ZIndex = 6,
	})

	-- Penanda status kanan-bawah: E = di pasukan, P = di plot, H = di hotbar
	local chipsRow = Instance.new("Frame")
	chipsRow.Name = "Chips"
	chipsRow.AnchorPoint = Vector2.new(1, 1)
	chipsRow.BackgroundTransparency = 1
	chipsRow.Position = UDim2.new(1, -5, 1, -5)
	chipsRow.Size = UDim2.fromOffset(60, 18)
	chipsRow.ZIndex = 6
	chipsRow.Parent = b
	local chipsLayout = Instance.new("UIListLayout")
	chipsLayout.FillDirection = Enum.FillDirection.Horizontal
	chipsLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	chipsLayout.VerticalAlignment = Enum.VerticalAlignment.Bottom
	chipsLayout.Padding = UDim.new(0, 2)
	chipsLayout.SortOrder = Enum.SortOrder.LayoutOrder
	chipsLayout.Parent = chipsRow
	local chips = {
		E = makeChip(chipsRow, "E", C.Blue, 1),
		P = makeChip(chipsRow, "P", C.Green, 2),
		H = makeChip(chipsRow, "H", C.Orange, 3),
	}
	-- Kunci: kiri atas
	local lockChip = makeChip(b, "L", C.Purple, 0)
	lockChip.Position = UDim2.fromOffset(5, 5)
	lockChip.ZIndex = 8

	-- Ukuran (kanan atas) + titik mutasi
	if info.Size then
		UIStyle.label(b, {
			Text = info.SizeText, TextSize = 11, Color = info.SizeColor, AlignX = Enum.TextXAlignment.Right,
			Position = UDim2.new(1, -6, 0, 38), Size = UDim2.fromOffset(60, 14), ZIndex = 6, Stroke = 2,
		}).AnchorPoint = Vector2.new(1, 0)
	end
	local mut = MutationConfig.Get(info.Mutation)
	if mut then
		for i, name in mut.Names do
			local dot = Instance.new("Frame")
			dot.Name = "Mut" .. name
			dot.AnchorPoint = Vector2.new(0, 0)
			dot.Position = UDim2.fromOffset(7 + (i - 1) * 12, 38)
			dot.Size = UDim2.fromOffset(9, 9)
			dot.BackgroundColor3 = MutationConfig.Mutations[name].Color
			dot.BorderSizePixel = 0
			dot.ZIndex = 6
			UIStyle.corner(dot, 5)
			UIStyle.outline(dot, 1.5)
			dot.Parent = b
		end
	end

	local selected = Instance.new("Frame")
	selected.Name = "Selected"
	selected.Size = UDim2.fromScale(1, 1)
	selected.BackgroundTransparency = 1
	selected.Visible = false
	selected.ZIndex = 9
	selected.Parent = b
	UIStyle.corner(selected, 12)
	UIStyle.outline(selected, 4, WHITE)

	local sellMark = Instance.new("Frame")
	sellMark.Name = "SellMark"
	sellMark.Size = UDim2.fromScale(1, 1)
	sellMark.BackgroundColor3 = C.Red
	sellMark.BackgroundTransparency = 0.45
	sellMark.BorderSizePixel = 0
	sellMark.Visible = false
	sellMark.ZIndex = 10
	sellMark.Parent = b
	UIStyle.corner(sellMark, 12)
	UIStyle.label(sellMark, { Text = "✓", TextSize = 46, AlignX = Enum.TextXAlignment.Center, ZIndex = 11 })

	local slot = {
		Uid = uid, Button = b, Holder = holder, Fallback = fallback, Chips = chips, LockChip = lockChip,
		Selected = selected, SellMark = sellMark, Built = false, MonsterId = info.Id, MutKey = info.Mutation,
	}
	b.Activated:Connect(function()
		if os.clock() < suppressClickUntil then
			return
		end
		onCardClick(uid)
	end)
	b.MouseButton2Click:Connect(function()
		if mode == nil then
			toggleHotbar(uid) -- klik kanan = masuk/keluar hotbar
		end
	end)
	b.MouseButton1Down:Connect(function()
		if mode == nil then
			beginPress(uid, nil)
		end
	end)
	b.MouseEnter:Connect(function()
		TweenService:Create(scale, FAST, { Scale = 1.05 }):Play()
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
	local vf = makeViewport(slot.Holder, slot.MonsterId, slot.MutKey, true)
	if vf then
		slot.Built = true
		slot.Fallback.Visible = false
	end
end

local function updateVisibleIcons()
	if not root.Visible or not scroll.Visible then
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
		RunService.Heartbeat:Wait()
		updateVisibleIcons()
	end)
end
scroll:GetPropertyChangedSignal("CanvasPosition"):Connect(updateVisibleIcons)
scroll:GetPropertyChangedSignal("AbsoluteSize"):Connect(scheduleIconUpdate)

---------------------------------------------------------------------
-- Slot "Monster Equip" (pasukan). Slot biru = slot AEON.
---------------------------------------------------------------------
local aeonColor = MonsterConfig.Rarities[AEON] and MonsterConfig.Rarities[AEON].Color or C.Cyan

local function setEquipSlot(slot, uid: string)
	local info = uid ~= "" and infoByUid[uid] or nil
	if slot.Uid ~= uid then
		slot.Uid = uid
		local old = slot.Holder:FindFirstChild("Icon")
		if old then
			old:Destroy()
		end
		if info then
			makeViewport(slot.Holder, info.Id, info.Mutation)
		end
	end
	slot.Plus.Visible = info == nil
	if info then
		slot.Stroke.Color = rarityColor(info):Lerp(WHITE, 0.25)
		slot.Name.Text = info.Name
		slot.Name.Visible = true
	else
		slot.Stroke.Color = slot.Kind == "Aeon" and aeonColor or UIStyle.Outline
		slot.Name.Visible = false
	end
end

local function rebuildEquipSlots()
	for _, s in equipSlots do
		s.Button:Destroy()
	end
	equipSlots = {}
	local aeonCap = player:GetAttribute("AeonCapacity") or 1
	local normalCap = player:GetAttribute("ArmyCapacity") or GameConfig.Army.BaseCapacity or 3
	local function make(kind: string, order: number)
		local b = Instance.new("TextButton")
		b.Name = kind .. order
		b.AutoButtonColor = false
		b.Text = ""
		b.LayoutOrder = order
		b.Size = UDim2.fromOffset(80, 80)
		b.BackgroundColor3 = kind == "Aeon" and aeonColor:Lerp(BLACK, 0.55) or SLOT_BG
		b.BorderSizePixel = 0
		UIStyle.corner(b, 12)
		local stroke = UIStyle.outline(b, 3, kind == "Aeon" and aeonColor or UIStyle.Outline)
		local holder = Instance.new("Frame")
		holder.Name = "IconHolder"
		holder.BackgroundTransparency = 1
		holder.Size = UDim2.new(1, 0, 1, -16)
		holder.ZIndex = 2
		holder.Parent = b
		local plus = UIStyle.label(b, {
			Text = "+", TextSize = 40, Color = kind == "Aeon" and aeonColor or WHITE, AlignX = Enum.TextXAlignment.Center, ZIndex = 1,
		})
		local nameL = UIStyle.label(b, {
			Text = "", TextSize = 12, AlignX = Enum.TextXAlignment.Center,
			Position = UDim2.new(0, 2, 1, -18), Size = UDim2.new(1, -4, 0, 16), ZIndex = 6, Visible = false,
		})
		fitText(nameL, 12)
		if kind == "Aeon" then
			local tag = UIStyle.label(b, {
				Text = "AEON", TextSize = 11, Color = aeonColor, AlignX = Enum.TextXAlignment.Center,
				Position = UDim2.fromOffset(0, 3), Size = UDim2.new(1, 0, 0, 14), ZIndex = 6,
			})
		end
		local rec = { Kind = kind, Button = b, Stroke = stroke, Holder = holder, Plus = plus, Name = nameL, Uid = "" }
		b.Activated:Connect(function()
			if os.clock() < suppressClickUntil then
				return
			end
			if rec.Uid ~= "" then
				if mode == nil then
					selectUid(rec.Uid)
				end
			else
				flashHintLabel(kind == "Aeon" and "Slot AEON: pasang monster rarity AEON lewat tombol Equip." or "Pilih monster lalu tekan Equip untuk memasangnya.")
			end
		end)
		b.MouseEnter:Connect(function()
			local info = infoByUid[rec.Uid]
			if info then
				showTip(info.DisplayName)
			end
		end)
		b.MouseLeave:Connect(hideTip)
		b.Parent = equipScroll
		table.insert(equipSlots, rec)
	end
	for i = 1, aeonCap do
		make("Aeon", i)
	end
	for i = 1, normalCap do
		make("Normal", 100 + i)
	end
end

local function refreshEquipRow()
	local aeonUids, normalUids = {}, {}
	for _, uid in armyList do
		local info = infoByUid[uid]
		if info then
			table.insert(info.Rarity == AEON and aeonUids or normalUids, uid)
		end
	end
	local ai, ni = 0, 0
	for _, slot in equipSlots do
		local uid = ""
		if slot.Kind == "Aeon" then
			ai += 1
			uid = aeonUids[ai] or ""
		else
			ni += 1
			uid = normalUids[ni] or ""
		end
		setEquipSlot(slot, uid)
	end
end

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
	UIStyle.label(b, { Text = tostring(i), TextSize = 12, Position = UDim2.fromOffset(4, 1), Size = UDim2.fromOffset(16, 14), ZIndex = 6, Stroke = 2 })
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
			if uid ~= "" and ownedByUid[uid] and root.Visible then
				selectUid(uid)
			end
		end
		refreshHotbar()
		refreshPlacement()
	end)
	b.MouseButton2Click:Connect(function()
		if hotbar[i] ~= "" then
			plotAction:FireServer("Hotbar", i, "")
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
-- Seret & lepas (mouse): kartu -> hotbar / slot equip, antar slot hotbar, hotbar -> backpack / plot
---------------------------------------------------------------------
local drag = nil
local function pointIn(guiObj: GuiObject, point: Vector2): boolean
	local p, s = guiObj.AbsolutePosition, guiObj.AbsoluteSize
	return point.X >= p.X and point.X <= p.X + s.X and point.Y >= p.Y and point.Y <= p.Y + s.Y
end

beginPress = function(uid: string, fromHotbar: number?)
	if not UserInputService.MouseEnabled then
		return
	end
	drag = { Uid = uid, From = fromHotbar, Start = UserInputService:GetMouseLocation(), Active = false }
end

local tryPlaceAt -- forward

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
	ghost.Size = UDim2.fromOffset(60, 60)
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
	local point = mouse - GuiService:GetGuiInset()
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
	elseif not d.From and root.Visible and tab == "Monster" and pointIn(equipScroll, point) then
		armyAction:FireServer("Equip", d.Uid) -- kartu dilepas di baris Monster Equip = pasang ke pasukan
	elseif d.From then
		if root.Visible and pointIn(root, point) then
			plotAction:FireServer("Hotbar", d.From, "")
		else
			local cam = workspace.CurrentCamera
			if cam then
				tryPlaceAt(cam:ViewportPointToRay(mouse.X, mouse.Y), d.Uid)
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
	return hit, lp.X ^ 2 + lp.Z ^ 2 <= limit ^ 2 -- plot berbentuk lingkaran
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
		return Enum.ContextActionResult.Sink
	end
	return Enum.ContextActionResult.Pass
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
		local base = traitColor(info)
		previewGradient.Color = ColorSequence.new(base:Lerp(WHITE, 0.1), base:Lerp(BLACK, 0.6))
		local vf, model, cam, params = makeViewport(previewBox, info.Id, info.Mutation)
		if vf then
			detailModel, detailCam, detailParams = model, cam, params
		end
	end
end

local function setPrimary(text: string, color: Color3)
	primaryBtn.Text = text
	primaryBtn.BackgroundColor3 = color
end

local refreshItemDetail -- didefinisikan di bagian item (tab Inventory)
local function refreshDetail()
	if tab == "Inventory" then
		content.Visible = false
		setPreview(nil)
		refreshItemDetail()
		return
	end
	-- sembunyikan panel detail item (dan popup teleport) di tab selain Item
	local itemPanel = detail:FindFirstChild("ItemContent")
	if itemPanel then
		itemPanel.Visible = false
	end
	detailEmpty.Text = "Detail Monster\n\nPilih monster di daftar\nuntuk melihat detailnya.\n\nSeret ke slot Equip / Hotbar,\natau tekan Equip."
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
	nameLine.TextColor3 = rarityColor(info):Lerp(WHITE, 0.2)
	ribbon.BackgroundColor3 = rarityColor(info)
	ribbonLabel.Text = info.Rarity
	mutLine.Visible = info.Mutation ~= nil
	mutLine.Text = info.MutationText or ""
	mutLine.TextColor3 = info.MutationColor or WHITE
	sizeLine.Visible = info.Size ~= nil
	sizeLine.Text = info.SizeText or ""
	sizeLine.TextColor3 = info.SizeColor or WHITE
	local hasTraits = info.Size ~= nil or info.Mutation ~= nil
	oddsLine.Text = hasTraits and ("Peluang trait: 1 in %s"):format(TraitUtil.Format(TraitUtil.Chance(info.Size, info.Mutation)):sub(3)) or ("%s  •  %s"):format(info.Rarity, info.Role)
	atkVal.Text = num(info.Atk, 0)
	hpVal.Text = num(info.Hp, 0)
	goldVal.Text = num(info.Gps, 1)
	diaVal.Text = num(info.Dps, 3)
	priceVal.Text = PetStats.FormatGold(info.SellPrice)
	local st = statusText(uid)
	statusLine.Text = st ~= "" and st or "Di backpack"

	local inArmy, placed, locked = armySet[uid] == true, placedSet[uid] == true, lockedSet[uid] == true
	if tab == "Plot" then
		setPrimary("Unequip", C.Orange) -- keluarkan dari plot
	elseif inArmy then
		setPrimary("Unequip", C.Orange)
	else
		setPrimary("Equip", C.Green)
	end
	hotbarBtn.Text = hotbarIndexOf(uid) and "Keluar Hotbar" or "Ke Hotbar"
	hotbarBtn.BackgroundColor3 = placed and C.Gray or C.Orange
	lockOneBtn.Text = locked and "Buka Kunci" or "Kunci"
	lockOneBtn.BackgroundColor3 = locked and C.Yellow or C.Gray
	sellOneBtn.BackgroundColor3 = locked and C.Gray or C.Red
end

selectUid = function(uid: string?)
	local old = selectedUid
	selectedUid = uid
	if old and slots[old] then
		updateCardStatus(slots[old])
	end
	if uid and slots[uid] then
		updateCardStatus(slots[uid])
	end
	refreshDetail()
end

---------------------------------------------------------------------
-- Tab INVENTORY: kartu item, detail item, teleport picker, pil buff
-- Seluruh blok dibungkus fungsi buildItemTab supaya variabel lokalnya
-- tidak menambah register script utama (batas Luau 200 lokal per fungsi;
-- script pernah gagal jalan total karena melebihi batas ini).
---------------------------------------------------------------------
local refreshItemCards -- dipakai setTab di bawah

local function buildItemTab()
local itemSlots = {}      -- [key] = { Button, Count, Time, Selected }
local itemCount = 0
local selectItem -- forward
local openTeleportPicker, closeTeleportPicker -- forward (popup teleport)

-- Panel detail item (di panel Detail, kanan)
local itemContent = Instance.new("Frame")
itemContent.Name = "ItemContent"
itemContent.BackgroundTransparency = 1
itemContent.Size = UDim2.fromScale(1, 1)
itemContent.Visible = false
itemContent.Parent = detail

local itemIcon = ink(itemContent, {
	Text = "❓", TextSize = 62, AlignX = Enum.TextXAlignment.Center,
	Position = UDim2.fromOffset(0, 16), Size = UDim2.new(1, 0, 0, 72), NoStroke = true,
})
local itemName = ink(itemContent, {
	Text = "", TextSize = 21, AlignX = Enum.TextXAlignment.Center,
	Position = UDim2.fromOffset(10, 92), Size = UDim2.new(1, -20, 0, 26),
})
fitText(itemName, 21)
local itemKindFrame = Instance.new("Frame")
itemKindFrame.Name = "Kind"
itemKindFrame.AnchorPoint = Vector2.new(0.5, 0)
itemKindFrame.Position = UDim2.new(0.5, 0, 0, 122)
itemKindFrame.Size = UDim2.fromOffset(130, 24)
itemKindFrame.BackgroundColor3 = C.Gray
itemKindFrame.BorderSizePixel = 0
itemKindFrame.Parent = itemContent
UIStyle.corner(itemKindFrame, 8)
UIStyle.outline(itemKindFrame, 2)
local itemKindLabel = UIStyle.label(itemKindFrame, {
	Text = "", TextSize = 13, AlignX = Enum.TextXAlignment.Center,
})
local itemCountLine = ink(itemContent, {
	Text = "", TextSize = 15, AlignX = Enum.TextXAlignment.Center,
	Position = UDim2.fromOffset(10, 152), Size = UDim2.new(1, -20, 0, 20),
})
local itemDesc = ink(itemContent, {
	Text = "", TextSize = 14, AlignX = Enum.TextXAlignment.Center, Wrap = true,
	Position = UDim2.fromOffset(14, 178), Size = UDim2.new(1, -28, 0, 118),
})
local itemTime = ink(itemContent, {
	Text = "", TextSize = 16, AlignX = Enum.TextXAlignment.Center,
	Position = UDim2.fromOffset(10, 300), Size = UDim2.new(1, -20, 0, 22), Color = Color3.fromRGB(20, 130, 40),
})
local useBtn = UIStyle.button(itemContent, {
	Name = "Use", Text = "Pakai", Position = UDim2.new(0.5, -80, 1, -64), Size = UDim2.fromOffset(160, 50),
	Color = C.Green, TextSize = 18, Radius = 14,
})
fitText(useBtn, 18)

-- Kartu item (grid di invScroll)
local function createItemCard(key: string, def, order: number)
	local b = Instance.new("TextButton")
	b.Name = key
	b.AutoButtonColor = false
	b.Text = ""
	b.BackgroundColor3 = Color3.fromRGB(58, 66, 136)
	b.BorderSizePixel = 0
	b.LayoutOrder = order
	UIStyle.corner(b, 12)
	UIStyle.outline(b, 3, C.Gray)
	local grad = Instance.new("UIGradient")
	grad.Color = ColorSequence.new(WHITE, Color3.fromRGB(190, 195, 220))
	grad.Rotation = 90
	grad.Parent = b
	local scale = Instance.new("UIScale")
	scale.Parent = b

	if def.Image then
		local img = Instance.new("ImageLabel")
		img.BackgroundTransparency = 1
		img.Image = def.Image
		img.ScaleType = Enum.ScaleType.Fit
		img.AnchorPoint = Vector2.new(0.5, 0)
		img.Position = UDim2.new(0.5, 0, 0, 2)
		img.Size = UDim2.new(1, -8, 1, -26)
		img.ZIndex = 5
		img.Parent = b
	end
	UIStyle.label(b, {
		Text = not def.Image and (def.Icon or "❓") or "", TextSize = 54, AlignX = Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(0, 4), Size = UDim2.new(1, 0, 1, -30), ZIndex = 5, NoStroke = true, Color = C.Ink,
	})
	local nameL = UIStyle.label(b, {
		Text = def.Label, TextSize = 14, Color = C.Ink, AlignX = Enum.TextXAlignment.Center,
		Position = UDim2.new(0, 4, 1, -22), Size = UDim2.new(1, -8, 0, 18), ZIndex = 6, NoStroke = true,
	})
	fitText(nameL, 14)
	local countL = UIStyle.label(b, {
		Text = "", TextSize = 14, AlignX = Enum.TextXAlignment.Right,
		Position = UDim2.new(1, -32, 0, 4), Size = UDim2.fromOffset(28, 16), ZIndex = 6,
	})
	local timeL = UIStyle.label(b, {
		Text = "", TextSize = 14, Color = Color3.fromRGB(20, 130, 40), AlignX = Enum.TextXAlignment.Left,
		Position = UDim2.fromOffset(6, 4), Size = UDim2.fromOffset(60, 16), ZIndex = 6,
	})
	local selected = Instance.new("Frame")
	selected.Name = "Selected"
	selected.Size = UDim2.fromScale(1, 1)
	selected.BackgroundTransparency = 1
	selected.Visible = false
	selected.ZIndex = 9
	selected.Parent = b
	UIStyle.corner(selected, 12)
	UIStyle.outline(selected, 4, WHITE)

	local slot = { Key = key, Button = b, Count = countL, Time = timeL, Selected = selected }
	b.MouseEnter:Connect(function()
		TweenService:Create(scale, FAST, { Scale = 1.05 }):Play()
		showTip(def.Label)
	end)
	b.MouseLeave:Connect(function()
		TweenService:Create(scale, FAST, { Scale = 1 }):Play()
		hideTip()
	end)
	b.Activated:Connect(function()
		selectItem(key)
	end)
	b.Parent = invScroll
	itemSlots[key] = slot
	return slot
end

refreshItemCards = function()
	itemCount = 0
	for order, key in ItemConfig.Order do
		local def = ItemConfig.MutationItems[key] or ItemConfig.Items[key]
		if def then
			local n = itemOwned(key)
			local slot = itemSlots[key]
			if n > 0 then
				itemCount += 1
				if not slot then
					slot = createItemCard(key, def, order)
				end
				slot.Button.Visible = true
				slot.Count.Text = n > 1 and ("x%d"):format(n) or ""
				slot.Selected.Visible = selectedItem == key
			elseif slot then
				slot.Button.Visible = false
				slot.Selected.Visible = false
			end
		end
	end
	if tab == "Inventory" then
		emptyLabel.Visible = itemCount == 0
	end
	if selectedItem and itemOwned(selectedItem) <= 0 then
		selectedItem = nil
	end
end

selectItem = function(key: string?)
	if selectedItem == key then
		return
	end
	selectedItem = key
	refreshItemCards()
	refreshItemDetail()
end

refreshItemDetail = function()
	local key = selectedItem
	local def = key and (ItemConfig.MutationItems[key] or ItemConfig.Items[key]) or nil
	if not def then
		itemContent.Visible = false
		detailEmpty.Visible = true
		detailEmpty.Text = "Detail Item\n\nPilih item di daftar\nuntuk melihat detailnya."
		return
	end
	detailEmpty.Visible = false
	itemContent.Visible = true
	itemIcon.Text = not def.Image and (def.Icon or "❓") or ""
	local img = itemIcon:FindFirstChild("ItemImage")
	if not img then
		img = Instance.new("ImageLabel")
		img.Name = "ItemImage"
		img.BackgroundTransparency = 1
		img.ScaleType = Enum.ScaleType.Fit
		img.Position = UDim2.fromOffset(0, -12)
		img.Size = UDim2.new(1, 0, 1, 14)
		img.ZIndex = itemIcon.ZIndex + 1
		img.Parent = itemIcon
	end
	img.Image = def.Image or ""
	itemName.Text = def.Label
	local isMutation = ItemConfig.MutationItems[key] ~= nil
	itemKindLabel.Text = isMutation and "PASIF" or (def.Kind == "Buff" and "BUFF" or def.Kind == "Teleport" and "TELEPORT" or "EVENT")
	itemKindFrame.BackgroundColor3 = isMutation and C.Purple
		or (def.Kind == "Buff" and C.Green or def.Kind == "Teleport" and C.Cyan or C.Orange)
	itemCountLine.Text = ("Dimiliki: %d"):format(itemOwned(key))
	local info = def.Detail or def.Desc
	if isMutation then
		info ..= "\n\nAktif otomatis selama dimiliki."
	elseif def.Kind == "Buff" then
		info ..= ("\n\nDurasi: %d menit. Pakai lagi untuk menambah waktu."):format(def.Duration // 60)
	elseif def.Kind == "Teleport" then
		info ..= "\n\nTidak habis dipakai."
	else
		info ..= "\n\nHabis setelah dipakai."
	end
	itemDesc.Text = info
	local ends = buffEnds(key)
	itemTime.Visible = ends > os.time()
	if itemTime.Visible then
		itemTime.Text = "Aktif: " .. fmtTimeLeft(ends - os.time())
	end
	if isMutation then
		useBtn.Visible = false
	elseif def.Kind == "Teleport" then
		useBtn.Visible = true
		useBtn.Text = "Pilih Tujuan"
		useBtn.BackgroundColor3 = C.Cyan
	elseif def.Kind == "Event" then
		useBtn.Visible = true
		useBtn.Text = "Pakai"
		useBtn.BackgroundColor3 = C.Orange
	else
		useBtn.Visible = true
		useBtn.Text = "Pakai"
		useBtn.BackgroundColor3 = C.Green
	end
end

useBtn.Activated:Connect(function()
	local key = selectedItem
	if not key then
		return
	end
	local def = ItemConfig.Items[key]
	if not def or itemOwned(key) <= 0 then
		return
	end
	if def.Kind == "Teleport" then
		openTeleportPicker()
	elseif def.Kind == "Event" then
		confirm(("Pakai %s?\n%s"):format(def.Label, def.Desc), function()
			itemAction:FireServer("Use", key)
		end)
	else
		itemAction:FireServer("Use", key)
	end
end)

-- Popup pilih tujuan teleport (Emptiness Nail)
local tpCatcher = Instance.new("TextButton")
tpCatcher.Name = "TeleportCatcher"
tpCatcher.Text = ""
tpCatcher.AutoButtonColor = false
tpCatcher.BackgroundTransparency = 1
tpCatcher.Size = UDim2.fromScale(1, 1)
tpCatcher.Visible = false
tpCatcher.ZIndex = 40
tpCatcher.Parent = root

local biomeNames = {}
for name in MonsterConfig.Biomes do
	table.insert(biomeNames, name)
end
table.sort(biomeNames)
local tpRows = math.ceil(#biomeNames / 2)
local tpPopup = UIStyle.panel(root, {
	Name = "TeleportPopup",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(340, 96 + tpRows * 54),
	Visible = false,
	ZIndex = 41,
})
ink(tpPopup, {
	Text = "Emptiness Nail — Pilih Tujuan", TextSize = 18, AlignX = Enum.TextXAlignment.Center,
	Position = UDim2.fromOffset(10, 12), Size = UDim2.new(1, -20, 0, 24), ZIndex = 42,
})
for i, name in biomeNames do
	local col, row = (i - 1) % 2, (i - 1) // 2
	local btn = UIStyle.button(tpPopup, {
		Text = name, Position = UDim2.fromOffset(16 + col * 160, 46 + row * 54), Size = UDim2.fromOffset(148, 44),
		Color = C.Blue, TextSize = 16, ZIndex = 42,
	})
	fitText(btn, 16)
	btn.Activated:Connect(function()
		closeTeleportPicker()
		itemAction:FireServer("Teleport", "EmptinessNail", name)
	end)
end
closeTeleportPicker = function()
	tpPopup.Visible = false
	tpCatcher.Visible = false
end
openTeleportPicker = function()
	tpPopup.Visible = true
	tpCatcher.Visible = true
end
tpCatcher.Activated:Connect(closeTeleportPicker)

-- Pil buff aktif (HUD kanan atas) + timer event mutasi
local buffPills = Instance.new("Frame")
buffPills.Name = "BuffPills"
buffPills.AnchorPoint = Vector2.new(1, 0)
buffPills.Position = UDim2.new(1, -10, 0, 10)
buffPills.Size = UDim2.fromOffset(230, 400)
buffPills.BackgroundTransparency = 1
buffPills.Parent = gui
local pillsLayout = Instance.new("UIListLayout")
pillsLayout.Padding = UDim.new(0, 6)
pillsLayout.SortOrder = Enum.SortOrder.LayoutOrder
pillsLayout.Parent = buffPills

local eventPill = UIStyle.pill(buffPills, {
	Name = "EventPill", Size = UDim2.fromOffset(230, 36), Text = "", Color = C.Purple,
})
eventPill.Root.LayoutOrder = 0
eventPill.Root.Visible = false
local buffPillRecs = {}
local pillOrder = 1
for key, def in ItemConfig.Items do
	if def.Kind == "Buff" then
		local rec = UIStyle.pill(buffPills, {
			Name = "Buff_" .. key, Size = UDim2.fromOffset(230, 36), Text = "", Color = C.Dark,
		})
		rec.Root.LayoutOrder = pillOrder
		pillOrder += 1
		rec.Root.Visible = false
		buffPillRecs[key] = rec
	end
end

local function updateItemTimers()
	local now = os.time()
	for key, rec in buffPillRecs do
		local def = ItemConfig.Items[key]
		local ends = buffEnds(key)
		if ends > now then
			rec.Root.Visible = true
			rec.Label.Text = ("%s %s  %s"):format(def.Icon or "✨", def.Label, fmtTimeLeft(ends - now))
		else
			rec.Root.Visible = false
		end
	end
	local evEnds = workspace:GetAttribute("MutationEvent_Ends")
	if type(evEnds) == "number" then
		local left = evEnds - workspace:GetServerTimeNow()
		if left > 0 then
			eventPill.Root.Visible = true
			eventPill.Label.Text = ("🌈 EVENT MUTASI  %s"):format(fmtTimeLeft(left))
		else
			eventPill.Root.Visible = false
		end
	end
	-- countdown di kartu item & panel detail (hanya saat tab Inventory terlihat)
	if root.Visible and tab == "Inventory" then
		for key, slot in itemSlots do
			local def = ItemConfig.Items[key]
			if def and def.Kind == "Buff" then
				local ends = buffEnds(key)
				slot.Time.Visible = ends > now
				if ends > now then
					slot.Time.Text = fmtTimeLeft(ends - now)
				end
			end
		end
		local key = selectedItem
		local def = key and ItemConfig.Items[key] or nil
		if def and def.Kind == "Buff" then
			local ends = buffEnds(key)
			itemTime.Visible = ends > now
			if ends > now then
				itemTime.Text = "Aktif: " .. fmtTimeLeft(ends - now)
				end
		end
	end
end
task.spawn(function()
	while true do
		task.wait(1)
		updateItemTimers()
	end
end)

-- Item bertambah/berkurang -> perbarui daftar
for _, key in ItemConfig.Order do
	player:GetAttributeChangedSignal("Item_" .. key):Connect(function()
		if root.Visible and tab == "Inventory" then
			refreshItemCards()
			refreshItemDetail()
		end
	end)
end
end -- buildItemTab

buildItemTab()

primaryBtn.Activated:Connect(function()
	local uid = selectedUid
	if not uid then
		return
	end
	if tab == "Plot" then
		plotAction:FireServer("Remove", uid)
	else
		armyAction:FireServer(armySet[uid] and "Unequip" or "Equip", uid)
	end
end)
hotbarBtn.Activated:Connect(function()
	if selectedUid then
		toggleHotbar(selectedUid)
	end
end)
lockOneBtn.Activated:Connect(function()
	if selectedUid then
		sellAction:FireServer("Lock", selectedUid)
	end
end)
sellOneBtn.Activated:Connect(function()
	local uid = selectedUid
	local info = uid and infoByUid[uid]
	if not uid or not info then
		return
	end
	if lockedSet[uid] then
		sellAction:FireServer("Sell", uid) -- server menolak & memberi alasan
		return
	end
	local equipped = placedSet[uid] or armySet[uid]
	if info.RarityIndex < CONFIRM_FROM_RARITY_INDEX and not info.Size and not info.Mutation and not equipped then
		sellAction:FireServer("Sell", uid)
	else
		local note = equipped and "\n(sedang dipakai, akan dilepas dulu)" or ""
		confirm(("Jual %s (%s)?\n+%s Gold%s"):format(info.DisplayName, info.Rarity, PetStats.FormatGold(info.SellPrice), note), function()
			sellAction:FireServer("Sell", uid)
		end)
	end
end)

---------------------------------------------------------------------
-- Mode Sell / Lock, tombol bar
---------------------------------------------------------------------
local hintId = 0
flashHintLabel = function(text: string)
	hintId += 1
	local mine = hintId
	modeHint.Text = text
	task.delay(2.6, function()
		if mine == hintId then
			modeHint.Text = ""
			render()
		end
	end)
end

local function sellSelectionCount(): (number, number)
	local n, total = 0, 0
	for uid in sellSet do
		local info = infoByUid[uid]
		if info and not lockedSet[uid] then
			n += 1
			total += info.SellPrice
		end
	end
	return n, total
end

setMode = function(m: string?)
	if mode == m then
		m = nil
	end
	mode = m
	sellSet = {}
	render()
end

local function refreshBarVisuals()
	local n, total = sellSelectionCount()
	if mode == "Sell" then
		sellBtn.Text = n > 0 and ("Jual %d"):format(n) or "Batal"
		sellBtn.BackgroundColor3 = C.Red
		lockBtn.BackgroundColor3 = C.Gray
		modeHint.Text = n > 0 and ("Mode Jual: %d dipilih  •  +%s Gold  •  tekan Jual untuk konfirmasi"):format(n, PetStats.FormatGold(total)) or "Mode Jual: klik monster yang mau dijual (terkunci dilewati)"
	elseif mode == "Lock" then
		sellBtn.Text = "Sell"
		sellBtn.BackgroundColor3 = C.Gray
		lockBtn.BackgroundColor3 = C.Yellow
		lockBtn.Text = "Selesai"
		modeHint.Text = "Mode Kunci: klik monster untuk mengunci / membuka kunci"
	else
		sellBtn.Text = "Sell"
		sellBtn.BackgroundColor3 = C.Red
		lockBtn.Text = "Lock"
		lockBtn.BackgroundColor3 = C.Gray
		if modeHint.Text:find("Mode", 1, true) then
			modeHint.Text = ""
		end
	end
	if mode ~= "Lock" and mode ~= "Sell" then
		lockBtn.Text = "Lock"
	end
end

sellBtn.Activated:Connect(function()
	if mode ~= "Sell" then
		setMode("Sell")
		return
	end
	local n = sellSelectionCount()
	if n == 0 then
		setMode(nil)
		return
	end
	local uids, total, equipped, traited = {}, 0, 0, 0
	for uid in sellSet do
		local info = infoByUid[uid]
		if info and not lockedSet[uid] then
			table.insert(uids, uid)
			total += info.SellPrice
			if placedSet[uid] or armySet[uid] then
				equipped += 1
			end
			if info.Size or info.Mutation then
				traited += 1
			end
		end
	end
	local msg = ("Jual %d monster?\n+%s Gold"):format(#uids, PetStats.FormatGold(total))
	if traited > 0 then
		msg ..= ("\n(%d bertrait ukuran/mutasi)"):format(traited)
	end
	if equipped > 0 then
		msg ..= ("\n(%d sedang dipakai, akan dilepas dulu)"):format(equipped)
	end
	confirm(msg, function()
		sellAction:FireServer("SellMany", uids)
		setMode(nil)
	end)
end)
lockBtn.Activated:Connect(function()
	setMode("Lock")
end)
equipBestBtn.Activated:Connect(function()
	armyAction:FireServer("EquipBest")
end)
unequipAllBtn.Activated:Connect(function()
	armyAction:FireServer("UnequipAll")
end)
autoPlotBtn.Activated:Connect(function()
	plotAction:FireServer("AutoFill")
end)
clearPlotBtn.Activated:Connect(function()
	plotAction:FireServer("RemoveAll")
end)
slotBtn.Activated:Connect(function()
	if nextSlotCost then
		plotAction:FireServer("BuySlot")
	end
end)
capPlus.Activated:Connect(function()
	setOpen(false)
	local shop = playerGui:FindFirstChild("ShopHUD")
	if shop then
		shop:SetAttribute("RequestOpen", true) -- ShopClient membuka panel Shop
	end
end)

---------------------------------------------------------------------
-- Render
---------------------------------------------------------------------
local function applyTabLayout()
	local isMonster, isPlot, isInv = tab == "Monster", tab == "Plot", tab == "Inventory"
	equipLabel.Visible = isMonster
	equipScroll.Visible = isMonster
	filterBtn.Visible = isMonster
	dirBtn.Visible = isMonster
	modeHint.Visible = isMonster
	window.SearchBox.Visible = isMonster
	monsterBar.Visible = isMonster
	plotBar.Visible = isPlot
	scroll.Visible = not isInv
	invScroll.Visible = isInv
	local area = isMonster and LIST_MONSTER or LIST_FULL
	listPanel.Position = UDim2.fromOffset(18, area.Y)
	listPanel.Size = UDim2.fromOffset(654, tab == "Inventory" and 548 - area.Y - 18 or area.H)
	for _, def in TAB_DEFS do
		local b = tabButtons[def.Id]
		local active = def.Id == tab
		b.BackgroundColor3 = active and C.Blue or C.Gray
		TweenService:Create(b, FAST, { Position = UDim2.fromOffset(active and 0 or 8, b.Position.Y.Offset) }):Play()
		if active then
			titleLabel.Text = def.Title
		end
	end
end

render = function()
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
	for uid in sellSet do
		if not ownedByUid[uid] then
			sellSet[uid] = nil
		end
	end

	applyTabLayout()
	if tab == "Inventory" then
		refreshItemCards() -- daftar item dibaca dari attribute "Item_<key>" pemain
	end

	-- Daftar yang ditampilkan menurut tab
	local source = items
	if tab == "Plot" then
		source = {}
		for _, it in items do
			if placedSet[it.Uid] then
				table.insert(source, it)
			end
		end
	end
	if tab == "Plot" and selectedUid and not placedSet[selectedUid] then
		selectedUid = nil
	end
	if tab == "Plot" then
		local saved = filterState.Rarity
		filterState.Rarity = "All"
		lastShown = applyFilter(source)
		filterState.Rarity = saved
	else
		lastShown = applyFilter(source)
	end

	local shownSet = {}
	for order, it in lastShown do
		shownSet[it.Uid] = true
		local slot = slots[it.Uid] or createCard(it.Uid, it.Info)
		slot.Button.LayoutOrder = order
		slot.Button.Visible = tab ~= "Inventory"
		updateCardStatus(slot)
	end
	for uid, slot in slots do
		if not ownedByUid[uid] then
			slot.Button:Destroy()
			slots[uid] = nil
		elseif not shownSet[uid] then
			slot.Button.Visible = false
		end
	end

	-- Teks kosong
	local hasItem = false
	for _, key in ItemConfig.Order do
		if (player:GetAttribute("Item_" .. key) or 0) > 0 then
			hasItem = true
			break
		end
	end
	local showEmpty
	if tab == "Inventory" then
		showEmpty = not hasItem
	else
		showEmpty = #lastShown == 0
	end
	emptyLabel.Visible = showEmpty
	if tab == "Inventory" then
		emptyLabel.Text = "Belum ada item.\nItem dari event dan hadiah akan muncul di sini."
	elseif #lastShown == 0 then
		if tab == "Plot" then
			emptyLabel.Text = "Belum ada monster di plot.\nTekan \"Equip Best for Plot\" atau taruh dari hotbar."
		elseif #items == 0 then
			emptyLabel.Text = "Backpack kosong.\nKalahkan monster liar untuk merekrutnya!"
		else
			emptyLabel.Text = filterState.Search ~= "" and "Monster tidak ditemukan.\nCek ejaan nama atau ubah filter."
				or "Tidak ada monster dengan filter ini.\nUbah filter untuk melihat yang lain."
		end
	end

	capLabel.Text = countText()
	plotCountLabel.Text = ("Plot %d/%d"):format(#placedList, capacity)
	if nextSlotCost then
		local enough = (player:GetAttribute("Diamonds") or 0) >= nextSlotCost
		slotBtn.Text = ("Slot +1 (%d)"):format(nextSlotCost)
		slotBtn.BackgroundColor3 = enough and C.Cyan or C.Gray
	else
		slotBtn.Text = "Slot Maks"
		slotBtn.BackgroundColor3 = C.Gray
	end
	refreshFilterVisuals()
	refreshBarVisuals()
	refreshEquipRow()
	refreshDetail()
	refreshHotbar()
	refreshPlacement()
	refreshOpenBtn()
	scheduleIconUpdate()
end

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

setTab = function(id: string)
	if tab == id then
		return
	end
	tab = id
	mode = nil
	closeFilterPopup()
	sellSet = {}
	render()
end

---------------------------------------------------------------------
-- Buka / tutup
---------------------------------------------------------------------
local openTween: Tween? = nil
setOpen = function(open: boolean)
	if open == root.Visible then
		return
	end
	backpackOpen = open
	player:SetAttribute("BackpackOpen", open) -- dipakai ArmyClient: bar perintah ikut disembunyikan di HP
	updateHotbarVisibility()
	if openTween then
		openTween:Cancel()
	end
	if open then
		for _, name in { "SkillPanel", "ShopPanel" } do
			local other = playerGui:FindFirstChild(name, true)
			if other and other:IsA("GuiObject") then
				other.Visible = false
			end
		end
		confirmOverlay.Visible = false
		closeFilterPopup()
		root.GroupTransparency = 1
		root.Visible = true
		updateHotbarVisibility()
		openTween = TweenService:Create(root, OPEN_INFO, { GroupTransparency = 0 })
		openTween:Play()
		plotAction:FireServer("Sync")
		armyAction:FireServer("Sync")
		rebuildEquipSlots()
		render()
	else
		hideTip()
		closeFilterPopup()
		openTween = TweenService:Create(root, OPEN_INFO, { GroupTransparency = 1 })
		openTween.Completed:Connect(function(state)
			if state == Enum.PlaybackState.Completed then
				root.Visible = false
			end
		end)
		openTween:Play()
	end
end

openBtn.Activated:Connect(function()
	setOpen(not root.Visible)
end)

-- Jika Skill Tree / Shop dibuka, tutup backpack
for _, name in { "SkillPanel", "ShopPanel" } do
	task.spawn(function()
		local panel
		for _ = 1, 60 do
			panel = playerGui:FindFirstChild(name, true)
			if panel then
				break
			end
			task.wait(0.5)
		end
		if panel and panel:IsA("GuiObject") then
			table.insert(watchedPanels, panel)
			panel:GetPropertyChangedSignal("AbsolutePosition"):Connect(updateHotbarVisibility)
			panel:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateHotbarVisibility)
			panel:GetPropertyChangedSignal("Visible"):Connect(function()
				if panel.Visible and root.Visible then
					setOpen(false)
				end
				updateHotbarVisibility()
			end)
			updateHotbarVisibility()
		end
	end)
end

---------------------------------------------------------------------
-- Sinkronisasi dari server
---------------------------------------------------------------------
local function applyOwnedChange()
	if root.Visible then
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
	armyList = payload.Army or {}
	for _, uid in armyList do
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
	armyList = payload.Army or {}
	for _, uid in armyList do
		armySet[uid] = true
	end
	if root.Visible then
		render()
	end
end)

player:GetAttributeChangedSignal("MonsterCount"):Connect(function()
	refreshOpenBtn()
	if root.Visible then
		plotAction:FireServer("Sync")
	end
end)
player:GetAttributeChangedSignal("MaxInventory"):Connect(function()
	refreshOpenBtn()
	capLabel.Text = countText()
end)
for _, attr in { "ArmyCapacity", "AeonCapacity" } do
	player:GetAttributeChangedSignal(attr):Connect(function()
		if root.Visible then
			rebuildEquipSlots()
			render()
		end
	end)
end
player:GetAttributeChangedSignal("Diamonds"):Connect(function()
	-- Hanya tab Plot yang menampilkan harga Slot +1; render ulang tiap Diamond bertambah akan menutup popup filter
	if root.Visible and tab == "Plot" then
		render()
	end
end)

local function hookIcons()
	local folder = ReplicatedStorage:FindFirstChild("MonsterIcons")
	if folder then
		iconsFolder = folder
		folder.ChildAdded:Connect(function()
			task.defer(function()
				updateVisibleIcons()
				for _, rec in hotbarSlots do
					rec.Uid = ""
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

RunService.RenderStepped:Connect(function(dt)
	if detailModel and detailCam and root.Visible then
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
		setOpen(not root.Visible)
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
			if uid ~= "" and ownedByUid[uid] and root.Visible then
				selectUid(uid)
			end
		end
		refreshHotbar()
		refreshPlacement()
	end
end)

rebuildEquipSlots()
applyTabLayout()

---------------------------------------------------------------------
-- Hook uji khusus Studio (tidak aktif di game live): dipakai untuk mengotomatiskan tes UI lewat atribut
---------------------------------------------------------------------
if RunService:IsStudio() then
	gui:GetAttributeChangedSignal("DebugOpen"):Connect(function()
		setOpen(gui:GetAttribute("DebugOpen") == true)
	end)
	gui:GetAttributeChangedSignal("DebugTab"):Connect(function()
		local t = gui:GetAttribute("DebugTab")
		if type(t) == "string" then
			setTab(t)
		end
	end)
	gui:GetAttributeChangedSignal("DebugMode"):Connect(function()
		local m = gui:GetAttribute("DebugMode")
		mode = nil
		setMode(type(m) == "string" and m ~= "" and m or nil)
	end)
	gui:GetAttributeChangedSignal("DebugClickCard"):Connect(function()
		local uid = gui:GetAttribute("DebugClickCard")
		if type(uid) == "string" and uid ~= "" then
			onCardClick(uid)
		end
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
