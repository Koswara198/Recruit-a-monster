local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")
local UIStyle = require(Shared:WaitForChild("UIStyle"))
local Sidebar = require(Shared:WaitForChild("Sidebar"))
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

---------------------------------------------------------------------
-- Kolom kiri kini ditampung Sidebar (bisa dilipat jadi ikon saja):
-- Gold, Diamond, HP, Plot Level (ikon + badge)
---------------------------------------------------------------------
local goldRow = Sidebar.row({
	Name = "Gold",
	LayoutOrder = Sidebar.Order.Gold,
	Icon = "coin",
	Text = "0",
	TextSize = 22,
	TextColor = C.Yellow,
	Tip = "Gold",
})
local goldLabel = goldRow.Label

local diamondRow = Sidebar.row({
	Name = "Diamond",
	LayoutOrder = Sidebar.Order.Diamond,
	Icon = "gem",
	Text = "0",
	TextSize = 20,
	TextColor = C.Cyan,
	Tip = "Diamond",
})
local diamondLabel = diamondRow.Label

local hpRow = Sidebar.row({
	Name = "HP",
	LayoutOrder = Sidebar.Order.HP,
	Icon = { Text = "❤" },
	NoLabel = true,
	Tip = "HP",
})
local hp = UIStyle.bar(hpRow.Content, {
	Name = "HPBar",
	Size = UDim2.fromScale(1, 1),
	Color = C.Green,
	WithText = true,
	TextSize = 14,
})
local hpFill, hpText = hp.Fill, hp.Text

local function refreshDiamonds()
	local txt = fmt(player:GetAttribute("Diamonds") or 0)
	diamondLabel.Text = txt
	diamondRow.SetTip("Diamond: " .. txt)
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
	goldRow.SetTip("Gold: " .. fmt(v))
end)
goldLabel.Text = fmt(shownGold.Value)
goldRow.SetTip("Gold: " .. fmt(shownGold.Value))

player:GetAttributeChangedSignal("Gold"):Connect(function()
	local target = player:GetAttribute("Gold") or 0
	TweenService:Create(shownGold, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Value = target }):Play()
end)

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
		hpRow.SetTip(("HP %d / %d"):format(math.ceil(hum.Health), hum.MaxHealth))
	end
	table.insert(connections, hum.HealthChanged:Connect(refresh))
	table.insert(connections, hum:GetPropertyChangedSignal("MaxHealth"):Connect(refresh))
	refresh()
end
player.CharacterAdded:Connect(bindCharacter)
if player.Character then
	task.spawn(bindCharacter, player.Character)
end
