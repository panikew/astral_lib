param([string]$Out = '', [string]$Astral = '')
# Builds astral_lib.lua: bakes Inter and the tab icons from an Astral-Remake checkout
# (tools\bake.ps1) and inlines them into src\astral_lib.lua.
#   -Astral   path to Astral-Remake (default: ..\Astral-Remake-main next to this folder)
$ErrorActionPreference = 'Stop'
if (-not $Out) { $Out = Join-Path $PSScriptRoot 'astral_lib.lua' }
$tmp = Join-Path $PSScriptRoot 'build'
New-Item -ItemType Directory -Force $tmp | Out-Null
$assets = Join-Path $tmp 'assets.lua'

$bakeArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot 'tools\bake.ps1'), '-Out', $assets)
if ($Astral) { $bakeArgs += @('-Astral', $Astral) }
& powershell @bakeArgs
if ($LASTEXITCODE -ne 0 -or -not (Test-Path $assets)) { throw 'asset bake failed' }

$utf8 = New-Object System.Text.UTF8Encoding($false)
$lib = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'src\astral_lib.lua')).Replace("`r`n", "`n")
$data = [IO.File]::ReadAllText($assets).Trim()
if ($data.StartsWith('return ')) { $data = $data.Substring(7) }
if (-not $lib.Contains('__ASSETS__')) { throw 'placeholder __ASSETS__ missing in src\astral_lib.lua' }
[IO.File]::WriteAllText($Out, $lib.Replace('__ASSETS__', $data), $utf8)
"wrote $Out ($((Get-Item $Out).Length) bytes)"

# assets on their own, for loading src\astral_lib.lua straight from GitHub
$assetsDir = Join-Path $PSScriptRoot 'assets'
New-Item -ItemType Directory -Force $assetsDir | Out-Null
$assetsOut = Join-Path $assetsDir 'astral_assets.lua'
[IO.File]::WriteAllText($assetsOut, "return $data`n", $utf8)
"wrote $assetsOut"

$ws = 'C:\matcha\workspace'
if (Test-Path $ws) {
    Copy-Item $Out $ws -Force
    Copy-Item $assetsOut $ws -Force
    $demo = Join-Path $PSScriptRoot 'examples\astral_demo.lua'
    if (Test-Path $demo) { Copy-Item $demo $ws -Force }
    "copied to $ws"
}
