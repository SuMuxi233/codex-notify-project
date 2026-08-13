# Operations

## Source and deployment

The canonical runtime source is the `runtime` directory in the project checkout:

`<project-root>\runtime`

Deploy it with:

`<project-root>\deploy-notify.ps1`

The WPF settings surface is built before deployment:

```powershell
pwsh -File .\build-notify-ui.ps1
```

This publishes a framework-dependent `win-x64` executable under `runtime\ui`. The target machine must have the .NET 10 Desktop Runtime. The build does not make the app self-contained, so the installed runtime stays small; the installer checks the hard prerequisite before changing the user runtime. Windows App SDK 1.8 is an optional visual enhancement: the installer reports whether it is present but never downloads it or blocks installation when it is absent.

The deploy script validates PowerShell and JSON, checks that config.toml still points to the turn-ended notify adapter, creates a timestamped backup under `%USERPROFILE%\.codex\notify-backups`, deploys the runtime files, and verifies hashes. If the token-verified hotkey listener was running, deployment stops it before replacing scripts and starts the deployed version afterward. A failed post-check or listener restart restores the backed-up runtime files and the previous listener; a listener that was already stopped stays stopped.

The script never writes `%USERPROFILE%\.codex\config.toml`. It never overwrites the active settings.json. The project stores settings.template.json for reference and first-time setup.

## Install and update

Run from the project directory with PowerShell 7:

```powershell
pwsh -File .\install-notifications.ps1
```

The installer checks PowerShell 7, the .NET 10 Desktop Runtime, and the WPF publish output; deploys the validated runtime, creates a desktop shortcut to `ui\CodexNotify.Settings.exe`, and asks whether to create a Start Menu shortcut. It does not download dependencies and does not edit `config.toml`; the root WPF window uses a transparent WPF-painted neutral glass backdrop with translucent panels, so an external Desktop Acrylic target cannot cover its controls. If a speech task is active, the installer stops and asks the user to stop speech first.

Run this to uninstall:

```powershell
pwsh -File .\uninstall-notifications.ps1
```

Uninstall removes only project-managed runtime files and shortcuts. It preserves `settings.json`, settings backups, `config.toml`, and project source.

## Optional Codex sentence-feedback plugin spike

The repository also contains an experimental hook-only plugin at:

`<project-root>\plugins\codex-sentence-feedback`

It is separate from `runtime` deployment. The plugin listens to Codex `Stop`, cleans `last_assistant_message`, writes `sentence-feedback.json` under the plugin's private data directory, and surfaces a short `systemMessage`. Its Windows launcher resolves `PLUGIN_ROOT` inside PowerShell because Codex invokes `commandWindows` through `cmd.exe`; a quoted `%PLUGIN_ROOT%` passed to `pwsh -File` is not a valid script path. It does not change `config.toml`, does not run TTS, and does not inject the rendered reply DOM.

Before testing it in Codex, load the repository plugin through the Codex local-plugin/marketplace flow, review and trust the changed hook definition, then start a new task. Use `/hooks` to confirm that `codex-sentence-feedback` is loaded. The plugin's hook is intentionally non-blocking; a hook failure must not prevent the task from ending.

If PowerShell reports that `codex` is not recognized, the Windows desktop distribution may still provide the CLI at `%USERPROFILE%\.codex\.sandbox-bin\codex.exe`. Use the explicit path:

```powershell
$codexCli = Join-Path $env:USERPROFILE '.codex\.sandbox-bin\codex.exe'
& $codexCli plugin marketplace add '<project-root>'
& $codexCli plugin add codex-sentence-feedback@codex-notify-project
& $codexCli plugin list --marketplace codex-notify-project
```

After an update that changes `hooks/hooks.json`, open `/hooks` and trust the new hook hash once. The current source version is `0.1.1`.

Run the isolated hook test from the project directory:

```powershell
pwsh -File .\tests\codex-sentence-feedback-hook.ps1
```

