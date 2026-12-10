param(
    [Parameter(Mandatory = $true)][string]$Out,
    [string]$Astral = '',
    [string]$Preview = ''
)
# Bakes astral_lib's glyphs and icons into a Lua table literal.
#
# Glyphs: Inter SemiBold / Bold, read from the remake's fonts\inter.h (SIL OFL).
# The remake renders them with ImGui 1.92 + FreeType at "ImGui px" sizes, where
# px = (ascender - descender) * scale, so 15px is a 12.4px em. Inter ships without
# hinting instructions, which makes FreeType run its autohinter: horizontal font
# lines (baseline, x-height, cap height, ascender, descender) snap to whole pixels
# and everything else is stretched between them. Advances are rounded (PixelSnapH).
# This script does the same with a small TrueType reader and an exact-area
# rasterizer, so no compiler or installed font is needed.
#
# Icons: the remake's signed distance shapes at 100% scale.
$ErrorActionPreference = 'Stop'
if (-not $Astral) { $Astral = Join-Path $PSScriptRoot '..\..\Astral-Remake-main' }

$hdr = Join-Path $Astral 'menu\src\astral\fonts\inter.h'
if (-not (Test-Path $hdr)) { throw "inter.h not found: $hdr" }
$text = [IO.File]::ReadAllText($hdr)

function Get-FontBytes([string]$name) {
    $m = [regex]::Match($text, "static const unsigned char $name\[\] = \{([^}]*)\};")
    if (-not $m.Success) { throw "array $name not found" }
    $hex = [regex]::Matches($m.Groups[1].Value, '0x([0-9a-fA-F]{2})')
    $bytes = New-Object byte[] $hex.Count
    for ($i = 0; $i -lt $hex.Count; $i++) { $bytes[$i] = [Convert]::ToByte($hex[$i].Groups[1].Value, 16) }
    return , $bytes
}

$semi = Get-FontBytes 'kInterSemiBold'
$bold = Get-FontBytes 'kInterBold'

Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System;
using System.Text;
using System.Collections.Generic;

public class TtFont {
    byte[] f;
    Dictionary<string, int> tables = new Dictionary<string, int>();
    public int Upem, Asc, Desc, NumHMetrics, LocFormat, Hmtx, Loca, Glyf;
    Dictionary<int, int> cmap = new Dictionary<int, int>();

    int U16(int o) { return (f[o] << 8) | f[o + 1]; }
    int S16(int o) { int v = U16(o); return v >= 32768 ? v - 65536 : v; }
    int U32(int o) { return (f[o] << 24) | (f[o + 1] << 16) | (f[o + 2] << 8) | f[o + 3]; }

    public TtFont(byte[] data) {
        f = data;
        int n = U16(4);
        for (int i = 0; i < n; i++) {
            int r = 12 + i * 16;
            tables[Encoding.ASCII.GetString(f, r, 4)] = U32(r + 8);
        }
        int head = tables["head"], hhea = tables["hhea"];
        Upem = U16(head + 18);
        LocFormat = S16(head + 50);
        Asc = S16(hhea + 4);
        Desc = S16(hhea + 6);
        NumHMetrics = U16(hhea + 34);
        Hmtx = tables["hmtx"]; Loca = tables["loca"]; Glyf = tables["glyf"];
        ReadCmap();
    }

    void ReadCmap() {
        int t = tables["cmap"];
        int n = U16(t + 2);
        int best = -1;
        for (int i = 0; i < n; i++) {
            int r = t + 4 + i * 8;
            int pid = U16(r), eid = U16(r + 2), off = U32(r + 4);
            if (pid == 3 && eid == 1 && U16(t + off) == 4) best = t + off;
        }
        if (best < 0) throw new Exception("no cmap format 4");
        int segX2 = U16(best + 6);
        int ends = best + 14, starts = ends + segX2 + 2, deltas = starts + segX2, ranges = deltas + segX2;
        for (int s = 0; s < segX2 / 2; s++) {
            int end = U16(ends + s * 2), start = U16(starts + s * 2), delta = S16(deltas + s * 2), ro = U16(ranges + s * 2);
            for (int c = start; c <= end && c != 0xFFFF; c++) {
                int g;
                if (ro == 0) g = (c + delta) & 0xFFFF;
                else {
                    int gi = U16(ranges + s * 2 + ro + (c - start) * 2);
                    g = gi == 0 ? 0 : (gi + delta) & 0xFFFF;
                }
                if (c <= 0x2FF) cmap[c] = g;
            }
        }
    }

