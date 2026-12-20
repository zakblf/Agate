import Foundation
import UIKit
import VaultKit

// Built into debug builds, and into release builds made to be timed with
// `SWIFT_ACTIVE_COMPILATION_CONDITIONS=SCRIPTED_RUNS`; never into the
// app people get.
#if DEBUG || SCRIPTED_RUNS

/// Times the work behind what the user does on the iPhone, without the
/// screens: opening the vault, then opening it again, reading each base,
/// working out each view, opening notes and coming back to the app, with
/// the memory the app takes along the way. When `AGATE_BENCHMARK_VAULT`
/// is set, the app opens that vault, prints a `BENCH` line per step and
/// a table of medians, then quits (see `scripts/time_iphone.sh`).
///
/// - `AGATE_BENCHMARK_SUMMARY`: a Markdown file for the table.
/// - `AGATE_BENCHMARK_NOTES`: how many notes to open, 10 by default.
/// - `AGATE_BENCHMARK_RETURNS`: how many returns to the app, 4 by default.
/// - `AGATE_BENCHMARK_KEYS`: how many keys to type in the long note, 100
///   by default, each timed until the frame that shows it.
@MainActor
enum BenchmarkMode {
    private static var env: [String: String] { ProcessInfo.processInfo.environment }

    /// Read once: the environment is copied each time it is asked for.
    static let isActive = ProcessInfo.processInfo.environment["AGATE_BENCHMARK_VAULT"] != nil

    private struct Sample {
        var kind: String
        var name: String
        var milliseconds: Double
    }

    static func run(_ model: MobileModel) async {
        guard let path = env["AGATE_BENCHMARK_VAULT"] else { return }
        // Each line reaches the log as it is printed, even when the run is
        // stopped from outside.
        setvbuf(stdout, nil, _IOLBF, 0)
        let url = URL(fileURLWithPath: path, isDirectory: true)
        var samples: [Sample] = []
        var memory: [(String, Memory?)] = [("launch", Memory.now())]

        // The first open builds the index when it is new; the second finds
        // it there, as every launch after the first does.
        for (kind, name) in [("open", "first open"), ("reopen", "open again")] {
            let (shown, settled) = await openVault(url, in: model)
            samples.append(Sample(kind: kind + "-bases", name: name, milliseconds: shown))
            samples.append(Sample(kind: kind, name: name, milliseconds: settled))
            log(String(format: "%@: bases shown after %.0f ms, notes checked after %.0f ms, %ld bases",
                       name, shown, settled, model.allBases.count))
        }
        memory.append(("vault open", Memory.now()))

        let bases = model.allBases.filter { $0.kind == .base }
        for base in bases {
            let read = await time { await model.loadItems(base) }
            samples.append(Sample(kind: "base", name: base.id, milliseconds: read))
            print(String(format: "BENCH base %@ %.1f ms, %ld notes", base.id, read, model.loadedItems(of: base).count))
            for view in model.config(of: base)?.views ?? [] {
                let shown = await time {
                    let items = model.visibleItems(of: base, view: view)
                    if let field = view.groupBy {
                        _ = model.groups(of: base, view: view, by: field)
                    }
                    _ = items.count
                }
                samples.append(Sample(kind: "view", name: base.id + " › " + view.name, milliseconds: shown))
                print(String(format: "BENCH view %@ › %@ %.1f ms", base.id, view.name, shown))
            }
        }
        memory.append(("every base and view", Memory.now()))

        // Notes from the largest bases, read from disk as a tap on a row
        // does; nothing is read ahead in this run.
        let noteCount = Int(env["AGATE_BENCHMARK_NOTES"] ?? "") ?? 10
        let notes = bases.sorted { model.loadedItems(of: $0).count > model.loadedItems(of: $1).count }
            .flatMap { model.loadedItems(of: $0).filter { $0.kind == .note && !$0.isLocked }.prefix(3) }
            .prefix(noteCount)
        var opened: [NoteDocument] = []
        for item in notes {
            guard let session = model.session else { break }
            let read = await time { if let document = try? await session.openDocument(at: item.url) { opened.append(document) } }
            samples.append(Sample(kind: "note", name: item.id, milliseconds: read))
            print(String(format: "BENCH note %@ %.1f ms", item.id, read))
        }
        memory.append(("notes open", Memory.now()))
        opened.removeAll()

        // The long note opened on screen, typed in and scrolled, each step
        // timed until the frame that shows it.
        samples += await typeInLongNote(model, bases: bases, memory: &memory)

        // What the app does each time it comes back to the screen.
        let returns = Int(env["AGATE_BENCHMARK_RETURNS"] ?? "") ?? 4
        for round in 1...max(1, returns) {
            let back = await time { await model.reloadEverything() }
            samples.append(Sample(kind: "return", name: "return \(round)", milliseconds: back))
            print(String(format: "BENCH return %ld %.1f ms", round, back))
        }
        memory.append(("end", Memory.now()))

        let table = summary(samples, memory: memory)
        print(table)
        if let file = env["AGATE_BENCHMARK_SUMMARY"] {
            try? table.write(toFile: file, atomically: true, encoding: .utf8)
        }
        log("done")
        exit(0)
    }

