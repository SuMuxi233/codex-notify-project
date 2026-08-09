$ErrorActionPreference = 'SilentlyContinue'

$notifyRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$listenerPath = Join-Path $notifyRoot 'codex-speech-hotkey.ps1'
$pidFile = Join-Path $notifyRoot 'hotkey.pid'
$stateFile = Join-Path $notifyRoot 'hotkey-state.json'

function Write-StoppedState {
    param([string]$ConfiguredHotkey = '')

    $state = [ordered]@{
        schemaVersion = 1
        status = 'stopped'
        updatedAt = [DateTime]::UtcNow.ToString('o')
        listenerPid = 0
        listenerStartedAt = ''
        configuredHotkey = $ConfiguredHotkey
        activeHotkey = ''
        message = ''
    }
    $tempPath = Join-Path $notifyRoot ('.hotkey-state-stop-' + $PID + '.tmp')
    try {
        [IO.File]::WriteAllText($tempPath, ($state | ConvertTo-Json -Compress) + [Environment]::NewLine, [Text.UTF8Encoding]::new($false))
        Move-Item -LiteralPath $tempPath -Destination $stateFile -Force
    } finally {
        Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue
    }
}

if (-not (Test-Path -LiteralPath $pidFile -PathType Leaf)) {
    Write-Host '快捷键监听器未运行。'
    return
}

$listenerPid = 0
$pidText = (Get-Content -LiteralPath $pidFile -Raw).Trim()
if (-not [int]::TryParse($pidText, [ref]$listenerPid) -or $listenerPid -le 0) {
    throw 'hotkey.pid 无效，未停止任何进程。'
}

$state = $null
if (Test-Path -LiteralPath $stateFile -PathType Leaf) {
    try { $state = Get-Content -LiteralPath $stateFile -Raw | ConvertFrom-Json } catch { $state = $null }
}
$configuredHotkey = if ($state) { [string]$state.configuredHotkey } else { '' }
$process = Get-Process -Id $listenerPid -ErrorAction SilentlyContinue
if (-not $process) {
    Remove-Item -LiteralPath $pidFile -Force -ErrorAction SilentlyContinue
    Write-StoppedState -ConfiguredHotkey $configuredHotkey
    Write-Host '已清理退出后的快捷键监听器状态。'
    return
}

$owned = $false
if ($process.ProcessName -in @('pwsh', 'powershell') -and $state -and [int]$state.listenerPid -eq $listenerPid) {
    try {
        $recordedStart = ([DateTime]$state.listenerStartedAt).ToUniversalTime()
        $owned = [Math]::Abs(($process.StartTime.ToUniversalTime() - $recordedStart).TotalSeconds) -le 1
    } catch { $owned = $false }
}
if (-not $owned -and $null -eq $state -and $process.ProcessName -in @('pwsh', 'powershell')) {
    try {
        $commandLine = [string](Get-CimInstance -ClassName Win32_Process -Filter "ProcessId = $listenerPid" -ErrorAction Stop | Select-Object -ExpandProperty CommandLine)
        $owned = $commandLine -match [regex]::Escape($listenerPath)
    } catch { $owned = $false }
}
if (-not $owned) {
    throw 'hotkey.pid 指向的进程无法验证为 Codex 快捷键监听器；未停止该进程。'
}

Stop-Process -Id $listenerPid -Force -ErrorAction SilentlyContinue
try { $process.WaitForExit(3000) | Out-Null } catch { }
Remove-Item -LiteralPath $pidFile -Force -ErrorAction SilentlyContinue
Write-StoppedState -ConfiguredHotkey $configuredHotkey
Write-Host '快捷键监听器已停止。'
