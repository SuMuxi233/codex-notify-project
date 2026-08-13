using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Runtime.CompilerServices;

namespace CodexNotify.Settings.Models;

public sealed class MainWindowViewModel : INotifyPropertyChanged
{
    public ObservableCollection<EventRowViewModel> EventRows { get; } = new(EventNames.All.Select(name => new EventRowViewModel(name)));
    public EventRowViewModel SubagentRow { get; } = new("subagent");
    public ObservableCollection<NeedsInputRowViewModel> NeedsRows { get; } = new(NeedsInputNames.All.Select(name => new NeedsInputRowViewModel(name)));
    public ObservableCollection<PathRowViewModel> PathRows { get; } = new([
        new PathRowViewModel("edgeTtsPython", "Python"),
        new PathRowViewModel("edgeTtsPlayer", "Ffplay"),
        new PathRowViewModel("nativeHelper", "NativeHelper")
    ]);
    public ObservableCollection<OptionItem> AudioModes { get; } = [];
    public ObservableCollection<OptionItem> EngineModes { get; } = [];
    public ObservableCollection<OptionItem> VoiceOptions { get; } = [];

    private bool _speechEnabled;
    private bool _responseEnabled;
    private bool _forwardHelper;
    private string _speechInterruptHotkey = "Ctrl+Alt+S";
    private string _selectedAudioMode = "always";
    private string _selectedEngine = "edge";
    private string _selectedVoice = "zh-CN-XiaoxiaoNeural";
    private string _maxCharacters = "0";
    private string _chunkCharacters = "600";
    private string _edgeRate = "+0%";
    private string _edgeVolume = "+0%";
    private string _edgePitch = "+0Hz";
    private string _systemRate = "0";
    private string _systemVolume = "100";
    private string _timeout = "30";
    private string _retryCount = "1";
    private string _retryDelay = "1000";
    private string _workerIdle = "2";

    public bool SpeechEnabled { get => _speechEnabled; set => Set(ref _speechEnabled, value); }
    public bool ResponseEnabled { get => _responseEnabled; set => Set(ref _responseEnabled, value); }
    public bool ForwardHelper { get => _forwardHelper; set => Set(ref _forwardHelper, value); }
    public string SpeechInterruptHotkey { get => _speechInterruptHotkey; set => Set(ref _speechInterruptHotkey, value); }
    public string SelectedAudioMode { get => _selectedAudioMode; set => Set(ref _selectedAudioMode, value); }
    public string SelectedEngine { get => _selectedEngine; set => Set(ref _selectedEngine, value); }
    public string SelectedVoice { get => _selectedVoice; set => Set(ref _selectedVoice, value); }
    public string MaxCharacters { get => _maxCharacters; set => Set(ref _maxCharacters, value); }
    public string ChunkCharacters { get => _chunkCharacters; set => Set(ref _chunkCharacters, value); }
    public string EdgeRate { get => _edgeRate; set => Set(ref _edgeRate, value); }
    public string EdgeVolume { get => _edgeVolume; set => Set(ref _edgeVolume, value); }
    public string EdgePitch { get => _edgePitch; set => Set(ref _edgePitch, value); }
    public string SystemRate { get => _systemRate; set => Set(ref _systemRate, value); }
    public string SystemVolume { get => _systemVolume; set => Set(ref _systemVolume, value); }
    public string Timeout { get => _timeout; set => Set(ref _timeout, value); }
    public string RetryCount { get => _retryCount; set => Set(ref _retryCount, value); }
    public string RetryDelay { get => _retryDelay; set => Set(ref _retryDelay, value); }
    public string WorkerIdle { get => _workerIdle; set => Set(ref _workerIdle, value); }

