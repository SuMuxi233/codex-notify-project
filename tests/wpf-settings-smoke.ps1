[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$executable = Join-Path $projectRoot 'runtime\ui\CodexNotify.Settings.exe'
$testRoot = Join-Path ([IO.Path]::GetTempPath()) ('codex-wpf-smoke-' + [guid]::NewGuid().ToString('N'))

try {
    if (-not (Test-Path -LiteralPath $executable -PathType Leaf)) {
        throw 'WPF publish output is missing. Run build-notify-ui.ps1 first.'
    }
    $localDotnet = Join-Path $projectRoot '.dotnet'
    if (Test-Path -LiteralPath (Join-Path $localDotnet 'dotnet.exe') -PathType Leaf) {
        $env:DOTNET_ROOT = $localDotnet
    }
    New-Item -ItemType Directory -Force -Path $testRoot | Out-Null
    $basicImage = Join-Path $testRoot 'basic.png'
    $advancedImage = Join-Path $testRoot 'advanced.png'
    foreach ($arguments in @(
        @('--render', $basicImage),
        @('--render', $advancedImage, '--advanced')
    )) {
        $process = Start-Process -FilePath $executable -ArgumentList $arguments -WorkingDirectory (Split-Path $executable) -PassThru -Wait
        if ($process.ExitCode -ne 0) {
            throw "WPF smoke process failed with exit code $($process.ExitCode)."
        }
    }
    foreach ($image in @($basicImage, $advancedImage)) {
        if (-not (Test-Path -LiteralPath $image -PathType Leaf) -or (Get-Item -LiteralPath $image).Length -lt 10000) {
            throw "WPF smoke render is missing or too small: $image"
        }
    }
    Write-Output 'WPF settings smoke passed; basic and advanced renders completed.'
} finally {
    if (Test-Path -LiteralPath $testRoot) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
