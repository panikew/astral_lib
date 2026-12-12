-- astral_lib demo
-- local build first (workspace/astral_lib.lua), otherwise the copy on GitHub
local ok, src = pcall(readfile, "astral_lib.lua")
if not ok or type(src) ~= "string" or src == "" then
    src = httpget("https://raw.githubusercontent.com/panikew/astral_lib/main/astral_lib.lua")
end
local fn, err = loadstring(src)
if not fn then error("astral_lib: " .. tostring(err)) end
fn()
local Astral = _G.AstralLib

local win = Astral:Window({ Title = "Astral", Key = "Insert", Plan = "Lifetime" })

local hitboxes = { "Head", "Neck", "Chest", "Stomach", "Pelvis", "Arms", "Legs", "Feet" }
local weapons = { "Global", "Pistols", "Heavy pistols", "Rifles", "Snipers", "SMGs", "Shotguns" }

-- Legit ---------------------------------------------------------------------
local legit = win:Tab({ Name = "Legit", Icon = "mouse" })
local aim = legit:Page({ Name = "Aimbot", Choices = weapons })
local general = aim:Panel({ Name = "General", Column = 1, Fill = true })
local enabled = general:Checkbox({ Name = "Enabled", Default = true, Tooltip = "Master switch for the legit aimbot." })
enabled:Settings("gear"):Combo({ Name = "Activation", Options = { "On key", "Always", "On shot" } })
general:Combo({ Name = "Hitboxes", Options = hitboxes, Multi = true, Default = { "Head", "Chest" } })
general:Slider({ Name = "Field of view", Min = 0, Max = 30, Default = 4.5, Decimals = 1, Format = "%.1f°" })
general:Slider({ Name = "Smoothing", Min = 1, Max = 100, Default = 22, Suffix = "%" })
general:Checkbox({ Name = "Visible only", Default = true })
general:Checkbox({ Name = "Ignore flashed" })
general:Checkbox({ Name = "Ignore smoke", Default = true })
general:Slider({ Name = "Reaction time", Min = 0, Max = 500, Default = 80, Suffix = " ms" })

local rcs = aim:Panel({ Name = "Recoil control", Column = 2 })
rcs:Checkbox({ Name = "Enabled", Default = true })
rcs:Slider({ Name = "Pitch", Min = 0, Max = 100, Default = 85, Suffix = "%" })
rcs:Slider({ Name = "Yaw", Min = 0, Max = 100, Default = 70, Suffix = "%" })
rcs:Checkbox({ Name = "Standalone" })

local trig = aim:Panel({ Name = "Triggerbot", Column = 2, Fill = true })
local tb = trig:Checkbox({ Name = "Enabled" })
tb:ColorPicker({ Default = Color3.fromRGB(255, 138, 132) })
trig:Slider({ Name = "Delay", Min = 0, Max = 250, Default = 35, Suffix = " ms" })
trig:Slider({ Name = "Hit chance", Min = 0, Max = 100, Default = 60, Suffix = "%" })

local move = legit:Page({ Name = "Movement" })
local mv = move:Panel({ Name = "Movement", Column = 1, Fill = true })
mv:Checkbox({ Name = "Bunny hop", Default = true })
mv:Checkbox({ Name = "Easy strafe" })
mv:Checkbox({ Name = "Edge jump" })
mv:Combo({ Name = "Strafe mode", Options = { "Silent", "Normal", "Directional" } })

-- Rage ----------------------------------------------------------------------
local rage = win:Tab({ Name = "Rage", Icon = "crosshair" })
local rp = rage:Page({ Name = "Ragebot", Choices = weapons })
local rg = rp:Panel({ Name = "Aimbot", Column = 1 })
rg:Checkbox({ Name = "Enabled" })
rg:Checkbox({ Name = "Silent aim", Default = true })
rg:Checkbox({ Name = "Auto fire" })
rg:Combo({ Name = "Target selection", Options = { "Crosshair", "Distance", "Health", "Cycle" } })
rg:Slider({ Name = "Minimum damage", Min = 0, Max = 120, Default = 34, Format = function(v) return v > 100 and ("HP+" .. (v - 100)) or tostring(v) end })
rg:Slider({ Name = "Hit chance", Min = 0, Max = 100, Default = 62, Suffix = "%" })
local aa = rp:Panel({ Name = "Anti-aim", Column = 2 })
aa:Checkbox({ Name = "Enabled" })
aa:Combo({ Name = "Pitch", Options = { "None", "Down", "Up", "Zero" }, Default = "Down" })
aa:Combo({ Name = "Yaw base", Options = { "View", "At targets" } })
aa:Slider({ Name = "Yaw offset", Min = -180, Max = 180, Default = 0, Format = "%d°" })
aa:Slider({ Name = "Jitter", Min = 0, Max = 90, Default = 0, Format = "%d°" })

