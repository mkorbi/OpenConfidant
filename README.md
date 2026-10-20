# OpenConfidant

A macOS menu-bar app for **real-time, on-device audio transcription** using Whisper.

> Status: **feature-complete v0.1.** All planned features are implemented and the
> app builds and launches. The pieces that need real hardware/permissions to
> exercise (mic capture, global shortcut, text insertion, model downloads) are
> wired against the real APIs but should be tried on-device — see
> [Trying it out](#trying-it-out).

## Features (target)

- 🎙️ Real-time audio recording and transcription
- 🧠 **Whisper** transcription (via [WhisperKit](https://github.com/argmaxinc/argmax-oss-swift)) — download models directly from the app
- ⌨️ Global keyboard shortcuts — key combos or a single modifier (Left ⌘, Right ⌥, Fn)
- ✊ Hold-to-record mode — hold to record, release to stop
- 📁 Drag & drop audio files with queue processing
- 🎤 Microphone selection — built-in, external, Bluetooth, and iPhone (Continuity) mics
- 🌍 Multiple languages with auto-detection
- 🚀 First-run onboarding + optional launch at login

## Requirements

- macOS 14.0+ (Apple Silicon recommended — CoreML/Metal accelerated)
- Xcode 16+ (Xcode 26 verified)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`) — the
  `.xcodeproj` is generated from [`project.yml`](project.yml), which is the source of truth.

## One-time setup

The full Xcode toolchain must have its license accepted before anything compiles:

```sh
sudo xcodebuild -license accept
# Optional but recommended so plain `xcodebuild` uses full Xcode:
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
```

## Build & run

```sh
# 1. (Re)generate the Xcode project whenever project.yml or the file layout changes
xcodegen generate

# 2. Build from the command line…
xcodebuild -project OpenConfidant.xcodeproj -scheme OpenConfidant -configuration Debug build

# …or just open it and press ⌘R
open OpenConfidant.xcodeproj
```

The app launches as a menu-bar icon (no Dock icon — it's an `LSUIElement` agent).

> **Signing:** configured for local ad-hoc signing (`CODE_SIGN_IDENTITY = "-"`, no
> Team required) with the App Sandbox **off** (global shortcuts, Accessibility,
> and Input Monitoring are incompatible with the sandbox).

## Deploying for personal use

An app you build locally has no quarantine flag, so **Gatekeeper doesn't warn** —
it's a normal app the moment it's in `/Applications`. To make a proper Release
build and a DMG:

```sh
Scripts/package.sh            # → dist/OpenConfidant-<version>.dmg
Scripts/package.sh --install  # also copies it to /Applications
```

Open the DMG and drag **OpenConfidant** onto **Applications**, or use `--install`.

**Permissions & rebuilds.** macOS ties the Accessibility / Input-Monitoring grant
to the app's signature. With ad-hoc signing the signature changes every build, so
a rebuild makes macOS *forget* the grant. Two ways to deal with it:

- Just don't rebuild — grant once on your installed copy and it sticks.
- Or create a stable local identity so grants survive rebuilds:
  ```sh
  Scripts/create_local_cert.sh                                   # one-time
  SIGN_IDENTITY="OpenConfidant Local Signing" Scripts/package.sh --install
  ```
  (The first signed build may show a keychain prompt — click **Always Allow**.)

**Sharing with others** is different: for someone else to open it without a
Gatekeeper warning you need the **Apple Developer Program** ($99/yr) for a
*Developer ID Application* certificate, **Hardened Runtime**, and **notarization**
(`notarytool` + `stapler`). The Mac App Store isn't an option — it requires the
App Sandbox, which this app's global shortcut can't use.

## Architecture

```
Sources/OpenConfidant/
├── App/           OpenConfidantApp (@main), AppDelegate, AppState, Preferences
├── Model/         CoreTypes (engine/mode/state enums), Language
├── MenuBar/       MenuBarView — the menu-bar popover
├── Settings/      Tabbed preferences (General, Model, Shortcuts, Microphone)
└── Resources/     Info.plist, entitlements
```

- **State vs. settings:** transient runtime state lives in `AppState`
  (`@Observable`, `@MainActor`); persistent user settings live in `Preferences`
  (backed by `UserDefaults`). Both are injected via the SwiftUI environment.
- **Swift 5 language mode** during bring-up to avoid Swift 6 strict-concurrency
  churn; we can tighten to Swift 6 later.

## Roadmap

| Phase | Area | Status |
|-------|------|--------|
| 1 | Xcode project & build config | ✅ done |
| 2 | Menu-bar shell, state, settings | ✅ done |
| 3 | Audio recording + microphone selection | ✅ done |
| 4 | Transcription engine (Whisper) | ✅ done |
| 5 | Model catalog, download & management | ✅ done |
| 6 | Global shortcuts & recording modes | ✅ done |
| 7 | Text insertion into focused app | ✅ done |
| 8 | Drag & drop file transcription + queue | ✅ done |

## Trying it out

1. **Build & run** (see above), or `open OpenConfidant.xcodeproj` and press ⌘R. A
   waveform icon appears in the menu bar, and a **welcome walkthrough** opens on
   first launch to guide you through permissions and downloading a model. (Reopen
   it any time from Settings → *General* → "Show the welcome walkthrough".)
2. **Download a model:** menu bar → Settings → *Model* → select a model, click
   **Download** (start with *Base*).
3. **Grant permissions when asked:**
   - *Microphone* — on first recording.
   - *Accessibility* (Settings → *Shortcuts* → **Enable…**) — for the global
     shortcut and pasting into other apps. macOS may also list it under *Input
     Monitoring*.
4. **Dictate:** hold **Right ⌥** (the default) and speak, release to transcribe —
   the text pastes into whatever app is focused. Or use the menu bar's *Start
   Recording* button. Switch to toggle mode in *Settings → Shortcuts*.
5. **Transcribe files:** menu bar → *Transcribe Files…* → drag audio files onto the
   drop zone; they process one by one.

## Long recordings & meetings

- **Audio goes to disk while you talk** — a 16 kHz 16-bit WAV (~115 MB per hour)
  in `~/Library/Application Support/OpenConfidant/Recordings`, so memory stays
  flat however long you record. It's deleted once the transcript is delivered.
- **Nothing is lost on a crash or quit.** Unfinished recordings (and ones whose
  transcription failed) are repaired and transcribed on the next launch; they
  show up in *Transcribe Files*.
- **The Mac stays awake** (no idle sleep) while recording and transcribing.
  Closing a laptop lid still sleeps it — no app can prevent that.
- **Long transcripts are saved, not pasted.** Recordings longer than the limit
  in *Settings → General → Output* (default 3 min) are saved as a `.txt` file in
  `…/OpenConfidant/Transcripts` (and copied to the clipboard if enabled).
- **Progress & quality:** transcription uses WhisperKit's voice-activity chunking
  (splits at pauses — faster, and far fewer invented phrases during silence) and
  shows a progress bar. Only one transcription runs at a time.
- **Memory during transcription:** WhisperKit loads the whole recording into
  memory while transcribing it (~230 MB per hour of audio), then releases it.
- **Only your microphone is recorded.** In a call with headphones, the other
  participants aren't captured — that needs system-audio capture (not built yet).
- Use **Toggle** mode for long sessions; Hold-to-record is meant for dictation.

## Notes & limitations

- **Model badges** update whenever a model loads — including one that
  auto-downloads on first dictation — not only when downloaded from the Models
  tab. (Models downloaded by a *different* app aren't detected until first load.)
- **Menu-bar dictation** re-activates the app you were last working in before
  pasting, so the transcript lands there rather than in OpenConfidant.

## License

TBD.
