---------------------------------------------------------------------
-- PlotPetClient
-- Panel pet (tombol di kolom kiri / hotkey P) dengan 3 tab:
--   Di Plot  : pet yang sedang di plot (penghasil Gold & Diamond)
--   Koleksi  : pet lain yang bisa ditaruh di plot
--   Jual     : jual pet (satuan / massal per rarity) dan kunci pet agar tidak terjual
-- Semua tab bisa disaring menurut rarity dan diurutkan menurut Rarity, Gold/dtk,
-- Diamond/dtk, ATK, atau HP. Semua aksi hanya "permintaan"; server yang memvalidasi.
---------------------------------------------------------------------
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local actionRemote = remotes:WaitForChild("PlotPetAction")
local syncRemote = remotes:WaitForChild("PlotPetSync")
local sellRemote = remotes:WaitForChild("PetSellAction")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local MonsterConfig = require(Shared:WaitForChild("MonsterConfig"))
local PetStats = require(Shared:WaitForChild("PetStats"))
local PetFilter = require(Shared:WaitForChild("PetFilter"))
local UIStyle = require(Shared:WaitForChild("UIStyle"))
local Sidebar = require(Shared:WaitForChild("Sidebar"))
local C = UIStyle.Colors

-- Rarity ke-3 (Rare) ke atas meminta konfirmasi saat dijual satuan
local CONFIRM_FROM_RARITY_INDEX = 3

-- State dari server
local owned = {}        -- { {uid, id}, ... }
local placedList = {}   -- daftar Uid di plot
local placedSet = {}    -- [uid] = true
local armySet = {}      -- [uid] = true (sedang di pasukan)
local lockedSet = {}    -- [uid] = true (dikunci)
local capacity = 0
local nextSlotCost: number? = nil
local tab = "Placed"    -- "Placed" | "Collection" | "Sell"
local gotSync = false

local setOpen -- forward declaration
local render -- forward declaration

local function num(n: number, decimals: number?): string
	return PetStats.FormatNumber(n, decimals or 1)
end

local gui = Instance.new("ScreenGui")
gui.Name = "PlotPetHUD"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

---------------------------------------------------------------------
-- Tombol pembuka (baris di Sidebar, di bawah Skill Tree)
---------------------------------------------------------------------
local petRow = Sidebar.row({
	Name = "OpenPlotPets",
	LayoutOrder = Sidebar.Order.PlotPet,
	Button = true,
	Color = C.Green,
	Icon = { Text = "🐾" },
	Text = "",
	TextSize = 16,
	Tip = "",
})
local openBtn = petRow.Root

local function refreshOpenBtn()
	local count = player:GetAttribute("PlotPetCount") or 0
	local cap = player:GetAttribute("PlotPetCapacity") or 0
	local txt
	if UserInputService.KeyboardEnabled then
		txt = ("Plot Pet: %d / %d  [P]"):format(count, cap)
	else
		txt = ("Plot Pet %d/%d"):format(count, cap) -- ringkas untuk tombol layar sentuh
	end
	petRow.Label.Text = txt
	petRow.SetTip(txt)
end
player:GetAttributeChangedSignal("PlotPetCount"):Connect(refreshOpenBtn)
player:GetAttributeChangedSignal("PlotPetCapacity"):Connect(refreshOpenBtn)
refreshOpenBtn()

---------------------------------------------------------------------
-- Panel
---------------------------------------------------------------------
local panel = UIStyle.panel(gui, {
	Name = "PlotPetPanel",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(520, 560),
	Visible = false,
})

local titleLabel = UIStyle.title(panel, "Plot Pet", {
	Position = UDim2.fromOffset(20, 10),
	Size = UDim2.fromOffset(300, 40),
})
UIStyle.closeButton(panel, function()
	setOpen(false)
end)

local incomeLabel = UIStyle.label(panel, {
	Name = "Income",
	Position = UDim2.fromOffset(20, 50),
	Size = UDim2.new(1, -40, 0, 22),
	TextSize = 14,
	Color = C.Ink,
	NoStroke = true,
})

-- Baris aksi untuk tab Di Plot / Koleksi
local plotActions = Instance.new("Frame")
plotActions.Name = "PlotActions"
plotActions.BackgroundTransparency = 1
plotActions.Position = UDim2.fromOffset(14, 78)
plotActions.Size = UDim2.new(1, -28, 0, 34)
plotActions.Parent = panel

