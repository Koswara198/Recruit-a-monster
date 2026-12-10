-- AvatarEventService
-- Event random "Avatar of Emptiness": hitung mundur -> beacon di biome acak ->
-- cutscene kedatangan -> Avatar muncul sebagai monster liar asli (WorldBoss).
-- API (dipakai command Vantage & skrip lain): Start / Cancel / Status / SetAuto
-- Juga tersedia lewat BindableFunction ServerStorage.AvatarEventAPI.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local MonsterConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("MonsterConfig"))
local MonsterService = require(script.Parent:WaitForChild("MonsterService"))

local AvatarEventService = {}

local CONFIG = {
	MONSTER_ID = "AvatarOfEmptiness", -- id di MonsterConfig.Monsters = nama template di ServerStorage.MonsterModels
	DRAGON_TEMPLATE = "DragonAura", -- naga yang keluar duluan saat cutscene
	TIER = "WorldBoss", -- Normal / Elite / MiniBoss / WorldBoss

	AUTO = true, -- event otomatis acak
	MIN_INTERVAL = 1200, -- detik minimum antar event (sejak Avatar hilang/kalah)
	MAX_INTERVAL = 2400, -- detik maksimum
	MIN_PLAYERS = 1, -- event otomatis hanya jalan kalau pemain >= ini
	COUNTDOWN = 60, -- detik hitung mundur sebelum Avatar muncul
	BIOMES = nil, -- nil = semua biome; atau { "Volcano", "Abyss" }
	SPAWN_RADIUS_FRAC = 0.6, -- titik muncul acak dalam 60% radius biome
	CUTSCENE_RADIUS = 350, -- pemain dalam jarak ini dari titik muncul dapat cutscene (math.huge = semua)
	BOSS_LIFETIME = 900, -- detik; Avatar dihapus kalau tak dikalahkan (0 = tanpa batas)

	INTRO_TIME = 3.4, -- layar gelap + teks pembuka (client)
	DRAGON_TIME = 2.4, -- naga keluar dari portal
	RISE_TIME = 2.4, -- Avatar naik dari portal

	ANIMATION_IDS = {
		idle = "rbxassetid://139658941802768",
		aura = "rbxassetid://112703045605569",
		attack = "rbxassetid://102700444629091",
	},
}
AvatarEventService.Config = CONFIG

local cutsceneEvent, noticeEvent
local state = "Idle" -- Idle | Countdown | Cutscene | Alive
local runId = 0
local current = nil -- { Biome, EndsAt, Total, Pos, Beacon, Boss }
local nextEventAt = nil
local initialized = false
local ready = false

local function rand(a, b)
	return a + math.random() * (b - a)
end

local function validId(id)
	return type(id) == "string" and id ~= "" and id ~= "rbxassetid://0"
end

local function scheduleNext()
	nextEventAt = os.clock() + rand(CONFIG.MIN_INTERVAL, CONFIG.MAX_INTERVAL)
end

local function getTemplate(name)
	local folder = ServerStorage:FindFirstChild("MonsterModels")
	return folder and folder:FindFirstChild(name)
end

local function biomeNames()
	local list = {}
	if CONFIG.BIOMES then
		for _, name in CONFIG.BIOMES do
			if MonsterConfig.Biomes[name] then
				table.insert(list, name)
			end
		end
	else
		for name in MonsterConfig.Biomes do
			table.insert(list, name)
		end
	end
	table.sort(list)
	return list
end

---------------------------------------------------------------------
-- Titik muncul acak di dalam biome
---------------------------------------------------------------------
local function groundRay(x, z)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ex = {}
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(ex, p.Character)
		end
	end
	local wild = workspace:FindFirstChild("WildMonsters")
	if wild then
		table.insert(ex, wild)
	end
	params.FilterDescendantsInstances = ex
	return workspace:Raycast(Vector3.new(x, 500, z), Vector3.new(0, -1000, 0), params)
end

