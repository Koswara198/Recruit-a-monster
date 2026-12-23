---------------------------------------------------------------------
-- ItemService
-- Item pemain: Mutation Item (passive luck mutasi) + item konsumable
-- (buff berwaktu, teleport biome, event mutasi server).
--  * data.Items = { [key] = jumlah }
--  * data.Buffs = { [key] = waktu habis (os.time) } -> aman rejoin
--  * Event Mutasi: workspace attribute "MutationEvent_Ends" (GetServerTimeNow).
-- Sinkron ke client lewat attribute pemain: "Item_<key>" = jumlah,
-- "Buff_<key>" = waktu habis (os.time) -> UI tinggal membaca attribute.
-- Sumber item (misi harian/mingguan, quest, shop) memanggil ItemService.GiveItem.
---------------------------------------------------------------------
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ItemConfig = require(ReplicatedStorage.Shared.ItemConfig)
local MonsterConfig = require(ReplicatedStorage.Shared.MonsterConfig)
local PetStats = require(ReplicatedStorage.Shared.PetStats)
local DataService = require(script.Parent.DataService)

local ItemService = {}

local actionRemote: RemoteEvent
local notifyRemote: RemoteEvent
local lastTeleport = {} -- [Player] = os.clock()

---------------------------------------------------------------------
-- Event Mutasi (server-wide)
---------------------------------------------------------------------
function ItemService.IsMutationEventActive(): boolean
	local ends = workspace:GetAttribute("MutationEvent_Ends") or 0
	return workspace:GetServerTimeNow() < ends
end

function ItemService.StartMutationEvent(duration: number)
	local now = workspace:GetServerTimeNow()
	local ends = workspace:GetAttribute("MutationEvent_Ends") or 0
	workspace:SetAttribute("MutationEvent_Ends", math.max(ends, now) + duration)
end

---------------------------------------------------------------------
-- Inventori
---------------------------------------------------------------------
function ItemService.GetCount(player: Player, key: string): number
	local data = DataService.Get(player)
	return data and (data.Items or {})[key] or 0
end

-- Beri item (dipakai misi/quest/shop). Return true jika berhasil.
function ItemService.GiveItem(player: Player, key: string, count: number?): boolean
	local data = DataService.Get(player)
	if not data or (not ItemConfig.Items[key] and not ItemConfig.MutationItems[key]) then
		return false
	end
	data.Items = data.Items or {}
	data.Items[key] = (data.Items[key] or 0) + (count or 1)
	player:SetAttribute("Item_" .. key, data.Items[key])
	return true
end

local function removeItem(player: Player, data, key: string): boolean
	local n = (data.Items or {})[key] or 0
	if n <= 0 then
		return false
	end
	if n <= 1 then
		data.Items[key] = nil
	else
		data.Items[key] = n - 1
	end
	player:SetAttribute("Item_" .. key, data.Items[key] or 0)
	return true
end

---------------------------------------------------------------------
-- Buff
---------------------------------------------------------------------
function ItemService.IsBuffActive(player: Player, key: string): boolean
	local data = DataService.Get(player)
	local ends = data and (data.Buffs or {})[key]
	return type(ends) == "number" and os.time() < ends
end

-- Nilai field buff (mis. "Gold", "PlayerStat") jika aktif, selain itu default.
local function buffValue(player: Player, key: string, field: string, default: number): number
	if not ItemService.IsBuffActive(player, key) then
		return default
	end
	local v = ItemConfig.EventBuff[key] and ItemConfig.EventBuff[key][field]
	return type(v) == "number" and v or default
end

local function applyBuff(player: Player, data, key: string)
	local def = ItemConfig.Items[key]
	if not def or def.Kind ~= "Buff" then
		return false
	end
	data.Buffs = data.Buffs or {}
	local ends = data.Buffs[key] or 0
	data.Buffs[key] = math.max(ends, os.time()) + def.Duration
	player:SetAttribute("Buff_" .. key, data.Buffs[key])
	return true
end

---------------------------------------------------------------------
-- API efek (dibaca service lain)
---------------------------------------------------------------------
-- Bonus ADITIF luck mutasi tertentu dari Mutation Item yang dimiliki (event-aware)
function ItemService.GetMutationLuck(player: Player, mutationName: string): number
	local data = DataService.Get(player)
	if not data then
		return 0
	end
	local items = data.Items or {}
	local ev = ItemService.IsMutationEventActive()
	local bonus = 0
	for key, def in ItemConfig.MutationItems do
		if items[key] and items[key] > 0 and def.Target == mutationName then
			bonus += ev and def.EventLuck or def.Luck
		end
	end
	return bonus
end

-- Pengali TOTAL peluang satu mutasi: (1 + luck item) x buff bracelet
function ItemService.GetMutationMult(player: Player, mutationName: string): number
	return (1 + ItemService.GetMutationLuck(player, mutationName))
		* buffValue(player, "InfinityBracelet", "MutationLuck", 1)
end

-- Pengali peluang rekrut dari item (Dark Clover untuk Secret+, Infinity Bracelet)
function ItemService.GetRecruitMult(player: Player, rarity: string): number
	local m = 1
	-- Secret+ = Secret dan semua rarity di atasnya (urutan MonsterConfig.RarityOrder)
	local rank = table.find(MonsterConfig.RarityOrder, rarity)
	if rank and rank >= table.find(MonsterConfig.RarityOrder, "Secret") then
		m *= buffValue(player, "DarkClover", "RecruitSecretPlus", 1)
	end
	m *= buffValue(player, "InfinityBracelet", "Recruit", 1)
	return m
end

function ItemService.GetGoldMult(player: Player): number
	return buffValue(player, "PotOGold", "Gold", 1)
