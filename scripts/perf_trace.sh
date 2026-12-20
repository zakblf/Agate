#!/bin/bash
# Records some benchmark steps of a Release build in Instruments (Time
# Profiler + signposts) and sums the trace up as text, to see where one
# kind of step spends its time.
#
#   scripts/perf_trace.sh APP STEPS [OUT] [NOTES]
#
# APP is a build with the benchmark (build/perf/... or build/perf-compare/
# build-B/...), STEPS is AGATE_BENCHMARK_STEPS such as long-note,type.
# AGATE_BENCHMARK_KEYS and the other settings pass through. OUT is
# build/perf-trace by default. Leave the Mac alone while it runs: a window
# that is not in front times nothing. AGATE_TRACE_SECONDS (90) is how long
# Instruments records: every process, stopped by its own clock, since
# attaching to the app left xctrace stuck on "Stopping recording" once the
# app quit.
set -euo pipefail
cd "$(dirname "$0")/.."
app="$1" steps="$2" out="${3:-build/perf-trace}" notes="${4:-5000}"
vault="${TMPDIR:-/tmp}/AgateBench-$notes"
mkdir -p "$out"
[ -d "$vault" ] || python3 scripts/make_bench_vault.py "$vault" "$notes"
python3 - "$vault" <<'PY'
import sys, importlib.util
spec = importlib.util.spec_from_file_location("v", "scripts/make_bench_vault.py")
v = importlib.util.module_from_spec(spec); spec.loader.exec_module(v)
open(sys.argv[1] + "/Base 1/Long note.md", "w").write(v.long_note())
PY
rm -rf "$out/run.trace"
# xctrace --launch can start the installed Agate: start the build and attach.
AGATE_BENCHMARK_VAULT="$vault" AGATE_BENCHMARK_STEPS="$steps" AGATE_BENCHMARK_LABEL=Trace AGATE_BENCHMARK_BUDGET=300 \
  perl -e 'alarm shift; exec @ARGV' 360 "$app/Contents/MacOS/Agate" -ApplePersistenceIgnoreState YES \
  > "$out/app.log" 2>&1 &
pid=$!
perl -e 'alarm shift; exec @ARGV' $(( ${AGATE_TRACE_SECONDS:-90} + 120 )) \
  xcrun xctrace record --template 'Time Profiler' --instrument 'os_signpost' --output "$out/run.trace" \
  --all-processes --time-limit "${AGATE_TRACE_SECONDS:-90}s" > "$out/xctrace.log" 2>&1 \
  || echo "xctrace reported a failure or was stopped, see $out/xctrace.log"
wait "$pid" || echo "the run reported a failure, see $out/app.log"
grep "BENCH-LOG" "$out/app.log" | tail -5
python3 scripts/perf_trace_summary.py "$out/run.trace" > "$out/summary.md"
echo "Summary: $out/summary.md"
