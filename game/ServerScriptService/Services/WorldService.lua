local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MonsterConfig = require(ReplicatedStorage.Shared.MonsterConfig)

local WorldService = {}

function WorldService.Init()
	local folder = Instance.new("Folder")
	folder.Name = "World"
	folder.Parent = workspace

	for name, biome in MonsterConfig.Biomes do
		local disc = Instance.new("Part")
		disc.Name = name .. "_Ground"
		disc.Shape = Enum.PartType.Cylinder
		disc.Anchored = true
		disc.Size = Vector3.new(0.4, biome.Radius * 2, biome.Radius * 2) -- sumbu X = tinggi silinder
		disc.CFrame = CFrame.new(biome.Center.X, MonsterConfig.WorldGroundY + 0.2, biome.Center.Z)
			* CFrame.Angles(0, 0, math.pi / 2)
		disc.Color = biome.GroundColor
		disc.Material = Enum.Material.SmoothPlastic
		disc.TopSurface = Enum.SurfaceType.Smooth
		disc.Parent = folder

		local gui = Instance.new("BillboardGui")
		gui.Adornee = disc
		gui.Size = UDim2.fromOffset(300, 60)
		gui.StudsOffsetWorldSpace = Vector3.new(0, 45, 0)
		gui.MaxDistance = 500
		gui.AlwaysOnTop = true
		gui.Parent = disc

		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.Font = Enum.Font.FredokaOne
		label.TextScaled = true
		label.TextColor3 = Color3.fromRGB(255, 165, 45)
		local stroke = Instance.new("UIStroke")
		stroke.Name = "TextStroke"
		stroke.Thickness = 4
		stroke.Color = Color3.fromRGB(26, 28, 46)
		stroke.LineJoinMode = Enum.LineJoinMode.Round
		stroke.Parent = label
		label.Text = ("%s  (Difficulty x%s)"):format(name, tostring(biome.Difficulty))
		label.Parent = gui
	end
end

return WorldService