#Requires -Version 7.0
[CmdletBinding()]
param(
    [ValidateSet('Load', 'Save', 'RestoreDefaults', 'CleanupBackups', 'GetSpeechState', 'StopSpeech', 'TestVoice', 'CancelVoiceTest')]
    [string]$Operation = 'Load',
    [string]$InputJson = ''
)

$ErrorActionPreference = 'Stop'
$notifyRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$settingsPath = Join-Path $notifyRoot 'settings.json'
$templatePath = Join-Path $notifyRoot 'settings.template.json'
$speechStatePath = Join-Path $notifyRoot 'speech-state.json'
$hotkeyStatePath = Join-Path $notifyRoot 'hotkey-state.json'
$hotkeyPidPath = Join-Path $notifyRoot 'hotkey.pid'
$hotkeyListenerPath = Join-Path $notifyRoot 'codex-speech-hotkey.ps1'
$stopHotkeyListenerPath = Join-Path $notifyRoot 'stop-codex-speech-hotkey.ps1'
$stopSpeechPath = Join-Path $notifyRoot 'stop-codex-speech.ps1'
$pathHelper = Join-Path $notifyRoot 'notify-paths.ps1'
if (Test-Path -LiteralPath $pathHelper -PathType Leaf) {
    . $pathHelper
}
$hotkeySettingsHelper = Join-Path $notifyRoot 'codex-speech-hotkey-settings.ps1'
if (-not (Test-Path -LiteralPath $hotkeySettingsHelper -PathType Leaf)) {
    throw "Missing hotkey settings helper: $hotkeySettingsHelper"
}
. $hotkeySettingsHelper

$eventNames = @('needs-input', 'failed', 'cancelled', 'partial', 'completed')
$needsInputNames = @('question', 'approval', 'permissions', 'login', 'captcha')
$voiceOptions = @(
    'zh-CN-XiaoxiaoNeural', 'zh-CN-XiaoyiNeural', 'zh-CN-YunjianNeural',
    'zh-CN-YunxiNeural', 'zh-CN-YunxiaNeural', 'zh-CN-YunyangNeural'
)
$knownProperties = @(
    'settingsSchemaVersion', 'uiLanguage', 'enabled', 'forwardToNativeHelper', 'nativeHelper',
    'sound', 'soundMode', 'soundEvents', 'speech', 'speechInterruptHotkey', 'speechEvents', 'speechReadResponse',
    'speechResponseEvents', 'subagentChannels', 'speechMaxCharacters', 'speechChunkCharacters',
    'speechTtsTimeoutSeconds', 'speechTtsRetryCount', 'speechTtsRetryDelayMilliseconds',
    'speechWorkerIdleSeconds', 'speechEngine', 'speechVoice', 'edgeTtsVoice', 'edgeTtsPython',
    'edgeTtsPlayer', 'edgeTtsRate', 'edgeTtsVolume', 'edgeTtsPitch', 'speechRate', 'speechVolume',
    'eventSwitches', 'needsInputKinds'
)

function Write-Result {
    param([bool]$Ok, [string]$Code = 'ok', [string]$Message = '', [object]$Data = $null)
    $result = [ordered]@{ ok = $Ok; code = $Code; message = $Message; data = $Data }
    $result | ConvertTo-Json -Depth 30 -Compress
}

function Set-PropertyValue {
    param([object]$Object, [string]$Name, [object]$Value)
    if ($Object.PSObject.Properties[$Name]) {
        $Object.$Name = $Value
    } else {
        $Object | Add-Member -MemberType NoteProperty -Name $Name -Value $Value
    }
}

function Merge-Map {
    param([object]$Target, [object]$Source)
    if ($null -eq $Source) { return }
    foreach ($property in $Source.PSObject.Properties) {
        Set-PropertyValue -Object $Target -Name $property.Name -Value $property.Value
    }
}

