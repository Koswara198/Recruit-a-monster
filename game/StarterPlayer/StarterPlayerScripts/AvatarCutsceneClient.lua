local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Lighting = game:GetService("Lighting")

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local event = ReplicatedStorage:WaitForChild("AvatarCutsceneEvent")

local INTRO_TIME = 3.4
local DRAGON_TIME = 2.4
local RISE_TIME = 2.4
local DURATION = INTRO_TIME + 0.9 + DRAGON_TIME + RISE_TIME + 3.2

local function tween(obj, time, props)
	local t = TweenService:Create(obj, TweenInfo.new(time, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props)
	t:Play()
	return t
end

local function makeGui()
	local gui = Instance.new("ScreenGui")
	gui.Name = "AvatarCutsceneGui"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 10
	gui.Parent = player:WaitForChild("PlayerGui")

	local black = Instance.new("Frame")
	black.Name = "Blackout"
	black.BackgroundColor3 = Color3.new(0, 0, 0)
	black.BorderSizePixel = 0
	black.Size = UDim2.new(1, 0, 1, 0)
	black.BackgroundTransparency = 1
	black.Parent = gui

	local intro = Instance.new("TextLabel")
	intro.BackgroundTransparency = 1
	intro.AnchorPoint = Vector2.new(0.5, 0.5)
	intro.Position = UDim2.new(0.5, 0, 0.5, 0)
	intro.Size = UDim2.new(0.85, 0, 0, 120)
	intro.Font = Enum.Font.GothamMedium
	intro.Text = "Before anything the cosmos was empty,\nruled by lord of the void"
	intro.TextColor3 = Color3.fromRGB(220, 205, 255)
	intro.TextScaled = true
	intro.TextTransparency = 1
	intro.Parent = gui

	local function bar(anchorY, posY)
		local frame = Instance.new("Frame")
		frame.BackgroundColor3 = Color3.new(0, 0, 0)
		frame.BorderSizePixel = 0
		frame.AnchorPoint = Vector2.new(0, anchorY)
		frame.Position = UDim2.new(0, 0, posY, 0)
		frame.Size = UDim2.new(1, 0, 0, 0)
		frame.Parent = gui
		return frame
	end
	local topBar = bar(0, 0)
	local bottomBar = bar(1, 1)

	local title = Instance.new("TextLabel")
	title.BackgroundTransparency = 1
	title.AnchorPoint = Vector2.new(0.5, 0.5)
	title.Position = UDim2.new(0.5, 0, 0.8, 0)
	title.Size = UDim2.new(1, 0, 0, 64)
	title.Font = Enum.Font.GothamBlack
	title.Text = "VI   The Avatar Of Emptiness"
	title.TextColor3 = Color3.fromRGB(215, 180, 255)
	title.TextStrokeColor3 = Color3.fromRGB(60, 10, 110)
	title.TextStrokeTransparency = 0.15
	title.TextScaled = true
	title.TextTransparency = 1
	title.Parent = gui

	local flash = Instance.new("Frame")
	flash.BackgroundColor3 = Color3.fromRGB(190, 140, 255)
	flash.BorderSizePixel = 0
	flash.Size = UDim2.new(1, 0, 1, 0)
	flash.BackgroundTransparency = 1
	flash.Parent = gui

	return gui, black, intro, topBar, bottomBar, title, flash
end

local playing = false

event.OnClientEvent:Connect(function(spawnCF)
	if playing then
		return
	end
	playing = true

	local gui, black, intro, topBar, bottomBar, title, flash = makeGui()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local oldWalkSpeed = humanoid and humanoid.WalkSpeed or 16
	local oldJumpPower = humanoid and humanoid.JumpPower or 50
	local oldJumpHeight = humanoid and humanoid.JumpHeight or 7.2
	local oldCameraSubject = camera.CameraSubject
	if humanoid then
		humanoid.WalkSpeed = 0
		humanoid.JumpPower = 0
		humanoid.JumpHeight = 0
	end

	local oldAmbient = Lighting.Ambient
	local oldBrightness = Lighting.Brightness

	tween(black, 0.9, { BackgroundTransparency = 0 })
	task.wait(1.0)
	tween(intro, 1.1, { TextTransparency = 0 })
	task.wait(INTRO_TIME - 1.0)

	tween(intro, 0.35, { TextTransparency = 1 })
	flash.BackgroundTransparency = 0.15
	tween(flash, 0.9, { BackgroundTransparency = 1 })
	tween(black, 0.7, { BackgroundTransparency = 1 })
	tween(topBar, 0.8, { Size = UDim2.new(1, 0, 0.11, 0) })
	tween(bottomBar, 0.8, { Size = UDim2.new(1, 0, 0.11, 0) })
	tween(Lighting, 1.5, { Ambient = Color3.fromRGB(45, 25, 80), Brightness = 1 })

	camera.CameraType = Enum.CameraType.Scriptable
	local front = spawnCF.LookVector
	local right = spawnCF.RightVector
	local base = spawnCF.Position

	local shots = {
		{ 0.0, base + front * 17 + Vector3.new(0, 1.4, 0), base + Vector3.new(0, 1.2, 0), 0.1 },
		{ 0.1, base + front * 12 + right * 5 + Vector3.new(0, 3.0, 0), base + Vector3.new(0, 2.6, 0), 3.1 },
		{ 3.3, base + front * 10.5 - right * 5.5 + Vector3.new(0, 3.6, 0), base + Vector3.new(0, 2.6, 0), 2.4 },
		{ 5.8, base + front * 13.5 + Vector3.new(0, 4.6, 0), base + Vector3.new(0, 2.4, 0), 2.6 },
	}
	local sceneDuration = DURATION - INTRO_TIME
	local titleAt = 0.9 + DRAGON_TIME + RISE_TIME - 0.4
	local titleOffAt = sceneDuration - 1.1
	local attackShakeAt = 0.9 + DRAGON_TIME + RISE_TIME + 0.5

	local start = os.clock()
	local titleState = 0

	while true do
		local t = os.clock() - start
		if t >= sceneDuration then
			break
		end

		local camPos, lookAt = shots[1][2], shots[1][3]
		for i = 1, #shots do
			local shot = shots[i]
			if t >= shot[1] then
				local nextShot = shots[i + 1]
				if nextShot and t < nextShot[1] then
					local f = math.clamp((t - shot[1]) / shot[4], 0, 1)
					local eased = f * f * (3 - 2 * f)
					camPos = shot[2]:Lerp(nextShot[2], eased)
					lookAt = shot[3]:Lerp(nextShot[3], eased)
				else
					camPos, lookAt = shot[2], shot[3]
				end
			end
		end

		local shake = Vector3.zero
		local function addShake(at, length, strength)
			if t > at and t < at + length then
				local s = strength * (1 - (t - at) / length)
				shake += Vector3.new(
					(math.random() - 0.5) * s,
					(math.random() - 0.5) * s,
					(math.random() - 0.5) * s
				)
			end
		end
		addShake(0, 1.0, 0.35)
		addShake(attackShakeAt, 0.9, 0.25)

		camera.CFrame = CFrame.lookAt(camPos + shake, lookAt)

		if titleState == 0 and t >= titleAt then
			titleState = 1
			tween(title, 0.8, { TextTransparency = 0 })
		elseif titleState == 1 and t >= titleOffAt then
			titleState = 2
			tween(title, 0.8, { TextTransparency = 1 })
		end

		task.wait()
	end

	tween(Lighting, 1.2, { Ambient = oldAmbient, Brightness = oldBrightness })
	tween(topBar, 0.7, { Size = UDim2.new(1, 0, 0, 0) })
	tween(bottomBar, 0.7, { Size = UDim2.new(1, 0, 0, 0) })
	task.wait(0.75)
	gui:Destroy()
	camera.CameraSubject = oldCameraSubject
	camera.CameraType = Enum.CameraType.Custom
	if humanoid then
		humanoid.WalkSpeed = oldWalkSpeed
		humanoid.JumpPower = oldJumpPower
		humanoid.JumpHeight = oldJumpHeight
	end
	playing = false
end)
