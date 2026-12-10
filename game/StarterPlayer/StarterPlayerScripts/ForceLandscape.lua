---------------------------------------------------------------------
-- ForceLandscape
-- Di HP: kunci layar ke landscape sejak game dibuka supaya layout HUD
-- tidak berantakan di portrait. Di PC/console diabaikan.
-- LandscapeSensor = landscape kiri/kanan mengikuti putaran HP (tetap landscape).
---------------------------------------------------------------------
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")

if not UserInputService.TouchEnabled then
	return -- bukan perangkat sentuh (PC/console)
end

-- SetCore bisa gagal kalau dipanggil terlalu awal; coba beberapa kali
for _ = 1, 20 do
	local ok = pcall(function()
		StarterGui:SetCore("ScreenOrientation", Enum.ScreenOrientation.LandscapeSensor)
	end)
	if ok then
		break
	end
	task.wait(0.5)
end
