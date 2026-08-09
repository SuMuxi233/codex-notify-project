$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent $PSScriptRoot
$mainCode = Get-Content -LiteralPath (Join-Path $projectRoot 'ui-wpf\MainWindow.xaml.cs') -Raw
$mainXaml = Get-Content -LiteralPath (Join-Path $projectRoot 'ui-wpf\MainWindow.xaml') -Raw
$promptXaml = Get-Content -LiteralPath (Join-Path $projectRoot 'ui-wpf\PromptWindow.xaml') -Raw
$promptCode = Get-Content -LiteralPath (Join-Path $projectRoot 'ui-wpf\PromptWindow.xaml.cs') -Raw

if ($mainCode -match 'WindowContent\.Effect\s*=\s*blur' -or $mainCode -match 'BeginAnimation\(BlurEffect\.RadiusProperty') {
    throw 'Modal animation must not apply or animate a BlurEffect on the live full-window content.'
}
if ($mainCode -notmatch 'CaptureBlurredWindowContent' -or
    $mainCode -notmatch 'ModalSnapshotBlurRadius\s*=\s*12' -or
    $mainCode -notmatch 'WindowContent\.Visibility\s*=\s*Visibility\.Hidden' -or
    $mainCode -notmatch 'ModalBackdropSnapshot\.Source') {
    throw 'Modal backdrop must use a one-time blurred snapshot so the live transparent window is not re-rasterized.'
}
if ($mainXaml -notmatch 'x:Name="ModalBackdropSnapshot"') {
    throw 'Main window must provide a cached modal backdrop snapshot layer.'
}
if ($promptXaml -notmatch 'CacheMode="\{StaticResource ModalSurfaceCache\}"') {
    throw 'Animated confirmation content must use a bitmap cache for the transparent prompt window.'
}
if ($promptCode -match 'ElasticEase' -or $promptCode -notmatch 'ModalDurationMilliseconds\s*=\s*220') {
    throw 'Confirmation animation must use the short stable modal transition.'
}

Write-Output 'WPF animation regression passed; modal blur is snapshotted and animated transparent surfaces are cached.'
