-- Memberi setiap pemain sebuah pedang dan langsung memegangnya saat spawn (aman R6 & R15).
local Players = game:GetService("Players")
local ServerStorage = game:GetService("ServerStorage")

local swordTemplate = ServerStorage:WaitForChild("Sword")

local function waitForHand(char: Model, timeout: number)
	local deadline = os.clock() + timeout
	while os.clock() < deadline and char.Parent do
		if char:FindFirstChild("RightHand") or char:FindFirstChild("Right Arm") then
			return true
		end
		task.wait(0.1)
	end
	return char:FindFirstChild("HumanoidRootPart") ~= nil
end

local function giveSword(player: Player, char: Model)
	local hum = char:WaitForChild("Humanoid", 10) :: Humanoid?
	if not hum then
		return
	end

	waitForHand(char, 5)

	local backpack = player:FindFirstChildOfClass("Backpack") or player:WaitForChild("Backpack", 10)
	if not backpack or hum.Health <= 0 then
		return
	end

	if char:FindFirstChild("Sword") or backpack:FindFirstChild("Sword") then
		return
	end

	local sword = swordTemplate:Clone()
	sword.Parent = backpack
	hum:EquipTool(sword)

	-- Pastikan tetap terpasang setelah karakter selesai loading di HP
	task.delay(0.25, function()
		if char.Parent and hum.Health > 0 and sword.Parent == backpack then
			hum:EquipTool(sword)
		end
	end)
end

local function track(player: Player)
	player.CharacterAdded:Connect(function(char)
		giveSword(player, char)
	end)
	if player.Character then
		task.spawn(giveSword, player, player.Character)
	end
end

Players.PlayerAdded:Connect(track)
for _, p in ipairs(Players:GetPlayers()) do
	track(p)
end