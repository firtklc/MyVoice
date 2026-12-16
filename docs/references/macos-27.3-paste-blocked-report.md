# MyVoice: synthetic ⌘V blocked on macOS 27.3 (resolved)

Written 2026-12-16 so an outside reviewer can propose a fix. Times are local (UTC+3). Everything under
"Evidence" was observed on the machine. Anything marked *inference* was not verified.

**Resolved the same day (15:31).** Section 0 has the root cause and the fix. Sections 1–11 are the original report,
kept as written except where marked "updated".

## 0. Resolution (2026-12-16, 15:31)

**Root cause:** a long-running System Settings process, not a macOS policy. System Settings and its Privacy & Security
process (`SecurityPrivacyExtension`, pid 14459) ran from 13:37:47 until about 15:30. Its adds at 14:05 and 14:11 read
MyVoice.app while the app still had no `CFBundleIdentifier`. MyVoice got its bundle ID at 14:17:56 (first tccd subject
`com.firat.MyVoice`), but every later add (14:20, 14:22, 14:37, 14:45) still failed the bundle-ID grant inside System
Settings, and the pane wrote a path row instead. tccd identifies a bundled app by bundle ID, or by executable path when
it has none, so the row for `/Applications/MyVoice.app` never matched. Quitting System Settings cured it.
*Inference (strongly supported, not observed directly):* the process kept the Info.plist it had first read, with no
bundle ID. The spike below shows that behaviour in another process.

**Naming:** sections 1–11 call the global option "Bypass System Protections". Its English label is "Override System
Protections" (Turkish "Sistem Korumalarını Geçersiz Kıl"). "Bypass System Protections" is a Full Disk Access label.
Attempts 3, 4 and 10 used the right option; the stale System Settings process was what failed.

**Evidence**
- On every add, System Settings logged:
  ```
  TCCServiceBase.swift:104 setAccess(_:enabled:path:) Error. Fall back to path /Applications/MyVoice.app
  TCCAccessSetForPathWithOptions() IPC
  ```
  No tccd request came before the fallback, so the bundle-ID attempt failed inside System Settings. Removals failed
  the same way: `forgetApplication(tccID:path:) TCCAccessResetForBundle failed, trying path...`.
- `SecurityPrivacyExtension` imports `CFBundleCreate` and `TCCAccessSetForBundle`. `CFBundleCreate` returns the bundle
  a process already holds for that path; tccd itself uses `_CFBundleCreateUnique`.
- Spike on this Mac: a running process still read no `CFBundleIdentifier` after the app was deleted and recopied with
  one, as `build.sh` does. A new process read `com.firat.MyVoice` from `/Applications/MyVoice.app`.
- On 27.3 an Accessibility row stored by bundle ID satisfies PostEvent: Maccy's gets `authValue=2, authReason=4` for
  `kTCCServicePostEvent`. MyVoice's old executable-path row did too, until it was removed at 13:38.

**Fix (applied 15:29–15:34)**
1. Remove MyVoice from System & App Protection Override. Quit System Settings (⌘Q), then check that
   `pgrep -l SecurityPrivacyExtension` prints nothing.
2. Reopen it, **+** → MyVoice → **Override System Protections**.
3. Check the grant; it must say `identifier_type=Bundle ID`:
   ```bash
   /usr/bin/log show --last 5m --predicate 'process == "tccd" AND eventMessage CONTAINS "Publishing <TCCDEvent"' | grep MyVoice
   ```
   At 15:31:21, after `TCCAccessSetForBundleIdWithOptions() IPC` and no fallback, it printed
   `<TCCDEvent: type=Modify, service=kTCCServiceAccessibility, identifier_type=Bundle ID, identifier=com.firat.MyVoice>`.
4. Relaunch MyVoice. It logged `Keystroke access: granted`; a dictation at 15:34:59 posted ⌘V (`authValue=2`) and
   pasted.
5. Rebuild check (15:57): `build.sh` rebuilt and reinstalled MyVoice (new signature). After a relaunch it logged
   `Keystroke access: granted` again, and tccd allowed PostEvent (`authValue=2`). The grant survives rebuilds.

**Still true:** `CGRequestPostEventAccess()` never shows a dialog without Apple's assistive-technology entitlement, so
the pane is the only way to grant. TypeWhisper's 27.3 beta tests report that "Choose Apps" grants leave
`CGPreflightPostEventAccess()` false even when ⌘V lands. MyVoice's paste check would treat that as blocked (untested
here).

## 1. Summary

