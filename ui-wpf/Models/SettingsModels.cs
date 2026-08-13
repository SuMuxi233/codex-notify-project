using System.ComponentModel;
using System.Runtime.CompilerServices;
using System.Text.Json.Serialization;

namespace CodexNotify.Settings.Models;

public sealed class SettingsDraft
{
    [JsonPropertyName("settingsSchemaVersion")] public int SettingsSchemaVersion { get; set; } = 2;
    [JsonPropertyName("uiLanguage")] public string UiLanguage { get; set; } = "auto";
    [JsonPropertyName("enabled")] public bool Enabled { get; set; } = true;
    [JsonPropertyName("forwardToNativeHelper")] public bool ForwardToNativeHelper { get; set; } = true;
    [JsonPropertyName("nativeHelper")] public string NativeHelper { get; set; } = "";
    [JsonPropertyName("sound")] public bool Sound { get; set; } = true;
    [JsonPropertyName("soundMode")] public string SoundMode { get; set; } = "always";
    [JsonPropertyName("soundEvents")] public List<string> SoundEvents { get; set; } = EventNames.All.ToList();
    [JsonPropertyName("speech")] public bool Speech { get; set; } = true;
    [JsonPropertyName("speechInterruptHotkey")] public string SpeechInterruptHotkey { get; set; } = "Ctrl+Alt+S";
    [JsonPropertyName("speechEvents")] public List<string> SpeechEvents { get; set; } = EventNames.All.ToList();
    [JsonPropertyName("speechReadResponse")] public bool SpeechReadResponse { get; set; } = true;
    [JsonPropertyName("speechResponseEvents")] public List<string> SpeechResponseEvents { get; set; } = EventNames.All.ToList();
    [JsonPropertyName("subagentChannels")] public SubagentChannelsSettings SubagentChannels { get; set; } = new();
    [JsonPropertyName("speechMaxCharacters")] public int SpeechMaxCharacters { get; set; }
    [JsonPropertyName("speechChunkCharacters")] public int SpeechChunkCharacters { get; set; } = 600;
    [JsonPropertyName("speechTtsTimeoutSeconds")] public int SpeechTtsTimeoutSeconds { get; set; } = 30;
    [JsonPropertyName("speechTtsRetryCount")] public int SpeechTtsRetryCount { get; set; } = 1;
    [JsonPropertyName("speechTtsRetryDelayMilliseconds")] public int SpeechTtsRetryDelayMilliseconds { get; set; } = 1000;
    [JsonPropertyName("speechWorkerIdleSeconds")] public int SpeechWorkerIdleSeconds { get; set; } = 2;
    [JsonPropertyName("speechEngine")] public string SpeechEngine { get; set; } = "edge";
    [JsonPropertyName("speechVoice")] public string SpeechVoice { get; set; } = "";
    [JsonPropertyName("edgeTtsVoice")] public string EdgeTtsVoice { get; set; } = "zh-CN-XiaoxiaoNeural";
    [JsonPropertyName("edgeTtsPython")] public string EdgeTtsPython { get; set; } = "";
    [JsonPropertyName("edgeTtsPlayer")] public string EdgeTtsPlayer { get; set; } = "";
    [JsonPropertyName("edgeTtsRate")] public string EdgeTtsRate { get; set; } = "+0%";
    [JsonPropertyName("edgeTtsVolume")] public string EdgeTtsVolume { get; set; } = "+0%";
    [JsonPropertyName("edgeTtsPitch")] public string EdgeTtsPitch { get; set; } = "+0Hz";
    [JsonPropertyName("speechRate")] public int SpeechRate { get; set; }
    [JsonPropertyName("speechVolume")] public int SpeechVolume { get; set; } = 100;
    [JsonPropertyName("eventSwitches")] public Dictionary<string, bool> EventSwitches { get; set; } = EventNames.All.ToDictionary(name => name, _ => true);
    [JsonPropertyName("needsInputKinds")] public Dictionary<string, bool> NeedsInputKinds { get; set; } = NeedsInputNames.All.ToDictionary(name => name, _ => true);
}

public sealed class SubagentChannelsSettings
{
    [JsonPropertyName("sound")] public bool Sound { get; set; }
    [JsonPropertyName("statusSpeech")] public bool StatusSpeech { get; set; }
    [JsonPropertyName("responseSpeech")] public bool ResponseSpeech { get; set; }
}

public static class EventNames
{
    public static readonly string[] All = ["needs-input", "failed", "cancelled", "partial", "completed"];
}

public static class NeedsInputNames
{
    public static readonly string[] All = ["question", "approval", "permissions", "login", "captcha"];
}

public sealed class SettingsSnapshot
{
    public SettingsDraft Draft { get; set; } = new();
    public SettingsDraft Defaults { get; set; } = new();
    public string Stamp { get; set; } = "missing";
    public Dictionary<string, string> Paths { get; set; } = new(StringComparer.OrdinalIgnoreCase);
    public Dictionary<string, bool> Health { get; set; } = new(StringComparer.OrdinalIgnoreCase);
    public List<string> VoiceOptions { get; set; } = [];
    public HotkeyStateSnapshot HotkeyState { get; set; } = new();
}

