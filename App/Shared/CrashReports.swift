import Foundation
import MetricKit
import Observation

/// The crash and hang reports the system hands Agate (MetricKit), kept on
/// this device only: nothing is sent anywhere. Settings shows how many
/// there are, and lets the user look at them, share them or delete them.
/// The system delivers them once a day at most, the day after they happen.
@MainActor
@Observable
final class CrashReports: NSObject {
    static let shared = CrashReports()

    /// The reports kept, newest first.
    private(set) var files: [URL] = []

    /// How many are kept; older ones are deleted.
    nonisolated static let limit = 30

    nonisolated static var folder: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return support.appendingPathComponent("Agate/Diagnostics", isDirectory: true)
    }

    /// Starts listening, once at launch.
    func start() {
        MXMetricManager.shared.add(self)
        reload()
    }

    func reload() {
        files = Self.stored()
    }

    func removeAll() {
        for file in files { try? FileManager.default.removeItem(at: file) }
        reload()
    }

    /// The reports on disk, newest first.
    nonisolated static func stored() -> [URL] {
        let keys: [URLResourceKey] = [.creationDateKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)) ?? []
        return urls.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    /// Writes one report, named by when it was received, and keeps only
    /// the newest `limit`.
    nonisolated static func keep(_ json: Data, kind: String, at date: Date = Date()) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let name = "\(formatter.string(from: date)) \(kind) \(UUID().uuidString.prefix(4)).json"
        try? json.write(to: folder.appendingPathComponent(name), options: .atomic)
        for old in stored().dropFirst(limit) {
            try? FileManager.default.removeItem(at: old)
        }
    }
}

extension CrashReports: MXMetricManagerSubscriber {
    /// Crashes, hangs and the like: kept. Daily metrics are not.
    nonisolated func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for payload in payloads {
            var kinds: [String] = []
            if !(payload.crashDiagnostics ?? []).isEmpty { kinds.append("crash") }
            if !(payload.hangDiagnostics ?? []).isEmpty { kinds.append("hang") }
            Self.keep(payload.jsonRepresentation(), kind: kinds.isEmpty ? "report" : kinds.joined(separator: "+"))
        }
        Task { @MainActor in CrashReports.shared.reload() }
    }
}
