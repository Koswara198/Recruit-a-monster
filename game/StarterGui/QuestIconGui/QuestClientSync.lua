local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer
local gui = script.Parent
local holder = gui:WaitForChild("QuestIconHolder", 5)
local badge = holder and holder:WaitForChild("UnreadBadge", 5)
local badgeText = badge and badge:FindFirstChildOfClass("TextLabel")
local panel = gui:WaitForChild("QuestPanel", 5)
local header = panel and panel:WaitForChild("QuestHeader", 5)
local timerLbl = header and header:FindFirstChild("ResetTimerLabel")
-- di atas HUD/menu lain (menu = 5)
gui.DisplayOrder = 8
if panel then panel.Active = true end

-- Ikon quest ditempel di kanan tombol lipat sidebar (kiri atas), ikut skala HUD.
-- Pojok kanan atas tertutup player list bawaan Roblox sehingga tidak bisa ditekan.
if holder then
	task.spawn(function()
		local hud = player:WaitForChild("PlayerGui"):WaitForChild("SidebarHUD", 15)
		local toggle = hud and hud:FindFirstChild("Toggle", true)
		if not toggle then return end
		holder.AnchorPoint = Vector2.new(0, 0)
		holder.Position = UDim2.new(1, 10, 0, 0)
		holder.Size = UDim2.fromOffset(46, 46)
		holder.ZIndex = 5
		holder.Parent = toggle
	end)
end

local closeBtn = header and header:FindFirstChild("CloseBtn")
local toastLbl = panel and panel:FindFirstChild("ClaimToast")
local scroll = panel and panel:WaitForChild("QuestScroll", 5)
local streakBtn = panel and panel:WaitForChild("StreakClaimBtn", 5)
local uiScale = panel and panel:FindFirstChildOfClass("UIScale")

local remotes = ReplicatedStorage:WaitForChild("QuestRemotes", 5)
local syncRemote = remotes and remotes:WaitForChild("QuestSync", 5)
local claimRemote = remotes and remotes:WaitForChild("QuestClaimRequest", 5)
local claimStreakRemote = remotes and remotes:WaitForChild("QuestClaimStreakRequest", 5)

local function updateResponsiveLayout()
	if not panel or not uiScale then return end
	local cam = workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
	local compact = vp.Y < 500 or vp.X < 800
	uiScale.Scale = if compact then 0.8 else 1
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, 0.5) -- tengah: tidak tertutup player list
	panel.Size = UDim2.fromOffset(310, math.clamp(vp.Y * 0.62 / uiScale.Scale, 220, 380))
end

updateResponsiveLayout()
workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(updateResponsiveLayout)
if workspace.CurrentCamera then
	workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateResponsiveLayout)
end

-- label contoh lama di panel tidak dipakai
if panel then
	for _, child in panel:GetChildren() do
		if child:IsA("TextLabel") and child.Name == "TextLabel" then
			child.Visible = false
		end
	end
end
if scroll then
	local layout = scroll:FindFirstChildOfClass("UIListLayout") or Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 4)
	layout.Parent = scroll
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.CanvasSize = UDim2.new()
end

local function setOpen(open: boolean)
	if not panel then return end
	panel.Visible = open
	if open then
		if badge then badge.Visible = false end
		if syncRemote then syncRemote:FireServer() end
	end
end

local questButton = holder and holder:FindFirstChild("QuestButton")
if questButton and questButton:IsA("GuiButton") then
	questButton.Activated:Connect(function()
		setOpen(not (panel and panel.Visible))
	end)
end

if closeBtn and closeBtn:IsA("GuiButton") and panel then
	closeBtn.MouseButton1Click:Connect(function()
		panel.Visible = false
	end)
end

local toastToken = 0
local function showToast(msg: string)
	if not toastLbl or not toastLbl:IsA("TextLabel") then return end
	toastToken += 1
	local myToken = toastToken
	toastLbl.Text = msg
	toastLbl.Visible = true
	toastLbl.BackgroundTransparency = 0.15
	toastLbl.TextTransparency = 0
	task.delay(2.2, function()
		if toastToken ~= myToken then return end
		local tw = TweenService:Create(toastLbl, TweenInfo.new(0.35), {
			BackgroundTransparency = 1,
			TextTransparency = 1,
		})
		tw:Play()
		tw.Completed:Connect(function()
			if toastToken == myToken then
				toastLbl.Visible = false
			end
		end)
	end)
