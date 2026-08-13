# Architecture

## Event flow

Codex turn event
    -> global config.toml notify command
    -> codex-notify.ps1
    -> explicit status or text classification
    -> independent sound decision
    -> Markdown cleanup and independent speech decisions
    -> atomic latest speech-job.json replacement
    -> on-demand codex-speech-worker.ps1
    -> paragraph/sentence chunks
    -> Edge TTS with timeout and one retry
    -> prefetch the next chunk while the current chunk plays
    -> temporary MP3
    -> ffplay or the built-in Windows MediaPlayer fallback
    -> atomic speech-state.json update for the WPF feedback surface
    -> cleanup

The public installation path is:

GitHub checkout
    -> build-notify-ui.ps1
    -> runtime/ui (framework-dependent WPF publish)
    -> install-notifications.ps1
    -> validated deploy-notify.ps1
    -> user-level .codex\notify runtime
    -> GUI shortcut

The installer does not edit config.toml. The user keeps control of the Codex notify registration.

The notification adapter keeps the original single JSON argument interface. It forwards the native notification in a best-effort background process, evaluates local sound and speech independently, submits the latest speech task, and returns without waiting for TTS or ffplay. A notification failure never blocks the Codex task.

Codex may emit the legacy `agent-turn-complete` notify event for spawned subagents as well as the top-level user thread. The adapter classifies the source from an explicit payload marker when available; for the current legacy payload it uses `thread-id` to locate local session metadata and checks `thread_source`. Confirmed subagent events still go to the native helper, but their local sound, status speech, and response speech are each gated by `subagentChannels.sound`, `subagentChannels.statusSpeech`, and `subagentChannels.responseSpeech`. All three defaults are false. If the source cannot be confirmed as either `user` or `subagent`, the adapter keeps the native helper path but strictly suppresses all three local audio channels.

The optional `plugins/codex-sentence-feedback` spike is outside the production notification path. It listens to Codex `Stop`, receives `last_assistant_message`, creates a cleaned sentence map, writes the latest probe state under the plugin's `PLUGIN_DATA`, and returns a non-blocking `systemMessage`. The hook has no contract for accessing the rendered Codex reply DOM; production inline highlighting must not depend on this probe.

## Runtime components

| Component | Responsibility |
| --- | --- |
| config.toml | Registers the external Codex notify command |
| runtime/codex-notify.ps1 | Parses the event, classifies status, cleans text, plays the local sound, and submits a speech task |
| runtime/notify-paths.ps1 | Discovers Python, ffplay, the built-in Windows MediaPlayer fallback, and the optional native helper without personal paths |
| runtime/codex-speech-worker.ps1 | Owns the latest task, chunking, TTS timeout/retry, next-chunk prefetch, player process, and cleanup |
| runtime/configure-notifications-gui.ps1 | Loads, validates, migrates, backs up, and edits the user's settings through the WinForms configuration window |
| ui-wpf/ | WPF source for the current settings surface: sidebar navigation, Basic/Advanced pages, custom title bar, status bar, and motion |
| runtime/ui/ | Published framework-dependent WPF executable copied by deployment; it is not part of the notification event path |
| runtime/configure-notifications-settings-broker.ps1 | Hidden PowerShell adapter called by WPF; owns settings load/save/backup/conflict semantics and online voice test/cleanup |
| settings.json | Stores user voice, event, timing, length, and speech interrupt hotkey choices; deployment preserves it |
| hotkey-state.json | Publishes listener registration, conflict, invalid-setting, stopped, and stale-PID diagnostics without speech text |
| speech-state.json | Publishes queued/generating/playing/completed/failed state for the WPF feedback surface; current text is cleared outside active playback |
| runtime/settings.template.json | Documents default settings for a new installation |
| runtime/codex-edge-tts.py | Converts text to MP3 through edge-tts |
| plugins/codex-sentence-feedback | Optional Stop-hook capability probe; not part of production notification or playback |
| ffplay.exe / codex-audio-player.ps1 | Play one temporary audio file and expose a stoppable process; the PowerShell fallback uses Windows WPF `MediaPlayer` when ffplay is unavailable |
| stop-codex-speech.ps1 | Removes the current task and stops the exact audio-player PID |
| codex-speech-hotkey.ps1 | Registers the configurable speech interrupt hotkey and fixed Ctrl+Alt+Shift+S listener exit hotkey; publishes registration state |
| codex-speech-hotkey-settings.ps1 | Normalizes supported shortcut strings and probes Windows global-hotkey availability for the listener and settings broker |
| deploy-notify.ps1 | Validates, backs up, deploys, verifies, and rolls back runtime files; a verified running hotkey listener is stopped before replacement and restored afterward |
| install-notifications.ps1 | Runs deployment, creates settings when needed, checks dependencies, and creates shortcuts |
| uninstall-notifications.ps1 | Removes project-managed runtime files and shortcuts while preserving user settings and backups |

