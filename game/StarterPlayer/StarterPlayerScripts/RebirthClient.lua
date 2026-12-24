---------------------------------------------------------------------
-- RebirthClient
-- Tombol "Rebirth" di sisi KANAN layar + panel Rebirth. Client hanya menampilkan dan mengirim
-- permintaan "Do"; server yang memeriksa Gold dan menjalankan reset.
---------------------------------------------------------------------
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local actionRemote = remotes:WaitForChild("RebirthAction")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local RebirthConfig = require(Shared:WaitForChild("RebirthConfig"))
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local UIStyle = require(Shared:WaitForChild("UIStyle"))
local C = UIStyle.Colors

local CARD_BG = Color3.fromRGB(236, 239, 252)

local function fmt(n: number): string
	local s = tostring(math.floor(n))
	local formatted = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (formatted:gsub("^,", ""))
end

local function trim(x: number): string -- 1.25 -> "1.25", 2 -> "2"
	return string.format("%g", math.floor(x * 100 + 0.5) / 100)
end

local gui = Instance.new("ScreenGui")
gui.Name = "RebirthHUD"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

---------------------------------------------------------------------
-- Tombol di sisi kanan layar
---------------------------------------------------------------------
local openBtn = UIStyle.button(gui, {
	Name = "RebirthOpen",
	Text = "       Rebirth",
	Color = C.Orange,
	TextSize = 20,
	AnchorPoint = Vector2.new(1, 0.5),
	Position = UDim2.new(1, -14, 0.5, 0),
	Size = UDim2.fromOffset(150, 50),
})

local rebirthIcon = Instance.new("ImageLabel")
rebirthIcon.Name = "Icon"
rebirthIcon.BackgroundTransparency = 1
rebirthIcon.AnchorPoint = Vector2.new(0, 0.5)
rebirthIcon.Position = UDim2.new(0, 6, 0.5, 0)
rebirthIcon.Size = UDim2.fromOffset(44, 44)
rebirthIcon.ScaleType = Enum.ScaleType.Fit
rebirthIcon.Image = "rbxassetid://124324773171962"
rebirthIcon.ZIndex = 4
rebirthIcon.Parent = openBtn

-- Lencana "!" muncul saat Gold sudah cukup untuk Rebirth
local badge = Instance.new("Frame")
badge.Name = "ReadyBadge"
badge.AnchorPoint = Vector2.new(0.5, 0.5)
badge.Position = UDim2.new(0, 6, 0, 4)
badge.Size = UDim2.fromOffset(24, 24)
badge.BackgroundColor3 = C.Green
badge.BorderSizePixel = 0
badge.Visible = false
badge.ZIndex = 5
badge.Parent = openBtn
UIStyle.corner(badge, 1000)
UIStyle.outline(badge, 2.5)
local badgeText = UIStyle.label(badge, { Text = "!", TextSize = 16, AlignX = Enum.TextXAlignment.Center, Stroke = 2 })
badgeText.ZIndex = 6

---------------------------------------------------------------------
-- Panel
---------------------------------------------------------------------
local panel = UIStyle.panel(gui, {
	Name = "RebirthPanel",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(500, 450),
	Visible = false,
})

UIStyle.title(panel, "Rebirth", {
	Position = UDim2.fromOffset(20, 10),
	Size = UDim2.fromOffset(200, 40),
})

local setOpen -- forward declaration
UIStyle.closeButton(panel, function()
	setOpen(false)
end)

local countLabel = UIStyle.label(panel, {
	Position = UDim2.fromOffset(0, 58), Size = UDim2.new(1, 0, 0, 30),
	TextSize = 22, Color = C.Ink, NoStroke = true, AlignX = Enum.TextXAlignment.Center,
})

local function card(x: number, heading: string)
	local f = Instance.new("Frame")
	f.Position = UDim2.fromOffset(x, 94)
	f.Size = UDim2.fromOffset(210, 108)
	f.BackgroundColor3 = CARD_BG
	f.BorderSizePixel = 0
	f.Parent = panel
	UIStyle.corner(f, 12)
	UIStyle.outline(f, 2.5)
	UIStyle.label(f, {
		Text = heading, TextSize = 15, Color = C.Ink, NoStroke = true,
		Position = UDim2.fromOffset(0, 8), Size = UDim2.new(1, 0, 0, 20), AlignX = Enum.TextXAlignment.Center,
	})
	local goldL = UIStyle.label(f, {
		Position = UDim2.fromOffset(0, 36), Size = UDim2.new(1, 0, 0, 28),
		TextSize = 22, Color = C.Yellow, AlignX = Enum.TextXAlignment.Center,
	})
	local recruitL = UIStyle.label(f, {
		Position = UDim2.fromOffset(0, 68), Size = UDim2.new(1, 0, 0, 28),
		TextSize = 20, Color = C.Purple, AlignX = Enum.TextXAlignment.Center,
	})
	return goldL, recruitL
end
local nowGold, nowRecruit = card(24, "Bonus sekarang")
local nextGold, nextRecruit = card(266, "Setelah Rebirth")
UIStyle.label(panel, {
	Text = "➜", TextSize = 26, Color = C.Ink, NoStroke = true,
	Position = UDim2.fromOffset(234, 128), Size = UDim2.fromOffset(32, 40), AlignX = Enum.TextXAlignment.Center,
})

local costLabel = UIStyle.label(panel, {
	Position = UDim2.fromOffset(0, 212), Size = UDim2.new(1, 0, 0, 24),
	TextSize = 17, Color = C.Ink, NoStroke = true, AlignX = Enum.TextXAlignment.Center,
})

