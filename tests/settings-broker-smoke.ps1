[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$testRoot = Join-Path ([IO.Path]::GetTempPath()) ('codex-settings-broker-' + [guid]::NewGuid().ToString('N'))

function Invoke-Broker {
    param(
        [string]$BrokerPath,
        [string]$Operation,
        [object]$InputObject = $null
    )
    $arguments = @('-NoLogo', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', $BrokerPath, '-Operation', $Operation)
    if ($null -ne $InputObject) {
        $arguments += @('-InputJson', ($InputObject | ConvertTo-Json -Depth 30 -Compress))
    }
    $raw = & (Join-Path $PSHOME 'pwsh.exe') @arguments
    if ($LASTEXITCODE -ne 0 -and [string]::IsNullOrWhiteSpace(($raw -join ''))) {
        throw "Broker process failed for $Operation."
    }
    $result = $raw -join [Environment]::NewLine | ConvertFrom-Json
    return $result
}

try {
    New-Item -ItemType Directory -Force -Path $testRoot | Out-Null
    $broker = Join-Path $testRoot 'configure-notifications-settings-broker.ps1'
    Copy-Item (Join-Path $projectRoot 'runtime\configure-notifications-settings-broker.ps1') $broker
    Copy-Item (Join-Path $projectRoot 'runtime\codex-speech-hotkey-settings.ps1') (Join-Path $testRoot 'codex-speech-hotkey-settings.ps1')
    Copy-Item (Join-Path $projectRoot 'runtime\stop-codex-speech.ps1') (Join-Path $testRoot 'stop-codex-speech.ps1')
    Copy-Item (Join-Path $projectRoot 'runtime\notify-paths.ps1') (Join-Path $testRoot 'notify-paths.ps1')
    Copy-Item (Join-Path $projectRoot 'runtime\settings.template.json') (Join-Path $testRoot 'settings.template.json')
    $initialSettings = Get-Content -LiteralPath (Join-Path $testRoot 'settings.template.json') -Raw | ConvertFrom-Json
    $initialSettings | Add-Member -MemberType NoteProperty -Name brokerSmokeUnknown -Value 'preserve-me'
    $initialSettings.speechInterruptHotkey = 'Ctrl+Alt+F24'
    $initialSettings | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath (Join-Path $testRoot 'settings.json') -Encoding utf8

    $loaded = Invoke-Broker -BrokerPath $broker -Operation Load
    if (-not $loaded.ok -or $loaded.data.Stamp -eq 'missing') { throw 'Broker Load did not return an active stamp.' }
    $oldStamp = [string]$loaded.data.Stamp
    $draft = $loaded.data.Draft
    if ([bool]$draft.subagentChannels.sound -or [bool]$draft.subagentChannels.statusSpeech -or [bool]$draft.subagentChannels.responseSpeech) {
        throw 'Subagent channel defaults must all be disabled.'
    }
    $draft.subagentChannels.statusSpeech = $true
    $draft.speechChunkCharacters = 777
    $saved = Invoke-Broker -BrokerPath $broker -Operation Save -InputObject @{ draft = $draft; expectedStamp = $oldStamp; force = $false }
    if (-not $saved.ok -or [string]::IsNullOrWhiteSpace([string]$saved.data.Stamp)) { throw 'Broker Save did not return a new stamp.' }
    $written = Get-Content -LiteralPath (Join-Path $testRoot 'settings.json') -Raw | ConvertFrom-Json
    if ($written.speechChunkCharacters -ne 777 -or $written.brokerSmokeUnknown -ne 'preserve-me' -or -not [bool]$written.subagentChannels.statusSpeech -or [bool]$written.subagentChannels.responseSpeech) { throw 'Broker Save did not preserve the expected fields.' }

    $conflict = Invoke-Broker -BrokerPath $broker -Operation Save -InputObject @{ draft = $draft; expectedStamp = $oldStamp; force = $false }
    if ($conflict.ok -or $conflict.code -ne 'conflict') { throw 'Broker conflict detection did not trigger.' }

    $statePath = Join-Path $testRoot 'speech-state.json'
    [ordered]@{
        schemaVersion = 1; state = 'playing'; updatedAt = [DateTime]::UtcNow.ToString('o'); jobId = 'broker-state-test';
        category = 'completed'; taskName = 'broker smoke'; chunkIndex = 1; chunkCount = 2;
        currentText = '当前朗读片段'; message = ''
    } | ConvertTo-Json -Compress | Set-Content -LiteralPath $statePath -Encoding utf8
    $state = Invoke-Broker -BrokerPath $broker -Operation GetSpeechState
    if (-not $state.ok -or $state.data.state -ne 'playing' -or $state.data.currentText -ne '当前朗读片段') { throw 'Broker speech state read did not return the active state.' }
    $stopped = Invoke-Broker -BrokerPath $broker -Operation StopSpeech
    if (-not $stopped.ok -or (Test-Path -LiteralPath $statePath)) { throw 'Broker StopSpeech did not clear the speech state.' }

    Write-Output 'Settings broker smoke passed; settings persistence, conflict detection, speech state read, and stop cleanup are working.'
} finally {
    if (Test-Path -LiteralPath $testRoot) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