*Updated: superseded by section 0. "Nothing we tried" held only until System Settings was restarted; the path rows
came from its fallback.*

MyVoice is a self-built macOS menu-bar dictation app. It records speech, transcribes it locally with whisper.cpp,
puts the text on the clipboard, and pastes it by posting a synthetic ⌘V with `CGEvent`. On macOS 27.3 the paste
keystroke is dropped silently: `kTCCServicePostEvent` is denied.

Nothing we tried gets MyVoice that permission:
- Adding MyVoice by hand in System Settings creates a TCC row stored **by file path** (`client_type=1`). macOS's
  checks, which look the app up **by bundle ID**, never match that row.
- `CGRequestPostEventAccess()` is refused without a prompt. The system's warning flow logs `phase=notEntitled`
  (the app lacks `com.apple.developer.assistive-technology`) and then `phase=recentlyDenied`, so no dialog appears.
- Maccy, a third-party clipboard manager, pastes fine on the same Mac. Its TCC row is stored **by bundle ID**
  (`client_type=0`) and was created in March 2026, before 27.3.

**Wanted:** a way for MyVoice to insert dictated text into the frontmost app on macOS 27.3. Either get a grant that
satisfies `kTCCServicePostEvent`, or use an insertion method that doesn't need it.

## 2. Environment

| Item | Value |
|---|---|
| macOS | 27.3, build 26C62, Apple Silicon MacBook, 8 GB RAM. System Settings in Turkish. |
| App | MyVoice, Swift 6 / SwiftUI `MenuBarExtra`, `LSUIElement = true`. App Sandbox disabled. |
| Signing | "Apple Development" certificate, automatic signing, personal team. Not Developer ID, not notarized. `codesign --verify --deep --strict` passes. |
| Build/install | Debug build via `xcodebuild`, copied from DerivedData to `/Applications/MyVoice.app` by `build.sh`. |
| Bundle ID | `com.firat.MyVoice` since 2026-12-16. Before that the custom `Info.plist` had **no** `CFBundleIdentifier`, so the code-signing identifier was just `MyVoice` and macOS tracked the app by path. |
| Project | XcodeGen (`project.yml`), `GENERATE_INFOPLIST_FILE: false`, custom `MyVoice/Info.plist`. |
| Other controls | SIP on. Terminal has Full Disk Access; the Claude app running the diagnostics does not. |

## 3. How MyVoice pastes

`MyVoice/Paster.swift` (unchanged for months):

```swift
func copy(_ text: String) {
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    pasteboard.setString(text, forType: .string)
}
func paste(_ text: String) {
    copy(text)
    Task { @MainActor [self] in
        try? await Task.sleep(for: .milliseconds(50))
        self.simulatePaste()
    }
}
private nonisolated func simulatePaste() {
    let source = CGEventSource(stateID: .hidSystemState)
    let keyDown = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(9), keyDown: true)  // 'V'
    let keyUp   = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(9), keyDown: false)
    keyDown?.flags = .maskCommand
    keyUp?.flags = .maskCommand
    keyDown?.post(tap: .cghidEventTap)
    keyUp?.post(tap: .cghidEventTap)
}
```

Other relevant facts:
- `CursorLocator.swift` reads the caret position through the AX API (`AXUIElementCopyAttributeValue` on the
  focused element) to place a recording overlay.
- Since PR #12, `KeystrokeAccess` runs `CGPreflightPostEventAccess()` at launch and, if that returns false,
  calls `CGRequestPostEventAccess()` once. It checks again before every paste. When access is missing, MyVoice
  only copies, plays an error sound, and shows "Paste blocked" in its menu. That fallback is what ships today.

## 4. Symptom and timeline (2026-12-16)

- **Before 13:38:** paste worked on 27.3. The working grant was an old `kTCCServiceAccessibility` row keyed by
  path to the binary, `/Applications/MyVoice.app/Contents/MacOS/MyVoice`. It was created before 27.3, while the app
  still had no bundle ID.
- **13:38:17:** that row was removed in System Settings (`TCCAccessResetInternal` sent by
  `SecurityPrivacyExtension`). From then on, every transcription reached the clipboard but nothing was pasted,
  with no error.
- **Afterwards:** every attempt in section 7 failed.

## 5. Evidence

### 5.1 tccd, when MyVoice posts ⌘V (same every time, with or without a bundle ID)

```
Handling access request to kTCCServicePostEvent, from Sub:{com.firat.MyVoice}
Notifying for access  kTCCServicePostEvent for target PID[…], responsiblePath: /Applications/MyVoice.app to UID: 501
Service kTCCServicePostEvent does not allow prompting; returning denied.
AUTHREQ_RESULT: msgID=…, authValue=0, authReason=5, …
```

