#!/bin/bash
# Times the iPhone app's work in the simulator: it opens a vault twice,
# reads every base, works out every view, opens notes and comes back to
# the app, and prints how long each took and the memory it used (see
# App/AgateMobile/BenchmarkMode.swift).
#
#   scripts/time_iphone.sh LABEL APP VAULT [DEVICE]
#
# APP is a simulator build of AgateMobile, debug or release made with
# `xcodebuild -configuration Release 'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) SCRIPTED_RUNS'`.
# DEVICE is a simulator's name or id, the booted one by default. The
# vault is read where it is on the Mac: the simulator sees the Mac's disk.
#
# The summary goes to $GITHUB_STEP_SUMMARY when it is set. Exits 1 when the
# run fails.
label="$1" app="$2" vault="$3" device="${4:-booted}"
bundle="com.zakblf.agate.ios"
log="$(mktemp)"
summary="$(mktemp)"
status=0
if [ "$device" != "booted" ]; then xcrun simctl boot "$device" 2>/dev/null; fi
xcrun simctl terminate "$device" "$bundle" 2>/dev/null
xcrun simctl install "$device" "$app" || exit 1
# A run that hangs is stopped after four minutes.
SIMCTL_CHILD_AGATE_BENCHMARK_LABEL="$label" SIMCTL_CHILD_AGATE_BENCHMARK_VAULT="$vault" \
SIMCTL_CHILD_AGATE_BENCHMARK_SUMMARY="$summary" \
  perl -e 'alarm shift; exec @ARGV' 240 xcrun simctl launch --console-pty --terminate-running-process "$device" "$bundle" \
  > "$log" 2>&1 || status=1
grep "BENCH" "$log" || tail -50 "$log"
if [ -s "$summary" ]; then
  cat "$summary"
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then cat "$summary" >> "$GITHUB_STEP_SUMMARY"; fi
else
  # The simulator may not write outside its container: the table is in the log too.
  table="$(sed -n '/^### /,$p' "$log" | grep -v "^BENCH" | tr -d '\r')"
  if [ -n "$table" ]; then
    echo "$table"
    if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then echo "$table" >> "$GITHUB_STEP_SUMMARY"; fi
  else
    status=1
  fi
fi
rm -f "$log" "$summary"
exit $status
