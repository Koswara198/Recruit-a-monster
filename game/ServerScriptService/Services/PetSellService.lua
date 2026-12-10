---------------------------------------------------------------------
-- PetSellService
-- Jual pet (satuan / massal per rarity) + kunci pet agar tidak ikut terjual.
-- Aturan (semua divalidasi di server):
--   * Jual satuan / terpilih: pet di plot atau pasukan otomatis dilepas dulu (jual massal per rarity melewatinya)
--   * Pet yang dikunci tidak bisa dijual, termasuk lewat jual massal
--   * Harga = PetStats.GetSellPrice (Gold/dtk x GoldSeconds), hanya Gold
--   * Jual massal wajib menyebut satu rarity (tidak ada "jual semua")
---------------------------------------------------------------------
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local MonsterConfig = require(ReplicatedStorage.Shared.MonsterConfig)
local PetStats = require(ReplicatedStorage.Shared.PetStats)
local DataService = require(script.Parent.DataService)
local MonsterService = require(script.Parent.MonsterService)
local EconomyService = require(script.Parent.EconomyService)
local PlotPetService = require(script.Parent.PlotPetService)
local ArmyService = require(script.Parent.ArmyService)

local SELL = GameConfig.Economy.Sell

local PetSellService = {}

local actionRemote: RemoteEvent
local notifyRemote: RemoteEvent
local lastAction = {} -- [Player] = os.clock()

local function notify(player: Player, message: string, isError: boolean?)
	notifyRemote:FireClient(player, message, isError == true)
end

local function toSet(list): { [string]: boolean }
	local set = {}
	for _, uid in list or {} do
		set[uid] = true
	end
	return set
end

-- Apakah pet ini boleh dijual sekarang? Mengembalikan (boleh, alasan)
local function canSell(data, uid: string, placed, inArmy, locked, allowEquipped: boolean?): (boolean, string?)
	if locked[uid] then
		return false, "Pet ini dikunci. Buka kunci dulu."
	elseif not allowEquipped and placed[uid] then
		return false, "Pet ini sedang di plot. Ambil dulu dari plot."
	elseif not allowEquipped and inArmy[uid] then
		return false, "Pet ini sedang di pasukan. Lepas dulu dari pasukan."
	end
	return true, nil
end

-- Lepas dari plot / pasukan sebelum dijual (model & unit ikut hilang)
local function releaseEquipped(player: Player, data, uid: string)
	if table.find(data.PlotPets or {}, uid) then
		PlotPetService.Remove(player, uid)
	end
	if table.find(data.Army or {}, uid) then
		ArmyService.Unequip(player, uid)
	end
end

local function finish(player: Player)
	DataService.Sync(player)
	PlotPetService.Sync(player) -- daftar di UI ikut diperbarui
end

---------------------------------------------------------------------
-- Aksi
---------------------------------------------------------------------
function PetSellService.Sell(player: Player, uid: any): boolean
	local data = DataService.Get(player)
	if not data or type(uid) ~= "string" or #uid > 64 then
		return false
	end

	local owned
	for _, m in data.Monsters do
		if m.Uid == uid then
			owned = m
			break
		end
	end
	if not owned then
		return false
	end

	local ok, reason = canSell(data, uid, toSet(data.PlotPets), toSet(data.Army), toSet(data.LockedPets), true)
	if not ok then
		notify(player, reason :: string, true)
		return false
	end

	local info = PetStats.Get(owned.Id, owned.Size, owned.Mutation)
	if not info then
		return false
	end

	releaseEquipped(player, data, uid)

	-- Hapus dulu, baru bayar (tanpa yield di antaranya -> tidak bisa dijual dua kali)
	if not MonsterService.RemoveMonster(player, uid) then
		return false
	end
	EconomyService.AddGold(player, info.SellPrice)
	local locked = toSet(data.LockedPets)
	if locked[uid] then
		table.remove(data.LockedPets, table.find(data.LockedPets, uid))
	end

	notify(player, ("%s terjual! +%s Gold"):format(info.Name, PetStats.FormatGold(info.SellPrice)), false)
	finish(player)
	return true
end

