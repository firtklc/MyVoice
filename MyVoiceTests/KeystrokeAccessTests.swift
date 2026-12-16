import Testing
@testable import MyVoice

/// A fake macOS: `granted` is what CGPreflightPostEventAccess answers; requests are counted.
@MainActor
private final class FakeSystem {
    var granted: Bool
    var requests = 0
    init(granted: Bool) { self.granted = granted }

    var access: KeystrokeAccess {
        KeystrokeAccess(
            preflight: { self.granted },
            request: { self.requests += 1; return self.granted }
        )
    }
}

@MainActor
struct KeystrokeAccessTests {
    @Test func launchWithGrantIsGrantedAndDoesNotAsk() {
        let system = FakeSystem(granted: true)
        #expect(system.access.checkAtLaunch() == .granted)
        #expect(system.requests == 0)
    }

    @Test func launchWithoutGrantAsksMacOSOnce() {
        let system = FakeSystem(granted: false)
        #expect(system.access.checkAtLaunch() == .missing)
        #expect(system.requests == 1)
    }

    /// macOS only applies a new grant after a restart, so a request at launch that the
    /// user approves later still leaves this run without paste.
    @Test func launchStaysMissingEvenIfRequestAnswersTrue() {
        let system = FakeSystem(granted: false)
        let access = KeystrokeAccess(preflight: { system.granted }, request: { system.requests += 1; return true })
        #expect(access.checkAtLaunch() == .missing)
    }

    @Test func beforePasteNeverAsks() {
        let system = FakeSystem(granted: false)
        #expect(system.access.checkBeforePaste() == .missing)
        #expect(system.requests == 0)
    }

    @Test func beforePasteFollowsCurrentGrant() {
        let system = FakeSystem(granted: false)
        let access = system.access
        #expect(access.checkBeforePaste() == .missing)
        system.granted = true
        #expect(access.checkBeforePaste() == .granted)
    }

    @Test func blockedHelpNamesTheSettingAndTheRestart() {
        #expect(KeystrokeAccess.blockedHelp.contains("System & App Protection Override"))
        #expect(KeystrokeAccess.blockedHelp.contains("restart"))
    }
}
