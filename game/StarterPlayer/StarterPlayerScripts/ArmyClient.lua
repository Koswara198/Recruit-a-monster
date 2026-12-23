---------------------------------------------------------------------
-- ArmyClient
-- Bar perintah pasukan (Follow / Attack / Defend / Hold).
-- Daftar & pengelolaan monster (pasang/lepas pasukan, jual, koleksi) sekarang ada di Backpack
-- (BackpackClient). Hotkey perintah: Z / X / C / V (tombol angka 1-9 dipakai hotbar).
---------------------------------------------------------------------
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local actionRemote = remotes:WaitForChild("ArmyAction")
local syncRemote = remotes:WaitForChild("ArmySync")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local UIStyle = require(Shared:WaitForChild("UIStyle"))
local C = UIStyle.Colors

local command = "Follow"
local gotFirstSync = false

local gui = Instance.new("ScreenGui")
gui.Name = "ArmyHUD"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

---------------------------------------------------------------------
-- Bar perintah (di atas hotbar)
---------------------------------------------------------------------
local COMMANDS = {
	{ Name = "Follow", Label = "Follow", Key = Enum.KeyCode.Z, KeyText = "Z" },
	{ Name = "Attack", Label = "Attack", Key = Enum.KeyCode.X, KeyText = "X" },
	{ Name = "Defend", Label = "Defend", Key = Enum.KeyCode.C, KeyText = "C" },
	{ Name = "Hold", Label = "Hold", Key = Enum.KeyCode.V, KeyText = "V" },
}

local bar = Instance.new("Frame")
bar.Name = "CommandBar"
bar.AnchorPoint = Vector2.new(0.5, 1)
bar.Position = UDim2.new(0.5, 0, 1, -120)
bar.Size = UDim2.fromOffset(6 * 2 + 4 * 80 + 3 * 12, 54)
bar.BackgroundColor3 = C.Dark
bar.BorderSizePixel = 0
bar.Parent = gui
UIStyle.corner(bar, 16)
UIStyle.outline(bar, 3)

local cmdButtons = {}

local function getAimPoint(): Vector3?
	local cam = workspace.CurrentCamera
	if not cam then
		return nil
	end
	local screen = UserInputService.MouseEnabled and UserInputService:GetMouseLocation() or (cam.ViewportSize / 2)
	local ray = cam:ViewportPointToRay(screen.X, screen.Y)

	local ignore = {}
	if player.Character then
		table.insert(ignore, player.Character)
	end
	local army = workspace:FindFirstChild("Army")
	if army then
		table.insert(ignore, army)
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore

	local result = workspace:Raycast(ray.Origin, ray.Direction * 400, params)
	return result and result.Position or nil
end

local function sendCommand(name: string)
	if name == "Attack" then
		actionRemote:FireServer("Command", "Attack", getAimPoint())
	else
		actionRemote:FireServer("Command", name)
	end
end

for i, c in COMMANDS do
	local b = UIStyle.button(bar, {
		Name = c.Name,
		Position = UDim2.fromOffset(6 + (i - 1) * 92, 6),
		Size = UDim2.fromOffset(80, 42),
		Color = C.Gray,
		TextSize = 14,
		Text = ("[%s] %s"):format(c.KeyText, c.Label),
		Radius = 12,
	})
	b.Activated:Connect(function()
		sendCommand(c.Name)
	end)
	cmdButtons[c.Name] = b
end

local function refreshCommands()
	for name, b in cmdButtons do
		b.BackgroundColor3 = (name == command) and C.Blue or C.Gray
	end
end
refreshCommands()

-- Di layar pendek (HP): bar perintah dikecilkan (mengikuti hotbar yang kecil) dan disembunyikan
-- saat Backpack terbuka supaya tidak menutupi tombol di panel Backpack.
-- Bar perintah ditempatkan relatif ke posisi hotbar yang SEBENARNYA di layar (bukan angka tetap),
-- karena hotbar dan bar perintah punya skala UI berbeda di HP (hotbar di-fit ke layar, bar ikut skala HUD).
local HOTBAR_GAP = 14 -- jarak bersih hotbar -> bar perintah (pixel layar)
local hookedHotbar: GuiObject? = nil
local applyBarLayout -- forward declaration

