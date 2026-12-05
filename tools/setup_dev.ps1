# One-time setup for working on the plugins: checks your tools, downloads the
# SourceMod compiler into tools\sourcemod\ (git ignores it), then builds every plugin
# to prove it all works.
#
#   .\tools\setup_dev.ps1
#
# Safe to run again; it skips what's already there. -Zip uses a SourceMod zip you
# already downloaded instead of fetching the latest 1.12 build.
param([string]$Zip)

$ErrorActionPreference = "Stop"
$tools = $PSScriptRoot
$dest = Join-Path $tools "sourcemod"
$spcomp = Join-Path $dest "addons\sourcemod\scripting\spcomp.exe"

function Have($cmd) { [bool](Get-Command $cmd -ErrorAction SilentlyContinue) }

Write-Host "Checking tools..." -ForegroundColor Cyan
foreach ($t in @(
        @{ Cmd = "git";    Need = $true;  Get = "winget install --id Git.Git -e" },
        @{ Cmd = "python"; Need = $false; Get = "winget install --id Python.Python.3.12 -e   (only needed to build the TF2 models/sounds)" })) {
    if (Have $t.Cmd) { Write-Host "  $($t.Cmd): ok" -ForegroundColor Green }
    elseif ($t.Need) { throw "$($t.Cmd) isn't installed. Install it with:  $($t.Get)  then open a new PowerShell window and run this again." }
    else { Write-Host "  $($t.Cmd): missing. Install with: $($t.Get)" -ForegroundColor Yellow }
}

if (Test-Path $spcomp) {
    Write-Host "SourceMod compiler already in tools\sourcemod" -ForegroundColor Green
}
else {
    if (-not $Zip) {
        # sourcemod.net's "latest" pointer for the 1.12 branch holds the current file name.
        $base = "https://sm.alliedmods.net/smdrop/1.12"
        Write-Host "Finding the latest SourceMod 1.12 for Windows..." -ForegroundColor Cyan
        $resp = Invoke-WebRequest "$base/sourcemod-latest-windows" -UseBasicParsing
        $name = if ($resp.Content -is [byte[]]) { [Text.Encoding]::ASCII.GetString($resp.Content) } else { [string]$resp.Content }
        $name = $name.Trim()
        if ($name -notmatch '^sourcemod-1\.12\.[\w.-]+-windows\.zip$') { throw "Unexpected reply from sourcemod.net: '$name'" }
        $Zip = Join-Path $env:TEMP $name
        Write-Host "Downloading $name (about 20 MB)..." -ForegroundColor Cyan
        Invoke-WebRequest "$base/$name" -OutFile $Zip -UseBasicParsing
    }
    Write-Host "Unpacking into tools\sourcemod..." -ForegroundColor Cyan
    Expand-Archive -Path $Zip -DestinationPath $dest -Force
    if (-not (Test-Path $spcomp)) { throw "Unpacked, but spcomp.exe isn't where expected: $spcomp" }
    Write-Host "Compiler ready." -ForegroundColor Green
}

Write-Host ""
Write-Host "Building all plugins to check everything works..." -ForegroundColor Cyan
& (Join-Path $tools "build_plugins.ps1")
Write-Host ""
Write-Host "All set. Build again any time with:  .\tools\build_plugins.ps1" -ForegroundColor Green
