local PhysicsService = game:GetService("PhysicsService")
local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MonsterConfig = require(ReplicatedStorage.Shared.MonsterConfig)
local UIStyle = require(ReplicatedStorage.Shared.UIStyle)
local SizeConfig = require(ReplicatedStorage.Shared.SizeConfig)
local MutationConfig = require(ReplicatedStorage.Shared.MutationConfig)
local CollectionService = game:GetService("CollectionService")

local MonsterFactory = {}

local GROUP = "Monsters"
pcall(function()
	PhysicsService:RegisterCollisionGroup(GROUP)
end)
pcall(function()
	-- Monster tidak saling bertabrakan (hemat fisika & tidak saling dorong)
	PhysicsService:CollisionGroupSetCollidable(GROUP, GROUP, false)
end)

local customModels = ServerStorage:FindFirstChild("MonsterModels")

local DISABLED_STATES = {
	Enum.HumanoidStateType.FallingDown,
	Enum.HumanoidStateType.Ragdoll,
	Enum.HumanoidStateType.GettingUp,
	Enum.HumanoidStateType.Climbing,
	Enum.HumanoidStateType.Seated,
	Enum.HumanoidStateType.Swimming,
}

-- ScaleTo bawaan hanya mengecilkan ukuran part pada rig tertentu (mis. GoblinArcher): posisi kepala/kaki
-- tetap, sehingga mata & aksesori yang di-weld bergeser. Setelah ScaleTo, semua part diposisikan ulang
-- secara seragam terhadap PrimaryPart. Hanya dipanggil pada model yang belum masuk Workspace.
local function scaleModel(model: Model, k: number)
	local root = model.PrimaryPart
	local rel = {}
	if root then
		for _, p in model:GetDescendants() do
			if p:IsA("BasePart") and p ~= root then
				rel[p] = root.CFrame:ToObjectSpace(p.CFrame)
			end
		end
	end
	model:ScaleTo(k)
	if root then
		local rc = root.CFrame
		for p, r in rel do
			p.CFrame = rc * CFrame.new(r.Position * k) * (r - r.Position)
		end
	end
end

local function buildPlaceholder(cfg, scale: number): Model
	local model = Instance.new("Model")
	local size = cfg.Size * scale

	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = size
	root.Color = cfg.Color
	root.Material = Enum.Material.SmoothPlastic
	root.TopSurface = Enum.SurfaceType.Smooth
	root.BottomSurface = Enum.SurfaceType.Smooth
	root.Parent = model

	local headSize = size.Y * 0.6
	local head = Instance.new("Part")
	head.Name = "Head"
	head.Shape = Enum.PartType.Ball
	head.Size = Vector3.new(headSize, headSize, headSize)
	head.Color = cfg.Color:Lerp(Color3.new(1, 1, 1), 0.25)
	head.Material = Enum.Material.SmoothPlastic
	head.Massless = true
	head.CanCollide = false
	head.CFrame = root.CFrame * CFrame.new(0, size.Y / 2 + headSize / 2 - 0.2, 0)
	head.Parent = model

	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = head
	weld.Parent = head

	local hum = Instance.new("Humanoid")
	hum.HipHeight = 0 -- jika monster melayang/tenggelam, sesuaikan nilai ini
	hum.Parent = model

	model.PrimaryPart = root
	return model
end

-- Mutasi: bagian model diwarnai + bahan khusus (Gold = logam, Diamond = kaca, Rainbow = neon yang
-- warnanya diputar client lewat MutationFxClient) + percikan di tubuh. Mata tidak diwarnai.
local RAINBOW_SEQ = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 80, 80)),
	ColorSequenceKeypoint.new(0.2, Color3.fromRGB(255, 220, 70)),
	ColorSequenceKeypoint.new(0.4, Color3.fromRGB(90, 235, 110)),
	ColorSequenceKeypoint.new(0.6, Color3.fromRGB(80, 220, 255)),
	ColorSequenceKeypoint.new(0.8, Color3.fromRGB(110, 120, 255)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 100, 230)),
})

