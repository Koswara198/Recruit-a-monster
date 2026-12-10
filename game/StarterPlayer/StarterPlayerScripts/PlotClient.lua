local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local notifyRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Notify")
local UIStyle = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UIStyle"))

local gui = Instance.new("ScreenGui")
gui.Name = "MainHUD"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

-- (Info Gold & Plot Level kini ditampilkan oleh HUDClient)

---------------------------------------------------------------------
-- Toast notifikasi
---------------------------------------------------------------------
local toastPill = UIStyle.pill(gui, {
	Name = "Toast",
	Position = UDim2.new(0.5, -190, 0, -80),
	Size = UDim2.fromOffset(380, 48),
	Text = "",
	TextSize = 18,
	Visible = false,
})
local toast = toastPill.Root
local toastLabel = toastPill.Label
toastLabel.TextScaled = true
local cap = Instance.new("UITextSizeConstraint")
cap.MaxTextSize = 20
cap.MinTextSize = 8
cap.Parent = toastLabel

local SHOWN = UDim2.new(0.5, -190, 0, 16)
local HIDDEN = UDim2.new(0.5, -190, 0, -80)

local showId = 0
notifyRemote.OnClientEvent:Connect(function(message: string, isError: boolean)
	showId += 1
	local myId = showId
	toastLabel.Text = message
	toastLabel.TextColor3 = isError and Color3.fromRGB(255, 130, 120) or Color3.fromRGB(140, 255, 160)
	toast.Visible = true
	TweenService:Create(toast, TweenInfo.new(0.25, Enum.EasingStyle.Back), { Position = SHOWN }):Play()
	task.delay(2.5, function()
		if myId == showId then
			TweenService:Create(toast, TweenInfo.new(0.25), { Position = HIDDEN }):Play()
			task.delay(0.3, function()
				if myId == showId then
					toast.Visible = false
				end
			end)
		end
	end)
end)