    /// Opens the note titled "Long note" (`scripts/make_bench_vault.py`),
    /// types keys after "Typing goes here." and scrolls it, as a finger
    /// would. Quits when the keys do not all reach the note.
    private static func typeInLongNote(
        _ model: MobileModel, bases: [SidebarNode], memory: inout [(String, Memory?)]
    ) async -> [Sample] {
        let items = bases.flatMap { model.loadedItems(of: $0) }
        guard let note = items.first(where: { $0.title == "Long note" }) else {
            log("no note titled “Long note” in the vault")
            return []
        }
        let clock = ContinuousClock()
        let start = clock.now
        model.openRequest = note.id
        var found: UITextView?
        for _ in 0..<200 where found == nil {
            try? await Task.sleep(for: .milliseconds(25))
            found = editor()
        }
        guard let textView = found else {
            log("no editor for the long note")
            return []
        }
        var samples = [Sample(kind: "long-note", name: note.id, milliseconds: (clock.now - start).milliseconds)]
        print(String(format: "BENCH long-note %@ %.1f ms", note.id, samples[0].milliseconds))
        textView.becomeFirstResponder()
        let marker = (textView.text as NSString).range(of: "Typing goes here.")
        guard marker.location != NSNotFound else {
            log("the long note has no place to type in")
            return samples
        }
        textView.selectedRange = NSRange(location: NSMaxRange(marker), length: 0)
        textView.scrollRangeToVisible(textView.selectedRange)
        // The keyboard comes up and the page settles first.
        try? await Task.sleep(for: .seconds(1))
        memory.append(("long note open", Memory.now()))

        let keys = Int(env["AGATE_BENCHMARK_KEYS"] ?? "") ?? 100
        let length = (textView.text as NSString).length
        log("typing \(keys) keys in a note of \(length) characters, editor first responder \(textView.isFirstResponder)")
        let wholeStyles = MarkdownStyler.wholeNoteStyles
        for index in 0..<keys {
            let key = index % 10 == 9 ? " " : "a"
            // As the keyboard does: the editor is asked first, then the
            // key goes in.
            let typed = await untilShown {
                let range = textView.selectedRange
                if textView.delegate?.textView?(textView, shouldChangeTextIn: range, replacementText: key) != false {
                    textView.insertText(key)
                }
            }
            samples.append(Sample(kind: "type", name: note.id, milliseconds: typed))
        }
        let typed = (textView.text as NSString).length - length
        log("typing done, \(typed) of \(keys) keys in the note, the whole note styled "
            + "\(MarkdownStyler.wholeNoteStyles - wholeStyles) times")
        // The facts kept about the note between keys must match the text
        // read again (MarkdownScan).
        let stale = MarkdownStyler.staleScanFacts(in: textView.textStorage)
        log(stale.isEmpty ? "note facts kept right while typing" : "note facts kept wrong while typing: \(stale)")
        if !stale.isEmpty { exit(3) }
        // Every key must reach the note, which is written from it.
        let isKept = model.session?.document(at: note.url)?.text == textView.text
        log(isKept ? "note text kept while typing" : "note text not kept while typing")
        if typed != keys || !isKept { exit(2) }
        memory.append(("long note typed", Memory.now()))
        textView.resignFirstResponder()
        try? await Task.sleep(for: .seconds(1))

        // Jumps across the whole note: text laid out for the first time.
        let height = { max(0, textView.contentSize.height - textView.bounds.height) }
        let jumps = 24
        textView.setContentOffset(.zero, animated: false)
        for index in 1...jumps {
            let target = CGPoint(x: 0, y: height() * CGFloat(index) / CGFloat(jumps))
            samples.append(Sample(kind: "note-jump", name: note.id,
                                  milliseconds: await untilShown { textView.setContentOffset(target, animated: false) }))
        }
        // Once the page settles after a jump, every table on screen shows,
        // drawn, where its Markdown is.
        var missing = 0
        for index in stride(from: 1, through: jumps, by: 4) {
            textView.setContentOffset(CGPoint(x: 0, y: height() * CGFloat(index) / CGFloat(jumps)), animated: false)
            try? await Task.sleep(for: .milliseconds(400))
            missing += tablesMissing(in: textView)
        }
        log("tables checked after jumps: \(missing) on screen not shown or misplaced")
        if missing > 0 { exit(5) }
        // A steady scroll up from the end, 60 pt a frame as a quick swipe
        // moves it.
        for _ in 0..<120 {
            let target = CGPoint(x: 0, y: max(0, textView.contentOffset.y - 60))
            samples.append(Sample(kind: "note-scroll", name: note.id,
                                  milliseconds: await untilShown { textView.setContentOffset(target, animated: false) }))
        }
        let tables = textView.subviews.compactMap { $0 as? TableBlockView }
        log(String(format: "long note scrolled, %.0f pt tall, %ld of %ld tables drawn",
                   textView.contentSize.height, tables.filter(\.isDrawn).count, tables.count))
        memory.append(("long note scrolled", Memory.now()))
        return samples
    }

