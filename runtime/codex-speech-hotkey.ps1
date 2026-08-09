[CmdletBinding()]
param(
    [switch]$SelfTest,
    [switch]$TestIsolation
)

$ErrorActionPreference = 'Stop'
$notifyRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$stopScript = Join-Path $notifyRoot 'stop-codex-speech.ps1'
$settingsPath = Join-Path $notifyRoot 'settings.json'
$hotkeyHelper = Join-Path $notifyRoot 'codex-speech-hotkey-settings.ps1'
$pidFile = Join-Path $notifyRoot 'hotkey.pid'
$stateFile = Join-Path $notifyRoot 'hotkey-state.json'
$isolatedTestMode = $SelfTest -or $TestIsolation
$testIdentityBytes = if ($isolatedTestMode) { [Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($notifyRoot.ToLowerInvariant())) } else { $null }
$mutexName = if ($isolatedTestMode) { 'Local\CodexSpeechHotkeyListenerTest-' + [Convert]::ToHexString($testIdentityBytes).Substring(0, 16) } else { 'Local\CodexSpeechHotkeyListener' }
$mutex = [System.Threading.Mutex]::new($false, $mutexName)
$ownsMutex = $false
$listenerStarted = $false
$stopRegistered = $false
$exitRegistered = $false
$exitCode = 0
$configuredHotkey = $script:CodexSpeechInterruptHotkeyDefault
$listenerStartedAt = (Get-Process -Id $PID).StartTime.ToUniversalTime().ToString('o')

function Write-HotkeyState {
    param(
        [string]$Status,
        [string]$ConfiguredHotkey,
        [string]$ActiveHotkey = '',
        [string]$Message = ''
    )

    $state = [ordered]@{
        schemaVersion = 1
        status = $Status
        updatedAt = [DateTime]::UtcNow.ToString('o')
        listenerPid = $PID
        listenerStartedAt = $listenerStartedAt
        configuredHotkey = $ConfiguredHotkey
        activeHotkey = $ActiveHotkey
        message = $Message
    }
    $tempPath = Join-Path $notifyRoot ('.hotkey-state-' + $PID + '.tmp')
    try {
        [IO.File]::WriteAllText($tempPath, ($state | ConvertTo-Json -Compress) + [Environment]::NewLine, [Text.UTF8Encoding]::new($false))
        Move-Item -LiteralPath $tempPath -Destination $stateFile -Force
    } finally {
        Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue
    }
}

