local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")
local UIStyle = require(Shared:WaitForChild("UIStyle"))
local Sidebar = require(Shared:WaitForChild("Sidebar"))

-- Baris Sidebar di bawah counter Monster
local goldSecRow = Sidebar.row({
	Name = "GoldPerSecond",
	LayoutOrder = Sidebar.Order.GoldPerSec,
	Icon = { Image = "rbxassetid://77997161798846" },
	Text = "",
	TextSize = 16,
	TextColor = UIStyle.Colors.Yellow,
	Tip = "",
})
local label = goldSecRow.Label

local function format(n: number): string
	if n >= 1e6 then
		return ("%.1fM"):format(n / 1e6)
	elseif n >= 1e3 then
		return ("%.1fK"):format(n / 1e3)
	end
	return ("%.1f"):format(n)
end

local function refresh()
	local txt = ("+%s Gold / detik"):format(format(player:GetAttribute("GoldPerSecond") or 0))
	label.Text = txt
	goldSecRow.SetTip(txt)
end
player:GetAttributeChangedSignal("GoldPerSecond"):Connect(refresh)
refresh()
