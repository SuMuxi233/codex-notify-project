#Requires -Version 7.0
[CmdletBinding()]
param(
    [ValidateSet('Debug', 'Release')]
    [string]$Configuration = 'Release'
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$projectPath = Join-Path $projectRoot 'ui-wpf\CodexNotify.Settings.csproj'
$publishRoot = Join-Path $projectRoot 'runtime\ui'
$localDotnet = Join-Path $projectRoot '.dotnet\dotnet.exe'

if (Test-Path -LiteralPath $localDotnet -PathType Leaf) {
    $dotnet = $localDotnet
} else {
    $dotnetCommand = Get-Command dotnet.exe -ErrorAction SilentlyContinue
    if ($null -eq $dotnetCommand) {
        throw '找不到 .NET SDK。请先安装 .NET 10 SDK，或把 dotnet.exe 放入 PATH。'
    }
    $dotnet = $dotnetCommand.Source
}

if (-not (Test-Path -LiteralPath $projectPath -PathType Leaf)) {
    throw "找不到 WPF 项目：$projectPath"
}

New-Item -ItemType Directory -Force -Path $publishRoot | Out-Null
& $dotnet publish $projectPath -c $Configuration -r win-x64 --self-contained false -o $publishRoot
if ($LASTEXITCODE -ne 0) {
    throw "WPF 发布失败，退出码：$LASTEXITCODE"
}

$executable = Join-Path $publishRoot 'CodexNotify.Settings.exe'
if (-not (Test-Path -LiteralPath $executable -PathType Leaf)) {
    throw "发布完成但缺少 WPF 启动文件：$executable"
}

Write-Host "WPF 配置界面已发布：$publishRoot" -ForegroundColor Green
