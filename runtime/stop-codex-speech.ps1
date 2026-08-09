$ErrorActionPreference = 'SilentlyContinue'

$notifyRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$jobPath = Join-Path $notifyRoot 'speech-job.json'
$statePath = Join-Path $notifyRoot 'speech-state.json'
$pidFile = Join-Path $notifyRoot 'speech.pid'
$jobMutex = [System.Threading.Mutex]::new($false, 'Local\CodexSpeechJobFile')
$ownsJobMutex = $false
$stopped = $false

try {
    try {
        $ownsJobMutex = $jobMutex.WaitOne(2000)
    } catch [System.Threading.AbandonedMutexException] {
        $ownsJobMutex = $true
    }
    if ($ownsJobMutex -and (Test-Path -LiteralPath $jobPath)) {
        Remove-Item -LiteralPath $jobPath -Force -ErrorAction SilentlyContinue
        $stopped = $true
    }
} finally {
    if ($ownsJobMutex) {
        try { $jobMutex.ReleaseMutex() } catch { }
    }
    $jobMutex.Dispose()
}

if (Test-Path -LiteralPath $pidFile) {
    $pidValue = 0
    $pidText = (Get-Content -LiteralPath $pidFile -Raw).Trim()
    if ([int]::TryParse($pidText, [ref]$pidValue) -and $pidValue -gt 0) {
        $process = Get-Process -Id $pidValue -ErrorAction SilentlyContinue
        $isAudioPlayer = $false
        if ($process -and $process.ProcessName -ieq 'ffplay') {
            $isAudioPlayer = $true
        } elseif ($process -and $process.ProcessName -in @('pwsh', 'powershell')) {
            try {
                $commandLine = [string](Get-CimInstance -ClassName Win32_Process -Filter "ProcessId = $($process.Id)" -ErrorAction Stop | Select-Object -ExpandProperty CommandLine)
                $isAudioPlayer = $commandLine -match '(?i)codex-audio-player\.ps1'
            } catch {
                $isAudioPlayer = $false
            }
        }
        if ($isAudioPlayer) {
            Stop-Process -Id $pidValue -Force -ErrorAction SilentlyContinue
            $stopped = $true
        }
    }
    Remove-Item -LiteralPath $pidFile -Force -ErrorAction SilentlyContinue
}

Remove-Item -LiteralPath $statePath -Force -ErrorAction SilentlyContinue

if ($stopped) {
    Write-Host '已打断当前朗读。'
} else {
    Write-Host '当前没有正在朗读的内容。'
}