local function findHotbar(): GuiObject?
	local bp = player:WaitForChild("PlayerGui"):FindFirstChild("BackpackHUD")
	local hb = bp and bp:FindFirstChild("Hotbar", true)
	if hb and hb:IsA("GuiObject") then
		if hb ~= hookedHotbar then
			hookedHotbar = hb
			hb:GetPropertyChangedSignal("AbsolutePosition"):Connect(function()
				applyBarLayout()
			end)
			hb:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
				applyBarLayout()
			end)
		end
		return hb
	end
	return nil
end

-- Total skala UIScale dari induk bar sampai ScreenGui
local function parentScale(): number
	local k = 1
	local p: Instance? = bar.Parent
	while p and p ~= gui and not p:IsA("PlayerGui") do
		local sc = p:FindFirstChildOfClass("UIScale")
		if sc then
			k *= sc.Scale
		end
		p = p.Parent
	end
	return math.max(k, 0.01)
end

function applyBarLayout()
	local h = gui.AbsoluteSize.Y
	local compact = h > 0 and h < 500
	local bw, bh, gap, pad = 80, 42, 12, 6
	if compact then
		bw, bh, gap, pad = 62, 28, 6, 4
	end
	bar.Size = UDim2.fromOffset(pad * 2 + 4 * bw + 3 * gap, bh + pad * 2)
	-- Jarak bawah bar perintah: PC 100 (hotbar atas = 82, jadi ada jarak 18), HP 72
	local bottomOff = compact and 80 or 100
	local hb = findHotbar()
	if hb and hb.AbsoluteSize.Y > 0 and gui.AbsoluteSize.Y > 0 then
		local guiBottom = gui.AbsolutePosition.Y + gui.AbsoluteSize.Y
		local screenOff = (guiBottom - hb.AbsolutePosition.Y) + HOTBAR_GAP -- pixel layar dari dasar ke bawah bar
		bottomOff = math.floor(screenOff / parentScale() + 0.5)
	end
	bar.Position = UDim2.new(0.5, 0, 1, -bottomOff)
	-- Dibaca SprintClient untuk menaruh bar stamina tepat di atas bar perintah
	player:SetAttribute("CommandBarTop", bottomOff + bh + pad * 2)
	for i, c in COMMANDS do
		local b = cmdButtons[c.Name]
		b.Position = UDim2.fromOffset(pad + (i - 1) * (bw + gap), pad)
		b.Size = UDim2.fromOffset(bw, bh)
		b.TextSize = compact and 11 or 14
		b.Text = UserInputService.KeyboardEnabled and ("[%s] %s"):format(c.KeyText, c.Label) or c.Label
	end
	bar.Visible = player:GetAttribute("MenuOpen") ~= true
end
applyBarLayout()
gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(applyBarLayout)
-- Hotbar & ResponsiveUI dibuat belakangan: hitung ulang beberapa kali di awal
task.spawn(function()
	for _ = 1, 20 do
		task.wait(1)
		applyBarLayout()
	end
end)
player:GetAttributeChangedSignal("MenuOpen"):Connect(applyBarLayout)

---------------------------------------------------------------------
-- Sinkronisasi dari server (perintah aktif)
---------------------------------------------------------------------
syncRemote.OnClientEvent:Connect(function(payload)
	if type(payload) ~= "table" then
		return
	end
	gotFirstSync = true
	command = payload.Command or "Follow"
	refreshCommands()
end)

task.spawn(function()
	for _ = 1, 5 do
		task.wait(2)
		if gotFirstSync then
			return
		end
		actionRemote:FireServer("Sync")
	end
end)

---------------------------------------------------------------------
-- Hotkey (PC)
---------------------------------------------------------------------
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	for _, c in COMMANDS do
		if input.KeyCode == c.Key then
			sendCommand(c.Name)
			return
		end
	end
end)