-- Visuals -------------------------------------------------------------------
local vis = win:Tab({ Name = "Visuals", Icon = "eye" })
local esp = vis:Page({ Name = "Players", Choices = { "Enemies", "Teammates", "Local" } })
local box = esp:Panel({ Name = "ESP", Column = 1, Fill = true })
box:Checkbox({ Name = "Bounding box", Default = true }):ColorPicker({ Default = Color3.new(1, 1, 1) })
box:Checkbox({ Name = "Name", Default = true }):ColorPicker({ Default = Color3.new(1, 1, 1) })
box:Checkbox({ Name = "Health bar", Default = true })
box:Checkbox({ Name = "Weapon" })
box:Checkbox({ Name = "Skeleton" }):ColorPicker({ Default = Color3.fromRGB(255, 178, 124), Alpha = 0.8 })
box:Combo({ Name = "Flags", Options = { "Armor", "Scoped", "Flashed", "Defusing", "Money" }, Multi = true })
local cham = esp:Panel({ Name = "Chams", Column = 2 })
cham:Checkbox({ Name = "Visible", Default = true }):ColorPicker({ Default = Color3.fromRGB(255, 138, 132) })
cham:Checkbox({ Name = "Through walls" }):ColorPicker({ Default = Color3.fromRGB(120, 140, 255), Alpha = 0.6 })
cham:Combo({ Name = "Material", Options = { "Flat", "Glow", "Metallic", "Wireframe" } })
cham:Slider({ Name = "Glow strength", Min = 0, Max = 100, Default = 45, Suffix = "%" })

local world = vis:Page({ Name = "World" })
local wp = world:Panel({ Name = "World", Column = 1 })
wp:Combo({ Name = "Weather", Options = { "None", "Rain", "Snow", "Ash" } })
wp:Slider({ Name = "Density", Min = 0, Max = 100, Default = 50, Suffix = "%" })
wp:ColorRow({ Name = "Ambient", Default = Color3.fromRGB(90, 100, 140) })
wp:ColorRow({ Name = "Sky", Default = Color3.fromRGB(40, 50, 90) })
local view = world:Panel({ Name = "View", Column = 2 })
view:Slider({ Name = "Field of view", Min = 60, Max = 120, Default = 90, Format = "%d°" })
view:Checkbox({ Name = "Remove scope overlay", Default = true })
view:Checkbox({ Name = "Remove visual recoil" })

-- Skins ---------------------------------------------------------------------
local skins = win:Tab({ Name = "Skins", Icon = "palette" })
local sp = skins:Page({ Name = "Weapons", Choices = { "AK-47", "M4A4", "AWP", "Desert Eagle", "USP-S" } })
local sk = sp:Panel({ Name = "Skin", Column = 1, Fill = true })
sk:Textbox({ Placeholder = "Search skins" })
sk:List({ Items = { { "Fire Serpent", "Covert" }, { "Vulcan", "Covert" }, { "Redline", "Classified" }, { "Asiimov", "Covert" }, { "Bloodsport", "Covert" } }, Default = "Vulcan" })
local sko = sp:Panel({ Name = "Options", Column = 2 })
sko:Slider({ Name = "Wear", Min = 0, Max = 1, Default = 0.01, Decimals = 3, Format = "%.3f" })
sko:Slider({ Name = "Seed", Min = 0, Max = 1000, Default = 661 })
sko:Checkbox({ Name = "StatTrak" })
sko:Button({ Name = "Apply", Accent = true })

