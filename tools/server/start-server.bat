@echo off
REM === L4D2 dedicated server - standalone SteamCMD install (like C:\TF) ===
REM  Usage: start-server.bat [map] [mode]     e.g. start-server.bat c11m4_terminal survival
REM
REM  Runs start-server.ps1, which starts srcds so it uses its own Steam connection
REM  instead of plugging into your Steam app (see the notes at the top of that file).
REM  -ip 0.0.0.0 binds every interface; port 27016 because a running L4D2 client
REM  takes 27015. The router forwards 27016 to this PC.
set "MAP=%~1"
if "%MAP%"=="" set "MAP=c5m2_park"
set "MODE=%~2"
if "%MODE%"=="" set "MODE=survival"
REM  PowerShell 7 (pwsh) if installed: it can check which Steam file the server loaded.
where pwsh >nul 2>nul && (set "PS=pwsh") || (set "PS=powershell")
%PS% -NoProfile -ExecutionPolicy Bypass -File "%~dp0start-server.ps1" -Map %MAP% -Mode %MODE%
pause
