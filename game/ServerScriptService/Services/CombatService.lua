local Players = game:GetService("Players")
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local SkillConfig = require(ReplicatedStorage.Shared.SkillConfig)
local DataService = require(script.Parent.DataService)
local ItemService = require(script.Parent.ItemService)
local MonsterService = require(script.Parent.MonsterService)
local MonsterAI = require(script.Parent.MonsterAI)
local MonsterAnimator = require(script.Parent.MonsterAnimator)

local CFG = GameConfig.Combat
local CombatService = {}

local attackRemote: RemoteEvent
local fxRemote: RemoteEvent
local notifyRemote: RemoteEvent
local lastAttack = {} -- [Player] = os.clock() serangan terakhir
local wildFolder: Instance?

local overlap = OverlapParams.new()
overlap.FilterType = Enum.RaycastFilterType.Include
overlap.MaxParts = 40

---------------------------------------------------------------------
-- Stat & rumus (publik, dipakai juga oleh Army di Tahap 5)
---------------------------------------------------------------------
-- Tahap 7 (Skill Tree) menambahkan bonus Combat di fungsi ini.
function CombatService.GetPlayerStats(player: Player)
	local base = CFG.PlayerBase
	local data = DataService.Get(player)
	local skills = data and data.Skills
	local statMult = ItemService.GetPlayerStatMult(player) -- Infinity Bracelet x2
	return {
		HP = math.floor(base.HP * (1 + SkillConfig.GetBonus(skills, "CombatHP")) * statMult
			+ ItemService.GetLifebloodBonus(player) + 0.5), -- Lifeblood: +HP monster terbaik
		Damage = math.floor(base.Damage * (1 + SkillConfig.GetBonus(skills, "CombatDamage")) * statMult + 0.5),
		Defense = base.Defense + SkillConfig.GetBonus(skills, "CombatDefense"),
		AttackCooldown = base.AttackCooldown,
		AttackRange = base.AttackRange,
	}
end

-- Damage akhir = raw * 100 / (100 + defense), minimal 1
function CombatService.CalcDamage(rawDamage: number, defense: number): number
	local k = CFG.DefenseConstant
	return math.max(1, math.floor(rawDamage * k / (k + defense) + 0.5))
end

-- Dipanggil SkillService setelah skill Combat dibeli
function CombatService.RefreshCharacter(player: Player)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then
		return
	end
	local newMax = CombatService.GetPlayerStats(player).HP
	local diff = newMax - hum.MaxHealth
	hum.MaxHealth = newMax
	if diff > 0 then
		hum.Health += diff -- HP tambahan langsung terisi
	end
end

---------------------------------------------------------------------
-- Helper
---------------------------------------------------------------------
local function getAlive(player: Player)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if char and hum and root and hum.Health > 0 then
		return char, hum, root :: BasePart
	end
	return nil, nil, nil
end

local function entryOf(part: Instance)
	local inst = part
	while inst and inst ~= wildFolder do
		local entry = MonsterService.GetWildEntry(inst)
		if entry then
			return entry
		end
		inst = inst.Parent
	end
	return nil
end

-- Cari 1 monster liar terdekat yang ada di depan pemain dan dalam jangkauan
local function findTarget(root: BasePart, range: number)
	wildFolder = wildFolder or workspace:FindFirstChild("WildMonsters")
	if not wildFolder then
		return nil
	end
	overlap.FilterDescendantsInstances = { wildFolder }

	local parts = workspace:GetPartBoundsInRadius(root.Position, range + CFG.RangeTolerance, overlap)
	local look = root.CFrame.LookVector
	local best, bestScore = nil, math.huge

	for _, part in parts do
		local entry = entryOf(part)
		if entry and entry.Humanoid.Health > 0 then
			local offset = part.Position - root.Position
			local flat = Vector3.new(offset.X, 0, offset.Z)
			if flat.Magnitude < 0.01 or flat.Unit:Dot(look) > CFG.AttackArcDot then
				-- dikurangi setengah ukuran part supaya monster besar tidak dirugikan
				local score = offset.Magnitude - part.Size.Magnitude / 2
				if score < bestScore then
					best, bestScore = entry, score
				end
			end
		end
	end
	return best
end

