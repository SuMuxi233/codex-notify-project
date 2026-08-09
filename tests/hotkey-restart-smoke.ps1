[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$testRoot = Join-Path ([IO.Path]::GetTempPath()) ('codex-hotkey-restart-' + [guid]::NewGuid().ToString('N'))
$initialProcess = $null
$occupierProcess = $null
$previousTestIsolation = [Environment]::GetEnvironmentVariable('CODEX_NOTIFY_HOTKEY_TEST_ISOLATION', 'Process')

function Invoke-Broker {
    param([string]$BrokerPath, [string]$Operation, [object]$InputObject = $null)
    $arguments = @('-NoLogo', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', $BrokerPath, '-Operation', $Operation)
    if ($null -ne $InputObject) { $arguments += @('-InputJson', ($InputObject | ConvertTo-Json -Depth 30 -Compress)) }
    $raw = & (Join-Path $PSHOME 'pwsh.exe') @arguments
    return ($raw -join [Environment]::NewLine | ConvertFrom-Json)
}

function Wait-ListenerPid {
    param([string]$Root, [int]$NotPid = 0)
    $pidPath = Join-Path $Root 'hotkey.pid'
    $deadline = [DateTime]::UtcNow.AddSeconds(5)
    while ([DateTime]::UtcNow -lt $deadline) {
        if (Test-Path -LiteralPath $pidPath) {
            $listenerPid = 0
            if ([int]::TryParse((Get-Content -LiteralPath $pidPath -Raw).Trim(), [ref]$listenerPid) -and $listenerPid -gt 0 -and $listenerPid -ne $NotPid) {
                if (Get-Process -Id $listenerPid -ErrorAction SilentlyContinue) { return $listenerPid }
            }
        }
        Start-Sleep -Milliseconds 50
    }
    return 0
}

function Stop-OwnedListener {
    param([string]$Root)
    $pidPath = Join-Path $Root 'hotkey.pid'
    if (-not (Test-Path -LiteralPath $pidPath)) { return }
    $listenerPid = 0
    if (-not [int]::TryParse((Get-Content -LiteralPath $pidPath -Raw).Trim(), [ref]$listenerPid)) { return }
    $process = Get-Process -Id $listenerPid -ErrorAction SilentlyContinue
    $statePath = Join-Path $Root 'hotkey-state.json'
    $state = if (Test-Path -LiteralPath $statePath) { Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json } else { $null }
    if ($process -and $state -and [int]$state.listenerPid -eq $listenerPid -and [Math]::Abs(($process.StartTime.ToUniversalTime() - ([DateTime]$state.listenerStartedAt).ToUniversalTime()).TotalSeconds) -le 1) {
        & (Join-Path $Root 'stop-codex-speech-hotkey.ps1') *> $null
        try { (Get-Process -Id $listenerPid -ErrorAction Stop).WaitForExit(3000) } catch { }
    }
}

try {
    [Environment]::SetEnvironmentVariable('CODEX_NOTIFY_HOTKEY_TEST_ISOLATION', '1', 'Process')
    New-Item -ItemType Directory -Force -Path $testRoot | Out-Null
    foreach ($fileName in @(
        'configure-notifications-settings-broker.ps1', 'codex-speech-hotkey-settings.ps1', 'codex-speech-hotkey.ps1',
        'stop-codex-speech-hotkey.ps1', 'stop-codex-speech.ps1', 'notify-paths.ps1', 'settings.template.json'
    )) {
        Copy-Item -LiteralPath (Join-Path $projectRoot "runtime\$fileName") -Destination (Join-Path $testRoot $fileName)
    }
    $initialSettings = Get-Content -LiteralPath (Join-Path $testRoot 'settings.template.json') -Raw | ConvertFrom-Json
    $initialSettings.speechInterruptHotkey = 'Ctrl+Alt+F23'
    $initialSettings | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath (Join-Path $testRoot 'settings.json') -Encoding utf8

    $initialProcess = Start-Process -FilePath (Join-Path $PSHOME 'pwsh.exe') -ArgumentList @(
        '-NoLogo', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $testRoot 'codex-speech-hotkey.ps1'), '-TestIsolation'
    ) -WindowStyle Hidden -PassThru
    $oldPid = Wait-ListenerPid -Root $testRoot
    if ($oldPid -le 0) { throw 'The initial hotkey listener did not start.' }

    $brokerPath = Join-Path $testRoot 'configure-notifications-settings-broker.ps1'
    $loaded = Invoke-Broker -BrokerPath $brokerPath -Operation Load
    $draft = $loaded.data.Draft
    $draft.speechInterruptHotkey = 'Ctrl+Alt+F24'
    $saved = Invoke-Broker -BrokerPath $brokerPath -Operation Save -InputObject @{
        draft = $draft; expectedStamp = [string]$loaded.data.Stamp; force = $false
    }
    if (-not $saved.ok) { throw "Broker Save failed: $($saved.code) $($saved.message)" }
    $newPid = Wait-ListenerPid -Root $testRoot -NotPid $oldPid
    if ($newPid -le 0) { throw 'Saving a new hotkey did not restart the running listener.' }
    if (Get-Process -Id $oldPid -ErrorAction SilentlyContinue) { throw 'The previous hotkey listener remained alive after Save.' }
    $state = Get-Content -LiteralPath (Join-Path $testRoot 'hotkey-state.json') -Raw | ConvertFrom-Json
    if ($state.status -ne 'registered' -or $state.activeHotkey -ne 'Ctrl+Alt+F24') {
        throw 'The restarted listener did not activate the saved hotkey.'
    }

    Copy-Item -LiteralPath (Join-Path $testRoot 'stop-codex-speech-hotkey.ps1') -Destination (Join-Path $testRoot 'stop-codex-speech-hotkey-original.ps1') -Force
    Copy-Item -LiteralPath (Join-Path $projectRoot 'tests\fixtures\delayed-hotkey-stop.ps1') -Destination (Join-Path $testRoot 'stop-codex-speech-hotkey.ps1') -Force
    $readyPath = Join-Path $testRoot 'occupier-ready'
    $releasePath = Join-Path $testRoot 'occupier-release'
    $occupierProcess = Start-Process -FilePath (Join-Path $PSHOME 'pwsh.exe') -ArgumentList @(
        '-NoLogo', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File',
        (Join-Path $projectRoot 'tests\fixtures\hold-hotkey-after-setting.ps1'),
        '-SettingsPath', (Join-Path $testRoot 'settings.json'), '-ReadyPath', $readyPath, '-ReleasePath', $releasePath
    ) -WindowStyle Hidden -PassThru

    $rollbackLoad = Invoke-Broker -BrokerPath $brokerPath -Operation Load
    $rollbackDraft = $rollbackLoad.data.Draft
    $rollbackDraft.speechInterruptHotkey = 'Ctrl+Alt+F22'
    $failedSave = Invoke-Broker -BrokerPath $brokerPath -Operation Save -InputObject @{
        draft = $rollbackDraft; expectedStamp = [string]$rollbackLoad.data.Stamp; force = $false
    }
    if ($failedSave.ok -or $failedSave.code -ne 'hotkey-apply-failed') {
        throw "A post-write hotkey registration race did not fail transactionally: ok=$($failedSave.ok) code=$($failedSave.code) message=$($failedSave.message)"
    }
    $restoredSettings = Get-Content -LiteralPath (Join-Path $testRoot 'settings.json') -Raw | ConvertFrom-Json
    $restoredState = Get-Content -LiteralPath (Join-Path $testRoot 'hotkey-state.json') -Raw | ConvertFrom-Json
    if ($restoredSettings.speechInterruptHotkey -ne 'Ctrl+Alt+F24' -or $restoredState.status -ne 'registered' -or $restoredState.activeHotkey -ne 'Ctrl+Alt+F24') {
        throw 'A post-write registration failure did not restore the prior settings and listener.'
    }
    Set-Content -LiteralPath $releasePath -Value 'release' -Encoding ascii
    if (-not $occupierProcess.WaitForExit(3000)) { throw 'The isolated hotkey occupier did not exit.' }
    if ($occupierProcess.ExitCode -ne 0) { throw "The isolated hotkey occupier failed with exit code $($occupierProcess.ExitCode)." }

    Stop-OwnedListener -Root $testRoot
    $stoppedLoad = Invoke-Broker -BrokerPath $brokerPath -Operation Load
    $stoppedDraft = $stoppedLoad.data.Draft
    $stoppedDraft.speechInterruptHotkey = 'Ctrl+Alt+F21'
    $stoppedSave = Invoke-Broker -BrokerPath $brokerPath -Operation Save -InputObject @{
        draft = $stoppedDraft; expectedStamp = [string]$stoppedLoad.data.Stamp; force = $false
    }
    if (-not $stoppedSave.ok -or $stoppedSave.data.HotkeyState.status -ne 'stopped' -or $stoppedSave.data.HotkeyState.configuredHotkey -ne 'Ctrl+Alt+F21') {
        throw 'Saving while stopped did not keep the listener stopped with the new configured shortcut.'
    }
    if (Test-Path -LiteralPath (Join-Path $testRoot 'hotkey.pid')) {
        throw 'Saving while stopped unexpectedly started the hotkey listener.'
    }

    Write-Output 'Hotkey restart smoke passed; Save restarts a running listener, rolls back a post-write conflict, and keeps a stopped listener stopped.'
} finally {
    [Environment]::SetEnvironmentVariable('CODEX_NOTIFY_HOTKEY_TEST_ISOLATION', $previousTestIsolation, 'Process')
    if ($occupierProcess -and -not $occupierProcess.HasExited) {
        if ($releasePath) { Set-Content -LiteralPath $releasePath -Value 'release' -Encoding ascii -ErrorAction SilentlyContinue }
        if (-not $occupierProcess.WaitForExit(1000)) { Stop-Process -Id $occupierProcess.Id -Force -ErrorAction SilentlyContinue }
    }
    Stop-OwnedListener -Root $testRoot
    if ($initialProcess -and -not $initialProcess.HasExited) {
        Stop-Process -Id $initialProcess.Id -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path -LiteralPath $testRoot) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
