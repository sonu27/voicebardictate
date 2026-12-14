# VoiceBarDictate (Native macOS Menu Bar Dictation)

Native SwiftUI/AppKit menu bar app for dictation using OpenAI, Gemini Transcribe Live 1, or Apple On-Device.

## Features

- Menu bar app. Click the icon for the dictation panel: start or stop dictation, switch engines, and copy or paste the last transcript again. Right-click it for Settings and Quit.
- Dark mode only. The design reference is in [`docs/design`](docs/design).
- Global hotkey, `Control + Option + Space` by default. Change it in Settings.
- Two shortcut behaviors:
  - **Toggle** (default): press once to start recording, press again to stop and transcribe
  - **Hold to talk**: record while the shortcut is held, transcribe on release
- While dictating, the overlay shows a timer and input level meter. With Gemini and Apple On-Device, the live preview expands upwards and scrolls as you speak. Scroll back to review earlier words. `Escape`
  cancels and `Return` finishes; you can also click **Insert** or **Cancel** in the overlay. It shows
  "Transcribing…" after you stop and disappears as soon as the text is pasted.
- **OpenAI** (default) records to a local 16 kHz m4a and uploads it to `/v1/audio/transcriptions` when you stop. The model ID (`gpt-transcribe` by default) is configurable.
- **Gemini Transcribe Live 1** streams 16 kHz mono audio to Google while you speak. The overlay shows a changing preview. When you stop, VoiceBar pastes the final transcript once. You can [add vocabulary hints and enable Smart transcription](#gemini-vocabulary-and-smart-transcription) without a second upload. [Google limits live sessions to 10 minutes](https://aistudio.google.com/docs/live-api/live-transcribe#limitations). Canceling stops the stream and discards the result. Audio already sent cannot be recalled.
- **Apple On-Device** transcribes locally without an API key on supported Macs running macOS 26 or later. Audio streams into Apple's SpeechAnalyzer while you speak, so partial text appears in the overlay and the result is ready almost as soon as you stop. The language model downloads in the background when you first select this engine.
- Pastes the transcript into the active app with a synthetic `Cmd+V`, then restores your previous clipboard. The temporary clipboard entry is marked transient, so clipboard managers ignore it.
- OpenAI and Gemini keys stored separately in macOS Keychain
- Low idle CPU usage (no always-on audio processing)
- Optional start-at-login toggle (when running from the signed `.app` bundle)

## Run

Building from source requires Xcode 26 or later with the macOS 26 SDK or later for Apple’s SpeechAnalyzer APIs.
The app runs on macOS 14 or later. Apple On-Device requires macOS 26 or later and a supported Mac.

```bash
cd VoiceBarDictate
swift run
```

## Test

```bash
swift test
```

Tests use Swift Testing and cover settings persistence and migration, `.env` parsing, OpenAI request building and regional endpoint hints, Gemini streaming with a simulated WebSocket, shortcut validation, and the audio conversion and m4a encoding pipeline. Microphone capture, transcription, and paste injection still need manual verification.

## Run Without Terminal (Dockless Menu Bar App)

Build a real `.app` bundle (agent app), then launch it from Finder. The app runs in the menu bar only and does not show in the Dock.

```bash
OPEN_APP=1 ./scripts/build-app-bundle.sh
```

The bundle identifier defaults to `dev.arai.VoiceBarDictate`. Override it with `PRODUCT_BUNDLE_IDENTIFIER`, but keep it stable: macOS ties microphone and Accessibility permissions to it. `APP_VERSION` and `BUILD_NUMBER` set the bundle version.

After launch, right-click the menu bar icon and choose **Quit VoiceBar** to exit.

Optional local signing certificate. Ad-hoc builds get a new signature every time, so macOS drops the
Accessibility approval after each rebuild; signing with a stable certificate (any identity from
`security find-identity -v -p codesigning`) keeps it:

```bash
SIGNING_MODE=selfcert \
CODE_SIGN_IDENTITY="VoiceBarDictate Local Self Sign" \
OPEN_APP=1 \
./scripts/build-app-bundle.sh
```

Developer ID signing with the hardened runtime, for distribution:

```bash
SIGNING_MODE=developer-id \
CODE_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
./scripts/build-app-bundle.sh
```

## Release Signing and Notarization

Ad-hoc signatures change on every build, so macOS asks users to grant microphone and Accessibility permission again after each update. Signing with a Developer ID certificate and notarizing avoids that, and removes the Gatekeeper warning on first launch.

The release workflow (`.github/workflows/release-dmg.yml`) signs and notarizes automatically when these repository secrets are set. Without them it falls back to an ad-hoc build and logs a warning.

| Secret | Value |
|---|---|
| `DEVELOPER_ID_CERTIFICATE_P12` | Base64 of the exported "Developer ID Application" certificate (`.p12`) |
| `DEVELOPER_ID_CERTIFICATE_PASSWORD` | Password for that `.p12` |
| `NOTARY_KEY_P8` | Contents of the App Store Connect API key (`AuthKey_XXXX.p8`) |
| `NOTARY_KEY_ID` | API key ID |
| `NOTARY_ISSUER_ID` | API issuer ID |

To notarize locally, build and sign the DMG, then run:

```bash
NOTARY_KEY_PATH=~/keys/AuthKey_XXXX.p8 NOTARY_KEY_ID=XXXX NOTARY_ISSUER_ID=xxxx-xxxx \
./scripts/notarize.sh dist/VoiceBarDictate.dmg
```

## Xcode Signing (Local)

This repository is a pure Swift package, so code signing values are applied locally (Xcode/xcodebuild), not persisted in `Package.swift`.

No Apple Developer membership is required for local self-signing.

1. Install full Xcode and point `xcode-select` at it:

```bash
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
```

2. Build with default ad-hoc signing (recommended if you do not have an Apple Developer account):

```bash
./scripts/xcode-build-signed.sh
```

3. Optional: use your own local self-signed cert from Keychain:

```bash
SIGNING_MODE=selfcert \
CODE_SIGN_IDENTITY="My Local Mac Dev Cert" \
./scripts/xcode-build-signed.sh
```

4. Optional overrides:
   - `SIGNING_MODE` (`auto` default; values: `adhoc`, `selfcert`, `apple`)
   - `DEVELOPMENT_TEAM` (only needed for `SIGNING_MODE=apple`)
   - `PRODUCT_BUNDLE_IDENTIFIER` (default: `dev.arai.VoiceBarDictate`)
   - `CONFIGURATION` (default: `Debug`)
   - `DERIVED_DATA_PATH` (default: `.build/XcodeDerivedData`)

## Use `.env` For API Keys (Debug Builds Only)

In debug builds, if a `.env` file exists in the working directory or any parent, each nonempty key (`OPENAI_API_KEY` or `GEMINI_API_KEY`) overrides Keychain access for that provider only. Release builds ignore `.env` files.

```bash
cp .env.example .env
# edit .env and set OPENAI_API_KEY, GEMINI_API_KEY, or both
swift run
```

## Setup

1. Launch the app (from `swift run` or Xcode).
2. Open Settings: right-click the menu bar icon and choose **Settings…**, or use the `⋯` button in the panel.
3. Choose an engine. For Gemini Transcribe Live 1, enter a [Gemini API key from Google AI Studio](https://aistudio.google.com/apikey). Leave Language blank for automatic detection or use a language tag such as `en-GB`. For OpenAI, enter your OpenAI API key. Apple On-Device needs no key.
4. If you use OpenAI with a regional project, set the API Base URL:
   - EU: `https://eu.api.openai.com`
   - US: `https://us.api.openai.com`
5. Optional: click the shortcut to record a new one, and choose toggle or hold-to-talk.
6. Grant microphone permission when prompted.
7. On first launch, the app shows the macOS Accessibility prompt. If you skip it, the panel shows a notice
   that opens System Settings. Check **Settings → Shortcut → Accessibility** for **Granted** or a link to
   System Settings. VoiceBar refreshes the status when you return. It relaunches only
   if macOS does not allow key capture yet.
8. To run at login, open Settings and enable **Start at login**.

## Vocabulary learning

Turn on **Settings → Vocabulary learning → Learn from dictations** and click **Save**. This is off by default.
VoiceBar looks for distinctive spellings in completed dictations from any engine. It counts a word once per
dictation. A matching text box or window term from the same Gemini session gives the word extra weight.
VoiceBar uses the existing context snapshot and does not monitor edits after pasting.

Under **Review words…**, search the **Suggested** list and approve spellings for **Learned**. The menu
beside each word lets you edit, delete or ignore it. Deleted words can return. **Ignored** words are excluded
from future suggestions and automatic context until you unignore them. An explicit personal dictionary entry
still wins. Click **Done**, then **Save** in Settings.

Learning stores words, counts, and review choices in local preferences, with up to 500 pending suggestions.
These may include private names. It does not store full transcripts or audio in the library. Only approved
learned spellings are added to future Gemini requests, including words learned from other engines. The personal
dictionary and enabled automatic sources can independently send the same word. Turning off learning pauses
collection and use of learned spellings. **Clear vocabulary…** removes the library, including exclusions,
and keeps your personal dictionary.

## Gemini vocabulary and Smart transcription

Select **Gemini Transcribe Live 1** in Settings. These options affect Gemini only.

- **Personal dictionary** saves preferred spellings on this Mac. Separate words or phrases with commas or new lines. VoiceBar sends these terms to Google on each Gemini dictation. Leave the dictionary empty to send none.
- **Use text near the cursor** looks for names, acronyms and technical identifiers in the focused text field.
- **Use visible text in the active window** considers accessible static text such as conversation messages. It skips editable fields. Both automatic sources start off and apply across apps when enabled.
- **Context** in the recording overlay shows the terms sent to Gemini at the start of this dictation. Each term appears under the first source that added it (dictionary, learned words, text box or window). VoiceBar remembers whether you left the list open or closed, even after you quit. Opening it does not scan the screen again.
- **Review last vocabulary** shows the terms sent with the last Gemini session. This list stays in memory and resets on the next Gemini dictation, a vocabulary settings change or app exit.
- **Smart transcription** lets Gemini clean up fillers and apply spoken corrections to the current dictation. The live preview can differ from the final paste. Existing documents are never supplied as editing input.

VoiceBar uses macOS Accessibility once at the start of dictation. It takes no screenshots. Automatic hints are limited to 80 terms within Google's 1,000-term total. Personal entries take priority, followed by approved learned spellings, the text field and then the window. VoiceBar skips recognised password fields and filters likely sensitive tokens, but extracted names and identifiers can still be confidential. Leave automatic sources and learning off for sensitive work. The dictionary is saved in local preferences, so keep secrets out of it.

## Upgrading

- Settings from earlier versions that stored a retired OpenAI model ID (for example `gpt-4o-mini-transcribe`) switch to `gpt-transcribe` on first launch, and the panel says so once.
- An API key saved under the old `com.codex.voicebardictate` Keychain service moves to `dev.arai.VoiceBarDictate` the first time it is read.

## Notes

- If you run this via Terminal (`swift run`), macOS may attribute privacy prompts to Terminal.
- For regular daily use, open `Package.swift` in Xcode and run it from Xcode so permissions are tied to the app/debug target.
