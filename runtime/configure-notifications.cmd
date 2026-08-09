@echo off
if exist "%~dp0ui\CodexNotify.Settings.exe" (
  where dotnet.exe >nul 2>nul
  if not errorlevel 1 (
    dotnet.exe --list-runtimes 2>nul | findstr /R /C:"Microsoft.WindowsDesktop.App 10\." >nul
    if not errorlevel 1 (
      start "Codex Notify Settings" "%~dp0ui\CodexNotify.Settings.exe"
      exit /b 0
    )
  )
  echo .NET 10 Desktop Runtime was not found. Falling back to the PowerShell settings menu.
)
where pwsh.exe >nul 2>nul
if errorlevel 1 (
  echo WPF settings UI and PowerShell 7 were not found. Build or install the project first.
  exit /b 1
)
pwsh.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0configure-notifications.ps1"