public sealed class HotkeyStateSnapshot
{
    [JsonPropertyName("schemaVersion")] public int SchemaVersion { get; set; } = 1;
    [JsonPropertyName("status")] public string Status { get; set; } = "stopped";
    [JsonPropertyName("isError")] public bool IsError { get; set; }
    [JsonPropertyName("listenerRunning")] public bool ListenerRunning { get; set; }
    [JsonPropertyName("configuredHotkey")] public string ConfiguredHotkey { get; set; } = "Ctrl+Alt+S";
    [JsonPropertyName("activeHotkey")] public string ActiveHotkey { get; set; } = "";
    [JsonPropertyName("message")] public string Message { get; set; } = "";
}

public sealed class SpeechStateSnapshot
{
    [JsonPropertyName("schemaVersion")] public int SchemaVersion { get; set; } = 1;
    [JsonPropertyName("state")] public string State { get; set; } = "idle";
    [JsonPropertyName("updatedAt")] public string UpdatedAt { get; set; } = "";
    [JsonPropertyName("jobId")] public string JobId { get; set; } = "";
    [JsonPropertyName("category")] public string Category { get; set; } = "";
    [JsonPropertyName("taskName")] public string TaskName { get; set; } = "";
    [JsonPropertyName("chunkIndex")] public int ChunkIndex { get; set; }
    [JsonPropertyName("chunkCount")] public int ChunkCount { get; set; }
    [JsonPropertyName("currentText")] public string CurrentText { get; set; } = "";
    [JsonPropertyName("message")] public string Message { get; set; } = "";

    [JsonIgnore]
    public bool IsActive => State is "queued" or "generating" or "playing";
}

public sealed class SaveResult
{
    public bool Ok { get; set; }
    public string Code { get; set; } = "";
    public string Message { get; set; } = "";
    public string Stamp { get; set; } = "";
    public string BackupPath { get; set; } = "";
    public HotkeyStateSnapshot HotkeyState { get; set; } = new();
}

public sealed class OperationResult
{
    public bool Ok { get; set; }
    public string Code { get; set; } = "";
    public string Message { get; set; } = "";
    public int Count { get; set; }
}

public sealed class TestVoiceRequest
{
    public string Voice { get; set; } = "zh-CN-XiaoxiaoNeural";
    public string Rate { get; set; } = "+0%";
    public string Volume { get; set; } = "+0%";
    public string Pitch { get; set; } = "+0Hz";
    public string PythonPath { get; set; } = "";
    public string PlayerPath { get; set; } = "";
    public string JobId { get; set; } = Guid.NewGuid().ToString("N");
}

public sealed class SaveData
{
    public string Stamp { get; set; } = "";
    public string BackupPath { get; set; } = "";
    public HotkeyStateSnapshot HotkeyState { get; set; } = new();
}

public sealed class BrokerEnvelope<T>
{
    public bool Ok { get; set; }
    public string Code { get; set; } = "";
    public string Message { get; set; } = "";
    public T? Data { get; set; }
}

public sealed class EventRowViewModel : INotifyPropertyChanged
{
    private bool _sound;
    private bool _status;
    private bool _response;
    private string _displayName = "";

    public EventRowViewModel(string name) => Name = name;

    public string Name { get; }
    public string DisplayName { get => _displayName; set => Set(ref _displayName, value); }
    public bool Sound { get => _sound; set => Set(ref _sound, value); }
    public bool Status { get => _status; set => Set(ref _status, value); }
    public bool Response { get => _response; set => Set(ref _response, value); }

    public event PropertyChangedEventHandler? PropertyChanged;
    private void Set<T>(ref T field, T value, [CallerMemberName] string? propertyName = null)
    {
        if (EqualityComparer<T>.Default.Equals(field, value)) return;
        field = value;
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(propertyName));
    }
}

public sealed class NeedsInputRowViewModel : INotifyPropertyChanged
{
    private bool _enabled;
    private string _displayName = "";

    public NeedsInputRowViewModel(string name) => Name = name;

    public string Name { get; }
    public string DisplayName { get => _displayName; set { if (_displayName == value) return; _displayName = value; PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(DisplayName))); } }
    public bool Enabled { get => _enabled; set { if (_enabled == value) return; _enabled = value; PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(Enabled))); } }

    public event PropertyChangedEventHandler? PropertyChanged;
}

public sealed class PathRowViewModel : INotifyPropertyChanged
{
    private bool _auto;
    private string _path = "";
    private string _health = "";
    private bool _healthy;
    private string _label = "";
    private string _browseText = "Browse";

    public PathRowViewModel(string kind, string labelKey) { Kind = kind; LabelKey = labelKey; }
    public string Kind { get; }
    public string LabelKey { get; }
    public string Label { get => _label; set { if (_label == value) return; _label = value; PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(Label))); } }
    public string BrowseText { get => _browseText; set { if (_browseText == value) return; _browseText = value; PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(BrowseText))); } }
    public bool Auto { get => _auto; set { if (_auto == value) return; _auto = value; PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(Auto))); } }
    public string Path { get => _path; set { if (_path == value) return; _path = value; PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(Path))); } }
    public string Health { get => _health; set { if (_health == value) return; _health = value; PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(Health))); } }
    public bool Healthy { get => _healthy; set { if (_healthy == value) return; _healthy = value; PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(Healthy))); } }

    public event PropertyChangedEventHandler? PropertyChanged;
}

public sealed record OptionItem(string Value, string Label);
