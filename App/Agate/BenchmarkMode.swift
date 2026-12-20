import AppKit
import os
import QuartzCore
import SwiftUI
import VaultKit

// Built into debug builds, and into release builds made to be timed with
// `SWIFT_ACTIVE_COMPILATION_CONDITIONS=SCRIPTED_RUNS`; never into the
// app people get.
#if DEBUG || SCRIPTED_RUNS

/// Times what the user feels: from a click to the frame that shows its
/// result. When `AGATE_BENCHMARK_VAULT` is set, Agate opens that vault in
/// its window, clicks every base and every view the way the sidebar and
/// the toolbar do, scrolls each view, opens a note, prints how long each
/// step took, then quits.
///
/// - `AGATE_BENCHMARK_OUT`: a JSON file for every step.
/// - `AGATE_BENCHMARK_SUMMARY`: a Markdown table of the results.
/// - `AGATE_BENCHMARK_LIMITS`: medians not to exceed, in milliseconds, such
///   as `base=16,view=16`; the app exits with an error when one is over.
/// - `AGATE_BENCHMARK_IDLE_LIMIT`: how busy the main thread may be, in
///   percent, once the vault is open and nothing is clicked; the app exits
///   with an error when it is busier.
/// - `AGATE_BENCHMARK_BUDGET`: seconds for all the steps, 150 by default;
///   the steps left once it is spent are skipped and reported as such.
/// - `AGATE_BENCHMARK_STEPS`: the kinds of steps to run, such as
///   `base,view`; all of them when unset.
/// - `AGATE_BENCHMARK_BACK_STEPS`: how many times to go back to the base
///   and the view just left, to Home and back, to the next note, and to
///   open and close a note, 4 by default; more to profile those alone.
/// - `AGATE_BENCHMARK_KEYS`: how many keys to type in the note titled
///   "Long note", when the vault has one (`scripts/make_bench_vault.py`
///   makes it), 20 by default.
/// - `AGATE_BENCHMARK_METRICS`: a JSON file with the launch, the memory,
///   the idle CPU and each step's median and 95th percentile, the form
///   `scripts/perf_baseline.sh` gathers into `docs/perf/`.
@MainActor
enum BenchmarkMode {
    private static var env: [String: String] { ProcessInfo.processInfo.environment }

    /// Read once: the environment is copied each time it is asked for.
    static let isActive = ProcessInfo.processInfo.environment["AGATE_BENCHMARK_VAULT"] != nil

    /// One timed step.
    struct Sample: Codable {
        /// What was done: `base`, `view`, `scroll`, `note`, `close`, `home`,
        /// `back-base`, `back-view`, `back-home`, `home-base`, `next-note`,
        /// `open-note`, `close-note`, `long-note`, `type`.
        var kind: String
        var name: String
        /// The first visit of a base, or a later one.
        var isFirstVisit: Bool
        /// From the click to the first frame drawn after it.
        var firstFrame: Double
        /// From the click to the last frame of the work it started.
        var settled: Double
        /// Time the main thread spent working in between.
        var busy: Double
        /// Time spent inside the click itself, before the run loop got back
        /// to anything else: for a key, the styling and the tables' layout.
        var inside: Double = 0
        /// The main thread was still working when the clock gave up waiting.
        var neverQuiet = false
        /// How many times the run loop went to sleep during the step: none
        /// means the clock heard nothing, and the times above read 0.
        var sleeps = 0
    }

    /// The main thread was busier than `AGATE_BENCHMARK_IDLE_LIMIT` with
    /// nothing to do.
    private static var isIdleOverLimit = false

    /// What the run measures besides the steps: written to
    /// `AGATE_BENCHMARK_METRICS` and shown in the summary.
    struct Metrics: Codable {
        /// From the process's start to the benchmark's, in milliseconds:
        /// the launch, up to an empty window.
        var launch: Double = 0
        /// From the process's start to the vault open and the main thread
        /// quiet, in milliseconds.
        var vaultOpen: Double = 0
        /// The main thread's share of time spent working with nothing to
        /// do, in percent.
        var idleMainThread: Double = 0
        /// The whole process's CPU with nothing to do, every thread, in
        /// percent of one core.
        var idleCPU: Double = 0
        /// The physical footprint at moments of the run, in megabytes.
        var memory: [Moment] = []
        var steps: [Step] = []

        struct Moment: Codable {
            var moment: String
            var footprint: Double
            var peak: Double
        }