function New-DefaultSettings {
    $defaults = [ordered]@{
        settingsSchemaVersion = 2
        uiLanguage = 'auto'
        enabled = $true
        forwardToNativeHelper = $true
        nativeHelper = ''
        sound = $true
        soundMode = 'always'
        soundEvents = @($eventNames)
        speech = $true
        speechInterruptHotkey = $script:CodexSpeechInterruptHotkeyDefault
        speechEvents = @($eventNames)
        speechReadResponse = $true
        speechResponseEvents = @($eventNames)
        subagentChannels = [ordered]@{
            sound = $false; statusSpeech = $false; responseSpeech = $false
        }
        speechMaxCharacters = 0
        speechChunkCharacters = 600
        speechTtsTimeoutSeconds = 30
        speechTtsRetryCount = 1
        speechTtsRetryDelayMilliseconds = 1000
        speechWorkerIdleSeconds = 2
        speechEngine = 'edge'
        speechVoice = ''
        edgeTtsVoice = 'zh-CN-XiaoxiaoNeural'
        edgeTtsPython = ''
        edgeTtsPlayer = ''
        edgeTtsRate = '+0%'
        edgeTtsVolume = '+0%'
        edgeTtsPitch = '+0Hz'
        speechRate = 0
        speechVolume = 100
        eventSwitches = [ordered]@{
            'needs-input' = $true; failed = $true; cancelled = $true; partial = $true; completed = $true
        }
        needsInputKinds = [ordered]@{
            question = $true; approval = $true; permissions = $true; login = $true; captcha = $true
        }
    }
    return ($defaults | ConvertTo-Json -Depth 20 | ConvertFrom-Json)
}

function Get-SettingsObject {
    $sourcePath = if (Test-Path -LiteralPath $settingsPath -PathType Leaf) { $settingsPath } else { $templatePath }
    if (-not (Test-Path -LiteralPath $sourcePath -PathType Leaf)) {
        return New-DefaultSettings
    }
    try {
        return Get-Content -LiteralPath $sourcePath -Raw | ConvertFrom-Json
    } catch {
        throw "Cannot parse settings: $sourcePath"
    }
}

function Get-SettingsDraft {
    $draft = New-DefaultSettings
    $source = Get-SettingsObject
    foreach ($property in $source.PSObject.Properties) {
        if ($property.Name -eq 'eventSwitches') {
            Merge-Map -Target $draft.eventSwitches -Source $property.Value
        } elseif ($property.Name -eq 'needsInputKinds') {
            Merge-Map -Target $draft.needsInputKinds -Source $property.Value
        } elseif ($property.Name -eq 'subagentChannels') {
            Merge-Map -Target $draft.subagentChannels -Source $property.Value
        } else {
            Set-PropertyValue -Object $draft -Name $property.Name -Value $property.Value
        }
    }
    $draft.settingsSchemaVersion = 2
    return $draft
}

function Get-HotkeyListenerProcess {
    if (-not (Test-Path -LiteralPath $hotkeyPidPath -PathType Leaf)) { return $null }
    $listenerPid = 0
    $pidText = (Get-Content -LiteralPath $hotkeyPidPath -Raw).Trim()
    if (-not [int]::TryParse($pidText, [ref]$listenerPid) -or $listenerPid -le 0) { return $null }
    $process = Get-Process -Id $listenerPid -ErrorAction SilentlyContinue
    if (-not $process -or $process.ProcessName -notin @('pwsh', 'powershell')) { return $null }
    $hasStateFile = Test-Path -LiteralPath $hotkeyStatePath -PathType Leaf
    if ($hasStateFile) {
        try {
            $state = Get-Content -LiteralPath $hotkeyStatePath -Raw | ConvertFrom-Json
            if ([int]$state.listenerPid -eq $listenerPid) {
                $recordedStart = ([DateTime]$state.listenerStartedAt).ToUniversalTime()
                $actualStart = $process.StartTime.ToUniversalTime()
                if ([Math]::Abs(($actualStart - $recordedStart).TotalSeconds) -le 1) { return $process }
            }
        } catch { }
        return $null
    }
    try {
        $commandLine = [string](Get-CimInstance -ClassName Win32_Process -Filter "ProcessId = $listenerPid" -ErrorAction Stop | Select-Object -ExpandProperty CommandLine)
        if ($commandLine -match [regex]::Escape($hotkeyListenerPath)) { return $process }
    } catch { }
    return $null
}

function Test-HotkeyListenerProcess {
    return $null -ne (Get-HotkeyListenerProcess)
}

