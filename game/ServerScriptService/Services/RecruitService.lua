local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local SkillConfig = require(ReplicatedStorage.Shared.SkillConfig)
local MonsterConfig = require(ReplicatedStorage.Shared.MonsterConfig)
local SizeConfig = require(ReplicatedStorage.Shared.SizeConfig)
local MutationConfig = require(ReplicatedStorage.Shared.MutationConfig)
local TraitUtil = require(ReplicatedStorage.Shared.TraitUtil)
local DataService = require(script.Parent.DataService)
local ShopService = require(script.Parent.ShopService)
local MonsterService = require(script.Parent.MonsterService)

local CFG = GameConfig.Recruit
local RecruitService = {}

local rng = Random.new()
local resultRemote: RemoteEvent
local notifyRemote: RemoteEvent

local rarityIndex = {}
for i, name in MonsterConfig.RarityOrder do
	rarityIndex[name] = i
end

---------------------------------------------------------------------
-- Peluang
---------------------------------------------------------------------
-- Bonus relatif dari Skill Tree Recruitment (0.2 = peluang x1.2).
-- Tahap 7: isi fungsi ini dengan membaca level skill dari data.Skills.
function RecruitService.GetSkillBonus(player: Player): number
	local data = DataService.Get(player)
	return data and SkillConfig.GetBonus(data.Skills, "RecruitChance") or 0
end

-- Peluang akhir = peluang rarity x pengali tier x (1 + bonus skill), dibatasi MaxChance.
-- Publik supaya UI/Tahap lain bisa menampilkan peluang yang sama persis dengan yang dipakai server.
function RecruitService.GetChance(player: Player, monsterId: string, tierName: string): number
	if type(CFG.DebugForceChance) == "number" then
		return CFG.DebugForceChance
	end
	local cfg = MonsterConfig.Monsters[monsterId]
	if not cfg then
		return 0
	end
	local base = MonsterConfig.Rarities[cfg.Rarity].RecruitChance
	local tierMult = CFG.TierMult[tierName] or 1
	local chance = base * tierMult * (1 + RecruitService.GetSkillBonus(player))
		* ShopService.GetRecruitMult(player, cfg.Rarity) * ShopService.GetServerLuck()
	return math.clamp(chance, 0, CFG.MaxChance)
end

---------------------------------------------------------------------
-- Roll saat monster liar mati
---------------------------------------------------------------------
-- Trait ukuran (Big/Huge/Colossal/Titan): satu undian per rekrut yang BERHASIL.
-- Peluang tiap ukuran saling lepas (jumlahnya < 1); sisanya = ukuran normal (tanpa trait).
local function rollSize(): string?
	local forced = SizeConfig.DebugForce
	if type(forced) == "string" and SizeConfig.Sizes[forced] then
		return forced
	end
	local r = rng:NextNumber()
	local acc = 0
	for i = #SizeConfig.Order, 1, -1 do -- mulai dari yang paling langka
		local name = SizeConfig.Order[i]
		acc += SizeConfig.Sizes[name].Chance
		if r < acc then
			return name
		end
	end
	return nil
end

RecruitService.RollSize = rollSize -- publik supaya peluang bisa diuji / dipakai tahap lain

-- Mutasi (Gold/Diamond/Rainbow): undian terpisah dari ukuran, juga sekali per rekrut yang BERHASIL.
local function rollMutation(player: Player?): string?
	local forced = MutationConfig.DebugForce
	if type(forced) == "string" then
		local m = MutationConfig.Get(forced) -- boleh tumpukan, mis. "Gold+Rainbow"
		if m then
			return m.Key
		end
	end
	-- Tiap mutasi diundi SENDIRI-SENDIRI, jadi bisa menumpuk (Gold + Diamond + Rainbow sekaligus)
	local mutMult = player and ShopService.GetMutationMult(player) or 1 -- pass x2 Mutation Chance
	local picked = {}
	for _, name in MutationConfig.Order do
		if rng:NextNumber() < MutationConfig.Mutations[name].Chance * mutMult then
			table.insert(picked, name)
		end
	end
	if #picked == 0 then
		return nil
	end
	return table.concat(picked, "+")