        struct Step: Codable {
            var key: String
            var title: String
            var count: Int
            var median: Double
            var p95: Double
            var worst: Double
            var settledMedian: Double
        }
    }

    private static var metrics = Metrics()

    static func run(_ model: AppModel) async {
        guard let path = env["AGATE_BENCHMARK_VAULT"] else { return }
        // Each line reaches the log as it is printed, even when the run is
        // stopped from outside.
        setvbuf(stdout, nil, _IOLBF, 0)
        ChangeLog.watchFittingSizes()
        Perf.mark("Benchmark: window shown")
        let clock = RunLoopClock()
        clock.start()
        let budget = Double(env["AGATE_BENCHMARK_BUDGET"] ?? "") ?? 150
        let began = CACurrentMediaTime()
        metrics.launch = sinceProcessStart()
        remember("launch")
        log(String(format: "launched %.0f ms after the process started", metrics.launch))
        log("start, \(Int(budget)) s for the steps")
        let window = NSApp.windows.first { $0.isVisible && $0.canBecomeMain }
        if let window {
            let screen = window.screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            window.setFrame(NSRect(x: screen.minX, y: screen.minY, width: min(1440, screen.width), height: min(900, screen.height)), display: true)
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
        } else {
            log("no window to measure in")
        }

        model.open(URL(fileURLWithPath: path), saveBookmark: false)
        for _ in 0..<600 where model.isIndexing {
            try? await Task.sleep(for: .milliseconds(100))
        }
        let quiet = await clock.waitForQuiet(timeout: 20)
        log(String(format: "vault open after %.1f s, %ld bases, main thread %@",
                   CACurrentMediaTime() - began, model.openBases.count, quiet ? "quiet" : "still busy"))
        metrics.vaultOpen = sinceProcessStart()
        remember("vault open")
        let idle = await clock.idleLoad()
        log(String(format: "idle main thread busy %.0f%% of the time", idle * 100))
        metrics.idleMainThread = idle * 100
        // Every thread, not only the main one: an index or a watcher that
        // never rests shows here.
        let cpuBefore = cpuSeconds()
        try? await Task.sleep(for: .seconds(3))
        metrics.idleCPU = (cpuSeconds() - cpuBefore) / 3 * 100
        log(String(format: "idle process CPU %.1f%% of a core", metrics.idleCPU))
        if let limit = Double(env["AGATE_BENCHMARK_IDLE_LIMIT"] ?? ""), idle * 100 > limit {
            log(String(format: "the idle main thread is over %.0f%% busy: something redraws with nothing to do", limit))
            isIdleOverLimit = true
        }

        var samples: [Sample] = []
        var skipped = 0
        let toolbar = ToolbarWatch(window?.toolbar)
        let deadline = CACurrentMediaTime() + budget
        let kinds = Set((env["AGATE_BENCHMARK_STEPS"] ?? "").split(separator: ",").map(String.init))
        func runs(_ kind: String) -> Bool { kinds.isEmpty || kinds.contains(kind) }
        func step(_ kind: String, _ name: String, _ isFirstVisit: Bool, _ action: () -> Void) async {
            guard runs(kind) else { return }
            guard CACurrentMediaTime() < deadline else {
                skipped += 1
                return
            }
            let changes = toolbar.changes
            let itemsBefore = toolbar.itemNames
            #if DEBUG || SCRIPTED_RUNS
            ChangeLog.step = kind
            #endif
            let sample = await clock.measure(kind, name, isFirstVisit, action)
            #if DEBUG || SCRIPTED_RUNS
            ChangeLog.step = ""
            #endif
            let toolbarChanges = toolbar.changes - changes
            print(line(sample) + (toolbarChanges > 0 ? " (toolbar: \(toolbarChanges) items added or removed)" : ""))
            if toolbarChanges > 0 {
                log("toolbar items before: " + itemsBefore)
                log("toolbar items after: " + toolbar.itemNames)
            }
            samples.append(sample)
        }

        let bases = model.openBases.filter { $0.kind == .base }
        for round in 0..<2 {
            let isFirstVisit = round == 0
            for (index, base) in bases.enumerated() {
                log("round \(round + 1), base \(index + 1) of \(bases.count): \(base.id)")
                await step("base", base.id, isFirstVisit) { model.openBase(base.id, inNewTab: false) }
                if index == 0 { logTitle(of: window) }
                for view in base.config?.views ?? [] {
                    await step("view", base.id + " › " + view.name, isFirstVisit) { model.selectView(view.id) }
                    // Only when asked: 40 steps a view would take most of a run.
                    let smooth = kinds.contains("scroll-smooth")
                    guard isFirstVisit, runs("scroll") || smooth, !view.isBoard, let window,
                          CACurrentMediaTime() < deadline else { continue }
                    if runs("scroll") {
                        for sample in await scroll(base.id + " › " + view.name, in: window, clock: clock) {
                            print(line(sample))
                            samples.append(sample)
                        }
                    }
                    if smooth {
                        for sample in await scrollSmoothly(base.id + " › " + view.name, in: window, clock: clock) {
                            print(line(sample))
                            samples.append(sample)
                        }
                    }
                }
                if isFirstVisit, let item = model.visibleItems.first(where: { $0.kind == .note }) {
                    await step("note", item.id, true) { model.open(item, inNewTab: false) }
                    await step("close", item.id, true) { model.selectedItemID = nil }
                }
            }
            await step("home", "Home", isFirstVisit) { model.openHome(inNewTab: false) }
            logTitle(of: window)
        }
        remember("every base and view")
        // Searches as the palette makes them, timed to their results: a
        // first time, then again.
        if runs("search") {
            for round in 0..<2 {
                for query in ["note", "excerpt", "Long", "section 55", "zzqxw"] {
                    guard CACurrentMediaTime() < deadline else {
                        skipped += 1
                        continue
                    }
                    let start = CACurrentMediaTime()
                    let found = await model.search(query)
                    let time = (CACurrentMediaTime() - start) * 1000
                    let sample = Sample(kind: "search", name: "\(query) (\(found.count) found)", isFirstVisit: round == 0,
                                        firstFrame: time, settled: time, busy: 0)
                    print(line(sample))
                    samples.append(sample)
                }
            }
        }
        // Back and forth between two bases, then two views, as one goes
        // between the places one works in: each comes back as it was left.
        if bases.count >= 2, runs("back-base") || runs("back-view") {
            let pair = [bases[bases.count - 2], bases[bases.count - 1]]
            model.openBase(pair[1].id, inNewTab: false)
            _ = await clock.waitForQuiet()
            let count = Int(env["AGATE_BENCHMARK_BACK_STEPS"] ?? "") ?? 4
            for index in 0..<count {
                let base = pair[index % 2]
                await step("back-base", base.id, false) { model.openBase(base.id, inNewTab: false) }
            }
            if let views = pair[1].config?.views, views.count >= 2 {
                for index in 0..<count {
                    let view = views[index % 2]
                    await step("back-view", pair[1].id + " › " + view.name, false) { model.selectView(view.id) }
                }
            }
        }
        // Home and back to the base just left, as one checks Home between
        // two notes.
        if let base = bases.last, runs("back-home") || runs("home-base") {
            model.openBase(base.id, inNewTab: false)
            _ = await clock.waitForQuiet()
            let count = Int(env["AGATE_BENCHMARK_BACK_STEPS"] ?? "") ?? 4
            for _ in 0..<count {
                await step("back-home", "Home", false) { model.openHome(inNewTab: false) }
                await step("home-base", base.id, false) { model.openBase(base.id, inNewTab: false) }
            }
        }
        // One note after another in the same base, as one reads down the
        // list with the note open.
        if let base = bases.last, runs("next-note") {
            model.openBase(base.id, inNewTab: false)
            _ = await clock.waitForQuiet()
            let notes = model.visibleItems.filter { $0.kind == .note }
            let count = Int(env["AGATE_BENCHMARK_BACK_STEPS"] ?? "") ?? 4
            if let first = notes.first {
                model.open(first, inNewTab: false)
                _ = await clock.waitForQuiet()
                for index in 0..<count {
                    let item = notes[(index + 1) % notes.count]
                    await step("next-note", item.id, false) { model.open(item, inNewTab: false) }
                }
            }
        }
        // A note opened from the view and closed again, one after another,
        // as one looks into notes one at a time.
        if let base = bases.last, runs("open-note") || runs("close-note") {
            model.openBase(base.id, inNewTab: false)
            _ = await clock.waitForQuiet()
            let notes = model.visibleItems.filter { $0.kind == .note }
            let count = Int(env["AGATE_BENCHMARK_BACK_STEPS"] ?? "") ?? 4
            for index in 0..<(notes.isEmpty ? 0 : count) {
                let item = notes[index % notes.count]
                await step("open-note", item.id, false) { model.open(item, inNewTab: false) }
                await step("close-note", item.id, false) { model.selectedItemID = nil }
            }
        }
        // A long note with tables and code opened, then keys typed in the
        // middle of it, each timed to the frame that shows it.
        if runs("long-note") || runs("type"), let window {
            await typeInLongNote(model, bases: bases, in: window, clock: clock, step: step)
        }
        remember("end")
        if skipped > 0 { log("budget spent, \(skipped) steps skipped") }
        log(window?.toolbar === toolbar.toolbar ? "same toolbar throughout" : "the window's toolbar was replaced")

        ChangeLog.printFittingSizes()
        let failed = report(samples, skipped: skipped)
        exit(failed || isIdleOverLimit ? 1 : 0)
    }

