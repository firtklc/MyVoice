import Testing
@testable import MyVoice

struct SingleInstanceTests {
    private let normal: [String: String] = [:]
    private let testHost = ["XCTestConfigurationFilePath": "/tmp/x.xctestconfiguration"]

    @Test func onlyCopyKeepsRunning() {
        #expect(SingleInstance.shouldExit(sameBundleCount: 1, environment: normal) == false)
    }

    @Test func secondCopyExits() {
        #expect(SingleInstance.shouldExit(sameBundleCount: 2, environment: normal) == true)
    }

    /// Before the app had a bundle identifier the lookup found nothing.
    @Test func noMatchKeepsRunning() {
        #expect(SingleInstance.shouldExit(sameBundleCount: 0, environment: normal) == false)
    }

    /// The test host runs while the installed MyVoice is open; it must not quit.
    @Test func testHostNeverExits() {
        #expect(SingleInstance.shouldExit(sameBundleCount: 2, environment: testHost) == false)
    }
}
