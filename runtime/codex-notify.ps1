param(
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$RawArgs
)

$ErrorActionPreference = 'SilentlyContinue'
$notifyRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$pathHelper = Join-Path $notifyRoot 'notify-paths.ps1'
if (Test-Path -LiteralPath $pathHelper) {
    . $pathHelper
}
$settingsPath = Join-Path $notifyRoot 'settings.json'
$jobPath = Join-Path $notifyRoot 'speech-job.json'
$workerScript = Join-Path $notifyRoot 'codex-speech-worker.ps1'
$workerPidPath = Join-Path $notifyRoot 'speech-worker.pid'
$jobMutexName = 'Local\CodexSpeechJobFile'

$settings = [ordered]@{
    settingsSchemaVersion = 2
    uiLanguage = 'auto'
    enabled = $true
    forwardToNativeHelper = $true
    nativeHelper = ''
    sound = $true
    soundMode = 'background-only'
    soundEvents = @('needs-input', 'failed', 'cancelled', 'partial', 'completed')
    speech = $true
    speechEvents = @('needs-input', 'failed', 'cancelled', 'partial', 'completed')
    speechReadResponse = $true
    speechResponseEvents = @('needs-input', 'failed', 'cancelled', 'partial', 'completed')
    subagentChannels = @{
        sound = $false
        statusSpeech = $false
        responseSpeech = $false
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
    eventSwitches = @{
        'needs-input' = $true
        failed = $true
        cancelled = $true
        partial = $true
        completed = $true
    }
    needsInputKinds = @{
        question = $true
        approval = $true
        permissions = $true
        login = $true
        captcha = $true
    }
}

function Get-MapBool {
    param(
        [object]$Map,
        [string]$Key
    )

    if ($null -eq $Map) {
        return $null
    }
    if ($Map -is [hashtable] -and $Map.ContainsKey($Key)) {
        return [bool]$Map[$Key]
    }
    $property = $Map.PSObject.Properties[$Key]
    if ($property) {
        return [bool]$property.Value
    }
    return $null
}

function Test-ListEnabled {
    param(
        [object]$List,
        [string]$Value
    )

    return @($List | ForEach-Object { [string]$_ }) -contains $Value
}

function Test-MapEnabled {
    param(
        [object]$Map,
        [string]$Key
    )

    $value = Get-MapBool -Map $Map -Key $Key
    if ($null -eq $value) {
        return $true
    }
    return $value
}

function ConvertTo-CodexThreadSource {
    param([object]$Value)

    if ($null -eq $Value) {
        return ''
    }
    if ($Value -is [bool]) {
        if ([bool]$Value) {
            return 'subagent'
        }
        return 'user'
    }

    $source = ([string]$Value).Trim()
    if ($source -match '(?i)^subagent(?:[-_]|$)') {
        return 'subagent'
    }
    if ($source -match '(?i)^(?:user|main|root|interactive)(?:[-_]|$)') {
        return 'user'
    }
    return ''
}

function Get-CodexHomePath {
    $configuredHome = [Environment]::GetEnvironmentVariable('CODEX_HOME')
    if (-not [string]::IsNullOrWhiteSpace($configuredHome)) {
        return $configuredHome
    }

    $userProfile = [Environment]::GetEnvironmentVariable('USERPROFILE')
    if ([string]::IsNullOrWhiteSpace($userProfile)) {
        $userProfile = [Environment]::GetFolderPath('UserProfile')
    }
    return Join-Path $userProfile '.codex'
}

function Get-CodexSessionThreadSource {
    param([string]$ThreadId)

    if ([string]::IsNullOrWhiteSpace($ThreadId) -or $ThreadId -notmatch '^[A-Za-z0-9_-]{8,200}$') {
        return ''
    }

    $sessionsRoot = Join-Path (Get-CodexHomePath) 'sessions'
    if (-not (Test-Path -LiteralPath $sessionsRoot -PathType Container)) {
        return ''
    }

    try {
        $sessionFiles = Get-ChildItem -LiteralPath $sessionsRoot -Recurse -File -Filter ('*-' + $ThreadId + '.jsonl') -ErrorAction SilentlyContinue
        foreach ($sessionFile in $sessionFiles) {
            $metadataLine = Get-Content -LiteralPath $sessionFile.FullName -TotalCount 1 -ErrorAction SilentlyContinue
            if ([string]::IsNullOrWhiteSpace($metadataLine)) {
                continue
            }
            try {
                $metadata = $metadataLine | ConvertFrom-Json
                if ([string]$metadata.type -ne 'session_meta' -or $null -eq $metadata.payload) {
                    continue
                }
                $metadataId = [string]$metadata.payload.id
                if (-not [string]::IsNullOrWhiteSpace($metadataId) -and $metadataId -ne $ThreadId) {
                    continue
                }
                return [string]$metadata.payload.thread_source
            } catch {
                continue
            }
        }
    } catch {
        # Session metadata is only a best-effort compatibility lookup.
    }
    return ''
}

function Get-CodexPayloadThreadSource {
    param([object]$Payload)

    foreach ($fieldName in @(
            'is_subagent', 'is-subagent', 'isSubagent',
            'thread_source', 'thread-source', 'threadSource',
            'session_source', 'session-source', 'sessionSource',
            'agent_type', 'agent-type', 'agentType'
        )) {
        $property = $Payload.PSObject.Properties[$fieldName]
        if ($property) {
            $source = ConvertTo-CodexThreadSource -Value $property.Value
            if (-not [string]::IsNullOrWhiteSpace($source)) {
                return $source
            }
        }
    }

    foreach ($fieldName in @('source', 'subagent')) {
        $property = $Payload.PSObject.Properties[$fieldName]
        if ($property) {
            $source = ConvertTo-CodexThreadSource -Value $property.Value
            if (-not [string]::IsNullOrWhiteSpace($source)) {
                return $source
            }
        }
    }

    foreach ($fieldName in @('thread-id', 'thread_id', 'threadId')) {
        $property = $Payload.PSObject.Properties[$fieldName]
        if (-not $property) {
            continue
        }
        $threadSource = Get-CodexSessionThreadSource -ThreadId ([string]$property.Value)
        $source = ConvertTo-CodexThreadSource -Value $threadSource
        if (-not [string]::IsNullOrWhiteSpace($source)) {
            return $source
        }
    }
    return 'unknown'
}

function Test-CodexForeground {
    try {
        if (-not ('CodexNotifyNativeMethods' -as [type])) {
            Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class CodexNotifyNativeMethods {
    [DllImport("user32.dll")]
    public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")]
    public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint processId);
}
'@
        }
        $handle = [CodexNotifyNativeMethods]::GetForegroundWindow()
        [uint32]$processId = 0
        [void][CodexNotifyNativeMethods]::GetWindowThreadProcessId($handle, [ref]$processId)
        if ($processId -eq 0) {
            return $false
        }
        $processName = (Get-Process -Id $processId -ErrorAction Stop).ProcessName
        return $processName -match '(?i)chatgpt|codex'
    } catch {
        return $false
    }
}

