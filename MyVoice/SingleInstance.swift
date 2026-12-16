/// Decides whether this launch is a second copy of MyVoice and should quit.
enum SingleInstance {
    /// `sameBundleCount` counts running apps with MyVoice's bundle identifier, this one included.
    /// The test host is exempt: it runs alongside the installed app.
    static func shouldExit(sameBundleCount: Int, environment: [String: String]) -> Bool {
        guard environment["XCTestConfigurationFilePath"] == nil else { return false }
        return sameBundleCount > 1
    }
}
