# Starts the L4D2 dedicated server without it attaching to your Steam app.
# Run through start-server.bat:   start-server.bat [map] [mode]
# Lives in the server folder (e.g. C:\L4D2) next to srcds.exe; see "Test server setup"
# in the repo's README.md for installing it.
#
# Why: L4D2's server ships a very old steam_api.dll. On startup it looks in the registry
# (HKCU\Software\Valve\Steam\ActiveProcess\SteamClientDll) for a running Steam app and
# plugs into it, so Steam shows you "playing Left 4 Dead 2", won't launch your game, and
# the server borrows your login. When it can't find that entry it uses its own
# bin\steamclient.dll (in this folder) and logs in on its own, like a server on a machine without
# Steam. So this hides that one registry value until the server has loaded its own copy
# (a few seconds), then puts it back exactly as it was.
#
# If this script is ever killed mid-swap, the saved value is in
# steam_activeprocess_backup.txt and is put back the next time this runs. Restarting
# Steam also rewrites the value.
param(
    [string]$Map = "c5m2_park",
    [string]$Mode = "survival",
    [int]$Port = 27016
)

$ErrorActionPreference = "Stop"
$root = $PSScriptRoot
$key = "HKCU:\Software\Valve\Steam\ActiveProcess"
$name = "SteamClientDll"
$backup = Join-Path $root "steam_activeprocess_backup.txt"

function Restore-SteamValue {
    if (Test-Path $backup) {
        $value = (Get-Content $backup -Raw).Trim()
        if ($value -and (Test-Path $key)) {
            New-ItemProperty -Path $key -Name $name -Value $value -PropertyType String -Force | Out-Null
        }
        Remove-Item $backup -Force
    }
}

# Left over from a run that was killed mid-swap?
Restore-SteamValue

# This PC's address on the home network: the adapter with the internet route (not
# Hyper-V's virtual one, and not 127.0.0.1, which the server doesn't answer on).
$route = Get-NetRoute -DestinationPrefix 0.0.0.0/0 -ErrorAction SilentlyContinue | Sort-Object RouteMetric | Select-Object -First 1
$lanIp = if ($route) { (Get-NetIPAddress -AddressFamily IPv4 -InterfaceIndex $route.InterfaceIndex | Select-Object -First 1).IPAddress } else { "<this PC's IP>" }

Write-Host ""
Write-Host "  Join from this PC:   connect ${lanIp}:$Port" -ForegroundColor Cyan
Write-Host "  Friends join with:   connect <your public IP>:$Port" -ForegroundColor Cyan
Write-Host ""

$srvArgs = "-console -condebug -game left4dead2 -ip 0.0.0.0 -port $Port +sv_lan 0 +sv_allow_lobby_connect_only 0 +mp_gamemode $Mode +map $Map"
$current = if (Test-Path $key) { (Get-ItemProperty -Path $key -Name $name -ErrorAction SilentlyContinue).$name }

try {
    if ($current) {
        Set-Content -Path $backup -Value $current -NoNewline
        Remove-ItemProperty -Path $key -Name $name
    }
    $srv = Start-Process (Join-Path $root "srcds.exe") -ArgumentList $srvArgs -WorkingDirectory $root -PassThru

    # Wait until the server has loaded a steamclient.dll (normally 2-5 s), then check it's
    # its own. PowerShell 7 can list a 32-bit program's DLLs; Windows PowerShell 5.1 can't,
    # so the server's log saying it reached Steam also counts as "done", and 20 s is the cap.
    $log = Join-Path $root "left4dead2\console.log"
    $logStart = if (Test-Path $log) { (Get-Item $log).Length } else { 0 }
    $deadline = (Get-Date).AddSeconds(20)
    $loaded = $null
    $steamUp = $false
    while (-not $loaded -and -not $steamUp -and -not $srv.HasExited -and (Get-Date) -lt $deadline) {
        Start-Sleep -Milliseconds 250
        try { $loaded = (Get-Process -Id $srv.Id).Modules | Where-Object ModuleName -eq "steamclient.dll" } catch {}
        if ((Test-Path $log) -and (Get-Item $log).Length -gt $logStart) {
            $fs = [IO.File]::Open($log, 'Open', 'Read', 'ReadWrite')
            try { $fs.Seek($logStart, 'Begin') | Out-Null; $steamUp = (New-Object IO.StreamReader($fs)).ReadToEnd() -match "Connection to Steam servers" }
            finally { $fs.Close() }
        }
    }
}
finally {
    Restore-SteamValue
}

if ($srv.HasExited) {
    Write-Host "The server closed straight away (exit code $($srv.ExitCode))." -ForegroundColor Red
}
elseif (-not $loaded) {
    # Can't see the DLL (Windows PowerShell 5.1): ask Steam whether it thinks L4D2 is running.
    Start-Sleep -Seconds 2
    $running = (Get-ItemProperty "HKCU:\Software\Valve\Steam\Apps\550" -ErrorAction SilentlyContinue).Running
    if ($running -eq 1) {
        Write-Host "WARNING: Steam shows Left 4 Dead 2 as running, so the server attached to your Steam app." -ForegroundColor Red
        Write-Host "Close the server and run this again." -ForegroundColor Red
    }
    else {
        Write-Host "Server started; Steam doesn't show L4D2 running, so you can launch the game normally." -ForegroundColor Green
    }
}
elseif ($loaded.FileName -like "$root*") {
    Write-Host "Server started on its own Steam connection ($($loaded.FileName))." -ForegroundColor Green
    Write-Host "Your Steam stays free: you can launch L4D2 normally." -ForegroundColor Green
}
else {
    Write-Host "WARNING: the server attached to your Steam app ($($loaded.FileName))." -ForegroundColor Red
    Write-Host "Close the server and run this again." -ForegroundColor Red
}
