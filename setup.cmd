@echo off
rem One-time setup: checks tools, downloads the SourceMod compiler, builds everything.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\setup_dev.ps1" %*
if "%~1"=="" pause