function Stop-HotkeyListener {
    $process = Get-HotkeyListenerProcess
    if ($null -eq $process) { return $true }
    if (-not (Test-Path -LiteralPath $stopHotkeyListenerPath -PathType Leaf)) { return $false }
    try {
        & $stopHotkeyListenerPath *> $null
    } catch {
        return $false
    }
    try {
        return $process.WaitForExit(3000)
    } catch {
        return $null -eq (Get-Process -Id $process.Id -ErrorAction SilentlyContinue)
    }
}

function Start-HotkeyListener {
    if (-not (Test-Path -LiteralPath $hotkeyListenerPath -PathType Leaf)) {
        return [pscustomobject]@{ Ok = $false; Message = "Missing hotkey listener: $hotkeyListenerPath"; ProcessId = 0 }
    }
    $powerShellPath = Join-Path $PSHOME 'pwsh.exe'
    $arguments = @(
        '-NoLogo', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass',
        '-File', $hotkeyListenerPath
    )
    if ([string]$env:CODEX_NOTIFY_HOTKEY_TEST_ISOLATION -eq '1') {
        $arguments += '-TestIsolation'
    }
    $process = Start-Process -FilePath $powerShellPath -ArgumentList $arguments -WindowStyle Hidden -PassThru
    $deadline = [DateTime]::UtcNow.AddSeconds(5)
    while ([DateTime]::UtcNow -lt $deadline) {
        $process.Refresh()
        if ($process.HasExited) {
            return [pscustomobject]@{ Ok = $false; Message = "The hotkey listener exited with code $($process.ExitCode)."; ProcessId = $process.Id }
        }
        $pidMatches = $false
        if (Test-Path -LiteralPath $hotkeyPidPath -PathType Leaf) {
            $pidMatches = (Get-Content -LiteralPath $hotkeyPidPath -Raw).Trim() -eq [string]$process.Id
        }
        if ($pidMatches -and (Test-Path -LiteralPath $hotkeyStatePath -PathType Leaf)) {
            try {
                $state = Get-Content -LiteralPath $hotkeyStatePath -Raw | ConvertFrom-Json
                $recordedStart = ([DateTime]$state.listenerStartedAt).ToUniversalTime()
                $actualStart = $process.StartTime.ToUniversalTime()
                $stateMatchesProcess = [int]$state.listenerPid -eq $process.Id -and [Math]::Abs(($actualStart - $recordedStart).TotalSeconds) -le 1
                if ($stateMatchesProcess -and [string]$state.status -in @('registered', 'disabled')) {
                    return [pscustomobject]@{ Ok = $true; Message = ''; ProcessId = $process.Id }
                }
                if ($stateMatchesProcess -and [string]$state.status -in @('conflict', 'invalid', 'failed')) {
                    return [pscustomobject]@{ Ok = $false; Message = [string]$state.message; ProcessId = $process.Id }
                }
            } catch { }
        }
        Start-Sleep -Milliseconds 50
    }
    return [pscustomobject]@{ Ok = $false; Message = 'Timed out while starting the hotkey listener.'; ProcessId = $process.Id }
}

function Restore-SettingsContent {
    param([AllowNull()][string]$Content)

    if ($null -eq $Content) {
        Remove-Item -LiteralPath $settingsPath -Force -ErrorAction SilentlyContinue
        return
    }
    $tempPath = Join-Path $notifyRoot ('.settings-rollback-' + [guid]::NewGuid().ToString('N') + '.tmp')
    $replaceBackupPath = $tempPath + '.bak'
    [IO.File]::WriteAllText($tempPath, $Content, [Text.UTF8Encoding]::new($false))
    try {
        [IO.File]::Replace($tempPath, $settingsPath, $replaceBackupPath, $true)
    } finally {
        Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $replaceBackupPath -Force -ErrorAction SilentlyContinue
    }
}

function Write-HotkeyStateFile {
    param([Parameter(Mandatory)][object]$State)

    $tempPath = Join-Path $notifyRoot ('.hotkey-state-broker-' + [guid]::NewGuid().ToString('N') + '.tmp')
    $replaceBackupPath = $tempPath + '.bak'
    [IO.File]::WriteAllText($tempPath, ($State | ConvertTo-Json -Depth 10 -Compress) + [Environment]::NewLine, [Text.UTF8Encoding]::new($false))
    try {
        if (Test-Path -LiteralPath $hotkeyStatePath -PathType Leaf) {
            [IO.File]::Replace($tempPath, $hotkeyStatePath, $replaceBackupPath, $true)
        } else {
            Move-Item -LiteralPath $tempPath -Destination $hotkeyStatePath -Force
        }
    } finally {
        Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $replaceBackupPath -Force -ErrorAction SilentlyContinue
    }
}

