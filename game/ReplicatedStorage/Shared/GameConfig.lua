local GameConfig = {
	MaxPlayers = 7,
	DataStoreName = "MonsterGame_PlayerData_v1",
	AutosaveInterval = 60,

	Plot = {
		RingRadius = 220,          -- jarak plot dari pusat dunia
		AbsoluteSize = 100,        -- ukuran plot TETAP untuk semua level (studs); upgrade hanya
		                           -- menambah slot monster yang ditampilkan (SlotsPerLevel)
		MaxLevel = 5,
		UpgradeCosts = { 500, 1500, 4000, 10000 }, -- biaya naik dari Lv1->2, 2->3, dst
	},

	-- Monster yang ditaruh di plot: satu-satunya sumber income pasif (Gold & Diamond)
	PlotPets = {
		SlotsPerLevel = { 3, 5, 8, 12, 16 },   -- slot pet per level plot (Lv1..Lv5)
		MaxExtraSlots = 4,                      -- slot tambahan yang bisa dibeli (maks total 20)
		ExtraSlotCosts = { 20, 50, 100, 200 },
		HotbarSize = 9,                        -- jumlah slot hotbar (tombol angka 1..N)  -- harga slot tambahan ke-1, ke-2, ... (Diamond)
		ActionCooldown = 0.1,                   -- anti-spam remote

		-- Pet berkeliaran di dalam plot (tidak bisa keluar batas plot)
		WanderSpeed = 6,    -- kecepatan jalan pet (studs/detik)
		WanderMargin = 6,   -- target jalan minimal sejauh ini dari tepi plot
		IdleMin = 1.5,      -- jeda diam antar langkah (detik, acak min..maks)
		IdleMax = 5,
		FenceHeight = 14,   -- tinggi pagar tak terlihat yang HANYA menahan pet
	},

	-- Template data pemain baru (akan diperluas di tahap berikutnya)
	Defaults = {
		Gold = 1000,
		Diamonds = 0,
		Rebirths = 0,    -- jumlah Rebirth (bonus permanen)
		PlotLevel = 1,
		Monsters = {},
		Army = {},      -- BARU: daftar Uid monster yang dipasang jadi pasukan
		Skills = {},
		PlotPets = {},      -- Uid monster yang sedang ditaruh di plot
		ExtraPetSlots = 0,  -- jumlah slot tambahan yang sudah dibeli dengan Diamond
		LockedPets = {},
		Hotbar = {},          -- Uid monster di hotbar (slot kosong = ""); tempat menyiapkan monster sebelum ditaruh di plot    -- Uid pet yang dikunci (tidak bisa dijual, termasuk jual massal)
	},
	
	Combat = {
		PlayerBase = {
			HP = 150,
			Damage = 15,
			Defense = 0,
			AttackCooldown = 0.5, -- detik per serangan
			AttackRange = 9,      -- studs
		},
		RangeTolerance = 1.5,   -- toleransi lag antara posisi client dan server
		AttackArcDot = 0,       -- 0 = target harus ada di depan (setengah lingkaran)
		DefenseConstant = 100,  -- reduksi = Defense / (Defense + 100)
		SpawnProtection = 3,    -- detik kebal setelah respawn
	},
	
	Recruit = {
		MaxChance = 0.95,  -- batas atas peluang rekrut, tidak pernah 100% kecuali mode debug
		-- Pengali peluang dasar rarity (MonsterConfig.Rarities[x].RecruitChance)
		TierMult = { Normal = 1, Elite = 1.15, MiniBoss = 1.35, WorldBoss = 1.6 },
		AnnounceFrom = "Legendary", -- rarity ini ke atas diumumkan ke semua pemain
		SaveFrom = "Legendary",     -- rarity ini ke atas langsung disimpan ke DataStore
		DebugForceChance = false,   -- isi angka 0..1 untuk testing (0 = selalu gagal, 1 = selalu berhasil). Kembalikan ke false sebelum rilis!
	},
	
	Army = {
		BaseCapacity = 3,        -- kapasitas awal (Tahap 7 menambah lewat Skill Tree)
		AeonRarity = "AEON",        -- monster rarity ini memakai slot AEON khusus (terpisah dari kapasitas biasa)
		AeonBaseCapacity = 1,       -- slot AEON dasar; bisa ditambah lewat Skill Tree (skill id "AeonCapacity")
		MaxCapacity = 30,        -- batas keras
		TickInterval = 0.2,      -- AI tiap pasukan berpikir tiap 0.2 detik
		MaxGroupsPerFrame = 2,   -- maksimal pasukan pemain yang diproses per frame
		RetargetInterval = 1,
		UnitRespawn = 15,        -- detik sampai unit yang gugur kembali (cadangan bila rarity tidak ada di tabel)
		-- Respawn unit menurut rarity (detik). Makin langka makin lama, supaya kematian punya harga.
		UnitRespawnByRarity = {
			Common = 20, Uncommon = 25, Rare = 35, Epic = 50,
			Legendary = 80, Secret = 120, Abyss = 180, AEON = 240,
		},
		UnitRespawnCap = 60, -- batas atas respawn (detik), berlaku untuk semua rarity
		-- Keringanan pemain baru: selama plot masih level <= angka ini, respawn dikali pengali.
		NewPlayerMaxPlotLevel = 1,
		NewPlayerRespawnMult = 0.5,
		ActionCooldown = 0.1,    -- anti-spam remote
		TeleportDistance = 120,  -- unit tertinggal terlalu jauh akan dipindah ke pemain
		CatchUpDistance = 18,    -- lebih jauh dari ini, unit berlari lebih cepat
		VoidY = -30,
		IdleRegenPerTick = 0.005, -- regen HP unit saat tidak bertarung (0.5% per tick)

		RallyMaxDistance = 200,  -- titik Attack maksimal sejauh ini dari pemain
		RallyTimeout = 45,       -- Attack ke titik tertentu kembali ke Follow setelah ini
		RallyIdleRevert = 8,     -- ... atau setelah N detik tanpa musuh setelah tiba

		SupportHealMult = 2.5,   -- heal = Damage x angka ini
		HealThreshold = 0.85,    -- heal hanya jika HP target di bawah 85%

		-- Monster liar yang memukul pemain bisa mengarah ke unit pasukan di sekitarnya
		RedirectChance = 0.7,
		TankRedirectChance = 0.9, -- jika ada Tank dalam jangkauan

		-- Engage: radius cari musuh di sekitar titik jangkar
		-- Chase : boleh mengejar musuh keluar posisi?
		Commands = {
			Follow = { Engage = 30, Chase = true },
			Attack = { Engage = 70, Chase = true },
			Defend = { Engage = 22, Chase = true },
			Hold   = { Engage = 0,  Chase = false }, -- hanya menyerang yang masuk jangkauan
		},

		-- Jarak unit dari titik formasi, per role (Tank paling dekat, Ranged/Support di belakang)
		FormationRadius = { Tank = 7, Melee = 9, Ranged = 12, Support = 13 },
	},
	
	Sprint = {
		SpeedMultiplier = 1.6,  -- WalkSpeed dikali angka ini saat sprint (16 -> ~25.6)
		MaxStamina = 100,
		DrainPerSecond = 22,    -- stamina habis ~4.5 detik jika terus berlari
		RegenPerSecond = 16,    -- pulih saat tidak sprint
		RegenDelay = 1,         -- detik jeda setelah sprint sebelum stamina pulih
		MinToStart = 15,        -- minimal stamina untuk mulai sprint lagi
	},

	Economy = {
		TickInterval = 1,         -- gold ditambahkan tiap N detik
		MaxDelta = 5,             -- batas waktu yang dihitung per tick (mencegah lonjakan setelah lag)
		-- Income pasif HANYA dari monster yang ditaruh di plot (monster di pasukan tidak menghasilkan)
		PlotBonusPerLevel = 0.10, -- tiap level plot (di atas 1) menambah +10% income
		MaxGold = 1e12,
		MaxDiamonds = 1e9,

		-- Diamond per MENIT yang dihasilkan satu monster di plot, menurut rarity
		DiamondPerMinute = {
			Common = 0, Uncommon = 0.1, Rare = 0.3, Epic = 0.8,
			Legendary = 2, Secret = 6, Abyss = 12,
		},
		-- Diamond sekali dapat saat membunuh monster liar (per tier)
		KillDiamond = { Normal = 0, Elite = 1, MiniBoss = 3, WorldBoss = 15 },

		-- Jual pet: harga = Gold/detik pet x GoldSeconds (min MinPrice). Hanya Gold, tanpa Diamond.
		Sell = { GoldSeconds = 120, MinPrice = 10, ActionCooldown = 0.15 },

		-- Gold dari membunuh monster liar = Base x Difficulty biome x TierMult
		KillGold = {
			Base = 6,
			TierMult = { Normal = 1, Elite = 3, MiniBoss = 12, WorldBoss = 50 },
		},
	},
}

function GameConfig.GetPlotSize(level: number): number
	return GameConfig.Plot.AbsoluteSize -- ukuran absolut: sama untuk semua level plot
end

return GameConfig