---------------------------------------------------------------------
-- MonsterAnimator
-- Animasi prosedural untuk semua model monster (rig Motor6D "Joint_*").
--  * Idle / jalan : kaki, sayap, lompat slime, shard glitch (otomatis per jenis rig)
--  * Serang       : MonsterAnimator.PlayAttack(model, targetPos, tint?) -> detik sampai "kena"
--  * Proyektil    : monster Role Ranged/Support menembak; digambar di client (remote MonsterFx)
--  * Kena hit     : otomatis saat HP berkurang
--  * Mati         : otomatis saat HP <= 0 (jatuh / meleleh / pecah, lalu memudar)
-- Berjalan di server; Transform Motor6D direplikasi ke semua klien.
-- Depan monster = sumbu -Z dari HumanoidRootPart.
---------------------------------------------------------------------
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MonsterAnimator = {}

local JOINT_PREFIX = "Joint_"

local FX_RANGE = 220          -- hanya pemain dalam jarak ini yang menerima efek proyektil
local PROJECTILE_SPEED = 70   -- studs / detik
local MAX_TRAVEL = 0.7        -- batas waktu terbang proyektil (detik)
local HIT_TIME = 0.28         -- durasi reaksi kena hit
local DEATH_FADE_FROM = 0.9   -- mulai memudar (detik sejak mati)
local DEATH_END = 1.9         -- selesai memudar (model dihapus Debris di 2 detik)

-- Dur : durasi total animasi serang (detik)
-- Hit : fraksi durasi saat serangan "kena" (damage/proyektil keluar)
local ATTACK = {
	quadruped = { Dur = 0.55, Hit = 0.42 },
	slime     = { Dur = 0.65, Hit = 0.50 },
	sprite    = { Dur = 0.60, Hit = 0.40 },
	glitch    = { Dur = 0.55, Hit = 0.45 },
	biped     = { Dur = 0.80, Hit = 0.60 }, -- penembak busur: tarik tali lalu lepas
	thanatos  = { Dur = 0.85, Hit = 0.52 }, -- reaper twin-scythe cleave
	generic   = { Dur = 0.45, Hit = 0.40 },
}

local HEAD_PARTS = { "Head", "Snout", "Tusk", "Nose", "Eye", "Ear" }

local fxRemote: RemoteEvent? = nil