function Get-HotkeyStateObject {
    $state = $null
    if (Test-Path -LiteralPath $hotkeyStatePath -PathType Leaf) {
        try { $state = Get-Content -LiteralPath $hotkeyStatePath -Raw | ConvertFrom-Json } catch { $state = $null }
    }
    $listenerRunning = Test-HotkeyListenerProcess
    if ((Test-Path -LiteralPath $hotkeyPidPath -PathType Leaf) -and -not $listenerRunning) {
        $stalePid = 0
        [void][int]::TryParse((Get-Content -LiteralPath $hotkeyPidPath -Raw).Trim(), [ref]$stalePid)
        $configuredHotkey = [string](Get-SettingsDraft).speechInterruptHotkey
        $staleState = [ordered]@{
            schemaVersion = 1
            status = 'stale'
            updatedAt = [DateTime]::UtcNow.ToString('o')
            listenerPid = $stalePid
            listenerStartedAt = if ($state) { [string]$state.listenerStartedAt } else { '' }
            configuredHotkey = $configuredHotkey
            activeHotkey = ''
            message = 'The hotkey listener PID is stale; no listener is running.'
        }
        Write-HotkeyStateFile -State $staleState
        return [pscustomobject]@{
            schemaVersion = 1
            status = 'stale'
            isError = $true
            listenerRunning = $false
            configuredHotkey = $configuredHotkey
            activeHotkey = ''
            message = [string]$staleState.message
        }
    }
    if ($null -eq $state) {
        return [pscustomobject]@{
            schemaVersion = 1
            status = if ($listenerRunning) { 'registered' } else { 'stopped' }
            isError = $false
            listenerRunning = $listenerRunning
            configuredHotkey = [string](Get-SettingsDraft).speechInterruptHotkey
            activeHotkey = if ($listenerRunning) { [string](Get-SettingsDraft).speechInterruptHotkey } else { '' }
            message = ''
        }
    }
    $status = [string]$state.status
    $configuredHotkey = if (-not $listenerRunning -and $status -eq 'stopped') {
        [string](Get-SettingsDraft).speechInterruptHotkey
    } else {
        [string]$state.configuredHotkey
    }
    return [pscustomobject]@{
        schemaVersion = 1
        status = $status
        isError = $status -in @('conflict', 'invalid', 'failed', 'stale')
        listenerRunning = $listenerRunning
        configuredHotkey = $configuredHotkey
        activeHotkey = if ($listenerRunning) { [string]$state.activeHotkey } else { '' }
        message = [string]$state.message
    }
}

function Get-SettingsStamp {
    if (-not (Test-Path -LiteralPath $settingsPath -PathType Leaf)) { return 'missing' }
    return (Get-FileHash -LiteralPath $settingsPath -Algorithm SHA256).Hash
}

function New-IdleSpeechState {
    return [pscustomobject]@{
        schemaVersion = 1
        state = 'idle'
        updatedAt = [DateTime]::UtcNow.ToString('o')
        jobId = ''
        category = ''
        taskName = ''
        chunkIndex = 0
        chunkCount = 0
        currentText = ''
        message = ''
    }
}

function Get-SpeechStateObject {
    if (-not (Test-Path -LiteralPath $speechStatePath -PathType Leaf)) {
        return New-IdleSpeechState
    }
    try {
        $state = Get-Content -LiteralPath $speechStatePath -Raw | ConvertFrom-Json
        if ($null -eq $state -or [string]::IsNullOrWhiteSpace([string]$state.state)) {
            return New-IdleSpeechState
        }
        return $state
    } catch {
        return New-IdleSpeechState
    }
}

