---------------------------------------------------------------------
-- ShopService
-- Shop Robux: pass permanen (per pemain) dan boost berwaktu (per server).
--  * Pass     : dicek lewat UserOwnsGamePassAsync saat masuk, diberikan saat pembelian selesai.
--  * Produk   : ProcessReceipt -> boost server (Luck x2/x5/x10, Omnipresence). Beli lagi = durasi bertambah.
--  * Studio   : item ber-Id 0 langsung aktif saat tombol beli ditekan (uji coba). Di game rilis tidak.
-- Efek dibaca service lain lewat API di bagian bawah (Has, GetGoldMult, dst).
-- Attribute: Player "Pass_<Key>" = true | workspace "Boost_<Key>" = waktu habis (GetServerTimeNow) | workspace "ServerLuck".
---------------------------------------------------------------------
local Players = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ShopConfig = require(ReplicatedStorage.Shared.ShopConfig)
local UIStyle = require(ReplicatedStorage.Shared.UIStyle)
local DataService = require(script.Parent.DataService)
local ItemService = require(script.Parent.ItemService)

local ShopService = {}

local MAX_RECEIPTS = 100
local UNLIMITED_STORAGE = 1000000
local BASE_MAX_INVENTORY = 200 -- harus sama dengan MonsterConfig.MaxInventory

local owned = {}      -- [Player] = { [passKey] = true }
local vipHooked = {}  -- [Player] = true
local lastAction = {} -- [Player] = os.clock()
local passByKey, passById = {}, {}
local productByKey, productById = {}, {}
local boostEnds = { Luck2 = 0, Luck5 = 0, Luck10 = 0, Omni = 0 } -- waktu habis (GetServerTimeNow)
local weather = { Key = "", Ends = 0 } -- cuaca aktif di server ini

local actionRemote: RemoteEvent
local notifyRemote: RemoteEvent

local function notify(player: Player, message: string, isError: boolean?)
	notifyRemote:FireClient(player, message, isError == true)
end

---------------------------------------------------------------------
-- VIP title di atas kepala
---------------------------------------------------------------------
local function addVipTag(char: Model)
	local head = char:WaitForChild("Head", 5)
	if not head or head:FindFirstChild("VipTag") then
		return
	end
	local gui = Instance.new("BillboardGui")
	gui.Name = "VipTag"
	gui.Adornee = head
	gui.Size = UDim2.fromOffset(110, 26)
	gui.StudsOffsetWorldSpace = Vector3.new(0, 3.4, 0)
	gui.MaxDistance = 90
	gui.AlwaysOnTop = false
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = UDim2.fromScale(1, 1)
	l.Font = UIStyle.Font
	l.Text = "VIP"
	l.TextSize = 22
	l.TextColor3 = UIStyle.Colors.Yellow
	UIStyle.textStroke(l, 2.5)
	l.Parent = gui
	gui.Parent = head
end

local function applyVip(player: Player)
	if vipHooked[player] then
		return
	end
	vipHooked[player] = true
	player.CharacterAdded:Connect(addVipTag)
	if player.Character then
		task.spawn(addVipTag, player.Character)
	end
end

---------------------------------------------------------------------
-- Pass
---------------------------------------------------------------------
local function grantPass(player: Player, key: string)
	local set = owned[player]
	if not set or set[key] then
		return
	end
	set[key] = true
	player:SetAttribute("Pass_" .. key, true)
	if key == "UnlimitedStorage" then
		player:SetAttribute("MaxInventory", UNLIMITED_STORAGE)
	end
	if key == "VIP" then
		applyVip(player)
	elseif key == "ArmySlots3" then
		task.defer(function()
			local ok, ArmyService = pcall(require, script.Parent.ArmyService)
			if ok then
				ArmyService.Refresh(player) -- kapasitas baru langsung tampil
			end
		end)
	end
end

local function loadOwnership(player: Player)
	owned[player] = {}
	for _, def in ShopConfig.Passes do
		if def.Enabled ~= false and def.Id > 0 then
			for attempt = 1, 2 do
				local ok, has = pcall(MarketplaceService.UserOwnsGamePassAsync, MarketplaceService, player.UserId, def.Id)
				if ok then
					if has then
						grantPass(player, def.Key)
					end
					break
				end
				task.wait(attempt)
			end
		end
	end
end

---------------------------------------------------------------------
-- Boost server
---------------------------------------------------------------------
local function activeLuck(): number
	local now = workspace:GetServerTimeNow()
	for _, mult in { 10, 5, 2 } do
		if boostEnds["Luck" .. mult] > now then
			return mult
		end
	end
	return 1
end

local function activeWeather(): string?
	if weather.Key ~= "" and weather.Ends > workspace:GetServerTimeNow() then
		return weather.Key
	end
	return nil
