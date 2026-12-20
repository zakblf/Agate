#!/usr/bin/env python3
"""Gathers the metrics of several benchmark runs (AGATE_BENCHMARK_METRICS)
into one Markdown table: for each step, the median over the runs of its
median and its 95th percentile, next to the budgets of docs/perf/README.md.

    python3 scripts/perf_aggregate.py run-1.json run-2.json ... > baseline.md
"""
import json
import statistics
import sys

# Mac budgets, in ms, for the first frame at the 95th percentile.
BUDGETS = {"base": 50, "view": 50, "scroll": 16, "scroll-smooth": 16, "note": 50, "open-note": 50, "next-note": 50,
           "long-note": 100, "type": 8, "note-scroll": 16, "search": 50, "home": 50, "back-base": 50, "back-view": 50}


def main():
    runs = [json.load(open(path)) for path in sys.argv[1:]]
    if not runs:
        sys.exit(__doc__)
    med = lambda values: statistics.median(values) if values else 0
    print(f"{len(runs)} runs. Times are the median over the runs.\n")
    print(f"- Launch to an empty window: {med([r['launch'] for r in runs]):.0f} ms")
    print(f"- Launch to the vault open and quiet: {med([r['vaultOpen'] for r in runs]):.0f} ms (budget 500 ms)")
    print(f"- At rest: main thread busy {med([r['idleMainThread'] for r in runs]):.1f}%, "
          f"process CPU {med([r['idleCPU'] for r in runs]):.1f}% of a core (budget ~0%)")
    moments = {}
    for r in runs:
        for m in r["memory"]:
            moments.setdefault(m["moment"], []).append(m["footprint"])
    for moment, values in moments.items():
        print(f"- Memory at {moment}: {med(values):.0f} MB")
    print("\n| Step | Count | Median | 95th percentile | Worst | Budget (95th) | |")
    print("|---|---|---|---|---|---|---|")
    titles = []
    for r in runs:
        for s in r["steps"]:
            if s["title"] not in titles:
                titles.append(s["title"])
    for title in titles:
        steps = [s for r in runs for s in r["steps"] if s["title"] == title]
        key = steps[0]["key"]
        p95 = med([s["p95"] for s in steps])
        budget = BUDGETS.get(key)
        flag = "" if budget is None else ("ok" if p95 <= budget else f"x{p95 / budget:.1f}")
        print(f"| {title} | {steps[0]['count']} | {med([s['median'] for s in steps]):.1f} ms | {p95:.1f} ms | "
              f"{max(s['worst'] for s in steps):.1f} ms | {'' if budget is None else f'{budget} ms'} | {flag} |")


if __name__ == "__main__":
    main()
