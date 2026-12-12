--[[
    astral_lib by panikew - the Astral menu for the Matcha Luau VM. License: see LICENSE / OFL.txt.

    Matcha draws through the Drawing library only, so:
      - flat and rounded fills are pooled Squares (radius = Corner),
      - text is rendered into PNGs from glyphs baked by tools\bake.ps1,
      - gradients, glows, stars and icons are generated PNGs; gradients are built
        at their real length and only stretched along the constant axis.
    The library sets _G.AstralLib (loadstring return values are lost in Matcha).
]]

local ASSETS = __ASSETS__
-- running the raw source (placeholder not spliced): pick the assets up from the workspace
-- (Matcha drops a chunk's return value, so the file is run as an assignment to a global)
if type(ASSETS) ~= "table" then
    pcall(function()
        local src = readfile("astral_assets.lua"):gsub("^%s*return%s+", "_G.__astral_assets = ", 1)
        loadstring(src)()
    end)
    ASSETS = _G.__astral_assets
    _G.__astral_assets = nil
    if type(ASSETS) ~= "table" or type(ASSETS.fonts) ~= "table" then
        warn("[astral] assets missing: load the built astral_lib.lua, or put assets/astral_assets.lua in the workspace")
        return nil
    end
end

local floor, ceil, max, min, abs, sqrt = math.floor, math.ceil, math.max, math.min, math.abs, math.sqrt
local sin, cos, exp, atan2, pi = math.sin, math.cos, math.exp, math.atan2 or math.atan, math.pi
local band, bxor, rshift = bit32.band, bit32.bxor, bit32.rshift
local schar, sbyte, ssub, concat, sfmt = string.char, string.byte, string.sub, table.concat, string.format

local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")

local Library = {
    Name = "astral",
    Flags = {},
    Items = {},
    Windows = {},
    Animations = true,
    FreeMouse = true,
    WheelScroll = true,
    Capturing = false,
    Unloaded = false,
    Folder = "astral",
}

local function clamp(v, a, b) if v < a then return a elseif v > b then return b end return v end
local function sat(v) return clamp(v, 0, 1) end
local function lerp(a, b, t) return a + (b - a) * t end
local function snap(v) return floor(v + 0.5) end
local function now() return os.clock() end
local function ease(t) t = sat(t) local u = 1 - t return 1 - u * u * u end

---------------------------------------------------------------- colours
-- 0xRRGGBB integers; alpha is passed separately (0..1)

local function chan(c) return rshift(c, 16) % 256, rshift(c, 8) % 256, c % 256 end
local function rgb(r, g, b) return clamp(floor(r + 0.5), 0, 255) * 65536 + clamp(floor(g + 0.5), 0, 255) * 256 + clamp(floor(b + 0.5), 0, 255) end
local function mix(a, b, t)
    if t <= 0 then return a elseif t >= 1 then return b end
    local r1, g1, b1 = chan(a)
    local r2, g2, b2 = chan(b)
    return rgb(r1 + (r2 - r1) * t, g1 + (g2 - g1) * t, b1 + (b2 - b1) * t)
end
local function fromColor3(c) return rgb(c.R * 255, c.G * 255, c.B * 255) end
local function toColorInt(c)
    if type(c) == "number" then return c end
    if type(c) == "string" then return tonumber((c:gsub("#", "")), 16) or 0xFFFFFF end
    if c then return fromColor3(c) end
    return 0xFFFFFF
end

local C3 = {}
local function c3(c)
    local v = C3[c]
    if not v then
        local r, g, b = chan(c)
        v = Color3.fromRGB(r, g, b)
        C3[c] = v
    end
    return v
end

local function hsv(h, s, v)
    h = (h % 1) * 6
    local i = floor(h)
    local f = h - i
    local p, q, t = v * (1 - s), v * (1 - s * f), v * (1 - s * (1 - f))
    local r, g, b
    if i == 0 then r, g, b = v, t, p
    elseif i == 1 then r, g, b = q, v, p
    elseif i == 2 then r, g, b = p, v, t
    elseif i == 3 then r, g, b = p, q, v
    elseif i == 4 then r, g, b = t, p, v
    else r, g, b = v, p, q end
    return rgb(r * 255, g * 255, b * 255)
end

local function toHsv(c)
    local r, g, b = chan(c)
    r, g, b = r / 255, g / 255, b / 255
    local mx, mn = max(r, g, b), min(r, g, b)
    local d = mx - mn
    local h = 0
    if d > 0 then
        if mx == r then h = ((g - b) / d) % 6
        elseif mx == g then h = (b - r) / d + 2
        else h = (r - g) / d + 4 end
        h = h / 6
    end
    return h, mx > 0 and d / mx or 0, mx
end

-- palette (spec.h)
local BASE = {
    window_bg = 0x2A2E3B, card = 0x2F3341, panel = 0x252935, frame = 0x30343F, frame_hover = 0x353946,
    frame_active = 0x3A3E4B, dropdown = 0x3B3F4D, popup = 0x2A2E3B, popup_border = 0x3A3E4C, tooltip = 0x323645,
    text = 0xFFFFFF, text_soft = 0xC9CCD4, text_hover = 0xBBBEC6, text_dim = 0x8E93A1, grip = 0x727684,
}
local PRESETS = {
    Salmon = { 0xFF8A84, 0xFFA094, 0xFF7E7E, 0xFFB27C, 0xE5696E, 0xEBA453 },
    Crimson = { 0xE5101B, 0xF0222B, 0xD80B15, 0xFF8A1C, 0xE4070F, 0xFF900F },
    Sunset = { 0xF2581C, 0xF96A28, 0xEA4C14, 0xFFAA22, 0xEE3A12, 0xFF9C1A },
}
Library.AccentPresets = { "Salmon", "Crimson", "Sunset", "Custom" }

local P = {}
for k, v in pairs(BASE) do P[k] = v end

local function setPalette(preset, cs, ce)
    local a
    if preset == "Custom" then
        cs, ce = cs or 0xFF8A84, ce or 0xFFB27C
        a = { cs, mix(cs, 0xFFFFFF, 0.12), mix(cs, 0, 0.04), ce, mix(cs, 0, 0.10), mix(ce, 0, 0.07) }
    else
        a = PRESETS[preset] or PRESETS.Salmon
    end
    P.accent, P.accent_top, P.accent_bottom, P.accent_end, P.title_left, P.title_right = a[1], a[2], a[3], a[4], a[5], a[6]
    P.key = sfmt("%06x%06x%06x%06x%06x%06x", a[1], a[2], a[3], a[4], a[5], a[6])
end
setPalette("Salmon")

---------------------------------------------------------------- PNG encoder
-- stored (uncompressed) deflate; images are small and cached

local CRC = {}
for i = 0, 255 do
    local c = i
    for _ = 1, 8 do
        if band(c, 1) == 1 then c = bxor(0xEDB88320, rshift(c, 1)) else c = rshift(c, 1) end
    end
    CRC[i] = c
end

local function crc32(s)
    local c = 0xFFFFFFFF
    for i = 1, #s do c = bxor(CRC[band(bxor(c, sbyte(s, i)), 255)], rshift(c, 8)) end
    return bxor(c, 0xFFFFFFFF)
end

local function be32(n)
    return schar(band(rshift(n, 24), 255), band(rshift(n, 16), 255), band(rshift(n, 8), 255), band(n, 255))
end

local function pngChunk(kind, data) return be32(#data) .. kind .. data .. be32(crc32(kind .. data)) end

local function pngEncode(w, h, raw)
    local a, b = 1, 0
    for i = 1, #raw do
        a = (a + sbyte(raw, i)) % 65521
        b = (b + a) % 65521
    end
    local parts = { "\120\1" }
    local pos, len = 1, #raw
    repeat
        local n = min(65535, len - pos + 1)
        local last = (pos + n > len) and 1 or 0
        local nn = bxor(n, 0xFFFF)
        parts[#parts + 1] = schar(last, band(n, 255), rshift(n, 8), band(nn, 255), rshift(nn, 8)) .. ssub(raw, pos, pos + n - 1)
        pos = pos + n
    until pos > len
    parts[#parts + 1] = be32(b * 65536 + a)
    return "\137PNG\r\n\26\n" .. pngChunk("IHDR", be32(w) .. be32(h) .. schar(8, 6, 0, 0, 0))
        .. pngChunk("IDAT", concat(parts)) .. pngChunk("IEND", "")
end

local CLEAR = "\0\0\0\0"

-- pixel(x, y) -> colour int, alpha 0..1
local function pngFrom(w, h, pixel)
    local rows = {}
    for y = 0, h - 1 do
        local row = { "\0" }
        for x = 0, w - 1 do
            local c, a = pixel(x, y)
            -- transparent pixels keep their colour so stretched images filter cleanly
            local r, g, b = chan(c or 0)
            row[x + 2] = schar(r, g, b, clamp(floor((a or 0) * 255 + 0.5), 0, 255))
        end
        rows[y + 1] = concat(row)
    end
    return pngEncode(w, h, concat(rows))
end

---------------------------------------------------------------- fonts

local Font = {}
for style, set in pairs(ASSETS.fonts) do
    local glyphs = {}
    for code, adv, x0, y0, w, h, hex in string.gmatch(set.data, "(%d+),(%-?%d+),(%-?%d+),(%-?%d+),(%d+),(%d+),(%x*);") do
        glyphs[tonumber(code)] = { adv = tonumber(adv), x0 = tonumber(x0), y0 = tonumber(y0), w = tonumber(w), h = tonumber(h), hex = hex }
    end
    Font[style] = { g = glyphs, ascent = set.ascent, descent = set.descent, capTop = set.cap_top, capBase = set.cap_base, widths = {}, nw = 0 }
end

local function glyph(f, code)
    local g = f.g[code] or f.g[63]
    if not g.al then
        local al, hex = {}, g.hex
        for i = 1, #hex / 2 do al[i] = tonumber(ssub(hex, i * 2 - 1, i * 2), 16) end
        g.al = al
    end
    return g
end

-- UTF-8 (or stray Latin-1 bytes) -> code points; anything past U+00FF shows as '?'
local function codes(s)
    local out, i, n = {}, 1, #s
    while i <= n do
        local b = sbyte(s, i)
        if b < 0x80 then
            out[#out + 1] = b
            i = i + 1
        elseif b >= 0xC0 and b < 0xE0 and i < n then
            local c = (b - 0xC0) * 64 + (sbyte(s, i + 1) % 64)
            out[#out + 1] = c <= 0xFF and c or 63
            i = i + 2
        elseif b >= 0xE0 and b < 0xF0 then
            out[#out + 1] = 63
            i = i + 3
        elseif b >= 0xF0 then
            out[#out + 1] = 63
            i = i + 4
        else
            out[#out + 1] = b
            i = i + 1
        end
    end
    return out
end

local function textWidth(s, style)
    local f = Font[style or "regular"]
    local w = f.widths[s]
    if w then return w end
    w = 0
    for _, c in ipairs(codes(s)) do
        local g = f.g[c] or f.g[63]
        w = w + g.adv
    end
    if f.nw > 4000 then f.widths, f.nw = {}, 0 end
    f.widths[s] = w
    f.nw = f.nw + 1
    return w
end

-- text image: glyphs composited like ImGui quads, cut at `limit` px from the pen origin
local function buildText(s, style, col, limit)
    local f = Font[style]
    local placed = {}
    local pen, minx, maxx, miny, maxy = 0, 1e9, -1e9, 1e9, -1e9
    for _, c in ipairs(codes(s)) do
        local g = glyph(f, c)
        if g.w > 0 then
            local gx = pen + g.x0
            placed[#placed + 1] = g
            placed[#placed + 1] = gx
            if gx < minx then minx = gx end
            if gx + g.w > maxx then maxx = gx + g.w end
            if g.y0 < miny then miny = g.y0 end
            if g.y0 + g.h > maxy then maxy = g.y0 + g.h end
        end
        pen = pen + g.adv
    end
    if limit and maxx > limit then maxx = limit end
    if #placed == 0 or maxx <= minx then return nil end
    local W, H = maxx - minx, maxy - miny
    local cov = {}
    for i = 1, #placed, 2 do
        local g, gx = placed[i], placed[i + 1]
        local al, gw = g.al, g.w
        for y = 0, g.h - 1 do
            local row = (g.y0 + y - miny) * W
            for x = 0, gw - 1 do
                local X = gx + x
                if X < maxx and X >= minx then
                    local v = al[y * gw + x + 1]
                    if v > 0 then
                        local k = row + X - minx
                        local o = cov[k]
                        if o then v = o + v * (255 - o) / 255 end
                        cov[k] = v
                    end
                end
            end
        end
    end
    local r, gg, b = chan(col)
    local rows = {}
    for y = 0, H - 1 do
        local row = { "\0" }
        local base = y * W
        for x = 0, W - 1 do
            local v = cov[base + x]
            row[x + 2] = v and schar(r, gg, b, floor(v + 0.5)) or CLEAR
        end
        rows[y + 1] = concat(row)
    end
    return pngEncode(W, H, concat(rows)), minx, miny, W, H
end

-- shortens a string with "..." to fit a width
local function textFit(s, style, w)
    if textWidth(s, style) <= w then return s end
    local cs = codes(s)
    local f = Font[style]
    local dots = textWidth("...", style)
    local pen, out = 0, {}
    for _, c in ipairs(cs) do
        local g = f.g[c] or f.g[63]
        if pen + g.adv + dots > w then break end
        pen = pen + g.adv
        out[#out + 1] = c
    end
    local parts = {}
    for i, c in ipairs(out) do
        if c < 0x80 then parts[i] = schar(c) else parts[i] = schar(0xC0 + floor(c / 64), 0x80 + c % 64) end
    end
    return concat(parts) .. "..."
end

---------------------------------------------------------------- draw pool
-- immediate mode over pooled Drawing objects; only changed properties are written

local Draw = {
    sq = {}, nsq = 0, qu = {}, nqu = 0, ci = {}, nci = 0, li = {}, nli = 0,
    sets = {}, touched = {}, prevTouched = {},
    data = {}, meta = {}, dataCount = 0,
    frame = 0, z = 0, alpha = 1, clip = nil, dead = false,
}

local function drawBegin()
    Draw.frame = Draw.frame + 1
    Draw.nsq, Draw.nqu, Draw.nci, Draw.nli = 0, 0, 0, 0
    Draw.z = 0
    Draw.prevTouched, Draw.touched = Draw.touched, {}
end

local function hideTail(list, n)
    for i = n + 1, #list do
        local o = list[i]
        if o.v then o.d.Visible = false o.v = false end
    end
end

local function drawEnd()
    hideTail(Draw.sq, Draw.nsq)
    hideTail(Draw.qu, Draw.nqu)
    hideTail(Draw.ci, Draw.nci)
    hideTail(Draw.li, Draw.nli)
    local frame = Draw.frame
    for set in pairs(Draw.prevTouched) do
        local n = set.frame == frame and set.n or 0
        hideTail(set, n)
    end
    if frame % 300 == 0 then
        for key, set in pairs(Draw.sets) do
            -- 3D sprites come back whenever the view turns back, so they stay longer
            if frame - set.frame > (set.keep or 600) then
                for i = 1, #set do
                    local d = set[i].d
                    pcall(function() d.Visible = false end)
                    task.spawn(function() task.wait(0.3) pcall(function() d:Remove() end) end)
                end
                Draw.sets[key] = nil
            end
        end
        if Draw.dataCount > 8000 then
            local n = 0
            for key in pairs(Draw.data) do
                local set = Draw.sets[key]
                if not set or frame - set.frame > 120 then
                    Draw.data[key] = nil
                    Draw.meta[key] = nil
                else
                    n = n + 1
                end
            end
            Draw.dataCount = n
        end
    end
end

local function nextZ()
    local z = Draw.z + 1
    Draw.z = z
    return z
end

---------------------------------------------------------------- 3D mode
-- The menu keeps its 2D layout; in 3D that layout is a sheet standing in the world. While
-- Draw.v3 is set every primitive goes through the sheet -> screen homography: fills become
-- filled Quads, text / icons / small round shapes become sprites baked with the local shear
-- (Images can be scaled but not skewed), and the mouse is mapped back onto the sheet.

local V3 = { want = false, placed = false, ready = false, srcs = {}, nvars = 0, gen = 0, spent = 0, BUDGET = 0.009 }

-- stand the sheet in front of the camera, facing it, centred on the layout point cx, cy
function V3.place(cx, cy, dist)
    local cam = workspace.CurrentCamera
    if not cam then return end
    local cf, vp = cam.CFrame, cam.ViewportSize
    local focal = vp.Y * 0.5 / math.tan(math.rad(cam.FieldOfView) * 0.5)
    local p, r, u, l = cf.Position, cf.RightVector, cf.UpVector, cf.LookVector
    V3.ox, V3.oy, V3.oz = p.X + l.X * dist, p.Y + l.Y * dist, p.Z + l.Z * dist
    V3.rx, V3.ry, V3.rz = r.X, r.Y, r.Z
    V3.ux, V3.uy, V3.uz = u.X, u.Y, u.Z
    V3.nx, V3.ny, V3.nz = l.X, l.Y, l.Z
    V3.cx, V3.cy, V3.s = cx, cy, dist / focal * 0.93
    V3.placed = true
    V3.update()
end

-- homography for this frame's camera
function V3.update()
    V3.spent, V3.ready = 0, false
    if not V3.placed then return end
    local cam = workspace.CurrentCamera
    if not cam then return end
    local cf, vp = cam.CFrame, cam.ViewportSize
    local hw, hh = vp.X * 0.5, vp.Y * 0.5
    local focal = hh / math.tan(math.rad(cam.FieldOfView) * 0.5)
    local p, r, u, l = cf.Position, cf.RightVector, cf.UpVector, cf.LookVector
    local dx, dy, dz, s = V3.ox - p.X, V3.oy - p.Y, V3.oz - p.Z, V3.s
    local function row(v)
        local x, y, z = v.X, v.Y, v.Z
        local a = (V3.rx * x + V3.ry * y + V3.rz * z) * s
        local b = -(V3.ux * x + V3.uy * y + V3.uz * z) * s
        return a, b, dx * x + dy * y + dz * z - a * V3.cx - b * V3.cy
    end
    local xa, xb, xc = row(r)
    local ya, yb, yc = row(u)
    local g, h, i = row(l)
    V3.a, V3.b, V3.c = hw * g + focal * xa, hw * h + focal * xb, hw * i + focal * xc
    V3.d, V3.e, V3.f = hh * g - focal * ya, hh * h - focal * yb, hh * i - focal * yc
    V3.g, V3.h, V3.i = g, h, i
    V3.moving = abs(g - (V3.g0 or 0)) + abs(h - (V3.h0 or 0)) + abs(i - (V3.i0 or 0)) / 600 > 1e-6
    V3.g0, V3.h0, V3.i0 = g, h, i
    V3.vw, V3.vh = vp.X, vp.Y
    V3.back = dx * V3.nx + dy * V3.ny + dz * V3.nz <= 0
    V3.ready = true
end

function V3.proj(x, y)
    local z = V3.g * x + V3.h * y + V3.i
    if z < 0.2 then return nil end
    return (V3.a * x + V3.b * y + V3.c) / z, (V3.d * x + V3.e * y + V3.f) / z, z
end

-- screen point plus the local derivatives; nil when behind the camera or seen from the back
function V3.jac(x, y)
    local X, Y, z = V3.proj(x, y)
    if not X then return nil end
    local xu, xv = (V3.a - X * V3.g) / z, (V3.b - X * V3.h) / z
    local yu, yv = (V3.d - Y * V3.g) / z, (V3.e - Y * V3.h) / z
    local det = xu * yv - xv * yu
    if det <= 0.001 then return nil end
    return X, Y, xu, xv, yu, yv, sqrt(det)
end

-- screen -> sheet
function V3.unproj(X, Y)
    if not V3.ready then return nil end
    local m, n, o = V3.a - X * V3.g, V3.b - X * V3.h, X * V3.i - V3.c
    local q, r, s = V3.d - Y * V3.g, V3.e - Y * V3.h, Y * V3.i - V3.f
    local det = m * r - n * q
    if abs(det) < 1e-9 then return nil end
    local x, y = (o * r - n * s) / det, (m * s - o * q) / det
    if V3.jac(x, y) then return x, y end
    return nil
end

-- a convex sheet quad. Corners behind the camera are cut off at the near plane, so walking up
-- to the menu or past it never drops a whole piece.
function V3.quad(x1, y1, x2, y2, x3, y3, x4, y4, c, op)
    if op <= 0.003 or not V3.ready then return end
    local g, h, i, near = V3.g, V3.h, V3.i, 0.1
    local z1, z2, z3, z4 = g * x1 + h * y1 + i, g * x2 + h * y2 + i, g * x3 + h * y3 + i, g * x4 + h * y4 + i
    local A, B, C, D, E, F = V3.a, V3.b, V3.c, V3.d, V3.e, V3.f
    if z1 >= near and z2 >= near and z3 >= near and z4 >= near then
        return V3.emit((A * x1 + B * y1 + C) / z1, (D * x1 + E * y1 + F) / z1, (A * x2 + B * y2 + C) / z2, (D * x2 + E * y2 + F) / z2,
            (A * x3 + B * y3 + C) / z3, (D * x3 + E * y3 + F) / z3, (A * x4 + B * y4 + C) / z4, (D * x4 + E * y4 + F) / z4, c, op)
    end
    if z1 < near and z2 < near and z3 < near and z4 < near then return end
    local src = { x1, y1, z1, x2, y2, z2, x3, y3, z3, x4, y4, z4 }
    local px, py = {}, {}
    local function put(x, y, z)
        px[#px + 1], py[#py + 1] = (A * x + B * y + C) / z, (D * x + E * y + F) / z
    end
    for k = 0, 3 do
        local n = (k + 1) % 4
        local x, y, z = src[k * 3 + 1], src[k * 3 + 2], src[k * 3 + 3]
        local u, v, w = src[n * 3 + 1], src[n * 3 + 2], src[n * 3 + 3]
        if z >= near then put(x, y, z) end
        if (z >= near) ~= (w >= near) then
            local t = (near - z) / (w - z)
            put(lerp(x, u, t), lerp(y, v, t), near)
        end
    end
    local n = #px
    if n < 3 then return end
    local l = min(n, 4)
    V3.emit(px[1], py[1], px[2], py[2], px[3], py[3], px[l], py[l], c, op)
    if n == 5 then
        -- solid pieces overlap so the split doesn't show
        local m = op >= 0.99 and 3 or 4
        V3.emit(px[1], py[1], px[m], py[m], px[4], py[4], px[5], py[5], c, op)
    end
end

function V3.emit(x1, y1, x2, y2, x3, y3, x4, y4, c, op)
    if max(x1, x2, x3, x4) < 0 or max(y1, y2, y3, y4) < 0 or min(x1, x2, x3, x4) > V3.vw or min(y1, y2, y3, y4) > V3.vh then return end
    -- soft edges need one winding, and the sheet's is reversed from behind
    if V3.back then x2, y2, x4, y4 = x4, y4, x2, y2 end
    local n = Draw.nqu + 1
    Draw.nqu = n
    local o = Draw.qu[n]
    if not o then
        local d = Drawing.new("Quad")
        d.Visible = false
        d.Filled = true
        d.Thickness = 1
        o = { d = d, v = false }
        Draw.qu[n] = o
    end
    local d = o.d
    if o.x1 ~= x1 or o.y1 ~= y1 then d.PointA = Vector2.new(x1, y1) o.x1, o.y1 = x1, y1 end
    if o.x2 ~= x2 or o.y2 ~= y2 then d.PointB = Vector2.new(x2, y2) o.x2, o.y2 = x2, y2 end
    if o.x3 ~= x3 or o.y3 ~= y3 then d.PointC = Vector2.new(x3, y3) o.x3, o.y3 = x3, y3 end
    if o.x4 ~= x4 or o.y4 ~= y4 then d.PointD = Vector2.new(x4, y4) o.x4, o.y4 = x4, y4 end
    if o.c ~= c then d.Color = c3(c) o.c = c end
    if o.a ~= op then d.Transparency = op o.a = op end
    local z = Draw.z + 1
    Draw.z = z
    if o.z ~= z then d.ZIndex = z o.z = z end
    if not o.v then d.Visible = true o.v = true end
end

function V3.box(x, y, w, h, c, op)
    V3.quad(x, y, x + w, y, x + w, y + h, x, y + h, c, op)
end

-- rounded fill: opaque ones stack boxes inset along the corner arc (overlaps don't show),
-- translucent ones are three bands with the corners cut
function V3.rect(x, y, w, h, c, op, r)
    r = min(r or 0, w * 0.5, h * 0.5)
    if r < 2 then return V3.box(x, y, w, h, c, op) end
    if op >= 0.99 then
        local n = r >= 5 and 4 or 3
        for i = 0, n - 1 do
            local t = i / (n - 1) * pi * 0.5
            local ix, iy = r * (1 - cos(t)), r * (1 - sin(t))
            V3.box(x + ix, y + iy, w - ix * 2, h - iy * 2, c, op)
        end
        return
    end
    local k = r * 0.5
    V3.quad(x + k, y, x + w - k, y, x + w, y + k, x, y + k, c, op)
    if h > k * 2 then V3.box(x, y + k, w, h - k * 2, c, op) end
    V3.quad(x, y + h - k, x + w, y + h - k, x + w - k, y + h, x + k, y + h, c, op)
end

-- linear gradient in strips; r rounds the corners (all or just the top)
function V3.grad(x, y, w, h, c0, a0, c1, a1, dir, a, r, corners)
    a = (a or 1) * Draw.alpha
    local cl = Draw.clip
    if cl and (x < cl[1] - 0.01 or y < cl[2] - 0.01 or x + w > cl[3] + 0.01 or y + h > cl[4] + 0.01) then return end
    local horiz = dir == "h"
    local len, wide = horiz and w or h, horiz and h or w
    r = min(r or 0, w * 0.5, h * 0.5)
    local n = clamp(ceil(len / (a0 ~= a1 and 4 or len > 60 and 16 or 3)), 2, a0 ~= a1 and 48 or 36)
    local solid = a0 * a >= 0.99 and a1 * a >= 0.99
    local function inset(p)
        local d = min(p, len - p)
        if d >= r then return 0 end
        d = r - d
        return r - sqrt(max(r * r - d * d, 0))
    end
    -- cuts: even steps, plus short ones along the rounded ends
    local cuts = {}
    if r >= 2 then
        for i = 0, 3 do cuts[#cuts + 1] = r * (1 - cos(i / 4 * pi * 0.5)) end
        n = max(1, min(n, ceil((len - r * 2) / 4)))
        if len > r * 2 then for i = 0, n do cuts[#cuts + 1] = r + (len - r * 2) * i / n end else cuts[#cuts + 1] = r end
        for i = 3, 0, -1 do cuts[#cuts + 1] = len - r * (1 - cos(i / 4 * pi * 0.5)) end
    else
        for i = 0, n do cuts[i + 1] = len * i / n end
    end
    for i = 1, #cuts - 1 do
        local p0, p1 = cuts[i], cuts[i + 1]
        local t = (p0 + p1) * 0.5 / len

        local i0, i1 = 0, 0
        if r >= 1 then i0, i1 = inset(p0), inset(min(p1, len)) end
        local c, op = mix(c0, c1, t), lerp(a0, a1, t) * a
        if horiz then
            local b0, b1 = i0, i1
            if corners == "top" then b0, b1 = 0, 0 end
            V3.quad(x + p0, y + i0, x + p1, y + i1, x + p1, y + wide - b1, x + p0, y + wide - b0, c, op)
        else
            if corners == "top" and p0 > len * 0.5 then i0, i1 = 0, 0 end
            V3.quad(x + i0, y + p0, x + wide - i0, y + p0, x + wide - i1, y + p1, x + i1, y + p1, c, op)
        end
    end
    -- quads have soft edges, so opaque strips get their joints covered just inside the outline
    if solid and wide > 2 then
        for i = 2, #cuts - 1 do
            local p = cuts[i]
            local e = min((r >= 1 and inset(p) or 0) + 1, wide * 0.5 - 0.5)
            local f = corners == "top" and horiz and 1 or e
            local c = mix(c0, c1, p / len)
            local p0, p1 = max(p - 1.25, 0.75), min(p + 1.25, len - 0.75)
            if horiz then V3.box(x + p0, y + e, p1 - p0, wide - e - f, c, a)
            else V3.box(x + e, y + p0, wide - e * 2, p1 - p0, c, a) end
        end
    end
end

-- soft shadow: grown boxes whose stacked opacity follows the (1 - t)^1.55 falloff
function V3.glow(x, y, w, h, r, col, a, size)
    a = a * Draw.alpha
    local n = size >= 12 and 7 or 4
    local have = 0
    for i = n, 1, -1 do
        local e = size * (i - 0.5) / n
        local want = a * (1 - e / size) ^ 1.55
        local add = (want - have) / (1 - have)
        have = want
        V3.rect(x - e, y - e, w + e * 2, h + e * 2, col, min(add, 0.98), r + e)
    end
end

-- Sprites are baked while the view turns, so they go through a buffer and skip the chunk CRCs
-- (nearly all the cost of an image, and never checked). The Adler sum does matter, a wrong one
-- loses the last rows, so it is summed per pixel on the way.
function V3.encode(w, h, col, al)
    local r, g, b = chan(col)
    local base = r + g * 256 + b * 65536
    local stride = w * 4 + 1
    local n = stride * h
    local buf = buffer.create(n)
    local k = 0
    local sa, sb, pa, pb = 1, 0, r + g + b, r * 4 + g * 3 + b * 2
    for y = 0, h - 1 do
        local at = y * stride + 1
        sb = sb + sa
        for x = 0, w - 1 do
            k = k + 1
            local v = al[k]
            buffer.writeu32(buf, at + x * 4, base + v * 16777216)
            sb = sb + sa * 4 + pb + v
            sa = sa + pa + v
        end
    end
    return "\137PNG\r\n\26\n\0\0\0\13IHDR" .. be32(w) .. be32(h) .. "\8\6\0\0\0\0\0\0\0"
        .. be32(n + 11) .. "IDAT\120\1\1" .. schar(n % 256, floor(n / 256), 255 - n % 256, 255 - floor(n / 256))
        .. buffer.tostring(buf) .. be32(sb % 65521 * 65536 + sa % 65521) .. "\0\0\0\0\0\0\0\0IEND\0\0\0\0"
end

-- sprite source: an alpha mask of mw x mh pixels at `ms` pixels per layout px, kept with a clear
-- border so sampling needs no edge tests
function V3.source(id, al, mw, mh, ms)
    local src = { id = id, mw = mw, mh = mh, ms = ms, w = mw / ms, h = mh / ms, shapes = {}, vars = {}, gen = V3.gen }
    local pad, s = {}, mw + 3
    for i = 1, s * (mh + 3) do pad[i] = 0 end
    for y = 0, mh - 1 do
        for x = 0, mw - 1 do pad[(y + 1) * s + x + 2] = al[y * mw + x + 1] end
    end
    src.al = pad
    return src
end

-- sampled source for round shapes: cover(u, v) -> 0..1 in layout pixels, made once
function V3.shape(id, w, h, ms, cover)
    local src = V3.srcs[id]
    if not src then
        local mw, mh, al = ceil(w * ms), ceil(h * ms), {}
        for y = 0, mh - 1 do
            for x = 0, mw - 1 do al[y * mw + x + 1] = floor(sat(cover((x + 0.5) / ms, (y + 0.5) / ms)) * 255 + 0.5) end
        end
        src = V3.source(id, al, mw, mh, ms)
        V3.srcs[id] = src
    end
    return src
end

-- the mask sheared and resampled for one variant
function V3.warp(src, v)
    local al, mw, mh, ms, s = src.al, src.mw, src.mh, src.ms, src.mw + 3
    local bw, bh, sx, sy = v.w, v.h, v.sx, v.sy
    local det = max(1 - sx * sy, 0.08)
    local nx, ny = min(3, max(1, ceil(ms / v.qx - 0.01))), min(3, max(1, ceil(ms / v.qy - 0.01)))
    local ux, vx = ms / (v.qx * det), -sy * ms / (v.qx * det)
    local uy, vy = -sx * ms / (v.qy * det), ms / (v.qy * det)
    local out = {}
    local scale = 1 / (nx * ny)
    for i = 1, bw * bh do out[i] = 0 end
    for j = 1, ny do
        for i = 1, nx do
            local ox, oy = (i - 0.5) / nx - bw * 0.5, (j - 0.5) / ny - bh * 0.5
            local U0, V0 = ux * ox + uy * oy + mw * 0.5 - 0.5, vx * ox + vy * oy + mh * 0.5 - 0.5
            local k = 0
            for _ = 1, bh do
                local U, V = U0, V0
                for _ = 1, bw do
                    k = k + 1
                    if U > -1 and V > -1 and U < mw and V < mh then
                        local x, y = floor(U), floor(V)
                        local fx, fy = U - x, V - y
                        local p = (y + 1) * s + x + 2
                        local a, c = al[p], al[p + s]
                        a = a + (al[p + 1] - a) * fx
                        c = c + (al[p + s + 1] - c) * fx
                        out[k] = out[k] + a + (c - a) * fy
                    end
                    U, V = U + ux, V + vx
                end
                U0, V0 = U0 + uy, V0 + vy
            end
        end
    end
    for i = 1, bw * bh do out[i] = floor(out[i] * scale + 0.5) end
    return out
end

-- bake resolution for an axis drawn at `k` screen px per layout px: Images have no mipmaps,
-- so small ones are baked small instead of being squeezed
V3.RES = { 0.35, 0.6, 1, 1.5, 2 }
function V3.res(k, cap)
    for i, v in ipairs(V3.RES) do
        if v >= cap then return cap, i end
        if v >= k * 0.8 then return v, i end
    end
    return cap, #V3.RES
end

V3.NEAR = { { 0, 1 }, { 0, -1 }, { 1, 0 }, { -1, 0 }, { 1, 1 }, { -1, -1 }, { 1, -1 }, { -1, 1 } }
function V3.free(v)
    local s = v and Draw.data[v.key] and Draw.sets[v.key]
    return s and #s > (s.frame == Draw.frame and s.n or 0)
end

-- source centred on cx, cy in one colour. The shear is quantised so variants get reused.
function V3.sprite(img, src, col, cx, cy, a)
    local w, h = src.w, src.h
    local cl = Draw.clip
    if cl and (cx - w * 0.5 < cl[1] - 1 or cy - h * 0.5 < cl[2] - 1 or cx + w * 0.5 > cl[3] + 1 or cy + h * 0.5 > cl[4] + 1) then return end
    if not V3.ready then return end
    local X, Y, xu, xv, yu, yv = V3.jac(cx, cy)
    if not X or xu <= 0.06 or yv <= 0.06 then return end
    local ex, ey = (w * xu + h * abs(xv)) * 0.5 + 2, (h * yv + w * abs(yu)) * 0.5 + 2
    if X + ex < 0 or Y + ey < 0 or X - ex > V3.vw or Y - ey > V3.vh then return end
    local qx, lx = V3.res(xu, src.ms)
    local qy, ly = V3.res(yv, src.ms)
    -- a narrow axis hides shear error, so its steps get wider
    local px, py = xu < 0.35 and 0.3 or xu < 0.6 and 0.2 or 0.1, yv < 0.35 and 0.3 or yv < 0.6 and 0.2 or 0.1
    local kx = clamp(floor(xv / xu / px + 0.5) * floor(px * 10 + 0.5), -30, 30)
    local ky = clamp(floor(yu / yv / py + 0.5) * floor(py * 10 + 0.5), -30, 30)
    local res = lx * 8 + ly
    local id = ((kx + 33) * 67 + ky + 33) * 64 + res
    if src.gen ~= V3.gen then src.gen, src.vars = V3.gen, {} end
    local set = src.vars[col]
    if not set then
        -- animated colours would pile up here
        V3.nvars = V3.nvars + 1
        if V3.nvars > 3000 then V3.nvars, V3.gen = 0, V3.gen + 1 end
        set = {}
        src.vars[col] = set
    end
    local v = set[id]
    local free = V3.free(v)
    -- while the view moves a one-step neighbour is as good (well under a pixel off); the exact
    -- one is made on the first still frame
    if not free and V3.moving then
        for i = 1, 8 do
            local n = V3.NEAR[i]
            local o = set[((kx + n[1] + 33) * 67 + ky + n[2] + 33) * 64 + res]
            if o and V3.free(o) then v, free = o, true break end
        end
    end
    if not free and V3.spent > V3.BUDGET then
        -- only a hitch gets here: the closest ready variant covers this frame
        local best
        v = nil
        for _, o in pairs(set) do
            if V3.free(o) then
                local d = abs(o.sx * 10 - kx) + abs(o.sy * 10 - ky) + abs(o.qx - qx) * 4 + abs(o.qy - qy) * 4
                if not best or d < best then best, v = d, o end
            end
        end
        if not v then return end
        free = true
    end
    if not v then
        local sx, sy = kx / 10, ky / 10
        v = { id = id, key = "v\0" .. src.id .. "\0" .. col .. "\0" .. id, sx = sx, sy = sy, qx = qx, qy = qy,
            w = ceil((w + abs(sx) * h) * qx) + 2, h = ceil((h + abs(sy) * w) * qy) + 2 }
        -- keep the pixel grid lined up with the source when nothing is resampled
        if qx == src.ms and kx == 0 and (v.w - src.mw) % 2 ~= 0 then v.w = v.w + 1 end
        if qy == src.ms and ky == 0 and (v.h - src.mh) % 2 ~= 0 then v.h = v.h + 1 end
        set[id] = v
    end
    local dw, dh = v.w / v.qx * xu, v.h / v.qy * yv
    Draw.v3, Draw.clip = false, nil
    if free then
        img(v.key, nil, X - dw * 0.5, Y - dh * 0.5, a, dw, dh)
    else
        local t0 = now()
        img(v.key, function()
            local al = src.shapes[v.id]
            if not al then
                al = V3.warp(src, v)
                src.shapes[v.id] = al
            end
            return V3.encode(v.w, v.h, col, al), 0, 0, v.w, v.h
        end, X - dw * 0.5, Y - dh * 0.5, a, dw, dh)
        V3.spent = V3.spent + now() - t0
        local s = Draw.sets[v.key]
        if s then s.keep = 3000 end
    end
    Draw.v3, Draw.clip = true, cl
end

function V3.text(img, x, y, s, style, col, a, limit)
    local f = Font[style]
    f.runs = f.runs or {}
    local run = f.runs[s]
    if not run then
        f.nruns = (f.nruns or 0) + 1
        if f.nruns > 1500 then f.runs, f.nruns = {}, 1 end
        run = codes(s)
        f.runs[s] = run
    end
    local pen = 0
    for _, c in ipairs(run) do
        local g = glyph(f, c)
        if g.w > 0 then
            if limit and pen + g.x0 + g.w > limit + 1 then return end
            local src = g.src
            if not src then
                src = V3.source(style .. "\0" .. c, g.al, g.w, g.h, 1)
                g.src = src
            end
            V3.sprite(img, src, col, x + pen + g.x0 + g.w * 0.5, y + g.y0 + g.h * 0.5, a)
        end
        pen = pen + g.adv
    end
end

function V3.circle(img, draw, x, y, radius, c, a, filled, thick)
    if radius <= 2 then
        local X, Y, _, _, _, _, k = V3.jac(x, y)
        if not X then return end
        local cl = Draw.clip
        Draw.v3, Draw.clip = false, nil
        draw(X, Y, radius * k, c, a, filled, thick)
        Draw.v3, Draw.clip = true, cl
        return
    end
    local ring = filled == false and (thick or 1) * 0.5 or nil
    local size = ceil(radius * 2 + 2)
    V3.sprite(img, V3.shape(sfmt("ci%g,%g", radius, ring or 0), size, size, 2, function(u, v)
        local d = sqrt((u - size * 0.5) ^ 2 + (v - size * 0.5) ^ 2) - radius
        if ring then d = abs(d) - ring end
        return 0.5 - d * 2
    end), c, x, y, a)
end
function V3.line(draw, x1, y1, x2, y2, c, a, thick)
    local X, Y, _, _, _, _, k = V3.jac(x1, y1)
    local X2, Y2 = V3.proj(x2, y2)
    if not X or not X2 then return end
    local cl = Draw.clip
    Draw.v3, Draw.clip = false, nil
    draw(X, Y, X2, Y2, c, a, (thick or 1) * k)
    Draw.v3, Draw.clip = true, cl
end

-- layout mouse: the sheet point under the cursor (or the crosshair in first person)
function V3.mouse(I)
    I.rx, I.ry = I.mx, I.my
    if not V3.ready then return end
    local x, y = V3.unproj(I.mx, I.my)
    if x then V3.lx, V3.ly = x, y elseif not I.m1 then V3.lx, V3.ly = -1e5, -1e5 end
    I.mx, I.my = V3.lx or -1e5, V3.ly or -1e5
end

-- flat or rounded fill
-- every primitive is a no-op once unloaded: Unload can run from a callback in the
-- middle of a frame, and anything drawn after it would be orphaned on screen
local function rect(x, y, w, h, c, a, r)
    if Draw.dead or w <= 0 or h <= 0 then return end
    local cl = Draw.clip
    if cl then
        local x2, y2 = min(x + w, cl[3]), min(y + h, cl[4])
        x, y = max(x, cl[1]), max(y, cl[2])
        w, h = x2 - x, y2 - y
        if w <= 0 or h <= 0 then return end
    end
    local op = (a or 1) * Draw.alpha
    if op <= 0.003 then return end
    if Draw.v3 then return V3.rect(x, y, w, h, c, op, r) end
    r = r or 0
    local n = Draw.nsq + 1
    Draw.nsq = n
    local o = Draw.sq[n]
    if not o then
        local d = Drawing.new("Square")
        d.Visible = false
        d.Filled = true
        d.Thickness = 1
        o = { d = d, v = false, r = 0 }
        Draw.sq[n] = o
    end
    local d = o.d
    if o.x ~= x or o.y ~= y then d.Position = Vector2.new(x, y) o.x, o.y = x, y end
    if o.w ~= w or o.h ~= h then d.Size = Vector2.new(w, h) o.w, o.h = w, h end
    if o.c ~= c then d.Color = c3(c) o.c = c end
    if o.a ~= op then d.Transparency = op o.a = op end
    -- Square radius is Corner (anti-aliased, all four corners); Rounding does nothing on Squares
    if o.r ~= r then d.Corner = r o.r = r end
    local z = nextZ()
    if o.z ~= z then d.ZIndex = z o.z = z end
    if not o.v then d.Visible = true o.v = true end
end

-- rounded rect with only the top or bottom corners rounded: the rounded fill plus a
-- flat cover over the other corners
local function rrect(x, y, w, h, c, a, r, corners)
    if corners == "top" then
        rect(x, y, w, h, c, a, r)
        local k = min(r, h)
        rect(x, y + h - k, w, k, c, a)
    elseif corners == "bottom" then
        rect(x, y, w, h, c, a, r)
        rect(x, y, w, min(r, h), c, a)
    else
        rect(x, y, w, h, c, a, r)
    end
end

local function circle(x, y, radius, c, a, filled, thick)
    if Draw.dead or radius <= 0 then return end
    local cl = Draw.clip
    if cl and (x - radius < cl[1] or y - radius < cl[2] or x + radius > cl[3] or y + radius > cl[4]) then return end
    local op = (a or 1) * Draw.alpha
    if op <= 0.003 then return end
    if Draw.v3 then return V3.circle(Draw.image, circle, x, y, radius, c, a, filled, thick) end
    local n = Draw.nci + 1
    Draw.nci = n
    local o = Draw.ci[n]
    if not o then
        local d = Drawing.new("Circle")
        d.Visible = false
        d.NumSides = 32
        o = { d = d, v = false }
        Draw.ci[n] = o
    end
    local d = o.d
    filled = filled ~= false
    thick = thick or 1
    if o.x ~= x or o.y ~= y then d.Position = Vector2.new(x, y) o.x, o.y = x, y end
    if o.r ~= radius then d.Radius = radius o.r = radius end
    if o.f ~= filled then d.Filled = filled o.f = filled end
    if o.t ~= thick then d.Thickness = thick o.t = thick end
    if o.c ~= c then d.Color = c3(c) o.c = c end
    if o.a ~= op then d.Transparency = op o.a = op end
    local z = nextZ()
    if o.z ~= z then d.ZIndex = z o.z = z end
    if not o.v then d.Visible = true o.v = true end
end

local function line(x1, y1, x2, y2, c, a, thick)
    if Draw.dead then return end
    local cl = Draw.clip
    if cl and (min(x1, x2) < cl[1] or min(y1, y2) < cl[2] or max(x1, x2) > cl[3] or max(y1, y2) > cl[4]) then return end
    local op = (a or 1) * Draw.alpha
    if op <= 0.003 then return end
    if Draw.v3 then return V3.line(line, x1, y1, x2, y2, c, a, thick) end
    local n = Draw.nli + 1
    Draw.nli = n
    local o = Draw.li[n]
    if not o then
        local d = Drawing.new("Line")
        d.Visible = false
        o = { d = d, v = false }
        Draw.li[n] = o
    end
    local d = o.d
    thick = thick or 1
    if o.x1 ~= x1 or o.y1 ~= y1 then d.From = Vector2.new(x1, y1) o.x1, o.y1 = x1, y1 end
    if o.x2 ~= x2 or o.y2 ~= y2 then d.To = Vector2.new(x2, y2) o.x2, o.y2 = x2, y2 end
    if o.t ~= thick then d.Thickness = thick o.t = thick end
    if o.c ~= c then d.Color = c3(c) o.c = c end
    if o.a ~= op then d.Transparency = op o.a = op end
    local z = nextZ()
    if o.z ~= z then d.ZIndex = z o.z = z end
    if not o.v then d.Visible = true o.v = true end
end

-- generated image; build() returns png, ox, oy, w, h (offset/size relative to x, y).
-- sw, sh stretch it.
local function image(key, build, x, y, a, sw, sh)
    if Draw.dead then return end
    local data = Draw.data[key]
    local meta = Draw.meta[key]
    if not data then
        local ok, d, ox, oy, w, h = pcall(build)
        if not ok then
            if not Library.warnedBuild then
                Library.warnedBuild = true
                warn("[astral] image build failed: " .. tostring(d))
            end
            return
        end
        if not d then return end
        data = d
        meta = { ox or 0, oy or 0, w, h }
        Draw.data[key] = data
        Draw.meta[key] = meta
        Draw.dataCount = Draw.dataCount + 1
    end
    x, y = x + meta[1], y + meta[2]
    local w, h = sw or meta[3], sh or meta[4]
    if w <= 0 or h <= 0 then return end
    local cl = Draw.clip
    if cl and (x < cl[1] - 0.01 or y < cl[2] - 0.01 or x + w > cl[3] + 0.01 or y + h > cl[4] + 0.01) then return end
    local op = (a or 1) * Draw.alpha
    if op <= 0.003 then return end
    local set = Draw.sets[key]
    if not set then
        set = { frame = 0, n = 0 }
        Draw.sets[key] = set
    end
    if set.frame ~= Draw.frame then set.frame = Draw.frame set.n = 0 end
    Draw.touched[set] = true
    local n = set.n + 1
    set.n = n
    local o = set[n]
    if not o then
        local d = Drawing.new("Image")
        d.Visible = false
        local ok = pcall(function() d.Data = data end)
        if not ok then d:Remove() set.n = n - 1 return end
        o = { d = d, v = false }
        set[n] = o
    end
    local d = o.d
    if o.x ~= x or o.y ~= y then d.Position = Vector2.new(x, y) o.x, o.y = x, y end
    if o.w ~= w or o.h ~= h then d.Size = Vector2.new(w, h) o.w, o.h = w, h end
    if o.a ~= op then d.Transparency = op o.a = op end
    local z = nextZ()
    if o.z ~= z then d.ZIndex = z o.z = z end
    if not o.v then d.Visible = true o.v = true end
end
Draw.image = image

-- text with its top-left at the ascent line
local function text(x, y, s, style, col, a, limit)
    if s == nil then return end
    s = tostring(s)
    if s == "" then return end
    if limit and limit <= 0 then return end
    local lim = limit and floor(limit) or nil
    if Draw.v3 then return V3.text(image, snap(x), y, s, style, col, a, lim) end
    local key = "t\0" .. style .. "\0" .. col .. "\0" .. (lim or "") .. "\0" .. s
    image(key, function() return buildText(s, style, col, lim) end, snap(x), y, a)
end

-- text centred on its cap height (draw::TextCapCentered)
local function textCap(x, cy, s, style, col, a, limit)
    local f = Font[style]
    text(x, floor(cy - (f.capTop + f.capBase) * 0.5), s, style, col, a, limit)
end

-- text whose cap top sits at y (draw::TextCapTop)
local function textTop(x, y, s, style, col, a, limit)
    text(x, snap(y - Font[style].capTop), s, style, col, a, limit)
end

-- hide now, remove later: removing Drawings that are still on screen crashes Matcha. Counted in
-- frames, since a hitch (the new copy loading) can eat any wait in seconds
local function destroyDrawings()
    Draw.dead = true
    local list = {}
    for _, pool in ipairs({ Draw.sq, Draw.qu, Draw.ci, Draw.li }) do
        for _, o in ipairs(pool) do list[#list + 1] = o.d end
    end
    for _, set in pairs(Draw.sets) do
        for i = 1, #set do list[#list + 1] = set[i].d end
    end
    Draw.sq, Draw.qu, Draw.ci, Draw.li, Draw.sets = {}, {}, {}, {}, {}
    for _, d in ipairs(list) do pcall(function() d.Visible = false end) end
    -- the library's own frame connection runs this until it returns true
    local frames, at = 0, 0
    local batch = max(6, ceil(#list / 60))
    Draw.clean = function()
        frames = frames + 1
        if frames < 15 then return false end
        for _ = 1, batch do
            at = at + 1
            local d = list[at]
            if not d then return true end
            pcall(function() d:Remove() end)
        end
        return false
    end
end

---------------------------------------------------------------- generated shapes

-- signed distance to a rounded rect at (0,0,w,h); corners: nil/"all", "top", "bottom", "left", "right"
local function sdRound(px, py, w, h, r, corners)
    local hx, hy = w * 0.5, h * 0.5
    local rr = r
    if corners == "top" and py > hy then rr = 0
    elseif corners == "bottom" and py < hy then rr = 0
    elseif corners == "left" and px > hx then rr = 0
    elseif corners == "right" and px < hx then rr = 0 end
    local qx = abs(px - hx) - hx + rr
    local qy = abs(py - hy) - hy + rr
    local ox, oy = max(qx, 0), max(qy, 0)
    return sqrt(ox * ox + oy * oy) + min(max(qx, qy), 0) - rr
end

-- rounded rect filled with a linear gradient; dir "h" or "v"
local function gradImage(w, h, r, c0, c1, dir, corners)
    return function()
        local iw, ih = ceil(w), ceil(h)
        return pngFrom(iw, ih, function(x, y)
            local cov = sat(0.5 - sdRound(x + 0.5, y + 0.5, w, h, r, corners))
            if cov <= 0 then return 0, 0 end
            local t = dir == "h" and (x + 0.5) / w or (y + 0.5) / h
            return mix(c0, c1, sat(t)), cov
        end), 0, 0, iw, ih
    end
end

local function gradRect(x, y, w, h, r, c0, c1, dir, a, corners)
    if w <= 0 or h <= 0 then return end
    if Draw.v3 then
        return V3.grad(x, y, w, h, c0, 1, c1, 1, dir, a, r, corners)
    end
    local key = sfmt("g\0%g\0%g\0%g\0%d\0%d\0%s\0%s", w, h, r, c0, c1, dir, corners or "")
    image(key, gradImage(w, h, r, c0, c1, dir, corners), x, y, a)
end

-- linear gradient: one row (or column) at the real length, stretched only along the
-- constant axis. Images sample with wrap-around, so stretching along the gradient
-- would bleed the far end into the first and last pixels.
local function rampImage(c0, a0, c1, a1, dir, n)
    return function()
        if dir == "h" then
            return pngFrom(n, 1, function(x) local t = (x + 0.5) / n return mix(c0, c1, t), lerp(a0, a1, t) end), 0, 0, n, 1
        end
        return pngFrom(1, n, function(_, y) local t = (y + 0.5) / n return mix(c0, c1, t), lerp(a0, a1, t) end), 0, 0, 1, n
    end
end

local function ramp(x, y, w, h, c0, a0, c1, a1, dir, a)
    w, h = snap(w), snap(h)
    if w <= 0 or h <= 0 then return end
    if Draw.v3 then return V3.grad(x, y, w, h, c0, a0, c1, a1, dir, a) end
    local n = dir == "h" and w or h
    local key = sfmt("r\0%d\0%g\0%d\0%g\0%s\0%d", c0, a0, c1, a1, dir, n)
    image(key, rampImage(c0, a0, c1, a1, dir, n), x, y, a, w, h)
end

-- glow around a rounded rect (draw::Glow): rings fading over `size` px with a
-- (1 - t)^1.55 falloff. Baked at full alpha (the Drawing's transparency scales it)
-- and sliced so that only the corners depend on the rect's sub-pixel offset.
local function glowAlpha(d, size)
    if d < -1 then return 0 end
    if d < 0 then return 1 end
    if d >= size then return 0 end
    return (1 - d / size) ^ 1.55
end

-- the shadow is hollow where the casting rect sits (rect = shadow rect moved back by ox, oy),
-- so an offset shadow still hugs the rect instead of leaving a lit strip under it
local function glowPiece(vw, vh, rx, ry, rw, rh, r, size, col, x0, y0, pw, ph, ox, oy)
    return function()
        return pngFrom(pw, ph, function(x, y)
            local px, py = x0 + x + 0.5 - rx, y0 + y + 0.5 - ry
            local d = sdRound(px, py, rw, rh, r)
            local a
            if d < 0 then
                a = sdRound(px + ox, py + oy, rw, rh, r) < -1 and 0 or 1
            else
                a = glowAlpha(d, size)
            end
            if a <= 0 then return 0, 0 end
            return col, a
        end), 0, 0, pw, ph
    end
end

local function glow(x, y, w, h, r, col, a, size, ox, oy)
    if a <= 0.004 or size <= 0 or w <= 0 or h <= 0 then return end
    ox, oy = ox or 0, oy or 0
    x, y = x + ox, y + oy
    r = min(r, w * 0.5, h * 0.5)
    if Draw.v3 then return V3.glow(x, y, w, h, r, col, a, size) end
    local ix0, iy0 = floor(x - size), floor(y - size)
    local ix1, iy1 = ceil(x + w + size), ceil(y + h + size)
    local gw, gh = ix1 - ix0, iy1 - iy0
    local lx, ly = x - ix0, y - iy0             -- rect offset inside the image
    local mx, my = ix1 - (x + w), iy1 - (y + h) -- right / bottom margins
    -- slices reach past the offset so the skipped centre stays under the casting rect
    local cx = ceil(max(lx, mx) + r + abs(ox))
    local cy = ceil(max(ly, my) + r + abs(oy))
    local sliceX, sliceY = gw >= 2 * cx + 2, gh >= 2 * cy + 2
    -- virtual image: the same margins around a rect just big enough for the slices
    local vw = sliceX and (2 * cx + 1) or gw
    local vh = sliceY and (2 * cy + 1) or gh
    local rw, rh = vw - lx - mx, vh - ly - my
    local cols = sliceX and { { 0, cx, ix0, cx }, { cx, 1, ix0 + cx, gw - 2 * cx }, { cx + 1, cx, ix1 - cx, cx } } or { { 0, gw, ix0, gw } }
    local rows = sliceY and { { 0, cy, iy0, cy }, { cy, 1, iy0 + cy, gh - 2 * cy }, { cy + 1, cy, iy1 - cy, cy } } or { { 0, gh, iy0, gh } }
    local base = sfmt("gl\0%g\0%g\0%g\0%g\0%g\0%g\0%g\0%g\0%d\0%g\0%g\0", lx, ly, mx, my, r, size, sliceX and 0 or w, sliceY and 0 or h, col, ox, oy)
    for ri, rw_ in ipairs(rows) do
        for ci, cw in ipairs(cols) do
            if not (sliceX and sliceY and ri == 2 and ci == 2) then
                local key = base .. ci .. "," .. ri
                image(key, glowPiece(vw, vh, lx, ly, rw, rh, r, size, col, cw[1], rw_[1], cw[2], rw_[2], ox, oy),
                    cw[3], rw_[3], a, cw[4], rw_[4])
            end
        end
    end
end

-- alpha-mask image (icons) in one colour
local function maskImage(mask, col)
    return function()
        return pngFrom(mask.w, mask.h, function(x, y)
            local v = mask.al[y * mask.w + x + 1]
            if v == 0 then return 0, 0 end
            return col, v / 255
        end), 0, 0, mask.w, mask.h
    end
end

local Icons = {}
for name, ic in pairs(ASSETS.icons) do
    local al = {}
    for i = 1, #ic.data / 2 do al[i] = tonumber(ssub(ic.data, i * 2 - 1, i * 2), 16) end
    Icons[name] = { w = ic.w, h = ic.h, al = al }
end

-- centred like IconAtlas::Draw
local function icon(name, cx, cy, col, a)
    local m = Icons[name] or Icons.list
    if Draw.v3 then
        m.src = m.src or V3.source("ic" .. name, m.al, m.w, m.h, 1)
        return V3.sprite(image, m.src, col, floor(cx - m.w * 0.5 + 0.5) + m.w * 0.5, floor(cy - m.h * 0.5 + 0.5) + m.h * 0.5, a)
    end
    image("ic\0" .. name .. "\0" .. col, maskImage(m, col), floor(cx - m.w * 0.5 + 0.5), floor(cy - m.h * 0.5 + 0.5), a)
end

-- 3D star: the same outline as a sprite source
function V3.star(x, y, radius, rot, id, a)
    local size = ceil(radius * 2) + 2
    local c, pts = size * 0.5, nil
    V3.sprite(image, V3.shape(sfmt("st%g,%d", radius, id), size, size, 2, function(u, v)
        if not pts then
            pts = {}
            for i = 0, 9 do
                local r = (i % 2 == 1) and radius * 0.47 or radius
                local ang = rot - pi * 0.5 + i * pi / 5
                pts[i + 1] = { c + cos(ang) * r, c + sin(ang) * r }
            end
        end
        local n = 0
        for s = 0, 3 do
            local px, py = u + (s % 2 - 0.5) * 0.25, v + (floor(s / 2) - 0.5) * 0.25
            local odd, j = false, 10
            for i = 1, 10 do
                local xi, yi, xj, yj = pts[i][1], pts[i][2], pts[j][1], pts[j][2]
                if (yi > py) ~= (yj > py) and px < (xj - xi) * (py - yi) / (yj - yi) + xi then odd = not odd end
                j = i
            end
            if odd then n = n + 1 end
        end
        return n / 4
    end), 0xFFFFFF, x, y, a)
end
-- five-pointed star (draw::Star), 4x4 supersampled
local function starImage(radius, rot, fx, fy)
    return function()
        local size = ceil(radius * 2) + 3
        local c = size * 0.5
        local pts = {}
        for i = 0, 9 do
            local r = (i % 2 == 1) and radius * 0.47 or radius
            local ang = rot - pi * 0.5 + i * pi / 5
            pts[#pts + 1] = { c + fx + cos(ang) * r, c + fy + sin(ang) * r }
        end
        local function inside(px, py)
            local odd = false
            local j = 10
            for i = 1, 10 do
                local xi, yi, xj, yj = pts[i][1], pts[i][2], pts[j][1], pts[j][2]
                if (yi > py) ~= (yj > py) and px < (xj - xi) * (py - yi) / (yj - yi) + xi then odd = not odd end
                j = i
            end
            return odd
        end
        return pngFrom(size, size, function(x, y)
            local n = 0
            for sy = 0, 3 do
                for sx = 0, 3 do
                    if inside(x + (sx + 0.5) / 4, y + (sy + 0.5) / 4) then n = n + 1 end
                end
            end
            if n == 0 then return 0, 0 end
            return 0xFFFFFF, n / 16
        end), -floor(c), -floor(c), size, size
    end
end

local HUE = { 0xFF0000, 0xFFFF00, 0x00FF00, 0x00FFFF, 0x0000FF, 0xFF00FF, 0xFF0000 }
local function hueImage(h)
    return function()
        return pngFrom(1, h, function(_, y)
            local t = (y + 0.5) / h * 6
            local i = min(floor(t), 5)
            return mix(HUE[i + 1], HUE[i + 2], t - i), 1
        end), 0, 0, 1, h
    end
end

local function checkerImage(w, h, cell)
    return function()
        return pngFrom(w, h, function(x, y)
            local cx, cy = floor(x / cell), floor(y / cell)
            return ((cx + cy) % 2 == 1) and 0x8C8C8C or 0xC8C8C8, 1
        end), 0, 0, w, h
    end
end

-- picker strips in 3D: hue column and alpha checkerboard
function V3.hue(x, y, w, h)
    for i = 1, 6 do V3.grad(x, y + h * (i - 1) / 6, w, h / 6, HUE[i], 1, HUE[i + 1], 1, "v", 1) end
end

-- saturation / value square as overlapping solid cells (stacked translucent ramps show joints)
function V3.satval(x, y, size, hue)
    local n = 24
    local st = size / n
    V3.cells = (V3.cells or 0) + (V3.hueAt ~= hue and n * n or 0)
    V3.hueAt = hue
    if V3.cells > 20000 then
        V3.cells = 0
        for k in pairs(C3) do C3[k] = nil end
    end
    for j = 0, n - 1 do
        for i = 0, n - 1 do
            rect(x + i * st, y + j * st, min(st + 1.5, size - i * st), min(st + 1.5, size - j * st), hsv(hue, i / (n - 1), 1 - j / (n - 1)), 1)
        end
    end
end

-- with `col`, the strip fades into it from left to right
function V3.checker(x, y, w, h, cell, col)
    if col then
        for j = 0, ceil(h / cell) - 1 do
            for i = 0, ceil(w / cell) - 1 do
                local px, py = i * cell, j * cell
                rect(x + px, y + py, min(cell + 1.5, w - px), min(cell + 1.5, h - py),
                    mix((i + j) % 2 == 1 and 0x8C8C8C or 0xC8C8C8, col, min(1, (px + cell * 0.5) / w)), 1)
            end
        end
        return
    end
    rect(x, y, w, h, 0xC8C8C8, 1)
    for j = 0, ceil(h / cell) - 1 do
        for i = (j + 1) % 2, ceil(w / cell) - 1, 2 do
            local px, py = i * cell, j * cell
            rect(x + px, y + py, min(cell, w - px), min(cell, h - py), 0x8C8C8C, 1)
        end
    end
end

---------------------------------------------------------------- input

local I = { mx = 0, my = 0, m1 = false, m2 = false, active = true, keys = {} }
local mouseObj

local function pollInput()
    I.active = isrbxactive() == true
    if not mouseObj then
        local lp = Players.LocalPlayer
        mouseObj = lp and lp:GetMouse()
    end
    local px, py = I.mx, I.my
    if mouseObj then I.mx, I.my = mouseObj.X or 0, mouseObj.Y or 0 end
    V3.mouse(I)
    I.moved = px ~= I.mx or py ~= I.my
    local d1 = I.active and ismouse1pressed() == true
    local d2 = I.active and ismouse2pressed() == true
    I.m1p, I.m1r, I.m1 = d1 and not I.m1, (not d1) and I.m1, d1
    I.m2p, I.m2r, I.m2 = d2 and not I.m2, (not d2) and I.m2, d2
end

local function inRect(x, y, w, h) return I.mx >= x and I.mx < x + w and I.my >= y and I.my < y + h end

-- Matcha has no wheel input, but Roblox zooms the camera on every wheel step
-- (x0.79). While a scroll area is hovered the zoom change is read as wheel steps,
-- and once the wheel rests the same steps are sent back with mousescroll so the
-- camera ends where it was. Doesn't work in first person or at max zoom.

local WH = { prev = nil, res = 0, pend = 0, lastAt = 0, mute = 0, head = nil, headAt = -1,
    STEP = 0.231, HIT = 0.231 * 0.6, LEAK = 0.25, UNDO_AFTER = 0.8, MUTE = 0.35 }

local function camZoom()
    local cam = workspace.CurrentCamera
    if not cam then return nil end
    local t = now()
    if t - WH.headAt > 0.5 then
        WH.headAt = t
        local lp = Players.LocalPlayer
        local ch = lp and lp.Character
        WH.head = ch and (ch:FindFirstChild("Head") or ch:FindFirstChild("HumanoidRootPart"))
    end
    local h = WH.head
    if not h then return nil end
    local ok, d = pcall(function() return (cam.Position - h.Position).Magnitude end)
    return ok and d or nil
end




local function wheelRestore()
    local steps = WH.pend
    WH.pend, WH.res = 0, 0
    if steps ~= 0 and mousescroll then
        pcall(mousescroll, -steps)
        WH.mute = WH.MUTE
    end
end

local function wheelSteps(dt)
    if WH.pend ~= 0 and now() - WH.lastAt > WH.UNDO_AFTER then wheelRestore() end
    local d = camZoom()
    if not d or d < 1.5 then WH.prev = nil return 0 end
    local prev = WH.prev
    WH.prev = d
    if WH.mute > 0 then WH.mute = WH.mute - dt return 0 end
    if not prev then return 0 end
    local r = math.log(d / prev)
    if abs(r) > 0.7 then WH.res = 0 return 0 end
    local res = WH.res * exp(-dt / WH.LEAK) + r
    local n = 0
    if res <= -WH.HIT then
        n, res = 1, res + WH.STEP
    elseif res >= WH.HIT then
        n, res = -1, res - WH.STEP
    end
    WH.res = res
    if n ~= 0 then
        WH.pend = WH.pend + n
        WH.lastAt = now()
    end
    return n
end

local function wheelLeave()
    if WH.pend ~= 0 then wheelRestore() end
    WH.prev, WH.res = nil, 0
end

-- first person locks the cursor; one wheel step out frees it
local FM = { out = 0, busy = false, state = false }

local function freeMouseSync(want)
    if FM.busy or FM.state == want or not mousescroll then return end
    FM.busy, FM.state = true, want
    task.spawn(function()
        if want then
            for _ = 1, 4 do
                local d = camZoom()
                if not d or d >= 1 then break end
                WH.prev, WH.mute = nil, 0.6
                pcall(mousescroll, -1)
                FM.out = FM.out + 1
                task.wait(0.2)
            end
        elseif FM.out > 0 then
            WH.prev, WH.mute = nil, 0.6
            pcall(mousescroll, FM.out)
            FM.out = 0
        end
        FM.busy = false
    end)
end

local function keyDown(vk)
    if not I.active or not vk or vk == 0 then return false end
    if vk == 1 then return I.m1 end
    if vk == 2 then return I.m2 end
    return iskeypressed(vk) == true
end

-- edge + auto-repeat. A key only polled now and then (typing, toggles, capture) resyncs without
-- firing when it wasn't polled last frame, so a stale "down" never swallows its next press
local function keyPress(vk, rep)
    local st = I.keys[vk]
    if not st then st = {} I.keys[vk] = st end
    local d = keyDown(vk)
    local frame = Draw.frame
    if st.at and st.at < frame - 1 then st.d = d end
    st.at = frame
    local fire = false
    if d and not st.d then
        fire = true
        st.t = now() + 0.4
    elseif rep and d and st.t and now() >= st.t then
        fire = true
        st.t = now() + 0.035
    end
    st.d = d
    return fire
end

local KEY_NAMES = {
    [1] = "Mouse 1", [2] = "Mouse 2", [4] = "Mouse 3", [5] = "Mouse 4", [6] = "Mouse 5",
    [8] = "Backspace", [9] = "Tab", [13] = "Enter", [16] = "Shift", [17] = "Ctrl", [18] = "Alt", [19] = "Pause", [20] = "Caps Lock",
    [27] = "Escape", [32] = "Space", [33] = "Page Up", [34] = "Page Down", [35] = "End", [36] = "Home",
    [37] = "Left", [38] = "Up", [39] = "Right", [40] = "Down", [44] = "Print Screen", [45] = "Insert", [46] = "Delete",
    [91] = "Left Super", [92] = "Right Super", [93] = "Menu", [106] = "Keypad *", [107] = "Keypad +", [109] = "Keypad -",
    [110] = "Keypad .", [111] = "Keypad /", [144] = "Num Lock", [145] = "Scroll Lock",
    [160] = "Left Shift", [161] = "Right Shift", [162] = "Left Ctrl", [163] = "Right Ctrl", [164] = "Left Alt", [165] = "Right Alt",
    [186] = ";", [187] = "=", [188] = ",", [189] = "-", [190] = ".", [191] = "/", [192] = "`", [219] = "[", [220] = "\\", [221] = "]", [222] = "'",
}

local function keyName(vk)
    if not vk or vk == 0 then return "None" end
    if KEY_NAMES[vk] then return KEY_NAMES[vk] end
    if (vk >= 0x30 and vk <= 0x39) or (vk >= 0x41 and vk <= 0x5A) then return schar(vk) end
    if vk >= 0x60 and vk <= 0x69 then return "Keypad " .. (vk - 0x60) end
    if vk >= 0x70 and vk <= 0x87 then return "F" .. (vk - 0x6F) end
    return sfmt("Key %d", vk)
end

local NAME_VK = {
    insert = 0x2D, delete = 0x2E, home = 0x24, ["end"] = 0x23, pageup = 0x21, pagedown = 0x22,
    rightshift = 0xA1, leftshift = 0xA0, shift = 0x10, rightcontrol = 0xA3, leftcontrol = 0xA2, control = 0x11, ctrl = 0x11,
    rightalt = 0xA5, leftalt = 0xA4, alt = 0x12, tab = 0x09, capslock = 0x14, space = 0x20, enter = 0x0D, ["return"] = 0x0D,
    backspace = 0x08, escape = 0x1B, up = 0x26, down = 0x28, left = 0x25, right = 0x27,
    mouse1 = 1, mouse2 = 2, mouse3 = 4, mouse4 = 5, mouse5 = 6, m1 = 1, m2 = 2, m3 = 4, m4 = 5, m5 = 6,
    numlock = 0x90, scrolllock = 0x91, pause = 0x13, none = 0, ["-"] = 0,
}

local function toVk(k)
    if type(k) == "number" then return k end
    if type(k) == "string" then
        local s = string.lower((k:gsub("^Enum%.KeyCode%.", ""):gsub("%s", "")))
        if NAME_VK[s] then return NAME_VK[s] end
        if #s == 1 then
            local b = sbyte(string.upper(s))
            if (b >= 0x30 and b <= 0x39) or (b >= 0x41 and b <= 0x5A) then return b end
        end
        local f = s:match("^f(%d+)$")
        if f then return 0x6F + tonumber(f) end
        local kp = s:match("^keypad(%d)$") or s:match("^kp(%d)$")
        if kp then return 0x60 + tonumber(kp) end
    end
    if typeof and typeof(k) == "EnumItem" then return toVk(tostring(k)) end
    return 0
end

Library.KeyName = keyName
Library.ToVk = toVk

-- typed characters (US layout)
local SHIFTED = { [0x30] = ")", [0x31] = "!", [0x32] = "@", [0x33] = "#", [0x34] = "$", [0x35] = "%", [0x36] = "^", [0x37] = "&", [0x38] = "*", [0x39] = "(",
    [186] = ":", [187] = "+", [188] = "<", [189] = "_", [190] = ">", [191] = "?", [219] = "{", [220] = "|", [221] = "}", [222] = "\"", [192] = "~" }
local PLAIN = { [186] = ";", [187] = "=", [188] = ",", [189] = "-", [190] = ".", [191] = "/", [219] = "[", [220] = "\\", [221] = "]", [222] = "'", [192] = "`",
    [0x6A] = "*", [0x6B] = "+", [0x6D] = "-", [0x6E] = ".", [0x6F] = "/" }
local TYPE_KEYS = {}
for vk = 0x30, 0x39 do TYPE_KEYS[#TYPE_KEYS + 1] = vk end
for vk = 0x41, 0x5A do TYPE_KEYS[#TYPE_KEYS + 1] = vk end
for vk = 0x60, 0x6F do TYPE_KEYS[#TYPE_KEYS + 1] = vk end
for vk in pairs(PLAIN) do if vk > 0x6F then TYPE_KEYS[#TYPE_KEYS + 1] = vk end end
for _, vk in ipairs({ 0x20, 0x08, 0x2E, 0x1B, 0x0D }) do TYPE_KEYS[#TYPE_KEYS + 1] = vk end

local function typedChars()
    local out = {}
    local shift = keyDown(0x10)
    for _, vk in ipairs(TYPE_KEYS) do
        if keyPress(vk, true) then
            if vk == 0x08 or vk == 0x2E then out[#out + 1] = "\b"
            elseif vk == 0x1B then out[#out + 1] = "\27"
            elseif vk == 0x0D then out[#out + 1] = "\r"
            elseif vk == 0x20 then out[#out + 1] = " "
            elseif vk >= 0x41 and vk <= 0x5A then out[#out + 1] = shift and schar(vk) or schar(vk + 32)
            elseif vk >= 0x30 and vk <= 0x39 then out[#out + 1] = shift and SHIFTED[vk] or schar(vk)
            elseif vk >= 0x60 and vk <= 0x69 then out[#out + 1] = schar(vk - 0x30)
            else out[#out + 1] = (shift and SHIFTED[vk]) or PLAIN[vk] end
        end
    end
    return out
end

-- removes the last UTF-8 character
local function backspace(s)
    local n = #s
    if n == 0 then return s end
    local i = n
    while i > 1 and sbyte(s, i) >= 0x80 and sbyte(s, i) < 0xC0 do i = i - 1 end
    return ssub(s, 1, i - 1)
end

---------------------------------------------------------------- metrics (spec.h, 100% scale)

local M = {
    window_w = 600, window_h = 620, window_min_w = 540, window_min_h = 470, window_rounding = 6, window_shadow = 18,
    title_h = 44, title_text_x = 13, tab_spacing = 36, tab_last_from_right = 29, tab_hit = 30,
    pad_x = 14, pad_y = 12, gap = 12, card_h = 42, card_inset = 7, card_rounding = 6, card_text_x = 10, card_chevron_right = 14,
    footer_h = 26, footer_text_x = 13,
    panel_header_h = 32, panel_rounding = 6, panel_pad_x = 14, panel_pad_y = 11, panel_extra_bottom = 4, item_spacing = 10,
    scroll_w = 3, scroll_right = 5, scroll_step = 64,
    checkbox = 16, checkbox_rounding = 3.5, row_h = 18, label_gap = 12, glow = 9, glow_alpha = 0.255, dot = 14,
    accessory_inset = 1, accessory_gap = 6, frame_h = 20, frame_rounding = 4, frame_text_x = 8, caption_to_frame = 16,
    slider_h = 21, slider_track_y = 16, slider_track_h = 3, button_h = 24, list_row_h = 30,
    popup_rounding = 6, popup_pad_x = 14, popup_pad_y = 11, popup_w = 256, popup_offset = 6, dropdown_item_h = 20,
    dropdown_pad_bottom = 4, bind_w = 226, picker_sv = 170, picker_bar = 12, picker_gap = 8, picker_side_w = 118,
    tooltip_wrap = 300, tooltip_pad_x = 10, tooltip_pad_y = 8,
}

---------------------------------------------------------------- UI state

local DT = 1 / 60
local TIME = 0

local UI = {
    depth = 0,        -- layer being drawn: 0 = window, n = n-th popup level
    hoverDepth = -1,  -- layer under the mouse
    stack = {},       -- open popups
    active = nil,     -- widget holding the left button
    claimed = false,  -- a widget took this frame's press
    focus = nil,      -- keyboard owner { kind, ... }
    search = "",
    closedNow = {},   -- owners whose popup this press closed
    hot = nil, hotAt = 0, hotX = 0, hotY = 0, tip = nil, tipT = 0,
    dim = false,
    right = nil,      -- right edge override for items (picker side column)
}

local function anim(e, key, target, rate, init)
    local a = e._a
    if not a then a = {} e._a = a end
    local v = a[key]
    if v == nil then v = init or target end
    if not Library.Animations then
        v = target
    else
        v = target + (v - target) * exp(-rate * DT)
        if abs(v - target) < 0.0015 then v = target end
    end
    a[key] = v
    return v
end

-- colour-mix factor rounded so animations reuse a handful of text images
local function q(t) return floor(t * 12 + 0.5) / 12 end

-- glow colour rounded to 5 bits a channel (rainbow colours would rebuild every frame)
local function qcol(c)
    local r, g, b = chan(c)
    return rgb(floor(r / 8) * 8, floor(g / 8) * 8, floor(b / 8) * 8)
end

local function fire(e, ...)
    if e.callback then
        local ok, err = pcall(e.callback, ...)
        if not ok then warn("[astral] callback error (" .. tostring(e.name) .. "): " .. tostring(err)) end
    end
    if e.listeners then
        for _, fn in ipairs(e.listeners) do
            local ok, err = pcall(fn, ...)
            if not ok then warn("[astral] callback error (" .. tostring(e.name) .. "): " .. tostring(err)) end
        end
    end
end

-- popups --------------------------------------------------------------------

local function findPopup(owner, kind)
    for i, p in ipairs(UI.stack) do
        if p.owner == owner and (not kind or p.kind == kind) then return p, i end
    end
    return nil
end

local function closeFrom(depth)
    for i = #UI.stack, 1, -1 do
        local p = UI.stack[i]
        if p.depth >= depth then
            table.remove(UI.stack, i)
            if p.onClose then pcall(p.onClose, p) end
        end
    end
end

local function closePopup(p)
    if p then closeFrom(p.depth) end
end

local function openPopup(owner, kind, data)
    closeFrom(UI.depth + 1)
    local p = data or {}
    p.owner, p.kind, p.depth, p.t, p.openedAt = owner, kind, UI.depth + 1, 0, Draw.frame
    UI.stack[#UI.stack + 1] = p
    return p
end

-- popup opening reveal (PopupReveal): 0..1 over 0.16 s
local function reveal(p)
    if not Library.Animations then p.t = 1 return 1 end
    p.t = min(1, p.t + min(DT, 1 / 15) / 0.16)
    return p.t
end

-- widget behaviour -----------------------------------------------------------

-- hovered: mouse over the rect on the current layer; pressed: click released inside
-- (or on press when onPress). The widget holding the button keeps it until release.
local function behavior(e, x, y, w, h, onPress)
    local cl = Draw.clip
    local inside = inRect(x, y, w, h) and (not cl or (I.mx >= cl[1] and I.mx < cl[3] and I.my >= cl[2] and I.my < cl[4]))
    local hovered = inside and UI.hoverDepth == UI.depth and (UI.active == nil or UI.active == e)
    local pressed = false
    if hovered and I.m1p and not UI.claimed then
        UI.active = e
        UI.claimed = true
        if onPress then pressed = true end
    end
    local held = UI.active == e and I.m1
    if UI.active == e and I.m1r then
        if not onPress and inside then pressed = true end
        UI.active = nil
    end
    return hovered, held, pressed
end

local function setTip(e, s, x, y, w, h)
    if s and inRect(x, y, w, h) and UI.hoverDepth == UI.depth and not UI.active then
        if UI.hot ~= e then
            UI.hot, UI.hotAt = e, now()
        end
        UI.tip = s
        UI.hotSeen = true
    end
end

-- search dimming: a row that doesn't match the footer search draws at 26%
local function contains(hay, needle)
    return string.find(string.lower(hay), string.lower(needle), 1, true) ~= nil
end

-- an item matches by its label, its placeholder, its list rows or anything inside its settings popups
local Search = {}

function Search.item(e, s)
    if e.visible == false then return false end
    if e.name ~= "" and contains(e.name, s) then return true end
    if e.placeholder and e.placeholder ~= "" and contains(e.placeholder, s) then return true end
    if e.kind == "list" then
        for _, opt in ipairs(e.options) do
            local n = type(opt) == "table" and (opt.Name or opt[1]) or opt
            if n and contains(tostring(n), s) then return true end
        end
    end
    for _, a in ipairs(e.acc) do
        if a.items then
            for _, sub in ipairs(a.items) do
                if Search.item(sub, s) then return true end
            end
        end
    end
    return false
end

function Search.panel(p, s)
    if p.visible == false then return false end
    if p.name and contains(p.name, s) then return true end
    for _, e in ipairs(p.items) do
        if Search.item(e, s) then return true end
    end
    return false
end

function Search.page(pg, s)
    if contains(pg.name, s) then return true end
    for _, p in ipairs(pg.panels) do
        if Search.panel(p, s) then return true end
    end
    return false
end

function Search.tab(t, s)
    if contains(t.name, s) then return true end
    for _, pg in ipairs(t.pages) do
        if Search.page(pg, s) then return true end
    end
    return false
end

-- verdicts per search text, refreshed twice a second so SetVisible / SetOptions still show up
Search.cache = { s = nil, at = 0, v = {} }
function Search.hit(obj, fn)
    local s = UI.search
    local t = os.clock()
    if Search.cache.s ~= s or t - Search.cache.at > 0.5 then
        Search.cache.s, Search.cache.at, Search.cache.v = s, t, {}
    end
    local v = Search.cache.v[obj]
    if v == nil then
        v = fn(obj, s)
        Search.cache.v[obj] = v
    end
    return v
end

-- new search text: if the open page has nothing, jump to the first tab / page that does
function Search.navigate(win)
    local s = UI.search
    if s == "" or #win.tabs == 0 then return end
    local tab = win.tabs[win.current]
    if tab then
        local pg = tab.pages[tab.page] or tab.pages[1]
        if pg and Search.hit(pg, Search.page) then return end
        for i, p in ipairs(tab.pages) do
            if Search.hit(p, Search.page) then tab:SetPage(i) return end
        end
    end
    for ti, t in ipairs(win.tabs) do
        for pi, p in ipairs(t.pages) do
            if Search.hit(p, Search.page) then
                win:SetTab(ti)
                t:SetPage(pi)
                return
            end
        end
    end
end

local function searchScope(label, accessory)
    local dim = false
    if UI.depth > 0 then
        dim = false
    elseif accessory then
        dim = UI.dim
    elseif UI.search ~= "" and label then
        local e = UI.row
        dim = not (UI.panelHit or contains(label, UI.search) or (e and Search.hit(e, Search.item)))
        UI.dim = dim
    else
        UI.dim = false
    end
    if dim then
        local prev = Draw.alpha
        Draw.alpha = prev * 0.26
        return prev
    end
    return nil
end

local function endScope(prev) if prev then Draw.alpha = prev end end

---------------------------------------------------------------- primitives used by widgets

-- check mark (draw::Check), animated by progress
local function drawCheck(bx, by, size, col, a, thick, progress)
    if progress <= 0 then return end
    local u = size / 16
    local ax, ay = bx + 3.8 * u, by + 7.9 * u
    local mx, my = bx + 6.8 * u, by + 10.7 * u
    local cx, cy = bx + 11.7 * u, by + 4.9 * u
    local l1 = sqrt((mx - ax) ^ 2 + (my - ay) ^ 2)
    local l2 = sqrt((cx - mx) ^ 2 + (cy - my) ^ 2)
    local drawn = (l1 + l2) * sat(progress)
    if drawn <= l1 then
        local t = drawn / l1
        line(ax, ay, lerp(ax, mx, t), lerp(ay, my, t), col, a, thick)
    else
        line(ax, ay, mx, my, col, a, thick)
        local t = min(1, (drawn - l1) / l2)
        line(mx, my, lerp(mx, cx, t), lerp(my, cy, t), col, a, thick)
        circle(mx, my, thick * 0.5, col, a)
    end
end

local function chevron(cx, cy, w, h, up, col, a, thick)
    local hw, hh = w * 0.5, h * 0.5
    local s = up and -1 or 1
    line(cx - hw, cy - hh * s, cx, cy + hh * s, col, a, thick)
    line(cx, cy + hh * s, cx + hw, cy - hh * s, col, a, thick)
end

-- symmetric plus on whole pixels: both arms share the same thickness and centre
local function plus(cx, cy, half, thick, col, a)
    cx, cy = snap(cx), snap(cy)
    half, thick = snap(half), max(1, snap(thick))
    local t0 = floor(thick / 2)
    rect(cx - half, cy - t0, half * 2, thick, col, a)
    rect(cx - t0, cy - half, thick, half - t0, col, a)
    rect(cx - t0, cy - t0 + thick, thick, half - (thick - t0), col, a)
end

local function minus(cx, cy, half, thick, col, a)
    rect(cx - half, cy - thick * 0.5, half * 2, thick, col, a)
end

-- popup chrome: shadow, rounded body, faint border
local function popupBackground(x, y, w, h)
    local r = M.popup_rounding
    glow(x, y, w, h, r, 0x000000, 0.32, 16, 0, 4)
    rect(x, y, w, h, P.popup_border, 0.55, r)
    rect(x + 1, y + 1, w - 2, h - 2, P.popup, 1, max(r - 1, 0))
end

---------------------------------------------------------------- items

local Item = {}
Item.__index = Item

local Container = {}
Container.__index = Container

local function newItem(kind, parent, o)
    local e = setmetatable({
        kind = kind, parent = parent, opts = o,
        name = o.Name ~= nil and tostring(o.Name) or "",
        visible = o.Visible ~= false,
        tooltip = o.Tooltip,
        callback = o.Callback,
        acc = {},
    }, Item)
    return e
end

function Item:SetVisible(v) self.visible = v and true or false end
function Item:SetTooltip(s) self.tooltip = s end
function Item:SetText(s) self.name = tostring(s) end
function Item:OnChanged(fn) self.listeners = self.listeners or {} self.listeners[#self.listeners + 1] = fn return self end
function Item:Get() return self.value end

-- per-choice values for pages with Choices (weapon groups): each choice keeps its own copy of every item
local Choice = {}

function Choice.copy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = Choice.copy(x) end
    return t
end

local function register(e, flag)
    e.initial = Choice.copy(e.value)
    if flag == false then return end
    if not flag then
        local parts = {}
        local p = e.parent
        while p do
            if p.name and p.name ~= "" then table.insert(parts, 1, p.name) end
            p = p.parent
        end
        parts[#parts + 1] = e.name ~= "" and e.name or e.kind
        flag = concat(parts, ".")
    end
    local base, n = flag, 1
    while Library.Items[flag] do
        n = n + 1
        flag = base .. "#" .. n
    end
    e.flag = flag
    Library.Items[flag] = e
end

local function setFlag(e)
    if e.flag then Library.Flags[e.flag] = e.value end
end

-- ColorValue (config.h): colour + alpha + rainbow + pulse
local function resolveColor(cv)
    local c, a = cv.c, cv.a
    if cv.rainbow > 0 then
        local h, s, v = toHsv(c)
        h = (h + TIME * cv.rainbow / 1000) % 1
        if s < 0.05 then s = 0.75 end
        if v < 0.05 then v = 1 end
        c = hsv(h, s, v)
    end
    if cv.pulse > 0 then
        local wave = 0.5 + 0.5 * sin(TIME * 3)
        a = a * (1 - (cv.pulse / 100) * 0.85 * wave)
    end
    return c, a
end

-- Item:Set for every kind --------------------------------------------------

function Item:Set(v, silent)
    local k = self.kind
    if k == "checkbox" then
        v = v and true or false
    elseif k == "slider" then
        v = tonumber(v) or self.min
        v = clamp(v, self.min, self.max)
        if self.step then v = self.min + floor((v - self.min) / self.step + 0.5) * self.step v = clamp(v, self.min, self.max) end
    elseif k == "combo" then
        if self.multi then
            local set = {}
            if type(v) == "table" then
                for kk, vv in pairs(v) do
                    if type(kk) == "number" and type(vv) == "string" then set[vv] = true
                    elseif type(kk) == "string" and vv then set[kk] = true end
                end
            end
            v = set
        else
            if type(v) == "number" then v = self.options[v] end
            if v == nil or not table.find(self.options, v) then v = self.options[1] end
        end
    elseif k == "color" then
        local cv = self.value
        if type(v) == "table" and v.c then
            cv.c, cv.a, cv.rainbow, cv.pulse = v.c, v.a or cv.a, v.rainbow or cv.rainbow, v.pulse or cv.pulse
        else
            cv.c = toColorInt(v)
        end
        if not silent then fire(self, self:Get()) end
        return
    elseif k == "textbox" then
        v = tostring(v or "")
    elseif k == "keybind" then
        v = toVk(v)
        if v == 0 and not self.allowNone then return end
    elseif k == "list" then
        if type(v) == "number" then v = self.options[v] end
    end
    local changed = self.value ~= v or type(v) == "table"
    self.value = v
    setFlag(self)
    if changed and not silent then fire(self, self:Get()) end
end

function Item:Get()
    local k = self.kind
    if k == "combo" and self.multi then
        local out = {}
        for _, o in ipairs(self.options) do if self.value[o] then out[#out + 1] = o end end
        return out
    elseif k == "color" then
        local c, a = resolveColor(self.value)
        return c3(c), a
    end
    return self.value
end

function Item:SetOptions(list)
    self.options = list or {}
    if self.kind == "combo" and not self.multi and not table.find(self.options, self.value) then self.value = self.options[1] end
    if self.kind == "combo" and self.multi then
        for k in pairs(self.value) do if not table.find(self.options, k) then self.value[k] = nil end end
    end
end

function Item:SetRange(a, b) self.min, self.max = a, b self:Set(self.value, true) end

-- accessories ------------------------------------------------------------------

local function attach(owner, e)
    e.owner = owner
    e.parent = owner.parent
    owner.acc[#owner.acc + 1] = e
    return e
end

function Item:ColorPicker(o)
    o = o or {}
    local e = newItem("color", self.parent, o)
    e.name = o.Name or self.name
    local c = toColorInt(o.Default or 0xFFFFFF)
    e.value = { c = c, a = o.Transparency and (1 - o.Transparency) or o.Alpha or 1, rainbow = o.Rainbow or 0, pulse = o.Pulse or 0 }
    e.alpha = o.AlphaEnabled ~= false
    attach(self, e)
    register(e, o.Flag or (self.flag and self.flag .. ".color" or nil))
    Library.Flags[e.flag] = e.value
    return e
end
Item.Color = Item.ColorPicker

-- popup with more items behind a plus / gear button
function Item:Settings(o)
    o = type(o) == "string" and { Icon = o } or (o or {})
    local e = newItem("settings", self.parent, o)
    e.icon = o.Icon == "gear" and "gear" or "plus"
    e.width = o.Width or M.popup_w
    e.items = {}
    e.name = self.name
    attach(self, e)
    return setmetatable(e, { __index = function(t, k) return Container[k] or Item[k] end })
end

---------------------------------------------------------------- container API

local function add(self, e)
    local list = self.items
    list[#list + 1] = e
    return e
end

function Container:Checkbox(o)
    o = type(o) == "string" and { Name = o } or (o or {})
    local e = newItem("checkbox", self, o)
    e.value = o.Default and true or false
    e.bindable = o.Bindable ~= false
    register(e, o.Flag)
    setFlag(e)
    return add(self, e)
end
Container.Toggle = Container.Checkbox

function Container:Slider(o)
    o = o or {}
    local e = newItem("slider", self, o)
    e.min, e.max = o.Min or 0, o.Max or 100
    e.step = o.Step or (o.Decimals == nil and o.Float ~= true and 1 or nil)
    e.format = o.Format or (o.Decimals and ("%." .. o.Decimals .. "f") or "%.0f")
    e.suffix = o.Suffix or ""
    e.bindable = o.Bindable ~= false
    e.value = clamp(o.Default or e.min, e.min, e.max)
    register(e, o.Flag)
    setFlag(e)
    return add(self, e)
end

function Container:Combo(o)
    o = o or {}
    local e = newItem("combo", self, o)
    e.options = o.Options or o.Values or {}
    e.multi = o.Multi and true or false
    if e.multi then
        e.value = {}
        for _, v in ipairs(o.Default or {}) do e.value[v] = true end
    else
        e.value = o.Default or e.options[1]
        if type(e.value) == "number" then e.value = e.options[e.value] end
    end
    register(e, o.Flag)
    setFlag(e)
    return add(self, e)
end
Container.Dropdown = Container.Combo

function Container:MultiCombo(o)
    o = o or {}
    o.Multi = true
    return self:Combo(o)
end

function Container:Label(o)
    o = type(o) == "string" and { Name = o } or (o or {})
    local e = newItem("caption", self, o)
    return add(self, e)
end
Container.Caption = Container.Label

-- label + colour dot (ui::ColorRow)
function Container:ColorRow(o)
    o = o or {}
    local e = newItem("colorrow", self, o)
    register(e, false)
    e.flag = nil
    add(self, e)
    local cp = e:ColorPicker({ Default = o.Default, Alpha = o.Alpha, AlphaEnabled = o.AlphaEnabled, Rainbow = o.Rainbow, Pulse = o.Pulse,
        Flag = o.Flag, Callback = o.Callback, Name = e.name })
    return cp
end

function Container:Button(o)
    o = type(o) == "string" and { Name = o } or (o or {})
    local e = newItem("button", self, o)
    e.accent = o.Accent and true or false
    return add(self, e)
end

function Container:Textbox(o)
    o = o or {}
    local e = newItem("textbox", self, o)
    e.placeholder = o.Placeholder or o.Hint or ""
    e.value = tostring(o.Default or "")
    e.maxLen = o.MaxLength or 64
    register(e, o.Flag)
    setFlag(e)
    return add(self, e)
end
Container.Input = Container.Textbox

-- list of selectable rows (ui::ListRow); options are strings or { Name, Detail }
function Container:List(o)
    o = o or {}
    local e = newItem("list", self, o)
    e.options = o.Options or o.Items or {}
    e.value = o.Default
    register(e, o.Flag or false)
    return add(self, e)
end

-- label + key chip; click the chip, press a key. Escape cancels, Backspace clears (unless AllowNone = false)
function Container:Keybind(o)
    o = type(o) == "string" and { Name = o } or (o or {})
    local e = newItem("keybind", self, o)
    e.value = toVk(o.Default or 0)
    e.allowNone = o.AllowNone ~= false
    register(e, o.Flag)
    setFlag(e)
    return add(self, e)
end
Container.KeyPicker = Container.Keybind

function Container:Separator()
    local e = newItem("separator", self, {})
    return add(self, e)
end

-- free drawing area: Draw(painter, x, y, w, h) each frame
function Container:Custom(o)
    o = o or {}
    local e = newItem("custom", self, o)
    e.height = o.Height or 100
    e.draw = o.Draw
    return add(self, e)
end

---------------------------------------------------------------- item heights

local function itemHeight(e)
    local k = e.kind
    if k == "checkbox" or k == "caption" or k == "colorrow" then return M.row_h end
    if k == "slider" then return M.slider_h end
    if k == "combo" then return e.name ~= "" and (1 + M.caption_to_frame + M.frame_h - 1) or (M.frame_h - 1) end
    if k == "button" or k == "textbox" then return M.button_h end
    if k == "list" then
        local n = #e.options
        return n > 0 and (n * M.list_row_h + (n - 1) * M.item_spacing) or 0
    end
    if k == "separator" then return 1 end
    if k == "custom" then return e.height end
    return M.row_h
end

local function contentHeight(items)
    local h, n = 0, 0
    for _, e in ipairs(items) do
        if e.visible then
            if n > 0 then h = h + M.item_spacing end
            h = h + itemHeight(e)
            n = n + 1
        end
    end
    return h
end

---------------------------------------------------------------- widgets

local drawItem -- forward
local Painter

-- binds -------------------------------------------------------------------------

local Binds = {}   -- list of { item, key, mode, show, value, saved, active, latched }
Library.Binds = Binds

local function bindFor(e)
    for _, b in ipairs(Binds) do if b.item == e then return b end end
    return nil
end

local function applyBind(b, active)
    if active == b.active then return end
    local e = b.item
    if e.kind == "checkbox" then
        if active then
            b.saved = e.value
            e:Set(true)
        else
            e:Set(b.saved)
        end
    else
        if active then
            b.saved = e.value
            e:Set(clamp(b.value, min(e.min, e.max), max(e.min, e.max)))
        else
            e:Set(b.saved)
        end
    end
    b.active = active
end

local function processBinds()
    for _, b in ipairs(Binds) do
        local active = b.active
        if b.mode == "Hold" then
            active = b.key ~= 0 and keyDown(b.key)
        elseif b.mode == "Toggle" then
            if b.key ~= 0 and not Library.Capturing and keyPress(b.key) then b.latched = not b.latched end
            active = b.latched
        else
            active = true
        end
        applyBind(b, active)
    end
end

local function openBind(e)
    local b = bindFor(e)
    local draft = {
        key = b and b.key or 0,
        mode = b and b.mode or "Hold",
        show = b == nil or b.show,
        value = b and b.value or (e.kind == "slider" and e.value or 1),
    }
    local p = openPopup(e, "bind", { draft = draft, x = I.mx + 6, y = I.my + 6 })
    -- the editor's own items
    local box = { items = {}, name = "", parent = nil }
    setmetatable(box, Container)
    if e.kind == "slider" then
        local s = box:Slider({ Name = "New value", Min = e.min, Max = e.max, Default = draft.value, Format = e.format, Suffix = e.suffix,
            Bindable = false, Flag = false, Callback = function(v) draft.value = v end })
        s.step = e.step
    end
    local key = newItem("keybutton", box, {})
    key.draft = draft
    box.items[#box.items + 1] = key
    box:Combo({ Options = { "Hold", "Toggle", "Always on" }, Default = draft.mode == "Always" and "Always on" or draft.mode, Flag = false,
        Callback = function(v) draft.mode = v == "Always on" and "Always" or v end })
    box:Checkbox({ Name = "Display in binds list", Default = draft.show, Bindable = false, Flag = false, Callback = function(v) draft.show = v end })
    local row = newItem("buttonrow", box, {})
    row.left = b and "Update" or "Create"
    row.right = b and "Remove" or "Cancel"
    row.onLeft = function()
        if b then
            applyBind(b, false)
            for i, x in ipairs(Binds) do if x == b then table.remove(Binds, i) break end end
        end
        Binds[#Binds + 1] = { item = e, key = draft.key, mode = draft.mode, show = draft.show, value = draft.value, active = false, latched = false }
        UI.focus = nil
        closePopup(p)
    end
    row.onRight = function()
        if b then
            applyBind(b, false)
            for i, x in ipairs(Binds) do if x == b then table.remove(Binds, i) break end end
        end
        UI.focus = nil
        closePopup(p)
    end
    box.items[#box.items + 1] = row
    p.box = box
    p.onClose = function() if UI.focus and UI.focus.kind == "bindkey" then UI.focus = nil end end
end

local function bindContext(e, hovered)
    if not e.bindable then return end
    if hovered and I.m2p and not UI.claimed then
        UI.claimed = true
        openBind(e)
    end
end

-- accessories ----------------------------------------------------------------------

local function settingsPopupSize(e)
    local h = M.popup_pad_y * 2 + contentHeight(e.items)
    return e.width, h
end

local function drawAccessory(a, cx, cy)
    if a.kind == "color" then
        local d = M.dot
        local hit = d * 0.5 + 3
        local hov, _, pressed = behavior(a, cx - hit, cy - hit, hit * 2, hit * 2)
        local open = findPopup(a, "picker") ~= nil
        if pressed and not open and not UI.closedNow[a] then
            openPopup(a, "picker", { ax = cx, ay = cy, backup = { c = a.value.c, a = a.value.a } })
            open = true
        end
        local hot = anim(a, "hot", (hov or open) and 1 or 0, 18, 0)
        local prev = searchScope(nil, true)
        local c, al = resolveColor(a.value)
        local r = floor((d * 0.5 + hot) * 4 + 0.5) / 4
        glow(cx - r, cy - r, r * 2, r * 2, r, qcol(c), 0.28 * sat(al + 0.15), M.glow)
        circle(cx, cy, r, c, al)
        if al < 0.97 then circle(cx, cy, r - 0.5, c, min(1, al + 0.22), false, 1) end
        endScope(prev)
        a._cx, a._cy = cx, cy
        return d
    elseif a.kind == "settings" then
        local d = a.icon == "gear" and 16 or M.dot
        local hit = d * 0.5 + 3
        local hov, _, pressed = behavior(a, cx - hit, cy - hit, hit * 2, hit * 2)
        local open = findPopup(a, "settings") ~= nil
        if pressed and not open and not UI.closedNow[a] then
            openPopup(a, "settings", { cx = cx, cy = cy, d = d })
            open = true
        end
        local hot = anim(a, "hot", hov and 1 or 0, 18, 0)
        local act = anim(a, "act", open and 1 or 0, 16, 0)
        local prev = searchScope(nil, true)
        if a.icon == "plus" then
            local r = d * 0.5
            local fill = mix(P.accent, P.accent_end, q(max(hot * 0.55, act * 0.75)))
            glow(cx - r, cy - r, d, d, r, fill, M.glow_alpha + 0.08 * hot, M.glow)
            circle(cx, cy, r, fill, 1)
            plus(cx, cy, 5, 2, P.text, 1)
        else
            icon("gear_small", cx, cy, mix(P.text_soft, P.text, q(max(hot, act))), 1)
        end
        endScope(prev)
        a._cx, a._cy = cx, cy
        return d
    end
    return 0
end

local function drawAccessories(e, right, cy)
    for i = #e.acc, 1, -1 do
        local a = e.acc[i]
        if a.visible then
            local wdt = a.kind == "settings" and a.icon == "gear" and 16 or M.dot
            local cx = snap(right - wdt * 0.5)
            drawAccessory(a, cx, snap(cy))
            right = right - wdt - M.accessory_gap
        end
    end
end

-- widgets ------------------------------------------------------------------------

local W = {}

function W.checkbox(e, x, y, w)
    local box, rowH, gap = M.checkbox, M.row_h, M.label_gap
    local tw = e.name ~= "" and textWidth(e.name, "regular") or 0
    local bw = box + (tw > 0 and gap + tw or 0)
    local hov, held, pressed = behavior(e, x, y, bw, rowH)
    if pressed then e:Set(not e.value) end
    bindContext(e, hov)
    setTip(e, e.tooltip, x, y, bw, rowH)
    local on = anim(e, "on", e.value and 1 or 0, 15, e.value and 1 or 0)
    local hot = anim(e, "hot", (hov or held) and 1 or 0, 18, 0)
    local prev = searchScope(e.name)
    local by = y + snap((rowH - box) * 0.5)
    local r = M.checkbox_rounding
    if on > 0.01 then glow(x, by, box, box, r, P.accent, M.glow_alpha * on, M.glow) end
    rect(x, by, box, box, mix(P.frame, P.frame_hover, q(hot)), 1, r)
    if on > 0.01 then gradRect(x, by, box, box, r, P.accent_top, P.accent_bottom, "v", on) end
    drawCheck(x, by, box, P.text, sat(on * 1.4), 2, on)
    if tw > 0 then
        local tc = mix(mix(P.text_dim, P.text_hover, q(hot)), P.text, q(on))
        textCap(x + box + gap, by + box * 0.5, e.name, "regular", tc, 1)
    end
    endScope(prev)
    return by + box * 0.5
end

local function sliderText(e, v)
    if e.fmtFn then return e.fmtFn(v) end
    if type(e.format) == "function" then return tostring(e.format(v)) end
    local ok, s = pcall(sfmt, e.format, v)
    return (ok and s or tostring(v)) .. e.suffix
end

function W.slider(e, x, y, w)
    local h = M.slider_h
    local hov, held = behavior(e, x, y, w, h, true)
    local ty = y + M.slider_track_y
    local th = M.slider_track_h
    if held and e.max ~= e.min then
        local t = sat((I.mx - x) / max(w, 1))
        local nv = lerp(e.min, e.max, t)
        if e.step then nv = e.min + floor((nv - e.min) / e.step + 0.5) * e.step end
        nv = clamp(nv, min(e.min, e.max), max(e.min, e.max))
        if nv ~= e.value then e:Set(nv) end
    end
    bindContext(e, hov)
    setTip(e, e.tooltip, x, y, w, h)
    local frac = e.max ~= e.min and sat((e.value - e.min) / (e.max - e.min)) or 0
    local shown = anim(e, "fill", frac, held and 40 or 16, frac)
    local hot = anim(e, "hot", (hov or held) and 1 or 0, 18, 0)
    local act = anim(e, "act", frac > 0.0001 and 1 or 0, 14, frac > 0.0001 and 1 or 0)
    local prev = searchScope(e.name)
    local tc = mix(mix(P.text_dim, P.text_hover, q(hot)), P.text, q(max(act, hot * 0.6)))
    local val = sliderText(e, e.value)
    local vw = textWidth(val, "regular")
    textTop(x, y, e.name, "regular", tc, 1, w - vw - 8)
    textTop(x + w - vw, y, val, "regular", tc, 1)
    local tr = th * 0.5
    rect(x, ty, w, th, P.frame, 1, tr)
    local fw = floor(w * shown)
    if fw >= 1 then
        glow(x, ty, fw, th, tr, P.accent, 0.22 + 0.1 * hot, 6)
        if Draw.v3 then
            V3.grad(x, ty, fw, th, P.accent, 1, mix(P.accent, P.accent_end, fw / w), 1, "h", 1)
            endScope(prev)
            return y + h * 0.5
        end
        local key = sfmt("sf\0%d\0%d\0%d\0%d\0%g", w, fw, P.accent, P.accent_end, tr)
        image(key, function()
            return pngFrom(fw, th, function(px, py)
                local cov = sat(0.5 - sdRound(px + 0.5, py + 0.5, w, th, tr))
                if cov <= 0 then return 0, 0 end
                return mix(P.accent, P.accent_end, (px + 0.5) / w), cov
            end), 0, 0, fw, th
        end, x, ty, 1)
    end
    endScope(prev)
    return y + h * 0.5
end

-- dropdown list under a frame (ui::Dropdown)
local function drawDropdown(p)
    local e = p.owner
    local fx, fy, fw, fh, textX = p.fx, p.fy, p.fw, p.fh, p.textX
    local items = e.options
    local itemH = M.dropdown_item_h
    local fullH = fh + itemH * #items + M.dropdown_pad_bottom
    local vp = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize
    local bottom = vp and vp.Y or 1080
    local py = fy
    if py + fullH > bottom then py = max(0, bottom - fullH) end
    local t = reveal(p)
    local e3 = 1 - (1 - t) ^ 3
    local visH = snap(lerp(fh, fullH, e3))
    local r = M.frame_rounding
    p.rect = { fx, py, fw, fullH }
    glow(fx, py, fw, visH, r, 0x000000, 0.30 * e3, 14, 0, 4)
    rect(fx, py, fw, visH, P.dropdown, 1, r)
    local preview = e:previewText()
    -- header repeats the value and closes the list
    local _, _, pressed = behavior(p, fx, py, fw, fh)
    if pressed then closePopup(p) return end
    textCap(fx + textX, py + fh * 0.5, preview, "regular", P.text, 1, fw - 24 - textX)
    local icx = snap(fx + fw - (textX > 9 and 14 or 11))
    local icy = snap(py + fh * 0.5)
    if e.multi then minus(icx, icy, 4.5, 2, P.text, 1)
    else chevron(icx, icy + 0.5, 8, 4, true, P.text, 1, 1.5) end
    local saveClip = Draw.clip
    Draw.clip = { fx, py, fx + fw, py + visH }
    for i, opt in ipairs(items) do
        local ry = py + fh + itemH * (i - 1)
        local row = p.rows[i]
        if not row then row = {} p.rows[i] = row end
        local rh, _, rp = behavior(row, fx, ry, fw, itemH)
        if rp then
            if e.multi then
                e.value[opt] = not e.value[opt] or nil
                e:Set(e.value)
            else
                e:Set(opt)
                closePopup(p)
            end
        end
        local selected = e.multi and e.value[opt] or (not e.multi and e.value == opt)
        local slide = anim(row, "slide", rh and 1 or 0, 20, 0)
        local sel = anim(row, "sel", selected and 1 or 0, 16, selected and 1 or 0)
        local idle = mix(P.text_dim, P.text, q(slide))
        local picked = mix(P.accent, P.accent_end, q(slide * 0.45))
        textCap(fx + textX + 6 * slide, ry + itemH * 0.5, opt, "regular", mix(idle, picked, q(sel)), 1)
    end
    Draw.clip = saveClip
end

function Item:previewText()
    if self.multi then
        local parts = {}
        for _, o in ipairs(self.options) do if self.value[o] then parts[#parts + 1] = o end end
        return #parts > 0 and concat(parts, ", ") or "None"
    end
    return tostring(self.value or "")
end

function W.combo(e, x, y, w)
    local hasLabel = e.name ~= ""
    local top = hasLabel and (1 + M.caption_to_frame) or 0
    local fx, fy, fw, fh = x, y + top, w, M.frame_h
    local p = findPopup(e, "dropdown")
    local hov, _, pressed = behavior(e, fx, fy, fw, fh)
    if pressed and not p and not UI.closedNow[e] then
        p = openPopup(e, "dropdown", { rows = {} })
    end
    if p then p.fx, p.fy, p.fw, p.fh, p.textX = fx, fy, fw, fh, M.frame_text_x end
    setTip(e, e.tooltip, x, y, w, top + fh)
    local open = p ~= nil
    local openT = anim(e, "open", open and 1 or 0, 20, 0)
    local hot = anim(e, "hot", hov and 1 or 0, 18, 0)
    local preview = e:previewText()
    local prev = searchScope(hasLabel and e.name or preview)
    if hasLabel then textTop(x, y, e.name, "regular", mix(P.text_dim, P.text, q(max(openT, hot * 0.45))), 1) end
    rect(fx, fy, fw, fh, mix(P.frame, P.frame_hover, q(hot)), 1, M.frame_rounding)
    local tc = mix(P.text_soft, P.text, q(hot * 0.5))
    textCap(fx + M.frame_text_x, fy + fh * 0.5, preview, "regular", tc, 1, fw - 21 - M.frame_text_x)
    local icx, icy = snap(fx + fw - 11), snap(fy + fh * 0.5)
    if e.multi then plus(icx, icy, 5, 2, tc, 1) else chevron(icx, icy + 0.5, 8, 4, false, tc, 1, 1.5) end
    endScope(prev)
    return fy + fh * 0.5
end

function W.caption(e, x, y, w)
    local prev = searchScope(e.name)
    textCap(x, y + M.row_h * 0.5, e.name, "regular", e.color or P.text_dim, 1, w)
    endScope(prev)
    setTip(e, e.tooltip, x, y, w, M.row_h)
    return y + M.row_h * 0.5
end

function W.colorrow(e, x, y, w)
    local tw = textWidth(e.name, "regular")
    local hov = behavior(e, x, y, tw, M.row_h)
    local hot = anim(e, "hot", hov and 1 or 0, 18, 0)
    local prev = searchScope(e.name)
    textCap(x, y + M.row_h * 0.5, e.name, "regular", mix(P.text_soft, P.text, q(hot)), 1)
    endScope(prev)
    setTip(e, e.tooltip, x, y, tw, M.row_h)
    return y + M.row_h * 0.5
end

local function button(e, x, y, w, label, accent)
    local h = M.button_h
    local hov, held, pressed = behavior(e, x, y, w, h)
    local hot = anim(e, "hot", hov and 1 or 0, 18, 0)
    local down = anim(e, "down", held and 1 or 0, 26, 0)
    local r = M.frame_rounding
    if accent then
        glow(x, y, w, h, r, P.accent, 0.18 + 0.14 * hot, 8)
        gradRect(x, y, w, h, r, mix(P.accent_top, P.accent_end, q(hot * 0.25)), P.accent_bottom, "v", 1)
    else
        rect(x, y, w, h, mix(mix(P.frame, P.frame_hover, q(hot)), P.frame_active, q(down)), 1, r)
    end
    local tw = textWidth(label, "regular")
    local tc = accent and P.text or mix(P.text_soft, P.text, q(hot))
    textCap(x + w * 0.5 - tw * 0.5, y + h * 0.5 + floor(down + 0.5), label, "regular", tc, 1)
    return pressed
end

function W.button(e, x, y, w)
    local prev = searchScope(e.name)
    if button(e, x, y, w, e.name, e.accent) then fire(e) end
    endScope(prev)
    setTip(e, e.tooltip, x, y, w, M.button_h)
    return y + M.button_h * 0.5
end

function W.buttonrow(e, x, y, w)
    local half = snap((w - 8) * 0.5)
    e.l = e.l or {}
    e.r = e.r or {}
    if button(e.l, x, y, half, e.left) then e.onLeft() end
    if button(e.r, x + half + 8, y, w - half - 8, e.right) then e.onRight() end
    return y + M.button_h * 0.5
end

-- text field (ImGui InputTextWithHint styled by ui::InputText)
-- `owns` says whether the current focus belongs to this field (the footer search keys it to the window)
local function textField(e, x, y, w, h, value, hint, bg, owns)
    local focused = UI.focus ~= nil and (UI.focus.item == e or (owns ~= nil and owns(UI.focus)))
    local hov, _, pressed = behavior(e, x, y, w, h)
    if pressed then
        if owns then focused = true else UI.focus = { kind = "text", item = e } focused = true end
    end
    local col = bg or (focused and P.frame_active or (hov and P.frame_hover or P.frame))
    rect(x, y, w, h, col, 1, M.frame_rounding)
    local tx = x + M.frame_text_x
    local limit = w - M.frame_text_x * 2
    local cy = y + h * 0.5
    if value == "" then
        if hint ~= "" then textCap(tx, cy, hint, "regular", P.text_dim, 1, limit) end
    else
        -- keep the end of a long value in view
        local s = value
        while textWidth(s, "regular") > limit and #s > 0 do s = ssub(s, 2) end
        textCap(tx, cy, s, "regular", P.text, 1, limit)
        value = s
    end
    if focused and (now() * 2) % 2 < 1.2 then
        local cx = tx + (value ~= "" and textWidth(value, "regular") or 0) + 1
        local f = Font.regular
        rect(snap(cx), floor(cy - (f.capBase - f.capTop) * 0.5) - 1, 1, f.capBase - f.capTop + 2, P.text, 1)
    end
    return focused
end

function W.textbox(e, x, y, w)
    local prev = searchScope(e.placeholder ~= "" and e.placeholder or e.name)
    textField(e, x, y, w, M.button_h, e.value, e.placeholder, nil)
    endScope(prev)
    return y + M.button_h * 0.5
end

function W.list(e, x, y, w)
    e.rows = e.rows or {}
    local rh = M.list_row_h
    for i, opt in ipairs(e.options) do
        local name = type(opt) == "table" and (opt.Name or opt[1]) or tostring(opt)
        local detail = type(opt) == "table" and (opt.Detail or opt[2]) or nil
        local row = e.rows[i]
        if not row then row = {} e.rows[i] = row end
        local ry = y + (i - 1) * (rh + M.item_spacing)
        local hov, _, pressed = behavior(row, x, ry, w, rh)
        local selected = e.value == name
        if pressed then
            e.value = name
            fire(e, name, i)
            selected = true
        end
        local hot = anim(row, "hot", hov and 1 or 0, 18, 0)
        local sel = anim(row, "sel", selected and 1 or 0, 16, selected and 1 or 0)
        local prev = searchScope(name)
        local r = M.frame_rounding
        local mm = max(hot, sel)
        rect(x, ry, w, rh, mix(P.frame, P.frame_hover, q(max(hot, sel * 0.6))), 0.55 + 0.45 * mm, r)
        if sel > 0.01 then
            glow(x, ry + 7, 3, rh - 14, 1.5, P.accent, 0.35 * sel, 6)
            gradRect(x, ry + 7, 3, rh - 14, 1.5, P.accent, P.accent_end, "v", sel)
        end
        textCap(x + 12 + 4 * sel, ry + rh * 0.5, name, "regular", mix(mix(P.text_soft, P.text, q(hot)), P.text, q(sel)), 1)
        if detail and detail ~= "" then
            local dw = textWidth(detail, "regular")
            textCap(x + w - 12 - dw, ry + rh * 0.5, detail, "regular", P.text_dim, 1)
        end
        endScope(prev)
    end
    return y + M.list_row_h * 0.5
end

function W.separator(e, x, y, w)
    rect(x, y, w, 1, P.card, 1)
    return y
end

function W.custom(e, x, y, w)
    if e.draw then
        local ok, err = pcall(e.draw, Painter, x, y, w, e.height)
        if not ok and not e.warned then
            e.warned = true
            warn("[astral] custom draw error: " .. tostring(err))
        end
    end
    return y + e.height * 0.5
end

-- key capture button inside the bind editor (KeyButton)
function W.keybutton(e, x, y, w)
    local h = M.button_h
    local draft = e.draft
    local listening = UI.focus and UI.focus.kind == "bindkey" and UI.focus.item == e
    local hov, _, pressed = behavior(e, x, y, w, h)
    if pressed and not listening then
        UI.focus = { kind = "bindkey", item = e, frame = Draw.frame }
        listening = true
    end
    local listen = anim(e, "listen", listening and 1 or 0, 16, 0)
    local hot = anim(e, "hot", hov and 1 or 0, 18, 0)
    local r = M.frame_rounding
    rect(x, y, w, h, mix(P.frame, P.frame_hover, q(hot)), 1, r)
    if listen > 0.01 then
        glow(x, y, w, h, r, P.accent, 0.3 * listen, 8)
        gradRect(x, y, w, h, r, P.accent_top, P.accent_bottom, "v", listen)
    end
    local s = listening and "Press a key..." or keyName(draft.key)
    local tw = textWidth(s, "bold")
    textCap(x + w * 0.5 - tw * 0.5, y + h * 0.5, s, "bold", mix(P.text_soft, P.text, q(max(hot, listen))), 1)
    return y + h * 0.5
end

-- label on the left, key chip on the right
function W.keybind(e, x, y, w)
    local rowH = M.row_h
    local cy = y + rowH * 0.5
    local listening = UI.focus and UI.focus.kind == "bindkey" and UI.focus.item == e
    local s = listening and "..." or keyName(e.value)
    local cw = max(52, snap(textWidth(s, "regular") + 18))
    local cx = x + w - cw
    local hov, held, pressed = behavior(e, cx, y, cw, rowH)
    if pressed and not listening then
        UI.focus = { kind = "bindkey", item = e, frame = Draw.frame }
        listening = true
        s = "..."
    end
    setTip(e, e.tooltip, x, y, w, rowH)
    local listen = anim(e, "listen", listening and 1 or 0, 16, 0)
    local hot = anim(e, "hot", (hov or held) and 1 or 0, 18, 0)
    local prev = searchScope(e.name)
    if e.name ~= "" then
        textCap(x, cy, e.name, "regular", mix(P.text_soft, P.text, q(max(hot, listen) * 0.5)), 1, cx - x - 8)
    end
    local r = M.frame_rounding
    rect(cx, y, cw, rowH, mix(P.frame, P.frame_hover, q(hot)), 1, r)
    if listen > 0.01 then
        glow(cx, y, cw, rowH, r, P.accent, 0.3 * listen, 8)
        gradRect(cx, y, cw, rowH, r, P.accent_top, P.accent_bottom, "v", listen)
    end
    local tw = textWidth(s, "regular")
    textCap(snap(cx + (cw - tw) * 0.5), cy, s, "regular", mix(P.text_soft, P.text, q(max(hot, listen))), 1)
    endScope(prev)
    return cy
end

-- one item at (x, y) with content width w; returns the accessory line's centre y
drawItem = function(e, x, y, w)
    local fn = W[e.kind]
    if not fn then return y end
    e._frame = Draw.frame
    local prevRow = UI.row
    UI.row = e
    local cy = fn(e, x, y, w) or (y + itemHeight(e) * 0.5)
    UI.row = prevRow
    if #e.acc > 0 then
        UI.dim = UI.dim -- accessories inherit the row's search verdict
        drawAccessories(e, x + w - M.accessory_inset + (UI.accRight or 0), cy)
    end
    return cy
end

local function drawItems(items, x, y, w)
    local cy = y
    local n = 0
    for _, e in ipairs(items) do
        if e.visible then
            if n > 0 then cy = cy + M.item_spacing end
            drawItem(e, x, cy, w)
            for _, a in ipairs(e.acc) do a._frame = Draw.frame end
            cy = cy + itemHeight(e)
            n = n + 1
        end
    end
    return cy
end

---------------------------------------------------------------- popups

local function vpSize()
    local cam = workspace.CurrentCamera
    local v = cam and cam.ViewportSize
    return v and v.X or 1920, v and v.Y or 1080
end

local function drawSettingsPopup(p)
    local e = p.owner
    local w, h = settingsPopupSize(e)
    local vw, vh = vpSize()
    local t = reveal(p)
    local x = p.cx - w * 0.5
    local y = p.cy + p.d * 0.5 + M.popup_offset - (1 - ease(t)) * 6
    x = clamp(x, 4, vw - w - 4)
    if y + h > vh then y = p.cy - p.d * 0.5 - M.popup_offset - h end
    x, y = snap(x), snap(y)
    p.rect = { x, y, w, h }
    local pa = Draw.alpha
    Draw.alpha = pa * t
    popupBackground(x, y, w, h)
    drawItems(e.items, x + M.popup_pad_x, y + M.popup_pad_y, w - M.popup_pad_x * 2)
    Draw.alpha = pa
end

local function drawBindPopup(p)
    local box = p.box
    local w = M.bind_w
    local vw = vpSize()
    local x = clamp(p.x, 0, vw - w)
    local inner = w - M.popup_pad_x * 2
    local h = M.popup_pad_y * 2 + M.row_h + M.item_spacing + contentHeight(box.items)
    local t = reveal(p)
    local y = p.y
    x, y = snap(x), snap(y)
    p.rect = { x, y, w, h }
    local pa = Draw.alpha
    Draw.alpha = pa * t
    popupBackground(x, y, w, h)
    local tw = textWidth("Bind", "header")
    textCap(x + (w - tw) * 0.5, y + M.popup_pad_y + M.row_h * 0.5, "Bind", "header", P.text, 1)
    drawItems(box.items, x + M.popup_pad_x, y + M.popup_pad_y + M.row_h + M.item_spacing, inner)
    Draw.alpha = pa
end

local function pickerItems(p, cp)
    if p.side then return p.side end
    local box = setmetatable({ items = {}, name = "" }, Container)
    box:Slider({ Name = "Rainbow", Min = 0, Max = 100, Default = cp.value.rainbow, Bindable = false, Flag = false,
        Callback = function(v) cp.value.rainbow = v fire(cp, cp:Get()) end })
    box:Slider({ Name = "Pulse", Min = 0, Max = 100, Default = cp.value.pulse, Bindable = false, Flag = false,
        Callback = function(v) cp.value.pulse = v fire(cp, cp:Get()) end })
    box:Button({ Name = "Copy", Callback = function()
        local r, g, b = chan(cp.value.c)
        local s = sfmt("#%02X%02X%02X%02X", r, g, b, floor(cp.value.a * 255 + 0.5))
        Library.Clipboard = s
        if setclipboard then pcall(setclipboard, s) end
    end })
    box:Button({ Name = "Paste", Callback = function()
        local s = Library.Clipboard
        if type(s) ~= "string" then return end
        local hx = s:gsub("[%s#]", "")
        if #hx < 6 then return end
        local c = tonumber(ssub(hx, 1, 6), 16)
        if not c then return end
        cp.value.c = c
        if cp.alpha and #hx >= 8 then cp.value.a = (tonumber(ssub(hx, 7, 8), 16) or 255) / 255 end
        p.hue = nil
        fire(cp, cp:Get())
    end })
    box:Button({ Name = "Undo", Callback = function()
        cp.value.c, cp.value.a = p.backup.c, p.backup.a
        p.hue = nil
        fire(cp, cp:Get())
    end })
    for _, it in ipairs(box.items) do it.flag = nil end
    p.side = box
    return box
end

local function dragArea(owner, key, x, y, w, h)
    owner[key] = owner[key] or {}
    local _, held = behavior(owner[key], x, y, w, h, true)
    if held then return true, sat((I.mx - x) / w), sat((I.my - y) / h) end
    return false
end

local function drawPicker(p)
    local cp = p.owner
    local cv = cp.value
    local pad, sv, bar, gap, side = 10, M.picker_sv, M.picker_bar, M.picker_gap, M.picker_side_w
    local w = pad + sv + gap + bar + 12 + side + pad
    local h = pad + sv + gap + bar + pad
    local vw, vh = vpSize()
    local x = clamp(p.ax + 14, 0, vw - w)
    local y = clamp(p.ay - 18, 0, vh - h)
    x, y = snap(x), snap(y)
    p.rect = { x, y, w, h }
    local t = reveal(p)
    local pa = Draw.alpha
    Draw.alpha = pa * t

    local hue, s, v = toHsv(cv.c)
    if s <= 0.0001 or v <= 0.0001 then hue = p.hue or hue end
    if p.hue and abs(p.hue - hue) > 0.0001 and (s <= 0.0001 or v <= 0.0001) then hue = p.hue end
    local changed = false

    glow(x, y, w, h, M.popup_rounding, rgb(floor(select(1, chan(cv.c)) / 8) * 8, floor(select(2, chan(cv.c)) / 8) * 8, floor(select(3, chan(cv.c)) / 8) * 8), 0.30, 12)
    glow(x, y, w, h, M.popup_rounding, 0x000000, 0.25, 16, 0, 4)
    rect(x, y, w, h, P.panel, 1, M.popup_rounding)

    local sx, sy = x + pad, y + pad
    local held, tx, ty = dragArea(p, "svd", sx, sy, sv, sv)
    if held then s, v = tx, 1 - ty changed = true end
    local hx = sx + sv + gap
    local hheld, _, hty = dragArea(p, "hued", hx, sy, bar, sv)
    if hheld then hue = min(hty, 0.9999) changed = true end
    local ay = sy + sv + gap
    if cp.alpha then
        local aheld, atx = dragArea(p, "ad", sx, ay, sv, bar)
        if aheld then cv.a = atx changed = true end
    end
    if changed then
        cv.c = hsv(hue, s, v)
        p.hue = hue
        fire(cp, cp:Get())
    end

    -- saturation / value square: hue fill, white->clear across, clear->black down
    if Draw.v3 then
        V3.satval(sx, sy, sv, hue)
    else
        rect(sx, sy, sv, sv, hsv(hue, 1, 1), 1)
        ramp(sx, sy, sv, sv, 0xFFFFFF, 1, 0xFFFFFF, 0, "h", 1)
        ramp(sx, sy, sv, sv, 0x000000, 0, 0x000000, 1, "v", 1)
    end
    -- hue strip
    if Draw.v3 then V3.hue(hx, sy, bar, sv) else image("hue\0" .. sv, hueImage(sv), hx, sy, 1, bar, sv) end
    -- alpha strip + swatch
    local cell = floor(bar * 0.5 + 0.5)
    if cp.alpha then
        if Draw.v3 then
            V3.checker(sx, ay, sv, bar, cell, cv.c)
        else
            image("chk\0" .. sv .. "\0" .. bar, checkerImage(sv, bar, cell), sx, ay, 1)
            ramp(sx, ay, sv, bar, cv.c, 0, cv.c, 1, "h", 1)
        end
    else
        rect(sx, ay, sv, bar, cv.c, 1)
    end
    if Draw.v3 then V3.checker(hx, ay, bar, bar, cell) else image("chk\0" .. bar .. "\0" .. bar, checkerImage(bar, bar, cell), hx, ay, 1) end
    rect(hx, ay, bar, bar, cv.c, cv.a)

    -- handles
    local hpx, hpy = sx + s * sv, sy + (1 - v) * sv
    circle(hpx, hpy, 4.5, cv.c, 1)
    circle(hpx, hpy, 4.5, 0xFFFFFF, 1, false, 1.5)
    local hy = snap(sy + hue * sv)
    rect(hx - 1, hy - 2, bar + 2, 4, 0x000000, 1, 1)
    rect(hx, hy - 1, bar, 2, 0xFFFFFF, 1)
    if cp.alpha then
        local ax = snap(sx + cv.a * sv)
        rect(ax - 2, ay - 1, 4, bar + 2, 0x000000, 1, 1)
        rect(ax - 1, ay, 2, bar, 0xFFFFFF, 1)
    end

    -- side column
    local box = pickerItems(p, cp)
    box.items[1].value = cv.rainbow
    box.items[2].value = cv.pulse
    drawItems(box.items, hx + bar + 12, sy, side)
    Draw.alpha = pa
end

local function drawPopup(p)
    if p.kind == "dropdown" then drawDropdown(p)
    elseif p.kind == "settings" then drawSettingsPopup(p)
    elseif p.kind == "picker" then drawPicker(p)
    elseif p.kind == "bind" then drawBindPopup(p) end
end

local function drawTooltip()
    local s = UI.tip
    if not s or not UI.hot then UI.tipT = 0 return end
    local since = now() - UI.hotAt
    if since < 0.45 then return end
    local fade = Library.Animations and sat((since - 0.45) / 0.12 + 0.15) or 1
    -- word wrap at 300 px
    local lines, cur = {}, ""
    for word in string.gmatch(s, "%S+") do
        local tryS = cur == "" and word or (cur .. " " .. word)
        if textWidth(tryS, "regular") > M.tooltip_wrap and cur ~= "" then
            lines[#lines + 1] = cur
            cur = word
        else
            cur = tryS
        end
    end
    if cur ~= "" then lines[#lines + 1] = cur end
    local lh = 18
    local tw = 0
    for _, l in ipairs(lines) do tw = max(tw, textWidth(l, "regular")) end
    local w, h = tw + M.tooltip_pad_x * 2, #lines * lh + M.tooltip_pad_y * 2 - 3
    local vw, vh = vpSize()
    local x, y = I.mx + 16, I.my + 8
    if x + w > vw then x = I.mx - w - 4 end
    if y + h > vh then y = I.my - h - 4 end
    local pa = Draw.alpha
    Draw.alpha = fade
    rect(x, y, w, h, P.tooltip, 1, M.popup_rounding)
    for i, l in ipairs(lines) do
        text(x + M.tooltip_pad_x, y + M.tooltip_pad_y + (i - 1) * lh, l, "regular", P.text, 1)
    end
    Draw.alpha = pa
end

---------------------------------------------------------------- window, tabs, pages, panels

local Window = {}
Window.__index = Window
local Tab = {}
Tab.__index = Tab
local Page = {}
Page.__index = Page
local Panel = setmetatable({}, { __index = Container })
Panel.__index = Panel

local TAB_ICONS = { "mouse", "crosshair", "eye", "palette", "gear", "list", "code" }

function Window:Tab(o)
    o = type(o) == "string" and { Name = o } or (o or {})
    local t = setmetatable({
        name = tostring(o.Name or "Tab"), win = self, parent = nil,
        icon = o.Icon or TAB_ICONS[(#self.tabs % #TAB_ICONS) + 1],
        pages = {}, page = 1,
    }, Tab)
    t.parent = { name = "" }
    t.flagName = t.name
    self.tabs[#self.tabs + 1] = t
    return t
end

-- every value-carrying item of a page: panel rows, their colour pickers and settings popups
function Choice.items(pg)
    local out = {}
    local function walk(list)
        for _, e in ipairs(list) do
            if e.flag and e.value ~= nil and e.kind ~= "list" then out[#out + 1] = e end
            for _, a in ipairs(e.acc) do
                if a.flag and a.value ~= nil then out[#out + 1] = a end
                if a.items then walk(a.items) end
            end
        end
    end
    for _, p in ipairs(pg.panels) do walk(p.items) end
    return out
end

function Choice.store(pg, choice)
    if choice == nil then return end
    local set = {}
    for _, e in ipairs(Choice.items(pg)) do set[e] = Choice.copy(e.value) end
    pg.sets[choice] = set
end

function Choice.load(pg, choice)
    local set = pg.sets[choice]
    for _, e in ipairs(Choice.items(pg)) do
        local v
        if set and set[e] ~= nil then v = set[e] else v = e.initial end
        e.value = Choice.copy(v)
        setFlag(e)
    end
end

-- switch the page's live values from the old choice to the new one
function Choice.switch(pg, choice)
    if pg.active == choice then return end
    Choice.store(pg, pg.active)
    pg.active = choice
    Choice.load(pg, choice)
end

-- value of an item for a given choice, without switching
function Choice.valueFor(e, choice)
    local pg = Choice.pageOf(e)
    if not pg or choice == nil or choice == pg.active then return e.value end
    local set = pg.sets[choice]
    if set and set[e] ~= nil then return set[e] end
    return e.initial
end

function Choice.pageOf(e)
    -- colour pickers and popups point at their row (owner), popup rows at the popup (parent), rows at the panel
    local p, n = e, 0
    while p and not p.page and n < 16 do p = p.owner or p.parent n = n + 1 end
    local pg = p and p.page
    return pg and pg.choice and not pg.shared and pg or nil
end

function Choice.pages()
    local out = {}
    for _, w in ipairs(Library.Windows) do
        for _, t in ipairs(w.tabs) do
            for _, pg in ipairs(t.pages) do
                if pg.choice and not pg.shared then out[#out + 1] = pg end
            end
        end
    end
    return out
end

-- item:GetFor("Snipers") reads that choice's value without switching the page
function Item:GetFor(choice)
    local v = Choice.valueFor(self, choice)
    if v == self.value then return self:Get() end
    local live = self.value
    self.value = v
    local r = table.pack(pcall(self.Get, self))
    self.value = live
    if not r[1] then return nil end
    return table.unpack(r, 2, r.n)
end

-- item:SetFor("Snipers", value) writes another choice's value (the live one if it is active)
function Item:SetFor(choice, v)
    local pg = Choice.pageOf(self)
    if not pg or choice == pg.active then return self:Set(v) end
    local live = self.value
    self.value = Choice.copy(live) -- colour Set edits its table in place
    self:Set(v, true)
    local set = pg.sets[choice]
    if not set then
        set = {}
        for _, e in ipairs(Choice.items(pg)) do set[e] = Choice.copy(e.initial) end
        pg.sets[choice] = set
    end
    set[self] = Choice.copy(self.value)
    self.value = live
    setFlag(self)
end

-- a page is one entry of the tab's card combo; Choices adds a second combo on the right
function Tab:Page(o)
    o = type(o) == "string" and { Name = o } or (o or {})
    local pg = setmetatable({
        name = tostring(o.Name or self.name), tab = self, panels = {}, columns = o.Columns or 2,
        parent = { name = self.name },
    }, Page)
    if o.Choices then
        local userCb = o.ChoiceCallback
        -- values swap before the user's callback runs, so it already sees the new choice's values
        local c = newItem("combo", pg, { Name = "", Flag = o.ChoiceFlag, Callback = function(v)
            Choice.switch(pg, v)
            if userCb then userCb(v) end
        end })
        c.options = o.Choices
        c.value = o.ChoiceDefault or o.Choices[1]
        c.card = true
        register(c, o.ChoiceFlag or (self.name .. "." .. pg.name .. ".choice"))
        setFlag(c)
        pg.choice = c
        pg.sets = {}
        pg.active = c.value
        -- Shared = true keeps one set of values for every choice (the old behaviour)
        if o.Shared then pg.shared = true c.callback = userCb end
    end
    self.pages[#self.pages + 1] = pg
    return pg
end

-- panels added straight to a tab go to its first page
function Tab:Panel(o)
    if #self.pages == 0 then self:Page({ Name = self.name }) end
    return self.pages[1]:Panel(o)
end
Tab.Section = Tab.Panel
Tab.Group = Tab.Panel

function Page:Panel(o)
    o = type(o) == "string" and { Name = o } or (o or {})
    local n = #self.panels
    local p = setmetatable({
        name = o.Name, page = self, items = {},
        column = clamp(o.Column or o.Side or ((n % self.columns) + 1), 1, self.columns),
        fill = o.Fill and true or false, -- PanelHeight::Fill: takes the rest of the column and scrolls
        scroll = 0, target = 0,
    }, Panel)
    p.parent = { name = self.name, parent = { name = self.tab.name } }
    if self.choice then p.parent.parent = { name = self.tab.name } end
    self.panels[#self.panels + 1] = p
    return p
end
Page.Section = Page.Panel
Page.Group = Page.Panel

function Page:GetChoice() return self.choice and self.choice.value end
function Page:SetChoices(list) if self.choice then self.choice:SetOptions(list) end end

function Window:SetTab(i)
    if type(i) == "table" then i = table.find(self.tabs, i) end
    if not i or not self.tabs[i] or i == self.current then return end
    self.current = i
    self.tabT = 0
    closeFrom(1)
    UI.active = nil
end

function Tab:SetPage(i)
    if type(i) == "table" then i = table.find(self.pages, i) end
    if not i or not self.pages[i] then return end
    if i ~= self.page then
        self.page = i
        self.win.tabT = 0
        closeFrom(1)
    end
end

-- the card combo that switches pages
local function cardItem(t)
    if not t.cardItem then
        local c = newItem("combo", t, { Name = "" })
        c.card = true
        c.tabRef = t
        c.Set = function(self, v)
            local idx = type(v) == "number" and v or nil
            if not idx then
                for i, pg in ipairs(t.pages) do if pg.name == v then idx = i end end
            end
            if idx then t:SetPage(idx) end
            self.value = t.pages[t.page] and t.pages[t.page].name
        end
        t.cardItem = c
    end
    local c = t.cardItem
    local opts = {}
    for i, pg in ipairs(t.pages) do opts[i] = pg.name end
    c.options = opts
    c.value = t.pages[t.page] and t.pages[t.page].name
    return c
end

-- CardCombo: flat frame inside the card, dropdown with the card's text inset
local function cardCombo(e, x, y, w, h)
    local p = findPopup(e, "dropdown")
    local hov, _, pressed = behavior(e, x, y, w, h)
    if pressed and not p and not UI.closedNow[e] then p = openPopup(e, "dropdown", { rows = {} }) end
    if p then p.fx, p.fy, p.fw, p.fh, p.textX = x, y, w, h, M.card_text_x end
    local hot = anim(e, "hot", hov and 1 or 0, 18, 0)
    rect(x, y, w, h, mix(P.frame, P.frame_hover, q(hot * 0.7)), 1, M.frame_rounding)
    local tc = mix(P.text_soft, P.text, q(hot * 0.5))
    textCap(x + M.card_text_x, y + h * 0.5, e:previewText(), "regular", tc, 1, w - 26 - M.card_text_x)
    chevron(snap(x + w - M.card_chevron_right), snap(y + h * 0.5) + 0.5, 9, 4.5, false, tc, 1, 1.5)
    e._frame = Draw.frame
end

-- scroll thumb of a panel
local function scrollThumb(x, y, w, h, scroll, maxScroll)
    local content = h + maxScroll
    local inset = 6
    local track = h - inset * 2
    local thumb = max(24, track * h / content)
    local ty = y + inset + (track - thumb) * sat(scroll / maxScroll)
    local x1 = x + w - M.scroll_right
    local x0 = x1 - M.scroll_w
    glow(x0, ty, x1 - x0, thumb, (x1 - x0) * 0.5, P.accent, 0.22, 5)
    gradRect(x0, snap(ty), x1 - x0, snap(thumb), (x1 - x0) * 0.5, P.accent, P.accent_end, "v", 0.95)
end

-- panel at (x, y, w) with a body height; returns its bottom
local function drawPanel(win, p, x, y, w, bodyH, contentH)
    local header = p.name and M.panel_header_h or 0
    local r = M.panel_rounding
    local searching = UI.search ~= ""
    -- a panel whose title matches keeps all its rows lit; one with no match dims its title too
    UI.panelHit = searching and p.name ~= nil and contains(p.name, UI.search)
    if header > 0 then
        rrect(x, y, w, header, P.card, 1, r, "top")
        local tw = textWidth(p.name, "header")
        local ta = (searching and not Search.hit(p, Search.panel)) and 0.26 or 1
        textCap(x + (w - tw) * 0.5, y + header * 0.5, p.name, "header", P.text, ta)
    end
    local by = y + header
    rrect(x, by, w, bodyH, P.panel, 1, r, header > 0 and "bottom" or nil)
    local inner = M.panel_pad_y * 2 + M.panel_extra_bottom + contentH
    local maxScroll = max(0, inner - bodyH)
    if maxScroll > 0 then
        -- wheel scroll with smoothing (BeginPanel, fill panels)
        if Library.WheelScroll and UI.hoverDepth == 0 and #UI.stack == 0 and inRect(x, by, w, bodyH) then
            local n = wheelSteps(DT)
            if n ~= 0 then p.target = p.target - n * M.scroll_step end
            UI.wheelUsed = true
        end
        p.target = clamp(p.target, 0, maxScroll)
        p.scroll = anim(p, "scroll", p.target, 16, p.scroll)
        if abs(p.scroll - p.target) < 0.01 then p.scroll = p.target end
    else
        p.target, p.scroll = 0, 0
    end
    local save = Draw.clip
    local cl = { x, by, x + w, by + bodyH }
    if save then cl = { max(cl[1], save[1]), max(cl[2], save[2]), min(cl[3], save[3]), min(cl[4], save[4]) } end
    Draw.clip = cl
    drawItems(p.items, x + M.panel_pad_x, by + M.panel_pad_y - snap(p.scroll), w - M.panel_pad_x * 2)
    UI.panelHit = false
    Draw.clip = save
    if maxScroll > 0.5 then scrollThumb(x, by, w, bodyH, p.scroll, maxScroll) end
    return by + bodyH
end

local function drawPage(win, pg, area)
    local cols = pg.columns
    local gap = M.gap
    local colW = snap((area[3] - gap * (cols - 1)) / cols)
    for c = 1, cols do
        local cx = area[1] + (c - 1) * (colW + gap)
        local cw = c == cols and (area[1] + area[3] - cx) or colW
        local list = {}
        for _, p in ipairs(pg.panels) do if p.column == c and p.visible ~= false then list[#list + 1] = p end end
        -- heights: fit panels hug their content; fill panels share what's left
        local fixed, fills = 0, 0
        local info = {}
        for i, p in ipairs(list) do
            local header = p.name and M.panel_header_h or 0
            local content = contentHeight(p.items)
            local fit = M.panel_pad_y * 2 + M.panel_extra_bottom + content
            local fill = p.fill
            info[i] = { header = header, content = content, fit = fit, fill = fill }
            if fill then fills = fills + 1 fixed = fixed + header else fixed = fixed + header + fit end
            if i > 1 then fixed = fixed + gap end
        end
        local free = area[4] - fixed
        local y = area[2]
        for i, p in ipairs(list) do
            local inf = info[i]
            local bodyH
            if inf.fill then
                bodyH = max(40, floor(free / fills))
            else
                bodyH = inf.fit
                -- a fit panel that would run past the area scrolls instead
                local room = area[2] + area[4] - y - inf.header
                if bodyH > room and room > 40 then bodyH = room end
            end
            local bottom = drawPanel(win, p, cx, y, cw, bodyH, inf.content)
            y = bottom + gap
        end
    end
end

-- title bar: gradient, ribbons, stars, title, tab icons -------------------------

local STARS = {}
do
    local state = 0x9E3779B9
    local function nxt()
        state = (state * 1664525 + 1013904223) % 4294967296
        return floor(state / 256) % 16777216 / 16777215
    end
    for i = 0, 25 do
        STARS[#STARS + 1] = {
            x = (i + nxt() * 0.8) / 26, y = 0.16 + nxt() * 0.68, radius = 3 + nxt() * 2.9, alpha = 0.55 + nxt() * 0.45,
            rotation = nxt() * pi * 2, speed = 5 + nxt() * 9, phase = nxt() * pi * 2, spin = (nxt() - 0.5) * 0.6,
        }
    end
end

local RIB = { at = -1, geo = nil }
local RIB_SEG = 40

local function ribbonGeometry(bx, by, bw, bh, t)
    local cy = by + bh * 0.5
    local amp = bh * 0.27
    local out = {}
    local specs = { { 0.4, amp, bw * 1.15, 0.42 }, { 0.4 + pi * 0.92, amp * 0.86, bw * 1.02, 0.36 } }
    for ri, sp in ipairs(specs) do
        local phase, a, wl, drift = sp[1], sp[2], sp[3], sp[4]
        local x0, x1 = bx - 4, bx + bw + 4
        local function at(u)
            local x = lerp(x0, x1, u)
            local ang = (x - bx) / wl * pi * 2 + phase + t * drift
            local y = cy + sin(ang) * a
            return x, y, y + 3 * (0.6 + 0.4 * cos(ang))
        end
        -- the polylines stay inside the bar (the original clips them; Lines can't be clipped)
        local pts, echo = {}, {}
        local u0, u1 = 4 / (x1 - x0), 1 - 4 / (x1 - x0)
        for i = 0, RIB_SEG do
            local x, y, ey = at(lerp(u0, u1, i / RIB_SEG))
            pts[i] = { x, y }
            echo[i] = { x, ey }
        end
        -- sparkles sit on the original 72-segment grid
        local sparks = {}
        for i = 1, 71, 2 do
            local x, y, ey = at(i / 72)
            local tw = 0.5 + 0.5 * sin(t * 2.3 + i * 1.7 + phase)
            sparks[#sparks + 1] = { x, (y + ey) * 0.5, 0.22 + 0.4 * tw }
        end
        out[ri] = { pts = pts, echo = echo, sparks = sparks }
    end
    return out
end

local function drawRibbons(bx, by, bw, bh)
    local t = TIME
    -- geometry refreshed at 30 Hz, drawn every frame
    if not RIB.geo or now() - RIB.at > 1 / 30 or RIB.bw ~= bw or RIB.bx ~= bx or RIB.by ~= by then
        RIB.geo = ribbonGeometry(bx, by, bw, bh, Library.Animations and t or 0)
        RIB.at, RIB.bw, RIB.bx, RIB.by = now(), bw, bx, by
    end
    for _, rb in ipairs(RIB.geo) do
        local pts, echo = rb.pts, rb.echo
        for i = 0, RIB_SEG - 1, 2 do
            local j = min(i + 2, RIB_SEG)
            line(pts[i][1], pts[i][2], pts[j][1], pts[j][2], 0xFFFFFF, 0.07, 6)
        end
        local k = Draw.v3 and 2 or 1
        for i = 0, RIB_SEG - 1, k do
            line(echo[i][1], echo[i][2], echo[i + k][1], echo[i + k][2], 0xFFFFFF, 0.16, 1)
        end
        for i = 0, RIB_SEG - 1, k do
            line(pts[i][1], pts[i][2], pts[i + k][1], pts[i + k][2], 0xFFFFFF, 0.36, 1.2)
        end
        for _, s in ipairs(rb.sparks) do
            if s[1] > bx + 1 and s[1] < bx + bw - 1 then circle(s[1], s[2], 0.85, 0xFFFFFF, s[3]) end
        end
    end
end

local function drawStars(bandL, bandR, by, bh)
    local bw = max(bandR - bandL, 1)
    local t = Library.Animations and TIME or 0
    local fade = 22
    for _, s in ipairs(STARS) do
        local x = (s.x * bw + t * s.speed) % bw
        local edge = sat(x / fade) * sat((bw - x) / fade)
        local tw = 0.72 + 0.28 * sin(t * 1.7 + s.phase)
        local a = s.alpha * tw * edge
        if a > 0.01 then
            local px, py = bandL + x, by + bh * s.y
            local radius = floor(s.radius * (0.92 + 0.08 * tw) * 2 + 0.5) / 2
            local rot = (s.rotation + t * s.spin) % (pi * 2 / 5)
            local rq = floor(rot / (pi * 2 / 5) * 8 + 0.5) % 8
            local ix, iy = floor(px), floor(py)
            local fx = floor((px - ix) * 4) / 4
            local fy = floor((py - iy) * 4) / 4
            local key = sfmt("st\0%g\0%d\0%g\0%g", radius, rq, fx, fy)
            if Draw.v3 then V3.star(px, py, radius, rq * (pi * 2 / 5) / 8, rq, a)
            else image(key, starImage(radius, rq * (pi * 2 / 5) / 8, fx, fy), ix, iy, a) end
        end
    end
end

-- title gradient: rounded ends built at the real colours, the middle stretched
local function titleBar(x, y, w, h)
    local r = M.window_rounding
    if Draw.v3 then
        V3.grad(x, y, w, h, P.title_left, 1, P.title_right, 1, "h", 1, r, "top")
        V3.grad(x, y + 1, w, h - 1, 0xFFFFFF, 0.05, 0x000000, 0.05, "v", 1)
        return
    end
    local cap = 8
    local pk = P.key
    local function piece(side)
        return function()
            return pngFrom(cap, h, function(px, py)
                local gx = side == "l" and px or (w - cap + px)
                local cov = sat(0.5 - sdRound(gx + 0.5, py + 0.5, w, h, r, "top"))
                if cov <= 0 then return 0, 0 end
                local base = mix(P.title_left, P.title_right, (gx + 0.5) / w)
                local t = (py + 0.5) / h
                -- white 5% -> black 5% overlay
                local over = mix(0xFFFFFF, 0x000000, t)
                return mix(base, over, 0.05), cov
            end), 0, 0, cap, h
        end
    end
    image("tl\0" .. pk .. "\0" .. h .. "\0" .. w, piece("l"), x, y, 1)
    image("tr\0" .. pk .. "\0" .. h .. "\0" .. w, piece("r"), x + w - cap, y, 1)
    -- middle: the horizontal ramp at full width stretched down, then the 5% white->black
    -- overlay at full height stretched across
    local mw = w - cap * 2
    image("tm\0" .. pk .. "\0" .. w, function()
        return pngFrom(mw, 1, function(px)
            return mix(P.title_left, P.title_right, (cap + px + 0.5) / w), 1
        end), 0, 0, mw, 1
    end, x + cap, y, 1, mw, h)
    image("to\0" .. h, function()
        return pngFrom(1, h, function(_, py) return mix(0xFFFFFF, 0x000000, (py + 0.5) / h), 0.05 end), 0, 0, 1, h
    end, x + cap, y, 1, mw, h)
end

function Window:drawTitle(x, y, w)
    local h = M.title_h
    titleBar(x, y, w, h)
    local n = #self.tabs
    local titleW = textWidth(self.title, "header")
    local titleX = x + M.title_text_x
    local firstTab = snap(x + w - M.tab_last_from_right - M.tab_spacing * (n - 1))
    local tabsLeft = firstTab - M.tab_hit * 0.5
    if self.decor then
        drawRibbons(x, y, w, h)
        drawStars(titleX + titleW + 4, tabsLeft + 6, y, h)
    end
    local cy = y + h * 0.5
    textCap(titleX, cy + 1, self.title, "header", 0x000000, 0.22)
    textCap(titleX, cy, self.title, "header", P.text, 1)

    -- drag handle left of the tabs
    self.dragH = self.dragH or {}
    local _, held = behavior(self.dragH, x, y, max(1, tabsLeft - x), h, true)
    if held then
        if not self.dragging then self.dragging = { I.mx - self.x, I.my - self.y } end
        local vw, vh = vpSize()
        self.x = clamp(I.mx - self.dragging[1], -self.w + 120, vw - 120)
        self.y = clamp(I.my - self.dragging[2], 0, vh - M.title_h)
    else
        self.dragging = nil
    end

    for i, t in ipairs(self.tabs) do
        local tcx = firstTab + M.tab_spacing * (i - 1)
        t.hit = t.hit or {}
        local hov, _, pressed = behavior(t.hit, tcx - M.tab_hit * 0.5, y + 6, M.tab_hit, h - 12)
        if pressed then self:SetTab(i) end
        setTip(t.hit, t.name, tcx - M.tab_hit * 0.5, y + 6, M.tab_hit, h - 12)
        local hot = anim(t.hit, "hot", hov and 1 or 0, 18, 0)
        local sel = anim(t.hit, "sel", self.current == i and 1 or 0, 14, self.current == i and 1 or 0)
        local a = lerp(lerp(0.72, 0.9, hot), 1, sel)
        if UI.search ~= "" and not Search.hit(t, Search.tab) then a = a * 0.3 end
        local icy = snap(cy) - 1
        icon(t.icon, tcx, icy + 2, 0x000000, 0.07)
        icon(t.icon, tcx, icy + 1, 0x000000, 0.13)
        icon(t.icon, tcx, icy, 0xFFFFFF, a)
    end
end

function Window:drawFooter(x, y, w, h)
    local fh = M.footer_h
    local fy = y + h - fh
    rrect(x, fy, w, fh, P.card, 1, M.window_rounding, "bottom")
    local cy = fy + fh * 0.5
    -- avatar
    local ar = 8
    local acx, acy = x + M.footer_text_x + ar, snap(cy)
    gradRect(acx - ar, acy - ar, ar * 2, ar * 2, ar, P.accent_top, P.accent_end, "v", 1)
    local initial = string.upper(ssub(self.user, 1, 1))
    if initial == "" then initial = "?" end
    local iw = textWidth(initial, "tiny")
    textCap(acx - iw * 0.5, acy, initial, "tiny", P.text, 1)
    local tx = acx + ar + 7
    textCap(tx, cy, self.user, "regular", P.text, 1)
    tx = tx + textWidth(self.user, "regular")
    textCap(tx, cy, " / " .. self.plan, "regular", P.text_dim, 1)

    -- search toggle + field
    local scx, scy = snap(x + w - 21), snap(cy)
    self.searchBtn = self.searchBtn or {}
    local hov, _, pressed = behavior(self.searchBtn, scx - 11, fy, 20, fh)
    if pressed then
        self.searchOpen = not self.searchOpen
        if self.searchOpen then UI.focus = { kind = "search", item = self }
        else UI.search = "" if UI.focus and UI.focus.kind == "search" then UI.focus = nil end end
    end
    setTip(self.searchBtn, "Search", scx - 11, fy, 20, fh)
    local hot = anim(self.searchBtn, "hot", (hov or self.searchOpen) and 1 or 0, 18, 0)
    icon("search", scx, scy, mix(P.text_soft, P.text, q(hot)), 1)
    local dt = min(DT, 1 / 15)
    self.searchT = Library.Animations and sat((self.searchT or 0) + (self.searchOpen and dt or -dt) / 0.18) or (self.searchOpen and 1 or 0)
    if self.searchT > 0.2 then
        local e = ease(self.searchT)
        local sh = 18
        local sw = snap(200 * e)
        local right = scx - 14
        local pa = Draw.alpha
        Draw.alpha = pa * e
        self.searchField = self.searchField or {}
        if not self.searchOwns then
            local win = self
            self.searchOwns = function(f) return f.kind == "search" and f.item == win end
        end
        local focused = textField(self.searchField, right - sw, snap(cy - sh * 0.5), sw, sh, UI.search, "Search", P.panel, self.searchOwns)
        if focused and not (UI.focus and UI.focus.kind == "search") then UI.focus = { kind = "search", item = self } end
        Draw.alpha = pa
    end

    -- resize grip
    local zone = 13
    self.gripH = self.gripH or {}
    local ghov, gheld = behavior(self.gripH, x + w - zone, y + h - zone, zone, zone, true)
    if gheld then
        if not self.resizing then self.resizing = { x + w - I.mx, y + h - I.my } end
        self.w = max(I.mx + self.resizing[1] - x, M.window_min_w)
        self.h = max(I.my + self.resizing[2] - y, M.window_min_h)
    else
        self.resizing = nil
    end
    local ghot = anim(self.gripH, "hot", (ghov or gheld) and 1 or 0, 18, 0)
    for i = 0, 2 do
        for j = 0, 2 - i do
            local px, py = x + w - 4 - 3 * i, y + h - 4 - 3 * j
            rect(px - 1, py - 1, 1, 1, mix(P.grip, P.text_soft, q(ghot)), 0.6 + 0.4 * ghot)
        end
    end
end

function Window:render()
    local dt = min(DT, 1 / 15)
    local target = self.open and 1 or 0
    if Library.Animations then
        self.openT = sat(self.openT + (self.open and dt or -dt) / 0.22)
    else
        self.openT = target
    end
    if self.openT <= 0 then return end
    local vw, vh = vpSize()
    self.w, self.h = max(self.w, M.window_min_w), max(self.h, M.window_min_h)
    self.x = clamp(self.x, -self.w + 120, vw - 120)
    self.y = clamp(self.y, 0, vh - M.title_h)
    local e = ease(self.openT)
    local x, y, w, h = snap(self.x), snap(self.y + (1 - e) * 10), snap(self.w), snap(self.h)
    self.rect = { x, y, w, h }
    local pa = Draw.alpha
    Draw.alpha = e
    UI.depth = 0

    glow(x, y, w, h, M.window_rounding, 0x000000, 0.30, M.window_shadow)
    rect(x, y, w, h, P.window_bg, 1, M.window_rounding)
    -- from behind the sheet is just its plain back
    if Draw.v3 and V3.back then
        titleBar(x, y, w, M.title_h)
        Draw.alpha = pa
        return
    end
    self:drawTitle(x, y, w)

    local cx0, cy0 = x + M.pad_x, y + M.title_h + M.pad_y
    local cw = w - M.pad_x * 2
    local ch = h - M.title_h - M.pad_y - M.footer_h - M.gap
    self.tabT = Library.Animations and min(1, (self.tabT or 1) + dt / 0.24) or 1
    local te = ease(self.tabT)
    local dy = snap((1 - te) * 8)
    local tab = self.tabs[self.current]
    Draw.alpha = e * te
    Draw.clip = { x, y + M.title_h, x + w, y + h - M.footer_h }
    if tab then
        if #tab.pages == 0 then tab:Page({ Name = tab.name }) end
        local pg = tab.pages[tab.page] or tab.pages[1]
        local cardY = cy0 + dy
        rect(cx0, cardY, cw, M.card_h, P.card, 1, M.card_rounding)
        local area = { cx0, cardY + M.card_h + M.gap, cw, ch - M.card_h - M.gap }
        local inset = M.card_inset
        local ci = cardItem(tab)
        if pg.choice then
            local colW = snap((cw - M.gap) * 0.5)
            local mid = cx0 + colW + M.gap * 0.5
            local lx1 = snap(mid - 6)
            cardCombo(ci, cx0 + inset, cardY + inset, lx1 - cx0 - inset, M.card_h - inset * 2)
            local rx0 = snap(mid + 6)
            cardCombo(pg.choice, rx0, cardY + inset, cx0 + cw - inset - rx0, M.card_h - inset * 2)
        else
            cardCombo(ci, cx0 + inset, cardY + inset, cw - inset * 2, M.card_h - inset * 2)
        end
        drawPage(self, pg, area)
    end
    Draw.clip = nil
    Draw.alpha = e
    self:drawFooter(x, y, w, h)
    Draw.alpha = pa
end

function Window:SetOpen(v) self.open = v and true or false if not self.open then closeFrom(1) UI.focus = nil end end
function Window:Toggle() self:SetOpen(not self.open) end
function Window:SetSearch(s)
    s = tostring(s or "")
    UI.search = s
    self.searchOpen = s ~= ""
    if s ~= "" then self.searchT = 1 end
end
function Window:GetSearch() return UI.search end
function Window:IsOpen() return self.open end
function Window:SetKey(k) self.key = toVk(k) end
function Window:SetUser(name, plan) if name then self.user = tostring(name) end if plan then self.plan = tostring(plan) end end
function Window:SetTitle(s) self.title = tostring(s) end

-- 3D mode: the menu stands in the world where the camera was looking when it opened
function Library:Set3D(v)
    V3.next = v and true or false
end
function Library:Is3D() if V3.next ~= nil then return V3.next end return V3.want end

function Library:Window(o)
    o = o or {}
    local vw, vh = vpSize()
    local lp = Players.LocalPlayer
    local win = setmetatable({
        title = tostring(o.Title or o.Name or "Astral"),
        user = tostring(o.User or (lp and lp.Name) or "user"),
        plan = tostring(o.Plan or "Lifetime"),
        w = o.Size and o.Size[1] or M.window_w, h = o.Size and o.Size[2] or M.window_h,
        tabs = {}, current = 1, tabT = 1,
        open = o.Open ~= false, openT = 0,
        key = toVk(o.Key or "Insert"),
        decor = o.Decorations ~= false,
    }, Window)
    win.x = o.Position and o.Position[1] or floor(vw * 0.5 - win.w * 0.5)
    win.y = o.Position and o.Position[2] or floor(vh * 0.5 - win.h * 0.5)
    self.Windows[#self.Windows + 1] = win
    if o.Accent then self:SetAccent(o.Accent) end
    return win
end

---------------------------------------------------------------- overlays: watermark, binds list

Library.Watermark = true
Library.BindsList = true
local FPS = { v = 60 }

-- "User name Fps n Ms n": labels soft, name bright, numbers in the accent. Readouts refresh at 2 Hz
local function drawWatermark()
    local t = now()
    if not FPS.at or t - FPS.at >= 0.5 then
        FPS.at = t
        FPS.shown = floor(FPS.v + 0.5)
        local ok, ping = pcall(GetPingValue)
        FPS.ping = ok and tonumber(ping) and floor(tonumber(ping) + 0.5) or nil
    end
    local win = Library.Windows[1]
    local parts = {
        { "User", P.text_soft }, { win and win.user or "user", P.text },
        { "Fps", P.text_soft }, { tostring(FPS.shown), P.accent },
    }
    if FPS.ping then
        parts[#parts + 1] = { "Ms", P.text_soft }
        parts[#parts + 1] = { tostring(FPS.ping), P.accent }
    end
    local space = textWidth(" ", "regular") + 1
    local tw = 0
    for i, p in ipairs(parts) do
        p.w = textWidth(p[1], "regular")
        tw = tw + p.w + (i > 1 and space or 0)
    end
    local vw = vpSize()
    local pad, line, body, r = 7, 3, 20, 4
    local w, h = snap(tw + pad * 2), line + body
    local x0, y0 = snap(vw - 16 - w), 16
    glow(x0, y0, w, h, r, 0x000000, 0.3, 12, 0, 3)
    rect(x0, y0, w, h, P.panel, 1, r)
    -- same rounded accent line as the binds list
    gradRect(x0, y0, w, line + r, r, P.title_left, P.title_right, "h", 1, "top")
    rect(x0, y0 + line, w, min(r, body), P.panel, 1, 0)
    local tx, cy = x0 + pad, y0 + line + body * 0.5
    for _, p in ipairs(parts) do
        textCap(snap(tx), cy, p[1], "regular", p[2], 1)
        tx = tx + p.w + space
    end
end

local BL = { x = 24, y = 220 }
local function drawBindsList()
    local shown = {}
    local win = Library.Windows[1]
    local menuOpen = win and win.open
    -- menu open: every bind; menu closed: only the ones doing something right now
    for _, b in ipairs(Binds) do
        if b.show and b.item.visible ~= false and (menuOpen or b.active) then shown[#shown + 1] = b end
    end
    -- empty list: only while the menu is open, as a hint and so it can be placed
    if #shown == 0 and not menuOpen then return end
    -- right column: a slider's bound value, a checkbox's key ("on" when always on)
    local rows = {}
    local pad, gap, line, head, row = 10, 18, 3, 22, 24
    local w = textWidth("Binds", "regular") + pad * 2
    for i, b in ipairs(shown) do
        local e = b.item
        local label = e.name ~= "" and e.name or e.kind
        local value
        if e.kind == "slider" then value = sliderText(e, b.value)
        elseif b.mode == "Always" then value = "on"
        else value = keyName(b.key) end
        rows[i] = { b = b, label = label, value = value }
        w = max(w, textWidth(label, "regular") + gap + textWidth(value, "regular") + pad * 2)
    end
    if #shown == 0 then w = max(w, textWidth("Right-click an option", "regular") + pad * 2) end
    w = snap(max(w, 120))
    local bodyH = row * max(#shown, 1) + 2
    local h = line + head + bodyH
    local x, y = snap(BL.x), snap(BL.y)
    local r = 4
    glow(x, y, w, h, r, 0x000000, 0.3, 12, 0, 3)
    rect(x, y, w, h, P.panel, 1, r)
    -- accent line = top of a rounded gradient block, the header covers the rest,
    -- so its ends follow the panel's corners
    gradRect(x, y, w, line + r, r, P.title_left, P.title_right, "h", 1, "top")
    rect(x, y + line, w, head, P.card, 1, 0)
    local tw = textWidth("Binds", "regular")
    textCap(snap(x + (w - tw) * 0.5), y + line + head * 0.5, "Binds", "regular", P.text_soft, 1)
    if #shown == 0 then
        textCap(x + pad, y + line + head + row * 0.5, "Right-click an option", "regular", P.text_dim, 1, w - pad * 2)
    end
    -- draggable by its header while the menu is open
    if menuOpen then
        BL.h = BL.h or {}
        local _, held = behavior(BL.h, x, y, w, head, true)
        if held then
            if not BL.drag then BL.drag = { I.mx - BL.x, I.my - BL.y } end
            BL.x, BL.y = I.mx - BL.drag[1], I.my - BL.drag[2]
        else
            BL.drag = nil
        end
    end
    local ry = y + line + head + 1
    for _, it in ipairs(rows) do
        local col = it.b.active and P.text_soft or P.text_dim
        textCap(x + pad, ry + row * 0.5, it.label, "regular", col, 1)
        local vw = textWidth(it.value, "regular")
        textCap(x + w - pad - vw, ry + row * 0.5, it.value, "regular", col, 1)
        ry = ry + row
    end
end

---------------------------------------------------------------- painter (custom items and overlays)

Painter = {}
function Painter.rect(x, y, w, h, c, a, r) rect(x, y, w, h, toColorInt(c), a, r) end
function Painter.gradient(x, y, w, h, c0, c1, dir, a, r) gradRect(x, y, w, h, r or 0, toColorInt(c0), toColorInt(c1), dir or "v", a) end
function Painter.glow(x, y, w, h, r, c, a, size) glow(x, y, w, h, r or 0, toColorInt(c), a or 0.3, size or 9) end
function Painter.line(x1, y1, x2, y2, c, a, th) line(x1, y1, x2, y2, toColorInt(c), a, th) end
function Painter.circle(x, y, r, c, a, filled, th) circle(x, y, r, toColorInt(c), a, filled, th) end
-- style: "regular" | "bold" | "header" | "tiny"
function Painter.text(x, y, s, c, a, style, limit) text(x, y, s, style or "regular", toColorInt(c or 0xFFFFFF), a, limit) end
function Painter.textCentered(x, cy, s, c, a, style) textCap(x, cy, tostring(s), style or "regular", toColorInt(c or 0xFFFFFF), a) end
function Painter.width(s, style) return textWidth(tostring(s), style or "regular") end
function Painter.icon(name, cx, cy, c, a) icon(name, cx, cy, toColorInt(c or 0xFFFFFF), a) end
function Painter.palette() return P end
Library.Painter = Painter

Library.overlays = {}
function Library:AddOverlay(fn)
    local h = { fn = fn }
    self.overlays[#self.overlays + 1] = h
    function h.Remove()
        local i = table.find(Library.overlays, h)
        if i then table.remove(Library.overlays, i) end
    end
    return h
end

---------------------------------------------------------------- accent

function Library:SetAccent(preset, cs, ce)
    if type(preset) == "table" then
        cs, ce = preset.Start or preset[1], preset.End or preset[2]
        preset = "Custom"
    end
    self.Accent = preset
    self.AccentStart = cs and toColorInt(cs) or self.AccentStart
    self.AccentEnd = ce and toColorInt(ce) or self.AccentEnd
    setPalette(preset, self.AccentStart, self.AccentEnd)
end

function Library:SetAnimations(v) self.Animations = v and true or false end

---------------------------------------------------------------- configs

local function encodeValue(e)
    local k = e.kind
    if k == "color" then
        local cv = e.value
        return { c = sfmt("%06X", cv.c), a = cv.a, rainbow = cv.rainbow, pulse = cv.pulse }
    elseif k == "combo" and e.multi then
        return e:Get()
    end
    return e.value
end

function Library:GetConfig()
    local out = { values = {}, binds = {} }
    for flag, e in pairs(self.Items) do
        if e.kind ~= "button" and e.kind ~= "list" then out.values[flag] = encodeValue(e) end
    end
    for _, b in ipairs(Binds) do
        if b.item.flag then
            out.binds[#out.binds + 1] = { flag = b.item.flag, key = b.key, mode = b.mode, show = b.show, value = b.value }
        end
    end
    out.accent = { preset = self.Accent, start = self.AccentStart and sfmt("%06X", self.AccentStart), finish = self.AccentEnd and sfmt("%06X", self.AccentEnd) }
    -- the live choice is already in values; the others go per choice
    out.choices = {}
    for _, pg in ipairs(Choice.pages()) do
        local sets = {}
        for choice, set in pairs(pg.sets) do
            if choice ~= pg.active then
                local enc = {}
                for e, v in pairs(set) do
                    if e.flag then
                        local live = e.value
                        e.value = v
                        enc[e.flag] = encodeValue(e)
                        e.value = live
                    end
                end
                sets[choice] = enc
            end
        end
        out.choices[pg.choice.flag] = { active = pg.active, sets = sets }
    end
    return out
end

function Library:ApplyConfig(cfg)
    if type(cfg) ~= "table" then return false end
    for _, b in ipairs(Binds) do applyBind(b, false) end
    for i = #Binds, 1, -1 do Binds[i] = nil end
    -- pages with choices jump to the saved choice first, so values land on it
    local choiceCfg = type(cfg.choices) == "table" and cfg.choices or {}
    local choiceFlags = {}
    for _, pg in ipairs(Choice.pages()) do
        local c = pg.choice
        choiceFlags[c.flag] = true
        local saved = choiceCfg[c.flag]
        local active = (type(saved) == "table" and saved.active) or (cfg.values and cfg.values[c.flag])
        if active ~= nil and table.find(c.options, active) then
            Choice.switch(pg, active)
            c.value = active
            setFlag(c)
        end
        if type(saved) == "table" then pg.sets = {} end
    end
    for flag, v in pairs(cfg.values or {}) do
        local e = self.Items[flag]
        if e and not choiceFlags[flag] then
            if e.kind == "color" and type(v) == "table" then
                e:Set({ c = tonumber(v.c, 16) or e.value.c, a = v.a, rainbow = v.rainbow, pulse = v.pulse })
            else
                pcall(e.Set, e, v)
            end
        end
    end
    for _, b in ipairs(cfg.binds or {}) do
        local e = self.Items[b.flag]
        if e then
            Binds[#Binds + 1] = { item = e, key = b.key or 0, mode = b.mode or "Hold", show = b.show ~= false, value = b.value or 1, active = false, latched = false }
        end
    end
    -- the other choices: decode each saved value through Set on a scratch copy
    for _, pg in ipairs(Choice.pages()) do
        local saved = choiceCfg[pg.choice.flag]
        if type(saved) == "table" and type(saved.sets) == "table" then
            for choice, enc in pairs(saved.sets) do
                if choice ~= pg.active and table.find(pg.choice.options, choice) and type(enc) == "table" then
                    local set = {}
                    for _, e in ipairs(Choice.items(pg)) do
                        local v = e.flag and enc[e.flag]
                        if v ~= nil then
                            local live = e.value
                            e.value = Choice.copy(live)
                            if e.kind == "color" and type(v) == "table" then
                                pcall(e.Set, e, { c = tonumber(v.c, 16) or e.value.c, a = v.a, rainbow = v.rainbow, pulse = v.pulse }, true)
                            else
                                pcall(e.Set, e, v, true)
                            end
                            set[e] = e.value
                            e.value = live
                            setFlag(e)
                        else
                            set[e] = Choice.copy(e.initial)
                        end
                    end
                    pg.sets[choice] = set
                end
            end
        end
    end
    if cfg.accent and cfg.accent.preset then
        self:SetAccent(cfg.accent.preset, cfg.accent.start and tonumber(cfg.accent.start, 16), cfg.accent.finish and tonumber(cfg.accent.finish, 16))
    end
    return true
end

local function cfgPath(name) return Library.Folder .. "/configs/" .. name .. ".json" end

local function ensureFolders()
    pcall(function()
        if not isfolder(Library.Folder) then makefolder(Library.Folder) end
        if not isfolder(Library.Folder .. "/configs") then makefolder(Library.Folder .. "/configs") end
    end)
end

function Library:SaveConfig(name)
    name = tostring(name or "default"):gsub("[^%w%-_ ]", "")
    if name == "" then return false, "empty name" end
    ensureFolders()
    local ok, err = pcall(function() writefile(cfgPath(name), HttpService:JSONEncode(self:GetConfig())) end)
    return ok, err
end

function Library:LoadConfig(name)
    local ok, data = pcall(function() return readfile(cfgPath(name)) end)
    if not ok or not data then return false, "not found" end
    local ok2, cfg = pcall(function() return HttpService:JSONDecode(data) end)
    if not ok2 then return false, "bad json" end
    return self:ApplyConfig(cfg)
end

function Library:DeleteConfig(name)
    return pcall(function() delfile(cfgPath(name)) end)
end

function Library:ListConfigs()
    ensureFolders()
    local out = {}
    local ok, files = pcall(function() return listfiles(Library.Folder .. "/configs") end)
    if ok and files then
        for _, f in ipairs(files) do
            local n = tostring(f):match("([^/\\]+)%.json$")
            if n then out[#out + 1] = n end
        end
    end
    table.sort(out)
    return out
end

-- clipboard export: base64 JSON
function Library:ExportConfig()
    local s = HttpService:JSONEncode(self:GetConfig())
    local enc = base64encode and base64encode(s) or s
    if setclipboard then pcall(setclipboard, enc) end
    return enc
end

function Library:ImportConfig(s)
    if type(s) ~= "string" or s == "" then return false end
    local raw = s
    if base64decode and not s:match("^%s*{") then
        local ok, d = pcall(base64decode, s)
        if ok and d then raw = d end
    end
    local ok, cfg = pcall(function() return HttpService:JSONDecode(raw) end)
    if not ok then return false end
    return self:ApplyConfig(cfg)
end

---------------------------------------------------------------- keyboard: focus, search, popups

local function handleKeys()
    local f = UI.focus
    Library.Capturing = f ~= nil
    if f and f.kind == "bindkey" then
        if f.frame == Draw.frame then return end
        local target = f.item
        local function assign(vk)
            if target.kind == "keybind" then target:Set(vk) else target.draft.key = vk end
        end
        if keyPress(0x1B) then UI.focus = nil return end
        if keyPress(0x08) or keyPress(0x2E) then
            assign(0)
            UI.focus = nil
            return
        end
        -- first listening frame only syncs: keys already held then don't count as the new key
        local priming = f.primed ~= true
        f.primed = true
        for vk = 2, 254 do
            if vk ~= 0x1B and vk ~= 0x08 and vk ~= 0x2E and vk ~= 0x10 and vk ~= 0x11 and vk ~= 0x12 then
                if keyPress(vk) and not priming then
                    assign(vk)
                    UI.focus = nil
                    return
                end
            end
        end
        return
    end
    if f and (f.kind == "text" or f.kind == "search") then
        for _, ch in ipairs(typedChars()) do
            local e = f.item
            local cur = f.kind == "search" and UI.search or e.value
            if ch == "\27" then
                if f.kind == "search" then
                    UI.search = ""
                    e.searchOpen = false
                end
                UI.focus = nil
                return
            elseif ch == "\r" then
                UI.focus = nil
                if f.kind == "text" then fire(e, e.value, true) end
                return
            elseif ch == "\b" then
                cur = backspace(cur)
            elseif #cur < (e.maxLen or 63) then
                cur = cur .. ch
            end
            if f.kind == "search" then UI.search = cur else e.value = cur setFlag(e) fire(e, cur, false) end
        end
        return
    end
    -- escape closes the top popup
    if #UI.stack > 0 and keyPress(0x1B) then
        closePopup(UI.stack[#UI.stack])
    end
end

---------------------------------------------------------------- main loop

local lastStep = now()
local conn

local function frameStep()
    local t = now()
    local dt = clamp(t - lastStep, 0, 0.1)
    lastStep = t
    DT = dt
    TIME = TIME + dt
    if dt > 0 then FPS.v = FPS.v + (1 / dt - FPS.v) * min(1, dt * 2) end
    V3.update()
    pollInput()

    local win = Library.Windows[1]
    -- menu key
    local menuOpen = false
    for _, w in ipairs(Library.Windows) do
        if w.key ~= 0 and not Library.Capturing and keyPress(w.key) then w:Toggle() end
        if w.open then menuOpen = true end
    end
    -- ctrl+f opens the search
    if win and win.open and not Library.Capturing and keyDown(0x11) and keyPress(0x46) then
        win.searchOpen = true
        UI.focus = { kind = "search", item = win }
    end
    handleKeys()
    if UI.search ~= UI.lastSearch then
        UI.lastSearch = UI.search
        for _, w in ipairs(Library.Windows) do
            if w.searchOpen then Search.navigate(w) end
        end
    end
    processBinds()
    -- switching waits for the mouse button: the sheet moves the layout under the cursor, which
    -- would drag the very slider that switched it
    if V3.next ~= nil and not I.m1 then
        if V3.next ~= V3.want then V3.want, V3.placed, V3.ready = V3.next, false, false end
        V3.next = nil
    end
    -- in 3D the crosshair is the cursor, so first person stays locked
    if Library.FreeMouse then freeMouseSync(menuOpen and not V3.want) end
    if V3.want and win then
        if not win.open and win.openT <= 0 then
            V3.placed, V3.ready = false, false
        elseif win.open and not V3.placed then
            V3.place(win.x + win.w * 0.5, win.y + win.h * 0.5, max(8, (camZoom() or 0) + 1))
        end
    end

    -- which layer is under the mouse (popup rects are from last frame)
    local hd = -1
    for i = #UI.stack, 1, -1 do
        local r = UI.stack[i].rect
        if r and inRect(r[1], r[2], r[3], r[4]) then hd = UI.stack[i].depth break end
    end
    if hd < 0 then
        for _, w in ipairs(Library.Windows) do
            local r = w.rect
            if w.open and r and inRect(r[1], r[2], r[3], r[4]) then hd = 0 break end
        end
        if hd < 0 and Library.BindsList and win and win.open then hd = 0 end
    end
    UI.hoverDepth = hd
    UI.claimed = false
    UI.closedNow = {}
    -- a click outside closes the popups above the clicked layer
    if (I.m1p or I.m2p) and #UI.stack > 0 then
        for i = #UI.stack, 1, -1 do
            local p = UI.stack[i]
            if p.depth > max(hd, 0) and p.openedAt ~= Draw.frame then
                UI.closedNow[p.owner] = true
                closePopup(p)
            end
        end
    end
    -- any click drops text focus; the clicked field takes it back while drawing
    if I.m1p and UI.focus and (UI.focus.kind == "text" or UI.focus.kind == "search") then
        UI.focus = nil
    end
    -- a click while a keybind row listens cancels it (mouse 1 is never captured as a key)
    if I.m1p and UI.focus and UI.focus.kind == "bindkey" and UI.focus.item.kind == "keybind" and UI.focus.frame ~= Draw.frame then
        UI.focus = nil
    end
    -- the tooltip target is re-picked while drawing
    UI.tip = nil
    UI.hotSeen = false
    UI.wheelUsed = false

    drawBegin()
    Draw.alpha = 1
    Draw.clip = nil
    UI.depth = 0
    -- HUD pieces stay flat on the screen and use the real cursor
    local sheetX, sheetY = I.mx, I.my
    I.mx, I.my = I.rx, I.ry
    if Library.BindsList then drawBindsList() end
    if Library.Watermark then drawWatermark() end
    for _, ov in ipairs(Library.overlays) do
        local ok, err = pcall(ov.fn, Painter)
        if not ok and not ov.warned then
            ov.warned = true
            warn("[astral] overlay error: " .. tostring(err))
        end
    end
    I.mx, I.my = sheetX, sheetY
    Draw.v3 = V3.want and V3.ready
    for _, w in ipairs(Library.Windows) do w:render() end
    if not win or not win.open then closeFrom(1) end
    -- popups, in opening order; each may open a deeper one
    local i = 1
    while i <= #UI.stack do
        local p = UI.stack[i]
        local owner = p.owner
        if owner._frame ~= nil and owner._frame < Draw.frame - 1 then
            closePopup(p)
        else
            UI.depth = p.depth
            Draw.alpha = 1
            Draw.clip = nil
            drawPopup(p)
            i = i + 1
        end
    end
    UI.depth = 0
    Draw.alpha = 1
    if not UI.hotSeen then UI.hot = nil end
    if UI.hot then drawTooltip() end
    Draw.v3 = false
    if V3.want and V3.ready and menuOpen and (camZoom() or 9) < 1 then
        circle(I.rx, I.ry, 3, 0x000000, 0.5)
        circle(I.rx, I.ry, 2, P.accent, 1)
    end
    drawEnd()
    if not UI.wheelUsed then wheelLeave() end
    if I.m1r then UI.active = nil end
end

local function step()
    if Library.Unloaded then
        if Draw.clean and Draw.clean() then
            Draw.clean = nil
            -- never from inside the event itself
            task.spawn(function() task.wait(0.1) pcall(function() conn:Disconnect() end) end)
        end
        return
    end
    local ok, err = pcall(frameStep)
    if not ok then
        Draw.v3 = false
        Library.errors = (Library.errors or 0) + 1
        if Library.errors <= 3 then warn("[astral] frame error: " .. tostring(err)) end
    end
end

function Library:Unload()
    if self.Unloaded then return end
    self.Unloaded = true
    for _, b in ipairs(Binds) do pcall(applyBind, b, false) end
    wheelLeave()
    if FM.out > 0 and mousescroll then pcall(mousescroll, FM.out) FM.out = 0 end
    destroyDrawings()
    if _G.AstralLib == self then _G.AstralLib = nil end
end

-- replace a previous copy (re-execution)
if _G.AstralLib and _G.AstralLib.Unload then pcall(function() _G.AstralLib:Unload() end) end
conn = RunService.RenderStepped:Connect(step)
_G.AstralLib = Library
return Library
