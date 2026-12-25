local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local remotesFolder = ReplicatedStorage:WaitForChild("QuestRemotes", 5)
if not remotesFolder then
	return
end

local hookEvent = remotesFolder:FindFirstChild("QuestGameplayHook")
if not hookEvent then
	hookEvent = Instance.new("RemoteEvent")
	hookEvent.Name = "QuestGameplayHook"
	hookEvent.Parent = remotesFolder
end

local ALLOWED_METRICS = {
	recruits = true,
	rare_recruits = true,
	equipped = true,
	plot_placed = true,
	wild_kills = true,
	elite_kills = true,
	miniboss_kills = true,
	worldboss_kills = true,
	squad_orders = true,
	gold_earned = true,
}

local RARE_SET = {
	Rare = true,
	Epic = true,
	Legendary = true,
	Mythic = true,
}

local function safeRecord(player: Player, metric: string, amount: number?, meta)
	if not player or not player.Parent then
		return
	end
	if not ALLOWED_METRICS[metric] then
		return
	end
	local qty = math.clamp(math.floor(tonumber(amount) or 1), 1, 25)
	local api = _G.QuestServiceAPI
	if not api or typeof(api.Record) ~= "function" then
		return
	end

	-- Economy rule: Normal & Common kills never yield Diamonds
	local cleanMeta = {}
	if typeof(meta) == "table" then
		if typeof(meta.rarity) == "string" then
			cleanMeta.rarity = meta.rarity
		end
		if typeof(meta.monsterType) == "string" then
			cleanMeta.monsterType = meta.monsterType
		end
	end

	if metric == "rare_recruits" then
		local rarity = cleanMeta.rarity
		if not rarity or not RARE_SET[rarity] then
			return
		end
	end

	if (metric == "wild_kills" or metric == "elite_kills" or metric == "miniboss_kills" or metric == "worldboss_kills")
		and (cleanMeta.monsterType == "Normal" or cleanMeta.monsterType == "Common") then
		cleanMeta.diamondYield = 0
	end

	api.Record(player, metric, qty, cleanMeta)
end

-- BindableFunction/BindableEvent on ServerScriptService for clean server-to-server hooks
local serverHooks = ServerScriptService:FindFirstChild("QuestServerHooks")
if not serverHooks then
	serverHooks = Instance.new("BindableEvent")
	serverHooks.Name = "QuestServerHooks"
	serverHooks.Parent = ServerScriptService
end

serverHooks.Event:Connect(function(player: Player, metric: string, amount: number?, meta)
	safeRecord(player, metric, amount, meta)
end)

-- Rate-limited server verification for client-triggered squad orders only
local lastOrderAt: { [number]: number } = {}
hookEvent.OnServerEvent:Connect(function(player: Player, actionName: string)
	if actionName ~= "squad_order" then
		return
	end
	local now = os.clock()
	if lastOrderAt[player.UserId] and (now - lastOrderAt[player.UserId]) < 1.0 then
		return
	end
	lastOrderAt[player.UserId] = now
	safeRecord(player, "squad_orders", 1, { monsterType = "SquadOrder" })
end)

-- Helper module/API for other server scripts
local HooksAPI = {}
function HooksAPI.RecordRecruit(player: Player, rarity: string?, count: number?)
	safeRecord(player, "recruits", count or 1, { rarity = rarity })
	if rarity and RARE_SET[rarity] then
		safeRecord(player, "rare_recruits", count or 1, { rarity = rarity })
	end
end
function HooksAPI.RecordEquip(player: Player, count: number?)
	safeRecord(player, "equipped", count or 1)
end
function HooksAPI.RecordPlotPlace(player: Player, count: number?)
	safeRecord(player, "plot_placed", count or 1)
end
function HooksAPI.RecordKill(player: Player, tier: string?, count: number?)
	local t = tier or "wild"
	if t == "elite" then
		safeRecord(player, "elite_kills", count or 1, { monsterType = "Elite", diamondYield = 0 })
	elseif t == "miniboss" then
		safeRecord(player, "miniboss_kills", count or 1, { monsterType = "MiniBoss", diamondYield = 0 })
	elseif t == "worldboss" then
		safeRecord(player, "worldboss_kills", count or 1, { monsterType = "WorldBoss", diamondYield = 0 })
	else
		safeRecord(player, "wild_kills", count or 1, { monsterType = "Normal", diamondYield = 0 })
	end
end
function HooksAPI.RecordSquadOrder(player: Player)
	safeRecord(player, "squad_orders", 1)
end

_G.QuestGameplayHooks = HooksAPI
