---------------------------------------------------------------------
-- ResponsiveUI
-- UI game ini dibuat lewat script dengan ukuran pixel tetap. Script ini membungkus isi tiap
-- ScreenGui HUD ke dalam satu wadah ber-UIScale sehingga:
--   * HUD mengecil di layar kecil (HP) dan tetap 100% di PC / tablet
--   * Panel besar (Pasukan, Skill Tree) selalu muat di layar
--   * Di HP: tombol menu kecil & rapi di kanan atas, HUD kolom kiri diperkecil
--   * Di HP: posisi Attack & Jump ditukar; Attack lebih besar, Jump seukuran Sprint & digeser ke kiri
--   * Di HP: layar dikunci landscape (StarterGui + PlayerGui)
--   * (cadangan) portrait: elemen yang menempel di bawah diangkat agar tidak tertutup thumbstick/tombol
-- Tidak perlu mengubah script UI lain; gui baru dengan nama di TARGET_GUIS otomatis ditangani.
---------------------------------------------------------------------
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

-- Pemain HP/tablet langsung dipaksa landscape saat masuk game (bisa landscape kiri atau kanan)
if UserInputService.TouchEnabled then
	pcall(function()
		playerGui.ScreenOrientation = Enum.ScreenOrientation.LandscapeSensor
	end)
end

local TARGET_GUIS = {
	CombatHUD = true,
	MainHUD = true,
	RecruitHUD = true,
	ArmyHUD = true,
	SkillHUD = true,
	SprintHUD = true,
	PlotPetHUD = true,
	BackpackHUD = true,
	SidebarHUD = true,
	ShopHUD = true, -- Shop Robux: ikut diskalakan & di-fit ke layar HP
	RebirthHUD = true, -- tombol Rebirth (kanan) + panelnya
}

-- ScreenGui panel menu: DisplayOrder lebih tinggi dari tombol aksi layar sentuh (Attack/Sprint/Jump)
-- sehingga panel menutupi tombol itu (tombol tidak digeser), dan panel menahan sentuhan.
local MENU_GUIS = { BackpackHUD = true, SkillHUD = true, ShopHUD = true, RebirthHUD = true }
local MENU_DISPLAY_ORDER = 5

local REF_W, REF_H = 640, 460 -- layar sebesar ini (atau lebih) tampil 100%
local MIN_SCALE = 0.6         -- batas terkecil skala HUD
local HUD_MAX_SCALE = 0.85    -- batas terbesar skala HUD (di PC tidak 100% agar tidak menutupi layar)
local PANEL_MARGIN = 24       -- sisa ruang di tepi layar untuk panel besar
local BIG_PANEL = 400         -- elemen berukuran tetap >= ini dianggap panel (di-fit ke layar)
local TOUCH_TARGET = 44       -- tinggi minimum tombol sentuh (pixel layar)
local MENU_W = 92             -- lebar tombol menu di layar sentuh (pixel layar)
local MENU_H = 30             -- tinggi tombol menu di layar sentuh (pixel layar)
local MENU_GAP = 6            -- jarak antar tombol menu
local MENU_TEXT = 13          -- ukuran maksimum teks tombol menu (pixel layar)

-- Sidebar kolom kiri (Gold, Diamond, HP, Plot, Monster, tombol menu) diperkecil lagi di layar sentuh
local COMPACT_GUIS = { SidebarHUD = true, RecruitHUD = true }
local TOUCH_COMPACT = 0.78    -- pengali skala khusus HUD kolom kiri di layar sentuh
local MIN_COMPACT = 0.5       -- batas terkecil skala HUD ringkas

-- Ukuran & jarak tombol aksi layar sentuh:
--   Attack menempati posisi asli tombol Lompat (lebih besar)
--   Jump digeser jauh ke kiri Attack agar tidak menumpuk (seukuran Sprint)
local ACTION_MIN = 46         -- diameter minimum Sprint & Jump (pixel layar)
local ACTION_MAX = 56         -- diameter maksimum Sprint & Jump (pixel layar)
local ATTACK_MIN = 76         -- diameter minimum Attack (pixel layar)
local ATTACK_MAX = 86         -- diameter maksimum Attack (pixel layar)
local JUMP_GAP = 22           -- jarak bersih antar tepi tombol Attack dan Jump (pixel layar)
local SPRINT_GAP = 14         -- jarak bersih antar tepi tombol Attack dan Sprint (pixel layar)
local PORTRAIT_LIFT = 190     -- pixel layar: ruang untuk thumbstick/tombol di bawah (portrait)

