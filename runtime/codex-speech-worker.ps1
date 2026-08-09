$ErrorActionPreference = 'SilentlyContinue'

$notifyRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$pathHelper = Join-Path $notifyRoot 'notify-paths.ps1'
if (Test-Path -LiteralPath $pathHelper) {
    . $pathHelper
}
$settingsPath = Join-Path $notifyRoot 'settings.json'
$jobPath = Join-Path $notifyRoot 'speech-job.json'
$statePath = Join-Path $notifyRoot 'speech-state.json'
$playerPidPath = Join-Path $notifyRoot 'speech.pid'
$workerPidPath = Join-Path $notifyRoot 'speech-worker.pid'
$jobMutexName = 'Local\CodexSpeechJobFile'
$ttsScript = Join-Path $notifyRoot 'codex-edge-tts.py'
$fallbackPlayerScript = Join-Path $notifyRoot 'codex-audio-player.ps1'

$defaults = [ordered]@{
    settingsSchemaVersion = 2
    uiLanguage = 'auto'
    speechChunkCharacters = 600
    speechTtsTimeoutSeconds = 30
    speechTtsRetryCount = 1
    speechTtsRetryDelayMilliseconds = 1000
    speechWorkerIdleSeconds = 2
    speechEngine = 'edge'
    edgeTtsVoice = 'zh-CN-XiaoxiaoNeural'
    edgeTtsPython = ''
    edgeTtsPlayer = ''
    edgeTtsRate = '+0%'
    edgeTtsVolume = '+0%'
    edgeTtsPitch = '+0Hz'
    speechVoice = ''
    speechRate = 0
    speechVolume = 100
}

function Get-Settings {
    $settings = [ordered]@{}
    foreach ($property in $defaults.GetEnumerator()) {
        $settings[$property.Key] = $property.Value
    }
    if (Test-Path -LiteralPath $settingsPath) {
        try {
            $loaded = Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json
            foreach ($property in $loaded.PSObject.Properties) {
                $settings[$property.Name] = $property.Value
            }
        } catch {
            # Keep safe defaults if the optional settings file is malformed.
        }
    }
    foreach ($pathKey in @('edgeTtsPython', 'edgeTtsPlayer')) {
        $configuredPath = [string]$settings[$pathKey]
        if (-not [string]::IsNullOrWhiteSpace($configuredPath) -and (Test-Path -LiteralPath $configuredPath -PathType Leaf)) {
            continue
        }
        if ($null -eq $pathDefaults) { $pathDefaults = Get-NotifyPathDefaults }
        $settings[$pathKey] = [string]$pathDefaults[$pathKey]
    }
    return $settings
}

function Write-SpeechState {
    param(
        [ValidateSet('queued', 'generating', 'playing', 'completed', 'failed')]
        [string]$State,
        [object]$Job,
        [int]$ChunkIndex = 0,
        [int]$ChunkCount = 0,
        [string]$CurrentText = '',
        [string]$Message = ''
    )

    $jobId = ''
    $category = ''
    $taskName = ''
    if ($null -ne $Job) {
        $jobId = [string]$Job.jobId
        $category = [string]$Job.category
        $taskName = [string]$Job.taskName
    }

    $visibleText = if ($State -in @('generating', 'playing')) { $CurrentText } else { '' }
    $payload = [ordered]@{
        schemaVersion = 1
        state = $State
        updatedAt = [DateTime]::UtcNow.ToString('o')
        jobId = $jobId
        category = $category
        taskName = $taskName
        chunkIndex = [Math]::Max(0, $ChunkIndex)
        chunkCount = [Math]::Max(0, $ChunkCount)
        currentText = $visibleText
        message = $Message
    }
    $temporaryPath = "$statePath.$PID.tmp"
    try {
        $json = $payload | ConvertTo-Json -Depth 8 -Compress
        [void][System.IO.File]::WriteAllText($temporaryPath, $json, [System.Text.UTF8Encoding]::new($false))
        [System.IO.File]::Move($temporaryPath, $statePath, $true)
    } catch {
        Remove-Item -LiteralPath $temporaryPath -Force -ErrorAction SilentlyContinue
    }
}