end

local function weatherMult(buff: string): number
	local key = activeWeather()
	local w = key and ShopConfig.Weathers[key]
	return (w and w.Buff == buff) and w.Mult or 1
end

local function publishBoosts()
	local wk = activeWeather() or ""
	if workspace:GetAttribute("Weather") ~= wk then
		workspace:SetAttribute("Weather", wk)
	end
	if workspace:GetAttribute("Weather_Ends") ~= weather.Ends then
		workspace:SetAttribute("Weather_Ends", weather.Ends)
	end
	for key, ends in boostEnds do
		local attr = "Boost_" .. key
		if workspace:GetAttribute(attr) ~= ends then
			workspace:SetAttribute(attr, ends)
		end
	end
	local luck = activeLuck()
	if workspace:GetAttribute("ServerLuck") ~= luck then
		workspace:SetAttribute("ServerLuck", luck)
	end
end

local function activateBoost(def, buyer: Player): boolean
	if def.Enabled == false then
		return false
	end
	-- Produk item: beri item konsumable ke pembeli (mis. Universe Seed)
	if def.Kind == "Item" then
		if ItemService.GiveItem(buyer, def.Item, def.Count or 1) then
			notifyRemote:FireClient(buyer, def.Name .. " diterima! Cek panel item.", false)
			return true
		end
		return false
	end
	if def.Kind ~= "Luck" and def.Kind ~= "Omni" and def.Kind ~= "Weather" then
		return false
	end
	local now = workspace:GetServerTimeNow()
	if def.Kind == "Weather" then
		local w = ShopConfig.Weathers[def.Weather]
		if not w then
			return false
		end
		if activeWeather() == def.Weather then
			weather.Ends += def.Duration -- cuaca sama: durasi bertambah
		else
			weather.Key = def.Weather
			weather.Ends = now + def.Duration -- cuaca beda: diganti
		end
		publishBoosts()
		notifyRemote:FireAllClients(("%s memulai cuaca %s untuk server ini!"):format(buyer.DisplayName, w.Name), false)
		return true
	end
	boostEnds[def.Key] = math.max(boostEnds[def.Key], now) + def.Duration -- stack: durasi bertambah
	publishBoosts()
	notifyRemote:FireAllClients(("%s mengaktifkan %s untuk server ini!"):format(buyer.DisplayName, def.Name), false)
	return true
end

------------------------------------------------------------- Server Luck x2 gratis (hadiah quest)
function ShopService.GrantLuckBoost(player: Player, seconds: number): boolean
	return activateBoost({ Key = "Luck2", Kind = "Luck", Mult = 2, Duration = seconds, Name = "Server Luck x2" }, player)
end

----------
-- Aksi dari client (beli)
---------------------------------------------------------------------
local function onAction(player: Player, action: any, key: any)
	if type(action) ~= "string" or type(key) ~= "string" or #key > 32 then
		return
	end
	local now = os.clock()
	if now - (lastAction[player] or 0) < 0.5 then
		return
	end
	lastAction[player] = now

	if action == "BuyPass" then
		local def = passByKey[key]
		if not def or def.Enabled == false then
			return
		end
		if ShopService.Has(player, key) then
			notify(player, "Kamu sudah memiliki " .. def.Name .. ".", true)
		elseif def.Id > 0 then
			MarketplaceService:PromptGamePassPurchase(player, def.Id)
		elseif RunService:IsStudio() then
			grantPass(player, key)
			notify(player, "[Studio uji coba] " .. def.Name .. " aktif.", false)
		else
			notify(player, "Item ini belum tersedia.", true)
		end
	elseif action == "BuyProduct" then
		local def = productByKey[key]
		if not def or def.Enabled == false then
			return
		end
		if def.Id > 0 then
			MarketplaceService:PromptProductPurchase(player, def.Id)
		elseif RunService:IsStudio() then
			activateBoost(def, player)
		else
			notify(player, "Item ini belum tersedia.", true)
		end
	end
end

local function processReceipt(info)
	local player = Players:GetPlayerByUserId(info.PlayerId)
	if not player then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local def = productById[info.ProductId]
	local data = DataService.Get(player)
	if not def or not data then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	data.Receipts = data.Receipts or {}
	local rid = tostring(info.PurchaseId)
	if data.Receipts[rid] then
		-- sudah diberikan; konfirmasi ke Roblox hanya kalau sudah tersimpan
		if not DataService.Save(player) then
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	if not activateBoost(def, player) then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	data.Receipts[rid] = os.time()
	local count = 0
	for _ in data.Receipts do
		count += 1
	end
	if count > MAX_RECEIPTS then -- buang yang paling lama
		local oldestKey, oldestTime = nil, math.huge
		for k, t in data.Receipts do
			if t < oldestTime then
				oldestKey, oldestTime = k, t
			end
		end
		data.Receipts[oldestKey] = nil
	end
	if not DataService.Save(player) then
		-- Roblox akan memanggil ulang; Receipts mencegah item diberikan dua kali
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