    public int GlyphOf(int code) { int g; return cmap.TryGetValue(code, out g) ? g : 0; }
    public int Advance(int g) { return U16(Hmtx + 4 * Math.Min(g, NumHMetrics - 1)); }

    int GlyphOffset(int g, out int len) {
        int a, b;
        if (LocFormat == 0) { a = U16(Loca + g * 2) * 2; b = U16(Loca + g * 2 + 2) * 2; }
        else { a = U32(Loca + g * 4); b = U32(Loca + g * 4 + 4); }
        len = b - a;
        return Glyf + a;
    }

    // contours of (x, y, onCurve) in font units
    public List<List<double[]>> Contours(int g) {
        var res = new List<List<double[]>>();
        AddGlyph(g, res, 1, 0, 0, 1, 0, 0, 0);
        return res;
    }

    void AddGlyph(int g, List<List<double[]>> res, double a, double b, double c, double d, double dx, double dy, int depth) {
        int len;
        int o = GlyphOffset(g, out len);
        if (len == 0 || depth > 8) return;
        int nc = S16(o);
        if (nc >= 0) {
            int[] endPts = new int[nc];
            for (int i = 0; i < nc; i++) endPts[i] = U16(o + 10 + i * 2);
            int np = nc > 0 ? endPts[nc - 1] + 1 : 0;
            int p = o + 10 + nc * 2;
            int il = U16(p); p += 2 + il;
            byte[] flags = new byte[np];
            for (int i = 0; i < np; ) {
                byte fl = f[p++];
                flags[i++] = fl;
                if ((fl & 8) != 0) { int rep = f[p++]; for (int k = 0; k < rep && i < np; k++) flags[i++] = fl; }
            }
            int[] xs = new int[np], ys = new int[np];
            int v = 0;
            for (int i = 0; i < np; i++) {
                byte fl = flags[i];
                if ((fl & 2) != 0) { int dv = f[p++]; v += (fl & 16) != 0 ? dv : -dv; }
                else if ((fl & 16) == 0) { v += S16(p); p += 2; }
                xs[i] = v;
            }
            v = 0;
            for (int i = 0; i < np; i++) {
                byte fl = flags[i];
                if ((fl & 4) != 0) { int dv = f[p++]; v += (fl & 32) != 0 ? dv : -dv; }
                else if ((fl & 32) == 0) { v += S16(p); p += 2; }
                ys[i] = v;
            }
            int s = 0;
            for (int ci = 0; ci < nc; ci++) {
                var ct = new List<double[]>();
                for (int i = s; i <= endPts[ci]; i++)
                    ct.Add(new double[] { a * xs[i] + c * ys[i] + dx, b * xs[i] + d * ys[i] + dy, (flags[i] & 1) });
                res.Add(ct);
                s = endPts[ci] + 1;
            }
        } else {
            int p = o + 10;
            while (true) {
                int fl = U16(p), gi = U16(p + 2); p += 4;
                double e, ff;
                if ((fl & 1) != 0) { e = S16(p); ff = S16(p + 2); p += 4; }
                else { e = (sbyte)f[p]; ff = (sbyte)f[p + 1]; p += 2; }
                double ca = 1, cb = 0, cc = 0, cd = 1;
                if ((fl & 8) != 0) { ca = cd = S16(p) / 16384.0; p += 2; }
                else if ((fl & 0x40) != 0) { ca = S16(p) / 16384.0; cd = S16(p + 2) / 16384.0; p += 4; }
                else if ((fl & 0x80) != 0) { ca = S16(p) / 16384.0; cb = S16(p + 2) / 16384.0; cc = S16(p + 4) / 16384.0; cd = S16(p + 6) / 16384.0; p += 8; }
                if ((fl & 2) == 0) { e = 0; ff = 0; }
                // child transform, then the parent's
                double na = a * ca + c * cb, nb = b * ca + d * cb, nc2 = a * cc + c * cd, nd = b * cc + d * cd;
                double ndx = a * e + c * ff + dx, ndy = b * e + d * ff + dy;
                AddGlyph(gi, res, na, nb, nc2, nd, ndx, ndy, depth + 1);
                if ((fl & 0x20) == 0) break;
            }
        }
    }

