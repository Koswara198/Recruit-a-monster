---------------------------------------------------------------------
-- Sidebar
-- Wadah tunggal untuk kolom kiri HUD (Gold, Diamond, HP, Plot, Monster,
-- Gold/detik, tombol Backpack / Skill / Plot Pet / Shop) yang bisa dilipat:
--   * Dilebarkan : baris penuh selebar 250 px (ikon + teks).
--   * Dilipat    : hanya ikon 46 px; teks muncul sebagai tooltip saat disorot.
--   * Info statis (Plot, Monster) selalu berupa ikon + badge angka kecil.
--   * Di layar sentuh sidebar mulai dalam keadaan dilipat agar hemat ruang.
-- Script UI cukup memanggil Sidebar.row(...) lalu mengisi barisnya;
-- urutan baris diatur lewat Sidebar.Order agar rapi walau script jalan
-- dalam urutan mana pun. SidebarHUD otomatis di-scale oleh ResponsiveUI.
---------------------------------------------------------------------
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local UIStyle = require(script.Parent:WaitForChild("UIStyle"))
local C = UIStyle.Colors

local EXPANDED_W = 250
local COLLAPSED_W = 46
local ROW_H = 46
local PAD = 8
local INFO = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local Sidebar = {}

-- Urutan baris dari atas ke bawah
Sidebar.Order = {
	Toggle = 1, Gold = 2, Diamond = 3, HP = 4, Plot = 5, Monster = 6,
	GoldPerSec = 7, Backpack = 8, Skill = 9, PlotPet = 10, Shop = 11,
}

local player = Players.LocalPlayer
local gui: ScreenGui? = nil
local sidebarRoot: Frame? = nil
local toggleBtn: TextButton? = nil
local collapsed = false
local rows = {}

---------------------------------------------------------------------
-- Ikon (koin & berlian digambar seperti di UIStyle.pill; lainnya emoji)
---------------------------------------------------------------------
local function coinIcon(zone: Instance, d: number)
	local coin = Instance.new("Frame")
	coin.Name = "Coin"
	coin.AnchorPoint = Vector2.new(0.5, 0.5)
	coin.Position = UDim2.fromScale(0.5, 0.5)
	coin.Size = UDim2.fromOffset(d, d)
	coin.BackgroundColor3 = C.Yellow
	coin.BorderSizePixel = 0
	coin.Parent = zone
	UIStyle.corner(coin, 1000)
	UIStyle.outline(coin, 2.5)
	UIStyle.shade(coin)
	UIStyle.label(coin, { Text = "G", TextSize = 16, AlignX = Enum.TextXAlignment.Center, Stroke = 2 })
end

local function gemIcon(zone: Instance, d: number)
	local holder = Instance.new("Frame")
	holder.Name = "Gem"
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.Position = UDim2.fromScale(0.5, 0.5)
	holder.Size = UDim2.fromOffset(d, d)
	holder.BackgroundTransparency = 1
	holder.Parent = zone
	local gem = Instance.new("Frame")
	gem.AnchorPoint = Vector2.new(0.5, 0.5)
	gem.Position = UDim2.fromScale(0.5, 0.5)
	gem.Size = UDim2.fromScale(0.62, 0.62)
	gem.Rotation = 45
	gem.BackgroundColor3 = C.Cyan
	gem.BorderSizePixel = 0
	gem.Parent = holder
	UIStyle.corner(gem, 4)
	UIStyle.outline(gem, 2.5)
	UIStyle.shade(gem)
end

local function emojiIcon(zone: Instance, spec, d: number)
	local circle = Instance.new("Frame")
	circle.Name = "Icon"
	circle.AnchorPoint = Vector2.new(0.5, 0.5)
	circle.Position = UDim2.fromScale(0.5, 0.5)
	circle.Size = UDim2.fromOffset(d, d)
	circle.BackgroundColor3 = spec.Color or C.Dark
	circle.BorderSizePixel = 0
	circle.Parent = zone
	UIStyle.corner(circle, 1000)
	UIStyle.outline(circle, 2.5)
	UIStyle.shade(circle)
	UIStyle.label(circle, {
		Text = spec.Text or "", TextSize = spec.Size or 22,
		AlignX = Enum.TextXAlignment.Center, NoStroke = true,
	})
