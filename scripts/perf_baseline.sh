#!/bin/bash
# Measures the Mac app the way docs/perf/README.md describes: a Release
# build with the benchmark in it, a vault of NOTES notes, RUNS runs of the
# benchmark, then one more run recorded by Instruments (Time Profiler) and
# summed up as text. Everything lands in OUT, to be committed (the .trace
# itself stays out of git).
#
#   scripts/perf_baseline.sh [OUT] [NOTES] [RUNS]
#
# OUT is docs/perf/runs/<today> by default, NOTES 5000, RUNS 5. Keep the
# Mac awake, plugged in and otherwise idle: the window must stay in front
# for the typing steps.
set -euo pipefail
cd "$(dirname "$0")/.."
out="${1:-docs/perf/runs/$(date +%F)}"
notes="${2:-5000}"
runs="${3:-5}"
vault="${TMPDIR:-/tmp}/AgateBench-$notes"
app="build/perf/Build/Products/Release/Agate.app"
mkdir -p "$out"

echo "== Build (Release, SCRIPTED_RUNS)"
xcodegen generate >/dev/null
xcodebuild build -project Agate.xcodeproj -scheme Agate -configuration Release \
  -destination "platform=macOS" -derivedDataPath build/perf -skipPackagePluginValidation \
  'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) SCRIPTED_RUNS' \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" -quiet
du -sh "$app" | tee "$out/app-size.txt"

if [ ! -d "$vault" ]; then
  echo "== Vault of $notes notes"
  python3 scripts/make_bench_vault.py "$vault" "$notes"
fi
# What an earlier run typed in the long note is undone by a fresh copy.
python3 - "$vault" <<'PY'
import sys, importlib.util
spec = importlib.util.spec_from_file_location("v", "scripts/make_bench_vault.py")
v = importlib.util.module_from_spec(spec); spec.loader.exec_module(v)
open(sys.argv[1] + "/Base 1/Long note.md", "w").write(v.long_note())
PY

{
  echo "Commit $(git rev-parse --short HEAD), $(sw_vers -productName) $(sw_vers -productVersion),"
  echo "$(sysctl -n machdep.cpu.brand_string), $(( $(sysctl -n hw.memsize) / 1073741824 )) GB,"
  echo "$notes notes, $runs runs, $(date '+%F %H:%M')."
} > "$out/machine.txt"

for i in $(seq 1 "$runs"); do
  echo "== Run $i of $runs"
  AGATE_BENCHMARK_METRICS="$out/run-$i.json" AGATE_BENCHMARK_BUDGET=300 \
    scripts/time_clicks.sh "Run $i" "$app" "$vault" > "$out/run-$i.log" 2>&1 || echo "run $i reported a failure, see run-$i.log"
  python3 - "$vault" <<'PY'
import sys, importlib.util
spec = importlib.util.spec_from_file_location("v", "scripts/make_bench_vault.py")
v = importlib.util.module_from_spec(spec); spec.loader.exec_module(v)
open(sys.argv[1] + "/Base 1/Long note.md", "w").write(v.long_note())
PY
done

echo "== Run under Instruments (Time Profiler + signposts)"
rm -rf "$out/run.trace"
# xctrace --launch opens the app by its bundle id, which can start the
# installed Agate instead of this build: start the build here and attach.
AGATE_BENCHMARK_VAULT="$vault" AGATE_BENCHMARK_LABEL=Trace AGATE_BENCHMARK_BUDGET=300 \
  perl -e 'alarm shift; exec @ARGV' 360 "$app/Contents/MacOS/Agate" -ApplePersistenceIgnoreState YES \
  > "$out/trace-app.log" 2>&1 &
pid=$!
xcrun xctrace record --template 'Time Profiler' --instrument 'os_signpost' --output "$out/run.trace" \
  --attach "$pid" > "$out/trace.log" 2>&1 || echo "xctrace reported a failure, see trace.log"
wait "$pid" || echo "the traced run reported a failure, see trace-app.log"

echo "== Summaries"
{
  echo "# Baseline $(date +%F)"
  echo
  cat "$out/machine.txt"
  echo
  python3 scripts/perf_aggregate.py "$out"/run-*.json
} > "$out/README.md"
python3 scripts/perf_trace_summary.py "$out/run.trace" > "$out/trace-summary.md" || echo "trace summary failed"
cat "$out/README.md"
