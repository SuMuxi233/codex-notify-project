$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$readyPath = Join-Path $root 'occupier-ready'
$deadline = [DateTime]::UtcNow.AddSeconds(5)
while (-not (Test-Path -LiteralPath $readyPath -PathType Leaf) -and [DateTime]::UtcNow -lt $deadline) {
    Start-Sleep -Milliseconds 5
}
if (-not (Test-Path -LiteralPath $readyPath -PathType Leaf)) {
    throw 'Timed out waiting for the post-write hotkey occupier.'
}

& (Join-Path $root 'stop-codex-speech-hotkey-original.ps1')