-- Jual beberapa pet sekaligus (pilihan pemain di mode Sell). Pet di plot / pasukan otomatis dilepas dulu;
-- pet terkunci dilewati. Semua divalidasi di server (kepemilikan, kunci, batas jumlah).
function PetSellService.SellMany(player: Player, uids: any): boolean
	local data = DataService.Get(player)
	if not data or type(uids) ~= "table" or #uids == 0 or #uids > 200 then
		return false
	end
	local wanted = {}
	for _, uid in uids do
		if type(uid) == "string" and #uid <= 64 then
			wanted[uid] = true
		end
	end
	local locked = toSet(data.LockedPets)
	local sellList, skippedLocked = {}, 0
	for _, m in data.Monsters do
		if wanted[m.Uid] then
			if locked[m.Uid] then
				skippedLocked += 1
			else
				table.insert(sellList, m.Uid)
			end
		end
	end
	if #sellList == 0 then
		notify(player, skippedLocked > 0 and "Semua pilihan terkunci. Buka kunci dulu." or "Tidak ada pet yang bisa dijual.", true)
		return false
	end

	for _, uid in sellList do
		releaseEquipped(player, data, uid)
	end

	-- Hapus semua dulu, baru bayar sekali (tanpa yield di antaranya)
	local sellSet = toSet(sellList)
	local count, total = 0, 0
	for i = #data.Monsters, 1, -1 do
		local m = data.Monsters[i]
		if sellSet[m.Uid] and not locked[m.Uid] then
			local info = PetStats.Get(m.Id, m.Size, m.Mutation)
			if info then
				table.remove(data.Monsters, i)
				count += 1
				total += info.SellPrice
			end
		end
	end
	if count == 0 then
		return false
	end
	MonsterService.Sync(player)
	EconomyService.AddGold(player, total)
	local extra = skippedLocked > 0 and (" (%d terkunci dilewati)"):format(skippedLocked) or ""
	notify(player, ("%d pet terjual! +%s Gold%s"):format(count, PetStats.FormatGold(total), extra), false)
	finish(player)
	return true
end

-- Jual semua pet dengan rarity tertentu yang boleh dijual
function PetSellService.SellRarity(player: Player, rarity: any): boolean
	local data = DataService.Get(player)
	if not data or type(rarity) ~= "string" or not PetStats.RarityIndex[rarity] then
		return false
	end

	local placed, inArmy, locked = toSet(data.PlotPets), toSet(data.Army), toSet(data.LockedPets)
	local count, total = 0, 0
	for i = #data.Monsters, 1, -1 do
		local m = data.Monsters[i]
		local info = PetStats.Get(m.Id, m.Size, m.Mutation)
		-- Pet bertrait ukuran tidak ikut jual massal (terlalu berharga); jual satuan saja
		if info and info.Rarity == rarity and not info.Size and not info.Mutation and canSell(data, m.Uid, placed, inArmy, locked) then
			table.remove(data.Monsters, i)
			count += 1
			total += info.SellPrice
		end
	end

	if count == 0 then
		notify(player, "Tidak ada pet " .. rarity .. " yang bisa dijual (di plot, di pasukan, terkunci, atau bertrait ukuran/mutasi).", true)
		return false
	end

	MonsterService.Sync(player)
	EconomyService.AddGold(player, total)
	notify(player, ("%d pet %s terjual! +%s Gold"):format(count, rarity, PetStats.FormatGold(total)), false)
	finish(player)
	return true
end

function PetSellService.ToggleLock(player: Player, uid: any): boolean
	local data = DataService.Get(player)
	if not data or type(uid) ~= "string" or #uid > 64 then
		return false
	end
	local owns = false
	for _, m in data.Monsters do
		if m.Uid == uid then
			owns = true
			break
		end
	end
	if not owns then
		return false
	end

	data.LockedPets = data.LockedPets or {}
	local i = table.find(data.LockedPets, uid)
	if i then
		table.remove(data.LockedPets, i)
	else
		table.insert(data.LockedPets, uid)
	end
	PlotPetService.Sync(player)
	return true
end

local function onAction(player: Player, action: any, a: any)
	if type(action) ~= "string" then
		return
	end
	local now = os.clock()
	if now - (lastAction[player] or 0) < SELL.ActionCooldown then
		return
	end
	lastAction[player] = now

	if action == "Sell" then
		PetSellService.Sell(player, a)
	elseif action == "SellMany" then
		PetSellService.SellMany(player, a)
	elseif action == "SellRarity" then
		PetSellService.SellRarity(player, a)
	elseif action == "Lock" then
		PetSellService.ToggleLock(player, a)
	end
end

function PetSellService.Init()
	local remotes = ReplicatedStorage.Remotes
	actionRemote = remotes.PetSellAction
	notifyRemote = remotes.Notify
	actionRemote.OnServerEvent:Connect(onAction)
	Players.PlayerRemoving:Connect(function(player)
		lastAction[player] = nil
	end)
end

return PetSellService
