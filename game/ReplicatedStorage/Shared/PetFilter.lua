---------------------------------------------------------------------
-- PetFilter (UI client)
-- Baris tombol: [Rarity: Semua] [Urut: Gold/dtk] [Tertinggi]
--  * Rarity  : mengulang Semua -> Common -> ... -> Abyss (menyaring daftar)
--  * Urut    : Rarity / Gold/dtk / Diamond/dtk / ATK / HP
--  * Arah    : Tertinggi (besar -> kecil) / Terendah
-- Dipakai di panel Plot Pet dan panel Pasukan. Pilihan filter diingat selama sesi.
--
-- Pemakaian:
--   local filter = PetFilter.new(panel, { Position = ..., Size = ..., OnChanged = render })
--   local shown = filter:Apply(items)   -- items: { {Uid = "...", Info = PetStats.Get(id), ...}, ... }
---------------------------------------------------------------------
local MonsterConfig = require(script.Parent.MonsterConfig)
local PetStats = require(script.Parent.PetStats)
local UIStyle = require(script.Parent.UIStyle)
local C = UIStyle.Colors

local PetFilter = {}
PetFilter.__index = PetFilter

local RARITY_OPTIONS = { "All" }
for _, name in MonsterConfig.RarityOrder do
	table.insert(RARITY_OPTIONS, name)
end

function PetFilter.new(parent: Instance, p)
	local self = setmetatable({}, PetFilter)
	self.Rarity = "All"
	self.SortIndex = p.DefaultSort or 2 -- 2 = Gold/dtk
	self.Descending = true
	self.OnChanged = p.OnChanged

	local frame = Instance.new("Frame")
	frame.Name = p.Name or "PetFilter"
	frame.BackgroundTransparency = 1
	frame.Position = p.Position
	frame.Size = p.Size
	frame.Parent = parent
	self.Frame = frame

	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.Padding = UDim.new(0, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.Parent = frame

	local function make(name: string, order: number, scale: number)
		return UIStyle.button(frame, {
			Name = name,
			LayoutOrder = order,
			Size = UDim2.new(scale, -6, 1, 0),
			TextSize = 14,
		})
	end
	self.RarityButton = make("RarityFilter", 1, 0.38)
	self.SortButton = make("SortKey", 2, 0.38)
	self.DirectionButton = make("SortDirection", 3, 0.24)

	local function changed()
		self:Refresh()
		if self.OnChanged then
			self.OnChanged()
		end
	end
	self.RarityButton.Activated:Connect(function()
		local i = table.find(RARITY_OPTIONS, self.Rarity) or 1
		self.Rarity = RARITY_OPTIONS[i % #RARITY_OPTIONS + 1]
		changed()
	end)
	self.SortButton.Activated:Connect(function()
		self.SortIndex = self.SortIndex % #PetStats.SortKeys + 1
		changed()
	end)
	self.DirectionButton.Activated:Connect(function()
		self.Descending = not self.Descending
		changed()
	end)

	self:Refresh()
	return self
end

function PetFilter:Refresh()
	if self.Rarity == "All" then
		self.RarityButton.Text = "Rarity: Semua"
		self.RarityButton.BackgroundColor3 = C.Gray
	else
		self.RarityButton.Text = "Rarity: " .. self.Rarity
		self.RarityButton.BackgroundColor3 = MonsterConfig.Rarities[self.Rarity].Color
	end
	self.SortButton.Text = "Urut: " .. PetStats.SortKeys[self.SortIndex].Label
	self.SortButton.BackgroundColor3 = C.Blue
	self.DirectionButton.Text = self.Descending and "Tertinggi" or "Terendah"
	self.DirectionButton.BackgroundColor3 = C.Orange
end

-- Menyaring menurut rarity lalu mengurutkan. Mengembalikan array BARU.
function PetFilter:Apply(items)
	local key = PetStats.SortKeys[self.SortIndex].Key
	local descending = self.Descending

	local out = {}
	for _, it in items do
		if self.Rarity == "All" or it.Info.Rarity == self.Rarity then
			table.insert(out, it)
		end
	end

	local function value(info)
		if key == "Rarity" then
			return info.RarityIndex
		end
		return info[key]
	end

	table.sort(out, function(a, b)
		local av, bv = value(a.Info), value(b.Info)
		if av ~= bv then
			if descending then
				return av > bv
			end
			return av < bv
		end
		-- Seri: rarity tinggi dulu, lalu Gold/dtk, lalu nama, lalu Uid (supaya urutan stabil)
		if a.Info.RarityIndex ~= b.Info.RarityIndex then
			return a.Info.RarityIndex > b.Info.RarityIndex
		end
		if a.Info.Gps ~= b.Info.Gps then
			return a.Info.Gps > b.Info.Gps
		end
		if a.Info.Name ~= b.Info.Name then
			return a.Info.Name < b.Info.Name
		end
		return a.Uid < b.Uid
	end)
	return out
end

return PetFilter
