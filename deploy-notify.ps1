param()

$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$sourceRoot = Join-Path $projectRoot 'runtime'
$userProfile = [Environment]::GetEnvironmentVariable('USERPROFILE')
if ([string]::IsNullOrWhiteSpace($userProfile)) {
    $userProfile = [Environment]::GetFolderPath('UserProfile')
}
$runtimeRoot = Join-Path $userProfile '.codex\notify'
$configPath = Join-Path $userProfile '.codex\config.toml'
$backupRoot = Join-Path $userProfile '.codex\notify-backups'
$timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$backupPath = Join-Path $backupRoot ('notify-' + $timestamp)
$stagingPath = Join-Path (Split-Path -Parent $runtimeRoot) ('.notify-deploy-' + [guid]::NewGuid().ToString('N'))

$deployFiles = @(
    'codex-edge-tts.py',
    'codex-audio-player.ps1',
    'codex-notify.ps1',
    'notify-paths.ps1',
    'codex-speech-worker.ps1',
    'codex-speech-hotkey.ps1',
    'codex-speech-hotkey-settings.ps1',
    'configure-notifications-gui.ps1',
    'configure-notifications.ps1',
    'configure-notifications-settings-broker.ps1',
    'settings.template.json',
    'configure-notifications.cmd',
    'start-codex-speech-hotkey.cmd',
    'stop-codex-speech-hotkey.cmd',
    'stop-codex-speech-hotkey.ps1',
    'stop-codex-speech.cmd',
    'stop-codex-speech.ps1'
)
$deployDirectories = @('ui')

function Test-PowerShellSyntax {
    param([string]$Path)

    $tokens = $null
    $errors = $null
    [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$errors) | Out-Null
    if ($errors.Count -gt 0) {
        $message = $errors | ForEach-Object Message | Out-String
        throw ('PowerShell 语法错误：{0}{1}{2}' -f $Path, [Environment]::NewLine, $message)
    }
}

function Test-ConfigHook {
    if (-not (Test-Path -LiteralPath $configPath)) {
        throw "找不到 Codex 配置：$configPath"
    }
    $config = Get-Content -LiteralPath $configPath -Raw
    if ($config -notmatch 'codex-notify\.ps1' -or $config -notmatch 'turn-ended') {
        throw 'config.toml 没有指向 turn-ended 通知适配器'
    }
}

function Test-Source {
    if (-not (Test-Path -LiteralPath $sourceRoot)) {
        throw "找不到源码目录：$sourceRoot"
    }
    foreach ($fileName in $deployFiles) {
        $sourcePath = Join-Path $sourceRoot $fileName
        if (-not (Test-Path -LiteralPath $sourcePath)) {
            throw "缺少部署源文件：$sourcePath"
        }
        if ([IO.Path]::GetExtension($sourcePath) -ieq '.ps1') {
            Test-PowerShellSyntax -Path $sourcePath
        }
        $sourceText = Get-Content -LiteralPath $sourcePath -Raw
        if ($sourceText -match 'C:\\Users\\') {
            throw "部署源文件包含个人绝对路径：$sourcePath"
        }
    }
    foreach ($directoryName in $deployDirectories) {
        $sourceDirectory = Join-Path $sourceRoot $directoryName
        if (-not (Test-Path -LiteralPath $sourceDirectory -PathType Container)) {
            throw "缺少部署源目录：$sourceDirectory。请先运行 .\build-notify-ui.ps1。"
        }
    }
    $templatePath = Join-Path $sourceRoot 'settings.template.json'
    $template = Get-Content -LiteralPath $templatePath -Raw | ConvertFrom-Json
    foreach ($pathKey in @('nativeHelper', 'edgeTtsPython', 'edgeTtsPlayer')) {
        if (-not [string]::IsNullOrWhiteSpace([string]$template.$pathKey)) {
            throw "settings.template.json must not contain a machine-specific path: $pathKey"
        }
    }
    Test-ConfigHook
}

