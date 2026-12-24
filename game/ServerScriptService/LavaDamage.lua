-- Lava Terrain (Enum.Material.CrackedLava) memberi damage ke pemain yang menginjaknya.
local Players = game:GetService("Players")

local Workspace = game:GetService("Workspace")

local DAMAGE_PER_SECOND = 3
local PET_MONSTER_DAMAGE_PER_TICK = 1.5
local TICK = 0.25
local LAVA = Enum.Material.CrackedLava
local COOLDOWN = 0.5
local lastHit = setmetatable({}, { __mode = "k" })

local function applyPetMonsterLavaDamage()
	local mapFolder = Workspace:FindFirstChild("Map")
	local decorFolder = mapFolder and mapFolder:FindFirstChild("Decor")
	local lavaGlow = decorFolder and decorFolder:FindFirstChild("LavaGlow")
	if not lavaGlow then return end

	local now = os.clock()
	local targets = {}
	for _, folderName in ipairs({ "Pets", "Monsters", "Enemies" }) do
		local folder = Workspace:FindFirstChild(folderName)
		if folder then
			for _, model in ipairs(folder:GetChildren()) do
				if model:IsA("Model") then
					table.insert(targets, model)
				end
			end
		end
	end

	for _, model in ipairs(targets) do
		if (lastHit[model] or 0) + COOLDOWN <= now then
			local pivot = model:GetPivot().Position
			for _, glow in ipairs(lavaGlow:GetChildren()) do
				local gPos = glow:IsA("BasePart") and glow.Position or (glow:IsA("Model") and glow:GetPivot().Position)
				if gPos and (pivot - gPos).Magnitude <= 14 then
					local hum = model:FindFirstChildOfClass("Humanoid")
					if hum and hum.Health > 0 then
						hum:TakeDamage(PET_MONSTER_DAMAGE_PER_TICK)
						lastHit[model] = now
						break
					end
					end
				end
			end
		end
end

while true do
	task.wait(TICK)
	for _, plr in Players:GetPlayers() do
		local char = plr.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hum and hum.Health > 0 and hum.FloorMaterial == LAVA then
			hum:TakeDamage(DAMAGE_PER_SECOND * TICK)
		end
	end
	pcall(applyPetMonsterLavaDamage)
end
