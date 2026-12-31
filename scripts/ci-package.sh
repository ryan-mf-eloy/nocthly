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
swift test --package-path Packages/NocthlyKit --skip-build 2>&1 | tee artifacts/logs/tests.log | grep -vE '^◇|✔ Test [^r]' | tail -80
tests=${PIPESTATUS[0]}
bin=$(swift build --package-path Packages/NocthlyKit --show-bin-path)
mkdir -p build && swiftc -O scripts/ci-screen.swift -o build/ci-screen && build/ci-screen scale 2
NOCTHLY_SNAPSHOTS_ON_SCREEN=1 "$bin/nocthly-snapshots" artifacts/snapshots 2>&1 | grep -vE '^rendered' | tail -20
snapshots=${PIPESTATUS[0]}
[ "$tests" -eq 0 ] && [ "$snapshots" -eq 0 ]
