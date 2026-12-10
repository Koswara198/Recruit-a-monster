---------------------------------------------------------------------
-- MonsterPathfinder
-- Pengganti drop-in untuk Humanoid:MoveTo agar monster liar & pasukan menghindari
-- rintangan di map (pohon, batu, pagar, tebing, sungai).
--
--   Pathfinder.MoveTo(entry, goal)  -- jalan ke goal lewat jalur yang aman
--   Pathfinder.Stop(entry)          -- berhenti di tempat
--
-- entry = tabel apa pun yang punya .Humanoid dan .Root (entry MonsterAI atau unit ArmyService);
-- .Model dipakai untuk mengukur ukuran agen (jika ada).
--
-- Cara kerja (hemat CPU karena ada ratusan monster):
--   1. Tujuan dekat, atau garis lurus bebas rintangan (Blockcast seukuran badan) -> MoveTo biasa.
--   2. Selain itu hitung jalur dengan PathfindingService lewat antrean ber-anggaran
--      (maks beberapa hitungan per frame), lalu ikuti waypoint-nya.
--   3. Tujuan bergerak (mengejar pemain) dihitung ulang berkala, bukan tiap frame.
--   4. Deteksi tersangkut -> lompat + hitung ulang. Gagal menemukan jalur -> perilaku lama
--      (MoveTo langsung) dengan jeda sebelum mencoba lagi.
---------------------------------------------------------------------
local PathfindingService = game:GetService("PathfindingService")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

local Pathfinder = {}

local CFG = {
	DirectDistance = 6,     -- lebih dekat dari ini (mendatar): langsung jalan
	SightMaxDistance = 80,  -- garis lurus lebih jauh dari ini dianggap perlu path
	GoalMoveRepath = 5,     -- tujuan bergeser >= ini -> jalur dihitung ulang
	RepathInterval = 0.75,  -- jeda minimal antar hitung ulang per monster
	MaxPathAge = 5,         -- jalur lebih tua dari ini dihitung ulang
	FailBackoff = 2.5,      -- setelah gagal, pakai MoveTo langsung selama ini
	MaxStartsPerFrame = 2,  -- hitungan path baru yang dimulai per frame
	MaxInflight = 6,        -- hitungan path yang berjalan bersamaan
	MaxQueue = 200,         -- antrean maksimum (sisanya dilewati, dicoba lagi nanti)
	StuckTime = 1.0,        -- cek tersangkut tiap detik
	StuckDist = 0.6,        -- bergerak kurang dari ini dalam StuckTime = tersangkut
	WaypointSpacing = 6,
}

Pathfinder.Debug = false

local navs = setmetatable({}, { __mode = "k" }) -- [entry] = status navigasi
local queue = {}
local queued = {}
local inflight = 0

---------------------------------------------------------------------
-- Filter garis pandang: abaikan karakter & monster, hitung hanya yang benar-benar solid
---------------------------------------------------------------------
local sightParams = RaycastParams.new()
sightParams.FilterType = Enum.RaycastFilterType.Exclude
sightParams.RespectCanCollide = true
local lastFilterRefresh = 0

local function refreshFilter(now: number)
	if now - lastFilterRefresh < 1 then
		return
	end
	lastFilterRefresh = now
	local list = {}
	for _, name in { "WildMonsters", "Army", "MonsterFx" } do
		local f = workspace:FindFirstChild(name)
		if f then
			table.insert(list, f)
		end
	end
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(list, p.Character)
		end
	end
	sightParams.FilterDescendantsInstances = list
end

local function flat(v: Vector3): number
	return Vector3.new(v.X, 0, v.Z).Magnitude
end

