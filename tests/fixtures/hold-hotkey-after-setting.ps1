[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$SettingsPath,
    [Parameter(Mandatory)][string]$ReadyPath,
    [Parameter(Mandatory)][string]$ReleasePath
)

$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class HotkeyRestartOccupierNative {
    [DllImport("user32.dll", SetLastError = true)] public static extern bool RegisterHotKey(IntPtr hWnd, int id, uint modifiers, uint key);
    [DllImport("user32.dll", SetLastError = true)] public static extern bool UnregisterHotKey(IntPtr hWnd, int id);
}
'@

$deadline = [DateTime]::UtcNow.AddSeconds(10)
while ([DateTime]::UtcNow -lt $deadline) {
    try {
        $settings = Get-Content -LiteralPath $SettingsPath -Raw | ConvertFrom-Json
        if ([string]$settings.speechInterruptHotkey -eq 'Ctrl+Alt+F22') { break }
    } catch { }
    Start-Sleep -Milliseconds 2
}
if ([string]$settings.speechInterruptHotkey -ne 'Ctrl+Alt+F22') {
    throw 'Timed out waiting for the target settings write.'
}

$hotkeyId = 0x4C42
$registered = [HotkeyRestartOccupierNative]::RegisterHotKey([IntPtr]::Zero, $hotkeyId, (0x0002 -bor 0x0001 -bor 0x4000), 0x85)
if (-not $registered) {
    throw "Could not occupy Ctrl+Alt+F22 after the settings write (error $([Runtime.InteropServices.Marshal]::GetLastWin32Error()))."
}
try {
    Set-Content -LiteralPath $ReadyPath -Value 'ready' -Encoding ascii
    $releaseDeadline = [DateTime]::UtcNow.AddSeconds(15)
    while (-not (Test-Path -LiteralPath $ReleasePath -PathType Leaf) -and [DateTime]::UtcNow -lt $releaseDeadline) {
        Start-Sleep -Milliseconds 10
    }
    if (-not (Test-Path -LiteralPath $ReleasePath -PathType Leaf)) {
        throw 'Timed out waiting to release the occupied hotkey.'
    }
} finally {
    [void][HotkeyRestartOccupierNative]::UnregisterHotKey([IntPtr]::Zero, $hotkeyId)
}
