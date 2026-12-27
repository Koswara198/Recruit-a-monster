---------------------------------------------------------------------
-- ShopVFX: efek gerak dekoratif untuk panel Shop (hanya tampilan, tanpa logika beli)
---------------------------------------------------------------------
local TweenService = game:GetService("TweenService")

local ShopVFX = {}

local GOLD = Color3.fromRGB(255, 225, 90)
local CYAN = Color3.fromRGB(80, 220, 255)
local PINK = Color3.fromRGB(255, 100, 210)

-- Tween berulang yang otomatis berhenti saat objeknya dihancurkan (kartu dibuat ulang tiap render)
local function loop(inst: Instance, info: TweenInfo, goal)
	local t = TweenService:Create(inst, info, goal)
	t:Play()
	inst.Destroying:Once(function()
		t:Cancel()
	end)
end

local function sparkle(parent: Instance, pos: UDim2, size: number, color: Color3, delay: number, z: number)
	local s = Instance.new("ImageLabel")
	s.Name = "Sparkle"
	s.BackgroundTransparency = 1
	s.AnchorPoint = Vector2.new(0.5, 0.5)
	s.Position = pos
	s.Size = UDim2.fromOffset(size * 2.4, size * 2.4)
	s.Image = "rbxasset://textures/particles/sparkles_main.dds"
	s.ImageColor3 = color
	s.ImageTransparency = 1
	s.ZIndex = z
	s.Parent = parent
	local info = TweenInfo.new(0.7, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true, delay)
	loop(s, info, { ImageTransparency = 0, Rotation = 90 })
	return s
end

-- Kilau yang menyapu permukaan kartu secara berkala
function ShopVFX.shine(target: GuiObject, delay: number)
	local f = Instance.new("Frame")
	f.Name = "Shine"
	f.Size = UDim2.fromScale(1, 1)
	f.BackgroundColor3 = Color3.new(1, 1, 1)
	f.BorderSizePixel = 0
	f.Active = false
	f.ZIndex = 2
	local corner = target:FindFirstChildOfClass("UICorner")
	if corner then
		corner:Clone().Parent = f
	end
	local g = Instance.new("UIGradient")
	g.Rotation = 20
	g.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.4, 1),
		NumberSequenceKeypoint.new(0.5, 0.55),
		NumberSequenceKeypoint.new(0.6, 1),
		NumberSequenceKeypoint.new(1, 1),
	})
	g.Offset = Vector2.new(-1, 0)
	g.Parent = f
	f.Parent = target
	loop(g, TweenInfo.new(1.1, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, false, delay), { Offset = Vector2.new(1, 0) })
end

function ShopVFX.card(card: GuiObject, index: number)
	ShopVFX.shine(card, 1.4 + (index % 4) * 0.35)
	sparkle(card, UDim2.new(1, -14, 0, 12), 18, GOLD, (index % 3) * 0.3, 6)
end

-- Ikon mengambang naik-turun dengan kerlip di sudutnya
function ShopVFX.icon(box: GuiObject, big: boolean)
	local img = box:FindFirstChildWhichIsA("ImageLabel") or box:FindFirstChildWhichIsA("TextLabel")
	if img then
		img.Position = UDim2.fromOffset(0, 3)
		loop(img, TweenInfo.new(1, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Position = UDim2.fromOffset(0, -4) })
	end
	local size = big and 24 or 16
	sparkle(box, UDim2.fromScale(0.12, 0.18), size, Color3.new(1, 1, 1), 0.2, 6)
	sparkle(box, UDim2.fromScale(0.88, 0.75), size - 4, CYAN, 0.9, 6)
end

-- Dipanggil sekali: garis tepi berwarna berputar + partikel melayang di latar
function ShopVFX.panel(panel: GuiObject)
	local stroke = panel:FindFirstChild("Outline")
	if stroke and stroke:IsA("UIStroke") then
		stroke.Color = Color3.new(1, 1, 1)
		stroke.Thickness = 5
		local g = Instance.new("UIGradient")
		g.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, GOLD),
			ColorSequenceKeypoint.new(0.33, PINK),
			ColorSequenceKeypoint.new(0.66, CYAN),
			ColorSequenceKeypoint.new(1, GOLD),
		})
		g.Parent = stroke
		loop(g, TweenInfo.new(3, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1), { Rotation = 360 })
	end

	local layer = Instance.new("Frame")
	layer.Name = "FloatingFX"
	layer.Size = UDim2.fromScale(1, 1)
	layer.BackgroundTransparency = 1
	layer.ClipsDescendants = true
	layer.ZIndex = 1
	layer.Parent = panel

	local rng = Random.new()
	local colors = { GOLD, PINK, CYAN }
	for i = 1, 18 do
		local x = rng:NextNumber(0.03, 0.97)
		local s = sparkle(layer, UDim2.fromScale(x, 1.08), rng:NextInteger(12, 28), colors[i % 3 + 1], rng:NextNumber(0, 1), 1)
		local info = TweenInfo.new(rng:NextNumber(4, 8), Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1, false, rng:NextNumber(0, 3))
		loop(s, info, { Position = UDim2.fromScale(x + rng:NextNumber(-0.08, 0.08), -0.08) })
	end
end

-- Panel meluncur masuk saat dibuka (tidak memakai UIScale karena sudah dipakai ResponsiveUI)
function ShopVFX.open(panel: GuiObject)
	panel.Position = UDim2.new(0.5, 0, 0.5, 40)
	TweenService:Create(panel, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Position = UDim2.fromScale(0.5, 0.5) }):Play()
end

return ShopVFX
