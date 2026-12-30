local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local PhysicsService = game:GetService("PhysicsService")
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local SkillConfig = require(ReplicatedStorage.Shared.SkillConfig)
local MonsterConfig = require(ReplicatedStorage.Shared.MonsterConfig)
local SizeConfig = require(ReplicatedStorage.Shared.SizeConfig)
local MutationConfig = require(ReplicatedStorage.Shared.MutationConfig)
local PetStats = require(ReplicatedStorage.Shared.PetStats)
local DataService = require(script.Parent.DataService)
local ShopService = require(script.Parent.ShopService)
local ItemService = require(script.Parent.ItemService)
local MonsterService = require(script.Parent.MonsterService)
local MonsterFactory = require(script.Parent.MonsterFactory)
local CombatService = require(script.Parent.CombatService)
local MonsterAI = require(script.Parent.MonsterAI)
local MonsterAnimator = require(script.Parent.MonsterAnimator)
local Pathfinder = require(script.Parent.MonsterPathfinder)

local CFG = GameConfig.Army
local CMD = CFG.Commands
local ArmyService = {}

local rng = Random.new()
local groups = {}     -- [Player] = group { Player, Units, ByUid, Command, Rally, Active, ... }
local lastAction = {} -- [Player] = os.clock()
local armyFolder: Folder
local wildFolder: Instance?
local syncRemote: RemoteEvent
local actionRemote: RemoteEvent
local fxRemote: RemoteEvent
local notifyRemote: RemoteEvent

local overlap = OverlapParams.new()
overlap.FilterType = Enum.RaycastFilterType.Include
overlap.MaxParts = 30

---------------------------------------------------------------------
-- Collision group: pasukan tidak mendorong pemain atau sesamanya
---------------------------------------------------------------------
local ARMY_GROUP, PLAYER_GROUP = "Army", "Players"
for _, g in { ARMY_GROUP, PLAYER_GROUP } do
	pcall(function()
		PhysicsService:RegisterCollisionGroup(g)
	end)
end
pcall(function()
	PhysicsService:CollisionGroupSetCollidable(ARMY_GROUP, ARMY_GROUP, false)
	PhysicsService:CollisionGroupSetCollidable(ARMY_GROUP, PLAYER_GROUP, false)
	PhysicsService:CollisionGroupSetCollidable(ARMY_GROUP, "Monsters", false)
end)

local function setPlayerGroup(char: Model)
	for _, d in char:GetDescendants() do
		if d:IsA("BasePart") then
			d.CollisionGroup = PLAYER_GROUP
		end
	end
	char.DescendantAdded:Connect(function(d)
		if d:IsA("BasePart") then
			d.CollisionGroup = PLAYER_GROUP
		end
	end)
end

---------------------------------------------------------------------
-- Helper
---------------------------------------------------------------------
local function flatDist(a: Vector3, b: Vector3): number
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

local function faceTo(root: BasePart, target: Vector3)
	local p = root.Position
	if flatDist(p, target) > 0.1 then
		root.CFrame = CFrame.lookAt(p, Vector3.new(target.X, p.Y, target.Z))
	end
end

local function entryOf(part: Instance)
	local inst = part
	while inst and inst ~= wildFolder do
		local entry = MonsterService.GetWildEntry(inst)
		if entry then
			return entry
		end
		inst = inst.Parent
	end
	return nil
end

local function findOwned(data, uid: string)
	for _, m in data.Monsters do
		if m.Uid == uid then
			return m
		end
	end
	return nil
end

local function getOwnerParts(player: Player)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if hum and root and hum.Health > 0 then
		return hum, root :: BasePart
	end
	return nil, nil
end

---------------------------------------------------------------------
-- Hook untuk Tahap 7 (Skill Tree)
---------------------------------------------------------------------
function ArmyService.GetCapacity(player: Player): number
	local data = DataService.Get(player)
	local bonus = data and SkillConfig.GetBonus(data.Skills, "ArmyCapacity") or 0
	return math.min(CFG.MaxCapacity, CFG.BaseCapacity + math.floor(bonus + 0.5)) + ShopService.GetArmyBonus(player)
end

-- Slot AEON: monster rarity AEON memakai slot khusus, terpisah dari kapasitas pasukan biasa.
-- Dasar 1 slot; bisa ditambah lewat Skill Tree (skill id "AeonCapacity"; belum ada = bonus 0).
function ArmyService.IsAeon(monsterId: any): boolean
	local cfg = type(monsterId) == "string" and MonsterConfig.Monsters[monsterId] or nil
	return cfg ~= nil and cfg.Rarity == CFG.AeonRarity
end