local autoBtn = UIStyle.button(plotActions, {
	Name = "AutoFill", Text = "Isi Otomatis",
	Position = UDim2.fromOffset(0, 0), Size = UDim2.fromOffset(140, 34),
	Color = C.Green, TextSize = 15,
})
local clearBtn = UIStyle.button(plotActions, {
	Name = "ClearAll", Text = "Kosongkan",
	Position = UDim2.fromOffset(150, 0), Size = UDim2.fromOffset(120, 34),
	Color = C.Orange, TextSize = 15,
})
local slotBtn = UIStyle.button(plotActions, {
	Name = "BuySlot", Text = "",
	Position = UDim2.fromOffset(280, 0), Size = UDim2.new(1, -280, 1, 0),
	Color = C.Cyan, TextSize = 14,
})

-- Baris aksi untuk tab Jual
local sellActions = Instance.new("Frame")
sellActions.Name = "SellActions"
sellActions.BackgroundTransparency = 1
sellActions.Position = UDim2.fromOffset(14, 78)
sellActions.Size = UDim2.new(1, -28, 0, 34)
sellActions.Visible = false
sellActions.Parent = panel

local bulkBtn = UIStyle.button(sellActions, {
	Name = "SellRarity", Text = "",
	Position = UDim2.fromOffset(0, 0), Size = UDim2.fromOffset(250, 34),
	Color = C.Red, TextSize = 14,
})
local sellInfo = UIStyle.label(sellActions, {
	Name = "SellInfo",
	Position = UDim2.fromOffset(262, 0), Size = UDim2.new(1, -262, 1, 0),
	TextSize = 13, Color = C.Ink, NoStroke = true, Wrap = true,
})

-- Tab
local tabButtons = {}
local function makeTab(key: string, label: string, x: number)
	local b = UIStyle.button(panel, {
		Name = "Tab_" .. key, Text = label,
		Position = UDim2.fromOffset(x, 122), Size = UDim2.fromOffset(150, 34),
		Color = C.Gray, TextSize = 16,
	})
	b.Activated:Connect(function()
		tab = key
		render()
	end)
	tabButtons[key] = b
end
makeTab("Placed", "Di Plot", 14)
makeTab("Collection", "Koleksi", 174)
makeTab("Sell", "Jual", 334)

-- Filter + urutan (dipakai bersama oleh semua tab)
local filter = PetFilter.new(panel, {
	Position = UDim2.fromOffset(14, 164),
	Size = UDim2.new(1, -28, 0, 32),
	DefaultSort = 2,
	OnChanged = function()
		render()
	end,
})

local list = Instance.new("ScrollingFrame")
list.Position = UDim2.fromOffset(14, 206)
list.Size = UDim2.new(1, -28, 1, -220)
list.BackgroundTransparency = 1
list.BorderSizePixel = 0
list.ScrollBarThickness = 8
list.ScrollBarImageColor3 = UIStyle.Outline
list.CanvasSize = UDim2.new()
list.AutomaticCanvasSize = Enum.AutomaticSize.Y
list.Parent = panel

local layout = Instance.new("UIListLayout")
layout.Padding = UDim.new(0, 10)
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = list

local listPad = Instance.new("UIPadding")
listPad.PaddingTop = UDim.new(0, 4)
listPad.PaddingBottom = UDim.new(0, 4)
listPad.PaddingLeft = UDim.new(0, 4)
listPad.Parent = list

local emptyLabel = UIStyle.label(panel, {
	Position = UDim2.fromOffset(24, 270),
	Size = UDim2.new(1, -48, 0, 80),
	TextSize = 18,
	Color = C.Ink,
	NoStroke = true,
	AlignX = Enum.TextXAlignment.Center,
	Wrap = true,
	Visible = false,
})

---------------------------------------------------------------------
-- Dialog konfirmasi (menutupi panel)
---------------------------------------------------------------------
local overlay = Instance.new("Frame")
overlay.Name = "ConfirmOverlay"
overlay.Size = UDim2.fromScale(1, 1)
overlay.BackgroundColor3 = Color3.new(0, 0, 0)
overlay.BackgroundTransparency = 0.45
overlay.BorderSizePixel = 0
overlay.Active = true -- menahan klik agar tidak tembus ke daftar di belakang
overlay.Visible = false
overlay.ZIndex = 10
overlay.Parent = panel
UIStyle.corner(overlay, 18)

