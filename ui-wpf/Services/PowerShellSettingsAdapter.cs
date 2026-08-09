using System.Diagnostics;
using System.IO;
using System.Text;
using System.Text.Json;
using CodexNotify.Settings.Models;

namespace CodexNotify.Settings.Services;

public interface ISettingsStore
{
    Task<SettingsSnapshot> LoadAsync(CancellationToken cancellationToken = default);
    Task<SpeechStateSnapshot> GetSpeechStateAsync(CancellationToken cancellationToken = default);
    Task StopSpeechAsync(CancellationToken cancellationToken = default);
    Task<SaveResult> SaveAsync(SettingsDraft draft, string expectedStamp, bool force, CancellationToken cancellationToken = default);
    Task<OperationResult> CleanupBackupsAsync(CancellationToken cancellationToken = default);
    Task TestVoiceAsync(TestVoiceRequest request, CancellationToken cancellationToken = default);
    Task CancelVoiceTestAsync(string jobId, CancellationToken cancellationToken = default);
}

public sealed class PowerShellSettingsAdapter : ISettingsStore
{
    private readonly string _brokerPath;
    private readonly string _speechStatePath;
    private readonly JsonSerializerOptions _jsonOptions = new() { PropertyNameCaseInsensitive = true };

    public PowerShellSettingsAdapter()
    {
        _brokerPath = FindBrokerPath();
        _speechStatePath = Path.Combine(Path.GetDirectoryName(_brokerPath) ?? AppContext.BaseDirectory, "speech-state.json");
    }

    public async Task<SettingsSnapshot> LoadAsync(CancellationToken cancellationToken = default)
    {
        return await InvokeAsync<SettingsSnapshot>("Load", null, cancellationToken);
    }

    public async Task<SpeechStateSnapshot> GetSpeechStateAsync(CancellationToken cancellationToken = default)
    {
        if (!File.Exists(_speechStatePath)) return new SpeechStateSnapshot();
        try
        {
            var raw = await File.ReadAllTextAsync(_speechStatePath, cancellationToken);
            return JsonSerializer.Deserialize<SpeechStateSnapshot>(raw, _jsonOptions) ?? new SpeechStateSnapshot();
        }
        catch (FileNotFoundException)
        {
            return new SpeechStateSnapshot();
        }
        catch (JsonException)
        {
            return new SpeechStateSnapshot();
        }
    }

    public async Task StopSpeechAsync(CancellationToken cancellationToken = default)
    {
        await InvokeAsync<object>("StopSpeech", null, cancellationToken);
    }

    public async Task<SaveResult> SaveAsync(SettingsDraft draft, string expectedStamp, bool force, CancellationToken cancellationToken = default)
    {
        var input = JsonSerializer.Serialize(new { draft, expectedStamp, force }, _jsonOptions);
        var envelope = await InvokeEnvelopeAsync<SaveData>("Save", input, cancellationToken);
        return new SaveResult
        {
            Ok = envelope.Ok,
            Code = envelope.Code,
            Message = envelope.Message,
            Stamp = envelope.Data?.Stamp ?? "",
            BackupPath = envelope.Data?.BackupPath ?? "",
            HotkeyState = envelope.Data?.HotkeyState ?? new HotkeyStateSnapshot()
        };
    }

    public async Task<OperationResult> CleanupBackupsAsync(CancellationToken cancellationToken = default)
    {
        var envelope = await InvokeEnvelopeAsync<OperationData>("CleanupBackups", null, cancellationToken);
        return new OperationResult
        {
            Ok = envelope.Ok,
            Code = envelope.Code,
            Message = envelope.Message,
            Count = envelope.Data?.Count ?? 0
        };
    }

    public async Task TestVoiceAsync(TestVoiceRequest request, CancellationToken cancellationToken = default)
    {
        try
        {
            await InvokeAsync<object>("TestVoice", JsonSerializer.Serialize(request, _jsonOptions), cancellationToken);
        }
        catch (OperationCanceledException)
        {
            try { await CancelVoiceTestAsync(request.JobId); } catch { }
            throw;
        }
    }

    public async Task CancelVoiceTestAsync(string jobId, CancellationToken cancellationToken = default)
    {
        var input = JsonSerializer.Serialize(new { jobId }, _jsonOptions);
        await InvokeAsync<object>("CancelVoiceTest", input, cancellationToken);
    }

