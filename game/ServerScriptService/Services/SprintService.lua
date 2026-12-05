---------------------------------------------------------------------
-- SprintService
-- Sprint dengan stamina, dikendalikan server (client hanya meminta mulai/berhenti).
-- Attribute pada Player (dibaca client untuk UI): Stamina, MaxStamina, Sprinting.
-- Pendekatan sederhana & anti-bug:
--   * Kecepatan sprint = nilai TETAP (BASE_SPEED * multiplier), tidak pernah
--     dihitung dari WalkSpeed saat ini -> tidak mungkin menumpuk.
--   * Saat sprint dilepas, kecepatan turun bertahap ke BASE_SPEED dalam 1 detik.
---------------------------------------------------------------------
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local CFG = GameConfig.Sprint
local ShopService = require(script.Parent.ShopService)

local BASE_SPEED = 16 -- kecepatan jalan normal (nilai awal)
local SPRINT_SPEED = BASE_SPEED * CFG.SpeedMultiplier -- kecepatan maksimum saat sprint
local DECEL_TIME = 1 -- detik untuk turun dari sprint ke normal

local SprintService = {}

local states = {} -- [Player] = { Sprinting, Stamina, LastSprintAt, LastPush, DecelFrom, DecelStart }

local function getAlive(player: Player): (Humanoid?, BasePart?)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if hum and root and hum.Health > 0 then
		return hum, root :: BasePart
	end
	return nil, nil
end

local function publish(player: Player, st, force: boolean)
	local now = os.clock()
	if not force and now - st.LastPush < 0.1 then
		return -- batasi replikasi attribute (maks 10x/detik)
	end
	st.LastPush = now
	player:SetAttribute("Stamina", math.floor(st.Stamina + 0.5))
end

local function setSprinting(player: Player, st, on: boolean)
	if on then
		if st.Sprinting or st.Stamina < CFG.MinToStart then
			return
		end
		local hum = getAlive(player)
		if not hum then
			return
		end
		st.Sprinting = true
		st.DecelFrom = nil -- batalkan deceleration yang sedang jalan
		-- Selalu set nilai TETAP, bukan dihitung dari kecepatan sekarang.
		hum.WalkSpeed = SPRINT_SPEED
	else
		if not st.Sprinting then
			return
		end
		st.Sprinting = false
		st.LastSprintAt = os.clock()
		-- Mulai deceleration: turun dari kecepatan sekarang ke BASE dalam 1 detik
		local hum = getAlive(player)
		if hum then
			st.DecelFrom = math.max(hum.WalkSpeed, BASE_SPEED)
			st.DecelStart = os.clock()
		end
	end
	player:SetAttribute("Sprinting", st.Sprinting)
end

local function track(player: Player)
	local st = {
		Sprinting = false,
		Stamina = CFG.MaxStamina,
		LastSprintAt = 0,
		LastPush = 0,
		DecelFrom = nil,
		DecelStart = 0,
	}
	states[player] = st
	player:SetAttribute("MaxStamina", CFG.MaxStamina)
	player:SetAttribute("Stamina", CFG.MaxStamina)
	player:SetAttribute("Sprinting", false)

	-- Karakter baru: reset status dan kunci kecepatan ke nilai awal
	player.CharacterAdded:Connect(function(char)
		st.Sprinting = false
		st.DecelFrom = nil
		player:SetAttribute("Sprinting", false)
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum then
			hum.WalkSpeed = BASE_SPEED
		end
	end)
end

function SprintService.Init()
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Sprint") :: RemoteEvent

	remote.OnServerEvent:Connect(function(player: Player, on: any)
		if type(on) ~= "boolean" then
			return
		end
		local st = states[player]
		if not st then
			return
		end
		setSprinting(player, st, on)
		publish(player, st, true)
	end)

	Players.PlayerAdded:Connect(track)
	for _, player in Players:GetPlayers() do
		track(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		states[player] = nil
	end)

	RunService.Heartbeat:Connect(function(dt: number)
		local now = os.clock()
		for player, st in states do
			local hum, root = getAlive(player)
			if not hum or not root then
				if st.Sprinting then
					st.Sprinting = false
					st.DecelFrom = nil
					player:SetAttribute("Sprinting", false)
				end
				continue
			end

			if st.Sprinting then
				-- Stamina hanya terkuras saat benar-benar bergerak
				local v = root.AssemblyLinearVelocity
				if Vector3.new(v.X, 0, v.Z).Magnitude > 2 then
					if ShopService.HasUnlimitedSprint(player) then
						st.Stamina = CFG.MaxStamina
					else
						st.Stamina -= CFG.DrainPerSecond * dt
					end
					if st.Stamina <= 0 then
						st.Stamina = 0
						setSprinting(player, st, false)
						publish(player, st, true)
					end
				end
			else
				-- Deceleration: turunkan kecepatan bertahap ke BASE dalam 1 detik
				if st.DecelFrom then
					local t = (now - st.DecelStart) / DECEL_TIME
					if t >= 1 then
						hum.WalkSpeed = BASE_SPEED
						st.DecelFrom = nil
					else
						hum.WalkSpeed = st.DecelFrom + (BASE_SPEED - st.DecelFrom) * t
					end
				end
				if st.Stamina < CFG.MaxStamina and now - st.LastSprintAt >= CFG.RegenDelay then
					st.Stamina = math.min(CFG.MaxStamina, st.Stamina + CFG.RegenPerSecond * dt)
				end
			end
			publish(player, st, false)
		end
	end)
end

return SprintService