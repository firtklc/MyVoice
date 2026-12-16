import CoreGraphics

/// Whether MyVoice may post the synthetic Cmd+V that pastes a dictation.
///
/// Posting key events needs kTCCServicePostEvent; without it `CGEvent.post` drops the keystroke
/// silently. On macOS 27.3 a self-built app cannot get it (2026-12-16): an entry added by hand under
/// Privacy & Security → System & App Protection Override is stored by file path and does not
/// satisfy the check, and `CGRequestPostEventAccess()` is refused without a prompt. Grants made
/// before 27.3 still work. MyVoice still asks once per launch, in case a later macOS lets it.
/// macOS applies a new grant only after the app restarts.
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

    static let blockedHelp = "macOS 27.3 doesn't let MyVoice press ⌘V. No setting changes that yet."
}
