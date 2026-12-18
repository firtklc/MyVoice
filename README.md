# MyVoice

A personal macOS menu bar dictation app. Press a hotkey, speak, and transcribed text appears in the active app — with custom word replacements applied automatically.

## Why

macOS Dictation and MacWhisper Pro both lack post-transcription custom dictionary support. MyVoice owns the full pipeline, so word replacements (e.g., "cloud" → "Claude") happen between transcription and paste.

## How It Works

```
Cmd+Shift+D → Record → whisper.cpp → Dictionary Replace → Auto-Paste
```

- **Speech engine:** whisper.cpp (large-v3-turbo, GGML format) — local, offline, no data leaves the machine
- **Custom dictionary:** `~/.myvoice/dictionary.json` — word-boundary regex, case-insensitive
- **Auto-paste:** Clipboard + CGEvent Cmd+V into the active app. It needs the permission in Setup step 4.
  Without it, MyVoice only copies the text, plays an error sound and says "Paste blocked" in its menu, so you
  press Cmd+V yourself.
- **Menu bar:** Shows recording/transcribing state via icon changes

## Setup

1. Place a GGML whisper model at `~/.myvoice/models/ggml-large-v3-turbo.bin`
2. Create your dictionary at `~/.myvoice/dictionary.json`:
   ```json
   {
     "cloud": "Claude",
     "Cloud": "Claude"
   }
   ```
3. Build and run from Xcode
4. Grant Microphone permission when prompted. For auto-paste, allow MyVoice under Privacy & Security:
   - **macOS 27.3 and later:** System & App Protection Override → **+** → MyVoice → **Override System Protections**,
     then relaunch MyVoice. If MyVoice's bundle ID changed while System Settings was open, quit System Settings
     first. Otherwise it may save the grant by file path, which macOS never matches (see CLAUDE.md).
   - **Before macOS 27.3:** Accessibility

## Tech Stack

Swift 6 | SwiftUI | whisper.cpp | KeyboardShortcuts | AVFoundation | XcodeGen

## Requirements

- macOS 14+
- Apple Silicon

## Windows

A native Windows version lives in [`windows/`](windows/): a C# / .NET 10 tray app with the same pipeline,
the same model and the same `~/.myvoice/dictionary.json` (on Windows: `C:\Users\<you>\.myvoice\`).

```
Ctrl+Shift+D → wait for the chime → speak → Ctrl+Shift+D → Whisper (GPU, Vulkan) → Dictionary → Paste
```

- **While dictating:** a small pill appears next to the text cursor (next to the mouse pointer in apps that draw
  their own cursor, such as Chrome and VS Code): grey while the mic connects, blue with live bars once you can
  speak. It never takes focus, so the text lands where you were typing. The tray icon shows the state too:
  grey dot connecting, red recording, "…" working, amber "!" when something needs attention.
- **Settings** (tray menu): change the shortcut — click the box and press the new keys. It must include Ctrl or
  Win; Ctrl+Alt is refused because it is AltGr on Turkish and other keyboards. **Language** (tray menu or
  Settings): Auto-detect, English or Türkçe. Both are kept in `%USERPROFILE%\.myvoice\settings.json` and can
  change only between dictations.

- **Requirements:** Windows 11, .NET 10 SDK (`winget install Microsoft.DotNet.SDK.10`), a GPU with a Vulkan
  driver (any recent NVIDIA/AMD/Intel driver). Without one it falls back to the CPU (several seconds per dictation).
- **Setup:** put `ggml-large-v3-turbo.bin` in `%USERPROFILE%\.myvoice\models\` and your `dictionary.json` in
  `%USERPROFILE%\.myvoice\`, then run `powershell -ExecutionPolicy Bypass -File windows\build.ps1` and start
  MyVoice from the Start menu. It lives in the notification area (pin the icon so it stays visible).
- **Bluetooth headsets (AirPods):** MyVoice keeps the mic open while one is connected.
  - **Why:** the headset stays in mic mode, so each dictation starts at once. Otherwise AirPods leave mic mode
    within ~30 s and take ~10 s to switch back.
  - **What you see:** taking them out of the case opens the mic within ~2 s, and putting them back closes it. Windows
    shows its mic-in-use icon in the meantime.
  - **Privacy:** MyVoice keeps no audio outside a dictation.
  - **Sound quality:** sound played through the headset is phone quality while the mic is open. Use other speakers if
    that matters.
  - **Timing:** MyVoice waits for audio to really flow before the chime, so speak after the chime.
- **Limits:** paste can't reach apps running as Administrator. Esc cancels a recording and is unavailable to other
  apps while you're recording. The dictation shortcut overrides the same shortcut in other apps (Ctrl+Shift+D:
  VS Code's Run and Debug, Chrome's bookmark-all-tabs). Pick another in Settings if you need those.
- **More than one keyboard layout:** Windows' own Ctrl+Shift layout switch can flip the layout when you press
  Ctrl+Shift+D. Pick a shortcut without Shift (e.g. Ctrl+.), or turn the switch off under Settings › Time & language
  › Typing › Advanced keyboard settings.
- **Logs:** `%USERPROFILE%\.myvoice\logs\myvoice.log` (tray menu → Open log folder). Timings only; transcripts are
  logged only with `"debug": true` in `%USERPROFILE%\.myvoice\settings.json`.
