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
local ItemService = require(script.Parent.ItemService)
local RebirthService = require(script.Parent.RebirthService)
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
		* ItemService.GetRecruitMult(player, cfg.Rarity) -- Dark Clover / Infinity Bracelet
		* RebirthService.GetRecruitMult(player) -- bonus permanen Rebirth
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
		-- Mutation Item (luck per mutasi, event-aware) + Infinity Bracelet
		local luck = player and ItemService.GetMutationMult(player, name) or 1
		if rng:NextNumber() < MutationConfig.Mutations[name].Chance * mutMult * luck then
			table.insert(picked, name)
		end
	end
	if #picked == 0 then
		return nil
	end
	return table.concat(picked, "+")
end
RecruitService.RollMutation = rollMutation

---------------------------------------------------------------------
-- Tawaran rekrut: setelah roll berhasil, pemain memilih Rekrut / Lepaskan.
-- Server memegang semua state; client hanya mengirim keputusan untuk tawaran yang sedang aktif.
-- Satu tawaran aktif per pemain, sisanya antre. Tidak memilih = otomatis direkrut (tidak ada yang hilang).
---------------------------------------------------------------------
local OFFER_TIMEOUT = 20 -- detik
local MAX_QUEUE = 20 -- melebihi ini langsung direkrut tanpa panel
local offerRemote: RemoteEvent
local decisionRemote: RemoteEvent
local states = {} -- [Player] = { Queue = {offer}, Active = offer? }
local nextOfferId = 0

local function sendRaw(player: Player, status: string, monsterId: string, tier: string?, chance: number, sizeName: string?, pos: Vector3?, mutationName: string?)
	resultRemote:FireClient(player, status, monsterId, tier, chance, sizeName, pos, mutationName)
end

-- Catatan: `entry` dari BindableEvent adalah SALINAN table, jadi hanya dibaca di sini.
local function sendResult(player: Player, status: string, entry, chance: number, sizeName: string?, mutationName: string?)
	local pos = entry.Root and entry.Root.Parent and entry.Root.Position or nil
	sendRaw(player, status, entry.MonsterId, entry.Tier, chance, sizeName, pos, mutationName)
end

-- Beri monster ke pemain (setelah dia memilih Rekrut), lalu pengumuman + simpan.
local function grantOffer(player: Player, offer)
	local data = DataService.Get(player)
	local cfg = MonsterConfig.Monsters[offer.MonsterId]
	if not data or not cfg then
		return
	end
	local sizeName, mutationName = offer.Size, offer.Mutation

	-- Inventory bisa penuh di antara tawaran dibuat dan dijawab
	if #data.Monsters >= ShopService.GetMaxInventory(player) then
		sendRaw(player, "Full", offer.MonsterId, offer.Tier, offer.Chance, nil, offer.Pos, nil)
		return
	end
	local granted = MonsterService.GrantMonster(player, offer.MonsterId, sizeName, mutationName)
	if not granted then
		sendRaw(player, "Full", offer.MonsterId, offer.Tier, offer.Chance, nil, offer.Pos, nil)
		return
	end
	-- "Accepted" = sukses, tapi tanpa animasi suspense (hasil sudah terlihat di panel tawaran)
	sendRaw(player, "Accepted", offer.MonsterId, offer.Tier, offer.Chance, sizeName, offer.Pos, mutationName)
	if RecruitService.OnGranted then
		task.spawn(RecruitService.OnGranted, player, cfg.Rarity) -- dipakai QuestService
	end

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

local resolveOffer

local function activateNext(player: Player)
	local st = states[player]
	if not st or st.Active then
		return
	end
	local offer = table.remove(st.Queue, 1)
	if not offer then
		return
	end
	st.Active = offer
	offer.Expires = workspace:GetServerTimeNow() + OFFER_TIMEOUT
	offerRemote:FireClient(player, offer.Id, offer.MonsterId, offer.Tier, offer.Size, offer.Mutation, offer.Expires, offer.Chance)
	task.delay(OFFER_TIMEOUT + 1, function() -- +1 detik toleransi latensi; tidak dijawab = rekrut otomatis
		if states[player] == st and st.Active == offer then
			resolveOffer(player, offer, true)
		end
	end)
end

function resolveOffer(player: Player, offer, accept: boolean)
	local st = states[player]
	if not st or st.Active ~= offer then
		return
	end
	st.Active = nil
	if accept then
		grantOffer(player, offer)
	else
		notifyRemote:FireClient(player, "Monster dilepaskan.", false)
	end
	activateNext(player)
end

local function rollFor(player: Player?, entry)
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

	-- Roll sukses: undi ukuran + mutasi sekarang, tapi monster baru masuk setelah pemain memilih Rekrut
	local offer = {
		MonsterId = monsterId,
		Tier = entry.Tier,
		Chance = chance,
		Size = rollSize(),
		Mutation = rollMutation(player),
		Pos = entry.Root and entry.Root.Parent and entry.Root.Position or nil,
	}
	local st = states[player]
	if not st then
		st = { Queue = {}, Active = nil }
		states[player] = st
	end
	if #st.Queue >= MAX_QUEUE then
		grantOffer(player, offer)
		return
	end
	nextOfferId += 1
	offer.Id = nextOfferId
	table.insert(st.Queue, offer)
	activateNext(player)
end

local BOSS_MIN_DAMAGE = 0.10 -- minimal 10% MaxHP boss untuk dapat undian

-- Mini Boss & World Boss: semua yang damage-nya >= BOSS_MIN_DAMAGE dapat undian masing-masing.
-- Monster lain: hanya penyerang terakhir.
local function onWildDied(entry)
	if (entry.Tier == "MiniBoss" or entry.Tier == "WorldBoss") then
		local need = entry.MaxHealth * BOSS_MIN_DAMAGE
		for player, total in entry.DamageBy or {} do
			if total >= need then
				task.spawn(rollFor, player, entry)
			elseif player.Parent then
				notifyRemote:FireClient(player, "Damage kamu ke boss belum 10%, tidak dapat undian rekrut.", false)
			end
		end
	else
		rollFor(entry.LastAttacker, entry)
	end
end

function RecruitService.Init()
	resultRemote = ReplicatedStorage.Remotes.RecruitResult
	notifyRemote = ReplicatedStorage.Remotes.Notify
	local remotes = ReplicatedStorage.Remotes
	for _, name in { "RecruitOffer", "RecruitDecision" } do
		if not remotes:FindFirstChild(name) then
			local r = Instance.new("RemoteEvent")
			r.Name = name
			r.Parent = remotes
		end
	end
	offerRemote = remotes.RecruitOffer
	decisionRemote = remotes.RecruitDecision
	decisionRemote.OnServerEvent:Connect(function(player, id, accept)
		if type(id) ~= "number" or type(accept) ~= "boolean" then
			return
		end
		local st = states[player]
		local offer = st and st.Active
		if not offer or offer.Id ~= id then
			return -- bukan tawaran yang sedang aktif milik pemain ini
		end
		resolveOffer(player, offer, accept)
	end)
	Players.PlayerRemoving:Connect(function(player)
		states[player] = nil
	end)
	MonsterService.WildDied:Connect(onWildDied)
end

return RecruitService