end

local function formatTimers()
	if not timerLbl or not timerLbl:IsA("TextLabel") then return end
	local now = os.time()
	local daySec = 86400
	local weekSec = 7 * daySec
	local remDay = daySec - (now % daySec)
	local remWeek = weekSec - (now % weekSec)

	local dh = math.floor(remDay / 3600)
	local dm = math.floor((remDay % 3600) / 60)
	local ds = remDay % 60

	local wd = math.floor(remWeek / daySec)
	local wh = math.floor((remWeek % daySec) / 3600)

	timerLbl.Text = string.format("Daily %02d:%02d:%02d | Weekly %dd %dh", dh, dm, ds, wd, wh)
end

local accum = 0
RunService.Heartbeat:Connect(function(dt)
	accum += dt
	if accum >= 1 then
		accum = 0
		formatTimers()
	end
end)
formatTimers()

local order = 0
local refreshDialog -- diisi di bawah
local story = nil -- data cerita QuestMaster terakhir dari server

local function npcModel()
	local npcs = workspace:FindFirstChild("QuestNPCs")
	return npcs and npcs:FindFirstChild("QuestMaster")
end

local function npcDistance(): number
	local npc = npcModel()
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if not npc or not root then return math.huge end
	return (root.Position - npc:GetPivot().Position).Magnitude
end

-- tanda di atas kepala QuestMaster (per pemain)
local function updateMarker()
	local npc = npcModel()
	local marker = npc and npc:FindFirstChild("QuestMarker", true)
	local label = marker and marker:FindFirstChildOfClass("TextLabel")
	if not label then return end
	if not story then
		label.Text = "QuestMaster"
	elseif story.done then
		label.Text = "QuestMaster"
	elseif not story.accepted then
		label.Text = "! Cerita baru"
	elseif story.progress >= story.target then
		label.Text = "! Ambil hadiah"
	else
		label.Text = "QuestMaster"
	end
end

task.spawn(function()
	while true do
		task.wait(0.5)
		updateMarker()
		-- dialog ditutup saat menjauh
		local d = gui:FindFirstChild("NpcDialog")
		if d and d.Visible and npcDistance() > 25 then
			d.Visible = false
		end
	end
end)

local function clearList()
	order = 0
	if not scroll then return end
	for _, child in ipairs(scroll:GetChildren()) do
		if child:IsA("Frame") or child:IsA("TextLabel") then
			child:Destroy()
		end
	end
end

local function addSectionHeader(text: string)
	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, -6, 0, 18)
	lbl.BackgroundTransparency = 1
	lbl.Text = text
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.TextColor3 = Color3.fromRGB(255, 214, 70)
	lbl.Font = Enum.Font.GothamBold
	lbl.TextSize = 11
	order += 1
	lbl.LayoutOrder = order
	lbl.Parent = scroll
end

