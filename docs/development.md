# Building VoiceBar

[← Back to VoiceBar](../README.md)

Use **Xcode 26 or later** with the macOS 26 SDK for Apple’s SpeechAnalyzer APIs. The deployment target is macOS 14. Keep Apple On-Device code behind a macOS 26 availability check.

The [Swift package](../Package.swift), executable and app bundle use `VoiceBar`. The internal module is still `VoiceBarDictate`. Keep the bundle identifier and Keychain service at `dev.arai.VoiceBarDictate`. The installed app uses its original preferences domain, and `swift run` keeps the separate `VoiceBarDictate` preferences suite.

Use the same signing identity for updates. Compare the designated requirements with `codesign -dr - /Applications/VoiceBarDictate.app` and `codesign -dr - dist/VoiceBar.app` before replacing an older installation. [Apple explains how macOS recognises an app across updates](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements).

## Build, test and run

From the repository root, run these commands or open `Package.swift` in Xcode.

```bash
swift build
swift test
swift run VoiceBar
```

Look for the waveform in the menu bar. Right-click it and choose **Quit VoiceBar** to exit. When launching from a shell, macOS may attribute permission prompts to Terminal. Use a signed app bundle to test the installed experience.

If the active developer directory points to Command Line Tools, select the full Xcode installation.

```bash
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
```

### Debug API keys

```bash
cp -n .env.example .env
# Edit .env to set OPENAI_API_KEY, GEMINI_API_KEY or both.
swift run
```

Debug builds look for `.env` in the working directory or its parents. Set `VOICEBAR_DOTENV_PATH` to specify a file when launching from Finder or a different directory. Each non-empty value overrides Keychain access for that provider only. Release builds ignore `.env`. Keep credentials and private transcripts out of source control.

### Tests and interface previews

The [Swift Testing suite](../Tests/VoiceBarDictateTests) covers settings and migrations, shortcut validation, vocabulary, audio conversion, OpenAI request construction and Gemini streaming with a simulated WebSocket. Follow the [manual verification checklist](../AGENTS.md#manual-verification-checklist) for microphone capture, real transcription, paste, clipboard restoration and permissions.

To compare debug builds with the [design reference](design/README.md), set `VOICEBAR_SNAPSHOT_DIR` to an existing directory. The app writes overlay PNGs on launch. Create a file named `cmd-popovers` in that directory to render the menu bar panel states. Use sample data for any images you share.

## Create a standalone app

```bash
OPEN_APP=1 ./scripts/build-app-bundle.sh
```

The [bundle script](../scripts/build-app-bundle.sh) builds a release app at `dist/VoiceBar.app` and signs it ad hoc by default. Omit `OPEN_APP=1` to build without launching. Use `APP_VERSION` and `BUILD_NUMBER` for versioning. Override `DIST_DIR` or `APP_DIR` to change the output location. **The script recreates the entire directory at `APP_DIR`.**

### Local signing

Ad-hoc signatures change on every build. For a copy you keep in Applications, use the same signing identity each time to avoid repeated Accessibility and Keychain prompts. A local self-signed certificate works without Apple Developer membership.

```bash
security find-identity -v -p codesigning
```

Replace the example identity with one from the list.

```bash
SIGNING_MODE=selfcert \
CODE_SIGN_IDENTITY="VoiceBarDictate Local Self Sign" \
OPEN_APP=1 ./scripts/build-app-bundle.sh
```

### Xcode builds

The [Xcode build script](../scripts/xcode-build-signed.sh) applies local signing settings without changing the package.

```bash
./scripts/xcode-build-signed.sh
```

| Variable | Default and options |
| --- | --- |
| `SIGNING_MODE` | `auto` uses `apple` if `DEVELOPMENT_TEAM` is set, otherwise `adhoc`. Use `selfcert` with `CODE_SIGN_IDENTITY` for a local certificate. |
| `DEVELOPMENT_TEAM` | Required for `apple` signing |
| `PRODUCT_BUNDLE_IDENTIFIER` | `dev.arai.VoiceBarDictate` |
| `CONFIGURATION` | `Debug` |
| `DERIVED_DATA_PATH` | `.build/XcodeDerivedData` |

## Package a release

The [CI workflow](../.github/workflows/ci.yml) checks changes. The [DMG workflow](../.github/workflows/release-dmg.yml) runs tests and publishes a disk image and SHA-256 checksum for an existing release tag. Create the `v*` tag locally and push it. Manual runs also require an existing tag. CI never creates tags and rejects names containing `-ci`.

To verify a downloaded DMG, run `shasum -a 256 VoiceBar-vX.Y.Z.dmg` with the actual filename and compare the hash with the first field in the matching `.sha256` file.

Configure all five repository secrets for Developer ID signing and notarisation. The workflow checks for the certificate and private key to select this path. If either is absent, it warns and falls back to ad-hoc signing. Missing credentials on the signing path can fail the build. macOS may warn on first launch or request permissions again after an ad-hoc update.

| Repository secret | Value |
| --- | --- |
| `DEVELOPER_ID_CERTIFICATE_P12` | Base64-encoded Developer ID Application certificate export (`.p12`) |
| `DEVELOPER_ID_CERTIFICATE_PASSWORD` | Password for the export |
| `NOTARY_KEY_P8` | Contents of the App Store Connect API private key (`.p8`) |
| `NOTARY_KEY_ID` | API key ID |
| `NOTARY_ISSUER_ID` | API issuer ID |

### Sign and notarise locally

Replace the example identity and key details below. Developer ID mode enables the hardened runtime. The [notarisation script](../scripts/notarize.sh) waits for Apple’s response, staples the ticket to the DMG and validates it.

```bash
export CODE_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)"
SIGNING_MODE=developer-id ./scripts/build-app-bundle.sh
./scripts/build-dmg.sh
codesign --force --timestamp --sign "$CODE_SIGN_IDENTITY" dist/VoiceBar.dmg

NOTARY_KEY_PATH="$HOME/keys/AuthKey_XXXX.p8" \
NOTARY_KEY_ID=XXXX \
NOTARY_ISSUER_ID=xxxx-xxxx \
./scripts/notarize.sh dist/VoiceBar.dmg
```

## Upgrade behaviour

- On first launch with a retired OpenAI model ID such as `gpt-4o-mini-transcribe`, VoiceBar switches to `gpt-transcribe` and shows a one-time notice.
- When first read, an API key stored under the old `com.codex.voicebardictate` Keychain service migrates to `dev.arai.VoiceBarDictate`.
