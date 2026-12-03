@echo off
rem Opens the Amethyst launcher window (scripts\amethyst.ps1).
start "" "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0scripts\amethyst.ps1"
if errorlevel 1 pause
