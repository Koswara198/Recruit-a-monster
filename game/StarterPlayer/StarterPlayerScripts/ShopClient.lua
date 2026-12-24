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

local tab = ShopConfig.Tabs[1].Name
local rows = {}   -- baris tab Server: { Def, Status }
local prices = {} -- ["Pass:Key"] = harga asli dari Roblox
local render      -- forward declaration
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
	Size = UDim2.fromOffset(520, 460),
	Visible = false,
})

UIStyle.title(panel, "Shop", {
	Position = UDim2.fromOffset(20, 10),
	Size = UDim2.fromOffset(170, 40),
})
UIStyle.closeButton(panel, function()
	setOpen(false)
end)

local tabColors = { Pass = C.Green, Server = C.Purple }
local tabButtons = {}
for i, t in ShopConfig.Tabs do
	local b = UIStyle.button(panel, {
		Name = "Tab_" .. t.Name,
		Position = UDim2.fromOffset(14 + (i - 1) * 140, 56),
		Size = UDim2.fromOffset(130, 34),
		Color = C.Gray,
		TextSize = 16,
		Text = t.Label,
	})
	b.Activated:Connect(function()
		tab = t.Name
		render()
	end)
	tabButtons[t.Name] = b
end

local list = Instance.new("ScrollingFrame")
list.Position = UDim2.fromOffset(14, 102)
list.Size = UDim2.new(1, -28, 1, -116)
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
-- Baris item
---------------------------------------------------------------------
local function addRow(kind: string, def, order: number)
	local row = UIStyle.tile(list, {
		Name = def.Key,
		Color = C[def.Color] or C.Gray,
		Size = UDim2.new(1, -12, 0, 78),
		LayoutOrder = order,
	})
	UIStyle.label(row, { Text = def.Name, TextSize = 19, Position = UDim2.fromOffset(12, 3), Size = UDim2.new(1, -140, 0, 24) })
	UIStyle.label(row, {
		Text = def.Desc, TextSize = 13, Wrap = true, AlignY = Enum.TextYAlignment.Top,
		Position = UDim2.fromOffset(12, 27), Size = UDim2.new(1, -140, 0, 32),
	})

	local owned = kind == "Pass" and player:GetAttribute("Pass_" .. def.Key) == true
	local btn = UIStyle.button(row, {
		Name = "Buy",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0.5, 0),
		Size = UDim2.fromOffset(110, 42),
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
		local status = UIStyle.label(row, {
			Text = "", TextSize = 13, Color = C.Yellow,
			Position = UDim2.fromOffset(12, 58), Size = UDim2.new(1, -140, 0, 16),
		})
		table.insert(rows, { Def = def, Status = status })
	end
	loadPrice(kind, def)
end

function render()
	for _, c in list:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
	rows = {}
	for name, b in tabButtons do
		b.BackgroundColor3 = (name == tab) and tabColors[name] or C.Gray
	end

	local source = (tab == "Pass") and ShopConfig.Passes or ShopConfig.Products
	local order = 0
	for _, def in source do
		if def.Enabled ~= false then
			order += 1
			addRow(tab, def, order)
		end
	end
end

function setOpen(open: boolean)
	panel.Visible = open
	if open then
		render()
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
