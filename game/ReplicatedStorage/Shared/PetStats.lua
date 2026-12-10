---------------------------------------------------------------------
-- PetStats
-- Satu sumber angka pet: Gold/dtk, Diamond/dtk, ATK, HP, rarity, harga jual.
-- Dipakai server (validasi/harga jual) dan client (tampilan, filter, urutan).
---------------------------------------------------------------------
local MonsterConfig = require(script.Parent.MonsterConfig)
local GameConfig = require(script.Parent.GameConfig)
local SizeConfig = require(script.Parent.SizeConfig)
local MutationConfig = require(script.Parent.MutationConfig)

local ECO = GameConfig.Economy
local PetStats = {}

local rarityIndex = {}
for i, name in MonsterConfig.RarityOrder do
	rarityIndex[name] = i
end
PetStats.RarityIndex = rarityIndex

-- Pilihan urutan di UI (Key = nama field pada hasil PetStats.Get)
PetStats.SortKeys = {
	{ Key = "Rarity", Label = "Rarity" },
	{ Key = "Gps", Label = "Gold/dtk" },
	{ Key = "Dps", Label = "Diamond/dtk" },
	{ Key = "Atk", Label = "ATK" },
	{ Key = "Hp", Label = "HP" },
	{ Key = "SizeRank", Label = "Ukuran" },
	{ Key = "MutationRank", Label = "Mutasi" },
}

local cache = {}

function PetStats.GetSellPrice(monsterId: string, sizeName: string?, mutationName: string?): number
	local cfg = MonsterConfig.Monsters[monsterId]
	if not cfg then
		return 0
	end
	local gps = (MonsterConfig.GetStats(monsterId).GoldPerSecond or 0)
		* SizeConfig.GoldMult(sizeName) * MutationConfig.GoldMult(mutationName)
	return math.max(ECO.Sell.MinPrice, math.floor(gps * ECO.Sell.GoldSeconds + 0.5))
end

-- Mengembalikan { Id, Name, DisplayName, Size, SizeColor, SizeRank, Mutation, MutationColor, MutationRank,
--                 Rarity, RarityIndex, Role, Gps, Dps, Atk, Hp, SellPrice } atau nil
-- sizeName / mutationName (opsional) = trait pet ini (lihat SizeConfig & MutationConfig).
-- Nilai tak dikenal dianggap tanpa trait. Ukuran & mutasi saling dikalikan.
-- Atk/Hp = stat x ukuran x mutasi; Gps = Gold x ukuran x mutasi; Dps = Diamond (hanya dipengaruhi mutasi).
function PetStats.Get(monsterId: string, sizeName: string?, mutationName: string?)
	local size = SizeConfig.Get(sizeName)
	local sizeKey = size and sizeName or nil
	local mut = MutationConfig.Get(mutationName)
	local mutKey = mut and mut.Key or nil -- kunci kanonis, mis. "Gold+Rainbow"
	local cacheKey = monsterId .. "|" .. (sizeKey or "") .. "|" .. (mutKey or "")
	local c = cache[cacheKey]
	if c ~= nil then
		return c or nil
	end
	local cfg = MonsterConfig.Monsters[monsterId]
	if not cfg then
		cache[cacheKey] = false
		return nil
	end
	local stats = MonsterConfig.GetStats(monsterId)
	local statMult = SizeConfig.StatMult(sizeKey) * MutationConfig.StatMult(mutKey)
	local info = {
		Id = monsterId,
		Name = cfg.Name,
		DisplayName = cfg.Name .. (mut and (" [" .. mut.Text .. "]") or "") .. (size and (" [" .. size.Label:upper() .. "]") or ""), -- satu baris, untuk dialog
		MutationText = mut and mut.Text or nil, -- "GOLD + RAINBOW"
		SizeText = size and size.Label:upper() or nil, -- "BIG"
		Size = sizeKey,
		SizeColor = size and size.Color or nil,
		SizeRank = sizeKey and SizeConfig.Rank[sizeKey] or 0,
		Mutation = mutKey,
		MutationColor = mut and mut.Color or nil,
		MutationRank = mut and mut.SortRank or 0, -- makin banyak mutasi makin tinggi, lalu yang terlangka
		Rarity = cfg.Rarity,
		RarityIndex = rarityIndex[cfg.Rarity] or 0,
		Role = cfg.Role,
		Gps = (stats.GoldPerSecond or 0) * SizeConfig.GoldMult(sizeKey) * MutationConfig.GoldMult(mutKey),
		Dps = MutationConfig.Diamond(mutKey, ECO.DiamondPerMinute[cfg.Rarity] or 0) / 60, -- Diamond per DETIK
		Atk = math.floor((stats.Damage or 0) * statMult + 0.5),
		Hp = math.floor((stats.HP or 0) * statMult + 0.5),
		SellPrice = PetStats.GetSellPrice(monsterId, sizeKey, mutKey),
	}
	cache[cacheKey] = info
	return info
end

-- 3.2 -> "3.2", 12 -> "12", 0.0033 -> "0.003", 0 -> "0"
function PetStats.FormatNumber(n: number, decimals: number?): string
	local s = string.format("%." .. (decimals or 1) .. "f", n)
	if s:find("%.") then
		s = s:gsub("0+$", ""):gsub("%.$", "")
	end
	return s
end

function PetStats.FormatGold(n: number): string
	local s = tostring(math.floor(n))
	local formatted = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (formatted:gsub("^,", ""))
end

return PetStats
