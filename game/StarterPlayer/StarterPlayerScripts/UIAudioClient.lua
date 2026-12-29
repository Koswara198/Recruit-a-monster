local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui", 10)
if not playerGui then
	return
end

local sharedFolder = ReplicatedStorage:WaitForChild("Shared", 5)
local sfxModule = sharedFolder and sharedFolder:WaitForChild("SFXController", 5)
if not sfxModule then
	return
end
local SFXController = require(sfxModule)

local IGNORED_GUIS: { [string]: boolean } = {
	TouchGui = true,
	ContextActionGui = true,
	Freecam = true,
}

local hooked: { [GuiButton]: boolean } = setmetatable({}, { __mode = "k" }) :: any

local function isIgnoredGui(inst: Instance): boolean
	local sg = inst:FindFirstAncestorOfClass("ScreenGui")
	if not sg or IGNORED_GUIS[sg.Name] then
		return true
	end
	return false
end

local function isClickCatcher(btn: GuiButton): boolean
	local low = string.lower(btn.Name)
	if string.find(low, "catcher", 1, true) then
		return true
	end
	if btn:IsA("TextButton") and btn.Text == "" then
		local cam = workspace.CurrentCamera
		local vp = cam and cam.ViewportSize
		if vp and vp.X > 0 and vp.Y > 0 then
			local sz = btn.AbsoluteSize
			if sz.X >= vp.X * 0.7 and sz.Y >= vp.Y * 0.7 then
				return true
			end
		end
	end
	return false
end

local function hookButton(inst: Instance)
	if not inst:IsA("GuiButton") or hooked[inst] then
		return
	end
	if isIgnoredGui(inst) then
		return
	end
	hooked[inst] = true
	inst.Activated:Connect(function()
		if not inst.Active or not inst.Interactable then
			return
		end
		if inst:GetAttribute("NoUIClick") == true or isClickCatcher(inst) then
			return
		end
		if isIgnoredGui(inst) then
			return
		end
		SFXController.Play("UIClick")
	end)
end

for _, desc in ipairs(playerGui:GetDescendants()) do
	hookButton(desc)
end

playerGui.DescendantAdded:Connect(hookButton)
