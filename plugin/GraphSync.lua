--[[
GraphSync - plugin Roblox Studio (simpan sebagai file di folder Plugins, mis. GraphSync.lua)
Mengirim source semua script ke repo GitHub (folder game/) sebagai commit. Push ke GitHub memicu Action
yang membangun graph dan memperbarui situs github.io.

Pertama kali: Studio akan meminta izin HTTP untuk plugin ini -> pilih Allow.
Token GitHub dimasukkan di panel plugin dan disimpan di pengaturan plugin (hanya di komputermu),
BUKAN di dalam game. Pakai fine-grained token: hanya repo ini, izin "Contents: Read and write".
]]

local HttpService = game:GetService("HttpService")

local REPO = "Koswara198/Recruit-a-monster"
local BRANCH = "master"
local PREFIX = "game/"
local DEBOUNCE_SECONDS = 20     -- tunggu perubahan berhenti selama ini sebelum auto-sync
local BATCH_BYTES = 200000      -- ukuran maksimal isi per commit (menghindari body terlalu besar)

local ROOTS = {
	game:GetService("ServerScriptService"),
	game:GetService("ReplicatedStorage"),
	game:GetService("StarterPlayer"),
	game:GetService("StarterGui"),
	game:GetService("ServerStorage"),
}
-- Instance dengan nama ini (beserta isinya) tidak ikut dikirim
local EXCLUDE = {
	Vantage = true, MonsterModels = true, ZeroScript = true,
	MonsterAnimator_BACKUP = true, MonsterAnimator_PreR15 = true,
}

---------------------------------------------------------------------
-- Pengumpulan script
---------------------------------------------------------------------
local function excluded(inst: Instance): boolean
	local cur: Instance? = inst
	while cur and cur ~= game do
		if EXCLUDE[cur.Name] then
			return true
		end
		cur = cur.Parent
	end
	return false
end

local function safe(name: string): string
	return (name:gsub("[^%w%-_ %.]", "_"))
end

local function pathOf(inst: Instance): string
	local parts = {}
	local cur: Instance? = inst
	while cur and cur ~= game do
		table.insert(parts, 1, safe(cur.Name))
		cur = cur.Parent
	end
	return PREFIX .. table.concat(parts, "/") .. ".lua"
end

local function collect(): { [string]: string }
	local files, count = {}, {}
	for _, root in ROOTS do
		for _, d in root:GetDescendants() do
			if d:IsA("LuaSourceContainer") and not excluded(d) then
				local ok, src = pcall(function()
					return d.Source
				end)
				if ok then
					local path = pathOf(d)
					count[path] = (count[path] or 0) + 1
					if count[path] > 1 then -- nama kembar di parent yang sama
						path = path:gsub("%.lua$", "") .. "_" .. count[path] .. ".lua"
					end
					files[path] = src
				end
			end
		end
	end
	return files
end

