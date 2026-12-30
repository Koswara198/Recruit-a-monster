local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local MonsterConfig = require(ReplicatedStorage.Shared.MonsterConfig)
local DataService = require(script.Parent.DataService)
local ShopService = require(script.Parent.ShopService)
local MonsterFactory = require(script.Parent.MonsterFactory)
local MonsterAI = require(script.Parent.MonsterAI)
local SizeConfig = require(ReplicatedStorage.Shared.SizeConfig)
local MutationConfig = require(ReplicatedStorage.Shared.MutationConfig)

local MonsterService = {}

local rng = Random.new()
local wildFolder: Folder
local slots = {}
local pools = {}   -- [biome] = { List = { {Weight, Ids} }, Total }
local byModel = {} -- [Model] = entry
local pendingSpawns = {}
local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Include

local function groundHeight(x: number, z: number): number?
	local mapFolder = workspace:FindFirstChild("Map")
	groundParams.FilterDescendantsInstances = { mapFolder, workspace.Terrain }
	local result = workspace:Raycast(Vector3.new(x, 500, z), Vector3.new(0, -1000, 0), groundParams)
	return result and result.Position.Y or nil
end

local function loadManualZones()
	local map = workspace:FindFirstChild("Map")
	local zones = map and map:FindFirstChild("BiomeZones")
	if not zones then
		warn("[MonsterService] Map/BiomeZones tidak ada, memakai koordinat dari MonsterConfig.")
		return
	end
	for name, biome in MonsterConfig.Biomes do
		local zone = zones:FindFirstChild(name)
		if zone and zone:IsA("BasePart") then
			biome.Center = zone.Position
			biome.Radius = math.min(zone.Size.X, zone.Size.Z) / 2
			local mini = zones:FindFirstChild(name .. "_MiniBoss")
			if mini then
				biome.MiniBoss.Offset = mini.Position - biome.Center
			end
			local world = zones:FindFirstChild(name .. "_WorldBoss")
			if world then
				biome.WorldBoss.Offset = world.Position - biome.Center
			end
			print(("[MonsterService] Zona %s dimuat di (%d, %d)"):format(name, biome.Center.X, biome.Center.Z))
		else
			warn("[MonsterService] Zona biome tidak ditemukan: " .. name)
		end
	end
end
-- Event untuk Tahap 3/4: Fire(entry) saat monster liar mati.
-- entry.LastAttacker akan diisi oleh CombatService.
local wildDiedListeners = {}
MonsterService.WildDied = {
	Connect = function(_, fn)
		table.insert(wildDiedListeners, fn)
		return {
			Disconnect = function()
				local idx = table.find(wildDiedListeners, fn)
				if idx then
					table.remove(wildDiedListeners, idx)
				end
			end,
		}
	end,
}

---------------------------------------------------------------------
-- Validasi config (menangkap typo sejak awal)
---------------------------------------------------------------------
local function validate()
	for id, m in MonsterConfig.Monsters do
		if not MonsterConfig.Roles[m.Role] then
			warn("[MonsterService] Role tidak dikenal pada", id, m.Role)
		end
		if not MonsterConfig.Rarities[m.Rarity] then
			warn("[MonsterService] Rarity tidak dikenal pada", id, m.Rarity)
		end
	end
	for name, biome in MonsterConfig.Biomes do
		for _, boss in { biome.MiniBoss, biome.WorldBoss } do
			if not MonsterConfig.Monsters[boss.Id] then
				warn("[MonsterService] Boss", boss.Id, "di biome", name, "tidak ada di Monsters")
			end
		end
	end
end

---------------------------------------------------------------------
-- Pool spawn per biome (rarity berbobot -> monster acak)
---------------------------------------------------------------------
local function buildPools()
	for biomeName, biome in MonsterConfig.Biomes do
		local byRarity = {}
		for id, m in MonsterConfig.Monsters do
			if table.find(m.Biomes, biomeName) then
				byRarity[m.Rarity] = byRarity[m.Rarity] or {}
				table.insert(byRarity[m.Rarity], id)
			end
		end

		local list, total = {}, 0
		for rarity, weight in biome.RarityWeights do
			if byRarity[rarity] then
				table.insert(list, { Weight = weight, Rarity = rarity, Ids = byRarity[rarity] })
				total += weight
			else
				warn(("[MonsterService] Biome %s punya bobot %s tapi tidak ada monster-nya"):format(biomeName, rarity))
			end
		end
		pools[biomeName] = { List = list, Total = total }
	end
end


local function isAllowedBiome(id, b)
	local m = MonsterConfig.Monsters[id]
	return m and type(m.Biomes) == "table" and table.find(m.Biomes, b) ~= nil
