$ErrorActionPreference = 'Stop'

$notifyRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$pathHelper = Join-Path $notifyRoot 'notify-paths.ps1'
if (Test-Path -LiteralPath $pathHelper) {
    . $pathHelper
}
$settingsPath = Join-Path $notifyRoot 'settings.json'
$brokerPath = Join-Path $notifyRoot 'configure-notifications-settings-broker.ps1'
$hotkeyHelper = Join-Path $notifyRoot 'codex-speech-hotkey-settings.ps1'
$categories = @('needs-input', 'failed', 'cancelled', 'partial', 'completed')
if (-not (Test-Path -LiteralPath $hotkeyHelper -PathType Leaf)) {
    throw "找不到快捷键设置模块：$hotkeyHelper"
}
. $hotkeyHelper

function Load-Settings {
    if (-not (Test-Path -LiteralPath $settingsPath)) {
        throw "找不到设置文件：$settingsPath"
    }
    return Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json
}

function Ensure-Default {
    param(
        [string]$Name,
        [object]$Value
    )

    if (-not $settings.PSObject.Properties[$Name]) {
        $settings | Add-Member -MemberType NoteProperty -Name $Name -Value $Value
    }
}

function Ensure-Settings {
    Ensure-Default -Name 'settingsSchemaVersion' -Value 2
    $settings.settingsSchemaVersion = 2
    Ensure-Default -Name 'uiLanguage' -Value 'auto'
    Ensure-Default -Name 'speechChunkCharacters' -Value 600
    Ensure-Default -Name 'speechInterruptHotkey' -Value $script:CodexSpeechInterruptHotkeyDefault
    Ensure-Default -Name 'speechTtsTimeoutSeconds' -Value 30
    Ensure-Default -Name 'speechTtsRetryCount' -Value 1
    Ensure-Default -Name 'speechTtsRetryDelayMilliseconds' -Value 1000
    Ensure-Default -Name 'speechWorkerIdleSeconds' -Value 2
    Ensure-Default -Name 'soundEvents' -Value @($categories)
    Ensure-Default -Name 'speechEvents' -Value @($categories)
    Ensure-Default -Name 'speechResponseEvents' -Value @($categories)
    if (-not $settings.PSObject.Properties['subagentChannels'] -or $null -eq $settings.subagentChannels) {
        $settings | Add-Member -MemberType NoteProperty -Name 'subagentChannels' -Value ([pscustomobject]@{
            sound = $false
            statusSpeech = $false
            responseSpeech = $false
        })
    }
    foreach ($channelName in @('sound', 'statusSpeech', 'responseSpeech')) {
        if (-not $settings.subagentChannels.PSObject.Properties[$channelName]) {
            $settings.subagentChannels | Add-Member -MemberType NoteProperty -Name $channelName -Value $false
        }
    }
}

function Save-Settings {
    if (-not (Test-Path -LiteralPath $brokerPath -PathType Leaf)) {
        throw "找不到设置 broker：$brokerPath"
    }
    $stamp = if (Test-Path -LiteralPath $settingsPath -PathType Leaf) { (Get-FileHash -LiteralPath $settingsPath -Algorithm SHA256).Hash } else { 'missing' }
    $request = @{ draft = $settings; expectedStamp = $stamp; force = $false } | ConvertTo-Json -Depth 30 -Compress
    $raw = & (Join-Path $PSHOME 'pwsh.exe') -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $brokerPath -Operation Save -InputJson $request
    $result = $raw -join [Environment]::NewLine | ConvertFrom-Json
    if (-not $result.ok) { throw $result.message }
    Write-Host "已保存设置。备份：$($result.data.BackupPath)" -ForegroundColor Green
}

function Set-SpeechInterruptHotkey {
    Write-Host ''
    Write-Host '输入组合键，例如 Ctrl+Alt+S。直接按 Enter 表示禁用。'
    Write-Host '支持 A-Z、0-9、F1-F24、方向键、Home、End、PageUp、PageDown、Insert、Delete、Space 和 Tab。'
    $value = Read-Host '朗读打断快捷键'
    $definition = Resolve-CodexSpeechHotkey -Hotkey $value -AllowDisabled
    if (-not $definition.IsValid) {
        Write-Host "快捷键无效：$($definition.Message)" -ForegroundColor Yellow
        Start-Sleep -Milliseconds 1200
        return
    }
    $settings.speechInterruptHotkey = [string]$definition.Canonical
}

