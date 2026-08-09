@echo off
where pwsh.exe >nul 2>nul
if errorlevel 1 (
  echo PowerShell 7 was not found. Install it, then run this file again.
  exit /b 1
)
start "" /b pwsh.exe -NoLogo -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "%~dp0codex-speech-hotkey.ps1"
