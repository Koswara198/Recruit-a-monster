---------------------------------------------------------------------
-- MonsterFxClient
-- Menggambar proyektil & efek dampak monster di sisi client (tanpa membebani server).
-- Server mengirim lewat Remotes.MonsterFx:
--   ("Projectile", from, to, color, size, travel)
--   ("Impact", pos, color, size, delay)
---------------------------------------------------------------------
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("MonsterFx")

local fxFolder = Instance.new("Folder")
fxFolder.Name = "MonsterFx"
fxFolder.Parent = workspace

local MAX_PROJECTILES = 40 -- batas proyektil bersamaan (cegah lag saat banyak monster menembak)
local active = {}

local function newPart(color: Color3, size: number): Part
	local p = Instance.new("Part")
	p.Shape = Enum.PartType.Ball
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Size = Vector3.one * size
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	return p
end

local function burst(pos: Vector3, color: Color3, size: number)
	local p = newPart(color, size * 0.5)
	p.Transparency = 0.2
	p.Position = pos
	p.Parent = fxFolder
	TweenService:Create(p, TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.one * size * 2.2,
		Transparency = 1,
	}):Play()

	local em = Instance.new("ParticleEmitter")
	em.Color = ColorSequence.new(color)
	em.LightEmission = 1
	em.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, size * 0.5), NumberSequenceKeypoint.new(1, 0) })
	em.Lifetime = NumberRange.new(0.25, 0.45)
	em.Speed = NumberRange.new(6, 14)
	em.SpreadAngle = Vector2.new(180, 180)
	em.Drag = 3
	em.Rate = 0
	em.Parent = p
	em:Emit(10)
	Debris:AddItem(p, 0.6)
end

local function launch(from: Vector3, to: Vector3, color: Color3, size: number, travel: number)
	if #active >= MAX_PROJECTILES then
		return
	end
	local p = newPart(color, size)
	p.Position = from

	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, size * 0.45, 0)
	a0.Parent = p
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -size * 0.45, 0)
	a1.Parent = p
	local trail = Instance.new("Trail")
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = 0.25
	trail.Color = ColorSequence.new(color)
	trail.LightEmission = 1
	trail.Transparency = NumberSequence.new(0.1, 1)
	trail.Parent = p

	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 8
	light.Brightness = 2
	light.Parent = p

	p.Parent = fxFolder
	table.insert(active, {
		Part = p,
		From = from,
		To = to,
		Start = os.clock(),
		Travel = math.max(travel, 0.05),
		Color = color,
		Size = size,
		Arc = math.min((to - from).Magnitude * 0.06, 3),
	})
end

RunService.RenderStepped:Connect(function()
	local now = os.clock()
	for i = #active, 1, -1 do
		local pr = active[i]
		local a = (now - pr.Start) / pr.Travel
		if a >= 1 or not pr.Part.Parent then
			if pr.Part.Parent then
				pr.Part:Destroy()
				burst(pr.To, pr.Color, pr.Size)
			end
			table.remove(active, i)
		else
			pr.Part.Position = pr.From:Lerp(pr.To, a) + Vector3.new(0, math.sin(a * math.pi) * pr.Arc, 0)
		end
	end
end)

remote.OnClientEvent:Connect(function(kind, ...)
	if kind == "Projectile" then
		local from, to, color, size, travel = ...
		if typeof(from) ~= "Vector3" or typeof(to) ~= "Vector3" or typeof(color) ~= "Color3"
			or type(size) ~= "number" or type(travel) ~= "number" then
			return
		end
		launch(from, to, color, math.clamp(size, 0.2, 6), math.clamp(travel, 0.05, 1))
	elseif kind == "Impact" then
		local pos, color, size, delay = ...
		if typeof(pos) ~= "Vector3" or typeof(color) ~= "Color3" or type(size) ~= "number" or type(delay) ~= "number" then
			return
		end
		task.delay(math.clamp(delay, 0, 1), burst, pos, color, math.clamp(size, 0.2, 6))
	end
end)
