local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local UIStyle = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UIStyle"))

local gui = Instance.new("ScreenGui")
gui.Name = "EconomyHUD"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

-- Di bawah counter Monster
local pill = UIStyle.pill(gui, {
	Name = "GoldPerSecond",
	Position = UDim2.fromOffset(16, 238),
	Size = UDim2.fromOffset(250, 28),
	Text = "",
	TextSize = 16,
	TextColor = UIStyle.Colors.Yellow,
})
local label = pill.Label

local function format(n: number): string
	if n >= 1e6 then
		return ("%.1fM"):format(n / 1e6)
	elseif n >= 1e3 then
		return ("%.1fK"):format(n / 1e3)
	end
	return ("%.1f"):format(n)
end

local function refresh()
	label.Text = ("+%s Gold / detik"):format(format(player:GetAttribute("GoldPerSecond") or 0))
end
player:GetAttributeChangedSignal("GoldPerSecond"):Connect(refresh)
refresh()
