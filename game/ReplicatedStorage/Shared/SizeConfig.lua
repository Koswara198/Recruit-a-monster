---------------------------------------------------------------------
-- SizeConfig
-- Trait ukuran monster hasil rekrut: Big < Huge < Colossal < Titan.
--  * Diundi sekali setiap rekrut BERHASIL (RecruitService). Tanpa trait = ukuran normal.
--  * Chance   : peluang absolut tiap ukuran (saling lepas; jumlah semuanya harus < 1)
--  * Scale    : pengali ukuran MODEL (Model:ScaleTo)
--  * StatMult : pengali HP, Damage, Defense (dan ATK/HP yang tampil di UI)
--  * GoldMult : pengali Gold/dtk dan harga jual. Diamond/dtk TIDAK ikut berubah.
-- Disimpan di data pemain sebagai Data.Monsters[i].Size = "Big" | "Huge" | "Colossal" | "Titan"
-- (nil = normal), jadi monster lama otomatis tetap normal.
---------------------------------------------------------------------
local SizeConfig = {}

-- Urut dari kecil ke besar (sekaligus dari paling umum ke paling langka)
SizeConfig.Order = { "Big", "Huge", "Colossal", "Titan" }

SizeConfig.Sizes = {
	Big      = { Label = "Big",      Chance = 0.10,  Scale = 1.2,  StatMult = 1.25, GoldMult = 1.15, Color = Color3.fromRGB(100, 210, 230) },
	Huge     = { Label = "Huge",     Chance = 0.03,  Scale = 1.45, StatMult = 1.6,  GoldMult = 1.4,  Color = Color3.fromRGB(150, 230, 90) },
	Colossal = { Label = "Colossal", Chance = 0.008, Scale = 1.8,  StatMult = 2.2,  GoldMult = 1.9,  Color = Color3.fromRGB(255, 120, 60) },
	Titan    = { Label = "Titan",    Chance = 0.002, Scale = 2.3,  StatMult = 3.2,  GoldMult = 2.8,  Color = Color3.fromRGB(255, 215, 70) },
}

SizeConfig.AnnounceFrom = "Colossal" -- ukuran ini ke atas diumumkan ke semua pemain
SizeConfig.SaveFrom = "Huge"         -- ukuran ini ke atas langsung disimpan ke DataStore
SizeConfig.DebugForce = false        -- isi nama ukuran (mis. "Titan") untuk testing: SEMUA rekrut jadi ukuran itu. Kembalikan ke false sebelum rilis!

-- Peringkat: Big = 1 ... Titan = 4
SizeConfig.Rank = {}
for i, name in SizeConfig.Order do
	SizeConfig.Rank[name] = i
end

-- Data ukuran, atau nil jika tidak ada trait / nama tidak dikenal (aman dipanggil dengan input apa pun)
function SizeConfig.Get(name: any)
	if type(name) == "string" then
		return SizeConfig.Sizes[name]
	end
	return nil
end

function SizeConfig.Scale(name: any): number
	local s = SizeConfig.Get(name)
	return s and s.Scale or 1
end

function SizeConfig.StatMult(name: any): number
	local s = SizeConfig.Get(name)
	return s and s.StatMult or 1
end

function SizeConfig.GoldMult(name: any): number
	local s = SizeConfig.Get(name)
	return s and s.GoldMult or 1
end

-- "[TITAN] " untuk Titan, "" jika tanpa trait
function SizeConfig.Prefix(name: any): string
	local s = SizeConfig.Get(name)
	return s and ("[" .. s.Label:upper() .. "] ") or ""
end

return SizeConfig
