[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$testRoot = Join-Path ([IO.Path]::GetTempPath()) ('codex-hotkey-listener-' + [guid]::NewGuid().ToString('N'))
$listenerProcess = $null

try {
    New-Item -ItemType Directory -Force -Path $testRoot | Out-Null
    foreach ($fileName in @('codex-speech-hotkey.ps1', 'codex-speech-hotkey-settings.ps1', 'stop-codex-speech.ps1')) {
        Copy-Item -LiteralPath (Join-Path $projectRoot "runtime\$fileName") -Destination (Join-Path $testRoot $fileName)
    }
    [ordered]@{
        settingsSchemaVersion = 2
        speechInterruptHotkey = 'Ctrl+Alt+F24'
    } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $testRoot 'settings.json') -Encoding utf8
    [IO.File]::WriteAllText((Join-Path $testRoot 'speech-job.json'), '{"taskId":"hotkey-listener-smoke"}')

    $listenerProcess = Start-Process -FilePath (Join-Path $PSHOME 'pwsh.exe') -ArgumentList @(
        '-NoLogo', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass',
        '-File', (Join-Path $testRoot 'codex-speech-hotkey.ps1'), '-SelfTest'
    ) -WindowStyle Hidden -PassThru
    if (-not $listenerProcess.WaitForExit(5000)) {
        Stop-Process -Id $listenerProcess.Id -Force -ErrorAction SilentlyContinue
        throw 'Hotkey listener self-test did not exit; the diagnostic message loop is unavailable.'
    }
    if ($listenerProcess.ExitCode -ne 0) { throw "Hotkey listener self-test exited with $($listenerProcess.ExitCode)." }
    if (Test-Path -LiteralPath (Join-Path $testRoot 'speech-job.json')) { throw 'The configured interrupt hotkey did not remove the pending speech job.' }
    if (Test-Path -LiteralPath (Join-Path $testRoot 'hotkey.pid')) { throw 'The listener self-test left hotkey.pid behind.' }
    $state = Get-Content -LiteralPath (Join-Path $testRoot 'hotkey-state.json') -Raw | ConvertFrom-Json
    if ($state.configuredHotkey -ne 'Ctrl+Alt+F24' -or $state.status -ne 'stopped') {
        throw 'The listener did not publish the configured hotkey lifecycle.'
    }

    Write-Output 'Hotkey listener smoke passed; a configured global hotkey drove the real stop handler and cleaned its lifecycle files.'
} finally {
    if ($listenerProcess -and -not $listenerProcess.HasExited) {
        Stop-Process -Id $listenerProcess.Id -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path -LiteralPath $testRoot) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
