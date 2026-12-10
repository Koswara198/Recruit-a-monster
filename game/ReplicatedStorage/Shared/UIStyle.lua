---------------------------------------------------------------------
-- UIStyle  (gaya "Studded")
-- Diambil dari kit "Studded UI": header berwarna dengan lapisan tekstur studs (motif titik),
-- badan putih bertekstur halus, outline navy tebal, font FredokaOne dengan stroke navy,
-- tombol/kartu berwarna cerah.
--
-- Catatan desain: warna tombol/tile = BackgroundColor3 biasa. Gradasi (UIGradient) hanya
-- menggelapkan bagian bawah, jadi mengganti warna lewat BackgroundColor3 tetap bekerja.
-- Panel besar dibuat dengan UIStyle.window (header + judul + tombol X); kartu/dialog kecil
-- dengan UIStyle.panel.
---------------------------------------------------------------------
local ContextActionService = game:GetService("ContextActionService")
local TweenService = game:GetService("TweenService")

local UIStyle = {}

UIStyle.Font = Enum.Font.FredokaOne
UIStyle.Outline = Color3.fromRGB(4, 4, 53) -- navy (sama dengan kit Studded UI)
UIStyle.White = Color3.new(1, 1, 1)

UIStyle.Colors = {
	Blue = Color3.fromRGB(55, 155, 255),
	Orange = Color3.fromRGB(255, 150, 30),
	Green = Color3.fromRGB(110, 230, 40),
	Red = Color3.fromRGB(253, 39, 38),
	Gray = Color3.fromRGB(215, 218, 228),
	Purple = Color3.fromRGB(155, 90, 255),
	Yellow = Color3.fromRGB(255, 210, 55),
	Cyan = Color3.fromRGB(70, 215, 255), -- warna Diamond
	Dark = Color3.fromRGB(40, 46, 110),
	Panel = Color3.fromRGB(255, 255, 255),
	Ink = Color3.fromRGB(70, 76, 108), -- teks gelap di atas panel putih
}

-- Tekstur dari kit Studded UI
UIStyle.Textures = {
	Studs = "rbxassetid://118347284107187", -- motif titik (header, tombol, kartu)
	Body = "rbxassetid://71978616",         -- pola halus badan panel
}

local SHADE = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(172, 176, 194))
local HEADER_HEIGHT = 52

---------------------------------------------------------------------
-- Bahan dasar
---------------------------------------------------------------------
function UIStyle.corner(inst: Instance, radius: number?): UICorner
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius or 10)
	c.Parent = inst
	return c
end

-- Garis tepi (border) objek
function UIStyle.outline(inst: Instance, thickness: number?, color: Color3?): UIStroke
	local s = Instance.new("UIStroke")
	s.Name = "Outline"
	s.Thickness = thickness or 3
	s.Color = color or UIStyle.Outline
	s.LineJoinMode = Enum.LineJoinMode.Round
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = inst
	return s
end

-- Stroke pada teks (TextLabel/TextButton) dan juga dipakai name tag di server
function UIStyle.textStroke(inst: Instance, thickness: number?, color: Color3?): UIStroke
	local s = Instance.new("UIStroke")
	s.Name = "TextStroke"
	s.Thickness = thickness or 2
	s.Color = color or UIStyle.Outline
	s.LineJoinMode = Enum.LineJoinMode.Round
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	s.Parent = inst
	return s
end

function UIStyle.shade(inst: Instance): UIGradient
	local g = Instance.new("UIGradient")
	g.Name = "Shade"
	g.Color = SHADE
	g.Rotation = 90
	g.Parent = inst
	return g
end

-- Lapisan tekstur (studs / pola) yang di-tile di atas permukaan. Tidak menangkap input.
-- Opsi: Image, Transparency, Tile (px), Radius (samakan dengan sudut induk), Size, Position, Name
function UIStyle.texture(parent: Instance, p): ImageLabel
	local img = Instance.new("ImageLabel")
	img.Name = p.Name or "Studs"
	img.BackgroundTransparency = 1
	img.BorderSizePixel = 0
	img.Image = p.Image or UIStyle.Textures.Studs
	img.ImageTransparency = p.Transparency or 0.88
	img.ScaleType = Enum.ScaleType.Tile
	img.TileSize = UDim2.fromOffset(p.Tile or 36, p.Tile or 36)
	img.Size = p.Size or UDim2.fromScale(1, 1)
	img.Position = p.Position or UDim2.new()
	img.Active = false
	img.Parent = parent
	if p.Radius then
		UIStyle.corner(img, p.Radius)
	end
	return img
end

