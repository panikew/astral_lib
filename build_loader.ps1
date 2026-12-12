param([string]$Loader = '')
# Optional: astral_loader.lua runs as it is. This only re-bakes the fonts and images from a
# cs2-loader checkout and swaps the ASSETS table inside astral_loader.lua; the code is not touched.
#   -Loader   path to cs2-loader (default: ..\astral-loader\cs2-loader)
$ErrorActionPreference = 'Stop'
$file = Join-Path $PSScriptRoot 'astral_loader.lua'
$tmp = Join-Path $PSScriptRoot 'build'
New-Item -ItemType Directory -Force $tmp | Out-Null
$assets = Join-Path $tmp 'loader_assets.lua'
if (Test-Path $assets) { Remove-Item $assets }
$bakeArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot 'tools\bake_loader.ps1'), '-Out', $assets)
if ($Loader) { $bakeArgs += @('-Loader', $Loader) }
& powershell @bakeArgs
if ($LASTEXITCODE -ne 0 -or -not (Test-Path $assets)) { throw 'asset bake failed' }

$src = [IO.File]::ReadAllText($file).Replace("`r`n", "`n")
$head = 'local ASSETS = '
$from = $src.IndexOf("`n$head{")
if ($from -lt 0) { throw 'ASSETS table not found in astral_loader.lua' }
$from += 1 + $head.Length
$to = $src.IndexOf("`n}`n", $from)
if ($to -lt 0) { throw 'end of the ASSETS table not found' }
$data = [IO.File]::ReadAllText($assets).Replace("`r`n", "`n").Trim()
$utf8 = New-Object System.Text.UTF8Encoding($false)
[IO.File]::WriteAllText($file, $src.Substring(0, $from) + $data + $src.Substring($to + 2), $utf8)
"updated $file ($((Get-Item $file).Length) bytes)"

$ws = 'C:\matcha\workspace'
if (Test-Path $ws) { Copy-Item $file $ws -Force; "copied to $ws" }