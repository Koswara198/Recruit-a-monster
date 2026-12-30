local MonsterConfig = {}

MonsterConfig.MaxInventory = 200
MonsterConfig.WorldGroundY = 0 -- tinggi permukaan tanah. Ubah jika terrain-mu berbeda.

MonsterConfig.Spawn = {
	TickInterval = 0.25, -- seberapa sering spawner memeriksa slot
	MaxPerTick = 3,      -- batas spawn per tick (mencegah lag saat server baru mulai)
}

---------------------------------------------------------------------
-- AI (semua angka dalam studs / detik)
---------------------------------------------------------------------
MonsterConfig.AI = {
	SnapshotInterval = 0.2, -- refresh posisi pemain
	ThinkCycleFrames = 6,   -- tiap monster berpikir kira-kira tiap N frame
	MinPerFrame = 3,
	MaxPerFrame = 20,
	SleepDistance = 260,    -- tidak ada pemain dalam jarak ini -> monster "tidur"
	WakeDistance = 240,     -- hysteresis agar tidak flip-flop
	AggroRange = 40,
	LeashRange = 80,        -- batas kejar dari titik asal
	WanderRadius = 25,
	IdleMin = 2,
	IdleMax = 5,
}

---------------------------------------------------------------------
-- Rarity
-- StatMult  : pengali HP/Damage/Defense
-- GoldMult  : pengali gold per detik (dipakai Tahap 6)
-- RecruitChance : peluang dasar recruit (dipakai Tahap 4)
---------------------------------------------------------------------
MonsterConfig.RarityOrder = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Secret", "Abyss", "AEON", }

MonsterConfig.Rarities = {
	Common    = { Color = Color3.fromRGB(190, 190, 190), StatMult = 1,   GoldMult = 1,   RecruitChance = 0.85 },
	Uncommon  = { Color = Color3.fromRGB(95, 200, 95),   StatMult = 1.4, GoldMult = 2.5, RecruitChance = 0.70 },
	Rare      = { Color = Color3.fromRGB(70, 130, 255),  StatMult = 2,   GoldMult = 6,   RecruitChance = 0.60 },
	Epic      = { Color = Color3.fromRGB(170, 80, 230),  StatMult = 3,   GoldMult = 15,  RecruitChance = 0.50 },
	Legendary = { Color = Color3.fromRGB(255, 170, 30),  StatMult = 4.5, GoldMult = 40,  RecruitChance = 0.25 },
	Secret    = { Color = Color3.fromRGB(255, 70, 160),  StatMult = 6,   GoldMult = 100, RecruitChance = 0.10 },
	Abyss     = { Color = Color3.fromRGB(210, 40, 70),   StatMult = 9,   GoldMult = 250, RecruitChance = 0.05 },
	AEON      = { Color = Color3.fromRGB(115, 232, 255), StatMult = 12,  GoldMult = 500, RecruitChance = 0.01 },
}

---------------------------------------------------------------------
-- Role: stat dasar sebelum dikali rarity
---------------------------------------------------------------------
MonsterConfig.Roles = {
	Tank    = { HP = 150, Damage = 8,  AttackSpeed = 0.8, Defense = 12, Gold = 1,   WalkSpeed = 12, AttackRange = 5 },
	Melee   = { HP = 90,  Damage = 14, AttackSpeed = 1.1, Defense = 5,  Gold = 1.2, WalkSpeed = 16, AttackRange = 5 },
	Ranged  = { HP = 60,  Damage = 16, AttackSpeed = 0.9, Defense = 2,  Gold = 1.2, WalkSpeed = 14, AttackRange = 35 },
	Support = { HP = 70,  Damage = 6,  AttackSpeed = 0.7, Defense = 3,  Gold = 2,   WalkSpeed = 14, AttackRange = 25 },
}

---------------------------------------------------------------------
-- Tier monster liar
---------------------------------------------------------------------
MonsterConfig.Tiers = {
	Normal    = { Prefix = "",              HP = 1,   Damage = 1,   Scale = 1,   AggroMult = 1,   Respawn = 25 },
	Elite     = { Prefix = "[ELITE] ",      HP = 2.5, Damage = 1.5, Scale = 1.3, AggroMult = 1.3, Respawn = 60 },
	MiniBoss  = { Prefix = "[MINI BOSS] ",  HP = 8,   Damage = 2.5, Scale = 1.8, AggroMult = 1.6, Respawn = 180 },
	WorldBoss = { Prefix = "[WORLD BOSS] ", HP = 40,  Damage = 4,   Scale = 3,   AggroMult = 2,   Respawn = 600 },
}