The expected result is a `PASS` line and a temporary state file containing cleaned prose and sentence records. The temporary test directory is deleted by the test.

## Configure

Open the `Codex Notify Settings` desktop shortcut. The window is a WPF application. It uses two pages:

- Basic: speech, response reading, audio trigger timing, voice, response length, chunk length, and the independent event matrix.
- Advanced: dependency paths, engine, rates, volume, timeout/retry, worker idle time, and needs-reply subtypes.

When the settings window is open, the Basic page also shows a live speech feedback card. It reports whether the latest task is queued, generating, or playing, shows the current speech chunk and chunk progress, and exposes a `Stop reading` action. The card is a WPF fallback surface for playback feedback; it does not modify the Codex reply DOM or claim sentence-level synchronization.

The accepted target material contract is as follows. The published WPF UI uses a transparent WPF glass root: the desktop can show through the window, while a restrained neutral gradient base, a soft ambient layer, a narrow sheen, and translucent in-app panels preserve readability. It does not attach an external Desktop Acrylic target to the WPF HWND because that target can cover the WPF visual tree on some Windows builds. The window follows the Windows language when it is supported and provides a Chinese/English switch. Its visual language is Apple-inspired and follows the Figwright Basic canvas: a fixed left sidebar, a transparent client area with a safe painted glass backdrop, a translucent window material that does not clear to black, a single root glass layer beneath content, translucent in-app panels, compact Basic/Advanced navigation, and purposeful immediate feedback. When the window loses focus, the root backdrop remains glassy but becomes slightly less bright, saturated, and emphasized; the transition is 160–220ms unless reduced motion is enabled. `WindowChrome` owns the native caption drag and eight-direction resize frame; the WPF `Clip`/`WindowChrome`/DWM corner preference share the 18px radius. This keeps the WPF visual tree visible while allowing actual window transparency. Confirmation dialogs use the same transparent painted glass surface over a lightly blurred and dimmed owner window instead of an opaque white or black rectangle; the owner is captured once into a restrained 12px blurred snapshot, while the modal scrim uses a short opacity fade so a transparent window is not forced to recalculate the full live visual tree on every frame. It keeps edits as a settings draft. Clicking Save changes validates, detects external changes, creates a timestamped backup, and writes the active settings atomically. Closing with unsaved changes performs the same save flow. Restore defaults and cleanup actions remain available in the Advanced page footer; cleanup keeps the newest backup and removes older `settings.json` backups after confirmation. New values apply to the next speech job; current speech is not interrupted.

The WPF window launches a hidden, short-lived PowerShell 7 settings broker for each load, save, backup cleanup, and online voice test operation. No console window is shown. Cancelling an online voice test cancels the broker call, stops the exact Python/audio-player processes recorded in the temporary job file, and removes the temporary audio and job directory.

The existing menu remains available as a fallback:

`%USERPROFILE%\.codex\notify\configure-notifications.cmd`

The menu controls speech, response reading, maximum response length, timing, Edge Neural voice, event channels, speech chunk length, and the speech interrupt hotkey.

The WPF Basic page records the **reading interrupt hotkey** directly from the keyboard. A valid shortcut contains Ctrl, Alt, or Win plus one supported main key; Clear disables the global interrupt and Reset default restores Ctrl+Alt+S. Save rejects combinations already registered by another program and keeps the draft and active settings unchanged. When a listener was already running, a successful save restarts it with the new key; a stopped listener stays stopped. The fixed listener exit shortcut is not configurable.

Each event has three independent channels:

- sound: local Windows sound
- status speech: task status such as completed or failed
- response speech: cleaned assistant response

The active settings file is:

`%USERPROFILE%\.codex\notify\settings.json`

Important settings are `speechMaxCharacters = 0` for a complete cleaned response and `speechChunkCharacters = 600` for the default speech chunk size. The GUI offers 300, 600, 800, 1200, and custom chunk lengths.