function ConvertTo-Category {
    param([string]$Value)

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return ''
    }

    $key = $Value.Trim().ToLowerInvariant() -replace '[\s_]+', '-'
    switch ($key) {
        { $_ -in @('needs-input', 'needsinput', 'needs-response', 'question', 'approval') } { return 'needs-input' }
        { $_ -in @('failed', 'failure', 'error') } { return 'failed' }
        { $_ -in @('cancelled', 'canceled', 'cancel', 'interrupted', 'stopped') } { return 'cancelled' }
        { $_ -in @('partial', 'incomplete') } { return 'partial' }
        { $_ -in @('completed', 'complete', 'success', 'succeeded', 'done') } { return 'completed' }
    }
    return ''
}

function Get-ExplicitCategory {
    param([object]$Payload)

    foreach ($fieldName in @('status', 'eventStatus', 'category', 'event', 'result')) {
        $property = $Payload.PSObject.Properties[$fieldName]
        if ($property) {
            $category = ConvertTo-Category -Value ([string]$property.Value)
            if (-not [string]::IsNullOrWhiteSpace($category)) {
                return $category
            }
        }
    }
    return ''
}

function Get-Category {
    param(
        [object]$Payload,
        [string]$AssistantText
    )

    $explicitCategory = Get-ExplicitCategory -Payload $Payload
    if (-not [string]::IsNullOrWhiteSpace($explicitCategory)) {
        return $explicitCategory
    }

    if ($AssistantText -match '(需要你|请你|请回复|需要回复|等待你的|需要输入|请确认|选择一个|授权|权限|验证码|登录|permission|approval|approve|confirm|needs? input|waiting for your|captcha|sign[ -]?in|log[ -]?in)') {
        return 'needs-input'
    }
    if ($AssistantText -match '(取消|中断|中止|cancell?ed|interrupt(?:ed)?|stopped by user)') {
        return 'cancelled'
    }
    if ($AssistantText -match '(失败|错误|异常|无法|报错|failed|failure|error|unable|exception)') {
        return 'failed'
    }
    if ($AssistantText -match '(部分完成|未完全|尚有|partial|incomplete)') {
        return 'partial'
    }
    return 'completed'
}

