$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent $PSScriptRoot
$xaml = Get-Content -LiteralPath (Join-Path $projectRoot 'ui-wpf\MainWindow.xaml') -Raw

function Assert-Binding {
    param([string]$Name, [string]$Pattern)

    $elementPattern = '<(?:TextBox|ComboBox)[^>]*x:Name="' + [regex]::Escape($Name) + '"[^>]*>'
    $element = [regex]::Match($xaml, $elementPattern).Value
    if ([string]::IsNullOrWhiteSpace($element) -or $element -notmatch $Pattern) {
        throw "$Name must bind its current value before SaveDraftAsync reads the view model."
    }
}

Assert-Binding 'AudioModeCombo' 'SelectedValue="\{Binding SelectedAudioMode, Mode=TwoWay\}"'
Assert-Binding 'EngineCombo' 'SelectedValue="\{Binding SelectedEngine, Mode=TwoWay\}"'
Assert-Binding 'VoiceCombo' 'SelectedValue="\{Binding SelectedVoice, Mode=TwoWay\}"'
Assert-Binding 'MaxCharactersTextBox' 'Text="\{Binding MaxCharacters, Mode=TwoWay, UpdateSourceTrigger=PropertyChanged\}"'
Assert-Binding 'ChunkCharactersTextBox' 'Text="\{Binding ChunkCharacters, Mode=TwoWay, UpdateSourceTrigger=PropertyChanged\}"'
Assert-Binding 'EdgeRateTextBox' 'Text="\{Binding EdgeRate, Mode=TwoWay, UpdateSourceTrigger=PropertyChanged\}"'
Assert-Binding 'EdgeVolumeTextBox' 'Text="\{Binding EdgeVolume, Mode=TwoWay, UpdateSourceTrigger=PropertyChanged\}"'
Assert-Binding 'EdgePitchTextBox' 'Text="\{Binding EdgePitch, Mode=TwoWay, UpdateSourceTrigger=PropertyChanged\}"'
Assert-Binding 'SystemRateTextBox' 'Text="\{Binding SystemRate, Mode=TwoWay, UpdateSourceTrigger=PropertyChanged\}"'
Assert-Binding 'SystemVolumeTextBox' 'Text="\{Binding SystemVolume, Mode=TwoWay, UpdateSourceTrigger=PropertyChanged\}"'
Assert-Binding 'TimeoutTextBox' 'Text="\{Binding Timeout, Mode=TwoWay, UpdateSourceTrigger=PropertyChanged\}"'
Assert-Binding 'RetryCountTextBox' 'Text="\{Binding RetryCount, Mode=TwoWay, UpdateSourceTrigger=PropertyChanged\}"'
Assert-Binding 'RetryDelayTextBox' 'Text="\{Binding RetryDelay, Mode=TwoWay, UpdateSourceTrigger=PropertyChanged\}"'
Assert-Binding 'WorkerIdleTextBox' 'Text="\{Binding WorkerIdle, Mode=TwoWay, UpdateSourceTrigger=PropertyChanged\}"'

foreach ($channel in @('Sound', 'Status', 'Response')) {
    $pattern = 'SubagentRow\.' + [regex]::Escape($channel) + ', Mode=TwoWay'
    if ($xaml -notmatch $pattern) {
        throw "Subagent event row must bind its $channel channel to the settings draft."
    }
}

Write-Output 'WPF settings binding regression passed; editable controls feed the draft used by SaveDraftAsync.'