function Get-NumberSetting {
    param(
        [System.Collections.IDictionary]$Settings,
        [string]$Name,
        [int]$Default,
        [int]$Minimum = 0
    )

    $value = $Default
    if ($Settings.Contains($Name)) {
        try { $value = [int]$Settings[$Name] } catch { $value = $Default }
    }
    return [Math]::Max($Minimum, $value)
}

function Get-CurrentJob {
    if (-not (Test-Path -LiteralPath $jobPath)) {
        return $null
    }
    try {
        $job = Get-Content -LiteralPath $jobPath -Raw | ConvertFrom-Json
        if ([string]::IsNullOrWhiteSpace([string]$job.jobId) -or [string]::IsNullOrWhiteSpace([string]$job.text)) {
            return $null
        }
        return $job
    } catch {
        return $null
    }
}

function Test-JobCurrent {
    param([string]$JobId)

    $job = Get-CurrentJob
    return $null -ne $job -and [string]$job.jobId -eq $JobId
}

function Remove-CurrentJob {
    param([string]$JobId)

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
        $job = Get-CurrentJob
        if ($job -and [string]$job.jobId -eq $JobId) {
            Remove-Item -LiteralPath $jobPath -Force -ErrorAction SilentlyContinue
        }
    } finally {
        if ($ownsJobMutex) {
            try { $jobMutex.ReleaseMutex() } catch { }
        }
        $jobMutex.Dispose()
    }
}

function Stop-ProcessSafely {
    param([System.Diagnostics.Process]$Process)

    if ($null -eq $Process) {
        return
    }
    try {
        if (-not $Process.HasExited) {
            $Process.Kill($true)
        }
    } catch {
        try { Stop-Process -Id $Process.Id -Force -ErrorAction SilentlyContinue } catch { }
    }
}

function Stop-CurrentPlayer {
    if (Test-Path -LiteralPath $playerPidPath) {
        $pidValue = 0
        $pidText = (Get-Content -LiteralPath $playerPidPath -Raw).Trim()
        if ([int]::TryParse($pidText, [ref]$pidValue) -and $pidValue -gt 0) {
            $process = Get-Process -Id $pidValue -ErrorAction SilentlyContinue
            if ($process -and (Test-IsAudioPlayerProcess -Process $process)) {
                Stop-Process -Id $pidValue -Force -ErrorAction SilentlyContinue
            }
        }
        Remove-Item -LiteralPath $playerPidPath -Force -ErrorAction SilentlyContinue
    }
}

function Test-IsAudioPlayerProcess {
    param([System.Diagnostics.Process]$Process)

    if ($null -eq $Process) {
        return $false
    }
    if ($Process.ProcessName -ieq 'ffplay') {
        return $true
    }
    if ($Process.ProcessName -notin @('pwsh', 'powershell')) {
        return $false
    }
    try {
        $commandLine = [string](Get-CimInstance -ClassName Win32_Process -Filter "ProcessId = $($Process.Id)" -ErrorAction Stop | Select-Object -ExpandProperty CommandLine)
        return $commandLine -match '(?i)codex-audio-player\.ps1'
    } catch {
        return $false
    }
}

function Add-FixedChunks {
    param(
        [System.Collections.Generic.List[string]]$Chunks,
        [string]$Text,
        [int]$MaxCharacters
    )

    $remaining = $Text
    while ($remaining.Length -gt $MaxCharacters) {
        [void]$Chunks.Add($remaining.Substring(0, $MaxCharacters))
        $remaining = $remaining.Substring($MaxCharacters)
    }
    if (-not [string]::IsNullOrWhiteSpace($remaining)) {
        [void]$Chunks.Add($remaining.Trim())
    }
}

