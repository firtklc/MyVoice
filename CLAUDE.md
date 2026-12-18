# MyVoice — Project Instructions

## What This Is

macOS menu bar dictation app. Hotkey → record → whisper.cpp transcribe → custom dictionary replace → auto-paste into active app.

## Build & Run

```bash
# Generate Xcode project (after any project.yml changes)
xcodegen generate

# Build
xcodebuild -project MyVoice.xcodeproj -scheme MyVoice -configuration Debug build

# Run tests
xcodebuild -project MyVoice.xcodeproj -scheme MyVoice -configuration Debug -destination "platform=macOS" test

# Launch. Quit the installed MyVoice first (killall MyVoice): only one copy runs, and a second
# launch exits at once (it logs "Another MyVoice is already running" in the App category)
open $(find ~/Library/Developer/Xcode/DerivedData/MyVoice-*/Build/Products/Debug -name "MyVoice.app" -maxdepth 1)
```

## Architecture

Linear pipeline of 5 components wired in `AppState` (`MyVoice/MyVoiceApp.swift`):

```
KeyboardShortcuts → Recorder → WhisperEngine → DictionaryReplacer → Paster
```

| Component | File | Responsibility |
|---|---|---|
| KeyboardShortcuts | SPM dependency (sindresorhus/KeyboardShortcuts) | Global hotkey registration, configurable via recorder UI |
| HotkeyDisplayHelper | `MyVoice/HotkeyDisplayHelper.swift` | Formats hotkey display strings (⌘⇧D) |
| HotkeySettingsView | `MyVoice/HotkeySettingsView.swift` | SwiftUI settings window with shortcut recorder |
| Recorder | `MyVoice/Recorder.swift` | AVAudioRecorder, 16kHz mono WAV to temp file |
| WhisperEngine | `MyVoice/WhisperEngine.swift` | whisper.cpp C API wrapper, singleton, loads GGML model |
| DictionaryReplacer | `MyVoice/DictionaryReplacer.swift` | Word-boundary regex replacement, JSON config |
| Paster | `MyVoice/Paster.swift` | NSPasteboard + CGEvent Cmd+V; `copy()` alone when paste is blocked |
| KeystrokeAccess | `MyVoice/KeystrokeAccess.swift` | `CGPreflightPostEventAccess` / `CGRequestPostEventAccess`: may MyVoice post Cmd+V? |
| PasteOutcome | `MyVoice/PasteOutcome.swift` | After transcription: paste, copy only, or nothing; status, sound, blocked flag |
| SingleInstance | `MyVoice/SingleInstance.swift` | Second launch exits with a log line (the test host is exempt) |

## Key Paths

- **Model:** `~/.myvoice/models/ggml-large-v3-turbo.bin` (GGML format, NOT .pt)
- **Dictionary:** `~/.myvoice/dictionary.json`
- **whisper.cpp libs:** `libs/*.dylib` (pre-built, install names fixed with `install_name_tool`)
- **whisper.cpp headers:** `include/` (whisper.h, ggml.h, etc.)
- **Module map:** `MyVoice/whisper-bridge/module.modulemap`
- **XcodeGen config:** `project.yml`
- **Feature backlog:** `backlog.md` (git-ignored — lives locally only, not in repo)

## Important Rules

- **XcodeGen:** Always run `xcodegen generate` after modifying `project.yml` or adding/removing Swift files
- **Signing:** Uses Apple Developer certificate (Team ID: M9UJ296PUQ, automatic signing) — do NOT change to ad-hoc (`-`) or permissions reset every rebuild
- **App Sandbox:** Disabled — required for CGEvent paste
- **Swift 6:** Do NOT use `DispatchQueue.main.asyncAfter` — use `Task { @MainActor in }` instead
- **whisper.cpp threading:** Never call `whisper_full()` concurrently on the same context — `isTranscribing` flag guards this
- **dylib install names:** Must match filenames exactly (no version suffixes). Use `install_name_tool -id @rpath/libname.dylib` if adding new libs
- **Launch:** Always via `open MyVoice.app`, never run the binary directly (macOS permission checks need bundle identity)
- **Bundle identity:** `MyVoice/Info.plist` must keep `CFBundleIdentifier = $(PRODUCT_BUNDLE_IDENTIFIER)` (custom
  plist, `GENERATE_INFOPLIST_FILE: false`). Until 2026-12-16 it was missing: macOS tracked MyVoice by file path, the
  single-instance check never matched, and settings lived in the `MyVoice` defaults domain (now `com.firat.MyVoice`).
  `BundleIdentityTests` guards it.
