[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$testRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('codex-notify-subagent-' + [guid]::NewGuid().ToString('N'))
$previousCodexHome = [Environment]::GetEnvironmentVariable('CODEX_HOME', 'Process')

function Write-SessionMetadata {
    param(
        [string]$SessionsRoot,
        [string]$ThreadId,
        [string]$ThreadSource
    )

    $sessionDirectory = Join-Path $SessionsRoot '2026\08\11'
    New-Item -ItemType Directory -Force -Path $sessionDirectory | Out-Null
    $metadata = [ordered]@{
        timestamp = '2026-08-11T00:00:00.000Z'
        type = 'session_meta'
        payload = [ordered]@{
            session_id = $ThreadId
            id = $ThreadId
            thread_source = $ThreadSource
        }
    }
    $sessionPath = Join-Path $sessionDirectory ('rollout-2026-08-11T00-00-00-' + $ThreadId + '.jsonl')
    $json = $metadata | ConvertTo-Json -Compress -Depth 10
    [System.IO.File]::WriteAllText($sessionPath, $json, [System.Text.UTF8Encoding]::new($false))
}

function Write-TestSettings {
    param([object]$Settings)

    $settingsJson = $Settings | ConvertTo-Json -Depth 10
    [System.IO.File]::WriteAllText((Join-Path $testRoot 'settings.json'), $settingsJson, [System.Text.UTF8Encoding]::new($false))
}

function Clear-SpeechJob {
    Remove-Item -LiteralPath (Join-Path $testRoot 'speech-job.json') -Force -ErrorAction SilentlyContinue
}

function Invoke-Notify {
    param(
        [string]$NotifyPath,
        [string]$PwshPath,
        [string]$ThreadId,
        [string]$Message,
        [hashtable]$ExtraPayload = @{}
    )

    $payloadObject = [ordered]@{
        type = 'agent-turn-complete'
        cwd = 'notify-subagent-filter-smoke'
        'thread-id' = $ThreadId
        'last-assistant-message' = $Message
    }
    foreach ($key in $ExtraPayload.Keys) {
        $payloadObject[$key] = $ExtraPayload[$key]
    }
    $payload = $payloadObject | ConvertTo-Json -Compress
    & $PwshPath -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $NotifyPath $payload | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw "notify adapter exited with code $LASTEXITCODE"
    }
}

function Assert-NoSpeechJob {
    param([string]$Message)

    Start-Sleep -Milliseconds 250
    if (Test-Path -LiteralPath (Join-Path $testRoot 'speech-job.json') -PathType Leaf) {
        throw $Message
    }
}

function Read-SpeechJob {
    $jobPath = Join-Path $testRoot 'speech-job.json'
    $deadline = (Get-Date).AddSeconds(3)
    while ((Get-Date) -lt $deadline -and -not (Test-Path -LiteralPath $jobPath -PathType Leaf)) {
        Start-Sleep -Milliseconds 50
    }
    if (-not (Test-Path -LiteralPath $jobPath -PathType Leaf)) {
        throw 'Expected speech-job.json was not created.'
    }
    return Get-Content -LiteralPath $jobPath -Raw | ConvertFrom-Json
}

