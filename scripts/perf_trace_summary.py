#!/usr/bin/env python3
"""Turns an Instruments trace of a benchmark run into a short Markdown
summary an AI can read: for each kind of benchmark step, the functions the
main thread spent its time in.

    python3 scripts/perf_trace_summary.py RUN.trace > summary.md

The trace comes from `scripts/perf_baseline.sh` (Time Profiler, with the
"Benchmark step" signposts of App/Agate/BenchmarkMode.swift). Samples
outside any step count as "vault open and rest".
"""
import collections
import subprocess
import sys
import xml.etree.ElementTree as ET

TOP = 15
# Frames every sample of the main thread goes through, and the benchmark
# driving the app: they say nothing about Agate.
SKIP = {"main", "static AgateApp.$main()", "static AgateMobileApp.$main()", "<deduplicated_symbol>"}


def export(trace, schema):
    xpath = f'/trace-toc/run[@number="1"]/data/table[@schema="{schema}"]'
    out = subprocess.run(["xcrun", "xctrace", "export", "--input", trace, "--xpath", xpath],
                         capture_output=True, check=True).stdout
    return ET.fromstring(out)


def rows(root):
    """Each row as {column mnemonic: element}, with xctrace's id/ref
    shorthand undone. Cells are named by their type, not their column, and
    a <sentinel/> stands for an empty cell, so they are matched to the
    schema's columns by position."""
    columns = [c.findtext("mnemonic") for c in root.iter("col")]
    seen = {}

    def resolve(el):
        if "ref" in el.attrib:
            return seen.get(el.attrib["ref"], el)
        if "id" in el.attrib:
            seen[el.attrib["id"]] = el
        for child in el:
            resolve(child)
        return el

    for row in root.iter("row"):
        cells = {}
        for column, child in zip(columns, list(row)):
            if child.tag != "sentinel":
                cells[column] = resolve(child)
        yield cells, seen


def number(el):
    if el is None:
        return 0
    try:
        return int((el.text or "0").strip())
    except ValueError:
        return 0


def text(el):
    if el is None:
        return ""
    return el.attrib.get("fmt") or (el.text or "").strip()


def step_intervals(trace):
    """(start, end, kind) of each benchmark step, in nanoseconds."""
    try:
        root = export(trace, "os-signpost")
    except subprocess.CalledProcessError:
        return []
    begins, intervals = {}, []
    for row, _ in rows(root):
        if text(row.get("name")) != "Benchmark step":
            continue
        kind = text(row.get("event-type"))
        ident = text(row.get("identifier"))
        time = number(row.get("time"))
        if kind == "Begin":
            begins[ident] = (time, text(row.get("message")).split(" ")[0] or "step")
        elif kind == "End" and ident in begins:
            start, step = begins.pop(ident)
            intervals.append((start, time, step))
    return sorted(intervals)


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    trace = sys.argv[1]
    intervals = step_intervals(trace)
    self_time = collections.defaultdict(collections.Counter)
    app_time = collections.defaultdict(collections.Counter)
    totals = collections.Counter()
    # Call tree per step, root first: {name: [weight, children]}.
    trees = collections.defaultdict(dict)
    for row, seen in rows(export(trace, "time-profile")):
        # A trace of every process (perf_trace.sh) keeps only Agate's.
        process = row.get("process")
        if process is not None and "Agate" not in text(process):
            continue
        if not text(row.get("thread")).startswith("Main Thread"):
            continue
        time = number(row.get("time"))
        weight = number(row.get("weight")) or 1_000_000
        step = next((kind for start, end, kind in intervals if start <= time <= end), "vault open and rest")
        backtrace = row.get("stack") or row.get("backtrace")
        frames = [seen.get(f.attrib["ref"], f) if "ref" in f.attrib else f
                  for f in backtrace.iter("frame")] if backtrace is not None else []
        if not frames:
            continue
        totals[step] += weight
        self_time[step][frames[0].attrib.get("name", "?")] += weight
        level = trees[step]
        for frame in reversed(frames):
            node = level.setdefault(frame.attrib.get("name", "?"), [0, {}])
            node[0] += weight
            level = node[1]
        # Our own code, inclusive: each function once per sample.
        names = set()
        for frame in frames:
            binary = frame.find("binary")
            if binary is not None and "ref" in binary.attrib:
                binary = seen.get(binary.attrib["ref"], binary)
            name = frame.attrib.get("name", "?")
            if binary is not None and binary.attrib.get("name") in ("Agate", "AgateMobile") and name not in SKIP \
                    and "BenchmarkMode" not in name and "RunLoopClock" not in name \
                    and "ScriptedRun" not in name and "Vaults.start" not in name and "VaultWindowRoot.body" not in name:
                names.add(name)
        for name in names:
            app_time[step][name] += weight

    print(f"# Trace summary: {trace}\n")
    print(f"{len(intervals)} benchmark steps found in the signposts. Main thread only, times in ms.\n")
    for step, total in totals.most_common():
        print(f"## {step}: {total / 1e6:.0f} ms on the main thread\n")
        print("Agate's own functions, time spent in them and what they called:\n")
        print("| ms | % | Function |\n|---|---|---|")
        for name, weight in app_time[step].most_common(TOP):
            print(f"| {weight / 1e6:.0f} | {100 * weight / total:.0f} | `{name[:160]}` |")
        print("\nWhere the time is spent itself (any library):\n")
        print("| ms | % | Function |\n|---|---|---|")
        for name, weight in self_time[step].most_common(TOP):
            print(f"| {weight / 1e6:.0f} | {100 * weight / total:.0f} | `{name[:160]}` |")
        print("\nCall tree, any library (branches over 8% of the step; a frame whose one heavy "
              "child holds nearly all its time is folded into it):\n\n```")
        print_path(trees[step], total)
        print("```\n")


def print_path(level, total, depth=0, budget=None):
    """The call tree, keeping branches over 8% of the step: each branch is
    followed down, so the work after a key (layout, drawing) shows as well
    as the key itself. A frame whose one heavy child carries nearly all of
    its time is folded, so a long chain of wrappers does not use up the
    lines before the other branches are shown."""
    budget = budget if budget is not None else [90]
    for name, (weight, sub) in sorted(level.items(), key=lambda item: -item[1][0]):
        share = weight / total
        if share < 0.08 or budget[0] <= 0:
            break
        folded = 0
        # Follow a chain of frames with one heavy child holding ~all the time.
        while True:
            heavy = [(n, c) for n, c in sub.items() if c[0] / total >= 0.08]
            if len(heavy) != 1 or heavy[0][1][0] < 0.97 * weight or not heavy[0][1][1]:
                break
            name, (weight, sub) = heavy[0][0], heavy[0][1]
            folded += 1
        note = f"  ({folded} frames folded above)" if folded else ""
        print(f"{'  ' * depth}{100 * weight / total:5.1f}% {weight / 1e6:7.0f} ms  {name[:140]}{note}")
        budget[0] -= 1
        print_path(sub, total, depth + 1, budget)

if __name__ == "__main__":
    main()
