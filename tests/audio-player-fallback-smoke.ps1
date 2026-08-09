$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent $PSScriptRoot
$testRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('codex-audio-player-' + [guid]::NewGuid().ToString('N'))
$python = (Get-Command python.exe -ErrorAction Stop).Source
$pwsh = Join-Path $PSHOME 'pwsh.exe'
$fixture = Join-Path $PSScriptRoot 'fixtures\fake-codex-edge-tts.py'
$player = Join-Path $projectRoot 'runtime\codex-audio-player.ps1'

try {
    New-Item -ItemType Directory -Force -Path $testRoot | Out-Null
    $audioPath = Join-Path $testRoot 'test.mp3'
    & $python $fixture --output $audioPath
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $audioPath -PathType Leaf)) {
        throw 'The audio fixture did not produce a playable file.'
    }

    & $pwsh -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $player -AudioPath $audioPath
    if ($LASTEXITCODE -ne 0) {
        throw "The built-in Windows audio player exited with code $LASTEXITCODE."
    }
} finally {
    Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
}

if (Test-Path -LiteralPath $testRoot) {
    throw "The audio-player test directory was not cleaned: $testRoot"
}

Write-Output 'Audio player fallback smoke passed; temporary audio was played and cleaned.'
