local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

-- Folder Remotes: pakai yang sudah ada, atau buat baru
local remotes = ReplicatedStorage:FindFirstChild("Remotes")
if not remotes then
	remotes = Instance.new("Folder")
	remotes.Name = "Remotes"
	remotes.Parent = ReplicatedStorage
end

for _, name in { "Notify", "Attack", "CombatFx", "RecruitResult", "ArmyAction", "ArmySync", "SkillAction", "SkillSync", "Sprint", "MonsterFx", "PlotPetAction", "PlotPetSync", "PetSellAction", "ShopAction", "ItemAction", "RebirthAction" } do
	if not remotes:FindFirstChild(name) then
		local remote = Instance.new("RemoteEvent")
		remote.Name = name
		remote.Parent = remotes
	end
end

local Services = ServerScriptService.Services
local DataService = require(Services.DataService)
local ItemService = require(Services.ItemService)
local PlotService = require(Services.PlotService)
local WorldService = require(Services.WorldService)
local MonsterService = require(Services.MonsterService)
local CombatService = require(Services.CombatService)
local RecruitService = require(Services.RecruitService)
local ArmyService = require(Services.ArmyService)
local EconomyService = require(Services.EconomyService)
local SkillService = require(Services.SkillService)
local MonsterAnimator = require(Services.MonsterAnimator)
local SprintService = require(Services.SprintService)
local PlotPetService = require(Services.PlotPetService)
local PetSellService = require(Services.PetSellService)
local ShopService = require(Services.ShopService)
local RebirthService = require(Services.RebirthService)
local QuestService = require(Services.QuestService)

DataService.Init()
ItemService.Init() -- sebelum service yang membaca efek item/buff
ShopService.Init() -- sebelum service yang membaca efek pass/boost
PlotService.Init()
--WorldService.Init()
MonsterService.Init()
CombatService.Init()
RecruitService.Init()
ArmyService.Init()
EconomyService.Init()
SkillService.Init()
MonsterAnimator.Init()
SprintService.Init()
PlotPetService.Init()
PetSellService.Init()
RebirthService.Init()
QuestService.Init()
CombatService.Init()
RecruitService.Init()
ArmyService.Init() -- setelah MonsterService (butuh WildMonsters) dan CombatService (hook)
EconomyService.Init()
SkillService.Init()
MonsterAnimator.Init()
SprintService.Init()
PlotPetService.Init() -- setelah PlotService, EconomyService, dan MonsterFactory
PetSellService.Init()
RebirthService.Init()

Players.CharacterAutoLoads = false

local function hookRespawn(player: Player)
	player.CharacterAdded:Connect(function(char)
		local hum = char:WaitForChild("Humanoid", 5) :: Humanoid?
		if not hum then
			return
		end
		hum.Died:Connect(function()
			task.wait(Players.RespawnTime)
			if player.Parent and PlotService.GetPlot(player) then
				player:LoadCharacter()
			end
		end)
	end)
end

local function onPlayerAdded(player: Player)
	if #Players:GetPlayers() > GameConfig.MaxPlayers then
		player:Kick("Server penuh (maks " .. GameConfig.MaxPlayers .. " pemain).")
		return
	end

	if not DataService.Load(player) then
		player:Kick("Gagal memuat data. Silakan coba lagi.")
		return
	end
	if not player.Parent then
		return
	end

	if not PlotService.AssignPlot(player) then
		player:Kick("Tidak ada plot tersedia.")
		return
	end

	MonsterService.Sync(player)
	PlotPetService.Load(player) -- munculkan pet yang tersimpan di plot
	hookRespawn(player)
	player:LoadCharacter()
end

local function onPlayerRemoving(player: Player)
	PlotService.ReleasePlot(player)
	DataService.Unload(player)
end

Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(onPlayerRemoving)

for _, player in Players:GetPlayers() do
	task.spawn(onPlayerAdded, player)
end