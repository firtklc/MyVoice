import CoreGraphics

/// Whether MyVoice may post the synthetic Cmd+V that pastes a dictation.
///
/// Posting key events needs kTCCServicePostEvent; without it `CGEvent.post` drops the keystroke
/// silently. On macOS 27.3 the user grants it under Privacy & Security → System & App Protection
/// Override → Override System Protections. The grant only counts when it is stored by bundle ID.
/// System Settings stores it by file path, which never matches, when it can't read MyVoice's bundle
/// ID, for example because it still holds an Info.plist it read before the ID existed (2026-12-16).
/// Quit System Settings before granting. `CGRequestPostEventAccess()` shows no dialog on 27.3
/// (that needs Apple's assistive-technology entitlement), but MyVoice still asks once per launch.
/// Choose Apps grants reportedly leave the preflight false, so MyVoice treats them as missing.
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

    static let blockedHelp = "Fix: System & App Protection Override → Override System Protections"
}