function Split-TextIntoChunks {
    param(
        [string]$Text,
        [int]$MaxCharacters
    )

    $limit = [Math]::Max(1, $MaxCharacters)
    $chunks = [System.Collections.Generic.List[string]]::new()
    $normalized = $Text -replace '\r\n?', [Environment]::NewLine
    $paragraphs = @($normalized -split '\r?\n\s*\r?\n')

    foreach ($paragraph in $paragraphs) {
        $currentParagraph = $paragraph.Trim()
        if ([string]::IsNullOrWhiteSpace($currentParagraph)) {
            continue
        }
        if ($currentParagraph.Length -le $limit) {
            [void]$chunks.Add($currentParagraph)
            continue
        }

        $sentences = [regex]::Split($currentParagraph, '(?<=[。！？!?；;])')
        $buffer = ''
        foreach ($sentenceValue in $sentences) {
            $sentence = [string]$sentenceValue
            if ([string]::IsNullOrWhiteSpace($sentence)) {
                continue
            }
            if ($sentence.Length -gt $limit) {
                if (-not [string]::IsNullOrWhiteSpace($buffer)) {
                    [void]$chunks.Add($buffer.Trim())
                    $buffer = ''
                }
                Add-FixedChunks -Chunks $chunks -Text $sentence.Trim() -MaxCharacters $limit
                continue
            }
            if (($buffer.Length + $sentence.Length) -gt $limit) {
                if (-not [string]::IsNullOrWhiteSpace($buffer)) {
                    [void]$chunks.Add($buffer.Trim())
                }
                $buffer = $sentence
            } else {
                $buffer += $sentence
            }
        }
        if (-not [string]::IsNullOrWhiteSpace($buffer)) {
            [void]$chunks.Add($buffer.Trim())
        }
    }

    return $chunks.ToArray()
}

function Start-TtsAttempt {
    param(
        [System.Collections.IDictionary]$Settings,
        [string]$Text,
        [string]$AudioPath,
        [string]$JobId,
        [int]$Attempt
    )

    $python = [string]$Settings.edgeTtsPython
    $voice = [string]$Settings.edgeTtsVoice
    if (-not (Test-Path -LiteralPath $python) -or -not (Test-Path -LiteralPath $ttsScript)) {
        return $false
    }

    $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = $python
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardInput = $true
    $startInfo.RedirectStandardError = $true
    [void]$startInfo.ArgumentList.Add($ttsScript)
    [void]$startInfo.ArgumentList.Add('--voice')
    [void]$startInfo.ArgumentList.Add($voice)
    [void]$startInfo.ArgumentList.Add('--output')
    [void]$startInfo.ArgumentList.Add($AudioPath)
    [void]$startInfo.ArgumentList.Add('--rate')
    [void]$startInfo.ArgumentList.Add([string]$Settings.edgeTtsRate)
    [void]$startInfo.ArgumentList.Add('--volume')
    [void]$startInfo.ArgumentList.Add([string]$Settings.edgeTtsVolume)
    [void]$startInfo.ArgumentList.Add('--pitch')
    [void]$startInfo.ArgumentList.Add([string]$Settings.edgeTtsPitch)

    $process = $null
    try {
        $process = [System.Diagnostics.Process]::new()
        $process.StartInfo = $startInfo
        if (-not $process.Start()) {
            $process.Dispose()
            return $false
        }
        $process.StandardInput.Write($Text)
        $process.StandardInput.Close()
        $timeoutSeconds = Get-NumberSetting -Settings $Settings -Name 'speechTtsTimeoutSeconds' -Default 30 -Minimum 1
        return [pscustomobject]@{
            Process = $process
            AudioPath = $AudioPath
            JobId = $JobId
            Attempt = $Attempt
            Deadline = (Get-Date).AddSeconds($timeoutSeconds)
        }
    } catch {
        Stop-ProcessSafely -Process $process
        Remove-Item -LiteralPath $AudioPath -Force -ErrorAction SilentlyContinue
        return $false
    }
}

function Close-TtsAttempt {
    param(
        [object]$Attempt,
        [switch]$KeepAudio
    )

    if ($null -eq $Attempt) {
        return
    }
    $process = $Attempt.Process
    Stop-ProcessSafely -Process $process
    if ($process) {
        try { $process.Dispose() } catch { }
    }
    if (-not $KeepAudio) {
        Remove-Item -LiteralPath ([string]$Attempt.AudioPath) -Force -ErrorAction SilentlyContinue
    }
}

