#Requires -Version 7.0
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$runtimeRoot = Join-Path ([Environment]::GetFolderPath('UserProfile')) '.codex\notify'
$managedFiles = @(
    'codex-edge-tts.py',
    'codex-notify.ps1',
    'notify-paths.ps1',
    'codex-speech-worker.ps1',
    'codex-speech-hotkey.ps1',
    'codex-speech-hotkey-settings.ps1',
    'hotkey-state.json',
    'configure-notifications-gui.ps1',
    'configure-notifications.ps1',
    'settings.template.json',
    'configure-notifications.cmd',
    'start-codex-speech-hotkey.cmd',
    'stop-codex-speech-hotkey.cmd',
    'stop-codex-speech-hotkey.ps1',
    'stop-codex-speech.cmd',
    'stop-codex-speech.ps1'
)

$stopHotkeyListener = Join-Path $runtimeRoot 'stop-codex-speech-hotkey.ps1'
if (Test-Path -LiteralPath $stopHotkeyListener -PathType Leaf) {
    & $stopHotkeyListener *> $null
}

foreach ($dynamicName in @('speech-job.json', 'speech.pid', 'speech-worker.pid')) {
    if (Test-Path -LiteralPath (Join-Path $runtimeRoot $dynamicName) -PathType Leaf) {
        throw "A speech task is active or unfinished. Stop the speech task before uninstalling: $dynamicName"
    }
}

foreach ($fileName in $managedFiles) {
    $path = Join-Path $runtimeRoot $fileName
    if (Test-Path -LiteralPath $path -PathType Leaf) {
        Remove-Item -LiteralPath $path -Force
    }
}

$shortcutPaths = @(
    (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Codex Notify Settings.lnk'),
    (Join-Path ([Environment]::GetFolderPath('StartMenu')) 'Programs\Codex Notify Settings.lnk')
)
foreach ($shortcutPath in $shortcutPaths) {
    if (Test-Path -LiteralPath $shortcutPath -PathType Leaf) {
        Remove-Item -LiteralPath $shortcutPath -Force
    }
}

Write-Host 'Uninstallation completed.' -ForegroundColor Green
Write-Host 'settings.json, settings backups, config.toml, and the project source were preserved.' -ForegroundColor Yellow
