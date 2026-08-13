[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$testRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('codex-speech-state-' + [guid]::NewGuid().ToString('N'))
$workerProcessId = 0

function Stop-ProcessByPidFile {
    param([string]$Path, [string[]]$AllowedNames)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return }
    $pidValue = 0
    if (-not [int]::TryParse((Get-Content -LiteralPath $Path -Raw).Trim(), [ref]$pidValue) -or $pidValue -le 0) { return }
    $process = Get-Process -Id $pidValue -ErrorAction SilentlyContinue
    if ($process -and ($AllowedNames -contains $process.ProcessName)) {
        Stop-Process -Id $pidValue -Force -ErrorAction SilentlyContinue
    }
}

try {
    $pythonCommand = Get-Command python.exe -ErrorAction Stop
    New-Item -ItemType Directory -Force -Path $testRoot | Out-Null

    foreach ($fileName in @('codex-notify.ps1', 'codex-speech-worker.ps1', 'notify-paths.ps1', 'stop-codex-speech.ps1')) {
        Copy-Item -LiteralPath (Join-Path $projectRoot ('runtime\' + $fileName)) -Destination (Join-Path $testRoot $fileName)
    }
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'fixtures\fake-codex-edge-tts.py') -Destination (Join-Path $testRoot 'codex-edge-tts.py')
    Copy-Item -LiteralPath (Join-Path $projectRoot 'runtime\codex-audio-player.ps1') -Destination (Join-Path $testRoot 'codex-audio-player.ps1')

    . (Join-Path $testRoot 'notify-paths.ps1')
    $playerPath = [string](Get-NotifyPathDefaults).edgeTtsPlayer
    if (-not (Test-Path -LiteralPath $playerPath -PathType Leaf)) { throw "audio player not found: $playerPath" }

    $settings = [ordered]@{
        settingsSchemaVersion = 2
        enabled = $true
        forwardToNativeHelper = $false
        nativeHelper = ''
        sound = $false
        soundMode = 'always'
        soundEvents = @('completed')
        speech = $true
        speechEvents = @('completed')
        speechReadResponse = $true
        speechResponseEvents = @('completed')
        speechMaxCharacters = 0
        speechChunkCharacters = 600
        speechTtsTimeoutSeconds = 10
        speechTtsRetryCount = 0
        speechTtsRetryDelayMilliseconds = 0
        speechWorkerIdleSeconds = 2
        speechEngine = 'edge'
        edgeTtsVoice = 'test'
        edgeTtsPython = $pythonCommand.Source
        edgeTtsPlayer = $playerPath
        edgeTtsRate = '+0%'
        edgeTtsVolume = '+0%'
        edgeTtsPitch = '+0Hz'
        speechRate = 0
        speechVolume = 100
        eventSwitches = @{ completed = $true }
        needsInputKinds = @{}
    }
    $settings | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $testRoot 'settings.json') -Encoding utf8

    $payload = [ordered]@{
        type = 'turn-ended'
        cwd = 'speech-state-lifecycle'
        thread_source = 'user'
        'last-assistant-message' = ('这是一段用于测试朗读反馈打断和清理的短文本。' * 3)
    } | ConvertTo-Json -Compress
    $pwshPath = Join-Path $PSHOME 'pwsh.exe'
    $notifyPath = Join-Path $testRoot 'codex-notify.ps1'
    $stopPath = Join-Path $testRoot 'stop-codex-speech.ps1'

    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    & $pwshPath -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $notifyPath $payload | Out-Null
    $watch.Stop()
    if ($LASTEXITCODE -ne 0) { throw "notify adapter exited with code $LASTEXITCODE" }
    if ($watch.Elapsed.TotalSeconds -gt 5) { throw ('notify adapter took {0:N2}s; expected a quick return.' -f $watch.Elapsed.TotalSeconds) }

    $statePath = Join-Path $testRoot 'speech-state.json'
    $playerPidPath = Join-Path $testRoot 'speech.pid'
    $workerPidPath = Join-Path $testRoot 'speech-worker.pid'
    $deadline = (Get-Date).AddSeconds(15)
    while ((Get-Date) -lt $deadline) {
        if (Test-Path -LiteralPath $statePath -PathType Leaf) {
            $state = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
            if ([string]$state.state -eq 'playing') { break }
        }
        Start-Sleep -Milliseconds 100
    }
    if (-not (Test-Path -LiteralPath $statePath -PathType Leaf)) { throw 'speech-state.json was not created.' }
    $state = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
    if ([string]$state.state -ne 'playing') { throw "expected playing state before stop, observed $($state.state)" }
    if ([string]::IsNullOrWhiteSpace([string]$state.currentText)) { throw 'playing state did not expose the current chunk.' }

    if (Test-Path -LiteralPath $workerPidPath) {
        $workerPidValue = 0
        [int]::TryParse((Get-Content -LiteralPath $workerPidPath -Raw).Trim(), [ref]$workerPidValue) | Out-Null
        $workerProcessId = $workerPidValue
    }
    & $pwshPath -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $stopPath *> $null

    $cleanupDeadline = (Get-Date).AddSeconds(10)
    while ((Get-Date) -lt $cleanupDeadline) {
        $worker = if ($workerProcessId -gt 0) { Get-Process -Id $workerProcessId -ErrorAction SilentlyContinue } else { $null }
        if ($null -eq $worker -and -not (Test-Path -LiteralPath $workerPidPath)) { break }
        Start-Sleep -Milliseconds 100
    }

    foreach ($path in @('speech-job.json', 'speech-state.json', 'speech.pid', 'speech-worker.pid')) {
        if (Test-Path -LiteralPath (Join-Path $testRoot $path)) { throw "interruption left $path behind" }
    }
    Write-Output ('PASS: notify returned in {0:N2}s and interruption cleared job, state, player, and worker markers.' -f $watch.Elapsed.TotalSeconds)
} finally {
    Stop-ProcessByPidFile -Path (Join-Path $testRoot 'speech.pid') -AllowedNames @('ffplay', 'pwsh', 'powershell')
    Stop-ProcessByPidFile -Path (Join-Path $testRoot 'speech-worker.pid') -AllowedNames @('pwsh', 'powershell')
    if (Test-Path -LiteralPath $testRoot) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
