<p align="center">
  <img src="docs/images/app-icon.png" width="96" alt="">
</p>

<h1 align="center">VoiceBar</h1>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="MIT License"></a>
</p>

<p align="center">
  <strong>Dictation from your Mac’s menu bar.</strong><br>
  Press <kbd>⌃ Control</kbd> + <kbd>⌥ Option</kbd> + <kbd>Space</kbd> and speak.<br>
  Press again to paste the finished text where you’re typing.
</p>

<p align="center">
  <a href="https://github.com/sonu27/voicebar/releases/latest"><strong>Download for macOS</strong></a> ·
  <a href="docs/development.md">Build from source</a> ·
  <a href="https://github.com/sonu27/voicebar/issues">Report an issue</a>
</p>

<p align="center">
  <img src="docs/images/dictation.png" width="596" alt="Gemini live dictation with the Context panel open, showing seven vocabulary hints grouped by source.">
</p>

*Gemini live preview with Context open.* In this example, **Northstar** is in your dictionary, **PostgreSQL** is a spelling you approved, and **Maya** came from the active text box.

## 📋 Requirements

- **macOS 14 or later** and a microphone. Apple On-Device requires **macOS 26 or later**, a supported Mac and a supported language.
- **Permissions** — Microphone for recording and Accessibility for automatic paste, Return and Escape controls, and optional text context.
- **For cloud transcription** — Internet access and your own API key for the engine you choose. Provider charges may apply.

## ✨ Choose your engine