---------------------------------------------------------------------
-- Biome
---------------------------------------------------------------------
local function ringPos(i, n, radius)
	local a = (i - 1) / n * math.pi * 2
	return Vector3.new(math.cos(a) * radius, 0, math.sin(a) * radius)
end

MonsterConfig.Biomes = {
	Meadow = {
		WorldBossHP = 150, WorldBossDamage = 1, Difficulty = 1, Center = ringPos(1, 5, 600), Radius = 180, MaxMonsters = 14, EliteChance = 0.05,
		GroundColor = Color3.fromRGB(110, 170, 80),
		RarityWeights = { Common = 72, Uncommon = 27, Secret = 0.2 },
		MiniBoss = { Id = "WildBoar", Offset = Vector3.new(90, 0, 0) },
		WorldBoss = { Id = "Slime", Offset = Vector3.zero },
	},
	Forest = {
		WorldBossHP = 80, WorldBossDamage = 1, Difficulty = 2, Center = ringPos(2, 5, 600), Radius = 180, MaxMonsters = 14, EliteChance = 0.06,
		GroundColor = Color3.fromRGB(40, 110, 60),
		RarityWeights = { Common = 45, Uncommon = 33, Rare = 17, Epic = 4.8, Secret = 0.2 },
		MiniBoss = { Id = "ElderTreant", Offset = Vector3.new(90, 0, 0) },
		WorldBoss = { Id = "Wolf", Offset = Vector3.zero },
	},
	Desert = {
		WorldBossHP = 100, WorldBossDamage = 1, Difficulty = 3.5, Center = ringPos(3, 5, 600), Radius = 180, MaxMonsters = 14, EliteChance = 0.07,
		GroundColor = Color3.fromRGB(220, 190, 110),
		RarityWeights = { Common = 35, Uncommon = 33, Rare = 22, Epic = 8.5, Legendary = 1.3, Secret = 0.2 },
		MiniBoss = { Id = "SandGolem", Offset = Vector3.new(90, 0, 0) },
		WorldBoss = { Id = "DesertScorpion", Offset = Vector3.zero },
	},
	Volcano = {
		WorldBossHP = 30, WorldBossDamage = 0.4, Difficulty = 5.5, Center = ringPos(4, 5, 600), Radius = 180, MaxMonsters = 14, EliteChance = 0.08,
		GroundColor = Color3.fromRGB(90, 40, 35),
		RarityWeights = { Uncommon = 35, Rare = 38, Epic = 21, Legendary = 5.8, Secret = 0.2 },
		MiniBoss = { Id = "MagmaDrake", Offset = Vector3.new(90, 0, 0) },
		WorldBoss = { Id = "ElderDragon", Offset = Vector3.zero },
	},
	Abyss = {
		WorldBossHP = 8, WorldBossDamage = 0.15, Difficulty = 8, Center = ringPos(5, 5, 600), Radius = 180, MaxMonsters = 14, EliteChance = 0.10,
		GroundColor = Color3.fromRGB(30, 20, 50),
		RarityWeights = { Rare = 40, Epic = 38, Legendary = 17.8, Abyss = 4, Secret = 0.2 },
		MiniBoss = { Id = "VoidWraith", Offset = Vector3.new(90, 0, 0) },
		WorldBoss = { Id = "Thanatos", Offset = Vector3.zero },
	},
}

---------------------------------------------------------------------
-- Daftar monster
-- Size  : ukuran badan placeholder (studs)
-- Mod   : (opsional) pengali khusus HP/Damage/Defense/AttackSpeed/Gold
---------------------------------------------------------------------
local ALL = { "Meadow", "Forest", "Desert", "Volcano", "Abyss" }

