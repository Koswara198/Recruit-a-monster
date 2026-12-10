---------------------------------------------------------------------
-- MutationConfig
-- Trait mutasi monster hasil rekrut: Gold < Diamond < Rainbow. Terpisah dari ukuran (SizeConfig).
-- Mutasi BISA MENUMPUK: tiap mutasi diundi sendiri-sendiri (lihat RecruitService), sehingga satu monster
-- bisa punya Gold + Diamond + Rainbow sekaligus. Pengali tiap mutasi yang didapat saling dikali.
--  * Chance      : peluang absolut tiap mutasi (diundi independen)
--  * StatMult    : pengali HP, Damage, Defense (dan ATK/HP di UI)
--  * GoldMult    : pengali Gold/dtk dan harga jual
--  * DiamondMult : pengali Diamond/mnt pet di plot; DiamondAdd = tambahan flat Diamond/mnt
--                  (supaya monster Common yang dasarnya 0 Diamond tetap merasakan mutasinya)
--  * Tint/TintAmount/Material/Reflectance : tampilan model; Color = warna UI/efek; Rainbow = warna berputar
--
-- Disimpan di data pemain sebagai Data.Monsters[i].Mutation = KUNCI KANONIS berupa nama mutasi yang
-- diurutkan dari paling umum ke paling langka dan digabung "+", mis. "Gold", "Gold+Rainbow",
-- "Gold+Diamond+Rainbow" (nil = tanpa mutasi). MutationConfig.Get(kunci) mengembalikan data gabungannya.
---------------------------------------------------------------------
local MutationConfig = {}

-- Urut dari paling umum ke paling langka
MutationConfig.Order = { "Gold", "Diamond", "Rainbow" }

MutationConfig.Mutations = {
	Gold = {
		Label = "Gold", Chance = 0.05, StatMult = 1.3, GoldMult = 2.0, DiamondMult = 1.0, DiamondAdd = 0,
		Color = Color3.fromRGB(255, 205, 50),
		Tint = Color3.fromRGB(255, 200, 40), TintAmount = 0.7, Material = Enum.Material.Metal, Reflectance = 0.25,
	},
	Diamond = {
		Label = "Diamond", Chance = 0.015, StatMult = 1.8, GoldMult = 1.5, DiamondMult = 2.5, DiamondAdd = 0.2,
		Color = Color3.fromRGB(110, 225, 255),
		Tint = Color3.fromRGB(150, 235, 255), TintAmount = 0.7, Material = Enum.Material.Glass, Reflectance = 0.3,
	},
	Rainbow = {
		Label = "Rainbow", Chance = 0.003, StatMult = 2.5, GoldMult = 3.0, DiamondMult = 3.0, DiamondAdd = 0.5,
		Color = Color3.fromRGB(255, 120, 220), Rainbow = true,
		Tint = Color3.fromRGB(255, 120, 220), TintAmount = 0.8, Material = Enum.Material.Neon, Reflectance = 0,
	},
}

MutationConfig.AnnounceFrom = "Diamond" -- mutasi ini ke atas (atau 2+ mutasi sekaligus) diumumkan ke semua pemain
MutationConfig.SaveFrom = "Gold"        -- (semua mutasi langsung disimpan ke DataStore)
-- Untuk testing: isi nama mutasi atau tumpukan (mis. "Rainbow" atau "Gold+Rainbow"); SEMUA rekrut jadi itu.
-- Kembalikan ke false sebelum rilis!
MutationConfig.DebugForce = false

-- Peringkat: Gold = 1 ... Rainbow = 3
MutationConfig.Rank = {}
local lowerLookup = {}
for i, name in MutationConfig.Order do
	MutationConfig.Rank[name] = i
	lowerLookup[name:lower()] = name
end

local combos = {} -- cache: teks kunci -> data gabungan (false = tidak valid)