    /// The tables whose Markdown is on screen and whose view is not
    /// shown and drawn over it.
    private static func tablesMissing(in textView: UITextView) -> Int {
        let visible = textView.bounds.inset(by: textView.adjustedContentInset)
        guard let start = textView.closestPosition(to: CGPoint(x: visible.minX + 20, y: visible.minY + 20)),
              let end = textView.closestPosition(to: CGPoint(x: visible.maxX - 20, y: visible.maxY - 20)) else { return 0 }
        let shown = NSRange(location: textView.offset(from: textView.beginningOfDocument, to: start),
                            length: textView.offset(from: start, to: end))
        let views = textView.subviews.compactMap { $0 as? TableBlockView }
        let blocks = TableEditorModel.blocks(in: textView.textStorage)
        var missing = 0
        for (index, block) in blocks.enumerated() {
            // Wholly on screen, not cut by an edge.
            guard block.location > shown.location, NSMaxRange(block) < NSMaxRange(shown) else { continue }
            guard index < views.count else {
                missing += 1
                continue
            }
            let view = views[index]
            if view.isHidden || !view.isDrawn || !view.frame.intersects(visible) {
                log("table at \(block.location) not shown: hidden \(view.isHidden), drawn \(view.isDrawn), frame \(view.frame), screen \(visible)")
                missing += 1
                continue
            }
            // Over its Markdown, give or take the room above a table.
            if let first = textView.position(from: textView.beginningOfDocument, offset: block.location),
               let next = textView.position(from: first, offset: 1),
               let range = textView.textRange(from: first, to: next) {
                let line = textView.firstRect(for: range)
                if !line.isNull, abs(line.minY - view.frame.minY) > 16 {
                    log("table at \(block.location) away from its Markdown: view at \(view.frame.minY), Markdown at \(line.minY)")
                    missing += 1
                }
            }
        }
        return missing
    }

    /// The editor on screen: the text view showing the most text.
    private static func editor() -> UITextView? {
        func find(in view: UIView) -> UITextView? {
            if let textView = view as? PastingTextView, (textView.text as NSString).length > 1000 { return textView }
            for subview in view.subviews {
                if let found = find(in: subview) { return found }
            }
            return nil
        }
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        for window in windows {
            if let found = find(in: window) { return found }
        }
        return nil
    }

