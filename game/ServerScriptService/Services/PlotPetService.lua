---------------------------------------------------------------------
-- PlotPetService
-- Monster koleksi bisa ditaruh di plot (data.PlotPets = daftar Uid).
--  * Model monster muncul di plot pemilik dan BERKELILING di dalam plot
--    (Humanoid:MoveTo, animasi jalan MonsterAnimator ikut otomatis)
--  * Pet TIDAK BISA keluar batas plot: target jalan selalu di dalam plot, pagar tak terlihat
--    di tepi plot hanya menahan pet (pemain tetap bebas lewat), dan penjaga posisi
--    memindahkan pet kembali jika entah bagaimana keluar batas / jatuh
--  * Hanya pet di plot yang menghasilkan Gold & Diamond (lihat EconomyService)
--  * Jumlah slot = slot per level plot + slot tambahan yang dibeli dengan Diamond
--  * Satu monster hanya bisa di plot ATAU di pasukan (tidak keduanya)
---------------------------------------------------------------------
local Players = game:GetService("Players")
local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local MonsterConfig = require(ReplicatedStorage.Shared.MonsterConfig)
local SizeConfig = require(ReplicatedStorage.Shared.SizeConfig)
local MutationConfig = require(ReplicatedStorage.Shared.MutationConfig)
local UIStyle = require(ReplicatedStorage.Shared.UIStyle)
local DataService = require(script.Parent.DataService)
local PlotService = require(script.Parent.PlotService)
local MonsterFactory = require(script.Parent.MonsterFactory)
local EconomyService = require(script.Parent.EconomyService)

local CFG = GameConfig.PlotPets
local ECO = GameConfig.Economy

local PlotPetService = {}

local syncRemote: RemoteEvent
local actionRemote: RemoteEvent
local notifyRemote: RemoteEvent

local petModels = {} -- [Player] = { [uid] = Model }
local lastAction = {} -- [Player] = os.clock()
local aiState = setmetatable({}, { __mode = "k" }) -- [Model] = state gerak

local HOTBAR_SIZE = CFG.HotbarSize or 9
local spawnAt = {} -- [Player] = { [uid] = Vector2(x, z lokal plot) }: titik klik saat menaruh dari hotbar

---------------------------------------------------------------------
-- Collision group
--  PlotPets     : tidak bertabrakan dengan pemain, pasukan, monster liar, atau sesama pet
--  PlotPetWalls : pagar tak terlihat, HANYA bertabrakan dengan PlotPets
---------------------------------------------------------------------
local PET_GROUP, WALL_GROUP = "PlotPets", "PlotPetWalls"
for _, g in { PET_GROUP, WALL_GROUP, "Players", "Army", "Monsters" } do
	pcall(function()
		PhysicsService:RegisterCollisionGroup(g)
	end)
end
pcall(function()
	PhysicsService:CollisionGroupSetCollidable(PET_GROUP, PET_GROUP, false)
	PhysicsService:CollisionGroupSetCollidable(PET_GROUP, "Players", false)
	PhysicsService:CollisionGroupSetCollidable(PET_GROUP, "Army", false)
	PhysicsService:CollisionGroupSetCollidable(PET_GROUP, "Monsters", false)

	PhysicsService:CollisionGroupSetCollidable(WALL_GROUP, "Default", false)
	PhysicsService:CollisionGroupSetCollidable(WALL_GROUP, WALL_GROUP, false)
	PhysicsService:CollisionGroupSetCollidable(WALL_GROUP, "Players", false)
	PhysicsService:CollisionGroupSetCollidable(WALL_GROUP, "Army", false)
	PhysicsService:CollisionGroupSetCollidable(WALL_GROUP, "Monsters", false)
	PhysicsService:CollisionGroupSetCollidable(WALL_GROUP, PET_GROUP, true)
end)

---------------------------------------------------------------------
-- Helper
---------------------------------------------------------------------
local function notify(player: Player, message: string, isError: boolean?)
	notifyRemote:FireClient(player, message, isError == true)
end

local function findOwned(data, uid: string)
	for _, m in data.Monsters do
		if m.Uid == uid then
			return m
		end
	end
	return nil
end

local function toSet(list): { [string]: boolean }
	local set = {}
	for _, uid in list do
		set[uid] = true
	end
	return set
end

