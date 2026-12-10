local SkillConfig = {}

SkillConfig.Categories = {
	{ Name = "Combat",      Label = "Combat",  Color = Color3.fromRGB(235, 90, 90) },
	{ Name = "Recruitment", Label = "Recruit", Color = Color3.fromRGB(170, 100, 235) },
	{ Name = "Economy",     Label = "Economy", Color = Color3.fromRGB(240, 200, 70) },
	{ Name = "Army",        Label = "Army",    Color = Color3.fromRGB(80, 170, 255) },
}

---------------------------------------------------------------------
-- Kind     : "Percent" (PerLevel 0.1 = +10%) atau "Flat" (PerLevel 4 = +4)
-- Biaya naik dari level L ke L+1 = BaseCost x CostGrowth ^ L
---------------------------------------------------------------------
SkillConfig.Skills = {
	CombatDamage  = { Name = "Kekuatan Serang", Desc = "Damage serangan pemain",        Category = "Combat",      Kind = "Percent", PerLevel = 0.10, MaxLevel = 10, BaseCost = 300, CostGrowth = 1.6 },
	CombatHP      = { Name = "Vitalitas",       Desc = "HP maksimum pemain",            Category = "Combat",      Kind = "Percent", PerLevel = 0.10, MaxLevel = 10, BaseCost = 300, CostGrowth = 1.6 },
	CombatDefense = { Name = "Baju Besi",       Desc = "Defense pemain",                Category = "Combat",      Kind = "Flat",    PerLevel = 4,    MaxLevel = 10, BaseCost = 400, CostGrowth = 1.6, Unit = "Defense" },

	RecruitChance = { Name = "Pawang Monster",  Desc = "Peluang merekrut (relatif)",    Category = "Recruitment", Kind = "Percent", PerLevel = 0.06, MaxLevel = 10, BaseCost = 600, CostGrowth = 1.7 },

	GoldBoost     = { Name = "Tambang Emas",    Desc = "Gold per detik dari monster",   Category = "Economy",     Kind = "Percent", PerLevel = 0.10, MaxLevel = 10, BaseCost = 400, CostGrowth = 1.8 },

	ArmyDamage    = { Name = "Pasukan Garang",  Desc = "Damage semua monster pasukan",  Category = "Army",        Kind = "Percent", PerLevel = 0.08, MaxLevel = 10, BaseCost = 350, CostGrowth = 1.6 },
	ArmyHP        = { Name = "Pasukan Tangguh", Desc = "HP semua monster pasukan",      Category = "Army",        Kind = "Percent", PerLevel = 0.08, MaxLevel = 10, BaseCost = 350, CostGrowth = 1.6 },
	ArmyCapacity  = { Name = "Barak Besar",     Desc = "Kapasitas pasukan",             Category = "Army",        Kind = "Flat",    PerLevel = 1,    MaxLevel = 10, BaseCost = 700, CostGrowth = 1.85, Unit = "slot" },
}

-- Urutan tampil di UI
SkillConfig.Order = {
	"CombatDamage", "CombatHP", "CombatDefense",
	"RecruitChance",
	"GoldBoost",
	"ArmyDamage", "ArmyHP", "ArmyCapacity",
}

---------------------------------------------------------------------
-- API (aman dipanggil dari server dan client)
---------------------------------------------------------------------
-- Level tersimpan selalu dibersihkan: bukan angka / NaN / di luar batas -> dibatasi
function SkillConfig.GetLevel(skills: any, id: string): number
	local def = SkillConfig.Skills[id]
	if not def or type(skills) ~= "table" then
		return 0
	end
	local lv = skills[id]
	if type(lv) ~= "number" or lv ~= lv then
		return 0
	end
	return math.clamp(math.floor(lv), 0, def.MaxLevel)
end

-- Biaya naik dari `level` ke level+1. nil jika sudah maksimum.
function SkillConfig.GetCost(id: string, level: number): number?
	local def = SkillConfig.Skills[id]
	if not def or level >= def.MaxLevel then
		return nil
	end
	return math.floor(def.BaseCost * def.CostGrowth ^ level + 0.5)
end

-- Bonus total: Percent -> 0.3 (=+30%), Flat -> 12 (=+12)
function SkillConfig.GetBonus(skills: any, id: string): number
	local def = SkillConfig.Skills[id]
	if not def then
		return 0
	end
	return SkillConfig.GetLevel(skills, id) * def.PerLevel
end

function SkillConfig.FormatEffect(id: string, level: number): string
	local def = SkillConfig.Skills[id]
	local v = level * def.PerLevel
	if def.Kind == "Percent" then
		return ("+%d%%"):format(math.floor(v * 100 + 0.5))
	end
	return ("+%d %s"):format(math.floor(v + 0.5), def.Unit or "")
end

return SkillConfig