---------------------------------------------------------------------
-- Pemain menyerang monster liar
---------------------------------------------------------------------
function CombatService.DamageWild(player: Player, entry, rawDamage: number)
	local hum = entry.Humanoid
	if hum.Health <= 0 then
		return 0
	end

	local dmg = CombatService.CalcDamage(rawDamage, entry.Stats.Defense)
	local fxPos = entry.Root.Position + Vector3.new(0, entry.Root.Size.Y / 2 + 1, 0)

	entry.LastAttacker = player -- dibaca RecruitService (Tahap 4)
	entry.Damagers = entry.Damagers or {}
	entry.Damagers[player] = true -- dipakai QuestService (partisipasi boss)

	-- Monster yang diserang langsung agresif ke penyerang
	if not entry.Sleeping and entry.State ~= "Chase" then
		entry.State = "Chase"
		entry.Target = player
	end

	-- catat damage per pemain (dipakai syarat undian boss); HP penuh = pertarungan baru
	if hum.Health >= hum.MaxHealth or not entry.DamageBy then
		entry.DamageBy = {}
	end
	entry.DamageBy[player] = (entry.DamageBy[player] or 0) + math.min(dmg, hum.Health)
	hum:TakeDamage(dmg)
	fxRemote:FireClient(player, "Dealt", fxPos, dmg, entry.Model)
	return dmg
end

local function handleAttack(player: Player)
	print("[Combat] Attack diterima dari", player.Name)
	-- Argumen dari client sengaja diabaikan: server yang menentukan target.
	if not DataService.Get(player) then
		return
	end
	local _, _, root = getAlive(player)
	if not root then
		return
	end

	local stats = CombatService.GetPlayerStats(player)
	local now = os.clock()
	-- 0.9 = toleransi jitter jaringan
	if now - (lastAttack[player] or 0) < stats.AttackCooldown * 0.9 then
		return
	end
	lastAttack[player] = now -- ayunan tetap memakai cooldown walau meleset

	local entry = findTarget(root, stats.AttackRange)
	if entry then
		CombatService.DamageWild(player, entry, stats.Damage)
	end
end

---------------------------------------------------------------------
-- Monster liar menyerang pemain (hook dari MonsterAI)
---------------------------------------------------------------------
local function onMonsterInRange(entry, player: Player?, _distance: number, targetUnit: any?)
	local now = os.clock()
	if now < (entry.NextAttackAt or 0) then
		return
	end

	-- Prioritas serangan ke pet monster (TargetUnit) jika masih aktif dan hidup
	local unit = targetUnit or entry.TargetUnit
	if unit then
		local uHum = unit.Humanoid
		local uRoot = unit.Root
		if not uHum or not uRoot or uHum.Health <= 0 or not uRoot.Parent then
			entry.TargetUnit = nil
			return
		end

		local mrp, urp = entry.Root.Position, uRoot.Position
		local flat = Vector3.new(urp.X - mrp.X, 0, urp.Z - mrp.Z)
		local uRadius = math.max(uRoot.Size.X, uRoot.Size.Z) * 0.4
		if math.max(0, flat.Magnitude - uRadius) > entry.AttackRange + 3 then
			return
		end

		entry.NextAttackAt = now + 1 / entry.Stats.AttackSpeed
		if flat.Magnitude > 0.1 then
			entry.Root.CFrame = CFrame.lookAt(mrp, Vector3.new(urp.X, mrp.Y, urp.Z))
		end

		local isRanged = entry.Kind == "Ranged" or entry.Kind == "Support" or entry.AttackRange > 10
		local aimPos = urp
		local hitDelay = MonsterAnimator.PlayAttack(entry.Model, aimPos)
		local function resolveUnitHit()
			if entry.Humanoid.Health <= 0 or not entry.Root.Parent then
				return
			end
			if not uHum or not uRoot or uHum.Health <= 0 or not uRoot.Parent then
				return
			end
			local hitPos = uRoot.Position
			if isRanged then
				local missDist = Vector3.new(hitPos.X - aimPos.X, 0, hitPos.Z - aimPos.Z).Magnitude
				if missDist > 5 then
					return
				end
			else
				local mpos = entry.Root.Position
				if Vector3.new(hitPos.X - mpos.X, 0, hitPos.Z - mpos.Z).Magnitude > entry.AttackRange + 9 then
					return
				end
			end
			local def = (unit.Stats and unit.Stats.Defense) or 0
			local dmg = CombatService.CalcDamage(entry.Stats.Damage, def)
			uHum:TakeDamage(dmg)
			local owner = unit.Owner or player
			if owner and owner.Parent then
				fxRemote:FireClient(owner, "AllyHit", hitPos + Vector3.new(0, (uRoot.Size.Y / 2) + 2, 0), dmg)
			end
		end

		if hitDelay > 0 then
			task.delay(hitDelay, resolveUnitHit)
		else
			resolveUnitHit()
		end
		return
	end

	if not player then
		return
	end

	local char, hum, root = getAlive(player)
	if not hum then
		return
	end
	if char:FindFirstChildOfClass("ForceField") then
		return -- spawn protection: cooldown tidak terpakai
	end

	-- Cek ulang jarak segar (snapshot AI bisa tertinggal sampai 0.2 detik)
	local mrp, prp = entry.Root.Position, root.Position
	local flat = Vector3.new(prp.X - mrp.X, 0, prp.Z - mrp.Z)
	if flat.Magnitude > entry.AttackRange + 3 then
		return
	end

	entry.NextAttackAt = now + 1 / entry.Stats.AttackSpeed

	-- Hadapkan monster ke pemain
	if flat.Magnitude > 0.1 then
		entry.Root.CFrame = CFrame.lookAt(mrp, Vector3.new(prp.X, mrp.Y, prp.Z))
	end
	
	-- Animasi serang (+ proyektil untuk Ranged/Support). Damage jatuh tepat saat serangan "kena".
	local isRanged = entry.Kind == "Ranged" or entry.Kind == "Support" or entry.AttackRange > 10
	local aimPos = prp
	local hitDelay = MonsterAnimator.PlayAttack(entry.Model, aimPos)
	local function resolveHit()
		if entry.Humanoid.Health <= 0 or not entry.Root.Parent then
			return -- monster mati/hilang sebelum serangannya kena
		end
		local char2, hum2, root2 = getAlive(player)
		if not hum2 then
			return
		end
		if char2:FindFirstChildOfClass("ForceField") then
			return
		end
		local hitPos = root2.Position
		if isRanged then
			-- Proyektil mendarat di posisi awal (aimPos): kalau pemain sudah menghindar, miss
			local missDist = Vector3.new(hitPos.X - aimPos.X, 0, hitPos.Z - aimPos.Z).Magnitude
			if missDist > 4.5 then
				return
			end
		else
			local mpos = entry.Root.Position
			if Vector3.new(hitPos.X - mpos.X, 0, hitPos.Z - mpos.Z).Magnitude > entry.AttackRange + 8 then
				return -- pemain sempat kabur sebelum serangan kena
			end
		end
		local redirect = CombatService.RedirectHit
		if redirect and redirect(player, entry) then
			return
		end

	local defense = CombatService.GetPlayerStats(player).Defense
	local dmg = CombatService.CalcDamage(entry.Stats.Damage, defense)
	hum2:TakeDamage(dmg)
	fxRemote:FireClient(player, "Taken", hitPos + Vector3.new(0, 3, 0), dmg)
	end

	if hitDelay > 0 then
		task.delay(hitDelay, resolveHit)
	else
		resolveHit()
	end