    private static func typeInLongNote(
        _ model: AppModel, bases: [SidebarNode], in window: NSWindow, clock: RunLoopClock,
        step: @MainActor (String, String, Bool, () -> Void) async -> Void
    ) async {
        for base in bases {
            model.openBase(base.id, inNewTab: false)
            _ = await clock.waitForQuiet()
            guard let note = model.visibleItems.first(where: { $0.title == "Long note" }) else { continue }
            await step("long-note", note.id, true) { model.open(note, inNewTab: false) }
            // The editor shows a moment after the note opens.
            var found = editor(in: window)
            for _ in 0..<20 where found == nil {
                try? await Task.sleep(for: .milliseconds(100))
                found = editor(in: window)
            }
            guard let textView = found else {
                log("no editor for the long note")
                return
            }
            window.makeFirstResponder(textView)
            let marker = (textView.string as NSString).range(of: "Typing goes here.")
            guard marker.location != NSNotFound else {
                log("the long note has no place to type in")
                return
            }
            textView.setSelectedRange(NSRange(location: NSMaxRange(marker), length: 0))
            let keys = Int(env["AGATE_BENCHMARK_KEYS"] ?? "") ?? 20
            let length = (textView.string as NSString).length
            log("typing \(keys) keys in a note of \(length) characters, window key \(window.isKeyWindow), "
                + "visible \(window.occlusionState.contains(.visible)), editor first responder \(window.firstResponder === textView)")
            ChangeLog.isTyping = true
            for index in 0..<keys {
                ChangeLog.key = index + 1
                await step("type", note.id, false) { textView.insertText("x", replacementRange: textView.selectedRange()) }
            }
            ChangeLog.isTyping = false
            ChangeLog.printLayoutCounts()
            log("typing done")
            // A window behind another app's draws nothing, and its times
            // would read 0: the run fails rather than report them.
            let typed = (textView.string as NSString).length - length
            if typed != keys || !window.occlusionState.contains(.visible) {
                log("only \(typed) of \(keys) keys reached the note, or the window was hidden: the typing times are wrong")
                exit(2)
            }
            // Keys typed and deleted inside a code block, then the facts
            // kept about the note between keys must match the text read
            // again (MarkdownScan).
            let code = (textView.string as NSString).range(of: "let value3 = compute(3)")
            if code.location != NSNotFound {
                textView.setSelectedRange(NSRange(location: NSMaxRange(code), length: 0))
                for _ in 0..<5 { textView.insertText("y", replacementRange: textView.selectedRange()) }
                textView.deleteBackward(nil)
                textView.insertText("\n", replacementRange: textView.selectedRange())
            }
            if let storage = textView.textStorage {
                let stale = MarkdownStyler.staleScanFacts(in: storage)
                log(stale.isEmpty ? "note facts kept right while typing" : "note facts kept wrong while typing: \(stale)")
                if !stale.isEmpty { exit(3) }
            }
            // What Auto Layout walks each time SwiftUI sizes the editor.
            func count(_ view: NSView) -> Int { 1 + view.subviews.reduce(0) { $0 + count($1) } }
            log("editor views: \(count(textView)) in the text view, \(textView.subviews.count) directly, "
                + "\(textView.subviews.filter { $0 is TableBlockView }.count) tables")
            // Every key reached the note, which is written from it.
            let isKept = model.session?.document(at: note.url)?.text == textView.string
            log(isKept ? "note text kept while typing" : "note text not kept while typing")
            if !isKept { exit(4) }
            await scrollNote(textView, name: note.id, step: step)
            return
        }
        log("no note titled “Long note” in the vault")
    }

