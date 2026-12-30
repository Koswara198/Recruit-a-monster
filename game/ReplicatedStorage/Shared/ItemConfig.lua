---------------------------------------------------------------------
-- ItemConfig
-- Daftar item: Mutation Item (passive permanen selama dimiliki) dan
-- Item konsumable (buff berwaktu / teleport / event).
--  * Mutation Item : menambah peluang (aditif) mutasi tertentu.
--      Luck = bonus normal, EventLuck = bonus saat Event Mutasi aktif.
--  * Kind "Buff"   : buff pemain selama Duration detik (disimpan di data, aman rejoin).
--  * Kind "Teleport": item permanen, bisa dipakai berulang (Cooldown detik).
--  * Kind "Event"  : konsumable, memulai Event Mutasi server selama Duration detik.
-- Sumber item (misal misi harian/mingguan) diatur lewat ItemService.GiveItem.
---------------------------------------------------------------------
local ItemConfig = {}

-- Mutation Item: pasif, Luck memperbesar peluang mutasi Target
-- (0.40 = peluang mutasi itu +40%; selama event pakai EventLuck).
ItemConfig.MutationItems = {
	GoldenBranch    = { Label = "Golden Branch",      Target = "Gold",     Luck = 0.40, EventLuck = 0.80, Icon = "🌿", Image = "rbxassetid://103706700567900", Desc = "Peluang mutasi Gold +40% (80% saat event)" },
	AcidFlesh       = { Label = "Acid Flesh",          Target = "Rot",      Luck = 0.40, EventLuck = 0.50, Icon = "🧫", Image = "rbxassetid://111122880847193", Desc = "Peluang mutasi Rot +40% (50% saat event)" },
	FlintFlameStone = { Label = "Flint Flame Stone",   Target = "Magma",    Luck = 0.35, EventLuck = 0.50, Icon = "🔥", Image = "rbxassetid://113358867717130", Desc = "Peluang mutasi Magma +35% (50% saat event)" },
	LightningOrb    = { Label = "Lightning Orb",       Target = "Electric", Luck = 0.35, EventLuck = 0.40, Icon = "⚡", Image = "rbxassetid://120874830604655", Desc = "Peluang mutasi Electric +35% (40% saat event)" },
	CrystalHeart    = { Label = "Crystal Heart",       Target = "Diamond",  Luck = 0.40, EventLuck = 0.75, Icon = "💎", Image = "rbxassetid://116116508262379", Desc = "Peluang mutasi Diamond +40% (75% saat event)" },
	TornedScarf     = { Label = "Torned Scarf",         Target = "Riot",     Luck = 0.35, EventLuck = 0.60, Icon = "🧣", Image = "rbxassetid://92844723960226", Desc = "Peluang mutasi Riot +35% (60% saat event)" },
	VoidShard       = { Label = "Void Shard",          Target = "Shadow",   Luck = 0.60, EventLuck = 0.70, Icon = "🌑", Image = "rbxassetid://93299996082720", Desc = "Peluang mutasi Shadow +60% (70% saat event)" },
	RainbowOrbs     = { Label = "Rainbow Orbs",        Target = "Rainbow",  Luck = 0.50, EventLuck = 0.70, Icon = "🌈", Image = "rbxassetid://110662123091940", Desc = "Peluang mutasi Rainbow +50% (70% saat event)" },
	Ticket777      = { Label = "777 Ticket",           Target = "Jackpot",  Luck = 0.80, EventLuck = 1.20, Icon = "🎰", Image = "rbxassetid://70680900636127", Desc = "Peluang mutasi Jackpot +80% (120% saat event)" },
	NebulaScale    = { Label = "Nebula Scale",        Target = "Cosmic",   Luck = 0.70, EventLuck = 1.00, Icon = "🌌", Image = "rbxassetid://127408594196256", Desc = "Peluang mutasi Cosmic +70% (100% saat event)" },
}

-- Item konsumable / pakai
ItemConfig.Items = {
	DarkClover        = { Label = "Dark Clover",        Kind = "Buff", Duration = 900,  Icon = "🍀", Image = "rbxassetid://123329404223230", Desc = "Peluang rekrut Secret+ +20% selama 15 menit", Detail = "Peluang rekrut monster Secret, Abyss, AEON, dan di atasnya naik 20%.\nSecret 10% > 12%\nAbyss 5% > 6%\nAEON 1% > 1,2%" },
	InfinityBracelet  = { Label = "Infinity Bracelet",  Kind = "Buff", Duration = 420,  Icon = "♾️", Image = "rbxassetid://134768258275593", Desc = "Semua stat pemain (termasuk luck rekrut & mutasi) x2 selama 7 menit" },
	Lifeblood         = { Label = "Lifeblood",           Kind = "Buff", Duration = 1200, Icon = "🩸", Image = "rbxassetid://78000583763328", Desc = "HP pemain +40% dari HP monster terbaik selama 20 menit" },
	PureSword         = { Label = "Pure Sword",          Kind = "Buff", Duration = 1200, Icon = "🗡️", Image = "rbxassetid://97083596230609", Desc = "Damage monster pasukan +40% selama 20 menit" },
	PotOGold          = { Label = "Pot o' Gold",         Kind = "Buff", Duration = 1800, Icon = "🪙", Image = "rbxassetid://117056267090441", Desc = "Income Gold x1.5 selama 30 menit" },
	CrystallineString = { Label = "Crystalline String",  Kind = "Buff", Duration = 900,  Icon = "🧵", Image = "rbxassetid://88228058573877", Desc = "Income Diamond x1.3 selama 15 menit" },
	EmptinessNail     = { Label = "Emptiness Nail",      Kind = "Teleport", Cooldown = 5, Icon = "📌", Image = "rbxassetid://116804814072954", Desc = "Teleport instan ke biome mana pun" },
	UniverseSeed     = { Label = "Universe Seed",       Kind = "Event", Duration = 3600, Icon = "🌱", Image = "rbxassetid://103341574244356", Desc = "Memulai Event Mutasi server selama 1 jam" },
}

ItemConfig.EventBuff = { -- efek buff terhadap sistem lain (dibaca ItemService)
	DarkClover        = { RecruitSecretPlus = 1.2 },
	InfinityBracelet  = { PlayerStat = 2, Recruit = 2, MutationLuck = 2 },
	Lifeblood         = { LifebloodPct = 0.4 },
	PureSword         = { ArmyDamage = 1.4 },
	PotOGold          = { Gold = 1.5 },
	CrystallineString = { Diamond = 1.3 },
}

-- Urutan tampil di UI
ItemConfig.Order = {
	"GoldenBranch", "AcidFlesh", "FlintFlameStone", "LightningOrb", "CrystalHeart",
	"TornedScarf", "VoidShard", "RainbowOrbs", "Ticket777", "NebulaScale",
	"DarkClover", "InfinityBracelet", "Lifeblood", "PureSword", "PotOGold",
	"CrystallineString", "EmptinessNail", "UniverseSeed",
}

return ItemConfig