- **macOS 27.3 paste (fixed 2026-12-16):** posting Cmd+V needs `kTCCServicePostEvent`. Grant it under Privacy &
  Security → System & App Protection Override → **+** → **Override System Protections**, then relaunch MyVoice. The
  grant must be stored by bundle ID (`com.firat.MyVoice`): a path row (`client_type=1`) never matches. A System
  Settings process started before MyVoice had its bundle ID kept writing path rows until it was quit (inferred cause:
  it kept the old Info.plist). So after a bundle ID change, **quit System Settings before granting**
  (`pgrep -l SecurityPrivacyExtension` must print nothing). Check that the tccd `Publishing <TCCDEvent` log line says
  `identifier_type=Bundle ID` (command in the report). Rebuilds with `build.sh` keep the grant (verified).
  `CGRequestPostEventAccess()` never shows a dialog (that needs Apple's `com.apple.developer.assistive-technology`).
  Choose Apps reportedly leaves `CGPreflightPostEventAccess()` false, so MyVoice would only copy (untested). Without a
  grant MyVoice copies, plays "Basso" and shows "Paste blocked". Details:
  `docs/references/macos-27.3-paste-blocked-report.md`.

## Testing

- 50 unit tests (Swift Testing framework): DictionaryReplacer 13, HotkeyDisplayHelper 9,
  CursorOverlay/CoordinateConverter 6, LanguagePreference 6, KeystrokeAccess 6, PasteOutcome 4, SingleInstance 3,
  BundleIdentity 3
- Tests run inside the host app, so `Bundle.main` is MyVoice.app; they can run while the installed MyVoice is open
- System components (Recorder, Paster, WhisperEngine) tested via manual smoke tests
- TDD required for all pure logic components

## Windows version (`windows/`)

C# / .NET 10 WinForms tray app with the same pipeline and the same `~/.myvoice/` files. Independent of the Xcode
project (XcodeGen only reads `MyVoice/`). Work from `windows/` so its `global.json` applies.

```powershell
dotnet build                                                   # from windows/
dotnet test --filter-not-trait "Kind=Integration"              # unit tests (fast, safe any time)
dotnet test --culture tr-TR --filter-not-trait "Kind=Integration"   # same under a Turkish locale
dotnet test --filter-trait "Resource=GPU"                      # Whisper on the GPU (needs the model)
dotnet test --filter-trait "Resource=Win32"                    # overlay window + hotkey registration; no keys, no focus
dotnet test --filter-trait "Resource=SendsKeys"                # moves focus, presses keys — ONLY when Fırat is away
powershell -ExecutionPolicy Bypass -File build.ps1             # publish → %LOCALAPPDATA%\Programs\MyVoice + Start-menu shortcut
```

| Component | File | Mac counterpart |
|---|---|---|
| SessionStateMachine | `Core/SessionStateMachine.cs` | AppState — every decision, race and stale completion (incl. overlay show/hide); pure, unit-tested |
| DictionaryReplacer | `Core/DictionaryReplacer.cs` | DictionaryReplacer.swift (Swift tests ported) |
| MicReadiness / CaptureBuffer | `Core/MicReadiness.cs` | — (Windows-only: cold Bluetooth mic) |
| Recorder / MicSource | `Platform/Recorder.cs`, `Platform/AudioSources.cs` | Recorder.swift — NAudio 3.1 WASAPI, 16 kHz mono |
| MicKeeper / AudioDevices | `Platform/MicKeeper.cs`, `Platform/AudioDevices.cs` | — (Windows-only: holds a Bluetooth mic in headset mode between dictations) |
| WhisperEngine | `Platform/WhisperEngine.cs` | WhisperEngine.swift — Whisper.net, Vulkan runtime |
| Paster | `Platform/Paster.cs` | Paster.swift — clipboard + SendInput Ctrl+V |
| GlobalHotkey / DictationHotkey | `Platform/GlobalHotkey.cs`, `Platform/DictationHotkey.cs` | KeyboardShortcuts — RegisterHotKey; suspend/change/resume for Settings |
| Hotkey / HotkeyCapture | `Core/Hotkey.cs` | HotkeyDisplayHelper.swift — text, parsing, allowed shortcuts, the Settings recorder |
| LanguagePreference | `Core/LanguagePreference.cs` | LanguagePreference.swift (Swift tests ported) |
| OverlayPositioner / OverlayMeter | `Core/OverlayPositioner.cs`, `Core/OverlayMeter.cs` | OverlayPositioner.swift, OverlayIndicatorView bars |
| RecordingOverlay / CaretLocator | `Platform/RecordingOverlay.cs`, `Platform/CaretLocator.cs` | RecordingOverlay.swift, CursorLocator.swift |
| TrayIconSet | `Platform/TrayIconSet.cs` | menu-bar icon per state |
| SettingsForm | `SettingsForm.cs` | SettingsView.swift |
| TrayApp | `TrayApp.cs` | MyVoiceApp.swift menu bar UI |

Windows rules (evidence in `docs/references/windows-port-spike.md`):
- **Never activate a window or inject Alt** — it ate the first Ctrl+V in the spike. Paste goes to whatever has focus.
  The overlay is a raw layered window (WS_EX_NOACTIVATE | TRANSPARENT | TOPMOST | TOOLWINDOW), shown with
  SWP_NOACTIVATE — never a Form, never `Activate()`/`TopMost = true` (that one activates).
- **"Speak now" only once audio flows** (`MicReadiness`: ≥90 % of real time over 0.5 s, 15 s timeout) — AirPods
  deliver nothing for up to ~11 s after the mic opens. **Keep recording 0.8 s after stop** (Bluetooth latency).
- **The mic stays open while one is connected** (`MicKeeper`). AirPods leave headset mode ~15–30 s after the last
  stream closes and need ~10 s to come back.
  - The kept stream only shows that the mic is alive: never buffer, save or log its audio.
  - Each dictation still opens its own stream on the same default mic (Console role).
  - The keeper is off under `--simulate`, so tests never hold the real mic.
- **Silence gate:** recordings peaking below −45 dBFS never reach Whisper, which turns silence into "Thank you.".
- **Threading:** state lives on the UI thread; the audio callback only appends to locked buffers; completions come
  back via `SynchronizationContext.Post`, never `Invoke`.
- **Whisper.net:** `RuntimeLibraryOrder = [Vulkan, Cpu]` (no CUDA: it needs the CUDA 13 toolkit); never
  `WithStringPool()`; one processor per language; never dispose while transcribing.
- **Tests that press keys** must pass `onlyInto:` / `--target` so a moved focus types nothing. `--simulate` refuses to
  run without `--target`. Any test that moves focus or presses keys carries `Resource=SendsKeys` as its **only**
  resource tag, so no other filter can select it (a GPU+SendsKeys double tag once ran the E2E test in a GPU run).
- **Settings change only between dictations** (`SessionStateMachine.CanChangeSettings`): the shortcut field unregisters
  the live hotkey while recording a new one; mid-dictation there would be no hotkey to stop with.
- **Smart App Control** (on in this PC) judges every new unsigned build by its hash and can block one; a blocked
  build stays blocked until the code changes. Details and options in the spike doc.
- **Logs** never contain transcript text unless `"debug": true` in `~/.myvoice/settings.json`.

## Reference Docs

- `docs/references/voiceink-lessons-learned.md` — Post-mortem from first failed attempt
- `docs/references/macos-dev-lessons-learned.md` — macOS dev checklist
- `docs/references/whisperkit-macos-research.md` — Speech engine comparison (SpeechAnalyzer vs WhisperKit vs whisper.cpp)
- `docs/references/windows-port-spike.md` — Windows spike: measurements, Bluetooth mic findings, test-safety and Smart App Control lessons
- `docs/references/macos-27.3-paste-blocked-report.md` — macOS 27.3 paste failure: evidence, root cause (stale System Settings), fix
