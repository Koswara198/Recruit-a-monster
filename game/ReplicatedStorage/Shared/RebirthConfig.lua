---------------------------------------------------------------------
-- RebirthConfig
-- Satu sumber kebenaran untuk Rebirth (dipakai server dan client).
-- Rebirth ke-(N+1) butuh Gold sebesar Cost(N). Setelah Rebirth: Gold kembali ke awal,
-- lalu bonus PERMANEN naik: Gold x(1 + 0.25 N) dan peluang rekrut x(1 + 0.02 N).
-- Ubah angka di bawah untuk menyeimbangkan ekonomi.
---------------------------------------------------------------------
local RebirthConfig = {
	BaseCost = 1_000_000, -- syarat Gold untuk Rebirth pertama
	CostGrowth = 2.5, -- syarat dikali angka ini tiap Rebirth
	MaxCost = 900_000_000_000, -- batas atas syarat (harus di bawah Economy.MaxGold agar tetap bisa dicapai)
	GoldPerRebirth = 0.25, -- +25% Gold per Rebirth (penjumlahan, bukan berlipat)
	RecruitPerRebirth = 0.02, -- +2% peluang rekrut (relatif) per Rebirth
}

-- Data tersimpan tidak dipercaya: bukan angka / NaN / negatif dibersihkan
function RebirthConfig.Sanitize(n: any): number
	if type(n) ~= "number" or n ~= n or n < 0 then
		return 0
	end
	return math.min(math.floor(n), 100000)
end

-- Syarat Gold untuk Rebirth berikutnya, bila sudah melakukan `n` Rebirth
function RebirthConfig.Cost(n: any): number
	n = RebirthConfig.Sanitize(n)
	return math.min(math.floor(RebirthConfig.BaseCost * RebirthConfig.CostGrowth ^ n + 0.5), RebirthConfig.MaxCost)
end

function RebirthConfig.GoldMult(n: any): number
	return 1 + RebirthConfig.Sanitize(n) * RebirthConfig.GoldPerRebirth
end

function RebirthConfig.RecruitMult(n: any): number
	return 1 + RebirthConfig.Sanitize(n) * RebirthConfig.RecruitPerRebirth
end

return RebirthConfig
