$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent $PSScriptRoot
$appXaml = Get-Content -LiteralPath (Join-Path $projectRoot 'ui-wpf\App.xaml') -Raw
$projectCode = Get-Content -LiteralPath (Join-Path $projectRoot 'ui-wpf\CodexNotify.Settings.csproj') -Raw
$mainXaml = Get-Content -LiteralPath (Join-Path $projectRoot 'ui-wpf\MainWindow.xaml') -Raw
$promptXaml = Get-Content -LiteralPath (Join-Path $projectRoot 'ui-wpf\PromptWindow.xaml') -Raw
$mainCode = Get-Content -LiteralPath (Join-Path $projectRoot 'ui-wpf\MainWindow.xaml.cs') -Raw
$promptCode = Get-Content -LiteralPath (Join-Path $projectRoot 'ui-wpf\PromptWindow.xaml.cs') -Raw
$appCode = Get-Content -LiteralPath (Join-Path $projectRoot 'ui-wpf\App.xaml.cs') -Raw
$materialCode = Get-Content -LiteralPath (Join-Path $projectRoot 'ui-wpf\Services\WindowMaterialService.cs') -Raw
$adapterCode = Get-Content -LiteralPath (Join-Path $projectRoot 'ui-wpf\Services\CompositionAcrylicAdapter.cs') -Raw

