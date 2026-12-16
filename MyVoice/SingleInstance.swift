/// Decides whether this launch is a second copy of MyVoice and should quit.
enum SingleInstance {
    /// `otherCopies` counts running apps with MyVoice's bundle identifier, this process excluded.
    /// The test host is exempt: it runs alongside the installed app.
    static func shouldExit(otherCopies: Int, environment: [String: String]) -> Bool {
        guard environment["XCTestConfigurationFilePath"] == nil else { return false }
        return otherCopies > 0
    }
}