function PlotPetService.GetCapacity(player: Player): number
	local data = DataService.Get(player)
	if not data then
		return 0
	end
	local perLevel = CFG.SlotsPerLevel
	local base = perLevel[math.clamp(data.PlotLevel, 1, #perLevel)]
	return base + math.clamp(data.ExtraPetSlots or 0, 0, CFG.MaxExtraSlots)
end

-- Buang Uid yang sudah tidak dimiliki / duplikat / sedang di pasukan / melebihi kapasitas
local function cleanPets(player: Player, data): boolean
	data.PlotPets = data.PlotPets or {}
	local owned = {}
	for _, m in data.Monsters do
		owned[m.Uid] = true
	end
	local inArmy = toSet(data.Army)
	local cap = PlotPetService.GetCapacity(player)

	local seen, clean = {}, {}
	for _, uid in data.PlotPets do
		if owned[uid] and not inArmy[uid] and not seen[uid] and #clean < cap then
			seen[uid] = true
			table.insert(clean, uid)
		end
	end
	local changed = #clean ~= #data.PlotPets
	if changed then
		data.PlotPets = clean
	end
	return changed
end

---------------------------------------------------------------------
-- Hotbar: tempat menyiapkan monster sebelum ditaruh di plot
-- data.Hotbar = array HOTBAR_SIZE string Uid; slot kosong = "". Hanya berisi monster yang
-- dimiliki dan BELUM di plot (monster yang ditaruh ke plot otomatis keluar dari hotbar).
---------------------------------------------------------------------
local function cleanHotbar(data)
	local owned = {}
	for _, m in data.Monsters do
		owned[m.Uid] = true
	end
	local placed = toSet(data.PlotPets or {})
	local old = type(data.Hotbar) == "table" and data.Hotbar or {}
	local clean, seen = table.create(HOTBAR_SIZE, ""), {}
	for i = 1, HOTBAR_SIZE do
		local uid = old[i]
		if type(uid) == "string" and uid ~= "" and owned[uid] and not placed[uid] and not seen[uid] then
			seen[uid] = true
			clean[i] = uid
		end
	end
	data.Hotbar = clean
end

local function validSlot(slot: any): boolean
	return type(slot) == "number" and slot % 1 == 0 and slot >= 1 and slot <= HOTBAR_SIZE
end

-- uid = "" (atau nil) mengosongkan slot. Monster yang sudah ada di slot lain dipindahkan (bertukar).
function PlotPetService.SetHotbarSlot(player: Player, slot: any, uid: any): boolean
	local data = DataService.Get(player)
	if not data or not validSlot(slot) then
		return false
	end
	cleanPets(player, data)
	cleanHotbar(data)
	if uid == nil or uid == "" then
		data.Hotbar[slot] = ""
	else
		if type(uid) ~= "string" or #uid > 64 or not findOwned(data, uid) then
			return false
		end
		if table.find(data.PlotPets, uid) then
			notify(player, "Monster yang ada di plot tidak bisa masuk hotbar. Ambil dulu dari plot.", true)
			return false
		end
		local from = table.find(data.Hotbar, uid)
		if from then
			data.Hotbar[from] = data.Hotbar[slot]
		end
		data.Hotbar[slot] = uid
	end
	PlotPetService.Sync(player)
	return true
end

-- Masukkan ke slot kosong pertama (tidak berbuat apa-apa jika sudah ada di hotbar)
function PlotPetService.AddToHotbar(player: Player, uid: any): boolean
	local data = DataService.Get(player)
	if not data or type(uid) ~= "string" then
		return false
	end
	cleanPets(player, data)
	cleanHotbar(data)
	if table.find(data.Hotbar, uid) then
		return true
	end
	local empty = table.find(data.Hotbar, "")
	if not empty then
		notify(player, "Hotbar penuh! Kosongkan satu slot dulu.", true)
		return false
	end
	return PlotPetService.SetHotbarSlot(player, empty, uid)
end

function PlotPetService.SwapHotbar(player: Player, a: any, b: any): boolean
	local data = DataService.Get(player)
	if not data or not validSlot(a) or not validSlot(b) then
		return false
	end
	cleanPets(player, data)
	cleanHotbar(data)
	data.Hotbar[a], data.Hotbar[b] = data.Hotbar[b], data.Hotbar[a]
	PlotPetService.Sync(player)
	return true
end

---------------------------------------------------------------------
-- Geometri plot
---------------------------------------------------------------------
-- Semua koordinat "lokal" relatif terhadap slot.CFrame (pusat plot, sumbu -Z = sisi spawn)
local function getBounds(slot, level: number)
	local size = GameConfig.GetPlotSize(level)
	local base = slot.Model.Structure:FindFirstChild("Base")
	local groundY = slot.CFrame.Position.Y + 0.5
	if base then
		-- Lantai plot berbentuk silinder: tingginya di sumbu X (diputar agar datar)
		local thickness = base.Size.Y
		if base:IsA("Part") and base.Shape == Enum.PartType.Cylinder then
			thickness = base.Size.X
		end
		groundY = base.Position.Y + thickness / 2
	end
	return { Slot = slot, Size = size, Half = size / 2, Radius = size / 2, GroundY = groundY }
end

local function toWorld(B, x: number, z: number): Vector3
	local w = B.Slot.CFrame:PointToWorldSpace(Vector3.new(x, 0, z))
	return Vector3.new(w.X, B.GroundY, w.Z)
end

-- Pagar tak terlihat berbentuk CINCIN mengikuti tepi lingkaran plot
local FENCE_SEGMENTS = 24
local function ensureFence(B)
	local slot = B.Slot
	local folder = slot.Model:FindFirstChild("PetFence")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "PetFence"
		folder.Parent = slot.Model
	end
	-- Buang sisa pagar lama (persegi) bila ada
	for _, child in folder:GetChildren() do
		if not child.Name:match("^Seg%d+$") then
			child:Destroy()
		end
	end
	local h = CFG.FenceHeight
	local r = B.Radius + 1
	local segLen = (2 * math.pi * r) / FENCE_SEGMENTS + 2 -- sedikit overlap agar rapat
	for i = 1, FENCE_SEGMENTS do
		local wall = folder:FindFirstChild("Seg" .. i) :: Part?
		if not wall then
			wall = Instance.new("Part")
			wall.Name = "Seg" .. i
			wall.Anchored = true
			wall.CanCollide = true
			wall.CanQuery = false -- tidak terdeteksi raycast / kamera / klik
			wall.CanTouch = false
			wall.Transparency = 1
			wall.CollisionGroup = WALL_GROUP
			wall.Parent = folder
		end
		wall.Size = Vector3.new(segLen, h, 2)
		local a = (i - 1) / FENCE_SEGMENTS * math.pi * 2
		local localPos = Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
		local tangent = Vector3.new(-math.sin(a), 0, math.cos(a)) -- tangensial terhadap lingkaran
		local w = slot.CFrame:PointToWorldSpace(localPos)
		local rot = CFrame.fromMatrix(Vector3.zero, slot.CFrame:VectorToWorldSpace(tangent), Vector3.yAxis)
		wall.CFrame = CFrame.new(w.X, B.GroundY + h / 2, w.Z) * rot
	end
end

---------------------------------------------------------------------
-- Model pet di plot
---------------------------------------------------------------------
local function addTag(model: Model, monsterId: string, sizeName: string?, mutationName: string?)
	local cfg = MonsterConfig.Monsters[monsterId]
	local rarity = MonsterConfig.Rarities[cfg.Rarity]
	local gps = (MonsterConfig.GetStats(monsterId).GoldPerSecond or 0) * SizeConfig.GoldMult(sizeName) * MutationConfig.GoldMult(mutationName)
	local dpm = ECO.DiamondPerMinute[cfg.Rarity] or 0

	local adornee = model.PrimaryPart :: BasePart
	local gui = Instance.new("BillboardGui")
	gui.Name = "PetTag"
	gui.Adornee = adornee
	local extraLines = (MutationConfig.Get(mutationName) and 1 or 0) + (SizeConfig.Get(sizeName) and 1 or 0)
	gui.Size = UDim2.fromOffset(340, 66 + 18 * extraLines)
	gui.SizeOffset = Vector2.new(0, (9 * extraLines) / (66 + 18 * extraLines)) -- bagian bawah tag tetap di tempat
	gui.StudsOffsetWorldSpace = Vector3.new(0, model:GetExtentsSize().Y / 2 + 1.4, 0)
	gui.MaxDistance = 80
	gui.Parent = adornee

	local function label(y: number, h: number, text: string, color: Color3, size: number)
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.Position = UDim2.fromOffset(0, y)
		l.Size = UDim2.new(1, 0, 0, h)
		l.Font = UIStyle.Font
		l.TextSize = size
		l.Text = text
		l.TextColor3 = color
		UIStyle.textStroke(l, 2.5)
		l.Parent = gui
	end
	local mutData, sizeData = MutationConfig.Get(mutationName), SizeConfig.Get(sizeName)
	-- Urutan baris: nama monster, mutasi, ukuran, lalu Gold & Diamond
	local y = 0
	label(y, 24, cfg.Name, rarity.Color, 20)
	y += 24
	if mutData then
		label(y, 18, mutData.Text, mutData.Color, 15)
		y += 18
	end
	if sizeData then
		label(y, 18, sizeData.Label:upper(), sizeData.Color, 15)
		y += 18
	end
	label(y, 20, ("+%s Gold/dtk"):format(tostring(math.floor(gps * 10 + 0.5) / 10)), UIStyle.Colors.Yellow, 15)
	dpm = MutationConfig.Diamond(mutationName, dpm)
	if dpm > 0 then
		label(y + 20, 20, ("+%s Diamond/mnt"):format(tostring(dpm)), UIStyle.Colors.Cyan, 15)
	end
end

local function buildModel(player: Player, owned): Model?
	local cfg = MonsterConfig.Monsters[owned.Id]
	if not cfg then
		return nil
	end
	local stats = MonsterConfig.GetStats(owned.Id)
	local model = MonsterFactory.Build(owned.Id, "Normal", stats, owned.Size, owned.Mutation)

	-- Buang name tag + HP bar bawaan monster liar
	for _, d in model:GetDescendants() do
		if d:IsA("BillboardGui") then
			d:Destroy()
		end
	end

	local hum = model:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.WalkSpeed = CFG.WanderSpeed
		hum.JumpPower = 0
		hum.JumpHeight = 0
	end
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.CollisionGroup = PET_GROUP -- menembus pemain; hanya tertahan lantai & pagar plot
			d.CanTouch = false
		end
	end

	model:SetAttribute("IsPlotPet", true)
	model:SetAttribute("OwnerUserId", player.UserId)
	model:SetAttribute("MonsterId", owned.Id)
	model:SetAttribute("Uid", owned.Uid)
	model:SetAttribute("Rarity", cfg.Rarity)

	-- Jarak dari pivot ke dasar model (agar kaki tepat menapak lantai plot)
	model:PivotTo(CFrame.identity)
	local box, size = model:GetBoundingBox()
	model:SetAttribute("BottomOffset", size.Y / 2 - box.Position.Y)

	addTag(model, owned.Id, owned.Size, owned.Mutation)
	return model
end

-- Posisi awal pet baru: menyebar merata di dalam lingkaran plot (pola spiral bunga matahari)
local function placeAtStart(model: Model, B, index: number, total: number)
	local maxR = math.max(B.Radius - CFG.WanderMargin - 4, 4)
	local scale = total > 1 and maxR / math.sqrt(total) or 0
	local a = index * 2.39996 -- sudut emas (radian)
	local r = scale * math.sqrt(index)
	local x = math.cos(a) * r
	local z = math.sin(a) * r
	local world = toWorld(B, x, z)
	local bottom = model:GetAttribute("BottomOffset") or 1
	model:PivotTo(CFrame.new(world.X, B.GroundY + bottom + 0.2, world.Z) * B.Slot.CFrame.Rotation)
	local root = model.PrimaryPart
	if root then
		pcall(function()
			root:SetNetworkOwner(nil) -- server yang mengatur fisika pet (halus & tidak bisa dicurangi)
		end)
	end
end

-- Posisi awal pet yang ditaruh dengan klik: titik (x, z) lokal terhadap pusat plot
local function placeAtLocal(model: Model, B, x: number, z: number)
	local world = toWorld(B, x, z)
	local bottom = model:GetAttribute("BottomOffset") or 1
	model:PivotTo(CFrame.new(world.X, B.GroundY + bottom + 0.2, world.Z) * B.Slot.CFrame.Rotation)
	local root = model.PrimaryPart
	if root then
		pcall(function()
			root:SetNetworkOwner(nil)
		end)
	end
end

-- Samakan model di plot dengan data.PlotPets
function PlotPetService.Refresh(player: Player)
	local data = DataService.Get(player)
	local slot = PlotService.GetPlot(player)
	if not data or not slot then
		return
	end
	cleanPets(player, data)

	local B = getBounds(slot, data.PlotLevel)
	ensureFence(B)
	-- Client memakai ini untuk menentukan titik klik di plot (menaruh monster dari hotbar)
	player:SetAttribute("PlotCFrame", slot.CFrame)
	player:SetAttribute("PlotSize", B.Size)
	player:SetAttribute("PlotGroundY", B.GroundY)

	local set = petModels[player]
	if not set then
		set = {}
		petModels[player] = set
	end

	local wanted = toSet(data.PlotPets)
	for uid, model in table.clone(set) do
		if not wanted[uid] or not model.Parent then
			model:Destroy()
			set[uid] = nil
		end
	end

	local total = #data.PlotPets
	for index, uid in data.PlotPets do
		if not set[uid] then
			local owned = findOwned(data, uid)
			local model = owned and buildModel(player, owned)
			if model then
				model.Parent = slot.Model.Monsters
				local clicked = spawnAt[player] and spawnAt[player][uid]
				if clicked then
					placeAtLocal(model, B, clicked.X, clicked.Y)
					spawnAt[player][uid] = nil
				else
					placeAtStart(model, B, index, total)
				end
				set[uid] = model
			end
		end
	end

	player:SetAttribute("PlotPetCount", #data.PlotPets)
	player:SetAttribute("PlotPetCapacity", PlotPetService.GetCapacity(player))
end

---------------------------------------------------------------------
-- Gerak pet (satu loop untuk semua pet, ringan: 4x per detik)
---------------------------------------------------------------------
local WANDER_TICK = 0.25
local PAD_CLEARANCE = 10 -- pet menjauh dari pad spawn & pad upgrade (pad setinggi 1 stud)

local function segDist(ax: number, az: number, bx: number, bz: number, px: number, pz: number): number
	local dx, dz = bx - ax, bz - az
	local len2 = dx * dx + dz * dz
	local t = 0
	if len2 > 0 then
		t = math.clamp(((px - ax) * dx + (pz - az) * dz) / len2, 0, 1)
	end
	local cx, cz = ax + t * dx, az + t * dz
	return math.sqrt((px - cx) ^ 2 + (pz - cz) ^ 2)
end

local function stopMoving(st, hum: Humanoid, root: BasePart, now: number)
	hum:MoveTo(root.Position) -- batalkan perjalanan
	st.State = "Idle"
	st.NextAt = now + CFG.IdleMin + math.random() * (CFG.IdleMax - CFG.IdleMin)
end

-- Cari titik tujuan acak di dalam plot (jauh dari tepi, pad, dan jalur menabrak pad)
local function pickTarget(st, hum: Humanoid, root: BasePart, B, now: number): boolean
	local limit = B.Radius - CFG.WanderMargin
	local lp = B.Slot.CFrame:PointToObjectSpace(root.Position)
	local padOffset = (B.Radius - 8) / math.sqrt(2)
	local pads = { { 0, -(B.Radius - 8) }, { padOffset, padOffset } } -- spawn, pad upgrade

	for _ = 1, 10 do
		local r = limit * math.sqrt(math.random()) -- titik acak merata di dalam lingkaran
		local t = math.random() * math.pi * 2
		local x = math.cos(t) * r
		local z = math.sin(t) * r
		local ok = math.sqrt((x - lp.X) ^ 2 + (z - lp.Z) ^ 2) >= 6
		if ok then
			for _, pad in pads do
				if segDist(lp.X, lp.Z, x, z, pad[1], pad[2]) < PAD_CLEARANCE then
					ok = false
					break
				end
			end
		end
		if ok then
			local target = toWorld(B, x, z)
			st.State = "Walk"
			st.Target = target
			st.Deadline = now + (target - root.Position).Magnitude / math.max(hum.WalkSpeed, 1) + 4
			st.LastPos = root.Position
			st.LastCheck = now
			hum:MoveTo(target)
			return true
		end
	end
	return false
end

local function stepPet(model: Model, B, now: number)
	local root = model.PrimaryPart
	local hum = model:FindFirstChildOfClass("Humanoid")
	if not root or not hum or hum.Health <= 0 then
		return
	end
	local st = aiState[model]
	if not st then
		st = { State = "Idle", NextAt = now + math.random() * CFG.IdleMax }
		aiState[model] = st
	end

	-- Penjaga batas: jika pet di luar plot atau jatuh, kembalikan ke dalam plot
	local lp = B.Slot.CFrame:PointToObjectSpace(root.Position)
	local limit = B.Radius - 1.5
	local fell = root.Position.Y < B.GroundY - 6
	local dist = math.sqrt(lp.X ^ 2 + lp.Z ^ 2)
	if fell or dist > limit then
		-- Kembalikan ke titik terdekat di dalam lingkaran
		local x, z = 0, 0
		if not fell and dist > 0 then
			local k = (limit - 2) / dist
			x, z = lp.X * k, lp.Z * k
		end
		local world = toWorld(B, x, z)
		local bottom = model:GetAttribute("BottomOffset") or 1
		model:PivotTo(CFrame.new(world.X, B.GroundY + bottom + 0.2, world.Z) * model:GetPivot().Rotation)
		root.AssemblyLinearVelocity = Vector3.zero
		stopMoving(st, hum, root, now)
		return
	end

	if st.State == "Walk" then
		local flat = Vector3.new(st.Target.X - root.Position.X, 0, st.Target.Z - root.Position.Z).Magnitude
		if flat < 2.5 or now > st.Deadline then
			stopMoving(st, hum, root, now)
		elseif now - st.LastCheck >= 1.5 then
			-- Anti-nyangkut: hampir tidak bergerak dalam 1,5 detik -> berhenti & cari tujuan baru
			if (root.Position - st.LastPos).Magnitude < 0.6 then
				stopMoving(st, hum, root, now)
				st.NextAt = now + 0.3
			else
				st.LastPos = root.Position
				st.LastCheck = now
				hum:MoveTo(st.Target) -- MoveTo otomatis berhenti setelah 8 detik; perbarui
			end
		end
	elseif now >= st.NextAt then
		if not pickTarget(st, hum, root, B, now) then
			st.NextAt = now + 1
		end
	end
end

local function wanderLoop()
	while true do
		task.wait(WANDER_TICK)
		local now = os.clock()
		for player, set in petModels do
			local data = DataService.Get(player)
			local slot = PlotService.GetPlot(player)
			if data and slot and next(set) then
				local B = getBounds(slot, data.PlotLevel)
				for _, model in set do
					if model.Parent then
						local ok, err = pcall(stepPet, model, B, now)
						if not ok then
							warn("[PlotPetService] gerak pet gagal: " .. tostring(err))
						end
					end
				end
			end
		end
	end
end

---------------------------------------------------------------------
-- Sinkronisasi ke client (UI manajemen pet)
---------------------------------------------------------------------
function PlotPetService.Sync(player: Player)
	local data = DataService.Get(player)
	if not data then
		return
	end
	cleanPets(player, data)

	cleanHotbar(data)

	local owned = table.create(#data.Monsters)
	for i, m in data.Monsters do
		owned[i] = { m.Uid, m.Id, m.Size, m.Mutation }
	end
	local capacity = PlotPetService.GetCapacity(player)
	player:SetAttribute("PlotPetCount", #data.PlotPets)
	player:SetAttribute("PlotPetCapacity", capacity)

	-- Pet terkunci: buang Uid yang sudah tidak dimiliki (mis. setelah dijual)
	local ownedSet = {}
	for _, m in data.Monsters do
		ownedSet[m.Uid] = true
	end
	local locked = {}
	for _, uid in data.LockedPets or {} do
		if ownedSet[uid] then
			table.insert(locked, uid)
		end
	end
	data.LockedPets = locked

	syncRemote:FireClient(player, {
		Owned = owned,
		Placed = table.clone(data.PlotPets),
		Army = table.clone(data.Army),
		Locked = table.clone(locked),
		Capacity = capacity,
		NextSlotCost = CFG.ExtraSlotCosts[(data.ExtraPetSlots or 0) + 1], -- nil jika sudah maksimum
		Hotbar = table.clone(data.Hotbar),
	})
end

local function refreshAndSync(player: Player)
	PlotPetService.Refresh(player)
	PlotPetService.Sync(player)
end

---------------------------------------------------------------------
-- Aksi pemain (semua divalidasi di server)
---------------------------------------------------------------------
function PlotPetService.Place(player: Player, uid: any): (boolean, string?)
	local data = DataService.Get(player)
	if not data then
		return false, "NoData"
	end
	if type(uid) ~= "string" or #uid > 64 then
		return false, "Invalid"
	end
	local owned = findOwned(data, uid)
	if not owned then
		return false, "NotOwned"
	end
	cleanPets(player, data)
	if table.find(data.PlotPets, uid) then
		return false, "AlreadyPlaced"
	end
	if #data.PlotPets >= PlotPetService.GetCapacity(player) then
		notify(player, "Slot plot penuh! Naikkan level plot atau beli slot dengan Diamond.", true)
		return false, "Full"
	end

	-- Monster yang sedang di pasukan dipindahkan ke plot
	local name = MonsterConfig.Monsters[owned.Id].Name
	if table.find(data.Army, uid) then
		local ArmyService = require(script.Parent.ArmyService)
		ArmyService.Unequip(player, uid)
		notify(player, name .. " dipindah dari pasukan ke plot.", false)
	end

	table.insert(data.PlotPets, uid)
	refreshAndSync(player)
	return true
end

-- Taruh monster dari HOTBAR ke titik tertentu di plot pemain (posisi dunia hasil klik).
-- Syarat: monster ada di hotbar, dan titik berada di dalam plot milik pemain itu sendiri.
function PlotPetService.PlaceAt(player: Player, uid: any, position: any): (boolean, string?)
	local data = DataService.Get(player)
	local slot = PlotService.GetPlot(player)
	if not data or not slot then
		return false, "NoData"
	end
	if type(uid) ~= "string" or #uid > 64 or typeof(position) ~= "Vector3" then
		return false, "Invalid"
	end
	if position.X ~= position.X or position.Y ~= position.Y or position.Z ~= position.Z or position.Magnitude > 1e6 then
		return false, "Invalid" -- NaN / tak hingga
	end
	cleanPets(player, data)
	cleanHotbar(data)
	if not table.find(data.Hotbar, uid) then
		notify(player, "Taruh monster ke hotbar dulu, lalu klik area plot.", true)
		return false, "NotInHotbar"
	end

	local B = getBounds(slot, data.PlotLevel)
	local lp = slot.CFrame:PointToObjectSpace(position)
	local dist = math.sqrt(lp.X ^ 2 + lp.Z ^ 2)
	local limit = B.Radius - 3
	if dist > limit then
		notify(player, "Klik di dalam area plot milikmu.", true)
		return false, "OutsidePlot"
	end
	local margin = B.Radius - CFG.WanderMargin -- jaga jarak dari tepi agar pet tidak mentok pagar
	spawnAt[player] = spawnAt[player] or {}
	local x, z = lp.X, lp.Z
	if dist > margin and dist > 0 then -- dorong ke dalam lingkaran bila terlalu dekat tepi
		local k = margin / dist
		x, z = lp.X * k, lp.Z * k
	end
	spawnAt[player][uid] = Vector2.new(x, z)
	local ok, reason = PlotPetService.Place(player, uid)
	if not ok then
		spawnAt[player][uid] = nil
	end
	return ok, reason
end

function PlotPetService.Remove(player: Player, uid: any): boolean
	local data = DataService.Get(player)
	if not data or type(uid) ~= "string" then
		return false
	end
	local i = table.find(data.PlotPets, uid)
	if not i then
		return false
	end
	table.remove(data.PlotPets, i)
	refreshAndSync(player)
	return true
end

function PlotPetService.RemoveAll(player: Player)
	local data = DataService.Get(player)
	if not data then
		return
	end
	data.PlotPets = {}
	refreshAndSync(player)
end

-- Isi slot kosong dengan monster paling menguntungkan (yang tidak sedang di pasukan)
function PlotPetService.AutoFill(player: Player)
	local data = DataService.Get(player)
	if not data then
		return
	end
	cleanPets(player, data)
	local free = PlotPetService.GetCapacity(player) - #data.PlotPets
	if free <= 0 then
		notify(player, "Semua slot plot sudah terisi.", true)
		return
	end

	local placed, inArmy = toSet(data.PlotPets), toSet(data.Army)
	local candidates = {}
	for _, m in data.Monsters do
		local cfg = MonsterConfig.Monsters[m.Id]
		if cfg and not placed[m.Uid] and not inArmy[m.Uid] then
			local gps = (MonsterConfig.GetStats(m.Id).GoldPerSecond or 0) * SizeConfig.GoldMult(m.Size) * MutationConfig.GoldMult(m.Mutation)
			local dpm = ECO.DiamondPerMinute[cfg.Rarity] or 0
			table.insert(candidates, { Uid = m.Uid, Score = gps + MutationConfig.Diamond(m.Mutation, dpm) * 5 })
		end
	end
	if #candidates == 0 then
		notify(player, "Tidak ada monster yang bisa ditaruh (yang di pasukan tidak ikut diisi otomatis).", true)
		return
	end
	table.sort(candidates, function(a, b)
		if a.Score ~= b.Score then
			return a.Score > b.Score
		end
		return a.Uid < b.Uid
	end)

	local added = 0
	for i = 1, math.min(free, #candidates) do
		table.insert(data.PlotPets, candidates[i].Uid)
		added += 1
	end
	refreshAndSync(player)
	notify(player, ("%d monster terbaik ditaruh di plot."):format(added), false)
end

function PlotPetService.BuySlot(player: Player): boolean
	local data = DataService.Get(player)
	if not data then
		return false
	end
	local extra = data.ExtraPetSlots or 0
	local cost = CFG.ExtraSlotCosts[extra + 1]
	if extra >= CFG.MaxExtraSlots or not cost then
		notify(player, "Slot tambahan sudah maksimum.", true)
		return false
	end
	if not EconomyService.SpendDiamonds(player, cost) then
		notify(player, ("Diamond kurang! Butuh %d Diamond."):format(cost), true)
		return false
	end
	data.ExtraPetSlots = extra + 1
	refreshAndSync(player)
	notify(player, "Slot plot bertambah! Kapasitas: " .. PlotPetService.GetCapacity(player), false)
	return true
end

local function onAction(player: Player, action: any, a: any, b: any)
	if type(action) ~= "string" then
		return
	end
	local now = os.clock()
	if now - (lastAction[player] or 0) < CFG.ActionCooldown then
		return
	end
	lastAction[player] = now

	if action == "Sync" then
		PlotPetService.Sync(player)
	elseif action == "Place" then
		local data = DataService.Get(player)
		-- Menaruh ke plot HARUS lewat hotbar (pilih di hotbar, lalu klik area plot = PlaceAt)
		if data and type(a) == "string" and table.find(data.Hotbar or {}, a) then
			PlotPetService.Place(player, a)
		else
			notify(player, "Taruh monster ke hotbar dulu, lalu klik area plot.", true)
		end
	elseif action == "Remove" then
		PlotPetService.Remove(player, a)
	elseif action == "RemoveAll" then
		PlotPetService.RemoveAll(player)
	elseif action == "AutoFill" then
		PlotPetService.AutoFill(player)
	elseif action == "Hotbar" then
		PlotPetService.SetHotbarSlot(player, a, b)
	elseif action == "HotbarAdd" then
		PlotPetService.AddToHotbar(player, a)
	elseif action == "HotbarSwap" then
		PlotPetService.SwapHotbar(player, a, b)
	elseif action == "PlaceAt" then
		PlotPetService.PlaceAt(player, a, b)
	elseif action == "BuySlot" then
		PlotPetService.BuySlot(player)
	end
end

---------------------------------------------------------------------
-- Siklus
---------------------------------------------------------------------
-- Dipanggil Main setelah data dimuat dan plot ditetapkan
function PlotPetService.Load(player: Player)
	refreshAndSync(player)
end

function PlotPetService.Init()
	local remotes = ReplicatedStorage.Remotes
	syncRemote = remotes.PlotPetSync
	actionRemote = remotes.PlotPetAction
	notifyRemote = remotes.Notify

	actionRemote.OnServerEvent:Connect(onAction)
	PlotService.OnUpgraded = refreshAndSync -- level plot naik: kapasitas, ukuran plot, dan pagar berubah

	Players.PlayerRemoving:Connect(function(player)
		petModels[player] = nil
		spawnAt[player] = nil
		lastAction[player] = nil
	end)

	task.spawn(wanderLoop)
end

return PlotPetService