Python, the audio player, and the native helper paths are automatic by default. The GUI can browse for a path or restore automatic discovery. If ffplay is unavailable, the runtime uses `codex-audio-player.ps1`, a hidden Windows WPF `MediaPlayer` process, so FFmpeg is optional. Missing Python or the `edge-tts` Python dependencies still blocks Edge voice testing until fixed; missing native helper does not block notifications.

## Interrupt

- Ctrl+Alt+S by default: stop current speech and delete the pending speech task. Change or disable it on the WPF Basic page or in the PowerShell fallback menu.
- Ctrl+Alt+Shift+S: exit the hotkey listener.
- Double-click `%USERPROFILE%\.codex\notify\stop-codex-speech.cmd` for a manual stop.
- Double-click `%USERPROFILE%\.codex\notify\start-codex-speech-hotkey.cmd` after a Windows restart to start the listener.

The worker also stops the current task when a newer notification arrives. The newest task wins.

If the interrupt key has no effect, open the settings app and check the inline hotkey warning. `hotkey-state.json` reports registration conflicts and invalid settings; a `hotkey.pid` whose process-start token no longer matches is reported as stale. Start the listener with `start-codex-speech-hotkey.cmd` if it is stopped. Saving settings does not start a listener that was already stopped.

## Maintenance checks

Before handing off a change:

1. Parse every PowerShell script.
2. Parse settings.template.json and the active settings.json.
3. Run the GUI settings model validation and smoke test.
   - `pwsh -File .\tests\notify-subagent-filter-smoke.ps1`
   - `pwsh -File .\tests\gui-settings-migration.ps1`
   - `pwsh -File .\tests\settings-broker-smoke.ps1`
   - `pwsh -File .\tests\wpf-settings-smoke.ps1`
   - `pwsh -File .\tests\wpf-settings-binding-regression.ps1`
   - `pwsh -File .\tests\wpf-speech-feedback-smoke.ps1`
   - `pwsh -File .\tests\hotkey-settings-smoke.ps1`
   - `pwsh -File .\tests\hotkey-listener-smoke.ps1`
   - `pwsh -File .\tests\hotkey-restart-smoke.ps1`
   - `pwsh -File .\tests\wpf-hotkey-settings-smoke.ps1`
   - `pwsh -File .\tests\wpf-material-overlay-regression.ps1`
   - `pwsh -File .\tests\wpf-animation-regression.ps1`
   - `pwsh -File .\tests\audio-player-fallback-smoke.ps1`
4. Run `tests\gui-settings-migration.ps1` and verify missing fields are added and unknown fields are preserved.
5. Run a short Edge TTS playback and verify temporary MP3 cleanup.
6. Submit a short notification through the JSON interface and verify the adapter returns quickly.
7. Test an interrupt and verify the audio-player process, speech.pid, speech-worker.pid, speech-job.json, and speech-state.json are absent or cleared.
8. Run `tests\speech-worker-gap.ps1` and verify the maximum inter-chunk gap stays below its default threshold.
9. Run `tests\speech-state-lifecycle.ps1` and verify the JSON notify adapter returns quickly before interruption cleanup.

The notification adapter classifies confirmed Codex subagent completions using an explicit payload marker or the current legacy payload's `thread-id` and local session metadata. Native helper forwarding remains unchanged. The WPF Basic event matrix adds a `子 agent` row for local sound, status speech, and response speech; these three `subagentChannels` values default to false and can be enabled independently. If the source cannot be confirmed, all local audio channels remain silent.

## Privacy

Online reading sends the cleaned speech text to the Microsoft Edge online speech service. The cleaned text is also held briefly in speech-job.json so the background worker can receive it. The live speech-state.json file includes the current chunk only while it is being generated or played; completion and failure clear the text, and interruption removes the state file. The job file and temporary MP3 files are deleted after playback or interruption.

The project does not collect telemetry or check GitHub for updates. Dependency installation is left to the user.