function ConvertTo-SpeechText {
    param(
        [string]$Text,
        [int]$MaxCharacters = 0
    )

    if ([string]::IsNullOrWhiteSpace($Text)) {
        return ''
    }

    $backtick = [char]96
    $clean = $Text -replace '\r\n?', [Environment]::NewLine
    $clean = [regex]::Replace($clean, "$backtick$backtick$backtick(?s:.*?)$backtick$backtick$backtick", '代码内容已省略。')
    $clean = [regex]::Replace($clean, '!\[([^\]]*)\]\([^)]*\)', '$1')
    $clean = [regex]::Replace($clean, '\[([^\]]+)\]\([^)]*\)', '$1')
    $clean = [regex]::Replace($clean, 'https?://\S+', '链接')
    $clean = [regex]::Replace($clean, '(?m)^[ \t]*#{1,6}[ \t]*', '')
    $clean = [regex]::Replace($clean, '(?m)^[ \t]*[-*+][ \t]+', '')
    $clean = [regex]::Replace($clean, '\*\*\*([^*\r\n]+)\*\*\*', '$1')
    $clean = [regex]::Replace($clean, '\*\*([^*\r\n]+)\*\*', '$1')
    $clean = [regex]::Replace($clean, '(?<!\w)\*([^*\r\n]+)\*(?!\w)', '$1')
    $clean = [regex]::Replace($clean, '__([^_\r\n]+)__', '$1')
    $clean = [regex]::Replace($clean, '_(\S[^_\r\n]*\S)_', '$1')
    $clean = [regex]::Replace($clean, '~~([^~\r\n]+)~~', '$1')
    $clean = [regex]::Replace($clean, "$backtick([^$backtick]*)$backtick", '$1')
    $clean = [regex]::Replace($clean, '[ \t]{2,}', ' ')
    $clean = [regex]::Replace($clean, '(\r?\n){3,}', [Environment]::NewLine + [Environment]::NewLine)
    $clean = $clean.Trim()

    if ($MaxCharacters -gt 0 -and $clean.Length -gt $MaxCharacters) {
        $clean = $clean.Substring(0, $MaxCharacters).TrimEnd() + '。其余内容请在 Codex 中查看。'
    }
    return $clean
}

function Start-NativeForwarder {
    param(
        [string]$Executable,
        [string]$PayloadText
    )

    try {
        $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
        $startInfo.FileName = $Executable
        $startInfo.UseShellExecute = $false
        $startInfo.CreateNoWindow = $true
        [void]$startInfo.ArgumentList.Add('turn-ended')
        [void]$startInfo.ArgumentList.Add($PayloadText)
        [void][System.Diagnostics.Process]::Start($startInfo)
    } catch {
        # Native notification forwarding is best effort.
    }
}

function Start-SpeechWorker {
    if (-not (Test-Path -LiteralPath $workerScript)) {
        return
    }

    $launchMutex = [System.Threading.Mutex]::new($false, 'Local\CodexSpeechWorkerLaunch')
    $ownsMutex = $false
    try {
        try {
            $ownsMutex = $launchMutex.WaitOne(2000)
        } catch [System.Threading.AbandonedMutexException] {
            $ownsMutex = $true
        }
        if (-not $ownsMutex) {
            return
        }

        $workerAlive = $false
        $workerPid = 0
        if (Test-Path -LiteralPath $workerPidPath) {
            $workerPidText = (Get-Content -LiteralPath $workerPidPath -Raw).Trim()
            if ([int]::TryParse($workerPidText, [ref]$workerPid) -and $workerPid -gt 0) {
                $workerProcess = Get-Process -Id $workerPid -ErrorAction SilentlyContinue
                if ($workerProcess -and $workerProcess.ProcessName -match '(?i)pwsh|powershell') {
                    $workerAlive = $true
                }
            }
        }

        if (-not $workerAlive) {
            Remove-Item -LiteralPath $workerPidPath -Force -ErrorAction SilentlyContinue
            $pwsh = Join-Path $PSHOME 'pwsh.exe'
            if (-not (Test-Path -LiteralPath $pwsh)) {
                $pwsh = (Get-Command pwsh -ErrorAction SilentlyContinue).Source
            }
            if (-not [string]::IsNullOrWhiteSpace($pwsh)) {
                Start-Process -FilePath $pwsh -ArgumentList @(
                    '-NoLogo',
                    '-NoProfile',
                    '-WindowStyle',
                    'Hidden',
                    '-ExecutionPolicy',
                    'Bypass',
                    '-File',
                    $workerScript
                ) -WindowStyle Hidden | Out-Null
            }
        }
    } catch {
        # The worker is best effort and must not block Codex.
    } finally {
        if ($ownsMutex) {
            try { $launchMutex.ReleaseMutex() } catch { }
        }
        $launchMutex.Dispose()
    }
}

