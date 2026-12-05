@echo off
rem Build the plugins:  build                  (all)
rem                     build tf2c_soldier
rem                     build tf2c_soldier -Install -ServerDir C:\L4D2
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\build_plugins.ps1" %*
