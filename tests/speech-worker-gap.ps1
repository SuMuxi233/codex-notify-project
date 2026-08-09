[CmdletBinding()]
param(
    [double]$MaxAllowedGapSeconds = 0.35
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$workerSource = Join-Path $projectRoot 'runtime\codex-speech-worker.ps1'
$pathHelperSource = Join-Path $projectRoot 'runtime\notify-paths.ps1'
$fakeTtsSource = Join-Path $PSScriptRoot 'fixtures\fake-codex-edge-tts.py'
$templateSettingsPath = Join-Path $projectRoot 'runtime\settings.template.json'
$testRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('codex-speech-gap-' + [guid]::NewGuid().ToString('N'))
$workerProcess = $null
$failure = $null
$chunksSeen = 0
$gaps = [System.Collections.Generic.List[double]]::new()
$currentPlayerPid = 0
$lastPlayerEndedAt = $null

function Stop-TestProcess {
    param([System.Diagnostics.Process]$Process)

    if ($null -ne $Process) {
        try {
            if (-not $Process.HasExited) {
                $Process.Kill($true)
                $Process.WaitForExit(3000)
            }
        } catch {
        }
    }
}

function Read-PlayerPid {
    param([string]$PidPath)

    if (-not (Test-Path -LiteralPath $PidPath)) {
        return 0
    }
    $pidValue = 0
    $pidText = (Get-Content -LiteralPath $PidPath -Raw).Trim()
    if ([int]::TryParse($pidText, [ref]$pidValue) -and $pidValue -gt 0) {
        return $pidValue
    }
    return 0
}

function Test-AudioPlayerProcess {
    param([System.Diagnostics.Process]$Process)

    if ($null -eq $Process) { return $false }
    if ($Process.ProcessName -ieq 'ffplay') { return $true }
    if ($Process.ProcessName -notin @('pwsh', 'powershell')) { return $false }
    try {
        $commandLine = [string](Get-CimInstance -ClassName Win32_Process -Filter "ProcessId = $($Process.Id)" -ErrorAction Stop | Select-Object -ExpandProperty CommandLine)
        return $commandLine -match '(?i)codex-audio-player\.ps1'
    } catch {
        return $false
    }
}

try {
    New-Item -ItemType Directory -Path $testRoot -Force | Out-Null
    $workerPath = Join-Path $testRoot 'codex-speech-worker.ps1'
    $pathHelper = Join-Path $testRoot 'notify-paths.ps1'
    $ttsPath = Join-Path $testRoot 'codex-edge-tts.py'
    $settingsPath = Join-Path $testRoot 'settings.json'
    $jobPath = Join-Path $testRoot 'speech-job.json'
    $statePath = Join-Path $testRoot 'speech-state.json'
    $playerPidPath = Join-Path $testRoot 'speech.pid'
    $workerPidPath = Join-Path $testRoot 'speech-worker.pid'

    Copy-Item -LiteralPath $workerSource -Destination $workerPath
    Copy-Item -LiteralPath $pathHelperSource -Destination $pathHelper
    Copy-Item -LiteralPath $fakeTtsSource -Destination $ttsPath

    $template = Get-Content -LiteralPath $templateSettingsPath -Raw | ConvertFrom-Json
    . $pathHelperSource
    $discoveredPaths = Get-NotifyPathDefaults
    $pythonPath = [string]$discoveredPaths.edgeTtsPython
    $playerPath = [string]$discoveredPaths.edgeTtsPlayer
    if (-not (Test-Path -LiteralPath $pythonPath)) {
        throw "Python executable not found: $pythonPath"
    }
    if (-not (Test-Path -LiteralPath $playerPath)) {
        throw "ffplay executable not found: $playerPath"
    }

    $settings = [ordered]@{
        speechEngine = 'edge'
        edgeTtsVoice = 'test'
        edgeTtsPython = $pythonPath
        edgeTtsPlayer = $playerPath
        edgeTtsRate = '+0%'
        edgeTtsVolume = '+0%'
        edgeTtsPitch = '+0Hz'
        speechChunkCharacters = 600
        speechTtsTimeoutSeconds = 10
        speechTtsRetryCount = 0
        speechTtsRetryDelayMilliseconds = 0
        speechWorkerIdleSeconds = 1
    }
    $settings | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $settingsPath -Encoding utf8

    $job = [ordered]@{
        jobId = 'gap-test-' + [guid]::NewGuid().ToString('N')
        text = '甲' * 1300
    }
    $job | ConvertTo-Json -Compress | Set-Content -LiteralPath $jobPath -Encoding utf8

    $pwshPath = Join-Path $PSHOME 'pwsh.exe'
    $workerProcess = Start-Process -FilePath $pwshPath -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $workerPath) -WindowStyle Hidden -PassThru
    $deadline = (Get-Date).AddSeconds(35)
    while ((Get-Date) -lt $deadline -and -not $workerProcess.HasExited) {
        $observedPid = Read-PlayerPid -PidPath $playerPidPath
        if ($observedPid -gt 0 -and $observedPid -ne $currentPlayerPid) {
            if ($null -ne $lastPlayerEndedAt) {
                [void]$gaps.Add(((Get-Date) - $lastPlayerEndedAt).TotalSeconds)
            }
            $currentPlayerPid = $observedPid
            $chunksSeen++
        } elseif ($observedPid -eq 0 -and $currentPlayerPid -gt 0) {
            $player = Get-Process -Id $currentPlayerPid -ErrorAction SilentlyContinue
            if ($null -eq $player -or $player.HasExited) {
                $lastPlayerEndedAt = Get-Date
                $currentPlayerPid = 0
            }
        }
        Start-Sleep -Milliseconds 20
    }

    if (-not $workerProcess.HasExited) {
        throw 'speech worker did not exit before the test deadline'
    }
    if ($chunksSeen -lt 3) {
        throw "expected at least 3 played chunks, observed $chunksSeen"
    }
    if (-not (Test-Path -LiteralPath $statePath -PathType Leaf)) {
        throw 'speech-state.json was not written.'
    }
    $state = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
    if ([string]$state.state -ne 'completed') {
        throw "expected completed speech state, observed $($state.state)"
    }
    if (-not [string]::IsNullOrWhiteSpace([string]$state.currentText)) {
        throw 'completed speech state retained current speech text.'
    }
    $maxGapSeconds = if ($gaps.Count -gt 0) { ($gaps | Measure-Object -Maximum).Maximum } else { 0.0 }
    if ($maxGapSeconds -gt $MaxAllowedGapSeconds) {
        throw ('maximum inter-chunk gap {0:N2}s exceeded allowed {1:N2}s' -f $maxGapSeconds, $MaxAllowedGapSeconds)
    }
} catch {
    $failure = $_.Exception.Message
} finally {
    Stop-TestProcess -Process $workerProcess
    $remainingPid = Read-PlayerPid -PidPath (Join-Path $testRoot 'speech.pid')
    if ($remainingPid -gt 0) {
        $remainingPlayer = Get-Process -Id $remainingPid -ErrorAction SilentlyContinue
        if (Test-AudioPlayerProcess -Process $remainingPlayer) {
            Stop-Process -Id $remainingPid -Force -ErrorAction SilentlyContinue
        }
    }
    if (Test-Path -LiteralPath $testRoot) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

if ($failure) {
    Write-Error $failure
    exit 1
}

$maxGapSeconds = if ($gaps.Count -gt 0) { ($gaps | Measure-Object -Maximum).Maximum } else { 0.0 }
Write-Output ('segments={0}; gaps={1}; maxGapSeconds={2:N2}; allowed={3:N2}; passed=True' -f $chunksSeen, (($gaps | ForEach-Object { '{0:N2}' -f $_ }) -join ','), $maxGapSeconds, $MaxAllowedGapSeconds)
exit 0