    public double[] Bounds(int g) {
        double x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9;
        foreach (var ct in Contours(g)) foreach (var pt in ct) {
            x0 = Math.Min(x0, pt[0]); x1 = Math.Max(x1, pt[0]); y0 = Math.Min(y0, pt[1]); y1 = Math.Max(y1, pt[1]);
        }
        return new double[] { x0, y0, x1, y1 };
    }
}

public static class AstralBake {
    public class Glyph { public int code, adv, x0, y0, w, h; public byte[] a; }
    public class Baked { public int ascent, descent, capTop, capBase; public double px; public Dictionary<int, Glyph> glyphs = new Dictionary<int, Glyph>(); }

    // exact area coverage accumulation (signed area per cell, prefix-summed per row)
    class Raster {
        public int W, H; public double[] acc;
        public Raster(int w, int h) { W = w; H = h; acc = new double[w * h + 4]; }
        public void Line(double x0, double y0, double x1, double y1) {
            if (y0 == y1) return;
            double dir = 1;
            if (y0 > y1) { dir = -1; double t = x0; x0 = x1; x1 = t; t = y0; y0 = y1; y1 = t; }
            double dxdy = (x1 - x0) / (y1 - y0);
            double x = x0;
            if (y0 < 0) { x -= y0 * dxdy; y0 = 0; }
            if (y1 > H) y1 = H;
            if (y0 >= y1) return;
            int ys = (int)Math.Floor(y0), ye = (int)Math.Ceiling(y1);
            for (int y = ys; y < ye; y++) {
                int ls = y * W;
                double dy = Math.Min(y + 1, y1) - Math.Max(y, y0);
                double xn = x + dxdy * dy;
                double d = dy * dir;
                double xa = Math.Min(x, xn), xb = Math.Max(x, xn);
                double xaf = Math.Floor(xa); int xai = (int)xaf;
                double xbc = Math.Ceiling(xb); int xbi = (int)xbc;
                if (xai < 0 || xbi + 1 >= W) { x = xn; continue; }
                if (xbi <= xai + 1) {
                    double xmf = 0.5 * (x + xn) - xaf;
                    acc[ls + xai] += d - d * xmf;
                    acc[ls + xai + 1] += d * xmf;
                } else {
                    double s = 1.0 / (xb - xa);
                    double x0f = xa - xaf;
                    double a0 = 0.5 * s * (1 - x0f) * (1 - x0f);
                    double x1f = xb - xbc + 1;
                    double am = 0.5 * s * x1f * x1f;
                    acc[ls + xai] += d * a0;
                    if (xbi == xai + 2) acc[ls + xai + 1] += d * (1 - a0 - am);
                    else {
                        double a1 = s * (1.5 - x0f);
                        acc[ls + xai + 1] += d * (a1 - a0);
                        for (int xi = xai + 2; xi < xbi - 1; xi++) acc[ls + xi] += d * s;
                        double a2 = a1 + (xbi - xai - 3) * s;
                        acc[ls + xbi - 1] += d * (1 - a2 - am);
                    }
                    acc[ls + xbi] += d * am;
                }
                x = xn;
            }
        }
        public void Quad(double x0, double y0, double cx, double cy, double x1, double y1) {
            double ddx = x0 - 2 * cx + x1, ddy = y0 - 2 * cy + y1;
            double dev = Math.Sqrt(ddx * ddx + ddy * ddy);
            int n = Math.Max(1, Math.Min(24, (int)Math.Ceiling(Math.Sqrt(dev * 4))));
            double px = x0, py = y0;
            for (int i = 1; i <= n; i++) {
                double t = (double)i / n, u = 1 - t;
                double qx = u * u * x0 + 2 * u * t * cx + t * t * x1, qy = u * u * y0 + 2 * u * t * cy + t * t * y1;
                Line(px, py, qx, qy);
                px = qx; py = qy;
            }
        }
        public byte[] Coverage() {
            var o = new byte[W * H];
            for (int y = 0; y < H; y++) {
                double s = 0;
                for (int x = 0; x < W; x++) {
                    s += acc[y * W + x];
                    double v = Math.Min(Math.Abs(s), 1.0);
                    o[y * W + x] = (byte)(v * 255 + 0.5);
                }
            }
            return o;
        }
    }

