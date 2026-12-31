#!/bin/bash
# Builds every module and runs the tests, keeping all compiler errors in one run.
set -uo pipefail
cd "$(dirname "$0")/.."
mkdir -p artifacts/logs
log=artifacts/logs/package.log
swift build --package-path Packages/NocthlyKit --build-tests -Xswiftc -continue-building-after-errors 2>&1 | tee "$log" | grep -E 'error:|warning: unre|Compiling|Build complete' | grep -vE '^\[.*Compiling' 
status=${PIPESTATUS[0]}
if [ "$status" -ne 0 ]; then
  echo "::group::Errors"; grep -E 'error:' "$log" | sort -u | head -200; echo "::endgroup::"
  exit "$status"
fi
# Tests that stop answering would hold the job until its limit. After 10 minutes, write down what they were doing and end them.
(
  sleep 600
  for pid in $(pgrep -f 'swiftpm-testing-helper|swiftpm-xctest-helper|PackageTests'); do
    echo "::error::The tests stopped answering. See logs/hang-$pid.txt"
    sample "$pid" 5 -file "artifacts/logs/hang-$pid.txt" >/dev/null 2>&1
    kill -9 "$pid"
  done
) &
watchdog=$!
# All at once, thousands of tests wait for the same main thread, and the ones with a time limit fail for no fault of their own.
export SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH=16
swift test --package-path Packages/NocthlyKit --skip-build 2>&1 | tee artifacts/logs/tests.log | grep -vE '^◇|✔ Test [^r]' | tail -80
tests=${PIPESTATUS[0]}
pkill -P "$watchdog" 2>/dev/null; kill "$watchdog" 2>/dev/null
bin=$(swift build --package-path Packages/NocthlyKit --show-bin-path)
mkdir -p build && swiftc -O scripts/ci-screen.swift -o build/ci-screen && build/ci-screen scale 2
NOCTHLY_SNAPSHOTS_ON_SCREEN=1 "$bin/nocthly-snapshots" artifacts/snapshots 2>&1 | grep -vE '^rendered' | tail -20
snapshots=${PIPESTATUS[0]}
# The pictures of the README, at twice the density. scripts/readme-shots.mjs dresses them.
NOCTHLY_SNAPSHOTS_SCALE=2 "$bin/nocthly-snapshots" artifacts/readme "$(node scripts/readme-shots.mjs --scenes)" 2>&1 | grep -vE '^rendered' | tail -20
[ "$tests" -eq 0 ] && [ "$snapshots" -eq 0 ]
