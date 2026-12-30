---------------------------------------------------------------------
-- ShopConfig
-- Daftar item shop Robux. Dipakai server (ShopService) dan client (ShopClient).
--
-- CARA MENGISI ID:
--   * Pass     : Creator Hub > Monetization > Passes, salin ID ke field Id.
--   * Produk   : Creator Hub > Monetization > Developer Products, salin ID ke field Id.
--   * Id = 0   : item belum dibuat. Di Studio tombol beli langsung mengaktifkan item (uji coba),
--                di game rilis item tidak bisa dibeli sampai Id diisi.
--   * Enabled = false : item disembunyikan (sistemnya belum ada).
-- Harga asli diambil dari Roblox saat Id > 0. Field Robux hanya tampilan cadangan.
---------------------------------------------------------------------
local ShopConfig = {}

ShopConfig.VipBonus = 0.10 -- VIP: +10% Gold dan Diamond

ShopConfig.Tabs = {
	{ Name = "Pass", Label = "Pass" },
	{ Name = "Server", Label = "Boost Server" },
}

-- Pass permanen (per pemain)
ShopConfig.Passes = {
	{ Key = "GoldX3",          Name = "x3 Gold Income",        Desc = "Semua Gold (pasif + kill) x3",                 Id = 2134151701, Robux = 449, Color = "Yellow" },
	{ Key = "DiamondX2",       Name = "x2 Diamond Income",     Desc = "Semua Diamond x2",                             Id = 2134380942, Robux = 299, Color = "Cyan" },
	{ Key = "RecruitX2", Enabled = false,       Name = "x2 Recruit Chance",     Desc = "Peluang merekrut monster x2",                  Id = 0, Robux = 299, Color = "Green" },
	{ Key = "SecretRecruitX2", Enabled = false, Name = "x2 Secret+ Recruit",    Desc = "Peluang rekrut Secret & Abyss x2",             Id = 0, Robux = 499, Color = "Purple" },
	{ Key = "MutationX2", Enabled = false,      Name = "x2 Mutation Chance",    Desc = "Peluang semua mutasi x2",                      Id = 0, Robux = 349, Color = "Orange" },
	{ Key = "UnlimitedSprint", Name = "Unlimited Sprint",      Desc = "Stamina sprint tidak pernah habis",            Id = 2134380943, Robux = 199, Color = "Blue" },
	{ Key = "ArmySlots3",      Name = "+3 Equip Monster",      Desc = "Kapasitas pasukan +3 slot",                    Id = 2134355030, Robux = 399, Color = "Red" },
	{ Key = "UnlimitedStorage",Name = "Unlimited Storage",     Desc = "Simpan monster tanpa batas",                   Id = 2134604314, Robux = 299, Color = "Blue" },
	{ Key = "VIP",             Name = "VIP",                   Desc = "Title VIP di atas kepala + bonus 10% Gold & Diamond", Id = 2134386788, Robux = 249, Color = "Orange" },
}

-- Produk berulang (boost untuk SATU SERVER)
-- Kind "Luck"  : Mult = pengali peluang rekrut semua pemain di server. Beli lagi = durasi bertambah (stack).
-- Kind "Omni"  : peluang spawn monster rarity Secret x2.
-- Kind "Weather": event cuaca server (15 menit). Field Weather = kunci di ShopConfig.Weathers.
-- Kind "Item"  : memberi item konsumable ke pembeli (field Item = kunci di ItemConfig.Items).
--   Satu cuaca aktif sekali waktu: beli cuaca yang sama = durasi bertambah, beda = diganti.
--   Tiap cuaca butuh 1 Developer Product sendiri (pemain memilih cuaca dengan memilih produknya).
ShopConfig.Products = {
	{ Key = "Luck2", Enabled = false,   Kind = "Luck",    Mult = 2,  Duration = 3600, Name = "Server Luck x2",  Desc = "Peluang rekrut semua pemain x2 selama 1 jam", Id = 0, Robux = 79,  Color = "Green",  Attr = "Boost_Luck2" },
	{ Key = "Luck5", Enabled = false,   Kind = "Luck",    Mult = 5,  Duration = 3600, Name = "Server Luck x5",  Desc = "Peluang rekrut semua pemain x5 selama 1 jam", Id = 0, Robux = 199, Color = "Blue",   Attr = "Boost_Luck5" },
	{ Key = "Luck10", Enabled = false,  Kind = "Luck",    Mult = 10, Duration = 1800, Name = "Server Luck x10", Desc = "Peluang rekrut semua pemain x10 selama 30 menit", Id = 0, Robux = 399, Color = "Purple", Attr = "Boost_Luck10" },
	{ Key = "Omni", Enabled = false,    Kind = "Omni",    Duration = 1800, Name = "Omnipresence",   Desc = "Spawn monster Secret x2 selama 30 menit", Id = 0, Robux = 299, Color = "Orange", Attr = "Boost_Omni" },
	{ Key = "WeatherRain",  Kind = "Weather", Weather = "Rain",  Duration = 900, Name = "Cuaca: Hujan",  Desc = "Hujan 15 menit: Gold semua pemain x1.25", Id = 3754280678, Robux = 99, Color = "Blue" },
	{ Key = "WeatherSnow",  Kind = "Weather", Weather = "Snow",  Duration = 900, Name = "Cuaca: Salju",  Desc = "Salju 15 menit: Diamond semua pemain x1.25", Id = 3754280686, Robux = 99, Color = "Cyan" },
	{ Key = "WeatherStorm", Enabled = false, Kind = "Weather", Weather = "Storm", Duration = 900, Name = "Cuaca: Badai",  Desc = "Badai 15 menit: peluang rekrut semua pemain x1.25", Id = 0, Robux = 129, Color = "Purple" },
	{ Key = "UniverseSeed", Enabled = false, Kind = "Item", Item = "UniverseSeed", Count = 1, Name = "Universe Seed", Desc = "Item: memulai Event Mutasi server selama 1 jam", Id = 0, Robux = 149, Color = "Orange" },
}

