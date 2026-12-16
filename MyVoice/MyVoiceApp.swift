import SwiftUI
import KeyboardShortcuts
import os

extension KeyboardShortcuts.Name {
    static let toggleRecording = Self("toggleRecording", default: .init(.d, modifiers: [.command, .shift]))
}

@main
struct MyVoiceApp: App {
    @StateObject private var appState = AppState()

    init() {
        // Prevent multiple instances. NSApp is still nil while the App initializes, so a
        // second copy exits directly instead of calling NSApp.terminate (which crashed).
        let myPID = ProcessInfo.processInfo.processIdentifier
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .filter { $0.processIdentifier != myPID }
        if SingleInstance.shouldExit(otherCopies: others.count,
                                     environment: ProcessInfo.processInfo.environment) {
            // Say why, so a Debug build launched next to the installed app doesn't vanish silently.
            let otherPID = others.first?.processIdentifier ?? 0
            Logger(subsystem: "com.firat.MyVoice", category: "App")
                .notice("Another MyVoice is already running (pid \(otherPID)); this copy exits")
            exit(0)
        }
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarView(appState: appState)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: appState.menuBarIcon)
                if let label = appState.menuBarLabel {
                    Text(label)
                        .font(.caption)
                }
            }
        }
    }
}

struct MenuBarView: View {
    @ObservedObject var appState: AppState

