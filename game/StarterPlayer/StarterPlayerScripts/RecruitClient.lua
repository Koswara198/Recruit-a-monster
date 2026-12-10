local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local resultRemote = remotes:WaitForChild("RecruitResult")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local MonsterConfig = require(Shared:WaitForChild("MonsterConfig"))
local SizeConfig = require(Shared:WaitForChild("SizeConfig"))
local MutationConfig = require(Shared:WaitForChild("MutationConfig"))
local TraitUtil = require(Shared:WaitForChild("TraitUtil"))
local UIStyle = require(Shared:WaitForChild("UIStyle"))
local C = UIStyle.Colors

local WHITE = Color3.new(1, 1, 1)
local GRAY = Color3.fromRGB(150, 150, 160)
local GREEN = Color3.fromRGB(90, 225, 110)
local RED = Color3.fromRGB(245, 85, 80)

local gui = Instance.new("ScreenGui")
gui.Name = "RecruitHUD"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

---------------------------------------------------------------------
-- Counter jumlah monster (di bawah pill Plot)
---------------------------------------------------------------------
local countPill = UIStyle.pill(gui, {
	Name = "MonsterCount",
	Position = UDim2.fromOffset(16, 198),
	Size = UDim2.fromOffset(250, 28),
	Text = "",
	TextSize = 16,
})
local count = countPill.Label

local function refreshCount()
	local maxInv = player:GetAttribute("MaxInventory") or MonsterConfig.MaxInventory
	count.Text = ("Monster: %d / %s"):format(player:GetAttribute("MonsterCount") or 0, maxInv >= 1000000 and "Unlimited" or tostring(maxInv))
end
player:GetAttributeChangedSignal("MonsterCount"):Connect(refreshCount)
player:GetAttributeChangedSignal("MaxInventory"):Connect(refreshCount)
refreshCount()

---------------------------------------------------------------------
-- Popup hasil rekrut
---------------------------------------------------------------------
local group = Instance.new("CanvasGroup")
group.AnchorPoint = Vector2.new(0.5, 0)
group.Position = UDim2.new(0.5, 0, 0, 76)
group.Size = UDim2.fromOffset(320, 116)
group.BackgroundTransparency = 1
group.GroupTransparency = 1
group.Parent = gui
group.Visible = false

local scale = Instance.new("UIScale")
scale.Parent = group

-- Panel putih; warna outline berubah mengikuti hasil/rarity
local card = UIStyle.panel(group, { Size = UDim2.new(1, -8, 1, -8), Position = UDim2.fromOffset(4, 4), Thickness = 4 })
local stroke = card:FindFirstChild("Outline") :: UIStroke
stroke.Color = GRAY

local function makeLabel(y: number, h: number, size: number)
	return UIStyle.label(card, {
		Position = UDim2.fromOffset(0, y),
		Size = UDim2.new(1, 0, 0, h),
		TextSize = size,
		AlignX = Enum.TextXAlignment.Center,
	})
end
local title = makeLabel(8, 26, 20)
local nameLabel = makeLabel(36, 38, 30)
local info = UIStyle.label(card, {
	Position = UDim2.fromOffset(0, 76),
	Size = UDim2.new(1, 0, 0, 24),
	TextSize = 15,
	Color = C.Ink,
	NoStroke = true,
	AlignX = Enum.TextXAlignment.Center,
})

-- Peluang dalam bentuk "1/N" (0.1 -> 1/10, 0.85 -> 1/1.2)
local function odds(chance: number): string
	return TraitUtil.Format(chance)
end

-- Baris trait di bawah nama monster: mutasi dulu, lalu ukuran. Kartu memanjang sesuai jumlah baris.
local mutLabel = makeLabel(76, 22, 18)
local sizeLabel = makeLabel(98, 22, 18)
mutLabel.Visible = false
sizeLabel.Visible = false