-- Efek cuaca. Buff: "Gold" | "Diamond" | "Recruit". Mult berlaku untuk semua pemain di server.
-- Tint/Brightness/Saturation = warna layar; Particle dipakai WeatherClient.
ShopConfig.Weathers = {
	Rain  = { Name = "Hujan", Buff = "Gold",    Mult = 1.25, Tint = Color3.fromRGB(165, 180, 210), Brightness = -0.10, Saturation = -0.15 },
	Snow  = { Name = "Salju", Buff = "Diamond", Mult = 1.25, Tint = Color3.fromRGB(215, 230, 255), Brightness = 0.02,  Saturation = -0.20 },
	Storm = { Name = "Badai", Buff = "Recruit", Mult = 1.25, Tint = Color3.fromRGB(130, 140, 170), Brightness = -0.22, Saturation = -0.25 },
}

-- Lucky Day: event otomatis (tidak dijual). Peluang rekrut +30% (x1.3) untuk semua pemain.
ShopConfig.Weathers.LuckyDay = { Name = "🍀 Lucky Day", Buff = "Recruit", Mult = 1.3, Tint = Color3.fromRGB(235, 255, 215), Brightness = 0.03, Saturation = 0.15 }
ShopConfig.LuckyDay = {
	Enabled = true,
	Interval = 30 * 60, -- jeda antar event (detik)
	Duration = 10 * 60, -- lama event (detik)
}

ShopConfig.SecretPlus = { Secret = true, Abyss = true } -- rarity untuk pass Secret+ Recruit

-- ICON SHOP: isi dengan "rbxassetid://..." . Kosong = tampil placeholder.
ShopConfig.Icons = {
	VoidScroll = "", PremiumScroll = "",
	GoldX3 = "", DiamondX2 = "", RecruitX2 = "", SecretRecruitX2 = "", MutationX2 = "",
	UnlimitedSprint = "", ArmySlots3 = "", UnlimitedStorage = "", VIP = "",
	Luck2 = "", Luck5 = "", Luck10 = "", Omni = "",
	WeatherRain = "", WeatherSnow = "", WeatherStorm = "", UniverseSeed = "rbxassetid://103341574244356",
}

-- Recruit Scroll (BARU TAMPILAN: belum ada sistem beli/gacha). Monsters = isi banner.
-- Chance dan Robux masih CONTOH: samakan dengan sistem gacha sebelum dijual.
-- Monsters diurutkan dari termudah (kiri) ke tersulit (kanan, kartu besar).
ShopConfig.ScrollsEnabled = true

ShopConfig.RecruitScrolls = {
	{ Key = "VoidScroll", Name = "Void Recruit Scroll", Color = "Purple",
		Image = "rbxassetid://92069215120016",
		EndsAt = DateTime.fromUniversalTime(2027, 1, 13).UnixTimestamp, -- hitung mundur banner
		Offers = { { Amount = 50, Robux = 3499 }, { Amount = 10, Robux = 799 }, { Amount = 3, Robux = 249 }, { Amount = 1, Robux = 99 } },
		Monsters = {
			{ Id = "VoidDragon",    Chance = "50%" },
			{ Id = "VoidOutlaw",    Chance = "30%" },
			{ Id = "VoidBerserker", Chance = "17%" },
			{ Id = "VoidWarGod",    Chance = "2.5%" },
			{ Id = "UltimateOne",   Chance = "0.5%" },
		} },
	{ Key = "PremiumScroll", Enabled = false, Name = "Premium Recruit Scroll", Color = "Orange", Amounts = { 1, 3, 10 },
		Monsters = { { Image = "", Chance = "?%" }, { Image = "", Chance = "?%" }, { Image = "", Chance = "?%" }, { Image = "", Chance = "?%" }, { Image = "", Chance = "?%" } } },
}

return ShopConfig
