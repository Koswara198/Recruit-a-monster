---------------------------------------------------------------------
-- RecruitOfferClient
-- Panel "Rekrut monster?" setelah roll rekrut berhasil: model 3D di tengah, nama, mutasi,
-- ukuran, dan peluang 1 in N. Pemain memilih Rekrut atau Lepaskan; keputusan dikirim ke server
-- (server yang memberi monster). Tidak dipilih dalam batas waktu = otomatis direkrut.
---------------------------------------------------------------------
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local offerRemote = remotes:WaitForChild("RecruitOffer")
local decisionRemote = remotes:WaitForChild("RecruitDecision")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local MonsterConfig = require(Shared:WaitForChild("MonsterConfig"))
local SizeConfig = require(Shared:WaitForChild("SizeConfig"))
local MutationConfig = require(Shared:WaitForChild("MutationConfig"))
local TraitUtil = require(Shared:WaitForChild("TraitUtil"))
local UIStyle = require(Shared:WaitForChild("UIStyle"))
local C = UIStyle.Colors

local WHITE = Color3.new(1, 1, 1)
local GRAY = Color3.fromRGB(150, 150, 160)

local gui = Instance.new("ScreenGui")
gui.Name = "RecruitOffer"
gui.ResetOnSpawn = false
gui.DisplayOrder = 12
gui.Parent = player:WaitForChild("PlayerGui")

local root = Instance.new("Frame")
root.Name = "Root"
root.AnchorPoint = Vector2.new(0.5, 0.5)
root.Position = UDim2.fromScale(0.5, 0.5)
root.Size = UDim2.fromOffset(360, 530)
root.BackgroundTransparency = 1
root.Visible = false
root.Parent = gui

local scale = Instance.new("UIScale")
scale.Parent = root

local function fit()
	local vp = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
	scale.Scale = math.clamp(math.min(vp.X / 400, vp.Y / 570), 0.5, 1)
end
fit()
if workspace.CurrentCamera then
	workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
end

local card = UIStyle.panel(root, { Size = UDim2.fromScale(1, 1), Thickness = 4 })
local stroke = card:FindFirstChild("Outline") :: UIStroke

local function label(y: number, h: number, size: number, ink: boolean?)
	local l = UIStyle.label(card, {
		Position = UDim2.fromOffset(0, y),
		Size = UDim2.new(1, 0, 0, h),
		TextSize = size,
		AlignX = Enum.TextXAlignment.Center,
		Color = ink and C.Ink or WHITE,
		NoStroke = ink,
	})
	return l
end

local title = label(10, 34, 26)
title.Text = "Rekrut monster?"

-- Area model 3D
local stage = Instance.new("Frame")
stage.Position = UDim2.fromOffset(80, 52)
stage.Size = UDim2.fromOffset(200, 200)
stage.BorderSizePixel = 0
stage.BackgroundColor3 = C.Gray
stage.Parent = card
UIStyle.corner(stage, 16)
UIStyle.outline(stage, 3)

local nameLabel = label(260, 36, 26)
nameLabel.TextScaled = true
nameLabel.Size = UDim2.new(1, -20, 0, 34)
nameLabel.Position = UDim2.fromOffset(10, 260)
local cap = Instance.new("UITextSizeConstraint")
cap.MaxTextSize = 26
cap.MinTextSize = 12
cap.Parent = nameLabel

local subLabel = label(296, 20, 15, true)

-- Baris keterangan: nama di kiri, nilai di kanan
local function row(y: number, key: string)
	local k = UIStyle.label(card, {
		Position = UDim2.fromOffset(28, y), Size = UDim2.fromOffset(140, 26),
		TextSize = 17, Color = C.Ink, NoStroke = true,
	})
	k.Text = key
	local v = UIStyle.label(card, {
		Position = UDim2.fromOffset(150, y), Size = UDim2.fromOffset(182, 26),
		TextSize = 18, AlignX = Enum.TextXAlignment.Right,
	})
	v.TextScaled = true
	local c = Instance.new("UITextSizeConstraint")
	c.MaxTextSize = 18
	c.MinTextSize = 10
	c.Parent = v
	return v
