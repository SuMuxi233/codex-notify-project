[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$testRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('codex-gui-migration-' + [guid]::NewGuid().ToString('N'))
$failure = $null
try {
    New-Item -ItemType Directory -Path $testRoot -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $projectRoot 'runtime\configure-notifications-gui.ps1') -Destination (Join-Path $testRoot 'configure-notifications-gui.ps1')
    Copy-Item -LiteralPath (Join-Path $projectRoot 'runtime\notify-paths.ps1') -Destination (Join-Path $testRoot 'notify-paths.ps1')
    Copy-Item -LiteralPath (Join-Path $projectRoot 'runtime\settings.template.json') -Destination (Join-Path $testRoot 'settings.template.json')
    $oldSettings = [ordered]@{
        speech = $false
        guiMigrationTestValue = 'keep-me'
        speechChunkCharacters = 900
    }
    $oldSettings | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $testRoot 'settings.json') -Encoding utf8
    $output = & (Join-Path $PSHOME 'pwsh.exe') -NoLogo -NoProfile -ExecutionPolicy Bypass -File (Join-Path $testRoot 'configure-notifications-gui.ps1') -SelfTest -NotifyRootOverride $testRoot
    if ($LASTEXITCODE -ne 0 -or ($output -notmatch 'unknownPreserved=True')) {
        throw "Unexpected GUI self-test output: $($output -join ' ')"
    }
    Write-Output ($output -join ' ')
} catch {
    $failure = $_.Exception.Message
} finally {
    if (Test-Path -LiteralPath $testRoot) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
if ($failure) {
    Write-Error $failure
    exit 1
}
exit 0