local function applyMutation(model: Model, mutationName: string?)
	local mut = MutationConfig.Get(mutationName)
	if not mut then
		return
	end

	-- Bagian model dibagi bergantian di antara mutasi yang menumpuk (yang terlangka kebagian pertama)
	local styles = mut.Styles
	local i = 0
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d.Name ~= "HumanoidRootPart" and d.Transparency < 0.9 then
			local n = d.Name:lower()
			if not (n:find("eye", 1, true) or n:find("pupil", 1, true)) then
				local style = styles[i % #styles + 1]
				i += 1
				-- Mesh bertekstur: Color hanya MENGALIKAN tekstur (tekstur gelap -> hasil nyaris hitam, mutasi
				-- tak terlihat). Jadi tekstur dilepas dan warna mutasi dipakai penuh.
				local textured = d:IsA("MeshPart") and (d.TextureID ~= "" or d:FindFirstChildOfClass("SurfaceAppearance") ~= nil)
				if textured then
					d.TextureID = ""
					local sa = d:FindFirstChildOfClass("SurfaceAppearance")
					if sa then
						sa:Destroy()
					end
					d.Color = style.Tint
				else
					d.Color = d.Color:Lerp(style.Tint, style.TintAmount)
				end
				d.Material = style.Material
				d.Reflectance = style.Reflectance
			end
		end
	end

	-- Satu pemancar percikan per mutasi
	local root = model.PrimaryPart
	if root then
		local s = math.max(0.5, model:GetExtentsSize().Magnitude * 0.06)
		for _, style in styles do
			local e = Instance.new("ParticleEmitter")
			e.Name = "MutationSparkle"
			e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
			e.Color = style.Rainbow and RAINBOW_SEQ or ColorSequence.new(style.Color)
			e.LightEmission = 1
			e.Rate = 8
			e.Lifetime = NumberRange.new(0.8, 1.4)
			e.Speed = NumberRange.new(1, 4)
			e.SpreadAngle = Vector2.new(180, 180)
			e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, s), NumberSequenceKeypoint.new(1, 0) })
			e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1) })
			e.Parent = root
		end
	end
	if mut.Rainbow then
		CollectionService:AddTag(model, "MutationRainbow")
	end
end

-- Nametag: urutan baris = nama monster, mutasi, ukuran, lalu rarity, lalu bar HP.
-- mutData = MutationConfig.Get(...), sizeData = SizeConfig.Get(...) (boleh nil)
local function addNameTag(model: Model, hum: Humanoid, title: string, rarityName: string, color: Color3, mutData: any, sizeData: any)
	local adornee = model.PrimaryPart
	local traitLines = (mutData and 1 or 0) + (sizeData and 1 or 0)
	local gui = Instance.new("BillboardGui")
	gui.Name = "NameTag"
	gui.Adornee = adornee
	gui.Size = UDim2.fromOffset(250, 62 + 18 * traitLines)
	gui.SizeOffset = Vector2.new(0, (9 * traitLines) / (62 + 18 * traitLines)) -- bagian bawah tag tetap di tempat
	gui.StudsOffsetWorldSpace = Vector3.new(0, model:GetExtentsSize().Y / 2 + 1.5, 0)
	gui.MaxDistance = 90
	gui.Parent = adornee

	local function label(y: number, h: number, text: string, textColor: Color3, size: number)
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.Position = UDim2.fromOffset(0, y)
		l.Size = UDim2.new(1, 0, 0, h)
		l.Font = UIStyle.Font
		l.TextSize = size
		l.Text = text
		l.TextColor3 = textColor
		UIStyle.textStroke(l, 2.5)
		l.Parent = gui
	end
	local y = 0
	label(y, 24, title, Color3.new(1, 1, 1), 20)
	y += 24
	if mutData then
		label(y, 18, mutData.Text, mutData.Color, 15)
		y += 18
	end
	if sizeData then
		label(y, 18, sizeData.Label:upper(), sizeData.Color, 15)
		y += 18
	end
	label(y, 18, rarityName, color, 15)
	y += 18

	local hpBar = UIStyle.bar(gui, {
		Position = UDim2.new(0.1, 0, 0, y + 4),
		Size = UDim2.new(0.8, 0, 0, 12),
		Thickness = 2,
	})
	local fill = hpBar.Fill

	-- Hanya berubah saat HP berubah (event-driven, bukan per frame)
	hum.HealthChanged:Connect(function(h)
		fill.Size = UDim2.fromScale(math.clamp(h / hum.MaxHealth, 0, 1), 1)
	end)
