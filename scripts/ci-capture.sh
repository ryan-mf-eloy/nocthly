#!/bin/bash
# Launches the app on the runner and captures what is really on screen: every screen, the motion, and that
# nothing shows when hiding is on.
set -uo pipefail
cd "$(dirname "$0")/.."
bin=build/DerivedData/Build/Products/Release/Nocthly.app/Contents/MacOS/Nocthly
[ -x "$bin" ] || { echo "app not built"; exit 1; }
screens=artifacts/screens
mkdir -p "$screens" artifacts/logs build
failures=0
fail() { echo "FAILED: $1"; failures=$((failures + 1)); }

# Runner images disable motion and transparency; users have them on.
defaults write com.apple.universalaccess reduceMotion -bool false 2>/dev/null || true
defaults write com.apple.universalaccess reduceTransparency -bool false 2>/dev/null || true

swiftc -O scripts/ci-screen.swift -o build/ci-screen || exit 1
# Stills as sharp as on a real Mac.
build/ci-screen scale 2
build/ci-screen backdrop & backdrop=$!
trap 'kill "$backdrop" 2>/dev/null' EXIT
sleep 2
screencapture -x "$screens/backdrop.png"

# One screen after the other, with sample data.
log=artifacts/logs/tour.log
"$bin" --tour --fake-notch --visible-to-capture 2> "$log" & pid=$!
sleep 1.2
screencapture -x "$screens/00-greeting.png"
sleep 3
screencapture -x "$screens/00-disguised.png"
[ "$(build/ci-screen compare "$screens/backdrop.png" "$screens/00-disguised.png")" -gt 1000 ] || fail "the notch is not visible in a capture that should show it"
index=0
while kill -0 "$pid" 2>/dev/null; do
  index=$((index + 1))
  kill -USR1 "$pid"
  sleep 1.6
  name=$(sed -n "${index}s/^tour //p" <(grep '^tour ' "$log"))
  [ -n "$name" ] || { fail "step $index did not answer"; break; }
  screencapture -x "$screens/$(printf %02d "$index")-$name.png"
  [ "$name" = end ] && break
  [ "$index" -gt 40 ] && break
done
kill -0 "$pid" 2>/dev/null || fail "the app closed during the tour"
kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null

# Hidden, as it ships. The panel is open and the capture has to be the same as without the app.
"$bin" --tour --fake-notch 2> artifacts/logs/hidden.log & pid=$!
sleep 3; kill -USR1 "$pid"; sleep 1.6
screencapture -x "$screens/hidden.png"
grep -q '^tour home' artifacts/logs/hidden.log || fail "the panel did not open for the hiding check"
difference=$(build/ci-screen compare "$screens/backdrop.png" "$screens/hidden.png")
echo "pixels that differ with the hidden panel open: $difference"
[ "$difference" -eq 0 ] || fail "the hidden panel shows in a screen capture"
# Where the time goes from one screen to the next, for whoever looks into a late frame.
# As root: the hardened runtime closes the app to other programs of the same person.
sudo -n sample "$pid" 8 1 -mayDie -file artifacts/logs/screens-sample.txt >/dev/null 2>&1 & sampler=$!
for _ in $(seq 1 12); do kill -USR1 "$pid" 2>/dev/null; sleep 0.65; done
wait "$sampler"
kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null

# The motion, at the speed people see it. Fewer pixels, so the video keeps up on a machine without a real GPU.
kill "$backdrop" 2>/dev/null
build/ci-screen scale 1
build/ci-screen backdrop & backdrop=$!
sleep 1
"$bin" --tour --fake-notch --visible-to-capture 2>> "$log" & pid=$!
# From the launch on: the greeting and the first opening are in the video.
(sleep 4.5; for _ in $(seq 1 12); do kill -USR1 "$pid"; sleep 0.9; done) &
screencapture -v -V 16 "$screens/motion.mov" 2>&1 | tail -1
kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null

# The real app, not the demo: it starts, measures itself and quits.
NOCTHLY_PERF=1 "$bin" > artifacts/logs/perf.json 2> artifacts/logs/real.log & pid=$!
for _ in $(seq 1 100); do kill -0 "$pid" 2>/dev/null || break; sleep 1; done
if kill -0 "$pid" 2>/dev/null; then fail "the app did not quit"; kill -9 "$pid"; fi
wait "$pid"; code=$?
[ "$code" -eq 0 ] || fail "the app ended with $code"
cat artifacts/logs/perf.json
# Generous limits, for a virtual Mac shared with other jobs: they catch a regression, not a slow minute.
python3 - artifacts/logs/perf.json <<'PYTHON' || fail "the measurements are missing or far outside the limits"
import json, statistics, sys

report = json.load(open(sys.argv[1]))
measured = [
    ("median opening, ms", statistics.median(report["openingMilliseconds"]), 150),
    ("idle CPU, %", report["idleCPUPercent"], 1),
    ("idle memory, MB", report["idleMemoryMegabytes"], 150),
]
for name, value, limit in measured:
    print(f"{name}: {value:.2f} (limit {limit}){'' if value <= limit else '  TOO HIGH'}")
sys.exit(any(not value <= limit for _, value, limit in measured))
PYTHON

# What it costs at rest with what is copied kept and with music playing. Only numbers for now: they fail nothing.
settings=~/Library/Application\ Support/Nocthly/settings.json
player_app=$PWD/build/MediaTestPlayer.app
rest() { # rest <name> <keeps what is copied: true or false> <plays music: true or false>
  mkdir -p "$(dirname "$settings")"
  printf '{"general":{"didOnboard":true},"clipboard":{"isEnabled":%s}}' "$2" > "$settings"
  if $3; then
    [ -d "$player_app" ] || { echo "$1: no test player"; return; }
    open -n -g "$player_app" || return
  fi
  NOCTHLY_PERF=rest "$bin" > "artifacts/logs/perf-$1.json" 2> "artifacts/logs/rest-$1.log" & pid=$!
  # The player is read by a program of its own, whose cost is not in what the app measures.
  sleep 28; helper=$(pgrep -P "$pid" -f mediaremote-adapter.pl | head -1)
  before=$(ps -o time= -p "${helper:-0}" 2>/dev/null); sleep 25; after=$(ps -o time= -p "${helper:-0}" 2>/dev/null)
  for _ in $(seq 1 60); do kill -0 "$pid" 2>/dev/null || break; sleep 1; done
  kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
  $3 && pkill -f "^$player_app/"
  python3 - "$1" "artifacts/logs/perf-$1.json" "$before" "$after" <<'PYTHON' || true
import json, sys

def seconds(text):
    total = 0.0
    for part in text.strip().split(":"):
        total = total * 60 + float(part)
    return total

name, path, before, after = sys.argv[1:]
report = json.load(open(path))
helper = f", its reader {(seconds(after) - seconds(before)) / 25 * 100:.2f}%" if before.strip() and after.strip() else ""
print(f"::notice title=At rest, {name}::CPU {report['idleCPUPercent']:.2f}%{helper}, memory {report['idleMemoryMegabytes']:.0f} MB")
PYTHON
}
# It writes over the settings, so never on the Mac of a person.
if [ "${CI:-}" = true ]; then
  rest nothing false false; rest clipboard true false; rest music false true; rest both true true
  rm -f "$settings"
fi

cat "$log" artifacts/logs/hidden.log artifacts/logs/real.log artifacts/logs/rest-*.log | grep -v '^tour' | sort | uniq -c | sort -rn | head -40
ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -i nocthly && { cp ~/Library/Logs/DiagnosticReports/*octhly* artifacts/logs/; fail "crash report"; }
exit "$((failures > 0))"
