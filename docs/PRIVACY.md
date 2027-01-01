# Privacy

[Leia em português](PRIVACIDADE.md)

What Nocthly does with your data, as the code does it today. It describes facts and is not a legal document. Details in [specs/11-privacidade-e-seguranca.md](specs/11-privacidade-e-seguranca.md).

Nocthly has no server, no account and no telemetry. Whoever makes it receives nothing from your Mac.

## What is stored, and where

Everything is on your Mac, in your user folder.

| What | Where |
|---|---|
| Conversations and what you did on their cards, notes, meetings with their transcripts and summaries, projects, your glossary, memories and the text of what you gave as knowledge, the list of captures and of what you copied | `~/Library/Application Support/Nocthly/nocthly.sqlite` |
| Copies of the files you attach to questions, pictures in notes and meetings, meeting audio if you choose to keep it (off by default), images you copied and the picture of the page of a copied link, a recording in progress or one a crash left behind | Folders beside that file |
| Your settings, including your name, the names people call you, what you do, your preferences and instructions to the assistant, and the apps whose calls you muted | `settings.json`, in the same folder |
| Screenshots and recordings, and a copy of each meeting as files | The folder you chose. `~/Pictures/Nocthly` unless you change it |
| A copy of its own of the conversations answered by a command-line app (`claude`, `codex` or `agy`), as when you use it in the Terminal | The folder of that app. Nocthly does not read it or erase it |
| Keys of the AI and transcription services, access to your connections and calendars | The Keychain of your Mac, in a single item, `app.nocthly`. They stay in memory while the app is open |

- The database and the folder it is in are readable only by your user. Nocthly does not encrypt them: FileVault, in System Settings, encrypts the disk.
- Backups of your Mac include them, and the Keychain.
- The assistant asks before it keeps a memory, unless you let it keep them by itself in Settings > Assistant. Even then it asks when something came from outside the conversation or looks private, which is not a guarantee.
- What you copied is only kept if you turn it on. It goes away after 30 days, or the time you choose, unless you pin it. Passwords are left out as far as they can be recognized, which is not a guarantee.
- On a screen without a notch, macOS tells Nocthly when something is scrolled, to open it by pulling at the top. It looks only at the movement and the pointer, and keeps nothing. Settings > General turns it off.
- Each meeting keeps its language and, when it belongs to a calendar event, a copy of the identifier, name, time, calendar and colour of the event. So do notes written during an event. They go away with the meeting and the note.
- Meetings stay until you erase them, or for 30 days, 90 days or a year if you choose so in Settings > Meetings.
- Files you attach go when the conversation goes. Files and folders given as knowledge stay where they are: Nocthly keeps only the text it read in them.
- Skills you write or add are copied to a `Skills` folder beside the database. Nocthly also reads the ones other assistants keep in `~/.agents/skills` and `~/.claude/skills`, without changing them, and uses one only after you turn it on. Scripts inside a skill are never run.
- To connect an Obsidian vault, Nocthly reads the list of vaults Obsidian keeps and, in the one you choose, the settings of the Local REST API plugin. The key goes to the Keychain.
- What you say into a field is not recorded. What is playing is not stored.

## What leaves your Mac

| What | To whom | When |
|---|---|---|
| Your questions, and the parts of your notes, meetings, knowledge and tools needed to answer | The AI service you chose, or its command-line app | When you ask |
| What you point to with "@": the text of that note, meeting, event, project or skill | The AI service you chose, or its command-line app | When you send the question |
| The names and descriptions of the skills you turned on, and the instructions of the one it uses | The AI service you chose, or its command-line app | The names with every question; the instructions when it reads the skill |
| Files you attach. A PDF goes whole to Claude, OpenAI and Gemini, audio and video go whole only to Gemini, and the rest goes as text and pictures read on this Mac | The AI service you chose, or its command-line app | When you send the question |
| Your name, what you do, your preferences, glossary and memories, and the titles of your knowledge | The AI service you chose | With every question, and with answers in a meeting. Memories only while memory is on, and what belongs to a project only in it |
| What you did on a card, such as approving a pull request | The AI service you chose | With your next message in that conversation |
| The whole transcript, the title and the people invited, and the text in the pictures | The AI service you chose | At the end of every meeting, to write the summary |
| Parts of the transcript, and pictures of what others share | The AI service you chose | During a meeting, for live insights and suggested answers, while those settings are on, and when you ask about it |
| Parts of your notes, other meetings and tools that help to answer | The AI service you chose | During a meeting, when somebody calls you by name, without you asking, while "Tell me when my name comes up" is on |
| Requests to tools | The service you connected | When the assistant uses it, or when you use a button of a card and confirm. For a suggested answer in a meeting it only reads |
| Meeting audio of both sides, its language, and up to 100 names and terms to spell right | Deepgram or ElevenLabs | Only if you choose one of them in Settings > Meetings, with your own key. The confirmation of every meeting names it |
| Requests for your events, the ones you have created and your answers to invitations | Google or Microsoft | Only for the calendars you signed in to in Connections > Calendars. Creating and answering only with your approval, and guests and the organizer are told, as those services do |
| Files | The cloud of a drive, through its own app | Only if you choose a folder in a drive |
| A copied item | The AI service you chose | Only when you ask about that item |
| The address of a link you copied, without its tracking codes | The site of that link | When it shows up in the clipboard history, while the history and the link previews are on |

