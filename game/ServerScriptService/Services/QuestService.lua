-- QuestService.lua
-- Sistem Quest, Tutorial, Harian, Mingguan & Login Streak (server-authoritative)
-- Terintegrasi dengan DataService (reconcile/session) dan ReplicatedStorage.Remotes

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared", 5)
local GameConfig = require(Shared:WaitForChild("GameConfig", 5))
local Remotes = ReplicatedStorage:WaitForChild("Remotes", 5)

local Services = script.Parent
local DataService = require(Services:WaitForChild("DataService", 5))

local QuestService = {}

local WEEK_SECONDS = 7 * 86400
local DAY_SECONDS = 86400

local QuestDefinitions = {
	Tutorial = {
		{ id = "tut_recruit_1", title = "Rekrut Monster Pertama", type = "Recruit", target = 1, reward = { Coins = 250 } },
		{ id = "tut_defeat_3", title = "Kalahkan 3 Monster", type = "Defeat", target = 3, reward = { Coins = 500 } },
		{ id = "tut_equip_1", title = "Pasang Pet di Army", type = "EquipPet", target = 1, reward = { Coins = 400 } },
	},
	Daily = {
		{ id = "daily_recruit_10", title = "Rekrut 10 Monster", type = "Recruit", target = 10, reward = { Coins = 1500 } },
		{ id = "daily_defeat_25", title = "Kalahkan 25 Monster", type = "Defeat", target = 25, reward = { Coins = 2500 } },
		{ id = "daily_boss_1", title = "Kalahkan 1 Boss", type = "DefeatBoss", target = 1, reward = { Coins = 4000 } },
	},
	Weekly = {
		{ id = "weekly_recruit_75", title = "Rekrut 75 Monster", type = "Recruit", target = 75, reward = { Coins = 12000 } },
		{ id = "weekly_defeat_200", title = "Kalahkan 200 Monster", type = "Defeat", target = 200, reward = { Coins = 20000 } },
		{ id = "weekly_boss_5", title = "Kalahkan 5 Boss", type = "DefeatBoss", target = 5, reward = { Coins = 35000 } },
	},
}

