# astral_lib

Made by **panikew**.

The **Astral** menu for the **Matcha** Luau executor, built on the Drawing API: the animated
title bar (gradient, ribbons, drifting stars), tab icons, card combos, panels with smooth wheel
scroll, and every widget with its glow and animation. Text is Inter SemiBold / Bold, rasterized
pixel-snapped with an autohinter look, not a stand-in font.

## Loading straight from GitHub

`astral_lib.lua` is the single-file build:

```lua
loadstring(httpget("https://raw.githubusercontent.com/panikew/astral_lib/main/astral_lib.lua"))()
local Astral = _G.AstralLib -- Matcha drops a chunk's return value, so use the global
```

Or the source with its `__ASSETS__` placeholder plus the baked glyphs and icons:

```lua
local base = "https://raw.githubusercontent.com/panikew/astral_lib/main/"
local src = httpget(base .. "src/astral_lib.lua")
local assets = httpget(base .. "assets/astral_assets.lua"):gsub("^%s*return%s+", "")
local at = src:find("__ASSETS__", 1, true)
loadstring(src:sub(1, at - 1) .. assets .. src:sub(at + 10))()
local Astral = _G.AstralLib
```

## Use

```lua
local win = Astral:Window({ Title = "Astral", Key = "Insert", Plan = "Lifetime" })

local legit = win:Tab({ Name = "Legit", Icon = "mouse" })
-- a page is one entry of the tab's card combo; Choices adds the second combo on the right
local aim = legit:Page({ Name = "Aimbot", Choices = { "Global", "Pistols", "Rifles" } })

local main = aim:Panel({ Name = "General", Column = 1 })
local enabled = main:Checkbox({ Name = "Enabled", Default = true, Tooltip = "Master switch" })
enabled:ColorPicker({ Default = Color3.fromRGB(255, 138, 132), Alpha = 1 })
enabled:Settings("gear"):Combo({ Name = "Activation", Options = { "On key", "Always" } })

main:Slider({ Name = "Field of view", Min = 0, Max = 30, Default = 4.5, Decimals = 1, Format = "%.1f°" })
main:Slider({ Name = "Smoothing", Min = 1, Max = 100, Default = 22, Suffix = "%" })
main:Combo({ Name = "Hitboxes", Options = { "Head", "Chest", "Legs" }, Multi = true, Default = { "Head" } })

local side = aim:Panel({ Name = "Triggerbot", Column = 2, Fill = true })
side:Button({ Name = "Apply", Accent = true, Callback = function() end })
side:Textbox({ Placeholder = "Search" })
side:List({ Items = { { "Fire Serpent", "Covert" }, { "Redline", "Classified" } } })

print(Astral.Flags["Legit.Aimbot.General.Enabled"])
```

`examples/astral_demo.lua` builds a full menu (Legit, Rage, Visuals, Skins, Misc, Configs,
Scripts) and is the quickest tour of the API. Run it straight from GitHub:

```lua
loadstring(httpget("https://raw.githubusercontent.com/panikew/astral_lib/main/examples/astral_demo.lua"))()
```

### Structure

| Call | Notes |
| --- | --- |
| `Astral:Window{Title, Key, User, Plan, Size, Position, Accent, Decorations}` | `Key` toggles the menu (default Insert) |
| `win:Tab{Name, Icon}` | icons: `mouse crosshair eye palette gear list code` |
| `tab:Page{Name, Choices, ChoiceDefault, ChoiceCallback, Columns, Shared}` | `page:GetChoice()`, `page:SetChoices(list)`; each choice keeps its own values unless `Shared = true` |
| `page:Panel{Name, Column, Fill}` | `Name = nil` for a headerless panel; `Fill` takes the rest of the column |

### Items

