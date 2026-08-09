[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

function Assert-True {
    param(
        [Parameter(Mandatory)]
        [bool]$Condition,
        [Parameter(Mandatory)]
        [string]$Message
    )

    if (-not $Condition) {
        throw "ASSERT FAILED: $Message"
    }
}

$projectRoot = Split-Path -Parent $PSScriptRoot
$hookPath = Join-Path $projectRoot 'plugins\codex-sentence-feedback\scripts\sentence-feedback-hook.ps1'
$testRoot = Join-Path ([IO.Path]::GetTempPath()) "codex-sentence-feedback-test-$([guid]::NewGuid().ToString('N'))"
$previousPluginData = $env:PLUGIN_DATA

try {
    New-Item -ItemType Directory -Force -Path $testRoot | Out-Null
    $env:PLUGIN_DATA = $testRoot

    $assistantMessage = @'
第一句。
第二句，含有 [链接](https://example.com)，并包含 `内联代码`。
```powershell
Write-Host 'code'
```
最后一句。
'@

    $inputObject = [ordered]@{
        hook_event_name = 'Stop'
        turn_id = 'turn-test'
        last_assistant_message = $assistantMessage
    }

    $hookOutput = ($inputObject | ConvertTo-Json -Compress) | & pwsh -NoLogo -NoProfile -ExecutionPolicy Bypass -File $hookPath
    Assert-True ($LASTEXITCODE -eq 0) 'hook exits successfully'

    $result = ($hookOutput -join "`n") | ConvertFrom-Json
    Assert-True ($result.continue -eq $true) 'hook keeps Codex running'
    Assert-True ($result.systemMessage -match '3 句') 'systemMessage reports three sentences'

    $statePath = Join-Path $testRoot 'sentence-feedback.json'
    Assert-True (Test-Path -LiteralPath $statePath) 'hook writes sentence-feedback.json'
    $state = Get-Content -Raw -LiteralPath $statePath | ConvertFrom-Json
    Assert-True ($state.turnId -eq 'turn-test') 'turn id is preserved'
    Assert-True ($state.sentences.Count -eq 3) 'three sentences are mapped'
    Assert-True ($state.cleanedText -notmatch 'example\.com|内联代码|Write-Host') 'URLs, inline code, and fenced code are excluded'
    Assert-True ($state.sentences[1].text -match '链接') 'visible link text is retained'

    $invalidOutput = 'not-json' | & pwsh -NoLogo -NoProfile -ExecutionPolicy Bypass -File $hookPath
    Assert-True ($LASTEXITCODE -eq 0) 'invalid hook input does not fail the hook'
    $invalidResult = ($invalidOutput -join "`n") | ConvertFrom-Json
    Assert-True ($invalidResult.continue -eq $true) 'invalid hook input remains non-blocking'

    $hooksPath = Join-Path $projectRoot 'plugins\codex-sentence-feedback\hooks\hooks.json'
    $hooks = Get-Content -LiteralPath $hooksPath -Raw | ConvertFrom-Json
    $windowsCommand = [string]$hooks.hooks.Stop[0].hooks[0].commandWindows
    Assert-True ($windowsCommand -match 'GetEnvironmentVariable\(''PLUGIN_ROOT''\)') 'Windows hook resolves PLUGIN_ROOT inside PowerShell'
    Assert-True ($windowsCommand -notmatch '-File\s+"%PLUGIN_ROOT%') 'Windows hook does not pass a quoted percent variable to -File'

    $commandData = Join-Path ([IO.Path]::GetTempPath()) "codex-sentence-feedback-command-$([guid]::NewGuid().ToString('N'))"
    New-Item -ItemType Directory -Force -Path $commandData | Out-Null
    $previousPluginRoot = $env:PLUGIN_ROOT
    try {
        $env:PLUGIN_ROOT = Split-Path -Parent (Split-Path -Parent $hookPath)
        $env:PLUGIN_DATA = $commandData
        $commandPayload = ($inputObject | ConvertTo-Json -Compress)
        $psi = [System.Diagnostics.ProcessStartInfo]::new()
        $psi.FileName = 'cmd.exe'
        $psi.Arguments = '/d /c "' + $windowsCommand + '"'
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardInput = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $process = [System.Diagnostics.Process]::new()
        try {
            $process.StartInfo = $psi
            [void]$process.Start()
            $process.StandardInput.Write($commandPayload)
            $process.StandardInput.Close()
            Assert-True ($process.WaitForExit(10000)) 'Windows command hook exits within timeout'
            $commandOutput = $process.StandardOutput.ReadToEnd()
            $commandError = $process.StandardError.ReadToEnd()
            Assert-True ($process.ExitCode -eq 0) "Windows command hook exits successfully: $commandError"
            $commandResult = ($commandOutput -join "`n") | ConvertFrom-Json
            Assert-True ($commandResult.continue -eq $true) 'Windows command hook keeps Codex running'
            Assert-True (Test-Path -LiteralPath (Join-Path $commandData 'sentence-feedback.json')) 'Windows command hook writes state'
        }
        finally {
            try {
                if ($process -and -not $process.HasExited) {
                    $process.Kill($true)
                    $process.WaitForExit(3000)
                }
            }
            catch {
            }
            if ($process) {
                $process.Dispose()
            }
        }
    }
    finally {
        if ($null -eq $previousPluginRoot) {
            Remove-Item Env:PLUGIN_ROOT -ErrorAction SilentlyContinue
        }
        else {
            $env:PLUGIN_ROOT = $previousPluginRoot
        }
        Remove-Item -LiteralPath $commandData -Recurse -Force -ErrorAction SilentlyContinue
    }

    Write-Output 'PASS: Codex sentence feedback hook'
}
finally {
    if ($null -eq $previousPluginData) {
        Remove-Item Env:PLUGIN_DATA -ErrorAction SilentlyContinue
    }
    else {
        $env:PLUGIN_DATA = $previousPluginData
    }

    Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
}
