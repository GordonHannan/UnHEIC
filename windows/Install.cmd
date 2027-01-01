@echo off
rem Double-click to install the "Convert to JPEG / PNG" right-click entries.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1"
echo.
pause