local function pickSpawnPoint(biomeName, footprint, height)
	local biome = MonsterConfig.Biomes[biomeName]
	local bestPos, bestScore = nil, math.huge
	for _ = 1, 20 do
		local ang = math.random() * math.pi * 2
		local r = math.sqrt(math.random()) * biome.Radius * CONFIG.SPAWN_RADIUS_FRAC
		local x = biome.Center.X + math.cos(ang) * r
		local z = biome.Center.Z + math.sin(ang) * r
		local ray = groundRay(x, z)
		if ray and ray.Material ~= Enum.Material.Water and ray.Normal.Y > 0.9 then
			local ov = OverlapParams.new()
			ov.FilterType = Enum.RaycastFilterType.Exclude
			ov.FilterDescendantsInstances = { ray.Instance }
			local boxCF = CFrame.new(ray.Position + Vector3.new(0, 1 + height / 2, 0))
			local hits = 0
			for _, part in workspace:GetPartBoundsInBox(boxCF, Vector3.new(footprint, height, footprint), ov) do
				if part.CanCollide and not part:IsA("Terrain") then
					hits += 1
				end
			end
			if hits < bestScore then
				bestScore, bestPos = hits, ray.Position
				if hits == 0 then
					break
				end
			end
		end
	end
	if bestPos then
		return bestPos
	end
	return Vector3.new(biome.Center.X, MonsterConfig.WorldGroundY or 0, biome.Center.Z)
end

---------------------------------------------------------------------
-- Animasi: model kosmetik cutscene TANPA Humanoid (Humanoid di template
-- membuat Animator macet di waktu 0), Animator di AnimationController.
---------------------------------------------------------------------
local function getAnimator(model)
	local controller = model:FindFirstChildOfClass("AnimationController")
	if not controller then
		controller = Instance.new("AnimationController")
		controller.Parent = model
	end
	local animator = controller:FindFirstChildOfClass("Animator")
	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = controller
	end
	return animator
end

local function playTrack(model, id, looped, priority)
	if not validId(id) then
		return nil
	end
	local anim = Instance.new("Animation")
	anim.AnimationId = id
	local ok, track = pcall(function()
		return getAnimator(model):LoadAnimation(anim)
	end)
	if not ok or not track then
		warn("[AvatarEvent] Gagal memuat animasi " .. tostring(id))
		return nil
	end
	track.Looped = looped
	track.Priority = priority
	track:Play(0.2)
	return track
end

local function prepareCosmetic(model, scale)
	local remove = {}
	for _, d in model:GetDescendants() do
		if d:IsA("Humanoid") or d:IsA("BaseScript") then
			table.insert(remove, d)
		end
	end
	for _, d in remove do
		d:Destroy()
	end
	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") then
			p.Anchored = false
			p.CanCollide = false
			p.CanQuery = false
			p.CanTouch = false
			p.Massless = true
		end
	end
	local root = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart")
	root.Anchored = true -- hanya root yang di-anchor; sisanya ikut lewat joint & bisa dianimasi
	model.PrimaryPart = root
	if scale ~= 1 then
		model:ScaleTo(scale)
	end
end

-- Sejajarkan badan visual (tulang hips + dasar bounding box) ke titik target.
local function bodyAlignedCF(model, targetCF)
	local bboxCF, size = model:GetBoundingBox()
	local hips = model:FindFirstChild("hips", true)
	local bodyPoint
	if hips and hips:IsA("Bone") and (hips.WorldPosition - bboxCF.Position).Magnitude <= size.Magnitude then
		bodyPoint = Vector3.new(hips.WorldPosition.X, bboxCF.Position.Y - size.Y / 2, hips.WorldPosition.Z)
	else
		bodyPoint = Vector3.new(bboxCF.Position.X, bboxCF.Position.Y - size.Y / 2, bboxCF.Position.Z)
	end
	local bodyLocal = model:GetPivot():PointToObjectSpace(bodyPoint)
	local endCF = CFrame.new(targetCF.Position - targetCF:VectorToWorldSpace(bodyLocal)) * targetCF.Rotation
	return endCF, size
end

