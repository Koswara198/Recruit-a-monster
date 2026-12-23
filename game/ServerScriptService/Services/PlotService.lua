local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local DataService = require(script.Parent.DataService)

local PlotService = {}

local slots = {}     -- array of { Index, CFrame, Model, Owner }
local ownerSlot = {} -- [Player] = slot
local plotsFolder: Folder
local notifyRemote: RemoteEvent

---------------------------------------------------------------------
-- Helper
---------------------------------------------------------------------
local function getOrCreate(parent: Instance, name: string, className: string)
	local inst = parent:FindFirstChild(name)
	if not inst then
		inst = Instance.new(className)
		inst.Name = name
		inst.Parent = parent
	end
	return inst
end

local function getOrCreatePart(parent: Instance, name: string, className: string?)
	local p = getOrCreate(parent, name, className or "Part")
	p.Anchored = true
	return p
end

local function notify(player: Player, message: string, isError: boolean?)
	notifyRemote:FireClient(player, message, isError == true)
end

---------------------------------------------------------------------
-- Layout plot (idempotent: aman dipanggil berulang saat upgrade,
-- part tidak dihancurkan sehingga pemain tidak jatuh)
---------------------------------------------------------------------
local function setLabel(slot, text: string)
	local base = slot.Model.Structure.Base
	local gui = base:FindFirstChild("OwnerSign")
	if not gui then
		gui = Instance.new("BillboardGui")
		gui.Name = "OwnerSign"
		gui.Adornee = base
		gui.Size = UDim2.fromOffset(240, 50)
		gui.StudsOffset = Vector3.new(0, 14, 0)
		gui.MaxDistance = 300
		gui.AlwaysOnTop = false
		gui.Parent = base

		local label = Instance.new("TextLabel")
		label.Name = "Label"
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.TextScaled = true
		label.Font = Enum.Font.FredokaOne
		label.TextColor3 = Color3.new(1, 1, 1)
		local stroke = Instance.new("UIStroke")
		stroke.Name = "TextStroke"
		stroke.Thickness = 3
		stroke.Color = Color3.fromRGB(26, 28, 46)
		stroke.LineJoinMode = Enum.LineJoinMode.Round
		stroke.Parent = label
		label.Parent = gui
	end
	gui.Label.Text = text
end

local function layout(slot, level: number)
	local size = GameConfig.GetPlotSize(level)
	local cf = slot.CFrame
	local structure = slot.Model.Structure

	-- Lantai plot (lingkaran: silinder datar; ukuran absolut, tidak berubah saat upgrade)
	local base = getOrCreatePart(structure, "Base")
	base.Shape = Enum.PartType.Cylinder
	base.Size = Vector3.new(1, size, size)
	base.CFrame = cf * CFrame.Angles(0, 0, math.pi / 2)
	base.Material = Enum.Material.Grass
	base.Color = Color3.fromRGB(106, 150, 82)

	-- Titik spawn pemain (dekat sisi yang menghadap pusat dunia)
	local spawn = getOrCreatePart(structure, "Spawn", "SpawnLocation") :: SpawnLocation
	spawn.Size = Vector3.new(8, 1, 8)
	spawn.CFrame = cf * CFrame.new(0, 1, -(size / 2 - 8))
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Transparency = 0.5
	spawn.Color = Color3.fromRGB(80, 160, 255)

	-- Pad upgrade plot
	local pad = getOrCreatePart(structure, "UpgradePad")
	pad.Size = Vector3.new(6, 1, 6)
	local padOffset = (size / 2 - 8) / math.sqrt(2) -- di dalam lingkaran, arah diagonal
	pad.CFrame = cf * CFrame.new(padOffset, 1, padOffset)
	pad.Color = Color3.fromRGB(255, 200, 40)
	pad.Material = Enum.Material.Neon

	local prompt = pad:FindFirstChild("UpgradePrompt") :: ProximityPrompt
	if not prompt then
		prompt = Instance.new("ProximityPrompt")
		prompt.Name = "UpgradePrompt"
		prompt.HoldDuration = 0.5
		prompt.MaxActivationDistance = 10
		prompt.RequiresLineOfSight = false
		prompt.Parent = pad
		prompt.Triggered:Connect(function(player)
			PlotService.TryUpgrade(player, slot)
		end)
	end

	local cost = GameConfig.Plot.UpgradeCosts[level]
	prompt.ObjectText = "Plot Lv." .. level
	if cost then
		prompt.ActionText = ("Upgrade (%d Gold)"):format(cost)
		prompt.Enabled = true
	else
		prompt.ActionText = "Level Maksimum"
		prompt.Enabled = false
	end