With Apple's on-device model, the answers are made on your Mac. Chosen in Settings > Intelligence for meetings, summaries and small tasks, it keeps the text of meetings here too, unless you ask another model about it.

These requests carry nothing of yours beyond the key or sign-in of that service, but whoever receives them sees your IP address, as with any site:

- the list of models of your AI service;
- your connections, when Nocthly opens or the network returns, to sign in and ask which tools they have;
- whose account it is, asked of a service you just connected;
- the speech models, from Apple or, with the multilingual engine, from Hugging Face;
- pictures in the results of a connected service;
- the cover of a song, from Spotify, only when Spotify itself is asked what plays, because the usual way does not say or you chose official methods only;
- the releases page on GitHub, only when you press "Check for updates".

Meeting audio is transcribed on your Mac and stays there, unless you choose a cloud service for it. Deepgram is asked not to keep it. ElevenLabs may keep it: only its enterprise customers can turn that off. What you say into a field is always transcribed on your Mac. A recording you attach to a question goes to Gemini, and for any other model it is transcribed here.

The visit to the site of a copied link carries no cookies and no account, but the site sees your IP address, as in any visit. Links that carry a code, a sign-in or an invitation are not opened, as far as they can be recognized, which is not a guarantee.

Each AI service and each connection handles what it receives under its own terms.

## What macOS asks

Microphone, system audio, screen recording, calendars, reminders, a drive, the Desktop, Documents and Downloads folders (for files you attach or give as knowledge), what other apps copy and, in one case, control of Music, Spotify, TV, QuickTime Player or VLC. The microphone is for meetings, recordings and speaking instead of typing. Each one is asked when you use what needs it, none is required, and System Settings > Privacy & Security takes it back.

## Taking your data with you

**Settings > Privacy > Export everything** writes meetings, notes, conversations with their files, copied items, projects, glossary, memories and your skills to a new folder where you choose, in Markdown and JSON. Of your knowledge go the list and the texts you wrote: files and folders are yours and stay where they are. Your AI keys never go. There are other ways too:

- **Meetings:** each one that ends becomes a folder with notes, transcript and pictures, in Markdown and PNG, unless you turn it off in Settings > Storage.
- **Notes:** choose a folder in Settings > Notes and they are kept there as Markdown.
- **Captures:** they are already ordinary files.
- **The database itself:** quit Nocthly and copy `~/Library/Application Support/Nocthly`. The database is SQLite, which many programs open.

## Erasing

Settings > Privacy > Erase data, by kind or everything, after saying how many items go.

"Everything" erases conversations, meetings, notes, captures from the list, connections and calendars with their access, what you copied, what the assistant knows about you and projects. **It leaves:**

- captures and meeting folders in your own folder, which are your files;
- the keys of the AI services, which you remove in Settings > Intelligence, and of the transcription services, in Settings > Meetings;
- your settings, including your name and preferences;
- the original files you gave as knowledge;
- the conversations that a command-line app kept in its own folder.

To leave nothing: erase everything, remove the keys, quit the app and delete `~/Library/Application Support/Nocthly`, the app and the files you no longer want. What `claude`, `codex` or `agy` kept is erased in each of them. Backups and what was already sent to other services are not reached.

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