---------------------------------------------------------------------
-- API untuk service lain
---------------------------------------------------------------------
function ShopService.Has(player: Player, key: string): boolean
	local set = owned[player]
	return set ~= nil and set[key] == true
end

local function vipMult(player: Player): number
	return ShopService.Has(player, "VIP") and (1 + ShopConfig.VipBonus) or 1
end

function ShopService.GetGoldMult(player: Player): number
	return (ShopService.Has(player, "GoldX3") and 3 or 1) * vipMult(player) * weatherMult("Gold")
		* ItemService.GetGoldMult(player) -- Pot o' Gold
end

function ShopService.GetDiamondMult(player: Player): number
	return (ShopService.Has(player, "DiamondX2") and 2 or 1) * vipMult(player) * weatherMult("Diamond")
		* ItemService.GetDiamondMult(player) -- Crystalline String
end

-- Pengali peluang rekrut dari pass (belum termasuk Server Luck)
function ShopService.GetRecruitMult(player: Player, rarity: string): number
	local m = weatherMult("Recruit")
	if ShopService.Has(player, "RecruitX2") then
		m *= 2
	end
	if ShopConfig.SecretPlus[rarity] and ShopService.Has(player, "SecretRecruitX2") then
		m *= 2
	end
	return m
end

function ShopService.GetMutationMult(player: Player): number
	return ShopService.Has(player, "MutationX2") and 2 or 1
end

function ShopService.GetServerLuck(): number
	return activeLuck()
end

-- Pengali bobot spawn per rarity (Omnipresence: Secret x2)
function ShopService.GetSpawnWeightMult(rarity: string): number
	if rarity == "Secret" and boostEnds.Omni > workspace:GetServerTimeNow() then
		return 2
	end
	return 1
end

function ShopService.GetArmyBonus(player: Player): number
	return ShopService.Has(player, "ArmySlots3") and 3 or 0
end

function ShopService.GetMaxInventory(player: Player): number
	return ShopService.Has(player, "UnlimitedStorage") and UNLIMITED_STORAGE or BASE_MAX_INVENTORY
end

function ShopService.HasUnlimitedSprint(player: Player): boolean
	return ShopService.Has(player, "UnlimitedSprint")
end

---------------------------------------------------------------------
-- Siklus
---------------------------------------------------------------------
local function track(player: Player)
	player:SetAttribute("MaxInventory", BASE_MAX_INVENTORY)
	task.spawn(loadOwnership, player)
end

function ShopService.Init()
	local remotes = ReplicatedStorage.Remotes
	actionRemote = remotes.ShopAction
	notifyRemote = remotes.Notify

	for _, def in ShopConfig.Passes do
		passByKey[def.Key] = def
		if def.Id > 0 then
			passById[def.Id] = def
		end
	end
	for _, def in ShopConfig.Products do
		productByKey[def.Key] = def
		if def.Id > 0 then
			productById[def.Id] = def
		end
	end

	actionRemote.OnServerEvent:Connect(onAction)
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, wasPurchased)
		local def = passById[passId]
		if def and wasPurchased then
			grantPass(player, def.Key)
			notify(player, def.Name .. " aktif! Terima kasih.", false)
		end
	end)
	MarketplaceService.ProcessReceipt = processReceipt

	Players.PlayerAdded:Connect(track)
	for _, player in Players:GetPlayers() do
		track(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		owned[player] = nil
		vipHooked[player] = nil
		lastAction[player] = nil
	end)

	publishBoosts()
	task.spawn(function()
		local lucky = ShopConfig.LuckyDay
		local nextLucky = workspace:GetServerTimeNow() + lucky.Interval
		while true do
			task.wait(1)
			local now = workspace:GetServerTimeNow()
			-- DebugLuckyDay hanya untuk tes di Studio
			local forced = game:GetService("RunService"):IsStudio() and workspace:GetAttribute("DebugLuckyDay") == true
			-- tidak menimpa cuaca yang sedang aktif (mis. hasil pembelian pemain)
			if forced or (lucky.Enabled and now >= nextLucky and not activeWeather()) then
				workspace:SetAttribute("DebugLuckyDay", nil)
				weather.Key = "LuckyDay"
				weather.Ends = now + lucky.Duration
				nextLucky = weather.Ends + lucky.Interval
				notifyRemote:FireAllClients("🍀 Lucky Day dimulai! Peluang rekrut monster +30%!", false)
			end
			publishBoosts() -- Server Luck kembali ke 1 saat boost habis
		end
	end)
end

return ShopService