-- Tombol pembuka menu -> urutan slot di kanan atas (khusus layar sentuh)
local TOUCH_MENU = { BackpackHUD = 1, SkillHUD = 2 } -- Rebirth tetap di sisi kanan tengah

local managed = {} -- [ScreenGui] = { Root, Scale, Panels, Touch, Bottom }

local function hudScale(size: Vector2): number
	return math.clamp(math.min(size.X / REF_W, size.Y / REF_H), MIN_SCALE, HUD_MAX_SCALE)
end

local function refresh(gui: ScreenGui)
	local info = managed[gui]
	local size = gui.AbsoluteSize
	if not info or size.X <= 0 or size.Y <= 0 then
		return
	end

	local touch = UserInputService.TouchEnabled
	local s = hudScale(size)
	if touch and COMPACT_GUIS[gui.Name] then
		s = math.max(s * TOUCH_COMPACT, MIN_COMPACT)
	end
	info.Scale.Scale = s
	-- Wadah dibesarkan 1/s supaya setelah di-scale tetap pas memenuhi layar
	info.Root.Size = UDim2.fromScale(1 / s, 1 / s)

	-- Panel besar: skala efektif = yang terbesar yang masih muat di layar (maks 100%)
	for _, p in info.Panels do
		local fit = math.min(1, (size.X - PANEL_MARGIN) / p.W, (size.Y - PANEL_MARGIN) / p.H)
		p.Scale.Scale = math.max(fit, 0.3) / s
	end

	-- Tombol menu di HP (kanan atas):
	--   landscape = berjajar mendatar (area kanan tengah dipakai tombol Sprint/Attack/Lompat)
	--   portrait  = bertumpuk ke bawah (kolom kiri HUD ada di sisi lain layar)
	local landscape = size.X > size.Y
	for btn, slot in info.Touch do
		if touch then
			btn.AnchorPoint = Vector2.new(1, 0)
			btn.Size = UDim2.fromOffset(MENU_W / s, MENU_H / s)
			if landscape then
				btn.Position = UDim2.new(1, -(8 + (slot - 1) * (MENU_W + MENU_GAP)) / s, 0, 8 / s)
			else
				btn.Position = UDim2.new(1, -8 / s, 0, (8 + (slot - 1) * (MENU_H + MENU_GAP)) / s)
			end
			btn.TextScaled = true
			local c = btn:FindFirstChildOfClass("UITextSizeConstraint")
			if not c then
				c = Instance.new("UITextSizeConstraint")
				c.Parent = btn
			end
			c.MinTextSize = 6
			c.MaxTextSize = math.ceil(MENU_TEXT / s)
		end
	end

	-- Tombol Rebirth di HP: di kanan atas, tepat di bawah tombol menu,
	-- supaya tidak menimpa Sprint/Attack/Lompat di kanan bawah
	if touch and gui.Name == "RebirthHUD" then
		local rebirth = info.Root:FindFirstChild("RebirthOpen")
		if rebirth then
			local rows = if landscape then 1 else 2
			rebirth.AnchorPoint = Vector2.new(1, 0)
			rebirth.Position = UDim2.new(1, -8 / s, 0, (8 + rows * (MENU_H + MENU_GAP) + 4) / s)
		end
	end

	-- Portrait di HP: elemen yang menempel di bawah diangkat
	local lift = (touch and size.Y > size.X) and PORTRAIT_LIFT or 0
	for obj, base in info.Bottom do
		obj.Position = UDim2.new(base.X.Scale, base.X.Offset, base.Y.Scale, base.Y.Offset - lift / s)
	end
end

---------------------------------------------------------------------
-- Tombol aksi layar sentuh (Attack, Jump, Sprint):
-- Attack menempati posisi asli tombol Lompat (lebih besar),
-- Jump digeser ke kiri Attack & ukurannya disamakan dengan Sprint
---------------------------------------------------------------------
local function findJumpButton(): GuiObject?
	local touchGui = playerGui:FindFirstChild("TouchGui")
	local frame = touchGui and touchGui:FindFirstChild("TouchControlFrame")
	local jump = frame and frame:FindFirstChild("JumpButton")
	if jump and jump:IsA("GuiObject") and jump.AbsoluteSize.X > 0 then
		return jump
	end
	return nil
end

local layingOut = false
local hookedButtons: { [Instance]: boolean } = {}