function Get-ModeLabel {
    param([string]$Mode)
    switch ($Mode) {
        'always' { return '始终播放音频' }
        'foreground-only' { return 'Codex 在前台时播放音频' }
        default { return 'Codex 在后台时播放音频' }
    }
}

function Get-LengthLabel {
    param([int]$Length)
    if ($Length -eq 0) { return '完整回复' }
    return "$Length 个字符"
}

function Get-EventEnabled {
    param(
        [string]$PropertyName,
        [string]$Category
    )
    return @($settings.$PropertyName | ForEach-Object { [string]$_ }) -contains $Category
}

function Set-EventEnabled {
    param(
        [string]$PropertyName,
        [string]$Category,
        [bool]$Enabled
    )

    $values = @($settings.$PropertyName | ForEach-Object { [string]$_ } | Where-Object { $_ -ne $Category })
    if ($Enabled) {
        $values += $Category
    }
    $settings.$PropertyName = @($values)
}

function Get-SubagentChannelEnabled {
    param([string]$ChannelName)

    $property = $settings.subagentChannels.PSObject.Properties[$ChannelName]
    return $null -ne $property -and [bool]$property.Value
}

function Set-SubagentChannelEnabled {
    param(
        [string]$ChannelName,
        [bool]$Enabled
    )

    if ($settings.subagentChannels.PSObject.Properties[$ChannelName]) {
        $settings.subagentChannels.$ChannelName = $Enabled
    } else {
        $settings.subagentChannels | Add-Member -MemberType NoteProperty -Name $ChannelName -Value $Enabled
    }
}

function Show-SubagentChannels {
    while ($true) {
        try { Clear-Host } catch { }
        Write-Host '子 agent 通道（仅确认来源为子 agent 时生效）' -ForegroundColor Cyan
        Write-Host '无法确认来源时，声音、状态播报和回复朗读都会静默。'
        Write-Host ''
        $sound = if (Get-SubagentChannelEnabled -ChannelName 'sound') { '开' } else { '关' }
        $status = if (Get-SubagentChannelEnabled -ChannelName 'statusSpeech') { '开' } else { '关' }
        $response = if (Get-SubagentChannelEnabled -ChannelName 'responseSpeech') { '开' } else { '关' }
        Write-Host "1. 声音：$sound"
        Write-Host "2. 状态播报：$status"
        Write-Host "3. 回复朗读：$response"
        Write-Host '0. 返回'
        $choice = Read-Host '请选择'
        if ($choice -eq '0') { return }
        $channelName = switch ($choice) {
            '1' { 'sound' }
            '2' { 'statusSpeech' }
            '3' { 'responseSpeech' }
            default { '' }
        }
        if ([string]::IsNullOrWhiteSpace($channelName)) { continue }
        Set-SubagentChannelEnabled -ChannelName $channelName -Enabled (-not (Get-SubagentChannelEnabled -ChannelName $channelName))
    }
}

