local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ContextActionService = game:GetService("ContextActionService")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local attackRemote = remotes:WaitForChild("Attack")
local fxRemote = remotes:WaitForChild("CombatFx")
local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))
local UIStyle = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UIStyle"))
local SFXController = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("SFXController"))

local gui = Instance.new("ScreenGui")
gui.Name = "CombatHUD"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

---------------------------------------------------------------------
-- Input serangan: klik kiri / F (PC), tombol layar (mobile). Tahan untuk auto-attack.
---------------------------------------------------------------------
local lastSwing = 0
local holding = false

---------------------------------------------------------------------
-- Animasi ayunan pedang (dimainkan di Animator karakter, jadi pemain lain ikut melihat)
---------------------------------------------------------------------
local SWING_ANIM_ID = "rbxassetid://101262720857283"
local SWING_START = 0.4 -- bagian awal klip (diam) dilewati
local SWING_END = 1.75 -- bagian akhir klip (pemulihan panjang) dipotong

local swingTrack: AnimationTrack? = nil
local swingToken = 0

local function loadSwingTrack(char: Model)
	swingTrack = nil
	local hum = char:WaitForChild("Humanoid") :: Humanoid
	local animator = hum:WaitForChild("Animator") :: Animator
	local anim = Instance.new("Animation")
	anim.AnimationId = SWING_ANIM_ID
	local ok, track = pcall(function()
		return animator:LoadAnimation(anim)
	end)
	if not ok then
		warn("[Combat] Gagal memuat animasi serang:", track)
		return
	end
	track.Looped = false
	track.Priority = Enum.AnimationPriority.Action
	swingTrack = track
end

local function playSwing(cooldown: number)
	local track = swingTrack
	if not track then
		return
	end
	-- Percepat klip supaya satu ayunan muat dalam cooldown serangan
	local speed = (SWING_END - SWING_START) / math.max(cooldown * 0.95, 0.15)
	swingToken += 1
	local myToken = swingToken
	track:Play(0.05, 1, speed)
	track.TimePosition = SWING_START
	task.delay((SWING_END - SWING_START) / speed, function()
		if myToken == swingToken and track.IsPlaying then
			track:Stop(0.1)
		end
	end)
end

player.CharacterAdded:Connect(function(char)
	task.spawn(loadSwingTrack, char)
end)
if player.Character then
	task.spawn(loadSwingTrack, player.Character)
end

-- Pedang selalu dipegang: sembunyikan hotbar supaya tidak bisa di-unequip
task.spawn(function()
	for _ = 1, 10 do
		if pcall(function()
			game:GetService("StarterGui"):SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
		end) then
			break
		end
		task.wait(0.5)
	end
end)

local function swing()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then
		return
	end
	local cd = player:GetAttribute("AttackCooldown") or GameConfig.Combat.PlayerBase.AttackCooldown
	local now = os.clock()
	if now - lastSwing < cd then
		return
	end
	lastSwing = now
	playSwing(cd)
	SFXController.Play("SwordSwing")
	attackRemote:FireServer() -- tanpa argumen: server yang memilih target
end

local function onAttackAction(_, state: Enum.UserInputState)
	if state == Enum.UserInputState.Begin then
		if holding then
			return Enum.ContextActionResult.Pass
		end
		holding = true
		task.spawn(function()
			while holding do
				swing()
				task.wait(0.05)
			end
		end)
	else
		holding = false
	end
	return Enum.ContextActionResult.Pass
end

ContextActionService:BindAction("Attack", onAttackAction, true, Enum.UserInputType.MouseButton1, Enum.KeyCode.F)
ContextActionService:SetTitle("Attack", "Attack")
ContextActionService:SetPosition("Attack", UDim2.new(1, -150, 1, -146))
UIStyle.styleActionButton("Attack", UIStyle.Colors.Red)

---------------------------------------------------------------------
-- Efek: angka damage + flash saat monster terkena
---------------------------------------------------------------------
local function floatText(pos: Vector3, text: string, color: Color3)
	local anchor = Instance.new("Part")
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.Transparency = 1
	anchor.Size = Vector3.one * 0.2
	anchor.Position = pos
	anchor.Parent = workspace

	local bb = Instance.new("BillboardGui")
	bb.Adornee = anchor
	bb.Size = UDim2.fromOffset(160, 44)
	bb.AlwaysOnTop = true
	local startOffset = Vector3.new(math.random(-10, 10) / 10, 0, 0)
	bb.StudsOffset = startOffset
	bb.Parent = anchor

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = UIStyle.Font
	label.TextSize = 30
	label.Text = text
	label.TextColor3 = color
	local textStroke = UIStyle.textStroke(label, 3.5)
	label.Parent = bb

	local info = TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(bb, info, { StudsOffset = startOffset + Vector3.new(0, 3, 0) }):Play()
	TweenService:Create(label, info, { TextTransparency = 1 }):Play()
	TweenService:Create(textStroke, info, { Transparency = 1 }):Play()
	Debris:AddItem(anchor, 0.8)
end

local function flash(model: Instance)
	if typeof(model) ~= "Instance" or not model.Parent then
		return
	end
	local old = model:FindFirstChild("HitFlash")
	if old then
		old:Destroy()
	end
	local h = Instance.new("Highlight")
	h.Name = "HitFlash"
	h.FillColor = Color3.new(1, 1, 1)
	h.FillTransparency = 0.4
	h.OutlineTransparency = 1
	h.Parent = model
	Debris:AddItem(h, 0.1)
end

fxRemote.OnClientEvent:Connect(function(kind, pos, amount, model)
	if typeof(pos) ~= "Vector3" or type(amount) ~= "number" then
		return
	end
	if kind == "Dealt" then
		floatText(pos, tostring(amount), Color3.fromRGB(255, 235, 120))
		flash(model)
		SFXController.Play("Hit")
		if typeof(model) == "Instance" then
			local hum = model:FindFirstChildOfClass("Humanoid")
			if hum and hum.Health <= 0 then
				SFXController.Play("Kill")
				task.delay(0.05, SFXController.Play, "KillDing")
			end
		end
	elseif kind == "Taken" then
		floatText(pos, "-" .. amount, Color3.fromRGB(255, 90, 90))
		SFXController.Play("PlayerHurt")
	elseif kind == "AllyHit" then
		floatText(pos, "-" .. amount, Color3.fromRGB(255, 170, 70))
	elseif kind == "Heal" then
		floatText(pos, "+" .. amount, Color3.fromRGB(110, 255, 140))
	elseif kind == "Gold" then
		floatText(pos, "+" .. amount .. " Gold", Color3.fromRGB(255, 215, 80))
		SFXController.Play("Gold")
	elseif kind == "Diamond" then
		floatText(pos, "+" .. amount .. " Diamond", Color3.fromRGB(90, 225, 255))
		SFXController.Play("Gold", 1.12)
	end
end)