function Update-TtsAttempt {
    param(
        [object]$Attempt,
        [string]$JobId
    )

    if ($null -eq $Attempt) {
        return 'failed'
    }
    if (-not (Test-JobCurrent -JobId $JobId)) {
        Stop-ProcessSafely -Process $Attempt.Process
        return 'cancelled'
    }
    try {
        if (-not $Attempt.Process.HasExited) {
            if ((Get-Date) -ge $Attempt.Deadline) {
                Stop-ProcessSafely -Process $Attempt.Process
                return 'failed'
            }
            return 'running'
        }
        try { $null = $Attempt.Process.StandardError.ReadToEnd() } catch { }
        if ($Attempt.Process.ExitCode -eq 0 -and (Test-Path -LiteralPath ([string]$Attempt.AudioPath))) {
            return 'ready'
        }
        return 'failed'
    } catch {
        Stop-ProcessSafely -Process $Attempt.Process
        return 'failed'
    }
}

function Wait-TtsAttempt {
    param(
        [object]$Attempt,
        [string]$JobId
    )

    while ($true) {
        $state = Update-TtsAttempt -Attempt $Attempt -JobId $JobId
        if ($state -ne 'running') {
            return $state
        }
        Start-Sleep -Milliseconds 50
    }
}

function Invoke-EdgeTtsWithRetry {
    param(
        [System.Collections.IDictionary]$Settings,
        [string]$Text,
        [string]$JobId,
        [int]$FirstAttempt = 1
    )

    $retryCount = Get-NumberSetting -Settings $Settings -Name 'speechTtsRetryCount' -Default 1 -Minimum 0
    $retryDelay = Get-NumberSetting -Settings $Settings -Name 'speechTtsRetryDelayMilliseconds' -Default 1000 -Minimum 0
    $attempts = 1 + $retryCount

    for ($attemptNumber = $FirstAttempt; $attemptNumber -le $attempts; $attemptNumber++) {
        if (-not (Test-JobCurrent -JobId $JobId)) {
            return [pscustomobject]@{ State = 'cancelled'; AudioPath = $null }
        }
        $audioPath = Join-Path ([System.IO.Path]::GetTempPath()) ('codex-tts-{0}.mp3' -f ([guid]::NewGuid().ToString('N')))
        $attempt = Start-TtsAttempt -Settings $Settings -Text $Text -AudioPath $audioPath -JobId $JobId -Attempt $attemptNumber
        if ($attempt -eq $false -or $null -eq $attempt) {
            Remove-Item -LiteralPath $audioPath -Force -ErrorAction SilentlyContinue
            $state = 'failed'
        } else {
            $state = Wait-TtsAttempt -Attempt $attempt -JobId $JobId
            if ($state -eq 'ready') {
                Close-TtsAttempt -Attempt $attempt -KeepAudio
                return [pscustomobject]@{ State = 'ready'; AudioPath = $audioPath }
            }
            Close-TtsAttempt -Attempt $attempt
        }
        if ($state -eq 'cancelled') {
            return [pscustomobject]@{ State = 'cancelled'; AudioPath = $null }
        }
        if ($attemptNumber -lt $attempts -and $retryDelay -gt 0 -and (Test-JobCurrent -JobId $JobId)) {
            Start-Sleep -Milliseconds $retryDelay
        }
    }
    return [pscustomobject]@{ State = 'failed'; AudioPath = $null }
}

