$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent $PSScriptRoot
$adapter = Get-Content -LiteralPath (Join-Path $projectRoot 'ui-wpf\Services\CompositionAcrylicAdapter.cs') -Raw
$materialService = Get-Content -LiteralPath (Join-Path $projectRoot 'ui-wpf\Services\WindowMaterialService.cs') -Raw

if ($materialService -match 'CompositionAcrylicAdapter\.TryApply\(\s*window') {
    throw 'The root WPF window must not attach the optional Desktop Acrylic target; use the DWM/static fallback so controls cannot be covered.'
}
if ($materialService -match 'ExtendFrameIntoClientArea\(hwnd\)' -or
    $materialService -match 'SetAttribute\(hwnd, DwmwaSystemBackdropType') {
    throw 'The root WPF window must not extend a full-window DWM frame or system backdrop over the WPF client area.'
}

if ($adapter -notmatch 'createTarget\(interopPointer, hwnd, isTopmost: 0') {
    throw 'Desktop Acrylic target must stay behind the WPF visual tree; a topmost composition target hides the settings content.'
}
if ($adapter -match 'createTarget\(interopPointer, hwnd, isTopmost: 1') {
    throw 'Desktop Acrylic target is still topmost and can cover the settings content.'
}

Write-Output 'WPF material overlay regression contract is present: the root WPF window uses a safe painted-glass path.'