    /// Scrolls the long note from top to bottom in steps: its tables
    /// join the text view as they come near the screen and leave it
    /// after. Each table shown must sit on screen or near it.
    private static func scrollNote(
        _ textView: MarkdownTextView, name: String, step: @MainActor (String, String, Bool, () -> Void) async -> Void
    ) async {
        guard let scrollView = textView.enclosingScrollView else { return }
        let clip = scrollView.contentView
        let steps = 24
        var seen = Set<ObjectIdentifier>()
        var misplaced = 0
        clip.scroll(to: .zero)
        scrollView.reflectScrolledClipView(clip)
        for index in 1...steps {
            let range = max(0, textView.frame.height - clip.bounds.height)
            let target = NSPoint(x: 0, y: range * CGFloat(index) / CGFloat(steps))
            await step("note-scroll", name, false) {
                clip.scroll(to: target)
                scrollView.reflectScrolledClipView(clip)
            }
            let near = clip.bounds.insetBy(dx: 0, dy: -3 * clip.bounds.height)
            for case let table as TableBlockView in textView.subviews where !table.isHidden {
                seen.insert(ObjectIdentifier(table))
                if table.frame.isEmpty || !table.frame.intersects(near) { misplaced += 1 }
            }
        }
        func count(_ view: NSView) -> Int { 1 + view.subviews.reduce(0) { $0 + count($1) } }
        log("note scrolled: \(seen.count) tables shown on the way, \(misplaced) shown away from the screen, "
            + "\(count(textView)) views in the text view at the end")
        if misplaced > 0 { exit(5) }
    }

