param(
    [Parameter(Mandatory = $true)][string]$Out,
    [string]$Loader = ''
)
# Bakes the cs2-loader art and fonts into a Lua table.
#   glyphs: Inter from embedded_fonts.h, rasterized by DirectWrite with the same settings as gfx\font.cpp
#   hero:   the status background with the tint, desaturation and gradient from App::screenStatus applied
$ErrorActionPreference = 'Stop'
if (-not $Loader) { $Loader = Join-Path $PSScriptRoot '..\..\astral-loader\cs2-loader' }
$app = Join-Path $Loader 'src\app'

Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

public static class LoaderBake {
    public static byte[] Array(string path, string name) {
        string t = File.ReadAllText(path);
        int i = t.IndexOf(name + "[]");
        if (i < 0) throw new Exception("array " + name + " not found");
        int a = t.IndexOf('{', i) + 1, b = t.IndexOf('}', a);
        var res = new List<byte>();
        foreach (string s in t.Substring(a, b - a).Split(',')) {
            string v = s.Trim();
            if (v.Length == 0) continue;
            res.Add(v.StartsWith("0x") ? Convert.ToByte(v.Substring(2), 16) : byte.Parse(v));
        }
        return res.ToArray();
    }

    // ---- DirectWrite through its vtables
    [StructLayout(LayoutKind.Sequential)] struct GlyphRun {
        public IntPtr face; public float emSize; public uint count;
        public IntPtr indices, advances, offsets; public int sideways; public uint bidi;
    }
    [DllImport("dwrite.dll")] static extern int DWriteCreateFactory(int type, ref Guid iid, out IntPtr f);
    [UnmanagedFunctionPointer(CallingConvention.StdCall, CharSet = CharSet.Unicode)] delegate int FnFileRef(IntPtr self, [MarshalAs(UnmanagedType.LPWStr)] string path, IntPtr time, out IntPtr file);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int FnFace(IntPtr self, int type, uint n, ref IntPtr files, uint index, int sim, out IntPtr face);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int FnAnalysis(IntPtr self, ref GlyphRun run, float ppd, IntPtr xf, int mode, int measure, float x, float y, out IntPtr analysis);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate void FnMetrics(IntPtr self, [Out] ushort[] m);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int FnGlyphMetrics(IntPtr self, ref ushort gi, uint n, [Out] int[] m, int sideways);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int FnIndices(IntPtr self, ref uint cp, uint n, out ushort gi);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int FnBounds(IntPtr self, int type, [Out] int[] r);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int FnAlpha(IntPtr self, int type, int[] r, [Out] byte[] data, uint size);

    static T Fn<T>(IntPtr obj, int slot) {
        IntPtr p = Marshal.ReadIntPtr(Marshal.ReadIntPtr(obj), slot * IntPtr.Size);
        return (T)(object)Marshal.GetDelegateForFunctionPointer(p, typeof(T));
    }
    static void Ok(int hr) { if (hr < 0) Marshal.ThrowExceptionForHR(hr); }
    static string F(double v) { return v.ToString("0.####", CultureInfo.InvariantCulture); }

    public static string Font(string key, string ttf, float size) {
        Guid iid = new Guid("b859ee5a-d838-4b5b-a2e8-1adc7d93db48");
        IntPtr fac, file, face;
        Ok(DWriteCreateFactory(0, ref iid, out fac));
        Ok(Fn<FnFileRef>(fac, 7)(fac, ttf, IntPtr.Zero, out file));
        Ok(Fn<FnFace>(fac, 9)(fac, 1, 1, ref file, 0, 0, out face));
        var fm = new ushort[10];
        Fn<FnMetrics>(face, 8)(face, fm);
        double scale = size / fm[0];
        var sb = new StringBuilder();
        sb.Append("    ").Append(key).Append(" = { ascent = ").Append(F(fm[1] * scale)).Append(", descent = ").Append(F(fm[2] * scale)).Append(", data = \"");
        IntPtr idx = Marshal.AllocHGlobal(2), adv = Marshal.AllocHGlobal(4), off = Marshal.AllocHGlobal(8);
        Marshal.WriteInt32(adv, 0); Marshal.WriteInt64(off, 0);
        for (uint c = 32; c <= 255; c++) {
            if (c > 126 && c < 160) continue;
            uint cp = c; ushort gi;
            Ok(Fn<FnIndices>(face, 11)(face, ref cp, 1, out gi));
            if (gi == 0 && c != 32) continue;
            var gm = new int[7];
            Ok(Fn<FnGlyphMetrics>(face, 10)(face, ref gi, 1, gm, 0));
            Marshal.WriteInt16(idx, (short)gi);
            var run = new GlyphRun { face = face, emSize = size, count = 1, indices = idx, advances = adv, offsets = off };
            IntPtr an;
            Ok(Fn<FnAnalysis>(fac, 23)(fac, ref run, 1f, IntPtr.Zero, 5, 0, 0f, 0f, out an));
            var r = new int[4];
            Ok(Fn<FnBounds>(an, 3)(an, 1, r));
            int w = r[2] - r[0], h = r[3] - r[1];
            if (w <= 0 || h <= 0) { w = h = 0; }
            sb.Append(c).Append(',').Append(F(gm[1] * scale)).Append(',').Append(w > 0 ? r[0] : 0).Append(',').Append(w > 0 ? r[1] : 0).Append(',').Append(w).Append(',').Append(h).Append(',');
            if (w > 0) {
                var px = new byte[w * h * 3];
                Ok(Fn<FnAlpha>(an, 4)(an, 1, r, px, (uint)px.Length));
                for (int p = 0; p < w * h; p++) sb.Append(((px[p * 3] + px[p * 3 + 1] + px[p * 3 + 2]) / 3).ToString("x2"));
            }
            sb.Append(';');
            Marshal.Release(an);
        }
        return sb.Append("\" },\n").ToString();
    }