function ArmyService.GetAeonCapacity(player: Player): number
	local data = DataService.Get(player)
	local bonus = data and SkillConfig.GetBonus(data.Skills, "AeonCapacity") or 0
	return CFG.AeonBaseCapacity + math.floor(bonus + 0.5)
end

-- sizeName (opsional): trait ukuran monster ini mengalikan HP, Damage, dan Defense.
-- Monster jarak dekat juga mendapat jangkauan serang lebih panjang karena tubuhnya lebih besar.
function ArmyService.GetUnitStats(player: Player, monsterId: string, sizeName: string?, mutationName: string?)
	local stats = MonsterConfig.GetStats(monsterId)
	local data = DataService.Get(player)
	local skills = data and data.Skills
	stats.HP = math.floor(stats.HP * (1 + SkillConfig.GetBonus(skills, "ArmyHP")) + 0.5)
	stats.Damage = math.floor(stats.Damage * (1 + SkillConfig.GetBonus(skills, "ArmyDamage"))
		* ItemService.GetArmyDamageMult(player) + 0.5) -- Pure Sword +40%

	local mutMult = MutationConfig.StatMult(mutationName) -- mutasi juga mengalikan HP, Damage, Defense
	if mutMult ~= 1 then
		stats.HP = math.floor(stats.HP * mutMult + 0.5)
		stats.Damage = math.floor(stats.Damage * mutMult + 0.5)
		stats.Defense = math.floor(stats.Defense * mutMult + 0.5)
	end

	local size = SizeConfig.Get(sizeName)
	if size then
		stats.HP = math.floor(stats.HP * size.StatMult + 0.5)
		stats.Damage = math.floor(stats.Damage * size.StatMult + 0.5)
		stats.Defense = math.floor(stats.Defense * size.StatMult + 0.5)
		if stats.AttackRange <= 10 then
			stats.AttackRange = math.min(10, stats.AttackRange * size.Scale)
		end
	end
	return stats
end

---------------------------------------------------------------------
-- Sinkronisasi ke client
---------------------------------------------------------------------
-- Jumlah monster biasa & AEON yang sedang terpasang
local function countArmy(data)
	local normal, aeon = 0, 0
	for _, uid in data.Army do
		local id
		for _, m in data.Monsters do
			if m.Uid == uid then
				id = m.Id
				break
			end
		end
		if ArmyService.IsAeon(id) then
			aeon += 1
		else
			normal += 1
		end
	end
	return normal, aeon
end

local function updateAttributes(player: Player, data)
	local normalCount, aeonCount = countArmy(data)
	player:SetAttribute("ArmyCount", normalCount) -- hanya slot biasa
	player:SetAttribute("AeonCount", aeonCount)
	player:SetAttribute("AeonCapacity", ArmyService.GetAeonCapacity(player))
	player:SetAttribute("ArmyCapacity", ArmyService.GetCapacity(player))
end

local function destroyMarker(group)
	if group.Marker then
		group.Marker:Destroy()
		group.Marker = nil
	end
end

local function createMarker(group, pos: Vector3)
	local m = Instance.new("Part")
	m.Name = "RallyMarker"
	m.Shape = Enum.PartType.Cylinder
	m.Anchored = true
	m.CanCollide = false
	m.CanQuery = false
	m.CanTouch = false
	m.Material = Enum.Material.Neon
	m.Color = Color3.fromRGB(255, 150, 40)
	m.Transparency = 0.5
	m.Size = Vector3.new(0.3, 8, 8)
	m.CFrame = CFrame.new(pos + Vector3.new(0, 0.2, 0)) * CFrame.Angles(0, 0, math.pi / 2)
	m.Parent = armyFolder
	group.Marker = m
end

local function removeUnit(group, unit)
	local i = table.find(group.Units, unit)
	if i then
		table.remove(group.Units, i)
	end
	if group.ByUid[unit.Uid] == unit then
		group.ByUid[unit.Uid] = nil
	end
end

local function destroyUnit(group, unit)
	removeUnit(group, unit)
	unit.Model:Destroy()
end

local function clearUnits(group)
	for _, unit in group.Units do
		unit.Model:Destroy()
	end
	group.Units = {}
	group.ByUid = {}
	destroyMarker(group)
end