    // piecewise vertical map: font unit y -> pixels above the baseline
    class VMap {
        public double[] fu, px;
        public double Map(double y) {
            if (y <= fu[0]) return px[0] + (y - fu[0]) * (px[1] - px[0]) / (fu[1] - fu[0]);
            for (int i = 0; i < fu.Length - 1; i++)
                if (y <= fu[i + 1]) {
                    if (fu[i + 1] == fu[i]) return px[i];
                    return px[i] + (y - fu[i]) * (px[i + 1] - px[i]) / (fu[i + 1] - fu[i]);
                }
            int n = fu.Length - 1;
            return px[n] + (y - fu[n]) * (px[n] - px[n - 1]) / (fu[n] - fu[n - 1]);
        }
    }

    // Horizontal stem snapping, the part of the autohinter that keeps vertical stems
    // crisp: an edge with ink on its right (moving up) pairs with the nearest edge
    // that has ink on its left (moving down); the pair becomes a stem whose width is
    // rounded and whose edges land on pixel boundaries. Other points are stretched
    // linearly between the snapped edges.
    class XMap {
        public List<double> fu = new List<double>(), px = new List<double>();
        public double scale;
        public double Map(double x) {
            int n = fu.Count;
            if (n == 0) return x * scale;
            if (x <= fu[0]) return px[0] + (x - fu[0]) * scale;
            if (x >= fu[n - 1]) return px[n - 1] + (x - fu[n - 1]) * scale;
            for (int i = 0; i < n - 1; i++)
                if (x <= fu[i + 1]) {
                    if (fu[i + 1] == fu[i]) return px[i];
                    return px[i] + (x - fu[i]) * (px[i + 1] - px[i]) / (fu[i + 1] - fu[i]);
                }
            return x * scale;
        }
    }

    static XMap StemMap(List<List<double[]>> cts, double scale, int upem) {
        var left = new List<double>(); var right = new List<double>();
        double minLen = 0.06 * upem;
        foreach (var ct in cts) {
            int n = ct.Count;
            for (int i = 0; i < n; i++) {
                var p = ct[i]; var q = ct[(i + 1) % n];
                if (p[2] != 0 && q[2] != 0) {
                    double dx = q[0] - p[0], dy = q[1] - p[1];
                    if (Math.Abs(dy) >= minLen && Math.Abs(dx) <= 0.03 * Math.Abs(dy)) {
                        double x = (p[0] + q[0]) / 2;
                        if (dy > 0) left.Add(x); else right.Add(x);
                    }
                }
                if (p[2] != 0) {
                    var a = ct[(i + n - 1) % n]; var b = ct[(i + 1) % n];
                    if (a[2] == 0 && b[2] == 0 && Math.Abs(a[0] - p[0]) <= 2 && Math.Abs(b[0] - p[0]) <= 2 && Math.Abs(b[1] - a[1]) >= minLen * 0.5) {
                        if (b[1] > a[1]) left.Add(p[0]); else right.Add(p[0]);
                    }
                }
            }
        }
        var m = new XMap { scale = scale };
        var used = new HashSet<int>();
        var anchors = new List<double[]>();
        double maxStem = 0.22 * upem;
        left.Sort();
        foreach (double L in left) {
            int best = -1; double bd = maxStem;
            for (int j = 0; j < right.Count; j++) {
                if (used.Contains(j)) continue;
                double d = right[j] - L;
                if (d > 0 && d < bd) { bd = d; best = j; }
            }
            if (best < 0) continue;
            used.Add(best);
            // the width stays fractional (measured on the remake's captures: a 1.6px
            // stem renders as one full and one partial column), only its position snaps
            double w = bd * scale;
            double rw = Math.Max(1, w);
            // either the left or the right edge lands on a pixel boundary, whichever moves less
            double ol = L * scale;
            double c1 = Math.Round(ol), c2 = Math.Round(ol + w) - rw;
            double nl = Math.Abs(c1 - ol) <= Math.Abs(c2 - ol) ? c1 : c2;
            anchors.Add(new double[] { L, nl });
            anchors.Add(new double[] { right[best], nl + rw });
        }
        anchors.Sort((a, b) => a[0].CompareTo(b[0]));
        double lastPx = -1e9, lastFu = -1e9;
        foreach (var a in anchors) {
            if (a[0] == lastFu) continue;
            if (a[1] < lastPx) continue;
            m.fu.Add(a[0]); m.px.Add(a[1]);
            lastFu = a[0]; lastPx = a[1];
        }
        return m;
    }