    public void ApplySnapshot(SettingsSnapshot snapshot)
    {
        var draft = snapshot.Draft;
        SpeechEnabled = draft.Speech;
        ResponseEnabled = draft.SpeechReadResponse;
        ForwardHelper = draft.ForwardToNativeHelper;
        SpeechInterruptHotkey = draft.SpeechInterruptHotkey;
        SelectedAudioMode = draft.SoundMode;
        SelectedEngine = draft.SpeechEngine;
        SelectedVoice = draft.EdgeTtsVoice;
        MaxCharacters = draft.SpeechMaxCharacters.ToString();
        ChunkCharacters = draft.SpeechChunkCharacters.ToString();
        EdgeRate = draft.EdgeTtsRate;
        EdgeVolume = draft.EdgeTtsVolume;
        EdgePitch = draft.EdgeTtsPitch;
        SystemRate = draft.SpeechRate.ToString();
        SystemVolume = draft.SpeechVolume.ToString();
        Timeout = draft.SpeechTtsTimeoutSeconds.ToString();
        RetryCount = draft.SpeechTtsRetryCount.ToString();
        RetryDelay = draft.SpeechTtsRetryDelayMilliseconds.ToString();
        WorkerIdle = draft.SpeechWorkerIdleSeconds.ToString();

        foreach (var row in EventRows)
        {
            row.Sound = draft.SoundEvents.Contains(row.Name, StringComparer.OrdinalIgnoreCase);
            row.Status = draft.SpeechEvents.Contains(row.Name, StringComparer.OrdinalIgnoreCase);
            row.Response = draft.SpeechResponseEvents.Contains(row.Name, StringComparer.OrdinalIgnoreCase);
        }
        var subagentChannels = draft.SubagentChannels ?? new SubagentChannelsSettings();
        SubagentRow.Sound = subagentChannels.Sound;
        SubagentRow.Status = subagentChannels.StatusSpeech;
        SubagentRow.Response = subagentChannels.ResponseSpeech;
        foreach (var row in NeedsRows)
        {
            row.Enabled = draft.NeedsInputKinds.TryGetValue(row.Name, out var enabled) && enabled;
        }
        foreach (var row in PathRows)
        {
            var configured = row.Kind switch
            {
                "edgeTtsPython" => draft.EdgeTtsPython,
                "edgeTtsPlayer" => draft.EdgeTtsPlayer,
                _ => draft.NativeHelper
            } ?? "";
            row.Auto = string.IsNullOrWhiteSpace(configured);
            row.Path = row.Auto && snapshot.Paths.TryGetValue(row.Kind, out var resolved) ? resolved : configured;
            row.Healthy = snapshot.Health.TryGetValue(row.Kind, out var healthy) && healthy;
            row.Health = row.Healthy ? row.Path : "";
        }
    }

    public SettingsDraft BuildDraft()
    {
        var draft = new SettingsDraft
        {
            Speech = SpeechEnabled,
            SpeechReadResponse = ResponseEnabled,
            ForwardToNativeHelper = ForwardHelper,
            SpeechInterruptHotkey = SpeechInterruptHotkey,
            SoundMode = SelectedAudioMode,
            SpeechEngine = SelectedEngine,
            EdgeTtsVoice = SelectedVoice,
            SpeechMaxCharacters = ParseInt(MaxCharacters, "完整回复", 0, 200000),
            SpeechChunkCharacters = ParseInt(ChunkCharacters, "片段长度", 1, 10000),
            EdgeTtsRate = EdgeRate,
            EdgeTtsVolume = EdgeVolume,
            EdgeTtsPitch = EdgePitch,
            SpeechRate = ParseInt(SystemRate, "本地语速", 0, 20),
            SpeechVolume = ParseInt(SystemVolume, "本地音量", 0, 100),
            SpeechTtsTimeoutSeconds = ParseInt(Timeout, "单片段超时", 1, 300),
            SpeechTtsRetryCount = ParseInt(RetryCount, "失败重试次数", 0, 5),
            SpeechTtsRetryDelayMilliseconds = ParseInt(RetryDelay, "重试间隔", 0, 60000),
            SpeechWorkerIdleSeconds = ParseInt(WorkerIdle, "worker 空闲退出", 1, 60)
        };
        draft.SoundEvents = EventRows.Where(row => row.Sound).Select(row => row.Name).ToList();
        draft.SpeechEvents = EventRows.Where(row => row.Status).Select(row => row.Name).ToList();
        draft.SpeechResponseEvents = EventRows.Where(row => row.Response).Select(row => row.Name).ToList();
        draft.SubagentChannels = new SubagentChannelsSettings
        {
            Sound = SubagentRow.Sound,
            StatusSpeech = SubagentRow.Status,
            ResponseSpeech = SubagentRow.Response
        };
        draft.NeedsInputKinds = NeedsRows.ToDictionary(row => row.Name, row => row.Enabled, StringComparer.OrdinalIgnoreCase);
        foreach (var row in PathRows)
        {
            var value = row.Auto ? "" : row.Path;
            if (row.Kind == "edgeTtsPython") draft.EdgeTtsPython = value;
            else if (row.Kind == "edgeTtsPlayer") draft.EdgeTtsPlayer = value;
            else draft.NativeHelper = value;
        }
        return draft;
    }

    private static int ParseInt(string value, string label, int min, int max)
    {
        if (!int.TryParse(value, out var number) || number < min || number > max)
            throw new FormatException($"{label} 的值必须在 {min} 到 {max} 之间。");
        return number;
    }

    public event PropertyChangedEventHandler? PropertyChanged;
    private void Set<T>(ref T field, T value, [CallerMemberName] string? propertyName = null)
    {
        if (EqualityComparer<T>.Default.Equals(field, value)) return;
        field = value;
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(propertyName));
    }
}
