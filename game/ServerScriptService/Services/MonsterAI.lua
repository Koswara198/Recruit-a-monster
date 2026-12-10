local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MonsterConfig = require(ReplicatedStorage.Shared.MonsterConfig)
local Pathfinder = require(script.Parent.MonsterPathfinder)
local CFG = MonsterConfig.AI

local MonsterAI = {}

-- Hook untuk Tahap 3 (Combat): dipanggil ~10x/detik selama monster berada
-- dalam jarak serang dari targetnya. Cooldown serangan diatur oleh pemanggil.
-- function(entry, targetPlayer: Player?, distance: number, targetUnit: any?)
MonsterAI.OnInRange = nil
-- Hook untuk mencari pet milik pemain tertentu dalam jangkauan (diisi oleh ArmyService)
MonsterAI.FindNearbyPlayerPet = nil
-- Hook untuk mencari pet terdekat dari pemain mana pun dalam jangkauan (diisi oleh ArmyService)
MonsterAI.FindAnyNearbyPet = nil

local entries = {}   -- array monster aktif
local indexOf = {}   -- [entry] = index di array (untuk swap-remove O(1))
local cursor = 1
local snapshot = {}  -- { {Player, Pos}, ... } posisi pemain hidup
local lastSnapshot = 0
local rng = Random.new()

---------------------------------------------------------------------
-- Registry
---------------------------------------------------------------------
function MonsterAI.Register(entry)
	entry.State = "Idle"
	entry.NextAt = os.clock() + rng:NextNumber(0, CFG.IdleMax)
	entry.Sleeping = false
	table.insert(entries, entry)
	indexOf[entry] = #entries
end