try {
    if (-not (Test-Path -LiteralPath $hotkeyHelper -PathType Leaf)) {
        throw "Missing hotkey settings helper: $hotkeyHelper"
    }
    . $hotkeyHelper
    $configuredHotkey = $script:CodexSpeechInterruptHotkeyDefault
    if (Test-Path -LiteralPath $settingsPath -PathType Leaf) {
        try {
            $settings = Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json
            if ($settings.PSObject.Properties['speechInterruptHotkey']) {
                $configuredHotkey = [string]$settings.speechInterruptHotkey
            }
        } catch {
            $configuredHotkey = '__invalid_settings_json__'
        }
    }
    $definition = Resolve-CodexSpeechHotkey -Hotkey $configuredHotkey -AllowDisabled

    try {
        $ownsMutex = $mutex.WaitOne(0)
    } catch [System.Threading.AbandonedMutexException] {
        $ownsMutex = $true
    }
    if (-not $ownsMutex) { exit 0 }

    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class CodexSpeechHotkeyNative {
    [StructLayout(LayoutKind.Sequential)]
    public struct POINT { public int X; public int Y; }

    [StructLayout(LayoutKind.Sequential)]
    public struct MSG {
        public IntPtr hwnd;
        public uint message;
        public UIntPtr wParam;
        public IntPtr lParam;
        public uint time;
        public POINT pt;
    }

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool UnregisterHotKey(IntPtr hWnd, int id);

    [DllImport("user32.dll")]
    public static extern int GetMessage(out MSG lpMsg, IntPtr hWnd, uint minFilter, uint maxFilter);

    [DllImport("user32.dll")]
    public static extern bool TranslateMessage(ref MSG lpMsg);

    [DllImport("user32.dll")]
    public static extern IntPtr DispatchMessage(ref MSG lpMsg);

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool PostThreadMessage(uint idThread, uint msg, UIntPtr wParam, IntPtr lParam);

    [DllImport("kernel32.dll")]
    public static extern uint GetCurrentThreadId();
}
'@

    $stopId = 1
    $exitId = 2
    $noRepeat = [uint32]0x4000
    $exitModifiers = if ($isolatedTestMode) { [uint32](0x0002 -bor 0x0001 -bor 0x0004 -bor 0x0008 -bor $noRepeat) } else { [uint32](0x0002 -bor 0x0001 -bor 0x0004 -bor $noRepeat) }
    $exitVirtualKey = if ($isolatedTestMode) { [uint32](0x70 + 12 + ($testIdentityBytes[0] % 12)) } else { [uint32]0x53 }
    if (-not [CodexSpeechHotkeyNative]::RegisterHotKey([IntPtr]::Zero, $exitId, $exitModifiers, $exitVirtualKey)) {
        $nativeError = [Runtime.InteropServices.Marshal]::GetLastWin32Error()
        Write-HotkeyState -Status 'failed' -ConfiguredHotkey $configuredHotkey -Message "Windows could not register the fixed listener exit hotkey (error $nativeError)."
        throw 'The fixed listener exit hotkey could not be registered.'
    }
    $exitRegistered = $true

    $status = 'disabled'
    $activeHotkey = ''
    $message = ''
    if (-not $definition.IsValid) {
        $status = 'invalid'
        $message = [string]$definition.Message
    } elseif (-not $definition.IsDisabled) {
        $stopModifiers = [uint32]$definition.Modifiers -bor $noRepeat
        if ([CodexSpeechHotkeyNative]::RegisterHotKey([IntPtr]::Zero, $stopId, $stopModifiers, [uint32]$definition.VirtualKey)) {
            $stopRegistered = $true
            $status = 'registered'
            $activeHotkey = [string]$definition.Canonical
            $configuredHotkey = [string]$definition.Canonical
        } else {
            $nativeError = [Runtime.InteropServices.Marshal]::GetLastWin32Error()
            $status = 'conflict'
            $message = if ($nativeError -eq 1409) { 'The interrupt hotkey is already registered by another process.' } else { "Windows could not register the interrupt hotkey (error $nativeError)." }
        }
    }

    Set-Content -LiteralPath $pidFile -Value $PID -Encoding ascii
    $listenerStarted = $true
    Write-HotkeyState -Status $status -ConfiguredHotkey $configuredHotkey -ActiveHotkey $activeHotkey -Message $message
    if ($SelfTest -and -not $stopRegistered) {
        throw "The self-test interrupt hotkey was not registered: $message"
    }
    if ($SelfTest) {
        $threadId = [CodexSpeechHotkeyNative]::GetCurrentThreadId()
        if (-not [CodexSpeechHotkeyNative]::PostThreadMessage($threadId, 0x0312, [UIntPtr]$stopId, [IntPtr]::Zero)) {
            throw 'The self-test could not queue the interrupt hotkey message.'
        }
        if (-not [CodexSpeechHotkeyNative]::PostThreadMessage($threadId, 0x0312, [UIntPtr]$exitId, [IntPtr]::Zero)) {
            throw 'The self-test could not queue the exit hotkey message.'
        }
    }

    while ($true) {
        $messageRecord = [CodexSpeechHotkeyNative+MSG]::new()
        $result = [CodexSpeechHotkeyNative]::GetMessage([ref]$messageRecord, [IntPtr]::Zero, 0, 0)
        if ($result -le 0) { break }
        if ($messageRecord.message -eq 0x0312) {
            $hotkeyId = $messageRecord.wParam.ToUInt32()
            if ($hotkeyId -eq $stopId) {
                & $stopScript *> $null
            } elseif ($hotkeyId -eq $exitId) {
                break
            }
        }
        [void][CodexSpeechHotkeyNative]::TranslateMessage([ref]$messageRecord)
        [void][CodexSpeechHotkeyNative]::DispatchMessage([ref]$messageRecord)
    }
} catch {
    $exitCode = 1
    if (-not $listenerStarted) {
        try { Write-HotkeyState -Status 'failed' -ConfiguredHotkey $configuredHotkey -Message $_.Exception.Message } catch { }
    }
} finally {
    if ($stopRegistered) {
        [void][CodexSpeechHotkeyNative]::UnregisterHotKey([IntPtr]::Zero, 1)
    }
    if ($exitRegistered) {
        [void][CodexSpeechHotkeyNative]::UnregisterHotKey([IntPtr]::Zero, 2)
    }
    if ((Test-Path -LiteralPath $pidFile) -and ((Get-Content -LiteralPath $pidFile -Raw).Trim() -eq [string]$PID)) {
        Remove-Item -LiteralPath $pidFile -Force -ErrorAction SilentlyContinue
    }
    if ($listenerStarted) {
        try { Write-HotkeyState -Status 'stopped' -ConfiguredHotkey $configuredHotkey } catch { }
    }
    if ($ownsMutex) {
        try { $mutex.ReleaseMutex() } catch { }
    }
    $mutex.Dispose()
}

exit $exitCode