function Show-EventSwitches {
    while ($true) {
        try { Clear-Host } catch { }
        Write-Host '事件开关' -ForegroundColor Cyan
        Write-Host 'S=声音，T=状态播报，R=回复朗读'
        Write-Host ''
        for ($i = 0; $i -lt $categories.Count; $i++) {
            $category = $categories[$i]
            $sound = if (Get-EventEnabled -PropertyName 'soundEvents' -Category $category) { '开' } else { '关' }
            $status = if (Get-EventEnabled -PropertyName 'speechEvents' -Category $category) { '开' } else { '关' }
            $response = if (Get-EventEnabled -PropertyName 'speechResponseEvents' -Category $category) { '开' } else { '关' }
            Write-Host ("{0}. {1,-12} S:{2} T:{3} R:{4}" -f ($i + 1), $category, $sound, $status, $response)
        }
        $subagentSound = if (Get-SubagentChannelEnabled -ChannelName 'sound') { '开' } else { '关' }
        $subagentStatus = if (Get-SubagentChannelEnabled -ChannelName 'statusSpeech') { '开' } else { '关' }
        $subagentResponse = if (Get-SubagentChannelEnabled -ChannelName 'responseSpeech') { '开' } else { '关' }
        Write-Host ("6. 子 agent      S:{0} T:{1} R:{2}" -f $subagentSound, $subagentStatus, $subagentResponse)
        Write-Host '0. 返回'
        $eventChoice = Read-Host '请选择事件'
        if ($eventChoice -eq '0') {
            return
        }
        if ($eventChoice -eq '6') {
            Show-SubagentChannels
            continue
        }
        $eventNumber = 0
        if (-not [int]::TryParse($eventChoice, [ref]$eventNumber) -or $eventNumber -lt 1 -or $eventNumber -gt $categories.Count) {
            continue
        }
        $category = $categories[$eventNumber - 1]
        Write-Host '1. 声音'
        Write-Host '2. 状态播报'
        Write-Host '3. 回复朗读'
        $channelChoice = Read-Host '请选择开关'
        $propertyName = switch ($channelChoice) {
            '1' { 'soundEvents' }
            '2' { 'speechEvents' }
            '3' { 'speechResponseEvents' }
            default { '' }
        }
        if ([string]::IsNullOrWhiteSpace($propertyName)) {
            continue
        }
        Set-EventEnabled -PropertyName $propertyName -Category $category -Enabled (-not (Get-EventEnabled -PropertyName $propertyName -Category $category))
    }
}

function Select-Voice {
    $python = Resolve-NotifyPath -ConfiguredPath ([string]$settings.edgeTtsPython) -Kind 'edgeTtsPython'
    $voices = @()
    if (Test-Path -LiteralPath $python) {
        $voices = @(& $python -m edge_tts --list-voices 2>$null |
            Where-Object { $_ -match '^\s*zh-(CN|HK|TW)-' } |
            ForEach-Object { ($_ -split '\s+')[0] } |
            Sort-Object -Unique)
    }
    if ($voices.Count -eq 0) {
        $voices = @(
            'zh-CN-XiaoxiaoNeural',
            'zh-CN-XiaoyiNeural',
            'zh-CN-YunjianNeural',
            'zh-CN-YunxiNeural',
            'zh-CN-YunxiaNeural',
            'zh-CN-YunyangNeural',
            'zh-HK-HiuGaaiNeural',
            'zh-TW-HsiaoChenNeural'
        )
    }

    Write-Host ''
    Write-Host 'Edge Neural 在线语音：'
    for ($i = 0; $i -lt $voices.Count; $i++) {
        Write-Host ("  {0}. {1}" -f ($i + 1), $voices[$i])
    }

    $choice = Read-Host '请选择编号'
    $number = 0
    if ([int]::TryParse($choice, [ref]$number) -and $number -ge 1 -and $number -le $voices.Count) {
        $settings.speechEngine = 'edge'
        $settings.edgeTtsVoice = $voices[$number - 1]
    } else {
        Write-Host '编号无效，保持原设置。' -ForegroundColor Yellow
        Start-Sleep -Milliseconds 800
    }
}

function Test-Speech {
    $tempAudio = Join-Path ([System.IO.Path]::GetTempPath()) ("codex-tts-test-{0}.mp3" -f ([guid]::NewGuid().ToString('N')))
    try {
        $python = Resolve-NotifyPath -ConfiguredPath ([string]$settings.edgeTtsPython) -Kind 'edgeTtsPython'
        $player = Resolve-NotifyPath -ConfiguredPath ([string]$settings.edgeTtsPlayer) -Kind 'edgeTtsPlayer'
        if ([string]::IsNullOrWhiteSpace($python) -or [string]::IsNullOrWhiteSpace($player)) {
            throw '找不到 Python 或 ffplay。请先安装依赖，或在图形设置窗口中选择路径。'
        }
        $ttsScript = Join-Path $notifyRoot 'codex-edge-tts.py'
        'Codex 在线神经语音测试。朗读回复功能已经准备就绪。' |
            & $python $ttsScript --voice ([string]$settings.edgeTtsVoice) --output $tempAudio --rate ([string]$settings.edgeTtsRate) --volume ([string]$settings.edgeTtsVolume) --pitch ([string]$settings.edgeTtsPitch) 1>$null 2>$null
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $tempAudio)) {
            throw 'Edge Neural TTS 生成音频失败'
        }
        Start-Process -FilePath $player -ArgumentList @('-nodisp', '-autoexit', '-loglevel', 'quiet', $tempAudio) -WindowStyle Hidden -Wait | Out-Null
        Write-Host '语音测试完成。' -ForegroundColor Green
    } catch {
        Write-Host "语音测试失败：$($_.Exception.Message)" -ForegroundColor Red
    } finally {
        Remove-Item -LiteralPath $tempAudio -Force -ErrorAction SilentlyContinue
    }
    Read-Host '按 Enter 返回'
}

