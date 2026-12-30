---------------------------------------------------------------------
-- ShopClient
-- Shop Robux: tombol di kolom kiri, panel bertab (Pass / Boost Server), dan pill boost server aktif
-- di atas layar. Isi item ada di ReplicatedStorage.Shared.ShopConfig; pembelian divalidasi ShopService.
---------------------------------------------------------------------
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MarketplaceService = game:GetService("MarketplaceService")

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local actionRemote = remotes:WaitForChild("ShopAction")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local ShopConfig = require(Shared:WaitForChild("ShopConfig"))
local UIStyle = require(Shared:WaitForChild("UIStyle"))
local Sidebar = require(Shared:WaitForChild("Sidebar"))
local C = UIStyle.Colors
local ShopVFX = require(Shared:WaitForChild("ShopVFX"))

local rows = {}   -- baris tab Server: { Def, Status }
local prices = {} -- ["Pass:Key"] = harga asli dari Roblox
local render      -- forward declaration
local featuredTimer -- { EndsAt, Label } banner featured yang sedang tampil
local setOpen     -- forward declaration

local luckDefs, omniDef = {}, nil
for _, def in ShopConfig.Products do
	if def.Kind == "Luck" then
		luckDefs[def.Mult] = def
	elseif def.Kind == "Omni" then
		omniDef = def
	end
end

local function fmtTime(sec: number): string
	sec = math.max(0, math.floor(sec))
	local h, m, s = sec // 3600, (sec % 3600) // 60, sec % 60
	if h > 0 then
		return ("%d:%02d:%02d"):format(h, m, s)
	end
	return ("%d:%02d"):format(m, s)
end

local function remaining(def): number
	if def and def.Kind == "Weather" then
		if workspace:GetAttribute("Weather") ~= def.Weather then
			return 0
		end
		return (workspace:GetAttribute("Weather_Ends") or 0) - workspace:GetServerTimeNow()
	end
	if not def or not def.Attr then
		return 0
	end
	return (workspace:GetAttribute(def.Attr) or 0) - workspace:GetServerTimeNow()
end

local gui = Instance.new("ScreenGui")
gui.Name = "ShopHUD"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

---------------------------------------------------------------------
-- Tombol pembuka (baris di Sidebar, di bawah tombol Plot Pets)
---------------------------------------------------------------------
local shopRow = Sidebar.row({
	Name = "OpenShop",
	LayoutOrder = Sidebar.Order.Shop,
	Button = true,
	Color = C.Orange,
	Icon = { Image = "rbxassetid://70707043167038" },
	Text = "Shop",
	TextSize = 17,
	Tip = "Shop",
})
local openBtn = shopRow.Root

---------------------------------------------------------------------
-- Pill boost server aktif (tengah atas)
---------------------------------------------------------------------
local pill = UIStyle.pill(gui, {
	Name = "BoostPill",
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 12),
	Size = UDim2.fromOffset(470, 32),
	Text = "",
	TextSize = 15,
	TextColor = C.Yellow,
	Visible = false,
})

---------------------------------------------------------------------
-- Panel
---------------------------------------------------------------------
local panel = UIStyle.panel(gui, {
	Name = "ShopPanel",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(640, 500),
	Visible = false,
})

UIStyle.title(panel, "Shop", {
	Position = UDim2.fromOffset(20, 10),
	Size = UDim2.fromOffset(170, 40),
})
UIStyle.closeButton(panel, function()
	setOpen(false)
end)

local list = Instance.new("ScrollingFrame")
list.Position = UDim2.fromOffset(14, 58)
list.Size = UDim2.new(1, -28, 1, -72)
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

list.ZIndex = 2
ShopVFX.panel(panel)

---------------------------------------------------------------------
-- Harga asli dari Roblox (jika Id sudah diisi)
---------------------------------------------------------------------
local function priceText(kind: string, def): string
	return "R$ " .. tostring(prices[kind .. ":" .. def.Key] or def.Robux)
end

local function loadPrice(kind: string, def)
	local k = kind .. ":" .. def.Key
	if def.Id <= 0 or prices[k] then
		return
	end
	task.spawn(function()
		local ok, info = pcall(function()
			return MarketplaceService:GetProductInfo(def.Id, kind == "Pass" and Enum.InfoType.GamePass or Enum.InfoType.Product)
		end)
		if ok and info and info.PriceInRobux then
			prices[k] = info.PriceInRobux
			if panel.Visible then
				render()
			end
		end
	end)
end