function Get-DeployedHotkeyListenerProcess {
    $pidPath = Join-Path $runtimeRoot 'hotkey.pid'
    $statePath = Join-Path $runtimeRoot 'hotkey-state.json'
    $listenerPath = Join-Path $runtimeRoot 'codex-speech-hotkey.ps1'
    if (-not (Test-Path -LiteralPath $pidPath -PathType Leaf)) { return $null }

    $listenerPid = 0
    if (-not [int]::TryParse((Get-Content -LiteralPath $pidPath -Raw).Trim(), [ref]$listenerPid) -or $listenerPid -le 0) {
        return $null
    }
    $process = Get-Process -Id $listenerPid -ErrorAction SilentlyContinue
    if (-not $process -or $process.ProcessName -notin @('pwsh', 'powershell')) { return $null }

    if (Test-Path -LiteralPath $statePath -PathType Leaf) {
        try {
            $state = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
            $recordedStart = ([DateTime]$state.listenerStartedAt).ToUniversalTime()
            $actualStart = $process.StartTime.ToUniversalTime()
            if ([int]$state.listenerPid -eq $listenerPid -and [Math]::Abs(($actualStart - $recordedStart).TotalSeconds) -le 1) {
                return $process
            }
        } catch { }
        return $null
    }

    try {
        $commandLine = [string](Get-CimInstance -ClassName Win32_Process -Filter "ProcessId = $listenerPid" -ErrorAction Stop | Select-Object -ExpandProperty CommandLine)
        if ($commandLine -match [regex]::Escape($listenerPath)) { return $process }
    } catch { }
    return $null
}

function Stop-DeployedHotkeyListener {
    param([Parameter(Mandatory)][Diagnostics.Process]$Process)

    Stop-Process -Id $Process.Id -Force -ErrorAction Stop
    try { [void]$Process.WaitForExit(3000) } catch { }
    if (Get-Process -Id $Process.Id -ErrorAction SilentlyContinue) {
        throw "无法停止当前快捷键监听器：PID $($Process.Id)"
    }
    $pidPath = Join-Path $runtimeRoot 'hotkey.pid'
    if (Test-Path -LiteralPath $pidPath -PathType Leaf) {
        $pidText = (Get-Content -LiteralPath $pidPath -Raw).Trim()
        if ($pidText -eq [string]$Process.Id) {
            Remove-Item -LiteralPath $pidPath -Force
        }
    }
}

function Start-DeployedHotkeyListener {
    $listenerPath = Join-Path $runtimeRoot 'codex-speech-hotkey.ps1'
    $pidPath = Join-Path $runtimeRoot 'hotkey.pid'
    $statePath = Join-Path $runtimeRoot 'hotkey-state.json'
    if (-not (Test-Path -LiteralPath $listenerPath -PathType Leaf)) {
        throw "找不到快捷键监听器：$listenerPath"
    }

    $process = Start-Process -FilePath (Join-Path $PSHOME 'pwsh.exe') -ArgumentList @(
        '-NoLogo', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', $listenerPath
    ) -WindowStyle Hidden -PassThru
    try {
        $deadline = [DateTime]::UtcNow.AddSeconds(5)
        while ([DateTime]::UtcNow -lt $deadline) {
            $process.Refresh()
            if ($process.HasExited) {
                throw "快捷键监听器启动后退出，代码 $($process.ExitCode)。"
            }
            $pidMatches = (Test-Path -LiteralPath $pidPath -PathType Leaf) -and (Get-Content -LiteralPath $pidPath -Raw).Trim() -eq [string]$process.Id
            if ($pidMatches -and (Test-Path -LiteralPath $statePath -PathType Leaf)) {
                $state = $null
                try { $state = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json } catch { }
                if ($state) {
                    $stateMatchesProcess = $false
                    try {
                        $recordedStart = ([DateTime]$state.listenerStartedAt).ToUniversalTime()
                        $actualStart = $process.StartTime.ToUniversalTime()
                        $stateMatchesProcess = [int]$state.listenerPid -eq $process.Id -and [Math]::Abs(($actualStart - $recordedStart).TotalSeconds) -le 1
                    } catch { }
                    if ($stateMatchesProcess -and [string]$state.status -in @('registered', 'disabled')) {
                        return $process
                    }
                    if ($stateMatchesProcess -and [string]$state.status -in @('conflict', 'invalid', 'failed')) {
                        throw ('快捷键监听器未能注册：' + [string]$state.message)
                    }
                }
            }
            Start-Sleep -Milliseconds 50
        }
        throw '等待快捷键监听器启动超时。'
    } catch {
        Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
        if ((Test-Path -LiteralPath $pidPath -PathType Leaf) -and (Get-Content -LiteralPath $pidPath -Raw).Trim() -eq [string]$process.Id) {
            Remove-Item -LiteralPath $pidPath -Force -ErrorAction SilentlyContinue
        }
        throw
    }
}

