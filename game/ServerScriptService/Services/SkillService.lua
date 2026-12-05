local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SkillConfig = require(ReplicatedStorage.Shared.SkillConfig)
local DataService = require(script.Parent.DataService)
local EconomyService = require(script.Parent.EconomyService)
local CombatService = require(script.Parent.CombatService)
local ArmyService = require(script.Parent.ArmyService)

local SkillService = {}

local COOLDOWN = 0.15 -- anti-spam remote
local syncRemote: RemoteEvent
local actionRemote: RemoteEvent
local notifyRemote: RemoteEvent
local lastAction = {}

function SkillService.Sync(player: Player)
	local data = DataService.Get(player)
	if not data then
		return
	end
	local levels = {}
	for id in SkillConfig.Skills do
		levels[id] = SkillConfig.GetLevel(data.Skills, id)
	end
	syncRemote:FireClient(player, levels)
end

-- Seluruh validasi di server: skill ada, belum maksimum, gold cukup.
-- Tidak ada yield di antara SpendGold dan penaikan level, jadi tidak ada race condition.
function SkillService.Upgrade(player: Player, skillId: any): boolean
	local data = DataService.Get(player)
	if not data or type(skillId) ~= "string" then
		return false
	end
	local def = SkillConfig.Skills[skillId]
	if not def then
		return false
	end

	local level = SkillConfig.GetLevel(data.Skills, skillId)
	local cost = SkillConfig.GetCost(skillId, level)
	if not cost then
		notifyRemote:FireClient(player, def.Name .. " sudah level maksimum.", true)
		return false
	end
	if not EconomyService.SpendGold(player, cost) then
		notifyRemote:FireClient(player, ("Gold kurang! Butuh %d Gold."):format(cost), true)
		return false
	end

	data.Skills[skillId] = level + 1

	-- Terapkan efek ke objek yang sudah ada di dunia
	if def.Category == "Combat" then
		CombatService.RefreshCharacter(player)
	elseif def.Category == "Army" then
		ArmyService.Refresh(player)
	end
	-- Recruitment dan Economy dibaca langsung saat dihitung, tidak perlu refresh.

	notifyRemote:FireClient(player, ("%s naik ke Level %d!"):format(def.Name, level + 1), false)
	SkillService.Sync(player)
	return true
end

local function onAction(player: Player, action: any, arg: any)
	if type(action) ~= "string" then
		return
	end
	local now = os.clock()
	if now - (lastAction[player] or 0) < COOLDOWN then
		return
	end
	lastAction[player] = now

	if action == "Sync" then
		SkillService.Sync(player)
	elseif action == "Upgrade" then
		SkillService.Upgrade(player, arg)
	end
end

function SkillService.Init()
	local remotes = ReplicatedStorage.Remotes
	syncRemote = remotes.SkillSync
	actionRemote = remotes.SkillAction
	notifyRemote = remotes.Notify

	actionRemote.OnServerEvent:Connect(onAction)
	Players.PlayerRemoving:Connect(function(player)
		lastAction[player] = nil
	end)
end

return SkillService