local function applyLayout(inst: GuiObject, p)
	if p.Name then
		inst.Name = p.Name
	end
	if p.Position then
		inst.Position = p.Position
	end
	if p.Size then
		inst.Size = p.Size
	end
	if p.AnchorPoint then
		inst.AnchorPoint = p.AnchorPoint
	end
	if p.Visible ~= nil then
		inst.Visible = p.Visible
	end
	if p.LayoutOrder then
		inst.LayoutOrder = p.LayoutOrder
	end
	if p.ZIndex then
		inst.ZIndex = p.ZIndex
	end
end

---------------------------------------------------------------------
-- Teks
---------------------------------------------------------------------
function UIStyle.label(parent: Instance?, p): TextLabel
	p = p or {}
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.BorderSizePixel = 0
	l.Font = UIStyle.Font
	l.Text = p.Text or ""
	l.TextSize = p.TextSize or 16
	l.TextColor3 = p.Color or UIStyle.White
	l.TextXAlignment = p.AlignX or Enum.TextXAlignment.Left
	l.TextYAlignment = p.AlignY or Enum.TextYAlignment.Center
	l.TextWrapped = p.Wrap or false
	l.Size = UDim2.fromScale(1, 1)
	applyLayout(l, p)
	if not p.NoStroke then
		UIStyle.textStroke(l, p.Stroke or ((l.TextSize >= 20) and 3 or 2))
	end
	l.Parent = parent
	return l
end

-- Judul besar putih dengan stroke navy
function UIStyle.title(parent: Instance?, text: string, p): TextLabel
	p = p or {}
	p.Text = text
	p.TextSize = p.TextSize or 28
	p.Color = p.Color or UIStyle.White
	p.Stroke = p.Stroke or 3
	return UIStyle.label(parent, p)
end

---------------------------------------------------------------------
-- Kontainer
---------------------------------------------------------------------
-- Panel putih kecil (kartu, dialog): outline navy tebal + pola halus
function UIStyle.panel(parent: Instance?, p): Frame
	p = p or {}
	local radius = p.Radius or 16
	local f = Instance.new("Frame")
	f.BackgroundColor3 = p.Color or UIStyle.Colors.Panel
	f.BorderSizePixel = 0
	applyLayout(f, p)
	UIStyle.corner(f, radius)
	UIStyle.outline(f, p.Thickness or 4)
	UIStyle.texture(f, { Name = "Pattern", Image = UIStyle.Textures.Body, Transparency = 0.9, Tile = 64, Radius = radius })
	f.Parent = parent
	return f
end

-- Jendela besar: header berwarna bermotif studs + judul + tombol X, badan putih bertekstur.
-- Mengembalikan { Root, Title, Close, Body, HeaderHeight }. Isi jendela dipasang sebagai anak
-- Root; area badan mulai di y = HeaderHeight (52).
-- Opsi: Title, HeaderColor, OnClose, TitleSize, plus opsi tata letak biasa (Name, Position, Size, ...)
function UIStyle.window(parent: Instance?, p)
	p = p or {}
	local radius = p.Radius or 18

	local root = Instance.new("CanvasGroup") -- CanvasGroup: tekstur ikut terpotong sudut membulat
	root.BackgroundColor3 = p.HeaderColor or UIStyle.Colors.Blue
	root.BorderSizePixel = 0
	applyLayout(root, p)
	UIStyle.corner(root, radius)
	UIStyle.outline(root, 4)

	-- Badan putih di bawah header
	local body = Instance.new("Frame")
	body.Name = "Container"
	body.AnchorPoint = Vector2.new(0, 1)
	body.Position = UDim2.fromScale(0, 1)
	body.Size = UDim2.new(1, 0, 1, -HEADER_HEIGHT)
	body.BackgroundColor3 = UIStyle.Colors.Panel
	body.BorderSizePixel = 0
	body.Parent = root
	UIStyle.outline(body, 3) -- garis pemisah header/badan (sisi lain terpotong CanvasGroup)
	UIStyle.texture(body, { Name = "Pattern", Image = UIStyle.Textures.Body, Transparency = 0.9, Tile = 64 })
	UIStyle.texture(body, { Name = "Studs", Image = UIStyle.Textures.Studs, Transparency = 0.9, Tile = 36 })

	-- Lapisan studs pada header
	UIStyle.texture(root, {
		Name = "HeaderStuds",
		Image = UIStyle.Textures.Studs,
		Transparency = 0.5,
		Tile = HEADER_HEIGHT,
		Size = UDim2.new(1, 0, 0, HEADER_HEIGHT),
	})

	local title = UIStyle.label(root, {
		Name = "Title",
		Text = p.Title or "",
		TextSize = p.TitleSize or 26,
		Position = UDim2.fromOffset(18, 0),
		Size = UDim2.new(1, -90, 0, HEADER_HEIGHT),
		Stroke = 3,
	})
	local close = UIStyle.closeButton(root, p.OnClose or function()
		root.Visible = false
	end)

	root.Parent = parent
	return { Root = root, Title = title, Close = close, Body = body, HeaderHeight = HEADER_HEIGHT }
