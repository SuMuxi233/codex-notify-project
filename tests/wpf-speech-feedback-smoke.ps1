[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$xaml = Get-Content -Raw (Join-Path $projectRoot 'ui-wpf\MainWindow.xaml')
$code = Get-Content -Raw (Join-Path $projectRoot 'ui-wpf\MainWindow.xaml.cs')
$models = Get-Content -Raw (Join-Path $projectRoot 'ui-wpf\Models\SettingsModels.cs')
$adapter = Get-Content -Raw (Join-Path $projectRoot 'ui-wpf\Services\PowerShellSettingsAdapter.cs')
$broker = Get-Content -Raw (Join-Path $projectRoot 'runtime\configure-notifications-settings-broker.ps1')
$worker = Get-Content -Raw (Join-Path $projectRoot 'runtime\codex-speech-worker.ps1')
$stop = Get-Content -Raw (Join-Path $projectRoot 'runtime\stop-codex-speech.ps1')

function Assert-Contains {
    param([string]$Text, [string]$Pattern, [string]$Message)
    if ($Text -notmatch $Pattern) { throw $Message }
}

Assert-Contains $xaml 'x:Name="SpeechFeedbackCard"' 'WPF Basic page must include the live speech feedback card.'
Assert-Contains $xaml 'x:Name="SpeechFeedbackText"' 'Speech feedback card must expose the current speech text.'
Assert-Contains $xaml 'x:Name="SpeechProgressTrack"' 'Speech feedback card must expose chunk progress.'
Assert-Contains $xaml 'Click="StopSpeechButton_Click"' 'Speech feedback card must expose a stop action.'
Assert-Contains $code ([regex]::Escape('new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(500) }')) 'WPF must poll speech state without spawning a broker process on every tick.'
Assert-Contains $code 'GetSpeechStateAsync' 'WPF must read the speech state.'
Assert-Contains $code 'StopSpeechAsync' 'WPF must route interruption through the stop operation.'
Assert-Contains $models 'class SpeechStateSnapshot' 'WPF models must define the speech state contract.'
Assert-Contains $adapter 'speech-state.json' 'The WPF adapter must locate the runtime speech state file.'
Assert-Contains $broker "'GetSpeechState'" 'The settings broker must expose speech state reads.'
Assert-Contains $broker "'StopSpeech'" 'The settings broker must expose speech interruption.'
Assert-Contains $worker 'speech-state.json' 'The worker must publish speech state.'
Assert-Contains $worker ([regex]::Escape('[System.IO.File]::Move($temporaryPath, $statePath, $true)')) 'Speech state writes must be atomic.'
Assert-Contains $stop 'speech-state.json' 'Manual interruption must clear speech state.'

Write-Output 'WPF speech feedback smoke passed; live state, progress, stop action, and cleanup contracts are present.'
