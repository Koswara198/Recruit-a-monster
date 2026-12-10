local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local DataService = {}

local store = DataStoreService:GetDataStore(GameConfig.DataStoreName)
local sessions = {} -- [Player] = { Data = table, CanSave = boolean }

local function deepCopy(orig)
	if type(orig) ~= "table" then
		return orig
	end
	local copy = {}
	for k, v in orig do
		copy[k] = deepCopy(v)
	end
	return copy
end

-- Isi field yang belum ada (berguna saat nanti kita menambah field baru)
local function reconcile(data, template)
	for k, v in template do
		if data[k] == nil then
			data[k] = deepCopy(v)
		elseif type(v) == "table" and type(data[k]) == "table" then
			reconcile(data[k], v)
		end
	end
end

local function keyFor(player)
	return "Player_" .. player.UserId
end

-- Return true jika sukses. Jika false, pemain sebaiknya di-kick agar data tidak tertimpa.
function DataService.Load(player: Player): boolean
	local data, success = nil, false

	for attempt = 1, 3 do
		local ok, result = pcall(function()
			return store:GetAsync(keyFor(player))
		end)
		if ok then
			data, success = result, true
			break
		end
		warn(("[DataService] Load gagal (%d/3): %s"):format(attempt, tostring(result)))
		task.wait(attempt)
	end

	local canSave = success
	if not success then
		if RunService:IsStudio() then
			-- Di Studio (API belum aktif) tetap lanjut, tapi jangan simpan
			warn("[DataService] Studio mode: data tidak akan disimpan.")
		else
			return false
		end
	end

	data = data or {}
	reconcile(data, GameConfig.Defaults)
	sessions[player] = { Data = data, CanSave = canSave }
	DataService.Sync(player)
	return true
end

function DataService.Get(player: Player)
	local s = sessions[player]
	return s and s.Data or nil
end

-- Salin nilai penting ke Attribute agar client bisa membaca (read-only dari sisi client)
function DataService.Sync(player: Player)
	local data = DataService.Get(player)
	if not data then
		return
	end
	player:SetAttribute("Gold", math.floor(data.Gold))
	player:SetAttribute("Diamonds", math.floor(data.Diamonds or 0))
	player:SetAttribute("PlotLevel", data.PlotLevel)
end

function DataService.Save(player: Player): boolean
	local s = sessions[player]
	if not s or not s.CanSave then
		return false
	end
	local snapshot = deepCopy(s.Data)
	local ok, err = pcall(function()
		store:UpdateAsync(keyFor(player), function()
			return snapshot
		end)
	end)
	if not ok then
		warn("[DataService] Save gagal: " .. tostring(err))
	end
	return ok
end

function DataService.Unload(player: Player)
	DataService.Save(player)
	sessions[player] = nil
end

function DataService.Init()
	-- Autosave berkala
	task.spawn(function()
		while true do
			task.wait(GameConfig.AutosaveInterval)
			for _, player in Players:GetPlayers() do
				task.spawn(DataService.Save, player)
			end
		end
	end)

	-- Simpan semua saat server shutdown
	game:BindToClose(function()
		local pending = 0
		for _, player in Players:GetPlayers() do
			pending += 1
			task.spawn(function()
				DataService.Save(player)
				pending -= 1
			end)
		end
		while pending > 0 do
			task.wait()
		end
	end)
end

return DataService