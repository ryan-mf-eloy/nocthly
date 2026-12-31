<p align="center"><img src="docs/assets/icon.svg" width="128" alt="Nocthly"></p>
<h1 align="center">Nocthly</h1>
<p align="center">An AI copilot that lives in your Mac's notch.<br><a href="README.pt-BR.md">Leia em português</a></p>

Closed, it looks like the notch. Press a shortcut and it opens into an assistant that knows your notes, your meetings and the tools you connect, then folds back into nothing.

Native Swift, open source, no server, no account, no telemetry.

> **Status: early.** Everything below is built and tested by CI on virtual Macs. What needs a real one (the physical notch, live calls, 120 Hz, your accounts) is listed in [docs/TESTE-NO-MAC.md](docs/TESTE-NO-MAC.md) and tracked in the [roadmap](docs/ROADMAP.md).

## What it does

- **Assistant.** Claude, GPT and Gemini with your API key, or through the `claude`, `codex` and `agy` command-line apps you already use, or Apple's model on the Mac. It reads freely and asks before it sends, changes or deletes anything.
- **Meetings.** Notices a call, asks whether to help, and transcribes on your Mac: you and the others apart. When someone calls your name, it looks in your notes and tools and suggests an answer only you see. Decisions, tasks and a summary at the end.
- **Notes.** A Markdown editor with live formatting, `/` commands, links between notes and AI on the selection. Can mirror to a folder, such as an Obsidian vault.
- **Captures.** Screenshots with arrows, text, blur and text recognition. Screen recording with microphone and system audio.
- **Connections.** Notion, Granola, Linear and Higgsfield in one click; Slack, Google, GitHub and Obsidian with your own credentials; any other MCP server. Results show as widgets, not as text.
- **Hidden from screen sharing.** See the honest version below.

## Hiding, honestly

Every window asks macOS to leave it out of captures, and the app tests on your Mac whether that works. Apple calls this option legacy, some old capture methods ignore it, and an update may change it. The orange and purple dots for microphone and screen capture always show. Do not rely on it for anything that must not be seen.

Tell people when you transcribe them. In many places it is the law. Nocthly asks you to confirm it before every meeting.

## Install

Needs macOS 26 or later on Apple silicon.

There is no release yet. Download the app from the latest [CI run](../../actions/workflows/ci.yml) (artifact `app`) or build it. It is not notarized, so the first time open System Settings > Privacy & Security and choose **Open Anyway**.

The shortcut is `⌃⌥N`. You can change it.

## Build

```bash
open Nocthly.xcodeproj
```

The modules live in `Packages/NocthlyKit`. The ones without Apple's interface frameworks also build and test on Linux:

```bash
swift test --package-path Packages/NocthlyKit
```

Specs are in [docs/specs](docs/specs) (Portuguese), dependencies in [docs/THIRD_PARTY.md](docs/THIRD_PARTY.md).

## Privacy

Everything is stored on your Mac. Text and images go only to the AI provider you choose and to the tools the assistant uses for you. Audio never leaves the Mac and is discarded by default. Keys stay in the Keychain. Details in [docs/specs/11-privacidade-e-seguranca.md](docs/specs/11-privacidade-e-seguranca.md).

Command-line apps run as you installed them, with your own sign-in. Nocthly never reads or stores their tokens. For Claude, Anthropic recommends an API key for third-party apps.

## License

[MIT](LICENSE). Product names belong to their owners; Nocthly is not affiliated with any of them.
