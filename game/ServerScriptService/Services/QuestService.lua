-- QuestService: quest tutorial, harian, mingguan, dan login streak (server-authoritative).
-- Data disimpan di data pemain (data.Quests) lewat DataService; hadiah lewat
-- EconomyService / ItemService / ShopService. Client hanya meminta klaim.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Services = script.Parent
local DataService = require(Services.DataService)
local EconomyService = require(Services.EconomyService)
local ItemService = require(Services.ItemService)
local ShopService = require(Services.ShopService)
local MonsterService = require(Services.MonsterService)
local RecruitService = require(Services.RecruitService)
local ArmyService = require(Services.ArmyService)

local Config = require(ReplicatedStorage.QuestShared.GameConfig).Defaults.Quests

local DAY = 86400
local COMMON = { Common = true, Uncommon = true }

local QuestService = {}

local syncRemote, claimRemote, streakRemote, acceptRemote
local dirty, lastGold, lastClaim = {}, {}, {}

local byId, dailyById = {}, {}
for _, def in Config.Tutorial do
	byId[def.id] = def
end
for _, def in Config.Weekly do
	byId[def.id] = def
end
for _, def in Config.DailyPool do
	byId[def.id] = def
	dailyById[def.id] = def
end

local function dayKey(): number
	return os.time() // DAY
end

local function weekKey(): number
	return (os.time() + 3 * DAY) // (7 * DAY) -- minggu mulai Senin 00:00 UTC
end