    public static Baked Bake(TtFont t, double imguiPx, int[] codes) {
        double scale = imguiPx / (t.Asc - t.Desc);
        // blue zones from reference glyphs: flat edge and its overshoot
        Func<char, double[]> B = ch => t.Bounds(t.GlyphOf(ch));
        double xh = B('x')[3], xhOver = B('o')[3];
        double cap = B('H')[3], capOver = B('O')[3];
        double asc = B('h')[3], ascOver = Math.Max(asc, B('d')[3]);
        double desc = B('p')[1], descOver = Math.Min(desc, B('g')[1]);
        double baseOver = B('o')[1];
        double rx = Math.Round(xh * scale), rc = Math.Round(cap * scale), ra = Math.Round(asc * scale), rd = Math.Round(desc * scale);
        // overshoots under half a pixel are flattened onto the zone, like the autohinter does
        Func<double, double, double, double> Over = (edge, over, rounded) => Math.Abs(over - edge) * scale < 0.5 ? rounded : rounded + Math.Round((over - edge) * scale);
        var vm = new VMap();
        var fuL = new List<double>(); var pxL = new List<double>();
        Action<double, double> P = (a, b) => { fuL.Add(a); pxL.Add(b); };
        P(descOver, Over(desc, descOver, rd)); P(desc, rd);
        P(baseOver, Over(0, baseOver, 0)); P(0, 0);
        P(xh, rx); P(xhOver, Over(xh, xhOver, rx));
        P(cap, rc); P(capOver, Over(cap, capOver, rc));
        P(asc, ra); P(ascOver, Over(asc, ascOver, ra));
        // keep the list sorted (zones never cross in Inter, but be safe)
        var idx = new List<int>(); for (int i = 0; i < fuL.Count; i++) idx.Add(i);
        idx.Sort((i, j) => fuL[i].CompareTo(fuL[j]));
        vm.fu = new double[idx.Count]; vm.px = new double[idx.Count];
        for (int i = 0; i < idx.Count; i++) { vm.fu[i] = fuL[idx[i]]; vm.px[i] = pxL[idx[i]]; }

        int ascentPx = (int)Math.Ceiling(t.Asc * scale), descentPx = (int)Math.Ceiling(-t.Desc * scale);
        var res = new Baked { px = imguiPx, ascent = ascentPx, descent = descentPx, capTop = ascentPx - (int)rc, capBase = ascentPx };
        foreach (int code in codes) {
            int g = t.GlyphOf(code);
            if (g == 0 && code != 32) continue;
            var gl = new Glyph { code = code, adv = (int)Math.Round(t.Advance(g) * scale), a = new byte[0] };
            var cts = t.Contours(g);
            if (cts.Count > 0) {
                // map to pixel space: x right, y down from the ascent line
                var pc = new List<List<double[]>>();
                var xm = StemMap(cts, scale, t.Upem);
                double minx = 1e9, maxx = -1e9, miny = 1e9, maxy = -1e9;
                foreach (var ct in cts) {
                    var l = new List<double[]>();
                    foreach (var pt in ct) {
                        double X = xm.Map(pt[0]), Y = ascentPx - vm.Map(pt[1]);
                        l.Add(new double[] { X, Y, pt[2] });
                        minx = Math.Min(minx, X); maxx = Math.Max(maxx, X); miny = Math.Min(miny, Y); maxy = Math.Max(maxy, Y);
                    }
                    pc.Add(l);
                }
                int bx = (int)Math.Floor(minx) - 1, by = (int)Math.Floor(miny) - 1;
                int bw = (int)Math.Ceiling(maxx) - bx + 2, bh = (int)Math.Ceiling(maxy) - by + 2;
                var r = new Raster(bw + 2, bh);
                foreach (var ct in pc) {
                    int n = ct.Count;
                    if (n < 2) continue;
                    // start on an on-curve point (or the midpoint of two off-curve ones)
                    int st = -1;
                    for (int i = 0; i < n; i++) if (ct[i][2] != 0) { st = i; break; }
                    double sx, sy;
                    if (st < 0) { sx = (ct[0][0] + ct[1][0]) / 2; sy = (ct[0][1] + ct[1][1]) / 2; st = 0; }
                    else { sx = ct[st][0]; sy = ct[st][1]; }
                    sx -= bx; sy -= by;
                    double cx = sx, cy = sy; bool haveCtl = false; double qx = 0, qy = 0;
                    for (int k = 1; k <= n; k++) {
                        var pt = ct[(st + k) % n];
                        double x = pt[0] - bx, y = pt[1] - by;
                        if (pt[2] != 0) {
                            if (haveCtl) r.Quad(cx, cy, qx, qy, x, y); else r.Line(cx, cy, x, y);
                            cx = x; cy = y; haveCtl = false;
                        } else {
                            if (haveCtl) {
                                double mx = (qx + x) / 2, my = (qy + y) / 2;
                                r.Quad(cx, cy, qx, qy, mx, my);
                                cx = mx; cy = my;
                            }
                            qx = x; qy = y; haveCtl = true;
                        }
                    }
                    if (haveCtl) r.Quad(cx, cy, qx, qy, sx, sy); else r.Line(cx, cy, sx, sy);
                }
                var cov = r.Coverage();
                // crop to the inked box
                int x0 = r.W, x1 = -1, y0 = r.H, y1 = -1;
                for (int y = 0; y < r.H; y++) for (int x = 0; x < r.W; x++) if (cov[y * r.W + x] > 0) {
                    if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y;
                }
                if (x1 >= 0) {
                    gl.x0 = bx + x0; gl.y0 = by + y0; gl.w = x1 - x0 + 1; gl.h = y1 - y0 + 1;
                    gl.a = new byte[gl.w * gl.h];
                    for (int y = 0; y < gl.h; y++) for (int x = 0; x < gl.w; x++) gl.a[y * gl.w + x] = cov[(y0 + y) * r.W + x0 + x];
                }
            }
            res.glyphs[code] = gl;
        }
        return res;
    }