    static string Save(Bitmap b) {
        var ms = new MemoryStream();
        b.Save(ms, ImageFormat.Png);
        return Convert.ToBase64String(ms.ToArray());
    }

    public static string Silhouette(byte[] png) {
        using (var src = new Bitmap(new MemoryStream(png)))
        using (var b = new Bitmap(src.Width, src.Height, PixelFormat.Format32bppArgb)) {
            for (int y = 0; y < b.Height; y++) for (int x = 0; x < b.Width; x++) b.SetPixel(x, y, Color.FromArgb(src.GetPixel(x, y).A, 0, 0, 0));
            return Save(b);
        }
    }

    public static string Hero(byte[] jpg, int w, int h, int bar) {
        using (var src = new Bitmap(new MemoryStream(jpg)))
        using (var b = new Bitmap(w, h, PixelFormat.Format32bppArgb)) {
            double ia = (double)src.Width / src.Height, ra = (double)w / h, uw = 1, uh = 1;
            if (ia > ra) uw = ra / ia; else uh = ia / ra;
            using (var g = Graphics.FromImage(b)) {
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                g.DrawImage(src, new RectangleF(0, 0, w, h), new RectangleF((float)((1 - uw) * 0.70 * src.Width), (float)((1 - uh) * 0.44 * src.Height), (float)(uw * src.Width), (float)(uh * src.Height)), GraphicsUnit.Pixel);
            }
            double[] body = { 0x2E, 0x31, 0x42 }, tint = { 0.26, 0.26, 0.312 };
            double hx = w * 0.5, hy = (h + bar) * 0.5;
            for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
                Color c = b.GetPixel(x, y);
                double[] s = { c.R, c.G, c.B };
                double lum = s[0] * 0.299 + s[1] * 0.587 + s[2] * 0.114, k = 0.60 + 0.34 * (y + 0.5) / h;
                var o = new int[3];
                for (int i = 0; i < 3; i++) o[i] = (int)((s[i] + (lum - s[i]) * 0.72) * tint[i] * (1 - k) + body[i] * k + 0.5);
                double qx = Math.Abs(x + 0.5 - hx) - hx + 10, qy = Math.Abs(y + bar + 0.5 - hy) - hy + 10;
                double mx = Math.Max(qx, 0), my = Math.Max(qy, 0);
                double d = Math.Min(Math.Max(qx, qy), 0) + Math.Sqrt(mx * mx + my * my) - 10;
                b.SetPixel(x, y, Color.FromArgb((int)(Math.Min(Math.Max(0.5 - d, 0), 1) * 255 + 0.5), o[0], o[1], o[2]));
            }
            return Save(b);
        }
    }
}
"@

$fonts = Join-Path $app 'embedded_fonts.h'
$images = Join-Path $app 'embedded_assets.h'
$tmp = Split-Path $Out
# DirectWrite keeps the files open for a while, so every run gets its own names
Get-ChildItem $tmp -Filter 'loader_*.ttf' | Remove-Item -ErrorAction SilentlyContinue
$semi = Join-Path $tmp "loader_semi_$PID.ttf"
$bold = Join-Path $tmp "loader_bold_$PID.ttf"
[IO.File]::WriteAllBytes($semi, [LoaderBake]::Array($fonts, 'kInterSemiBold'))
[IO.File]::WriteAllBytes($bold, [LoaderBake]::Array($fonts, 'kInterBold'))
$icon = [LoaderBake]::Array($images, 'kCs2IconPng')
$logo = [LoaderBake]::Array($images, 'kCsLogoPng')
$hero = [LoaderBake]::Array($images, 'kCs2HeroJpg')

$sb = New-Object System.Text.StringBuilder
[void]$sb.Append("{`n  fonts = {`n")
[void]$sb.Append([LoaderBake]::Font('body', $semi, 13))
[void]$sb.Append([LoaderBake]::Font('title', $bold, 15))
[void]$sb.Append("  },`n  images = {`n")
[void]$sb.Append("    cs2_icon = `"$([Convert]::ToBase64String($icon))`",`n")
[void]$sb.Append("    cs2_logo = `"$([Convert]::ToBase64String($logo))`",`n")
[void]$sb.Append("    cs2_logo_shadow = `"$([LoaderBake]::Silhouette($logo))`",`n")
[void]$sb.Append("    cs2_hero = `"$([LoaderBake]::Hero($hero, 372, 204, 32))`",`n")
[void]$sb.Append("  },`n}")
[IO.File]::WriteAllText($Out, $sb.ToString())
"baked -> $Out ($((Get-Item $Out).Length) bytes)"
