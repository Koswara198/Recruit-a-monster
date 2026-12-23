local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local SkillConfig = require(ReplicatedStorage.Shared.SkillConfig)
local MonsterConfig = require(ReplicatedStorage.Shared.MonsterConfig)
local SizeConfig = require(ReplicatedStorage.Shared.SizeConfig)
local MutationConfig = require(ReplicatedStorage.Shared.MutationConfig)
local DataService = require(script.Parent.DataService)
local RebirthService = require(script.Parent.RebirthService)
local ShopService = require(script.Parent.ShopService)
local MonsterService = require(script.Parent.MonsterService)

local CFG = GameConfig.Economy
local EconomyService = {}

local fxRemote: RemoteEvent
local lastTick = {}   -- [Player] = os.clock()
local baseGoldCache = {} -- [monsterId] = gold/detik dasar

local function baseGold(monsterId: string): number
	local v = baseGoldCache[monsterId]
	if v == nil then
		if MonsterConfig.Monsters[monsterId] then
			v = MonsterConfig.GetStats(monsterId).GoldPerSecond
		else
			v = 0
		end
		baseGoldCache[monsterId] = v
	end
	return v
end

---------------------------------------------------------------------
-- Hook Tahap 7: bonus relatif dari Skill Tree Economy (0.2 = +20%)
---------------------------------------------------------------------
function EconomyService.GetSkillBonus(player: Player): number
	local data = DataService.Get(player)
	return data and SkillConfig.GetBonus(data.Skills, "GoldBoost") or 0
end

---------------------------------------------------------------------
-- Rumus income (HANYA dari monster yang ditaruh di plot: data.PlotPets)
-- Gold    = jumlah gold dasar pet di plot x (1 + bonus plot) x (1 + bonus skill)
-- Diamond = jumlah Diamond/menit menurut rarity pet di plot
---------------------------------------------------------------------
local function placedSet(data): { [string]: boolean }
	local set = {}
	for _, uid in data.PlotPets or {} do
		set[uid] = true
	end
	return set
end

function EconomyService.CalcGps(player: Player): number
	local data = DataService.Get(player)
	if not data then
		return 0
	end

	local placed = placedSet(data)
	local total = 0
	for _, m in data.Monsters do
		if placed[m.Uid] then
			total += baseGold(m.Id) * SizeConfig.GoldMult(m.Size) * MutationConfig.GoldMult(m.Mutation)
		end
	end

	local plotMult = 1 + CFG.PlotBonusPerLevel * (data.PlotLevel - 1)
	return total * plotMult * (1 + EconomyService.GetSkillBonus(player)) * ShopService.GetGoldMult(player)
		* RebirthService.GetGoldMult(player)
end

-- Diamond per DETIK dari pet di plot
function EconomyService.CalcDiamondRate(player: Player): number
	local data = DataService.Get(player)
	if not data then
		return 0
	end

	local placed = placedSet(data)
	local perMinute = 0
	for _, m in data.Monsters do
		if placed[m.Uid] then
			local cfg = MonsterConfig.Monsters[m.Id]
			perMinute += cfg and MutationConfig.Diamond(m.Mutation, CFG.DiamondPerMinute[cfg.Rarity] or 0) or 0
		end
	end
	return perMinute / 60 * ShopService.GetDiamondMult(player)
end

---------------------------------------------------------------------
-- API gold (dipakai Skill Tree di Tahap 7)
---------------------------------------------------------------------
local function validAmount(amount: any): boolean
	return type(amount) == "number" and amount == amount and amount > 0 and amount < math.huge
end

function EconomyService.AddGold(player: Player, amount: number): boolean
	local data = DataService.Get(player)
	if not data or not validAmount(amount) then
		return false
	end
	data.Gold = math.min(CFG.MaxGold, data.Gold + amount)
	DataService.Sync(player)
	return true
end

-- Return true jika gold cukup dan berhasil dikurangi
function EconomyService.SpendGold(player: Player, amount: number): boolean
	local data = DataService.Get(player)
	if not data or not validAmount(amount) or data.Gold < amount then
		return false
	end
	data.Gold -= amount
	DataService.Sync(player)
	return true
end

---------------------------------------------------------------------
-- API Diamond
---------------------------------------------------------------------
function EconomyService.AddDiamonds(player: Player, amount: number): boolean
	local data = DataService.Get(player)
	if not data or not validAmount(amount) then
		return false
	end
	data.Diamonds = math.min(CFG.MaxDiamonds, (data.Diamonds or 0) + amount)
	DataService.Sync(player)
	return true
end

-- Return true jika Diamond cukup (dibulatkan ke bawah) dan berhasil dikurangi
function EconomyService.SpendDiamonds(player: Player, amount: number): boolean
	local data = DataService.Get(player)
	if not data or not validAmount(amount) or math.floor(data.Diamonds or 0) < amount then
		return false
	end
	data.Diamonds -= amount
	DataService.Sync(player)
	return true
end

---------------------------------------------------------------------
-- Tick income
---------------------------------------------------------------------
local function tick()
	local now = os.clock()
	for _, player in Players:GetPlayers() do
		local data = DataService.Get(player)
		if data then
			local last = lastTick[player] or now
			lastTick[player] = now
			local dt = math.min(now - last, CFG.MaxDelta)

			local gps = EconomyService.CalcGps(player)
			if dt > 0 and gps > 0 then
				data.Gold = math.min(CFG.MaxGold, data.Gold + gps * dt)
			end
			local dps = EconomyService.CalcDiamondRate(player)
			if dt > 0 and dps > 0 then
				data.Diamonds = math.min(CFG.MaxDiamonds, (data.Diamonds or 0) + dps * dt)
			end
			DataService.Sync(player)
			player:SetAttribute("GoldPerSecond", math.floor(gps * 10 + 0.5) / 10)
			player:SetAttribute("DiamondsPerMinute", math.floor(dps * 600 + 0.5) / 10)
		end
	end
end

---------------------------------------------------------------------
-- Gold dari kill
---------------------------------------------------------------------
local function onWildDied(entry)
	local player = entry.LastAttacker
	if not player or not player.Parent then
		return
	end
	local biome = MonsterConfig.Biomes[entry.Biome]
	if not biome then
		return
	end
	local k = CFG.KillGold
	local amount = math.floor(k.Base * biome.Difficulty * (k.TierMult[entry.Tier] or 1) * ShopService.GetGoldMult(player) * RebirthService.GetGoldMult(player) + 0.5)
	local pos = entry.Root.Position + Vector3.new(0, entry.Root.Size.Y / 2 + 3, 0)
	if amount > 0 and EconomyService.AddGold(player, amount) then
		fxRemote:FireClient(player, "Gold", pos, amount)
	end

	-- Boss / Elite menjatuhkan Diamond
	local diamonds = math.floor((CFG.KillDiamond[entry.Tier] or 0) * ShopService.GetDiamondMult(player) + 0.5)
	if diamonds > 0 and EconomyService.AddDiamonds(player, diamonds) then
		fxRemote:FireClient(player, "Diamond", pos + Vector3.new(0, 2.5, 0), diamonds)
	end
end

function EconomyService.Init()
	fxRemote = ReplicatedStorage.Remotes.CombatFx
	MonsterService.WildDied:Connect(onWildDied)

	Players.PlayerRemoving:Connect(function(player)
		lastTick[player] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(CFG.TickInterval)
			local ok, err = pcall(tick)
			if not ok then
				warn("[EconomyService] tick gagal: " .. tostring(err))
			end
		end
	end)
end

return EconomyService