local dialog = UIStyle.panel(overlay, {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(380, 190),
	ZIndex = 11,
})
local dialogText = UIStyle.label(dialog, {
	Position = UDim2.fromOffset(16, 14), Size = UDim2.new(1, -32, 0, 100),
	TextSize = 18, AlignX = Enum.TextXAlignment.Center, Wrap = true,
	Color = C.Ink, NoStroke = true, ZIndex = 12,
})
local yesBtn = UIStyle.button(dialog, {
	Text = "Ya, Jual", Position = UDim2.new(0.5, -150, 1, -62), Size = UDim2.fromOffset(140, 44),
	Color = C.Green, TextSize = 18, ZIndex = 12,
})
local noBtn = UIStyle.button(dialog, {
	Text = "Batal", Position = UDim2.new(0.5, 10, 1, -62), Size = UDim2.fromOffset(140, 44),
	Color = C.Red, TextSize = 18, ZIndex = 12,
})

local pendingYes: (() -> ())? = nil
local function confirm(message: string, onYes: () -> ())
	dialogText.Text = message
	pendingYes = onYes
	overlay.Visible = true
end
yesBtn.Activated:Connect(function()
	overlay.Visible = false
	local fn = pendingYes
	pendingYes = nil
	if fn then
		fn()
	end
end)
noBtn.Activated:Connect(function()
	overlay.Visible = false
	pendingYes = nil
end)