function Start-PlayerProcess {
    param(
        [System.Collections.IDictionary]$Settings,
        [string]$AudioPath
    )

    $player = [string]$Settings.edgeTtsPlayer
    if (-not (Test-Path -LiteralPath $player)) {
        return $false
    }

    $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
    $isFallbackPlayer = [string]::Equals([System.IO.Path]::GetFileName($player), 'codex-audio-player.ps1', [System.StringComparison]::OrdinalIgnoreCase)
    if ($isFallbackPlayer) {
        $startInfo.FileName = Join-Path $PSHOME 'pwsh.exe'
        [void]$startInfo.ArgumentList.Add('-NoLogo')
        [void]$startInfo.ArgumentList.Add('-NoProfile')
        [void]$startInfo.ArgumentList.Add('-NonInteractive')
        [void]$startInfo.ArgumentList.Add('-ExecutionPolicy')
        [void]$startInfo.ArgumentList.Add('Bypass')
        [void]$startInfo.ArgumentList.Add('-File')
        [void]$startInfo.ArgumentList.Add($player)
        [void]$startInfo.ArgumentList.Add('-AudioPath')
        [void]$startInfo.ArgumentList.Add($AudioPath)
    } else {
        $startInfo.FileName = $player
        [void]$startInfo.ArgumentList.Add('-nodisp')
        [void]$startInfo.ArgumentList.Add('-autoexit')
        [void]$startInfo.ArgumentList.Add('-loglevel')
        [void]$startInfo.ArgumentList.Add('quiet')
        [void]$startInfo.ArgumentList.Add($AudioPath)
    }
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true

    $process = $null
    try {
        $process = [System.Diagnostics.Process]::new()
        $process.StartInfo = $startInfo
        if (-not $process.Start()) {
            $process.Dispose()
            return $false
        }
        Set-Content -LiteralPath $playerPidPath -Value $process.Id -Encoding ascii
        return $process
    } catch {
        Stop-ProcessSafely -Process $process
        if ($process) {
            try { $process.Dispose() } catch { }
        }
        return $false
    }
}

function Play-AudioWithPrefetch {
    param(
        [System.Collections.IDictionary]$Settings,
        [string]$AudioPath,
        [string]$JobId,
        [object]$NextAttempt
    )

    $nextState = if ($null -eq $NextAttempt) { 'none' } else { 'running' }
    $playerProcess = Start-PlayerProcess -Settings $Settings -AudioPath $AudioPath
    if ($playerProcess -eq $false -or $null -eq $playerProcess) {
        return [pscustomobject]@{ Played = $false; NextState = 'failed' }
    }

    try {
        while (-not $playerProcess.HasExited) {
            if (-not (Test-JobCurrent -JobId $JobId)) {
                Stop-ProcessSafely -Process $playerProcess
                if ($NextAttempt) { Close-TtsAttempt -Attempt $NextAttempt }
                return [pscustomobject]@{ Played = $false; NextState = 'cancelled' }
            }
            if ($NextAttempt -and $nextState -eq 'running') {
                $nextState = Update-TtsAttempt -Attempt $NextAttempt -JobId $JobId
            }
            Start-Sleep -Milliseconds 50
        }

        if ($NextAttempt -and $nextState -eq 'running') {
            $nextState = Wait-TtsAttempt -Attempt $NextAttempt -JobId $JobId
        }
        $played = $playerProcess.ExitCode -eq 0 -and (Test-JobCurrent -JobId $JobId)
        if (-not $played -and $NextAttempt) {
            Close-TtsAttempt -Attempt $NextAttempt
        }
        return [pscustomobject]@{ Played = $played; NextState = $nextState }
    } catch {
        Stop-ProcessSafely -Process $playerProcess
        if ($NextAttempt) { Close-TtsAttempt -Attempt $NextAttempt }
        return [pscustomobject]@{ Played = $false; NextState = 'failed' }
    } finally {
        if ((Test-Path -LiteralPath $playerPidPath) -and $playerProcess) {
            if ((Get-Content -LiteralPath $playerPidPath -Raw).Trim() -eq [string]$playerProcess.Id) {
                Remove-Item -LiteralPath $playerPidPath -Force -ErrorAction SilentlyContinue
            }
        }
        if ($playerProcess) {
            try { $playerProcess.Dispose() } catch { }
        }
    }
}