## Status classification

If a known value exists in status, eventStatus, category, event, or result, the adapter uses it. Unknown values are ignored. The fallback text order is needs-input, cancelled, failed, partial, completed.

## Text and chunk policy

Speech text comes from last-assistant-message. The adapter removes Markdown emphasis, links, inline formatting, list markers, and fenced code content. speechMaxCharacters = 0 keeps the cleaned response complete. The worker then splits the response by paragraph, then sentence, with a default maximum of 600 characters per speech chunk.

For Edge TTS, the worker generates the first chunk before playback, then starts generating the next chunk while the current audio is playing. The next chunk is retained only until it is played or the task is cancelled; a failed prefetch continues with the configured remaining retry attempt. This overlaps network generation with playback without allowing two audio players to run at once.

The worker publishes a small atomic `speech-state.json` protocol with the latest task, lifecycle state, chunk index/count, and current chunk text. The WPF settings surface reads this file directly at a low polling rate and routes interruption through the hidden settings broker. Current chunk text is written only while generating or playing; completion, failure, and manual interruption clear it. This is a chunk-level feedback surface, not a claim that the Codex reply DOM is available for inline highlighting.

Sound, status speech, and response speech are independent event channels. A task may contain only a status, only a response, or both. Confirmed subagent status speech uses the explicit `子 agent` wording, and subagent response speech reuses the main response cleanup, maximum-length, and chunking policy.

The settings window edits a settings draft. Save or close validates ranges, preserves unknown fields, detects an external file change, creates a timestamped backup, and atomically writes the active settings. A settings schema version supports additive migration. The active settings file is user-local and is not a repository artifact.

The public `speechInterruptHotkey` setting is a canonical string such as `Ctrl+Alt+S`; an empty string disables the global interrupt. Missing version-2 fields migrate to the default. The WPF Basic page records supported combinations while the PowerShell fallback menu accepts the same grammar. The settings broker rejects invalid, reserved, or occupied combinations before writing. If a running listener must adopt a changed key, save is transactional across settings and listener restart: a post-write registration failure restores the previous settings and listener. A stopped listener remains stopped.

The WPF settings surface is a presentation client. Every settings operation starts a short-lived hidden PowerShell 7 broker process with `UseShellExecute = false`, `CreateNoWindow = true`, and a JSON envelope. The broker is the only writer of settings.json, so the old WinForms source and the WPF surface share one persistence contract. The WPF process never changes the public Codex notify command or waits for TTS.

The GUI calls the shared audio timing field `soundMode` “audio trigger timing” because the setting gates both local notification sound and speech. The runtime keeps the field name for compatibility.

## Interrupt and latest-task policy

The latest task replaces the pending task. The worker checks the task ID during TTS generation and playback. A replacement or manual stop cancels the current process and drops all remaining chunks.

speech.pid identifies the current ffplay or built-in audio-player process. speech-worker.pid identifies the on-demand worker. The worker exits after two seconds without a task. Both files are removed when their owner exits.
The stop script also removes speech-state.json so interrupted text is not retained.

The listener always reserves Ctrl+Alt+Shift+S for exit. Invalid, disabled, or externally occupied interrupt settings do not replace that fixed exit path. Registration lifecycle is written atomically to hotkey-state.json; the PID and process-start token prevent a stale or reused PID from being treated as an owned listener process.

Deployment snapshots whether that token-verified listener is running, stops it before replacing scripts, and starts the deployed listener only when the previous listener was running. A deployment or listener-start failure restores both the backed-up runtime and the previous listener; an already stopped listener remains stopped.

## Failure policy

Each Edge TTS chunk has a 30-second timeout and one retry after one second. If the retry fails, the worker stops the remaining chunks. Sound and Codex notification forwarding remain best effort and cannot block the Codex task.