MonsterConfig.Monsters = {
	-- Meadow
	Slime       = { Name = "Slime",        Rarity = "Common",    Role = "Melee",   Biomes = { "Meadow" },           Color = Color3.fromRGB(110, 220, 110), Size = Vector3.new(3, 3, 3) },
	WildBoar    = { Name = "Wild Boar",    Rarity = "Common",    Role = "Tank",    Biomes = { "Meadow", "Forest" }, Color = Color3.fromRGB(140, 100, 70),  Size = Vector3.new(3.5, 3, 5) },
	Sprite      = { Name = "Sprite",       Rarity = "Uncommon",  Role = "Support", Biomes = { "Meadow" },           Color = Color3.fromRGB(150, 230, 255), Size = Vector3.new(2, 2.5, 2) },
	Wolf        = { Name = "Wolf",         Rarity = "Uncommon",  Role = "Melee",   Biomes = { "Meadow", "Forest" }, Color = Color3.fromRGB(120, 120, 130), Size = Vector3.new(2.5, 3, 4.5) },
	GoldenSlime = { Name = "Golden Slime", Rarity = "Secret",    Role = "Support", Biomes = { "Meadow" },           Color = Color3.fromRGB(255, 210, 60),  Size = Vector3.new(3, 3, 3), Mod = { Gold = 1.5 } },

	-- Forest
	GoblinArcher = { Name = "Goblin Archer", Rarity = "Common",   Role = "Ranged",  Biomes = { "Forest" }, Color = Color3.fromRGB(90, 150, 60),   Size = Vector3.new(2.5, 4, 2) },
	Dryad        = { Name = "Dryad",         Rarity = "Rare",     Role = "Support", Biomes = { "Forest" }, Color = Color3.fromRGB(120, 200, 140), Size = Vector3.new(2.5, 5, 2.5) },
	ElderTreant  = { Name = "Elder Treant",  Rarity = "Epic",     Role = "Tank",    Biomes = { "Forest" }, Color = Color3.fromRGB(90, 65, 40),    Size = Vector3.new(4, 7, 4) },
	BoneDragon   = { Name = "Bone Dragon",  Rarity = "Secret",Role = "Tank",    Biomes = { "Forest" }, Color = Color3.fromRGB(180, 180, 180), Size = Vector3.new(4, 7, 4) },
	
	-- Desert
	Mummy     = { Name = "Mummy",      Rarity = "Common",    Role = "Melee",   Biomes = { "Desert" }, Color = Color3.fromRGB(220, 215, 190), Size = Vector3.new(2.5, 5, 2) },
	DesertScorpion  = { Name = "Scorpion",   Rarity = "Uncommon",  Role = "Melee",   Biomes = { "Desert" }, Color = Color3.fromRGB(170, 110, 50),  Size = Vector3.new(3, 2.5, 5) },
	SandMage  = { Name = "Sand Mage",  Rarity = "Rare",      Role = "Ranged",  Biomes = { "Desert" }, Color = Color3.fromRGB(230, 170, 70),  Size = Vector3.new(2.5, 5, 2.5) },
	SandGolem = { Name = "Sand Golem", Rarity = "Epic",      Role = "Tank",    Biomes = { "Desert" }, Color = Color3.fromRGB(200, 165, 100), Size = Vector3.new(5, 6, 4) },
	SunSphinx = { Name = "Sun Sphinx", Rarity = "Legendary", Role = "Support", Biomes = { "Desert" }, Color = Color3.fromRGB(255, 200, 80),  Size = Vector3.new(4, 4, 6) },
	EmpyreanSandstorm = { Name = "Empyrean Sandstorm", Rarity = "Secret", Role = "Melee", Biomes = { "Desert" }, Color = Color3.fromRGB(255, 255, 255), Size = Vector3.new(5, 5, 5)},
	
	-- Volcano
	FireImp     = { Name = "Fire Imp",     Rarity = "Uncommon",  Role = "Ranged", Biomes = { "Volcano" }, Color = Color3.fromRGB(255, 100, 40), Size = Vector3.new(2, 3, 2) },
	LavaCrab    = { Name = "Lava Crab",    Rarity = "Rare",      Role = "Tank",   Biomes = { "Volcano" }, Color = Color3.fromRGB(200, 60, 30),  Size = Vector3.new(4, 3, 4) },
	MagmaDrake  = { Name = "Magma Drake",  Rarity = "Epic",      Role = "Melee",  Biomes = { "Volcano" }, Color = Color3.fromRGB(230, 70, 20),  Size = Vector3.new(4, 4, 7) },
	Phoenix     = { Name = "Phoenix",      Rarity = "Legendary", Role = "Support", Biomes = { "Volcano" }, Color = Color3.fromRGB(255, 150, 30), Size = Vector3.new(3, 4, 5) },
	ElderDragon = { Name = "Elder Dragon", Rarity = "Legendary", Role = "Melee",  Biomes = { "Volcano" }, Color = Color3.fromRGB(150, 30, 30),  Size = Vector3.new(5, 6, 9), Mod = { Damage = 1.2 } },
	SavageOrc   = { Name = "Savage Orc",   Rarity = "Secret", Role = "Tank",   Biomes = { "Volcano" }, Color = Color3.fromRGB(100, 50, 20),  Size = Vector3.new(4, 5, 4), Mod = { Damage = 1.5 } },
	
	-- Abyss
	LostSoul     = { Name = "Lost Soul",     Rarity = "Rare",      Role = "Melee",  Biomes = { "Abyss" }, Color = Color3.fromRGB(120, 120, 200), Size = Vector3.new(2.5, 4.5, 2) },
	VoidWraith   = { Name = "Void Wraith",   Rarity = "Epic",      Role = "Ranged", Biomes = { "Abyss" }, Color = Color3.fromRGB(80, 40, 140),   Size = Vector3.new(3, 5, 2) },
	ShadowReaper = { Name = "Shadow Reaper", Rarity = "Legendary", Role = "Melee",  Biomes = { "Abyss" }, Color = Color3.fromRGB(30, 20, 40),    Size = Vector3.new(3, 6, 2.5) },
	AbyssHorror  = { Name = "Abyss Horror",  Rarity = "Abyss",     Role = "Tank",   Biomes = { "Abyss" }, Color = Color3.fromRGB(60, 10, 40),    Size = Vector3.new(6, 7, 6) },
	Thanatos     = { Name = "Thanatos",      Rarity = "Abyss",     Role = "Melee",  Biomes = { "Abyss" }, Color = Color3.fromRGB(165, 25, 65),   Size = Vector3.new(5.5, 9.6, 5), Mod = { HP = 1.25, Damage = 1.25 } },
	
	-- AEON
	AvatarOfEmptiness = { Name = "ARTHYX, Avatar of Emptiness", Rarity = "AEON", Role = "Melee", Biomes = ALL, Color = Color3.fromRGB(100, 10, 10), Size = Vector3.new(7, 10, 10), Mod = { HP = 1.5, Damage = 1.5, AttackSpeed = 0.9 } },
	AvatarOfJudgement = { Name = "URIEL, Avatar of Judgement", Rarity = "AEON", Role = "Melee", Biomes = ALL, Color = Color3.fromRGB(100, 10, 10), Size = Vector3.new(7, 10, 10), Mod = { HP = 1.5, Damage = 1.5, AttackSpeed = 0.9 } },
	AvatarOfRebellion = { Name = "AMINO, Avatar of Rebellion", Rarity = "AEON", Role = "Tank", Biomes = ALL, Color = Color3.fromRGB(100, 10, 10), Size = Vector3.new(7, 10, 10), Mod = { HP = 1.5, Damage = 1.5, AttackSpeed = 0.9 } },
	AvatarOfBabylon = { Name = "KING ADI, Avatar of Babylon", Rarity = "AEON", Role = "Ranged", Biomes = ALL, Color = Color3.fromRGB(100, 10, 10), Size = Vector3.new(7, 10, 10), Mod = { HP = 1.5, Damage = 1.5, AttackSpeed = 0.9 } },
	VoidWarGod = {Name = "Void War God", Rarity = "AEON", Role = "Melee",  Biomes = ALL,Color = Color3.fromRGB(100, 10, 10), Size = Vector3.new(7, 10, 10), Mod = { HP = 1.5, Damage = 1.5, AttackSpeed = 0.9 }},
	UltimateOne = {Name = "Ultimate One", Rarity = "AEON", Role = "Ranged",  Biomes = ALL,Color = Color3.fromRGB(100, 10, 10), Size = Vector3.new(7, 10, 10), Mod = { HP = 1.5, Damage = 2.6, AttackSpeed = 0.9 }},
	
	-- Secret (muncul sangat jarang di semua biome)
	GlitchCube = { Name = "Glitch Cube", Rarity = "Secret", Role = "Melee", Biomes = ALL, Color = Color3.fromRGB(255, 70, 220), Size = Vector3.new(3, 3, 3), Mod = { Damage = 1.3 } },
	SunflowerRaccoon = { Name = "Sunflower Raccoon", Rarity = "Secret", Role = "Support", Biomes = {"Meadow"}, Color = Color3.fromRGB(255, 255, 0), Size = Vector3.new(4, 6, 3), Mod = { Damage = 1.5 } },
	
	-- Void Scroll
	VoidDragon = { Name = "Void Dragon", Rarity = "Secret", Role = "Tank", Biomes = ALL, Color = Color3.fromRGB(0, 0, 0), Size = Vector3.new(7, 10, 10), Mod = { HP = 2.0, Damage = 1.5, AttackSpeed = 0.9 } },	
	VoidBerserker = { Name = "Void Berserker", Rarity = "Secret", Role = "Melee", Biomes = ALL, Color = Color3.fromRGB(0, 0, 0), Size = Vector3.new(5, 7, 5), Mod = { HP = 1.5, Damage = 1.5, AttackSpeed = 0.9 } },
	VoidOutlaw = { Name = "Void Outlaw", Rarity = "Secret", Role = "Ranged", Biomes = ALL, Color = Color3.fromRGB(0, 0, 0), Size = Vector3.new(4, 6, 4), Mod = { HP = 1.5, Damage = 1.5, AttackSpeed = 0.9 } },
}

