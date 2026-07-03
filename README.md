# OpenConfidant

A macOS menu-bar app for **real-time, on-device audio transcription** using Whisper and Parakeet.

> Status: **feature-complete v0.1.** All planned features are implemented and the
> app builds and launches. The pieces that need real hardware/permissions to
> exercise (mic capture, global shortcut, text insertion, model downloads) are
> wired against the real APIs but should be tried on-device — see
> [Trying it out](#trying-it-out).

## Features (target)

- 🎙️ Real-time audio recording and transcription
- 🧠 Two engines — **Whisper** (via [WhisperKit](https://github.com/argmaxinc/argmax-oss-swift)) and **Parakeet** (via [FluidAudio](https://github.com/FluidInference/FluidAudio)) — with in-app model downloads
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
> and Input Monitoring are incompatible with the sandbox). For distribution,
> switch to Automatic signing with a Development Team and enable Hardened Runtime
> + notarization.

## Architecture

```
Sources/OpenConfidant/
├── App/           OpenConfidantApp (@main), AppDelegate, AppState, Preferences
├── Model/         CoreTypes (engine/mode/state enums), Language
├── MenuBar/       MenuBarView — the menu-bar popover
├── Settings/      Tabbed preferences (General, Engines & Models, Shortcuts, Microphone)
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
| 4 | Transcription engines (Whisper + Parakeet) | ✅ done |
| 5 | Model catalog, download & management | ✅ done |
| 6 | Global shortcuts & recording modes | ✅ done |
| 7 | Text insertion into focused app | ✅ done |
| 8 | Drag & drop file transcription + queue | ✅ done |

## Trying it out

1. **Build & run** (see above), or `open OpenConfidant.xcodeproj` and press ⌘R. A
   waveform icon appears in the menu bar, and a **welcome walkthrough** opens on
   first launch to guide you through permissions and downloading a model. (Reopen
   it any time from Settings → *General* → "Show the welcome walkthrough".)
2. **Download a model:** menu bar → Settings → *Engines & Models* → pick an engine,
   select a model, click **Download** (start with Whisper *Base*).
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

## Notes & limitations

- **Model badges** update whenever a model loads — including one that
  auto-downloads on first dictation — not only when downloaded from the Models
  tab. (Models downloaded by a *different* app aren't detected until first load.)
- **Parakeet language:** the language setting is forwarded to Parakeet for the
  languages FluidAudio supports (≈30, mostly European); other codes fall back to
  its automatic detection. Whisper honours the full language list.
- **File transcription streams** through the engines (WhisperKit `audioPath` /
  FluidAudio `url`), so large files are not loaded fully into memory.
- **Menu-bar dictation** re-activates the app you were last working in before
  pasting, so the transcript lands there rather than in OpenConfidant.

## License

TBD.