---------------------------------------------------------------------
-- Kartu item
---------------------------------------------------------------------
local function iconBox(parent: Instance, image: string?, pos: UDim2, size: number): Frame
	local box = Instance.new("Frame")
	box.Name = "IconBox"
	box.Position = pos
	box.Size = UDim2.fromOffset(size, size)
	box.BackgroundColor3 = UIStyle.Outline
	box.BackgroundTransparency = 0.55
	box.BorderSizePixel = 0
	box.ZIndex = 3
	box.Parent = parent
	UIStyle.corner(box, 10)
	if image and image ~= "" then
		local img = Instance.new("ImageLabel")
		img.BackgroundTransparency = 1
		img.Size = UDim2.fromScale(1, 1)
		img.ScaleType = Enum.ScaleType.Fit
		img.Image = image
		img.ZIndex = 4
		img.Parent = box
	else
		UIStyle.label(box, {
			Text = "?", TextSize = math.floor(size * 0.5), AlignX = Enum.TextXAlignment.Center,
			Size = UDim2.fromScale(1, 1), ZIndex = 4,
		})
	end
	return box
end

local function header(text: string, order: number)
	UIStyle.label(list, {
		Text = text, TextSize = 22, Color = C.Yellow, AlignX = Enum.TextXAlignment.Center,
		Size = UDim2.new(1, -12, 0, 28), LayoutOrder = order,
	})
end

-- Model 3D monster (sama sumbernya dengan Backpack). Template dibuat server di ReplicatedStorage.MonsterIcons.
local function monsterView(parent: GuiObject, monsterId: string)
	local icons = ReplicatedStorage:FindFirstChild("MonsterIcons")
	local template = icons and icons:FindFirstChild(monsterId)
	if not template or not template:IsA("Model") then
		UIStyle.label(parent, { Text = "?", TextSize = 32, AlignX = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1), ZIndex = 5 })
		return
	end
	local vf = Instance.new("ViewportFrame")
	vf.BackgroundTransparency = 1
	vf.Size = UDim2.fromScale(1, 1)
	vf.Ambient = Color3.fromRGB(190, 180, 210)
	vf.LightColor = Color3.new(1, 1, 1)
	vf.LightDirection = Vector3.new(-0.5, -1, -0.6)
	vf.ZIndex = 5
	local cam = Instance.new("Camera")
	cam.FieldOfView = 35
	cam.Parent = vf
	vf.CurrentCamera = cam
	local model = template:Clone()
	model:PivotTo(CFrame.identity)
	model.Parent = vf
	local cf, size = model:GetBoundingBox()
	local dist = (size.Magnitude / 2) / math.sin(math.rad(cam.FieldOfView) / 2) * 0.9
	local dir = (cf.LookVector * 0.9 + cf.RightVector * 0.35 + Vector3.new(0, 0.25, 0)).Unit
	cam.CFrame = CFrame.lookAt(cf.Position + dir * dist, cf.Position)
	vf.Parent = parent
end

local function soon(btn: TextButton, text: string)
	btn.Activated:Connect(function()
		btn.Text = "Segera"
		task.delay(1.5, function()
			if btn.Parent then
				btn.Text = text
			end
		end)
	end)
end

