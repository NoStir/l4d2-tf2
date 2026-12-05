# TF2 Classes for L4D2 - player installer.
# Started by "Install TF2 Classes.bat". Finds Left 4 Dead 2 through Steam, then copies
# the add-on (addons\tf2c_assets.vpk) and the sounds (sound\tf2c\) into it and ticks the
# add-on in addonlist.txt. Plain ASCII on purpose: Windows PowerShell 5.1 reads scripts
# without a BOM as ANSI.

param([string]$GameDir, [switch]$NoPause)   # both only for testing (NoPause also skips the running-game wait)

$ErrorActionPreference = "Stop"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$payload = Join-Path $here "left4dead2"

function Say($text, $color = "Gray") { Write-Host $text -ForegroundColor $color }
function Fail($text) {
    Say ""
    Say "PROBLEM: $text" Red
    Say ""
    exit 1   # the .bat pauses so this can be read
}

Say ""
Say "  TF2 Classes for Left 4 Dead 2 - installer" Cyan
Say "  -----------------------------------------" Cyan
Say ""

# 1. The files to install must sit next to this script (the zip has to be extracted).
$vpk = Join-Path $payload "addons\tf2c_assets.vpk"
$sounds = Join-Path $payload "sound\tf2c"
if (-not (Test-Path $vpk) -or -not (Test-Path $sounds)) {
    Fail ("The mod files aren't next to this installer.`n" +
          "Right-click the zip you were sent, choose 'Extract All...', then open the`n" +
          "extracted folder and double-click 'Install TF2 Classes.bat' in there.")
}

# 2. Left 4 Dead 2 must be closed (Windows locks files it has open).
if (-not $NoPause -and (Get-Process -Name "left4dead2" -ErrorAction SilentlyContinue)) {
    Say "Left 4 Dead 2 is running. Close the game - the install continues by itself." Yellow
    while (Get-Process -Name "left4dead2" -ErrorAction SilentlyContinue) { Start-Sleep -Seconds 2 }
    Start-Sleep -Seconds 3   # let it finish closing its files
    Say ""
}

# 3. Find the game: Steam's install folder, then every Steam library it knows about.
function Find-L4D2 {
    $steamRoots = @()
    foreach ($key in "HKCU:\Software\Valve\Steam", "HKLM:\SOFTWARE\WOW6432Node\Valve\Steam", "HKLM:\SOFTWARE\Valve\Steam") {
        $p = Get-ItemProperty -Path $key -ErrorAction SilentlyContinue
        if ($p) {
            foreach ($name in "SteamPath", "InstallPath") {
                if ($p.$name) { $steamRoots += ($p.$name -replace "/", "\") }
            }
        }
    }
    $steamRoots += "${env:ProgramFiles(x86)}\Steam", "$env:ProgramFiles\Steam"

    $libraries = @()
    foreach ($root in ($steamRoots | Select-Object -Unique)) {
        if (-not (Test-Path $root)) { continue }
        $libraries += $root
        $vdf = Join-Path $root "steamapps\libraryfolders.vdf"
        if (Test-Path $vdf) {
            foreach ($m in [regex]::Matches((Get-Content $vdf -Raw), '"path"\s+"([^"]+)"')) {
                $libraries += ($m.Groups[1].Value -replace "\\\\", "\")
            }
        }
    }
    foreach ($lib in ($libraries | Select-Object -Unique)) {
        $game = Join-Path $lib "steamapps\common\Left 4 Dead 2\left4dead2"
        if (Test-Path (Join-Path $game "gameinfo.txt")) { return $game }
    }
    return $null
}

$game = if ($GameDir) { $GameDir } else { Find-L4D2 }
if (-not $game) {
    Say "Couldn't find Left 4 Dead 2 automatically." Yellow
    Say "In Steam: right-click Left 4 Dead 2 > Manage > Browse local files." Yellow
    Say "Copy the address of the folder that opens and paste it here." Yellow
    $typed = (Read-Host "Left 4 Dead 2 folder").Trim('"', ' ')
    foreach ($candidate in (Join-Path $typed "left4dead2"), $typed) {
        if ($typed -and (Test-Path (Join-Path $candidate "gameinfo.txt"))) { $game = $candidate; break }
    }
    if (-not $game) { Fail "That folder doesn't look like Left 4 Dead 2 (no left4dead2\gameinfo.txt in it)." }
}
Say "Found Left 4 Dead 2:" Green
Say "  $game"
Say ""

# 4. Copy the files.
try {
    $addons = Join-Path $game "addons"
    $soundDest = Join-Path $game "sound\tf2c"
    New-Item -ItemType Directory -Force -Path $addons, $soundDest | Out-Null
    Say "Copying the add-on (about 65 MB)..."
    Copy-Item -LiteralPath $vpk -Destination $addons -Force
    Say "Copying the sounds..."
    Copy-Item -Path (Join-Path $sounds "*.wav") -Destination $soundDest -Force
}
catch {
    Fail ("Copying failed: $($_.Exception.Message)`n" +
          "Make sure Left 4 Dead 2 is closed. If it still fails, right-click`n" +
          "'Install TF2 Classes.bat' and choose 'Run as administrator'.")
}

# 5. Tick the add-on in the game's add-on list (the game makes this file on first run).
$list = Join-Path $game "addonlist.txt"
try {
    if (Test-Path $list) {
        $text = Get-Content $list -Raw
        if ($text -match '"tf2c_assets\.vpk"\s+"0"') {
            $text = $text -replace '("tf2c_assets\.vpk"\s+)"0"', '$1"1"'
            Set-Content -Path $list -Value $text -NoNewline -Encoding ASCII
        }
        elseif ($text -notmatch '"tf2c_assets\.vpk"') {
            $i = $text.LastIndexOf("}")
            if ($i -ge 0) {
                $text = $text.Substring(0, $i) + "`t`"tf2c_assets.vpk`"`t`t`"1`"`r`n" + $text.Substring($i)
                Set-Content -Path $list -Value $text -NoNewline -Encoding ASCII
            }
        }
    }
}
catch {
    Say "(Couldn't update addonlist.txt - tick the add-on in the game's Add-ons menu instead.)" Yellow
}

# 6. Check it all landed.
$copied = (Get-ChildItem -Path $soundDest -Filter *.wav).Count
$expected = (Get-ChildItem -Path $sounds -Filter *.wav).Count
if (-not (Test-Path (Join-Path $addons "tf2c_assets.vpk")) -or $copied -lt $expected) {
    Fail "Some files didn't copy. Try again with Left 4 Dead 2 closed."
}

Say ""
Say "Done! Installed:" Green
Say "  addons\tf2c_assets.vpk"
Say "  sound\tf2c\  ($copied sound files)"
Say ""
Say "One last thing, the first time only:" Cyan
Say "  1. Start Left 4 Dead 2."
Say "  2. Open the console (the ~ key, left of 1; if nothing happens, turn on"
Say "     'Allow Developer Console' under Options > Keyboard/Mouse)."
Say "  3. Type  snd_rebuildaudiocache  and press Enter."
Say "  4. Restart the game. (L4D2 only plays new sounds after this.)"
Say ""
Say "Then join the server from the console:  connect <the host's IP>:27016"
Say ""
if (-not $NoPause) { Read-Host "Press Enter to close" }
