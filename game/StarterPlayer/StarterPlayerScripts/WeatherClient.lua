---------------------------------------------------------------------
-- WeatherClient
-- Visual cuaca server: warna layar + partikel hujan/salju yang mengikuti kamera.
-- Status dibaca dari workspace attribute "Weather" (Rain | Snow | Storm | "").
---------------------------------------------------------------------
local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ShopConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ShopConfig"))

local cc = Instance.new("ColorCorrectionEffect")
cc.Name = "WeatherCC"
cc.Parent = Lighting

local anchor = Instance.new("Part")
anchor.Name = "WeatherEmitterAnchor"
anchor.Anchored = true
anchor.CanCollide = false
anchor.CanQuery = false
anchor.CanTouch = false
anchor.Transparency = 1
anchor.Size = Vector3.new(90, 1, 90)
anchor.Parent = workspace

local function makeEmitter(props)
	local e = Instance.new("ParticleEmitter")
	e.Enabled = false
	e.EmissionDirection = Enum.NormalId.Bottom
	e.Shape = Enum.ParticleEmitterShape.Box
	e.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	for k, v in props do
		e[k] = v
	end
	e.Parent = anchor
	return e
end

local rain = makeEmitter({
	Rate = 450, Lifetime = NumberRange.new(0.8), Speed = NumberRange.new(85, 95),
	Size = NumberSequence.new(0.18), Orientation = Enum.ParticleOrientation.VelocityParallel,
	Color = ColorSequence.new(Color3.fromRGB(170, 195, 230)), Transparency = NumberSequence.new(0.35),
	LightEmission = 0.2, LockedToPart = false,
})
local heavyRain = makeEmitter({
	Rate = 800, Lifetime = NumberRange.new(0.7), Speed = NumberRange.new(100, 115),
	Size = NumberSequence.new(0.2), Orientation = Enum.ParticleOrientation.VelocityParallel,
	Color = ColorSequence.new(Color3.fromRGB(150, 170, 210)), Transparency = NumberSequence.new(0.3),
	Acceleration = Vector3.new(-18, 0, 0),
})
local snow = makeEmitter({
	Rate = 220, Lifetime = NumberRange.new(6), Speed = NumberRange.new(6, 10),
	Size = NumberSequence.new(0.35), Color = ColorSequence.new(Color3.new(1, 1, 1)),
	Transparency = NumberSequence.new(0.1), Drag = 1, RotSpeed = NumberRange.new(-40, 40),
	Acceleration = Vector3.new(2, 0, 1),
})

local clover = makeEmitter({
	Rate = 60, Lifetime = NumberRange.new(5), Speed = NumberRange.new(5, 9),
	Size = NumberSequence.new(0.45), Color = ColorSequence.new(Color3.fromRGB(150, 255, 110), Color3.fromRGB(255, 225, 90)),
	LightEmission = 0.8, RotSpeed = NumberRange.new(-90, 90),
})

local emittersFor = { LuckyDay = { clover }, Rain = { rain }, Storm = { heavyRain }, Snow = { snow } }
local current = ""

local function apply(key: string)
	current = key
	local w = ShopConfig.Weathers[key]
	for _, list in emittersFor do
		for _, e in list do
			e.Enabled = false
		end
	end
	if w then
		for _, e in emittersFor[key] do
			e.Enabled = true
		end
	end
	TweenService:Create(cc, TweenInfo.new(2), {
		TintColor = w and w.Tint or Color3.new(1, 1, 1),
		Brightness = w and w.Brightness or 0,
		Saturation = w and w.Saturation or 0,
	}):Play()
end

RunService.RenderStepped:Connect(function()
	local cam = workspace.CurrentCamera
	if cam and current ~= "" then
		anchor.CFrame = CFrame.new(cam.CFrame.Position + Vector3.new(0, 38, 0))
	end
end)

-- Badai: kilatan layar sesekali
task.spawn(function()
	while true do
		task.wait(math.random(6, 14))
		if current == "Storm" then
			local base = ShopConfig.Weathers.Storm.Brightness
			cc.Brightness = 0.35
			TweenService:Create(cc, TweenInfo.new(0.6), { Brightness = base }):Play()
		end
	end
end)

local function onChanged()
	local key = workspace:GetAttribute("Weather") or ""
	if key ~= current then
		apply(key)
	end
end
workspace:GetAttributeChangedSignal("Weather"):Connect(onChanged)
onChanged()