end
-- BiomeWhitelistGuard
local function rollMonster(biomeName: string): string
	local pool = pools[biomeName]
	local total = 0
	for _, group in pool.List do
		group.Eff = group.Weight * ShopService.GetSpawnWeightMult(group.Rarity) -- Omnipresence
		total += group.Eff
	end
	local r = rng:NextNumber(0, total)
	for _, group in pool.List do
		r -= group.Eff
		if r <= 0 then
			return group.Ids[rng:NextInteger(1, #group.Ids)]
		end
	end
	return pool.List[#pool.List].Ids[1]
end

---------------------------------------------------------------------
-- Slot: satu slot = satu "tempat" monster yang respawn setelah mati
---------------------------------------------------------------------
local function buildSlots()
	for name, biome in MonsterConfig.Biomes do
		for _ = 1, biome.MaxMonsters do
			table.insert(slots, { Biome = name, Kind = "Random", Alive = false, DueAt = 0 })
		end
		table.insert(slots, {
			Biome = name, Kind = "Fixed", Tier = "MiniBoss",
			MonsterId = biome.MiniBoss.Id, Offset = biome.MiniBoss.Offset, Alive = false, DueAt = 0,
		})
		table.insert(slots, {
			Biome = name, Kind = "Fixed", Tier = "WorldBoss",
			MonsterId = biome.WorldBoss.Id, Offset = biome.WorldBoss.Offset, Alive = false, DueAt = 0,
		})
	end
end

local function slotPosition(slot, biome): Vector3
	if slot.Offset then
		return biome.Center + slot.Offset
	end
	local angle = rng:NextNumber(0, math.pi * 2)
	local r = math.sqrt(rng:NextNumber()) * (biome.Radius - 20)
	return biome.Center + Vector3.new(math.cos(angle) * r, 0, math.sin(angle) * r)
end

local function spawnMonsterAt(monsterId: string, tierName: string, biomeName: string, pos: Vector3, slot: any?, fallbackY: number?): Model
	local biome = MonsterConfig.Biomes[biomeName]
	local cfg = MonsterConfig.Monsters[monsterId]
	if not cfg or not isAllowedBiome(monsterId, biomeName) then error("[MonsterService] Blocked " .. tostring(monsterId) .. " in " .. tostring(biomeName)) end
	local tier = MonsterConfig.Tiers[tierName]
	local stats = MonsterConfig.GetWildStats(monsterId, biome.Difficulty, tierName, biomeName)
	local model = MonsterFactory.Build(monsterId, tierName, stats)
	local root = model.PrimaryPart
	local hum = model:FindFirstChildOfClass("Humanoid")

	local gy = groundHeight(pos.X, pos.Z) or fallbackY
	if not gy then
		model:Destroy()
		error("tidak ada tanah di titik spawn")
	end
	local spawnPos = Vector3.new(pos.X, gy + model:GetExtentsSize().Y / 2 + 1, pos.Z)
	model:PivotTo(CFrame.new(spawnPos))

	-- Attribute dibaca oleh CombatService (Tahap 3) dan UI
	model:SetAttribute("IsWild", true)
	model:SetAttribute("MonsterId", monsterId)
	model:SetAttribute("Rarity", cfg.Rarity)
	model:SetAttribute("Role", cfg.Role)
	model:SetAttribute("Tier", tierName)
	model:SetAttribute("Biome", biomeName)
	model:SetAttribute("Damage", stats.Damage)
	model:SetAttribute("Defense", stats.Defense)
	model:SetAttribute("AttackSpeed", stats.AttackSpeed)

	model.Parent = wildFolder
	pcall(root.SetNetworkOwner, root, nil)

	local entry = {
		Model = model,
		Humanoid = hum,
		Root = root,
		MonsterId = monsterId,
		Rarity = cfg.Rarity,
		Tier = tierName,
		Biome = biomeName,
		Stats = stats,
		Slot = slot,
		Home = spawnPos,
		AggroMult = tier.AggroMult,
		AttackRange = stats.AttackRange + tier.Scale * 1.5,
		LastAttacker = nil,
	}
	if slot then
		slot.Alive = true
	end
	byModel[model] = entry
	MonsterAI.Register(entry)

	local done = false
	local function cleanup(killed: boolean)
		if done then
			return
		end
		done = true
		MonsterAI.Unregister(entry)
		byModel[model] = nil
		if slot then
			slot.Alive = false
			slot.DueAt = os.clock() + tier.Respawn
		end
		if killed then
			local payload = {
				Model = entry.Model,
				Root = entry.Root,
				MonsterId = entry.MonsterId,
				Rarity = entry.Rarity,
				Tier = entry.Tier,
				Biome = entry.Biome,
				LastAttacker = entry.LastAttacker,
				Damagers = entry.Damagers, -- semua pemain yang ikut menyerang
				DamageBy = entry.DamageBy,
				MaxHealth = entry.Humanoid.MaxHealth,
			}
			for _, fn in table.clone(wildDiedListeners) do
				task.spawn(fn, payload)
			end
			Debris:AddItem(model, 2)
		end
	end
	hum.Died:Connect(function()
		cleanup(true)
	end)
	model.Destroying:Connect(function()
		cleanup(false) -- misalnya jatuh ke void
	end)

	return model
end

local function spawnSlot(slot)
	local biome = MonsterConfig.Biomes[slot.Biome]
	local monsterId, tierName = slot.MonsterId, slot.Tier
	if slot.Kind == "Random" then
		monsterId = rollMonster(slot.Biome)
		tierName = rng:NextNumber() < biome.EliteChance and "Elite" or "Normal"
	end
	local pos = slotPosition(slot, biome)
	spawnMonsterAt(monsterId, tierName, slot.Biome, pos, slot)
end

local function spawnLoop()
	local cfg = MonsterConfig.Spawn
	while true do
		task.wait(cfg.TickInterval)
		local now = os.clock()
		local spawned = 0
		for _, slot in slots do
			if not slot.Alive and now >= slot.DueAt then
				local ok, err = pcall(spawnSlot, slot)
				if not ok then
					warn("[MonsterService] Spawn gagal: " .. tostring(err))
					slot.DueAt = now + 5
				end
				spawned += 1
				if spawned >= cfg.MaxPerTick then
					break
				end
			end
		end
	end
end

---------------------------------------------------------------------
-- Public API: monster liar
---------------------------------------------------------------------
function MonsterService.Init()
	wildFolder = Instance.new("Folder")
	wildFolder.Name = "WildMonsters"
	wildFolder.Parent = workspace

	validate()
	loadManualZones()
	buildPools()
	buildSlots()
	MonsterAI.Init()
	RunService.Heartbeat:Connect(function()
		while #pendingSpawns > 0 do
			local req = table.remove(pendingSpawns, 1)
			local ok, res = pcall(spawnMonsterAt, req.monsterId, req.tierName, req.biomeName, req.position, nil, req.position.Y)
			if ok then
				req.model = res
			else
				req.err = tostring(res)
			end
			req.done = true
		end
	end)
	task.spawn(spawnLoop)
	print(("[MonsterService] %d slot spawn siap."):format(#slots))
end

function MonsterService.GetWildEntry(model: Instance)
	return byModel[model]
end

function MonsterService.SpawnWildAt(monsterId: string, position: Vector3, tierName: string?, biomeName: string?): (Model?, string?)
	if not wildFolder then
		return nil, "MonsterService belum siap"
	end
	local cfg = MonsterConfig.Monsters[monsterId]
	if not cfg then
		return nil, "Monster tidak dikenal: " .. tostring(monsterId)
	end
	local resolvedTier = tierName or "Normal"
	if not MonsterConfig.Tiers[resolvedTier] then
		return nil, "Tier tidak dikenal: " .. tostring(resolvedTier)
	end
	local resolvedBiome = biomeName or (cfg.Biomes and cfg.Biomes[1]) or "Meadow"
	if not MonsterConfig.Biomes[resolvedBiome] then
		return nil, "Biome tidak dikenal: " .. tostring(resolvedBiome)
	end
	local req = {
		monsterId = monsterId,
		tierName = resolvedTier,
		biomeName = resolvedBiome,
		position = position,
		done = false,
		model = nil,
		err = nil,
	}
	table.insert(pendingSpawns, req)
	while not req.done do
		task.wait()
	end
	return req.model, req.err
end

---------------------------------------------------------------------
-- Public API: koleksi monster pemain
-- Format data: Data.Monsters = { { Uid = "GUID", Id = "Slime", Size = "Big" }, ... }
-- Size opsional (Big/Huge/Colossal/Titan, lihat SizeConfig); nil = ukuran normal.
-- Mutation opsional (Gold/Diamond/Rainbow, lihat MutationConfig); nil = tanpa mutasi.
---------------------------------------------------------------------
function MonsterService.Sync(player: Player)
	local data = DataService.Get(player)
	if data then
		player:SetAttribute("MonsterCount", #data.Monsters)
	end
end

function MonsterService.GetOwned(player: Player)
	local data = DataService.Get(player)
	return data and data.Monsters or {}
end

-- Dipanggil oleh RecruitService (Tahap 4). Server-only.
function MonsterService.GrantMonster(player: Player, monsterId: string, sizeName: string?, mutationName: string?)
	local data = DataService.Get(player)
	if not data then
		return nil, "NoData"
	end
	if not MonsterConfig.Monsters[monsterId] then
		return nil, "UnknownMonster"
	end
	if #data.Monsters >= ShopService.GetMaxInventory(player) then
		return nil, "InventoryFull"
	end
	if sizeName ~= nil and not SizeConfig.Get(sizeName) then
		return nil, "UnknownSize"
	end
	if mutationName ~= nil and not MutationConfig.Get(mutationName) then
		return nil, "UnknownMutation"
	end
	if mutationName ~= nil then
		mutationName = MutationConfig.Get(mutationName).Key -- simpan sebagai kunci kanonis ("Gold+Rainbow")
	end
	local entry = { Uid = HttpService:GenerateGUID(false), Id = monsterId, Size = sizeName, Mutation = mutationName }
	table.insert(data.Monsters, entry)
	MonsterService.Sync(player)
	return entry
end

function MonsterService.RemoveMonster(player: Player, uid: string): boolean
	local data = DataService.Get(player)
	if not data then
		return false
	end
	for i, m in data.Monsters do
		if m.Uid == uid then
			table.remove(data.Monsters, i)
			MonsterService.Sync(player)
			return true
		end
	end
	return false
end

return MonsterService