function Get-ResolvedPaths {
    $draft = Get-SettingsDraft
    $defaults = if (Get-Command Get-NotifyPathDefaults -ErrorAction SilentlyContinue) { Get-NotifyPathDefaults } else { @{} }
    $paths = [ordered]@{}
    $health = [ordered]@{}
    foreach ($kind in @('edgeTtsPython', 'edgeTtsPlayer', 'nativeHelper')) {
        $configured = [string]$draft.$kind
        $resolved = if (-not [string]::IsNullOrWhiteSpace($configured) -and (Test-Path -LiteralPath $configured -PathType Leaf)) {
            $configured
        } else {
            [string]$defaults[$kind]
        }
        $paths[$kind] = $resolved
        $health[$kind] = -not [string]::IsNullOrWhiteSpace($resolved) -and (Test-Path -LiteralPath $resolved -PathType Leaf)
    }
    return [pscustomobject]@{ Paths = $paths; Health = $health }
}

function Get-ValidationErrors {
    param([object]$Draft)
    $errors = [System.Collections.Generic.List[string]]::new()
    if ([int]$Draft.speechMaxCharacters -lt 0) { [void]$errors.Add('speechMaxCharacters must be at least 0.') }
    if ([int]$Draft.speechChunkCharacters -lt 1 -or [int]$Draft.speechChunkCharacters -gt 10000) { [void]$errors.Add('speechChunkCharacters must be between 1 and 10000.') }
    if ([int]$Draft.speechTtsTimeoutSeconds -lt 1 -or [int]$Draft.speechTtsTimeoutSeconds -gt 300) { [void]$errors.Add('speechTtsTimeoutSeconds must be between 1 and 300.') }
    if ([int]$Draft.speechTtsRetryCount -lt 0 -or [int]$Draft.speechTtsRetryCount -gt 5) { [void]$errors.Add('speechTtsRetryCount must be between 0 and 5.') }
    if ([int]$Draft.speechTtsRetryDelayMilliseconds -lt 0 -or [int]$Draft.speechTtsRetryDelayMilliseconds -gt 60000) { [void]$errors.Add('speechTtsRetryDelayMilliseconds must be between 0 and 60000.') }
    if ([int]$Draft.speechWorkerIdleSeconds -lt 1 -or [int]$Draft.speechWorkerIdleSeconds -gt 60) { [void]$errors.Add('speechWorkerIdleSeconds must be between 1 and 60.') }
    if ([int]$Draft.speechVolume -lt 0 -or [int]$Draft.speechVolume -gt 100) { [void]$errors.Add('speechVolume must be between 0 and 100.') }
    if ([string]$Draft.soundMode -notin @('always', 'background-only', 'foreground-only')) { [void]$errors.Add('soundMode is invalid.') }
    if ([string]$Draft.speechEngine -notin @('edge', 'system')) { [void]$errors.Add('speechEngine is invalid.') }
    if ([string]$Draft.edgeTtsVoice -notmatch '^[A-Za-z0-9-]+$') { [void]$errors.Add('edgeTtsVoice contains invalid characters.') }
    return @($errors)
}

function Merge-KnownSettings {
    param([object]$Target, [object]$Incoming)
    foreach ($name in $knownProperties) {
        $property = $Incoming.PSObject.Properties[$name]
        if (-not $property) { continue }
        if ($name -eq 'eventSwitches') {
            Merge-Map -Target $Target.eventSwitches -Source $property.Value
        } elseif ($name -eq 'needsInputKinds') {
            Merge-Map -Target $Target.needsInputKinds -Source $property.Value
        } elseif ($name -eq 'subagentChannels') {
            Merge-Map -Target $Target.subagentChannels -Source $property.Value
        } else {
            Set-PropertyValue -Object $Target -Name $name -Value $property.Value
        }
    }
    return $Target
}

function Convert-SettingsToJson {
    param([object]$Settings)
    return ($Settings | ConvertTo-Json -Depth 30)
}