end
RecruitService.RollMutation = rollMutation

local function sendResult(player: Player, status: string, entry, chance: number, sizeName: string?, mutationName: string?)
	local pos = entry.Root and entry.Root.Parent and entry.Root.Position or nil
	resultRemote:FireClient(player, status, entry.MonsterId, entry.Tier, chance, sizeName, pos, mutationName)
end

-- Catatan: `entry` dari BindableEvent adalah SALINAN table, jadi hanya dibaca di sini.
local function onWildDied(entry)
	local player = entry.LastAttacker
	if not player or not player.Parent then
		return -- tidak ada penyerang, atau sudah keluar: tidak ada roll
	end
	local data = DataService.Get(player)
	if not data then
		return
	end

	local monsterId = entry.MonsterId
	local cfg = MonsterConfig.Monsters[monsterId]
	if not cfg then
		return
	end
	local chance = RecruitService.GetChance(player, monsterId, entry.Tier)

	-- Inventory penuh: roll TIDAK dilakukan, jadi kesempatan tidak terbuang percuma
	if #data.Monsters >= ShopService.GetMaxInventory(player) then
		sendResult(player, "Full", entry, chance)
		return
	end

	local success = rng:NextNumber() < chance
	if not success then
		sendResult(player, "Failed", entry, chance)
		return
	end

	local sizeName = rollSize()
	local mutationName = rollMutation(player)
	local granted = MonsterService.GrantMonster(player, monsterId, sizeName, mutationName)
	if not granted then
		sendResult(player, "Full", entry, chance) -- jaga-jaga (race condition)
		return
	end
	sendResult(player, "Success", entry, chance, sizeName, mutationName)

	local idx = rarityIndex[cfg.Rarity]
	local sizeRank = sizeName and SizeConfig.Rank[sizeName] or 0
	local mut = MutationConfig.Get(mutationName)
	local mutRank = mut and mut.Rank or 0
	local hasTraits = sizeName ~= nil or mut ~= nil
	local traitChance = TraitUtil.Chance(sizeName, mutationName) -- peluang gabungan semua trait yang didapat

	local announce = idx >= rarityIndex[CFG.AnnounceFrom]
		or (sizeRank > 0 and sizeRank >= SizeConfig.Rank[SizeConfig.AnnounceFrom])
		or (mutRank > 0 and mutRank >= MutationConfig.Rank[MutationConfig.AnnounceFrom])
		or (mut ~= nil and mut.Count >= 2)
		or (hasTraits and traitChance <= TraitUtil.AnnounceChance)
	if announce then
		-- "Nama [MUTASI] [UKURAN] (Rarity)  1/N!" -> urutan: nama, mutasi, ukuran
		local text = ("%s merekrut %s (%s)"):format(player.DisplayName, TraitUtil.FullName(cfg.Name, sizeName, mutationName), cfg.Rarity)
		if hasTraits then
			text ..= "  " .. TraitUtil.Format(traitChance)
		end
		notifyRemote:FireAllClients(text .. "!", false)
	end

	local save = idx >= rarityIndex[CFG.SaveFrom]
		or (sizeRank > 0 and sizeRank >= SizeConfig.Rank[SizeConfig.SaveFrom])
		or mut ~= nil
	if save then
		task.spawn(DataService.Save, player) -- rekrut langka/besar/bermutasi jangan sampai hilang saat crash
	end
end

function RecruitService.Init()
	resultRemote = ReplicatedStorage.Remotes.RecruitResult
	notifyRemote = ReplicatedStorage.Remotes.Notify
	MonsterService.WildDied:Connect(onWildDied)
end

return RecruitService