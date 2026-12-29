local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local Shared = ReplicatedStorage:WaitForChild("Shared", 5)
local configModule = Shared and Shared:WaitForChild("SFXConfig", 5)
local Config = configModule and require(configModule)

local SFXController = {}

local group: SoundGroup?
local lastPlayed: { [string]: number } = {}
local rng = Random.new()

local function ensureGroup(): SoundGroup
	if group and group.Parent then
		return group
	end
	local existing = SoundService:FindFirstChild("SFXGroup")
	if existing and existing:IsA("SoundGroup") then
		group = existing
		return existing
	end
	local g = Instance.new("SoundGroup")
	g.Name = "SFXGroup"
	g.Volume = 0.85
	g.Parent = SoundService
	group = g
	return g
end

function SFXController.SetMuted(muted: boolean)
	local g = ensureGroup()
	g.Volume = muted and 0 or 0.85
end

function SFXController.Play(key: string, pitchScale: number?)
	if not Config or not Config.Sounds then
		return
	end
	local entry = Config.Sounds[key]
	if not entry or type(entry.id) ~= "string" or entry.id == "" then
		return
	end
	local now = os.clock()
	local minGap = (key == "Hit") and 0.045 or 0.03
	if lastPlayed[key] and (now - lastPlayed[key]) < minGap then
		return
	end
	lastPlayed[key] = now

	local s = Instance.new("Sound")
	s.Name = "SFX_" .. key
	s.SoundId = entry.id
	s.Volume = entry.volume or 0.5
	s.RollOffMode = Enum.RollOffMode.Linear
	s.SoundGroup = ensureGroup()

	local pMin = entry.pitchMin or 1
	local pMax = entry.pitchMax or pMin
	local pitch = (pMin == pMax) and pMin or rng:NextNumber(pMin, pMax)
	s.PlaybackSpeed = pitch * (pitchScale or 1)
	s.Parent = ensureGroup()

	s.Ended:Connect(function()
		s:Destroy()
	end)
	s:Play()
	task.delay(8, function()
		if s.Parent then
			s:Destroy()
		end
	end)
end

return SFXController
