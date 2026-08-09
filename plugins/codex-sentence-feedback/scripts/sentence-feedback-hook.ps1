[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

function Read-HookEvent {
    $raw = [Console]::In.ReadToEnd()
    if ([string]::IsNullOrWhiteSpace($raw)) {
        return [pscustomobject]@{}
    }

    try {
        return $raw | ConvertFrom-Json
    }
    catch {
        return [pscustomobject]@{}
    }
}

function Remove-NonSpokenMarkdown {
    param(
        [AllowNull()]
        [string]$Text
    )

    if ([string]::IsNullOrWhiteSpace($Text)) {
        return ''
    }

    $cleaned = $Text
    $cleaned = [regex]::Replace($cleaned, '(?s)```.*?```', ' ')
    $cleaned = [regex]::Replace($cleaned, '`[^`]*`', ' ')
    $cleaned = [regex]::Replace($cleaned, '\[([^\]]+)\]\([^)]+\)', '$1')
    $cleaned = [regex]::Replace($cleaned, '<https?://[^>]+>', ' ')
    $cleaned = [regex]::Replace($cleaned, 'https?://\S+', ' ')
    $cleaned = [regex]::Replace($cleaned, '(?m)^\s{0,3}(?:#{1,6}\s*|[-*+]\s+|\d+[.)]\s+|>\s*)', '')
    $cleaned = $cleaned -replace '\*\*|__', ''
    $cleaned = $cleaned -replace '[*_~]', ''
    $cleaned = [regex]::Replace($cleaned, '\s+', ' ')
    return $cleaned.Trim()
}

function Split-SpeechSentences {
    param(
        [AllowNull()]
        [string]$Text
    )

    if ([string]::IsNullOrWhiteSpace($Text)) {
        return @()
    }

    $sentences = [System.Collections.Generic.List[string]]::new()
    foreach ($match in [regex]::Matches($Text, '.+?(?:[。！？!?；;.]|$)')) {
        $value = $match.Value.Trim()
        if ($value) {
            [void]$sentences.Add($value)
        }
    }

    if ($sentences.Count -eq 0) {
        [void]$sentences.Add($Text.Trim())
    }

    return @($sentences)
}

function Write-FeedbackState {
    param(
        [Parameter(Mandatory)]
        [object]$Payload
    )

    $pluginData = $env:PLUGIN_DATA
    if ([string]::IsNullOrWhiteSpace($pluginData)) {
        return $false
    }

    $statePath = Join-Path $pluginData 'sentence-feedback.json'
    $temporaryPath = "$statePath.$PID.tmp"

    try {
        New-Item -ItemType Directory -Force -Path $pluginData | Out-Null
        $json = $Payload | ConvertTo-Json -Depth 8
        Set-Content -LiteralPath $temporaryPath -Value $json -Encoding utf8NoBOM
        Move-Item -LiteralPath $temporaryPath -Destination $statePath -Force
        return $true
    }
    catch {
        Remove-Item -LiteralPath $temporaryPath -Force -ErrorAction SilentlyContinue
        return $false
    }
}

$event = Read-HookEvent
$assistantMessage = [string]$event.last_assistant_message
$cleanedText = Remove-NonSpokenMarkdown -Text $assistantMessage
$sentences = @(Split-SpeechSentences -Text $cleanedText)
$records = @(
    for ($index = 0; $index -lt $sentences.Count; $index++) {
        [ordered]@{
            index = $index
            text = $sentences[$index]
        }
    }
)

$payload = [ordered]@{
    schemaVersion = 1
    kind = 'codex-sentence-feedback-probe'
    source = 'plugin-stop-hook'
    updatedAt = [DateTime]::UtcNow.ToString('o')
    turnId = [string]$event.turn_id
    event = [string]$event.hook_event_name
    cleanedText = $cleanedText
    sentences = $records
    hostCapabilities = [ordered]@{
        lastAssistantMessage = 'available-to-hook'
        systemMessage = 'available'
        originalResponseDom = 'not-exposed-by-hook'
    }
}

$persisted = Write-FeedbackState -Payload $payload
if ($sentences.Count -gt 0) {
    $message = "朗读反馈探针已接收回合文本，共 $($sentences.Count) 句。已生成本地句子映射；hook 不能直接修改 Codex 原回复 DOM。"
}
else {
    $message = '朗读反馈探针已运行，但当前回合没有可朗读的 assistant 文本。'
}

if (-not $persisted) {
    $message += ' 本地状态文件未写入。'
}

$output = [ordered]@{}
$output['continue'] = $true
$output['systemMessage'] = $message
$output | ConvertTo-Json -Compress