local function pickDaily(day: number)
	local rng = Random.new(day * 7919 + 104729)
	local pool = table.clone(Config.DailyPool)
	local ids = {}
	for _ = 1, math.min(Config.DailyCount, #pool) do
		table.insert(ids, table.remove(pool, rng:NextInteger(1, #pool)).id)
	end
	return ids
end

-- State quest pemain (dibuat / direset bila perlu)
local function getState(player: Player)
	local data = DataService.Get(player)
	if not data then
		return nil
	end
	local q = data.Quests
	if type(q) ~= "table" or q.v ~= 3 then
		q = { v = 3, Day = 0, Week = 0, DailyIds = {}, P = {}, C = {}, StreakCount = 0, StreakDay = 0 }
		data.Quests = q
	end
	local day, week = dayKey(), weekKey()
	if q.Day ~= day then
		q.Day = day
		q.DailyIds = pickDaily(day)
		for id in dailyById do
			q.P[id], q.C[id] = nil, nil
		end
		dirty[player] = true
	end
	if q.Week ~= week then
		q.Week = week
		for _, def in Config.Weekly do
			q.P[def.id], q.C[def.id] = nil, nil
		end
		dirty[player] = true
	end
	return q, data
end

local function activeDefs(q)
	local list = {}
	for _, def in Config.Tutorial do
		table.insert(list, def)
	end
	for _, id in q.DailyIds do
		if dailyById[id] then
			table.insert(list, dailyById[id])
		end
	end
	for _, def in Config.Weekly do
		table.insert(list, def)
	end
	return list
end

local NPC_RANGE = 25

local function npcModel()
	local npcs = workspace:FindFirstChild("QuestNPCs")
	return npcs and npcs:FindFirstChild("QuestMaster")
end

local function atNpc(player: Player): boolean
	local npc = npcModel()
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	return npc ~= nil and root ~= nil and (root.Position - npc:GetPivot().Position).Magnitude <= NPC_RANGE
end

local function storyState(q)
	local st = q.Story
	if type(st) ~= "table" then
		st = { step = 1, accepted = false, progress = 0 }
		q.Story = st
	end
	return st, Config.Story[st.step]
end

local function setProgress(player: Player, q, def, value: number)
	if q.C[def.id] then
		return
	end
	local old = q.P[def.id] or 0
	local new = math.min(def.target, math.floor(value))
	if new > old then
		q.P[def.id] = new
		dirty[player] = true
	end
end

-- Catat kejadian (kill, rekrut, perintah pasukan, gold)
function QuestService.Record(player: Player, metric: string, amount: number?)
	if not player or not player.Parent then
		return
	end
	local q = getState(player)
	if not q then
		return
	end
	for _, def in activeDefs(q) do
		if def.metric == metric then
			setProgress(player, q, def, (q.P[def.id] or 0) + (amount or 1))
		end
	end
	local st, story = storyState(q)
	if story and st.accepted and story.metric == metric and st.progress < story.target then
		st.progress = math.min(story.target, st.progress + (amount or 1))
		dirty[player] = true
	end
end

local function streakInfo(q)
	local today = dayKey()
	local canClaim = q.StreakDay ~= today
	local count = q.StreakCount
	if canClaim and q.StreakDay ~= today - 1 then
		count = 0 -- terlewat: mulai lagi
	end
	local nextCount = canClaim and count + 1 or count
	local day = (math.max(1, nextCount) - 1) % 7 + 1
	return canClaim, count, day
end

local function push(player: Player, talk: boolean?)
	local q = getState(player)
	if not q then
		return
	end
	dirty[player] = nil
	local unread = 0
	local function row(def)
		local progress, claimed = q.P[def.id] or 0, q.C[def.id] == true
		if progress >= def.target and not claimed then
			unread += 1
		end
		return { id = def.id, title = def.title, target = def.target, progress = progress, claimed = claimed, rewardText = def.rewardText }
	end
	local tutorial, daily, weekly = {}, {}, {}
	for _, def in Config.Tutorial do
		table.insert(tutorial, row(def))
	end
	for _, id in q.DailyIds do
		if dailyById[id] then
			table.insert(daily, row(dailyById[id]))
		end
	end
	for _, def in Config.Weekly do
		table.insert(weekly, row(def))
	end
	local canClaim, count, day = streakInfo(q)
	if canClaim then
		unread += 1
	end
	local reward = Config.StreakRewards[day]
	local st, def = storyState(q)
	local story = { done = def == nil, total = #Config.Story }
	if def then
		story.talk = def.talk
		story.id, story.title, story.target, story.rewardText = def.id, def.title, def.target, def.rewardText
		story.progress, story.accepted, story.step = st.progress, st.accepted, st.step
		if st.accepted and st.progress >= def.target then
			unread += 1
		end
	end
	syncRemote:FireClient(player, {
		talk = talk,
		story = story,
		unread = unread,
		tutorial = tutorial,
		daily = daily,
		weekly = weekly,
		streak = { day = day, streakCount = count, canClaim = canClaim, rewardLabel = reward and reward.label or ("Day " .. day) },
	})
end

local function grant(player: Player, reward)
	if reward.gold and reward.gold > 0 then
		EconomyService.AddGold(player, reward.gold)
	end
	if reward.diamonds and reward.diamonds > 0 then
		EconomyService.AddDiamonds(player, reward.diamonds)
	end
	if reward.item then
		ItemService.GiveItem(player, reward.item, 1)
	end
	if reward.serverLuckSec then
		ShopService.GrantLuckBoost(player, reward.serverLuckSec)
	end
	-- hadiah quest tidak dihitung sebagai "gold dikumpulkan"
	local data = DataService.Get(player)
	lastGold[player] = data and data.Gold
end

local function throttled(player: Player): boolean
	local now = os.clock()
	if now - (lastClaim[player] or 0) < 0.3 then
		return true
	end
	lastClaim[player] = now
	return false
end

local function onClaim(player: Player, id: any)
	if type(id) ~= "string" or throttled(player) then
		return
	end
	local q = getState(player)
	if not q then
		return
	end
	local st, story = storyState(q)
	if story and id == story.id then
		-- cerita hanya bisa diklaim di dekat QuestMaster
		if not st.accepted or st.progress < story.target or not atNpc(player) then
			return
		end
		if story.item and not ItemService.GiveItem(player, story.item, 1) then
			return
		end
		st.step, st.progress, st.accepted = st.step + 1, 0, false -- bab berikutnya ditawarkan lewat dialog
		grant(player, { gold = story.gold, diamonds = story.diamonds })
		push(player)
		if claimRemote then
			claimRemote:FireClient(player, id)
		end
		return
	end
	local def = byId[id]
	if not q or not def or q.C[id] or (q.P[id] or 0) < def.target then
		return
	end
	if dailyById[id] and not table.find(q.DailyIds, id) then
		return
	end
	q.C[id] = true
	grant(player, def)
	push(player)
	if claimRemote then
		claimRemote:FireClient(player, id)
	end
end

local function onClaimStreak(player: Player)
	if throttled(player) then
		return
	end
	local q = getState(player)
	if not q then
		return
	end
	local canClaim, count, day = streakInfo(q)
	if not canClaim then
		return
	end
	q.StreakCount = count + 1
	q.StreakDay = dayKey()
	grant(player, Config.StreakRewards[day])
	push(player)
	if streakRemote then
		streakRemote:FireClient(player)
	end
end

-- Progres yang dibaca dari keadaan pemain (pasukan, plot, level plot, gold)
local function poll(player: Player)
	local q, data = getState(player)
	if not q then
		return
	end
	local values = {
		equipped = data.Army and #data.Army or 0,
		plot_placed = data.PlotPets and #data.PlotPets or 0,
		plot_level = data.PlotLevel or 1,
	}
	for _, def in activeDefs(q) do
		local v = values[def.metric]
		if v then
			setProgress(player, q, def, v)
		end
	end
	local gold = data.Gold
	if lastGold[player] and gold > lastGold[player] then
		QuestService.Record(player, "gold_earned", gold - lastGold[player])
	end
	lastGold[player] = gold
end

local function onWildDied(entry)
	local killer = entry.LastAttacker
	if killer then
		QuestService.Record(killer, "kills")
		QuestService.Record(killer, "wild_kills")
		if entry.Tier == "Elite" then
			QuestService.Record(killer, "elite_kills")
		end
	end
	if entry.Tier == "MiniBoss" or entry.Tier == "WorldBoss" then
		local metric = entry.Tier == "MiniBoss" and "miniboss_kills" or "worldboss_kills"
		local credited = entry.Damagers or (killer and { [killer] = true }) or {}
		for player in credited do
			QuestService.Record(player, metric)
		end
	end
end

local function ensureRemote(folder: Instance, name: string): RemoteEvent
	local remote = folder:FindFirstChild(name)
	if not remote then
		remote = Instance.new("RemoteEvent")
		remote.Name = name
		remote.Parent = folder
	end
	return remote :: RemoteEvent
end

function QuestService.Init()
	local folder = ReplicatedStorage:FindFirstChild("QuestRemotes")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "QuestRemotes"
		folder.Parent = ReplicatedStorage
	end
	syncRemote = ensureRemote(folder, "QuestSync")
	claimRemote = ensureRemote(folder, "QuestClaimRequest")
	streakRemote = ensureRemote(folder, "QuestClaimStreakRequest")
	acceptRemote = ensureRemote(folder, "QuestAcceptRequest")

	claimRemote.OnServerEvent:Connect(onClaim)
	streakRemote.OnServerEvent:Connect(onClaimStreak)
	-- client meminta data saat UI-nya siap
	local lastSync = {}
	syncRemote.OnServerEvent:Connect(function(player)
		local now = os.clock()
		if now - (lastSync[player] or 0) < 0.5 then
			return
		end
		lastSync[player] = now
		poll(player)
		push(player)
	end)

	MonsterService.WildDied:Connect(onWildDied)
	RecruitService.OnGranted = function(player, rarity)
		QuestService.Record(player, "recruits")
		if not COMMON[rarity] then
			QuestService.Record(player, "rare_recruits")
		end
	end
	ArmyService.OnCommand = function(player)
		QuestService.Record(player, "squad_orders")
	end

	local npcs = workspace:FindFirstChild("QuestNPCs")
	-- bicara = klik / tap badan QuestMaster
	local npc = npcModel()
	if npc then
		local prompt = npc:FindFirstChildWhichIsA("ProximityPrompt", true)
		if prompt then
			prompt.Enabled = false
		end
		local click = npc:FindFirstChildOfClass("ClickDetector") or Instance.new("ClickDetector")
		click.MaxActivationDistance = 20
		click.Parent = npc
		click.MouseClick:Connect(function(player)
			poll(player)
			push(player, true)
		end)
	end

	acceptRemote.OnServerEvent:Connect(function(player)
		if throttled(player) or not atNpc(player) then
			return
		end
		local q = getState(player)
		if not q then
			return
		end
		local st, story = storyState(q)
		if story and not st.accepted then
			st.accepted = true
			push(player)
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		dirty[player], lastGold[player], lastClaim[player], lastSync[player] = nil, nil, nil, nil
	end)

	task.spawn(function()
		while true do
			task.wait(1)
			for _, player in Players:GetPlayers() do
				poll(player)
				if dirty[player] then
					push(player)
				end
			end
		end
	end)
end

return QuestService