    /// The text view of the open note.
    private static func editor(in window: NSWindow) -> MarkdownTextView? {
        guard let root = window.contentView else { return nil }
        var found: MarkdownTextView?
        func walk(_ view: NSView) {
            guard found == nil, !view.isHidden else { return }
            if let textView = view as? MarkdownTextView, textView.isEditable {
                found = textView
                return
            }
            view.subviews.forEach(walk)
        }
        walk(root)
        return found
    }

    private static func log(_ message: String) {
        print("BENCH-LOG " + message)
    }

    private static func logTitle(of window: NSWindow?) {
        guard let window else { return }
        log("window title: \(window.title), subtitle: \(window.subtitle)")
    }

    private static func line(_ sample: Sample) -> String {
        String(format: "BENCH %@ %@ first=%.1fms settled=%.1fms busy=%.1fms inside=%.1fms sleeps=%ld%@%@",
               sample.kind, sample.name, sample.firstFrame, sample.settled, sample.busy, sample.inside, sample.sleeps,
               sample.isFirstVisit ? "" : " (again)", sample.neverQuiet ? " (never quiet)" : "")
    }

    /// Scrolls the open view a screen or so at a time, as a swipe might
    /// reach: each step jumps over several screens and shows only new rows.
    /// One step of `scrollSmoothly` is closer to a frame of a real scroll.
    private static func scroll(_ name: String, in window: NSWindow, clock: RunLoopClock) async -> [Sample] {
        guard let scrollView = contentScrollView(in: window),
              let document = scrollView.documentView
        else { return [] }
        let clip = scrollView.contentView
        let range = max(0, document.frame.height - clip.bounds.height)
        // Whether the view ends where the window does, so its last rows
        // can be scrolled to.
        let frame = scrollView.convert(scrollView.bounds, to: nil)
        log(String(format: "scroll %@: view %.0f×%.0f from y %.0f to %.0f, window content %.0f high, rows %.0f high",
                   name, frame.width, frame.height, frame.minY, frame.maxY,
                   window.contentLayoutRect.height, document.frame.height))
        guard range > 0 else { return [] }
        let start = clip.bounds.origin
        let steps = 4
        var samples: [Sample] = []
        for step in 1...steps {
            let target = NSPoint(x: start.x, y: range * CGFloat(step) / CGFloat(steps))
            samples.append(await clock.measure("scroll", name, true) {
                clip.scroll(to: target)
                scrollView.reflectScrolledClipView(clip)
            })
        }
        clip.scroll(to: start)
        scrollView.reflectScrolledClipView(clip)
        return samples
    }

    /// Scrolls the open view by 120 points a step, as a quick trackpad
    /// swipe moves it each frame: each step shows a few new rows, and the
    /// ones still on screen move.
    private static func scrollSmoothly(_ name: String, in window: NSWindow, clock: RunLoopClock) async -> [Sample] {
        guard let scrollView = contentScrollView(in: window), let document = scrollView.documentView else { return [] }
        let clip = scrollView.contentView
        let range = max(0, document.frame.height - clip.bounds.height)
        let distance: CGFloat = 120
        let count = min(40, Int(range / distance))
        guard count > 0 else { return [] }
        let start = clip.bounds.origin
        var samples: [Sample] = []
        for step in 1...count {
            let target = NSPoint(x: start.x, y: start.y + distance * CGFloat(step))
            samples.append(await clock.measure("scroll-smooth", name, true) {
                clip.scroll(to: target)
                scrollView.reflectScrolledClipView(clip)
            })
        }
        clip.scroll(to: start)
        scrollView.reflectScrolledClipView(clip)
        return samples
    }