local function layoutTraits(mut: any, size: any)
	local y = 76
	mutLabel.Visible = mut ~= nil
	if mut then
		mutLabel.Text = mut.Text
		mutLabel.TextColor3 = mut.Color
		mutLabel.Position = UDim2.fromOffset(0, y)
		y += 22
	end
	sizeLabel.Visible = size ~= nil
	if size then
		sizeLabel.Text = size.Label:upper()
		sizeLabel.TextColor3 = size.Color
		sizeLabel.Position = UDim2.fromOffset(0, y)
		y += 22
	end
	info.Position = UDim2.fromOffset(0, y)
	group.Size = UDim2.fromOffset(320, 116 + (y - 76))
end

---------------------------------------------------------------------
-- Efek visual rekrut berhasil: makin langka rarity-nya, makin megah.
--  Sparks : jumlah percikan   Ring/Ring2 : gelombang di tanah   Pillar : tinggi pilar cahaya (0 = tanpa)
--  Flash  : kilat layar (0 = tanpa, 1 = putih penuh)
-- Trait ukuran (Big..Titan) menambah percikan, gelombang, dan pilar dengan warna ukurannya.
---------------------------------------------------------------------
local Debris = game:GetService("Debris")

local RARITY_FX = {
	Common    = { Sparks = 12,  Ring = false, Ring2 = false, Pillar = 0,   Flash = 0 },
	Uncommon  = { Sparks = 22,  Ring = false, Ring2 = false, Pillar = 0,   Flash = 0 },
	Rare      = { Sparks = 34,  Ring = true,  Ring2 = false, Pillar = 0,   Flash = 0 },
	Epic      = { Sparks = 50,  Ring = true,  Ring2 = false, Pillar = 40,  Flash = 0 },
	Legendary = { Sparks = 80,  Ring = true,  Ring2 = true,  Pillar = 70,  Flash = 0.35 },
	Secret    = { Sparks = 110, Ring = true,  Ring2 = true,  Pillar = 100, Flash = 0.5 },
	Abyss     = { Sparks = 150, Ring = true,  Ring2 = true,  Pillar = 140, Flash = 0.65 },
}

local fxGui = Instance.new("ScreenGui")
fxGui.Name = "RecruitFx"
fxGui.ResetOnSpawn = false
fxGui.IgnoreGuiInset = true
fxGui.DisplayOrder = 20
fxGui.Parent = player:WaitForChild("PlayerGui")

local flash = Instance.new("Frame")
flash.Name = "Flash"
flash.Size = UDim2.fromScale(1, 1)
flash.BackgroundColor3 = WHITE
flash.BackgroundTransparency = 1
flash.BorderSizePixel = 0
flash.Active = false
flash.Parent = fxGui

local function newPart(position: Vector3, size: Vector3): Part
	local p = Instance.new("Part")
	p.Name = "RecruitFxPart"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Size = size
	p.Position = position
	p.Parent = workspace
	return p
end

local function addSparks(parent: Instance, color: Color3, size: number, amount: number)
	local e = Instance.new("ParticleEmitter")
	e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	e.Color = ColorSequence.new(color)
	e.LightEmission = 1
	e.Rate = 0
	e.Lifetime = NumberRange.new(0.7, 1.4)
	e.Speed = NumberRange.new(14, 32)
	e.SpreadAngle = Vector2.new(180, 180)
	e.Acceleration = Vector3.new(0, -18, 0)
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, size), NumberSequenceKeypoint.new(1, 0) })
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1) })
	e.Parent = parent
	e:Emit(amount)
end

local function ring(position: Vector3, color: Color3, radius: number, delay: number)
	task.delay(delay, function()
		local p = newPart(position + Vector3.new(0, 0.3, 0), Vector3.new(0.3, 2, 2))
		p.Shape = Enum.PartType.Cylinder
		p.Material = Enum.Material.Neon
		p.Color = color
		p.Transparency = 0.15
		p.CFrame = CFrame.new(p.Position) * CFrame.Angles(0, 0, math.pi / 2)
		TweenService:Create(p, TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(0.3, radius * 2, radius * 2),
			Transparency = 1,
		}):Play()
		Debris:AddItem(p, 1)
	end)
end

