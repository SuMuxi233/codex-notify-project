using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

namespace CodexNotify.Settings.Services;

public static class Localization
{
    private static readonly Dictionary<string, string> Chinese = new(StringComparer.Ordinal)
    {
        ["WindowTitle"] = "Codex 通知设置", ["Brand"] = "Codex Notify", ["BrandSubtitle"] = "通知、朗读与打断",
        ["Basic"] = "基础", ["Advanced"] = "高级", ["BasicHint"] = "常用设置和通知事件", ["AdvancedHint"] = "依赖、引擎和高级朗读设置",
        ["Language"] = "中文 / English", ["SpeechBehavior"] = "朗读行为", ["SpeechBehaviorSummary"] = "控制提示音、在线语音和回复朗读。",
        ["EnableSpeech"] = "启用朗读", ["ReadResponse"] = "朗读回复", ["Enabled"] = "已开启", ["Disabled"] = "已关闭",
        ["InterruptHotkey"] = "朗读打断快捷键", ["InterruptHotkeyHint"] = "点击输入框后按下新的组合键。必须包含 Ctrl、Alt 或 Win。", ["HotkeyClear"] = "清除", ["HotkeyReset"] = "恢复默认", ["HotkeyNotSet"] = "未设置（已禁用）", ["HotkeyPress"] = "请按下新的组合键…", ["HotkeyInvalid"] = "组合键必须包含 Ctrl、Alt 或 Win，并使用受支持的主键。", ["HotkeyReserved"] = "该组合是固定的监听器退出快捷键，请选择其他组合。", ["HotkeyConflict"] = "该组合已被其他程序占用，原有设置未更改。", ["HotkeyApplyFailed"] = "新快捷键无法启用；设置和原监听器已恢复。", ["HotkeyListenerStale"] = "快捷键监听器已经退出；当前没有全局打断快捷键。", ["HotkeyListenerFailed"] = "快捷键监听器启动失败，请检查快捷键设置。",
        ["AudioTiming"] = "音频触发时机", ["Voice"] = "在线神经语音", ["ResponseLength"] = "完整回复", ["ChunkLength"] = "片段长度",
        ["SpeechChunks"] = "朗读片段", ["Characters"] = "字符", ["EventMatrix"] = "通知事件", ["EventMatrixSummary"] = "独立控制声音、状态播报与回复朗读。",
        ["Event"] = "通知事件", ["Sound"] = "声音", ["Status"] = "状态", ["Response"] = "回复", ["Subagent"] = "子 agent", ["SubagentChannelHint"] = "默认关闭；仅在确认会话来源为子 agent 时生效。无法确认来源时保持静默。",
        ["NeedsInput"] = "需要回复", ["Failed"] = "失败", ["Cancelled"] = "取消", ["Partial"] = "部分完成", ["Completed"] = "完成",
        ["Paths"] = "路径与依赖", ["PathsSummary"] = "路径默认自动发现。手动选择后，可以浏览本机文件。", ["Python"] = "Python", ["Ffplay"] = "音频播放器（ffplay 或系统回退）", ["NativeHelper"] = "Codex native helper", ["Auto"] = "自动", ["Browse"] = "浏览", ["ResetAuto"] = "恢复自动", ["Healthy"] = "可用", ["NotFound"] = "未找到",
        ["Engine"] = "朗读引擎", ["EdgeEngine"] = "Edge 在线朗读", ["SystemEngine"] = "Windows 本地朗读", ["EdgeRate"] = "在线语速", ["EdgeVolume"] = "在线音量", ["EdgePitch"] = "在线音调", ["SystemRate"] = "本地语速", ["SystemVolume"] = "本地音量", ["Timeout"] = "单片段超时（秒）", ["RetryCount"] = "失败重试次数", ["RetryDelay"] = "重试间隔（毫秒）", ["WorkerIdle"] = "worker 空闲退出（秒）", ["ForwardHelper"] = "转发到 Codex native helper",
        ["NeedsKinds"] = "需要回复子类型", ["NeedsKindsSummary"] = "只影响被识别为“需要回复”的通知事件。", ["Question"] = "问题或补充信息", ["Approval"] = "批准或确认", ["Permissions"] = "权限或授权", ["Login"] = "登录", ["Captcha"] = "验证码",
        ["Save"] = "保存更改", ["Restore"] = "恢复默认", ["Cleanup"] = "清理旧备份", ["Test"] = "测试在线语音", ["Close"] = "关闭",
        ["SpeechFeedback"] = "当前朗读", ["SpeechIdle"] = "暂无任务", ["SpeechQueued"] = "排队中", ["SpeechGenerating"] = "正在生成语音", ["SpeechPlaying"] = "正在播放", ["SpeechCompleted"] = "朗读完成", ["SpeechFailed"] = "朗读失败", ["SpeechCancelled"] = "朗读已打断", ["SpeechIdleDetail"] = "暂无进行中的朗读任务。", ["SpeechStateUnavailable"] = "正在等待朗读状态…", ["StopSpeech"] = "打断朗读",
        ["Ready"] = "设置已加载 · 修改在下一次朗读任务生效", ["Dirty"] = "有未保存修改 · 关闭窗口时会自动保存", ["Saved"] = "设置已保存 · 新设置从下一次朗读任务生效", ["Loading"] = "正在加载设置…", ["Saving"] = "正在保存设置…", ["Testing"] = "正在测试在线语音…", ["TestDone"] = "语音测试完成", ["TestCancelled"] = "语音测试已取消",
        ["Privacy"] = "在线朗读会把清理后的文本发送到 Microsoft Edge 在线语音服务。", ["NoDependency"] = "找不到 Python 或音频播放器（ffplay 或系统回退）。在线语音测试不可用。", ["Conflict"] = "设置文件已被其他程序修改。是否覆盖外部修改？", ["Validation"] = "请修正设置后再保存。", ["ConfirmRestore"] = "这会丢弃当前未保存修改，并载入默认设置。继续吗？", ["ConfirmCleanup"] = "将保留最新备份并删除其余 settings.json 备份。继续吗？", ["ConflictTitle"] = "设置发生变化", ["RestoreTitle"] = "恢复默认设置", ["CleanupTitle"] = "清理旧备份", ["Yes"] = "覆盖", ["No"] = "重新加载", ["Cancel"] = "取消", ["Error"] = "操作失败"
    };

