---------------------------------------------------------------------
-- TraitUtil
-- Alat bersama untuk trait monster (ukuran + mutasi): peluang gabungan, format "1/N", dan nama lengkap.
-- Peluang gabungan = hasil kali peluang SEMUA trait yang didapat, mis.
--   Big (1/10) x Gold (1/20) x Rainbow (1/333) = 1/66,667
---------------------------------------------------------------------
local SizeConfig = require(script.Parent.SizeConfig)
local MutationConfig = require(script.Parent.MutationConfig)

local TraitUtil = {}

-- Rekrut dengan peluang gabungan trait selangka ini (atau lebih langka) diumumkan ke semua pemain
TraitUtil.AnnounceChance = 1 / 1000

-- Peluang gabungan ukuran + mutasi (1 jika tidak ada trait)
function TraitUtil.Chance(sizeName: string?, mutationKey: string?): number
	local chance = 1
	local size = SizeConfig.Get(sizeName)
	if size then
		chance *= size.Chance
	end
	local mut = MutationConfig.Get(mutationKey)
	if mut then
		chance *= mut.Chance
	end
	return chance
end

-- 0.1 -> "1/10", 0.85 -> "1/1.2", 0.0000150 -> "1/66,667"
function TraitUtil.Format(chance: number): string
	if chance <= 0 then
		return "1/-"
	end
	local n = 1 / chance
	if n < 10 then
		local s = string.format("%.1f", n):gsub("%.0$", "")
		return "1/" .. s
	end
	local s = tostring(math.floor(n + 0.5))
	local k
	repeat
		s, k = s:gsub("^(%d+)(%d%d%d)", "%1,%2")
	until k == 0
	return "1/" .. s
end

-- "Slime [GOLD + RAINBOW] [BIG]" -> urutan: nama monster, mutasi, ukuran
function TraitUtil.FullName(name: string, sizeName: string?, mutationKey: string?): string
	local text = name
	local mut = MutationConfig.Get(mutationKey)
	if mut then
		text ..= " [" .. mut.Text .. "]"
	end
	local size = SizeConfig.Get(sizeName)
	if size then
		text ..= " [" .. size.Label:upper() .. "]"
	end
	return text
end

return TraitUtil
