import Foundation
import Testing
@testable import VaultKit

@MainActor
@Suite struct FolderPresenterTests {
    /// A box the handler fills, read by the test on the main actor.
    final class Heard {
        var paths: [[String]] = []
    }

    /// Waits for `files` to be heard, in the reports after the first
    /// `skipped`: a busy machine can take seconds to tell of a file.
    func waitFor(_ heard: Heard, files: [URL], skipping skipped: Int = 0) async throws {
        let paths = files.map(\.standardizedFileURL.path)
        for _ in 0..<500 where !Set(heard.paths.dropFirst(skipped).joined()).isSuperset(of: paths) {
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    @Test func coordinatedWritesInTheFolderAreHeardTogether() async throws {
        let folder = try TemporaryFolder()
        let base = folder.url.appendingPathComponent("Inbox")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let heard = Heard()
        let presenter = FolderPresenter(root: folder.url, delay: .seconds(1)) { heard.paths.append($0) }
        presenter.start()
        defer { presenter.stop() }

        // Written as iCloud and other apps do, through a coordinator.
        let dune = base.appendingPathComponent("Dune.md")
        let hyperion = base.appendingPathComponent("Hyperion.md")
        try FileIO.write("# Dune", to: dune)
        try FileIO.write("# Hyperion", to: hyperion)
        try await waitFor(heard, files: [dune, hyperion])
        let all = Set(heard.paths.flatMap { $0 })
        #expect(all.contains(dune.standardizedFileURL.path))
        #expect(all.contains(hyperion.standardizedFileURL.path))
        #expect(heard.paths.count == 1)

        try FileIO.remove(dune)
        try await waitFor(heard, files: [dune], skipping: 1)
        #expect(heard.paths.last?.contains(dune.standardizedFileURL.path) == true)
    }

    @Test func nothingIsHeardOnceStopped() async throws {
        let folder = try TemporaryFolder()
        let heard = Heard()
        let presenter = FolderPresenter(root: folder.url, delay: .milliseconds(50)) { heard.paths.append($0) }
        presenter.start()
        presenter.stop()
        try FileIO.write("# Dune", to: folder.url.appendingPathComponent("Dune.md"))
        try await Task.sleep(for: .milliseconds(300))
        #expect(heard.paths.isEmpty)
    }
}
