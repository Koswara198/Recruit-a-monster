local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local gui = script.Parent
local holder = gui:WaitForChild("QuestIconHolder", 5)
local badge = holder and holder:WaitForChild("UnreadBadge", 5)
local panel = gui:WaitForChild("QuestPanel", 5)

local bodyLabel
if panel then
	for _, child in ipairs(panel:GetChildren()) do
		if child:IsA("TextLabel") and child.Font ~= Enum.Font.GothamBold then
			bodyLabel = child
			break
		end
	end
end

local remotes = ReplicatedStorage:WaitForChild("QuestRemotes", 5)
local syncRemote = remotes and remotes:WaitForChild("QuestSync", 5)

local function renderState(state)
	if not state or not bodyLabel then
		return
	end
	local statusLine = if state.claimed
		then "Status: Claimed (+50 Coins)"
		elseif state.completed then "Status: Ready to Claim!"
		elseif state.accepted then "Status: Active"
		else "Status: Talk to QuestMaster"

	bodyLabel.Text = string.format(
		"• Collect 10 Coins (%d/10)\n• Talk to NPC (%d/1)\n%s",
		tonumber(state.coins) or 0,
		if state.talked then 1 else 0,
		statusLine
	)

	if badge and badge:IsA("Frame") then
		local unread = tonumber(state.unread) or 0
		badge.Visible = (unread > 0) and not (panel and panel.Visible)
	end
end

if syncRemote and syncRemote:IsA("RemoteEvent") then
	syncRemote.OnClientEvent:Connect(renderState)
end