---------------------------------------------------------------------
-- Efek: beacon countdown, ledakan, portal
---------------------------------------------------------------------
local function makeBeacon(cf, portalSize)
	local folder = Instance.new("Folder")
	folder.Name = "AvatarEventBeacon"

	local pillar = Instance.new("Part")
	pillar.Name = "Pillar"
	pillar.Shape = Enum.PartType.Cylinder
	pillar.Anchored = true
	pillar.CanCollide = false
	pillar.CanQuery = false
	pillar.CanTouch = false
	pillar.Material = Enum.Material.Neon
	pillar.Color = Color3.fromRGB(130, 50, 230)
	pillar.Transparency = 0.65
	pillar.Size = Vector3.new(500, math.max(6, portalSize * 0.12), math.max(6, portalSize * 0.12))
	pillar.CFrame = CFrame.new(cf.Position + Vector3.new(0, 250, 0)) * CFrame.Angles(0, 0, math.rad(90))
	pillar.Parent = folder

	local ring = Instance.new("Part")
	ring.Name = "Ring"
	ring.Shape = Enum.PartType.Cylinder
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.Material = Enum.Material.Neon
	ring.Color = Color3.fromRGB(100, 30, 200)
	ring.Transparency = 0.5
	ring.Size = Vector3.new(0.3, portalSize, portalSize)
	ring.CFrame = CFrame.new(cf.Position + Vector3.new(0, 0.25, 0)) * CFrame.Angles(0, 0, math.rad(90))
	ring.Parent = folder

	local src = Instance.new("Part")
	src.Name = "Source"
	src.Anchored = true
	src.CanCollide = false
	src.CanQuery = false
	src.CanTouch = false
	src.Transparency = 1
	src.Size = Vector3.new(portalSize * 0.6, 1, portalSize * 0.6)
	src.Position = cf.Position + Vector3.new(0, 1, 0)
	src.Parent = folder
	local em = Instance.new("ParticleEmitter")
	em.Color = ColorSequence.new(Color3.fromRGB(170, 90, 255))
	em.Size = NumberSequence.new(math.max(0.8, portalSize / 14))
	em.Transparency = NumberSequence.new(0.3, 1)
	em.Lifetime = NumberRange.new(2, 4)
	em.Rate = 40
	em.Speed = NumberRange.new(12, 28)
	em.SpreadAngle = Vector2.new(20, 20)
	em.LightEmission = 1
	em.Parent = src

	local pulse = TweenInfo.new(1.1, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
	TweenService:Create(pillar, pulse, { Transparency = 0.85 }):Play()
	TweenService:Create(ring, pulse, { Transparency = 0.8 }):Play()

	folder.Parent = workspace
	return folder
end

local function explosion(cf, fx)
	local fc = math.min(fx, 4)
	local core = Instance.new("Part")
	core.Name = "VoidExplosion"
	core.Shape = Enum.PartType.Ball
	core.Anchored = true
	core.CanCollide = false
	core.CanQuery = false
	core.CanTouch = false
	core.Material = Enum.Material.Neon
	core.Color = Color3.fromRGB(70, 10, 140)
	core.Transparency = 0.15
	core.Size = Vector3.new(1, 1, 1)
	core.CFrame = cf + Vector3.new(0, 1.5 * fx, 0)
	core.Parent = workspace

	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(170, 80, 255)
	light.Range = math.min(60, 45 * fc)
	light.Brightness = 8
	light.Parent = core

	local function burst(color, speed, count)
		local emitter = Instance.new("ParticleEmitter")
		emitter.Color = ColorSequence.new(color)
		emitter.Size = NumberSequence.new(0.9 * fc)
		emitter.Transparency = NumberSequence.new(0.1)
		emitter.Lifetime = NumberRange.new(0.7, 1.5)
		emitter.Rate = 0
		emitter.Speed = NumberRange.new(speed * 0.6 * fc, speed * fc)
		emitter.SpreadAngle = Vector2.new(180, 180)
		emitter.Parent = core
		emitter:Emit(count)
	end
	burst(Color3.fromRGB(150, 60, 255), 34, 220)
	burst(Color3.fromRGB(25, 5, 45), 26, 160)
	burst(Color3.fromRGB(220, 180, 255), 42, 90)

	TweenService:Create(core, TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(11, 11, 11) * fx,
		Transparency = 0.55,
	}):Play()
	TweenService:Create(light, TweenInfo.new(1.1), { Brightness = 0 }):Play()
	task.delay(0.55, function()
		if core.Parent then
			TweenService:Create(core, TweenInfo.new(0.8), { Size = Vector3.new(2, 2, 2) * fx, Transparency = 1 }):Play()
		end
	end)
	Debris:AddItem(core, 1.6)

	local ring = Instance.new("Part")
	ring.Name = "VoidShockwave"
	ring.Shape = Enum.PartType.Cylinder
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.Material = Enum.Material.Neon
	ring.Color = Color3.fromRGB(140, 50, 255)
	ring.Transparency = 0.3
	ring.Size = Vector3.new(0.25, 2 * fx, 2 * fx)
	ring.CFrame = cf * CFrame.Angles(0, 0, math.rad(90)) + Vector3.new(0, 0.15, 0)
	ring.Parent = workspace
	TweenService:Create(ring, TweenInfo.new(1.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.25, 34 * fx, 34 * fx),
		Transparency = 1,
	}):Play()
	Debris:AddItem(ring, 1.4)