end

local function buildIcon(zone: Instance, spec, h: number)
	if spec == "coin" then
		coinIcon(zone, h - 10)
	elseif spec == "gem" then
		gemIcon(zone, h - 10)
	elseif type(spec) == "table" then
		emojiIcon(zone, spec, h - 10)
	end
end

---------------------------------------------------------------------
-- Lipat / lebar
---------------------------------------------------------------------
local function applyState(instant: boolean)
	if toggleBtn then
		toggleBtn.Text = collapsed and "»" or "«"
	end
	for _, rec in rows do
		local target = UDim2.fromOffset(collapsed and COLLAPSED_W or EXPANDED_W, rec.Height)
		if instant then
			rec.Root.Size = target
		else
			TweenService:Create(rec.Root, INFO, { Size = target }):Play()
		end
		if not rec.IconOnly then
			local gt = collapsed and 1 or 0
			if instant then
				rec.Content.GroupTransparency = gt
		else
				TweenService:Create(rec.Content, INFO, { GroupTransparency = gt }):Play()
		end
		end
	end
end

local function ensure()
	if gui then
		return
	end
	gui = Instance.new("ScreenGui")
	gui.Name = "SidebarHUD"
	gui.ResetOnSpawn = false
	gui.Parent = player:WaitForChild("PlayerGui")

	sidebarRoot = Instance.new("Frame")
	sidebarRoot.Name = "Sidebar"
	sidebarRoot.BackgroundTransparency = 1
	sidebarRoot.Position = UDim2.fromOffset(16, 16)
	sidebarRoot.Size = UDim2.fromOffset(EXPANDED_W, 0)
	sidebarRoot.AutomaticSize = Enum.AutomaticSize.Y
	sidebarRoot.Parent = gui

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, PAD)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = sidebarRoot

	toggleBtn = UIStyle.button(sidebarRoot, {
		Name = "Toggle",
		Size = UDim2.fromOffset(COLLAPSED_W, COLLAPSED_W),
		Color = C.Dark,
		Text = "»",
		TextSize = 24,
		Radius = 1000,
		LayoutOrder = Sidebar.Order.Toggle,
	})
	toggleBtn.Activated:Connect(function()
		collapsed = not collapsed
		applyState(false)
	end)

	-- Layar sentuh: mulai dilipat agar sidebar hanya berupa kolom ikon
	collapsed = UserInputService.TouchEnabled
	applyState(true)
end

