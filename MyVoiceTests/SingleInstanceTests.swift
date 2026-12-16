import Testing
@testable import MyVoice

struct SingleInstanceTests {
    private let normal: [String: String] = [:]
    private let testHost = ["XCTestConfigurationFilePath": "/tmp/x.xctestconfiguration"]

    /// Counts other copies only, so it never depends on whether this process is
    /// already listed by NSRunningApplication during App.init.
    @Test func noOtherCopyKeepsRunning() {
        #expect(SingleInstance.shouldExit(otherCopies: 0, environment: normal) == false)
    }

    @Test func anotherCopyRunningExits() {
        #expect(SingleInstance.shouldExit(otherCopies: 1, environment: normal) == true)
    }

    /// The test host runs while the installed MyVoice is open; it must not quit.
    @Test func testHostNeverExits() {
        #expect(SingleInstance.shouldExit(otherCopies: 1, environment: testHost) == false)
    }
}