end

local function makePortal(cf, portalSize, fx)
	local fc = math.min(fx, 4)
	local portal = Instance.new("Part")
	portal.Name = "VoidPortal"
	portal.Shape = Enum.PartType.Cylinder
	portal.Anchored = true
	portal.CanCollide = false
	portal.CanQuery = false
	portal.CanTouch = false
	portal.Material = Enum.Material.Neon
	portal.Color = Color3.fromRGB(90, 20, 180)
	portal.Transparency = 0.25
	portal.Size = Vector3.new(0.2, 0.5, 0.5)
	portal.CFrame = cf * CFrame.Angles(0, 0, math.rad(90)) + Vector3.new(0, 0.1, 0)
	portal.Parent = workspace

	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(150, 70, 255)
	light.Range = math.min(60, 32 * fc)
	light.Brightness = 0
	light.Parent = portal

	local emitter = Instance.new("ParticleEmitter")
	emitter.Color = ColorSequence.new(Color3.fromRGB(160, 80, 255))
	emitter.Size = NumberSequence.new(0.6 * fc)
	emitter.Transparency = NumberSequence.new(0.2)
	emitter.Lifetime = NumberRange.new(0.8, 1.6)
	emitter.Rate = 140 * fc
	emitter.Speed = NumberRange.new(6 * fc, 13 * fc)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Parent = portal

	TweenService:Create(portal, TweenInfo.new(1.0, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.2, portalSize, portalSize),
	}):Play()
	TweenService:Create(light, TweenInfo.new(1.0), { Brightness = 4.5 }):Play()
	return portal, light, emitter
end

---------------------------------------------------------------------
-- Pemain di sekitar titik muncul
---------------------------------------------------------------------
local function nearbyPlayers(pos)
	local list = {}
	for _, p in Players:GetPlayers() do
		local root = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
		if root and (CONFIG.CUTSCENE_RADIUS == math.huge or (root.Position - pos).Magnitude <= CONFIG.CUTSCENE_RADIUS) then
			table.insert(list, p)
		end
	end
	return list
end

---------------------------------------------------------------------
-- Pemantau Avatar setelah muncul
---------------------------------------------------------------------
local function finishEvent(reason)
	state = "Idle"
	current = nil
	noticeEvent:FireAllClients("ended", { reason = reason })
	scheduleNext()
end

local function watchBoss(boss, id)
	local finished = false
	local function done(reason)
		if finished or runId ~= id then
			return
		end
		finished = true
		finishEvent(reason)
	end
	local hum = boss:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.Died:Connect(function()
			done("defeated")
		end)
	end
	boss.AncestryChanged:Connect(function(_, parent)
		if not parent then
			done("gone")
		end
	end)
	if CONFIG.BOSS_LIFETIME > 0 then
		task.delay(CONFIG.BOSS_LIFETIME, function()
			if not finished and runId == id and boss.Parent then
				pcall(function()
					boss:Destroy()
				end)
			end
		end)
	end
end