    /// The scroll view of the page: the largest one right of the sidebar.
    private static func contentScrollView(in window: NSWindow) -> NSScrollView? {
        guard let root = window.contentView else { return nil }
        var found: [NSScrollView] = []
        func walk(_ view: NSView) {
            // The pages kept for other views are hidden.
            guard !view.isHidden else { return }
            if let scrollView = view as? NSScrollView, scrollView.documentView != nil {
                found.append(scrollView)
            }
            view.subviews.forEach(walk)
        }
        walk(root)
        return found
            .filter { $0.convert($0.bounds, to: nil).minX > 120 }
            .max { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }
    }

    // MARK: Report

    /// Prints a summary of the steps; true when a limit is exceeded.
    private static func report(_ samples: [Sample], skipped: Int) -> Bool {
        if let out = env["AGATE_BENCHMARK_OUT"], let data = try? JSONEncoder().encode(samples) {
            try? data.write(to: URL(fileURLWithPath: out))
        }

        let groups: [(key: String, title: String, samples: [Sample])] = [
            ("base", "Open a base, first time", samples.filter { $0.kind == "base" && $0.isFirstVisit }),
            ("base", "Open a base again", samples.filter { $0.kind == "base" && !$0.isFirstVisit }),
            ("view", "Switch views", samples.filter { $0.kind == "view" }),
            ("scroll", "Scroll a step", samples.filter { $0.kind == "scroll" }),
            ("note", "Open a note", samples.filter { $0.kind == "note" }),
            ("close", "Close a note", samples.filter { $0.kind == "close" }),
            ("home", "Go Home", samples.filter { $0.kind == "home" }),
            ("back-base", "Go back to the base just left", samples.filter { $0.kind == "back-base" }),
            ("back-view", "Go back to the view just left", samples.filter { $0.kind == "back-view" }),
            ("back-home", "Go Home from a base", samples.filter { $0.kind == "back-home" }),
            ("home-base", "Go back to the base from Home", samples.filter { $0.kind == "home-base" }),
            ("next-note", "Open the next note", samples.filter { $0.kind == "next-note" }),
            ("open-note", "Open a note again", samples.filter { $0.kind == "open-note" }),
            ("close-note", "Close it again", samples.filter { $0.kind == "close-note" }),
            ("long-note", "Open a long note", samples.filter { $0.kind == "long-note" }),
            ("type", "Type a key in it", samples.filter { $0.kind == "type" }),
            ("note-scroll", "Scroll the long note", samples.filter { $0.kind == "note-scroll" }),
            ("search", "Search, first time", samples.filter { $0.kind == "search" && $0.isFirstVisit }),
            ("search", "Search again", samples.filter { $0.kind == "search" && !$0.isFirstVisit }),
        ]
        let limits = parseLimits(env["AGATE_BENCHMARK_LIMITS"] ?? "")
        var failed = false
        let label = env["AGATE_BENCHMARK_LABEL"] ?? "Benchmark"
        var summary = "### \(label)\n\n| Step | Count | First frame (median) | First frame (95th percentile) | First frame (worst) | Settled (median) | Main thread busy (median) | Inside the click (median) |\n|---|---|---|---|---|---|---|---|\n"
        metrics.steps = []
        for group in groups where !group.samples.isEmpty {
            let first = median(group.samples.map(\.firstFrame))
            let p95 = percentile(group.samples.map(\.firstFrame), 0.95)
            metrics.steps.append(Metrics.Step(
                key: group.key, title: group.title, count: group.samples.count, median: first, p95: p95,
                worst: group.samples.map(\.firstFrame).max() ?? 0, settledMedian: median(group.samples.map(\.settled))))
            var flag = ""
            if let limit = limits[group.key], first > limit {
                failed = true
                flag = " ⚠️ over \(Int(limit)) ms"
            }
            summary += String(format: "| %@ | %d | %.1f ms%@ | %.1f ms | %.1f ms | %.1f ms | %.1f ms | %.1f ms |\n",
                              group.title, group.samples.count, first, flag, p95,
                              group.samples.map(\.firstFrame).max() ?? 0,
                              median(group.samples.map(\.settled)), median(group.samples.map(\.busy)),
                              median(group.samples.map(\.inside)))
        }
        let restless = samples.filter(\.neverQuiet).count
        if restless > 0 || skipped > 0 {
            summary += "\n\(samples.count) steps timed, \(restless) never let the main thread rest, \(skipped) skipped for time.\n"
        }
        summary += String(format: "\nLaunch %.0f ms, vault open %.0f ms after the process started. "
                          + "At rest: main thread busy %.0f%%, process CPU %.1f%% of a core.\n",
                          metrics.launch, metrics.vaultOpen, metrics.idleMainThread, metrics.idleCPU)
        summary += "\n| Moment | Memory | Peak |\n|---|---|---|\n"
        for moment in metrics.memory {
            summary += String(format: "| %@ | %.0f MB | %.0f MB |\n", moment.moment, moment.footprint, moment.peak)
        }
        if let out = env["AGATE_BENCHMARK_METRICS"] {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(metrics) { try? data.write(to: URL(fileURLWithPath: out)) }
        }
        print(summary)
        if let file = env["AGATE_BENCHMARK_SUMMARY"] {
            try? summary.write(toFile: file, atomically: true, encoding: .utf8)
        }
        return failed
    }