    private async Task<T> InvokeAsync<T>(string operation, string? inputJson, CancellationToken cancellationToken)
    {
        var envelope = await InvokeEnvelopeAsync<T>(operation, inputJson, cancellationToken);
        if (!envelope.Ok)
        {
            throw new SettingsBrokerException(envelope.Code, envelope.Message);
        }
        return envelope.Data is null ? default! : envelope.Data;
    }

    private async Task<BrokerEnvelope<T>> InvokeEnvelopeAsync<T>(string operation, string? inputJson, CancellationToken cancellationToken)
    {
        var raw = await InvokeRawAsync(operation, inputJson, cancellationToken);
        return JsonSerializer.Deserialize<BrokerEnvelope<T>>(raw, _jsonOptions)
            ?? throw new InvalidOperationException("The PowerShell settings broker returned no result.");
    }

    public async Task<(string Code, string Message, T? Data)> InvokeResultAsync<T>(string operation, string? inputJson, CancellationToken cancellationToken = default)
    {
        var raw = await InvokeRawAsync(operation, inputJson, cancellationToken);
        var envelope = JsonSerializer.Deserialize<BrokerEnvelope<T>>(raw, _jsonOptions)
            ?? throw new InvalidOperationException("The PowerShell settings broker returned no result.");
        return (envelope.Code, envelope.Message, envelope.Data);
    }

    private async Task<string> InvokeRawAsync(string operation, string? inputJson, CancellationToken cancellationToken)
    {
        var startInfo = new ProcessStartInfo
        {
            FileName = "pwsh.exe",
            UseShellExecute = false,
            CreateNoWindow = true,
            WindowStyle = ProcessWindowStyle.Hidden,
            RedirectStandardInput = true,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            WorkingDirectory = Path.GetDirectoryName(_brokerPath) ?? AppContext.BaseDirectory,
            StandardOutputEncoding = Encoding.UTF8,
            StandardErrorEncoding = Encoding.UTF8
        };
        startInfo.ArgumentList.Add("-NoLogo");
        startInfo.ArgumentList.Add("-NoProfile");
        startInfo.ArgumentList.Add("-NonInteractive");
        startInfo.ArgumentList.Add("-ExecutionPolicy");
        startInfo.ArgumentList.Add("Bypass");
        startInfo.ArgumentList.Add("-File");
        startInfo.ArgumentList.Add(_brokerPath);
        startInfo.ArgumentList.Add("-Operation");
        startInfo.ArgumentList.Add(operation);
        if (!string.IsNullOrWhiteSpace(inputJson))
        {
            startInfo.ArgumentList.Add("-InputJson");
            startInfo.ArgumentList.Add(inputJson);
        }

        using var process = new Process { StartInfo = startInfo, EnableRaisingEvents = true };
        if (!process.Start()) throw new InvalidOperationException("Could not start the PowerShell settings broker.");
        var outputTask = process.StandardOutput.ReadToEndAsync(cancellationToken);
        var errorTask = process.StandardError.ReadToEndAsync(cancellationToken);
        try
        {
            await process.WaitForExitAsync(cancellationToken);
            var output = await outputTask;
            var error = await errorTask;
            if (process.ExitCode != 0 && string.IsNullOrWhiteSpace(output))
            {
                throw new InvalidOperationException(string.IsNullOrWhiteSpace(error) ? "The settings broker failed." : error.Trim());
            }
            return output.Trim();
        }
        catch (OperationCanceledException)
        {
            try { if (!process.HasExited) process.Kill(entireProcessTree: true); } catch { }
            throw;
        }
    }

    private static string FindBrokerPath()
    {
        var fileName = "configure-notifications-settings-broker.ps1";
        var candidates = new List<string> { Path.Combine(AppContext.BaseDirectory, fileName) };
        var cursor = new DirectoryInfo(AppContext.BaseDirectory);
        for (var i = 0; i < 8 && cursor is not null; i++, cursor = cursor.Parent)
        {
            candidates.Add(Path.Combine(cursor.FullName, fileName));
            candidates.Add(Path.Combine(cursor.FullName, "runtime", fileName));
        }
        candidates.Add(Path.Combine(Environment.CurrentDirectory, "runtime", fileName));
        var path = candidates.FirstOrDefault(File.Exists);
        return path ?? throw new FileNotFoundException("The PowerShell settings broker was not found.", fileName);
    }
}

public sealed class OperationData
{
    public int Count { get; set; }
}

public sealed class SettingsBrokerException : Exception
{
    public SettingsBrokerException(string code, string message) : base(message) => Code = code;
    public string Code { get; }
}