Before the bundle ID existed, the subject was the binary path `/Applications/MyVoice.app/Contents/MacOS/MyVoice`.
The result was the same.

### 5.2 tccd, Accessibility preflight from MyVoice, while a pane entry existed

```
Handling access request to kTCCServiceAccessibility, from Sub:{com.firat.MyVoice}
Service kTCCServiceAccessibility does not allow prompting; returning Unknown
AUTHREQ_RESULT: msgID=…, authValue=1, authReason=5, …
```

### 5.3 The per-app-access layer and tccd disagree

Subsystem `com.apple.accessibility.per-app-access`, process `universalAccessAuthWarn`, logged at the same moment as 5.2:

```
event=route … src=<MyVoice pid> … srcMode=global srcReason=granted …      ← sees the pane entry
MyVoice  event=trusted … result=0 access=none …                          ← client-side AX trust is false
<target app> event=decision … branch=perApp globalOK=0 right=denied decision=denied … signing=teamSigned
```

For comparison, Maccy in the same log: `event=trusted … result=1 access=global`.

### 5.4 With "Choose Apps" (per-target) instead of "Bypass System Protections"

```
event=route … dst=<Claude pid> … srcMode=perDestination srcReason=enrolledPerTarget dstAccess=allowedForSession result=ignore why=alreadyAllowed
```

The AX reads (`CopyAttributeValue`) were allowed per target, but ⌘V still failed:

```
event=intake … origin=tccd kind=shipping svc=postEvent display=forceShow …
```

### 5.5 What happens to `CGRequestPostEventAccess()`

```
universalAccessAuthWarn event=intake … kind=shipping svc=postEvent display=forceShow …
universalAccessAuthWarn event=shipping … phase=notEntitled svc=postEvent
universalAccessAuthWarn event=shipping … phase=recentlyDenied via=path|bundle svc=postEvent
```

No dialog appears and no TCC row is created (no `TCCDEvent Create`).

Strings in `/System/Library/PrivateFrameworks/UniversalAccess.framework/Versions/A/Resources/universalAccessAuthWarn.app`:
- `_hasAssistiveTechnologyEntitlement`, `_codeAtPathHasAssistiveTechnologyEntitlement:`,
  `com.apple.developer.assistive-technology`
- `AXARecentlyDeniedApplicationStore`, `_recordRecentlyDeniedWithBundle:bundleIdentifier:url:`,
  `axAuthWarnRecentlyDeniedApplications`
- `AXAPerAppShippingPhase`, `AXAPerAppShippingVia`

The recently-denied store is the `axAuthWarnRecentlyDeniedApplications` array in the `com.apple.universalaccess`
defaults domain. Only a process with Full Disk Access can change it. We deleted it from Terminal, which has Full
Disk Access, and the **very next** request was again classified `recentlyDenied via=bundle`. *Inference:* the denial
is recorded before the recently-denied check, so this phase always fires for an app that isn't entitled.

### 5.6 TCC.db rows

System db, read-only through Terminal with Full Disk Access. The query matched only these two rows for MyVoice and
Maccy, and neither app has a `kTCCServicePostEvent` row:

```
service                  | client                    | client_type | auth_value | auth_reason | modified
kTCCServiceAccessibility | /Applications/MyVoice.app | 1           | 2          | 4           | 2026-12-16 14:45:24
kTCCServiceAccessibility | org.p0deje.Maccy          | 0           | 2          | 4           | 2026-03-23 09:09:42
```

- Both rows say "allowed" (`auth_value 2`, `auth_reason 4`).
- Maccy's row is stored by bundle ID and works: it pastes with a synthetic ⌘V, without a PostEvent row.
- MyVoice's row is stored by **bundle path**. It was added through the 27.3 pane, with "Bypass System Protections"
  chosen, while LaunchServices already knew the app as `com.firat.MyVoice`.
- Earlier, a `kTCCServiceMicrophone` row for MyVoice was created **by bundle ID**. That came from the normal
  microphone prompt and works.
- `csreq` blobs were not compared.

### 5.7 Other apps' PostEvent results in the same logs

- `com.logi.cp-dev-mgr` (Logi Options+): `kTCCServicePostEvent` gives `authValue=2, authReason=4`.
- When `universalAccessAuthWarn` reads the PostEvent list, it mentions bundle IDs such as `desktop.WhatsApp`,
  `com.firat.VoiceInkXcode` and `com.apple.screensharing.agent`. So PostEvent rows keyed by bundle ID exist for
  other apps, probably created before 27.3 (*inference*).

