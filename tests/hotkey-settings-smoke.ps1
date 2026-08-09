[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$testRoot = Join-Path ([IO.Path]::GetTempPath()) ('codex-hotkey-settings-' + [guid]::NewGuid().ToString('N'))

function Invoke-Broker {
    param(
        [string]$BrokerPath,
        [string]$Operation,
        [object]$InputObject = $null
    )

    $arguments = @('-NoLogo', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', $BrokerPath, '-Operation', $Operation)
    if ($null -ne $InputObject) {
        $arguments += @('-InputJson', ($InputObject | ConvertTo-Json -Depth 30 -Compress))
    }
    $raw = & (Join-Path $PSHOME 'pwsh.exe') @arguments
    return ($raw -join [Environment]::NewLine | ConvertFrom-Json)
}

try {
    New-Item -ItemType Directory -Force -Path $testRoot | Out-Null
    foreach ($fileName in @(
        'configure-notifications-settings-broker.ps1',
        'codex-speech-hotkey-settings.ps1',
        'notify-paths.ps1',
        'settings.template.json',
        'stop-codex-speech.ps1'
    )) {
        Copy-Item -LiteralPath (Join-Path $projectRoot "runtime\$fileName") -Destination (Join-Path $testRoot $fileName)
    }

    [ordered]@{
        settingsSchemaVersion = 1
        speech = $true
        migrationSentinel = 'preserve-me'
    } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $testRoot 'settings.json') -Encoding utf8
    Set-Content -LiteralPath (Join-Path $testRoot 'hotkey.pid') -Value '2147483000' -Encoding ascii

    $loaded = Invoke-Broker -BrokerPath (Join-Path $testRoot 'configure-notifications-settings-broker.ps1') -Operation Load
    if (-not $loaded.ok) { throw "Broker Load failed: $($loaded.message)" }
    if ($loaded.data.Draft.settingsSchemaVersion -ne 2) { throw 'Legacy settings were not migrated to schema version 2.' }
    if ($loaded.data.Draft.speechInterruptHotkey -ne 'Ctrl+Alt+S') { throw 'Legacy settings did not receive the default speech interrupt hotkey.' }
    if ($loaded.data.HotkeyState.status -ne 'stale' -or -not $loaded.data.HotkeyState.isError) {
        throw 'A stale listener PID was not surfaced as a hotkey error.'
    }
    $persistedStaleState = Get-Content -LiteralPath (Join-Path $testRoot 'hotkey-state.json') -Raw | ConvertFrom-Json
    if ($persistedStaleState.status -ne 'stale' -or [int]$persistedStaleState.listenerPid -ne 2147483000) {
        throw 'The stale listener diagnosis was not persisted to hotkey-state.json.'
    }
    Remove-Item -LiteralPath (Join-Path $testRoot 'hotkey.pid') -Force
    Remove-Item -LiteralPath (Join-Path $testRoot 'hotkey-state.json') -Force
    $loaded = Invoke-Broker -BrokerPath (Join-Path $testRoot 'configure-notifications-settings-broker.ps1') -Operation Load
    if ($loaded.data.HotkeyState.status -ne 'stopped') { throw 'Removing the stale PID did not restore the stopped listener state.' }

    $invalidDraft = $loaded.data.Draft
    $invalidDraft.speechInterruptHotkey = 'Shift+S'
    $invalidSave = Invoke-Broker -BrokerPath (Join-Path $testRoot 'configure-notifications-settings-broker.ps1') -Operation Save -InputObject @{
        draft = $invalidDraft
        expectedStamp = [string]$loaded.data.Stamp
        force = $false
    }
    if ($invalidSave.ok -or $invalidSave.code -ne 'hotkey-validation') {
        throw 'Broker Save accepted an interrupt hotkey without Ctrl, Alt, or Win.'
    }

    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class HotkeySettingsSmokeNative {
    [DllImport("user32.dll", SetLastError = true)] public static extern bool RegisterHotKey(IntPtr hWnd, int id, uint modifiers, uint key);
    [DllImport("user32.dll", SetLastError = true)] public static extern bool UnregisterHotKey(IntPtr hWnd, int id);
}
'@
    $occupiedId = 0x4C41
    if (-not [HotkeySettingsSmokeNative]::RegisterHotKey([IntPtr]::Zero, $occupiedId, (0x0002 -bor 0x0001 -bor 0x0008 -bor 0x4000), 0x87)) {
        throw 'Could not reserve the isolated Ctrl+Alt+Win+F24 test hotkey.'
    }
    try {
        $occupiedDraft = $loaded.data.Draft
        $occupiedDraft.speechInterruptHotkey = 'Ctrl+Alt+Win+F24'
        $occupiedSave = Invoke-Broker -BrokerPath (Join-Path $testRoot 'configure-notifications-settings-broker.ps1') -Operation Save -InputObject @{
            draft = $occupiedDraft
            expectedStamp = [string]$loaded.data.Stamp
            force = $false
        }
        if ($occupiedSave.ok -or $occupiedSave.code -ne 'hotkey-conflict') {
            throw 'Broker Save accepted an interrupt hotkey already owned by another process.'
        }
    } finally {
        [void][HotkeySettingsSmokeNative]::UnregisterHotKey([IntPtr]::Zero, $occupiedId)
    }

    $canonicalDraft = $loaded.data.Draft
    $canonicalDraft.speechInterruptHotkey = 'alt+ctrl+f22'
    $canonicalSave = Invoke-Broker -BrokerPath (Join-Path $testRoot 'configure-notifications-settings-broker.ps1') -Operation Save -InputObject @{
        draft = $canonicalDraft
        expectedStamp = [string]$loaded.data.Stamp
        force = $false
    }
    if (-not $canonicalSave.ok) { throw "Broker Save rejected a valid legacy draft: $($canonicalSave.message)" }
    $written = Get-Content -LiteralPath (Join-Path $testRoot 'settings.json') -Raw | ConvertFrom-Json
    if ($written.speechInterruptHotkey -ne 'Ctrl+Alt+F22' -or $written.migrationSentinel -ne 'preserve-me') {
        throw 'Broker Save did not canonicalize the shortcut while preserving an unknown legacy field.'
    }
    if (Test-Path -LiteralPath (Join-Path $testRoot 'hotkey.pid')) {
        throw 'Saving a shortcut started a listener that was stopped before Save.'
    }

    Write-Output 'Hotkey settings smoke passed; migration, persistent diagnostics, validation, conflict rejection, canonicalization, stopped-state preservation, and unknown-field preservation are enforced through the broker.'
} finally {
    if (Test-Path -LiteralPath $testRoot) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