    /// The value under which `share` of `values` fall, the nearest rank.
    private static func percentile(_ values: [Double], _ share: Double) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let rank = Int((share * Double(sorted.count)).rounded(.up)) - 1
        return sorted[min(max(rank, 0), sorted.count - 1)]
    }

    // MARK: Launch, CPU and memory

    /// Milliseconds since the kernel started the process.
    /// Prints each step of launching and opening the vault with the time
    /// since the process started (H3 in docs/perf/HOTSPOTS.md).
    static func printLaunchMarks() {
        Perf.onMark = { @Sendable name in
            print(String(format: "LAUNCH %6.0f ms  %@", sinceProcessStart(), name))
        }
    }

    nonisolated private static func sinceProcessStart() -> Double {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0 else { return 0 }
        let start = info.kp_proc.p_un.__p_starttime
        let started = Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000
        return (Date().timeIntervalSince1970 - started) * 1000
    }

    /// CPU time used by every thread of the process so far, in seconds.
    private static func cpuSeconds() -> Double {
        var usage = rusage()
        guard getrusage(RUSAGE_SELF, &usage) == 0 else { return 0 }
        func seconds(_ time: timeval) -> Double { Double(time.tv_sec) + Double(time.tv_usec) / 1_000_000 }
        return seconds(usage.ru_utime) + seconds(usage.ru_stime)
    }

    /// Notes the physical footprint, as Xcode's memory gauge shows it, and
    /// its peak since launch.
    private static func remember(_ moment: String) {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(task_self_trap(), task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }
        let megabyte = 1_048_576.0
        metrics.memory.append(Metrics.Moment(
            moment: moment, footprint: Double(info.phys_footprint) / megabyte,
            peak: Double(max(0, info.ledger_phys_footprint_peak)) / megabyte))
        log(String(format: "memory at %@: %.0f MB", moment, Double(info.phys_footprint) / megabyte))
    }

    private static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        return sorted[sorted.count / 2]
    }

    private static func parseLimits(_ text: String) -> [String: Double] {
        var limits: [String: Double] = [:]
        for pair in text.split(separator: ",") {
            let parts = pair.split(separator: "=")
            if parts.count == 2, let value = Double(parts[1]) { limits[String(parts[0])] = value }
        }
        return limits
    }
}

/// Counts the items added to and removed from a toolbar, which should stay
/// put while the window changes what it shows.
@MainActor
final class ToolbarWatch {
    private(set) var changes = 0
    weak var toolbar: NSToolbar?
    private var observers: [NSObjectProtocol] = []

    /// Each item's identifier and class, to see what SwiftUI swapped.
    var itemNames: String {
        (toolbar?.items ?? []).map { "\($0.itemIdentifier.rawValue) [\(type(of: $0))]" }.joined(separator: ", ")
    }

    init(_ toolbar: NSToolbar?) {
        self.toolbar = toolbar
        guard let toolbar else { return }
        for name in [NSToolbar.willAddItemNotification, NSToolbar.didRemoveItemNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: toolbar, queue: nil) { [weak self] _ in
                MainActor.assumeIsolated { self?.changes += 1 }
            })
        }
    }
}

