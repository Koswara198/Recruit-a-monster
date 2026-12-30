local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local sharedFolder = ReplicatedStorage:FindFirstChild("QuestShared") or ReplicatedStorage:FindFirstChild("Shared")
local configModule = (sharedFolder and sharedFolder:FindFirstChild("BiomeAudioConfig"))
	or ReplicatedStorage:FindFirstChild("BiomeAudioConfig")
if not configModule then
	sharedFolder = ReplicatedStorage:WaitForChild("QuestShared", 5) or ReplicatedStorage:WaitForChild("Shared", 5)
	configModule = sharedFolder and sharedFolder:WaitForChild("BiomeAudioConfig", 5)
end
local Config = configModule and require(configModule)
if not Config then
	return
end

local function ensureGroup(name: string, volume: number): SoundGroup
	local g = SoundService:FindFirstChild(name)
	if g and g:IsA("SoundGroup") then
		g.Volume = volume
		return g
	end
	g = Instance.new("SoundGroup")
	g.Name = name
	g.Volume = volume
	g.Parent = SoundService
	return g
end

local bgmGroup = ensureGroup("BiomeBGMGroup", 0.8)
local ambientGroup = ensureGroup("BiomeAmbientGroup", 0.7)
local uiGroup = ensureGroup("QuestUIGroup", 0.85)

local function makeSound(name: string, group: SoundGroup, looped: boolean): Sound
	local s = SoundService:FindFirstChild(name)
	if s and s:IsA("Sound") then
		s:Destroy()
	end
	s = Instance.new("Sound")
	s.Name = name
	s.SoundGroup = group
	s.Looped = looped
	s.Volume = 0
	s.Parent = SoundService
	return s
end

local bgmA = makeSound("BiomeBGM_A", bgmGroup, true)
local bgmB = makeSound("BiomeBGM_B", bgmGroup, true)
local ambientSound = makeSound("BiomeAmbient", ambientGroup, true)
local stingerSound = makeSound("QuestStinger", uiGroup, false)

local activeBgm = bgmA
local currentBiome = ""
local activeTweens: { Tween } = {}

local function cancelTweens()
	for _, tw in ipairs(activeTweens) do
		tw:Cancel()
	end
	table.clear(activeTweens)
end

local function playFade(sound: Sound, targetVolume: number, duration: number, stopAfter: boolean?)
	local tw = TweenService:Create(sound, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Volume = targetVolume,
	})
	table.insert(activeTweens, tw)
	tw:Play()
	if stopAfter then
		tw.Completed:Connect(function(state)
			if state == Enum.PlaybackState.Completed then
				sound:Stop()
			end
		end)
	end
end

local function getZonePriority(biomeName: string): number
	if string.find(biomeName, "_WorldBoss", 1, true) then
		return 3
	elseif string.find(biomeName, "_MiniBoss", 1, true) then
		return 2
	end
	return 1
end

-- Musik boss hanya dipakai kalau boss tier itu di biome tsb sedang hidup.
local function isBossAlive(zoneName: string): boolean
	local biome, tier = string.match(zoneName, "^(.-)_(%a+Boss)$")
	if not biome then
		return true -- zona biome biasa
	end
	local wild = Workspace:FindFirstChild("WildMonsters")
	if not wild then
		return false
	end
	for _, model in ipairs(wild:GetChildren()) do
		if model:GetAttribute("Tier") == tier and model:GetAttribute("Biome") == biome then
			local hum = model:FindFirstChildOfClass("Humanoid")
			if hum and hum.Health > 0 then
				return true
			end
		end
	end
	return false
end

local function detectBiome(): string
	local mapFolder = Workspace:FindFirstChild("Map")
	local zonesFolder = (mapFolder and mapFolder:FindFirstChild("BiomeZones")) or Workspace:FindFirstChild("BiomeZones")
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if zonesFolder and root and root:IsA("BasePart") then
		local bestBiome: string? = nil
		local bestPriority = 0
		for _, zone in ipairs(zonesFolder:GetChildren()) do
			if zone:IsA("BasePart") then
				local biomeName = zone:GetAttribute("Biome") or zone.Name
				if Config.Biomes[biomeName] and isBossAlive(biomeName) then
					local rel = zone.CFrame:PointToObjectSpace(root.Position)
					local half = zone.Size * 0.5
					local inXZ = math.abs(rel.X) <= half.X and math.abs(rel.Z) <= half.Z
					local yMargin = math.max(half.Y, 120)
					local inY = math.abs(rel.Y) <= yMargin
					if inXZ and inY then
						local prio = getZonePriority(biomeName)
						if prio > bestPriority then
							bestPriority = prio
							bestBiome = biomeName
						end
					end
				end
			end
		end
		if bestBiome then
			return bestBiome
		end
	end

	local attrBiome = player:GetAttribute("CurrentBiome")
	if typeof(attrBiome) == "string" and Config.Biomes[attrBiome] then
		return attrBiome
	end

	return Config.DefaultBiome or "Meadow"
end

local function applyBiome(biomeName: string)
	if biomeName == currentBiome then
		return
	end
	local spec = Config.Biomes[biomeName]
	if not spec then
		return
	end
	currentBiome = biomeName
	cancelTweens()

	local fade = tonumber(Config.CrossfadeSeconds) or 1.2
	local nextBgm = (activeBgm == bgmA) and bgmB or bgmA

	if spec.bgmId and spec.bgmId ~= "" then
		nextBgm.SoundId = spec.bgmId
		nextBgm.PlaybackSpeed = spec.pitch or 1
		nextBgm.Volume = 0
		nextBgm:Play()
		playFade(nextBgm, spec.bgmVolume or 0.25, fade, false)
	else
		playFade(nextBgm, 0, fade, true)
	end

	if activeBgm ~= nextBgm then
		playFade(activeBgm, 0, fade, true)
		activeBgm = nextBgm
	end

	if spec.ambientId and spec.ambientId ~= "" then
		ambientSound.SoundId = spec.ambientId
		ambientSound.PlaybackSpeed = spec.pitch or 1
		ambientSound.PlayOnRemove = false
		if not ambientSound.IsPlaying then
			ambientSound:Play()
		end
		playFade(ambientSound, spec.ambientVolume or 0.15, fade, false)
	else
		playFade(ambientSound, 0, fade, true)
	end
end

local elapsed = 0
RunService.Heartbeat:Connect(function(dt)
	elapsed += dt
	if elapsed >= 0.5 then
		elapsed = 0
		applyBiome(detectBiome())
	end
end)

-- Optional stinger hook for quest/streak claim feedback (async wait avoids replication race)
local function playStinger(soundId: string?)
	if not soundId or soundId == "" then
		return
	end
	stingerSound:Stop()
	stingerSound.SoundId = soundId
	stingerSound.TimePosition = 0
	stingerSound.Volume = 0.65
	stingerSound:Play()
end

task.spawn(function()
	local remotes = ReplicatedStorage:WaitForChild("QuestRemotes", 10)
	if not remotes then
		return
	end
	local claimRemote = remotes:WaitForChild("QuestClaimRequest", 10)
	if claimRemote and claimRemote:IsA("RemoteEvent") then
		claimRemote.OnClientEvent:Connect(function()
			playStinger(Config.Stingers and Config.Stingers.QuestClaim)
		end)
	end
	local streakRemote = remotes:WaitForChild("QuestClaimStreakRequest", 10)
	if streakRemote and streakRemote:IsA("RemoteEvent") then
		streakRemote.OnClientEvent:Connect(function()
			playStinger(Config.Stingers and Config.Stingers.StreakClaim)
		end)
	end
end)

applyBiome(detectBiome())