---------------------------------------------------------------------
-- Alias id lama -> id baru. Isi di sini SETIAP kali mengganti id monster di MonsterConfig.Monsters,
-- supaya data pemain yang sudah tersimpan (DataStore) dengan id lama otomatis dimigrasi
-- (lihat DataService.MigrateIds). Contoh: bila "Boar" diganti nama menjadi "WildBoar":
--   IdAliases = { Boar = "WildBoar" }
---------------------------------------------------------------------
MonsterConfig.IdAliases = {
	Boar = "WildBoar",
	Scorpion = "DesertScorpion",
}

---------------------------------------------------------------------
-- API
---------------------------------------------------------------------
local function round(n: number): number
	return math.floor(n + 0.5)
end

-- Stat dasar monster milik pemain (tanpa skala biome/tier)
function MonsterConfig.GetStats(monsterId: string)
	local m = MonsterConfig.Monsters[monsterId]
	local role = MonsterConfig.Roles[m.Role]
	local rar = MonsterConfig.Rarities[m.Rarity]
	local mod = m.Mod or {}
	return {
		HP = round(role.HP * rar.StatMult * (mod.HP or 1)),
		Damage = round(role.Damage * rar.StatMult * (mod.Damage or 1)),
		AttackSpeed = role.AttackSpeed * (mod.AttackSpeed or 1), -- serangan/detik, tidak dikali rarity
		Defense = round(role.Defense * rar.StatMult * (mod.Defense or 1)),
		GoldPerSecond = role.Gold * rar.GoldMult * (mod.Gold or 1),
		WalkSpeed = role.WalkSpeed,
		AttackRange = role.AttackRange,
	}
