$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent $PSScriptRoot
$appXamlPath = Join-Path $projectRoot 'ui-wpf\App.xaml'
$xaml = Get-Content -LiteralPath $appXamlPath -Raw
$styleStart = $xaml.IndexOf('<Style x:Key="ComboBoxStyle"', [System.StringComparison]::Ordinal)
$styleEnd = $xaml.IndexOf('</Application.Resources>', $styleStart, [System.StringComparison]::Ordinal)
if ($styleStart -lt 0 -or $styleEnd -lt 0) {
    throw 'ComboBoxStyle was not found in App.xaml.'
}

$style = $xaml.Substring($styleStart, $styleEnd - $styleStart)
if ($style -notmatch '<ToggleButton\s+x:Name="DropDownToggle"') {
    throw 'ComboBoxStyle has no mouse-interactive DropDownToggle.'
}
if ($style -notmatch 'IsChecked="\{Binding\s+IsDropDownOpen,\s*RelativeSource=\{RelativeSource\s+TemplatedParent\},\s*Mode=TwoWay\}"') {
    throw 'DropDownToggle is not two-way bound to IsDropDownOpen.'
}
if ($style -notmatch 'StaysOpen="False"') {
    throw 'ComboBox popup must close after an item or outside click.'
}

Write-Host 'WPF dropdown template smoke passed; click target, open binding, and popup close behavior are present.' -ForegroundColor Green
