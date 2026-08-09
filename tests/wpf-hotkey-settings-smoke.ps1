[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$xaml = Get-Content -LiteralPath (Join-Path $projectRoot 'ui-wpf\MainWindow.xaml') -Raw
$windowCode = Get-Content -LiteralPath (Join-Path $projectRoot 'ui-wpf\MainWindow.xaml.cs') -Raw
$models = Get-Content -LiteralPath (Join-Path $projectRoot 'ui-wpf\Models\SettingsModels.cs') -Raw
$viewModel = Get-Content -LiteralPath (Join-Path $projectRoot 'ui-wpf\Models\MainWindowViewModel.cs') -Raw
$localization = Get-Content -LiteralPath (Join-Path $projectRoot 'ui-wpf\Services\Localization.cs') -Raw

foreach ($contract in @(
    'x:Name="HotkeyRecorderTextBox"',
    'PreviewKeyDown="HotkeyRecorder_PreviewKeyDown"',
    'x:Name="HotkeyClearButton"',
    'x:Name="HotkeyResetButton"',
    'x:Name="HotkeyErrorText"'
)) {
    if ($xaml -notmatch [regex]::Escape($contract)) { throw "Missing WPF hotkey contract: $contract" }
}
if ($models -notmatch 'JsonPropertyName\("speechInterruptHotkey"\)') { throw 'SettingsDraft does not serialize speechInterruptHotkey.' }
if ($models -notmatch 'HotkeyStateSnapshot HotkeyState') { throw 'Settings snapshots do not expose listener diagnostics.' }
if ($viewModel -notmatch 'SpeechInterruptHotkey = draft\.SpeechInterruptHotkey' -or $viewModel -notmatch 'SpeechInterruptHotkey = SpeechInterruptHotkey') {
    throw 'The WPF view model does not round-trip the interrupt hotkey.'
}
if ($windowCode -notmatch 'ModifierKeys\.Control \| ModifierKeys\.Alt \| ModifierKeys\.Windows') { throw 'The recorder does not enforce the safe modifier policy.' }
if ($windowCode -notmatch 'Ctrl\+Alt\+Shift\+S') { throw 'The recorder does not reserve the fixed listener exit shortcut.' }
if ($localization -notmatch '朗读打断快捷键' -or $localization -notmatch 'Reading interrupt hotkey') { throw 'The hotkey recorder is not bilingual.' }

Write-Output 'WPF hotkey settings smoke passed; recorder, actions, diagnostics, draft round-trip, and localization contracts are present.'
