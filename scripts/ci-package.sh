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
swift test --package-path Packages/NocthlyKit --skip-build 2>&1 | tee artifacts/logs/tests.log | tail -60
exit "${PIPESTATUS[0]}"