end
local mutValue = row(324, "Mutasi")
local sizeValue = row(352, "Ukuran")
local oddsValue = row(380, "Peluang muncul")

local chanceValue = row(408, "Peluang rekrut")

local timerLabel = label(438, 18, 14, true)

local acceptBtn = UIStyle.button(card, {
	Text = "Rekrut", Color = C.Green, TextSize = 24,
	Position = UDim2.fromOffset(24, 466), Size = UDim2.fromOffset(150, 48),
})
local releaseBtn = UIStyle.button(card, {
	Text = "Lepaskan", Color = C.Red, TextSize = 24,
	Position = UDim2.fromOffset(186, 466), Size = UDim2.fromOffset(150, 48),
})

---------------------------------------------------------------------
-- Model 3D (sama dengan ikon di Backpack)
---------------------------------------------------------------------
local function applyMutationLook(model: Model, mutKey: string?)
	local mut = MutationConfig.Get(mutKey)
	if not mut then
		return
	end
	local styles = mut.Styles
	local i = 0
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d.Name ~= "HumanoidRootPart" and d.Transparency < 0.9 then
			local n = d.Name:lower()
			if not (n:find("eye", 1, true) or n:find("pupil", 1, true)) then
				local style = styles[i % #styles + 1]
				i += 1
				local tint = style.Tint
				if style.Rainbow then
					tint = Color3.fromHSV((i * 0.17) % 1, 0.75, 1)
				end
				local textured = d:IsA("MeshPart") and (d.TextureID ~= "" or d:FindFirstChildOfClass("SurfaceAppearance") ~= nil)
				if textured then
					d.TextureID = ""
					local sa = d:FindFirstChildOfClass("SurfaceAppearance")
					if sa then
						sa:Destroy()
					end
					d.Color = tint
				else
					d.Color = d.Color:Lerp(tint, style.TintAmount)
				end
				d.Material = style.Material
				d.Reflectance = style.Reflectance
			end
		end
	end
end

local function placeCam(cam: Camera, p, angle: number)
	local dist = p.Radius / math.sin(math.rad(cam.FieldOfView) / 2) * 1.05
	local dir = (p.Look * 0.9 + p.Right * 0.55 + Vector3.new(0, 0.55, 0)).Unit
	dir = CFrame.Angles(0, angle, 0):VectorToWorldSpace(dir)
	cam.CFrame = CFrame.lookAt(p.Center + dir * dist, p.Center)
end

local viewport: ViewportFrame? = nil
local viewCam: Camera? = nil
local viewParams = nil
local angle = 0

local function buildViewport(monsterId: string, mutKey: string?)
	if viewport then
		viewport:Destroy()
		viewport = nil
	end
	local folder = ReplicatedStorage:FindFirstChild("MonsterIcons") or ReplicatedStorage:WaitForChild("MonsterIcons", 3)
	local template = folder and folder:FindFirstChild(monsterId)
	if not (template and template:IsA("Model")) then
		return
	end
	local vf = Instance.new("ViewportFrame")
	vf.BackgroundTransparency = 1
	vf.Size = UDim2.fromScale(1, 1)
	vf.Ambient = Color3.fromRGB(170, 170, 185)
	vf.LightColor = WHITE
	vf.LightDirection = Vector3.new(-0.5, -1, -0.6)
	local cam = Instance.new("Camera")
	cam.FieldOfView = 35
	cam.Parent = vf
	vf.CurrentCamera = cam
	local model = template:Clone()
	model:PivotTo(CFrame.identity)
	applyMutationLook(model, mutKey)
	model.Parent = vf
	local cf, size = model:GetBoundingBox()
	viewParams = { Center = cf.Position, Radius = size.Magnitude / 2, Look = cf.LookVector, Right = cf.RightVector }
	viewCam = cam
	viewport = vf
	angle = 0
	placeCam(cam, viewParams, angle)
	vf.Parent = stage
end

---------------------------------------------------------------------
-- Tampilkan / sembunyikan
---------------------------------------------------------------------
local current = nil -- { Id, Expires }

local function hide()
	current = nil
	root.Visible = false
	if viewport then
		viewport:Destroy()
		viewport = nil
	end
end

local function decide(accept: boolean)
	local offer = current
	if not offer then
		return
	end
	hide()
	decisionRemote:FireServer(offer.Id, accept)
end
acceptBtn.Activated:Connect(function()
	decide(true)
end)
releaseBtn.Activated:Connect(function()
	decide(false)
end)

local function show(id, monsterId, tierName, sizeName, mutKey, expires, chance)
	local cfg = MonsterConfig.Monsters[monsterId]
	if not cfg then
		decisionRemote:FireServer(id, true)
		return
	end
	local rarity = MonsterConfig.Rarities[cfg.Rarity]
	local tier = MonsterConfig.Tiers[tierName]
	local mut = MutationConfig.Get(mutKey)
	local size = SizeConfig.Get(sizeName)
	local top = mut or size

	current = { Id = id, Expires = expires }

	nameLabel.Text = (tier and tier.Prefix or "") .. cfg.Name
	nameLabel.TextColor3 = top and top.Color or rarity.Color
	stroke.Color = top and top.Color or rarity.Color
	stage.BackgroundColor3 = rarity.Color:Lerp(WHITE, 0.55)
	subLabel.Text = cfg.Rarity .. " • " .. cfg.Role

	if mut then
		mutValue.Text = mut.Text
		mutValue.TextColor3 = mut.Color
	else
		mutValue.Text = "Tidak ada"
		mutValue.TextColor3 = GRAY
	end
	if size then
		sizeValue.Text = size.Label:upper()
		sizeValue.TextColor3 = size.Color
	else
		sizeValue.Text = "Normal"
		sizeValue.TextColor3 = GRAY
	end
	if size or mut then
		oddsValue.Text = "1 in " .. TraitUtil.Format(TraitUtil.Chance(sizeName, mutKey)):sub(3)
		oddsValue.TextColor3 = top.Color
	else
		oddsValue.Text = "1 in 1 (normal)"
		oddsValue.TextColor3 = GRAY
	end

	-- Peluang rekrut yang tadi berhasil (sudah termasuk skill, pass, Lucky Day, dll.)
	local pct = string.format("%g", math.floor(chance * 1000 + 0.5) / 10) .. "%"
	chanceValue.Text = ("%s  (%s)"):format(pct, TraitUtil.Format(chance))
	chanceValue.TextColor3 = C.Green

	buildViewport(monsterId, mutKey)

	root.Visible = true
	scale.Scale = 0.01
	fit()
	local target = scale.Scale
	scale.Scale = target * 0.8
	TweenService:Create(scale, TweenInfo.new(0.25, Enum.EasingStyle.Back), { Scale = target }):Play()
end

RunService.RenderStepped:Connect(function(dt)
	if not current then
		return
	end
	if viewCam and viewParams then
		angle += dt * 0.9
		placeCam(viewCam, viewParams, angle)
	end
	local left = current.Expires - workspace:GetServerTimeNow()
	if left <= 0 then
		hide() -- server merekrut otomatis
		return
	end
	timerLabel.Text = ("Otomatis direkrut dalam %ds"):format(math.ceil(left))
end)

offerRemote.OnClientEvent:Connect(function(id, monsterId, tierName, sizeName, mutKey, expires, chance)
	if type(id) ~= "number" or type(monsterId) ~= "string" or type(expires) ~= "number" then
		return
	end
	show(id, monsterId, tierName, sizeName, mutKey, expires, type(chance) == "number" and chance or 0)
end)
