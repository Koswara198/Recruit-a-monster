local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DataStoreService = game:GetService("DataStoreService")

local sharedFolder = ReplicatedStorage:WaitForChild("QuestShared", 5)
local gameConfigMod = sharedFolder and sharedFolder:WaitForChild("GameConfig", 5)
local GameConfig = gameConfigMod and require(gameConfigMod)
local remotesFolder = ReplicatedStorage:WaitForChild("QuestRemotes", 5)
local syncRemote = remotesFolder and remotesFolder:WaitForChild("QuestSync", 5)

local DAY_SEC = 86400
local WEEK_SEC = 7 * DAY_SEC
local STORE_NAME = "PlayerQuestData_v2"

local storeOk, store = pcall(function()
	return DataStoreService:GetDataStore(STORE_NAME)
end)
if not storeOk then
	store = nil
end

local function currentDayKey(): number
	return math.floor(os.time() / DAY_SEC)
end

local function currentWeekKey(): number
	return math.floor(os.time() / WEEK_SEC)
end

local function pickDailyIds(dayKey: number): { string }
	local pool = (GameConfig and GameConfig.Defaults and GameConfig.Defaults.Quests and GameConfig.Defaults.Quests.DailyPool) or {}
	local count = (GameConfig and GameConfig.Defaults and GameConfig.Defaults.Quests and GameConfig.Defaults.Quests.DailyCount) or 3
	local rng = Random.new(dayKey * 7919 + 104729)
	local copy = table.clone(pool)
	local ids = {}
	for _ = 1, math.min(count, #copy) do
		local idx = rng:NextInteger(1, #copy)
		table.insert(ids, copy[idx].id)
		table.remove(copy, idx)
	end
	return ids
end

local function mergeAndValidateQuests(raw)
	local dKey = currentDayKey()
	local wKey = currentWeekKey()
	local defaults = {
		schemaVersion = 2,
		dayKey = dKey,
		weekKey = wKey,
		dailyIds = pickDailyIds(dKey),
		progress = {},
		claimed = {},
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

	if typeof(raw) ~= "table" then
		return defaults
	end

	defaults.dayKey = tonumber(raw.dayKey) or dKey
	defaults.weekKey = tonumber(raw.weekKey) or wKey
	defaults.streakCount = math.max(0, math.floor(tonumber(raw.streakCount) or 0))
	defaults.lastStreakClaimDay = tonumber(raw.lastStreakClaimDay) or -1
	defaults.serverLuckUntil = math.max(0, tonumber(raw.serverLuckUntil) or 0)

	if typeof(raw.dailyIds) == "table" and #raw.dailyIds > 0 then
		local validIds = {}
		for _, id in ipairs(raw.dailyIds) do
			if typeof(id) == "string" then
				table.insert(validIds, id)
			end
		end
		if #validIds > 0 then
			defaults.dailyIds = validIds
		end
	end

	if typeof(raw.progress) == "table" then
		for k, v in pairs(raw.progress) do
			if typeof(k) == "string" then
				defaults.progress[k] = math.max(0, tonumber(v) or 0)
			end
		end
	end

	if typeof(raw.claimed) == "table" then
		for k, v in pairs(raw.claimed) do
			if typeof(k) == "string" then
				defaults.claimed[k] = (v == true)
			end
		end
	end

	if typeof(raw.inventory) == "table" then
		for itemName in pairs(defaults.inventory) do
			defaults.inventory[itemName] = math.max(0, math.floor(tonumber(raw.inventory[itemName]) or 0))
		end
	end

	-- Recompute unread deterministically from claimable quests + streak availability
	local claimable = 0
	local cfg = GameConfig and GameConfig.Defaults and GameConfig.Defaults.Quests
	if cfg then
		for _, q in ipairs(cfg.Tutorial or {}) do
			if (defaults.progress[q.id] or 0) >= q.target and not defaults.claimed[q.id] then
				claimable += 1
			end
		end
		for _, id in ipairs(defaults.dailyIds) do
			for _, q in ipairs(cfg.DailyPool or {}) do
				if q.id == id and (defaults.progress[q.id] or 0) >= q.target and not defaults.claimed[q.id] then
					claimable += 1
				end
			end
		end
		for _, q in ipairs(cfg.Weekly or {}) do
			if (defaults.progress[q.id] or 0) >= q.target and not defaults.claimed[q.id] then
				claimable += 1
			end
		end
	end
	if defaults.lastStreakClaimDay ~= dKey then
		claimable += 1
	end
	defaults.unread = claimable

	return defaults
end

local function computeUnread(questsData): number
	local merged = mergeAndValidateQuests(questsData)
	return merged.unread
end

local function saveHardened(player: Player, profile)
	if not store or not profile then
		return false
	end
	local key = "u_" .. player.UserId
	local ok = pcall(function()
		store:UpdateAsync(key, function(old)
			local base = mergeAndValidateQuests(old)
			local incoming = mergeAndValidateQuests(profile.Quests)
			incoming.streakCount = math.max(base.streakCount, incoming.streakCount)
			incoming.lastStreakClaimDay = math.max(base.lastStreakClaimDay, incoming.lastStreakClaimDay)
			incoming.serverLuckUntil = math.max(base.serverLuckUntil, incoming.serverLuckUntil)
			return {
				schemaVersion = 2,
				Gold = math.max(0, math.floor(tonumber(profile.Gold) or 0)),
				Diamonds = math.max(0, math.floor(tonumber(profile.Diamonds) or 0)),
				PlotLevel = math.clamp(math.floor(tonumber(profile.PlotLevel) or 1), 1, 99),
				Quests = incoming,
			}
		end)
	end)
	return ok
end

_G.QuestHardening = {
	MergeAndValidateQuests = mergeAndValidateQuests,
	ComputeUnread = computeUnread,
	SaveHardened = saveHardened,
}

if syncRemote and syncRemote:IsA("RemoteEvent") then
	for _, plr in ipairs(Players:GetPlayers()) do
		plr:SetAttribute("QuestHardeningReady", true)
	end
end