---------------------------------------------------------------------
-- Satu event penuh
---------------------------------------------------------------------
local function runEvent(id, biomeName, countdown, template)
	local totalScale = (template:GetAttribute("ModelScale") or 1) * MonsterConfig.Tiers[CONFIG.TIER].Scale
	local ext = template:GetExtentsSize() * totalScale
	local portalSize = math.max(10, math.max(ext.X, ext.Z) * 1.4)
	local fx = portalSize / 10 -- skala efek
	local camScale = math.max(1, ext.Y / 4.2) -- kamera cutscene dirancang untuk Avatar setinggi ~4.2

	local groundPos = pickSpawnPoint(biomeName, math.max(ext.X, ext.Z), ext.Y)
	local spawnCF = CFrame.new(groundPos) * CFrame.Angles(0, math.random() * math.pi * 2, 0)

	local beacon = makeBeacon(spawnCF, portalSize)
	current = {
		Biome = biomeName,
		EndsAt = workspace:GetServerTimeNow() + countdown,
		Total = countdown,
		Pos = groundPos,
		Beacon = beacon,
	}
	noticeEvent:FireAllClients("countdown", { biome = biomeName, endsAt = current.EndsAt, total = countdown })

	local untilClock = os.clock() + countdown
	while os.clock() < untilClock do
		if runId ~= id then
			if beacon.Parent then
				beacon:Destroy()
			end
			return
		end
		task.wait(0.25)
	end
	if runId ~= id then
		return
	end

	state = "Cutscene"
	local temp = {} -- dibersihkan kalau terjadi error
	local forceFields = {}
	local function cleanupTemp()
		for _, inst in temp do
			if inst.Parent then
				inst:Destroy()
			end
		end
		for _, ff in forceFields do
			if ff.Parent then
				ff:Destroy()
			end
		end
	end

	local ok, err = xpcall(function()
		local participants = nearbyPlayers(groundPos)
		for _, p in participants do
			local ff = Instance.new("ForceField")
			ff.Visible = false
			ff.Parent = p.Character
			table.insert(forceFields, ff)
			cutsceneEvent:FireClient(p, {
				cf = spawnCF,
				cam = camScale,
				intro = CONFIG.INTRO_TIME,
				dragon = CONFIG.DRAGON_TIME,
				rise = CONFIG.RISE_TIME,
			})
		end

		-- 1) layar gelap + teks pembuka (client)
		task.wait(CONFIG.INTRO_TIME)
		beacon:Destroy()

		-- 2) ledakan + portal
		explosion(spawnCF, fx)
		local portal, light, emitter = makePortal(spawnCF, portalSize, fx)
		table.insert(temp, portal)
		task.wait(0.9)

		-- 3) naga keluar duluan
		local dragon
		local dragonTemplate = getTemplate(CONFIG.DRAGON_TEMPLATE)
		if dragonTemplate then
			dragon = dragonTemplate:Clone()
			dragon.Name = "DragonAuraCutscene"
			prepareCosmetic(dragon, totalScale)
			table.insert(temp, dragon)
			local dEnd, dSize = bodyAlignedCF(dragon, spawnCF)
			local dStart = dEnd - Vector3.new(0, dSize.Y + 1, 0)
			dragon:PivotTo(dStart)
			dragon.Parent = workspace
			playTrack(dragon, CONFIG.ANIMATION_IDS.aura, true, Enum.AnimationPriority.Movement)

			local t0 = os.clock()
			while true do
				local t = math.min((os.clock() - t0) / CONFIG.DRAGON_TIME, 1)
				local eased = 1 - (1 - t) ^ 3
				local angle = eased * math.rad(300)
				local radius = math.sin(eased * math.pi) * 2.2 * camScale
				local offset = Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
				local cf = dStart:Lerp(dEnd, eased)
				dragon:PivotTo(CFrame.new(cf.Position + offset) * (cf.Rotation * CFrame.Angles(0, angle, 0)))
				if t >= 1 then
					break
				end
				task.wait()
			end
			dragon:PivotTo(dEnd)
		else
			task.wait(CONFIG.DRAGON_TIME)
		end

		-- 4) tubuh Avatar naik dari portal (model kosmetik, bukan monster asli)
		local avatar = template:Clone()
		avatar.Name = "AvatarOfEmptinessCutscene"
		prepareCosmetic(avatar, totalScale)
		table.insert(temp, avatar)
		local endCF, size = bodyAlignedCF(avatar, spawnCF)
		local startCF = endCF - Vector3.new(0, size.Y + 1, 0)
		avatar:PivotTo(startCF)
		avatar.Parent = workspace
		playTrack(avatar, CONFIG.ANIMATION_IDS.aura, true, Enum.AnimationPriority.Movement)
		playTrack(avatar, CONFIG.ANIMATION_IDS.idle, true, Enum.AnimationPriority.Idle)

		local r0 = os.clock()
		while true do
			local t = math.min((os.clock() - r0) / CONFIG.RISE_TIME, 1)
			local eased = 1 - (1 - t) ^ 3
			avatar:PivotTo(startCF:Lerp(endCF, eased))
			if t >= 1 then
				break
			end
			task.wait()
		end
		if dragon then
			dragon:Destroy()
		end

		-- 5) serangan naga aura
		task.wait(0.5)
		local attack = playTrack(avatar, CONFIG.ANIMATION_IDS.attack, false, Enum.AnimationPriority.Action)
		task.wait(2.2)
		if attack then
			attack:Stop(0.1)
		end

		-- portal menutup
		emitter.Enabled = false
		TweenService:Create(portal, TweenInfo.new(1.0, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Size = Vector3.new(0.2, 0.5, 0.5),
			Transparency = 1,
		}):Play()
		TweenService:Create(light, TweenInfo.new(1.0), { Brightness = 0 }):Play()
		Debris:AddItem(portal, 1.2)

		-- 6) ganti model kosmetik dengan monster liar asli
		local boss, spawnErr = MonsterService.SpawnWildAt(CONFIG.MONSTER_ID, groundPos, CONFIG.TIER, biomeName)
		avatar:Destroy()
		if not boss then
			error("SpawnWildAt gagal: " .. tostring(spawnErr))
		end
		pcall(function()
			boss:PivotTo(CFrame.new(boss:GetPivot().Position) * spawnCF.Rotation)
		end)
		current.Boss = boss
		state = "Alive"
		watchBoss(boss, id)
		noticeEvent:FireAllClients("spawned", { biome = biomeName })
	end, debug.traceback)

	task.delay(4, function()
		for _, ff in forceFields do
			if ff.Parent then
				ff:Destroy()
			end
		end
	end)

	if not ok then
		warn("[AvatarEvent] Event gagal: " .. tostring(err))
		cleanupTemp()
		if beacon.Parent then
			beacon:Destroy()
		end
		finishEvent("error")
	end