function Invoke-SystemSpeech {
    param(
        [System.Collections.IDictionary]$Settings,
        [string]$Text,
        [string]$JobId
    )

    $speaker = $null
    try {
        Add-Type -AssemblyName System.Speech
        $speaker = New-Object System.Speech.Synthesis.SpeechSynthesizer
        $speaker.Rate = [Math]::Max(-10, [Math]::Min(10, [int]$Settings.speechRate))
        $speaker.Volume = [Math]::Max(0, [Math]::Min(100, [int]$Settings.speechVolume))
        if (-not [string]::IsNullOrWhiteSpace([string]$Settings.speechVoice)) {
            $speaker.SelectVoice([string]$Settings.speechVoice)
        }
        $speaker.SpeakAsync($Text) | Out-Null
        while ($speaker.State -ne [System.Speech.Synthesis.SynthesizerState]::Ready) {
            if (-not (Test-JobCurrent -JobId $JobId)) {
                $speaker.SpeakAsyncCancelAll()
                return $false
            }
            Start-Sleep -Milliseconds 100
        }
        return Test-JobCurrent -JobId $JobId
    } catch {
        return $false
    } finally {
        if ($speaker) {
            try { $speaker.SpeakAsyncCancelAll() } catch { }
            $speaker.Dispose()
        }
    }
}

function Process-SpeechJob {
    param(
        [object]$Job,
        [System.Collections.IDictionary]$Settings
    )

    Stop-CurrentPlayer
    $chunkSize = Get-NumberSetting -Settings $Settings -Name 'speechChunkCharacters' -Default 600 -Minimum 1
    $chunks = Split-TextIntoChunks -Text ([string]$Job.text) -MaxCharacters $chunkSize
    if ($chunks.Count -eq 0) {
        return $false
    }

    $jobId = [string]$Job.jobId
    $chunkCount = $chunks.Count
    $engine = ([string]$Settings.speechEngine).ToLowerInvariant()
    if ($engine -eq 'system') {
        for ($index = 0; $index -lt $chunks.Count; $index++) {
            $chunk = [string]$chunks[$index]
            if (-not (Test-JobCurrent -JobId $jobId)) {
                return $false
            }
            Write-SpeechState -State 'playing' -Job $Job -ChunkIndex ($index + 1) -ChunkCount $chunkCount -CurrentText $chunk
            if (-not (Invoke-SystemSpeech -Settings $Settings -Text $chunk -JobId $jobId)) {
                return $false
            }
        }
        return Test-JobCurrent -JobId $jobId
    }

    $currentAudio = $null
    $nextAttempt = $null
    try {
        Write-SpeechState -State 'generating' -Job $Job -ChunkIndex 1 -ChunkCount $chunkCount -CurrentText ([string]$chunks[0])
        $firstResult = Invoke-EdgeTtsWithRetry -Settings $Settings -Text ([string]$chunks[0]) -JobId $jobId
        if ($firstResult.State -ne 'ready') {
            return $false
        }
        $currentAudio = [string]$firstResult.AudioPath

        for ($index = 0; $index -lt $chunks.Count; $index++) {
            if (-not (Test-JobCurrent -JobId $jobId)) {
                return $false
            }

            Write-SpeechState -State 'playing' -Job $Job -ChunkIndex ($index + 1) -ChunkCount $chunkCount -CurrentText ([string]$chunks[$index])
            $nextAttempt = $null
            if ($index + 1 -lt $chunks.Count) {
                $nextAudioPath = Join-Path ([System.IO.Path]::GetTempPath()) ('codex-tts-{0}.mp3' -f ([guid]::NewGuid().ToString('N')))
                $nextAttempt = Start-TtsAttempt -Settings $Settings -Text ([string]$chunks[$index + 1]) -AudioPath $nextAudioPath -JobId $jobId -Attempt 1
                if ($nextAttempt -eq $false) {
                    $nextAttempt = $null
                }
            }

            $playResult = Play-AudioWithPrefetch -Settings $Settings -AudioPath $currentAudio -JobId $jobId -NextAttempt $nextAttempt
            $nextState = [string]$playResult.NextState
            Remove-Item -LiteralPath $currentAudio -Force -ErrorAction SilentlyContinue
            $currentAudio = $null
            if (-not $playResult.Played) {
                return $false
            }
            if ($index + 1 -ge $chunks.Count) {
                continue
            }

            if ($nextState -eq 'ready') {
                $currentAudio = [string]$nextAttempt.AudioPath
                Close-TtsAttempt -Attempt $nextAttempt -KeepAudio
                $nextAttempt = $null
            } elseif ($nextState -eq 'cancelled') {
                return $false
            } else {
                Close-TtsAttempt -Attempt $nextAttempt
                $nextAttempt = $null
                Write-SpeechState -State 'generating' -Job $Job -ChunkIndex ($index + 2) -ChunkCount $chunkCount -CurrentText ([string]$chunks[$index + 1])
                $retryResult = Invoke-EdgeTtsWithRetry -Settings $Settings -Text ([string]$chunks[$index + 1]) -JobId $jobId -FirstAttempt 2
                if ($retryResult.State -ne 'ready') {
                    return $false
                }
                $currentAudio = [string]$retryResult.AudioPath
            }
        }
        return Test-JobCurrent -JobId $jobId
    } finally {
        if ($currentAudio) {
            Remove-Item -LiteralPath $currentAudio -Force -ErrorAction SilentlyContinue
        }
        if ($nextAttempt) {
            Close-TtsAttempt -Attempt $nextAttempt
        }
    }
}