local function timerText(endsAt: number): string
	local left = math.max(0, math.floor(endsAt - workspace:GetServerTimeNow()))
	return ("%dd %dh %02dm %02ds"):format(left // 86400, (left % 86400) // 3600, (left % 3600) // 60, left % 60)
end

-- Banner besar bergaya "Featured": monster urut termudah -> tersulit, yang terakhir jadi kartu utama
local function addFeatured(def, order: number)
	local banner = UIStyle.tile(list, {
		Name = def.Key, Color = C[def.Color] or C.Purple,
		Size = UDim2.new(1, -12, 0, 296), LayoutOrder = order,
	})
	ShopVFX.card(banner, 0)

	local badge = UIStyle.tile(banner, { Name = "NewBadge", Color = C.Red, Position = UDim2.fromOffset(10, 8), Size = UDim2.fromOffset(70, 28) })
	UIStyle.label(badge, { Text = "New!", TextSize = 17, AlignX = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1), ZIndex = 5 })
	UIStyle.label(banner, { Text = string.upper(def.Name), TextSize = 21, Color = C.Yellow, Position = UDim2.fromOffset(88, 6), Size = UDim2.new(1, -248, 0, 32), ZIndex = 5 })
	UIStyle.label(banner, { Text = "Limited Time!", TextSize = 14, Position = UDim2.fromOffset(88, 36), Size = UDim2.fromOffset(160, 20), ZIndex = 5 })
	featuredTimer = {
		EndsAt = def.EndsAt,
		Label = UIStyle.label(banner, {
			Text = timerText(def.EndsAt), TextSize = 15, AlignX = Enum.TextXAlignment.Right,
			Position = UDim2.new(1, -160, 0, 10), Size = UDim2.fromOffset(150, 24), ZIndex = 5,
		}),
	}

	ShopVFX.icon(iconBox(banner, def.Image, UDim2.fromOffset(12, 46), 80), true)

	local count = #def.Monsters
	for i, m in def.Monsters do
		local main = i == count
		-- kartu kecil di kiri (4 kolom), kartu utama di kanan; posisi pakai skala agar pas di lebar apa pun
		local slot = iconBox(banner, "-", UDim2.new(), 0)
		slot:ClearAllChildren()
		UIStyle.corner(slot, 10)
		if main then
			slot.Position = UDim2.new(0.66, 0, 0, 52)
			slot.Size = UDim2.new(0.34, -10, 0, 166)
		else
			slot.Position = UDim2.new((i - 1) * 0.165, 8, 0, 132)
			slot.Size = UDim2.new(0.165, -6, 0, 86)
		end
		monsterView(slot, m.Id)
		UIStyle.label(slot, {
			Text = m.Chance, TextSize = main and 20 or 15, Color = main and C.Yellow or nil,
			AlignX = Enum.TextXAlignment.Right,
			Position = UDim2.new(0, 0, 1, main and -26 or -20), Size = UDim2.new(1, -5, 0, main and 24 or 18), ZIndex = 6,
		})
	end

	for i, offer in def.Offers do
		local x = (i - 1) / 4
		local gift = UIStyle.button(banner, {
			Name = "Gift" .. offer.Amount, Color = C.Purple, TextSize = 16, Text = "🎁",
			Position = UDim2.new(x, 8, 0, 228), Size = UDim2.fromOffset(34, 42),
		})
		local price = "R$ " .. offer.Robux
		local buy = UIStyle.button(banner, {
			Name = "Buy" .. offer.Amount, Color = C.Green, TextSize = 17, Text = price,
			Position = UDim2.new(x, 46, 0, 228), Size = UDim2.new(0.25, -50, 0, 42),
		})
		soon(gift, "🎁")
		soon(buy, price)
		UIStyle.label(banner, {
			Text = offer.Amount .. (offer.Amount == 1 and " Scroll" or " Scrolls"), TextSize = 13,
			AlignX = Enum.TextXAlignment.Center,
			Position = UDim2.new(x, 46, 0, 272), Size = UDim2.new(0.25, -50, 0, 18), ZIndex = 5,
		})
	end
end

local function addScroll(def, order: number)
	local row = UIStyle.tile(list, {
		Name = def.Key, Color = C[def.Color] or C.Purple,
		Size = UDim2.new(1, -12, 0, 176), LayoutOrder = order,
	})
	UIStyle.label(row, { Text = def.Name, TextSize = 22, Color = C.Yellow, Position = UDim2.fromOffset(12, 6), Size = UDim2.new(1, -24, 0, 26) })
	ShopVFX.card(row, 0)
	ShopVFX.icon(iconBox(row, ShopConfig.Icons[def.Key], UDim2.fromOffset(12, 50), 100), true)
	for i, m in def.Monsters do
		local slot = iconBox(row, m.Image, UDim2.new((i - 1) / 4, 124 - (i - 1) * 51.5, 0, 40), 70)
		UIStyle.label(slot, {
			Text = m.Chance, TextSize = 13, AlignX = Enum.TextXAlignment.Right,
			Position = UDim2.new(0, 0, 1, -18), Size = UDim2.new(1, -4, 0, 16), ZIndex = 5,
		})
	end
	for i, amount in def.Amounts do
		local btn = UIStyle.button(row, {
			Name = "Buy" .. amount,
			Position = UDim2.new((i - 1) / 3, 124 - (i - 1) * 42.7, 0, 122),
			Size = UDim2.new(1 / 3, -51, 0, 42),
			Color = C.Green, TextSize = 15,
			Text = ("x%d  •  R$ ?"):format(amount),
		})
		btn.Activated:Connect(function()
			btn.Text = "Segera hadir"
			task.delay(1.5, function()
				if btn.Parent then
					btn.Text = ("x%d  •  R$ ?"):format(amount)
				end
			end)
		end)
	end
end