function Submit-SpeechJob {
    param(
        [string]$Text,
        [string]$Category,
        [string]$TaskName
    )

    if ([string]::IsNullOrWhiteSpace($Text)) {
        return
    }

    $job = [ordered]@{
        version = 1
        jobId = [guid]::NewGuid().ToString('N')
        createdAt = [DateTime]::UtcNow.ToString('o')
        category = $Category
        taskName = $TaskName
        text = $Text
    }
    $temporaryJobPath = Join-Path $notifyRoot ('speech-job-{0}.tmp' -f ([guid]::NewGuid().ToString('N')))
    $jobMutex = [System.Threading.Mutex]::new($false, $jobMutexName)
    $ownsJobMutex = $false
    try {
        try {
            $ownsJobMutex = $jobMutex.WaitOne(2000)
        } catch [System.Threading.AbandonedMutexException] {
            $ownsJobMutex = $true
        }
        if (-not $ownsJobMutex) {
            return
        }
        $json = $job | ConvertTo-Json -Depth 5
        [System.IO.File]::WriteAllText($temporaryJobPath, $json, [System.Text.UTF8Encoding]::new($false))
        [System.IO.File]::Move($temporaryJobPath, $jobPath, $true)
        Start-SpeechWorker
    } catch {
        # Speech is optional and must not interrupt Codex.
    } finally {
        Remove-Item -LiteralPath $temporaryJobPath -Force -ErrorAction SilentlyContinue
        if ($ownsJobMutex) {
            try { $jobMutex.ReleaseMutex() } catch { }
        }
        $jobMutex.Dispose()
    }
}

if (Test-Path -LiteralPath $settingsPath) {
    try {
        $loaded = Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json
        foreach ($property in $loaded.PSObject.Properties) {
            if ($property.Name -eq 'eventSwitches' -and $property.Value) {
                $switches = @{}
                foreach ($item in $property.Value.PSObject.Properties) {
                    $switches[$item.Name] = [bool]$item.Value
                }
                $settings.eventSwitches = $switches
            } elseif ($property.Name -eq 'needsInputKinds' -and $property.Value) {
                $kinds = @{}
                foreach ($item in $property.Value.PSObject.Properties) {
                    $kinds[$item.Name] = [bool]$item.Value
                }
                $settings.needsInputKinds = $kinds
            } else {
                $settings[$property.Name] = $property.Value
            }
        }
    } catch {
        # Keep safe defaults if the optional settings file is malformed.
    }
}

foreach ($pathKey in @('nativeHelper', 'edgeTtsPython', 'edgeTtsPlayer')) {
    $configuredPath = [string]$settings[$pathKey]
    if (-not [string]::IsNullOrWhiteSpace($configuredPath) -and (Test-Path -LiteralPath $configuredPath -PathType Leaf)) {
        continue
    }
    if ($null -eq $pathDefaults) { $pathDefaults = Get-NotifyPathDefaults }
    $settings[$pathKey] = [string]$pathDefaults[$pathKey]
}

if (-not [bool]$settings.enabled) {
    exit 0
}

$payloadText = ($RawArgs -join ' ').Trim()
if ([string]::IsNullOrWhiteSpace($payloadText)) {
    exit 0
}

try {
    $payload = $payloadText | ConvertFrom-Json
} catch {
    exit 0
}

$eventType = [string]$payload.type
if ($eventType -and $eventType -notin @('agent-turn-complete', 'turn-ended')) {
    exit 0
}

$threadSource = Get-CodexPayloadThreadSource -Payload $payload