local function fitActionTitle(btn: GuiObject, diameter: number)
	local title = btn:FindFirstChild("ActionTitle")
	if title and title:IsA("TextLabel") then
		title.TextScaled = true
		local cap = title:FindFirstChildOfClass("UITextSizeConstraint")
		if not cap then
			cap = Instance.new("UITextSizeConstraint")
			cap.Parent = title
		end
		cap.MinTextSize = 8
		cap.MaxTextSize = math.max(10, math.floor(diameter * 0.3))
	end
end

-- Hitung pusat & diameter asli JumpButton bawaan Roblox dari ukuran TouchControlFrame
local function getNativeJumpMetrics(jumpParent: GuiObject?): (Vector2?, number)
	if jumpParent and jumpParent.AbsoluteSize.X > 0 and jumpParent.AbsoluteSize.Y > 0 then
		local pSize = jumpParent.AbsoluteSize
		local minAxis = math.min(pSize.X, pSize.Y)
		local isSmall = minAxis <= 500
		local d = isSmall and 70 or 120
		local topLeft = isSmall
			and Vector2.new(pSize.X - (d * 1.5 - 10), pSize.Y - d - 20)
			or Vector2.new(pSize.X - (d * 1.5 - 10), pSize.Y - d * 1.75)
		return jumpParent.AbsolutePosition + topLeft + Vector2.new(d * 0.5, d * 0.5), d
	end
	return nil, 70
end

local function hookButton(btn: GuiObject, layoutFn: () -> ())
	if hookedButtons[btn] then
		return
	end
	hookedButtons[btn] = true
	btn:GetPropertyChangedSignal("Size"):Connect(function()
		if not layingOut then
			layoutFn()
		end
	end)
	btn:GetPropertyChangedSignal("Position"):Connect(function()
		if not layingOut then
			layoutFn()
		end
	end)
end

local function layoutActionButtons()
	if layingOut or not UserInputService.TouchEnabled then
		return
	end
	local cam = workspace.CurrentCamera
	if not cam then
		return
	end
	local vp = cam.ViewportSize
	if vp.X <= 0 or vp.Y <= 0 then
		return
	end

	layingOut = true
	local smallSize = math.clamp(math.min(vp.X, vp.Y) * 0.115, ACTION_MIN, ACTION_MAX)
	local jump = findJumpButton()
	local jumpParent = (jump and jump.Parent and jump.Parent:IsA("GuiObject")) and jump.Parent or nil
	local origScreenCenter, origDiameter = getNativeJumpMetrics(jumpParent)
	local attackSize = math.clamp(origDiameter + 8, ATTACK_MIN, ATTACK_MAX)

	local function resolveCenter(parent: GuiObject): Vector2
		if origScreenCenter then
			return origScreenCenter - parent.AbsolutePosition
		end
		return Vector2.new(parent.AbsoluteSize.X - 80, parent.AbsoluteSize.Y - 55)
	end

	-- Attack menempati posisi asli tombol Lompat dengan ukuran lebih besar
	local attackBtn = ContextActionService:GetButton("Attack")
	local attackParent = attackBtn and attackBtn.Parent
	if attackBtn and attackParent and attackParent:IsA("GuiObject") then
		local center = resolveCenter(attackParent)
		attackBtn.AnchorPoint = Vector2.new(0.5, 0.5)
		attackBtn.Size = UDim2.fromOffset(attackSize, attackSize)
		attackBtn.Position = UDim2.fromOffset(center.X, center.Y)
		fitActionTitle(attackBtn, attackSize)
		hookButton(attackBtn, layoutActionButtons)
	end

	-- Sprint di kiri-atas Attack
	local sprintBtn = ContextActionService:GetButton("Sprint")
	local sprintParent = sprintBtn and sprintBtn.Parent
	if sprintBtn and sprintParent and sprintParent:IsA("GuiObject") then
		local center = resolveCenter(sprintParent)
		local sprintOffsetX = -(smallSize * 0.45)
		local sprintOffsetY = -(attackSize * 0.5 + smallSize * 0.5 + SPRINT_GAP)
		sprintBtn.AnchorPoint = Vector2.new(0.5, 0.5)
		sprintBtn.Size = UDim2.fromOffset(smallSize, smallSize)
		sprintBtn.Position = UDim2.fromOffset(center.X + sprintOffsetX, center.Y + sprintOffsetY)
		fitActionTitle(sprintBtn, smallSize)
		hookButton(sprintBtn, layoutActionButtons)

		-- Bar stamina tepat di atas tombol Sprint (lebar = diameter tombol, persenan Fill tidak berubah)
		local bar = playerGui:FindFirstChild("StaminaBar", true)
		local root = bar and bar.Parent
		if bar and bar:IsA("GuiObject") and root and root:IsA("GuiObject") then
			local sc = root:FindFirstChildOfClass("UIScale")
			local s = sc and sc.Scale or 1
			local screenCenter = sprintParent.AbsolutePosition
				+ center
				+ Vector2.new(sprintOffsetX, sprintOffsetY)
			local p = (screenCenter - root.AbsolutePosition) / s
			bar.AnchorPoint = Vector2.new(0.5, 1)
			bar.Size = UDim2.fromOffset(smallSize / s, 8 / s)
			bar.Position = UDim2.fromOffset(p.X, p.Y - (smallSize * 0.5 + 6) / s)
		end
	end

	-- Jump digeser ke kiri Attack dengan jarak aman, seukuran Sprint
	if jump and jumpParent then
		local center = resolveCenter(jumpParent)
		local jumpOffsetX = -(attackSize * 0.5 + smallSize * 0.5 + JUMP_GAP)
		jump.AnchorPoint = Vector2.new(0.5, 0.5)
		jump.Size = UDim2.fromOffset(smallSize, smallSize)
		jump.Position = UDim2.fromOffset(center.X + jumpOffsetX, center.Y)
		hookButton(jump, layoutActionButtons)
	end

	layingOut = false
