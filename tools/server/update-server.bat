@echo off
REM Re-runs SteamCMD to update/validate the L4D2 server in place. Close the server first.
REM Expects SteamCMD in C:\steamcmd and the server in C:\L4D2; change the paths if yours differ.
"C:\steamcmd\steamcmd.exe" +force_install_dir C:\L4D2 +login anonymous +app_update 222860 validate +quit
pause