function Quote-ProcessArgument {
    param([string]$Value)
    return '"' + ($Value -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"'
}

function Test-BuiltInAudioPlayer {
    param([string]$Path)
    return [string]::Equals([System.IO.Path]::GetFileName($Path), 'codex-audio-player.ps1', [System.StringComparison]::OrdinalIgnoreCase)
}

function Update-TestJob {
    param([string]$JobPath, [hashtable]$Values)
    $current = [ordered]@{}
    if (Test-Path -LiteralPath $JobPath) {
        $current = Get-Content -LiteralPath $JobPath -Raw | ConvertFrom-Json | ConvertTo-Json -Depth 10 | ConvertFrom-Json
    }
    foreach ($key in $Values.Keys) { Set-PropertyValue -Object $current -Name $key -Value $Values[$key] }
    $current | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $JobPath -Encoding utf8
}

function Stop-TestProcesses {
    param([object]$Job)
    foreach ($propertyName in @('pythonPid', 'playerPid')) {
        $property = $Job.PSObject.Properties[$propertyName]
        if ($property -and [int]$property.Value -gt 0) {
            Stop-Process -Id ([int]$property.Value) -Force -ErrorAction SilentlyContinue
        }
    }
}

try {
    switch ($Operation) {
        'Load' {
            $paths = Get-ResolvedPaths
            $snapshot = [ordered]@{
                Draft = Get-SettingsDraft
                Defaults = New-DefaultSettings
                Stamp = Get-SettingsStamp
                Paths = $paths.Paths
                Health = $paths.Health
                VoiceOptions = $voiceOptions
                HotkeyState = Get-HotkeyStateObject
            }
            Write-Result -Ok $true -Data $snapshot
        }
        'RestoreDefaults' {
            Write-Result -Ok $true -Data (New-DefaultSettings)
        }
        'Save' {
            $request = if ([string]::IsNullOrWhiteSpace($InputJson)) { throw 'Save requires InputJson.' } else { $InputJson | ConvertFrom-Json }
            $expectedStamp = [string]$request.expectedStamp
            $force = [bool]$request.force
            $actualStamp = Get-SettingsStamp
            if (-not $force -and $expectedStamp -ne $actualStamp) {
                Write-Result -Ok $false -Code 'conflict' -Message 'Settings changed outside this window.' -Data ([ordered]@{ Stamp = $actualStamp; Draft = Get-SettingsDraft })
                break
            }
            $incoming = $request.draft
            $runningListener = Get-HotkeyListenerProcess
            $previousSettingsContent = if (Test-Path -LiteralPath $settingsPath -PathType Leaf) { Get-Content -LiteralPath $settingsPath -Raw } else { $null }
            $hotkeyDefinition = Resolve-CodexSpeechHotkey -Hotkey ([string]$incoming.speechInterruptHotkey) -AllowDisabled
            if (-not $hotkeyDefinition.IsValid) {
                Write-Result -Ok $false -Code 'hotkey-validation' -Message ([string]$hotkeyDefinition.Message)
                break
            }
            Set-PropertyValue -Object $incoming -Name 'speechInterruptHotkey' -Value ([string]$hotkeyDefinition.Canonical)
            $currentHotkey = [string](Get-SettingsDraft).speechInterruptHotkey
            $currentDefinition = Resolve-CodexSpeechHotkey -Hotkey $currentHotkey -AllowDisabled
            $currentCanonical = if ($currentDefinition.IsValid) { [string]$currentDefinition.Canonical } else { $currentHotkey }
            $sameAsRunningHotkey = ($null -ne $runningListener) -and [string]::Equals(
                $currentCanonical,
                [string]$hotkeyDefinition.Canonical,
                [StringComparison]::OrdinalIgnoreCase
            )
            if (-not $hotkeyDefinition.IsDisabled -and -not $sameAsRunningHotkey) {
                $registrationProbe = Test-CodexSpeechHotkeyRegistration -Definition $hotkeyDefinition
                if (-not $registrationProbe.Available) {
                    Write-Result -Ok $false -Code 'hotkey-conflict' -Message ([string]$registrationProbe.Message)
                    break
                }
            }
            $errors = Get-ValidationErrors -Draft $incoming
            if ($errors.Count -gt 0) {
                Write-Result -Ok $false -Code 'validation' -Message ($errors -join ' ')
                break
            }
            $target = if (Test-Path -LiteralPath $settingsPath -PathType Leaf) { Get-SettingsObject } else { New-DefaultSettings }
            $targetDefaults = New-DefaultSettings
            foreach ($mapName in @('eventSwitches', 'needsInputKinds', 'subagentChannels')) {
                if (-not $target.PSObject.Properties[$mapName] -or $null -eq $target.$mapName) {
                    Set-PropertyValue -Object $target -Name $mapName -Value $targetDefaults.$mapName
                }
            }
            $merged = Merge-KnownSettings -Target $target -Incoming $incoming
            $json = Convert-SettingsToJson -Settings $merged
            New-Item -ItemType Directory -Force -Path $notifyRoot | Out-Null
            $tempPath = Join-Path $notifyRoot ('.settings-' + [guid]::NewGuid().ToString('N') + '.tmp')
            $backupPath = "$settingsPath.backup-$(Get-Date -Format 'yyyyMMdd-HHmmss')-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
            [System.IO.File]::WriteAllText($tempPath, $json + [Environment]::NewLine, [System.Text.UTF8Encoding]::new($false))
            try {
                if (Test-Path -LiteralPath $settingsPath -PathType Leaf) {
                    [System.IO.File]::Replace($tempPath, $settingsPath, $backupPath, $true)
                } else {
                    Move-Item -LiteralPath $tempPath -Destination $settingsPath -Force
                }
            } finally {
                Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue
            }
            if ($null -ne $runningListener) {
                $listenerStopped = Stop-HotkeyListener
                $startResult = if ($listenerStopped) { Start-HotkeyListener } else { [pscustomobject]@{ Ok = $false; Message = 'The running hotkey listener could not be stopped.'; ProcessId = $runningListener.Id } }
                if (-not $startResult.Ok) {
                    [void](Stop-HotkeyListener)
                    Restore-SettingsContent -Content $previousSettingsContent
                    $rollbackStart = Start-HotkeyListener
                    $rollbackMessage = if ($rollbackStart.Ok) { '' } else { ' The previous listener also failed to restart: ' + [string]$rollbackStart.Message }
                    Write-Result -Ok $false -Code 'hotkey-apply-failed' -Message ([string]$startResult.Message + $rollbackMessage)
                    break
                }
            }
            Write-Result -Ok $true -Data ([ordered]@{ Stamp = Get-SettingsStamp; BackupPath = $backupPath; HotkeyState = Get-HotkeyStateObject })
        }
        'CleanupBackups' {
            $backups = @(Get-ChildItem -LiteralPath $notifyRoot -Filter 'settings.json.backup-*' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
            $removed = 0
            if ($backups.Count -gt 1) {
                foreach ($backup in $backups | Select-Object -Skip 1) {
                    Remove-Item -LiteralPath $backup.FullName -Force
                    $removed++
                }
            }
            Write-Result -Ok $true -Data ([ordered]@{ Count = $removed })
        }
        'GetSpeechState' {
            Write-Result -Ok $true -Data (Get-SpeechStateObject)
        }
        'StopSpeech' {
            if (Test-Path -LiteralPath $stopSpeechPath -PathType Leaf) {
                & $stopSpeechPath *> $null
            } else {
                Remove-Item -LiteralPath $speechStatePath -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath (Join-Path $notifyRoot 'speech-job.json') -Force -ErrorAction SilentlyContinue
            }
            Write-Result -Ok $true
        }
        'CancelVoiceTest' {
            $request = if ([string]::IsNullOrWhiteSpace($InputJson)) { throw 'CancelVoiceTest requires InputJson.' } else { $InputJson | ConvertFrom-Json }
            $jobRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('codex-settings-test-' + [string]$request.jobId)
            $jobPath = Join-Path $jobRoot 'job.json'
            if (Test-Path -LiteralPath $jobPath) {
                $job = Get-Content -LiteralPath $jobPath -Raw | ConvertFrom-Json
                Stop-TestProcesses -Job $job
            }
            if (Test-Path -LiteralPath $jobRoot) { Remove-Item -LiteralPath $jobRoot -Recurse -Force -ErrorAction SilentlyContinue }
            Write-Result -Ok $true
        }
        'TestVoice' {
            $request = if ([string]::IsNullOrWhiteSpace($InputJson)) { throw 'TestVoice requires InputJson.' } else { $InputJson | ConvertFrom-Json }
            $jobId = [string]$request.jobId
            if ($jobId -notmatch '^[a-zA-Z0-9-]+$') { throw 'Invalid test job id.' }
            $jobRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('codex-settings-test-' + $jobId)
            $jobPath = Join-Path $jobRoot 'job.json'
            $audioPath = Join-Path $jobRoot 'test.mp3'
            New-Item -ItemType Directory -Force -Path $jobRoot | Out-Null
            Update-TestJob -JobPath $jobPath -Values @{ jobId = $jobId; audioPath = $audioPath; pythonPid = 0; playerPid = 0 }
            try {
                $draft = Get-SettingsDraft
                $paths = Get-ResolvedPaths
                $python = [string]$request.pythonPath
                $player = [string]$request.playerPath
                if ([string]::IsNullOrWhiteSpace($python) -or -not (Test-Path -LiteralPath $python -PathType Leaf)) {
                    $python = [string]$paths.Paths.edgeTtsPython
                }
                if ([string]::IsNullOrWhiteSpace($player) -or -not (Test-Path -LiteralPath $player -PathType Leaf)) {
                    $player = [string]$paths.Paths.edgeTtsPlayer
                }
                $ttsScript = Join-Path $notifyRoot 'codex-edge-tts.py'
                if ([string]::IsNullOrWhiteSpace($python) -or -not (Test-Path -LiteralPath $python -PathType Leaf)) { throw 'Python was not found.' }
                if ([string]::IsNullOrWhiteSpace($player) -or -not (Test-Path -LiteralPath $player -PathType Leaf)) { throw 'No audio player was found.' }
                if (-not (Test-Path -LiteralPath $ttsScript -PathType Leaf)) { throw "Missing TTS script: $ttsScript" }
                $pythonArguments = @(
                    (Quote-ProcessArgument $ttsScript), '--voice', (Quote-ProcessArgument ([string]$request.voice)),
                    '--output', (Quote-ProcessArgument $audioPath), '--rate', (Quote-ProcessArgument ([string]$request.rate)),
                    '--volume', (Quote-ProcessArgument ([string]$request.volume)), '--pitch', (Quote-ProcessArgument ([string]$request.pitch)),
                    '--text', (Quote-ProcessArgument 'Codex 通知测试，在线朗读正常。')
                ) -join ' '
                $pythonProcess = Start-Process -FilePath $python -ArgumentList $pythonArguments -WindowStyle Hidden -PassThru
                Update-TestJob -JobPath $jobPath -Values @{ pythonPid = $pythonProcess.Id }
                $pythonProcess.WaitForExit()
                Update-TestJob -JobPath $jobPath -Values @{ pythonExit = $pythonProcess.ExitCode }
                if ($pythonProcess.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $audioPath -PathType Leaf)) { throw 'Edge online speech generation failed.' }
                if (Test-BuiltInAudioPlayer -Path $player) {
                    $powerShellPath = Join-Path $PSHOME 'pwsh.exe'
                    if (-not (Test-Path -LiteralPath $powerShellPath -PathType Leaf)) { throw 'PowerShell was not found for the built-in audio player.' }
                    $playerArguments = @(
                        (Quote-ProcessArgument '-NoLogo'), (Quote-ProcessArgument '-NoProfile'),
                        (Quote-ProcessArgument '-NonInteractive'), (Quote-ProcessArgument '-ExecutionPolicy'),
                        (Quote-ProcessArgument 'Bypass'), (Quote-ProcessArgument '-File'),
                        (Quote-ProcessArgument $player), (Quote-ProcessArgument '-AudioPath'),
                        (Quote-ProcessArgument $audioPath)
                    ) -join ' '
                    $playerProcess = Start-Process -FilePath $powerShellPath -ArgumentList $playerArguments -WindowStyle Hidden -PassThru
                } else {
                    $playerArguments = (Quote-ProcessArgument '-nodisp') + ' ' + (Quote-ProcessArgument '-autoexit') + ' ' + (Quote-ProcessArgument '-loglevel') + ' ' + (Quote-ProcessArgument 'quiet') + ' ' + (Quote-ProcessArgument $audioPath)
                    $playerProcess = Start-Process -FilePath $player -ArgumentList $playerArguments -WindowStyle Hidden -PassThru
                }
                Update-TestJob -JobPath $jobPath -Values @{ playerPid = $playerProcess.Id }
                $playerProcess.WaitForExit()
                Update-TestJob -JobPath $jobPath -Values @{ playerExit = $playerProcess.ExitCode }
                if ($playerProcess.ExitCode -ne 0) { throw 'Audio playback failed.' }
                Write-Result -Ok $true
            } finally {
                if (Test-Path -LiteralPath $jobRoot) { Remove-Item -LiteralPath $jobRoot -Recurse -Force -ErrorAction SilentlyContinue }
            }
        }
    }
} catch {
    Write-Result -Ok $false -Code 'error' -Message $_.Exception.Message
    exit 1
}
