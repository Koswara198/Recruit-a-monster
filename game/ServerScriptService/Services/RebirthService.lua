---------------------------------------------------------------------
-- RebirthService
-- Server adalah satu-satunya yang memutuskan: client hanya meminta ("Do"), server memeriksa
-- Gold dan menjalankan reset. Bonus permanen dibaca service lain lewat GetGoldMult / GetRecruitMult.
---------------------------------------------------------------------
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local RebirthConfig = require(ReplicatedStorage.Shared.RebirthConfig)
local DataService = require(script.Parent.DataService)

local RebirthService = {}

local COOLDOWN = 1.5 -- detik, anti-spam remote
local lastRequest = {} -- [Player] = os.clock()
local notifyRemote: RemoteEvent
local busy = {} -- [Player] = true selama Rebirth diproses

function RebirthService.GetCount(player: Player): number
	local data = DataService.Get(player)
	return data and RebirthConfig.Sanitize(data.Rebirths) or 0
end

function RebirthService.GetGoldMult(player: Player): number
	return RebirthConfig.GoldMult(RebirthService.GetCount(player))
end

function RebirthService.GetRecruitMult(player: Player): number
	return RebirthConfig.RecruitMult(RebirthService.GetCount(player))
end

-- Return true jika berhasil; jika gagal, return false + alasan
function RebirthService.TryRebirth(player: Player): (boolean, string?)
	local data = DataService.Get(player)
	if not data then
		return false, "Data belum siap."
	end
	if busy[player] then
		return false, nil
	end
	busy[player] = true

	local n = RebirthConfig.Sanitize(data.Rebirths)
	local cost = RebirthConfig.Cost(n)
	if type(data.Gold) ~= "number" or data.Gold < cost then
		busy[player] = nil
		return false, "Gold belum cukup untuk Rebirth."
	end

	data.Rebirths = n + 1
	data.Gold = GameConfig.Defaults.Gold
	DataService.Sync(player)
	task.spawn(DataService.Save, player) -- Rebirth jangan sampai hilang kalau server crash
	busy[player] = nil
	return true, nil
end

function RebirthService.Init()
	local remotes = ReplicatedStorage.Remotes
	notifyRemote = remotes.Notify

	remotes.RebirthAction.OnServerEvent:Connect(function(player, action)
		if action ~= "Do" then
			return
		end
		local now = os.clock()
		if now - (lastRequest[player] or 0) < COOLDOWN then
			return
		end
		lastRequest[player] = now

		local ok, reason = RebirthService.TryRebirth(player)
		if not ok then
			if reason then
				notifyRemote:FireClient(player, reason, false)
			end
			return
		end
		local count = RebirthService.GetCount(player)
		notifyRemote:FireClient(player, ("Rebirth ke-%d berhasil! Gold ×%g, peluang rekrut +%g%%."):format(
			count, RebirthConfig.GoldMult(count), math.floor((RebirthConfig.RecruitMult(count) - 1) * 1000 + 0.5) / 10), false)
		if count % 5 == 0 then
			notifyRemote:FireAllClients(("%s mencapai Rebirth ke-%d!"):format(player.DisplayName, count), false)
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		lastRequest[player] = nil
		busy[player] = nil
	end)
end

return RebirthService