-- [nama part] = daftar Motor6D yang menggerakkannya
local function collectMotors(model: Model)
	local map = {}
	for _, d in model:GetDescendants() do
		if d:IsA("Motor6D") and d.Name:sub(1, #JOINT_PREFIX) == JOINT_PREFIX and d.Part1 then
			local key = d.Part1.Name
			map[key] = map[key] or {}
			table.insert(map[key], d)
		end
	end
	return map
end

---------------------------------------------------------------------
-- Biped (goblin pemanah): 2 kaki "Leg" + lengan "ArmFront" & "ArmBack"
-- Bagian dikelompokkan per nama agar tiap grup bergerak dari pivot sendiri.
---------------------------------------------------------------------
local BIPED_HEAD = { Head = true, Hood = true, HoodPeak = true, Nose = true, Mouth = true, Tooth = true, Eye = true }
local BIPED_FRONT = { ArmFront = true, Bow = true, BowUpper = true, BowLower = true, BowString = true }
local BIPED_BACK = { ArmBack = true, ArrowHeld = true, ArrowHead = true }

local function buildBiped(rec)
	local map, s = rec.Map, rec.Scale
	local g = { Torso = {}, Head = {}, Tail = {}, Ears = {}, Front = {}, Back = {} }
	for name, list in map do
		if name ~= "Leg" then
			for _, m in list do
				local x = rec.C0[m].Position.X
				if BIPED_HEAD[name] then
					table.insert(g.Head, m)
				elseif name == "HoodTail" or name == "HoodTip" then
					table.insert(g.Tail, m)
				elseif name == "Ear" then
					table.insert(g.Ears, m)
				elseif BIPED_FRONT[name] then
					table.insert(g.Front, m)
				elseif BIPED_BACK[name] then
					table.insert(g.Back, m)
				elseif name == "Hand" then
					table.insert(x < 0 and g.Front or g.Back, m)
				else
					table.insert(g.Torso, m)
				end
			end
		end
	end
	rec.B = g

	-- Pivot (ruang HumanoidRootPart)
	rec.Pelvis = Vector3.new(0, rec.Hip[map.Leg[1]].Y, 0)
	local armF, armB = rec.C0[map.ArmFront[1]].Position, rec.C0[map.ArmBack[1]].Position
	rec.ShoulderF = Vector3.new(armF.X, armF.Y + 0.2 * s, 0)
	rec.ShoulderB = Vector3.new(armB.X, armB.Y + 0.2 * s, 0)

	local headJ = map.Head and map.Head[1]
	if headJ then
		local hp = rec.C0[headJ].Position
		rec.NeckB = Vector3.new(0, hp.Y - headJ.Part1.Size.Y / 2, hp.Z)
	else
		rec.NeckB = Vector3.new(0, 1 * s, 0)
	end

	local bowJ = map.Bow and map.Bow[1]
	if bowJ then
		local bp = rec.C0[bowJ].Position
		rec.BowUp = bp + Vector3.new(0, bowJ.Part1.Size.Y / 2, 0)
		rec.BowLow = bp - Vector3.new(0, bowJ.Part1.Size.Y / 2, 0)
	end

	local tailJ = map.HoodTail and map.HoodTail[1]
	if tailJ then
		local tp = rec.C0[tailJ].Position
		rec.TailPivot = Vector3.new(tp.X, tp.Y + 0.2 * s, tp.Z - tailJ.Part1.Size.Z / 2)
	else
		rec.TailPivot = rec.NeckB + Vector3.new(0, 1.2 * s, 0)
	end

	rec.EarList = {}
	for _, m in g.Ears do
		local p = rec.C0[m].Position
		local side = p.X >= 0 and 1 or -1
		table.insert(rec.EarList, { M = m, Pivot = Vector3.new(side * math.abs(p.X) * 0.55, p.Y, p.Z), Side = side })
	end
end

---------------------------------------------------------------------
-- Thanatos (Abyss World Boss): sayap ganda, sabit telekinetik,
-- ekor ular bersegmen, pusaran jiwa, halo & cincin filakteri.
---------------------------------------------------------------------
local function buildThanatos(rec)
	local map, s = rec.Map, rec.Scale
	local g = {
		Torso = {},
		LeftShoulder = {},
		RightShoulder = {},
		Head = {},
		Halo = {},
		Ring1 = {},
		Ring2 = {},
		LeftUpperWing = {},
		RightUpperWing = {},
		LeftMidWing = {},
		RightMidWing = {},
		LeftScythe = {},
		RightScythe = {},
		LeftOrbs = {},
		RightOrbs = {},
		Vortex = {},
		Wisps = {},
		TailTip = {},
	}

	local tailIndex = {}
	for i = 1, 10 do
		tailIndex["TailSeg_" .. i] = i
		tailIndex["TailPlate_" .. i] = i
		tailIndex["TailSpine_" .. i] = i
	end
	local tailBuckets = {}
	for i = 1, 10 do
		tailBuckets[i] = {}
	end

	for name, list in map do
		local m = list[1]
		if not m then
			continue
		end
		if name:sub(1, 16) == "PhylacteryRing_1" then
			table.insert(g.Ring1, m)
		elseif name:sub(1, 16) == "PhylacteryRing_2" then
			table.insert(g.Ring2, m)
		elseif name:sub(1, 11) == "EclipseHalo" or name:sub(1, 7) == "HaloRay" then
			table.insert(g.Halo, m)
		elseif name:sub(1, 12) == "LeftShoulder" then
			table.insert(g.LeftShoulder, m)
		elseif name:sub(1, 13) == "RightShoulder" then
			table.insert(g.RightShoulder, m)
		elseif name:sub(1, 13) == "LeftUpperWing" or name:sub(1, 11) == "LeftUpFeath" then
			table.insert(g.LeftUpperWing, m)
		elseif name:sub(1, 14) == "RightUpperWing" or name:sub(1, 12) == "RightUpFeath" then
			table.insert(g.RightUpperWing, m)
		elseif name:sub(1, 11) == "LeftMidWing" or name:sub(1, 12) == "LeftMidFeath" or name:sub(1, 12) == "LeftLowPlume" then
			table.insert(g.LeftMidWing, m)
		elseif name:sub(1, 12) == "RightMidWing" or name:sub(1, 13) == "RightMidFeath" or name:sub(1, 13) == "RightLowPlume" then
			table.insert(g.RightMidWing, m)
		elseif name:sub(1, 13) == "LeftTetherOrb" then
			table.insert(g.LeftOrbs, m)
		elseif name:sub(1, 14) == "RightTetherOrb" then
			table.insert(g.RightOrbs, m)
		elseif name:sub(1, 10) == "LeftScythe" then
			table.insert(g.LeftScythe, m)
		elseif name:sub(1, 11) == "RightScythe" then
			table.insert(g.RightScythe, m)
		elseif name:sub(1, 11) == "VortexOuter" or name:sub(1, 10) == "VortexRune" then
			table.insert(g.Vortex, m)
		elseif name:sub(1, 8) == "SoulWisp" then
			table.insert(g.Wisps, m)
		elseif name == "TailStinger" or name == "TailStingerGlow" then
			table.insert(g.TailTip, m)
		elseif tailIndex[name] then
			table.insert(tailBuckets[tailIndex[name]], m)
		elseif m.Part1 and m.Part1.Parent and m.Part1.Parent.Name == "Visage" then
			table.insert(g.Head, m)
		else
			table.insert(g.Torso, m)
		end
	end

	rec.T = g
	rec.TailBuckets = tailBuckets

	local function avgPos(prefix: string, count: number): Vector3
		local sum, n = Vector3.zero, 0
		for i = 1, count do
			local list = map[prefix .. i]
			if list and list[1] then
				sum += rec.C0[list[1]].Position
				n += 1
			end
		end
		return n > 0 and (sum / n) or Vector3.zero
	end

	local function ringAxis(prefix: string, i1: number, i2: number, center: Vector3, fallback: Vector3): Vector3
		local a = map[prefix .. i1] and map[prefix .. i1][1]
		local b = map[prefix .. i2] and map[prefix .. i2][1]
		if a and b then
			local v1 = rec.C0[a].Position - center
			local v2 = rec.C0[b].Position - center
			local cross = v1:Cross(v2)
			if cross.Magnitude > 1e-4 then
				return cross.Unit
			end
		end
		return fallback
	end

	local neckJ = map.NeckCarapace and map.NeckCarapace[1]
	rec.NeckB = neckJ and (rec.C0[neckJ].Position - Vector3.new(0, 0.35 * s, 0)) or Vector3.new(0, 1.1 * s, -0.2 * s)

	rec.HaloCenter = avgPos("EclipseHalo_", 14)
	rec.HaloAxis = ringAxis("EclipseHalo_", 1, 4, rec.HaloCenter, Vector3.new(0, -0.28, 0.96).Unit)

	rec.Ring1Center = avgPos("PhylacteryRing_1_", 8)
	rec.Ring1Axis = ringAxis("PhylacteryRing_1_", 1, 3, rec.Ring1Center, Vector3.new(0.4, 0.8, 0.4).Unit)
	rec.Ring2Center = avgPos("PhylacteryRing_2_", 8)
	rec.Ring2Axis = ringAxis("PhylacteryRing_2_", 1, 3, rec.Ring2Center, Vector3.new(-0.4, 0.8, 0.4).Unit)

	local lUp = map.LeftUpperWingArm1 and map.LeftUpperWingArm1[1]
	local rUp = map.RightUpperWingArm1 and map.RightUpperWingArm1[1]
	rec.LeftUpperPivot = lUp and Vector3.new(-1.1 * s, rec.C0[lUp].Position.Y - 0.15 * s, rec.C0[lUp].Position.Z - 0.15 * s) or Vector3.new(-1.1 * s, 1.3 * s, 1.0 * s)
	rec.RightUpperPivot = rUp and Vector3.new(1.1 * s, rec.C0[rUp].Position.Y - 0.15 * s, rec.C0[rUp].Position.Z - 0.15 * s) or Vector3.new(1.1 * s, 1.3 * s, 1.0 * s)

	local lMid = map.LeftMidWingArm and map.LeftMidWingArm[1]
	local rMid = map.RightMidWingArm and map.RightMidWingArm[1]
	rec.LeftMidPivot = lMid and Vector3.new(-1.0 * s, rec.C0[lMid].Position.Y, rec.C0[lMid].Position.Z) or Vector3.new(-1.0 * s, -0.1 * s, 1.4 * s)
	rec.RightMidPivot = rMid and Vector3.new(1.0 * s, rec.C0[rMid].Position.Y, rec.C0[rMid].Position.Z) or Vector3.new(1.0 * s, -0.1 * s, 1.4 * s)

	local lGem = map.LeftScythe_TelekinesisGem and map.LeftScythe_TelekinesisGem[1]
	local rGem = map.RightScythe_TelekinesisGem and map.RightScythe_TelekinesisGem[1]
	rec.LeftScythePivot = lGem and rec.C0[lGem].Position or Vector3.new(-3.45 * s, -0.35 * s, -0.25 * s)
	rec.RightScythePivot = rGem and rec.C0[rGem].Position or Vector3.new(3.45 * s, -0.35 * s, -0.25 * s)

	rec.VortexCenter = avgPos("VortexOuter_", 16)
end

local function classify(map)
	if map.Leg and #map.Leg == 2 and map.ArmFront and map.ArmBack then
		return "biped"
	end
	if map.Leg and #map.Leg >= 2 then
		return "quadruped"
	end
	if map.WingUpper then
		return "sprite"
	end
	if map.ShardA then
		return "glitch"
	end
	if map.Blob or map.CrownBase then
		return "slime"
	end
	if map.SoulCore and map.EclipseHalo_1 then
		return "thanatos"
	end
	if next(map) then
		return "generic"
	end
	return nil
end

-- Warna efek (proyektil / dampak) diambil dari bagian paling "bercahaya" milik monster
local function fxColorOf(model: Model): Color3
	for _, n in { "SoulCore", "Orb", "Core", "Body" } do
		local p = model:FindFirstChild(n, true)
		if p and p:IsA("BasePart") then
			return p.Color
		end
	end
	return Color3.fromRGB(255, 200, 80)
end

---------------------------------------------------------------------
-- Registry
---------------------------------------------------------------------
local rigs = {}
local recByModel = {}

---------------------------------------------------------------------
-- Rig R15 berbasis AnimationTrack (tanpa Motor6D "Joint_*").
-- Aktif untuk model dengan atribut "AttackAnimId" / "IdleAnimId" / "WalkAnimId" (mis. GoblinArcher R15,
-- AbyssHorror). Model butuh Humanoid R15 (+ Animator). ID harus animasi yang SUDAH DIPUBLIKASIKAN.
-- Khusus Studio: bila atribut kosong, dipakai KeyframeSequence dari ServerStorage.RBX_ANIMSAVES.<ModelKey>.
-- Opsional: atribut "IdleAnimId" & "WalkAnimId".
---------------------------------------------------------------------
local trackByModel = {}
local TRACK_ATTACK_DUR = 0.9  -- detik: lama animasi serang di game (klip asli ~6 dtk, dipercepat)
local TRACK_CLIP_SPAN = 3.0  -- detik pertama klip yang dipakai (tarik busur -> lepas)
local TRACK_ATTACK_HIT = 0.55 -- fraksi durasi saat panah dilepas

local KeyframeSequenceProvider = game:GetService("KeyframeSequenceProvider")
local ServerStorage = game:GetService("ServerStorage")
local registeredSequences = {} -- [KeyframeSequence] = id sementara

-- Cari KeyframeSequence hasil Animation Editor untuk model (nama berisi "attack" / "idle" / "walk")
local function findSavedSequence(modelKey: any, kind: string): KeyframeSequence?
	local saves = ServerStorage:FindFirstChild("RBX_ANIMSAVES")
	local folder = saves and type(modelKey) == "string" and saves:FindFirstChild(modelKey)
	if not folder then
		return nil
	end
	for _, d in folder:GetChildren() do
		if d:IsA("KeyframeSequence") and d.Name:lower():find(kind, 1, true) then
			return d
		end
	end
	return nil
end

-- ID animasi tiap jenis (Attack / Idle / Walk): atribut model lebih dulu. KHUSUS STUDIO, jika kosong dipakai
-- KeyframeSequence dari RBX_ANIMSAVES yang didaftarkan sementara (tidak ikut ke server live: di game live
-- animasi HARUS dipublikasikan lalu ID-nya dipasang sebagai atribut pada model).
local function resolveAnimIds(model: Model)
	local ids = {
		Attack = model:GetAttribute("AttackAnimId"),
		Idle = model:GetAttribute("IdleAnimId"),
		Walk = model:GetAttribute("WalkAnimId"),
		Aura = model:GetAttribute("AuraAnimId"), -- opsional: animasi efek yang loop terus (mis. naga aura)
	}
	if RunService:IsStudio() then
		for kind, key in { Attack = "attack", Idle = "idle", Walk = "walk", Aura = "aura" } do
			if type(ids[kind]) ~= "string" or ids[kind] == "" then
				local kfs = findSavedSequence(model:GetAttribute("ModelKey"), key)
				if kfs then
					local id = registeredSequences[kfs]
					if not id then
						local ok, result = pcall(function()
							return KeyframeSequenceProvider:RegisterKeyframeSequence(kfs)
						end)
						if ok and result then
							id = result
							registeredSequences[kfs] = id
						end
					end
					if id then
						ids[kind] = id
						model:SetAttribute("AnimSource", "Studio:RBX_ANIMSAVES")
					end
				end
			end
		end
	end
	return ids
end

local function loadTrack(animator: Animator, id: any, looped: boolean, priority: Enum.AnimationPriority)
	if type(id) ~= "string" or id == "" then
		return nil
	end
	local anim = Instance.new("Animation")
	anim.AnimationId = id
	local ok, track = pcall(function()
		return animator:LoadAnimation(anim)
	end)
	if not ok or not track then
		return nil
	end
	track.Looped = looped
	track.Priority = priority
	return track
end

local function attachTrackRig(model: Model)
	local ids = resolveAnimIds(model)
	if trackByModel[model] or not (ids.Attack or ids.Idle or ids.Walk or ids.Aura) then
		return
	end
	local hum = model:FindFirstChildOfClass("Humanoid")
	if not hum then -- RigType bebas (R6 dipakai model custom agar Humanoid mendeteksi lantai dengan HipHeight 0)
		return
	end
	local animator = hum:FindFirstChildOfClass("Animator")
	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = hum
	end
	local tr = {
		Model = model,
		Hum = hum,
		Attack = loadTrack(animator, ids.Attack, false, Enum.AnimationPriority.Action),
		Idle = loadTrack(animator, ids.Idle, true, Enum.AnimationPriority.Idle),
		Walk = loadTrack(animator, ids.Walk, true, Enum.AnimationPriority.Movement),
		Aura = loadTrack(animator, ids.Aura, true, Enum.AnimationPriority.Idle), -- sejajar idle; sequence aura hanya berisi pose bone aura
	}
	trackByModel[model] = tr
	if tr.Idle then
		tr.Idle:Play()
	end
	if tr.Aura then
		tr.Aura:Play()
	end

	local moving = false
	hum.Running:Connect(function(speed)
		if hum.Health <= 0 or not tr.Walk then
			return
		end
		local nowMoving = speed > 0.5
		if nowMoving then
			if not moving then
				tr.Walk:Play(0.15)
			end
			tr.Walk:AdjustSpeed(math.clamp(speed / 14, 0.5, 1.5))
		elseif moving then
			tr.Walk:Stop(0.15)
		end
		moving = nowMoving
	end)
	hum.Died:Connect(function()
		if tr.Idle then
			tr.Idle:Stop(0.1)
		end
		if tr.Walk then
			tr.Walk:Stop(0.1)
		end
		if tr.Aura then
			tr.Aura:Stop(0.1)
		end
	end)
	model.AncestryChanged:Connect(function(_, parent)
		if not parent then
			trackByModel[model] = nil
		end
	end)
end

local function attach(model: Model)
	if recByModel[model] then
		return
	end
	local hum = model:FindFirstChildOfClass("Humanoid")
	local root = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
	if not hum or not root or not root:IsA("BasePart") then
		return
	end
	local map = collectMotors(model)
	local kind = classify(map)
	if not kind then
		attachTrackRig(model)
		return
	end

	-- Urutkan kaki (depan->belakang, kiri->kanan) untuk pola langkah diagonal
	if map.Leg then
		table.sort(map.Leg, function(a, b)
			local pa, pb = a.C0.Position, b.C0.Position
			if math.abs(pa.Z - pb.Z) > 1e-3 then
				return pa.Z < pb.Z
			end
			return pa.X < pb.X
		end)
	end

	local rec = {
		Model = model,
		Root = root :: BasePart,
		Hum = hum,
		Map = map,
		Kind = kind,
		Phase = math.random() * math.pi * 2,
		Seed = math.random() * math.pi * 2,
		Side = math.random() < 0.5 and -1 or 1,
		Dead = false,
		Scale = model:GetScale() / (model:GetAttribute("BaseScale") or 1),
		FxColor = fxColorOf(model),
		C0 = {},
		C0Inv = {},
		Hip = {},
		Parts = {},
	}

	for _, list in map do
		for _, m in list do
			rec.C0[m] = m.C0
			rec.C0Inv[m] = m.C0:Inverse()
		end
	end
	-- Pivot pinggul kaki (ujung atas kaki) dan leher (ujung depan badan)
	if map.Leg then
		for _, m in map.Leg do
			rec.Hip[m] = m.C0.Position + Vector3.new(0, m.Part1.Size.Y / 2, 0)
		end
	end
	local bodyJ = map.Body and map.Body[1]
	local headJ = map.Head and map.Head[1]
	if bodyJ and headJ then
		rec.Neck = Vector3.new(0, headJ.C0.Y, bodyJ.C0.Z - bodyJ.Part1.Size.Z / 2)
	end
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			table.insert(rec.Parts, { Part = d, Base = d.Transparency })
		end
	end

	-- Reaksi kena hit: HP turun tapi belum mati
	local lastHealth = hum.Health
	hum.HealthChanged:Connect(function(h)
		if h < lastHealth and h > 0 then
			rec.HitAt = os.clock()
		end
		lastHealth = h
	end)

	if kind == "biped" then
		buildBiped(rec)
	elseif kind == "thanatos" then
		buildThanatos(rec)
	end
	model:SetAttribute("IsProceduralRig", true)
	recByModel[model] = rec
	table.insert(rigs, rec)
end

local function detach(rec)
	recByModel[rec.Model] = nil
	for i, r in rigs do
		if r == rec then
			rigs[i] = rigs[#rigs]
			rigs[#rigs] = nil
			break
		end
	end
end

local function setAll(rec, cf: CFrame)
	for _, list in rec.Map do
		for _, m in list do
			m.Transform = cf
		end
	end
end

---------------------------------------------------------------------
-- Animasi dasar per jenis rig (idle / jalan)
---------------------------------------------------------------------
local function updateQuadruped(rec, dt: number, t: number, move: number, speed: number)
	rec.Phase += dt * (1.5 + speed * 0.8)
	local p, seed = rec.Phase, rec.Seed
	local map = rec.Map

	-- Kuda-kuda diagonal (kaki depan-kiri + belakang-kanan bergantian)
	local amp = 0.55 * move
	for i, m in map.Leg do
		local diag = ((math.ceil(i / 2) + (i - 1)) % 2) * math.pi
		local s = math.sin(p + diag)
		m.Transform = CFrame.new(0, math.max(0, s) * 0.08 * move, 0)
			* CFrame.Angles(s * amp, 0, 0)
	end

	-- Badan mengap naik-turun + napas saat diam
	local bob = math.sin(p * 2) * 0.05 * move + math.sin(t * 1.6 + seed) * 0.03 * (1 - move)
	for _, name in { "Body", "Back", "Stripe", "Snout", "Tusk", "Nose" } do
		local list = map[name]
		if list then
			for _, m in list do
				m.Transform = CFrame.new(0, bob, 0)
			end
		end
	end

	-- Kepala ikut mengangguk
	local head = map.Head
	if head then
		for _, m in head do
			m.Transform = CFrame.new(0, bob * 0.6, 0)
				* CFrame.Angles(
					math.sin(p * 2) * 0.05 * move + math.sin(t * 1.3 + seed) * 0.05 * (1 - move),
					0,
					0
				)
		end
	end

	-- Ekor mengibas
	local tail = map.Tail
	if tail then
		for _, m in tail do
			m.Transform = CFrame.Angles(0, math.sin(t * (3 + 4 * move) + seed) * (0.25 + 0.15 * move), 0)
		end
	end

	-- Telinga berkedut
	local ears = map.Ear
	if ears then
		for i, m in ears do
			m.Transform = CFrame.Angles(0, 0, math.sin(t * 2.2 + seed + i) * 0.08)
		end
	end
end

local function updateSlime(rec, dt: number, t: number, move: number)
	rec.Phase += dt * (2.2 + 5 * move)
	local s = math.sin(rec.Phase)
	local hop = math.max(0, s) * (0.2 + 0.55 * move)
	local squash = math.max(0, -s) * 0.22
	local y = hop - squash
	local map = rec.Map

	local body = map.Body
	if body then
		for _, m in body do
			m.Transform = CFrame.new(0, y, 0)
				* CFrame.Angles(0, math.sin(rec.Phase * 0.5 + rec.Seed) * 0.08, 0)
		end
	end
	local blob = map.Blob
	if blob then
		for _, m in blob do
			m.Transform = CFrame.new(0, y * 0.55 + math.sin(t * 2 + rec.Seed) * 0.04, 0)
		end
	end
	-- Wajah & mahkota menempel pada badan
	for _, name in { "Eye", "Mouth", "CrownBase", "CrownSpike" } do
		local list = map[name]
		if list then
			for _, m in list do
				m.Transform = CFrame.new(0, y, 0)
			end
		end
	end
	-- Pupil melirik saat santai
	local pupils = map.Pupil
	if pupils then
		for i, m in pupils do
			m.Transform = CFrame.new(0, y, 0)
				* CFrame.new(math.sin(t * 0.7 + rec.Seed + i) * 0.06 * (1 - move), 0, 0)
		end
	end
end

local function updateSprite(rec, dt: number, t: number, move: number)
	rec.Phase += dt * (8 + 9 * move)
	local map = rec.Map
	local flap = math.sin(rec.Phase) * (0.55 + 0.25 * move)
	local flap2 = math.sin(rec.Phase + 0.9) * (0.45 + 0.2 * move)

	local upper = map.WingUpper
	if upper then
		for _, m in upper do
			local side = m.C0.Position.X >= 0 and 1 or -1
			m.Transform = CFrame.Angles(0, 0, side * flap)
		end
	end
	local lower = map.WingLower
	if lower then
		for _, m in lower do
			local side = m.C0.Position.X >= 0 and 1 or -1
			m.Transform = CFrame.Angles(0, 0, side * flap2)
		end
	end

	local bob = math.sin(t * 2.4 + rec.Seed) * 0.12
	for _, name in { "Orb", "Eye" } do
		local list = map[name]
		if list then
			for _, m in list do
				m.Transform = CFrame.new(0, bob, 0)
			end
		end
	end
	local core = map.Core
	if core then
		for _, m in core do
			m.Transform = CFrame.new(0, -bob * 0.6, 0)
				* CFrame.Angles(0, (t * 1.4) % (2 * math.pi), 0)
		end
	end
	local antenna = map.Antenna
	if antenna then
		for _, m in antenna do
			m.Transform = CFrame.Angles(math.sin(t * 2.2 + rec.Seed) * 0.12, 0, 0)
		end
	end
	local tip = map.AntennaTip
	if tip then
		for _, m in tip do
			m.Transform = CFrame.new(0, math.sin(t * 2.2 + rec.Seed) * 0.1, 0)
		end
	end
end

local function updateGlitch(rec, dt: number, t: number, move: number)
	local map = rec.Map
	local spin = 1 + move * 1.5
	local rates = { ShardA = 1.6, ShardB = -1.3, ShardC = 2.1 }
	for name, rate in rates do
		local list = map[name]
		if list then
			for i, m in list do
				m.Transform = CFrame.new(0, math.sin(t * 2 + i + rec.Seed) * 0.08, 0)
					* CFrame.Angles(0, (t * rate * spin + rec.Seed) % (2 * math.pi), 0)
			end
		end
	end
	local slabA = map.SlabA
	if slabA then
		for _, m in slabA do
			m.Transform = CFrame.Angles(0, 0, math.sin(t * 0.7 + rec.Seed) * 0.15)
		end
	end
	local slabB = map.SlabB
	if slabB then
		for _, m in slabB do
			m.Transform = CFrame.Angles(0, 0, math.sin(t * 0.7 + rec.Seed + math.pi) * 0.15)
		end
	end
	local core = map.Core
	if core then
		for _, m in core do
			m.Transform = CFrame.new(0, math.sin(t * 3 + rec.Seed) * 0.06, 0)
				* CFrame.Angles(0, (t * 1.2 * spin) % (2 * math.pi), 0)
		end
	end
	-- Mata "glitch" berkedip acak
	local eyes = map.Eye
	if eyes then
		for i, m in eyes do
			local jitter = math.sin(t * 11 + i * 5 + rec.Seed) > 0.92 and 0.12 or 0
			m.Transform = CFrame.new(jitter, 0, 0)
		end
	end
	local shell = map.Shell
	if shell then
		for _, m in shell do
			m.Transform = CFrame.Angles(0, math.sin(t * 0.5 + rec.Seed) * 0.06, 0)
		end
	end
end

local function updateGeneric(rec, dt: number, t: number)
	local bob = math.sin(t * 2 + rec.Seed) * 0.08
	for _, list in rec.Map do
		for _, m in list do
			m.Transform = CFrame.new(0, bob, 0)
		end
	end
end

---------------------------------------------------------------------
-- Lapisan animasi (serang / kena hit / mati)
-- Semua pose dinyatakan dalam ruang HumanoidRootPart lalu diubah ke
-- ruang sendi:  Transform' = C0^-1 * X * C0 * Transform
-- (pose yang dipasang belakangan berlaku "di luar" pose sebelumnya)
---------------------------------------------------------------------
local function clamp01(x: number): number
	return math.clamp(x, 0, 1)
end

local function smooth(x: number): number
	x = clamp01(x)
	return x * x * (3 - 2 * x)
end

local function about(pivot: Vector3, rot: CFrame): CFrame
	return CFrame.new(pivot) * rot * CFrame.new(-pivot)
end

local function applyX(rec, m: Motor6D, x: CFrame)
	m.Transform = (rec.C0Inv[m] * x * rec.C0[m]) * m.Transform
end

local function applyAll(rec, x: CFrame)
	for _, list in rec.Map do
		for _, m in list do
			applyX(rec, m, x)
		end
	end
end

local function setList(rec, list, x: CFrame)
	for _, m in list do
		m.Transform = rec.C0Inv[m] * x * rec.C0[m]
	end
end

local function applyList(rec, list, x: CFrame)
	for _, m in list do
		applyX(rec, m, x)
	end
end

local function updateThanatos(rec, dt: number, t: number, move: number, speed: number)
	rec.Phase += dt * (2.6 + speed * 0.35)
	local p, seed, s, T = rec.Phase, rec.Seed, rec.Scale, rec.T
	local idle = 1 - move

	-- Melayang anggun + condong maju saat bergerak
	local hoverY = (math.sin(t * 2.1 + seed) * 0.22 + math.sin(p) * 0.08 * move) * s
	local pitch = -0.14 * move + math.sin(t * 1.5 + seed) * 0.035 * idle
	local roll = math.sin(t * 1.2 + seed) * 0.035
	local torsoX = CFrame.new(0, hoverY, 0) * CFrame.Angles(pitch, 0, roll)

	setList(rec, T.Torso, torsoX)

	-- Pelindung bahu bernapas perlahan
	local shFlair = math.sin(t * 2.1 + seed + 0.5) * 0.04
	setList(rec, T.LeftShoulder, torsoX * CFrame.Angles(0, 0, -shFlair))
	setList(rec, T.RightShoulder, torsoX * CFrame.Angles(0, 0, shFlair))

	-- Kepala menoleh mengamati + mengangguk pelan
	local lookY = math.sin(t * 0.65 + seed) * 0.24 * idle
	local nodX = -pitch * 0.45 + math.sin(t * 1.8 + seed) * 0.04
	local headX = torsoX * about(rec.NeckB, CFrame.Angles(nodX, lookY, 0))
	setList(rec, T.Head, headX)

	-- Eclipse Halo berputar terus di belakang kepala
	local haloSpin = (t * 0.85 + seed) % (2 * math.pi)
	setList(rec, T.Halo, headX * about(rec.HaloCenter, CFrame.fromAxisAngle(rec.HaloAxis, haloSpin)))

	-- Dua cincin Phylactery berputar berlawanan arah mengelilingi SoulCore
	local r1Spin = (t * 2.1 + seed) % (2 * math.pi)
	local r2Spin = (-t * 1.7 + seed) % (2 * math.pi)
	setList(rec, T.Ring1, torsoX * about(rec.Ring1Center, CFrame.fromAxisAngle(rec.Ring1Axis, r1Spin)))
	setList(rec, T.Ring2, torsoX * about(rec.Ring2Center, CFrame.fromAxisAngle(rec.Ring2Axis, r2Spin)))

	-- Sayap ganda mengepak bergelombang (sayap tengah tertinggal fase dari sayap atas)
	local wingRate = t * (3.2 + 2.4 * move) + seed
	local flapUp = math.sin(wingRate) * (0.24 + 0.16 * move)
	local flapMid = math.sin(wingRate - 0.65) * (0.28 + 0.18 * move)
	setList(rec, T.LeftUpperWing, torsoX * about(rec.LeftUpperPivot, CFrame.Angles(0, -flapUp * 0.35, -flapUp)))
	setList(rec, T.RightUpperWing, torsoX * about(rec.RightUpperPivot, CFrame.Angles(0, flapUp * 0.35, flapUp)))
	setList(rec, T.LeftMidWing, torsoX * about(rec.LeftMidPivot, CFrame.Angles(0, -flapMid * 0.3, -flapMid)))
	setList(rec, T.RightMidWing, torsoX * about(rec.RightMidPivot, CFrame.Angles(0, flapMid * 0.3, flapMid)))

	-- Sabit kembar melayang telekinetik di kiri & kanan
	local scFloatL = math.sin(t * 2.4 + seed) * 0.16 * s
	local scFloatR = math.sin(t * 2.4 + seed + 1.4) * 0.16 * s
	local scTilt = -0.22 * move + math.sin(t * 1.9 + seed) * 0.06
	local lScytheX = CFrame.new(0, hoverY * 0.75 + scFloatL, 0.15 * s * move)
		* about(rec.LeftScythePivot, CFrame.Angles(scTilt, 0.08, -0.05))
	local rScytheX = CFrame.new(0, hoverY * 0.75 + scFloatR, 0.15 * s * move)
		* about(rec.RightScythePivot, CFrame.Angles(scTilt, -0.08, 0.05))
	setList(rec, T.LeftScythe, lScytheX)
	setList(rec, T.RightScythe, rScytheX)

	for i, m in T.LeftOrbs do
		local w = math.sin(t * 3.5 + i * 0.9 + seed) * 0.08 * s
		m.Transform = rec.C0Inv[m] * CFrame.new(0, hoverY * 0.85 + w, 0) * rec.C0[m]
	end
	for i, m in T.RightOrbs do
		local w = math.sin(t * 3.5 + i * 0.9 + seed + 1.2) * 0.08 * s
		m.Transform = rec.C0Inv[m] * CFrame.new(0, hoverY * 0.85 + w, 0) * rec.C0[m]
	end

	-- Ekor ular melata dengan gelombang sinus dari pangkal (seg 10) ke ujung penyengat (seg 1)
	local tailFreq = t * (3.0 + 3.5 * move) + seed
	local tipX = torsoX
	for i = 10, 1, -1 do
		local dist = (11 - i) / 10
		local waveX = math.sin(tailFreq - dist * 3.2) * (0.14 + 0.14 * move) * dist * s
		local waveY = math.cos(tailFreq * 0.8 - dist * 2.6) * 0.08 * dist * s
		local segX = CFrame.new(waveX, hoverY * (1 - dist * 0.65) + waveY, 0.2 * s * move * dist)
		setList(rec, rec.TailBuckets[i], segX)
		if i == 1 then
			tipX = segX
		end
	end
	setList(rec, T.TailTip, tipX)

	-- Pusaran rune di dasar ekor berputar & SoulWisp mengorbit naik-turun
	local vortexSpin = (t * (1.4 + 1.6 * move) + seed) % (2 * math.pi)
	local vortexX = about(rec.VortexCenter, CFrame.Angles(0, vortexSpin, 0))
	setList(rec, T.Vortex, vortexX)

	for i, m in T.Wisps do
		local wispOrb = (t * 1.9 + i * 0.785 + seed) % (2 * math.pi)
		local wispBob = math.sin(t * 3.1 + i * 1.1 + seed) * 0.18 * s
		local wx = CFrame.new(0, wispBob, 0) * about(rec.VortexCenter, CFrame.Angles(0, wispOrb, 0))
		m.Transform = rec.C0Inv[m] * wx * rec.C0[m]
	end
end

local function attackThanatos(rec, wind: number, strike: number)
	local s, T = rec.Scale, rec.T

	-- Tubuh terangkat lalu menerjang maju saat menebas
	local body = CFrame.new(0, (0.35 * wind - 0.15 * strike) * s, (0.65 * wind - 1.55 * strike) * s)
		* CFrame.Angles(0.18 * wind - 0.26 * strike, 0, 0)
	applyAll(rec, body)

	-- Sayap membentang lebar saat ancang-ancang, menghempas maju saat menebas
	local wingAngle = -0.45 * wind + 0.55 * strike
	applyList(rec, T.LeftUpperWing, about(body * rec.LeftUpperPivot, CFrame.Angles(0, wingAngle * 0.3, wingAngle)))
	applyList(rec, T.RightUpperWing, about(body * rec.RightUpperPivot, CFrame.Angles(0, -wingAngle * 0.3, -wingAngle)))
	applyList(rec, T.LeftMidWing, about(body * rec.LeftMidPivot, CFrame.Angles(0, wingAngle * 0.25, wingAngle * 0.85)))
	applyList(rec, T.RightMidWing, about(body * rec.RightMidPivot, CFrame.Angles(0, -wingAngle * 0.25, -wingAngle * 0.85)))

	-- Sabit kembar terangkat tinggi lalu menebas menyilang ke depan target
	local lPivot = body * rec.LeftScythePivot
	local rPivot = body * rec.RightScythePivot
	local lSlash = CFrame.new((-0.55 * wind + 0.95 * strike) * s, (0.85 * wind - 0.45 * strike) * s, (0.6 * wind - 1.85 * strike) * s)
		* about(lPivot, CFrame.Angles(1.15 * wind - 1.45 * strike, -0.35 * wind + 0.55 * strike, -0.35 * wind + 0.4 * strike))
	local rSlash = CFrame.new((0.55 * wind - 0.95 * strike) * s, (0.85 * wind - 0.45 * strike) * s, (0.6 * wind - 1.85 * strike) * s)
		* about(rPivot, CFrame.Angles(1.15 * wind - 1.45 * strike, 0.35 * wind - 0.55 * strike, 0.35 * wind - 0.4 * strike))
	applyList(rec, T.LeftScythe, lSlash)
	applyList(rec, T.RightScythe, rSlash)
end

-- Idle: napas, kepala celingak-celinguk, ujung tudung & telinga bergoyang.
-- Jalan: kaki bergantian dari pinggul, badan naik-turun & condong, lengan mengayun.
local function updateBiped(rec, dt: number, t: number, move: number, speed: number)
	rec.Phase += dt * (2.2 + speed * 0.6)
	local p, seed, s, B = rec.Phase, rec.Seed, rec.Scale, rec.B
	local step = math.sin(p)
	local breathe = math.sin(t * 1.8 + seed)
	local idle = 1 - move

	local bob = (math.abs(math.cos(p)) * 0.1 * move + breathe * 0.025 * idle) * s
	local torso = CFrame.new(0, bob, 0)
		* about(rec.Pelvis, CFrame.Angles(-0.07 * move + breathe * 0.015 * idle, 0, step * 0.05 * move))
	setList(rec, B.Torso, torso)

	local look = math.sin(t * 0.6 + seed) * 0.35 * idle
	local nod = math.sin(p * 2) * 0.04 * move
	local headX = torso * about(rec.NeckB, CFrame.Angles(nod, look, 0))
	setList(rec, B.Head, headX)

	local tailX = headX
		* about(
			rec.TailPivot,
			CFrame.Angles(math.sin(t * 3.2 + seed) * 0.1 + math.sin(p * 2) * 0.18 * move, 0, 0)
		)
	setList(rec, B.Tail, tailX)

	for _, e in rec.EarList do
		local x = headX * about(e.Pivot, CFrame.Angles(0, 0, e.Side * math.sin(t * 2.4 + seed + e.Side) * 0.12))
		e.M.Transform = rec.C0Inv[e.M] * x * rec.C0[e.M]
	end

	-- Lengan depan memegang busur (ayun kecil), lengan belakang mengayun lebih lebar
	setList(rec, B.Front, torso * about(rec.ShoulderF, CFrame.Angles(-step * 0.1 * move + breathe * 0.02, 0, 0)))
	setList(
		rec,
		B.Back,
		torso * about(rec.ShoulderB, CFrame.Angles(step * 0.55 * move + math.sin(t * 1.8 + seed + 1) * 0.03, 0, 0))
	)

	-- Kaki bergantian, berputar dari pinggul (ujung atas kaki)
	for i, m in rec.Map.Leg do
		local sv = math.sin(p + ((i == 1) and 0 or math.pi))
		local h = m.Part1.Size.Y / 2
		m.Transform = CFrame.new(0, math.max(0, sv) * 0.1 * s * move, 0)
			* CFrame.new(0, h, 0)
			* CFrame.Angles(sv * 0.7 * move, 0, 0)
			* CFrame.new(0, -h, 0)
	end
end

-- Serang (busur): wind = menarik tali, strike = melepas tembakan (puncak di momen "kena")
local function attackBiped(rec, wind: number, strike: number)
	local s, B = rec.Scale, rec.B

	-- Badan merunduk sambil menarik, tersentak ke belakang saat melepas
	local torso = CFrame.new(0, -0.12 * s * wind, (0.1 * wind + 0.28 * strike) * s)
		* about(rec.Pelvis, CFrame.Angles(0.1 * wind + 0.12 * strike, 0, 0))
	applyList(rec, B.Torso, torso)

	local headX = torso * about(rec.NeckB, CFrame.Angles(0.12 * wind - 0.1 * strike, -0.12 * wind, 0))
	applyList(rec, B.Head, headX)
	applyList(rec, B.Tail, headX)
	for _, e in rec.EarList do
		applyX(rec, e.M, headX)
	end

	-- Busur melengkung saat ditarik (pose dalam, dipasang sebelum pose lengan)
	if rec.BowUp then
		local up, low = rec.Map.BowUpper, rec.Map.BowLower
		if up then
			applyList(rec, up, about(rec.BowUp, CFrame.Angles(0.28 * wind - 0.12 * strike, 0, 0)))
		end
		if low then
			applyList(rec, low, about(rec.BowLow, CFrame.Angles(-0.28 * wind + 0.12 * strike, 0, 0)))
		end
	end
	local str = rec.Map.BowString
	if str then
		applyList(rec, str, CFrame.new(0, 0, (0.32 * wind - 0.2 * strike) * s))
	end
	applyList(rec, B.Front, torso * about(rec.ShoulderF, CFrame.Angles(0.18 * wind - 0.1 * strike, 0, 0)))

	-- Anak panah melesat maju saat dilepas
	for _, name in { "ArrowHeld", "ArrowHead" } do
		local list = rec.Map[name]
		if list then
			applyList(rec, list, CFrame.new(0, 0, -3.2 * s * strike))
		end
	end
	-- Tangan belakang menarik tali ke dekat dagu
	applyList(
		rec,
		B.Back,
		torso
			* CFrame.new(0, 0, (0.45 * wind - 0.15 * strike) * s)
			* about(rec.ShoulderB, CFrame.Angles(0.05 * wind, 0.7 * wind, 0))
	)

	-- Kuda-kuda: kaki kiri maju, kaki kanan mundur
	for i, m in rec.Map.Leg do
		local ang = ((i == 1) and 0.3 or -0.3) * wind
		applyX(rec, m, about(rec.Hip[m], CFrame.Angles(ang, 0, 0)))
	end
end

local function applyNamed(rec, names: { string }, x: CFrame)
	for _, name in names do
		local list = rec.Map[name]
		if list then
			for _, m in list do
				applyX(rec, m, x)
			end
		end
	end
end

-- wind  : menarik diri ke belakang (naik sampai ~70% persiapan, lalu dilepas)
-- strike: menghantam ke depan (naik cepat tepat saat "kena", lalu pulih)
local function curves(u: number, hitU: number): (number, number)
	local windEnd = hitU * 0.7
	local wind = 0
	if u < windEnd then
		wind = smooth(u / windEnd)
	elseif u < hitU then
		local p = (u - windEnd) / (hitU - windEnd)
		wind = 1 - p * p
	end

	local strike = 0
	local strikeStart = hitU * 0.5
	if u >= hitU then
		strike = 1 - smooth((u - hitU) / (1 - hitU))
	elseif u > strikeStart then
		local p = (u - strikeStart) / (hitU - strikeStart)
		strike = p * p
	end
	return wind, strike
end

local function attackQuadruped(rec, wind: number, strike: number)
	local s = rec.Scale
	-- Badan merunduk lalu menerjang
	local body = CFrame.new(0, (-0.25 * wind + 0.1 * strike) * s, (0.5 * wind - 1.5 * strike) * s)
		* CFrame.Angles(0.15 * wind - 0.2 * strike, 0, 0)
	applyAll(rec, body)

	-- Kepala menyodok/menggigit (pivot di leher, ikut posisi badan)
	if rec.Neck then
		local neck = body * rec.Neck
		local head = about(neck, CFrame.Angles(0.35 * wind - 0.55 * strike, 0, 0))
			* CFrame.new(0, 0, -0.5 * s * strike)
		applyNamed(rec, HEAD_PARTS, head)
	end

	-- Kaki depan menjangkau, kaki belakang mendorong
	local legs = rec.Map.Leg
	if legs then
		for i, m in legs do
			local ang = (i <= 2) and (-0.35 * wind + 0.7 * strike) or (0.3 * wind - 0.45 * strike)
			applyX(rec, m, about(body * rec.Hip[m], CFrame.Angles(ang, 0, 0)))
		end
	end
end

local function attackSlime(rec, wind: number, strike: number, u: number, hitU: number)
	local s = rec.Scale
	local ranged = rec.Atk ~= nil and rec.Atk.Ranged
	-- Melompat membentuk busur lalu mendarat tepat saat "kena"
	local hop = (u < hitU) and math.sin(clamp01(u / hitU) * math.pi) or 0
	local forward = ranged and 0.45 or 1.8
	local x = CFrame.new(
		0,
		(-0.45 * wind + (ranged and 0.25 or 0.9) * hop) * s,
		(0.35 * wind - forward * strike) * s
	) * CFrame.Angles(0.2 * wind - (ranged and 0.12 or 0.3) * strike, 0, 0)
	applyAll(rec, x)
end

local function attackSprite(rec, wind: number, strike: number, t: number)
	local s = rec.Scale
	local x = CFrame.new(0, 0.15 * wind * s, (0.8 * wind - 0.7 * strike) * s)
		* CFrame.Angles(0.25 * wind - 0.3 * strike, 0, 0)
	applyAll(rec, x)

	-- Sayap mengepak liar & inti berputar saat menembak
	local frenzy = wind + strike
	for _, name in { "WingUpper", "WingLower" } do
		local list = rec.Map[name]
		if list then
			for _, m in list do
				local c0pos = rec.C0[m].Position
				local side = (c0pos.X >= 0) and 1 or -1
				applyX(rec, m, about(x * c0pos, CFrame.Angles(0, 0, side * 0.6 * math.sin(t * 45) * frenzy)))
			end
		end
	end
	local core = rec.Map.Core
	if core then
		for _, m in core do
			applyX(rec, m, about(x.Position, CFrame.Angles(0, t * 14 * frenzy, 0)))
		end
	end
end

local function attackGlitch(rec, wind: number, strike: number, t: number)
	local s = rec.Scale
	applyAll(rec, CFrame.new(0, 0, (0.4 * wind - 1.1 * strike) * s))

	-- Shard menyembur keluar, lempengan menjepit
	for _, name in { "ShardA", "ShardB", "ShardC" } do
		local list = rec.Map[name]
		if list then
			for _, m in list do
				local dir = rec.C0[m].Position
				if dir.Magnitude > 0.01 then
					applyX(rec, m, CFrame.new(dir.Unit * (-0.3 * wind + 1.3 * strike) * s))
				end
			end
		end
	end
	applyNamed(rec, { "SlabA" }, CFrame.new(0, -0.55 * strike * s, 0))
	applyNamed(rec, { "SlabB" }, CFrame.new(0, 0.55 * strike * s, 0))

	-- Getaran glitch
	local jitter = (wind + strike) * 0.07 * s
	for _, list in rec.Map do
		for _, m in list do
			local p = rec.C0[m].Position
			local sd = p.X * 7.3 + p.Y * 3.1 + p.Z * 5.7
			applyX(rec, m, CFrame.new(math.sin(t * 53 + sd) * jitter, math.sin(t * 47 + sd * 2) * jitter, 0))
		end
	end
end

local function poseAttack(rec, wind: number, strike: number, u: number, hitU: number, t: number)
	local kind = rec.Kind
	if kind == "quadruped" then
		attackQuadruped(rec, wind, strike)
	elseif kind == "slime" then
		attackSlime(rec, wind, strike, u, hitU)
	elseif kind == "sprite" then
		attackSprite(rec, wind, strike, t)
	elseif kind == "glitch" then
		attackGlitch(rec, wind, strike, t)
	elseif kind == "biped" then
		attackBiped(rec, wind, strike)
	elseif kind == "thanatos" then
		attackThanatos(rec, wind, strike)
	else
		applyAll(rec, CFrame.new(0, 0, (0.3 * wind - 0.9 * strike) * rec.Scale))
	end
end

local function poseHit(rec, k: number)
	local s = rec.Scale
	applyAll(rec, CFrame.new(0, 0.05 * s * k, 0.45 * s * k) * CFrame.Angles(0.2 * k, 0, 0.07 * k * rec.Side))
end

local SCATTER = { "ShardA", "ShardB", "ShardC", "SlabA", "SlabB" }

local function poseDeath(rec, d: number)
	local s = rec.Scale
	local p = smooth(d / 0.7)
	local kind = rec.Kind
	local x
	if kind == "slime" then
		x = CFrame.new(0, -1.3 * s * p, 0) -- meleleh masuk tanah
	elseif kind == "sprite" then
		x = CFrame.new(0, -1.4 * s * p, 0) * CFrame.Angles(0.8 * p, 3 * p, 0.5 * p) -- berputar jatuh
	elseif kind == "glitch" then
		x = CFrame.Angles(0, 5 * p, 0)
	elseif kind == "thanatos" then
		x = CFrame.new(0, -1.6 * s * p, 0) * CFrame.Angles(0.35 * p, 2.2 * p, rec.Side * 0.45 * p)
	else
		x = CFrame.new(0, -0.25 * s * p, 0) * CFrame.Angles(0, 0, rec.Side * 1.4 * p) -- roboh ke samping
	end
	applyAll(rec, x)

	if kind == "glitch" then -- pecah berhamburan
		for _, name in SCATTER do
			local list = rec.Map[name]
			if list then
				for _, m in list do
					local dir = rec.C0[m].Position
					if dir.Magnitude > 0.01 then
						applyX(rec, m, CFrame.new(dir.Unit * 3 * s * p))
					end
				end
			end
		end
	end
end

local function updateDead(rec, now: number)
	if not rec.Dead then
		rec.Dead = true
		rec.DeadAt = now
		rec.Atk = nil
		for _, d in rec.Model:GetDescendants() do
			if d:IsA("BillboardGui") or d:IsA("ParticleEmitter") then
				d.Enabled = false -- name tag & partikel ikut hilang
			end
		end
	end
	local d = now - rec.DeadAt
	if d > DEATH_END + 0.2 then
		return
	end
	setAll(rec, CFrame.identity)
	poseDeath(rec, d)
	if d >= DEATH_FADE_FROM then
		local f = clamp01((d - DEATH_FADE_FROM) / (DEATH_END - DEATH_FADE_FROM))
		for _, e in rec.Parts do
			e.Part.Transparency = e.Base + (1 - e.Base) * f
		end
	end
end

---------------------------------------------------------------------
-- Loop utama
---------------------------------------------------------------------
local function onUpdate(dt: number)
	local t = os.clock()
	for i = #rigs, 1, -1 do
		local rec = rigs[i]
		if not rec.Root.Parent then
			detach(rec)
		else
			local hum = rec.Hum
			if hum.Health <= 0 then
				updateDead(rec, t)
				continue
			end

			-- Status lapisan animasi
			local atk = rec.Atk
			local u = 0
			if atk then
				u = (t - atk.Start) / atk.Dur
				if u >= 1 then
					rec.Atk = nil
					atk = nil
				end
			end
			local hitK: number? = nil
			if rec.HitAt then
				local x = (t - rec.HitAt) / HIT_TIME
				if x >= 1 then
					rec.HitAt = nil
				else
					hitK = math.min(x / 0.12, 1) * (1 - x)
				end
			end
			local overlay = atk ~= nil or hitK ~= nil
			if overlay or rec.OverlayWas then
				setAll(rec, CFrame.identity) -- bersihkan sisa pose agar lapisan tidak menumpuk
			end
			rec.OverlayWas = overlay

			-- Animasi dasar
			local v = rec.Root.AssemblyLinearVelocity
			local speed = Vector3.new(v.X, 0, v.Z).Magnitude
			local move = math.clamp(speed / math.max(hum.WalkSpeed, 4), 0, 1)
			if rec.Kind == "quadruped" then
				updateQuadruped(rec, dt, t, move, speed)
			elseif rec.Kind == "slime" then
				updateSlime(rec, dt, t, move)
			elseif rec.Kind == "sprite" then
				updateSprite(rec, dt, t, move)
			elseif rec.Kind == "glitch" then
				updateGlitch(rec, dt, t, move)
			elseif rec.Kind == "biped" then
				updateBiped(rec, dt, t, move, speed)
			elseif rec.Kind == "thanatos" then
				updateThanatos(rec, dt, t, move, speed)
			else
				updateGeneric(rec, dt, t)
			end

			-- Lapisan serang / kena hit
			if atk then
				local wind, strike = curves(u, atk.HitU)
				poseAttack(rec, wind, strike, u, atk.HitU, t)
			end
			if hitK then
				poseHit(rec, hitK)
			end
		end
	end
end

---------------------------------------------------------------------
-- Efek untuk klien (proyektil & dampak digambar di client)
---------------------------------------------------------------------
local function fireNear(origin: Vector3, ...)
	if not fxRemote then
		return
	end
	for _, p in Players:GetPlayers() do
		local root = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
		if root and (root.Position - origin).Magnitude <= FX_RANGE then
			fxRemote:FireClient(p, ...)
		end
	end
end

---------------------------------------------------------------------
-- API publik
---------------------------------------------------------------------
-- Memulai animasi serang. targetPos = titik target (posisi pijakan/badan target).
-- tint (opsional) = warna proyektil, mis. hijau untuk heal.
-- Mengembalikan jeda (detik) sampai serangan benar-benar "kena": gunakan untuk menunda damage
-- supaya selaras dengan animasi / proyektil. Mengembalikan 0 untuk model tanpa rig.
function MonsterAnimator.PlayAttack(model: Model, targetPos: Vector3?, tint: Color3?): number
	local root = model.PrimaryPart
	if not root then
		return 0
	end
	local role = model:GetAttribute("Role")
	local ranged = role == "Ranged" or role == "Support"
	local rec = recByModel[model]
	if rec and rec.Dead then
		return 0
	end

	local cfg = rec and ATTACK[rec.Kind] or ATTACK.generic
	local windup = 0
	local tr = trackByModel[model]
	if tr and tr.Attack and tr.Hum.Health > 0 then
		local span = math.min(tr.Attack.Length > 0 and tr.Attack.Length or TRACK_CLIP_SPAN, TRACK_CLIP_SPAN)
		tr.AtkId = (tr.AtkId or 0) + 1
		local myId = tr.AtkId
		tr.Attack:Play(0.05, 1, span / TRACK_ATTACK_DUR)
		if tr.Aura then
			tr.Aura:Stop(0.15)
			tr.Attack.Stopped:Once(function()
				if tr.Hum.Health > 0 then
					tr.Aura:Play(0.3)
				end
			end)
		end
		task.delay(TRACK_ATTACK_DUR, function()
			if tr.AtkId == myId and tr.Attack.IsPlaying then
				tr.Attack:Stop(0.1)
			end
		end)
		windup = TRACK_ATTACK_DUR * TRACK_ATTACK_HIT
	elseif rec then
		windup = cfg.Dur * cfg.Hit
		rec.Atk = { Start = os.clock(), Dur = cfg.Dur, HitU = cfg.Hit, Ranged = ranged }
	elseif ranged then
		windup = 0.2
	end
	if not targetPos then
		return windup
	end

	local scale = rec and rec.Scale or (tr and model:GetScale() / (model:GetAttribute("BaseScale") or 1)) or 1
	local color = tint or (rec and rec.FxColor) or (tr and fxColorOf(model)) or Color3.fromRGB(255, 200, 80)
	local to = targetPos + Vector3.new(0, 1.5, 0)

	if ranged then
		local travel = math.clamp((to - root.Position).Magnitude / PROJECTILE_SPEED, 0.08, MAX_TRAVEL)
		task.delay(windup, function()
			if not root.Parent then
				return
			end
			local from = (root.CFrame * CFrame.new(0, root.Size.Y * 0.1, -root.Size.Z * 0.5)).Position
			fireNear(from, "Projectile", from, to, color, 0.9 * scale, travel)
		end)
		return windup + travel
	end

	-- Jarak dekat: dampak muncul di target saat serangan kena
	fireNear(root.Position, "Impact", to, Color3.new(1, 1, 1):Lerp(color, 0.4), 1.6 * scale, windup)
	return windup
end

function MonsterAnimator.Init()
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	fxRemote = remotes:FindFirstChild("MonsterFx") :: RemoteEvent?
	if not fxRemote then
		local r = Instance.new("RemoteEvent")
		r.Name = "MonsterFx"
		r.Parent = remotes
		fxRemote = r
	end

	-- Monster yang sudah ada di workspace
	for _, d in workspace:GetDescendants() do
		if d:IsA("Model") then
			attach(d)
		end
	end
	-- Monster baru (liar maupun milik pemain)
	workspace.DescendantAdded:Connect(function(d)
		if d:IsA("Model") then
			task.defer(attach, d)
		end
	end)
	RunService.Heartbeat:Connect(onUpdate)
	print(("[MonsterAnimator] Sistem animasi monster aktif (%d rig)."):format(#rigs))
end

---------------------------------------------------------------------
-- Diagnostik animasi: model yang punya animasi buatan sendiri (ServerStorage.RBX_ANIMSAVES) tetapi belum
-- punya ID animasi yang DIPUBLIKASIKAN tidak akan beranimasi di server LIVE (cadangan RBX_ANIMSAVES hanya
-- berlaku di Studio). Peringatan ini muncul di Output (Studio) dan Server log (Developer Console, live).
---------------------------------------------------------------------
task.defer(function()
	local ServerStorage = game:GetService("ServerStorage")
	local models = ServerStorage:FindFirstChild("MonsterModels")
	local saves = ServerStorage:FindFirstChild("RBX_ANIMSAVES")
	if not (models and saves) then
		return
	end
	local KINDS = { "idle", "walk", "attack", "aura" }
	local ATTR = { idle = "IdleAnimId", walk = "WalkAnimId", attack = "AttackAnimId", aura = "AuraAnimId" }
	local authored = {} -- [namaModel] = { idle = true, ... } (folder bernama sama digabung)
	for _, folder in saves:GetChildren() do
		local seq = authored[folder.Name] or {}
		for _, k in folder:GetChildren() do
			if k:IsA("KeyframeSequence") then
				for _, kind in KINDS do
					if k.Name:lower():find(kind, 1, true) then
						seq[kind] = true
					end
				end
			end
		end
		authored[folder.Name] = seq
	end
	for _, model in models:GetChildren() do
		local seq = authored[model.Name]
		if seq then
			local missing = {}
			for _, kind in KINDS do
				local id = model:GetAttribute(ATTR[kind])
				if seq[kind] and (type(id) ~= "string" or id == "") then
					table.insert(missing, ATTR[kind])
				end
			end
			if #missing > 0 then
				warn(("[MonsterAnimator] %s: ID animasi belum terpasang (%s). Animasinya hanya jalan di Studio; di server LIVE model ini TIDAK beranimasi. Publish tiap clip lewat Animation Editor, lalu isi atribut tersebut pada ServerStorage.MonsterModels.%s"):format(model.Name, table.concat(missing, ", "), model.Name))
			end
		end
	end
end)

return MonsterAnimator