local function addQuestRow(q)
	local target = math.max(1, tonumber(q.target) or 1)
	local progress = math.clamp(tonumber(q.progress) or 0, 0, target)
	local ratio = progress / target

	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, -6, 0, 54)
	row.BackgroundColor3 = Color3.fromRGB(32, 37, 50)
	row.BorderSizePixel = 0
	order += 1
	row.LayoutOrder = order
	row.Parent = scroll

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = row

	local title = Instance.new("TextLabel")
	title.Position = UDim2.fromOffset(8, 4)
	title.Size = UDim2.new(1, -90, 0, 18)
	title.BackgroundTransparency = 1
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.TextColor3 = Color3.fromRGB(255, 255, 255)
	title.Font = Enum.Font.GothamSemibold
	title.TextSize = 11
	title.TextTruncate = Enum.TextTruncate.AtEnd
	title.Text = string.format("%s (%d/%d)", q.title, progress, target)
	title.Parent = row

	local sub = Instance.new("TextLabel")
	sub.Position = UDim2.fromOffset(8, 21)
	sub.Size = UDim2.new(1, -90, 0, 15)
	sub.BackgroundTransparency = 1
	sub.TextXAlignment = Enum.TextXAlignment.Left
	sub.TextColor3 = Color3.fromRGB(185, 195, 215)
	sub.Font = Enum.Font.Gotham
	sub.TextSize = 9
	sub.TextTruncate = Enum.TextTruncate.AtEnd
	sub.Text = q.rewardText
	sub.Parent = row

	-- Progress bar track + fill
	local barBg = Instance.new("Frame")
	barBg.Position = UDim2.fromOffset(8, 39)
	barBg.Size = UDim2.new(1, -94, 0, 8)
	barBg.BackgroundColor3 = Color3.fromRGB(18, 21, 30)
	barBg.BorderSizePixel = 0
	barBg.Parent = row

	local barBgCorner = Instance.new("UICorner")
	barBgCorner.CornerRadius = UDim.new(1, 0)
	barBgCorner.Parent = barBg

	local barFill = Instance.new("Frame")
	barFill.Size = UDim2.new(ratio, 0, 1, 0)
	barFill.BackgroundColor3 = if q.claimed then Color3.fromRGB(90, 110, 145)
		elseif ratio >= 1 then Color3.fromRGB(48, 185, 105)
		else Color3.fromRGB(80, 155, 245)
	barFill.BorderSizePixel = 0
	barFill.Parent = barBg

	local barFillCorner = Instance.new("UICorner")
	barFillCorner.CornerRadius = UDim.new(1, 0)
	barFillCorner.Parent = barFill

	local btn = Instance.new("TextButton")
	btn.AnchorPoint = Vector2.new(1, 0.5)
	btn.Position = UDim2.new(1, -6, 0.5, 0)
	btn.Size = UDim2.fromOffset(74, 34)
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 11
	btn.Parent = row

	local bc = Instance.new("UICorner")
	bc.CornerRadius = UDim.new(0, 6)
	bc.Parent = btn

	if q.claimed then
		btn.Text = "Claimed"
		btn.BackgroundColor3 = Color3.fromRGB(60, 65, 78)
		btn.Active = false
	elseif progress >= target then
		btn.Text = "Claim"
		btn.BackgroundColor3 = Color3.fromRGB(48, 185, 105)
		btn.MouseButton1Click:Connect(function()
			if q.npcOnly and npcDistance() > 18 then
				showToast("Klaim di QuestMaster (dekat fountain)")
				return
			end
			if claimRemote then
				claimRemote:FireServer(q.id)
				showToast("Claimed: " .. tostring(q.rewardText))
			end
		end)
	else
		btn.Text = if q.npcOnly and not q.accepted then "Temui NPC" else "Active"
		btn.BackgroundColor3 = Color3.fromRGB(50, 56, 72)
		btn.Active = false
	end
end

if streakBtn and streakBtn:IsA("TextButton") then
	streakBtn.MouseButton1Click:Connect(function()
		if claimStreakRemote then
			claimStreakRemote:FireServer()
			showToast("Daily Streak claimed!")
		end
	end)
end