    public static string ToLua(string key, Baked b) {
        var sb = new StringBuilder();
        sb.Append("    ").Append(key).Append(" = { px = ").Append(b.px).Append(", ascent = ").Append(b.ascent).Append(", descent = ").Append(b.descent)
          .Append(", cap_top = ").Append(b.capTop).Append(", cap_base = ").Append(b.capBase).Append(", data = \"");
        foreach (var g in b.glyphs.Values) {
            sb.Append(g.code).Append(',').Append(g.adv).Append(',').Append(g.x0).Append(',').Append(g.y0).Append(',').Append(g.w).Append(',').Append(g.h).Append(',');
            foreach (byte v in g.a) sb.Append(v.ToString("x2"));
            sb.Append(';');
        }
        sb.Append("\" },\n");
        return sb.ToString();
    }

    // ---- signed distance icons (design pixels, origin top-left of the design box) ----
    static double Len(double x, double y) { return Math.Sqrt(x * x + y * y); }
    static double Circle(double px, double py, double cx, double cy, double r) { return Len(px - cx, py - cy) - r; }
    static double Ring(double px, double py, double cx, double cy, double r, double ht) { return Math.Abs(Len(px - cx, py - cy) - r) - ht; }
    static double Box(double px, double py, double cx, double cy, double hx, double hy, double rd) {
        double dx = Math.Abs(px - cx) - hx + rd, dy = Math.Abs(py - cy) - hy + rd;
        double ox = Math.Max(dx, 0), oy = Math.Max(dy, 0);
        return Math.Sqrt(ox * ox + oy * oy) + Math.Min(Math.Max(dx, dy), 0) - rd;
    }
    static double Seg(double px, double py, double ax, double ay, double bx, double by, double r) {
        double pax = px - ax, pay = py - ay, bax = bx - ax, bay = by - ay;
        double h = Math.Min(Math.Max((pax * bax + pay * bay) / (bax * bax + bay * bay), 0), 1);
        return Len(pax - bax * h, pay - bay * h) - r;
    }
    static double Vesica(double px, double py, double r, double d) {
        px = Math.Abs(px); py = Math.Abs(py);
        double b = Math.Sqrt(r * r - d * d);
        return ((py - b) * d > px * b) ? Len(px, py - b) : Len(px + d, py) - r;
    }
    static double U(double a, double b) { return Math.Min(a, b); }
    static double Cut(double a, double b) { return Math.Max(a, -b); }
    static double Gear(double px, double py, double cx, double body, double tc, double thx, double thy, double hole) {
        double qx = px - cx, qy = py - cx, r = Len(qx, qy);
        double sector = 6.28318530718 / 6.0, a = Math.Atan2(qy, qx);
        double local = a - sector * Math.Round(a / sector, MidpointRounding.AwayFromZero);
        double tx = r * Math.Cos(local), ty = r * Math.Sin(local);
        double tooth = Box(tx, ty, tc, 0, thx, thy, 0.7);
        return Cut(U(r - body, tooth), r - hole);
    }

