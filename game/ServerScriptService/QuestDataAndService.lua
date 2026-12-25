local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DataStoreService = game:GetService("DataStoreService")
local Workspace = game:GetService("Workspace")

local sharedFolder = ReplicatedStorage:WaitForChild("QuestShared", 5)
local GameConfig = require(sharedFolder:WaitForChild("GameConfig", 5))
local remotesFolder = ReplicatedStorage:WaitForChild("QuestRemotes", 5)
local syncRemote = remotesFolder:WaitForChild("QuestSync", 5)
local claimRemote = remotesFolder:WaitForChild("QuestClaimRequest", 5)
local claimStreakRemote = remotesFolder:WaitForChild("QuestClaimStreakRequest", 5)

local DAY_SEC = 86400
local WEEK_SEC = 7 * DAY_SEC
local STORE_NAME = "PlayerQuestData_v1"

local useDataStore = true
local store
local okStore = pcall(function()
	store = DataStoreService:GetDataStore(STORE_NAME)
end)
if not okStore then
	useDataStore = false
end

local profiles = {}

local function currentDayKey(): number
	return math.floor(os.time() / DAY_SEC)
end

local function currentWeekKey(): number
	return math.floor(os.time() / WEEK_SEC)
end

local function pickDailyIds(dayKey: number): { string }
	local rng = Random.new(dayKey * 7919 + 104729)
	local pool = table.clone(GameConfig.Defaults.Quests.DailyPool)
	local chosen = {}
	for _ = 1, math.min(GameConfig.Defaults.Quests.DailyCount, #pool) do
		local idx = rng:NextInteger(1, #pool)
		table.insert(chosen, pool[idx].id)
		table.remove(pool, idx)
	end
	return chosen
end

local function defaultQuests()
	local dKey = currentDayKey()
	local wKey = currentWeekKey()
	local progress = {}
	local claimed = {}

	for _, q in ipairs(GameConfig.Defaults.Quests.Tutorial) do
		progress[q.id] = 0
		claimed[q.id] = false
	end
	local dailyIds = pickDailyIds(dKey)
	for _, id in ipairs(dailyIds) do
		progress[id] = 0
		claimed[id] = false
	end
	for _, q in ipairs(GameConfig.Defaults.Quests.Weekly) do
		progress[q.id] = 0
		claimed[q.id] = false
	end

	return {
		dayKey = dKey,
		weekKey = wKey,
		dailyIds = dailyIds,
		progress = progress,
		claimed = claimed,
		streakCount = 0,
		lastStreakClaimDay = -1,
		unread = 1,
		inventory = {
			UncommonRecruitToken = 0,
			LuckPotion30m = 0,
			MutationPotion = 0,
		},
		serverLuckUntil = 0,
	}
end

local function ensureLeaderstats(player: Player, profile)
	local ls = player:FindFirstChild("leaderstats")
	if not ls then
		ls = Instance.new("Folder")
		ls.Name = "leaderstats"
		ls.Parent = player
	end
	local gold = ls:FindFirstChild("Gold")
	if not gold then
		gold = Instance.new("IntValue")
		gold.Name = "Gold"
		gold.Parent = ls
	end
	gold.Value = profile.Gold

	local diamonds = ls:FindFirstChild("Diamonds")
	if not diamonds then
		diamonds = Instance.new("IntValue")
		diamonds.Name = "Diamonds"
		diamonds.Parent = ls
	end
	diamonds.Value = profile.Diamonds

	local plotLv = ls:FindFirstChild("PlotLv")
	if not plotLv then
		plotLv = Instance.new("IntValue")
		plotLv.Name = "PlotLv"
		plotLv.Parent = ls
	end
	plotLv.Value = profile.PlotLevel
end

local function applyResets(q)
	local nowDay = currentDayKey()
	local nowWeek = currentWeekKey()

	if q.dayKey ~= nowDay then
		q.dayKey = nowDay
		q.dailyIds = pickDailyIds(nowDay)
		for _, id in ipairs(q.dailyIds) do
			q.progress[id] = 0
			q.claimed[id] = false
		end
		if q.lastStreakClaimDay >= 0 and (nowDay - q.lastStreakClaimDay) > 1 then
			q.streakCount = 0
		end
		q.unread = 1
	end

	if q.weekKey ~= nowWeek then
		q.weekKey = nowWeek
		for _, w in ipairs(GameConfig.Defaults.Quests.Weekly) do
			q.progress[w.id] = 0
			q.claimed[w.id] = false
		end
		q.unread = 1
	end
end

local function buildPayload(player: Player, profile)
	local q = profile.Quests
	local tutorialList = {}
	for _, item in ipairs(GameConfig.Defaults.Quests.Tutorial) do
		table.insert(tutorialList, {
			id = item.id,
			title = item.title,
			progress = q.progress[item.id] or 0,
			target = item.target,
			claimed = q.claimed[item.id] == true,
			rewardText = item.rewardText,
		})
	end

	local poolMap = {}
	for _, item in ipairs(GameConfig.Defaults.Quests.DailyPool) do
		poolMap[item.id] = item
	end
	local dailyList = {}
	for _, id in ipairs(q.dailyIds) do
		local item = poolMap[id]
		if item then
			table.insert(dailyList, {
				id = item.id,
				title = item.title,
				progress = q.progress[item.id] or 0,
				target = item.target,
				claimed = q.claimed[item.id] == true,
				rewardText = item.rewardText,
			})
		end
	end

	local weeklyList = {}
	for _, item in ipairs(GameConfig.Defaults.Quests.Weekly) do
		table.insert(weeklyList, {
			id = item.id,
			title = item.title,
			progress = q.progress[item.id] or 0,
			target = item.target,
			claimed = q.claimed[item.id] == true,
			rewardText = item.rewardText,
		})
	end

	local streakDay = math.clamp((q.streakCount % 7) + 1, 1, 7)
	local canClaimStreak = q.lastStreakClaimDay ~= currentDayKey()
	local streakCfg = GameConfig.Defaults.Quests.StreakRewards[streakDay]

	return {
		gold = profile.Gold,
		diamonds = profile.Diamonds,
		plotLevel = profile.PlotLevel,
		unread = q.unread,
		tutorial = tutorialList,
		daily = dailyList,
		weekly = weeklyList,
		streak = {
			day = streakDay,
			streakCount = q.streakCount,
			canClaim = canClaimStreak,
			rewardLabel = streakCfg and streakCfg.label or ("Day " .. streakDay),
			potion = streakCfg and streakCfg.potion or nil,
		},
		inventory = q.inventory,
		serverLuckRemaining = math.max(0, (q.serverLuckUntil or 0) - os.time()),
	}
end

local function syncPlayer(player: Player)
	local profile = profiles[player.UserId]
	if not profile then
		return
	end
	ensureLeaderstats(player, profile)
	syncRemote:FireClient(player, buildPayload(player, profile))
end

local function findQuestDef(questId: string)
	for _, q in ipairs(GameConfig.Defaults.Quests.Tutorial) do
		if q.id == questId then return q end
	end
	for _, q in ipairs(GameConfig.Defaults.Quests.DailyPool) do
		if q.id == questId then return q end
	end
	for _, q in ipairs(GameConfig.Defaults.Quests.Weekly) do
		if q.id == questId then return q end
	end
	return nil
end

local function grantReward(player: Player, profile, def)
	local q = profile.Quests
	if def.gold then
		profile.Gold += def.gold
	end
	if def.diamonds then
		profile.Diamonds += def.diamonds
	end
	if def.token then
		q.inventory[def.token] = (q.inventory[def.token] or 0) + 1
	end
	if def.potion then
		q.inventory[def.potion] = (q.inventory[def.potion] or 0) + 1
	end
	if def.serverLuckSec then
		q.serverLuckUntil = math.max(os.time(), q.serverLuckUntil or 0) + def.serverLuckSec
	end
end

local function recordMetric(player: Player, metric: string, amount: number, meta: { rarity: string?, monsterType: string? }?)
	local profile = profiles[player.UserId]
	if not profile then
		return
	end
	local q = profile.Quests
	applyResets(q)

	-- Anti-exploit / economy rules: Normal & Common kills give 0 Diamonds directly
	local function addProg(id: string, delta: number, target: number)
		local cur = q.progress[id] or 0
		if cur < target then
			q.progress[id] = math.min(target, cur + delta)
			if q.progress[id] >= target and not q.claimed[id] then
				q.unread = (q.unread or 0) + 1
			end
		end
	end

	for _, def in ipairs(GameConfig.Defaults.Quests.Tutorial) do
		if def.metric == metric then
			addProg(def.id, amount, def.target)
		end
	end
	for _, id in ipairs(q.dailyIds) do
		local def = findQuestDef(id)
		if def and def.metric == metric then
			addProg(def.id, amount, def.target)
		end
	end
	for _, def in ipairs(GameConfig.Defaults.Quests.Weekly) do
		if def.metric == metric then
			if metric == "rare_recruits" then
				local r = meta and meta.rarity or ""
				if r == "Rare" or r == "Epic" or r == "Legendary" or r == "Mythic" then
					addProg(def.id, amount, def.target)
				end
			else
				addProg(def.id, amount, def.target)
			end
		end
	end

	if metric == "plot_level" and meta and meta.monsterType then
		-- kept for future hooks
	end

	syncPlayer(player)
end

local QuestAPI = {}
function QuestAPI.Record(player: Player, metric: string, amount: number?, meta)
	recordMetric(player, metric, amount or 1, meta)
end
function QuestAPI.UpgradePlot(player: Player): (boolean, string)
	local profile = profiles[player.UserId]
	if not profile then return false, "No profile" end
	if profile.PlotLevel >= 2 then
		return false, "Already Lv2+"
	end
	local cost = GameConfig.Defaults.PlotUpgradeLv2Cost
	if profile.Gold < cost then
		return false, "Not enough Gold"
	end
	profile.Gold -= cost
	profile.PlotLevel += 1
	recordMetric(player, "plot_level", profile.PlotLevel)
	return true, "Upgraded to Lv2"
end
_G.QuestServiceAPI = QuestAPI

claimRemote.OnServerEvent:Connect(function(player: Player, questId: string)
	if typeof(questId) ~= "string" then
		return
	end
	local profile = profiles[player.UserId]
	if not profile then
		return
	end
	local q = profile.Quests
	applyResets(q)

	local def = findQuestDef(questId)
	if not def then
		return
	end
	local prog = q.progress[questId] or 0
	if prog < def.target or q.claimed[questId] then
		return
	end

	q.claimed[questId] = true
	grantReward(player, profile, def)
	syncPlayer(player)
end)

claimStreakRemote.OnServerEvent:Connect(function(player: Player)
	local profile = profiles[player.UserId]
	if not profile then
		return
	end
	local q = profile.Quests
	applyResets(q)

	local today = currentDayKey()
	if q.lastStreakClaimDay == today then
		return
	end
	q.streakCount += 1
	q.lastStreakClaimDay = today

	local dayIndex = ((q.streakCount - 1) % 7) + 1
	local reward = GameConfig.Defaults.Quests.StreakRewards[dayIndex]
	if reward then
		grantReward(player, profile, reward)
	end
	syncPlayer(player)
end)

local function loadProfile(player: Player)
	local profile = {
		Gold = GameConfig.Defaults.Gold,
		Diamonds = GameConfig.Defaults.Diamonds,
		PlotLevel = GameConfig.Defaults.PlotLevel,
		Quests = defaultQuests(),
	}

	if useDataStore and store then
		local ok, data = pcall(function()
			return store:GetAsync("u_" .. player.UserId)
		end)
		if ok and typeof(data) == "table" then
			profile.Gold = tonumber(data.Gold) or profile.Gold
			profile.Diamonds = tonumber(data.Diamonds) or profile.Diamonds
			profile.PlotLevel = tonumber(data.PlotLevel) or profile.PlotLevel
			if typeof(data.Quests) == "table" then
				profile.Quests = data.Quests
			end
		end
	end

	applyResets(profile.Quests)
	profiles[player.UserId] = profile
	syncPlayer(player)
end

local function saveProfile(player: Player)
	local profile = profiles[player.UserId]
	if not profile then
		return
	end
	if useDataStore and store then
		pcall(function()
			store:SetAsync("u_" .. player.UserId, profile)
		end)
	end
end

Players.PlayerAdded:Connect(loadProfile)
Players.PlayerRemoving:Connect(function(player: Player)
	saveProfile(player)
	profiles[player.UserId] = nil
end)

for _, plr in ipairs(Players:GetPlayers()) do
	loadProfile(plr)
end

-- Bridge existing QuestCoins touches to server-verified wild_kills & kills
local coinsFolder = Workspace:FindFirstChild("QuestCoins")
if coinsFolder then
	for _, coin in ipairs(coinsFolder:GetChildren()) do
		if coin:IsA("BasePart") then
			local debounce = {}
			coin.Touched:Connect(function(hit)
				local player = Players:GetPlayerFromCharacter(hit.Parent)
				if not player or debounce[player.UserId] then
					return
				end
				debounce[player.UserId] = true
				local profile = profiles[player.UserId]
				if profile then
					profile.Gold += 50
					recordMetric(player, "gold_earned", 50)
					recordMetric(player, "wild_kills", 1, { monsterType = "Normal" })
					recordMetric(player, "kills", 1, { monsterType = "Normal" })
				end
				task.delay(1.5, function()
					debounce[player.UserId] = nil
				end)
			end)
		end
	end
end