## 6. Hypotheses

| # | Hypothesis | Status | Basis |
|---|---|---|---|
| H1 | Without `CFBundleIdentifier` macOS tracks the app by path, and the grant can't match. | **True, half the fix** (updated). The bundle ID was needed; H10 was the other half. | 5.1, 5.6, §0 |
| H2 | On 27.3, PostEvent is its own permission and the app must request it. | **Half right** (updated). PostEvent is its own service, but no request is needed: the pane's Accessibility grant covers it. The request itself shows no dialog. | 5.1, 5.5, §0 |
| H3 | System Settings stores hand-added apps by path, while tccd looks a bundled app up by bundle ID, so they never match. | **Half right** (updated). Path rows never match a bundled app, but the pane writes one only when it can't read the bundle ID (H10). | 5.2, 5.3, 5.6, §0 |
| H4 | Two LaunchServices registrations with the same bundle ID (the DerivedData copy) make the pane fall back to path. | **Refuted.** After unregistering the duplicate, remove/re-add still gave `client_type=1`. | 5.6 |
| H5 | A stale cache in tccd or the client. | **Refuted** as the main cause. Fresh processes, `tccutil reset` and restarting the warning agent changed nothing. A reboot was **not** tried. *Updated:* the stale cache was in System Settings, which was never restarted (H10). | §7, §0 |
| H6 | The recently-denied store hides the dialog. | **True but secondary.** `notEntitled` fires first, and clearing the store didn't help (5.5). | 5.5 |
| H7 | The dialog (and maybe the grant) requires `com.apple.developer.assistive-technology`. | **True for the dialog only** (updated). The grant from the pane works without it. | 5.5, §0 |
| H8 | Development signing (Apple Development cert, not notarized, `signing=teamSigned`) makes the pane store a path row, or makes the app ineligible. | **Refuted** (updated). `signing=teamSigned` appears for every app with a Team ID (Claude, Chrome, WhatsApp). The development-signed build got a bundle-ID grant and pastes. | 5.3, §0 |
| H9 | The pane stores **every** app added on 27.3 by path, so any app first granted after 27.3 would fail the same way. | **Refuted** (updated). The pane tries the bundle ID first; the path row is its error fallback. | §0 |
| H10 | System Settings kept MyVoice's Info.plist from before it had a bundle ID, so every add fell back to a path row. | **Confirmed: root cause** (added). A freshly started System Settings stored the grant by bundle ID, and paste works. | §0 |

## 7. What was tried (in order, all failed)

| # | Attempt | Result |
|---|---|---|
| 1 | Re-add MyVoice under Privacy & Security → Accessibility. | Not possible. On 27.3 that pane is assistive-only ("Only apps with an Accessibility designation … appear here") and has no **+**. |
| 2 | System & App Protection Override → **+** MyVoice → "Choose Apps" (Claude, Chrome, WhatsApp, "Always"). Restart MyVoice. | AX reads allowed per target (5.4); PostEvent denied; no paste. |
| 3 | Same pane, "Bypass System Protections" (global). Restart. | PostEvent denied (5.1); AX preflight Unknown (5.2); per-app layer says `global/granted` (5.3). |
| 4 | Add `CFBundleIdentifier = $(PRODUCT_BUNDLE_IDENTIFIER)` and the other standard keys. Rebuild and reinstall. Remove/re-add with Bypass, twice: once before and once after LaunchServices registered the new ID. | Row still `client_type=1` (path); PostEvent denied with subject `com.firat.MyVoice`. |
| 5 | Call `CGPreflightPostEventAccess()` / `CGRequestPostEventAccess()` at launch. | Refused without a prompt; no dialog; no row (5.5). |
| 6 | `tccutil reset {Accessibility,PostEvent,AccessibilityPerTarget} com.firat.MyVoice`, then relaunch. | No dialog; `recentlyDenied via=path`. |
| 7 | Delete MyVoice keys from the `com.apple.universalaccessAuthWarning` warned-apps list. Relaunch. | No dialog. |
| 8 | `killall universalAccessAuthWarn` (launchd restarts it). Relaunch. | `notEntitled` → `recentlyDenied via=bundle`. |
| 9 | Delete `axAuthWarnRecentlyDeniedApplications` (Terminal with Full Disk Access). Reset, remove/re-add, relaunch. | Same: `notEntitled` → `recentlyDenied via=bundle`; PostEvent denied. |
| 10 | Unregister the DerivedData duplicate (`lsregister -u`). Remove/re-add with Bypass. Relaunch. | Row still `client_type=1`; denied. |

