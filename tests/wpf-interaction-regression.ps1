$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent $PSScriptRoot
$appXaml = Get-Content -LiteralPath (Join-Path $projectRoot 'ui-wpf\App.xaml') -Raw
$appCode = Get-Content -LiteralPath (Join-Path $projectRoot 'ui-wpf\App.xaml.cs') -Raw
$mainXaml = Get-Content -LiteralPath (Join-Path $projectRoot 'ui-wpf\MainWindow.xaml') -Raw
$mainCode = Get-Content -LiteralPath (Join-Path $projectRoot 'ui-wpf\MainWindow.xaml.cs') -Raw

if ($appXaml -notmatch '<EventSetter Event="Loaded" Handler="ToggleSwitch_Loaded" />' -or
    $appXaml -notmatch '<EventSetter Event="Checked" Handler="ToggleSwitch_StateChanged" />' -or
    $appXaml -notmatch '<EventSetter Event="Unchecked" Handler="ToggleSwitch_StateChanged" />') {
    throw 'Toggle switch style must normalize all instances and respond to both checked states.'
}
if ($appCode -notmatch 'ToggleSwitch_StateChanged' -or
    $appCode -notmatch 'DoubleAnimation' -or
    $appCode -notmatch 'TranslateTransform\.XProperty' -or
    $appCode -notmatch 'BeginAnimation') {
    throw 'Toggle switch state changes must animate the thumb from its current position.'
}
if ($mainXaml -notmatch 'AllowsTransparency="True"' -or
    $mainXaml -notmatch '<shell:WindowChrome\.WindowChrome>' -or
    $mainXaml -notmatch 'CaptionHeight="48"' -or
    $mainXaml -notmatch 'ResizeBorderThickness="8"') {
    throw 'Main window must use a transparent WindowChrome caption and resize frame.'
}
if ($mainCode -notmatch 'private void Header_MouseLeftButtonDown' -or $mainCode -notmatch 'DragMove\(\)') {
    throw 'Header must retain a WPF DragMove fallback for the custom caption surface.'
}
if ($mainCode -match 'NormalizeToggleThumbPositions') {
    throw 'A global post-load thumb reset can cancel switch animations and miss generated items.'
}

Write-Output 'WPF interaction regression contract is present: WPF drag, all switch states, and interruptible thumb animation.'