    static double Sdf(string icon, double x, double y) {
        switch (icon) {
        case "mouse": {
            double body = Box(x, y, 6, 8.5, 6, 8.5, 5.6);
            double split = Box(x, y, 6, 3.3, 0.65, 3.7, 0);
            double waist = Box(x, y, 6, 7, 6.5, 0.65, 0);
            return Cut(body, U(split, waist));
        }
        case "crosshair": {
            double d = Ring(x, y, 8.5, 8.5, 5.75, 1.15);
            d = U(d, Seg(x, y, 8.5, 0.8, 8.5, 5.0, 1));
            d = U(d, Seg(x, y, 8.5, 12, 8.5, 16.2, 1));
            d = U(d, Seg(x, y, 0.8, 8.5, 5.0, 8.5, 1));
            d = U(d, Seg(x, y, 12, 8.5, 16.2, 8.5, 1));
            return U(d, Circle(x, y, 8.5, 8.5, 1.2));
        }
        case "eye": {
            double outer = Vesica(y - 7.5, x - 10, 9.254, 3.154) - 0.9;
            double iris = Cut(outer, Circle(x, y, 10, 7.5, 4.6));
            double pupil = Cut(Circle(x, y, 10, 7.5, 3.1), Box(x, y, 8.3, 5.8, 1.7, 1.7, 0));
            return U(iris, pupil);
        }
        case "palette": {
            double holes = Circle(x, y, 13.4, 13.1, 2.85);
            holes = U(holes, Circle(x, y, 4.8, 9.6, 1.5));
            holes = U(holes, Circle(x, y, 5.5, 5.4, 1.5));
            holes = U(holes, Circle(x, y, 9.4, 3.6, 1.5));
            holes = U(holes, Circle(x, y, 13.2, 5.4, 1.5));
            return Cut(Circle(x, y, 9, 9, 8.7), holes);
        }
        case "gear": return Gear(x, y, 9, 6, 6.9, 2.05, 2.45, 2.45);
        case "gear_small": return Gear(x, y, 8, 5.3, 6.1, 1.85, 2.15, 2.15);
        case "list": {
            double d = 1e9;
            foreach (double yy in new double[] { 1.9, 6.5, 11.1 }) {
                d = U(d, Box(x, y, 1.5, yy, 1.45, 1.45, 0.45));
                d = U(d, Box(x, y, 10.3, yy, 5.7, 1.05, 0.5));
            }
            return d;
        }
        case "code": {
            double d = Seg(x, y, 6.2, 3, 1.5, 8, 1);
            d = U(d, Seg(x, y, 1.5, 8, 6.2, 13, 1));
            d = U(d, Seg(x, y, 14.8, 3, 19.5, 8, 1));
            d = U(d, Seg(x, y, 19.5, 8, 14.8, 13, 1));
            return U(d, Seg(x, y, 12.3, 1, 8.7, 15, 0.95));
        }
        case "search": {
            double ring = Ring(x, y, 9.6, 6.4, 4.85, 1.05);
            return U(ring, Seg(x, y, 6.2, 9.8, 1.7, 14.3, 1.25));
        }
        }
        return 1e9;
    }

    public static string Icon(string name, double dw, double dh) {
        int w = (int)Math.Ceiling(dw) + 2, h = (int)Math.Ceiling(dh) + 2;
        double ox = (w - dw) * 0.5, oy = (h - dh) * 0.5;
        var sb = new StringBuilder();
        sb.Append("    ").Append(name).Append(" = { w = ").Append(w).Append(", h = ").Append(h).Append(", data = \"");
        for (int y = 0; y < h; y++)
            for (int x = 0; x < w; x++) {
                double cov = Math.Min(Math.Max(0.5 - Sdf(name, x + 0.5 - ox, y + 0.5 - oy), 0), 1);
                sb.Append(((int)(cov * 255 + 0.5)).ToString("x2"));
            }
        sb.Append("\" },\n");
        return sb.ToString();
    }

