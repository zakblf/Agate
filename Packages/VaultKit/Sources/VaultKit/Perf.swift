import os

/// Intervals shown in Instruments (os_signpost, subsystem "Agate"), to see
/// where a slow click spends its time.
public enum Perf {
    private static let signposter = OSSignposter(subsystem: "com.zakblf.agate", category: .pointsOfInterest)

    public static func measure<T>(_ name: StaticString, _ work: () throws -> T) rethrows -> T {
        let state = signposter.beginInterval(name)
        defer { signposter.endInterval(name, state) }
        return try work()
    }

    /// Called with each moment `mark` names, when set: the benchmark
    /// prints them with the time since the app started.
    nonisolated(unsafe) public static var onMark: (@Sendable (String) -> Void)?

    /// A step of opening a vault, shown in Instruments and told to `onMark`.
    public static func mark(_ name: StaticString) {
        signposter.emitEvent(name)
        onMark?("\(name)")
    }

    /// A moment shown in Instruments, such as a click.
    public static func event(_ name: StaticString) {
        signposter.emitEvent(name)
    }
}