end

-- Tile berwarna (baris daftar, kartu) dengan gradasi dan studs
function UIStyle.tile(parent: Instance?, p): Frame
	p = p or {}
	local radius = p.Radius or 12
	local f = Instance.new("Frame")
	f.BackgroundColor3 = p.Color or UIStyle.Colors.Gray
	f.BorderSizePixel = 0
	applyLayout(f, p)
	UIStyle.corner(f, radius)
	UIStyle.outline(f, p.Thickness or 3)
	UIStyle.shade(f)
	UIStyle.texture(f, { Transparency = 0.88, Tile = 36, Radius = radius })
	f.Parent = parent
	return f
end

-- Kapsul gelap (counter/currency). Opsi: Icon = "coin" | "gem", Text, TextColor, TextSize
function UIStyle.pill(parent: Instance?, p)
	p = p or {}
	local f = Instance.new("Frame")
	f.BackgroundColor3 = p.Color or UIStyle.Colors.Dark
	f.BorderSizePixel = 0
	applyLayout(f, p)
	f.Parent = parent
	UIStyle.corner(f, 1000)
	UIStyle.outline(f, 3)
	UIStyle.texture(f, { Transparency = 0.9, Tile = 36, Radius = 1000 })

	local labelX = 14
	if p.Icon == "coin" then
		local coin = Instance.new("Frame")
		coin.Name = "Coin"
		coin.AnchorPoint = Vector2.new(0, 0.5)
		coin.Position = UDim2.new(0, 5, 0.5, 0)
		coin.Size = UDim2.new(1, -10, 1, -10)
		coin.BackgroundColor3 = UIStyle.Colors.Yellow
		coin.BorderSizePixel = 0
		local ar = Instance.new("UIAspectRatioConstraint")
		ar.Parent = coin
		coin.Parent = f
		UIStyle.corner(coin, 1000)
		UIStyle.outline(coin, 2.5)
		UIStyle.shade(coin)
		UIStyle.label(coin, {
			Text = "G", TextSize = 16, AlignX = Enum.TextXAlignment.Center, Stroke = 2,
		})
		labelX = f.Size.Y.Offset + 4
	elseif p.Icon == "gem" then
		-- Berlian: kotak cyan diputar 45 derajat di dalam wadah persegi
		local holder = Instance.new("Frame")
		holder.Name = "Gem"
		holder.AnchorPoint = Vector2.new(0, 0.5)
		holder.Position = UDim2.new(0, 5, 0.5, 0)
		holder.Size = UDim2.new(1, -10, 1, -10)
		holder.BackgroundTransparency = 1
		local ar = Instance.new("UIAspectRatioConstraint")
		ar.Parent = holder
		holder.Parent = f

		local gem = Instance.new("Frame")
		gem.AnchorPoint = Vector2.new(0.5, 0.5)
		gem.Position = UDim2.fromScale(0.5, 0.5)
		gem.Size = UDim2.fromScale(0.62, 0.62)
		gem.Rotation = 45
		gem.BackgroundColor3 = UIStyle.Colors.Cyan
		gem.BorderSizePixel = 0
		gem.Parent = holder
		UIStyle.corner(gem, 4)
		UIStyle.outline(gem, 2.5)
		UIStyle.shade(gem)
		labelX = f.Size.Y.Offset + 4
	end

	local label = UIStyle.label(f, {
		Text = p.Text or "",
		TextSize = p.TextSize or 18,
		Color = p.TextColor or UIStyle.White,
		AlignX = p.AlignX or Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(labelX, 0),
		Size = UDim2.new(1, -(labelX + 12), 1, 0),
	})
	return { Root = f, Label = label }
end

-- Bar progres (HP, stamina). Mengembalikan { Root, Fill, Text }
function UIStyle.bar(parent: Instance?, p)
	p = p or {}
	local root = Instance.new("Frame")
	root.BackgroundColor3 = Color3.fromRGB(30, 32, 78)
	root.BorderSizePixel = 0
	applyLayout(root, p)
	root.Parent = parent
	UIStyle.corner(root, 1000)
	UIStyle.outline(root, p.Thickness or 3)

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = p.Color or UIStyle.Colors.Green
	fill.BorderSizePixel = 0
	fill.Parent = root
	UIStyle.corner(fill, 1000)
	UIStyle.shade(fill)
	UIStyle.texture(fill, { Transparency = 0.8, Tile = 24, Radius = 1000 })

	local text
	if p.WithText then
		text = UIStyle.label(root, {
			Name = "Text", TextSize = p.TextSize or 14, AlignX = Enum.TextXAlignment.Center, ZIndex = 3,
		})
	end
	return { Root = root, Fill = fill, Text = text }