$workerMutex = [System.Threading.Mutex]::new($false, 'Local\CodexSpeechWorker')
$ownsWorkerMutex = $false
$activeJob = $null
try {
    try {
        $ownsWorkerMutex = $workerMutex.WaitOne(0)
    } catch [System.Threading.AbandonedMutexException] {
        $ownsWorkerMutex = $true
    }
    if (-not $ownsWorkerMutex) {
        exit 0
    }

    Set-Content -LiteralPath $workerPidPath -Value $PID -Encoding ascii
    $settings = Get-Settings
    $idleSeconds = Get-NumberSetting -Settings $settings -Name 'speechWorkerIdleSeconds' -Default 2 -Minimum 1
    $idleDeadline = (Get-Date).AddSeconds($idleSeconds)
    $lastHandledJobId = ''

    while ($true) {
        $job = Get-CurrentJob
        if ($job) {
            $idleDeadline = (Get-Date).AddSeconds($idleSeconds)
            if ([string]$job.jobId -ne $lastHandledJobId) {
                $activeJob = $job
                Write-SpeechState -State 'queued' -Job $job -Message '朗读任务已排队。'
                $completed = [bool](Process-SpeechJob -Job $job -Settings $settings)
                if (Test-JobCurrent -JobId ([string]$job.jobId)) {
                    if ($completed) {
                        Write-SpeechState -State 'completed' -Job $job -ChunkCount 0 -Message '朗读已完成。'
                    } else {
                        Write-SpeechState -State 'failed' -Job $job -ChunkCount 0 -Message '朗读未完成。'
                    }
                    Remove-CurrentJob -JobId ([string]$job.jobId)
                }
                $lastHandledJobId = [string]$job.jobId
                $activeJob = $null
                $idleDeadline = (Get-Date).AddSeconds($idleSeconds)
            }
            Start-Sleep -Milliseconds 100
            continue
        }

        if ((Get-Date) -ge $idleDeadline) {
            break
        }
        Start-Sleep -Milliseconds 100
    }
} catch {
    if ($null -ne $activeJob -and (Test-JobCurrent -JobId ([string]$activeJob.jobId))) {
        Write-SpeechState -State 'failed' -Job $activeJob -ChunkCount 0 -Message '朗读未完成。'
    }
    # Speech is optional and must not interrupt Codex.
} finally {
    Stop-CurrentPlayer
    if ((Test-Path -LiteralPath $workerPidPath) -and ((Get-Content -LiteralPath $workerPidPath -Raw).Trim() -eq [string]$PID)) {
        Remove-Item -LiteralPath $workerPidPath -Force -ErrorAction SilentlyContinue
    }
    if ($ownsWorkerMutex) {
        try { $workerMutex.ReleaseMutex() } catch { }
    }
    $workerMutex.Dispose()
}
