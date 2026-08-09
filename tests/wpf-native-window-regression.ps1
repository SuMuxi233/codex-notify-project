$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent $PSScriptRoot
$mainXaml = Get-Content -LiteralPath (Join-Path $projectRoot 'ui-wpf\MainWindow.xaml') -Raw
$promptXaml = Get-Content -LiteralPath (Join-Path $projectRoot 'ui-wpf\PromptWindow.xaml') -Raw
$materialCode = Get-Content -LiteralPath (Join-Path $projectRoot 'ui-wpf\Services\WindowMaterialService.cs') -Raw

if ($mainXaml -notmatch 'AllowsTransparency="True"') {
    throw 'Main window must use WPF transparency so the desktop can show through the glass surface.'
}
if ($mainXaml -notmatch 'xmlns:shell="clr-namespace:System\.Windows\.Shell;assembly=PresentationFramework"') {
    throw 'Main window must declare the WPF WindowChrome namespace.'
}
if ($mainXaml -notmatch '<shell:WindowChrome\.WindowChrome>') {
    throw 'Main window must use WindowChrome so the native caption and resize frame remain draggable.'
}
if ($mainXaml -notmatch 'CaptionHeight="48"' -or $mainXaml -notmatch 'ResizeBorderThickness="8"') {
    throw 'WindowChrome must cover the custom header and resize border.'
}
if ($mainXaml -notmatch 'GlassFrameThickness="0"') {
    throw 'WindowChrome must keep the client area on the WPF-painted surface.'
}
if ($mainXaml -match '<Border x:Name="WindowSurface" Background="Transparent"' -or
    $mainXaml -notmatch '<Border x:Name="WindowSurface" Background="\{StaticResource WindowBackgroundBrush\}"') {
    throw 'The window surface must paint a translucent material instead of exposing a black WPF clear surface.'
}
if ($mainXaml -notmatch 'CornerRadius="18"' -or $mainXaml -notmatch 'CornerRadius="18,0,0,18"') {
    throw 'The native and WPF window surfaces must share the 18px corner language.'
}
if ($mainXaml -notmatch 'shell:WindowChrome\.IsHitTestVisibleInChrome="True"') {
    throw 'Window controls must remain clickable inside the native caption area.'
}
if ($promptXaml -notmatch 'AllowsTransparency="True"') {
    throw 'Prompt window must also use the transparent WPF glass path.'
}
if ($materialCode -notmatch 'DwmSetWindowAttribute' -or
    $materialCode -notmatch 'ApplyWindowCorners' -or
    $materialCode -match 'ExtendFrameIntoClientArea\(hwnd\)' -or
    $materialCode -match 'SetAttribute\(hwnd, DwmwaSystemBackdropType') {
    throw 'Material service must keep the root WPF client area free of full-window DWM backdrops.'
}
if ($materialCode -notmatch 'DwmWindowCornerDoNotRound') {
    throw 'Material service must explicitly remove DWM rounding while maximized.'
}

Write-Output 'WPF native window regression contract is present.'