local function pillar(position: Vector3, color: Color3, height: number)
	local p = newPart(position + Vector3.new(0, height / 2, 0), Vector3.new(height, 5, 5))
	p.Shape = Enum.PartType.Cylinder
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Transparency = 0.35
	p.CFrame = CFrame.new(p.Position) * CFrame.Angles(0, 0, math.pi / 2) -- sumbu silinder tegak
	TweenService:Create(p, TweenInfo.new(1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(height, 0.4, 0.4),
		Transparency = 1,
	}):Play()
	Debris:AddItem(p, 1.2)
end

local function playRecruitFx(pos: any, rarityName: string, sizeName: string?, mutationName: string?)
	local fx = RARITY_FX[rarityName]
	local rarity = MonsterConfig.Rarities[rarityName]
	if not fx or not rarity then
		return
	end
	local char = player.Character
	if typeof(pos) ~= "Vector3" then
		local root = char and char:FindFirstChild("HumanoidRootPart")
		if not root then
			return
		end
		pos = root.Position
	end

	-- Turunkan efek ke permukaan tanah di bawah titik itu
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore = { workspace:FindFirstChild("WildMonsters"), workspace:FindFirstChild("Army"), char }
	for i = #ignore, 1, -1 do
		if not ignore[i] then
			table.remove(ignore, i)
		end
	end
	params.FilterDescendantsInstances = ignore
	local hit = workspace:Raycast(pos, Vector3.new(0, -40, 0), params)
	local ground = hit and hit.Position or pos

	local size = SizeConfig.Get(sizeName)
	local rank = size and SizeConfig.Rank[sizeName] or 0

	local anchor = newPart(pos + Vector3.new(0, 1, 0), Vector3.one)
	anchor.Transparency = 1
	addSparks(anchor, rarity.Color, 1.4, fx.Sparks)
	if size then
		addSparks(anchor, size.Color, 2, 20 * rank)
	end
	local mutation = MutationConfig.Get(mutationName)
	if mutation then
		-- Mutasi yang menumpuk: tiap mutasi menambah percikan & gelombang warnanya sendiri
		for i, name in mutation.Names do
			local m = MutationConfig.Mutations[name]
			local mrank = MutationConfig.Rank[name]
			if m.Rainbow then
				for h = 0, 5 do
					addSparks(anchor, Color3.fromHSV(h / 6, 0.85, 1), 2, 14)
				end
			else
				addSparks(anchor, m.Color, 2, 28 + 12 * mrank)
			end
			ring(ground, m.Color, 10 + 5 * mrank, 0.05 * i)
		end
		if mutation.Rank >= 2 or mutation.Count >= 2 then
			pillar(ground, mutation.Color, 45 + 15 * mutation.Rank + 20 * (mutation.Count - 1))
		end
	end
	Debris:AddItem(anchor, 2.5)

	if fx.Ring then
		ring(ground, rarity.Color, 12 + fx.Sparks * 0.1, 0)
	end
	if fx.Ring2 then
		ring(ground, rarity.Color:Lerp(WHITE, 0.5), 24 + fx.Sparks * 0.1, 0.18)
	end
	if size then
		ring(ground, size.Color, 8 + 7 * rank, 0.1)
	end
	if fx.Pillar > 0 then
		pillar(ground, rarity.Color, fx.Pillar)
	end
	if size and rank >= 3 then
		pillar(ground, size.Color, 50 + rank * 20)
	end
	if fx.Flash > 0 then
		flash.BackgroundColor3 = rarity.Color:Lerp(WHITE, 0.5)
		flash.BackgroundTransparency = 1 - fx.Flash
		TweenService:Create(flash, TweenInfo.new(0.7), { BackgroundTransparency = 1 }):Play()
	end
end

local function percent(chance: number): string
	return string.format("%g", math.floor(chance * 1000 + 0.5) / 10) .. "%"
end