    // text preview on a solid background, zoomed with nearest neighbour
    public static void Preview(string path, Baked[] fonts, string[] lines, int[] which, int bg, int fg, int zoom) {
        int W = 200, Hh = 0;
        foreach (int k in which) Hh += fonts[k].ascent + fonts[k].descent + 4;
        var bmp = new System.Drawing.Bitmap(W * zoom, (Hh + 8) * zoom);
        int br = (bg >> 16) & 255, bgc = (bg >> 8) & 255, bb = bg & 255;
        int fr = (fg >> 16) & 255, fgc = (fg >> 8) & 255, fb = fg & 255;
        var px = new int[W, Hh + 8];
        int pen_y = 4;
        for (int i = 0; i < lines.Length; i++) {
            var f = fonts[which[i]];
            int pen = 4;
            foreach (char ch in lines[i]) {
                Glyph g; if (!f.glyphs.TryGetValue(ch, out g)) continue;
                for (int y = 0; y < g.h; y++) for (int x = 0; x < g.w; x++) {
                    int X = pen + g.x0 + x, Y = pen_y + g.y0 + y;
                    if (X >= 0 && X < W && Y >= 0 && Y < Hh + 8) px[X, Y] = Math.Min(255, px[X, Y] + g.a[y * g.w + x]);
                }
                pen += g.adv;
            }
            pen_y += f.ascent + f.descent + 4;
        }
        for (int y = 0; y < Hh + 8; y++) for (int x = 0; x < W; x++) {
            double a = px[x, y] / 255.0;
            var c = System.Drawing.Color.FromArgb((int)(br + (fr - br) * a), (int)(bgc + (fgc - bgc) * a), (int)(bb + (fb - bb) * a));
            for (int zy = 0; zy < zoom; zy++) for (int zx = 0; zx < zoom; zx++) bmp.SetPixel(x * zoom + zx, y * zoom + zy, c);
        }
        bmp.Save(path, System.Drawing.Imaging.ImageFormat.Png);
    }
}
'@

$fSemi = New-Object TtFont (, $semi)
$fBold = New-Object TtFont (, $bold)

$codes = New-Object System.Collections.Generic.List[int]
32..126 | ForEach-Object { $codes.Add($_) }
0xA0..0xFF | ForEach-Object { $codes.Add($_) }
$codesArr = $codes.ToArray()

$specs = @(
    @('regular', $fSemi, 15),
    @('bold', $fBold, 15),
    @('header', $fBold, 18),
    @('tiny', $fBold, 10)
)
$baked = @()
$sb = New-Object System.Text.StringBuilder
[void]$sb.Append("{`n  fonts = {`n")
foreach ($s in $specs) {
    $b = [AstralBake]::Bake($s[1], $s[2], $codesArr)
    Write-Host ("{0}: px {1} ascent {2} descent {3} cap {4}..{5} glyphs {6}" -f $s[0], $s[2], $b.ascent, $b.descent, $b.capTop, $b.capBase, $b.glyphs.Count)
    $baked += $b
    [void]$sb.Append([AstralBake]::ToLua($s[0], $b))
}
[void]$sb.Append("  },`n  icons = {`n")
$icons = @(
    @('mouse', 12, 17), @('crosshair', 17, 17), @('eye', 20, 15), @('palette', 18, 18), @('gear', 18, 18),
    @('list', 16, 13), @('code', 21, 16), @('search', 16, 16), @('gear_small', 16, 16)
)
foreach ($i in $icons) { [void]$sb.Append([AstralBake]::Icon($i[0], $i[1], $i[2])) }
[void]$sb.Append("  },`n}`n")
[IO.File]::WriteAllText($Out, $sb.ToString())
"baked -> $Out ($((Get-Item $Out).Length) bytes)"

if ($Preview) {
    [AstralBake]::Preview($Preview, $baked, @('Bunny hop', 'Easy strafe', 'Movement'), @(0, 0, 2), 0x252935, 0xFFFFFF, 4)
    "preview -> $Preview"
}
