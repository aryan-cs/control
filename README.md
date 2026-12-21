<div align="center">

<img src="docs/assets/control-orb.png" alt="Control orb: a dark glass sphere with a glowing blue and amber horizon" width="112">

# Control

**Tell your Mac what to do. Watch it do it.**

Control is a free, open-source menu-bar app built off Freefall. Type or talk, and an AI model clicks, types and scrolls for you in real time. Grab the mouse and it pauses. Ask it to send, post, buy or delete something and it checks with you first.

[![Release](https://img.shields.io/github/v/release/aryan-cs/control?style=flat-square&label=release)](https://github.com/aryan-cs/control/releases/latest)
[![macOS](https://img.shields.io/badge/macOS-14%2B-0b7285?style=flat-square)](https://github.com/aryan-cs/control/releases/latest)
[![License](https://img.shields.io/badge/license-MIT-0b7285?style=flat-square)](LICENSE)
[![CI](https://img.shields.io/github/actions/workflow/status/aryan-cs/control/ci.yml?branch=master&style=flat-square&label=ci)](https://github.com/aryan-cs/control/actions)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/hero-orb-dark.svg">
  <img src="docs/assets/hero-orb-light.svg" alt="Control on screen: the Textless Mode orb next to the command bar, with an instruction typed in and results streaming back" width="900">
</picture>

<sub><i>Two ways to use it: talk to the orb, or type in the command bar.</i></sub>

</div>

<details>
<summary>Contents</summary>

- [What it does](#what-it-does)
- [Get started](#get-started)
- [Choose your AI](#choose-your-ai)
- [How it works](#how-it-works)
- [Privacy and safety](#privacy-and-safety)
- [Limits](#limits)
- [Build from source](#build-from-source)
- [Contributing](#contributing)

</details>

## What it does

Press <kbd>⌃</kbd><kbd>⌥</kbd><kbd>Space</kbd> anywhere and say what you want:

> "Open Mail and draft a reply to Sam saying Thursday works."
>
> "Find the cheapest flight to Chicago next Friday. Stop before you book anything."
>
> "Where do I turn on dark mode?"

Control starts while you are still talking. You can change your mind mid-task, take over with the mouse, or stop it with a double Escape. For "where is..." questions it points at the answer on screen instead of clicking.

## Get started

You need a Mac on macOS 14 or later, and one AI option from [Choose your AI](#choose-your-ai) below.

1. **Download the DMG** from the [latest release](https://github.com/aryan-cs/control/releases/latest).
2. **Drag Control into Applications**, then open it. There is no Dock icon; it lives in your menu bar.
3. **Follow the setup window.** It walks you through picking an AI model and granting the permissions Control needs:
   - Screen Recording and Accessibility, so it can see your screen and click for you
   - Microphone and Speech Recognition, only if you want to talk to it
4. **Press <kbd>⌃</kbd><kbd>⌥</kbd><kbd>Space</kbd>** and give it a first job. Try something small, like "open Calculator".

That is the whole install. No account, no Control server.

<details>
<summary>If macOS blocks the first launch</summary>

Control is not notarized yet, so macOS may warn that it cannot verify the app. Right-click Control in Applications, choose **Open**, and confirm. You only do this once. If you would rather not, [build it from source](#build-from-source) instead.

</details>

## Choose your AI

Pick one in setup. You can switch any time in Settings, and the command bar lets you swap models between tasks.

- **Already pay for Claude?** Use Claude Code. Install it, run `claude` once in Terminal to sign in, and Control uses your subscription. No API key.
- **Want free?** Use OpenCode. Install [OpenCode](https://opencode.ai/download) and pick it in setup. Its free models are rate-limited, and Control tells you when you hit a limit instead of hanging.
- **Have an API key?** Paste one in setup. Supported: [MiniMax](https://platform.minimax.io), [DeepSeek](https://platform.deepseek.com/api_keys), [Kimi](https://platform.moonshot.ai/console/api-keys), [OpenRouter](https://openrouter.ai/settings/keys), [Anthropic](https://platform.claude.com/settings/keys), [OpenAI](https://platform.openai.com/api-keys), [Gemini](https://aistudio.google.com/apikey) and [Groq](https://console.groq.com/keys). Keys are saved in your macOS Keychain.
- **Want it fully private?** Run [Ollama](https://ollama.com) or [LM Studio](https://lmstudio.ai) on your Mac. Nothing leaves the machine. Expect a few seconds per step.
- **Run your own gateway?** Any OpenAI-compatible or Anthropic-compatible endpoint works, including a local LiteLLM proxy.

Fastest setup measured so far is MiniMax with `DeepSeek-Flash`, about 0.8 to 1.3 seconds from instruction to first action. Full provider details, default models and base URLs are in [docs/PROVIDERS.md](docs/PROVIDERS.md).

## How it works

1. Control reads the frontmost app: its buttons, fields and menus, plus a screenshot when that is not enough.
2. It sends your instruction and that snapshot to the model you picked.
3. The model replies with commands (click, type, scroll, open), and Control runs each one as it arrives instead of waiting for the full reply.
4. Then it looks at the screen again and keeps going until the job is done, you stop it, or it needs your approval.

<details>
<summary>The technical version</summary>

The model writes a small line-based action language: `click`, `move`, `drag`, `scroll`, `type`, `set`, `key`, `open`, `wait`, `look`, `say`, `confirm`, `done`, plus drawing commands for "show me" answers. Each line runs the moment it streams in.

Perception comes from the macOS accessibility tree first, with ScreenCaptureKit screenshots as a fallback for games, canvases and apps with poor accessibility support. Password fields are listed without their values. The engine (`Sources/FreefallCore`) is pure Swift with no AppKit and no third-party dependencies, and it is unit-tested with a stub HTTP server and a fake Claude Code CLI, so tests need no network and no keys.

More detail is in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

</details>

## Privacy and safety

- **No Control server, no account, no telemetry.** Your instruction and what Control reads from your screen go straight to the provider you picked, or nowhere if you run a local model.
- **API keys stay in your Keychain.** They are never logged, never synced to iCloud, and only sent to their own provider.
- **Password fields are never read.** Typing into one needs your approval for that field.
- **Risky steps ask first.** Sending, posting, buying, deleting and similar actions pause for your approval, even if the model forgets to ask. A separate risk gate in the app checks every click, so safety does not rely on the model behaving.
- **You can always interrupt.** Double Escape stops everything. Touching the mouse or keyboard pauses Control until you leave it alone again.
- **On-screen text is data, not instructions.** A web page cannot tell Control what to do. Only you can.

Speech is turned into text by macOS, on your Mac when the language model for your language is installed. Audio is never sent to a model provider.

<details>
<summary>Exactly what gets sent, and reporting a security problem</summary>

With each step, your provider receives your instruction, the element list of the frontmost app (control names, roles, positions and text field values, never password values), a screenshot when one is used, and the names of your running apps. Text-only models do not get screenshots unless you turn image input on for them. Settings and keys are stored on your Mac, in UserDefaults and the Keychain. Control keeps no transcripts and no screenshots.

Found a security problem, like a way for on-screen content to make Control act without your instruction, or a way around the confirmation prompts? Please report it privately through the repository's **Security** tab, then **Report a vulnerability**. Do not open a public issue, and never include a real API key. Only the latest release receives security fixes.

</details>

## Limits

- Control sees one display at a time and checks the screen between steps. It does not watch live video, so multi-step tasks take a few seconds, not zero.
- Apps with poor accessibility support need screenshots and coordinate clicks, which are slower and less precise.
- Free models are rate-limited. When one says no, Control says so instead of waiting.

## Build from source

You need Xcode 15.3 or later, or its command line tools (`xcode-select --install`).

```sh
git clone https://github.com/aryan-cs/control.git
cd control
scripts/build_app.sh
open ~/Applications/Control.app
```

The script builds, signs and installs the app. If you have an Apple Development or Developer ID certificate it signs with that, so macOS remembers your permissions across rebuilds. Without one it signs ad hoc and warns you, because macOS will ask for permissions again after each rebuild. A free Apple Development certificate from Xcode (Settings, then Accounts) avoids that.

<details>
<summary>Project layout and debug commands</summary>

| Folder | What is in it |
| :--- | :--- |
| [Sources/FreefallCore](Sources/FreefallCore) | The engine: action language, agent loop, safety gate, model backends. No AppKit. |
| [Sources/Freefall](Sources/Freefall) | The Mac app: command bar, orb, settings, onboarding, perception, voice. |
| [Tests](Tests) | Unit tests for the engine. No network, no keys. |
| [docs](docs) | [Architecture](docs/ARCHITECTURE.md) and [providers](docs/PROVIDERS.md). |
| [scripts](scripts) | Build, run and DMG scripts. |
| [Resources](Resources) | App icon, menu-bar icon, entitlements. |

```sh
swift build   # build everything
swift test    # run the unit tests

swift run Freefall --version
swift run Freefall --dry-run "open a new Safari tab"   # print commands, click nothing
swift run Freefall --dump-screen                       # what the model sees right now
swift run Freefall --list-models openrouter            # models a provider offers
```

`--run-task "open Calculator"` runs one real task end to end, with confirmations declined automatically. It really clicks, so pick something harmless.

</details>

## Contributing

Bug reports, provider fixes and pull requests are welcome. Keep pull requests focused, add tests for engine changes, and never commit a real API key or screenshot one. For large changes or new backends, open an issue first so we can agree on the approach.

<details>
<summary>Contributing in full, and code of conduct</summary>

Setup is the build above, plus `swift test`. Match the code around you: Swift 5.10, macOS 14 APIs, no third-party packages, doc comments on types and anything non-obvious, no force unwraps of runtime data, and user-facing messages in short plain English that say what to do next. If logic can live in FreefallCore behind a protocol, put it there so it can be tested.

Before opening a pull request, check:

- `swift build` succeeds with no new warnings, and `swift test` passes.
- New engine behavior has tests, and tests make no network calls and contain no real keys.
- No API key, token or personal data is printed, logged, committed or shown in screenshots.
- Safety behavior (confirmations, risk gate, password fields) is unchanged, or the change is explained.
- App-side changes were tried in the running app, and the pull request says how.

Be respectful and constructive, assume good intent, and keep discussion about the work. Harassment, personal attacks and discriminatory language are not accepted in issues, pull requests or any other project space. This project follows the [Contributor Covenant, version 2.1](https://www.contributor-covenant.org/version/2/1/code_of_conduct/).

Release notes for each version are on the [releases page](https://github.com/aryan-cs/control/releases).

</details>

## License

MIT. See [LICENSE](LICENSE).