---------------------------------------------------------------------
-- Status navigasi per entry
---------------------------------------------------------------------
local function newNav(entry)
	local root: BasePart = entry.Root
	local model = entry.Model or root.Parent
	local size = root.Size
	local foot = root.Size.Y / 2
	if model and model:IsA("Model") then
		local cf, ext = model:GetBoundingBox()
		size = ext
		foot = math.max(root.Position.Y - (cf.Position.Y - ext.Y / 2), 0.5)
	end
	local radius = math.clamp(math.max(size.X, size.Z) / 2, 1.5, 6)
	local height = math.clamp(size.Y, 3, 12)

	local nav = {
		Radius = radius,
		Height = height,
		Foot = foot,
		BlockH = math.max(1, height * 0.5),
		Reach = math.max(3, radius + 1),
		Goal = root.Position,
		PathGoal = root.Position,
		Waypoints = nil,
		Index = 1,
		PathAt = 0,
		Pending = false,
		FailUntil = 0,
		LastRepath = -math.huge,
		Gen = 0,
		Sent = false,
		SentAt = 0,
		StuckPos = root.Position,
		StuckCheckAt = os.clock(),
	}
	navs[entry] = nav
	return nav
end

local function lineClear(nav, from: Vector3, to: Vector3): boolean
	local dir = Vector3.new(to.X - from.X, 0, to.Z - from.Z)
	local dist = dir.Magnitude
	if dist < 0.1 then
		return true
	end
	if dist > CFG.SightMaxDistance then
		return false
	end
	local w = nav.Radius * 2 * 0.85
	local hit = workspace:Blockcast(CFrame.new(from), Vector3.new(w, nav.BlockH, w), dir, sightParams)
	return hit == nil
end