-- Dialog QuestMaster (klik / tap NPC)
do
	local acceptRemote = remotes and remotes:WaitForChild("QuestAcceptRequest", 5)

	local box = Instance.new("Frame")
	box.Name = "NpcDialog"
	box.AnchorPoint = Vector2.new(0.5, 1)
	box.Position = UDim2.new(0.5, 0, 1, -90)
	box.Size = UDim2.fromOffset(380, 140)
	box.BackgroundColor3 = Color3.fromRGB(24, 28, 40)
	box.Active = true
	box.Visible = false
	box.Parent = gui
	Instance.new("UICorner", box).CornerRadius = UDim.new(0, 12)
	local stroke = Instance.new("UIStroke", box)
	stroke.Color = Color3.fromRGB(255, 214, 70)
	stroke.Thickness = 2
	local scale = Instance.new("UIScale", box)

	local function label(y, h, size, color, font)
		local l = Instance.new("TextLabel")
		l.Position = UDim2.fromOffset(14, y)
		l.Size = UDim2.new(1, -28, 0, h)
		l.BackgroundTransparency = 1
		l.TextXAlignment = Enum.TextXAlignment.Left
		l.TextWrapped = true
		l.TextSize = size
		l.TextColor3 = color
		l.Font = font
		l.Parent = box
		return l
	end
	local name = label(8, 18, 15, Color3.fromRGB(255, 214, 70), Enum.Font.GothamBold)
	name.Text = "QuestMaster"
	local speech = label(30, 40, 13, Color3.new(1, 1, 1), Enum.Font.Gotham)
	local info = label(72, 16, 11, Color3.fromRGB(185, 195, 215), Enum.Font.GothamSemibold)

	local function button(x, w, color)
		local b = Instance.new("TextButton")
		b.Position = UDim2.new(x, 6, 1, -44)
		b.Size = UDim2.new(w, -12, 0, 36)
		b.BackgroundColor3 = color
		b.TextColor3 = Color3.new(1, 1, 1)
		b.Font = Enum.Font.GothamBold
		b.TextSize = 13
		b.Parent = box
		Instance.new("UICorner", b).CornerRadius = UDim.new(0, 8)
		return b
	end
	local okBtn = button(0, 0.6, Color3.fromRGB(48, 185, 105))
	local noBtn = button(0.6, 0.4, Color3.fromRGB(60, 65, 78))
	local action = nil

	okBtn.Activated:Connect(function()
		if action == "accept" and acceptRemote then
			acceptRemote:FireServer()
		elseif action == "claim" and claimRemote and story then
			claimRemote:FireServer(story.id)
		else
			box.Visible = false
		end
	end)
	noBtn.Activated:Connect(function()
		box.Visible = false
	end)

	refreshDialog = function(open)
		if open then
			box.Visible = true
			if panel then panel.Visible = false end
		end
		if not box.Visible or not story then return end
		local cam = workspace.CurrentCamera
		scale.Scale = if cam and cam.ViewportSize.Y < 500 then 0.8 else 1
		noBtn.Text = "Nanti"
		noBtn.Visible = true
		if story.done then
			action = nil
			speech.Text = "Semua ujianku sudah kau lewati. Kau luar biasa!"
			info.Text = ""
			okBtn.Text = "Sampai jumpa"
			noBtn.Visible = false
		elseif not story.accepted then
			action = "accept"
			speech.Text = story.talk or story.title
			info.Text = "Hadiah: " .. story.rewardText
			okBtn.Text = "Terima quest"
		elseif story.progress >= story.target then
			action = "claim"
			speech.Text = "Kerja bagus! Ini hadiahmu."
			info.Text = "Hadiah: " .. story.rewardText
			okBtn.Text = "Ambil hadiah"
		else
			action = nil
			speech.Text = "Belum selesai. Kembalilah kalau sudah."
			info.Text = string.format("%s (%d/%d)", story.title, story.progress, story.target)
			okBtn.Text = "Siap"
			noBtn.Visible = false
		end
	end
end

if syncRemote and syncRemote:IsA("RemoteEvent") then
	syncRemote.OnClientEvent:Connect(function(payload)
		if not payload then return end
		story = payload.story
		updateMarker()
		refreshDialog(payload.talk)
		clearList()

		if story and story.done then
			addSectionHeader("CERITA QUESTMASTER - TAMAT")
		elseif story then
			addSectionHeader(string.format("CERITA QUESTMASTER (%d/%d)", story.step, story.total))
			addQuestRow({
				id = story.id, title = story.title, target = story.target, progress = story.progress,
				rewardText = story.rewardText, claimed = false, npcOnly = true, accepted = story.accepted,
			})
		end

		addSectionHeader("TUTORIAL")
		for _, q in ipairs(payload.tutorial or {}) do
			addQuestRow(q)
		end

		addSectionHeader("HARIAN (3)")
		for _, q in ipairs(payload.daily or {}) do
			addQuestRow(q)
		end

		addSectionHeader("MINGGUAN")
		for _, q in ipairs(payload.weekly or {}) do
			addQuestRow(q)
		end

		if streakBtn and streakBtn:IsA("TextButton") and payload.streak then
			if payload.streak.canClaim then
				streakBtn.Text = string.format("Claim %s (Streak %d)", payload.streak.rewardLabel, payload.streak.streakCount + 1)
				streakBtn.BackgroundColor3 = Color3.fromRGB(58, 120, 220)
				streakBtn.Active = true
			else
				streakBtn.Text = string.format("Streak Claimed (%d)", payload.streak.streakCount)
				streakBtn.BackgroundColor3 = Color3.fromRGB(60, 65, 78)
				streakBtn.Active = false
			end
		end

		if badge and badge:IsA("Frame") then
			local u = tonumber(payload.unread) or 0
			if badgeText then
				badgeText.Text = tostring(math.max(1, u))
			end
			badge.Visible = (u > 0) and not (panel and panel.Visible)
		end
	end)
end

-- UI baru siap setelah data server dikirim pertama kali: minta ulang
if syncRemote then
	syncRemote:FireServer()
end
