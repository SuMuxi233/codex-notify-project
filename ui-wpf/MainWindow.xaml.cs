using System.ComponentModel;
using System.IO;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Effects;
using System.Windows.Media.Imaging;
using System.Windows.Interop;
using System.Windows.Threading;
using Microsoft.Win32;
using CodexNotify.Settings.Models;
using CodexNotify.Settings.Services;
using Localization = CodexNotify.Settings.Services.Localization;

namespace CodexNotify.Settings;

public partial class MainWindow : Window
{
    private readonly ISettingsStore _store;
    private readonly MainWindowViewModel _viewModel = new();
    private SettingsSnapshot? _snapshot;
    private SettingsDraft? _baseDraft;
    private CancellationTokenSource? _testCancellation;
    private DispatcherTimer? _speechStateTimer;
    private SpeechStateSnapshot _lastSpeechState = new();
    private bool _speechStateReadInFlight;
    private bool _stopSpeechInFlight;
    private bool _isApplying = true;
    private bool _isDirty;
    private bool _allowClose;
    private bool _isAdvanced;
    private bool _isRecordingHotkey;
    private string _languagePreference = "auto";
    private string _language = "zh";
    private readonly bool _reducedMotion = !SystemParameters.ClientAreaAnimation;
    private const double ModalSnapshotBlurRadius = 12;
    private const int ModalScrimDurationMilliseconds = 150;
    private const string DefaultInterruptHotkey = "Ctrl+Alt+S";

    internal string? RenderPath { get; set; }
    internal bool StartAdvanced { get; set; }

    public MainWindow() : this(new PowerShellSettingsAdapter()) { }

    internal MainWindow(ISettingsStore store)
    {
        InitializeComponent();
        _store = store;
        DataContext = _viewModel;
        foreach (var row in _viewModel.EventRows) row.PropertyChanged += CollectionItemChanged;
        _viewModel.SubagentRow.PropertyChanged += CollectionItemChanged;
        foreach (var row in _viewModel.NeedsRows) row.PropertyChanged += CollectionItemChanged;
        foreach (var row in _viewModel.PathRows) row.PropertyChanged += CollectionItemChanged;
        ConfigureOptionControls();
    }

    private void Window_SourceInitialized(object? sender, EventArgs e)
    {
        WindowMaterialService.ApplyWindowCorners(this);
    }

    private void Window_Activated(object? sender, EventArgs e)
    {
        WindowMaterialService.UpdateActivationState(this, true, InactiveMaterialOverlay, _reducedMotion);
    }

    private void Window_Deactivated(object? sender, EventArgs e)
    {
        WindowMaterialService.UpdateActivationState(this, false, InactiveMaterialOverlay, _reducedMotion);
    }

    private void WindowSurface_SizeChanged(object sender, SizeChangedEventArgs e)
    {
        var size = WindowSurface.RenderSize;
        if (size.Width <= 0 || size.Height <= 0) return;
        WindowSurface.Clip = new RectangleGeometry(new Rect(0, 0, size.Width, size.Height), 18, 18);
        WindowMaterialService.ApplyWindowCorners(this);
    }

    private void Window_StateChanged(object? sender, EventArgs e)
    {
        WindowMaterialService.ApplyWindowCorners(this);
    }

    private void ConfigureOptionControls()
    {
        LanguageCombo.SelectedValuePath = nameof(OptionItem.Value);
        AudioModeCombo.SelectedValuePath = nameof(OptionItem.Value);
        EngineCombo.SelectedValuePath = nameof(OptionItem.Value);
    }