-- Misc ----------------------------------------------------------------------
local misc = win:Tab({ Name = "Misc", Icon = "gear" })
local mp = misc:Page({ Name = "Misc" })
local m1 = mp:Panel({ Name = "General", Column = 1 })
m1:Checkbox({ Name = "Watermark", Default = true, Callback = function(v) Astral.Watermark = v end })
m1:Checkbox({ Name = "Binds list", Default = true, Callback = function(v) Astral.BindsList = v end })
m1:Checkbox({ Name = "Animations", Default = true, Callback = function(v) Astral:SetAnimations(v) end })
m1:Checkbox({ Name = "Free mouse", Default = true, Callback = function(v) Astral.FreeMouse = v end })
local m2 = mp:Panel({ Name = "Menu", Column = 2 })
local accentStart, accentEnd = 0xFF8A84, 0xFFB27C
local accent = m2:Combo({ Name = "Accent", Options = Astral.AccentPresets, Default = "Salmon" })
local custom = m2:ColorRow({ Name = "Custom start", Default = Color3.fromRGB(255, 138, 132), AlphaEnabled = false })
local customEnd = m2:ColorRow({ Name = "Custom end", Default = Color3.fromRGB(255, 178, 124), AlphaEnabled = false })
local function applyAccent()
    if accent.value == "Custom" then Astral:SetAccent("Custom", accentStart, accentEnd) else Astral:SetAccent(accent.value) end
end
accent:OnChanged(applyAccent)
custom:OnChanged(function(c) accentStart = math.floor(c.R * 255 + 0.5) * 65536 + math.floor(c.G * 255 + 0.5) * 256 + math.floor(c.B * 255 + 0.5) applyAccent() end)
customEnd:OnChanged(function(c) accentEnd = math.floor(c.R * 255 + 0.5) * 65536 + math.floor(c.G * 255 + 0.5) * 256 + math.floor(c.B * 255 + 0.5) applyAccent() end)
m2:Slider({ Name = "Dimensions", Min = 2, Max = 3, Default = 2, Suffix = "D", Tooltip = "3D stands the menu in the world; aim at it to use it.",
    Callback = function(v) Astral:Set3D(v >= 3) end })
m2:Keybind({ Name = "Menu key", Default = "Insert", AllowNone = false, Tooltip = "Key that opens and closes the menu.",
    Callback = function(vk) win:SetKey(vk) end })
m2:Button({ Name = "Unload", Callback = function() Astral:Unload() end })

-- Configs -------------------------------------------------------------------
local cfgTab = win:Tab({ Name = "Configs", Icon = "list" })
local cp = cfgTab:Page({ Name = "Configs" })
local listPanel = cp:Panel({ Name = "Configs", Column = 1, Fill = true })
local cfgList = listPanel:List({ Items = {} })
local actions = cp:Panel({ Name = "Actions", Column = 2, Fill = true })
local nameBox = actions:Textbox({ Placeholder = "Config name", Flag = false })
local function refresh()
    local items = {}
    for _, n in ipairs(Astral:ListConfigs()) do items[#items + 1] = { n, "local" } end
    cfgList:SetOptions(items)
end
cfgList:OnChanged(function(n) nameBox:Set(n, true) end)
actions:Button({ Name = "Save", Accent = true, Callback = function() Astral:SaveConfig(nameBox.value ~= "" and nameBox.value or "default") refresh() end })
actions:Button({ Name = "Load", Callback = function() Astral:LoadConfig(nameBox.value) end })
actions:Button({ Name = "Delete", Callback = function() Astral:DeleteConfig(nameBox.value) refresh() end })
actions:Button({ Name = "Export to clipboard", Callback = function() Astral:ExportConfig() end })
refresh()

-- Scripts -------------------------------------------------------------------
local scripts = win:Tab({ Name = "Scripts", Icon = "code" })
local scp = scripts:Page({ Name = "Scripts" })
local sl = scp:Panel({ Name = "Workspace", Column = 1, Fill = true })
sl:List({ Items = { { "hitsound.lua", "2 KB" }, { "spectators.lua", "4 KB" }, { "radar.lua", "11 KB" } } })
local so = scp:Panel({ Name = "Script", Column = 2, Fill = true })
so:Checkbox({ Name = "Autoload" })
so:Button({ Name = "Run", Accent = true })
so:Button({ Name = "Reload" })