---------------------------------------------------------------------
-- Baris
-- Opsi: Name, LayoutOrder, Icon ("coin" | "gem" | {Text=, Color=, Size=}),
--   Button=true (baris berupa tombol; wajib Color), Color, Text, TextSize,
--   TextColor, AlignX, Height, IconOnly (info statis: ikon + badge saja),
--   NoLabel (baris tanpa teks, mis. HP yang berisi bar), Tip (teks tooltip).
-- Mengembalikan { Root, Content, Label, SetTip, SetBadge }.
---------------------------------------------------------------------
function Sidebar.row(p)
	ensure()
	local h = p.Height or ROW_H
	local iconOnly = p.IconOnly == true
	local root: GuiObject

	if p.Button then
		root = UIStyle.button(sidebarRoot, {
			Name = p.Name,
			Size = UDim2.fromOffset(EXPANDED_W, h),
			Color = p.Color or C.Blue,
			Text = "",
			TextSize = 17,
			Radius = 14,
			LayoutOrder = p.LayoutOrder,
		})
	else
		local f = Instance.new("Frame")
		f.Name = p.Name or "Row"
		f.BackgroundColor3 = C.Dark
		f.BorderSizePixel = 0
		f.Size = UDim2.fromOffset(EXPANDED_W, h)
		f.LayoutOrder = p.LayoutOrder or 0
		UIStyle.corner(f, 1000)
		UIStyle.outline(f, 3)
		UIStyle.texture(f, { Transparency = 0.9, Tile = 36, Radius = 1000 })
		f.Parent = sidebarRoot
		root = f
	end

	-- Zona ikon: selalu terlihat, bahkan saat sidebar dilipat
	local zone = Instance.new("Frame")
	zone.Name = "IconZone"
	zone.BackgroundTransparency = 1
	zone.Size = UDim2.fromOffset(COLLAPSED_W, h)
	zone.Parent = root
	buildIcon(zone, p.Icon, h)

	-- Badge angka kecil di pojok ikon (level plot, jumlah monster)
	local badge = Instance.new("TextLabel")
	badge.Name = "Badge"
	badge.AnchorPoint = Vector2.new(1, 0)
	badge.Position = UDim2.new(1, 3, 0, -3)
	badge.Size = UDim2.new(0, 0, 0, 18)
	badge.AutomaticSize = Enum.AutomaticSize.X
	badge.BackgroundColor3 = UIStyle.White
	badge.BorderSizePixel = 0
	badge.Font = UIStyle.Font
	badge.Text = ""
	badge.TextSize = 12
	badge.TextColor3 = C.Ink
	badge.Visible = false
	badge.ZIndex = 5
	badge.Parent = zone
	UIStyle.corner(badge, 1000)
	UIStyle.outline(badge, 2)
	local badgePad = Instance.new("UIPadding")
	badgePad.PaddingLeft = UDim.new(0, 8)
	badgePad.PaddingRight = UDim.new(0, 8)
	badgePad.Parent = badge

	-- Area konten (teks / bar) yang memudar saat dilipat
	local content = Instance.new("CanvasGroup")
	content.Name = "Content"
	content.BackgroundTransparency = 1
	content.Position = UDim2.fromOffset(COLLAPSED_W + 8, 4)
	content.Size = UDim2.new(1, -(COLLAPSED_W + 16), 1, -8)
	content.Parent = root
	if iconOnly then
		content.Visible = false
	end

	local label: TextLabel? = nil
	if not iconOnly and not p.NoLabel then
		label = UIStyle.label(content, {
			Name = "Label",
			Size = UDim2.fromScale(1, 1),
			Text = p.Text or "",
			TextSize = p.TextSize or 18,
			Color = p.TextColor or UIStyle.White,
			AlignX = p.AlignX or Enum.TextXAlignment.Center,
		})
	end

	-- Tooltip di kanan baris: muncul saat disorot jika sidebar dilipat
	-- atau baris memang ikon-saja (info statis)
	local tip = Instance.new("TextLabel")
	tip.Name = "Tip"
	tip.AnchorPoint = Vector2.new(0, 0.5)
	tip.Position = UDim2.new(1, 12, 0.5, 0)
	tip.Size = UDim2.new(0, 0, 0, 32)
	tip.AutomaticSize = Enum.AutomaticSize.X
	tip.BackgroundColor3 = C.Dark
	tip.BorderSizePixel = 0
	tip.Font = UIStyle.Font
	tip.Text = p.Tip or ""
	tip.TextSize = 16
	tip.TextColor3 = UIStyle.White
	tip.Visible = false
	tip.ZIndex = 10
	tip.Parent = root
	UIStyle.corner(tip, 1000)
	UIStyle.outline(tip, 3)
	local tipPad = Instance.new("UIPadding")
	tipPad.PaddingLeft = UDim.new(0, 14)
	tipPad.PaddingRight = UDim.new(0, 14)
	tipPad.Parent = tip
	UIStyle.textStroke(tip, 2)

	local rec = {
		Root = root, Content = content, Label = label,
		Height = h, IconOnly = iconOnly, TipText = p.Tip or "",
	}

	function rec.SetTip(text: string)
		rec.TipText = text
		if tip.Visible then
			tip.Text = text
		end
	end

	function rec.SetBadge(text: string?)
		if text and text ~= "" then
			badge.Text = text
			badge.Visible = true
		else
			badge.Visible = false
		end
	end

	root.MouseEnter:Connect(function()
		if rec.TipText ~= "" and (collapsed or iconOnly) then
			tip.Text = rec.TipText
			tip.Visible = true
		end
	end)
	root.MouseLeave:Connect(function()
		tip.Visible = false
	end)

	table.insert(rows, rec)

	-- Baris baru mengikuti keadaan sidebar saat ini
	if collapsed then
		root.Size = UDim2.fromOffset(COLLAPSED_W, h)
		if not iconOnly then
			content.GroupTransparency = 1
		end
	end

	return rec
end

function Sidebar.isCollapsed(): boolean
	return collapsed
end

return Sidebar