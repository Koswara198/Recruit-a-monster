local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local actionRemote = remotes:WaitForChild("SkillAction")
local syncRemote = remotes:WaitForChild("SkillSync")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local SkillConfig = require(Shared:WaitForChild("SkillConfig"))
local UIStyle = require(Shared:WaitForChild("UIStyle"))
local Sidebar = require(Shared:WaitForChild("Sidebar"))
local C = UIStyle.Colors

local levels = {}
local category = SkillConfig.Categories[1].Name
local gotSync = false
local rows = {}
local render -- forward declaration
local setOpen -- forward declaration

local function fmt(n: number): string
	local s = tostring(math.floor(n))
	local formatted = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (formatted:gsub("^,", ""))
end

local gui = Instance.new("ScreenGui")
gui.Name = "SkillHUD"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

---------------------------------------------------------------------
-- Tombol pembuka (baris di Sidebar, di bawah tombol Backpack)
---------------------------------------------------------------------
local skillRow = Sidebar.row({
	Name = "OpenSkill",
	LayoutOrder = Sidebar.Order.Skill,
	Button = true,
	Color = C.Purple,
	Icon = { Text = "✨" },
	Text = UserInputService.KeyboardEnabled and "Skill Tree  [K]" or "Skill",
	TextSize = 17,
	Tip = "Skill Tree",
})
local openBtn = skillRow.Root

---------------------------------------------------------------------
-- Panel
---------------------------------------------------------------------
local panel = UIStyle.panel(gui, {
	Name = "SkillPanel",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(500, 440),
	Visible = false,
})

UIStyle.title(panel, "Skill Tree", {
	Position = UDim2.fromOffset(20, 10),
	Size = UDim2.fromOffset(170, 40),
})
local goldLabel = UIStyle.label(panel, {
	Position = UDim2.fromOffset(190, 12),
	Size = UDim2.new(1, -260, 0, 36),
	TextSize = 20,
	Color = C.Yellow,
	AlignX = Enum.TextXAlignment.Right,
})

UIStyle.closeButton(panel, function()
	setOpen(false)
end)

local tabButtons = {}
for i, cat in SkillConfig.Categories do
	local b = UIStyle.button(panel, {
		Name = "Tab_" .. cat.Name,
		Position = UDim2.fromOffset(14 + (i - 1) * 120, 56),
		Size = UDim2.fromOffset(110, 34),
		Color = C.Gray,
		TextSize = 16,
		Text = cat.Label,
	})
	b.Activated:Connect(function()
		category = cat.Name
		render()
	end)
	tabButtons[cat.Name] = { Button = b, Color = cat.Color }
end

local list = Instance.new("ScrollingFrame")
list.Position = UDim2.fromOffset(14, 102)
list.Size = UDim2.new(1, -28, 1, -116)
list.BackgroundTransparency = 1
list.BorderSizePixel = 0
list.ScrollBarThickness = 8
list.ScrollBarImageColor3 = UIStyle.Outline
list.CanvasSize = UDim2.new()
list.AutomaticCanvasSize = Enum.AutomaticSize.Y
list.Parent = panel

local layout = Instance.new("UIListLayout")
layout.Padding = UDim.new(0, 10)
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = list

local listPad = Instance.new("UIPadding")
listPad.PaddingTop = UDim.new(0, 4)
listPad.PaddingBottom = UDim.new(0, 4)
listPad.PaddingLeft = UDim.new(0, 4)
listPad.Parent = list

-- Hanya mengubah warna tombol dan teks gold (murah, dipanggil tiap Gold berubah)
local function updateAfford()
	local gold = player:GetAttribute("Gold") or 0
	goldLabel.Text = "Gold: " .. fmt(gold)
	for _, r in rows do
		if r.Cost then
			r.Button.BackgroundColor3 = gold >= r.Cost and C.Green or C.Gray
		end
	end
end

render = function()
	for _, c in list:GetChildren() do
		if c:IsA("Frame") then
			c:Destroy()
		end
	end
	table.clear(rows)

	local catColor = C.Blue
	for name, t in tabButtons do
		local active = name == category
		t.Button.BackgroundColor3 = active and t.Color or C.Gray
		if active then
			catColor = t.Color
		end
	end

	local order = 0
	for _, id in SkillConfig.Order do
		local def = SkillConfig.Skills[id]
		if def.Category == category then
			order += 1
			local lv = levels[id] or 0
			local cost = SkillConfig.GetCost(id, lv)

			local row = UIStyle.tile(list, {
				LayoutOrder = order,
				Size = UDim2.new(1, -14, 0, 84),
				Color = C.Gray,
			})

			local stripe = Instance.new("Frame")
			stripe.Position = UDim2.fromOffset(8, 8)
			stripe.Size = UDim2.new(0, 10, 1, -16)
			stripe.BackgroundColor3 = catColor
			stripe.BorderSizePixel = 0
			stripe.Parent = row
			UIStyle.corner(stripe, 5)
			UIStyle.outline(stripe, 2)

			UIStyle.label(row, {
				Position = UDim2.fromOffset(28, 6), Size = UDim2.new(1, -160, 0, 24),
				Text = ("%s   Lv %d/%d"):format(def.Name, lv, def.MaxLevel), TextSize = 18,
			})
			UIStyle.label(row, {
				Position = UDim2.fromOffset(28, 31), Size = UDim2.new(1, -160, 0, 18),
				Text = def.Desc, TextSize = 12,
			})

			local current = lv > 0 and SkillConfig.FormatEffect(id, lv) or "-"
			local effectText = cost
				and ("%s  →  %s"):format(current, SkillConfig.FormatEffect(id, lv + 1))
				or ("%s  (MAKS)"):format(current)
			UIStyle.label(row, {
				Position = UDim2.fromOffset(28, 54), Size = UDim2.new(1, -160, 0, 22),
				Text = effectText, TextSize = 15, Color = catColor,
			})

			local btn = UIStyle.button(row, {
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, -10, 0.5, 0),
				Size = UDim2.fromOffset(120, 52),
				Color = cost and C.Gray or C.Orange,
				TextSize = 15,
				Text = cost and ("Upgrade\n%s Gold"):format(fmt(cost)) or "MAKS",
			})
			if cost then
				btn.Activated:Connect(function()
					actionRemote:FireServer("Upgrade", id)
				end)
			end

			table.insert(rows, { Button = btn, Cost = cost })
		end
	end
	updateAfford()
end

setOpen = function(open: boolean)
	panel.Visible = open
	if open then
		actionRemote:FireServer("Sync")
		render()
	end
end

openBtn.Activated:Connect(function()
	setOpen(not panel.Visible)
end)

player:GetAttributeChangedSignal("Gold"):Connect(function()
	if panel.Visible then
		updateAfford()
	end
end)

syncRemote.OnClientEvent:Connect(function(payload)
	if type(payload) ~= "table" then
		return
	end
	gotSync = true
	levels = {}
	for id, lv in payload do
		if type(id) == "string" and type(lv) == "number" then
			levels[id] = lv
		end
	end
	if panel.Visible then
		render()
	end
end)

-- Sinkronisasi awal
task.spawn(function()
	for _ = 1, 5 do
		actionRemote:FireServer("Sync")
		task.wait(2)
		if gotSync then
			return
		end
	end
end)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if not gameProcessed and input.KeyCode == Enum.KeyCode.K then
		setOpen(not panel.Visible)
	end
end)
