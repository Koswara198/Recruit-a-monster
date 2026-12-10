---------------------------------------------------------------------
-- MutationFxClient
-- Mutasi Rainbow: warna bagian model berputar mengikuti pelangi (efek lokal, tidak membebani server).
-- Server menandai model dengan tag "MutationRainbow"; bagian yang diwarnai ber-Material Neon.
---------------------------------------------------------------------
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")

local TAG = "MutationRainbow"
local SPEED = 0.25        -- putaran warna per detik
local MAX_DISTANCE = 220  -- di luar jarak ini tidak dianimasikan (hemat)

local tracked = {} -- [Model] = { Parts = { BasePart }, Phase = number }

local function addPart(info, d: Instance)
	if d:IsA("BasePart") and d.Material == Enum.Material.Neon then
		table.insert(info.Parts, d)
	end
end

local function track(model: Instance)
	if tracked[model] or not model:IsA("Model") then
		return
	end
	local info = { Parts = {}, Phase = math.random() }
	tracked[model] = info
	for _, d in model:GetDescendants() do
		addPart(info, d)
	end
	model.DescendantAdded:Connect(function(d)
		addPart(info, d)
	end)
end

CollectionService:GetInstanceAddedSignal(TAG):Connect(track)
CollectionService:GetInstanceRemovedSignal(TAG):Connect(function(model)
	tracked[model] = nil
end)
for _, m in CollectionService:GetTagged(TAG) do
	track(m)
end

RunService.Heartbeat:Connect(function()
	local cam = workspace.CurrentCamera
	if not cam then
		return
	end
	local camPos = cam.CFrame.Position
	local t = os.clock() * SPEED
	for model, info in tracked do
		if not model.Parent then
			tracked[model] = nil
		elseif (model:GetPivot().Position - camPos).Magnitude <= MAX_DISTANCE then
			for i, part in info.Parts do
				if part.Parent then
					part.Color = Color3.fromHSV((t + info.Phase + i * 0.04) % 1, 0.8, 1)
				end
			end
		end
	end
end)