function Backup-Runtime {
    New-Item -ItemType Directory -Force -Path $backupPath | Out-Null
    if (-not (Test-Path -LiteralPath $runtimeRoot)) {
        return
    }

    $dynamicPattern = '^(speech|speech-worker|hotkey)\.pid$|^speech-job(?:-|\.json)|^(speech|hotkey)-state\.json$|\.tmp$'
    Get-ChildItem -LiteralPath $runtimeRoot -File -Force |
        Where-Object { $_.Name -notmatch $dynamicPattern } |
        ForEach-Object {
            Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $backupPath $_.Name) -Force
        }
    foreach ($directoryName in $deployDirectories) {
        $runtimeDirectory = Join-Path $runtimeRoot $directoryName
        if (Test-Path -LiteralPath $runtimeDirectory -PathType Container) {
            Copy-Item -LiteralPath $runtimeDirectory -Destination (Join-Path $backupPath $directoryName) -Recurse -Force
        }
    }
}

function Restore-Runtime {
    foreach ($fileName in $deployFiles) {
        $destinationPath = Join-Path $runtimeRoot $fileName
        $backupFile = Join-Path $backupPath $fileName
        if (Test-Path -LiteralPath $backupFile) {
            Copy-Item -LiteralPath $backupFile -Destination $destinationPath -Force
        } else {
            Remove-Item -LiteralPath $destinationPath -Force -ErrorAction SilentlyContinue
        }
    }
    foreach ($directoryName in $deployDirectories) {
        $destinationDirectory = Join-Path $runtimeRoot $directoryName
        $backupDirectory = Join-Path $backupPath $directoryName
        if (Test-Path -LiteralPath $backupDirectory -PathType Container) {
            New-Item -ItemType Directory -Force -Path $runtimeRoot | Out-Null
            Copy-Item -LiteralPath $backupDirectory -Destination $runtimeRoot -Recurse -Force
        } elseif (Test-Path -LiteralPath $destinationDirectory -PathType Container) {
            Remove-Item -LiteralPath $destinationDirectory -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

function Deploy-Files {
    New-Item -ItemType Directory -Force -Path $runtimeRoot | Out-Null
    New-Item -ItemType Directory -Force -Path $stagingPath | Out-Null
    foreach ($fileName in $deployFiles) {
        Copy-Item -LiteralPath (Join-Path $sourceRoot $fileName) -Destination (Join-Path $stagingPath $fileName) -Force
    }
    foreach ($directoryName in $deployDirectories) {
        Copy-Item -LiteralPath (Join-Path $sourceRoot $directoryName) -Destination (Join-Path $stagingPath $directoryName) -Recurse -Force
    }
    foreach ($fileName in $deployFiles) {
        Copy-Item -LiteralPath (Join-Path $stagingPath $fileName) -Destination (Join-Path $runtimeRoot $fileName) -Force
    }
    foreach ($directoryName in $deployDirectories) {
        $destinationDirectory = Join-Path $runtimeRoot $directoryName
        if (Test-Path -LiteralPath $destinationDirectory -PathType Container) {
            Remove-Item -LiteralPath $destinationDirectory -Recurse -Force
        }
        Copy-Item -LiteralPath (Join-Path $stagingPath $directoryName) -Destination $runtimeRoot -Recurse -Force
    }
}

function Test-DeployedFiles {
    foreach ($fileName in $deployFiles) {
        $sourcePath = Join-Path $sourceRoot $fileName
        $destinationPath = Join-Path $runtimeRoot $fileName
        if (-not (Test-Path -LiteralPath $destinationPath)) {
            throw "部署后缺少文件：$destinationPath"
        }
        $sourceHash = (Get-FileHash -LiteralPath $sourcePath -Algorithm SHA256).Hash
        $destinationHash = (Get-FileHash -LiteralPath $destinationPath -Algorithm SHA256).Hash
        if ($sourceHash -ne $destinationHash) {
            throw "部署后文件校验失败：$fileName"
        }
        if ([IO.Path]::GetExtension($destinationPath) -ieq '.ps1') {
            Test-PowerShellSyntax -Path $destinationPath
        }
    }
    foreach ($directoryName in $deployDirectories) {
        $sourceDirectory = Join-Path $sourceRoot $directoryName
        $destinationDirectory = Join-Path $runtimeRoot $directoryName
        if (-not (Test-Path -LiteralPath $destinationDirectory -PathType Container)) {
            throw "部署后缺少目录：$destinationDirectory"
        }
        foreach ($sourceFile in Get-ChildItem -LiteralPath $sourceDirectory -File -Recurse) {
            $relativePath = $sourceFile.FullName.Substring($sourceDirectory.Length).TrimStart([char]'\', [char]'/')
            $destinationFile = Join-Path $destinationDirectory $relativePath
            if (-not (Test-Path -LiteralPath $destinationFile -PathType Leaf)) {
                throw "部署后缺少文件：$destinationFile"
            }
            $sourceHash = (Get-FileHash -LiteralPath $sourceFile.FullName -Algorithm SHA256).Hash
            $destinationHash = (Get-FileHash -LiteralPath $destinationFile -Algorithm SHA256).Hash
            if ($sourceHash -ne $destinationHash) {
                throw "部署后文件校验失败：$relativePath"
            }
        }
    }
    $settingsPath = Join-Path $runtimeRoot 'settings.json'
    if (Test-Path -LiteralPath $settingsPath) {
        Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json | Out-Null
    }
    Test-ConfigHook
}

try {
    Test-Source
    $runningHotkeyListener = Get-DeployedHotkeyListenerProcess
    $hotkeyListenerWasRunning = $null -ne $runningHotkeyListener
    $hotkeyListenerStopped = $false
    $deploymentStarted = $false
    Backup-Runtime
    try {
        if ($hotkeyListenerWasRunning) {
            Stop-DeployedHotkeyListener -Process $runningHotkeyListener
            $hotkeyListenerStopped = $true
        }
        $deploymentStarted = $true
        Deploy-Files
        Test-DeployedFiles
        if ($hotkeyListenerWasRunning) {
            [void](Start-DeployedHotkeyListener)
            $hotkeyListenerStopped = $false
        }
    } catch {
        $deploymentError = $_.Exception.Message
        $recoveryErrors = [System.Collections.Generic.List[string]]::new()
        if ($deploymentStarted) {
            try { Restore-Runtime } catch { [void]$recoveryErrors.Add('恢复运行时失败：' + $_.Exception.Message) }
        }
        if ($hotkeyListenerStopped) {
            try {
                [void](Start-DeployedHotkeyListener)
                $hotkeyListenerStopped = $false
            } catch {
                [void]$recoveryErrors.Add('恢复原快捷键监听器失败：' + $_.Exception.Message)
            }
        }
        $recoverySuffix = if ($recoveryErrors.Count -gt 0) { ' ' + ($recoveryErrors -join ' ') } else { '' }
        throw ($deploymentError + $recoverySuffix)
    }
    Write-Host "部署完成：$runtimeRoot" -ForegroundColor Green
    Write-Host "运行时备份：$backupPath" -ForegroundColor Yellow
    if ($hotkeyListenerWasRunning) {
        Write-Host '快捷键监听器已使用部署后的源码恢复运行。' -ForegroundColor Green
    }
} finally {
    if (Test-Path -LiteralPath $stagingPath) {
        Remove-Item -LiteralPath $stagingPath -Recurse -Force -ErrorAction SilentlyContinue
    }
}