    private static readonly Dictionary<string, string> English = new(StringComparer.Ordinal)
    {
        ["WindowTitle"] = "Codex Notify Settings", ["Brand"] = "Codex Notify", ["BrandSubtitle"] = "Notifications, reading, and interruption",
        ["Basic"] = "Basic", ["Advanced"] = "Advanced", ["BasicHint"] = "Common settings and notification events", ["AdvancedHint"] = "Dependencies, engine, and advanced speech settings",
        ["Language"] = "中文 / English", ["SpeechBehavior"] = "Speech behavior", ["SpeechBehaviorSummary"] = "Control notification sounds, online voice, and response reading.",
        ["EnableSpeech"] = "Enable reading", ["ReadResponse"] = "Read response", ["Enabled"] = "On", ["Disabled"] = "Off",
        ["InterruptHotkey"] = "Reading interrupt hotkey", ["InterruptHotkeyHint"] = "Click the field, then press a new shortcut. Ctrl, Alt, or Win is required.", ["HotkeyClear"] = "Clear", ["HotkeyReset"] = "Reset default", ["HotkeyNotSet"] = "Not set (disabled)", ["HotkeyPress"] = "Press a new shortcut…", ["HotkeyInvalid"] = "Include Ctrl, Alt, or Win and use a supported main key.", ["HotkeyReserved"] = "That shortcut is reserved for exiting the listener. Choose another shortcut.", ["HotkeyConflict"] = "Another application owns that shortcut. The previous setting was kept.", ["HotkeyApplyFailed"] = "The new shortcut could not start; settings and the previous listener were restored.", ["HotkeyListenerStale"] = "The hotkey listener exited; no global reading interrupt is active.", ["HotkeyListenerFailed"] = "The hotkey listener failed to start. Check the shortcut setting.",
        ["AudioTiming"] = "Audio trigger timing", ["Voice"] = "Online neural voice", ["ResponseLength"] = "Complete response", ["ChunkLength"] = "Chunk length",
        ["SpeechChunks"] = "Speech chunks", ["Characters"] = "characters", ["EventMatrix"] = "Notification events", ["EventMatrixSummary"] = "Control sound, status speech, and response reading independently.",
        ["Event"] = "Notification event", ["Sound"] = "Sound", ["Status"] = "Status", ["Response"] = "Response", ["Subagent"] = "Subagent", ["SubagentChannelHint"] = "Off by default; applies only when the session is confirmed as a subagent. Unknown sources stay silent.",
        ["NeedsInput"] = "Needs reply", ["Failed"] = "Failed", ["Cancelled"] = "Cancelled", ["Partial"] = "Partial", ["Completed"] = "Completed",
        ["Paths"] = "Paths and dependencies", ["PathsSummary"] = "Paths are discovered automatically. Browse for a file when using Manual.", ["Python"] = "Python", ["Ffplay"] = "Audio player (ffplay or system fallback)", ["NativeHelper"] = "Codex native helper", ["Auto"] = "Auto", ["Browse"] = "Browse", ["ResetAuto"] = "Reset auto", ["Healthy"] = "Ready", ["NotFound"] = "Not found",
        ["Engine"] = "Speech engine", ["EdgeEngine"] = "Edge online speech", ["SystemEngine"] = "Windows local speech", ["EdgeRate"] = "Online rate", ["EdgeVolume"] = "Online volume", ["EdgePitch"] = "Online pitch", ["SystemRate"] = "Local rate", ["SystemVolume"] = "Local volume", ["Timeout"] = "Chunk timeout (seconds)", ["RetryCount"] = "Retry count", ["RetryDelay"] = "Retry delay (milliseconds)", ["WorkerIdle"] = "Worker idle exit (seconds)", ["ForwardHelper"] = "Forward to Codex native helper",
        ["NeedsKinds"] = "Needs-reply subtypes", ["NeedsKindsSummary"] = "Only affects notifications classified as needs reply.", ["Question"] = "Question or more information", ["Approval"] = "Approval or confirmation", ["Permissions"] = "Permission or authorization", ["Login"] = "Login", ["Captcha"] = "Captcha",
        ["Save"] = "Save changes", ["Restore"] = "Restore defaults", ["Cleanup"] = "Clean old backups", ["Test"] = "Test online voice", ["Close"] = "Close",
        ["SpeechFeedback"] = "Current reading", ["SpeechIdle"] = "No active job", ["SpeechQueued"] = "Queued", ["SpeechGenerating"] = "Generating voice", ["SpeechPlaying"] = "Playing", ["SpeechCompleted"] = "Reading complete", ["SpeechFailed"] = "Reading failed", ["SpeechCancelled"] = "Reading stopped", ["SpeechIdleDetail"] = "There is no active speech job.", ["SpeechStateUnavailable"] = "Waiting for speech state…", ["StopSpeech"] = "Stop reading",
        ["Ready"] = "Settings loaded · changes apply to the next speech job", ["Dirty"] = "Unsaved changes · closing will save them", ["Saved"] = "Settings saved · new values apply to the next speech job", ["Loading"] = "Loading settings…", ["Saving"] = "Saving settings…", ["Testing"] = "Testing online voice…", ["TestDone"] = "Speech test completed", ["TestCancelled"] = "Speech test cancelled",
        ["Privacy"] = "Online reading sends cleaned text to the Microsoft Edge online speech service.", ["NoDependency"] = "Python or an audio player (ffplay or the system fallback) was not found. Online voice testing is unavailable.", ["Conflict"] = "The settings file changed outside this window. Overwrite the external change?", ["Validation"] = "Fix the settings before saving.", ["ConfirmRestore"] = "This discards unsaved changes and loads the defaults. Continue?", ["ConfirmCleanup"] = "The newest backup stays and older settings.json backups are deleted. Continue?", ["ConflictTitle"] = "Settings changed", ["RestoreTitle"] = "Restore defaults", ["CleanupTitle"] = "Clean old backups", ["Yes"] = "Overwrite", ["No"] = "Reload", ["Cancel"] = "Cancel", ["Error"] = "Operation failed"
    };

    public static string Get(string key, string language) => (language == "en" ? English : Chinese).TryGetValue(key, out var value) ? value : key;

    public static void Apply(DependencyObject root, string language)
    {
        foreach (var child in LogicalTreeHelper.GetChildren(root).OfType<DependencyObject>())
        {
            if (child is FrameworkElement element && element.Tag is string key && key.StartsWith("loc:", StringComparison.Ordinal))
            {
                var text = Get(key[4..], language);
                switch (element)
                {
                    case TextBlock textBlock: textBlock.Text = text; break;
                    case TextBox textBox when textBox.Tag is string: break;
                    case Button button: button.Content = text; break;
                    case Label label: label.Content = text; break;
                }
            }
            Apply(child, language);
        }
    }

    public static string Event(string name, string language) => Get(name switch
    {
        "needs-input" => "NeedsInput", "failed" => "Failed", "cancelled" => "Cancelled", "partial" => "Partial", "subagent" => "Subagent", _ => "Completed"
    }, language);

    public static string Kind(string name, string language) => Get(name switch
    {
        "question" => "Question", "approval" => "Approval", "permissions" => "Permissions", "login" => "Login", _ => "Captcha"
    }, language);
}