end

function ItemService.GetDiamondMult(player: Player): number
	return buffValue(player, "CrystallineString", "Diamond", 1)
end

-- Pengali stat pemain (HP/Damage): Infinity Bracelet x2
function ItemService.GetPlayerStatMult(player: Player): number
	return buffValue(player, "InfinityBracelet", "PlayerStat", 1)
end

-- Bonus HP flat dari Lifeblood: 40% x HP monster terbaik
function ItemService.GetLifebloodBonus(player: Player): number
	if not ItemService.IsBuffActive(player, "Lifeblood") then
		return 0
	end
	local data = DataService.Get(player)
	if not data then
		return 0
	end
	local best = 0
	for _, m in data.Monsters or {} do
		local info = PetStats.Get(m.Id, m.Size, m.Mutation)
		if info and info.Hp > best then
			best = info.Hp
		end
	end
	return math.floor(best * (ItemConfig.EventBuff.Lifeblood.LifebloodPct or 0.4) + 0.5)
end

-- Pengali damage monster pasukan: Pure Sword +40%
function ItemService.GetArmyDamageMult(player: Player): number
	return buffValue(player, "PureSword", "ArmyDamage", 1)
end

---------------------------------------------------------------------
-- Teleport (Emptiness Nail)
---------------------------------------------------------------------
local function teleportToBiome(player: Player, biomeName: string): boolean
	local biome = MonsterConfig.Biomes[biomeName]
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not biome or not root then
		return false
	end
	local now = os.clock()
	if now - (lastTeleport[player] or 0) < (ItemConfig.Items.EmptinessNail.Cooldown or 5) then
		return false
	end
	lastTeleport[player] = now

	-- cari tanah di pusat biome
	local origin = biome.Center + Vector3.new(0, 200, 0)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { char }
	local hit = workspace:Raycast(origin, Vector3.new(0, -500, 0), params)
	local y = hit and hit.Position.Y + 3 or biome.Center.Y + 10
	root.CFrame = CFrame.new(Vector3.new(biome.Center.X, y, biome.Center.Z))
	return true
end

---------------------------------------------------------------------
-- Aksi dari client
---------------------------------------------------------------------
local function onAction(player: Player, action: any, key: any, arg: any)
	if type(action) ~= "string" or type(key) ~= "string" or #key > 32 then
		return
	end
	local data = DataService.Get(player)
	if not data then
		return
	end

	if action == "Use" then
		local def = ItemConfig.Items[key]
		if not def or ItemService.GetCount(player, key) <= 0 then
			return
		end
		if def.Kind == "Buff" then
			if applyBuff(player, data, key) then
				removeItem(player, data, key)
				notifyRemote:FireClient(player, def.Label .. " aktif selama " .. math.floor(def.Duration / 60 + 0.5) .. " menit!", false)
			end
		elseif def.Kind == "Event" then
			if removeItem(player, data, key) then
				ItemService.StartMutationEvent(def.Duration)
				notifyRemote:FireAllClients(("%s memulai EVENT MUTASI selama %d menit!"):format(player.DisplayName, def.Duration / 60), false)
			end
		elseif def.Kind == "Teleport" then
			-- butuh tujuan: UI item yang mengirim aksi Teleport dengan nama biome
			notifyRemote:FireClient(player, "Pilih tujuan teleport dari daftar biome.", true)
		end
	elseif action == "Teleport" and key == "EmptinessNail" then
		if ItemService.GetCount(player, "EmptinessNail") > 0 and teleportToBiome(player, tostring(arg)) then
				notifyRemote:FireClient(player, "Teleport ke " .. tostring(arg) .. "!", false)
		end
	end
end

---------------------------------------------------------------------
-- Sinkron attribute
---------------------------------------------------------------------
local function syncPlayer(player: Player)
	local data = DataService.Get(player)
	if not data then
		return
	end
	for key in ItemConfig.MutationItems do
		player:SetAttribute("Item_" .. key, (data.Items or {})[key] or 0)
	end
	for key, def in ItemConfig.Items do
		player:SetAttribute("Item_" .. key, (data.Items or {})[key] or 0)
		local ends = (data.Buffs or {})[key]
		if def.Kind == "Buff" then
			player:SetAttribute("Buff_" .. key, type(ends) == "number" and ends or 0)
		end
	end
end

---------------------------------------------------------------------
function ItemService.Init()
	local remotes = ReplicatedStorage.Remotes
	actionRemote = remotes.ItemAction
	notifyRemote = remotes.Notify
	actionRemote.OnServerEvent:Connect(onAction)

	local function track(player: Player)
		-- DataService.Load berjalan async: tunggu data siap sebelum sinkron attribute
		while player.Parent and not DataService.Get(player) do
			task.wait(0.2)
		end
		syncPlayer(player)
	end
	Players.PlayerAdded:Connect(track)
	for _, player in Players:GetPlayers() do
		task.spawn(track, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		lastTeleport[player] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(5)
			-- bersihkan attribute buff yang sudah kedaluwarsa
			for _, player in Players:GetPlayers() do
				local data = DataService.Get(player)
				if data then
					for key, def in ItemConfig.Items do
						if def.Kind == "Buff" then
						local ends = (data.Buffs or {})[key]
							if type(ends) == "number" and os.time() >= ends then
								data.Buffs[key] = nil
								player:SetAttribute("Buff_" .. key, 0)
						end
					end
					end
				end
				end
				-- bersihkan attribute event mutasi yang habis
			if not ItemService.IsMutationEventActive() and workspace:GetAttribute("MutationEvent_Ends") ~= 0 then
				workspace:SetAttribute("MutationEvent_Ends", 0)
			end
		end
	end)
end

return ItemService