    /// Runs `action` and returns, in milliseconds, how long until the main
    /// run loop next goes to sleep: just after Core Animation committed the
    /// frame that shows it.
    private static func untilShown(_ action: () -> Void) async -> Double {
        let clock = ContinuousClock()
        let start = clock.now
        action()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            // Last of the run loop's observers, after Core Animation's
            // commit; fires once.
            let observer = CFRunLoopObserverCreateWithHandler(
                kCFAllocatorDefault, CFRunLoopActivity.beforeWaiting.rawValue, false, CFIndex.max
            ) { _, _ in continuation.resume() }
            CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        }
        return (clock.now - start).milliseconds
    }

    /// Opens the vault and returns when its bases show and when every note
    /// was checked against the disk, in milliseconds.
    private static func openVault(_ url: URL, in model: MobileModel) async -> (shown: Double, settled: Double) {
        let clock = ContinuousClock()
        let start = clock.now
        await model.openPicked(url)
        for _ in 0..<1200 where model.sidebar.isEmpty {
            try? await Task.sleep(for: .milliseconds(5))
        }
        let shown = clock.now - start
        // A new session says it is indexing until its first check of the
        // whole vault is done.
        for _ in 0..<12000 where model.session == nil || model.isIndexing {
            try? await Task.sleep(for: .milliseconds(5))
        }
        return (shown.milliseconds, (clock.now - start).milliseconds)
    }

    private static func time(_ work: () async -> Void) async -> Double {
        let clock = ContinuousClock()
        let start = clock.now
        await work()
        return (clock.now - start).milliseconds
    }

    private static func log(_ text: String) {
        print("BENCH-LOG " + text)
    }

    private static func summary(_ samples: [Sample], memory: [(String, Memory?)]) -> String {
        let label = env["AGATE_BENCHMARK_LABEL"] ?? "iPhone"
        let steps: [(String, String)] = [
            ("open-bases", "First open, bases shown"),
            ("open", "First open, notes checked"),
            ("reopen-bases", "Open again, bases shown"),
            ("reopen", "Open again, notes checked"),
            ("base", "Read a base"),
            ("view", "Work out a view"),
            ("note", "Open a note"),
            ("long-note", "Open the long note on screen"),
            ("type", "Type a key in the long note"),
            ("note-jump", "Jump through the long note"),
            ("note-scroll", "Scroll the long note, per frame"),
            ("return", "Come back to the app"),
        ]
        var lines = [
            "### \(label)",
            "| Step | Count | Median | P95 | Worst |",
            "|---|---|---|---|---|",
        ]
        for (kind, title) in steps {
            let values = samples.filter { $0.kind == kind }.map(\.milliseconds).sorted()
            guard !values.isEmpty else { continue }
            let median = values[values.count / 2]
            let p95 = values[min(values.count - 1, values.count * 95 / 100)]
            lines.append(String(format: "| %@ | %ld | %.1f ms | %.1f ms | %.1f ms |", title, values.count, median, p95, values.last ?? 0))
        }
        lines += ["", "| Moment | Footprint | Peak |", "|---|---|---|"]
        for (moment, value) in memory {
            guard let value else { continue }
            lines.append("| \(moment) | \(value.footprint >> 20) MB | \(value.peak >> 20) MB |")
        }
        return lines.joined(separator: "\n")
    }

    /// The app's physical footprint, as Xcode's memory gauge shows it, and
    /// its peak since launch.
    private struct Memory {
        var footprint: UInt64
        var peak: UInt64

        static func now() -> Memory? {
            var info = task_vm_info_data_t()
            var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
            let result = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                    task_info(task_self_trap(), task_flavor_t(TASK_VM_INFO), $0, &count)
                }
            }
            guard result == KERN_SUCCESS else { return nil }
            return Memory(footprint: info.phys_footprint, peak: UInt64(max(0, info.ledger_phys_footprint_peak)))
        }
    }
}

private extension Duration {
    var milliseconds: Double {
        Double(components.seconds) * 1000 + Double(components.attoseconds) / 1e15
    }
}

#endif
