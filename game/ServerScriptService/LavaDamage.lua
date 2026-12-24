-- Lava Terrain (Enum.Material.CrackedLava) memberi damage ke pemain yang menginjaknya.
local Players = game:GetService("Players")

local DAMAGE_PER_SECOND = 3
local TICK = 0.25
local LAVA = Enum.Material.CrackedLava

while true do
	task.wait(TICK)
	for _, plr in Players:GetPlayers() do
		local char = plr.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hum and hum.Health > 0 and hum.FloorMaterial == LAVA then
			hum:TakeDamage(DAMAGE_PER_SECOND * TICK)
		end
	end
end