if ($promptXaml -match 'WindowStyle="None"\s+AllowsTransparency="False"\s+Background="\{StaticResource SurfaceBrush\}"') {
    throw 'Prompt window must not paint an opaque SurfaceBrush over the owner.'
}
if ($promptXaml -notmatch 'WindowStyle="None"[^\r\n]*AllowsTransparency="True"[^\r\n]*Background="Transparent"') {
    throw 'Prompt window must use a transparent WPF root so its glass surface can reveal the desktop.'
}
if ($promptXaml -notmatch '<Border x:Name="PromptSurface"\s+Background="\{StaticResource GlassPanelBrush\}"') {
    throw 'Prompt surface must use the translucent glass panel brush.'
}
if ($promptXaml -notmatch 'x:Name="InactiveMaterialOverlay"' -or $promptCode -notmatch 'InactiveMaterialOverlay') {
    throw 'Confirmation dialog must animate the same subtle inactive material state as the main window.'
}
if ($mainXaml -notmatch '<Grid x:Name="WindowContent">' -or $mainXaml -notmatch 'x:Name="ModalBackdropSnapshot"') {
    throw 'Main content must be separable from the cached modal backdrop snapshot and scrim.'
}
if ($mainXaml -notmatch 'Activated="Window_Activated"' -or $mainXaml -notmatch 'Deactivated="Window_Deactivated"') {
    throw 'Main window must forward activation changes to the material state controller.'
}
if ($mainXaml -notmatch 'x:Name="InactiveMaterialOverlay"' -or $appXaml -notmatch 'InactiveMaterialOverlayBrush') {
    throw 'Main window must have a subtle inactive-state overlay that can be disabled for reduced motion.'
}
if ($mainCode -notmatch 'WindowMaterialService\.TryApply\(this\)' -or $mainCode -notmatch 'WindowMaterialService\.UpdateActivationState') {
    throw 'Main window must apply the optional material adapter and update its activation state.'
}
if ($promptXaml -notmatch 'Activated="Window_Activated"' -or $promptXaml -notmatch 'Deactivated="Window_Deactivated"') {
    throw 'Confirmation dialog must forward activation changes to the material state controller.'
}
if ($promptCode -notmatch 'WindowMaterialService\.TryApply\(this' -or $promptCode -notmatch 'WindowMaterialService\.UpdateActivationState') {
    throw 'Confirmation dialog must use the same optional material adapter and activation state.'
}
if ($mainCode -notmatch 'CaptureBlurredWindowContent' -or
    $mainCode -notmatch 'ModalBackdropSnapshot\.Source' -or
    $mainCode -notmatch 'WindowContent\.Visibility\s*=\s*Visibility\.Hidden') {
    throw 'Showing a modal must use a one-time blurred snapshot instead of a live full-window effect.'
}
if ($mainCode -notmatch 'ModalBackdropSnapshot\.Source\s*=\s*null' -or $mainCode -notmatch 'WindowContent\.Visibility\s*=\s*Visibility\.Visible') {
    throw 'Closing a modal must restore the live owner content and release the backdrop snapshot.'
}
if ($mainXaml -notmatch '<Border x:Name="WindowSurface"[^>]*SizeChanged="WindowSurface_SizeChanged"') {
    throw 'Window surface must update a clip geometry when its size changes.'
}
if ($mainXaml -notmatch 'WindowStyle="None" ResizeMode="CanResize"' -or
    $mainXaml -notmatch 'AllowsTransparency="True"' -or
    $mainXaml -notmatch 'Background="Transparent"') {
    throw 'Main window must use a transparent WPF surface so the glass can reveal the desktop.'
}
if ($mainXaml -notmatch '<Border x:Name="WindowSurface"\s+Background="\{StaticResource WindowBackgroundBrush\}"') {
    throw 'Window surface must paint the translucent material instead of a black transparent clear surface.'
}
if ($mainXaml -notmatch '<Grid x:Name="GlassBackdrop"' -or $mainXaml -notmatch 'GlassAmbientBrush' -or $mainXaml -notmatch 'GlassSheenBrush' -or $mainXaml -match 'GlassBloom') {
    throw 'Main window must keep a neutral WPF-painted glass backdrop without decorative color blooms.'
}
if ($promptXaml -notmatch '<Grid x:Name="PromptGlassBackdrop"' -or $promptXaml -notmatch 'GlassSheenBrush' -or $promptXaml -match 'GlassBloom') {
    throw 'Confirmation dialog must keep the neutral WPF-painted glass backdrop.'
}
if ($mainXaml -notmatch '<shell:WindowChrome\.WindowChrome>') {
    throw 'Main window must use WindowChrome for native caption dragging and resizing.'
}
if ($mainCode -notmatch 'WindowSurface\.Clip\s*=\s*new RectangleGeometry') {
    throw 'Window surface content must be clipped to its rounded rectangle.'
}
if ($mainCode -notmatch 'WindowMaterialService\.ApplyWindowCorners\(this\)') {
    throw 'Main window must update the DWM corner preference when its boundary changes.'
}
if ($materialCode -notmatch 'DwmSetWindowAttribute' -or $materialCode -notmatch 'ApplyWindowCorners' -or $materialCode -match 'SetAttribute\(hwnd, DwmwaSystemBackdropType') {
    throw 'WPF material service must keep native corner handling without attaching a full-window backdrop.'
}
if ($materialCode -match 'CompositionAcrylicAdapter\.TryApply\(window, gradientColor\)' -or $materialCode -notmatch 'TryApplyAcrylic') {
    throw 'The root WPF window must avoid the optional Composition adapter and keep the legacy fallback.'
}
if ($materialCode -notmatch 'InactiveOverlayOpacity\s*=\s*0\.48' -or $materialCode -notmatch 'MaterialTransitionMilliseconds\s*=\s*180') {
    throw 'Inactive material must use the accepted subtle overlay and 160-220ms transition contract.'
}
if ($adapterCode -notmatch 'DesktopAcrylicController' -or $adapterCode -notmatch 'SystemBackdropConfiguration' -or $adapterCode -notmatch 'TrySetTarget' -or $adapterCode -notmatch 'IsPolicyAllowed') {
    throw 'Composition adapter must use the Windows App SDK Desktop Acrylic controller and target a desktop window.'
}
if ($adapterCode -notmatch 'Bootstrap\.TryInitialize' -or $adapterCode -notmatch 'Bootstrap\.Shutdown') {
    throw 'Composition adapter must initialize and shut down the optional Windows App SDK runtime on demand.'
}
if ($projectCode -notmatch 'WindowsAppSdkBootstrapInitialize>\s*false' -or $projectCode -notmatch 'WindowsAppSdkAutoInitialize>\s*false') {
    throw 'WPF project must not auto-initialize the optional Windows App SDK runtime at process startup.'
}
if ($adapterCode -notmatch 'DwmwaUseHostBackdropBrush' -or $adapterCode -notmatch 'CreateDispatcherQueueController' -or $adapterCode -notmatch 'DispatcherQueueApartmentType\.Sta') {
    throw 'Composition adapter must prepare the Win32 host backdrop and STA dispatcher queue.'
}
if ($adapterCode -notmatch 'RelativeSizeAdjustment' -or $adapterCode -notmatch 'target\.Root\s*=\s*compositionRoot') {
    throw 'Composition adapter must attach a full-size visual root so the desktop target is stable.'
}
if ($adapterCode -notmatch 'SystemParameters\.HighContrast' -or $adapterCode -notmatch 'EnergySaverStatus' -or $adapterCode -notmatch 'EnableTransparency') {
    throw 'Optional material policy helpers must respect high-contrast, power-saver, and system transparency policy.'
}
if ($adapterCode -notmatch 'ShutdownQueueAsync' -or $adapterCode -notmatch 'DisposeUnownedResources') {
    throw 'Composition adapter must release its optional dispatcher queue and partial resources.'
}
if ($adapterCode -match 'CODEX_NOTIFY|\bDiagnostic\b') {
    throw 'Temporary material diagnostics must not ship in the adapter.'
}
if ($materialCode -notmatch 'From\s*=\s*currentOpacity') {
    throw 'Activation transitions must start from the currently displayed opacity so rapid refocus is reversible.'
}
if ($mainCode -notmatch 'DragMove\(\)' -or $mainXaml -notmatch 'CaptionHeight="48"' -or $mainXaml -notmatch 'ResizeBorderThickness="8"') {
    throw 'Window must provide a caption drag path and a native resize border.'
}
if ($materialCode -notmatch 'DwmWindowCornerDoNotRound') {
    throw 'Material service must remove DWM rounding while maximized.'
}
if ($appXaml -notmatch '<Setter Property="FocusVisualStyle" Value="\{x:Null\}" />') {
    throw 'Toggle controls must not show the default dotted focus rectangle.'
}
if ($appCode -notmatch 'var target = toggle\.IsChecked\s*==\s*true\s*\?\s*24d\s*:\s*0d') {
    throw 'Checked switches must place the thumb on the right side.'
}
if ($appXaml -notmatch '<Color x:Key="ModalScrimColor">#(?:[0-3][0-9A-F]|40)') {
    throw 'Modal scrim is too opaque for the glass surface to remain visible.'
}
if ($promptCode -notmatch 'ModalDurationMilliseconds\s*=\s*220' -or $promptCode -match 'ElasticEase') {
    throw 'Confirmation surface animation must stay short and use a stable ease-out curve.'
}
if ($appXaml -match '--prompt-smoke') {
    throw 'Temporary prompt smoke entry point must not ship.'
}

Write-Output 'WPF glass material smoke passed; transparent neutral glass, policy fallback, translucent prompt, cached owner blur snapshot, and light modal scrim are present.'