---------------------------------------------------------------------
-- Hitung path (antrean ber-anggaran)
---------------------------------------------------------------------
local function computePath(entry, nav, gen: number)
	local root: BasePart = entry.Root
	local goal: Vector3 = nav.Goal
	local path = PathfindingService:CreatePath({
		AgentRadius = nav.Radius,
		AgentHeight = nav.Height,
		AgentCanJump = true,
		AgentCanClimb = false,
		WaypointSpacing = CFG.WaypointSpacing,
		Costs = { Water = math.huge }, -- monster tidak bisa berenang
	})
	local start = root.Position - Vector3.new(0, nav.Foot - 0.5, 0)
	local ok = pcall(function()
		path:ComputeAsync(start, goal)
	end)

	nav.Pending = false
	if gen ~= nav.Gen or not root.Parent then
		return -- dibatalkan (Stop dipanggil) atau monster sudah hilang
	end
	if not ok or path.Status ~= Enum.PathStatus.Success then
		nav.FailUntil = os.clock() + CFG.FailBackoff
		nav.Waypoints = nil
		if Pathfinder.Debug then
			warn(("[Pathfinder] gagal %s -> %s (%s)"):format(tostring(start), tostring(goal), tostring(path.Status)))
		end
		return
	end

	local wps = path:GetWaypoints()
	if #wps == 0 then
		nav.Waypoints = nil
		return
	end
	nav.Waypoints = wps
	nav.Index = math.min(2, #wps) -- waypoint 1 = posisi awal
	nav.PathAt = os.clock()
	nav.PathGoal = goal
	nav.Sent = false
	if Pathfinder.Debug then
		print(("[Pathfinder] %d waypoint"):format(#wps))
	end
end

local function request(entry, nav, now: number)
	if queued[entry] or nav.Pending or #queue >= CFG.MaxQueue then
		return
	end
	nav.LastRepath = now
	queued[entry] = true
	table.insert(queue, entry)
end

---------------------------------------------------------------------
-- Mengikuti waypoint
---------------------------------------------------------------------
local function finishPath(entry, nav)
	nav.Waypoints = nil
	entry.Humanoid:MoveTo(nav.Goal) -- langkah terakhir langsung ke tujuan
end

local function follow(entry, nav, now: number)
	local wps = nav.Waypoints
	if not wps then
		return
	end
	local hum: Humanoid, root: BasePart = entry.Humanoid, entry.Root
	if not root.Parent or hum.Health <= 0 or root.Anchored then
		return
	end
	local pos = root.Position

	local wp = wps[nav.Index]
	while wp and flat(wp.Position - pos) <= nav.Reach do
		nav.Index += 1
		nav.Sent = false
		wp = wps[nav.Index]
	end
	if not wp then
		finishPath(entry, nav)
		return
	end

	if not nav.Sent or now - nav.SentAt > 1.5 then
		nav.Sent = true
		nav.SentAt = now
		hum:MoveTo(wp.Position)
		if wp.Action == Enum.PathWaypointAction.Jump then
			hum.Jump = true
		end
	end

	-- Deteksi tersangkut
	if now - nav.StuckCheckAt >= CFG.StuckTime then
		if flat(pos - nav.StuckPos) < CFG.StuckDist then
			hum.Jump = true
			nav.Sent = false
			nav.LastRepath = -math.huge -- hitung ulang segera
			request(entry, nav, now)
		end
		nav.StuckPos = pos
		nav.StuckCheckAt = now
	end
end

---------------------------------------------------------------------
-- API
---------------------------------------------------------------------
function Pathfinder.MoveTo(entry, goal: Vector3)
	local root: BasePart = entry.Root
	local hum: Humanoid = entry.Humanoid
	if not root or not root.Parent then
		return
	end
	local now = os.clock()
	local nav = navs[entry] or newNav(entry)
	local pos = root.Position
	nav.Goal = goal

	-- Dekat: langsung
	if flat(goal - pos) < CFG.DirectDistance then
		nav.Waypoints = nil
		hum:MoveTo(goal)
		return
	end

	-- Jalur yang ada masih cocok dengan tujuan: biarkan follow() yang menggerakkan
	if nav.Waypoints and flat(goal - nav.PathGoal) < CFG.GoalMoveRepath and now - nav.PathAt < CFG.MaxPathAge then
		return
	end

	refreshFilter(now)

	-- Garis lurus bebas rintangan: tidak perlu path
	if lineClear(nav, pos, goal) then
		nav.Waypoints = nil
		hum:MoveTo(goal)
		return
	end

	-- Baru saja gagal: pakai perilaku lama sementara
	if now < nav.FailUntil then
		nav.Waypoints = nil
		hum:MoveTo(goal)
		return
	end

	if not nav.Pending and not queued[entry] and (not nav.Waypoints or now - nav.LastRepath >= CFG.RepathInterval) then
		request(entry, nav, now)
	end

	-- Belum punya jalur: tahan dulu sampai jalur selesai dihitung (jangan menabrak rintangan)
	if not nav.Waypoints then
		hum:MoveTo(pos)
	end
end

function Pathfinder.Stop(entry)
	local nav = navs[entry]
	if nav then
		nav.Waypoints = nil
		nav.Gen += 1 -- batalkan hitungan path yang sedang berjalan
		nav.Pending = false
		nav.Goal = entry.Root.Position
	end
	if entry.Root and entry.Root.Parent then
		entry.Humanoid:MoveTo(entry.Root.Position)
	end
end

---------------------------------------------------------------------
-- Loop utama (satu koneksi untuk semua monster)
---------------------------------------------------------------------
RunService.Heartbeat:Connect(function()
	local now = os.clock()

	-- Mulai hitungan path dari antrean (dibatasi per frame)
	local started = 0
	while started < CFG.MaxStartsPerFrame and inflight < CFG.MaxInflight and #queue > 0 do
		local entry = table.remove(queue, 1)
		queued[entry] = nil
		local nav = navs[entry]
		if nav and entry.Root.Parent and entry.Humanoid.Health > 0 then
			started += 1
			inflight += 1
			nav.Pending = true
			local gen = nav.Gen
			task.spawn(function()
				local ok, err = pcall(computePath, entry, nav, gen)
				inflight -= 1
				if not ok then
					nav.Pending = false
					nav.FailUntil = os.clock() + CFG.FailBackoff
					warn("[Pathfinder] error: " .. tostring(err))
				end
			end)
		end
	end

	-- Ikuti waypoint
	for entry, nav in navs do
		if nav.Waypoints then
			follow(entry, nav, now)
		end
	end
end)

return Pathfinder
