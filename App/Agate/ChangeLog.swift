import AppKit
import QuartzCore

/// Which views SwiftUI makes again and why, printed by `Self._printChanges()`
/// at the top of the main views' bodies when the benchmark runs with
/// `AGATE_PRINT_CHANGES` set: Instruments' SwiftUI template records
/// nothing for Agate. Never on in the app people get.
enum ChangeLog {
    #if DEBUG || SCRIPTED_RUNS
    static let isOn = ProcessInfo.processInfo.environment["AGATE_PRINT_CHANGES"] != nil
    #else
    static let isOn = false
    #endif

    #if DEBUG || SCRIPTED_RUNS
    /// Set by the benchmark while it types.
    @MainActor static var isTyping = false
    /// The key being typed, from 1: every request made while the 50th is
    /// typed is printed whole, to see what starts a key's layout.
    @MainActor static var key = 0
    @MainActor private static var printed: [String: Int] = [:]

    /// Prints who asked `view` for a new layout while keys are typed, the
    /// first 3 times for each view and kind, and counts the rest.
    @MainActor static func layoutAsked(of view: String, _ kind: String) {
        guard isOn, isTyping else { return }
        let key = view + " " + kind
        let count = printed[key, default: 0] + 1
        printed[key] = count
        // The first two, one well into the typing, and all of the 50th
        // key's.
        if self.key == 50 {
            print("CHANGES key 50: layout asked of \(key), #\(count):\n" + Thread.callStackSymbols.prefix(70).joined(separator: "\n"))
        } else if count <= 2 || count == 300, kind != "layout" {
            print("CHANGES layout asked of \(key), #\(count):\n" + Thread.callStackSymbols.prefix(28).joined(separator: "\n"))
        }
    }

    /// The benchmark step running, to sort the fitting sizes by step.
    @MainActor static var step = ""
    @MainActor private static var fittings: [String: (count: Int, seconds: Double, views: Int)] = [:]

    /// Times each Auto Layout fitting size SwiftUI asks of the AppKit
    /// views it hosts, by step and by view measured: the traces show the
    /// cost, not which view it is for.
    @MainActor static func watchFittingSizes() {
        guard isOn else { return }
        let original = NSSelectorFromString("systemLayoutSizeFittingSize:withHorizontalFittingPriority:verticalFittingPriority:")
        let watched = NSSelectorFromString("agateWatchedFittingSize:withHorizontalFittingPriority:verticalFittingPriority:")
        guard let a = class_getInstanceMethod(NSView.self, original),
              let b = class_getInstanceMethod(NSView.self, watched) else {
            print("CHANGES fitting sizes not watched")
            return
        }
        method_exchangeImplementations(a, b)
    }

    @MainActor static func fitted(_ view: NSView, seconds: Double) {
        func count(_ view: NSView) -> Int { 1 + view.subviews.reduce(0) { $0 + count($1) } }
        func name(_ view: NSView) -> String {
            let own = String(describing: type(of: view))
            return own.count > 40 ? String(own.prefix(40)) + "…" : own
        }
        let hosted = view.subviews.first.map(name) ?? "nothing"
        let key = "\(step.isEmpty ? "-" : step) | \(name(view)) › \(hosted)"
        var entry = fittings[key] ?? (0, 0, 0)
        entry.count += 1
        entry.seconds += seconds
        entry.views = max(entry.views, count(view))
        fittings[key] = entry
    }

    /// The fitting sizes asked, by step and view, most costly first.
    @MainActor static func printFittingSizes() {
        guard isOn else { return }
        for (key, entry) in fittings.sorted(by: { $0.value.seconds > $1.value.seconds }).prefix(40) {
            print(String(format: "CHANGES fitting %@: %d times, %.1f ms, up to %d views", key, entry.count, entry.seconds * 1000, entry.views))
        }
    }

    /// How many times each view was asked, printed once the keys are typed.
    @MainActor static func printLayoutCounts() {
        for (key, count) in printed.sorted(by: { $0.key < $1.key }) { print("CHANGES layout asked of \(key): \(count) times") }
    }
    #endif
}

#if DEBUG || SCRIPTED_RUNS
extension NSView {
    /// In place of `systemLayoutSizeFitting` while `ChangeLog` watches it.
    @objc(agateWatchedFittingSize:withHorizontalFittingPriority:verticalFittingPriority:)
    dynamic func agateWatchedFitting(
        _ size: NSSize, withHorizontalFittingPriority h: NSLayoutConstraint.Priority,
        verticalFittingPriority v: NSLayoutConstraint.Priority
    ) -> NSSize {
        let start = CACurrentMediaTime()
        // The implementations were exchanged: this calls AppKit's.
        let fitted = agateWatchedFitting(size, withHorizontalFittingPriority: h, verticalFittingPriority: v)
        let seconds = CACurrentMediaTime() - start
        MainActor.assumeIsolated { ChangeLog.fitted(self, seconds: seconds) }
        return fitted
    }
}
#endif
