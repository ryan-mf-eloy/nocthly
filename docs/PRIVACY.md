# Privacy

[Leia em português](PRIVACIDADE.md)

What Nocthly does with your data, as the code does it today. It describes facts and is not a legal document. Details in [specs/11-privacidade-e-seguranca.md](specs/11-privacidade-e-seguranca.md).

Nocthly has no server, no account and no telemetry. Whoever makes it receives nothing from your Mac.

## What is stored, and where

Everything is on your Mac, in your user folder.

| What | Where |
|---|---|
| Conversations, notes, meetings with their transcripts and summaries, projects, the list of captures and of what you copied | `~/Library/Application Support/Nocthly/nocthly.sqlite` |
| Pictures in notes and meetings, meeting audio if you choose to keep it (off by default), images you copied | Folders beside that file |
| Your settings, including your name, the names people call you and your instructions to the assistant | `settings.json`, in the same folder |
| Screenshots and recordings, and a copy of each meeting as files | The folder you chose. `~/Pictures/Nocthly` unless you change it |
| Keys of the AI services and access to your connections | The Keychain of your Mac, under `app.nocthly` |

- The database and the folder it is in are readable only by your user. Nocthly does not encrypt them: FileVault, in System Settings, encrypts the disk.
- Backups of your Mac include them, and the Keychain.
- What you copied is only kept if you turn it on. It goes away after 30 days, or the time you choose. Passwords are left out as far as they can be recognized, which is not a guarantee.
- What is playing is not stored.

## What leaves your Mac

| What | To whom | When |
|---|---|---|
| Your questions, what you attach, and the parts of your notes, meetings and tools needed to answer | The AI service you chose, or its command-line app | When you ask |
| Parts of the transcript, and pictures of what others share | The AI service you chose | During and after a meeting, for insights, suggested answers and the summary, while those settings are on |
| Requests to tools | The service you connected | When the assistant uses it |
| Files | The cloud of a drive, through its own app | Only if you choose a folder in a drive |
| A copied item | The AI service you chose | Only when you ask about that item |

With Apple's on-device model, the answers are made on your Mac.

These requests carry nothing of yours, but whoever receives them sees your IP address, as with any site:

- the list of models of your AI service;
- the speech models, from Apple or, with the multilingual engine, from Hugging Face;
- pictures in the results of a connected service;
- the cover of a song, from Spotify, only when Spotify itself is asked what plays, because the usual way does not say or you chose official ways only;
- the releases page on GitHub, only when you press "Check for updates".

Meeting audio is transcribed on your Mac and never leaves it. Each AI service and each connection handles what it receives under its own terms.

## What macOS asks

Microphone, system audio, screen recording, calendars, reminders, a drive, what other apps copy and, in one case, control of Music, Spotify, TV, QuickTime Player or VLC. Each one is asked when you use what needs it, none is required, and System Settings > Privacy & Security takes it back.

## Taking your data with you

**Settings > Privacy > Export everything** writes meetings, notes, conversations, copied items and projects to a new folder where you choose, in Markdown and JSON. Your AI keys never go. There are other ways too:

- **Meetings:** each one that ends becomes a folder with notes, transcript and pictures, in Markdown and PNG, unless you turn it off in Settings > Storage.
- **Notes:** choose a folder in Settings > Notes and they are kept there as Markdown.
- **Captures:** they are already ordinary files.
- **The database itself:** quit Nocthly and copy `~/Library/Application Support/Nocthly`. The database is SQLite, which many programs open.

## Erasing

Settings > Privacy > Erase data, by kind or everything, after saying how many items go.

"Everything" erases conversations, meetings, notes, captures from the list, connections with their access, what you copied and projects. **It leaves:**

- captures and meeting folders in your own folder, which are your files;
- the keys of the AI services, which you remove in Settings > Intelligence;
- your settings.

To leave nothing: erase everything, remove the keys, quit the app and delete `~/Library/Application Support/Nocthly`, the app and the files you no longer want. Backups and what was already sent to other services are not reached.

## Other people in your meetings

Nocthly asks you to confirm, before each meeting, that people know, and has a message ready to paste. It cannot know whether you told them. In many places recording or transcribing without telling, or without everyone agreeing, is against the law. That is your responsibility.

## For whoever publishes the app

This page is not legal advice, and **no lawyer has reviewed it or the app**. Before promoting it, have reviewed:

- **Consent to record and transcribe:** the rules of each country or state, whether the confirmation and the ready message are enough, and employees and minors in calls.
- **LGPD (Brazil) and GDPR (Europe):** who is the controller of the data of the other people in a call, the legal basis, transfers to AI services abroad, how people exercise their rights, and whether the personal-use exemption applies.
- **Voices and faces:** whether telling speakers apart and pictures of shared screens count as biometric or sensitive data.
- **Hiding from captures:** how it is presented, given what may be expected of transparency in a call, exam or interview.
- **Terms and brands:** the terms of each AI service and connection, and the use of their names and logos.
- **Contact:** who answers privacy questions, and how.
