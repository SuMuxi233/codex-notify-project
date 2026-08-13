#Requires -Version 7.0
[CmdletBinding()]
param(
    [switch]$ValidateOnly,
    [switch]$SmokeTest,
    [switch]$SelfTest,
    [string]$NotifyRootOverride = '',
    [string]$RenderPath = ''
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$pathHelper = Join-Path $scriptRoot 'notify-paths.ps1'
if (-not (Test-Path -LiteralPath $pathHelper)) {
    throw "Missing path helper: $pathHelper"
}
. $pathHelper

$activeNotifyRoot = Get-NotifyRoot
$notifyRoot = if (-not [string]::IsNullOrWhiteSpace($NotifyRootOverride)) {
    $NotifyRootOverride
} elseif (Test-Path -LiteralPath $activeNotifyRoot -PathType Container) {
    $activeNotifyRoot
} else {
    throw "The installed runtime was not found at $activeNotifyRoot. Run install-notifications.ps1 first."
}
$settingsPath = Join-Path $notifyRoot 'settings.json'
$templatePath = Join-Path $scriptRoot 'settings.template.json'
$ttsScript = Join-Path $notifyRoot 'codex-edge-tts.py'

$script:events = @('needs-input', 'failed', 'cancelled', 'partial', 'completed')
$script:needsInputKinds = @('question', 'approval', 'permissions', 'login', 'captcha')
$script:guiDirty = $false
$script:handlersReady = $false
$script:loadedStamp = $null
$script:guiDraft = $null
$script:currentLanguage = 'zh'
$script:activePage = 'basic'
$script:localizedControls = [System.Collections.Generic.List[object]]::new()
$script:eventLabelControls = @{}
$script:eventControls = @{}
$script:kindControls = @{}
$script:pathControls = @{}
$script:discoveredPaths = $null

$script:colors = @{
    Background = [System.Drawing.Color]::FromArgb(245, 247, 251)
    Sidebar = [System.Drawing.Color]::FromArgb(235, 237, 242)
    Surface = [System.Drawing.Color]::FromArgb(255, 255, 255)
    SurfaceRaised = [System.Drawing.Color]::FromArgb(242, 244, 248)
    SurfaceSelected = [System.Drawing.Color]::FromArgb(232, 236, 244)
    Text = [System.Drawing.Color]::FromArgb(29, 29, 31)
    Muted = [System.Drawing.Color]::FromArgb(110, 110, 115)
    Accent = [System.Drawing.Color]::FromArgb(0, 122, 255)
    AccentDark = [System.Drawing.Color]::FromArgb(0, 95, 190)
    Success = [System.Drawing.Color]::FromArgb(52, 199, 89)
    Warning = [System.Drawing.Color]::FromArgb(255, 159, 10)
    Error = [System.Drawing.Color]::FromArgb(255, 59, 48)
    Border = [System.Drawing.Color]::FromArgb(225, 227, 232)
}

$script:texts = @{
    zh = @{
        WindowTitle = 'Codex 通知设置'
        HeaderTitle = 'Codex Notify'
        HeaderSubtitle = '通知、朗读与打断'
        BasicTab = '基础'
        AdvancedTab = '高级'
        CoreSettings = '朗读行为'
        CoreSettingsSummary = '控制提示音、在线语音和回复朗读。'
        Language = '中文 / English'
        LanguageAuto = '自动跟随系统'
        LanguageChinese = '中文'
        LanguageEnglish = 'English'
        Speech = '语音'
        SpeechToggle = '启用朗读'
        SpeechHelp = '关闭后，不创建朗读任务。'
        Response = '朗读回复'
        ResponseToggle = '朗读回复'
        ResponseHelp = '朗读清理后的 assistant 回复。'
        SpeechDetails = '朗读详细设置'
        SpeechDetailsHelp = '回复朗读和音频触发时机。'
        Enabled = '已开启'
        Disabled = '已关闭'
        AudioTiming = '音频触发时机'
        AudioAlways = '始终播放音频'
        AudioBackground = 'Codex 在后台时播放音频'
        AudioForeground = 'Codex 在前台时播放音频'
        Voice = '在线神经语音'
        VoiceHelp = '使用 Microsoft Edge 在线语音服务。'
        MaxCharacters = '完整回复'
        MaxCharactersHelp = '0 表示完整回复。'
        ChunkSize = '片段长度'
        ChunkSection = '朗读片段'
        ChunkSizeHelp = '较大值减少片段数量；预取会减少片段之间的等待。'
        Custom = '自定义'
        Characters = '字符'
        EventMatrix = '通知事件'
        EventMatrixSummary = '独立控制声音、状态播报与回复朗读。'
        EventMatrixHelp = '每个事件的声音、状态播报和回复朗读相互独立。'
        Event = '通知事件'
        Sound = '声音'
        StatusSpeech = '状态'
        ResponseSpeech = '回复'
        NeedsInput = '需要回复'
        Failed = '失败'
        Cancelled = '取消'
        Partial = '部分完成'
        Completed = '完成'
        Paths = '路径与依赖'
        PathsHelp = '默认自动发现。选择“手动”后，可以浏览本机文件。'
        Python = 'Python'
        Ffplay = 'ffplay'
        NativeHelper = 'Codex native helper'
        Auto = '自动'
        Browse = '浏览'
        ResetAuto = '恢复自动'
        NotFound = '未找到'
        Engine = '朗读引擎'
        EdgeEngine = 'Edge 在线朗读'
        SystemEngine = 'Windows 本地朗读'
        EdgeRate = '在线语速'
        EdgeVolume = '在线音量'
        EdgePitch = '在线音调'
        SystemRate = '本地语速'
        SystemVolume = '本地音量'
        Timeout = '单片段超时（秒）'
        RetryCount = '失败重试次数'
        RetryDelay = '重试间隔（毫秒）'
        WorkerIdle = 'worker 空闲退出（秒）'
        NeedsKinds = '需要回复子类型'
        NeedsKindsHelp = '只影响被识别为“需要回复”的通知事件。'
        Question = '问题或补充信息'
        Approval = '批准或确认'
        Permissions = '权限或授权'
        Login = '登录'
        Captcha = '验证码'
        Save = '保存更改'
        Restore = '恢复默认'
        CleanupBackups = '清理旧备份'
        Test = '测试在线语音'
        Close = '关闭'
        Dirty = '有未保存修改。关闭窗口时会自动校验、备份并保存。'
        Ready = '设置已加载 · 修改在下一次朗读任务生效'
        Saved = '设置已保存。新设置从下一次朗读任务生效。'
        Privacy = '隐私提示'
        PrivacyText = '测试和在线朗读会把清理后的文本发送到 Microsoft Edge 在线语音服务。任务文件和临时音频会在完成或打断后清理。'
        TestPhrase = '这是一次在线神经语音测试。'
        TestConfirm = '测试会把固定短句发送到 Microsoft Edge 在线语音服务。继续吗？'
        TestDone = '语音测试完成。'
        DependencyError = '找不到 Python、ffplay 或 edge-tts。请安装依赖，或在高级设置中选择路径。'
        SaveErrorTitle = '无法保存设置'
        ValidationTitle = '请修正设置'
        ConflictTitle = '设置已被其他程序修改'
        ConflictText = 'settings.json 在窗口打开后发生了变化。是=覆盖外部修改；否=重新加载；取消=保持窗口打开。'
        ResetTitle = '恢复默认设置'
        ResetText = '这会丢弃当前未保存修改。保存现有设置的备份后再恢复默认值。继续吗？'
        RestoreQueued = '默认设置已载入，点击“保存更改”后生效。'
        CleanupNone = '没有可清理的旧备份。'
        CleanupText = '将保留最新备份并删除其余 settings.json 备份。继续吗？'
        CleanupDone = '已保留最新备份并清理旧备份。'
        PathMissing = 'Python 或 ffplay 未找到。在线语音测试不可用。'
        NativeMissing = '未找到 native helper；通知和朗读仍可正常工作。'
        Health = '依赖状态'
        Healthy = '可用'
        AdvancedHint = '高级设置不会改变 Codex notify 的 JSON 单参数接口。'
    }
    en = @{
        WindowTitle = 'Codex Notify Settings'
        HeaderTitle = 'Codex Notify'
        HeaderSubtitle = 'Notifications, reading, and interruption'
        BasicTab = 'Basic'
        AdvancedTab = 'Advanced'
        CoreSettings = 'Speech behavior'
        CoreSettingsSummary = 'Control notification sounds, online voice, and response reading.'
        Language = '中文 / English'
        LanguageAuto = 'Follow system'
        LanguageChinese = '中文'
        LanguageEnglish = 'English'
        Speech = 'Speech'
        SpeechToggle = 'Enable reading'
        SpeechHelp = 'When off, no speech job is created.'
        Response = 'Read response'
        ResponseToggle = 'Read response'
        ResponseHelp = 'Reads the cleaned assistant response.'
        SpeechDetails = 'Speech details'
        SpeechDetailsHelp = 'Response reading and audio trigger timing.'
        Enabled = 'On'
        Disabled = 'Off'
        AudioTiming = 'Audio trigger timing'
        AudioAlways = 'Always play audio'
        AudioBackground = 'Play when Codex is in the background'
        AudioForeground = 'Play when Codex is in the foreground'
        Voice = 'Online neural voice'
        VoiceHelp = 'Uses the Microsoft Edge online speech service.'
        MaxCharacters = 'Complete response'
        MaxCharactersHelp = '0 means the complete response.'
        ChunkSize = 'Chunk length'
        ChunkSection = 'Speech chunks'
        ChunkSizeHelp = 'Larger values create fewer chunks; prefetch reduces waiting between chunks.'
        Custom = 'Custom'
        Characters = 'characters'
        EventMatrix = 'Notification events'
        EventMatrixSummary = 'Control sound, status speech, and response reading independently.'
        EventMatrixHelp = 'Sound, status speech, and response speech are independent.'
        Event = 'Notification event'
        Sound = 'Sound'
        StatusSpeech = 'Status'
        ResponseSpeech = 'Response'
        NeedsInput = 'Needs reply'
        Failed = 'Failed'
        Cancelled = 'Cancelled'
        Partial = 'Partial'
        Completed = 'Completed'
        Paths = 'Paths and dependencies'
        PathsHelp = 'Paths are discovered by default. Choose Manual to browse for a file.'
        Python = 'Python'
        Ffplay = 'ffplay'
        NativeHelper = 'Codex native helper'
        Auto = 'Auto'
        Browse = 'Browse'
        ResetAuto = 'Reset auto'
        NotFound = 'Not found'
        Engine = 'Speech engine'
        EdgeEngine = 'Edge online speech'
        SystemEngine = 'Windows local speech'
        EdgeRate = 'Online rate'
        EdgeVolume = 'Online volume'
        EdgePitch = 'Online pitch'
        SystemRate = 'Local rate'
        SystemVolume = 'Local volume'
        Timeout = 'Chunk timeout (seconds)'
        RetryCount = 'Retry count'
        RetryDelay = 'Retry delay (milliseconds)'
        WorkerIdle = 'Worker idle exit (seconds)'
        NeedsKinds = 'Needs-reply subtypes'
        NeedsKindsHelp = 'Only affects notifications classified as needs reply.'
        Question = 'Question or more information'
        Approval = 'Approval or confirmation'
        Permissions = 'Permission or authorization'
        Login = 'Login'
        Captcha = 'Captcha'
        Save = 'Save changes'
        Restore = 'Restore defaults'
        CleanupBackups = 'Clean old backups'
        Test = 'Test online voice'
        Close = 'Close'
        Dirty = 'Unsaved changes. Closing will validate, back up, and save them.'
        Ready = 'Settings loaded · changes apply to the next speech job'
        Saved = 'Settings saved. New values apply to the next speech job.'
        Privacy = 'Privacy notice'
        PrivacyText = 'Tests and online reading send cleaned text to the Microsoft Edge online speech service. The job file and temporary audio are removed after completion or interruption.'
        TestPhrase = 'This is an online neural speech test.'
        TestConfirm = 'This sends a fixed sentence to the Microsoft Edge online speech service. Continue?'
        TestDone = 'Speech test completed.'
        DependencyError = 'Python, ffplay, or edge-tts was not found. Install the dependency or choose paths in Advanced.'
        SaveErrorTitle = 'Could not save settings'
        ValidationTitle = 'Fix the settings'
        ConflictTitle = 'Settings changed outside this window'
        ConflictText = 'settings.json changed after this window opened. Yes=overwrite; No=reload; Cancel=keep this window open.'
        ResetTitle = 'Restore defaults'
        ResetText = 'This discards unsaved changes. Existing settings are backed up before the defaults are restored. Continue?'
        RestoreQueued = 'Defaults loaded. Click Save changes to apply them.'
        CleanupNone = 'There are no old backups to clean.'
        CleanupText = 'The newest backup will be kept and older settings.json backups will be deleted. Continue?'
        CleanupDone = 'The newest backup was kept and older backups were cleaned.'
        PathMissing = 'Python or ffplay was not found. Online voice testing is unavailable.'
        NativeMissing = 'The native helper was not found. Notifications and speech can still work.'
        Health = 'Dependency status'
        Healthy = 'Ready'
        AdvancedHint = 'Advanced settings do not change the Codex notify single-JSON-argument interface.'
    }
}

function Get-Text {
    param([string]$Key)
    $language = if ($script:currentLanguage -eq 'en') { 'en' } else { 'zh' }
    $value = $script:texts[$language][$Key]
    if ($null -eq $value) {
        return $Key
    }
    return [string]$value
}

function Get-EventLabel {
    param([string]$EventName)
    $key = switch ($EventName) {
        'needs-input' { 'NeedsInput' }
        'failed' { 'Failed' }
        'cancelled' { 'Cancelled' }
        'partial' { 'Partial' }
        default { 'Completed' }
    }
    return Get-Text $key
}

function Get-KindLabel {
    param([string]$Kind)
    $key = switch ($Kind) {
        'question' { 'Question' }
        'approval' { 'Approval' }
        'permissions' { 'Permissions' }
        'login' { 'Login' }
        default { 'Captcha' }
    }
    return Get-Text $key
}

function Set-PropertyValue {
    param(
        [object]$Object,
        [string]$Name,
        [object]$Value
    )
    if ($Object.PSObject.Properties[$Name]) {
        $Object.$Name = $Value
    } else {
        $Object | Add-Member -MemberType NoteProperty -Name $Name -Value $Value
    }
}

function New-DefaultSettings {
    $defaults = [ordered]@{
        settingsSchemaVersion = 2
        uiLanguage = 'auto'
        enabled = $true
        forwardToNativeHelper = $true
        nativeHelper = ''
        sound = $true
        soundMode = 'always'
        soundEvents = @($script:events)
        speech = $true
        speechInterruptHotkey = 'Ctrl+Alt+S'
        speechEvents = @($script:events)
        speechReadResponse = $true
        speechResponseEvents = @($script:events)
        subagentChannels = [ordered]@{
            sound = $false
            statusSpeech = $false
            responseSpeech = $false
        }
        speechMaxCharacters = 0
        speechChunkCharacters = 600
        speechTtsTimeoutSeconds = 30
        speechTtsRetryCount = 1
        speechTtsRetryDelayMilliseconds = 1000
        speechWorkerIdleSeconds = 2
        speechEngine = 'edge'
        speechVoice = ''
        edgeTtsVoice = 'zh-CN-XiaoxiaoNeural'
        edgeTtsPython = ''
        edgeTtsPlayer = ''
        edgeTtsRate = '+0%'
        edgeTtsVolume = '+0%'
        edgeTtsPitch = '+0Hz'
        speechRate = 0
        speechVolume = 100
        eventSwitches = [ordered]@{
            'needs-input' = $true
            failed = $true
            cancelled = $true
            partial = $true
            completed = $true
        }
        needsInputKinds = [ordered]@{
            question = $true
            approval = $true
            permissions = $true
            login = $true
            captcha = $true
        }
    }
    return ($defaults | ConvertTo-Json -Depth 20 | ConvertFrom-Json)
}

function Merge-Map {
    param(
        [object]$Target,
        [object]$Source
    )
    if ($null -eq $Source) {
        return
    }
    foreach ($property in $Source.PSObject.Properties) {
        Set-PropertyValue -Object $Target -Name $property.Name -Value $property.Value
    }
}

function Get-SettingsDraft {
    $source = $null
    $sourcePath = if (Test-Path -LiteralPath $settingsPath -PathType Leaf) { $settingsPath } else { $templatePath }
    if (Test-Path -LiteralPath $sourcePath -PathType Leaf) {
        try {
            $source = Get-Content -LiteralPath $sourcePath -Raw | ConvertFrom-Json
        } catch {
            throw "Cannot parse settings: $sourcePath"
        }
    }

    $draft = New-DefaultSettings
    if ($null -ne $source) {
        foreach ($property in $source.PSObject.Properties) {
            if ($property.Name -eq 'eventSwitches') {
                Merge-Map -Target $draft.eventSwitches -Source $property.Value
            } elseif ($property.Name -eq 'needsInputKinds') {
                Merge-Map -Target $draft.needsInputKinds -Source $property.Value
            } elseif ($property.Name -eq 'subagentChannels') {
                Merge-Map -Target $draft.subagentChannels -Source $property.Value
            } else {
                Set-PropertyValue -Object $draft -Name $property.Name -Value $property.Value
            }
        }
    }
    return $draft
}

function Clone-Object {
    param([object]$Object)
    return ($Object | ConvertTo-Json -Depth 20 | ConvertFrom-Json)
}

function Get-UiLanguage {
    param([string]$Preference)
    if ($Preference -eq 'en') { return 'en' }
    if ($Preference -eq 'zh') { return 'zh' }
    $systemLanguage = [Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName
    if ($systemLanguage -eq 'en') { return 'en' }
    return 'zh'
}

function Register-LocalizedControl {
    param([object]$Control, [string]$Key)
    [void]$script:localizedControls.Add([pscustomobject]@{ Control = $Control; Key = $Key })
}

function Set-ControlTheme {
    param([System.Windows.Forms.Control]$Control)
    if ($Control -is [System.Windows.Forms.Form]) {
        $Control.BackColor = $script:colors.Background
        $Control.ForeColor = $script:colors.Text
    }
    foreach ($child in $Control.Controls) {
        if ($child -is [System.Windows.Forms.Button]) {
            $child.UseVisualStyleBackColor = $false
            $child.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
            switch ([string]$child.Tag) {
                'Primary' {
                    $child.BackColor = $script:colors.Accent
                    $child.ForeColor = [System.Drawing.Color]::White
                    $child.FlatAppearance.BorderSize = 0
                    $child.FlatAppearance.MouseOverBackColor = $script:colors.AccentDark
                    $child.FlatAppearance.MouseDownBackColor = $script:colors.AccentDark
                }
                'Secondary' {
                    $child.BackColor = $script:colors.Surface
                    $child.ForeColor = $script:colors.Text
                    $child.FlatAppearance.BorderSize = 1
                    $child.FlatAppearance.BorderColor = $script:colors.Border
                    $child.FlatAppearance.MouseOverBackColor = $script:colors.SurfaceSelected
                    $child.FlatAppearance.MouseDownBackColor = $script:colors.SurfaceSelected
                }
                'Quiet' {
                    $child.BackColor = $script:colors.Background
                    $child.ForeColor = $script:colors.Muted
                    $child.FlatAppearance.BorderSize = 0
                    $child.FlatAppearance.MouseOverBackColor = $script:colors.SurfaceSelected
                    $child.FlatAppearance.MouseDownBackColor = $script:colors.SurfaceSelected
                }
                'NavActive' {
                    $child.BackColor = $script:colors.Surface
                    $child.ForeColor = $script:colors.Text
                    $child.FlatAppearance.BorderSize = 0
                }
                'NavInactive' {
                    $child.BackColor = $script:colors.SurfaceSelected
                    $child.ForeColor = $script:colors.Muted
                    $child.FlatAppearance.BorderSize = 0
                }
                default {
                    $child.BackColor = $script:colors.Surface
                    $child.ForeColor = $script:colors.Text
                    $child.FlatAppearance.BorderSize = 0
                }
            }
        } elseif ($child -is [System.Windows.Forms.TextBoxBase] -or $child -is [System.Windows.Forms.ComboBox] -or $child -is [System.Windows.Forms.NumericUpDown]) {
            $child.BackColor = $script:colors.SurfaceRaised
            $child.ForeColor = $script:colors.Text
        } elseif ($child -is [System.Windows.Forms.CheckBox]) {
            $child.ForeColor = $script:colors.Text
            $child.BackColor = [System.Drawing.Color]::Transparent
        } elseif ($child -is [System.Windows.Forms.Label]) {
            $child.ForeColor = if ($child.ForeColor -eq [System.Drawing.Color]::Empty) { $script:colors.Text } else { $child.ForeColor }
            $child.BackColor = [System.Drawing.Color]::Transparent
        } elseif ($child -is [System.Windows.Forms.GroupBox]) {
            $child.ForeColor = $script:colors.Text
            $child.BackColor = $script:colors.Surface
        } elseif ($child -is [System.Windows.Forms.Panel] -or $child -is [System.Windows.Forms.FlowLayoutPanel] -or $child -is [System.Windows.Forms.TableLayoutPanel]) {
            if ([string]$child.Tag -eq 'Page') {
                $child.BackColor = $script:colors.Background
            } elseif ([string]$child.Tag -eq 'Card') {
                $child.BackColor = $script:colors.Surface
            } elseif ([string]$child.Tag -eq 'Navigation') {
                $child.BackColor = $script:colors.SurfaceSelected
            } elseif ([string]$child.Tag -eq 'Sidebar') {
                $child.BackColor = $script:colors.Sidebar
            } elseif ([string]$child.Tag -eq 'Chrome') {
                $child.BackColor = $script:colors.Background
            }
        }
        if ($child.Controls.Count -gt 0) {
            Set-ControlTheme -Control $child
        }
    }
}

function New-LabelControl {
    param(
        [string]$Text = '',
        [int]$Width = 200,
        [int]$Height = 26
    )
    $label = [System.Windows.Forms.Label]::new()
    $label.Text = $Text
    $label.Width = $Width
    $label.Height = $Height
    $label.AutoSize = $false
    $label.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $label.BackColor = [System.Drawing.Color]::Transparent
    return $label
}

function Add-RoundedCardSurface {
    param([System.Windows.Forms.Panel]$Panel)
    $Panel.BorderStyle = [System.Windows.Forms.BorderStyle]::None
    $Panel.Add_Paint({
        param($sender, $eventArgs)
        if ($sender.ClientSize.Width -lt 4 -or $sender.ClientSize.Height -lt 4) { return }
        $graphics = $eventArgs.Graphics
        $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $radius = 14
        $bounds = [System.Drawing.Rectangle]::new(1, 1, $sender.ClientSize.Width - 3, $sender.ClientSize.Height - 3)
        $path = [System.Drawing.Drawing2D.GraphicsPath]::new()
        $diameter = $radius * 2
        $path.AddArc($bounds.X, $bounds.Y, $diameter, $diameter, 180, 90)
        $path.AddArc($bounds.Right - $diameter, $bounds.Y, $diameter, $diameter, 270, 90)
        $path.AddArc($bounds.Right - $diameter, $bounds.Bottom - $diameter, $diameter, $diameter, 0, 90)
        $path.AddArc($bounds.X, $bounds.Bottom - $diameter, $diameter, $diameter, 90, 90)
        $path.CloseFigure()
        $fill = [System.Drawing.SolidBrush]::new($script:colors.Surface)
        $border = [System.Drawing.Pen]::new($script:colors.Border, 1)
        try {
            $graphics.FillPath($fill, $path)
            $graphics.DrawPath($border, $path)
        } finally {
            $fill.Dispose()
            $border.Dispose()
            $path.Dispose()
        }
    })
}

function Set-AppleNavigationButtonStyle {
    param([System.Windows.Forms.Button]$Control)
    $Control.AutoSize = $false
    $Control.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $Control.Padding = [System.Windows.Forms.Padding]::new(14, 0, 8, 0)
    $Control.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $Control.FlatAppearance.BorderSize = 0
    $Control.UseVisualStyleBackColor = $false
    $Control.BackColor = $script:colors.Sidebar
    $Control.Add_Paint({
        param($sender, $eventArgs)
        $graphics = $eventArgs.Graphics
        $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $graphics.Clear($sender.Parent.BackColor)
        if ([string]$sender.Tag -eq 'NavActive') {
            $bounds = [System.Drawing.Rectangle]::new(1, 1, $sender.ClientSize.Width - 2, $sender.ClientSize.Height - 2)
            $radius = 9
            $diameter = $radius * 2
            $path = [System.Drawing.Drawing2D.GraphicsPath]::new()
            $path.AddArc($bounds.X, $bounds.Y, $diameter, $diameter, 180, 90)
            $path.AddArc($bounds.Right - $diameter, $bounds.Y, $diameter, $diameter, 270, 90)
            $path.AddArc($bounds.Right - $diameter, $bounds.Bottom - $diameter, $diameter, $diameter, 0, 90)
            $path.AddArc($bounds.X, $bounds.Bottom - $diameter, $diameter, $diameter, 90, 90)
            $path.CloseFigure()
            $brush = [System.Drawing.SolidBrush]::new($script:colors.Surface)
            try {
                $graphics.FillPath($brush, $path)
            } finally {
                $brush.Dispose()
                $path.Dispose()
            }
        }
        $textColor = if ([string]$sender.Tag -eq 'NavActive') { $script:colors.Text } else { $script:colors.Muted }
        $textBounds = [System.Drawing.Rectangle]::new(14, 0, [Math]::Max(1, $sender.ClientSize.Width - 22), $sender.ClientSize.Height)
        [System.Windows.Forms.TextRenderer]::DrawText($graphics, $sender.Text, $sender.Font, $textBounds, $textColor, [System.Windows.Forms.TextFormatFlags]::VerticalCenter -bor [System.Windows.Forms.TextFormatFlags]::NoPrefix)
    })
}

function Set-AppleButtonStyle {
    param([System.Windows.Forms.Button]$Control)
    $Control.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $Control.FlatAppearance.BorderSize = 0
    $Control.UseVisualStyleBackColor = $false
    $Control.Add_Paint({
        param($sender, $eventArgs)
        $graphics = $eventArgs.Graphics
        $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $graphics.Clear($sender.Parent.BackColor)
        $tag = [string]$sender.Tag
        $fillColor = switch ($tag) {
            'Primary' { $script:colors.Accent }
            'Secondary' { $script:colors.Surface }
            default { [System.Drawing.Color]::Transparent }
        }
        if ($fillColor.A -gt 0) {
            $bounds = [System.Drawing.Rectangle]::new(1, 1, $sender.ClientSize.Width - 2, $sender.ClientSize.Height - 2)
            $radius = 8
            $diameter = $radius * 2
            $path = [System.Drawing.Drawing2D.GraphicsPath]::new()
            $path.AddArc($bounds.X, $bounds.Y, $diameter, $diameter, 180, 90)
            $path.AddArc($bounds.Right - $diameter, $bounds.Y, $diameter, $diameter, 270, 90)
            $path.AddArc($bounds.Right - $diameter, $bounds.Bottom - $diameter, $diameter, $diameter, 0, 90)
            $path.AddArc($bounds.X, $bounds.Bottom - $diameter, $diameter, $diameter, 90, 90)
            $path.CloseFigure()
            $brush = [System.Drawing.SolidBrush]::new($fillColor)
            try {
                $graphics.FillPath($brush, $path)
                if ($tag -eq 'Secondary') {
                    $pen = [System.Drawing.Pen]::new($script:colors.Border, 1)
                    try { $graphics.DrawPath($pen, $path) } finally { $pen.Dispose() }
                }
            } finally {
                $brush.Dispose()
                $path.Dispose()
            }
        }
        $textColor = switch ($tag) {
            'Primary' { [System.Drawing.Color]::White }
            'Secondary' { $script:colors.Text }
            default { $sender.ForeColor }
        }
        [System.Windows.Forms.TextRenderer]::DrawText($graphics, $sender.Text, $sender.Font, $sender.ClientRectangle, $textColor, [System.Windows.Forms.TextFormatFlags]::HorizontalCenter -bor [System.Windows.Forms.TextFormatFlags]::VerticalCenter -bor [System.Windows.Forms.TextFormatFlags]::NoPrefix)
    })
}

function New-Section {
    param(
        [int]$Width = 1014,
        [string]$TextKey = ''
    )
    $section = [System.Windows.Forms.Panel]::new()
    $section.Width = $Width
    $section.AutoSize = $true
    $section.AutoSizeMode = [System.Windows.Forms.AutoSizeMode]::GrowOnly
    $section.Padding = [System.Windows.Forms.Padding]::new(24, 48, 24, 16)
    $section.Margin = [System.Windows.Forms.Padding]::new(0, 0, 0, 14)
    $section.BackColor = $script:colors.Surface
    $section.Tag = 'Card'
    Add-RoundedCardSurface -Panel $section
    if (-not [string]::IsNullOrWhiteSpace($TextKey)) {
        $title = New-LabelControl -Width ($Width - 50) -Height 28
        $title.Font = [System.Drawing.Font]::new('Segoe UI Semibold', 6.5)
        $title.ForeColor = $script:colors.Text
        $title.Location = [System.Drawing.Point]::new(24, 12)
        $title.Tag = 'SectionTitle'
        Register-LocalizedControl -Control $title -Key $TextKey
        [void]$section.Controls.Add($title)
    }
    return $section
}

function New-RowTable {
    param([int]$Width = 870)
    $table = [System.Windows.Forms.TableLayoutPanel]::new()
    $table.Width = $Width
    $table.AutoSize = $true
    $table.AutoSizeMode = [System.Windows.Forms.AutoSizeMode]::GrowOnly
    $table.ColumnCount = 2
    [void]$table.ColumnStyles.Add([System.Windows.Forms.ColumnStyle]::new([System.Windows.Forms.SizeType]::Percent, 38))
    [void]$table.ColumnStyles.Add([System.Windows.Forms.ColumnStyle]::new([System.Windows.Forms.SizeType]::Percent, 62))
    $table.Margin = [System.Windows.Forms.Padding]::new(0)
    $table.BackColor = $script:colors.Surface
    $table.Tag = 'Card'
    return $table
}

function Add-Row {
    param(
        [System.Windows.Forms.TableLayoutPanel]$Table,
        [string]$LabelKey,
        [System.Windows.Forms.Control]$Control,
        [string]$HelpKey = ''
    )
    $row = $Table.RowCount
    $Table.RowCount++
    $hasHelp = -not [string]::IsNullOrWhiteSpace($HelpKey)
    $rowHeight = if ($hasHelp) { 64 } else { 34 }
    [void]$Table.RowStyles.Add([System.Windows.Forms.RowStyle]::new([System.Windows.Forms.SizeType]::Absolute, $rowHeight))
    $label = New-LabelControl -Width 210 -Height $rowHeight
    $label.Dock = [System.Windows.Forms.DockStyle]::Fill
    Register-LocalizedControl -Control $label -Key $LabelKey
    [void]$Table.Controls.Add($label, 0, $row)
    $controlWidth = [Math]::Max(120, [int]($Table.Width * 0.62) - 12)
    if ($hasHelp) {
        $flow = [System.Windows.Forms.Panel]::new()
        $flow.Dock = [System.Windows.Forms.DockStyle]::Fill
        $flow.BackColor = $script:colors.Surface
        $flow.Tag = [pscustomobject]@{ RowControl = $Control; Help = $null }
        $Control.Location = [System.Drawing.Point]::new(0, 0)
        $Control.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
        $Control.Width = $controlWidth
        [void]$flow.Controls.Add($Control)
        $help = New-LabelControl -Width $controlWidth -Height 34
        $help.ForeColor = $script:colors.Muted
        $help.Font = [System.Drawing.Font]::new('Segoe UI', 8.5)
        $help.Location = [System.Drawing.Point]::new(0, 30)
        $help.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
        Register-LocalizedControl -Control $help -Key $HelpKey
        [void]$flow.Controls.Add($help)
        $flow.Tag.Help = $help
        $flow.Add_Resize({
            param($sender, $eventArgs)
            $panel = [System.Windows.Forms.Panel]$sender
            $available = [Math]::Max(120, $panel.ClientSize.Width)
            $panel.Tag.RowControl.Width = $available
            $panel.Tag.Help.Width = $available
        })
        [void]$Table.Controls.Add($flow, 1, $row)
    } else {
        $Control.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
        if ($Control -isnot [System.Windows.Forms.FlowLayoutPanel]) {
            $Control.Width = $controlWidth
        }
        [void]$Table.Controls.Add($Control, 1, $row)
    }
}

function New-CheckBoxControl {
    param([string]$TextKey = '')
    $check = [System.Windows.Forms.CheckBox]::new()
    $check.AutoSize = $true
    $check.Height = 28
    $check.BackColor = [System.Drawing.Color]::Transparent
    $check.ForeColor = $script:colors.Text
    $check.FlatStyle = [System.Windows.Forms.FlatStyle]::Standard
    if (-not [string]::IsNullOrWhiteSpace($TextKey)) {
        Register-LocalizedControl -Control $check -Key $TextKey
    }
    return $check
}

function Set-AppleToggleStyle {
    param([System.Windows.Forms.CheckBox]$Control)
    $Control.Appearance = [System.Windows.Forms.Appearance]::Button
    $Control.AutoSize = $false
    $Control.Width = 54
    $Control.Height = 30
    $Control.Text = ''
    $Control.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $Control.FlatAppearance.BorderSize = 0
    $Control.FlatAppearance.MouseOverBackColor = [System.Drawing.Color]::Transparent
    $Control.FlatAppearance.MouseDownBackColor = [System.Drawing.Color]::Transparent
    $Control.UseVisualStyleBackColor = $false
    $Control.BackColor = [System.Drawing.Color]::Transparent
    $Control.Add_Paint({
        param($sender, $eventArgs)
        $graphics = $eventArgs.Graphics
        $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $width = $sender.ClientSize.Width
        $height = $sender.ClientSize.Height
        $track = [System.Drawing.Rectangle]::new(1, 5, $width - 2, $height - 10)
        $path = [System.Drawing.Drawing2D.GraphicsPath]::new()
        $diameter = $track.Height
        $path.AddArc($track.X, $track.Y, $diameter, $diameter, 90, 180)
        $path.AddArc($track.Right - $diameter, $track.Y, $diameter, $diameter, 270, 180)
        $path.CloseFigure()
        $trackBrush = [System.Drawing.SolidBrush]::new($(if ($sender.Checked) { $script:colors.Accent } else { $script:colors.SurfaceSelected }))
        $knobBrush = [System.Drawing.SolidBrush]::new([System.Drawing.Color]::White)
        try {
            $graphics.FillPath($trackBrush, $path)
            $knobSize = [Math]::Max(10, $track.Height - 4)
            $knobX = if ($sender.Checked) { $track.Right - $knobSize - 2 } else { $track.X + 2 }
            $knob = [System.Drawing.Rectangle]::new($knobX, $track.Y + 2, $knobSize, $knobSize)
            $graphics.FillEllipse($knobBrush, $knob)
        } finally {
            $trackBrush.Dispose()
            $knobBrush.Dispose()
            $path.Dispose()
        }
    })
    $Control.Add_CheckedChanged({ param($sender, $eventArgs) $sender.Invalidate() })
}

function Set-AppleEventCheckStyle {
    param([System.Windows.Forms.CheckBox]$Control)
    $Control.Appearance = [System.Windows.Forms.Appearance]::Button
    $Control.AutoSize = $false
    $Control.Text = ''
    $Control.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $Control.FlatAppearance.BorderSize = 0
    $Control.FlatAppearance.MouseOverBackColor = [System.Drawing.Color]::Transparent
    $Control.FlatAppearance.MouseDownBackColor = [System.Drawing.Color]::Transparent
    $Control.UseVisualStyleBackColor = $false
    $Control.BackColor = [System.Drawing.Color]::Transparent
    $Control.Add_Paint({
        param($sender, $eventArgs)
        $graphics = $eventArgs.Graphics
        $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $graphics.Clear($sender.Parent.BackColor)
        if (-not $sender.Checked) { return }
        $font = [System.Drawing.Font]::new('Segoe UI Semibold', 6)
        $brush = [System.Drawing.SolidBrush]::new($script:colors.Success)
        $format = [System.Drawing.StringFormat]::new()
        $format.Alignment = [System.Drawing.StringAlignment]::Center
        $format.LineAlignment = [System.Drawing.StringAlignment]::Center
        try {
            $graphics.DrawString('✓', $font, $brush, [System.Drawing.RectangleF]::new(0, 0, $sender.ClientSize.Width, $sender.ClientSize.Height), $format)
        } finally {
            $font.Dispose()
            $brush.Dispose()
            $format.Dispose()
        }
    })
    $Control.Add_CheckedChanged({ param($sender, $eventArgs) $sender.Invalidate() })
}

function New-ComboControl {
    $combo = [System.Windows.Forms.ComboBox]::new()
    $combo.Width = 390
    $combo.Height = 30
    $combo.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
    $combo.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $combo.BackColor = $script:colors.SurfaceRaised
    $combo.ForeColor = $script:colors.Text
    $combo.Margin = [System.Windows.Forms.Padding]::new(0, 2, 0, 2)
    return $combo
}

function New-NumericControl {
    param(
        [int]$Minimum = 0,
        [int]$Maximum = 100000,
        [int]$Width = 140
    )
    $numeric = [System.Windows.Forms.NumericUpDown]::new()
    $numeric.Minimum = $Minimum
    $numeric.Maximum = $Maximum
    $numeric.Width = $Width
    $numeric.Height = 30
    $numeric.DecimalPlaces = 0
    $numeric.ThousandsSeparator = $true
    $numeric.BackColor = $script:colors.SurfaceRaised
    $numeric.ForeColor = $script:colors.Text
    $numeric.Margin = [System.Windows.Forms.Padding]::new(0, 2, 0, 2)
    return $numeric
}

function New-SegmentedButton {
    param(
        [System.Windows.Forms.Panel]$Panel,
        [string]$TextKey,
        [int]$Width = 118
    )
    $button = [System.Windows.Forms.Button]::new()
    $button.Width = $Width
    $button.Height = 32
    $button.Margin = [System.Windows.Forms.Padding]::new(2, 3, 2, 3)
    $button.Tag = 'NavInactive'
    $button.UseVisualStyleBackColor = $false
    $button.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $button.FlatAppearance.BorderSize = 0
    $button.FlatAppearance.MouseOverBackColor = $script:colors.Surface
    $button.FlatAppearance.MouseDownBackColor = $script:colors.SurfaceSelected
    Register-LocalizedControl -Control $button -Key $TextKey
    [void]$Panel.Controls.Add($button)
    return $button
}

function Add-LocalizedButton {
    param(
        [System.Windows.Forms.FlowLayoutPanel]$Panel,
        [string]$TextKey,
        [scriptblock]$Action,
        [int]$Width = 140
    )
    $button = [System.Windows.Forms.Button]::new()
    $button.Width = $Width
    $button.Height = 36
    $button.Margin = [System.Windows.Forms.Padding]::new(6, 10, 6, 10)
    $button.Tag = switch ($TextKey) {
        'Save' { 'Primary' }
        'Test' { 'Secondary' }
        default { 'Quiet' }
    }
    $button.UseVisualStyleBackColor = $false
    $button.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    Set-AppleButtonStyle -Control $button
    Register-LocalizedControl -Control $button -Key $TextKey
    $button.Add_Click($Action)
    [void]$Panel.Controls.Add($button)
    return $button
}

function Set-ActivePage {
    param([ValidateSet('basic', 'advanced')][string]$Page)
    $script:activePage = $Page
    if ($script:basicTab) { $script:basicTab.Visible = $Page -eq 'basic' }
    if ($script:advancedTab) { $script:advancedTab.Visible = $Page -eq 'advanced' }
    if ($restoreButton) { $restoreButton.Visible = $Page -eq 'advanced' }
    if ($cleanupButton) { $cleanupButton.Visible = $Page -eq 'advanced' }
    if ($footerButtons) { $footerButtons.Width = if ($Page -eq 'advanced') { 620 } else { 300 } }
    if ($script:basicNavButton -and $script:advancedNavButton) {
        $script:basicNavButton.Tag = if ($Page -eq 'basic') { 'NavActive' } else { 'NavInactive' }
        $script:advancedNavButton.Tag = if ($Page -eq 'advanced') { 'NavActive' } else { 'NavInactive' }
        Set-ControlTheme -Control $script:basicNavButton.Parent
    }
    if ($Page -eq 'basic' -and $script:basicTab) { $script:basicTab.BringToFront() }
    if ($Page -eq 'advanced' -and $script:advancedTab) { $script:advancedTab.BringToFront() }
}

function Get-MapEnabled {
    param([object]$Map, [string]$Name)
    if ($null -eq $Map) { return $false }
    $property = $Map.PSObject.Properties[$Name]
    if ($property) { return [bool]$property.Value }
    return $false
}

function Get-ListEnabled {
    param([object]$List, [string]$Name)
    return @($List | ForEach-Object { [string]$_ }) -contains $Name
}

function Set-NumericValue {
    param([System.Windows.Forms.NumericUpDown]$Control, [int]$Value)
    $clamped = [Math]::Max([int]$Control.Minimum, [Math]::Min([int]$Control.Maximum, $Value))
    $Control.Value = [decimal]$clamped
}

function Set-ComboValue {
    param([System.Windows.Forms.ComboBox]$Control, [string]$Value, [string[]]$Values)
    $index = [Array]::IndexOf($Values, $Value)
    $Control.SelectedIndex = if ($index -ge 0) { $index } else { 0 }
}

function Mark-Dirty {
    if (-not $script:handlersReady) { return }
    $script:guiDirty = $true
    if ($script:statusLabel) {
        $script:statusLabel.Text = Get-Text 'Dirty'
        $script:statusLabel.ForeColor = $script:colors.Warning
    }
}

function Get-EffectivePathForDraft {
    param([string]$Kind, [string]$Configured)
    if (-not [string]::IsNullOrWhiteSpace($Configured) -and (Test-Path -LiteralPath $Configured -PathType Leaf)) {
        return $Configured
    }
    if ($null -eq $script:discoveredPaths) {
        $script:discoveredPaths = Get-NotifyPathDefaults
    }
    return [string]$script:discoveredPaths[$Kind]
}

function Update-PathControlState {
    foreach ($kind in @('edgeTtsPython', 'edgeTtsPlayer', 'nativeHelper')) {
        $row = $script:pathControls[$kind]
        if ($null -eq $row) { continue }
        $isAuto = [bool]$row.Auto.Checked
        $row.TextBox.Enabled = -not $isAuto
        $row.TextBox.BackColor = if ($isAuto) { $script:colors.Surface } else { $script:colors.SurfaceRaised }
        if ($isAuto) {
            $row.TextBox.Text = Get-EffectivePathForDraft -Kind $kind -Configured ([string]$script:guiDraft.$kind)
        }
        $resolved = if ($isAuto) {
            Get-EffectivePathForDraft -Kind $kind -Configured ([string]$script:guiDraft.$kind)
        } else {
            [string]$row.TextBox.Text
        }
        $row.Health.Text = if ([string]::IsNullOrWhiteSpace($resolved)) { Get-Text 'NotFound' } else { $resolved }
        $row.Health.ForeColor = if ([string]::IsNullOrWhiteSpace($resolved) -or -not (Test-Path -LiteralPath $resolved -PathType Leaf)) { $script:colors.Warning } else { $script:colors.Muted }
    }
}

function Update-Labels {
    $previousReady = $script:handlersReady
    $script:handlersReady = $false
    $audioIndex = if ($script:audioModeCombo) { $script:audioModeCombo.SelectedIndex } else { -1 }
    $languageIndex = if ($script:languageCombo) { $script:languageCombo.SelectedIndex } else { -1 }
    $chunkIndex = if ($script:chunkPresetCombo) { $script:chunkPresetCombo.SelectedIndex } else { -1 }
    $script:form.Text = Get-Text 'WindowTitle'
    foreach ($entry in $script:localizedControls) {
        $entry.Control.Text = Get-Text $entry.Key
    }
    foreach ($eventName in $script:events) {
        if ($script:eventLabelControls[$eventName]) {
            $script:eventLabelControls[$eventName].Text = Get-EventLabel $eventName
        }
    }
    foreach ($kind in $script:needsInputKinds) {
        if ($script:kindControls[$kind]) {
            $script:kindControls[$kind].Text = Get-KindLabel $kind
        }
    }
    $script:audioModeCombo.Items.Clear()
    [void]$script:audioModeCombo.Items.Add((Get-Text 'AudioAlways'))
    [void]$script:audioModeCombo.Items.Add((Get-Text 'AudioBackground'))
    [void]$script:audioModeCombo.Items.Add((Get-Text 'AudioForeground'))
    $script:languageCombo.Items.Clear()
    [void]$script:languageCombo.Items.Add((Get-Text 'LanguageAuto'))
    [void]$script:languageCombo.Items.Add((Get-Text 'LanguageChinese'))
    [void]$script:languageCombo.Items.Add((Get-Text 'LanguageEnglish'))
    $script:chunkPresetCombo.Items.Clear()
    foreach ($value in @(300, 600, 800, 1200)) {
        [void]$script:chunkPresetCombo.Items.Add("$value $(Get-Text 'Characters')")
    }
    [void]$script:chunkPresetCombo.Items.Add((Get-Text 'Custom'))
    foreach ($row in $script:pathControls.Values) {
        $row.Auto.Text = Get-Text 'Auto'
        $row.Browse.Text = Get-Text 'Browse'
        $row.Reset.Text = Get-Text 'ResetAuto'
    }
    if ($audioIndex -ge 0 -and $audioIndex -lt $script:audioModeCombo.Items.Count) { $script:audioModeCombo.SelectedIndex = $audioIndex }
    if ($languageIndex -ge 0 -and $languageIndex -lt $script:languageCombo.Items.Count) { $script:languageCombo.SelectedIndex = $languageIndex }
    if ($chunkIndex -ge 0 -and $chunkIndex -lt $script:chunkPresetCombo.Items.Count) { $script:chunkPresetCombo.SelectedIndex = $chunkIndex }
    $script:handlersReady = $previousReady
}

function Update-AppleToggleState {
    param(
        [System.Windows.Forms.CheckBox]$Control,
        [System.Windows.Forms.Label]$StateLabel
    )
    if ($null -eq $Control) { return }
    $Control.Invalidate()
    if ($StateLabel) {
        $StateLabel.Text = if ($Control.Checked) { Get-Text 'Enabled' } else { Get-Text 'Disabled' }
        $StateLabel.ForeColor = if ($Control.Checked) { $script:colors.Success } else { $script:colors.Muted }
    }
}

function Update-BasicSummaries {
    if ($script:maxSummaryLabel) {
        $script:maxSummaryLabel.Text = if ($script:currentLanguage -eq 'en') { 'Maximum response length' } else { '最大回复长度' }
    }
    if ($script:chunkSummaryLabel -and $script:chunkCustom) {
        $script:chunkSummaryLabel.Text = '{0} {1}' -f [int]$script:chunkCustom.Value, (Get-Text 'Characters')
    }
    if ($script:voiceSummaryLabel -and $script:voiceCombo) {
        $voiceName = [string]$script:voiceCombo.Text
        $script:voiceSummaryLabel.Text = switch -Regex ($voiceName) {
            'XiaoxiaoNeural' { 'Xiaoxiao Neural'; break }
            'XiaoyiNeural' { 'Xiaoyi Neural'; break }
            'YunjianNeural' { 'Yunjian Neural'; break }
            'YunxiNeural' { 'Yunxi Neural'; break }
            'YunxiaNeural' { 'Yunxia Neural'; break }
            default { $voiceName }
        }
    }
}

function Update-ControlsFromDraft {
    $script:handlersReady = $false
    Update-Labels
    $script:speechCheck.Checked = [bool]$script:guiDraft.speech
    $script:responseCheck.Checked = [bool]$script:guiDraft.speechReadResponse
    Update-AppleToggleState -Control $script:speechCheck -StateLabel $script:speechStateLabel
    Update-AppleToggleState -Control $script:responseCheck -StateLabel $script:responseStateLabel
    $modeValues = @('always', 'background-only', 'foreground-only')
    Set-ComboValue -Control $script:audioModeCombo -Value ([string]$script:guiDraft.soundMode) -Values $modeValues
    $script:voiceCombo.Text = [string]$script:guiDraft.edgeTtsVoice
    Set-NumericValue -Control $script:maxCharacters -Value ([int]$script:guiDraft.speechMaxCharacters)
    Set-NumericValue -Control $script:chunkCustom -Value ([int]$script:guiDraft.speechChunkCharacters)
    $chunkValues = @(300, 600, 800, 1200)
    $chunkIndex = [Array]::IndexOf($chunkValues, [int]$script:guiDraft.speechChunkCharacters)
    $script:chunkPresetCombo.SelectedIndex = if ($chunkIndex -ge 0) { $chunkIndex } else { 4 }
    Update-BasicSummaries
    $languageValues = @('auto', 'zh', 'en')
    $languageIndex = [Array]::IndexOf($languageValues, [string]$script:guiDraft.uiLanguage)
    $script:languageCombo.SelectedIndex = if ($languageIndex -ge 0) { $languageIndex } else { 0 }
    $script:engineCombo.SelectedIndex = if ([string]$script:guiDraft.speechEngine -eq 'system') { 1 } else { 0 }
    $script:edgeRate.Text = [string]$script:guiDraft.edgeTtsRate
    $script:edgeVolume.Text = [string]$script:guiDraft.edgeTtsVolume
    $script:edgePitch.Text = [string]$script:guiDraft.edgeTtsPitch
    Set-NumericValue -Control $script:systemRate -Value ([int]$script:guiDraft.speechRate + 10)
    Set-NumericValue -Control $script:systemVolume -Value ([int]$script:guiDraft.speechVolume)
    Set-NumericValue -Control $script:timeout -Value ([int]$script:guiDraft.speechTtsTimeoutSeconds)
    Set-NumericValue -Control $script:retryCount -Value ([int]$script:guiDraft.speechTtsRetryCount)
    Set-NumericValue -Control $script:retryDelay -Value ([int]$script:guiDraft.speechTtsRetryDelayMilliseconds)
    Set-NumericValue -Control $script:workerIdle -Value ([int]$script:guiDraft.speechWorkerIdleSeconds)
    $script:forwardHelper.Checked = [bool]$script:guiDraft.forwardToNativeHelper

    foreach ($eventName in $script:events) {
        foreach ($channel in @('sound', 'status', 'response')) {
            $control = $script:eventControls["$eventName|$channel"]
            $property = switch ($channel) {
                'sound' { 'soundEvents' }
                'status' { 'speechEvents' }
                default { 'speechResponseEvents' }
            }
            $control.Checked = Get-ListEnabled -List $script:guiDraft.$property -Name $eventName
        }
    }
    foreach ($kind in $script:needsInputKinds) {
        $script:kindControls[$kind].Checked = Get-MapEnabled -Map $script:guiDraft.needsInputKinds -Name $kind
    }
    foreach ($kind in @('edgeTtsPython', 'edgeTtsPlayer', 'nativeHelper')) {
        $row = $script:pathControls[$kind]
        $row.Auto.Checked = [string]::IsNullOrWhiteSpace([string]$script:guiDraft.$kind)
        $row.TextBox.Text = Get-EffectivePathForDraft -Kind $kind -Configured ([string]$script:guiDraft.$kind)
    }
    Update-PathControlState
    $script:handlersReady = $true
}

function Sync-ControlsToDraft {
    $script:guiDraft.speech = $script:speechCheck.Checked
    $script:guiDraft.speechReadResponse = $script:responseCheck.Checked
    $modeValues = @('always', 'background-only', 'foreground-only')
    $script:guiDraft.soundMode = $modeValues[$script:audioModeCombo.SelectedIndex]
    $script:guiDraft.edgeTtsVoice = $script:voiceCombo.Text.Trim()
    $script:guiDraft.speechMaxCharacters = [int]$script:maxCharacters.Value
    $chunkValues = @(300, 600, 800, 1200)
    $script:guiDraft.speechChunkCharacters = if ($script:chunkPresetCombo.SelectedIndex -ge 0 -and $script:chunkPresetCombo.SelectedIndex -lt 4) {
        $chunkValues[$script:chunkPresetCombo.SelectedIndex]
    } else {
        [int]$script:chunkCustom.Value
    }
    $languageValues = @('auto', 'zh', 'en')
    if ($script:languageCombo.SelectedIndex -ge 0) {
        $script:guiDraft.uiLanguage = $languageValues[$script:languageCombo.SelectedIndex]
    }
    $script:guiDraft.speechEngine = if ($script:engineCombo.SelectedIndex -eq 1) { 'system' } else { 'edge' }
    $script:guiDraft.edgeTtsRate = $script:edgeRate.Text.Trim()
    $script:guiDraft.edgeTtsVolume = $script:edgeVolume.Text.Trim()
    $script:guiDraft.edgeTtsPitch = $script:edgePitch.Text.Trim()
    $script:guiDraft.speechRate = [int]$script:systemRate.Value - 10
    $script:guiDraft.speechVolume = [int]$script:systemVolume.Value
    $script:guiDraft.speechTtsTimeoutSeconds = [int]$script:timeout.Value
    $script:guiDraft.speechTtsRetryCount = [int]$script:retryCount.Value
    $script:guiDraft.speechTtsRetryDelayMilliseconds = [int]$script:retryDelay.Value
    $script:guiDraft.speechWorkerIdleSeconds = [int]$script:workerIdle.Value
    $script:guiDraft.forwardToNativeHelper = $script:forwardHelper.Checked
    foreach ($kind in @('edgeTtsPython', 'edgeTtsPlayer', 'nativeHelper')) {
        $row = $script:pathControls[$kind]
        $script:guiDraft.$kind = if ($row.Auto.Checked) { '' } else { $row.TextBox.Text.Trim() }
    }

    foreach ($channel in @(
        [pscustomobject]@{ Name = 'sound'; Property = 'soundEvents' },
        [pscustomobject]@{ Name = 'status'; Property = 'speechEvents' },
        [pscustomobject]@{ Name = 'response'; Property = 'speechResponseEvents' }
    )) {
        $values = [System.Collections.Generic.List[string]]::new()
        foreach ($eventName in $script:events) {
            if ($script:eventControls["$eventName|$($channel.Name)"].Checked) {
                [void]$values.Add($eventName)
            }
        }
        $script:guiDraft.$($channel.Property) = $values.ToArray()
    }
    foreach ($eventName in $script:events) {
        $enabled = $false
        foreach ($channel in @('sound', 'status', 'response')) {
            if ($script:eventControls["$eventName|$channel"].Checked) { $enabled = $true }
        }
        Set-PropertyValue -Object $script:guiDraft.eventSwitches -Name $eventName -Value $enabled
    }
    foreach ($kind in $script:needsInputKinds) {
        Set-PropertyValue -Object $script:guiDraft.needsInputKinds -Name $kind -Value $script:kindControls[$kind].Checked
    }
    $script:guiDraft.settingsSchemaVersion = 2
}

function Validate-Draft {
    Sync-ControlsToDraft
    $errors = [System.Collections.Generic.List[string]]::new()
    if ([int]$script:guiDraft.speechMaxCharacters -lt 0 -or [int]$script:guiDraft.speechMaxCharacters -gt 200000) {
        [void]$errors.Add('Maximum response length must be between 0 and 200000.')
    }
    if ([int]$script:guiDraft.speechChunkCharacters -lt 1 -or [int]$script:guiDraft.speechChunkCharacters -gt 10000) {
        [void]$errors.Add('Speech chunk length must be between 1 and 10000.')
    }
    if ([int]$script:guiDraft.speechTtsTimeoutSeconds -lt 1 -or [int]$script:guiDraft.speechTtsTimeoutSeconds -gt 300) {
        [void]$errors.Add('Chunk timeout must be between 1 and 300 seconds.')
    }
    if ([int]$script:guiDraft.speechTtsRetryCount -lt 0 -or [int]$script:guiDraft.speechTtsRetryCount -gt 5) {
        [void]$errors.Add('Retry count must be between 0 and 5.')
    }
    if ([int]$script:guiDraft.speechTtsRetryDelayMilliseconds -lt 0 -or [int]$script:guiDraft.speechTtsRetryDelayMilliseconds -gt 60000) {
        [void]$errors.Add('Retry delay must be between 0 and 60000 milliseconds.')
    }
    if ([int]$script:guiDraft.speechWorkerIdleSeconds -lt 1 -or [int]$script:guiDraft.speechWorkerIdleSeconds -gt 60) {
        [void]$errors.Add('Worker idle time must be between 1 and 60 seconds.')
    }
    if ([int]$script:guiDraft.speechVolume -lt 0 -or [int]$script:guiDraft.speechVolume -gt 100) {
        [void]$errors.Add('Local volume must be between 0 and 100.')
    }
    if ([int]$script:guiDraft.speechRate -lt -10 -or [int]$script:guiDraft.speechRate -gt 10) {
        [void]$errors.Add('Local rate must be between -10 and 10.')
    }
    if ([string]$script:guiDraft.speechEngine -notin @('edge', 'system')) {
        [void]$errors.Add('Speech engine is invalid.')
    }
    if ([string]::IsNullOrWhiteSpace([string]$script:guiDraft.edgeTtsVoice)) {
        [void]$errors.Add('Online voice cannot be empty.')
    }
    if ([string]$script:guiDraft.speechEngine -eq 'edge' -and [bool]$script:guiDraft.speech) {
        $python = Get-EffectivePathForDraft -Kind 'edgeTtsPython' -Configured ([string]$script:guiDraft.edgeTtsPython)
        $player = Get-EffectivePathForDraft -Kind 'edgeTtsPlayer' -Configured ([string]$script:guiDraft.edgeTtsPlayer)
        if ([string]::IsNullOrWhiteSpace($python) -or -not (Test-Path -LiteralPath $python -PathType Leaf)) {
            [void]$errors.Add('Python was not found. Choose a Python executable or install Python.')
        }
        if (-not [string]::IsNullOrWhiteSpace($python) -and (Test-Path -LiteralPath $python -PathType Leaf)) {
            & $python -c 'import edge_tts' 1>$null 2>$null
            if ($LASTEXITCODE -ne 0) {
                [void]$errors.Add('The edge-tts Python package was not found. Install it before using Edge online speech.')
            }
        }
        if ([string]::IsNullOrWhiteSpace($player) -or -not (Test-Path -LiteralPath $player -PathType Leaf)) {
            [void]$errors.Add('ffplay was not found. Choose ffplay.exe or install FFmpeg.')
        }
        if (-not (Test-Path -LiteralPath $ttsScript -PathType Leaf)) {
            [void]$errors.Add('The Edge TTS helper script is missing from the installed runtime.')
        }
    }
    return $errors.ToArray()
}

function Get-SettingsStamp {
    if (-not (Test-Path -LiteralPath $settingsPath -PathType Leaf)) { return $null }
    return (Get-Item -LiteralPath $settingsPath).LastWriteTimeUtc
}

function Save-Draft {
    $errors = Validate-Draft
    if ($errors.Count -gt 0) {
        [void][System.Windows.Forms.MessageBox]::Show(($errors -join [Environment]::NewLine), (Get-Text 'ValidationTitle'), [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning)
        return $false
    }

    $currentStamp = Get-SettingsStamp
    $settingsChangedExternally = ($null -eq $script:loadedStamp -and $null -ne $currentStamp) -or ($null -ne $script:loadedStamp -and $currentStamp -ne $script:loadedStamp)
    if ($settingsChangedExternally) {
        $choice = [System.Windows.Forms.MessageBox]::Show((Get-Text 'ConflictText'), (Get-Text 'ConflictTitle'), [System.Windows.Forms.MessageBoxButtons]::YesNoCancel, [System.Windows.Forms.MessageBoxIcon]::Warning)
        if ($choice -eq [System.Windows.Forms.DialogResult]::No) {
            try {
                $script:guiDraft = Get-SettingsDraft
                $script:loadedStamp = Get-SettingsStamp
                Update-ControlsFromDraft
                $script:guiDirty = $false
                $script:statusLabel.Text = Get-Text 'Ready'
            } catch {
                [void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message, (Get-Text 'SaveErrorTitle'), [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
            }
            return $false
        }
        if ($choice -eq [System.Windows.Forms.DialogResult]::Cancel) {
            return $false
        }
    }

    $backupPath = $null
    $tempPath = Join-Path (Split-Path -Parent $settingsPath) ('.settings-' + [guid]::NewGuid().ToString('N') + '.tmp')
    try {
        New-Item -ItemType Directory -Path (Split-Path -Parent $settingsPath) -Force | Out-Null
        if (Test-Path -LiteralPath $settingsPath -PathType Leaf) {
            $backupPath = "$settingsPath.backup-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
            Copy-Item -LiteralPath $settingsPath -Destination $backupPath -Force
        }
        $json = $script:guiDraft | ConvertTo-Json -Depth 20
        [System.IO.File]::WriteAllText($tempPath, $json + [Environment]::NewLine, [System.Text.UTF8Encoding]::new($false))
        Move-Item -LiteralPath $tempPath -Destination $settingsPath -Force
        $script:loadedStamp = Get-SettingsStamp
        $script:guiDirty = $false
        $script:statusLabel.Text = Get-Text 'Saved'
        $script:statusLabel.ForeColor = $script:colors.Accent
        return $true
    } catch {
        Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue
        $message = $_.Exception.Message
        if ($backupPath) { $message += [Environment]::NewLine + "Backup: $backupPath" }
        [void][System.Windows.Forms.MessageBox]::Show($message, (Get-Text 'SaveErrorTitle'), [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
        return $false
    }
}

function Restore-Defaults {
    $choice = [System.Windows.Forms.MessageBox]::Show((Get-Text 'ResetText'), (Get-Text 'ResetTitle'), [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
    if ($choice -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    $script:guiDraft = New-DefaultSettings
    Update-ControlsFromDraft
    $script:guiDirty = $true
    $script:statusLabel.Text = Get-Text 'RestoreQueued'
    $script:statusLabel.ForeColor = $script:colors.Warning
}

function Cleanup-Backups {
    $settingsDirectory = Split-Path -Parent $settingsPath
    $backupFiles = @(
        Get-ChildItem -LiteralPath $settingsDirectory -Filter 'settings.json.backup-*' -File -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTimeUtc
    )
    if ($backupFiles.Count -le 1) {
        [void][System.Windows.Forms.MessageBox]::Show((Get-Text 'CleanupNone'), (Get-Text 'CleanupBackups'), [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
        return
    }

    $choice = [System.Windows.Forms.MessageBox]::Show((Get-Text 'CleanupText'), (Get-Text 'CleanupBackups'), [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
    if ($choice -ne [System.Windows.Forms.DialogResult]::Yes) { return }

    try {
        foreach ($backup in $backupFiles[0..($backupFiles.Count - 2)]) {
            Remove-Item -LiteralPath $backup.FullName -Force -ErrorAction Stop
        }
        $script:statusLabel.Text = Get-Text 'CleanupDone'
        $script:statusLabel.ForeColor = $script:colors.Accent
    } catch {
        [void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message, (Get-Text 'CleanupBackups'), [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
    }
}

function Test-OnlineVoice {
    Sync-ControlsToDraft
    $privacyChoice = [System.Windows.Forms.MessageBox]::Show((Get-Text 'TestConfirm') + [Environment]::NewLine + [Environment]::NewLine + (Get-Text 'PrivacyText'), (Get-Text 'Privacy'), [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Information)
    if ($privacyChoice -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    $python = Get-EffectivePathForDraft -Kind 'edgeTtsPython' -Configured ([string]$script:guiDraft.edgeTtsPython)
    $player = Get-EffectivePathForDraft -Kind 'edgeTtsPlayer' -Configured ([string]$script:guiDraft.edgeTtsPlayer)
    if ([string]::IsNullOrWhiteSpace($python) -or [string]::IsNullOrWhiteSpace($player) -or -not (Test-Path -LiteralPath $ttsScript -PathType Leaf)) {
        [void][System.Windows.Forms.MessageBox]::Show((Get-Text 'DependencyError'), (Get-Text 'ValidationTitle'), [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning)
        return
    }
    $tempAudio = Join-Path ([System.IO.Path]::GetTempPath()) ('codex-gui-test-' + [guid]::NewGuid().ToString('N') + '.mp3')
    try {
        $ttsArgs = @($ttsScript, '--voice', [string]$script:guiDraft.edgeTtsVoice, '--output', $tempAudio, '--rate', [string]$script:guiDraft.edgeTtsRate, '--volume', [string]$script:guiDraft.edgeTtsVolume, '--pitch', [string]$script:guiDraft.edgeTtsPitch)
        $testText = Get-Text 'TestPhrase'
        $testText | & $python @ttsArgs 1>$null 2>$null
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $tempAudio -PathType Leaf)) {
            throw (Get-Text 'DependencyError')
        }
        Start-Process -FilePath $player -ArgumentList @('-nodisp', '-autoexit', '-loglevel', 'quiet', $tempAudio) -WindowStyle Hidden -Wait | Out-Null
        [void][System.Windows.Forms.MessageBox]::Show((Get-Text 'TestDone'), (Get-Text 'Test'), [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
    } catch {
        [void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message, (Get-Text 'Test'), [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
    } finally {
        Remove-Item -LiteralPath $tempAudio -Force -ErrorAction SilentlyContinue
    }
}

$script:guiDraft = Get-SettingsDraft
$script:loadedStamp = Get-SettingsStamp
$script:currentLanguage = Get-UiLanguage -Preference ([string]$script:guiDraft.uiLanguage)

if ($SelfTest) {
    $requiredProperties = @('settingsSchemaVersion', 'uiLanguage', 'speechInterruptHotkey', 'speechChunkCharacters', 'speechTtsTimeoutSeconds', 'eventSwitches', 'needsInputKinds', 'subagentChannels')
    foreach ($propertyName in $requiredProperties) {
        if (-not $script:guiDraft.PSObject.Properties[$propertyName]) {
            throw "Settings migration did not add $propertyName."
        }
    }
    if ([bool]$script:guiDraft.subagentChannels.sound -or [bool]$script:guiDraft.subagentChannels.statusSpeech -or [bool]$script:guiDraft.subagentChannels.responseSpeech) {
        throw 'Settings migration must default all subagent channels to disabled.'
    }
    $unknownPreserved = [bool]$script:guiDraft.PSObject.Properties['guiMigrationTestValue']
    Write-Output ('GUI settings self-test passed; schema={0}; unknownPreserved={1}; chunk={2}' -f $script:guiDraft.settingsSchemaVersion, $unknownPreserved, $script:guiDraft.speechChunkCharacters)
    exit 0
}

if ($ValidateOnly) {
    $errors = @()
    if (-not (Test-Path -LiteralPath $templatePath -PathType Leaf)) {
        $errors += 'settings.template.json is missing.'
    } else {
        Get-Content -LiteralPath $templatePath -Raw | ConvertFrom-Json | Out-Null
    }
    if ($errors.Count -gt 0) { throw ($errors -join [Environment]::NewLine) }
    Write-Output 'GUI settings model validation passed.'
    exit 0
}

$script:form = [System.Windows.Forms.Form]::new()
$script:form.Text = Get-Text 'WindowTitle'
$script:form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
$script:form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::None
$script:form.ControlBox = $false
$script:form.ClientSize = [System.Drawing.Size]::new(1120, 780)
$script:form.MinimumSize = [System.Drawing.Size]::new(980, 700)
$script:form.MaximizeBox = $false
$script:form.WindowState = [System.Windows.Forms.FormWindowState]::Normal
$script:form.BackColor = [System.Drawing.Color]::FromArgb(214, 218, 225)
$script:form.ForeColor = $script:colors.Text
$script:form.Font = [System.Drawing.Font]::new('Segoe UI', 6)
$script:form.KeyPreview = $true

$header = [System.Windows.Forms.Panel]::new()
$header.Dock = [System.Windows.Forms.DockStyle]::Top
$header.Height = 188
$header.Padding = [System.Windows.Forms.Padding]::new(40, 20, 40, 12)
$header.BackColor = $script:colors.Background

$headerTitle = New-LabelControl -Width 650 -Height 36
$headerTitle.Location = [System.Drawing.Point]::new(40, 24)
$headerTitle.Font = [System.Drawing.Font]::new('Segoe UI Semibold', 12)
$headerTitle.ForeColor = $script:colors.Text
Register-LocalizedControl -Control $headerTitle -Key 'HeaderTitle'
[void]$header.Controls.Add($headerTitle)

$headerSubtitle = New-LabelControl -Width 700 -Height 22
$headerSubtitle.Location = [System.Drawing.Point]::new(40, 70)
$headerSubtitle.Font = [System.Drawing.Font]::new('Segoe UI', 6)
$headerSubtitle.ForeColor = $script:colors.Muted
Register-LocalizedControl -Control $headerSubtitle -Key 'HeaderSubtitle'
[void]$header.Controls.Add($headerSubtitle)

$languageLabel = New-LabelControl -Width 180 -Height 22
$languageLabel.Location = [System.Drawing.Point]::new(900, 32)
$languageLabel.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
$languageLabel.ForeColor = $script:colors.Muted
$languageLabel.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right
Register-LocalizedControl -Control $languageLabel -Key 'Language'
[void]$header.Controls.Add($languageLabel)

$script:languageCombo = New-ComboControl
$script:languageCombo.Width = 150
$script:languageCombo.Height = 24
$script:languageCombo.Location = [System.Drawing.Point]::new(900, 32)
$script:languageCombo.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right
$script:languageCombo.BackColor = $script:colors.Background
$script:languageCombo.ForeColor = $script:colors.Muted
$script:languageCombo.DrawMode = [System.Windows.Forms.DrawMode]::OwnerDrawFixed
$script:languageCombo.ItemHeight = 20
$script:languageCombo.Add_DrawItem({
    param($sender, $eventArgs)
    if ($eventArgs.Index -lt 0) { return }
    $eventArgs.DrawBackground()
    $displayText = if ($eventArgs.Index -eq $sender.SelectedIndex) { '中文 / English' } else { [string]$sender.Items[$eventArgs.Index] }
    [System.Windows.Forms.TextRenderer]::DrawText($eventArgs.Graphics, $displayText, $sender.Font, $eventArgs.Bounds, $script:colors.Muted, [System.Windows.Forms.TextFormatFlags]::VerticalCenter -bor [System.Windows.Forms.TextFormatFlags]::NoPrefix)
})
$script:languageCombo.Visible = $false
$languageLabel.Cursor = [System.Windows.Forms.Cursors]::Hand
$languageLabel.Add_Click({
    $script:languageCombo.Visible = $true
    $script:languageCombo.BringToFront()
    $script:languageCombo.DroppedDown = $true
})
$script:languageCombo.Add_DropDownClosed({ $script:languageCombo.Visible = $false })
$script:languageCombo.Items.Add((Get-Text 'LanguageAuto')) | Out-Null
$script:languageCombo.Items.Add((Get-Text 'LanguageChinese')) | Out-Null
$script:languageCombo.Items.Add((Get-Text 'LanguageEnglish')) | Out-Null
[void]$header.Controls.Add($script:languageCombo)

$navigation = [System.Windows.Forms.FlowLayoutPanel]::new()
$navigation.Location = [System.Drawing.Point]::new(40, 128)
$navigation.Width = 230
$navigation.Height = 38
$navigation.FlowDirection = [System.Windows.Forms.FlowDirection]::LeftToRight
$navigation.WrapContents = $false
$navigation.BackColor = $script:colors.SurfaceSelected
$navigation.Padding = [System.Windows.Forms.Padding]::new(2, 0, 2, 0)
$navigation.Tag = 'Navigation'
$script:basicNavButton = New-SegmentedButton -Panel $navigation -TextKey 'BasicTab' -Width 110
$script:advancedNavButton = New-SegmentedButton -Panel $navigation -TextKey 'AdvancedTab' -Width 110
$script:basicNavButton.Height = 32
$script:advancedNavButton.Height = 32
$script:basicNavButton.Margin = [System.Windows.Forms.Padding]::new(2, 3, 2, 3)
$script:advancedNavButton.Margin = [System.Windows.Forms.Padding]::new(2, 3, 2, 3)
Set-AppleNavigationButtonStyle -Control $script:basicNavButton
Set-AppleNavigationButtonStyle -Control $script:advancedNavButton
$script:basicNavButton.Add_Click({ Set-ActivePage -Page 'basic' })
$script:advancedNavButton.Add_Click({ Set-ActivePage -Page 'advanced' })
[void]$header.Controls.Add($navigation)

$headerSeparator = [System.Windows.Forms.Panel]::new()
$headerSeparator.Location = [System.Drawing.Point]::new(40, 187)
$headerSeparator.Width = 1040
$headerSeparator.Height = 1
$headerSeparator.BackColor = $script:colors.Border
$headerSeparator.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
[void]$header.Controls.Add($headerSeparator)

$script:statusLabel = New-LabelControl -Width 650 -Height 30
$script:statusLabel.ForeColor = $script:colors.Muted

$footer = [System.Windows.Forms.Panel]::new()
$footer.Dock = [System.Windows.Forms.DockStyle]::Bottom
$footer.Height = 72
$footer.Padding = [System.Windows.Forms.Padding]::new(40, 0, 40, 0)
$footer.BackColor = $script:colors.Background
[void]$footer.Controls.Add($script:statusLabel)
$script:statusLabel.Location = [System.Drawing.Point]::new(40, 20)

$footerButtons = [System.Windows.Forms.FlowLayoutPanel]::new()
$footerButtons.Dock = [System.Windows.Forms.DockStyle]::Right
$footerButtons.Width = 780
$footerButtons.FlowDirection = [System.Windows.Forms.FlowDirection]::RightToLeft
$footerButtons.WrapContents = $false
$footerButtons.BackColor = $script:colors.Background
[void]$footer.Controls.Add($footerButtons)

$contentPanel = [System.Windows.Forms.Panel]::new()
$contentPanel.Dock = [System.Windows.Forms.DockStyle]::Fill
$contentPanel.Padding = [System.Windows.Forms.Padding]::new(40, 16, 40, 0)
$contentPanel.BackColor = $script:colors.Background
$contentPanel.Tag = 'Page'

$script:basicTab = [System.Windows.Forms.Panel]::new()
$script:basicTab.Dock = [System.Windows.Forms.DockStyle]::Fill
$script:basicTab.BackColor = $script:colors.Background
$script:basicTab.Padding = [System.Windows.Forms.Padding]::new(0)
$script:basicTab.Tag = 'Page'

$script:advancedTab = [System.Windows.Forms.Panel]::new()
$script:advancedTab.Dock = [System.Windows.Forms.DockStyle]::Fill
$script:advancedTab.BackColor = $script:colors.Background
$script:advancedTab.Padding = [System.Windows.Forms.Padding]::new(0)
$script:advancedTab.Tag = 'Page'

$basicFlow = [System.Windows.Forms.Panel]::new()
$basicFlow.Dock = [System.Windows.Forms.DockStyle]::Fill
$basicFlow.AutoScroll = $true
$basicFlow.Padding = [System.Windows.Forms.Padding]::new(0)
$basicFlow.BackColor = $script:colors.Background
$basicFlow.Tag = 'Page'

$basicGrid = [System.Windows.Forms.TableLayoutPanel]::new()
$basicGrid.Width = 1040
$basicGrid.Height = 408
$basicGrid.AutoSize = $false
$basicGrid.ColumnCount = 2
$basicGrid.RowCount = 1
$basicGrid.Margin = [System.Windows.Forms.Padding]::new(0)
$basicGrid.Padding = [System.Windows.Forms.Padding]::new(0)
$basicGrid.BackColor = $script:colors.Background
$basicGrid.Tag = 'Page'
$basicGrid.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left
$basicGrid.GrowStyle = [System.Windows.Forms.TableLayoutPanelGrowStyle]::FixedSize
[void]$basicGrid.ColumnStyles.Add([System.Windows.Forms.ColumnStyle]::new([System.Windows.Forms.SizeType]::Percent, 46.15))
[void]$basicGrid.ColumnStyles.Add([System.Windows.Forms.ColumnStyle]::new([System.Windows.Forms.SizeType]::Percent, 53.85))
[void]$basicGrid.RowStyles.Add([System.Windows.Forms.RowStyle]::new([System.Windows.Forms.SizeType]::Percent, 100))

$basicLeftColumn = [System.Windows.Forms.FlowLayoutPanel]::new()
$basicLeftColumn.Dock = [System.Windows.Forms.DockStyle]::Fill
$basicLeftColumn.FlowDirection = [System.Windows.Forms.FlowDirection]::TopDown
$basicLeftColumn.WrapContents = $false
$basicLeftColumn.AutoScroll = $false
$basicLeftColumn.Margin = [System.Windows.Forms.Padding]::new(0)
$basicLeftColumn.Padding = [System.Windows.Forms.Padding]::new(0)
$basicLeftColumn.BackColor = $script:colors.Background
$basicLeftColumn.Tag = 'Page'

$basicRightColumn = [System.Windows.Forms.Panel]::new()
$basicRightColumn.Dock = [System.Windows.Forms.DockStyle]::Fill
$basicRightColumn.Margin = [System.Windows.Forms.Padding]::new(0)
$basicRightColumn.Padding = [System.Windows.Forms.Padding]::new(24, 0, 0, 0)
$basicRightColumn.BackColor = $script:colors.Background
$basicRightColumn.Tag = 'Page'

$basicSection = New-Section -Width 480 -TextKey 'CoreSettings'
$basicSection.AutoSize = $false
$basicSection.Height = 220
$basicSummary = New-LabelControl -Width 430 -Height 22
$basicSummary.Location = [System.Drawing.Point]::new(24, 42)
$basicSummary.ForeColor = $script:colors.Muted
$basicSummary.Font = [System.Drawing.Font]::new('Segoe UI', 5.5)
Register-LocalizedControl -Control $basicSummary -Key 'CoreSettingsSummary'
[void]$basicSection.Controls.Add($basicSummary)

$script:speechCheck = New-CheckBoxControl
Set-AppleToggleStyle -Control $script:speechCheck
$script:speechCheck.Location = [System.Drawing.Point]::new(400, 78)
$script:speechCheck.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right
$speechTitle = New-LabelControl -Width 250 -Height 24
$speechTitle.Location = [System.Drawing.Point]::new(24, 78)
$speechTitle.Font = [System.Drawing.Font]::new('Segoe UI Semibold', 6)
Register-LocalizedControl -Control $speechTitle -Key 'SpeechToggle'
$script:speechStateLabel = New-LabelControl -Width 220 -Height 20
$script:speechStateLabel.Location = [System.Drawing.Point]::new(24, 104)
$script:speechStateLabel.Font = [System.Drawing.Font]::new('Segoe UI', 5.5)
[void]$basicSection.Controls.Add($speechTitle)
[void]$basicSection.Controls.Add($script:speechStateLabel)
[void]$basicSection.Controls.Add($script:speechCheck)

$script:responseCheck = New-CheckBoxControl
Set-AppleToggleStyle -Control $script:responseCheck
$script:responseCheck.Location = [System.Drawing.Point]::new(400, 132)
$script:responseCheck.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right
$responseTitle = New-LabelControl -Width 250 -Height 24
$responseTitle.Location = [System.Drawing.Point]::new(24, 132)
$responseTitle.Font = [System.Drawing.Font]::new('Segoe UI Semibold', 6)
Register-LocalizedControl -Control $responseTitle -Key 'ResponseToggle'
$script:responseStateLabel = New-LabelControl -Width 220 -Height 20
$script:responseStateLabel.Location = [System.Drawing.Point]::new(24, 158)
$script:responseStateLabel.Font = [System.Drawing.Font]::new('Segoe UI', 5.5)
[void]$basicSection.Controls.Add($responseTitle)
[void]$basicSection.Controls.Add($script:responseStateLabel)
[void]$basicSection.Controls.Add($script:responseCheck)

$voiceLabel = New-LabelControl -Width 170 -Height 24
$voiceLabel.Location = [System.Drawing.Point]::new(24, 158)
Register-LocalizedControl -Control $voiceLabel -Key 'Voice'
$script:voiceCombo = New-ComboControl
$script:voiceCombo.Width = 220
$script:voiceCombo.Height = 28
$script:voiceCombo.Location = [System.Drawing.Point]::new(238, 154)
$script:voiceCombo.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
$script:voiceCombo.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$script:voiceCombo.DrawMode = [System.Windows.Forms.DrawMode]::OwnerDrawFixed
$script:voiceCombo.ItemHeight = 22
$script:voiceCombo.BackColor = $script:colors.Background
$script:voiceCombo.ForeColor = $script:colors.Accent
$script:voiceCombo.Items.Add('zh-CN-XiaoxiaoNeural') | Out-Null
$script:voiceCombo.Items.Add('zh-CN-XiaoyiNeural') | Out-Null
$script:voiceCombo.Items.Add('zh-CN-YunjianNeural') | Out-Null
$script:voiceCombo.Items.Add('zh-CN-YunxiNeural') | Out-Null
$script:voiceCombo.Items.Add('zh-CN-YunxiaNeural') | Out-Null
$script:voiceCombo.Items.Add('zh-CN-YunyangNeural') | Out-Null
$script:voiceCombo.Add_DrawItem({
    param($sender, $eventArgs)
    if ($eventArgs.Index -lt 0) { return }
    $eventArgs.DrawBackground()
    $voiceName = [string]$sender.Items[$eventArgs.Index]
    $displayName = switch -Regex ($voiceName) {
        'XiaoxiaoNeural' { 'Xiaoxiao Neural'; break }
        'XiaoyiNeural' { 'Xiaoyi Neural'; break }
        'YunjianNeural' { 'Yunjian Neural'; break }
        'YunxiNeural' { 'Yunxi Neural'; break }
        'YunxiaNeural' { 'Yunxia Neural'; break }
        default { $voiceName }
    }
    [System.Windows.Forms.TextRenderer]::DrawText($eventArgs.Graphics, $displayName, $sender.Font, $eventArgs.Bounds, $script:colors.Accent, [System.Windows.Forms.TextFormatFlags]::VerticalCenter -bor [System.Windows.Forms.TextFormatFlags]::NoPrefix)
})
$script:voiceCombo.Visible = $false
$script:voiceSummaryLabel = New-LabelControl -Width 190 -Height 24
$script:voiceSummaryLabel.Location = [System.Drawing.Point]::new(238, 158)
$script:voiceSummaryLabel.ForeColor = $script:colors.Accent
$script:voiceSummaryLabel.Font = [System.Drawing.Font]::new('Segoe UI', 5.5)
$script:voiceSummaryLabel.Cursor = [System.Windows.Forms.Cursors]::Hand
$script:voiceSummaryLabel.Add_Click({
    $script:voiceCombo.Visible = $true
    $script:voiceCombo.BringToFront()
    $script:voiceCombo.DroppedDown = $true
})
$script:voiceCombo.Add_DropDownClosed({ $script:voiceCombo.Visible = $false; Update-BasicSummaries })
[void]$basicSection.Controls.Add($voiceLabel)
[void]$basicSection.Controls.Add($script:voiceCombo)
[void]$basicSection.Controls.Add($script:voiceSummaryLabel)

$audioLabel = New-LabelControl -Width 170 -Height 24
$audioLabel.Location = [System.Drawing.Point]::new(24, 246)
Register-LocalizedControl -Control $audioLabel -Key 'AudioTiming'
$script:audioModeCombo = New-ComboControl
$script:audioModeCombo.Width = 240
$script:audioModeCombo.Height = 28
$script:audioModeCombo.Location = [System.Drawing.Point]::new(208, 242)
$script:audioModeCombo.Tag = @('always', 'background-only', 'foreground-only')
[void]$basicSection.Controls.Add($audioLabel)
[void]$basicSection.Controls.Add($script:audioModeCombo)
[void]$basicLeftColumn.Controls.Add($basicSection)
[void]$basicSection.Controls.Remove($responseTitle)
[void]$basicSection.Controls.Remove($script:responseStateLabel)
[void]$basicSection.Controls.Remove($script:responseCheck)
[void]$basicSection.Controls.Remove($audioLabel)
[void]$basicSection.Controls.Remove($script:audioModeCombo)

$chunkSection = New-Section -Width 480 -TextKey 'ChunkSection'
$chunkSection.AutoSize = $false
$chunkSection.Height = 168
$maxLabel = New-LabelControl -Width 200 -Height 24
$maxLabel.Location = [System.Drawing.Point]::new(24, 68)
Register-LocalizedControl -Control $maxLabel -Key 'MaxCharacters'
$script:maxCharacters = New-NumericControl -Minimum 0 -Maximum 200000 -Width 140
$script:maxCharacters.Location = [System.Drawing.Point]::new(286, 64)
$script:maxCharacters.Visible = $false
$maxValueHint = New-LabelControl -Width 150 -Height 20
$maxValueHint.Location = [System.Drawing.Point]::new(16, 78)
$maxValueHint.ForeColor = $script:colors.Muted
$maxValueHint.Font = [System.Drawing.Font]::new('Segoe UI', 8.5)
Register-LocalizedControl -Control $maxValueHint -Key 'MaxCharactersHelp'
$maxValueHint.Visible = $false
$maxSummaryLabel = New-LabelControl -Width 180 -Height 24
$maxSummaryLabel.Location = [System.Drawing.Point]::new(250, 68)
$maxSummaryLabel.ForeColor = $script:colors.Muted
$maxSummaryLabel.Font = [System.Drawing.Font]::new('Segoe UI', 5.5)
$maxSummaryLabel.Text = '最大回复长度'
$maxSummaryLabel.Cursor = [System.Windows.Forms.Cursors]::Hand
$maxSummaryLabel.Add_Click({ $script:maxCharacters.Visible = $true; $script:maxCharacters.BringToFront() })
[void]$chunkSection.Controls.Add($maxSummaryLabel)
$chunkLabel = New-LabelControl -Width 150 -Height 24
$chunkLabel.Location = [System.Drawing.Point]::new(24, 112)
Register-LocalizedControl -Control $chunkLabel -Key 'ChunkSize'
$chunkFlow = [System.Windows.Forms.FlowLayoutPanel]::new()
$chunkFlow.Width = 300
$chunkFlow.Height = 32
$chunkFlow.Location = [System.Drawing.Point]::new(170, 108)
$chunkFlow.Visible = $false
$chunkFlow.AutoSize = $false
$chunkFlow.WrapContents = $false
$chunkFlow.BackColor = [System.Drawing.Color]::Transparent
$script:chunkPresetCombo = New-ComboControl
$script:chunkPresetCombo.Width = 160
$script:chunkCustom = New-NumericControl -Minimum 1 -Maximum 10000 -Width 120
[void]$chunkFlow.Controls.Add($script:chunkPresetCombo)
[void]$chunkFlow.Controls.Add($script:chunkCustom)
$chunkHelp = New-LabelControl -Width 440 -Height 22
$chunkHelp.Location = [System.Drawing.Point]::new(16, 142)
$chunkHelp.ForeColor = $script:colors.Muted
$chunkHelp.Font = [System.Drawing.Font]::new('Segoe UI', 8.5)
Register-LocalizedControl -Control $chunkHelp -Key 'ChunkSizeHelp'
$chunkHelp.Visible = $false
$chunkSummaryLabel = New-LabelControl -Width 180 -Height 24
$chunkSummaryLabel.Location = [System.Drawing.Point]::new(250, 108)
$chunkSummaryLabel.ForeColor = $script:colors.Accent
$chunkSummaryLabel.Font = [System.Drawing.Font]::new('Segoe UI', 5.5)
$chunkSummaryLabel.Cursor = [System.Windows.Forms.Cursors]::Hand
$chunkSummaryLabel.Add_Click({ $chunkFlow.Visible = $true; $chunkFlow.BringToFront() })
[void]$chunkSection.Controls.Add($chunkSummaryLabel)
[void]$chunkSection.Controls.Add($maxLabel)
[void]$chunkSection.Controls.Add($script:maxCharacters)
[void]$chunkSection.Controls.Add($maxValueHint)
[void]$chunkSection.Controls.Add($chunkLabel)
[void]$chunkSection.Controls.Add($chunkFlow)
[void]$chunkSection.Controls.Add($chunkHelp)
[void]$basicLeftColumn.Controls.Add($chunkSection)

$eventSection = New-Section -Width 536 -TextKey 'EventMatrix'
$eventSection.AutoSize = $false
$eventSection.Height = 326
$eventHelp = New-LabelControl -Width 476 -Height 22
$eventHelp.Location = [System.Drawing.Point]::new(24, 42)
$eventHelp.ForeColor = $script:colors.Muted
$eventHelp.Font = [System.Drawing.Font]::new('Segoe UI', 5.5)
Register-LocalizedControl -Control $eventHelp -Key 'EventMatrixSummary'
$eventTable = [System.Windows.Forms.TableLayoutPanel]::new()
$eventTable.Width = 504
$eventTable.Height = 226
$eventTable.AutoSize = $false
$eventTable.Margin = [System.Windows.Forms.Padding]::new(0)
$eventTable.CellBorderStyle = [System.Windows.Forms.TableLayoutPanelCellBorderStyle]::None
$eventTable.ColumnCount = 4
$eventColumnPercents = @(38, 19, 21.5, 21.5)
foreach ($percent in $eventColumnPercents) {
    [void]$eventTable.ColumnStyles.Add([System.Windows.Forms.ColumnStyle]::new([System.Windows.Forms.SizeType]::Percent, $percent))
}
[void]$eventTable.RowStyles.Add([System.Windows.Forms.RowStyle]::new([System.Windows.Forms.SizeType]::Absolute, 30))
$eventHeaders = @(
    [pscustomobject]@{ Key = 'Event'; Column = 0 },
    [pscustomobject]@{ Key = 'Sound'; Column = 1 },
    [pscustomobject]@{ Key = 'StatusSpeech'; Column = 2 },
    [pscustomobject]@{ Key = 'ResponseSpeech'; Column = 3 }
)
foreach ($headerInfo in $eventHeaders) {
    $label = New-LabelControl -Width 120 -Height 28
    $label.Dock = [System.Windows.Forms.DockStyle]::Fill
    $label.ForeColor = $script:colors.Muted
    $label.Font = [System.Drawing.Font]::new('Segoe UI Semibold', 5.5)
    Register-LocalizedControl -Control $label -Key $headerInfo.Key
    [void]$eventTable.Controls.Add($label, $headerInfo.Column, 0)
}
$eventTable.RowCount = 1
foreach ($eventName in $script:events) {
    $row = $eventTable.RowCount
    $eventTable.RowCount++
    [void]$eventTable.RowStyles.Add([System.Windows.Forms.RowStyle]::new([System.Windows.Forms.SizeType]::Absolute, 39))
    $eventLabel = New-LabelControl -Width 120 -Height 38
    $eventLabel.Dock = [System.Windows.Forms.DockStyle]::Fill
    $script:eventLabelControls[$eventName] = $eventLabel
    [void]$eventTable.Controls.Add($eventLabel, 0, $row)
    foreach ($channel in @('sound', 'status', 'response')) {
        $check = New-CheckBoxControl
        $check.AutoSize = $false
        $check.Width = 60
        $check.Height = 36
        $check.Dock = [System.Windows.Forms.DockStyle]::Fill
        $check.AccessibleName = "$eventName $channel"
        Set-AppleEventCheckStyle -Control $check
        $script:eventControls["$eventName|$channel"] = $check
        [void]$eventTable.Controls.Add($check, (@('sound', 'status', 'response').IndexOf($channel) + 1), $row)
    }
}
$eventTable.Add_Paint({
    param($sender, $eventArgs)
    $pen = [System.Drawing.Pen]::new($script:colors.Border, 1)
    try {
        foreach ($y in @(30, 69, 108, 147, 186, 225)) {
            $eventArgs.Graphics.DrawLine($pen, 0, $y, $sender.ClientSize.Width, $y)
        }
    } finally {
        $pen.Dispose()
    }
})
$eventTable.Location = [System.Drawing.Point]::new(24, 70)
[void]$eventSection.Controls.Add($eventHelp)
[void]$eventSection.Controls.Add($eventTable)
[void]$basicRightColumn.Controls.Add($eventSection)
[void]$basicGrid.Controls.Add($basicLeftColumn, 0, 0)
[void]$basicGrid.Controls.Add($basicRightColumn, 1, 0)
[void]$basicFlow.Controls.Add($basicGrid)
$updateBasicLayout = {
    $availableWidth = [Math]::Max(760, $basicFlow.ClientSize.Width)
    $targetWidth = [Math]::Min(1040, $availableWidth)
    $basicGrid.Width = $targetWidth
    $basicGrid.Height = 408
    $basicGrid.Location = [System.Drawing.Point]::new([Math]::Max(0, [int](($basicFlow.ClientSize.Width - $targetWidth) / 2)), 0)
    $leftWidth = [Math]::Max(360, [int]($targetWidth * 0.4615))
    $rightWidth = [Math]::Max(360, $targetWidth - $leftWidth)
    $basicSection.Width = $leftWidth
    $chunkSection.Width = $leftWidth
    $eventCardWidth = [Math]::Max(360, $rightWidth - 24)
    $eventSection.Width = $eventCardWidth
    $eventSection.Location = [System.Drawing.Point]::new(24, 0)
    $speechCheck.Location = [System.Drawing.Point]::new([Math]::Max(260, $leftWidth - 80), 78)
    $responseCheck.Location = [System.Drawing.Point]::new([Math]::Max(260, $leftWidth - 80), 132)
    $voiceCombo.Width = [Math]::Max(190, $leftWidth - 260)
    $audioModeCombo.Width = $voiceCombo.Width
    $maxCharacters.Location = [System.Drawing.Point]::new([Math]::Max(210, $leftWidth - 194), 64)
    $chunkFlow.Width = [Math]::Max(270, $leftWidth - 186)
    $chunkFlow.Location = [System.Drawing.Point]::new([Math]::Max(150, $leftWidth - $chunkFlow.Width - 16), 108)
    $chunkHelp.Width = [Math]::Max(280, $leftWidth - 32)
    $eventTable.Width = [Math]::Max(320, $eventCardWidth - 32)
    $eventHelp.Width = $eventTable.Width
    $eventTable.PerformLayout()
    $basicGrid.PerformLayout()
}
$basicFlow.Add_Resize({ & $updateBasicLayout })
$script:speechCheck.Add_CheckedChanged({ Update-AppleToggleState -Control $script:speechCheck -StateLabel $script:speechStateLabel })
$script:responseCheck.Add_CheckedChanged({ Update-AppleToggleState -Control $script:responseCheck -StateLabel $script:responseStateLabel })
[void]$basicTab.Controls.Add($basicFlow)

$advancedFlow = [System.Windows.Forms.Panel]::new()
$advancedFlow.Dock = [System.Windows.Forms.DockStyle]::Fill
$advancedFlow.AutoScroll = $true
$advancedFlow.Padding = [System.Windows.Forms.Padding]::new(0)
$advancedFlow.BackColor = $script:colors.Background
$advancedFlow.Tag = 'Page'

$speechDetailsSection = New-Section -TextKey 'SpeechDetails'
$speechDetailsSection.AutoSize = $false
$speechDetailsSection.Height = 154
$speechDetailsHelp = New-LabelControl -Width 800 -Height 22
$speechDetailsHelp.Location = [System.Drawing.Point]::new(24, 42)
$speechDetailsHelp.ForeColor = $script:colors.Muted
$speechDetailsHelp.Font = [System.Drawing.Font]::new('Segoe UI', 5.5)
Register-LocalizedControl -Control $speechDetailsHelp -Key 'SpeechDetailsHelp'
[void]$speechDetailsSection.Controls.Add($speechDetailsHelp)
$responseTitle.Location = [System.Drawing.Point]::new(24, 72)
$responseTitle.Visible = $true
$script:responseStateLabel.Location = [System.Drawing.Point]::new(24, 96)
$script:responseStateLabel.Visible = $true
$script:responseCheck.Location = [System.Drawing.Point]::new(900, 70)
$script:responseCheck.Visible = $true
$audioLabel.Location = [System.Drawing.Point]::new(300, 72)
$audioLabel.Visible = $true
$script:audioModeCombo.Location = [System.Drawing.Point]::new(470, 68)
$script:audioModeCombo.Width = 360
$script:audioModeCombo.Visible = $true
[void]$speechDetailsSection.Controls.Add($responseTitle)
[void]$speechDetailsSection.Controls.Add($script:responseStateLabel)
[void]$speechDetailsSection.Controls.Add($script:responseCheck)
[void]$speechDetailsSection.Controls.Add($audioLabel)
[void]$speechDetailsSection.Controls.Add($script:audioModeCombo)
[void]$advancedFlow.Controls.Add($speechDetailsSection)

$pathSection = New-Section -TextKey 'Paths'
$pathTable = New-RowTable -Width 982

function New-PathRow {
    param([string]$Kind, [string]$LabelKey)
    $flow = [System.Windows.Forms.FlowLayoutPanel]::new()
    $flow.AutoSize = $true
    $flow.WrapContents = $false
    $flow.BackColor = $script:colors.Surface
    $textBox = [System.Windows.Forms.TextBox]::new()
    $textBox.Width = 390
    $textBox.Height = 28
    $auto = New-CheckBoxControl
    $auto.Width = 75
    $browse = [System.Windows.Forms.Button]::new()
    $browse.Width = 75
    $browse.Height = 28
    $reset = [System.Windows.Forms.Button]::new()
    $reset.Width = 90
    $reset.Height = 28
    $health = New-LabelControl -Width 320 -Height 28
    $health.Font = [System.Drawing.Font]::new('Cascadia Mono', 8.5)
    $health.ForeColor = $script:colors.Muted
    [void]$flow.Controls.Add($textBox)
    [void]$flow.Controls.Add($auto)
    [void]$flow.Controls.Add($browse)
    [void]$flow.Controls.Add($reset)
    $script:pathControls[$Kind] = [pscustomobject]@{ TextBox = $textBox; Auto = $auto; Browse = $browse; Reset = $reset; Health = $health }
    $auto.Add_CheckedChanged({ if ($script:handlersReady) { Update-PathControlState; Mark-Dirty } })
    $browse.Add_Click({
        $dialog = [System.Windows.Forms.OpenFileDialog]::new()
        $dialog.Filter = if ($Kind -eq 'edgeTtsPython') { 'Python executable|python.exe|All files|*.*' } elseif ($Kind -eq 'edgeTtsPlayer') { 'ffplay executable|ffplay.exe|All files|*.*' } else { 'Executable|*.exe|All files|*.*' }
        if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            $auto.Checked = $false
            $textBox.Text = $dialog.FileName
            Mark-Dirty
            Update-PathControlState
        }
    })
    $reset.Add_Click({
        $auto.Checked = $true
        Update-PathControlState
        Mark-Dirty
    })
    $script:localizedControls.Add([pscustomobject]@{ Control = $auto; Key = 'Auto' })
    $script:localizedControls.Add([pscustomobject]@{ Control = $browse; Key = 'Browse' })
    $script:localizedControls.Add([pscustomobject]@{ Control = $reset; Key = 'ResetAuto' })
    return $flow
}

$pathHelp = New-LabelControl -Width 800 -Height 34
$pathHelp.ForeColor = $script:colors.Muted
$pathHelp.Font = [System.Drawing.Font]::new('Segoe UI', 8.5)
Register-LocalizedControl -Control $pathHelp -Key 'PathsHelp'
[void]$pathSection.Controls.Add($pathHelp)
$pathHelp.Location = [System.Drawing.Point]::new(16, 46)
$pathSection.Padding = [System.Windows.Forms.Padding]::new(16, 70, 16, 16)

Add-Row -Table $pathTable -LabelKey 'Python' -Control (New-PathRow -Kind 'edgeTtsPython' -LabelKey 'Python')
Add-Row -Table $pathTable -LabelKey 'Ffplay' -Control (New-PathRow -Kind 'edgeTtsPlayer' -LabelKey 'Ffplay')
Add-Row -Table $pathTable -LabelKey 'NativeHelper' -Control (New-PathRow -Kind 'nativeHelper' -LabelKey 'NativeHelper')
$pathTable.Location = [System.Drawing.Point]::new(16, 82)
[void]$pathSection.Controls.Add($pathTable)
[void]$advancedFlow.Controls.Add($pathSection)

$engineSection = New-Section -TextKey 'Engine'
$engineTable = New-RowTable -Width 982
$script:engineCombo = New-ComboControl
[void]$script:engineCombo.Items.Add((Get-Text 'EdgeEngine'))
[void]$script:engineCombo.Items.Add((Get-Text 'SystemEngine'))
$script:edgeRate = [System.Windows.Forms.TextBox]::new(); $script:edgeRate.Width = 180
$script:edgeVolume = [System.Windows.Forms.TextBox]::new(); $script:edgeVolume.Width = 180
$script:edgePitch = [System.Windows.Forms.TextBox]::new(); $script:edgePitch.Width = 180
$script:systemRate = New-NumericControl -Minimum 0 -Maximum 20 -Width 140
$script:systemVolume = New-NumericControl -Minimum 0 -Maximum 100 -Width 140
$script:timeout = New-NumericControl -Minimum 1 -Maximum 300 -Width 140
$script:retryCount = New-NumericControl -Minimum 0 -Maximum 5 -Width 140
$script:retryDelay = New-NumericControl -Minimum 0 -Maximum 60000 -Width 160
$script:workerIdle = New-NumericControl -Minimum 1 -Maximum 60 -Width 140
$script:forwardHelper = New-CheckBoxControl
Add-Row -Table $engineTable -LabelKey 'Engine' -Control $script:engineCombo
Add-Row -Table $engineTable -LabelKey 'EdgeRate' -Control $script:edgeRate
Add-Row -Table $engineTable -LabelKey 'EdgeVolume' -Control $script:edgeVolume
Add-Row -Table $engineTable -LabelKey 'EdgePitch' -Control $script:edgePitch
Add-Row -Table $engineTable -LabelKey 'SystemRate' -Control $script:systemRate
Add-Row -Table $engineTable -LabelKey 'SystemVolume' -Control $script:systemVolume
Add-Row -Table $engineTable -LabelKey 'Timeout' -Control $script:timeout
Add-Row -Table $engineTable -LabelKey 'RetryCount' -Control $script:retryCount
Add-Row -Table $engineTable -LabelKey 'RetryDelay' -Control $script:retryDelay
Add-Row -Table $engineTable -LabelKey 'WorkerIdle' -Control $script:workerIdle
Add-Row -Table $engineTable -LabelKey 'NativeHelper' -Control $script:forwardHelper
$engineTable.Location = [System.Drawing.Point]::new(16, 48)
[void]$engineSection.Controls.Add($engineTable)
$engineHint = New-LabelControl -Width 800 -Height 32
$engineHint.ForeColor = $script:colors.Muted
$engineHint.Font = [System.Drawing.Font]::new('Segoe UI', 8.5)
Register-LocalizedControl -Control $engineHint -Key 'AdvancedHint'
[void]$engineSection.Controls.Add($engineHint)
$engineHint.Location = [System.Drawing.Point]::new(16, 438)
$engineSection.Padding = [System.Windows.Forms.Padding]::new(16, 64, 16, 48)
[void]$advancedFlow.Controls.Add($engineSection)

$kindSection = New-Section -TextKey 'NeedsKinds'
$kindTable = New-RowTable -Width 982
$kindHelp = New-LabelControl -Width 800 -Height 34
$kindHelp.ForeColor = $script:colors.Muted
$kindHelp.Font = [System.Drawing.Font]::new('Segoe UI', 8.5)
Register-LocalizedControl -Control $kindHelp -Key 'NeedsKindsHelp'
[void]$kindSection.Controls.Add($kindHelp)
$kindHelp.Location = [System.Drawing.Point]::new(16, 46)
$kindSection.Padding = [System.Windows.Forms.Padding]::new(16, 70, 16, 16)
foreach ($kind in $script:needsInputKinds) {
    $check = New-CheckBoxControl
    $script:kindControls[$kind] = $check
    $label = New-LabelControl -Width 210
    $script:localizedControls.Add([pscustomobject]@{ Control = $label; Key = $kind })
    $row = $kindTable.RowCount
    $kindTable.RowCount++
    [void]$kindTable.RowStyles.Add([System.Windows.Forms.RowStyle]::new([System.Windows.Forms.SizeType]::AutoSize))
    [void]$kindTable.Controls.Add($label, 0, $row)
    [void]$kindTable.Controls.Add($check, 1, $row)
}
$kindTable.Location = [System.Drawing.Point]::new(16, 82)
[void]$kindSection.Controls.Add($kindTable)
[void]$advancedFlow.Controls.Add($kindSection)
$updateAdvancedLayout = {
    $availableWidth = [Math]::Max(1014, $advancedFlow.ClientSize.Width - 24)
    $targetWidth = [Math]::Min(1040, $availableWidth)
    $x = [Math]::Max(12, [int](($advancedFlow.ClientSize.Width - $targetWidth) / 2))
    foreach ($section in @($speechDetailsSection, $pathSection, $engineSection, $kindSection)) {
        $section.Width = $targetWidth
        $title = @($section.Controls | Where-Object { [string]$_.Tag -eq 'SectionTitle' }) | Select-Object -First 1
        if ($title) { $title.Width = [Math]::Max(160, $targetWidth - 34) }
    }
    $pathTable.Width = [Math]::Max(982, $targetWidth - 32)
    $pathHelp.Width = [Math]::Max(800, $targetWidth - 32)
    $engineTable.Width = [Math]::Max(982, $targetWidth - 32)
    $engineHint.Width = [Math]::Max(800, $targetWidth - 32)
    $kindTable.Width = [Math]::Max(982, $targetWidth - 32)
    $kindHelp.Width = [Math]::Max(800, $targetWidth - 32)
    $speechDetailsSection.Width = $targetWidth
    $speechDetailsSection.Location = [System.Drawing.Point]::new($x, 12)
    $pathSection.Location = [System.Drawing.Point]::new($x, $speechDetailsSection.Bottom + 14)
    $engineSection.Location = [System.Drawing.Point]::new($x, $pathSection.Bottom + 14)
    $kindSection.Location = [System.Drawing.Point]::new($x, $engineSection.Bottom + 14)
    $advancedFlow.AutoScrollMinSize = [System.Drawing.Size]::new($targetWidth + 24, $kindSection.Bottom + 16)
    $advancedFlow.PerformLayout()
}
$advancedFlow.Add_Resize({ & $updateAdvancedLayout })
[void]$advancedTab.Controls.Add($advancedFlow)

$saveButton = Add-LocalizedButton -Panel $footerButtons -TextKey 'Save' -Action { [void](Save-Draft) } -Width 150
$restoreButton = Add-LocalizedButton -Panel $footerButtons -TextKey 'Restore' -Action { Restore-Defaults } -Width 140
$cleanupButton = Add-LocalizedButton -Panel $footerButtons -TextKey 'CleanupBackups' -Action { Cleanup-Backups } -Width 150
$testButton = Add-LocalizedButton -Panel $footerButtons -TextKey 'Test' -Action { Test-OnlineVoice } -Width 150
$closeButton = Add-LocalizedButton -Panel $footerButtons -TextKey 'Close' -Action { $script:form.Close() } -Width 100

foreach ($control in @(
    $script:speechCheck, $script:responseCheck, $script:audioModeCombo, $script:voiceCombo,
    $script:maxCharacters, $script:chunkPresetCombo, $script:chunkCustom, $script:engineCombo,
    $script:edgeRate, $script:edgeVolume, $script:edgePitch, $script:systemRate, $script:systemVolume,
    $script:timeout, $script:retryCount, $script:retryDelay, $script:workerIdle, $script:forwardHelper
)) {
    if ($control -is [System.Windows.Forms.CheckBox]) {
        $control.Add_CheckedChanged({ Mark-Dirty })
    } elseif ($control -is [System.Windows.Forms.ComboBox]) {
        $control.Add_SelectedIndexChanged({ Mark-Dirty })
        $control.Add_TextChanged({ Mark-Dirty })
    } elseif ($control -is [System.Windows.Forms.NumericUpDown]) {
        $control.Add_ValueChanged({ Mark-Dirty })
    } else {
        $control.Add_TextChanged({ Mark-Dirty })
    }
}
foreach ($control in $script:eventControls.Values) { $control.Add_CheckedChanged({ Mark-Dirty }) }
foreach ($control in $script:kindControls.Values) { $control.Add_CheckedChanged({ Mark-Dirty }) }
$script:languageCombo.Add_SelectedIndexChanged({
    if (-not $script:handlersReady -or $script:languageCombo.SelectedIndex -lt 0) { return }
    $values = @('auto', 'zh', 'en')
    $script:guiDraft.uiLanguage = $values[$script:languageCombo.SelectedIndex]
    $script:currentLanguage = Get-UiLanguage -Preference ([string]$script:guiDraft.uiLanguage)
    Update-Labels
    Update-AppleToggleState -Control $script:speechCheck -StateLabel $script:speechStateLabel
    Update-AppleToggleState -Control $script:responseCheck -StateLabel $script:responseStateLabel
    Update-BasicSummaries
    Mark-Dirty
})
$script:chunkPresetCombo.Add_SelectedIndexChanged({
    if (-not $script:handlersReady) { return }
    if ($script:chunkPresetCombo.SelectedIndex -ge 0 -and $script:chunkPresetCombo.SelectedIndex -lt 4) {
        $values = @(300, 600, 800, 1200)
        Set-NumericValue -Control $script:chunkCustom -Value $values[$script:chunkPresetCombo.SelectedIndex]
    }
    Update-BasicSummaries
    Mark-Dirty
})
foreach ($kind in @('edgeTtsPython', 'edgeTtsPlayer', 'nativeHelper')) {
    $script:pathControls[$kind].TextBox.Add_TextChanged({ Mark-Dirty; Update-PathControlState })
}

if (-not ('CodexNotifyWindowChrome' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class CodexNotifyWindowChrome
{
    [DllImport("user32.dll")]
    public static extern bool ReleaseCapture();

    [DllImport("user32.dll")]
    public static extern IntPtr SendMessage(IntPtr hWnd, int msg, IntPtr wParam, IntPtr lParam);
}
'@
}

$dragWindow = {
    param($sender, $eventArgs)
    if ($eventArgs.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
        [CodexNotifyWindowChrome]::ReleaseCapture() | Out-Null
        [CodexNotifyWindowChrome]::SendMessage($script:form.Handle, 0xA1, [IntPtr]2, [IntPtr]0) | Out-Null
    }
}
$updateHeaderLayout = {
    $width = [Math]::Max(1, $header.ClientSize.Width)
    $rightColumnLeft = [Math]::Max(280, $width - 220)
    $languageLabel.Left = $rightColumnLeft
    $script:languageCombo.Left = $rightColumnLeft
    $headerTitle.Width = [Math]::Max(280, $width - 300)
    $headerSubtitle.Width = [Math]::Max(280, $width - 300)
    $headerSeparator.Width = [Math]::Max(1, $width - 80)
}
$header.Add_Resize({ & $updateHeaderLayout })
$header.Add_MouseDown($dragWindow)
$headerTitle.Add_MouseDown($dragWindow)
$headerSubtitle.Add_MouseDown($dragWindow)

$updateWindowRegion = {
    if ($script:form.ClientSize.Width -lt 8 -or $script:form.ClientSize.Height -lt 8) { return }
    $radius = 12
    $bounds = [System.Drawing.Rectangle]::new(0, 0, $script:form.ClientSize.Width, $script:form.ClientSize.Height)
    $diameter = $radius * 2
    $path = [System.Drawing.Drawing2D.GraphicsPath]::new()
    $path.AddArc($bounds.X, $bounds.Y, $diameter, $diameter, 180, 90)
    $path.AddArc($bounds.Right - $diameter, $bounds.Y, $diameter, $diameter, 270, 90)
    $path.AddArc($bounds.Right - $diameter, $bounds.Bottom - $diameter, $diameter, $diameter, 0, 90)
    $path.AddArc($bounds.X, $bounds.Bottom - $diameter, $diameter, $diameter, 90, 90)
    $path.CloseFigure()
    $oldRegion = $script:form.Region
    $script:form.Region = [System.Drawing.Region]::new($path)
    if ($oldRegion) { $oldRegion.Dispose() }
    $path.Dispose()
}
$script:form.Add_Resize({ & $updateWindowRegion })
$script:form.Add_KeyDown({
    param($sender, $eventArgs)
    if ($eventArgs.KeyCode -eq [System.Windows.Forms.Keys]::Escape) {
        $script:form.Close()
    }
})

[void]$contentPanel.Controls.Add($advancedTab)
[void]$contentPanel.Controls.Add($basicTab)
[void]$script:form.Controls.Add($contentPanel)
[void]$script:form.Controls.Add($footer)
[void]$script:form.Controls.Add($header)
$closeButton.Visible = $false
$restoreButton.Visible = $false
$cleanupButton.Visible = $false
$footerButtons.Width = 300
$testButton.Width = 128
$saveButton.Width = 112
$script:form.Padding = [System.Windows.Forms.Padding]::new(1)
& $updateBasicLayout
& $updateAdvancedLayout
& $updateHeaderLayout
& $updateWindowRegion
Set-ControlTheme -Control $script:form
Set-ActivePage -Page 'basic'
Update-ControlsFromDraft
$script:statusLabel.Text = Get-Text 'Ready'

$script:form.Add_FormClosing({
    param($sender, $eventArgs)
    if ($script:guiDirty) {
        if (-not (Save-Draft)) {
            $eventArgs.Cancel = $true
        }
    }
})

if ($SmokeTest) {
    Set-ActivePage -Page 'advanced'
    if ($script:activePage -ne 'advanced') {
        throw 'GUI page switch smoke test failed for Advanced.'
    }
    Set-ActivePage -Page 'basic'
    if ($script:activePage -ne 'basic') {
        throw 'GUI page switch smoke test failed for Basic.'
    }
    if ($basicGrid.Width -lt 760 -or $basicSection.Width -lt 360 -or $eventSection.Width -lt 360) {
        throw 'GUI responsive basic layout smoke test failed.'
    }
    $script:form.ClientSize = [System.Drawing.Size]::new(2000, 1200)
    $script:form.PerformLayout()
    if ($basicGrid.Width -ne 1040 -or $basicGrid.Left -le 0) {
        throw 'GUI large-window basic layout smoke test failed.'
    }
    $script:form.Dispose()
    Write-Output ('GUI smoke test passed; basic-layout={0}x{1}; cards={2}/{3}.' -f $basicGrid.Width, $basicGrid.Height, $basicSection.Width, $eventSection.Width)
    exit 0
}

if (-not [string]::IsNullOrWhiteSpace($RenderPath)) {
    $script:form.ShowInTaskbar = $false
    $script:form.Opacity = 0
    $script:form.Show()
    $script:form.PerformLayout()
    Start-Sleep -Milliseconds 120
    $renderBitmap = [System.Drawing.Bitmap]::new($script:form.Width, $script:form.Height)
    try {
        $script:form.DrawToBitmap($renderBitmap, [System.Drawing.Rectangle]::new(0, 0, $script:form.Width, $script:form.Height))
        $renderBitmap.Save($RenderPath, [System.Drawing.Imaging.ImageFormat]::Png)
    } finally {
        $renderBitmap.Dispose()
        $script:form.Close()
        $script:form.Dispose()
    }
    Write-Output "GUI render saved: $RenderPath"
    exit 0
}

[void]$script:form.ShowDialog()
