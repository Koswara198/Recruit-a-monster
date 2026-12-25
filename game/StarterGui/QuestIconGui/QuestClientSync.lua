local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local gui = script.Parent
local holder = gui:WaitForChild("QuestIconHolder", 5)
local badge = holder and holder:WaitForChild("UnreadBadge", 5)
local badgeText = badge and badge:FindFirstChildOfClass("TextLabel")
local panel = gui:WaitForChild("QuestPanel", 5)
local scroll = panel and panel:WaitForChild("QuestScroll", 5)
local streakBtn = panel and panel:WaitForChild("StreakClaimBtn", 5)
local uiScale = panel and panel:FindFirstChildOfClass("UIScale")

local remotes = ReplicatedStorage:WaitForChild("QuestRemotes", 5)
local syncRemote = remotes and remotes:WaitForChild("QuestSync", 5)
local claimRemote = remotes and remotes:WaitForChild("QuestClaimRequest", 5)
local claimStreakRemote = remotes and remotes:WaitForChild("QuestClaimStreakRequest", 5)

local function updateResponsiveScale()
	local cam = workspace.CurrentCamera
	if not cam or not uiScale then return end
	local vp = cam.ViewportSize
	if vp.X < 650 then
		uiScale.Scale = 0.85
	else
		uiScale.Scale = 1
	end
end

updateResponsiveScale()
workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(updateResponsiveScale)

local function clearList()
	if not scroll then return end
	for _, child in ipairs(scroll:GetChildren()) do
		if child:IsA("Frame") or child:IsA("TextLabel") then
			child:Destroy()
		end
	end
end

local function addSectionHeader(text: string)
	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, -6, 0, 20)
	lbl.BackgroundTransparency = 1
	lbl.Text = text
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.TextColor3 = Color3.fromRGB(255, 214, 70)
	lbl.Font = Enum.Font.GothamBold
	lbl.TextSize = 12
	lbl.Parent = scroll
end

local function addQuestRow(q)
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, -6, 0, 48)
	row.BackgroundColor3 = Color3.fromRGB(32, 37, 50)
	row.BorderSizePixel = 0
	row.Parent = scroll

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = row

	local title = Instance.new("TextLabel")
	title.Position = UDim2.fromOffset(8, 4)
	title.Size = UDim2.new(1, -92, 0, 20)
	title.BackgroundTransparency = 1
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.TextColor3 = Color3.fromRGB(255, 255, 255)
	title.Font = Enum.Font.GothamSemibold
	title.TextSize = 11
	title.TextTruncate = Enum.TextTruncate.AtEnd
	title.Text = string.format("%s (%d/%d)", q.title, q.progress, q.target)
	title.Parent = row

	local sub = Instance.new("TextLabel")
	sub.Position = UDim2.fromOffset(8, 24)
	sub.Size = UDim2.new(1, -92, 0, 18)
	sub.BackgroundTransparency = 1
	sub.TextXAlignment = Enum.TextXAlignment.Left
	sub.TextColor3 = Color3.fromRGB(185, 195, 215)
	sub.Font = Enum.Font.Gotham
	sub.TextSize = 10
	sub.Text = q.rewardText
	sub.Parent = row

	local btn = Instance.new("TextButton")
	btn.AnchorPoint = Vector2.new(1, 0.5)
	btn.Position = UDim2.new(1, -6, 0.5, 0)
	btn.Size = UDim2.fromOffset(76, 30)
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
	elseif q.progress >= q.target then
		btn.Text = "Claim"
		btn.BackgroundColor3 = Color3.fromRGB(48, 185, 105)
		btn.MouseButton1Click:Connect(function()
			if claimRemote then
				claimRemote:FireServer(q.id)
			end
		end)
	else
		btn.Text = "Active"
		btn.BackgroundColor3 = Color3.fromRGB(50, 56, 72)
		btn.Active = false
	end
end

if streakBtn and streakBtn:IsA("TextButton") then
	streakBtn.MouseButton1Click:Connect(function()
		if claimStreakRemote then
			claimStreakRemote:FireServer()
		end
	end)
end

if syncRemote and syncRemote:IsA("RemoteEvent") then
	syncRemote.OnClientEvent:Connect(function(payload)
		if not payload then return end
		clearList()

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
