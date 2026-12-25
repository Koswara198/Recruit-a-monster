local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local remotesFolder = ReplicatedStorage:WaitForChild("QuestRemotes", 5)
local syncRemote = remotesFolder:WaitForChild("QuestSync", 5)

local TARGET_COINS = 10
local REWARD_COINS = 50

local playerState = {}

local function getState(player: Player)
	local state = playerState[player.UserId]
	if not state then
		state = {
			accepted = false,
			talked = false,
			coins = 0,
			completed = false,
			claimed = false,
			unread = 1,
		}
		playerState[player.UserId] = state
	end
	return state
end

local function pushSync(player: Player)
	local state = getState(player)
	syncRemote:FireClient(player, state)
end

local function ensureLeaderstats(player: Player)
	local ls = player:FindFirstChild("leaderstats")
	if not ls then
		ls = Instance.new("Folder")
		ls.Name = "leaderstats"
		ls.Parent = player
	end
	local coins = ls:FindFirstChild("Coins")
	if not coins then
		coins = Instance.new("IntValue")
		coins.Name = "Coins"
		coins.Value = 0
		coins.Parent = ls
	end
	return coins
end

Players.PlayerAdded:Connect(function(player)
	ensureLeaderstats(player)
	getState(player)
	task.defer(function()
		pushSync(player)
	end)
end)

Players.PlayerRemoving:Connect(function(player)
	playerState[player.UserId] = nil
end)

for _, plr in ipairs(Players:GetPlayers()) do
	ensureLeaderstats(plr)
	getState(plr)
	pushSync(plr)
end

local npcFolder = Workspace:FindFirstChild("QuestNPCs")
local npc = npcFolder and npcFolder:FindFirstChild("QuestMaster")
local hrp = npc and npc:FindFirstChild("HumanoidRootPart")
local prompt = hrp and hrp:FindFirstChild("QuestPrompt")

if prompt and prompt:IsA("ProximityPrompt") then
	prompt.Triggered:Connect(function(player)
		local state = getState(player)
		if not state.accepted then
			state.accepted = true
			state.talked = true
			state.unread = 0
			prompt.ActionText = "Quest Status"
		elseif state.completed and not state.claimed then
			state.claimed = true
			local coinsValue = ensureLeaderstats(player)
			coinsValue.Value += REWARD_COINS
			prompt.ActionText = "Completed"
		end
		pushSync(player)
	end)
end

local coinsFolder = Workspace:FindFirstChild("QuestCoins")
if coinsFolder then
	for _, coin in ipairs(coinsFolder:GetChildren()) do
		if coin:IsA("BasePart") then
			local debounce = {}
			coin.Touched:Connect(function(hit)
				local character = hit.Parent
				local player = Players:GetPlayerFromCharacter(character)
				if not player or debounce[player.UserId] then
					return
				end
				local state = getState(player)
				if not state.accepted or state.completed then
					return
				end
				debounce[player.UserId] = true
				state.coins = math.min(TARGET_COINS, state.coins + 1)
				if state.coins >= TARGET_COINS then
					state.completed = true
					state.unread = 1
					if prompt and prompt:IsA("ProximityPrompt") then
						prompt.ActionText = "Claim Reward"
					end
				end
				pushSync(player)
				task.delay(1.5, function()
					debounce[player.UserId] = nil
				end)
			end)
		end
	end
end