try {
    New-Item -ItemType Directory -Force -Path $testRoot | Out-Null
    foreach ($fileName in @('codex-notify.ps1', 'notify-paths.ps1')) {
        Copy-Item -LiteralPath (Join-Path $projectRoot ('runtime\' + $fileName)) -Destination (Join-Path $testRoot $fileName)
    }

    $workerPath = Join-Path $testRoot 'codex-speech-worker.ps1'
    [System.IO.File]::WriteAllText($workerPath, "param()`nexit 0`n", [System.Text.UTF8Encoding]::new($false))

    $settings = [ordered]@{
        settingsSchemaVersion = 2
        enabled = $true
        forwardToNativeHelper = $false
        nativeHelper = ''
        sound = $true
        soundMode = 'always'
        soundEvents = @('completed')
        speech = $true
        speechEvents = @('completed')
        speechReadResponse = $true
        speechResponseEvents = @('completed')
        subagentChannels = [ordered]@{
            sound = $false
            statusSpeech = $false
            responseSpeech = $false
        }
        speechMaxCharacters = 12
        speechChunkCharacters = 7
        eventSwitches = @{ completed = $true }
        needsInputKinds = @{}
    }
    Write-TestSettings -Settings $settings

    $codexHome = Join-Path $testRoot 'codex-home'
    $sessionsRoot = Join-Path $codexHome 'sessions'
    $subagentThreadId = '019ff052-ca2a-7242-8686-399619d1e40f-subagent'
    $userThreadId = '019ff052-ca2a-7242-8686-399619d1e40f-user'
    Write-SessionMetadata -SessionsRoot $sessionsRoot -ThreadId $subagentThreadId -ThreadSource 'subagent'
    Write-SessionMetadata -SessionsRoot $sessionsRoot -ThreadId $userThreadId -ThreadSource 'user'
    [Environment]::SetEnvironmentVariable('CODEX_HOME', $codexHome, 'Process')

    $notifyPath = Join-Path $testRoot 'codex-notify.ps1'
    $pwshPath = Join-Path $PSHOME 'pwsh.exe'

    Invoke-Notify -NotifyPath $notifyPath -PwshPath $pwshPath -ThreadId $subagentThreadId -Message '子 agent 的内部结果，不应进入任何本地朗读通道。'
    Assert-NoSpeechJob -Message 'Subagent completion incorrectly created speech-job.json with all channels disabled.'

    $settings.subagentChannels.statusSpeech = $true
    Write-TestSettings -Settings $settings
    Invoke-Notify -NotifyPath $notifyPath -PwshPath $pwshPath -ThreadId $subagentThreadId -Message '状态通道应该只播报子 agent 状态。'
    $job = Read-SpeechJob
    if ([string]$job.text -notmatch '^子 agent，') {
        throw 'Subagent status speech did not use the explicit 子 agent wording.'
    }
    if ([string]$job.text -match '回复内容：') {
        throw 'Subagent response speech was enabled while only statusSpeech was enabled.'
    }

    Clear-SpeechJob
    $settings.subagentChannels.statusSpeech = $false
    $settings.subagentChannels.responseSpeech = $true
    Write-TestSettings -Settings $settings
    Invoke-Notify -NotifyPath $notifyPath -PwshPath $pwshPath -ThreadId $subagentThreadId -Message '这是需要截断的子 agent 回复内容。'
    $job = Read-SpeechJob
    if ([string]$job.text -notmatch '^回复内容：') {
        throw 'Subagent response speech did not use the response channel.'
    }
    if ([string]$job.text -notmatch '其余内容请在 Codex 中查看') {
        throw 'Subagent response speech did not reuse the main response length setting.'
    }

    Clear-SpeechJob
    $settings.subagentChannels.statusSpeech = $true
    $settings.subagentChannels.responseSpeech = $false
    Write-TestSettings -Settings $settings
    Invoke-Notify -NotifyPath $notifyPath -PwshPath $pwshPath -ThreadId 'direct-subagent-thread' -Message '显式标记的子 agent 结果。' -ExtraPayload @{ thread_source = 'subagent' }
    $job = Read-SpeechJob
    if ([string]$job.text -notmatch '^子 agent，') {
        throw 'Explicitly marked subagent completion was not classified as a subagent.'
    }

    Clear-SpeechJob
    Invoke-Notify -NotifyPath $notifyPath -PwshPath $pwshPath -ThreadId $userThreadId -Message '主 agent 的最终回复，应使用普通 Codex 状态。'
    $job = Read-SpeechJob
    if ([string]$job.text -notmatch '^Codex，') {
        throw 'User-thread completion did not retain the normal Codex status wording.'
    }

    Clear-SpeechJob
    $settings.subagentChannels.sound = $true
    $settings.subagentChannels.statusSpeech = $true
    $settings.subagentChannels.responseSpeech = $true
    Write-TestSettings -Settings $settings
    Invoke-Notify -NotifyPath $notifyPath -PwshPath $pwshPath -ThreadId 'unknown-thread-without-metadata' -Message '无法确认来源的事件必须严格静默。'
    Assert-NoSpeechJob -Message 'Unknown thread source incorrectly created a local speech job in strict silence mode.'

    Write-Output 'PASS: subagent channels are independent, user speech is preserved, and unknown sources stay silent.'
} finally {
    [Environment]::SetEnvironmentVariable('CODEX_HOME', $previousCodexHome, 'Process')
    if (Test-Path -LiteralPath $testRoot) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