local function present(status: string, monsterId: string, tierName: string, chance: number, sizeName: string?, pos: any, mutationName: string?, fast: boolean)
	local cfg = MonsterConfig.Monsters[monsterId]
	if not cfg then
		return
	end
	local rarity = MonsterConfig.Rarities[cfg.Rarity]
	local tier = MonsterConfig.Tiers[tierName]
	local mut = MutationConfig.Get(mutationName)
	local size = SizeConfig.Get(sizeName)
	local top = mut or size -- warna utama: mutasi lebih dulu, lalu ukuran
	local fullName = (tier and tier.Prefix or "") .. cfg.Name
	layoutTraits(nil, nil)
	group.Visible = true

	group.GroupTransparency = 1
	scale.Scale = 0.85
	TweenService:Create(group, TweenInfo.new(0.2), { GroupTransparency = 0 }):Play()
	TweenService:Create(scale, TweenInfo.new(0.2, Enum.EasingStyle.Back), { Scale = 1 }):Play()

	if status == "Full" then
		title.Text = "Inventory penuh!"
		title.TextColor3 = RED
		nameLabel.Text = cfg.Name
		nameLabel.TextColor3 = GRAY
		stroke.Color = RED
		info.Text = "Tidak bisa merekrut. Kosongkan inventory."
	else
		-- Fase 1: suspense (hasil sudah ditentukan server, ini murni animasi)
		title.Text = "Mencoba merekrut..."
		title.TextColor3 = WHITE
		nameLabel.Text = "???"
		nameLabel.TextColor3 = GRAY
		stroke.Color = UIStyle.Outline
		info.Text = ("Peluang: %s  (%s)"):format(odds(chance), percent(chance))
		task.wait(fast and 0.3 or 0.9)

		-- Fase 2: reveal
		nameLabel.Text = fullName
		if status == "Success" then
			layoutTraits(mut, size) -- urutan: nama monster, mutasi, ukuran
			-- Pengumuman peluang gabungan semua trait yang didapat (ukuran x tiap mutasi)
			title.Text = top and ("LANGKA!  " .. odds(TraitUtil.Chance(sizeName, mutationName))) or "REKRUT BERHASIL!"
			title.TextColor3 = top and top.Color or GREEN
			nameLabel.TextColor3 = top and top.Color or rarity.Color
			stroke.Color = top and top.Color or rarity.Color
			local statMult = (size and size.StatMult or 1) * (mut and mut.StatMult or 1)
			info.Text = cfg.Rarity .. " • " .. cfg.Role .. (top and ("  •  x" .. string.format("%g", statMult) .. " stat") or "")
			scale.Scale = 1.12
			TweenService:Create(scale, TweenInfo.new(0.25, Enum.EasingStyle.Back), { Scale = 1 }):Play()
			task.spawn(playRecruitFx, pos, cfg.Rarity, sizeName, mutationName) -- efek visual menurut rarity, ukuran, mutasi
		else
			title.Text = "Gagal merekrut"
			title.TextColor3 = RED
			nameLabel.TextColor3 = GRAY
			stroke.Color = UIStyle.Outline
			info.Text = ("Peluang tadi %s (%s). Coba lagi!"):format(odds(chance), percent(chance))
		end
	end

	task.wait(fast and 0.8 or 2.2)
end

-- Antrean: hasil yang datang beruntun ditampilkan satu per satu (lebih cepat jika antrean panjang)
local queue = {}
local busy = false

local function process()
	if busy then
		return
	end
	busy = true
	while #queue > 0 do
		local item = table.remove(queue, 1)
		present(item[1], item[2], item[3], item[4], item[5], item[6], item[7], #queue > 0)
		if #queue == 0 then
			TweenService:Create(group, TweenInfo.new(0.3), { GroupTransparency = 1 }):Play()
			task.wait(0.3) -- jika ada hasil baru saat menunggu, loop lanjut
		end
	end
	group.Visible = false
	busy = false
end

resultRemote.OnClientEvent:Connect(function(status, monsterId, tierName, chance, sizeName, pos, mutationName)
	if type(status) ~= "string" or type(monsterId) ~= "string" or type(chance) ~= "number" then
		return
	end
	table.insert(queue, { status, monsterId, tierName, chance, sizeName, typeof(pos) == "Vector3" and pos or nil, mutationName })
	task.spawn(process)
end)