end

-- sizeName (opsional): trait ukuran (Big/Huge/Colossal/Titan) -> model diperbesar sebesar Scale-nya
function MonsterFactory.Build(monsterId: string, tierName: string, stats, sizeName: string?, mutationName: string?): Model
	local cfg = MonsterConfig.Monsters[monsterId]
	local tier = MonsterConfig.Tiers[tierName]
	local rarity = MonsterConfig.Rarities[cfg.Rarity]
	local size = SizeConfig.Get(sizeName)
	local totalScale = tier.Scale * (size and size.Scale or 1)

	local model
	local custom = customModels and customModels:FindFirstChild(monsterId)
	if custom then
		model = custom:Clone()
		-- Atribut "ModelScale" pada template = skala dasar model (mis. hasil impor 3D yang ukurannya raksasa).
		-- Skala tier/ukuran dikalikan terhadapnya. Jangan ScaleTo template secara permanen: skala model
		-- bisa ter-skala ulang saat place dimuat ulang.
		local modelScale = custom:GetAttribute("ModelScale") or 1
		model:SetAttribute("BaseScale", modelScale)
		if modelScale * totalScale ~= 1 then
			scaleModel(model, modelScale * totalScale)
		end
	else
		model = buildPlaceholder(cfg, totalScale)
	end
	model.Name = cfg.Name
	model:SetAttribute("ModelKey", monsterId) -- kunci model (nama template), dipakai MonsterAnimator
	model:SetAttribute("Size", size and sizeName or nil)
	local mut = MutationConfig.Get(mutationName)
	model:SetAttribute("Mutation", mut and mut.Key or nil)
	applyMutation(model, mutationName)

	local hum = model:FindFirstChildOfClass("Humanoid")
	assert(hum and model.PrimaryPart, "Model monster " .. monsterId .. " butuh Humanoid dan PrimaryPart")

	hum.MaxHealth = stats.HP
	hum.Health = stats.HP
	hum.WalkSpeed = stats.WalkSpeed
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	hum.BreakJointsOnDeath = false
	hum.RequiresNeck = false
	for _, state in DISABLED_STATES do
		hum:SetStateEnabled(state, false)
	end

	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.CollisionGroup = GROUP
		end
	end

	addNameTag(model, hum, tier.Prefix .. cfg.Name, cfg.Rarity, rarity.Color, mut, size)
	return model
end

---------------------------------------------------------------------
-- Ikon 3D untuk UI (Backpack / Hotbar): salinan ringan tiap monster (tanpa script, Humanoid, GUI)
-- di ReplicatedStorage.MonsterIcons agar client bisa menampilkannya di ViewportFrame.
-- Ukuran & mutasi tidak dibakar ke ikon; client menerapkan tampilan mutasi sendiri.
---------------------------------------------------------------------
local ICON_STRIP = {
	"Script", "LocalScript", "ModuleScript", "Humanoid", "Animator", "BillboardGui", "Sound",
	"ParticleEmitter", "Beam", "Trail", "Fire", "Smoke", "Sparkles",
}

function MonsterFactory.BuildIcon(monsterId: string): Model?
	local cfg = MonsterConfig.Monsters[monsterId]
	if not cfg then
		return nil
	end
	local custom = customModels and customModels:FindFirstChild(monsterId)
	local model = custom and custom:Clone() or buildPlaceholder(cfg, 1)
	local iconScale = custom and custom:GetAttribute("ModelScale")
	if iconScale and iconScale ~= 1 then
		scaleModel(model, iconScale) -- ikon memakai ukuran dasar yang sama dengan di dunia
	end
	for _, d in model:GetDescendants() do
		for _, className in ICON_STRIP do
			if d:IsA(className) then
				d:Destroy()
				break
			end
		end
	end
	model.Name = monsterId
	return model
end

function MonsterFactory.PublishIcons()
	local folder = ReplicatedStorage:FindFirstChild("MonsterIcons")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "MonsterIcons"
	end
	for id in MonsterConfig.Monsters do
		if not folder:FindFirstChild(id) then
			local icon = MonsterFactory.BuildIcon(id)
			if icon then
				icon.Parent = folder
			end
		end
	end
	folder.Parent = ReplicatedStorage
end
task.defer(MonsterFactory.PublishIcons)

return MonsterFactory