end

-- Stat monster liar: dikali kesulitan biome dan tier.
-- HP tumbuh penuh mengikuti Difficulty, Damage tumbuh setengahnya, Defense seperempatnya,
-- supaya pemain tidak langsung mati sekali pukul di biome tinggi.
-- biomeName (opsional): untuk World Boss dipakai pengali khusus biome (Biomes[x].WorldBossHP / WorldBossDamage)
-- supaya bos tiap biome pas dengan kekuatan pemain di tahap itu (hasil simulasi balancing).
function MonsterConfig.GetWildStats(monsterId: string, difficulty: number, tierName: string, biomeName: string?)
	local s = MonsterConfig.GetStats(monsterId)
	local tier = MonsterConfig.Tiers[tierName]
	local hpMult, dmgMult = tier.HP, tier.Damage
	if tierName == "WorldBoss" and biomeName then
		local b = MonsterConfig.Biomes[biomeName]
		if b then
			hpMult = b.WorldBossHP or hpMult
			dmgMult = b.WorldBossDamage or dmgMult
		end
	end
	s.HP = round(s.HP * difficulty * hpMult)
	s.Damage = round(s.Damage * (1 + (difficulty - 1) * 0.5) * dmgMult)
	s.Defense = round(s.Defense * (1 + (difficulty - 1) * 0.25))
	s.GoldPerSecond = nil -- monster liar tidak menghasilkan gold
	return s
end

return MonsterConfig