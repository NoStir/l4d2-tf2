# Compile every plugin in addons/sourcemod/scripting into build/.
#
#   .\tools\build_plugins.ps1                  # all plugins
#   .\tools\build_plugins.ps1 tf2c_soldier     # just one
#   .\tools\build_plugins.ps1 -Install         # also copy the .smx files to the server
#
# Needs SourceMod 1.12's compiler (spcomp.exe). Either set $env:SPCOMP to its path, or
# download the Windows SourceMod 1.12 zip from https://www.sourcemod.net/downloads.php
# and extract it into tools\sourcemod\ (ignored by git), so this exists:
#   tools\sourcemod\addons\sourcemod\scripting\spcomp.exe
param(
    [string[]]$Plugins,
    [switch]$Install,
    [string]$ServerDir = "C:\L4D2"
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$scripting = Join-Path $root "addons\sourcemod\scripting"
$out = Join-Path $root "build"

$spcomp = if ($env:SPCOMP) { $env:SPCOMP } else { Join-Path $PSScriptRoot "sourcemod\addons\sourcemod\scripting\spcomp.exe" }
if (-not (Test-Path $spcomp)) {
    throw "spcomp.exe not found at $spcomp. See the top of tools\build_plugins.ps1 for how to get it."
}
$smInclude = Join-Path (Split-Path -Parent $spcomp) "include"

if (-not $Plugins) {
    $Plugins = Get-ChildItem -Path $scripting -Filter *.sp | ForEach-Object { $_.BaseName }
}
New-Item -ItemType Directory -Force -Path $out | Out-Null

$failed = @()
foreach ($name in $Plugins) {
    $src = Join-Path $scripting "$name.sp"
    Write-Host "== $name" -ForegroundColor Cyan
    & $spcomp $src -i $smInclude -i (Join-Path $scripting "include") -o (Join-Path $out "$name.smx")
    if ($LASTEXITCODE -ne 0) { $failed += $name }
}
if ($failed) { throw "Failed to compile: $($failed -join ', ')" }

if ($Install) {
    $dest = Join-Path $ServerDir "left4dead2\addons\sourcemod\plugins"
    if (Get-Process -Name srcds -ErrorAction SilentlyContinue) {
        Write-Host "The server is running; the new plugins load on the next map change (or: sm plugins reload <name>)." -ForegroundColor Yellow
    }
    foreach ($name in $Plugins) { Copy-Item (Join-Path $out "$name.smx") $dest -Force }
    Write-Host "Installed to $dest" -ForegroundColor Green
}
