#!/bin/bash
# Times clicks in a build of Agate: it opens a vault, clicks every base and
# view, and prints how long each took (see App/Agate/BenchmarkMode.swift).
#
#   scripts/time_clicks.sh LABEL APP VAULT [LIMITS]
#
# APP is a debug build, or a release build made with
# `xcodebuild -configuration Release 'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) SCRIPTED_RUNS'`
# (without `$(inherited)` the packages lose their own conditions): the app
# people get has no benchmark in it.
#
# The summary goes to $GITHUB_STEP_SUMMARY when it is set. Exits 1 when the
# run fails or a median is over its limit.
label="$1" app="$2" vault="$3" limits="${4:-}"
log="$(mktemp)"
summary="$(mktemp)"
status=0
# A run that hangs is stopped after four minutes. Windows saved by an
# earlier run are ignored: one left hidden would never start the run.
AGATE_BENCHMARK_LABEL="$label" AGATE_BENCHMARK_VAULT="$vault" AGATE_BENCHMARK_LIMITS="$limits" \
AGATE_BENCHMARK_SUMMARY="$summary" \
  perl -e 'alarm shift; exec @ARGV' 240 "$app/Contents/MacOS/Agate" -ApplePersistenceIgnoreState YES \
  > "$log" 2>&1 || status=1
grep "BENCH" "$log" || tail -50 "$log"
if [ -s "$summary" ]; then
  cat "$summary"
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then cat "$summary" >> "$GITHUB_STEP_SUMMARY"; fi
fi
rm -f "$log" "$summary"
exit $status