local barBg = Instance.new("Frame")
barBg.Position = UDim2.fromOffset(24, 242)
barBg.Size = UDim2.fromOffset(452, 26)
barBg.BackgroundColor3 = C.Gray
barBg.BorderSizePixel = 0
barBg.ClipsDescendants = true
barBg.Parent = panel
UIStyle.corner(barBg, 13)
UIStyle.outline(barBg, 2.5)
local barFill = Instance.new("Frame")
barFill.Size = UDim2.fromScale(0, 1)
barFill.BackgroundColor3 = C.Yellow
barFill.BorderSizePixel = 0
barFill.Parent = barBg
UIStyle.corner(barFill, 13)
UIStyle.shade(barFill)
local barText = UIStyle.label(barBg, { TextSize = 15, AlignX = Enum.TextXAlignment.Center, Stroke = 2 })
barText.ZIndex = 3

UIStyle.label(panel, {
	Text = ("Direset: Gold kembali ke %s.\nTetap: monster, skill, plot, Diamond, dan semua bonus Rebirth.\nBonus Rebirth bersifat permanen."):format(fmt(GameConfig.Defaults.Gold)),
	Position = UDim2.fromOffset(24, 278), Size = UDim2.fromOffset(452, 66),
	TextSize = 15, Color = C.Ink, NoStroke = true, Wrap = true, AlignY = Enum.TextYAlignment.Top,
})

local resultLabel = UIStyle.label(panel, {
	Position = UDim2.fromOffset(0, 352), Size = UDim2.new(1, 0, 0, 24),
	TextSize = 18, Color = C.Green, AlignX = Enum.TextXAlignment.Center,
})

local rebirthBtn = UIStyle.button(panel, {
	Text = "REBIRTH",
	Color = C.Gray,
	TextSize = 26,
	Position = UDim2.fromOffset(100, 384),
	Size = UDim2.fromOffset(300, 52),
})

---------------------------------------------------------------------
-- Tampilan
---------------------------------------------------------------------
local confirming = false
local confirmToken = 0
local lastCount: number? = nil

local function state()
	local n = player:GetAttribute("Rebirths") or 0
	local gold = player:GetAttribute("Gold") or 0
	return n, gold, RebirthConfig.Cost(n)
end

local function updateBadge()
	local _, gold, cost = state()
	badge.Visible = gold >= cost
end

local function render()
	local n, gold, cost = state()
	local ready = gold >= cost
	badge.Visible = ready
	if not panel.Visible then
		return
	end
	countLabel.Text = ("Rebirth saat ini: %d"):format(n)
	nowGold.Text = ("Gold ×%s"):format(trim(RebirthConfig.GoldMult(n)))
	nowRecruit.Text = ("Rekrut +%s%%"):format(trim((RebirthConfig.RecruitMult(n) - 1) * 100))
	nextGold.Text = ("Gold ×%s"):format(trim(RebirthConfig.GoldMult(n + 1)))
	nextRecruit.Text = ("Rekrut +%s%%"):format(trim((RebirthConfig.RecruitMult(n + 1) - 1) * 100))
	costLabel.Text = ("Syarat: %s Gold"):format(fmt(cost))
	barFill.Size = UDim2.fromScale(math.clamp(gold / cost, 0, 1), 1)
	barText.Text = ("%s / %s"):format(fmt(gold), fmt(cost))
	rebirthBtn.BackgroundColor3 = ready and (confirming and C.Red or C.Green) or C.Gray
	rebirthBtn.Text = not ready and "Gold belum cukup" or (confirming and "Yakin? Tekan lagi" or "REBIRTH")
	rebirthBtn.TextSize = (not ready) and 20 or 26
end

function setOpen(open: boolean)
	panel.Visible = open
	confirming = false
	confirmToken += 1
	if open then
		resultLabel.Text = ""
		render()
	end
end

openBtn.Activated:Connect(function()
	setOpen(not panel.Visible)
end)

rebirthBtn.Activated:Connect(function()
	local _, gold, cost = state()
	if gold < cost then
		return
	end
	if not confirming then
		confirming = true
		confirmToken += 1
		local token = confirmToken
		render()
		task.delay(4, function() -- konfirmasi hangus kalau tidak ditekan lagi
			if confirming and confirmToken == token then
				confirming = false
				render()
			end
		end)
		return
	end
	confirming = false
	confirmToken += 1
	actionRemote:FireServer("Do")
	render()
end)

-- Efek saat Rebirth berhasil
local function celebrate()
	local flash = Instance.new("Frame")
	flash.Size = UDim2.fromScale(1, 1)
	flash.BackgroundColor3 = Color3.new(1, 1, 1)
	flash.BorderSizePixel = 0
	flash.ZIndex = 100
	flash.Parent = gui
	local tw = TweenService:Create(flash, TweenInfo.new(0.9, Enum.EasingStyle.Quad), { BackgroundTransparency = 1 })
	tw.Completed:Once(function()
		flash:Destroy()
	end)
	tw:Play()
	resultLabel.Text = "✨ Rebirth berhasil! Bonus permanen naik."
	task.delay(4, function()
		if resultLabel.Text ~= "" then
			resultLabel.Text = ""
		end
	end)
end

player:GetAttributeChangedSignal("Gold"):Connect(function()
	if panel.Visible then
		render()
	else
		updateBadge()
	end
end)
player:GetAttributeChangedSignal("Rebirths"):Connect(function()
	local n = player:GetAttribute("Rebirths") or 0
	if lastCount ~= nil and n > lastCount then
		celebrate()
	end
	lastCount = n
	render()
end)
lastCount = player:GetAttribute("Rebirths")
updateBadge()