    var body: some View {
        Text(appState.statusText)
        if appState.pasteBlocked {
            Text("Paste blocked: dictations are only copied. Press ⌘V to paste.")
            Text(KeystrokeAccess.blockedHelp)
                .foregroundStyle(.secondary)
                .font(.caption)
        }
        Divider()
        if let last = appState.lastTranscription {
            let truncated = last.count > 80 ? String(last.prefix(80)) + "..." : last
            Text("Last: \(truncated)")
                .foregroundStyle(.secondary)
                .font(.caption)
            Divider()
        }
        Text(appState.hotkeyHintText)
            .foregroundStyle(.secondary)
        Divider()
        Menu("Language") {
            ForEach(LanguagePreference.allCases) { pref in
                Button {
                    appState.languagePreference = pref
                } label: {
                    if appState.languagePreference == pref {
                        Label(pref.displayName, systemImage: "checkmark")
                    } else {
                        Text(pref.displayName)
                    }
                }
            }
        }
        Button("Settings...") {
            appState.showHotkeySettings()
        }
        Divider()
        Button("Quit") {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}

@MainActor
final class AppState: ObservableObject {
    @Published var menuBarIcon = "mic.fill"
    @Published var menuBarLabel: String?
    @Published var statusText = "Ready"
    @Published var lastTranscription: String?
    @Published var hotkeyHintText = ""
    @Published var pasteBlocked = false
    @Published var languagePreference: LanguagePreference = LanguagePreference.load() {
        didSet { languagePreference.save() }
    }
    private var recordingDuration: Int = 0

    private let logger = Logger(subsystem: "com.firat.MyVoice", category: "AppState")
    private var whisperEngine: WhisperEngine?
    private let recorder = Recorder()
    private let paster = Paster()
    private let keystrokeAccess = KeystrokeAccess()
    private var replacer: DictionaryReplacer?
    private var isTranscribing = false
    private var durationTimer: Timer?
    private var settingsWindow: NSWindow?
    private let recordingOverlay = RecordingOverlay()
    private var escapeMonitors: [Any] = []

    init() {
        loadWhisperEngine()
        checkKeystrokeAccess()
        loadDictionary()
        setupHotkey()
        updateHotkeyHintText()
    }

    private func loadWhisperEngine() {
        let modelPath = NSString("~/.myvoice/models/ggml-large-v3-turbo.bin").expandingTildeInPath
        do {
            whisperEngine = try WhisperEngine(modelPath: modelPath)
            logger.info("Model loaded")
        } catch {
            logger.error("Failed to load model: \(error.localizedDescription)")
            statusText = "Error: Model not found"
            menuBarIcon = "exclamationmark.triangle.fill"
        }
    }

    private func checkKeystrokeAccess() {
        if keystrokeAccess.checkAtLaunch() == .granted {
            pasteBlocked = false
            logger.info("Keystroke access: granted")
        } else {
            pasteBlocked = true
            logger.error("Keystroke access: missing, asked macOS once (no dialog on 27.3); paste will only copy")
        }
    }

    private func loadDictionary() {
        let dictPath = NSString("~/.myvoice/dictionary.json").expandingTildeInPath
        let url = URL(fileURLWithPath: dictPath)
        do {
            replacer = try DictionaryReplacer(jsonFileURL: url)
            logger.info("Dictionary loaded")
        } catch {
            logger.info("No dictionary found, continuing without replacements")
            replacer = DictionaryReplacer(dictionary: [:])
        }
    }

    private func setupHotkey() {
        KeyboardShortcuts.onKeyDown(for: .toggleRecording) { [weak self] in
            Task { @MainActor in
                self?.toggleRecording()
            }
        }
    }

    func updateHotkeyHintText() {
        if let shortcut = KeyboardShortcuts.getShortcut(for: .toggleRecording) {
            let display = HotkeyDisplayHelper.displayString(
                keyCode: UInt16(shortcut.carbonKeyCode),
                modifiers: shortcut.modifiers
            )
            hotkeyHintText = "\(display) to dictate"
        } else {
            hotkeyHintText = "No hotkey set"
        }
    }

    func showHotkeySettings() {
        if let window = settingsWindow {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let settingsView = SettingsView(appState: self)
        let hostingController = NSHostingController(rootView: settingsView)

        let window = NSWindow(contentViewController: hostingController)
        window.title = "MyVoice — Settings"
        window.styleMask = [.titled, .closable]
        window.setContentSize(NSSize(width: 380, height: 240))
        window.center()
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        self.settingsWindow = window
    }

    private func toggleRecording() {
        if recorder.isRecording {
            stopAndTranscribe()
        } else {
            startRecording()
        }
    }

    private func startRecording() {
        guard whisperEngine != nil else {
            logger.error("Cannot record: no model loaded")
            return
        }
        guard !isTranscribing else {
            logger.info("Still transcribing, ignoring hotkey")
            return
        }
        do {
            let _ = try recorder.startRecording()
            NSSound(named: "Tink")?.play()
            recordingOverlay.show()
            if let audioRecorder = recorder.audioRecorder {
                recordingOverlay.startMetering(recorder: audioRecorder)
            }
            menuBarIcon = "mic.fill.badge.plus"
            recordingDuration = 0
            menuBarLabel = "0s"
            statusText = "Recording... 0s"
            durationTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.recorder.isRecording else { return }
                    self.recordingDuration += 1
                    self.menuBarLabel = "\(self.recordingDuration)s"
                    self.statusText = "Recording... \(self.recordingDuration)s"
                }
            }
            installEscapeMonitor()
            logger.info("Recording started")
        } catch {
            logger.error("Failed to start recording: \(error.localizedDescription)")
            statusText = "Mic error — check permissions"
            menuBarIcon = "exclamationmark.triangle.fill"
        }
    }

    private func stopAndTranscribe() {
        removeEscapeMonitor()
        recordingOverlay.hide()
        guard let url = recorder.stopRecording() else { return }
        durationTimer?.invalidate()
        durationTimer = nil
        menuBarLabel = nil
        NSSound(named: "Pop")?.play()
        isTranscribing = true
        menuBarIcon = "ellipsis.circle.fill"
        statusText = "Transcribing..."
        logger.info("Recording stopped, transcribing...")

        Task {
            do {
                guard let engine = whisperEngine else { return }
                let rawText = try engine.transcribe(wavFileURL: url, language: languagePreference.rawValue)
                logger.info("Raw transcription: \(rawText)")

                let fixedText = replacer?.replace(rawText) ?? rawText
                logger.info("After dictionary: \(fixedText)")

                let outcome = PasteOutcome.decide(text: fixedText, access: keystrokeAccess.checkBeforePaste())
                switch outcome.action {
                case .paste:
                    paster.paste(fixedText)
                case .copyOnly:
                    paster.copy(fixedText)
                    logger.error("Paste blocked by macOS: text copied, Cmd+V not sent")
                case .nothing:
                    break
                }

                await MainActor.run {
                    menuBarIcon = "mic.fill"
                    pasteBlocked = outcome.pasteBlocked
                    if outcome.playsErrorSound { NSSound(named: "Basso")?.play() }
                    statusText = outcome.status
                    lastTranscription = fixedText
                    isTranscribing = false
                }
            } catch {
                logger.error("Transcription failed: \(error.localizedDescription)")
                await MainActor.run {
                    menuBarIcon = "mic.fill"
                    statusText = "Error"
                    isTranscribing = false
                }
            }

            recorder.cleanup()
        }
    }

    // MARK: - Escape to Cancel

    private static let escapeKeyCode: UInt16 = 53

    private func installEscapeMonitor() {
        removeEscapeMonitor()

        // Global: catches Escape when another app is focused (user dictating into editor, etc.)
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            if event.keyCode == AppState.escapeKeyCode {
                Task { @MainActor in
                    self?.cancelRecording()
                }
            }
        }) {
            escapeMonitors.append(global)
        }

        // Local: catches Escape when menu bar or settings window is active
        if let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            if event.keyCode == AppState.escapeKeyCode {
                Task { @MainActor in
                    self?.cancelRecording()
                }
                return nil
            }
            return event
        }) {
            escapeMonitors.append(local)
        }
    }

    private func removeEscapeMonitor() {
        for monitor in escapeMonitors {
            NSEvent.removeMonitor(monitor)
        }
        escapeMonitors.removeAll()
    }

    private func cancelRecording() {
        guard recorder.isRecording else { return }

        removeEscapeMonitor()
        recordingOverlay.hide()
        // URL intentionally discarded — we skip transcription and delete the file via cleanup()
        let _ = recorder.stopRecording()
        durationTimer?.invalidate()
        durationTimer = nil
        menuBarLabel = nil
        recorder.cleanup()

        NSSound(named: "Funk")?.play()
        menuBarIcon = "mic.fill"
        statusText = "Cancelled"
        logger.info("Recording cancelled by Escape")

        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            if self?.statusText == "Cancelled" {
                self?.statusText = "Ready"
            }
        }
    }
}