## 8. Current state (updated 15:57)

- Fixed. The path row was deleted at 15:29:21. The new grant ("Override System Protections", 15:31:21) is stored by
  bundle ID, a dictation at 15:34 pasted, and the grant survived a rebuild with `build.sh` at 15:57.
- `main` ships the bundle ID, the PostEvent check, and the copy-only fallback with a visible message (PR #12). PR #13
  changes that message from "No setting changes that yet" to the fix.

## 9. Constraints

- SIP stays on. No direct TCC.db writes.
- No MDM enrollment, so a PPPC profile is only possible if a user-approved profile can do it (unclear).
- A personal app, but the owner has an Apple developer team. Whether a Developer ID certificate is available is
  unknown.
- A fix should survive rebuilds, which `build.sh` installs to `/Applications`.

## 10. Not tried yet

*Updated: no longer needed. Restarting System Settings fixed it (section 0).*

- A full reboot, or logging out and back in.
- **Diagnostic for H9:** build a minimal fresh test app (different bundle ID) that posts ⌘V, add it through the 27.3
  pane, and check its `client_type`.
- **Diagnostic for H8:** sign with Developer ID and notarize, then re-add.
- Compare the `csreq` of the MyVoice row with `codesign -d -r- /Applications/MyVoice.app`.
- Insertion methods that don't need PostEvent:
  - AX `AXUIElementSetAttributeValue(focused, kAXSelectedTextAttribute, text)`. Per-target AX was allowed in
    attempt 2. Reliability in Electron and Chrome is unknown.
  - An Input Method Kit input method (`IMKInputController` / `insertText`).
  - AppleScript `System Events` keystroke (probably the same TCC gate for the caller).
  - The Services menu.
- Applying to Apple for `com.apple.developer.assistive-technology`.

## 11. Questions for the reviewer

*Updated, answers from section 0:* (1) Add it from a freshly started System Settings with "Override System
Protections"; that writes a bundle-ID row (`client_type=0`). (2) This is not a 27.3 design; it was an out-of-date copy
of MyVoice's Info.plist in System Settings (H10). (3) Yes, when the row is stored by bundle ID. (4) Not needed now; AX
`kAXSelectedTextAttribute` insertion is the untested candidate. (5) The entitlement is needed for the dialog only.

1. On macOS 27.3, how does a newly granted, self-built (development-signed) app get `kTCCServicePostEvent`?
   Is there a supported path that yields a bundle-ID row (`client_type=0`)?
2. Is H3/H9 a known 27.3 behaviour or bug (pane stores a path row, tccd looks up by bundle ID)? Is there a known
   workaround?
3. Does the "Bypass System Protections" row satisfy PostEvent for any app first granted on 27.3?
4. Which insertion method that avoids PostEvent is most reliable across native, Chrome and Electron apps?
5. Does `com.apple.developer.assistive-technology` gate the grant itself or only the dialog? Can a development team
   get it?

## Appendix: diagnostic commands

```bash
# Unified log (in zsh, bare `log` is a shell builtin; use /usr/bin/log)
/usr/bin/log show --info --last 10m --predicate 'process == "tccd" AND eventMessage CONTAINS "PostEvent"'
/usr/bin/log show --info --last 10m --predicate 'subsystem == "com.apple.accessibility.per-app-access"'
/usr/bin/log show --info --last 10m --predicate 'process == "tccd" AND eventMessage CONTAINS "Publishing <TCCDEvent"'

# The query that found the root cause (added): System Settings giving up on the bundle-ID grant
/usr/bin/log show --last 10m --predicate 'process == "SecurityPrivacyExtension" AND eventMessage CONTAINS "Fall back to path"'

# TCC rows (needs Full Disk Access, e.g. from Terminal)
sqlite3 "file:/Library/Application Support/com.apple.TCC/TCC.db?mode=ro" \
  "select service, client, client_type, auth_value, auth_reason, datetime(last_modified,'unixepoch','localtime')
   from access where client like '%MyVoice%' or client like '%Maccy%';"

# Recently-denied store (writes need Full Disk Access)
defaults read com.apple.universalaccess axAuthWarnRecentlyDeniedApplications

# LaunchServices registrations for the bundle ID
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -dump \
  | awk '/^path:/{p=$0} /^identifier:[[:space:]]+com\.firat\.MyVoice$/{print p}'
```