| Engine | When you see text | Where audio goes | What you need |
| --- | --- | --- | --- |
| **Gemini Transcribe Live 1** | As you speak | Streams to Google | [Gemini API key](https://aistudio.google.com/apikey) |
| **Apple On-Device** | As you speak | Stays on your Mac | One-time language model download, no key |
| **OpenAI** (default) | After you stop | Uploads to your configured endpoint | [OpenAI API key](https://platform.openai.com/api-keys) |

## 🚀 Your first dictation

1. [Download the latest DMG](https://github.com/sonu27/voicebar/releases/latest). Open it, drag **VoiceBar.app** into **Applications** and launch it from there.
2. Allow **Accessibility** when prompted. Look for the waveform in your menu bar.
3. Right-click the waveform and open **Settings… → Transcription → Engine**. Choose an engine, enter a key if needed and click **Save**. Apple’s language model downloads automatically.
4. Click in a text box. Press <kbd>Control</kbd> + <kbd>Option</kbd> + <kbd>Space</kbd>, allow microphone access and speak. Press the shortcut again to finish.

**Only the final text is pasted.** Live previews can change as you speak. Keep the destination field focused until the overlay disappears.

<details>
<summary>Upgrading from v1.1.0 or earlier</summary>

Quit the old app before installing VoiceBar. The name on disk has changed, so Finder may leave both copies in Applications. Keep only the new copy there once you’ve checked your settings.

VoiceBar reuses the same preferences and Keychain entries. macOS also checks the app’s [signing identity](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements). Switching between local and release builds or installing an ad-hoc build can trigger fresh permission or password prompts.

</details>

## 🎙️ Everyday controls

| Action | How it works |
| --- | --- |
| Toggle (default) | Press the shortcut once to start and again to finish. |
| Hold to talk | Choose **Settings → Shortcut → Behavior → Hold to talk**. Hold the shortcut to record and release to insert. |
| Change the shortcut | Click the key combination beside **Global Shortcut** in Settings and press a new one. |
| Finish or cancel | Press <kbd>Return</kbd> to insert or <kbd>Esc</kbd> to discard. You can also click **Insert** or **Cancel**. |
| Review a long dictation | Scroll back in the live preview. It grows upwards from the bottom of the screen and follows new words. |
| Reuse the last result | Click the waveform and choose **Copy** or **Paste again**. |
| Switch engines | Open the menu bar panel between dictations. You can also start and stop recording there. |

The overlay shows elapsed time, microphone levels and warnings if audio stops coming through. VoiceBar runs without a Dock icon and only listens during dictation. The signed app also supports **Start at login**.

## 🎛️ Tune your transcription

- **Language** accepts tags such as `en-GB`. Leave it blank for automatic detection with Gemini or OpenAI, or to use your system language with Apple.
- **Gemini** offers **Smart transcription** to remove fillers and apply spoken corrections. Say *“Let’s meet on Tuesday, sorry, Thursday”* and the final text can read *“Let’s meet on Thursday.”*
- **OpenAI** lets you change the model (default `gpt-transcribe`), add a **Prompt Hint** and set the **API Base URL**. Regional projects can use `https://eu.api.openai.com` or `https://us.api.openai.com`.

## 🧠 Give Gemini the right spellings

Select Gemini in Settings to reveal **Gemini vocabulary**. Start with names, acronyms or phrases you use often. Automatic context and vocabulary learning are **off by default**.

| Source | How it works |
| --- | --- |
| **Dictionary** | Enter preferred spellings in **Personal dictionary**, separated by commas or new lines. Gemini receives them on every dictation. |
| **Learned** | Approve suggested spellings for future Gemini sessions while learning is enabled. |
| **Text box** | Enable **Use text near the cursor** to find terms in the focused field. |
| **Window** | Enable **Use visible text in the active window** to include terms from accessible text such as conversation messages. |

VoiceBar checks enabled sources once when recording starts. It extracts terms locally, removes duplicates in the order above and includes up to 80 automatic terms within [Gemini’s 1,000-term limit](https://aistudio.google.com/docs/live-api/live-transcribe#limitations).

**See what was sent.** Open **Context** while recording to inspect the exact terms by source. VoiceBar remembers whether you left it open. After dictating, use **Review last vocabulary** in Settings. This list clears on the next Gemini session, a vocabulary settings change or quit.

> [!IMPORTANT]
> Automatic context applies across apps. VoiceBar uses macOS Accessibility and takes no screenshots. It skips recognised password fields, but private names and identifiers can still reach Google. The inspector shows terms already sent. Leave automatic context off for sensitive work and keep secrets out of your dictionary.

## 📖 Build a vocabulary you control

Turn on **Settings → Vocabulary learning → Learn from dictations** and click **Save**. VoiceBar suggests distinctive words from completed dictations across all three engines. Repeated words and matches with Gemini context rank higher.

<p align="center">
  <img src="docs/images/vocabulary-review.png" width="480" alt="Vocabulary review with suggested words, spoken and context counts, and an Approve button for each spelling.">
</p>

Open **Review words…** to search, approve or edit spellings. Click **Done**, then **Save**. Approved words can go to Google on future Gemini dictations, even if you first spoke them using Apple or OpenAI.

<details>
<summary>What happens when I ignore, delete or clear words?</summary>

- **Ignore** excludes a word from suggestions and automatic context until you unignore it. An explicit personal dictionary entry still takes priority.
- **Delete** removes a word. It can appear again in a future dictation.
- **Turn learning off** to pause collection and sharing of learned words. The dictionary and automatic context work independently.
- **Clear vocabulary…** removes the library and exclusions, keeping your personal dictionary.

VoiceBar stores words, counts and review choices locally, with up to 500 pending suggestions. Each word counts once per dictation. VoiceBar never monitors edits after pasting.

</details>

## 🔒 Privacy and storage

- **API keys** live in separate macOS Keychain entries. VoiceBar reads a key when you use that engine for dictation or open its settings. Apple On-Device needs neither key.
- **Audio** stays local with Apple. VoiceBar deletes temporary OpenAI recordings after the request or cancellation. Cancelling a cloud dictation discards the result but cannot recall data already sent.
- **Vocabulary** lives in local preferences. The dictionary and learning library can contain private names. The library stores words and counts without keeping entire transcripts.
- **The last transcript** stays in memory until replaced or you quit. VoiceBar pastes with ⌘V and restores your previous clipboard if it hasn’t changed. Clipboard managers may retain the text.

## 🚧 What’s not supported

- **Platforms and appearance** — macOS only, with a dark interface. No iOS, Windows, Linux or light theme.
- **Audio sources** — VoiceBar uses the system input. No in-app microphone picker, system audio capture, file imports or speaker labels. [Gemini live sessions last up to 10 minutes](https://aistudio.google.com/docs/live-api/live-transcribe#limitations).
- **Editing and history** — No live typing into other apps, automatic message sending, voice commands to rewrite existing documents, translation mode, transcript archive or audio replay.
- **Engines** — Apple is the only built-in offline engine. No local Whisper, Parakeet or Cohere runner, automatic fallback or per-app engine profiles.
- **App compatibility** — Some apps expose little text through Accessibility or ignore simulated paste. Vocabulary hints can improve recognition but can’t guarantee a spelling.

## 🛠️ Troubleshooting

| Problem | Try this |
| --- | --- |
| VoiceBar reports a paste failure | Press <kbd>⌘</kbd> + <kbd>V</kbd> to paste the transcript it left on your clipboard. |
| Automatic paste isn’t working | Check **Settings → Shortcut → Accessibility**. If needed, choose **Open System Settings…** and enable **VoiceBar**. Return to VoiceBar and look for **Granted**. |
| No microphone activity | Check **System Settings → Sound → Input** and **Privacy & Security → Microphone**. |
| Shortcut already in use | Record a different combination with Control, Option or Command, or use a function key. |
| Apple On-Device isn’t ready | Check macOS and language support, then connect to the internet for the initial download. |

## 🧑‍💻 Development

VoiceBar is a native SwiftUI and AppKit app. See the [developer guide](docs/development.md) for building, testing, signing and releases, or browse the [design notes](docs/design/README.md).

## 📄 License

VoiceBar is available under the [MIT License](LICENSE).

Copyright © 2026 Amarjeet Singh Rai