/// Watches the main run loop: when it wakes up for work and when it goes
/// back to sleep. The run loop sleeps right after Core Animation has
/// committed what SwiftUI and AppKit drew, so the first sleep after a click
/// marks the frame that shows it.
@MainActor
final class RunLoopClock {
    private struct Period {
        var start: CFTimeInterval
        var end: CFTimeInterval
        var length: CFTimeInterval { end - start }
    }

    private var periods: [Period] = []
    private var wokeAt: CFTimeInterval?
    private var observer: CFRunLoopObserver?
    private let signposter = OSSignposter(subsystem: "com.zakblf.agate", category: .pointsOfInterest)

    func start() {
        let activities = CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.afterWaiting.rawValue
        // Last of the run loop's observers, after Core Animation's commit.
        let observer = CFRunLoopObserverCreateWithHandler(kCFAllocatorDefault, activities, true, CFIndex.max) { [weak self] _, activity in
            let now = CACurrentMediaTime()
            MainActor.assumeIsolated {
                self?.record(activity, at: now)
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        self.observer = observer
        wokeAt = CACurrentMediaTime()
    }

    private func record(_ activity: CFRunLoopActivity, at time: CFTimeInterval) {
        if activity.contains(.afterWaiting) {
            wokeAt = time
        } else if activity.contains(.beforeWaiting) {
            periods.append(Period(start: wokeAt ?? time, end: time))
            wokeAt = nil
            if periods.count > 5000 { periods.removeFirst(periods.count - 5000) }
        }
    }

    /// The share of `span` seconds up to now the main thread spent working,
    /// counting the stretch that is running this once it is longer than a
    /// poll: work done in one go, such as a long note laid out, never lets
    /// the run loop sleep before the clock looks, and the clock read 0.
    private func load(over span: CFTimeInterval) -> Double {
        let now = CACurrentMediaTime()
        let from = now - span
        var busy = periods.reduce(0) { total, period in
            total + max(0, min(period.end, now) - max(period.start, from))
        }
        if let wokeAt, now - wokeAt > 0.01 { busy += now - max(wokeAt, from) }
        return busy / span
    }

    /// Returns true once the main thread has rested for most of the last
    /// `span` seconds, false when it has not by `timeout`. Frames of an
    /// animation or the clock's own polling are short and do not count as
    /// work; laying out and drawing a page does.
    @discardableResult
    func waitForQuiet(span: CFTimeInterval = 0.25, maxLoad: Double = 0.15, timeout: CFTimeInterval = 3) async -> Bool {
        let begin = CACurrentMediaTime()
        while CACurrentMediaTime() - begin < timeout {
            try? await Task.sleep(for: .milliseconds(25))
            if CACurrentMediaTime() - begin >= span, load(over: span) <= maxLoad { return true }
        }
        return false
    }

    /// How busy the main thread is while nothing happens.
    func idleLoad() async -> Double {
        try? await Task.sleep(for: .seconds(1))
        return load(over: 1)
    }

    /// Runs `action` as a click would and times the frames that follow.
    func measure(_ kind: String, _ name: String, _ isFirstVisit: Bool, _ action: () -> Void) async -> BenchmarkMode.Sample {
        await waitForQuiet(timeout: 1)
        let id = signposter.makeSignpostID()
        let state = signposter.beginInterval("Benchmark step", id: id, "\(kind, privacy: .public) \(name, privacy: .public)")
        let start = CACurrentMediaTime()
        periods.removeAll()
        // The click's own stretch of work starts now.
        wokeAt = start
        action()
        let inside = CACurrentMediaTime() - start
        let quiet = await waitForQuiet()
        signposter.endInterval("Benchmark step", state)

        let after = periods.filter { $0.end >= start }
        if after.isEmpty {
            let mode = CFRunLoopCopyCurrentMode(CFRunLoopGetMain()).map { $0.rawValue as String } ?? "none"
            print("BENCH-LOG the clock heard no run loop sleep during \(kind) \(name), in mode \(mode)")
        }
        let firstFrame = (after.first?.end ?? start) - start
        let settled = (after.last { $0.length >= 0.002 }?.end ?? start + firstFrame) - start
        let busy = after.reduce(0) { $0 + $1.length }
        return BenchmarkMode.Sample(
            kind: kind, name: name, isFirstVisit: isFirstVisit,
            firstFrame: firstFrame * 1000, settled: max(settled, firstFrame) * 1000, busy: busy * 1000,
            inside: inside * 1000, neverQuiet: !quiet, sleeps: after.count)
    }
}

#endif