end

---------------------------------------------------------------------
-- Karakter pemain
---------------------------------------------------------------------
local function setupCharacter(player: Player, char: Model)
	local hum = char:WaitForChild("Humanoid", 5) :: Humanoid?
	if not hum then
		return
	end
	local stats = CombatService.GetPlayerStats(player)
	hum.MaxHealth = stats.HP
	hum.Health = stats.HP
	player:SetAttribute("AttackCooldown", stats.AttackCooldown) -- dibaca client (kosmetik)

	local ff = Instance.new("ForceField")
	ff.Visible = false
	ff.Parent = char
	Debris:AddItem(ff, CFG.SpawnProtection)
end

local function track(player: Player)
	player.CharacterAdded:Connect(function(char)
		setupCharacter(player, char)
	end)
	if player.Character then
		task.spawn(setupCharacter, player, player.Character)
	end
end

---------------------------------------------------------------------
-- Init
---------------------------------------------------------------------
-- Buff item (Lifeblood / Infinity Bracelet) mengubah HP pemain saat aktif/kedaluwarsa:
-- cek ringan tiap 2 detik dan segarkan MaxHealth jika berubah.
local function watchItemBuffs()
	task.spawn(function()
		while true do
			task.wait(2)
			for _, player in Players:GetPlayers() do
				local char = player.Character
				local hum = char and char:FindFirstChildOfClass("Humanoid")
				if hum and hum.Health > 0 then
					local newMax = CombatService.GetPlayerStats(player).HP
					if hum.MaxHealth ~= newMax then
						local diff = newMax - hum.MaxHealth
						hum.MaxHealth = newMax
						if diff > 0 then
							hum.Health = math.min(hum.Health + diff, newMax)
						end
					end
				end
			end
		end
	end)
end

function CombatService.Init()
	print("[Combat] Init berjalan")
	local remotes = ReplicatedStorage.Remotes
	attackRemote = remotes.Attack
	fxRemote = remotes.CombatFx
	notifyRemote = remotes.Notify

	attackRemote.OnServerEvent:Connect(handleAttack)
	MonsterAI.OnInRange = onMonsterInRange

	Players.PlayerAdded:Connect(track)
	for _, player in Players:GetPlayers() do
		track(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		lastAttack[player] = nil
	end)

	-- Sementara: notifikasi kill. Tahap 4 menggantinya dengan roll recruitment.
	MonsterService.WildDied:Connect(function(entry)
		local killer = entry.LastAttacker
		if killer and killer.Parent then
			notifyRemote:FireClient(killer, "Mengalahkan " .. entry.Model.Name .. "!", false)
		end
	end)

	watchItemBuffs() -- HP pemain ikut naik/turun saat buff item aktif/habis
end

return CombatService