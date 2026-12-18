# Changelog

All notable changes to Freefall are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/).

## Checkpoint 3 - 2026-12-18

### Added

- **Textless Mode (Native Siri Orb)**: floating macOS 26+ `_Glass.siri` orb renderer with pixel-matched exterior drop shadow, 60 FPS Siri animate-in/animate-out curves, live microphone voice-scale undulation, smooth listening-to-thinking morph, no glass backing behind the orb, right-click model/mode menu, persisted drag position with Shift-snap alignment guides, animated mode transitions, and a live **Textless orb scale** slider (`0.5x`–`2.0x`) in Settings.
- **Liquid Glass UI**: native Liquid Glass styling across the command bar and Settings window, configurable **Glass level** (`Subtle`, `Medium`, `Strong`), inline live dictation in the command pill, right-aligned user speech vs. left-aligned responses, compact seconds-only latency display, and automatic panel hide on idle or app switch.
- **Custom Global Shortcut & Voice Controls**: interactive shortcut recorder supporting any modifier+key combination or a standalone modifier key (such as **Right ⌥**), double-tap Option to toggle voice recording, silent startup on launch (recording begins only when triggered by shortcut), and clean dismiss lifecycle (stops listening, pauses active agent runs, and clears screen-edge glow).
- **my-router (LiteLLM, local) Provider & Settings Overhaul**: built-in `litellm` preset (`http://127.0.0.1:4000/v1` with master API key), searchable model picker list (`Search models…`) rendered as clean plain list rows, custom model entry with stretched input + Use button, reworked API key row (masked dots for saved keys, right-aligned field with Save and red Remove buttons, hover info tooltip, and Keychain access group persistence across re-signs), and full-width Refresh models / Test connection status rows.
- **Icons, Highlights & Signing**: adaptive light/dark `AppIcon.icon` compiled via `actool`, updated menu-bar icon, squircle highlights in the system accent color, white arrow cursor badge (`scripts/make_cursor.swift`), single searchable `~/Applications/Freefall.app` install location, and automatic Apple Development / Developer ID signing in `scripts/build_app.sh`.
- OpenCode provider: free models such as DeepSeek V4.1 Flash with no API key, through a local `opencode serve` process with an isolated agent: its one tool, `read`, must ask, and Freefall rejects every request (OpenCode's free models refuse requests that offer no tools). Signed-in OpenCode providers (`github-copilot/<model>`) work too.
- Commands written as DeepSeek tool-call markup are read and run.
- Instant commands: "open Safari", "go to github.com", "new tab", "scroll down" and similar requests run without a model call (Settings > Run simple requests instantly).
- App notes: tips for common apps in what the model sees, plus your own in `AppNotes.json`.
- Progress checks: the model is told when its commands changed nothing, and a task that repeats the same commands without effect stops.
- Settings has a Done button, and Escape closes it.

### Changed

- **MECE Codebase Layout**: reorganized `Sources/FreefallCore` (`Actions/`, `Agent/`, `Observation/`, `Backends/{ClaudeCode,HTTP,OpenCode}/`), `Sources/Freefall` (`App/`, `Providers/`, `CLI/`, `Perception/`, `Actuation/`, `System/{Input,Security,Voice}/`, `UI/{CommandBar,Components,MenuBar,Onboarding,Orb,Overlay,Settings}/`), `Tests/FreefallCoreTests` (mirroring `FreefallCore`), `Resources/` (icons & entitlements), and `.github/` (CI targeting `master` + governance docs).
- The risk gate also asks before OK or Yes in a warning dialog, Return or Space on a focused Send or Delete button, dragging onto the Trash, and typing destructive shell commands.
- Before a click, the target is checked again: a changed role, a label that became risky, or a covering window or dialog cancels the click.

### Fixed

- The command bar cut its conversation, error messages included, down to a one-pixel sliver. Errors now show in full, with Try Again and Settings… buttons.
- Invisible characters (zero-width spaces, direction marks) in on-screen labels could hide a Send or Delete button from the risk gate. They are now removed.

## 0.1.0 - 2026-12-15

First public release.

### Added

- Menu-bar app with a command bar (⌃⌥Space by default) for typed and spoken instructions.
- Real-time agent loop: observe the frontmost app, send it to the model, and run each command the moment its line arrives while the reply is still streaming.
- Line-based action language: `click`, `move`, `drag`, `scroll`, `type`, `set`, `key`, `open`, `wait`, `look`, `say`, `confirm`, `done`, and on-screen drawings (`circle`, `arrow`, `box`, `highlight`, `note`, `draw`, `clear`).
- Steering mid-task, double-Escape stop, and automatic pause when you use the mouse or keyboard.
- "Show me" answers with drawings on screen instead of clicks.
- Perception from the accessibility tree, with screenshots from a warm ScreenCaptureKit stream when the element list isn't enough.
- Voice input that sends at each short pause, and optional spoken replies.
- Model backends:
  - Claude Code CLI, using your Claude subscription, with a warm process and a standby.
  - Anthropic Messages API format: MiniMax, DeepSeek, Kimi (Moonshot), OpenRouter, Anthropic API and any other Anthropic-compatible endpoint.
  - OpenAI Chat Completions format: OpenAI, Google Gemini, Groq, LM Studio and any other OpenAI-compatible endpoint.
  - Ollama's native API for local models.
- Settings for the AI provider: API key, model, base URL, Refresh models and Test connection.
- Model menu in the command bar listing Claude Code models and configured API models.
- API keys stored in the macOS Keychain, never logged.
- Thinking turned off where providers allow it, with an automatic fallback for models that reject the setting.
- Safety layers: model-written `confirm`, a model-independent risk gate for send, buy and delete actions, approval for password fields and guarded shortcuts, password fields never read, and on-screen text treated as data.
- Debug modes: `--bench`, `--dry-run`, `--run-task` (one real task with confirmations declined and a 120 s timeout), `--list-models`, `--dump-screen`, `--panel-snapshot` and `--version`, with `--model <id>` and `--base-url <url>` options and `FREEFALL_<PRESET>_API_KEY` key overrides.
- Unit tests for the core logic, with a stub HTTP server and a fake Claude Code CLI, so tests need no network or keys.
- Build and signing scripts, CI, and project documentation.