---------------------------------------------------------------------
-- Tampilan
---------------------------------------------------------------------
local function refreshHeader()
	titleLabel.Text = ("Plot Pet  %d / %d"):format(#placedList, capacity)
	incomeLabel.Text = ("Penghasilan: +%s Gold/dtk   •   +%s Diamond/mnt"):format(
		num(player:GetAttribute("GoldPerSecond") or 0),
		num(player:GetAttribute("DiamondsPerMinute") or 0)
	)

	if nextSlotCost then
		local enough = (player:GetAttribute("Diamonds") or 0) >= nextSlotCost
		slotBtn.Text = ("Slot +1  (%d Diamond)"):format(nextSlotCost)
		slotBtn.BackgroundColor3 = enough and C.Cyan or C.Gray
	else
		slotBtn.Text = "Slot Maksimum"
		slotBtn.BackgroundColor3 = C.Gray
	end

	for key, b in tabButtons do
		b.BackgroundColor3 = (key == tab) and C.Blue or C.Gray
	end
	plotActions.Visible = tab ~= "Sell"
	sellActions.Visible = tab == "Sell"
end

-- Daftar pet untuk tab aktif (sudah disaring & diurutkan)
local function buildItems()
	local items = {}
	for _, m in owned do
		local info = PetStats.Get(m[2], m[3], m[4])
		if info then
			local uid = m[1]
			local on = placedSet[uid] == true
			-- Di Plot: hanya yang di plot. Koleksi & Jual: yang TIDAK di plot
			if (tab == "Placed") == on then
				table.insert(items, {
					Uid = uid, Info = info, Placed = on,
					InArmy = armySet[uid] == true, Locked = lockedSet[uid] == true,
				})
			end
		end
	end
	return filter:Apply(items)
end

local function addRow(order: number, it)
	local info = it.Info
	local rarity = MonsterConfig.Rarities[info.Rarity]
	local sellTab = tab == "Sell"
	local traitLines = (info.Mutation and 1 or 0) + (info.Size and 1 or 0)

	local color = C.Gray
	if tab == "Placed" then
		color = C.Green
	elseif it.Locked then
		color = C.Yellow
	end
	local row = UIStyle.tile(list, {
		LayoutOrder = order,
		Size = UDim2.new(1, -14, 0, 80 + 18 * traitLines),
		Color = color,
	})

	local stripe = Instance.new("Frame")
	stripe.Position = UDim2.fromOffset(8, 8)
	stripe.Size = UDim2.new(0, 10, 1, -16)
	stripe.BackgroundColor3 = rarity.Color
	stripe.BorderSizePixel = 0
	stripe.Parent = row
	UIStyle.corner(stripe, 5)
	UIStyle.outline(stripe, 2)

	local textWidth = sellTab and -210 or -130
	local suffix = (it.InArmy and "  (Pasukan)" or "") .. (it.Locked and "  [Kunci]" or "")
	UIStyle.label(row, {
		Position = UDim2.fromOffset(28, 5), Size = UDim2.new(1, textWidth, 0, 24),
		TextSize = 19, Color = rarity.Color, Text = info.Name .. suffix,
	})
	-- Urutan baris: nama monster, mutasi, ukuran
	local y = 27
	if info.Mutation then
		UIStyle.label(row, {
			Position = UDim2.fromOffset(28, y), Size = UDim2.new(1, textWidth, 0, 18),
			TextSize = 14, Color = info.MutationColor, Text = info.MutationText,
		})
		y += 18
	end
	if info.Size then
		UIStyle.label(row, {
			Position = UDim2.fromOffset(28, y), Size = UDim2.new(1, textWidth, 0, 18),
			TextSize = 14, Color = info.SizeColor, Text = info.SizeText,
		})
		y += 18
	end
	UIStyle.label(row, {
		Position = UDim2.fromOffset(28, y + 2), Size = UDim2.new(1, textWidth, 0, 20),
		TextSize = 13,
		Text = ("Gold %s/dtk   Diamond %s/dtk"):format(num(info.Gps, 1), num(info.Dps, 3)),
	})
	UIStyle.label(row, {
		Position = UDim2.fromOffset(28, y + 24), Size = UDim2.new(1, textWidth, 0, 20),
		TextSize = 13,
		Text = ("ATK %s   HP %s   •   %s %s"):format(num(info.Atk, 0), num(info.Hp, 0), info.Rarity, info.Role),
	})

	if tab == "Placed" then
		local btn = UIStyle.button(row, {
			AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0),
			Size = UDim2.fromOffset(88, 36), Color = C.Red, TextSize = 16, Text = "Ambil",
		})
		btn.Activated:Connect(function()
			actionRemote:FireServer("Remove", it.Uid)
		end)
	elseif tab == "Collection" then
		local btn = UIStyle.button(row, {
			AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0),
			Size = UDim2.fromOffset(88, 36), Color = C.Blue, TextSize = 16, Text = "Taruh",
		})
		btn.Activated:Connect(function()
			actionRemote:FireServer("Place", it.Uid)
		end)
	else
		-- Tab Jual: tombol Jual (abu-abu jika tidak bisa dijual sekarang) + tombol Kunci
		local blocked = it.InArmy or it.Locked
		local sell = UIStyle.button(row, {
			AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0),
			Size = UDim2.fromOffset(100, 58), Color = blocked and C.Gray or C.Green, TextSize = 15,
			Text = ("Jual\n%s Gold"):format(PetStats.FormatGold(info.SellPrice)),
		})
		sell.Activated:Connect(function()
			if blocked or (info.RarityIndex < CONFIRM_FROM_RARITY_INDEX and not info.Size and not info.Mutation) then
				sellRemote:FireServer("Sell", it.Uid) -- server menolak & memberi alasan jika tidak boleh
			else
				confirm(
					("Jual %s (%s)?\n+%s Gold"):format(info.DisplayName, info.Rarity, PetStats.FormatGold(info.SellPrice)),
					function()
						sellRemote:FireServer("Sell", it.Uid)
					end
				)
			end
		end)

		local lock = UIStyle.button(row, {
			AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -118, 0.5, 0),
			Size = UDim2.fromOffset(66, 36), Color = it.Locked and C.Orange or C.Gray, TextSize = 14,
			Text = it.Locked and "Buka" or "Kunci",
		})
		lock.Activated:Connect(function()
			sellRemote:FireServer("Lock", it.Uid)
		end)
	end
end

-- Ringkasan & tombol jual massal (tab Jual)
local function refreshSellActions(items)
	local count, total = 0, 0
	for _, it in items do
		if not it.InArmy and not it.Locked and not it.Info.Size and not it.Info.Mutation then
			count += 1
			total += it.Info.SellPrice
		end
	end

	if filter.Rarity == "All" then
		bulkBtn.Text = "Jual Massal: pilih rarity dulu"
		bulkBtn.BackgroundColor3 = C.Gray
		sellInfo.Text = "Pilih rarity pada filter untuk menjual semua pet rarity itu sekaligus."
	else
		bulkBtn.Text = ("Jual Semua %s  (%d)"):format(filter.Rarity, count)
		bulkBtn.BackgroundColor3 = count > 0 and C.Red or C.Gray
		sellInfo.Text = ("Bisa dijual: %d pet  •  +%s Gold. Pet terkunci / bertrait ukuran/mutasi / di pasukan / di plot tidak ikut."):format(count, PetStats.FormatGold(total))
	end
	return count, total
