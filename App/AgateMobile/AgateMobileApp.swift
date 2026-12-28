import SwiftUI

@main
struct AgateMobileApp: App {
    @State private var model = MobileModel()
    @Environment(\.scenePhase) private var scenePhase
    @State private var isCovered = false

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(\.fieldSupport, FieldSupport(model))
                .toggleStyle(.accentSwitch)
                // The system takes a picture of the screen for the app
                // switcher as the app leaves it: unlocked notes, or all of
                // them behind Face ID, are covered first.
                .overlay {
                    if isCovered {
                        Rectangle().fill(Theme.page).ignoresSafeArea()
                    }
                }
                .task {
                    CrashReports.shared.start()
                    model.appearance.apply()
                    model.accent.apply()
                    // The Home Screen's icon as picked: one set under an
                    // earlier name is set again under its new name. Nothing
                    // happens when it is already the one shown.
                    model.appIcon.apply(accent: model.accent)
                    if model.requiresAuthentication { model.isAppLocked = true }
                    #if DEBUG || SCRIPTED_RUNS
                    // Times the vault given at launch, then quits (see BenchmarkMode).
                    if BenchmarkMode.isActive {
                        await BenchmarkMode.run(model)
                        return
                    }
                    #endif
                    #if DEBUG
                    // A screen for a screenshot (see SnapshotMode).
                    if SnapshotMode.screen != nil {
                        await SnapshotMode.run(model)
                        return
                    }
                    // A vault to try the app on, given at launch in the simulator.
                    if let path = ProcessInfo.processInfo.environment["AGATE_DEMO_VAULT"] {
                        await model.openPicked(URL(fileURLWithPath: path, isDirectory: true))
                        return
                    }
                    #endif
                    await model.restoreLastVault()
                    await model.authenticateApp()
                    await model.openSharedNote()
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
                    model.trimMemory()
                }
        }
        .onChange(of: scenePhase) { _, phase in
            // With Face ID asked to open the app, every note is covered,
            // not only the ones unlocked.
            isCovered = phase != .active && (model.isUnlocked || (model.requiresAuthentication && model.store != nil))
            switch phase {
            case .background:
                // Plan rule for iPhone: everything decrypted is dropped
                // when the app leaves the screen.
                model.enterBackground()
            case .active:
                model.becameActive()
            case .inactive:
                break
            @unknown default:
                break
            }
        }
    }
}