end

local function buildSlot(index: number)
	local angle = (index - 1) / GameConfig.MaxPlayers * math.pi * 2
	local r = GameConfig.Plot.RingRadius
	local position = Vector3.new(math.cos(angle) * r, 0.5, math.sin(angle) * r)
	-- Hadapkan plot ke pusat dunia
	local cf = CFrame.lookAt(position, Vector3.new(0, position.Y, 0))

	local model = Instance.new("Model")
	model.Name = "Plot_" .. index
	Instance.new("Folder", model).Name = "Structure" -- bagian yang di-resize saat upgrade
	Instance.new("Folder", model).Name = "Monsters"  -- dipakai Tahap 2+
	model.Parent = plotsFolder

	local slot = { Index = index, CFrame = cf, Model = model, Owner = nil }
	layout(slot, 1)
	setLabel(slot, "Plot Kosong")
	return slot
end

---------------------------------------------------------------------
-- Public API
---------------------------------------------------------------------
function PlotService.Init()
	notifyRemote = ReplicatedStorage.Remotes.Notify
	plotsFolder = Instance.new("Folder")
	plotsFolder.Name = "Plots"
	plotsFolder.Parent = workspace

	for i = 1, GameConfig.MaxPlayers do
		slots[i] = buildSlot(i)
	end
end

function PlotService.AssignPlot(player: Player)
	for _, slot in slots do
		if not slot.Owner then
			local data = DataService.Get(player)
			if not data then
				return nil
			end
			slot.Owner = player
			ownerSlot[player] = slot
			slot.Model:SetAttribute("OwnerUserId", player.UserId)

			layout(slot, data.PlotLevel)
			setLabel(slot, player.DisplayName .. "'s Plot")
			player.RespawnLocation = slot.Model.Structure.Spawn
			return slot
		end
	end
	return nil
end

function PlotService.ReleasePlot(player: Player)
	local slot = ownerSlot[player]
	if not slot then
		return
	end
	ownerSlot[player] = nil
	slot.Owner = nil
	slot.Model:SetAttribute("OwnerUserId", nil)
	-- Tahap 2+: bersihkan slot.Model.Monsters di sini
	slot.Model.Monsters:ClearAllChildren()
	layout(slot, 1)
	setLabel(slot, "Plot Kosong")
end

function PlotService.GetPlot(player: Player)
	return ownerSlot[player]
end

-- Seluruh validasi terjadi di server
function PlotService.TryUpgrade(player: Player, slot)
	if ownerSlot[player] ~= slot then
		notify(player, "Ini bukan plot milikmu!", true)
		return false
	end

	local data = DataService.Get(player)
	if not data then
		return false
	end

	local level = data.PlotLevel
	local cost = GameConfig.Plot.UpgradeCosts[level]
	if not cost then
		notify(player, "Plot sudah level maksimum.", true)
		return false
	end
	if data.Gold < cost then
		notify(player, ("Gold kurang! Butuh %d Gold."):format(cost), true)
		return false
	end

	data.Gold -= cost
	data.PlotLevel += 1
	DataService.Sync(player)
	layout(slot, data.PlotLevel)
	notify(player, "Plot di-upgrade ke Level " .. data.PlotLevel .. "!", false)
	if PlotService.OnUpgraded then
		PlotService.OnUpgraded(player) -- PlotPetService: atur ulang posisi pet & kapasitas slot
	end
	return true
end

return PlotService