local function addCard(parent: Instance, kind: string, def, order: number, height: number)
	local card = UIStyle.tile(parent, {
		Name = def.Key, Color = C[def.Color] or C.Gray,
		Size = UDim2.new(1, -12, 0, height), LayoutOrder = order,
	})
	ShopVFX.card(card, order)
	ShopVFX.icon(iconBox(card, ShopConfig.Icons[def.Key], UDim2.fromOffset(10, 10), 68), false)
	UIStyle.label(card, { Text = def.Name, TextSize = 17, Position = UDim2.fromOffset(86, 6), Size = UDim2.new(1, -92, 0, 24) })
	UIStyle.label(card, {
		Text = def.Desc, TextSize = 12, Wrap = true, AlignY = Enum.TextYAlignment.Top,
		Position = UDim2.fromOffset(86, 32), Size = UDim2.new(1, -92, 0, 44),
	})

	local owned = kind == "Pass" and player:GetAttribute("Pass_" .. def.Key) == true
	local btn = UIStyle.button(card, {
		Name = "Buy",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -10, 1, -8),
		Size = UDim2.fromOffset(110, 36),
		Color = owned and C.Gray or C.Green,
		TextSize = 16,
		Text = owned and "Dimiliki" or priceText(kind, def),
	})
	if not owned then
		btn.Activated:Connect(function()
			actionRemote:FireServer(kind == "Pass" and "BuyPass" or "BuyProduct", def.Key)
		end)
	end

	if kind ~= "Pass" then
		local status = UIStyle.label(card, {
			Text = "", TextSize = 13, Color = C.Yellow,
			Position = UDim2.new(0, 10, 1, -30), Size = UDim2.new(1, -140, 0, 20),
		})
		table.insert(rows, { Def = def, Status = status })
	end
	loadPrice(kind, def)
end

local function addGrid(order: number): Frame
	local frame = Instance.new("Frame")
	frame.BackgroundTransparency = 1
	frame.Size = UDim2.new(1, -12, 0, 0)
	frame.AutomaticSize = Enum.AutomaticSize.Y
	frame.LayoutOrder = order
	frame.Parent = list
	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.new(0.5, -5, 0, 126)
	grid.CellPadding = UDim2.fromOffset(10, 10)
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.Parent = frame
	return frame
end

function render()
	for _, c in list:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
	rows = {}
	featuredTimer = nil

	if ShopConfig.ScrollsEnabled then
		header("-- FEATURED --", 1)
		for i, def in ShopConfig.RecruitScrolls do
			if def.Enabled ~= false then
				if def.Offers then
					addFeatured(def, 1 + i)
				else
					addScroll(def, 1 + i)
				end
			end
		end
	end

	header("PASSES", 10)
	for _, def in ShopConfig.Passes do
		if def.Key == "VIP" and def.Enabled ~= false then
			addCard(list, "Pass", def, 11, 126)
		end
	end
	local passes = addGrid(12)
	for i, def in ShopConfig.Passes do
		if def.Key ~= "VIP" and def.Enabled ~= false then
			addCard(passes, "Pass", def, i, 126)
		end
	end

	header("BOOST SERVER", 20)
	local boosts = addGrid(21)
	for i, def in ShopConfig.Products do
		if def.Enabled ~= false then
			addCard(boosts, "Server", def, i, 126)
		end
	end
end

function setOpen(open: boolean)
	panel.Visible = open
	if open then
		render()
		ShopVFX.open(panel)
	end
end

openBtn.Activated:Connect(function()
	setOpen(not panel.Visible)
end)

-- Permintaan buka dari UI lain (mis. tombol "+" kapasitas di Backpack): set atribut RequestOpen = true
gui:GetAttributeChangedSignal("RequestOpen"):Connect(function()
	if gui:GetAttribute("RequestOpen") then
		gui:SetAttribute("RequestOpen", nil)
		setOpen(true)
	end
end)

player.AttributeChanged:Connect(function(name)
	if panel.Visible and string.sub(name, 1, 5) == "Pass_" then
		render()
	end
end)

---------------------------------------------------------------------
-- Timer boost (1x per detik): status baris + pill di atas layar
---------------------------------------------------------------------
task.spawn(function()
	while true do
		task.wait(1)
		if featuredTimer and featuredTimer.Label.Parent then
			featuredTimer.Label.Text = timerText(featuredTimer.EndsAt)
		end
		for _, r in rows do
			local left = remaining(r.Def)
			r.Status.Text = left > 0 and ("Aktif: " .. fmtTime(left)) or ""
		end

		local parts = {}
		local luck = workspace:GetAttribute("ServerLuck") or 1
		if luck > 1 and luckDefs[luck] then
			table.insert(parts, ("Server Luck x%d  %s"):format(luck, fmtTime(remaining(luckDefs[luck]))))
		end
		local omni = remaining(omniDef)
		if omni > 0 then
			table.insert(parts, "Omnipresence  " .. fmtTime(omni))
		end
		local wk = workspace:GetAttribute("Weather")
		local wcfg = wk and ShopConfig.Weathers[wk]
		if wcfg then
			local wLeft = (workspace:GetAttribute("Weather_Ends") or 0) - workspace:GetServerTimeNow()
			if wLeft > 0 then
				table.insert(parts, ("%s  %s"):format(wcfg.Name, fmtTime(wLeft)))
			end
		end
		pill.Root.Visible = #parts > 0
		pill.Label.Text = table.concat(parts, "   |   ")
	end
end)