end

---------------------------------------------------------------------
-- API publik
---------------------------------------------------------------------
function AvatarEventService.Start(opts)
	opts = opts or {}
	if not ready then
		return false, "Sistem event belum siap (MonsterService belum aktif)"
	end
	if state ~= "Idle" then
		return false, "Event sedang berjalan (" .. state .. ")"
	end
	local template = getTemplate(CONFIG.MONSTER_ID)
	if not template then
		return false, "Template " .. CONFIG.MONSTER_ID .. " tidak ada di ServerStorage.MonsterModels"
	end

	local biomeName = opts.biome
	if biomeName == nil or biomeName == "" or string.lower(tostring(biomeName)) == "random" then
		local list = biomeNames()
		if #list == 0 then
			return false, "Tidak ada biome yang valid"
		end
		biomeName = list[math.random(1, #list)]
	else
		local found
		for name in MonsterConfig.Biomes do
			if string.lower(name) == string.lower(tostring(biomeName)) then
				found = name
			end
		end
		if not found then
			return false, "Biome tidak dikenal: " .. tostring(biomeName)
		end
		biomeName = found
	end

	local countdown = tonumber(opts.countdown)
	if not countdown or countdown <= 0 then
		countdown = CONFIG.COUNTDOWN
	end

	runId += 1
	state = "Countdown"
	task.spawn(runEvent, runId, biomeName, countdown, template)
	return true, ("Event dimulai: Avatar of Emptiness bangkit di %s dalam %d detik"):format(biomeName, countdown)
end

function AvatarEventService.Cancel()
	if state == "Countdown" then
		runId += 1
		if current and current.Beacon and current.Beacon.Parent then
			current.Beacon:Destroy()
		end
		current = nil
		state = "Idle"
		noticeEvent:FireAllClients("cancel")
		scheduleNext()
		return true, "Countdown dibatalkan"
	elseif state == "Alive" then
		local boss = current and current.Boss
		if boss and boss.Parent then
			pcall(function()
				boss:Destroy()
			end)
		else
			finishEvent("gone")
		end
		return true, "Avatar of Emptiness dihapus dari dunia"
	elseif state == "Cutscene" then
		return false, "Cutscene sedang berjalan, tidak bisa dibatalkan"
	end
	return false, "Tidak ada event yang aktif"
end

function AvatarEventService.SetAuto(enabled)
	CONFIG.AUTO = enabled and true or false
	if CONFIG.AUTO and state == "Idle" then
		scheduleNext()
	end
	return CONFIG.AUTO
end

function AvatarEventService.Status()
	local info = { State = state, Auto = CONFIG.AUTO, Ready = ready }
	if current then
		info.Biome = current.Biome
		if state == "Countdown" then
			info.Remaining = math.max(0, current.EndsAt - workspace:GetServerTimeNow())
		end
	end
	if state == "Idle" and CONFIG.AUTO and nextEventAt then
		info.NextIn = math.max(0, nextEventAt - os.clock())
	end
	return info
end

function AvatarEventService.Init()
	if initialized then
		return
	end
	initialized = true

	cutsceneEvent = ReplicatedStorage:FindFirstChild("AvatarCutsceneEvent")
	if not cutsceneEvent then
		cutsceneEvent = Instance.new("RemoteEvent")
		cutsceneEvent.Name = "AvatarCutsceneEvent"
		cutsceneEvent.Parent = ReplicatedStorage
	end
	noticeEvent = ReplicatedStorage:FindFirstChild("AvatarEventNotice")
	if not noticeEvent then
		noticeEvent = Instance.new("RemoteEvent")
		noticeEvent.Name = "AvatarEventNotice"
		noticeEvent.Parent = ReplicatedStorage
	end

	-- API server-only untuk skrip lain / alat uji
	local api = ServerStorage:FindFirstChild("AvatarEventAPI")
	if not api then
		api = Instance.new("BindableFunction")
		api.Name = "AvatarEventAPI"
		api.Parent = ServerStorage
	end
	api.OnInvoke = function(action, arg)
		if action == "start" then
			return AvatarEventService.Start(arg)
		elseif action == "cancel" then
			return AvatarEventService.Cancel()
		elseif action == "status" then
			return AvatarEventService.Status()
		elseif action == "auto" then
			return AvatarEventService.SetAuto(arg)
		end
		return false, "aksi tidak dikenal"
	end

	-- ID animasi ikut dipasang sebagai atribut template supaya MonsterAnimator
	-- memakainya untuk Avatar yang menjadi monster asli.
	local tpl = getTemplate(CONFIG.MONSTER_ID)
	if tpl then
		for attr, key in { IdleAnimId = "idle", AttackAnimId = "attack", AuraAnimId = "aura" } do
			local id = CONFIG.ANIMATION_IDS[key]
			if validId(id) and tpl:GetAttribute(attr) == nil then
				tpl:SetAttribute(attr, id)
			end
		end
	end

	Players.PlayerAdded:Connect(function(p)
		task.wait(4)
		if state == "Countdown" and current and p.Parent then
			noticeEvent:FireClient(p, "countdown", {
				biome = current.Biome,
				endsAt = current.EndsAt,
				total = current.Total,
			})
		end
	end)

	task.spawn(function()
		while not workspace:FindFirstChild("WildMonsters") do
			task.wait(0.5)
		end
		ready = true
		scheduleNext()
		while true do
			task.wait(1)
			if
				CONFIG.AUTO
				and state == "Idle"
				and nextEventAt
				and os.clock() >= nextEventAt
				and #Players:GetPlayers() >= CONFIG.MIN_PLAYERS
			then
				local started, msg = AvatarEventService.Start({})
				if not started then
					warn("[AvatarEvent] " .. tostring(msg))
					scheduleNext()
				end
			end
		end
	end)
end

return AvatarEventService
