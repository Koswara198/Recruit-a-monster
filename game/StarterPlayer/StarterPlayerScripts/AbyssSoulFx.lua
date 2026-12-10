-- Denyut lembut pada lampu "SoulLight" di Abyss. Hanya berjalan saat kamera dekat Abyss.
local CS = game:GetService("CollectionService")
local RS = game:GetService("RunService")
local CENTER = Vector3.new(1320, 40, 1010)
local lights = {}
local function add(l)
	if l:IsA("PointLight") then
		lights[l] = { base = l:GetAttribute("Base") or l.Brightness, phase = l:GetAttribute("Phase") or 0 }
	end
end
for _, l in CS:GetTagged("SoulLight") do add(l) end
CS:GetInstanceAddedSignal("SoulLight"):Connect(add)
CS:GetInstanceRemovedSignal("SoulLight"):Connect(function(l) lights[l] = nil end)
local acc = 0
RS.Heartbeat:Connect(function(dt)
	acc += dt
	if acc < 0.05 then return end
	acc = 0
	local cam = workspace.CurrentCamera
	if not cam or (cam.CFrame.Position - CENTER).Magnitude > 340 then return end
	local t = os.clock()
	for l, info in lights do
		if l.Parent then
			l.Brightness = info.base * (0.82 + 0.22 * math.sin(t * 1.7 + info.phase))
		end
	end
end)
