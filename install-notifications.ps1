#Requires -Version 7.0
[CmdletBinding()]
param(
    [switch]$CreateStartMenu,
    [switch]$SkipStartMenuPrompt,
    [switch]$SkipDotNetDesktopRuntimeCheck
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$runtimeRoot = Join-Path ([Environment]::GetFolderPath('UserProfile')) '.codex\notify'
$deployScript = Join-Path $projectRoot 'deploy-notify.ps1'
$templatePath = Join-Path $projectRoot 'runtime\settings.template.json'
$settingsPath = Join-Path $runtimeRoot 'settings.json'
$guiExe = Join-Path $runtimeRoot 'ui\CodexNotify.Settings.exe'

if ($PSVersionTable.PSVersion.Major -lt 7) {
    throw 'PowerShell 7 is required. Install it from https://learn.microsoft.com/powershell/scripting/install/installing-powershell-on-windows'
}
if (-not (Test-Path -LiteralPath $deployScript -PathType Leaf)) {
    throw "Missing deploy script: $deployScript"
}
if (-not (Test-Path -LiteralPath (Join-Path $projectRoot 'runtime\ui\CodexNotify.Settings.exe') -PathType Leaf)) {
    throw '缺少 WPF 发布产物。请先运行：pwsh -File .\build-notify-ui.ps1'
}
foreach ($dynamicName in @('speech-job.json', 'speech.pid', 'speech-worker.pid')) {
    if (Test-Path -LiteralPath (Join-Path $runtimeRoot $dynamicName) -PathType Leaf) {
        throw "A speech task is active or unfinished. Stop the speech task before installing or upgrading: $dynamicName"
    }
}

function Test-DotNetDesktopRuntime10 {
    $dotnetCommand = Get-Command dotnet.exe -ErrorAction SilentlyContinue
    if ($null -ne $dotnetCommand) {
        $runtimes = & $dotnetCommand.Source --list-runtimes 2>$null
        if ($runtimes -match 'Microsoft\.WindowsDesktop\.App\s+10\.') {
            return $true
        }
    }
    $runtimeRoots = @(
        (Join-Path ${env:ProgramFiles} 'dotnet\shared\Microsoft.WindowsDesktop.App'),
        (Join-Path ${env:LOCALAPPDATA} 'Microsoft\dotnet\shared\Microsoft.WindowsDesktop.App'),
        (Join-Path ${env:LOCALAPPDATA} 'Programs\dotnet\shared\Microsoft.WindowsDesktop.App')
    )
    foreach ($runtimeRootCandidate in $runtimeRoots) {
        if ((Test-Path -LiteralPath $runtimeRootCandidate -PathType Container) -and (Get-ChildItem -LiteralPath $runtimeRootCandidate -Directory -Filter '10.*' -ErrorAction SilentlyContinue)) {
            return $true
        }
    }
    return $false
}

if (-not $SkipDotNetDesktopRuntimeCheck -and -not (Test-DotNetDesktopRuntime10)) {
    throw '缺少 .NET 10 Desktop Runtime。请先安装 https://dotnet.microsoft.com/download/dotnet/10.0 后再运行安装。'
}

function Test-WindowsAppRuntime18 {
    try {
        return $null -ne (Get-AppxPackage -Name 'Microsoft.WindowsAppRuntime.1.8' -ErrorAction SilentlyContinue | Select-Object -First 1)
    } catch {
        return $false
    }
}

if (Test-WindowsAppRuntime18) {
    Write-Host 'Optional Windows App SDK 1.8 runtime = available; activation-aware Acrylic can be enabled.' -ForegroundColor Green
} else {
    Write-Warning 'Optional Windows App SDK 1.8 runtime was not found. The WPF settings window will use its readable DWM/static material fallback; installation will continue.'
}

& $deployScript

New-Item -ItemType Directory -Path $runtimeRoot -Force | Out-Null
if (-not (Test-Path -LiteralPath $settingsPath -PathType Leaf)) {
    Copy-Item -LiteralPath $templatePath -Destination $settingsPath -Force
    Write-Host "Created user settings: $settingsPath" -ForegroundColor Green
}

$wsh = New-Object -ComObject WScript.Shell

function New-SettingsShortcut {
    param([string]$ShortcutPath)

    $shortcut = $wsh.CreateShortcut($ShortcutPath)
    $shortcut.TargetPath = $guiExe
    $shortcut.Arguments = ''
    $shortcut.WorkingDirectory = $runtimeRoot
    $shortcut.Description = 'Configure Codex notifications and speech'
    $shortcut.IconLocation = "$guiExe,0"
    $shortcut.Save()
}

$desktop = [Environment]::GetFolderPath('Desktop')
if (-not [string]::IsNullOrWhiteSpace($desktop)) {
    New-SettingsShortcut -ShortcutPath (Join-Path $desktop 'Codex Notify Settings.lnk')
}

$createStartMenu = [bool]$CreateStartMenu
if (-not $SkipStartMenuPrompt -and -not $CreateStartMenu) {
    try {
        Add-Type -AssemblyName System.Windows.Forms
        $createStartMenu = [System.Windows.Forms.MessageBox]::Show(
            'Create a Start Menu shortcut for Codex Notify Settings?',
            'Codex Notify installation',
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Question
        ) -eq [System.Windows.Forms.DialogResult]::Yes
    } catch {
        $createStartMenu = $false
    }
}
if ($createStartMenu) {
    $startMenu = Join-Path ([Environment]::GetFolderPath('StartMenu')) 'Programs\Codex Notify Settings.lnk'
    New-SettingsShortcut -ShortcutPath $startMenu
}

. (Join-Path $runtimeRoot 'notify-paths.ps1')
$paths = Get-NotifyPathDefaults
Write-Host ''
Write-Host 'Dependency health:' -ForegroundColor Cyan
foreach ($kind in @('edgeTtsPython', 'edgeTtsPlayer', 'nativeHelper')) {
    $value = [string]$paths[$kind]
    if ([string]::IsNullOrWhiteSpace($value)) {
        Write-Warning "$kind was not found. Use the GUI Browse button or follow the README install instructions."
    } else {
        Write-Host "$kind = $value" -ForegroundColor Green
    }
}
$pythonPath = [string]$paths.edgeTtsPython
if (-not [string]::IsNullOrWhiteSpace($pythonPath) -and (Test-Path -LiteralPath $pythonPath -PathType Leaf)) {
    & $pythonPath -c 'import edge_tts' 1>$null 2>$null
    if ($LASTEXITCODE -ne 0) {
        Write-Warning 'The edge-tts Python package was not found. Install it before enabling Edge online speech.'
    } else {
        Write-Host 'edge-tts Python package = available' -ForegroundColor Green
    }
}
Write-Host ''
Write-Host 'Installation completed. The desktop shortcut opens the settings window.' -ForegroundColor Green
Write-Host 'The installer did not modify config.toml.' -ForegroundColor Yellow
