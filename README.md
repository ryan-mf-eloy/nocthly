<p align="center"><img src="docs/assets/icon.svg" width="112" alt="Nocthly"></p>
<h1 align="center">Nocthly</h1>
<p align="center">An AI copilot that lives in your Mac's notch.</p>
<p align="center">
  <a href="https://github.com/ryan-mf-eloy/nocthly/actions/workflows/ci.yml"><img src="https://github.com/ryan-mf-eloy/nocthly/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-8B7CFF" alt="MIT license"></a>
  <img src="https://img.shields.io/badge/macOS-26%2B-111" alt="macOS 26 or later">
  <img src="https://img.shields.io/badge/Swift-6-F05138" alt="Swift 6">
</p>
<p align="center"><a href="README.pt-BR.md">Leia em português</a></p>

<p align="center"><a href="docs/assets/video/nocthly-en.mp4"><img src="docs/assets/video/preview-en.webp" width="860" alt="Animated preview of the Nocthly film: the notch opens its eyes, becomes a panel, follows a meeting and folds back"></a></p>
<p align="center"><a href="docs/assets/video/nocthly-en.mp4"><b>Watch the film</b></a> (1 min 19 s, with sound)<br><sub>An illustrative animation with fictional data, <a href="docs/video">made with code</a>. The pictures below are the real app.</sub></p>

Closed, it looks like the notch. Press a shortcut and it opens into an assistant that knows your notes, your meetings and the tools you connect. Then it folds back into nothing.

Native Swift. Open source. No server, no account, no telemetry.

> [!NOTE]
> **Early version.** Everything here is built and tested by CI on virtual Macs. What needs a real one (the physical notch, live calls, the trackpad, 120 Hz, your accounts) is listed in [docs/TESTE-NO-MAC.md](docs/TESTE-NO-MAC.md) and tracked in the [roadmap](docs/ROADMAP.md).

