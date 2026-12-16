import CoreGraphics

/// Whether MyVoice may post the synthetic Cmd+V that pastes a dictation.
///
/// Posting key events needs kTCCServicePostEvent; without it `CGEvent.post` drops the keystroke
/// silently. On macOS 27.3 the user grants it under Privacy & Security → System & App Protection
/// Override → Override System Protections. The grant only counts when it is stored by bundle ID.
/// System Settings stores it by file path, which never matches, when it can't read MyVoice's bundle
/// ID. On 2026-12-16 a System Settings process started before MyVoice had a bundle ID did that
/// until it was quit (inferred cause: it kept the old Info.plist). Quit System Settings first.
/// `CGRequestPostEventAccess()` shows no dialog on 27.3 (that needs Apple's assistive-technology
/// entitlement). MyVoice still asks once per launch: older macOS versions show a dialog, and a
/// later one may again. Choose Apps grants reportedly leave the preflight false, so MyVoice treats
/// them as missing. MyVoice assumes a new grant applies only after it restarts (unverified on 27.3).
struct KeystrokeAccess {
    enum State: Equatable {
        case granted
        case missing
    }

    var preflight: () -> Bool = { CGPreflightPostEventAccess() }
    var request: () -> Bool = { CGRequestPostEventAccess() }

    /// At launch: read the grant, and if it is missing ask macOS once (a dialog before 27.3, nothing
    /// on 27.3). MyVoice assumes a grant given in answer applies only after a restart, so this run
    /// stays `.missing`.
    func checkAtLaunch() -> State {
        if preflight() { return .granted }
        _ = request()
        return .missing
    }

    /// Before each paste: read the grant, never ask again.
    func checkBeforePaste() -> State {
        preflight() ? .granted : .missing
    }

    static let blockedHelp = "Fix: System & App Protection Override → Override System Protections, relaunch"
}
