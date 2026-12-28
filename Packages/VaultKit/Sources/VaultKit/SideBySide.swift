import Foundation

/// Long work on many files, on every core, in batches: how far it has gone
/// is told after each, and the work stops between two when its task is
/// cancelled.
enum SideBySide {
    /// Does `work` for each index below `count`. `advanced` hears how many
    /// are done, on the calling thread. The first error thrown ends the
    /// work, once its batch is over.
    static func run(_ count: Int, advanced: (Int) -> Void = { _ in }, work: @Sendable (Int) throws -> Void) throws {
        let failure = Failure()
        var start = 0
        var size = 32
        while start < count {
            try Task.checkCancellation()
            let first = start
            let batch = min(size, count - first)
            let began = Date()
            DispatchQueue.concurrentPerform(iterations: batch) { index in
                do { try work(first + index) } catch { failure.keep(error) }
            }
            if let error = failure.first { throw error }
            start += batch
            advanced(start)
            // About ten batches a second: quick files go many at a time,
            // so the cores hardly wait for one another; files that come
            // from iCloud a few at a time, so the count keeps moving.
            let time = Date().timeIntervalSince(began)
            if time < 0.05 { size = min(size * 2, 2048) } else if time > 0.2 { size = max(size / 2, 16) }
        }
        try Task.checkCancellation()
    }

    /// What `work` makes for each index, in order.
    static func map<T: Sendable>(_ count: Int, advanced: (Int) -> Void = { _ in }, work: @Sendable (Int) throws -> T) throws -> [T] {
        let results = Results<T>(count: count)
        try run(count, advanced: advanced) { index in results.set(try work(index), at: index) }
        return results.all
    }

    private final class Failure: @unchecked Sendable {
        private let lock = NSLock()
        private var error: (any Error)?
        var first: (any Error)? { lock.withLock { error } }
        func keep(_ error: any Error) { lock.withLock { if self.error == nil { self.error = error } } }
    }

    /// Where each piece of work puts its result, at its own index.
    private final class Results<T: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var kept: [T?]
        init(count: Int) { kept = Array(repeating: nil, count: count) }
        func set(_ value: T, at index: Int) { lock.withLock { kept[index] = value } }
        var all: [T] { lock.withLock { kept.compactMap { $0 } } }
    }
}
