import AppKit

/// Starts Agate again, for a new language: a new instance is opened, told
/// to wait for this one, and this one quits as it always does, saving
/// what is not on disk yet. The vaults are never open twice at once.
@MainActor
enum Relaunch {
    nonisolated private static let argument = "AgateRelaunchAfter"

    static func now() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.arguments = ["-\(argument)", String(ProcessInfo.processInfo.processIdentifier)]
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
            guard error == nil else { return }
            Task { @MainActor in NSApp.terminate(nil) }
        }
    }

    /// At launch: waits, at most ten seconds, for the instance that asked
    /// for this one to be gone.
    nonisolated static func waitForPreviousInstance() {
        let pid = pid_t(UserDefaults.standard.integer(forKey: argument))
        guard pid > 0 else { return }
        let deadline = Date().addingTimeInterval(10)
        while kill(pid, 0) == 0, Date() < deadline {
            usleep(50_000)
        }
    }
}