$assistantText = [string]$payload.'last-assistant-message'
$taskName = [string]$payload.cwd
if ([string]::IsNullOrWhiteSpace($taskName)) {
    $taskName = 'Codex 任务'
} else {
    $taskName = Split-Path -Leaf (($taskName -replace '[\\/]+$', ''))
    if ([string]::IsNullOrWhiteSpace($taskName)) {
        $taskName = 'Codex 任务'
    }
}

$category = Get-Category -Payload $payload -AssistantText $assistantText
if (-not (Test-MapEnabled -Map $settings.eventSwitches -Key $category)) {
    exit 0
}

$needsInputKind = 'question'
if ($category -eq 'needs-input') {
    if ($assistantText -match '(验证码|captcha)') {
        $needsInputKind = 'captcha'
    } elseif ($assistantText -match '(登录|登陆|sign[ -]?in|log[ -]?in|login)') {
        $needsInputKind = 'login'
    } elseif ($assistantText -match '(权限|授权|permission|access)') {
        $needsInputKind = 'permissions'
    } elseif ($assistantText -match '(批准|审批|approval|approve|confirm|确认)') {
        $needsInputKind = 'approval'
    }
    if (-not (Test-MapEnabled -Map $settings.needsInputKinds -Key $needsInputKind)) {
        exit 0
    }
}

if ([bool]$settings.forwardToNativeHelper -and (Test-Path -LiteralPath ([string]$settings.nativeHelper))) {
    Start-NativeForwarder -Executable ([string]$settings.nativeHelper) -PayloadText $payloadText
}

$soundMode = ([string]$settings.soundMode).ToLowerInvariant()
$audioAllowed = switch ($soundMode) {
    'always' { $true }
    'foreground-only' { Test-CodexForeground }
    default { -not (Test-CodexForeground) }
}

$soundChannelEnabled = [bool]$settings.sound -and (Test-ListEnabled -List $settings.soundEvents -Value $category)
$statusSpeechEnabled = Test-ListEnabled -List $settings.speechEvents -Value $category
$responseSpeechEnabled = [bool]$settings.speechReadResponse -and (Test-ListEnabled -List $settings.speechResponseEvents -Value $category)

if ($threadSource -eq 'subagent') {
    $soundChannelEnabled = $soundChannelEnabled -and [bool](Get-MapBool -Map $settings.subagentChannels -Key 'sound')
    $statusSpeechEnabled = $statusSpeechEnabled -and [bool](Get-MapBool -Map $settings.subagentChannels -Key 'statusSpeech')
    $responseSpeechEnabled = $responseSpeechEnabled -and [bool](Get-MapBool -Map $settings.subagentChannels -Key 'responseSpeech')
} elseif ($threadSource -eq 'unknown') {
    # Strict mode: without confirmed user/subagent metadata, never create local audio.
    $soundChannelEnabled = $false
    $statusSpeechEnabled = $false
    $responseSpeechEnabled = $false
}

if ($soundChannelEnabled -and $audioAllowed) {
    try {
        switch ($category) {
            'needs-input' { [System.Media.SystemSounds]::Exclamation.Play() }
            'failed' { [System.Media.SystemSounds]::Hand.Play() }
            'cancelled' { [System.Media.SystemSounds]::Beep.Play() }
            'partial' { [System.Media.SystemSounds]::Exclamation.Play() }
            default { [System.Media.SystemSounds]::Asterisk.Play() }
        }
    } catch {
        # Sound is optional and must not interrupt Codex.
    }
}

if (-not [bool]$settings.speech -or -not $audioAllowed -or (-not $statusSpeechEnabled -and -not $responseSpeechEnabled)) {
    exit 0
}

$labels = @{
    'needs-input' = '需要你的回复'
    failed = '任务失败'
    cancelled = '任务已取消或中断'
    partial = '任务部分完成'
    completed = '任务已完成'
}
$speechParts = @()
if ($statusSpeechEnabled) {
    $statusSpeaker = if ($threadSource -eq 'subagent') { '子 agent' } else { 'Codex' }
    $speechParts += '{0}，{1}，{2}' -f $statusSpeaker, $taskName, $labels[$category]
}
if ($responseSpeechEnabled) {
    $responseText = ConvertTo-SpeechText -Text $assistantText -MaxCharacters ([int]$settings.speechMaxCharacters)
    if (-not [string]::IsNullOrWhiteSpace($responseText)) {
        $speechParts += '回复内容：' + $responseText
    }
}

Submit-SpeechJob -Text ($speechParts -join ([Environment]::NewLine + [Environment]::NewLine)) -Category $category -TaskName $taskName