function MonsterAI.Unregister(entry)
	local i = indexOf[entry]
	if not i then
		return
	end
	local last = entries[#entries]
	entries[i] = last
	indexOf[last] = i
	entries[#entries] = nil
	indexOf[entry] = nil
end

function MonsterAI.Count(): number
	return #entries
end

---------------------------------------------------------------------
-- Helper
---------------------------------------------------------------------
local function flatDist(a: Vector3, b: Vector3): number
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

-- Posisi semua pemain dihitung SEKALI per interval, lalu dipakai semua monster
local function refreshSnapshot()
	table.clear(snapshot)
	for _, player in Players:GetPlayers() do
		local char = player.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local root = char and char:FindFirstChild("HumanoidRootPart")
		if hum and root and hum.Health > 0 then
			table.insert(snapshot, { Player = player, Pos = root.Position })
		end
	end
end

-- Monster yang jauh dari semua pemain di-anchor: fisikanya berhenti total
local function setSleeping(entry, sleeping: boolean)
	if entry.Sleeping == sleeping then
		return
	end
	entry.Sleeping = sleeping
	local root = entry.Root
	local isProcedural = entry.Model and entry.Model:GetAttribute("IsProceduralRig") == true
	if sleeping then
		entry.State = "Idle"
		entry.Target = nil
		entry.TargetUnit = nil
		Pathfinder.Stop(entry)
		entry.Humanoid.Health = entry.Humanoid.MaxHealth
		root.AssemblyLinearVelocity = Vector3.zero
		if not isProcedural then
			root.Anchored = true
		else
			root.Anchored = false
			pcall(root.SetNetworkOwner, root, nil)
		end
	else
		root.Anchored = false
		pcall(root.SetNetworkOwner, root, nil) -- tetap dikendalikan server
		entry.NextAt = os.clock() + 1
	end
end

---------------------------------------------------------------------
-- Logika per monster
---------------------------------------------------------------------
local function think(entry, now: number)
	local root, hum = entry.Root, entry.Humanoid
	if not root.Parent or hum.Health <= 0 then
		return
	end
	local pos = root.Position

	-- Pemain terdekat
	local nearest, nearestDist = nil, math.huge
	for _, p in snapshot do
		local d = flatDist(p.Pos, pos)
		if d < nearestDist then
			nearest, nearestDist = p, d
		end
	end

	-- Tidur / bangun
	if entry.Sleeping then
		if nearestDist <= CFG.WakeDistance then
			setSleeping(entry, false)
		else
			return
		end
	elseif nearestDist > CFG.SleepDistance then
		setSleeping(entry, true)
		return
	end

	local state = entry.State
	local home = entry.Home
	local aggro = CFG.AggroRange * entry.AggroMult
	local leash = CFG.LeashRange * entry.AggroMult

	-- Cari pet monster milik pemain di sekitar (prioritas utama sebelum mengejar pemain)
	local nearestUnit, nearestUnitDist = nil, math.huge
	if MonsterAI.FindAnyNearbyPet then
		nearestUnit, nearestUnitDist = MonsterAI.FindAnyNearbyPet(pos, aggro)
	end

	-- Deteksi target (hanya saat santai): pet monster milik pemain diprioritaskan di atas pemain
	if state == "Idle" or state == "Wander" then
		if nearestUnit and nearestUnitDist <= aggro then
			entry.State = "Chase"
			entry.TargetUnit = nearestUnit
			entry.Target = nearestUnit.Owner
			return
		elseif nearest and nearestDist <= aggro then
			entry.State = "Chase"
			entry.Target = nearest.Player
			entry.TargetUnit = nil
			return
		end
	end

	if state == "Idle" then
		if now >= entry.NextAt then
			local angle = rng:NextNumber(0, math.pi * 2)
			local dist = rng:NextNumber(5, CFG.WanderRadius)
			entry.Goal = home + Vector3.new(math.cos(angle) * dist, 0, math.sin(angle) * dist)
			Pathfinder.MoveTo(entry, entry.Goal)
			entry.State = "Wander"
			entry.NextAt = now + 6 -- timeout jika tersangkut
		end

	elseif state == "Wander" then
		if now >= entry.NextAt or flatDist(pos, entry.Goal) < 3 then
			hum:MoveTo(pos)
			entry.State = "Idle"
			entry.NextAt = now + rng:NextNumber(CFG.IdleMin, CFG.IdleMax)
		end

	elseif state == "Chase" then
		local targetPos
		local targetUnit = entry.TargetUnit

		-- Validasi target pet yang sedang dikejar
		if targetUnit then
			local uHum = targetUnit.Humanoid
			local uRoot = targetUnit.Root
			if uHum and uRoot and uHum.Health > 0 and uRoot.Parent then
				targetPos = uRoot.Position
				entry.Target = targetUnit.Owner or entry.Target
			else
				-- Pet gugur / ditarik: cari pet lain milik pemilik yang sama dulu, lalu pet lain di sekitar
				targetUnit = nil
				entry.TargetUnit = nil
				if entry.Target and MonsterAI.FindNearbyPlayerPet then
					local nextPet = MonsterAI.FindNearbyPlayerPet(entry.Target, pos, aggro)
					if nextPet then
						targetUnit = nextPet
						entry.TargetUnit = nextPet
						targetPos = nextPet.Root.Position
					end
				end
				if not targetUnit and nearestUnit and nearestUnitDist <= aggro then
					targetUnit = nearestUnit
					entry.TargetUnit = nearestUnit
					entry.Target = nearestUnit.Owner
					targetPos = nearestUnit.Root.Position
				end
			end
		end

		-- Jika sedang mengejar pemain namun pemain punya pet di jangkauan aggro, alihkan prioritas ke pet
		if not targetUnit then
			if entry.Target and MonsterAI.FindNearbyPlayerPet then
				local ownerPet = MonsterAI.FindNearbyPlayerPet(entry.Target, pos, aggro)
				if ownerPet then
					targetUnit = ownerPet
					entry.TargetUnit = ownerPet
					targetPos = ownerPet.Root.Position
				end
			end
			if not targetUnit and nearestUnit and nearestUnitDist <= aggro then
				targetUnit = nearestUnit
				entry.TargetUnit = nearestUnit
				entry.Target = nearestUnit.Owner
				targetPos = nearestUnit.Root.Position
			end
		end

		-- Fallback ke pemain jika tidak ada pet di sekitar
		if not targetPos then
			for _, p in snapshot do
				if p.Player == entry.Target then
					targetPos = p.Pos
					break
				end
			end
			-- Target mati/keluar: coba pemain lain yang masih dalam aggro
			if not targetPos and nearest and nearestDist <= aggro then
				entry.Target = nearest.Player
				targetPos = nearest.Pos
			end
		end

		-- Terlalu jauh dari rumah atau tidak ada target: pulang
		if not targetPos or flatDist(pos, home) > leash or flatDist(targetPos, home) > leash + 20 then
			entry.State = "Return"
			entry.Target = nil
			entry.TargetUnit = nil
			hum:MoveTo(home)
			return
		end

		local d = flatDist(pos, targetPos)
		local targetRadius = (targetUnit and targetUnit.Root) and math.max(targetUnit.Root.Size.X, targetUnit.Root.Size.Z) * 0.4 or 0
		if d - targetRadius <= entry.AttackRange then
			hum:MoveTo(pos) -- berhenti dan serang
			if MonsterAI.OnInRange then
				MonsterAI.OnInRange(entry, entry.Target, d, targetUnit)
			end
		else
			Pathfinder.MoveTo(entry, targetPos)
		end

	elseif state == "Return" then
		if flatDist(pos, home) < 4 then
			hum.Health = hum.MaxHealth
			entry.State = "Idle"
			entry.NextAt = now + 1
		else
			hum:MoveTo(home)
		end
	end
end

---------------------------------------------------------------------
-- Scheduler: round-robin dengan batas per frame
---------------------------------------------------------------------
function MonsterAI.Init()
	RunService.Heartbeat:Connect(function()
		local now = os.clock()
		if now - lastSnapshot >= CFG.SnapshotInterval then
			lastSnapshot = now
			refreshSnapshot()
		end

		local count = #entries
		if count == 0 then
			return
		end
		local budget = math.clamp(math.ceil(count / CFG.ThinkCycleFrames), CFG.MinPerFrame, CFG.MaxPerFrame)
		for _ = 1, math.min(budget, count) do
			if cursor > #entries then
				cursor = 1
			end
			local entry = entries[cursor]
			cursor += 1
			think(entry, now)
		end
	end)
end

return MonsterAI