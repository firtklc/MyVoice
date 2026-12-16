import Testing
import Foundation

/// The app must carry a real bundle identity. macOS privacy permissions (TCC) track an
/// app without CFBundleIdentifier by its file path; on macOS 27.3 that left MyVoice unable
/// to paste: its Cmd+V (kTCCServicePostEvent) was refused even with full control granted
/// (2026-12-16). The tests run inside the host app, so Bundle.main is MyVoice.app.
struct BundleIdentityTests {
    private var info: [String: Any] { Bundle.main.infoDictionary ?? [:] }

    @Test func hostIsMyVoiceApp() {
        #expect(Bundle.main.bundleURL.lastPathComponent == "MyVoice.app")
    }

    @Test func hasBundleIdentifier() {
        #expect(Bundle.main.bundleIdentifier == "com.firat.MyVoice")
    }

    @Test func hasStandardBundleKeys() {
        #expect(info["CFBundleExecutable"] as? String == "MyVoice")
        #expect(info["CFBundleName"] as? String == "MyVoice")
        #expect(info["CFBundlePackageType"] as? String == "APPL")
        #expect(info["CFBundleShortVersionString"] as? String != nil)
        #expect(info["CFBundleVersion"] as? String != nil)
    }
}
