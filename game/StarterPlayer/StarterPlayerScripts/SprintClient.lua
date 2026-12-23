---------------------------------------------------------------------
-- SprintClient
-- Input sprint + bar stamina.
--   PC      : tahan Shift kiri
--   Gamepad : tahan L3 (tekan stick kiri)
--   HP      : tombol "Sprint" di layar (ketuk untuk nyala/mati)
-- Server yang menentukan hasilnya (lihat SprintService).
---------------------------------------------------------------------
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ContextActionService = game:GetService("ContextActionService")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local sprintRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Sprint")
local UIStyle = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UIStyle"))

local UserInputService = game:GetService("UserInputService")
local GOLD = Color3.fromRGB(255, 205, 70)

---------------------------------------------------------------------
-- Bar stamina (muncul hanya saat sprint / belum penuh)
---------------------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "SprintHUD"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

local staminaBar = UIStyle.bar(gui, {
	Name = "StaminaBar",
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -96),
	Size = UDim2.fromOffset(240, 18),
	Color = GOLD,
	Visible = false,
})
local barBg = staminaBar.Root
barBg.Name = "StaminaBar"

-- Bar stamina ditaruh di atas bar perintah (ArmyClient mengisi attribute CommandBarTop)
local STAMINA_GAP = 12
local function placeStaminaBar()
	if UserInputService.TouchEnabled then
		return -- HP: diatur ResponsiveUI (di atas tombol Sprint)
	end
	local top = player:GetAttribute("CommandBarTop") or 154
	barBg.Position = UDim2.new(0.5, 0, 1, -(top + STAMINA_GAP))
end
player:GetAttributeChangedSignal("CommandBarTop"):Connect(placeStaminaBar)
placeStaminaBar()
local fill = staminaBar.Fill

local function refreshBar()
	local max = math.max(player:GetAttribute("MaxStamina") or 100, 1)
	local cur = player:GetAttribute("Stamina") or max
	local ratio = math.clamp(cur / max, 0, 1)
	local sprinting = player:GetAttribute("Sprinting") == true

	barBg.Visible = sprinting or ratio < 0.999
	TweenService:Create(fill, TweenInfo.new(0.1), {
		Size = UDim2.fromScale(ratio, 1),
		BackgroundColor3 = (ratio < 0.2) and Color3.fromRGB(225, 80, 70) or GOLD,
	}):Play()
end
for _, attr in { "Stamina", "MaxStamina", "Sprinting" } do
	player:GetAttributeChangedSignal(attr):Connect(refreshBar)
end
refreshBar()

---------------------------------------------------------------------
-- Input
---------------------------------------------------------------------
local function onSprintAction(_, state: Enum.UserInputState, input: InputObject)
	if input.UserInputType == Enum.UserInputType.Touch then
		-- HP: ketuk = nyala/mati (tangan kanan sudah dipakai untuk serang)
		if state == Enum.UserInputState.Begin then
			sprintRemote:FireServer(player:GetAttribute("Sprinting") ~= true)
		end
	else
		-- Keyboard / gamepad: tahan
		sprintRemote:FireServer(state == Enum.UserInputState.Begin)
	end
	return Enum.ContextActionResult.Sink
end

-- Prioritas tinggi supaya Shift tidak memicu Shift Lock bawaan Roblox
ContextActionService:BindActionAtPriority(
	"Sprint",
	onSprintAction,
	true,
	Enum.ContextActionPriority.High.Value,
	Enum.KeyCode.LeftShift,
	Enum.KeyCode.ButtonL3
)
ContextActionService:SetTitle("Sprint", "Sprint")
ContextActionService:SetPosition("Sprint", UDim2.new(1, -150, 1, -236)) -- di atas tombol Attack
UIStyle.styleActionButton("Sprint", UIStyle.Colors.Orange)

-- Tombol sprint di HP menyala saat aktif
local function refreshButton()
	local btn = ContextActionService:GetButton("Sprint")
	if btn then
		btn.BackgroundColor3 = (player:GetAttribute("Sprinting") == true) and UIStyle.Colors.Yellow or UIStyle.Colors.Orange
	end
end
player:GetAttributeChangedSignal("Sprinting"):Connect(refreshButton)

---------------------------------------------------------------------
-- Efek: FOV melebar saat sprint
---------------------------------------------------------------------
local baseFov = (workspace.CurrentCamera and workspace.CurrentCamera.FieldOfView) or 70
player:GetAttributeChangedSignal("Sprinting"):Connect(function()
	local cam = workspace.CurrentCamera
	if not cam then
		return
	end
	local sprinting = player:GetAttribute("Sprinting") == true
	TweenService:Create(cam, TweenInfo.new(0.25, Enum.EasingStyle.Quad), {
		FieldOfView = baseFov + (sprinting and 8 or 0),
	}):Play()
end)
