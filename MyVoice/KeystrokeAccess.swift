import CoreGraphics

/// Whether MyVoice may post the synthetic Cmd+V that pastes a dictation.
///
/// Since macOS 27.3 posting key events is its own permission (kTCCServicePostEvent), shown under
/// Privacy & Security → System & App Protection Override. Without it `CGEvent.post` drops the
/// keystroke silently. An app has to ask for it with `CGRequestPostEventAccess()`; that is what
/// lists it there under its bundle identifier. A permission added by hand in that pane is stored
/// by file path and did not satisfy the check (2026-12-16). macOS applies a new grant only after
/// the app restarts.
struct KeystrokeAccess {
    enum State: Equatable {
        case granted
        case missing
    }

    var preflight: () -> Bool = { CGPreflightPostEventAccess() }
    var request: () -> Bool = { CGRequestPostEventAccess() }

    /// At launch: read the grant, and if it is missing ask macOS once so it lists MyVoice.
    /// A grant given in answer only takes effect after a restart, so this run stays `.missing`.
    func checkAtLaunch() -> State {
        if preflight() { return .granted }
        _ = request()
        return .missing
    }

    /// Before each paste: read the grant, never ask again.
    func checkBeforePaste() -> State {
        preflight() ? .granted : .missing
    }

    static let blockedHelp =
        "Allow MyVoice in System Settings → Privacy & Security → System & App Protection Override, then restart MyVoice."
}