end

---------------------------------------------------------------------
-- Tombol
---------------------------------------------------------------------
function UIStyle.button(parent: Instance?, p): TextButton
	p = p or {}
	local radius = p.Radius or 12
	local b = Instance.new("TextButton")
	b.AutoButtonColor = false
	b.BorderSizePixel = 0
	b.BackgroundColor3 = p.Color or UIStyle.Colors.Blue
	b.Font = UIStyle.Font
	b.Text = p.Text or ""
	b.TextSize = p.TextSize or 16
	b.TextColor3 = p.TextColor or UIStyle.White
	b.Size = UDim2.fromOffset(100, 36)
	applyLayout(b, p)
	UIStyle.corner(b, radius)
	UIStyle.shade(b)
	UIStyle.outline(b, p.Thickness or 3)
	UIStyle.textStroke(b, p.Stroke or 2)
	-- Studs sangat halus agar teks tetap tajam (lapisan ini tergambar di atas teks tombol)
	UIStyle.texture(b, { Transparency = 0.92, Tile = 32, Radius = radius })

	-- Umpan balik: membesar saat disorot, mengecil saat ditekan
	local scale = Instance.new("UIScale")
	scale.Name = "PressScale"
	scale.Parent = b
	local hovering = false
	local info = TweenInfo.new(0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local function to(v: number)
		TweenService:Create(scale, info, { Scale = v }):Play()
	end
	b.MouseEnter:Connect(function()
		hovering = true
		to(1.05)
	end)
	b.MouseLeave:Connect(function()
		hovering = false
		to(1)
	end)
	b.MouseButton1Down:Connect(function()
		to(0.93)
	end)
	b.MouseButton1Up:Connect(function()
		to(hovering and 1.05 or 1)
	end)

	b.Parent = parent
	return b
end

-- Tombol X putih di pojok kanan atas header (tanpa latar, seperti kit Studded UI)
function UIStyle.closeButton(parent: Instance, onClick: () -> ()): TextButton
	local b = Instance.new("TextButton")
	b.Name = "Close"
	b.AutoButtonColor = false
	b.BackgroundTransparency = 1
	b.BorderSizePixel = 0
	b.Font = UIStyle.Font
	b.Text = "X"
	b.TextSize = 30
	b.TextColor3 = UIStyle.White
	b.AnchorPoint = Vector2.new(1, 0.5)
	b.Position = UDim2.new(1, -10, 0, HEADER_HEIGHT / 2)
	b.Size = UDim2.fromOffset(44, 44)
	b.ZIndex = 5
	UIStyle.textStroke(b, 3)

	local scale = Instance.new("UIScale")
	scale.Name = "PressScale"
	scale.Parent = b
	local info = TweenInfo.new(0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local function to(v: number)
		TweenService:Create(scale, info, { Scale = v }):Play()
	end
	b.MouseEnter:Connect(function()
		to(1.15)
	end)
	b.MouseLeave:Connect(function()
		to(1)
	end)
	b.MouseButton1Down:Connect(function()
		to(0.9)
	end)
	b.MouseButton1Up:Connect(function()
		to(1.15)
	end)
	b.Activated:Connect(onClick)
	b.Parent = parent
	return b
end

-- Memberi gaya pada tombol layar sentuh bawaan ContextActionService (Attack, Sprint)
function UIStyle.styleActionButton(actionName: string, color: Color3)
	task.spawn(function()
		local btn: ImageButton? = nil
		for _ = 1, 20 do
			btn = ContextActionService:GetButton(actionName)
			if btn then
				break
			end
			task.wait(0.5)
		end
		if not btn then
			return -- perangkat tanpa layar sentuh
		end
		btn.Image = ""
		btn.Size = UDim2.fromOffset(68, 68)
		btn.BackgroundTransparency = 0
		btn.BackgroundColor3 = color
		UIStyle.corner(btn, 1000)
		UIStyle.shade(btn)
		UIStyle.outline(btn, 3.5)
		local title = btn:FindFirstChild("ActionTitle")
		if title and title:IsA("TextLabel") then
			title.Font = UIStyle.Font
			title.TextColor3 = UIStyle.White
			-- Satu baris, mengecil otomatis agar muat di dalam lingkaran
			title.TextScaled = true
			title.TextWrapped = false
			title.AnchorPoint = Vector2.new(0.5, 0.5)
			title.Position = UDim2.fromScale(0.5, 0.5)
			title.Size = UDim2.fromScale(0.8, 0.38)
			local cap = Instance.new("UITextSizeConstraint")
			cap.MinTextSize = 8
			cap.MaxTextSize = 20
			cap.Parent = title
			UIStyle.textStroke(title, 2)
		end
	end)
end

return UIStyle