| Item | Options |
| --- | --- |
| `Checkbox` | `Name, Default, Flag, Callback, Tooltip, Bindable` |
| `Slider` | `Min, Max, Default, Step, Decimals, Format` (string or function), `Suffix` |
| `Combo` / `MultiCombo` | `Options, Default, Multi` |
| `ColorRow` | label + colour dot, returns the picker |
| `Button` | `Accent` for the gradient style |
| `Textbox` | `Placeholder, Default, MaxLength` |
| `Keybind` | `Default, AllowNone`; value is a virtual-key code, `Astral.KeyName(vk)` names it |
| `List` | rows of `"name"` or `{ name, detail }` |
| `Label`, `Separator`, `Custom{Height, Draw}` | `Draw(painter, x, y, w, h)` |

Accessories hang off the right of a row: `item:ColorPicker{Default, Alpha, AlphaEnabled}` and
`item:Settings("plus" | "gear")`, which returns a popup that takes the same item calls.

Every item has `:Set(v)`, `:Get()`, `:OnChanged(fn)`, `:SetVisible(b)`, `:SetTooltip(s)`.
Values are mirrored in `Astral.Flags` under `Tab.Page.Panel.Name` unless `Flag` is given.
On a page with `Choices`, `Flags` and `:Get()` hold the choice on screen; read or write another one
with `item:GetFor("Snipers")` / `item:SetFor("Snipers", v)`. Configs save every choice.

### Binds, search, overlays

- Right-click a checkbox or slider to bind it: Hold, Toggle or Always on, optional slider value,
  optional entry in the binds list.
- Footer search (or Ctrl+F) dims every row that doesn't match, looks inside settings popups and
  jumps to the first tab / page with a hit; `win:SetSearch(s)` sets it from code.
- `Astral.Watermark`, `Astral.BindsList`, `Astral:AddOverlay(fn(painter))`.
- `Astral:SetAccent("Salmon" | "Crimson" | "Sunset")` or `Astral:SetAccent("Custom", start, finish)`.
- `Astral:Set3D(true)` stands the menu in the world where you were looking when it opened (reopen it
  to bring it back in front of you); `Astral:Is3D()` reads it. Every widget and popup works in
  perspective, with the cursor or, in first person, the crosshair. The watermark and binds list stay
  flat, and walls don't hide the menu (Drawings are always on top).
- `Astral:SaveConfig(name)`, `LoadConfig`, `DeleteConfig`, `ListConfigs` (in `workspace/astral/configs`),
  `ExportConfig()` / `ImportConfig(s)` for the clipboard.
- `Astral:Unload()` removes everything; running the library again replaces the old copy.

The mouse wheel is read from the camera zoom (Matcha has no wheel input) and the zoom is put
back afterwards; in first person the menu frees the cursor while open (`Astral.FreeMouse`).

## Loader

`astral_loader.lua` is a small launcher window: boot spinner, a list of scripts, a loading screen,
then it closes and runs the one you picked.

```lua
loadstring(httpget("https://raw.githubusercontent.com/panikew/astral_lib/main/astral_loader.lua"))()
```

Set `_G.AstralLoaderConfig` first to change the title and the list:

```lua
_G.AstralLoaderConfig = {
    Title = "Astral",
    Games = {
        { Name = "My script", Icon = "icon.png", File = "my_script.lua", Url = "https://example.com/my_script.lua" },
        { Name = "Inline", Run = function() print("hi") end },
    },
}
```

`File` (workspace) is tried before `Url`; `Run` replaces both. `Icon` and `Logo` take an image file
from the workspace. `WaitTime` and `LoadTime` set the length of the loading screen in seconds.
Enter starts the first row, Escape closes the window. It is a single file:
edit it and run it. `build_loader.ps1` is optional and only re-bakes the fonts and images inside it.

## Build (optional)

`build.ps1` re-bakes the glyphs and icons (Inter is read from an Astral-Remake checkout's
`menu/src/astral/fonts/inter.h`) and writes `astral_lib.lua` and `assets/astral_assets.lua`,
copying the build and the demo to `C:\matcha\workspace\` when that folder exists.
No compiler needed: the TrueType reader and rasterizer are C# inside PowerShell.

```powershell
powershell -ExecutionPolicy Bypass -File build.ps1 -Astral C:\path\to\Astral-Remake
```

License: `LICENSE` and `OFL.txt`.
