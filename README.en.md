# Codex Notifications and Speech

[简体中文](README.md) | [English](README.en.md)

This is the Windows project for Codex notifications, online neural speech, and interruptible speech playback.

## Capabilities

- Sends a Windows notification when a Codex turn ends.
- Preserves the original single-JSON-argument notify interface and returns quickly.
- Reads Codex replies with Microsoft Edge Neural TTS.
- Provides a WPF settings window with Chinese/English switching, event matrices, live speech feedback, and short interruptible transitions.
- Splits a cleaned response by paragraphs and sentences. The default maximum is 600 characters per speech chunk and can be changed in settings.
- Prefetches the next Edge TTS chunk while the current chunk plays.
- Controls notification sound, status speech, and response speech independently for five event categories.
- Provides independent Basic-page sound, status-speech, and response-speech switches for confirmed subagents; native system notifications remain unchanged.
- Keeps all local audio silent when the session source cannot be confirmed, while confirmed user threads retain normal speech settings.
- Replaces an older pending speech task when a newer task arrives.
- Uses a 30-second default Edge TTS timeout and one retry; both values are configurable.
- Removes Markdown emphasis, links, list markers, and fenced code before speech.
- Uses `Ctrl+Alt+S` to stop speech by default. The shortcut can be changed or disabled.
- Uses `Ctrl+Alt+Shift+S` to exit the hotkey listener.

## Quick start

```powershell
git clone https://github.com/SuMuxi233/codex-notify-project.git
Set-Location .\codex-notify-project
```

The full WPF installation requires Windows, PowerShell 7, and the .NET 10 Desktop Runtime. Edge online speech is enabled by default, so Python and `edge-tts` are required when using the Edge engine or the online voice test. The system speech engine does not require those dependencies.

If you use Edge online speech, install `edge-tts` into the Python installation that the project will discover or that you will select in the settings window:

```powershell
python -m pip install edge-tts
```

Use `py` instead of `python` when that is the launcher available on your system. FFmpeg `ffplay` is optional; when it is unavailable, playback falls back to the deployed Windows WPF `MediaPlayer` process.

Build the WPF settings surface before installing the runtime:

```powershell
pwsh -File .\build-notify-ui.ps1
pwsh -File .\install-notifications.ps1
```

The installer deploys the runtime, creates a desktop shortcut, and asks whether to create a Start Menu shortcut. It preserves user settings and does not edit Codex's `config.toml`.

Uninstall with:

```powershell
pwsh -File .\uninstall-notifications.ps1
```

Uninstall removes only project-managed runtime files and shortcuts. User settings and backups are preserved.

## Register the Codex notify hook

The installer intentionally does not overwrite `%USERPROFILE%\.codex\config.toml`, because it may already contain native notification forwarding or another user-defined command chain. After the first installation, confirm that the existing `notify` configuration:

- includes the `turn-ended` event;
- ultimately invokes PowerShell 7 with `%USERPROFILE%\.codex\notify\codex-notify.ps1`;
- preserves your existing native-notification forwarding through the existing wrapper or project settings.

This read-only check searches for the two required markers:

```powershell
$config = Join-Path $env:USERPROFILE '.codex\config.toml'
Select-String -Path $config -Pattern 'turn-ended|codex-notify\.ps1'
```

`deploy-notify.ps1` performs the same marker check before deployment. Codex versions may use different TOML shapes, so keep the wrapper and argument chain already used by your local configuration instead of replacing the entire file.

## Source and deployment

- Runtime source: [runtime](runtime)
- WPF settings source: [ui-wpf](ui-wpf)
- WPF build script: [build-notify-ui.ps1](build-notify-ui.ps1)
- Deployment script: [deploy-notify.ps1](deploy-notify.ps1)
- Architecture: [docs/architecture.md](docs/architecture.md)
- Operations guide: [docs/operations.md](docs/operations.md)
- License: [LICENSE](LICENSE)

The deployed runtime lives at `%USERPROFILE%\.codex\notify`.

## Optional sentence-feedback plugin

`plugins/codex-sentence-feedback` is an independent hook-only capability probe. It tests whether Codex can pass turn text to a plugin and writes a local sentence map. It is outside the production notification/speech deployment path, does not modify the rendered Codex reply DOM, and does not rewrite the user's marketplace.

Run its isolated test with:

```powershell
pwsh -File .\tests\codex-sentence-feedback-hook.ps1
```

See the [operations guide](docs/operations.md) for the plugin loading and trust steps. The plugin is intentionally non-blocking: a hook failure must not prevent the task from ending.

## User entry points

- Settings window: `Codex Notify Settings.lnk` created by the installer
- Fallback settings menu: `%USERPROFILE%\.codex\notify\configure-notifications.cmd`
- Stop speech: `%USERPROFILE%\.codex\notify\stop-codex-speech.cmd`
- Start the hotkey listener: `%USERPROFILE%\.codex\notify\start-codex-speech-hotkey.cmd`
- Stop the hotkey listener: `%USERPROFILE%\.codex\notify\stop-codex-speech-hotkey.cmd`

The WPF Basic page can record the reading-interrupt shortcut. A shortcut must include Ctrl, Alt, or Win; clearing it disables the global interrupt. Saving rejects an occupied shortcut and does not write the settings. A running listener restarts with a new shortcut after a successful save; a stopped listener remains stopped.

## Runtime paths

- Codex configuration: `%USERPROFILE%\.codex\config.toml`
- Notify adapter: `%USERPROFILE%\.codex\notify\codex-notify.ps1`
- Speech worker: `%USERPROFILE%\.codex\notify\codex-speech-worker.ps1`
- Settings window: `%USERPROFILE%\.codex\notify\ui\CodexNotify.Settings.exe`
- Settings broker: `%USERPROFILE%\.codex\notify\configure-notifications-settings-broker.ps1`
- User settings: `%USERPROFILE%\.codex\notify\settings.json`
- Hotkey diagnostics: `%USERPROFILE%\.codex\notify\hotkey-state.json`
- Edge TTS helper: `%USERPROFILE%\.codex\notify\codex-edge-tts.py`
- Public settings template: `runtime\settings.template.json`

## Privacy

Online speech sends the cleaned speech text to Microsoft's Edge online speech service. The cleaned text is briefly stored in `speech-job.json` for the worker and the current chunk is briefly stored in `speech-state.json` for the open WPF settings window. The job file, state text, and temporary MP3 are cleaned up after playback or interruption. The project does not collect telemetry or automatically check for GitHub updates.

## Public repository boundary

The repository includes `runtime/settings.template.json`, but not user `settings.json`, backups, temporary audio, PID files, `speech-state.json`, or machine-specific absolute paths. Runtime path discovery finds Python, `ffplay`/the system audio fallback, and the optional Codex native helper. A missing native helper only skips native forwarding; it does not block notifications or speech.

## Current limitations

External notify events primarily cover the end of a Codex turn. Recognition of needs-input, failure, cancellation, and partial completion still falls back to the last assistant message when no known structured status is available. Keep the Codex desktop application's own question and permission notifications enabled.