end

local sellCount, sellTotal = 0, 0

render = function()
	refreshHeader()

	for _, c in list:GetChildren() do
		if c:IsA("Frame") then
			c:Destroy()
		end
	end

	local items = buildItems()
	if tab == "Sell" then
		sellCount, sellTotal = refreshSellActions(items)
	end

	emptyLabel.Visible = #items == 0
	if #items == 0 then
		if filter.Rarity ~= "All" then
			emptyLabel.Text = ("Tidak ada pet %s di tab ini.\nUbah filter rarity untuk melihat yang lain."):format(filter.Rarity)
		elseif tab == "Placed" then
			emptyLabel.Text = "Belum ada pet di plot.\nPilih monster dari tab Koleksi, atau tekan Isi Otomatis."
		elseif tab == "Collection" then
			emptyLabel.Text = "Tidak ada monster lain di koleksi.\nKalahkan monster liar untuk merekrutnya!"
		else
			emptyLabel.Text = "Tidak ada pet yang bisa dijual.\n(Pet yang sedang di plot dijual setelah diambil dulu.)"
		end
	end

	for i, it in items do
		addRow(i, it)
	end
end

setOpen = function(open: boolean)
	panel.Visible = open
	if open then
		-- Hanya satu panel besar yang terbuka sekaligus
		for _, name in { "ArmyPanel", "SkillPanel" } do
			local other = player.PlayerGui:FindFirstChild(name, true)
			if other and other:IsA("GuiObject") then
				other.Visible = false
			end
		end
		overlay.Visible = false
		actionRemote:FireServer("Sync")
		render()
	end
end

openBtn.Activated:Connect(function()
	setOpen(not panel.Visible)
end)
autoBtn.Activated:Connect(function()
	actionRemote:FireServer("AutoFill")
end)
clearBtn.Activated:Connect(function()
	actionRemote:FireServer("RemoveAll")
end)
slotBtn.Activated:Connect(function()
	if nextSlotCost then
		actionRemote:FireServer("BuySlot")
	end
end)
bulkBtn.Activated:Connect(function()
	if filter.Rarity == "All" then
		sellInfo.Text = "Pilih rarity dulu pada filter (tombol Rarity) untuk jual massal."
		return
	end
	if sellCount == 0 then
		sellInfo.Text = ("Tidak ada pet %s yang bisa dijual sekarang."):format(filter.Rarity)
		return
	end
	local rarityName = filter.Rarity
	confirm(
		("Jual %d pet %s sekaligus?\nTotal +%s Gold\n(Pet terkunci, bertrait ukuran/mutasi, di pasukan, dan di plot tidak ikut)"):format(sellCount, rarityName, PetStats.FormatGold(sellTotal)),
		function()
			sellRemote:FireServer("SellRarity", rarityName)
		end
	)
end)

-- Jika panel lain dibuka, tutup panel ini
task.spawn(function()
	for _, name in { "ArmyPanel", "SkillPanel" } do
		local other = player.PlayerGui:WaitForChild("ArmyHUD", 30) and player.PlayerGui:FindFirstChild(name, true)
		if other and other:IsA("GuiObject") then
			other:GetPropertyChangedSignal("Visible"):Connect(function()
				if other.Visible then
					panel.Visible = false
				end
			end)
		end
	end
end)

-- Segarkan teks saat Gold/dtk, Diamond, atau koleksi berubah (hanya jika panel terbuka)
for _, attr in { "GoldPerSecond", "DiamondsPerMinute", "Diamonds" } do
	player:GetAttributeChangedSignal(attr):Connect(function()
		if panel.Visible then
			refreshHeader()
		end
	end)
end
player:GetAttributeChangedSignal("MonsterCount"):Connect(function()
	if panel.Visible then
		actionRemote:FireServer("Sync")
	end
end)

---------------------------------------------------------------------
-- Sinkronisasi dari server
---------------------------------------------------------------------
syncRemote.OnClientEvent:Connect(function(payload)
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
	if panel.Visible then
		render()
	end
end)

task.spawn(function()
	for _ = 1, 5 do
		actionRemote:FireServer("Sync")
		task.wait(2)
		if gotSync then
			return
		end
	end
end)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if not gameProcessed and input.KeyCode == Enum.KeyCode.P then
		setOpen(not panel.Visible)
	end
end)
