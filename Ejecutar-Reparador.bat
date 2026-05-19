@echo off
title Reparador Windows Pro
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Reparador-Windows-Pro.ps1"
pause
