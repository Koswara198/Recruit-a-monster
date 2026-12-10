local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")
local UIStyle = require(Shared:WaitForChild("UIStyle"))
local C = UIStyle.Colors

local function fmt(n: number): string
	n = math.floor(n)
	if n >= 1e9 then
		return ("%.2fB"):format(n / 1e9)
	elseif n >= 1e6 then
		return ("%.2fM"):format(n / 1e6)
	end
	local out = tostring(n):reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

local gui = Instance.new("ScreenGui")
gui.Name = "HUD"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

---------------------------------------------------------------------
-- Kolom kiri atas: Gold, HP, Plot (Monster & Gold/detik ada di RecruitClient / EconomyClient)
---------------------------------------------------------------------
local goldPill = UIStyle.pill(gui, {
	Name = "GoldPill",
	Position = UDim2.fromOffset(16, 16),
	Size = UDim2.fromOffset(250, 42),
	Icon = "coin",
	Text = "0",
	TextSize = 24,
	TextColor = C.Yellow,
})
local goldLabel = goldPill.Label

local hp = UIStyle.bar(gui, {
	Name = "HPBar",
	Position = UDim2.fromOffset(16, 118),
	Size = UDim2.fromOffset(250, 28),
	Color = C.Green,
	WithText = true,
	TextSize = 15,
})
local hpFill, hpText = hp.Fill, hp.Text

local plotPill = UIStyle.pill(gui, {
	Name = "PlotPill",
	Position = UDim2.fromOffset(16, 158),
	Size = UDim2.fromOffset(250, 28),
	Text = "Plot Lv 1",
	TextSize = 16,
})
local infoLabel = plotPill.Label

-- Diamond (currency baru) tepat di bawah Gold
local diamondPill = UIStyle.pill(gui, {
	Name = "DiamondPill",
	Position = UDim2.fromOffset(16, 70),
	Size = UDim2.fromOffset(250, 36),
	Icon = "gem",
	Text = "0",
	TextSize = 22,
	TextColor = C.Cyan,
})
local diamondLabel = diamondPill.Label
local function refreshDiamonds()
	diamondLabel.Text = fmt(player:GetAttribute("Diamonds") or 0)
end
player:GetAttributeChangedSignal("Diamonds"):Connect(refreshDiamonds)
refreshDiamonds()

---------------------------------------------------------------------
-- Gold beranimasi
---------------------------------------------------------------------
local shownGold = Instance.new("NumberValue")
shownGold.Value = player:GetAttribute("Gold") or 0
shownGold.Changed:Connect(function(v)
	goldLabel.Text = fmt(v)
end)
goldLabel.Text = fmt(shownGold.Value)

player:GetAttributeChangedSignal("Gold"):Connect(function()
	local target = player:GetAttribute("Gold") or 0
	TweenService:Create(shownGold, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Value = target }):Play()
end)

---------------------------------------------------------------------
-- Teks plot
---------------------------------------------------------------------
local function refreshText()
	infoLabel.Text = ("Plot Lv %d"):format(player:GetAttribute("PlotLevel") or 1)
end
player:GetAttributeChangedSignal("PlotLevel"):Connect(refreshText)
refreshText()

---------------------------------------------------------------------
-- Bar HP
---------------------------------------------------------------------
local connections = {}
local function bindCharacter(char: Model)
	for _, c in connections do
		c:Disconnect()
	end
	table.clear(connections)

	local hum = char:WaitForChild("Humanoid") :: Humanoid
	local function refresh()
		local ratio = math.clamp(hum.Health / math.max(hum.MaxHealth, 1), 0, 1)
		TweenService:Create(hpFill, TweenInfo.new(0.15), {
			Size = UDim2.fromScale(ratio, 1),
			BackgroundColor3 = C.Red:Lerp(C.Green, ratio),
		}):Play()
		hpFill.Visible = ratio > 0.001
		hpText.Text = ("HP  %d / %d"):format(math.ceil(hum.Health), hum.MaxHealth)
	end
	table.insert(connections, hum.HealthChanged:Connect(refresh))
	table.insert(connections, hum:GetPropertyChangedSignal("MaxHealth"):Connect(refresh))
	refresh()
end
player.CharacterAdded:Connect(bindCharacter)
if player.Character then
	task.spawn(bindCharacter, player.Character)
end