-- Data gabungan untuk kunci mutasi ("Gold" / "Gold+Rainbow" / ...), atau nil jika tanpa mutasi / tidak valid
-- (aman dipanggil dengan input apa pun). Isi:
--   Key (kanonis), Names (rendah->tinggi), Count, Label ("Gold + Rainbow"), Text ("GOLD + RAINBOW"),
--   Chance (hasil kali), StatMult/GoldMult/DiamondMult (hasil kali), DiamondAdd (jumlah),
--   Color (warna mutasi terlangka), Rainbow (ada Rainbow?), Rank (peringkat terlangka),
--   SortRank (Count*10 + Rank), Styles (data tiap mutasi, TERLANGKA dulu)
function MutationConfig.Get(key: any)
	if type(key) ~= "string" then
		return nil
	end
	local cached = combos[key]
	if cached ~= nil then
		return cached or nil
	end

	local set, count = {}, 0
	for part in key:gmatch("[^+]+") do
		if not MutationConfig.Mutations[part] then
			combos[key] = false
			return nil
		end
		if not set[part] then
			set[part] = true
			count += 1
		end
	end
	if count == 0 then
		combos[key] = false
		return nil
	end

	local data = {
		Names = {}, Styles = {}, Count = count,
		Chance = 1, StatMult = 1, GoldMult = 1, DiamondMult = 1, DiamondAdd = 0, Rainbow = false,
	}
	local labels = {}
	for _, name in MutationConfig.Order do
		if set[name] then
			local m = MutationConfig.Mutations[name]
			table.insert(data.Names, name)
			table.insert(labels, m.Label)
			data.Chance *= m.Chance
			data.StatMult *= m.StatMult
			data.GoldMult *= m.GoldMult
			data.DiamondMult *= m.DiamondMult
			data.DiamondAdd += m.DiamondAdd
			if m.Rainbow then
				data.Rainbow = true
			end
			data.TopName = name
		end
	end
	for i = #data.Names, 1, -1 do
		table.insert(data.Styles, MutationConfig.Mutations[data.Names[i]])
	end
	data.Key = table.concat(data.Names, "+")
	data.Label = table.concat(labels, " + ")
	data.Text = data.Label:upper()
	data.Color = MutationConfig.Mutations[data.TopName].Color
	data.Rank = MutationConfig.Rank[data.TopName]
	data.SortRank = count * 10 + data.Rank
	combos[key] = data
	return data
end

-- "gold+rainbow" / "Gold, Rainbow" (huruf besar-kecil bebas) -> kunci kanonis, atau nil + bagian yang salah
function MutationConfig.Parse(input: any): (string?, string?)
	local set, any = {}, false
	for part in tostring(input):gmatch("[^+,%s]+") do
		local name = lowerLookup[part:lower()]
		if not name then
			return nil, part
		end
		set[name] = true
		any = true
	end
	if not any then
		return nil, tostring(input)
	end
	local names = {}
	for _, name in MutationConfig.Order do
		if set[name] then
			table.insert(names, name)
		end
	end
	return table.concat(names, "+")
end

function MutationConfig.StatMult(key: any): number
	local m = MutationConfig.Get(key)
	return m and m.StatMult or 1
end

function MutationConfig.GoldMult(key: any): number
	local m = MutationConfig.Get(key)
	return m and m.GoldMult or 1
end

-- Diamond/mnt setelah mutasi: dasar x hasil kali DiamondMult + jumlah DiamondAdd
function MutationConfig.Diamond(key: any, baseDpm: number): number
	local m = MutationConfig.Get(key)
	if not m then
		return baseDpm
	end
	return math.floor((baseDpm * m.DiamondMult + m.DiamondAdd) * 1000 + 0.5) / 1000
end

-- "[GOLD + RAINBOW] " untuk gabungan, "" jika tanpa mutasi
function MutationConfig.Prefix(key: any): string
	local m = MutationConfig.Get(key)
	return m and ("[" .. m.Text .. "] ") or ""
end

return MutationConfig