local function adler(s: string): string
	local a, b = 1, 0
	for i = 1, #s do
		a = (a + string.byte(s, i)) % 65521
		b = (b + a) % 65521
	end
	return ("%d:%d"):format(#s, b * 65536 + a)
end

---------------------------------------------------------------------
-- GitHub API
---------------------------------------------------------------------
local function getToken(): string
	return plugin:GetSetting("GraphSync_Token") or ""
end

local function gh(method: string, path: string, body: string?)
	local res = HttpService:RequestAsync({
		Url = "https://api.github.com" .. path,
		Method = method,
		Headers = {
			["Authorization"] = "Bearer " .. getToken(),
			["Accept"] = "application/vnd.github+json",
			["Content-Type"] = "application/json",
			["X-GitHub-Api-Version"] = "2022-11-28",
		},
		Body = body,
	})
	if not res.Success then
		error(("%s %s -> %d %s"):format(method, path, res.StatusCode, res.Body:sub(1, 200)), 0)
	end
	return HttpService:JSONDecode(res.Body)
end

local function treeEntry(path: string, content: string?): string
	if content then
		return HttpService:JSONEncode({ path = path, mode = "100644", type = "blob", content = content })
	end
	-- hapus file: "sha": null tidak bisa dibuat JSONEncode (nilai nil dibuang), jadi ditulis manual
	return ('{"path":%s,"mode":"100644","type":"blob","sha":null}'):format(HttpService:JSONEncode(path))
end

---------------------------------------------------------------------
-- Sync
---------------------------------------------------------------------
local lastHashes: { [string]: string } = {}
do
	local savedBranch = plugin:GetSetting("GraphSync_HashBranch")
	if savedBranch == BRANCH then
		local saved = plugin:GetSetting("GraphSync_Hashes")
		if type(saved) == "table" then
			lastHashes = saved
		end
	else
		plugin:SetSetting("GraphSync_Hashes", {})
		plugin:SetSetting("GraphSync_HashBranch", BRANCH)
	end
end

local syncing = false
local setStatus -- diisi oleh bagian UI

local function sync(reason: string)
	if syncing then
		return
	end
	if getToken() == "" then
		setStatus("Isi token GitHub dulu.", true)
		return
	end
	syncing = true
	setStatus("Menyiapkan...", false)

	local ok, err = pcall(function()
		local files = collect()
		local hashes, changed, deleted = {}, {}, {}
		for path, src in files do
			local h = adler(src)
			hashes[path] = h
			if lastHashes[path] ~= h then
				table.insert(changed, path)
			end
		end
		for path in lastHashes do
			if files[path] == nil then
				table.insert(deleted, path)
			end
		end
		table.sort(changed)
		table.sort(deleted)
		if #changed == 0 and #deleted == 0 then
			setStatus("Tidak ada perubahan.", false)
			return
		end

		local ref = gh("GET", ("/repos/%s/git/ref/heads/%s"):format(REPO, BRANCH))
		local parent = ref.object.sha
		local baseTree = gh("GET", ("/repos/%s/git/commits/%s"):format(REPO, parent)).tree.sha
		if #deleted > 0 then
			local remoteTree = gh("GET", ("/repos/%s/git/trees/%s?recursive=1"):format(REPO, baseTree))
			if remoteTree.truncated then
				error("Tree GitHub terlalu besar untuk memeriksa file yang dihapus.", 0)
			end
			local remotePaths = {}
			for _, entry in remoteTree.tree do
				remotePaths[entry.path] = true
			end
			local existingDeleted = {}
			for _, path in deleted do
				if remotePaths[path] then
					table.insert(existingDeleted, path)
				end
			end
			deleted = existingDeleted
		end
		if #changed == 0 and #deleted == 0 then
			lastHashes = hashes
			plugin:SetSetting("GraphSync_Hashes", lastHashes)
			plugin:SetSetting("GraphSync_HashBranch", BRANCH)
			setStatus("Tidak ada perubahan.", false)
			return
		end

		-- bagi menjadi beberapa commit jika terlalu besar
		local batches, cur, size = {}, {}, 0
		for _, path in changed do
			local content = files[path]
			if size + #content > BATCH_BYTES and #cur > 0 then
				table.insert(batches, cur)
				cur, size = {}, 0
			end
			table.insert(cur, treeEntry(path, content))
			size += #content
		end
		for _, path in deleted do
			table.insert(cur, treeEntry(path, nil))
		end
		if #cur > 0 then
			table.insert(batches, cur)
		end

		for i, entries in batches do
			setStatus(("Mengirim %d/%d..."):format(i, #batches), false)
			local body = ('{"base_tree":%s,"tree":[%s]}'):format(HttpService:JSONEncode(baseTree), table.concat(entries, ","))
			local tree = gh("POST", ("/repos/%s/git/trees"):format(REPO), body)
			local message = ("Studio sync: %d diubah, %d dihapus (%s)"):format(#changed, #deleted, reason)
			local commit = gh("POST", ("/repos/%s/git/commits"):format(REPO), HttpService:JSONEncode({
				message = message, tree = tree.sha, parents = { parent },
			}))
			parent, baseTree = commit.sha, tree.sha
		end
		gh("PATCH", ("/repos/%s/git/refs/heads/%s"):format(REPO, BRANCH), HttpService:JSONEncode({ sha = parent }))

		lastHashes = hashes
		plugin:SetSetting("GraphSync_Hashes", lastHashes)
		plugin:SetSetting("GraphSync_HashBranch", BRANCH)
		setStatus(("Terkirim %s: %d diubah, %d dihapus."):format(os.date("%H:%M:%S"), #changed, #deleted), false)
	end)

	syncing = false
	if not ok then
		setStatus("Gagal: " .. tostring(err), true)
		warn("[GraphSync] " .. tostring(err))
	end
end

---------------------------------------------------------------------
-- UI panel
---------------------------------------------------------------------
local toolbar = plugin:CreateToolbar("GraphSync")
local button = toolbar:CreateButton("GraphSync", "Kirim script ke GitHub untuk update graph", "")
local widget = plugin:CreateDockWidgetPluginGui(
	"GraphSyncPanel",
	DockWidgetPluginGuiInfo.new(Enum.InitialDockState.Float, false, false, 340, 230, 300, 200)
)
widget.Title = "GraphSync"

local frame = Instance.new("Frame")
frame.Size = UDim2.fromScale(1, 1)
frame.BackgroundColor3 = Color3.fromRGB(37, 37, 41)
frame.Parent = widget

local layout = Instance.new("UIListLayout")
layout.Padding = UDim.new(0, 8)
layout.Parent = frame
local pad = Instance.new("UIPadding")
pad.PaddingTop, pad.PaddingLeft, pad.PaddingRight = UDim.new(0, 10), UDim.new(0, 10), UDim.new(0, 10)
pad.Parent = frame

local function mk(class: string, props)
	local o = Instance.new(class)
	o.BackgroundColor3 = Color3.fromRGB(56, 56, 62)
	o.TextColor3 = Color3.fromRGB(235, 235, 240)
	o.Font = Enum.Font.SourceSans
	o.TextSize = 15
	for k, v in props do
		o[k] = v
	end
	o.Parent = frame
	return o
end

local info = mk("TextLabel", {
	Text = REPO .. " @ " .. BRANCH, Size = UDim2.new(1, 0, 0, 18), BackgroundTransparency = 1,
	TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = 1,
})
local tokenBox = mk("TextBox", {
	PlaceholderText = "Token GitHub (disimpan lokal)", Text = "", ClearTextOnFocus = false,
	Size = UDim2.new(1, 0, 0, 28), LayoutOrder = 2,
})
local syncBtn = mk("TextButton", { Text = "Sync sekarang", Size = UDim2.new(1, 0, 0, 30), LayoutOrder = 3 })
local autoBtn = mk("TextButton", { Text = "Auto-sync: ON", Size = UDim2.new(1, 0, 0, 30), LayoutOrder = 4 })
local statusLabel = mk("TextLabel", {
	Text = "Siap.", Size = UDim2.new(1, 0, 0, 60), BackgroundTransparency = 1, TextWrapped = true,
	TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, LayoutOrder = 5,
})

if getToken() ~= "" then
	tokenBox.Text = string.rep("*", 12) -- token tidak ditampilkan; ketik ulang untuk menggantinya
end

setStatus = function(text: string, isError: boolean)
	statusLabel.Text = text
	statusLabel.TextColor3 = isError and Color3.fromRGB(255, 120, 120) or Color3.fromRGB(235, 235, 240)
end

tokenBox.FocusLost:Connect(function()
	local t = tokenBox.Text
	if t ~= "" and not t:match("^%*+$") then
		plugin:SetSetting("GraphSync_Token", t)
		tokenBox.Text = string.rep("*", 12)
		setStatus("Token tersimpan.", false)
	end
end)

button.Click:Connect(function()
	widget.Enabled = not widget.Enabled
end)
syncBtn.Activated:Connect(function()
	task.spawn(sync, "manual")
end)

---------------------------------------------------------------------
-- Auto-sync: pantau perubahan Source, kirim setelah DEBOUNCE_SECONDS tanpa perubahan
---------------------------------------------------------------------
local autoOn = plugin:GetSetting("GraphSync_Auto")
if autoOn == nil then
	autoOn = true
end
autoBtn.Text = autoOn and "Auto-sync: ON" or "Auto-sync: OFF"
autoBtn.Activated:Connect(function()
	autoOn = not autoOn
	plugin:SetSetting("GraphSync_Auto", autoOn)
	autoBtn.Text = autoOn and "Auto-sync: ON" or "Auto-sync: OFF"
end)

local dirty, lastChange = false, 0
local hooked = {}
local function markDirty()
	dirty = true
	lastChange = os.clock()
end
local function hook(inst: Instance)
	if inst:IsA("LuaSourceContainer") and not hooked[inst] then
		hooked[inst] = inst:GetPropertyChangedSignal("Source"):Connect(markDirty)
	end
end
for _, root in ROOTS do
	for _, d in root:GetDescendants() do
		hook(d)
	end
	root.DescendantAdded:Connect(function(d)
		hook(d)
		if d:IsA("LuaSourceContainer") then
			markDirty()
		end
	end)
	root.DescendantRemoving:Connect(function(d)
		if d:IsA("LuaSourceContainer") then
			hooked[d] = nil
			markDirty()
		end
	end)
end

task.spawn(function()
	while true do
		task.wait(2)
		if autoOn and dirty and not syncing and os.clock() - lastChange >= DEBOUNCE_SECONDS then
			dirty = false
			sync("auto")
		end
	end
end)
