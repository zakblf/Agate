#!/bin/bash
# Times two commits of the Mac app against each other, for a PR's
# before/after table: both are built in Release with the benchmark, then
# run in turns (A, B, A, B…) so the Mac's warmth weighs on both alike.
#
#   scripts/perf_compare.sh BEFORE AFTER [STEPS] [RUNS] [NOTES]
#
# BEFORE and AFTER are commits or branches. STEPS is AGATE_BENCHMARK_STEPS
# (all steps when empty), RUNS 3 each, NOTES 5000. Prints a Markdown table
# of both, written also to build/perf-compare/compare.md.
set -euo pipefail
cd "$(dirname "$0")/.."
before="$1" after="$2" steps="${3:-}" runs="${4:-3}" notes="${5:-5000}"
root="$PWD"
work="build/perf-compare"
vault="${TMPDIR:-/tmp}/AgateBench-$notes"
mkdir -p "$work"
[ -d "$vault" ] || python3 scripts/make_bench_vault.py "$vault" "$notes"

build() {
  local name="$1" commit="$2" tree="$work/src-$1"
  rm -rf "$tree"
  git worktree remove --force "$tree" 2>/dev/null || true
  git worktree add --detach "$tree" "$commit" >/dev/null
  (cd "$tree" && xcodegen generate >/dev/null && xcodebuild build -project Agate.xcodeproj -scheme Agate \
    -configuration Release -destination "platform=macOS" -derivedDataPath "$root/$work/build-$name" \
    -skipPackagePluginValidation 'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) SCRIPTED_RUNS' \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" -quiet)
  git worktree remove --force "$tree"
}
reset_long_note() {
  python3 - "$vault" <<'PY'
import sys, importlib.util
spec = importlib.util.spec_from_file_location("v", "scripts/make_bench_vault.py")
v = importlib.util.module_from_spec(spec); spec.loader.exec_module(v)
open(sys.argv[1] + "/Base 1/Long note.md", "w").write(v.long_note())
PY
}

echo "== Build $before and $after"
build A "$before"
build B "$after"
rm -f "$work"/A-*.json "$work"/B-*.json
for i in $(seq 1 "$runs"); do
  for name in A B; do
    echo "== Run $i, $name"
    reset_long_note
    AGATE_BENCHMARK_STEPS="$steps" AGATE_BENCHMARK_METRICS="$work/$name-$i.json" AGATE_BENCHMARK_BUDGET=300 \
      scripts/time_clicks.sh "$name $i" "$work/build-$name/Build/Products/Release/Agate.app" "$vault" \
      > "$work/$name-$i.log" 2>&1 || echo "run $i $name reported a failure, see $work/$name-$i.log"
  done
done
reset_long_note
{
  echo "## Before: $before ($(git rev-parse --short "$before"))"
  echo
  python3 scripts/perf_aggregate.py "$work"/A-*.json
  echo
  echo "## After: $after ($(git rev-parse --short "$after"))"
  echo
  python3 scripts/perf_aggregate.py "$work"/B-*.json
} | tee "$work/compare.md"
