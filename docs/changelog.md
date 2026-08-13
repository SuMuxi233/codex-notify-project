# Changelog

## 2026-08-11

- Added independent `subagentChannels` controls for confirmed subagent local sound, status speech, and response speech; native helper forwarding remains unchanged, and unknown session sources are strictly silent locally.

## 2026-08-09

- Added a configurable reading interrupt hotkey on the WPF Basic page and PowerShell fallback menu, with schema-2 migration, conflict rejection, transactional listener restart/rollback, fixed listener exit, and visible stale-listener diagnostics.
- Fixed the blank settings window by removing the Windows App SDK Desktop Acrylic target and full-window DWM backdrop from the root WPF HWND; the root now uses a transparent WPF-painted neutral glass backdrop with sheen, translucent panels, and a regression contract for this boundary.
- Neutralized the glass palette so the desktop remains the visual source: colored blooms are now low-saturation accents, while alpha, edge light, and panel separation carry the material.
- Removed the decorative color blooms entirely; the glass surface now uses only neutral alpha layers and functional state colors.
- Increased the neutral glass opacity one step so desktop content remains a quiet texture rather than competing with settings text and controls.
- Smoothed modal playback by applying the owner blur once at 8px, shortening the scrim fade to 150ms, and replacing the 360ms elastic prompt transition with a 220ms ease-out opacity/scale transition.
- Reworked modal compositing after the first performance pass: the owner is now captured into a one-time 12px blurred bitmap snapshot and the transparent prompt surface uses a bitmap cache, preserving the glass depth without re-rasterizing the live window tree every frame.
- Fixed WPF settings persistence by binding editable combo boxes and text fields to the draft properties consumed by `SaveDraftAsync`.
- Added a hidden Windows WPF `MediaPlayer` fallback so Edge TTS can play temporary audio without a separate FFmpeg installation; ffplay remains supported when configured.

## 2026-08-08

- Moved runtime source into the project and added validated backup/rollback deployment.
- Added an on-demand single speech worker with latest-task cancellation.
- Added paragraph/sentence speech chunking, per-chunk timeout, and one retry.
- Made sound, status speech, and response speech independent per event.
- Added domain glossary and architecture decision record.
- Added the experimental Codex sentence-feedback Stop-hook capability probe and isolated hook test.
- Fixed the Windows plugin hook launcher so `%PLUGIN_ROOT%` is resolved inside PowerShell instead of being passed as a quoted `-File` path.
- Added a formal Codex project directory and durable agent instructions.
- Enabled Edge Neural TTS with unlimited cleaned-response reading.
- Added Markdown emphasis cleanup before speech.
- Added automatic previous-playback interruption.
- Added `Ctrl+Alt+S` speech interruption and `Ctrl+Alt+Shift+S` listener exit.
- Added Edge TTS next-chunk prefetch to reduce pauses between speech chunks.
- Added a public-repository-friendly PowerShell 7 WinForms settings window with migration, backup, validation, bilingual labels, and dependency path discovery.
- Added the WPF settings surface with a fixed sidebar, Basic/Advanced pages, custom title bar, rounded controls, event matrix, reduced-motion handling, and a fixed status/action bar.
- Added a hidden PowerShell settings broker for WPF load/save/conflict/backup operations and cancellable online voice tests with temporary-file cleanup.
- Added an atomic speech-state protocol and a WPF live feedback card with current chunk progress and interruption.
- Added an optional Windows App SDK Composition Acrylic root material with activation-aware inactive-window treatment, policy-aware fallback, and matching confirmation-dialog glass.
- Added framework-dependent .NET 10 WPF publishing, deployment verification, runtime prerequisite checks, and WPF/broker smoke tests.
- Added PowerShell install/uninstall scripts, shortcut creation, MIT licensing, and portable runtime defaults without personal paths.
