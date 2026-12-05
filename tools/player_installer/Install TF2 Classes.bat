@echo off
title TF2 Classes for L4D2 - installer
rem Runs install.ps1 from this folder. -ExecutionPolicy Bypass only applies to this one run.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1"
if errorlevel 1 pause