**Contents:** [What it does](#what-it-does) · [How to use it](#how-to-use-it) · [AI](#ai) · [Connections](#connections) · [Files and drives](#files-and-drives) · [Permissions](#permissions) · [Hiding, honestly](#hiding-honestly) · [Privacy](#privacy) · [Install](#install) · [Build](#build) · [How it is made](#how-it-is-made) · [Contribute](#contribute) · [License](#license)

## What it does

<p align="center"><img src="docs/assets/screenshots/home.webp" width="780" alt="Home: a line to ask anything, the next event and what you used last"></p>

### Assistant

It looks through your notes, meetings, documents and connected tools and answers with the sources. Type `@` to point to a note, a meeting, an event, a service or a skill: it stays in the question as a link you can open. Attach or drop a PDF, a spreadsheet, a picture, a recording or a video. Or speak: the words appear in the field, written on your Mac, and you send them when they are right. Results come as widgets made for each service, not as walls of text. Reading is free; **sending, changing or deleting waits for your click**, unless you choose to always allow that action. Deleting always asks.

The widgets have buttons too: approve or merge a pull request, close an issue, move a task, answer a message or an invitation, right there. You see what will be done and with which account, and nothing goes before you confirm.

| Answers with sources | Asks before it acts |
|---|---|
| ![A conversation that used Notion](docs/assets/screenshots/assistant.webp) | ![A Slack message waiting for approval](docs/assets/screenshots/approval.webp) |

### Meetings

It notices a call and asks whether to help. If you say yes, it transcribes on your Mac, with you and the others apart, and keeps pictures of what the others share. When someone says your name and expects an answer, it searches your notes and tools and suggests one that is shown only to you. Ask it something and close the panel: the answer goes on being written, and the notch tells you when it is ready. At the end: summary, decisions and tasks, which go to Reminders with a click.

A little before a meeting, the closed notch grows a bit to say so, with no sound and no notification: 5, 10, 15 or 30 minutes ahead, or never. You pick the language in the meeting itself, and the next one starts with it. Meetings and notes find their own event in the calendar, or stay loose when there is none, and you can always change that.

See what is coming as a list, or the whole **day, week or month**, with every calendar in its own colour, shared ones included.

| During | After |
|---|---|
| ![A live meeting with a suggested answer](docs/assets/screenshots/meeting.webp) | ![Summary, decisions and tasks](docs/assets/screenshots/summary.webp) |

### Notes, captures and recordings

| Notes | Captures |
|---|---|
| ![The Markdown editor](docs/assets/screenshots/notes.webp) | ![The screenshot editor](docs/assets/screenshots/captures.webp) |
| Markdown formatted as you type, `/` commands, checklists, code, `[[links]]` between notes, search in everything and AI on the selection, always as a preview. Can mirror to a folder, such as an Obsidian vault. | Area, window or screen. Arrows, shapes, text, numbers, blur that cannot be undone, crop and text recognition. Recording with your microphone and the sound of the Mac, and a simple trim at the end. |

### Projects

Keep each subject apart: a client, a product, the new house. A project has its meetings, notes and conversations, a few lines about what matters, and the connections it may use. **The assistant only reaches what is in the project you are talking about.** Meetings go into the right one by themselves, learning from where you put the last ones.

<p align="center"><img src="docs/assets/screenshots/project.webp" width="780" alt="The page of a project: its meetings, notes and conversations, what matters about it and its connections"></p>

### What you copied, and what is playing

| Clipboard | Now playing |
|---|---|
| ![What was copied: a link, a colour, code, an image, files](docs/assets/screenshots/clipboard.webp) | ![The player with the cover, the timeline and the controls](docs/assets/screenshots/player.webp) |
| Text, links, images, files and colours, each looking like itself, and a link with the picture and the title of its page. One click copies it again, and you can drag it out. **Passwords stay out**: what is marked as secret, what comes from a password manager, what is copied while a password field is open and what looks like a key or a card. It is a net, not a guarantee. Off until you turn it on, kept only on this Mac. | Music, videos and podcasts from any app, with the cover, a timeline you can drag and the controls that app accepts. Closed, the notch shows the small cover and moving bars. |

## How to use it

Press <kbd>⌃</kbd><kbd>⌥</kbd><kbd>N</kbd>. That is all there is to remember; the rest is on the screen.

| Shortcut | What it does |
|---|---|
| <kbd>⌃⌥N</kbd> | Opens and closes |
| <kbd>⌃⌥P</kbd> | Opens ready to ask |
| <kbd>⌃⌥M</kbd> | Quick note |
| <kbd>⌃⌥V</kbd> | What you copied, ready to search |
| <kbd>⌃⌥K</kbd> | What is playing |
| <kbd>⌃⌥4</kbd> | Captures an area |
| <kbd>⌃⌥5</kbd> | Records the screen |
| <kbd>⌃⌥⌘N</kbd> | Hides everything at once |
| <kbd>⌘1</kbd> to <kbd>⌘8</kbd> | Goes to a screen, with the keyboard in the panel |

All the global ones can be changed or removed in Settings.

**With two fingers on the trackpad:** down over the notch opens; sideways changes the screen, or goes back from a detail; up or a pinch closes.

**It never takes you out of what you are doing.** Opening the panel does not move your cursor: keep typing in your app while you click, scroll and swipe in Nocthly. The keyboard is only lent when you click somewhere to write, and goes back on its own when you send, press Esc or click outside.

## AI

<p align="center"><img src="docs/assets/screenshots/settings.webp" width="640" alt="Settings: the services that answer, and which model each kind of work uses"></p>

Use one or several, and pick the model for each kind of work. Without a choice, your subscription answers; without one, your key.

| Provider | With an API key | With your subscription |
|---|---|---|
| Claude | Yes, the way Anthropic recommends for third-party apps | Through the `claude` command-line app you installed |
| GPT | Yes | Through `codex` |
| Gemini | Yes | Through `agy` (Antigravity) |
| Apple | On the Mac itself, no key | |

- Models and effort levels are the ones each service really offers: the list comes from the service, and a model without levels shows no control. At the maximum, each model has an effect of its own.
- Command-line apps run as you installed them, with your sign-in. Nocthly never reads, stores or forwards their tokens.
- Keys stay in the Keychain.

### So that it knows you

Settings > Assistant has five things: your **preferences** (name, tone, length of the answers, instructions), its **skills** (how you want a kind of work done, in the open [Agent Skills](https://agentskills.io) format, written there or brought from a folder or a file), the **knowledge** it can search (files, folders and texts, for everything or for one project), your **jargon** (what a term means and how it sounds, so that meetings get it right too) and its **memory**, which asks before keeping anything and which you can read, edit and erase.

## Connections

<p align="center"><img src="docs/assets/screenshots/connections.webp" width="640" alt="Connected services"></p>

| How | Services |
|---|---|
| One click | Notion, Granola, Linear, Higgsfield, Atlassian, Todoist, ClickUp, Airtable, GitLab, Sentry, PostHog, Intercom, Stripe, Superhuman, vidIQ |
| With credentials you create | Slack, Gmail, Google Calendar, Google Drive, GitHub, Figma, Obsidian (Local REST API plugin, as many vaults as you have) |
| Any other [MCP](https://modelcontextprotocol.io) server | By address, by command or by pasting the JSON other apps use |

**Several accounts of the same service** live side by side: each one says whose it is, and approvals and widgets say which one is acting.

**Your calendars** come from the accounts of the Mac (System Settings > Internet Accounts), or by signing in to Google or Outlook straight from the app. The second way needs whoever builds the app to register it once: [docs/AGENDAS.md](docs/AGENDAS.md#english). A meeting that is in both shows once. Ask the assistant to schedule something and it shows the event, with guests and calendar, before creating it.

**GitHub** takes a token or a sign-in in the browser: [docs/GITHUB.md](docs/GITHUB.md#english).

A server says which of its tools only read. Nocthly does not take the word of the ones you add by hand: there, everything starts by asking. A tool that deletes always asks.

## Files and drives

What the app keeps as files goes to one folder, with a subfolder for meetings, captures and, if you want, notes. Choose this Mac or the folder of a drive you already have installed: iCloud Drive, Google Drive, Dropbox, OneDrive or Box. Their own app takes it to the cloud, so there is no account to connect. The database always stays on the Mac, and if the drive is away, what is missing goes when it comes back.

## Permissions

Asked one at a time, when you use what needs them. When it takes a trip to System Settings, a small card sits next to the window and shows which switch to turn on.

| For | macOS asks for |
|---|---|
| Following meetings | Microphone and System Audio |
| Captures, recordings, pictures of a meeting, testing that it is hidden | Screen Recording |
| Your voice in a recording, or speaking instead of typing | Microphone |
| Your day | Calendars |
| Saving tasks | Reminders |
| Keeping files in the folder of a drive | Access to that drive |
| Searching the folders you add to the knowledge | Access to those folders |
| Keeping what you copied, if this macOS asks | Reading what other apps copy |
| Controlling Music, Spotify, TV, QuickTime Player or VLC, only when the usual way does not reach them or you choose official methods only | Automation |

## Hiding, honestly

Every window asks macOS to leave it out of captures, and the app **tests on your Mac** whether that works and shows the result. Apple calls this option legacy, some old capture methods ignore it, and an update may change it. The orange and purple dots of the microphone and of screen capture always show, and so do some windows of the system, such as the file chooser. Do not rely on it for anything that must not be seen.

**Tell people when you transcribe them.** In many places it is the law. Nocthly asks you to confirm it before every meeting and has a message ready to paste.

## Privacy

| What | Where it goes | When |
|---|---|---|
| What you ask, and the context it needs | The AI provider you chose | When you send |
| The transcript of a meeting | The AI provider you chose | All of it at the end, for the summary. Parts of it during, for insights and suggested answers, if on |
| Parts of your notes and tools | The AI provider you chose | When an answer needs them, also one suggested in a meeting, if on |
| Pictures | The AI provider you chose | If you attach them, or if meeting pictures are on |
| Files you attach | The AI provider you chose | With your question: the file itself if the provider opens it, or the text read on your Mac |
| Your preferences, jargon and memory | The AI provider you chose | With each question, in short |
| Calls to tools | The connected service | When the assistant uses it |
| Files | The folder you chose | When they are saved. In the folder of a drive, that drive uploads them |
| Audio | Nowhere. Discarded by default | To Deepgram or ElevenLabs only if you turn on cloud transcription, with your own key. The confirmation of each meeting says so |
| Links you copied | The page itself | When the item is on the screen, to show its picture and title, without cookies. Links that look private are never opened. You can turn it off |
| What you copied | Nowhere. The assistant cannot see it | An item goes to the AI only when you ask about it |
| What is playing | Nowhere. The assistant cannot see it | When Spotify itself is asked what plays, because the usual way does not say or you chose official methods only, the cover is fetched from Spotify's own server |

The other requests carry none of your content: your provider's list of models, your connections when the app opens, to know their tools, the speech models (from Apple or, if you choose the multilingual engine, from Hugging Face), the pictures in a service's results, and the releases page on GitHub when you look for an update.

Settings > Privacy exports your data and erases it. Your settings and your AI and transcription keys stay, and so does what a command-line app keeps of its own conversations. The same in plain words, with what a lawyer still has to review: [docs/PRIVACY.md](docs/PRIVACY.md).

Text from meetings, tools, the web and the screen is treated as untrusted: it can never cause an action you did not approve, right then or with "Always allow". Details in [docs/specs/11-privacidade-e-seguranca.md](docs/specs/11-privacidade-e-seguranca.md).

## Install

Needs macOS 26 or later on Apple silicon. On a Mac without a notch it draws a pill in its place.

There is no release yet. Download the app from the latest [CI run](https://github.com/ryan-mf-eloy/nocthly/actions/workflows/ci.yml) (artifact `app`, needs a GitHub account) or build it. It is not notarized, so the first time open System Settings > Privacy & Security and choose **Open Anyway**. After an update, macOS asks for your password once before it gives the new version your keys; Nocthly tells you before.

<p align="center"><img src="docs/assets/screenshots/welcome.webp" width="640" alt="First run"></p>

The first run takes under a minute: it teaches the shortcut, finds the AI apps you already have and offers the permissions. Everything can be skipped.

## Build

With Xcode 26:

```bash
open Nocthly.xcodeproj
```

The project is generated from `project.yml`. After changing it or adding files to `App/`:

```bash
xcodegen generate
```

The modules live in a Swift package. On a Mac this builds and tests all of them; on Linux, the ones without Apple's interface frameworks:

```bash
swift test --package-path Packages/NocthlyKit
```

To draw every screen, in both languages, to PNG files on a Mac:

```bash
swift run --package-path Packages/NocthlyKit nocthly-snapshots artifacts/snapshots
```

## How it is made

SwiftUI for what you see, AppKit for windows, text and capture, strict concurrency everywhere. `App/` only creates the services and opens the shell; the rest is in `Packages/NocthlyKit`.

```mermaid
flowchart TB
  App --> Shell[NocthlyShell<br>notch, screens, shortcuts, notices]
  App --> Services
  Shell --> Features
  Features --> Design[NocthlyDesign<br>components, face, widgets]
  subgraph Features
    direction LR
    Home ~~~ Assistant ~~~ Meetings ~~~ Notes ~~~ Projects ~~~ Capture ~~~ Clipboard ~~~ Player ~~~ Connections ~~~ Settings
  end
  subgraph Services
    direction LR
    Store[Store<br>SQLite, search] ~~~ Agents[Agents<br>providers, tools, approval] ~~~ MCP ~~~ MeetingsS[Meetings] ~~~ Audio ~~~ CaptureS[Capture] ~~~ ClipboardS[Clipboard] ~~~ Media ~~~ System
  end
  Design --> Core
  Services --> Core[NocthlyCore<br>models, contracts, state of the notch]
```

- A service does not know another service. A screen does not know a service. They meet in the contracts of `NocthlyCore`.
- Only one factory creates windows, so that none is born visible to captures. A test reads the code to make sure.
- Closed and idle, it does nothing: no timer, no animation. The one exception is the clipboard history, once you turn it on: macOS does not say when something is copied, so the app compares one number.

| Where | What |
|---|---|
| [docs/specs](docs/specs) | 16 specifications, from product to release (in Portuguese) |
| [docs/design](docs/design) | Mock-ups of the visual direction |
| [docs/video](docs/video) | The film, as code |
| [docs/ROADMAP.md](docs/ROADMAP.md) | Each requirement and where it stands |
| [docs/TESTE-NO-MAC.md](docs/TESTE-NO-MAC.md) | What to check on a real Mac |
| [docs/THIRD_PARTY.md](docs/THIRD_PARTY.md) | Dependencies, fonts, logos and their licenses |
| [CLAUDE.md](CLAUDE.md) | The rules of the code, for people and agents |

Every change to the code is built and tested on Linux and on two versions of macOS. CI also opens the real app in demo mode and saves the pictures, a video and the `.app`.

## Contribute

Issues and pull requests are welcome. Read the specification of the area first, keep to the rules in [CLAUDE.md](CLAUDE.md), and add a scene for each new state of a screen. No GPL code: the project is MIT. If you have a Mac with a notch, going through [docs/TESTE-NO-MAC.md](docs/TESTE-NO-MAC.md) is the most useful help today.

## License

[MIT](LICENSE). Product names and logos belong to their owners, appear only to identify each service and imply no partnership. Dependencies are in [docs/THIRD_PARTY.md](docs/THIRD_PARTY.md).