    private async void Window_Loaded(object sender, RoutedEventArgs e)
    {
        WindowMaterialService.TryApply(this);
        WindowMaterialService.UpdateActivationState(this, IsActive, InactiveMaterialOverlay, _reducedMotion);
        try
        {
            SetStatus("Loading", Brushes.Gray);
            _snapshot = await _store.LoadAsync();
            _baseDraft = CloneDraft(_snapshot.Draft);
            _languagePreference = string.IsNullOrWhiteSpace(_snapshot.Draft.UiLanguage) ? "auto" : _snapshot.Draft.UiLanguage;
            _viewModel.ApplySnapshot(_snapshot);
            ApplyLanguage();
            ApplyControlsFromViewModel();
            _isDirty = false;
            UpdateStateLabels();
            SetStatus("Ready", (Brush)FindResource("MutedBrush"));
            UpdateDependencyState();
            ApplyHotkeyState(_snapshot.HotkeyState);
        }
        catch (Exception exception)
        {
            SetStatusMessage(exception.Message, (Brush)FindResource("ErrorBrush"));
        }
        finally
        {
            _isApplying = false;
            StartSpeechStatePolling();
            if (StartAdvanced)
            {
                ShowPage(true);
            }
            if (!string.IsNullOrWhiteSpace(RenderPath))
            {
                var renderTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(_reducedMotion ? 80 : 420) };
                renderTimer.Tick += (_, _) =>
                {
                    renderTimer.Stop();
                    CaptureToPng(RenderPath!);
                };
                renderTimer.Start();
            }
        }
    }

    private void ConfigureLanguageOptions()
    {
        LanguageCombo.ItemsSource = new[]
        {
            new OptionItem("auto", "自动跟随系统"),
            new OptionItem("zh", "中文"),
            new OptionItem("en", "English")
        };
        LanguageCombo.SelectedValue = _languagePreference;
    }

    private void ApplyLanguage()
    {
        _language = ResolveLanguage(_languagePreference);
        _isApplying = true;
        Localization.Apply(this, _language);
        ConfigureLanguageOptions();
        BasicNavText.Text = Localization.Get("Basic", _language);
        AdvancedNavText.Text = Localization.Get("Advanced", _language);
        PageTitleText.Text = Localization.Get(_isAdvanced ? "Advanced" : "Basic", _language);
        Title = Localization.Get("WindowTitle", _language);

        AudioModeCombo.ItemsSource = new[]
        {
            new OptionItem("always", _language == "en" ? "Always play audio" : "始终播放音频"),
            new OptionItem("background-only", _language == "en" ? "When Codex is in the background" : "Codex 在后台时播放音频"),
            new OptionItem("foreground-only", _language == "en" ? "When Codex is in the foreground" : "Codex 在前台时播放音频")
        };
        AudioModeCombo.SelectedValue = _viewModel.SelectedAudioMode;
        EngineCombo.ItemsSource = new[]
        {
            new OptionItem("edge", Localization.Get("EdgeEngine", _language)),
            new OptionItem("system", Localization.Get("SystemEngine", _language))
        };
        EngineCombo.SelectedValue = _viewModel.SelectedEngine;

        _viewModel.VoiceOptions.Clear();
        var voiceValues = _snapshot?.VoiceOptions.Count > 0 ? _snapshot.VoiceOptions : ["zh-CN-XiaoxiaoNeural", "zh-CN-XiaoyiNeural", "zh-CN-YunjianNeural", "zh-CN-YunxiNeural"];
        foreach (var voice in voiceValues) _viewModel.VoiceOptions.Add(new OptionItem(voice, PrettyVoice(voice)));
        VoiceCombo.SelectedValuePath = nameof(OptionItem.Value);
        VoiceCombo.ItemsSource = _viewModel.VoiceOptions;
        VoiceCombo.SelectedValue = _viewModel.SelectedVoice;

        foreach (var row in _viewModel.EventRows) row.DisplayName = Localization.Event(row.Name, _language);
        _viewModel.SubagentRow.DisplayName = Localization.Event(_viewModel.SubagentRow.Name, _language);
        foreach (var row in _viewModel.NeedsRows) row.DisplayName = Localization.Kind(row.Name, _language);
        foreach (var row in _viewModel.PathRows)
        {
            row.Label = Localization.Get(row.LabelKey, _language);
            row.BrowseText = Localization.Get("Browse", _language);
        }
        UpdateStateLabels();
        ApplySpeechState(_lastSpeechState);
        UpdateHotkeyDisplay();
        if (_snapshot is not null) ApplyHotkeyState(_snapshot.HotkeyState);
        _isApplying = false;
    }

    private void ApplyControlsFromViewModel()
    {
        _isApplying = true;
        SpeechToggle.IsChecked = _viewModel.SpeechEnabled;
        ResponseToggle.IsChecked = _viewModel.ResponseEnabled;
        ForwardHelperToggle.IsChecked = _viewModel.ForwardHelper;
        MaxCharactersTextBox.Text = _viewModel.MaxCharacters;
        ChunkCharactersTextBox.Text = _viewModel.ChunkCharacters;
        EdgeRateTextBox.Text = _viewModel.EdgeRate;
        EdgeVolumeTextBox.Text = _viewModel.EdgeVolume;
        EdgePitchTextBox.Text = _viewModel.EdgePitch;
        SystemRateTextBox.Text = _viewModel.SystemRate;
        SystemVolumeTextBox.Text = _viewModel.SystemVolume;
        TimeoutTextBox.Text = _viewModel.Timeout;
        RetryCountTextBox.Text = _viewModel.RetryCount;
        RetryDelayTextBox.Text = _viewModel.RetryDelay;
        WorkerIdleTextBox.Text = _viewModel.WorkerIdle;
        AudioModeCombo.SelectedValue = _viewModel.SelectedAudioMode;
        EngineCombo.SelectedValue = _viewModel.SelectedEngine;
        VoiceCombo.SelectedValue = _viewModel.SelectedVoice;
        UpdateHotkeyDisplay();
        UpdateStateLabels();
        _isApplying = false;
    }

    private static string ResolveLanguage(string preference)
    {
        if (preference is "zh" or "en") return preference;
        return System.Globalization.CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "en" ? "en" : "zh";
    }

    private static string PrettyVoice(string voice)
    {
        var name = voice[(voice.LastIndexOf('-') + 1)..];
        return name.EndsWith("Neural", StringComparison.OrdinalIgnoreCase) ? name[..^6] + " Neural" : name;
    }

    private void CaptureToPng(string path)
    {
        try
        {
            UpdateLayout();
            var dpi = VisualTreeHelper.GetDpi(this);
            var bitmap = new RenderTargetBitmap(
                Math.Max(1, (int)Math.Round(ActualWidth * dpi.DpiScaleX)),
                Math.Max(1, (int)Math.Round(ActualHeight * dpi.DpiScaleY)),
                96 * dpi.DpiScaleX,
                96 * dpi.DpiScaleY,
                PixelFormats.Pbgra32);
            bitmap.Render(this);
            var encoder = new PngBitmapEncoder();
            encoder.Frames.Add(BitmapFrame.Create(bitmap));
            Directory.CreateDirectory(Path.GetDirectoryName(path) ?? AppContext.BaseDirectory);
            using var stream = File.Create(path);
            encoder.Save(stream);
        }
        finally
        {
            Close();
        }
    }

    private void BasicNavButton_Click(object sender, RoutedEventArgs e) => ShowPage(false);
    private void AdvancedNavButton_Click(object sender, RoutedEventArgs e) => ShowPage(true);

    private void ShowPage(bool advanced)
    {
        if (_isAdvanced == advanced && (advanced ? AdvancedPage.Visibility == Visibility.Visible : BasicPage.Visibility == Visibility.Visible)) return;
        _isAdvanced = advanced;
        var incoming = advanced ? AdvancedPage : BasicPage;
        var outgoing = advanced ? BasicPage : AdvancedPage;
        outgoing.Visibility = Visibility.Collapsed;
        incoming.Visibility = Visibility.Visible;
        BasicNavButton.Tag = advanced ? "Inactive" : "Active";
        AdvancedNavButton.Tag = advanced ? "Active" : "Inactive";
        PageTitleText.Text = Localization.Get(advanced ? "Advanced" : "Basic", _language);
        RestoreButton.Visibility = advanced ? Visibility.Visible : Visibility.Collapsed;
        CleanupButton.Visibility = advanced ? Visibility.Visible : Visibility.Collapsed;
        AnimatePage(incoming);
    }

    private void AnimatePage(Grid page)
    {
        if (_reducedMotion)
        {
            page.Opacity = 1;
            page.RenderTransform = new TranslateTransform();
            foreach (var card in FindVisualChildren<Border>(page).Where(border => Equals(border.Tag, "animated-card"))) card.Opacity = 1;
            return;
        }

        page.Opacity = 0;
        page.RenderTransform = new TranslateTransform(0, 8);
        var fade = new DoubleAnimation(0, 1, new Duration(TimeSpan.FromMilliseconds(180))) { EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut } };
        var slide = new DoubleAnimation(8, 0, new Duration(TimeSpan.FromMilliseconds(180))) { EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut } };
        page.BeginAnimation(UIElement.OpacityProperty, fade);
        ((TranslateTransform)page.RenderTransform).BeginAnimation(TranslateTransform.YProperty, slide);
        var delay = 0;
        foreach (var card in FindVisualChildren<Border>(page).Where(border => Equals(border.Tag, "animated-card")))
        {
            card.Opacity = 0;
            var cardFade = new DoubleAnimation(0, 1, new Duration(TimeSpan.FromMilliseconds(180))) { BeginTime = TimeSpan.FromMilliseconds(delay), EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut } };
            card.BeginAnimation(UIElement.OpacityProperty, cardFade);
            delay += 45;
        }
    }

    private void LanguageCombo_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_isApplying || LanguageCombo.SelectedValue is not string value) return;
        _languagePreference = value;
        ApplyLanguage();
        SetDirty();
    }

    private void SettingChanged(object sender, RoutedEventArgs e)
    {
        if (_isApplying) return;
        SetDirty();
        if (sender is ToggleButton) UpdateStateLabels();
    }
    private void SettingChanged(object sender, TextChangedEventArgs e) => SetDirty();

    private void HotkeyRecorder_GotKeyboardFocus(object sender, KeyboardFocusChangedEventArgs e)
    {
        _isRecordingHotkey = true;
        HotkeyRecorderTextBox.Text = Localization.Get("HotkeyPress", _language);
        ClearHotkeyError();
    }

    private void HotkeyRecorder_LostKeyboardFocus(object sender, KeyboardFocusChangedEventArgs e)
    {
        _isRecordingHotkey = false;
        UpdateHotkeyDisplay();
    }

    private void HotkeyRecorder_PreviewKeyDown(object sender, KeyEventArgs e)
    {
        if (!_isRecordingHotkey) return;
        e.Handled = true;
        var key = e.Key == Key.System ? e.SystemKey : e.Key;
        if (key == Key.Escape)
        {
            _isRecordingHotkey = false;
            Keyboard.ClearFocus();
            UpdateHotkeyDisplay();
            return;
        }
        if (key is Key.LeftCtrl or Key.RightCtrl or Key.LeftAlt or Key.RightAlt or Key.LeftShift or Key.RightShift or Key.LWin or Key.RWin)
            return;

        var modifiers = Keyboard.Modifiers;
        if ((modifiers & (ModifierKeys.Control | ModifierKeys.Alt | ModifierKeys.Windows)) == 0 || !TryGetHotkeyKeyName(key, out var mainKey))
        {
            ShowHotkeyError(Localization.Get("HotkeyInvalid", _language));
            return;
        }
        var tokens = new List<string>();
        if (modifiers.HasFlag(ModifierKeys.Control)) tokens.Add("Ctrl");
        if (modifiers.HasFlag(ModifierKeys.Alt)) tokens.Add("Alt");
        if (modifiers.HasFlag(ModifierKeys.Shift)) tokens.Add("Shift");
        if (modifiers.HasFlag(ModifierKeys.Windows)) tokens.Add("Win");
        tokens.Add(mainKey);
        var hotkey = string.Join("+", tokens);
        if (string.Equals(hotkey, "Ctrl+Alt+Shift+S", StringComparison.OrdinalIgnoreCase))
        {
            ShowHotkeyError(Localization.Get("HotkeyReserved", _language));
            return;
        }
        _viewModel.SpeechInterruptHotkey = hotkey;
        _isRecordingHotkey = false;
        Keyboard.ClearFocus();
        ClearHotkeyError();
        UpdateHotkeyDisplay();
        SetDirty();
    }

    private void HotkeyClearButton_Click(object sender, RoutedEventArgs e)
    {
        _viewModel.SpeechInterruptHotkey = "";
        ClearHotkeyError();
        UpdateHotkeyDisplay();
        SetDirty();
    }

    private void HotkeyResetButton_Click(object sender, RoutedEventArgs e)
    {
        _viewModel.SpeechInterruptHotkey = DefaultInterruptHotkey;
        ClearHotkeyError();
        UpdateHotkeyDisplay();
        SetDirty();
    }

    private static bool TryGetHotkeyKeyName(Key key, out string name)
    {
        if (key >= Key.A && key <= Key.Z)
        {
            name = key.ToString();
            return true;
        }
        if (key >= Key.D0 && key <= Key.D9)
        {
            name = ((int)key - (int)Key.D0).ToString();
            return true;
        }
        if (key >= Key.F1 && key <= Key.F24)
        {
            name = key.ToString();
            return true;
        }
        name = key switch
        {
            Key.Left => "Left", Key.Up => "Up", Key.Right => "Right", Key.Down => "Down",
            Key.Home => "Home", Key.End => "End", Key.PageUp => "PageUp", Key.PageDown => "PageDown",
            Key.Insert => "Insert", Key.Delete => "Delete", Key.Space => "Space", Key.Tab => "Tab",
            _ => ""
        };
        return name.Length > 0;
    }

    private void UpdateHotkeyDisplay()
    {
        if (_isRecordingHotkey) return;
        HotkeyRecorderTextBox.Text = string.IsNullOrWhiteSpace(_viewModel.SpeechInterruptHotkey)
            ? Localization.Get("HotkeyNotSet", _language)
            : _viewModel.SpeechInterruptHotkey;
    }

    private void ShowHotkeyError(string message)
    {
        HotkeyErrorText.Text = message;
        HotkeyErrorText.Visibility = Visibility.Visible;
        SetStatusMessage(message, (Brush)FindResource("ErrorBrush"));
    }

    private void ClearHotkeyError()
    {
        HotkeyErrorText.Text = "";
        HotkeyErrorText.Visibility = Visibility.Collapsed;
    }

    private void ApplyHotkeyState(HotkeyStateSnapshot state)
    {
        if (!state.IsError) return;
        var key = state.Status switch
        {
            "conflict" => "HotkeyConflict",
            "invalid" => "HotkeyInvalid",
            "stale" => "HotkeyListenerStale",
            _ => "HotkeyListenerFailed"
        };
        ShowHotkeyError(Localization.Get(key, _language));
    }

    private void CollectionItemChanged(object? sender, PropertyChangedEventArgs e)
    {
        SetDirty();
        if (sender is PathRowViewModel)
        {
            UpdateDependencyState();
        }
    }

    private void SetDirty()
    {
        if (_isApplying) return;
        _isDirty = true;
        SetStatus("Dirty", (Brush)FindResource("WarningBrush"));
    }

    private void UpdateStateLabels()
    {
        SpeechStateText.Text = Localization.Get(_viewModel.SpeechEnabled ? "Enabled" : "Disabled", _language);
        SpeechStateText.Foreground = _viewModel.SpeechEnabled ? (Brush)FindResource("SuccessBrush") : (Brush)FindResource("MutedBrush");
        ResponseStateText.Text = Localization.Get(_viewModel.ResponseEnabled ? "Enabled" : "Disabled", _language);
        ResponseStateText.Foreground = _viewModel.ResponseEnabled ? (Brush)FindResource("SuccessBrush") : (Brush)FindResource("MutedBrush");
    }

    private void StartSpeechStatePolling()
    {
        if (_speechStateTimer is not null) return;
        _speechStateTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(500) };
        _speechStateTimer.Tick += async (_, _) => await RefreshSpeechStateAsync();
        _speechStateTimer.Start();
        _ = RefreshSpeechStateAsync();
    }

    private async Task RefreshSpeechStateAsync()
    {
        if (_speechStateReadInFlight) return;
        _speechStateReadInFlight = true;
        try
        {
            var state = await _store.GetSpeechStateAsync();
            _lastSpeechState = state;
            ApplySpeechState(state);
        }
        catch
        {
            // Speech feedback is optional and must not interrupt settings operations.
        }
        finally
        {
            _speechStateReadInFlight = false;
        }
    }

    private void ApplySpeechState(SpeechStateSnapshot state)
    {
        var stateKey = state.State switch
        {
            "queued" => "SpeechQueued",
            "generating" => "SpeechGenerating",
            "playing" => "SpeechPlaying",
            "completed" => "SpeechCompleted",
            "failed" => "SpeechFailed",
            "cancelled" => "SpeechCancelled",
            _ => "SpeechIdle"
        };
        var stateBrushKey = state.State switch
        {
            "playing" => "SuccessBrush",
            "generating" or "queued" => "AccentBrush",
            "failed" => "ErrorBrush",
            "cancelled" => "MutedBrush",
            "completed" => "SuccessBrush",
            _ => "MutedBrush"
        };
        var brush = (Brush)FindResource(stateBrushKey);
        SpeechFeedbackStateText.Text = Localization.Get(stateKey, _language);
        SpeechFeedbackStateText.Foreground = brush;
        SpeechFeedbackDot.Fill = brush;
        SpeechFeedbackTaskText.Text = string.IsNullOrWhiteSpace(state.TaskName) ? "" : state.TaskName;

        var detail = state.IsActive ? state.CurrentText : state.Message;
        if (string.IsNullOrWhiteSpace(detail))
        {
            detail = state.State == "idle"
                ? Localization.Get("SpeechIdleDetail", _language)
                : Localization.Get("SpeechStateUnavailable", _language);
        }
        SpeechFeedbackText.Text = detail;
        StopSpeechButton.IsEnabled = state.IsActive && !_stopSpeechInFlight;
        StopSpeechButton.Visibility = state.IsActive ? Visibility.Visible : Visibility.Collapsed;
        SpeechProgressTrack.Visibility = state.IsActive && state.ChunkCount > 0 ? Visibility.Visible : Visibility.Collapsed;
        UpdateSpeechProgressWidth(state);
    }

    private void UpdateSpeechProgressWidth(SpeechStateSnapshot state)
    {
        if (state.ChunkCount <= 0 || SpeechProgressTrack.ActualWidth <= 0)
        {
            SpeechProgressFill.Width = 0;
            return;
        }
        var index = Math.Clamp(state.ChunkIndex, 0, state.ChunkCount);
        SpeechProgressFill.Width = SpeechProgressTrack.ActualWidth * index / state.ChunkCount;
    }

    private void SpeechProgressTrack_SizeChanged(object sender, SizeChangedEventArgs e) => UpdateSpeechProgressWidth(_lastSpeechState);

    private async void StopSpeechButton_Click(object sender, RoutedEventArgs e)
    {
        if (_stopSpeechInFlight) return;
        _stopSpeechInFlight = true;
        StopSpeechButton.IsEnabled = false;
        try
        {
            await _store.StopSpeechAsync();
            SetStatus("SpeechCancelled", (Brush)FindResource("MutedBrush"));
            await RefreshSpeechStateAsync();
        }
        catch (Exception exception)
        {
            SetStatusMessage(exception.Message, (Brush)FindResource("ErrorBrush"));
        }
        finally
        {
            _stopSpeechInFlight = false;
            ApplySpeechState(_lastSpeechState);
        }
    }

    private async void SaveButton_Click(object sender, RoutedEventArgs e) => await SaveDraftAsync();

    private async Task<bool> SaveDraftAsync()
    {
        if (_snapshot is null) return false;
        SettingsDraft draft;
        try
        {
            draft = BuildDraftPreservingHiddenValues();
        }
        catch (Exception exception)
        {
            SetStatusMessage(exception.Message, (Brush)FindResource("ErrorBrush"));
            await ShowPromptAsync(Localization.Get("Error", _language), Localization.Get("Validation", _language), Localization.Get("Cancel", _language), "", Localization.Get("Cancel", _language), false);
            return false;
        }

        SetStatus("Saving", (Brush)FindResource("AccentBrush"));
        SaveButton.IsEnabled = false;
        try
        {
            var result = await _store.SaveAsync(draft, _snapshot.Stamp, false);
            if (!result.Ok && result.Code == "conflict")
            {
                var prompt = new PromptWindow(
                    Localization.Get("ConflictTitle", _language),
                    Localization.Get("Conflict", _language),
                    Localization.Get("Yes", _language),
                    Localization.Get("No", _language),
                    Localization.Get("Cancel", _language)) { Owner = this };
                ShowPromptDialog(prompt);
                if (prompt.Result == PromptResult.Secondary)
                {
                    await ReloadSnapshotAsync();
                    return false;
                }
                if (prompt.Result != PromptResult.Primary) return false;
                result = await _store.SaveAsync(draft, _snapshot.Stamp, true);
            }
            if (!result.Ok && result.Code is "hotkey-validation" or "hotkey-conflict" or "hotkey-apply-failed")
            {
                var key = result.Code switch
                {
                    "hotkey-conflict" => "HotkeyConflict",
                    "hotkey-apply-failed" => "HotkeyApplyFailed",
                    _ => "HotkeyInvalid"
                };
                ShowHotkeyError(Localization.Get(key, _language));
                return false;
            }
            if (!result.Ok) throw new SettingsBrokerException(result.Code, result.Message);
            _snapshot.Draft = CloneDraft(draft);
            _snapshot.Stamp = result.Stamp;
            _snapshot.HotkeyState = result.HotkeyState;
            _baseDraft = CloneDraft(draft);
            _isDirty = false;
            if (result.HotkeyState.IsError)
            {
                ApplyHotkeyState(result.HotkeyState);
            }
            else
            {
                ClearHotkeyError();
                SetStatus("Saved", (Brush)FindResource("SuccessBrush"));
            }
            return true;
        }
        catch (Exception exception)
        {
            SetStatusMessage(exception.Message, (Brush)FindResource("ErrorBrush"));
            return false;
        }
        finally
        {
            SaveButton.IsEnabled = true;
        }
    }

    private SettingsDraft BuildDraftPreservingHiddenValues()
    {
        var draft = _viewModel.BuildDraft();
        var baseDraft = _baseDraft ?? new SettingsDraft();
        draft.SettingsSchemaVersion = baseDraft.SettingsSchemaVersion;
        draft.UiLanguage = _languagePreference;
        draft.Enabled = baseDraft.Enabled;
        draft.Sound = baseDraft.Sound;
        draft.SpeechVoice = baseDraft.SpeechVoice;
        draft.EventSwitches = new Dictionary<string, bool>(baseDraft.EventSwitches, StringComparer.OrdinalIgnoreCase);
        return draft;
    }

    private async void RestoreButton_Click(object sender, RoutedEventArgs e)
    {
        if (_snapshot is null) return;
        var prompt = new PromptWindow(Localization.Get("RestoreTitle", _language), Localization.Get("ConfirmRestore", _language), Localization.Get("Yes", _language), "", Localization.Get("Cancel", _language), false) { Owner = this };
        ShowPromptDialog(prompt);
        if (prompt.Result != PromptResult.Primary) return;
        _baseDraft = CloneDraft(_snapshot.Defaults);
        var defaultsSnapshot = new SettingsSnapshot { Draft = CloneDraft(_snapshot.Defaults), Defaults = _snapshot.Defaults, Paths = _snapshot.Paths, Health = _snapshot.Health, VoiceOptions = _snapshot.VoiceOptions };
        _viewModel.ApplySnapshot(defaultsSnapshot);
        ApplyControlsFromViewModel();
        SetDirty();
    }

    private async void CleanupButton_Click(object sender, RoutedEventArgs e)
    {
        var prompt = new PromptWindow(Localization.Get("CleanupTitle", _language), Localization.Get("ConfirmCleanup", _language), Localization.Get("Yes", _language), "", Localization.Get("Cancel", _language), false) { Owner = this };
        ShowPromptDialog(prompt);
        if (prompt.Result != PromptResult.Primary) return;
        try
        {
            var result = await _store.CleanupBackupsAsync();
            if (!result.Ok) throw new SettingsBrokerException(result.Code, result.Message);
            SetStatusMessage($"{Localization.Get("Cleanup", _language)} · {result.Count}", (Brush)FindResource("SuccessBrush"));
        }
        catch (Exception exception) { SetStatusMessage(exception.Message, (Brush)FindResource("ErrorBrush")); }
    }

    private async void TestButton_Click(object sender, RoutedEventArgs e)
    {
        if (_testCancellation is not null)
        {
            _testCancellation.Cancel();
            return;
        }
        var pythonPath = GetConfiguredTestPath("edgeTtsPython");
        var playerPath = GetConfiguredTestPath("edgeTtsPlayer");
        if (!File.Exists(pythonPath) || !File.Exists(playerPath))
        {
            SetStatus("NoDependency", (Brush)FindResource("WarningBrush"));
            return;
        }
        _testCancellation = new CancellationTokenSource();
        TestButton.Content = _language == "en" ? "Cancel test" : "取消测试";
        TestButton.IsEnabled = true;
        SetStatus("Testing", (Brush)FindResource("AccentBrush"));
        try
        {
            await _store.TestVoiceAsync(new TestVoiceRequest
            {
                Voice = _viewModel.SelectedVoice,
                Rate = _viewModel.EdgeRate,
                Volume = _viewModel.EdgeVolume,
                Pitch = _viewModel.EdgePitch,
                PythonPath = pythonPath,
                PlayerPath = playerPath
            }, _testCancellation.Token);
            SetStatus("TestDone", (Brush)FindResource("SuccessBrush"));
        }
        catch (OperationCanceledException) { SetStatus("TestCancelled", (Brush)FindResource("MutedBrush")); }
        catch (Exception exception) { SetStatusMessage(exception.Message, (Brush)FindResource("ErrorBrush")); }
        finally
        {
            _testCancellation.Dispose();
            _testCancellation = null;
            TestButton.Content = Localization.Get("Test", _language);
            UpdateDependencyState();
        }
    }

    private void BrowsePath_Click(object sender, RoutedEventArgs e)
    {
        if (sender is not Button button || button.Tag is not string kind) return;
        var dialog = new OpenFileDialog { CheckFileExists = true, Multiselect = false, Filter = kind == "edgeTtsPython" ? "Python (python.exe)|python.exe|All files|*.*" : kind == "edgeTtsPlayer" ? "Audio player (ffplay.exe or .ps1)|ffplay.exe;*.ps1|All files|*.*" : "Executable files|*.exe|All files|*.*" };
        if (dialog.ShowDialog(this) != true) return;
        var row = _viewModel.PathRows.FirstOrDefault(item => item.Kind == kind);
        if (row is null) return;
        row.Auto = false;
        row.Path = dialog.FileName;
        row.Health = dialog.FileName;
        row.Healthy = File.Exists(dialog.FileName);
        UpdateDependencyState();
    }

    private async Task ReloadSnapshotAsync()
    {
        _isApplying = true;
        _snapshot = await _store.LoadAsync();
        _baseDraft = CloneDraft(_snapshot.Draft);
        _languagePreference = _snapshot.Draft.UiLanguage;
        _viewModel.ApplySnapshot(_snapshot);
        ApplyLanguage();
        ApplyControlsFromViewModel();
        _isDirty = false;
        SetStatus("Ready", (Brush)FindResource("MutedBrush"));
        ApplyHotkeyState(_snapshot.HotkeyState);
        _isApplying = false;
    }

    private void UpdateDependencyState()
    {
        var ready = File.Exists(GetConfiguredTestPath("edgeTtsPython")) && File.Exists(GetConfiguredTestPath("edgeTtsPlayer"));
        TestButton.IsEnabled = ready || _testCancellation is not null;
    }

    private string GetConfiguredTestPath(string kind)
    {
        var row = _viewModel.PathRows.FirstOrDefault(item => item.Kind == kind);
        return row?.Path ?? "";
    }

    private void SetStatus(string key, Brush color)
    {
        StatusText.Text = Localization.Get(key, _language);
        StatusText.Foreground = color;
        StatusDot.Fill = color;
        if (key is not "Dirty") AnimateStatusFeedback();
    }

    private void SetStatusMessage(string message, Brush color)
    {
        StatusText.Text = message;
        StatusText.Foreground = color;
        StatusDot.Fill = color;
        AnimateStatusFeedback();
    }

    private void AnimateStatusFeedback()
    {
        if (_reducedMotion)
        {
            StatusPanel.BeginAnimation(UIElement.OpacityProperty, null);
            StatusDotScale.BeginAnimation(ScaleTransform.ScaleXProperty, null);
            StatusDotScale.BeginAnimation(ScaleTransform.ScaleYProperty, null);
            StatusPanel.Opacity = 1;
            StatusDotScale.ScaleX = 1;
            StatusDotScale.ScaleY = 1;
            return;
        }

        var ease = new CubicEase { EasingMode = EasingMode.EaseOut };
        StatusPanel.BeginAnimation(UIElement.OpacityProperty, new DoubleAnimation(0.72, 1, new Duration(TimeSpan.FromMilliseconds(160))) { EasingFunction = ease });
        StatusDotScale.BeginAnimation(ScaleTransform.ScaleXProperty, new DoubleAnimation(0.88, 1, new Duration(TimeSpan.FromMilliseconds(160))) { EasingFunction = ease });
        StatusDotScale.BeginAnimation(ScaleTransform.ScaleYProperty, new DoubleAnimation(0.88, 1, new Duration(TimeSpan.FromMilliseconds(160))) { EasingFunction = ease });
    }

    private Task<PromptResult> ShowPromptAsync(string title, string message, string primary, string secondary, string cancel, bool showSecondary)
    {
        var prompt = new PromptWindow(title, message, primary, secondary, cancel, showSecondary) { Owner = this };
        return Task.FromResult(ShowPromptDialog(prompt));
    }

    private PromptResult ShowPromptDialog(PromptWindow prompt)
    {
        ShowModalScrim();
        try
        {
            prompt.ShowDialog();
            return prompt.Result;
        }
        finally
        {
            HideModalScrim();
        }
    }

    private void ShowModalScrim()
    {
        var snapshot = CaptureBlurredWindowContent();
        if (snapshot is not null)
        {
            ModalBackdropSnapshot.Source = snapshot;
            ModalBackdropSnapshot.Visibility = Visibility.Visible;
            // Keep the live visual tree out of the modal composition. The
            // snapshot preserves the glass/blur appearance without making a
            // transparent WPF window redraw its full tree for every frame.
            WindowContent.Visibility = Visibility.Hidden;
        }
        ModalScrim.Visibility = Visibility.Visible;
        if (_reducedMotion)
        {
            ModalScrim.Opacity = 1;
            return;
        }

        ModalScrim.Opacity = 0;
        ModalScrim.BeginAnimation(UIElement.OpacityProperty, new DoubleAnimation(0, 1, new Duration(TimeSpan.FromMilliseconds(ModalScrimDurationMilliseconds)))
        {
            EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut }
        });
    }

    private void HideModalScrim()
    {
        ModalScrim.BeginAnimation(UIElement.OpacityProperty, null);
        ModalScrim.Opacity = 0;
        ModalScrim.Visibility = Visibility.Collapsed;
        ModalBackdropSnapshot.Visibility = Visibility.Collapsed;
        ModalBackdropSnapshot.Source = null;
        WindowContent.Visibility = Visibility.Visible;
    }

    private BitmapSource? CaptureBlurredWindowContent()
    {
        var size = WindowSurface.RenderSize;
        if (size.Width <= 0 || size.Height <= 0) return null;

        var dpi = VisualTreeHelper.GetDpi(WindowSurface);
        var pixelWidth = Math.Max(1, (int)Math.Ceiling(size.Width * dpi.DpiScaleX));
        var pixelHeight = Math.Max(1, (int)Math.Ceiling(size.Height * dpi.DpiScaleY));
        var raw = new RenderTargetBitmap(pixelWidth, pixelHeight, dpi.PixelsPerInchX, dpi.PixelsPerInchY, PixelFormats.Pbgra32);
        raw.Render(WindowSurface);

        var blurImage = new Image
        {
            Source = raw,
            Width = size.Width,
            Height = size.Height,
            Stretch = Stretch.Fill,
            Effect = new BlurEffect
            {
                Radius = ModalSnapshotBlurRadius,
                KernelType = KernelType.Gaussian,
                RenderingBias = RenderingBias.Performance
            }
        };
        blurImage.Measure(size);
        blurImage.Arrange(new Rect(new Point(0, 0), size));

        var blurred = new RenderTargetBitmap(pixelWidth, pixelHeight, dpi.PixelsPerInchX, dpi.PixelsPerInchY, PixelFormats.Pbgra32);
        blurred.Render(blurImage);
        blurred.Freeze();
        return blurred;
    }

    private void Header_MouseLeftButtonDown(object sender, MouseButtonEventArgs e)
    {
        if (e.ChangedButton != MouseButton.Left) return;
        if (e.OriginalSource is DependencyObject source && FindVisualParent<ButtonBase>(source) is not null) return;
        if (e.ClickCount == 2) ToggleMaximize();
        else if (e.ButtonState == MouseButtonState.Pressed) DragMove();
    }

    private void MinimizeButton_Click(object sender, RoutedEventArgs e) => WindowState = WindowState.Minimized;
    private void MaximizeButton_Click(object sender, RoutedEventArgs e) => ToggleMaximize();
    private void CloseButton_Click(object sender, RoutedEventArgs e) => Close();
    private void ToggleMaximize() => WindowState = WindowState == WindowState.Maximized ? WindowState.Normal : WindowState.Maximized;

    private void Window_Closing(object? sender, CancelEventArgs e)
    {
        if (_allowClose || !_isDirty)
        {
            _speechStateTimer?.Stop();
            WindowMaterialService.Dispose(this);
            return;
        }
        e.Cancel = true;
        Dispatcher.BeginInvoke(new Action(async () =>
        {
            if (await SaveDraftAsync())
            {
                _allowClose = true;
                Close();
            }
        }), DispatcherPriority.Background);
    }

    private static SettingsDraft CloneDraft(SettingsDraft draft)
    {
        return JsonSerializer.Deserialize<SettingsDraft>(JsonSerializer.Serialize(draft)) ?? new SettingsDraft();
    }

    private static IEnumerable<T> FindVisualChildren<T>(DependencyObject dependencyObject) where T : DependencyObject
    {
        if (dependencyObject is null) yield break;
        for (var i = 0; i < VisualTreeHelper.GetChildrenCount(dependencyObject); i++)
        {
            var child = VisualTreeHelper.GetChild(dependencyObject, i);
            if (child is T typedChild) yield return typedChild;
            foreach (var descendant in FindVisualChildren<T>(child)) yield return descendant;
        }
    }

    private static T? FindVisualParent<T>(DependencyObject child) where T : DependencyObject
    {
        var parent = VisualTreeHelper.GetParent(child);
        while (parent is not null)
        {
            if (parent is T match) return match;
            parent = VisualTreeHelper.GetParent(parent);
        }
        return null;
    }
}
