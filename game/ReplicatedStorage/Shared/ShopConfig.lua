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
	{ Key = "GoldX3",          Name = "x3 Gold Income",        Desc = "Semua Gold (pasif + kill) x3",                 Id = 0, Robux = 799, Color = "Yellow" },
	{ Key = "DiamondX2",       Name = "x2 Diamond Income",     Desc = "Semua Diamond x2",                             Id = 0, Robux = 599, Color = "Cyan" },
	{ Key = "RecruitX2",       Name = "x2 Recruit Chance",     Desc = "Peluang merekrut monster x2",                  Id = 0, Robux = 499, Color = "Green" },
	{ Key = "SecretRecruitX2", Name = "x2 Secret+ Recruit",    Desc = "Peluang rekrut Secret & Abyss x2",             Id = 0, Robux = 699, Color = "Purple" },
	{ Key = "MutationX2",      Name = "x2 Mutation Chance",    Desc = "Peluang semua mutasi x2",                      Id = 0, Robux = 599, Color = "Orange" },
	{ Key = "UnlimitedSprint", Name = "Unlimited Sprint",      Desc = "Stamina sprint tidak pernah habis",            Id = 0, Robux = 199, Color = "Blue" },
	{ Key = "ArmySlots3",      Name = "+3 Equip Monster",      Desc = "Kapasitas pasukan +3 slot",                    Id = 0, Robux = 399, Color = "Red" },
	{ Key = "UnlimitedStorage",Name = "Unlimited Storage",     Desc = "Simpan monster tanpa batas",                   Id = 0, Robux = 349, Color = "Blue" },
	{ Key = "VIP",             Name = "VIP",                   Desc = "Title VIP di atas kepala + bonus 10% Gold & Diamond", Id = 0, Robux = 999, Color = "Orange" },
}

-- Produk berulang (boost untuk SATU SERVER)
-- Kind "Luck"  : Mult = pengali peluang rekrut semua pemain di server. Beli lagi = durasi bertambah (stack).
-- Kind "Omni"  : peluang spawn monster rarity Secret x2.
-- Kind "Weather": event cuaca server (15 menit). Field Weather = kunci di ShopConfig.Weathers.
--   Satu cuaca aktif sekali waktu: beli cuaca yang sama = durasi bertambah, beda = diganti.
--   Tiap cuaca butuh 1 Developer Product sendiri (pemain memilih cuaca dengan memilih produknya).
ShopConfig.Products = {
	{ Key = "Luck2",   Kind = "Luck",    Mult = 2,  Duration = 3600, Name = "Server Luck x2",  Desc = "Peluang rekrut semua pemain x2 selama 1 jam", Id = 0, Robux = 49,  Color = "Green",  Attr = "Boost_Luck2" },
	{ Key = "Luck5",   Kind = "Luck",    Mult = 5,  Duration = 3600, Name = "Server Luck x5",  Desc = "Peluang rekrut semua pemain x5 selama 1 jam", Id = 0, Robux = 149, Color = "Blue",   Attr = "Boost_Luck5" },
	{ Key = "Luck10",  Kind = "Luck",    Mult = 10, Duration = 3600, Name = "Server Luck x10", Desc = "Peluang rekrut semua pemain x10 selama 1 jam", Id = 0, Robux = 299, Color = "Purple", Attr = "Boost_Luck10" },
	{ Key = "Omni",    Kind = "Omni",    Duration = 1800, Name = "Omnipresence",   Desc = "Spawn monster Secret x2 selama 30 menit", Id = 0, Robux = 199, Color = "Orange", Attr = "Boost_Omni" },
	{ Key = "WeatherRain",  Kind = "Weather", Weather = "Rain",  Duration = 900, Name = "Cuaca: Hujan",  Desc = "Hujan 15 menit: Gold semua pemain x1.25", Id = 0, Robux = 99, Color = "Blue" },
	{ Key = "WeatherSnow",  Kind = "Weather", Weather = "Snow",  Duration = 900, Name = "Cuaca: Salju",  Desc = "Salju 15 menit: Diamond semua pemain x1.25", Id = 0, Robux = 99, Color = "Cyan" },
	{ Key = "WeatherStorm", Kind = "Weather", Weather = "Storm", Duration = 900, Name = "Cuaca: Badai",  Desc = "Badai 15 menit: peluang rekrut semua pemain x1.25", Id = 0, Robux = 129, Color = "Purple" },
}

-- Efek cuaca. Buff: "Gold" | "Diamond" | "Recruit". Mult berlaku untuk semua pemain di server.
-- Tint/Brightness/Saturation = warna layar; Particle dipakai WeatherClient.
ShopConfig.Weathers = {
	Rain  = { Name = "Hujan", Buff = "Gold",    Mult = 1.25, Tint = Color3.fromRGB(165, 180, 210), Brightness = -0.10, Saturation = -0.15 },
	Snow  = { Name = "Salju", Buff = "Diamond", Mult = 1.25, Tint = Color3.fromRGB(215, 230, 255), Brightness = 0.02,  Saturation = -0.20 },
	Storm = { Name = "Badai", Buff = "Recruit", Mult = 1.25, Tint = Color3.fromRGB(130, 140, 170), Brightness = -0.22, Saturation = -0.25 },
}

ShopConfig.SecretPlus = { Secret = true, Abyss = true } -- rarity untuk pass Secret+ Recruit

return ShopConfig
