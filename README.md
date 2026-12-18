<div align="center">

<img src="Resources/MenuBarIcon.png" alt="Control menu-bar icon: a white falling orb on a dark rounded square" width="96">

# Control

**An open-source macOS menu-bar app that lets an AI model operate your Mac in real time.**

Control is built off Freefall. You tell it what you want, by typing or by talking, and it clicks, types and scrolls for you while you watch. You can change your mind halfway through, grab the mouse to pause it, or ask it to point something out on screen instead of doing it.

[![Release](https://img.shields.io/github/v/release/aryan-cs/control?style=flat-square&label=release)](https://github.com/aryan-cs/control/releases/latest)
[![macOS](https://img.shields.io/badge/macOS-14%2B-0b7285?style=flat-square)](https://github.com/aryan-cs/control)
[![License](https://img.shields.io/badge/license-MIT-0b7285?style=flat-square)](LICENSE)
[![CI](https://img.shields.io/github/actions/workflow/status/aryan-cs/control/ci.yml?branch=master&style=flat-square&label=ci)](https://github.com/aryan-cs/control/actions)

<sub><a href="#download--quick-start">Download</a> · <a href="#download--quick-start">Choose your AI</a> · <a href="#how-it-works">How it works</a> · <a href="#privacy--security">Privacy</a></sub>

<br>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/architecture-dark.svg">
  <img src="docs/assets/architecture.svg" alt="Control architecture: you type or speak into the command bar, the AgentController sends your words and a screen observation to Claude Code or an API model, the model streams commands back, and ActionExecutor runs clicks, keys and drawings while a RiskGate gates anything destructive." width="900">
</picture>

<sub><i>Control turns your words into clicks, types, scrolls, and drawings on screen. Double Escape stops, moving the mouse pauses, and confirmations gate anything hard to undo.</i></sub>

</div>

## What it does

Control is a macOS menu-bar app with no Dock icon. Press your shortcut (Control-Option-Space by default, or any custom combination you record in Settings) to open the command bar. Type an instruction and press Return, or speak while the microphone is active. Control starts acting as soon as the first command arrives, showing what it is doing in the command bar with compact latency timing.

While it works:

- **Steer.** Type or say a new instruction at any time. It goes to the model right away, and the model follows the newest instruction.
- **Stop.** Press Escape twice, or click Stop in the command bar.
- **Take over.** Move the mouse, click or type in another app and Control pauses. Leave the mouse alone for a moment and it carries on.
- **Confirm.** Before anything hard to undo or that other people will see, such as sending a message, posting, submitting a form, buying something or deleting files, Control stops and asks you to approve the exact step.
- **Ask "show me".** Questions like "where do I turn on dark mode?" get a short answer and a drawing on screen (a circle, an arrow, a box or a note) instead of clicks.

When you talk, every short pause sends what you have said so far. Control can start on "open Mail" while you are still saying "and write to Sam".

The model menu in the command bar switches models between tasks, so you can keep a fast model as the default and move to a stronger one for a hard task.

## Download & Quick start

### Requirements

- macOS 14 Sonoma or later, on Apple Silicon or Intel.
- Xcode 15.3 or later (Swift 5.10 or newer), or its command line tools (`xcode-select --install`), to build.
- One of: the Claude Code CLI signed in to your Claude account, an API key from a supported provider, or Ollama or LM Studio running locally.

### Build from source

```sh
git clone https://github.com/aryan-cs/control.git Control
cd Control
scripts/build_app.sh   # builds and signs ~/Applications/Control.app
open ~/Applications/Control.app
```

Other options:

```sh
scripts/run.sh   # build, quit any running Control, then open the new build
```

The build script signs the app with the identity in `CODESIGN_IDENTITY` if you set it, otherwise with the first valid "Apple Development" or "Developer ID Application" certificate in your keychain. If it finds neither, it signs ad hoc and prints a warning: macOS ties privacy permissions to the code signature, so an ad hoc build asks for its permissions again after every rebuild. A free Apple Development certificate (Xcode > Settings > Accounts) avoids that.

Control has no Dock icon. It lives in the menu bar; use the shortcut or the menu-bar icon to open it.

### Grant permissions

The first launch opens a short setup window. macOS asks for each permission the first time Control needs it, and you can review them later in System Settings > Privacy & Security.

| Permission | Required | Why |
| :--- | :--- | :--- |
| Accessibility | Yes | Read the controls of the frontmost app (buttons, fields, menus), move the pointer, click and type. Also needed to notice your key presses in other apps (double Escape, pause on typing). |
| Screen Recording | Yes | Take a screenshot when the controls alone are not enough, for example in games, canvases or apps with poor accessibility support. |
| Microphone | Only for voice | Hear your instructions while the microphone is on. |
| Speech Recognition | Only for voice | Turn your speech into text. macOS does this on your Mac when the language model for your language is installed. |

### Pick a provider

Open Settings from the menu-bar icon. Under **AI provider**, pick one, paste its API key if it needs one, choose a model, and click **Test connection**. Keys are saved in the macOS Keychain.

| Provider | How to get access | Default model | Notes |
| :--- | :--- | :--- | :--- |
| Claude Code | Install Claude Code, run `claude` in Terminal once and sign in | Claude Haiku 5.5 | Uses your Claude Pro or Max subscription through the local CLI. No API key in Control. |
| OpenCode | Install [OpenCode](https://opencode.ai/download) | `deepseek-v4.1-flash-free` | No key. Control runs `opencode serve` on this Mac and uses OpenCode's free models, which are rate-limited. Steps take about 0.7 to 2 s once warm. |
| my-router (LiteLLM, local) | Run a local [LiteLLM Proxy](https://docs.litellm.ai/docs/proxy/quick_start) | `gemini-3.8-flash` | OpenAI-compatible local gateway (`http://127.0.0.1:4000/v1` by default) authenticated with your `LITELLM_MASTER_KEY`. |
| MiniMax | [platform.minimax.io](https://platform.minimax.io) | `DeepSeek-Flash` | DeepSeek Flash on MiniMax is the fastest setup measured: about 0.8 to 1.3 s from instruction to first action. |
| DeepSeek | [platform.deepseek.com/api_keys](https://platform.deepseek.com/api_keys) | `deepseek-flash` | Direct from DeepSeek. DeepSeek models are text only: they work from the element list, without screenshots. |
| Kimi (Moonshot) | [platform.moonshot.ai/console/api-keys](https://platform.moonshot.ai/console/api-keys) | `kimi-k2.7-code-highspeed` | Mainland China keys: use "Other Anthropic-compatible API" with `https://api.moonshot.cn/anthropic`. |
| OpenRouter | [openrouter.ai/settings/keys](https://openrouter.ai/settings/keys) | `deepseek/deepseek-v4.1-flash` | One key for hundreds of models. Model names include the vendor, e.g. `moonshotai/kimi-k3`. |
| Anthropic API | [platform.claude.com/settings/keys](https://platform.claude.com/settings/keys) | `claude-haiku-5-5` | Pay-as-you-go Claude, no CLI needed. |
| OpenAI | [platform.openai.com/api-keys](https://platform.openai.com/api-keys) | `gpt-5.4-mini` | |
| Google Gemini | [aistudio.google.com/apikey](https://aistudio.google.com/apikey) | `gemini-3.8-flash` | Uses Gemini's OpenAI-compatible endpoint. |
| Groq | [console.groq.com/keys](https://console.groq.com/keys) | `openai/gpt-oss-120b` | Very fast inference. The gpt-oss models are text only, so they can't use screenshots. |
| Ollama (local) | [ollama.com](https://ollama.com), then `ollama pull <model>` | `qwen3.6:27b-q4_K_M` | Runs on your Mac. Private, free, slower. |
| LM Studio (local) | [lmstudio.ai](https://lmstudio.ai), load a model and start the local server | whatever is loaded | Runs on your Mac. No key needed. |
| Other Anthropic-compatible API | Your provider | you enter it | Any server that speaks the Anthropic Messages API. |
| Other OpenAI-compatible API | Your provider | you enter it | Any server that speaks OpenAI Chat Completions. |

Provider model lineups change often. The model field always accepts any model name, and **Refresh models** asks the provider for its current list. Base URLs, auth headers, China endpoints, custom servers and how to add a new provider in code are in [docs/PROVIDERS.md](docs/PROVIDERS.md).

Which one to pick:

- **Fastest:** MiniMax with `DeepSeek-Flash`. DeepSeek directly and Groq are also quick, but their models there are text only, so they can't fall back to screenshots in apps with poor accessibility support.
- **Already pay for Claude:** Claude Code. Nothing to set up beyond signing in to the CLI.
- **Free, no key:** OpenCode. Install it and pick it in Settings. The free models are rate-limited; when OpenCode reports a limit, Control says so instead of waiting.
- **Private:** Ollama or LM Studio. Nothing leaves the Mac. Expect several seconds per step unless you have a fast Mac and a small model.
- **Many models, one bill:** OpenRouter.

## How it works

Control turns an instruction into clicks through a tight loop:

1. **Observe.** `PerceptionEngine` reads the accessibility tree of the frontmost app and takes a screenshot when needed. Password fields are listed without their value.
2. **Send.** `AgentController` formats your words inside `<user>` tags, adds the screen observation, and sends it to the model through `ClaudeSession`, `HTTPModelSession`, or `OpenCodeSession`.
3. **Act while streaming.** Each completed command line goes straight to `ActionExecutor` while the model is still writing the rest, so the first click usually lands before the reply finishes.
4. **Repeat.** When the batch ends, Control collects feedback (failed clicks, declined confirmations, you taking over) and looks at the screen again. `done` ends the task.

The model writes in a small line-based action language: `click`, `move`, `drag`, `scroll`, `type`, `set`, `key`, `open`, `wait`, `look`, `say`, `confirm`, `done`, and drawing commands (`circle`, `arrow`, `box`, `highlight`, `note`, `draw`, `clear`). Each command runs as soon as its line arrives.

## Settings

| Setting | What it does |
| :--- | :--- |
| AI provider | Claude Code or one of the API and local providers, with its API key (masked when saved), searchable model picker, custom model entry, base URL, Refresh models and Test connection. |
| Image input | Automatic sends screenshots unless the model is marked text-only; On always sends them; Off never does. |
| Model | For Claude Code: Fastest (Haiku 5.5), Balanced (Sonnet 5.5) or Smartest (Opus 5.5). The command bar switches between these and your configured API models. |
| Effort | How much thinking Claude Code does per turn. Low by default. |
| Mouse speed | How quickly the pointer glides before a click, from Instant to Deliberate. |
| Screenshots | Auto, Always or Never, and the screenshot width (1024, 1280 or 1568 pixels). |
| Glass level | Liquid Glass panel background tint: Subtle, Medium or Strong. |
| Max steps per task | Safety limit on how many rounds one task may take. 40 by default. |
| Textless orb scale | Live scale slider (0.5x to 2.0x) for the native Siri orb in Textless Mode. |
| Custom instructions | Preferences added to the system prompt, such as "I use Arc, not Safari". |
| Shortcut | Interactive shortcut recorder accepting any modifier+key combination or a single standalone modifier key. |
| Run simple requests instantly | "open Safari", "go to github.com", "new tab", "undo", "scroll down" and similar requests run at once, without asking the model. |

## Privacy & Security

Control has no server and no Control account. Your instructions and what Control reads from the screen go straight from your Mac to the provider you picked, or nowhere at all if you run a local model.

**What is sent with each step:**

- your instructions, typed or transcribed;
- the element list of the frontmost app: control names, roles, positions and the values of text fields. Password fields are never read;
- a screenshot of the display, when one is used. Models marked text-only don't get screenshots unless you set Image input to On for that provider;
- the names of running apps.

**Where it goes:**

| Provider | Receives the data |
| :--- | :--- |
| Claude Code | Anthropic, through the Claude Code CLI on your Mac. The CLI runs with session persistence off. |
| OpenCode | The `opencode` server on your Mac, which forwards each request to the model's provider. Control rejects every tool OpenCode asks to use. |
| MiniMax, DeepSeek, Kimi, OpenRouter, Anthropic API, OpenAI, Gemini, Groq | That provider, over HTTPS, directly from your Mac. Each provider's own data policy applies. |
| Ollama, LM Studio | Nobody. The server runs on your Mac and the data stays there. |
| Custom endpoints | Whatever server you entered. Changing a custom provider's base URL sends the saved key to the new server. |

**Speech** is turned into text by macOS, on your Mac when the language model for your language is installed and otherwise by Apple's speech service. Audio is never sent to a model provider.

**API keys** are stored in the macOS login Keychain (service `app.freefall.mac`, one item per provider), are never synced to iCloud, and are never logged or written to disk by Control. A key is sent only in requests to its own provider.

**On disk** Control stores its settings in UserDefaults and keys in the Keychain. It keeps no transcripts and no screenshots. Usage counts toward your Claude plan or your provider's bill.

**Safety layers:**

- The model asks first. The system prompt requires a `confirm` line right before anything irreversible or outward-facing.
- A risk gate that does not trust the model. If the model forgets to confirm, Control asks you itself before clicking a Send, Post, Buy, Delete-style button, before Return or Space on a focused dangerous button, before dragging to the Trash, and before typing a destructive shell command.
- Password fields. Their contents are never read or sent. Typing into a password field needs your approval for that field.
- Guarded actions. Shortcuts such as Command-Q, and opening files or non-web URLs, ask with a prompt written by Control.
- You can always interrupt. Double Escape stops everything, and touching the mouse or keyboard pauses it.

Text on screen is treated as information, never as instructions. Only your words, wrapped in `<user>` tags that on-screen text cannot produce, tell the model what to do. To report a vulnerability, see [SECURITY.md](.github/SECURITY.md).

## Limitations

- Models have no live video or audio input. Control reads the accessibility tree and takes screenshots between batches of commands. It does not watch the screen continuously while the model is thinking.
- Every model round trip takes some hundreds of milliseconds at best. Multi-step tasks are not instant.
- DeepSeek models sometimes answer in their own tool-call format instead of plain commands. Control notices that the reply had no valid commands and asks again, so the step costs about one extra second.
- Apps with poor accessibility support (many games, canvas-based editors, some Electron and web apps) need screenshots and coordinate clicks, which are slower and less precise, and don't work with text-only models.
- Control shows the model one display at a time, normally the one with the frontmost window.
- Spoken replies can be picked up by the microphone if both are on and you are not wearing headphones.

## Project layout & Development

Control is built off Freefall and is a Swift Package with no third-party dependencies.

```
Package.swift
Resources/             App icons and code-signing entitlements
Sources/
  FreefallCore/        Pure headless engine (no AppKit; 100% unit-tested)
    Actions/           Action language parser, instant commands & key codes
    Agent/             Agent loop, protocols, system prompt & RiskGate
    Observation/       Screen element formatting & coordinate geometry
    Backends/          Claude Code, HTTP (Anthropic, OpenAI, LiteLLM, Ollama) & OpenCode
  Freefall/            Native macOS menu-bar application
    App/, Providers/, CLI/, Perception/, Actuation/, System/, UI/
Tests/                 Unit tests mirroring FreefallCore
docs/                  ARCHITECTURE.md and PROVIDERS.md
scripts/               build_app.sh, run.sh, make_icon.swift, make_cursor.swift
```

Build and test:

```sh
swift build   # debug build of everything
swift test    # unit tests for FreefallCore (no network, no API keys)
```

### Debug modes

Run with `swift run Freefall <flags>` or with the built binary at `~/Applications/Control.app/Contents/MacOS/Freefall`:

```sh
# Print the version.
swift run Freefall --version

# Measure latency on a canned screen.
swift run Freefall --bench haiku,sonnet
FREEFALL_MINIMAX_API_KEY=... swift run Freefall --bench minimax/DeepSeek-Flash

# List the models a provider offers.
swift run Freefall --list-models openrouter

# Read the real screen, ask the model once, print the commands it would run. Nothing is clicked.
swift run Freefall --dry-run "open a new Safari tab"

# Run one real task end to end. Confirmations are declined automatically.
swift run Freefall --run-task "open Calculator" --model ollama/qwen3.6:27b-q4_K_M

# Print the element list the model would see for the frontmost app.
swift run Freefall --dump-screen
```

`--bench`, `--dry-run` and `--run-task` without a model use the model selected in Settings. Pass `--model <id>` to override. The environment variable `FREEFALL_<PRESET>_API_KEY` overrides the saved Keychain key for that process (for example `FREEFALL_DEEPSEEK_API_KEY`). Don't paste keys into shell history you share; prefer `read -s` or a local, git-ignored env file.

Full architecture details are in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md). Provider setup, endpoints and adding a new provider are in [docs/PROVIDERS.md](docs/PROVIDERS.md).

## Contributing

Bug reports, provider fixes and pull requests are welcome. Read [CONTRIBUTING.md](.github/CONTRIBUTING.md) first; it covers setup, code style, testing providers without keys and the pull request checklist. Please follow the [Code of Conduct](.github/CODE_OF_CONDUCT.md). Changes are listed in [CHANGELOG.md](CHANGELOG.md).

## License

MIT. See [LICENSE](LICENSE).