end

local function setup(gui: ScreenGui)
	if managed[gui] or not TARGET_GUIS[gui.Name] then
		return
	end

	if MENU_GUIS[gui.Name] then
		gui.DisplayOrder = MENU_DISPLAY_ORDER
	end

	local root = Instance.new("Frame")
	root.Name = "ResponsiveRoot"
	root.BackgroundTransparency = 1
	root.BorderSizePixel = 0
	root.Size = UDim2.fromScale(1, 1)
	local scale = Instance.new("UIScale")
	scale.Parent = root

	local info = { Root = root, Scale = scale, Panels = {}, Touch = {}, Bottom = {} }
	managed[gui] = info

	local function adopt(child: Instance)
		if child == root or not child:IsA("GuiObject") then
			return
		end
		child.Parent = root

		local sz = child.Size
		if (sz.X.Offset >= BIG_PANEL or sz.Y.Offset >= BIG_PANEL) and sz.X.Scale == 0 and sz.Y.Scale == 0 then
			local ps = Instance.new("UIScale")
			ps.Name = "PanelFit"
			ps.Parent = child
			if MENU_GUIS[gui.Name] then
				child.Active = true -- sentuhan tidak tembus ke tombol aksi di bawah panel
			end
			info.Panels[child] = { Scale = ps, W = sz.X.Offset, H = sz.Y.Offset }
		elseif child:IsA("TextButton") and TOUCH_MENU[gui.Name] then
			info.Touch[child] = TOUCH_MENU[gui.Name]
		elseif child.AnchorPoint.Y == 1 and child.Position.Y.Scale == 1 then
			info.Bottom[child] = child.Position
		end
		refresh(gui)
	end

	root.Parent = gui
	for _, c in gui:GetChildren() do
		adopt(c)
	end
	gui.ChildAdded:Connect(adopt)
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		refresh(gui)
	end)
	refresh(gui)
end

for _, g in playerGui:GetChildren() do
	if g:IsA("ScreenGui") then
		setup(g)
	end
end
playerGui.ChildAdded:Connect(function(g)
	if g:IsA("ScreenGui") then
		task.defer(setup, g)
	end
end)

---------------------------------------------------------------------
-- Pasang pengatur tombol aksi (tombol CAS baru ada setelah script lain BindAction)
---------------------------------------------------------------------
playerGui.DescendantAdded:Connect(function(inst)
	if inst.Name == "JumpButton" or inst.Name == "Attack" or inst.Name == "Sprint" then
		task.defer(layoutActionButtons)
	end
end)

task.spawn(function()
	for _ = 1, 30 do
		layoutActionButtons()
		task.wait(1)
	end
end)

local function watchCamera()
	local cam = workspace.CurrentCamera
	if cam then
		cam:GetPropertyChangedSignal("ViewportSize"):Connect(layoutActionButtons)
	end
end
watchCamera()
workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
	task.defer(watchCamera)
	task.defer(layoutActionButtons)
end)