local function getDayKey(timestamp: number): number
	return math.floor(timestamp // DAY_SECONDS)
end

local function getWeekKey(timestamp: number): number
	-- Anchor epoch ke Senin 00:00 UTC (1970-01-05)
	return math.floor((timestamp + 3 * DAY_SECONDS) // WEEK_SECONDS)
end

local function ensureQuestData(player: Player)
	local data = DataService.GetData and DataService.GetData(player)
	if not data then return nil end

	data.Quests = data.Quests or {}
	local q = data.Quests
	q.Tutorial = q.Tutorial or { StepIndex = 1, Progress = 0, Completed = false }
	q.Daily = q.Daily or { DayKey = 0, Progress = {}, Claimed = {} }
	q.Weekly = q.Weekly or { WeekKey = 0, Progress = {}, Claimed = {} }
	q.Streak = q.Streak or { Count = 0, LastClaimDay = 0, LastLoginDay = 0, ClaimedMilestones = {} }
	return q
end

local function pushSync(player: Player)
	local remote = Remotes and Remotes:FindFirstChild("QuestSync")
	if remote and remote:IsA("RemoteEvent") then
		local q = ensureQuestData(player)
		if q then
			remote:FireClient(player, {
				Tutorial = q.Tutorial,
				Daily = q.Daily,
				Weekly = q.Weekly,
				Streak = q.Streak,
				Definitions = QuestDefinitions,
			})
		end
	end
end

local function grantReward(player: Player, reward)
	if not reward then return end
	if reward.Coins and reward.Coins > 0 then
		local EconomyService = Services:FindFirstChild("EconomyService")
		if EconomyService and EconomyService:IsA("ModuleScript") then
			local ok, mod = pcall(require, EconomyService)
			if ok and mod and mod.AddCoins then
				mod.AddCoins(player, reward.Coins)
				return
			end
		end
		local data = DataService.GetData and DataService.GetData(player)
		if data then
			data.Coins = (data.Coins or 0) + reward.Coins
		end
	end
end

local function refreshPeriods(player: Player, now: number)
	local q = ensureQuestData(player)
	if not q then return end

	local dayKey = getDayKey(now)
	local weekKey = getWeekKey(now)

	if q.Daily.DayKey ~= dayKey then
		q.Daily.DayKey = dayKey
		q.Daily.Progress = {}
		q.Daily.Claimed = {}
	end

	if q.Weekly.WeekKey ~= weekKey then
		q.Weekly.WeekKey = weekKey
		q.Weekly.Progress = {}
		q.Weekly.Claimed = {}
	end

	-- Login streak check
	local streak = q.Streak
	if streak.LastLoginDay == 0 then
		streak.Count = 1
		streak.LastLoginDay = dayKey
	elseif dayKey == streak.LastLoginDay then
		-- Sudah login di hari yang sama
	elseif dayKey == streak.LastLoginDay + 1 then
		streak.Count += 1
		streak.LastLoginDay = dayKey
	else
		-- Terlewat > 1 hari: reset streak
		streak.Count = 1
		streak.LastLoginDay = dayKey
		streak.ClaimedMilestones = {}
	end
end

function QuestService.RecordProgress(player: Player, eventType: string, amount: number?)
	if not player or not player.Parent then return end
	local delta = math.max(1, amount or 1)
	local now = os.time()
	refreshPeriods(player, now)

	local q = ensureQuestData(player)
	if not q then return end

	-- Tutorial (berurutan per step)
	if not q.Tutorial.Completed then
		local step = QuestDefinitions.Tutorial[q.Tutorial.StepIndex]
		if step and step.type == eventType then
			q.Tutorial.Progress = math.min(step.target, (q.Tutorial.Progress or 0) + delta)
		end
	end

	-- Daily
	for _, def in ipairs(QuestDefinitions.Daily) do
		if def.type == eventType and not q.Daily.Claimed[def.id] then
			q.Daily.Progress[def.id] = math.min(def.target, (q.Daily.Progress[def.id] or 0) + delta)
		end
	end

	-- Weekly
	for _, def in ipairs(QuestDefinitions.Weekly) do
		if def.type == eventType and not q.Weekly.Claimed[def.id] then
			q.Weekly.Progress[def.id] = math.min(def.target, (q.Weekly.Progress[def.id] or 0) + delta)
		end
	end

	pushSync(player)
end

function QuestService.ClaimReward(player: Player, category: string, questId: string?): (boolean, string)
	local now = os.time()
	refreshPeriods(player, now)
	local q = ensureQuestData(player)
	if not q then return false, "Data belum siap" end

	if category == "Tutorial" then
		if q.Tutorial.Completed then return false, "Tutorial selesai" end
		local step = QuestDefinitions.Tutorial[q.Tutorial.StepIndex]
		if not step then return false, "Step tidak ada" end
		if (q.Tutorial.Progress or 0) < step.target then return false, "Progress belum cukup" end

		grantReward(player, step.reward)
		q.Tutorial.StepIndex += 1
		q.Tutorial.Progress = 0
		if q.Tutorial.StepIndex > #QuestDefinitions.Tutorial then
			q.Tutorial.Completed = true
		end
		pushSync(player)
		return true, "Hadiah tutorial diklaim"

	elseif category == "Daily" or category == "Weekly" then
		local bucket = q[category]
		local defs = QuestDefinitions[category]
		local found
		for _, def in ipairs(defs) do
			if def.id == questId then found = def break end
		end
		if not found then return false, "Quest tidak ditemukan" end
		if bucket.Claimed[found.id] then return false, "Sudah diklaim" end
		if (bucket.Progress[found.id] or 0) < found.target then return false, "Progress belum cukup" end

		bucket.Claimed[found.id] = true
		grantReward(player, found.reward)
		pushSync(player)
		return true, "Hadiah quest diklaim"

	elseif category == "Streak" then
		local streak = q.Streak
		local dayKey = getDayKey(now)
		if streak.LastClaimDay == dayKey then
			return false, "Streak hari ini sudah diklaim"
		end
		local bonusCoins = math.min(streak.Count, 7) * 500
		streak.LastClaimDay = dayKey
		grantReward(player, { Coins = bonusCoins })
		pushSync(player)
		return true, "Streak diklaim"
	end

	return false, "Kategori tidak valid"
end

function QuestService.Init()
	local remotesFolder = ReplicatedStorage:FindFirstChild("Remotes")
	if remotesFolder then
		if not remotesFolder:FindFirstChild("QuestAction") then
			local act = Instance.new("RemoteEvent")
			act.Name = "QuestAction"
			act.Parent = remotesFolder
		end
		if not remotesFolder:FindFirstChild("QuestSync") then
			local sync = Instance.new("RemoteEvent")
			sync.Name = "QuestSync"
			sync.Parent = remotesFolder
		end

		local actionRemote = remotesFolder:FindFirstChild("QuestAction")
		if actionRemote and actionRemote:IsA("RemoteEvent") then
			actionRemote.OnServerEvent:Connect(function(player, payload)
				if type(payload) ~= "table" then return end
				if payload.action == "Claim" then
					local ok, msg = QuestService.ClaimReward(player, tostring(payload.category or ""), payload.questId)
					local notify = remotesFolder:FindFirstChild("Notify")
					if notify and notify:IsA("RemoteEvent") then
						notify:FireClient(player, msg)
					end
				elseif payload.action == "Sync" then
					refreshPeriods(player, os.time())
					pushSync(player)
				end
			end)
		end
	end

	Players.PlayerAdded:Connect(function(player)
		task.defer(function()
			refreshPeriods(player, os.time())
			pushSync(player)
		end)
	end)

	for _, player in ipairs(Players:GetPlayers()) do
		task.defer(function()
			refreshPeriods(player, os.time())
			pushSync(player)
		end)
	end
end

return QuestService
