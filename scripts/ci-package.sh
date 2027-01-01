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
# What stops answering would hold the job until its limit. After some seconds, write down what it was doing and end it.
watch() {
  (
    sleep "$2"
    for pid in $(pgrep -f "$1"); do
      echo "::error::$3 stopped answering. See logs/hang-$pid.txt"
      sample "$pid" 5 -file "artifacts/logs/hang-$pid.txt" >/dev/null 2>&1
      kill -9 "$pid"
    done
  ) &
  watchdog=$!
}
# Waiting for it here keeps bash from printing all of it, with its "stopped answering", when nothing did.
unwatch() { pkill -P "$watchdog" 2>/dev/null; kill "$watchdog" 2>/dev/null; wait "$watchdog" 2>/dev/null; }
watch 'swiftpm-testing-helper|swiftpm-xctest-helper|PackageTests' 600 "The tests"
# All at once, thousands of tests wait for the same main thread, and the ones with a time limit fail for no fault of their own.
export SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH=16
swift test --package-path Packages/NocthlyKit --skip-build 2>&1 | tee artifacts/logs/tests.log | grep -vE '^◇|✔ Test [^r]' | tail -80
tests=${PIPESTATUS[0]}
unwatch
# Thousands of lines ago, so the end above does not say which.
if [ "$tests" -ne 0 ]; then echo "::group::Failed tests"; grep -a '✘' artifacts/logs/tests.log | head -100; echo "::endgroup::"; fi
bin=$(swift build --package-path Packages/NocthlyKit --show-bin-path)
# How long a voice takes to become text. Only to be read: this Mac may have no model or no voice, which says nothing about the app.
echo "::group::From the voice to the text"
"$bin/nocthly-hear" </dev/null 2>&1 | tee artifacts/logs/hearing.log
echo "::endgroup::"
echo "::group::The Keychain and another version"
scripts/ci-keychain.sh "$bin/nocthly-keys" 2>&1 | tee artifacts/logs/keychain.log
keychain=${PIPESTATUS[0]}
echo "::endgroup::"
mkdir -p build && swiftc -O scripts/ci-screen.swift -o build/ci-screen && build/ci-screen scale 2
watch 'nocthly-snapshots' 900 "Drawing the screens"
NOCTHLY_SNAPSHOTS_ON_SCREEN=1 "$bin/nocthly-snapshots" artifacts/snapshots 2>&1 | tee artifacts/logs/snapshots.log | grep -vE '^rendered' | tail -20
snapshots=${PIPESTATUS[0]}
unwatch
# The pictures of the README, at twice the density. scripts/readme-shots.mjs dresses them.
scenes=$(node scripts/readme-shots.mjs --scenes </dev/null)
watch 'nocthly-snapshots' 300 "Drawing the pictures of the README"
NOCTHLY_SNAPSHOTS_SCALE=2 "$bin/nocthly-snapshots" artifacts/readme "$scenes" 2>&1 | tee artifacts/logs/readme.log | grep -vE '^rendered' | tail -20
unwatch
[ "$tests" -eq 0 ] && [ "$snapshots" -eq 0 ] && [ "$keychain" -eq 0 ]