-- Buang Uid yang sudah tidak dimiliki / duplikat / melebihi kapasitas
local function cleanArmy(player: Player, data)
	local owned = {}
	for _, m in data.Monsters do
		owned[m.Uid] = true
	end
	local cap, aeonCap = ArmyService.GetCapacity(player), ArmyService.GetAeonCapacity(player)
	local ownedId = {}
	for _, m in data.Monsters do
		ownedId[m.Uid] = m.Id
	end
	local nNormal, nAeon = 0, 0
	local seen, clean = {}, {}
	for _, uid in data.Army do
		if owned[uid] and not seen[uid] then
			local aeon = ArmyService.IsAeon(ownedId[uid])
			if (aeon and nAeon < aeonCap) or (not aeon and nNormal < cap) then
				if aeon then
					nAeon += 1
				else
					nNormal += 1
				end
				seen[uid] = true
				table.insert(clean, uid)
			end
		end
	end
	if #clean ~= #data.Army then
		data.Army = clean
		local group = groups[player]
		if group then
			for uid, unit in table.clone(group.ByUid) do
				if not seen[uid] then
					destroyUnit(group, unit)
				end
			end
		end
	end
end

local function pushSync(player: Player)
	local data = DataService.Get(player)
	local group = groups[player]
	if not data or not group then
		return
	end
	cleanArmy(player, data)
	updateAttributes(player, data)

	local owned = table.create(#data.Monsters)
	for i, m in data.Monsters do
		owned[i] = { m.Uid, m.Id, m.Size, m.Mutation }
	end
	syncRemote:FireClient(player, {
		Owned = owned,
		Army = table.clone(data.Army),
		Capacity = ArmyService.GetCapacity(player),
		AeonCapacity = ArmyService.GetAeonCapacity(player),
		Command = group.Command,
	})
end

---------------------------------------------------------------------
-- Spawn / kematian unit
---------------------------------------------------------------------
local onUnitDied -- forward declaration

local function spawnUnit(group, uid: string, monsterId: string, sizeName: string?, mutationName: string?)
	if not group.Active or group.ByUid[uid] then
		return
	end
	local owner = group.Player
	local ownerHum, ownerRoot = getOwnerParts(owner)
	if not ownerHum then
		return
	end

	local stats = ArmyService.GetUnitStats(owner, monsterId, sizeName, mutationName)
	local model = MonsterFactory.Build(monsterId, "Normal", stats, sizeName, mutationName)
	local root = model.PrimaryPart :: BasePart
	local hum = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.CollisionGroup = ARMY_GROUP
		end
	end

	local angle = rng:NextNumber(0, math.pi * 2)
	local base = ownerRoot.Position + Vector3.new(math.cos(angle) * 6, 0, math.sin(angle) * 6)
	model:PivotTo(CFrame.new(base.X, base.Y + model:GetExtentsSize().Y / 2, base.Z))

	local cfg = MonsterConfig.Monsters[monsterId]
	model:SetAttribute("IsArmy", true)
	model:SetAttribute("OwnerUserId", owner.UserId)
	model:SetAttribute("MonsterId", monsterId)
	model:SetAttribute("Rarity", cfg.Rarity)
	model:SetAttribute("Role", cfg.Role)
	model.Parent = armyFolder
	pcall(root.SetNetworkOwner, root, nil)

	local unit = {
		Uid = uid,
		Owner = owner,
		MonsterId = monsterId,
		Size = sizeName,
		Mutation = mutationName,
		Role = cfg.Role,
		Model = model,
		Humanoid = hum,
		Root = root,
		Stats = stats,
		Target = nil,
		RetargetAt = 0,
		NextAttackAt = 0,
		HoldPos = root.Position,
	}
	table.insert(group.Units, unit)
	group.ByUid[uid] = unit

	hum.Died:Connect(function()
		onUnitDied(group, unit)
	end)
end

onUnitDied = function(group, unit)
	removeUnit(group, unit)
	Debris:AddItem(unit.Model, 2)
	local owner = group.Player
	if not group.Active then
		return
	end
	-- Respawn menurut rarity; pemain baru (plot masih level awal) mendapat keringanan
	local mcfg = MonsterConfig.Monsters[unit.MonsterId]
	local respawn = (CFG.UnitRespawnByRarity and mcfg and CFG.UnitRespawnByRarity[mcfg.Rarity]) or CFG.UnitRespawn
	respawn = math.min(respawn, CFG.UnitRespawnCap or math.huge)
	local pdata = DataService.Get(owner)
	if pdata and (pdata.PlotLevel or 1) <= (CFG.NewPlayerMaxPlotLevel or 0) then
		respawn = math.max(5, math.floor(respawn * (CFG.NewPlayerRespawnMult or 1) + 0.5))
	end
	notifyRemote:FireClient(owner, ("%s gugur! Kembali dalam %d detik."):format(unit.Model.Name, respawn), true)
	task.delay(respawn, function()
		if not group.Active or groups[owner] ~= group then
			return
		end
		local data = DataService.Get(owner)
		if data and table.find(data.Army, unit.Uid) then
			spawnUnit(group, unit.Uid, unit.MonsterId, unit.Size, unit.Mutation)
		end
	end)
end

local function spawnAll(group)
	local data = DataService.Get(group.Player)
	if not data then
		return
	end
	for _, uid in data.Army do
		local owned = findOwned(data, uid)
		if owned then
			spawnUnit(group, uid, owned.Id, owned.Size, owned.Mutation)
		end
	end
end

---------------------------------------------------------------------
-- Aksi unit: serang, heal
---------------------------------------------------------------------
local function attackWild(owner: Player, unit, entry, ownerRoot: BasePart)
	local hum = entry.Humanoid
	if hum.Health <= 0 then
		return
	end
	local dmg = CombatService.CalcDamage(unit.Stats.Damage, entry.Stats.Defense)
	entry.LastAttacker = owner -- pemilik tetap mendapat roll rekrut
	entry.Damagers = entry.Damagers or {}
	entry.Damagers[owner] = true -- dipakai QuestService (partisipasi boss)

	-- Monster membalas ke pet penyerang (prioritas) atau pemilik jika masih dalam jangkauan kejarnya
	if not entry.Sleeping and entry.State ~= "Chase" and entry.State ~= "Return" then
		local leash = MonsterConfig.AI.LeashRange * entry.AggroMult
		if unit.Root and unit.Root.Parent and flatDist(unit.Root.Position, entry.Home) <= leash then
			entry.State = "Chase"
			entry.Target = owner
			entry.TargetUnit = unit
		elseif flatDist(ownerRoot.Position, entry.Home) <= leash then
			entry.State = "Chase"
			entry.Target = owner
			entry.TargetUnit = nil
		end
	end

	-- catat damage per pemain (dipakai syarat undian boss); HP penuh = pertarungan baru
	if hum.Health >= hum.MaxHealth or not entry.DamageBy then
		entry.DamageBy = {}
	end
	entry.DamageBy[owner] = (entry.DamageBy[owner] or 0) + math.min(dmg, hum.Health)
	hum:TakeDamage(dmg)
	local fxPos = entry.Root.Position + Vector3.new(0, entry.Root.Size.Y / 2 + 1, 0)
	fxRemote:FireClient(owner, "Dealt", fxPos, dmg, entry.Model)
end

local function tryHeal(unit, group, ownerRoot: BasePart, ownerHum: Humanoid, now: number): boolean
	local range = unit.Stats.AttackRange
	local pos = unit.Root.Position
	local bestHum, bestPos, bestRatio = nil, nil, CFG.HealThreshold

	local function consider(h: Humanoid, p: Vector3)
		if h.Health > 0 then
			local ratio = h.Health / h.MaxHealth
			if ratio < bestRatio and flatDist(pos, p) <= range then
				bestHum, bestPos, bestRatio = h, p, ratio
			end
		end
	end
	consider(ownerHum, ownerRoot.Position)
	for _, u in group.Units do
		consider(u.Humanoid, u.Root.Position)
	end
	if not bestHum then
		return false
	end

	local amount = math.floor(unit.Stats.Damage * CFG.SupportHealMult + 0.5)
	bestHum.Health = math.min(bestHum.MaxHealth, bestHum.Health + amount)
	unit.NextAttackAt = now + 1 / unit.Stats.AttackSpeed
	MonsterAnimator.PlayAttack(unit.Model, bestPos, Color3.fromRGB(110, 255, 140)) -- proyektil heal hijau
	fxRemote:FireClient(group.Player, "Heal", bestPos + Vector3.new(0, 4, 0), amount)
	return true
end

local function findEnemy(center: Vector3, radius: number, fromPos: Vector3)
	if not wildFolder then
		return nil
	end
	local parts = workspace:GetPartBoundsInRadius(center, radius, overlap)
	local best, bestD = nil, math.huge
	for _, part in parts do
		local entry = entryOf(part)
		if entry and entry.Humanoid.Health > 0 and not entry.Sleeping then
			local d = flatDist(entry.Root.Position, fromPos)
			if d < bestD then
				best, bestD = entry, d
			end
		end
	end
	return best
end

---------------------------------------------------------------------
-- AI satu unit (dipanggil dari tickGroup)
---------------------------------------------------------------------
local function think(unit, index: number, count: number, group, ownerRoot: BasePart, ownerHum: Humanoid, now: number)
	local hum, root = unit.Humanoid, unit.Root
	if hum.Health <= 0 or not root.Parent then
		return
	end

	local mode = group.Command
	local cmd = CMD[mode]
	local stats = unit.Stats
	local pos = root.Position
	local ownerPos = ownerRoot.Position
	local rally = (mode == "Attack") and group.Rally or nil
	local followsOwner = mode == "Follow" or mode == "Defend" or (mode == "Attack" and rally == nil)

	-- Anti-stuck: jatuh ke void atau tertinggal terlalu jauh
	if pos.Y < CFG.VoidY or (followsOwner and flatDist(pos, ownerPos) > CFG.TeleportDistance) then
		unit.Model:PivotTo(CFrame.new(ownerPos + Vector3.new(rng:NextNumber(-5, 5), 4, rng:NextNumber(-5, 5))))
		unit.Target = nil
		return
	end

	-- Titik jangkar menurut perintah
	local anchor = ownerPos
	if mode == "Hold" then
		anchor = unit.HoldPos
	elseif rally then
		anchor = rally
	end
	if rally and flatDist(pos, rally) <= 18 then
		group.Arrived = true
	end

	-- Support tidak mengejar musuh; Hold tidak mengejar
	local canChase = cmd.Chase and unit.Role ~= "Support"
	local searchCenter = canChase and anchor or pos
	local engage = canChase and cmd.Engage or (stats.AttackRange + 3)

	-- Validasi / cari target
	local target = unit.Target
	if target and (target.Humanoid.Health <= 0 or not target.Model.Parent or target.Sleeping
		or flatDist(target.Root.Position, searchCenter) > engage + 12) then
		target = nil
	end
	if not target or now >= unit.RetargetAt then
		unit.RetargetAt = now + CFG.RetargetInterval
		target = findEnemy(searchCenter, engage, pos) or target
	end
	unit.Target = target

	-- Support: heal dulu
	local acted = false
	if unit.Role == "Support" and now >= unit.NextAttackAt then
		acted = tryHeal(unit, group, ownerRoot, ownerHum, now)
	end

	-- Serang / kejar target
	local engaged = false
	if target then
		group.AnyTarget = true
		local troot = target.Root
		local tpos = troot.Position
		local d = flatDist(pos, tpos) - math.max(troot.Size.X, troot.Size.Z) / 2
		local range = stats.AttackRange
		local reach = (range > 10) and range * 0.9 or range + 1.5

		if d <= reach then
			engaged = true
			if canChase then
				Pathfinder.Stop(unit) -- berhenti dan serang
			end
			if not acted and now >= unit.NextAttackAt then
				unit.NextAttackAt = now + 1 / stats.AttackSpeed
				faceTo(root, tpos)
				-- Animasi serang; damage jatuh tepat saat serangan "kena" (selaras proyektil)
				local hitDelay = MonsterAnimator.PlayAttack(unit.Model, tpos)
				if hitDelay > 0 then
					task.delay(hitDelay, function()
						if group.Active and group.Player.Parent and unit.Humanoid.Health > 0 and target.Humanoid.Health > 0 then
							attackWild(group.Player, unit, target, ownerRoot)
						end
					end)
				else
					attackWild(group.Player, unit, target, ownerRoot)
				end
			end
		elseif canChase then
			engaged = true
			Pathfinder.MoveTo(unit, tpos)
		end
	elseif hum.Health < hum.MaxHealth then
		hum.Health = math.min(hum.MaxHealth, hum.Health + hum.MaxHealth * CFG.IdleRegenPerTick)
	end

	-- Posisi santai
	if not engaged then
		if mode == "Hold" then
			if flatDist(pos, unit.HoldPos) > 3 then
				Pathfinder.MoveTo(unit, unit.HoldPos)
			end
		else
			local center = rally or ownerPos
			local angle = (index / count) * math.pi * 2
			local r = CFG.FormationRadius[unit.Role] or 9
			local goal = center + Vector3.new(math.cos(angle) * r, 0, math.sin(angle) * r)
			if flatDist(pos, goal) > 4 then
				Pathfinder.MoveTo(unit, goal)
			end
		end
	end

	-- Kecepatan: kejar ketinggalan
	local speed = stats.WalkSpeed
	if mode ~= "Hold" and not target then
		local goalPos = rally or ownerPos
		if flatDist(pos, goalPos) > CFG.CatchUpDistance then
			speed *= 1.6
		end
	end
	if hum.WalkSpeed ~= speed then
		hum.WalkSpeed = speed
	end
end

local function tickGroup(group, now: number)
	local player = group.Player
	local ownerHum, ownerRoot = getOwnerParts(player)
	if not ownerHum or not ownerRoot or not group.Active then
		return
	end

	group.AnyTarget = false
	local units = table.clone(group.Units) -- snapshot: unit bisa mati saat iterasi
	local count = #units
	for i, unit in units do
		think(unit, i, count, group, ownerRoot, ownerHum, now)
	end

	-- Attack ke titik tertentu kembali ke Follow jika sudah selesai
	if group.Command == "Attack" and group.Rally then
		if group.AnyTarget then
			group.IdleSince = nil
		elseif group.Arrived then
			group.IdleSince = group.IdleSince or now
		end
		local idleDone = group.IdleSince and now - group.IdleSince >= CFG.RallyIdleRevert
		if idleDone or now >= (group.RallyUntil or 0) then
			ArmyService.SetCommand(player, "Follow")
		end
	end
end

---------------------------------------------------------------------
-- Pencarian pet aktif untuk prioritas target MonsterAI
---------------------------------------------------------------------
function ArmyService.FindNearbyPlayerPet(player: Player, pos: Vector3, maxRange: number)
	local group = groups[player]
	if not group or not group.Active or #group.Units == 0 then
		return nil, math.huge
	end
	local bestUnit, bestDist = nil, math.huge
	for _, unit in group.Units do
		local hum = unit.Humanoid
		local root = unit.Root
		if hum and root and hum.Health > 0 and root.Parent then
			local radius = math.max(root.Size.X, root.Size.Z) * 0.4
			local d = math.max(0, flatDist(root.Position, pos) - radius)
			if d <= maxRange and d < bestDist then
				bestUnit, bestDist = unit, d
			end
		end
	end
	return bestUnit, bestDist
end

function ArmyService.FindAnyNearbyPet(pos: Vector3, maxRange: number)
	local bestUnit, bestDist = nil, math.huge
	for player in groups do
		local unit, d = ArmyService.FindNearbyPlayerPet(player, pos, maxRange)
		if unit and d < bestDist then
			bestUnit, bestDist = unit, d
		end
	end
	return bestUnit, bestDist
end

MonsterAI.FindNearbyPlayerPet = ArmyService.FindNearbyPlayerPet
MonsterAI.FindAnyNearbyPet = ArmyService.FindAnyNearbyPet

---------------------------------------------------------------------
-- Monster liar memukul pemain -> bisa dialihkan ke unit (hook CombatService)
---------------------------------------------------------------------
function ArmyService.RedirectHit(player: Player, wild): boolean
	local group = groups[player]
	if not group or #group.Units == 0 then
		return false
	end
	local mpos = wild.Root.Position
	local reach = wild.AttackRange + 3
	local tank, tankD, other, otherD = nil, math.huge, nil, math.huge

	for _, unit in group.Units do
		if unit.Humanoid.Health > 0 then
			local d = flatDist(unit.Root.Position, mpos)
			if d <= reach then
				if unit.Role == "Tank" then
					if d < tankD then
						tank, tankD = unit, d
					end
				elseif d < otherD then
					other, otherD = unit, d
				end
			end
		end
	end

	local victim = tank or other
	if not victim then
		return false
	end
	local chance = tank and CFG.TankRedirectChance or CFG.RedirectChance
	if rng:NextNumber() >= chance then
		return false
	end

	local dmg = CombatService.CalcDamage(wild.Stats.Damage, victim.Stats.Defense)
	victim.Humanoid:TakeDamage(dmg)
	local p = victim.Root.Position + Vector3.new(0, victim.Root.Size.Y / 2 + 2, 0)
	fxRemote:FireClient(player, "AllyHit", p, dmg)
	return true
end

---------------------------------------------------------------------
-- Public API (semua divalidasi server)
---------------------------------------------------------------------
function ArmyService.Equip(player: Player, uid: any): (boolean, string?)
	local data, group = DataService.Get(player), groups[player]
	if not data or not group then
		return false, "NoData"
	end
	if type(uid) ~= "string" or #uid > 64 then
		return false, "Invalid"
	end
	local owned = findOwned(data, uid)
	if not owned then
		return false, "NotOwned"
	end
	if table.find(data.Army, uid) then
		return false, "AlreadyEquipped"
	end
	local nNormal, nAeon = countArmy(data)
	if ArmyService.IsAeon(owned.Id) then
		local aeonCap = ArmyService.GetAeonCapacity(player)
		if nAeon >= aeonCap then
			notifyRemote:FireClient(player, ("Slot AEON penuh! (maks %d). Tambah slot AEON lewat Skill Tree."):format(aeonCap), true)
			return false, "AeonFull"
		end
	elseif nNormal >= ArmyService.GetCapacity(player) then
		notifyRemote:FireClient(player, "Kapasitas pasukan penuh!", true)
		return false, "Full"
	end
	-- Satu monster hanya boleh di plot ATAU di pasukan: jika sedang di plot, pindahkan ke pasukan
	local plotIndex = data.PlotPets and table.find(data.PlotPets, uid)
	if plotIndex then
		table.remove(data.PlotPets, plotIndex)
		notifyRemote:FireClient(player, MonsterConfig.Monsters[owned.Id].Name .. " dipindah dari plot ke pasukan.", false)
		task.defer(function()
			local PlotPetService = require(script.Parent.PlotPetService)
			PlotPetService.Refresh(player)
			PlotPetService.Sync(player)
		end)
	end

	table.insert(data.Army, uid)
	spawnUnit(group, uid, owned.Id, owned.Size, owned.Mutation)
	pushSync(player)
	return true
end

function ArmyService.Unequip(player: Player, uid: any): boolean
	local data, group = DataService.Get(player), groups[player]
	if not data or not group or type(uid) ~= "string" then
		return false
	end
	local i = table.find(data.Army, uid)
	if not i then
		return false
	end
	table.remove(data.Army, i)
	local unit = group.ByUid[uid]
	if unit then
		destroyUnit(group, unit)
	end
	pushSync(player)
	return true
end

function ArmyService.UnequipAll(player: Player)
	local data, group = DataService.Get(player), groups[player]
	if not data or not group then
		return
	end
	data.Army = {}
	for _, unit in table.clone(group.Units) do
		destroyUnit(group, unit)
	end
	pushSync(player)
end

-- Pasang monster TERBAIK: slot biasa diisi yang terkuat, slot AEON diisi AEON terkuat. Kekuatan = ATK + HP/5
-- (sudah termasuk ukuran & mutasi). Monster yang sedang di plot tidak diambil. Yang sudah terpasang dan
-- masih termasuk terbaik tetap di tempatnya.
function ArmyService.EquipBest(player: Player): boolean
	local data, group = DataService.Get(player), groups[player]
	if not data or not group then
		return false
	end
	local placed = {}
	for _, uid in data.PlotPets or {} do
		placed[uid] = true
	end
	local normal, aeon = {}, {}
	for _, m in data.Monsters do
		if not placed[m.Uid] then
			local info = PetStats.Get(m.Id, m.Size, m.Mutation)
			if info then
				local entry = { Uid = m.Uid, Power = info.Atk + info.Hp / 5, Rarity = info.RarityIndex }
				table.insert(ArmyService.IsAeon(m.Id) and aeon or normal, entry)
			end
		end
	end
	local function byPower(a, b)
		if a.Power ~= b.Power then
			return a.Power > b.Power
		end
		if a.Rarity ~= b.Rarity then
			return a.Rarity > b.Rarity
		end
		return a.Uid < b.Uid
	end
	table.sort(normal, byPower)
	table.sort(aeon, byPower)

	local want, wantSet = {}, {}
	for i = 1, math.min(#normal, ArmyService.GetCapacity(player)) do
		table.insert(want, normal[i].Uid)
		wantSet[normal[i].Uid] = true
	end
	for i = 1, math.min(#aeon, ArmyService.GetAeonCapacity(player)) do
		table.insert(want, aeon[i].Uid)
		wantSet[aeon[i].Uid] = true
	end
	for _, uid in table.clone(data.Army) do
		if not wantSet[uid] then
			ArmyService.Unequip(player, uid)
		end
	end
	for _, uid in want do
		if not table.find(data.Army, uid) then
			ArmyService.Equip(player, uid)
		end
	end
	notifyRemote:FireClient(player, #want == 0 and "Tidak ada monster untuk dipasang." or "Pasukan terbaik dipasang!", #want == 0)
	return true
end

function ArmyService.SetCommand(player: Player, cmdName: any, position: any?)
	local group = groups[player]
	if not group or type(cmdName) ~= "string" or not CMD[cmdName] then
		return
	end
	local _, ownerRoot = getOwnerParts(player)
	if not ownerRoot then
		return
	end

	group.Command = cmdName
	if ArmyService.OnCommand then
		task.spawn(ArmyService.OnCommand, player) -- dipakai QuestService
	end
	group.Rally = nil
	group.Arrived = false
	group.IdleSince = nil
	destroyMarker(group)

	if cmdName == "Attack" and typeof(position) == "Vector3" then
		local m = position.Magnitude
		if m == m and m < 1e6 then -- tolak NaN dan infinity
			local offset = position - ownerRoot.Position
			local flat = Vector3.new(offset.X, 0, offset.Z)
			if flat.Magnitude > CFG.RallyMaxDistance then
				position = ownerRoot.Position + flat.Unit * CFG.RallyMaxDistance + Vector3.new(0, offset.Y, 0)
			end
			group.Rally = position
			group.RallyUntil = os.clock() + CFG.RallyTimeout
			createMarker(group, position)
		end
	end

	for _, unit in group.Units do
		unit.Target = nil
		unit.RetargetAt = 0
		if cmdName == "Hold" then
			unit.HoldPos = unit.Root.Position
			Pathfinder.Stop(unit)
		end
	end
	pushSync(player)
end

-- Dipanggil SkillService setelah skill Army dibeli
function ArmyService.Refresh(player: Player)
	local group = groups[player]
	if not group then
		return
	end
	for _, unit in group.Units do
		local stats = ArmyService.GetUnitStats(player, unit.MonsterId, unit.Size, unit.Mutation)
		local hum = unit.Humanoid
		local diff = stats.HP - hum.MaxHealth
		unit.Stats = stats
		hum.MaxHealth = stats.HP
		if diff > 0 and hum.Health > 0 then
			hum.Health += diff
		end
	end
	pushSync(player)
end
---------------------------------------------------------------------
-- Remote handler
---------------------------------------------------------------------
local function onAction(player: Player, action: any, a: any, b: any)
	if type(action) ~= "string" then
		return
	end
	local now = os.clock()
	if now - (lastAction[player] or 0) < CFG.ActionCooldown then
		return
	end
	lastAction[player] = now

	if action == "Sync" then
		pushSync(player)
	elseif action == "Equip" then
		ArmyService.Equip(player, a)
	elseif action == "Unequip" then
		ArmyService.Unequip(player, a)
	elseif action == "UnequipAll" then
		ArmyService.UnequipAll(player)
	elseif action == "EquipBest" then
		ArmyService.EquipBest(player)
	elseif action == "Command" then
		ArmyService.SetCommand(player, a, b)
	end
end

---------------------------------------------------------------------
-- Siklus pemain
---------------------------------------------------------------------
local function track(player: Player)
	local group = {
		Player = player,
		Units = {},
		ByUid = {},
		Command = "Follow",
		Active = false,
		NextTick = os.clock() + rng:NextNumber(0, CFG.TickInterval),
	}
	groups[player] = group

	local function onCharacter(char: Model)
		setPlayerGroup(char)
		local hum = char:WaitForChild("Humanoid", 5) :: Humanoid?
		if not hum or not char:WaitForChild("HumanoidRootPart", 5) then
			return
		end
		if not DataService.Get(player) then
			return
		end
		clearUnits(group)
		group.Command = "Follow"
		group.Rally = nil
		group.Active = true
		task.wait(0.3)
		if not group.Active or player.Character ~= char then
			return
		end
		spawnAll(group)
		pushSync(player)

		hum.Died:Connect(function()
			group.Active = false
			clearUnits(group)
		end)
	end

	player.CharacterAdded:Connect(onCharacter)
	if player.Character then
		task.spawn(onCharacter, player.Character)
	end
end

function ArmyService.Init()
	local remotes = ReplicatedStorage.Remotes
	syncRemote = remotes.ArmySync
	actionRemote = remotes.ArmyAction
	fxRemote = remotes.CombatFx
	notifyRemote = remotes.Notify

	armyFolder = Instance.new("Folder")
	armyFolder.Name = "Army"
	armyFolder.Parent = workspace

	wildFolder = workspace:FindFirstChild("WildMonsters")
	if wildFolder then
		overlap.FilterDescendantsInstances = { wildFolder }
	else
		warn("[ArmyService] workspace.WildMonsters tidak ditemukan. Pastikan MonsterService.Init() dipanggil lebih dulu.")
	end

	CombatService.RedirectHit = ArmyService.RedirectHit
	actionRemote.OnServerEvent:Connect(onAction)

	Players.PlayerAdded:Connect(track)
	for _, player in Players:GetPlayers() do
		track(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		local group = groups[player]
		if group then
			group.Active = false
			clearUnits(group)
		end
		groups[player] = nil
		lastAction[player] = nil
	end)

	-- Satu loop terpusat. Tiap pasukan pemain berpikir tiap TickInterval,
	-- maksimal MaxGroupsPerFrame pasukan per frame agar beban merata.
	RunService.Heartbeat:Connect(function()
		local now = os.clock()
		local processed = 0
		for _, group in groups do
			if processed >= CFG.MaxGroupsPerFrame then
				break
			end
			if now >= group.NextTick then
				group.NextTick = now + CFG.TickInterval
				processed += 1
				local ok, err = pcall(tickGroup, group, now)
				if not ok then
					warn("[ArmyService] tick gagal: " .. tostring(err))
				end
			end
		end
	end)
end

return ArmyService