$settings = Load-Settings
Ensure-Settings

while ($true) {
    try { Clear-Host } catch { }
    Write-Host 'Codex 通知与语音设置' -ForegroundColor Cyan
    Write-Host '===================='
    Write-Host ("1. 语音：{0}" -f ($(if ([bool]$settings.speech) { '开启' } else { '关闭' })))
    Write-Host ("2. 朗读回复：{0}" -f ($(if ([bool]$settings.speechReadResponse) { '开启' } else { '关闭' })))
    Write-Host ("3. 朗读长度：{0}" -f (Get-LengthLabel ([int]$settings.speechMaxCharacters)))
    Write-Host ("4. 音频触发时机：{0}" -f (Get-ModeLabel ([string]$settings.soundMode)))
    Write-Host "5. 在线神经语音：$([string]$settings.edgeTtsVoice)"
    Write-Host '6. 事件开关'
    Write-Host ("7. 语音片段长度：{0} 个字符" -f ([int]$settings.speechChunkCharacters))
    $hotkeyLabel = if ([string]::IsNullOrWhiteSpace([string]$settings.speechInterruptHotkey)) { '未设置（已禁用）' } else { [string]$settings.speechInterruptHotkey }
    Write-Host "8. 朗读打断快捷键：$hotkeyLabel"
    Write-Host '9. 测试在线语音'
    Write-Host '10. 保存并退出'
    Write-Host '0. 不保存退出'
    Write-Host ''

    $choice = Read-Host '请选择'
    switch ($choice) {
        '1' {
            $settings.speech = -not [bool]$settings.speech
        }
        '2' {
            $settings.speechReadResponse = -not [bool]$settings.speechReadResponse
        }
        '3' {
            $value = Read-Host '输入最大字符数；输入 0 表示完整回复'
            $number = 0
            if ([int]::TryParse($value, [ref]$number) -and $number -ge 0) {
                $settings.speechMaxCharacters = $number
            } else {
                Write-Host '请输入不小于 0 的整数。' -ForegroundColor Yellow
                Start-Sleep -Milliseconds 900
            }
        }
        '4' {
            Write-Host '1. 始终朗读'
            Write-Host '2. Codex 在后台时朗读'
            Write-Host '3. Codex 在前台时朗读'
            $mode = Read-Host '请选择'
            switch ($mode) {
                '1' { $settings.soundMode = 'always' }
                '2' { $settings.soundMode = 'background-only' }
                '3' { $settings.soundMode = 'foreground-only' }
            }
        }
        '5' {
            Select-Voice
        }
        '6' {
            Show-EventSwitches
        }
        '7' {
            $value = Read-Host '输入每个语音片段的最大字符数'
            $number = 0
            if ([int]::TryParse($value, [ref]$number) -and $number -gt 0) {
                $settings.speechChunkCharacters = $number
            } else {
                Write-Host '请输入大于 0 的整数。' -ForegroundColor Yellow
                Start-Sleep -Milliseconds 900
            }
        }
        '8' {
            Set-SpeechInterruptHotkey
        }
        '9' {
            Test-Speech
        }
        '10' {
            try {
                Save-Settings
                Read-Host '按 Enter 退出'
                exit 0
            } catch {
                Write-Host "保存失败：$($_.Exception.Message)" -ForegroundColor Red
                Read-Host '按 Enter 返回；当前草稿仍保留'
            }
        }
        '0' {
            exit 0
        }
    }
}
