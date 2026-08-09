$script:CodexSpeechInterruptHotkeyDefault = 'Ctrl+Alt+S'
$script:CodexSpeechExitHotkey = 'Ctrl+Alt+Shift+S'

function Resolve-CodexSpeechHotkey {
    param(
        [AllowNull()]
        [string]$Hotkey,
        [switch]$AllowDisabled
    )

    $raw = if ($null -eq $Hotkey) { '' } else { $Hotkey.Trim() }
    if ([string]::IsNullOrWhiteSpace($raw)) {
        if ($AllowDisabled) {
            return [pscustomobject]@{
                IsValid = $true; IsDisabled = $true; Canonical = ''; Modifiers = [uint32]0; VirtualKey = [uint32]0
                Code = 'disabled'; Message = ''
            }
        }
        return [pscustomobject]@{
            IsValid = $false; IsDisabled = $false; Canonical = ''; Modifiers = [uint32]0; VirtualKey = [uint32]0
            Code = 'missing'; Message = 'The interrupt hotkey is required.'
        }
    }

    $modifierBits = @{ Ctrl = [uint32]0x0002; Alt = [uint32]0x0001; Shift = [uint32]0x0004; Win = [uint32]0x0008 }
    $modifierAliases = @{ Ctrl = 'Ctrl'; Control = 'Ctrl'; Alt = 'Alt'; Shift = 'Shift'; Win = 'Win'; Windows = 'Win' }
    $keyMap = @{
        Left = [uint32]0x25; Up = [uint32]0x26; Right = [uint32]0x27; Down = [uint32]0x28
        Home = [uint32]0x24; End = [uint32]0x23; PageUp = [uint32]0x21; PageDown = [uint32]0x22
        Insert = [uint32]0x2D; Delete = [uint32]0x2E; Space = [uint32]0x20; Tab = [uint32]0x09
    }
    $modifiers = [ordered]@{ Ctrl = $false; Alt = $false; Shift = $false; Win = $false }
    $mainKey = ''
    $virtualKey = [uint32]0

    foreach ($tokenValue in @($raw -split '\+')) {
        $token = $tokenValue.Trim()
        if ([string]::IsNullOrWhiteSpace($token)) {
            return [pscustomobject]@{ IsValid = $false; IsDisabled = $false; Canonical = ''; Modifiers = [uint32]0; VirtualKey = [uint32]0; Code = 'syntax'; Message = 'The interrupt hotkey contains an empty token.' }
        }
        if ($modifierAliases.ContainsKey($token)) {
            $modifier = [string]$modifierAliases[$token]
            if ($modifiers[$modifier]) {
                return [pscustomobject]@{ IsValid = $false; IsDisabled = $false; Canonical = ''; Modifiers = [uint32]0; VirtualKey = [uint32]0; Code = 'duplicate-modifier'; Message = "The interrupt hotkey repeats $modifier." }
            }
            $modifiers[$modifier] = $true
            continue
        }
        if (-not [string]::IsNullOrWhiteSpace($mainKey)) {
            return [pscustomobject]@{ IsValid = $false; IsDisabled = $false; Canonical = ''; Modifiers = [uint32]0; VirtualKey = [uint32]0; Code = 'multiple-keys'; Message = 'The interrupt hotkey must contain exactly one main key.' }
        }

        if ($token -match '^[A-Za-z]$') {
            $mainKey = $token.ToUpperInvariant()
            $virtualKey = [uint32][char]$mainKey
        } elseif ($token -match '^[0-9]$') {
            $mainKey = $token
            $virtualKey = [uint32][char]$mainKey
        } elseif ($token -match '^(?i)F([1-9]|1[0-9]|2[0-4])$') {
            $functionNumber = [int]$Matches[1]
            $mainKey = 'F' + $functionNumber
            $virtualKey = [uint32](0x70 + $functionNumber - 1)
        } else {
            $keyName = @($keyMap.Keys | Where-Object { $_ -ieq $token } | Select-Object -First 1)
            if ($keyName.Count -eq 0) {
                return [pscustomobject]@{ IsValid = $false; IsDisabled = $false; Canonical = ''; Modifiers = [uint32]0; VirtualKey = [uint32]0; Code = 'unsupported-key'; Message = "The interrupt hotkey key '$token' is not supported." }
            }
            $mainKey = [string]$keyName[0]
            $virtualKey = [uint32]$keyMap[$mainKey]
        }
    }

    if ([string]::IsNullOrWhiteSpace($mainKey)) {
        return [pscustomobject]@{ IsValid = $false; IsDisabled = $false; Canonical = ''; Modifiers = [uint32]0; VirtualKey = [uint32]0; Code = 'missing-key'; Message = 'The interrupt hotkey must contain one main key.' }
    }
    if (-not ($modifiers.Ctrl -or $modifiers.Alt -or $modifiers.Win)) {
        return [pscustomobject]@{ IsValid = $false; IsDisabled = $false; Canonical = ''; Modifiers = [uint32]0; VirtualKey = [uint32]0; Code = 'unsafe-modifiers'; Message = 'The interrupt hotkey must include Ctrl, Alt, or Win.' }
    }

    $canonicalTokens = [System.Collections.Generic.List[string]]::new()
    $modifierValue = [uint32]0
    foreach ($name in @('Ctrl', 'Alt', 'Shift', 'Win')) {
        if ($modifiers[$name]) {
            [void]$canonicalTokens.Add($name)
            $modifierValue = $modifierValue -bor [uint32]$modifierBits[$name]
        }
    }
    [void]$canonicalTokens.Add($mainKey)
    $canonical = $canonicalTokens -join '+'
    if ($canonical -eq $script:CodexSpeechExitHotkey) {
        return [pscustomobject]@{ IsValid = $false; IsDisabled = $false; Canonical = $canonical; Modifiers = $modifierValue; VirtualKey = $virtualKey; Code = 'reserved-exit'; Message = 'The interrupt hotkey cannot match the fixed listener exit hotkey.' }
    }
    return [pscustomobject]@{
        IsValid = $true; IsDisabled = $false; Canonical = $canonical; Modifiers = $modifierValue; VirtualKey = $virtualKey
        Code = 'ok'; Message = ''
    }
}

function Test-CodexSpeechHotkeyRegistration {
    param([Parameter(Mandatory)][object]$Definition)

    if (-not $Definition.IsValid) {
        return [pscustomobject]@{ Available = $false; ErrorCode = 0; Message = [string]$Definition.Message }
    }
    if ($Definition.IsDisabled) {
        return [pscustomobject]@{ Available = $true; ErrorCode = 0; Message = '' }
    }
    if (-not ('CodexSpeechHotkeyProbeNative' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class CodexSpeechHotkeyProbeNative {
    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool UnregisterHotKey(IntPtr hWnd, int id);
}
'@
    }
    $probeId = 0x4C31
    $registered = [CodexSpeechHotkeyProbeNative]::RegisterHotKey(
        [IntPtr]::Zero,
        $probeId,
        ([uint32]$Definition.Modifiers -bor [uint32]0x4000),
        [uint32]$Definition.VirtualKey
    )
    if (-not $registered) {
        $errorCode = [Runtime.InteropServices.Marshal]::GetLastWin32Error()
        return [pscustomobject]@{
            Available = $false
            ErrorCode = $errorCode
            Message = if ($errorCode -eq 1409) { 'The interrupt hotkey is already registered by another process.' } else { "Windows could not register the interrupt hotkey (error $errorCode)." }
        }
    }
    try {
        return [pscustomobject]@{ Available = $true; ErrorCode = 0; Message = '' }
    } finally {
        [void][CodexSpeechHotkeyProbeNative]::UnregisterHotKey([IntPtr]::Zero, $probeId)
    }
}
