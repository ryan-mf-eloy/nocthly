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

# Hidden, as it ships. The capture has to be the same as without the app: first with the notch closed and, over it, the area
# that notices two fingers, which nobody sees either way, so its window is asked too. Then with the panel open.
"$bin" --tour --fake-notch 2> artifacts/logs/hidden.log & pid=$!
sleep 4.5
# The app checks its own hiding when it starts, with a small window that has to be seen (level 1001). A slow machine is still
# at it now. If that window stays, the checks below fail.
for _ in $(seq 1 20); do
  windows=$(build/ci-screen windows "$pid" 28 || true)
  grep -q 'level 1001,' <<< "$windows" || break
  sleep 0.5
done
screencapture -x "$screens/hidden-closed.png"
difference=$(build/ci-screen compare "$screens/backdrop.png" "$screens/hidden-closed.png")
echo "pixels that differ with the hidden notch closed: $difference"
[ "$difference" -eq 0 ] || fail "the hidden notch shows in a screen capture"
build/ci-screen windows "$pid" 28 || fail "a capture may show a window of the app, or the area over the notch is missing"
kill -USR1 "$pid"; sleep 1.6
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

# Two fingers down over the notch, sent as a trackpad sends them: once with a camera housing, where a window takes them, and
# once without, where the app only watches. They need a runner that may send events, so for now they warn and fail nothing.
switches() { top -l 1 -pid "$pid" -stats csw 2>/dev/null | tail -1 | tr -dc 0-9; }
pull() { # pull <name> [<argument of the app>]
  "$bin" --demo --visible-to-capture ${2:+"$2"} 2>> "$log" & pid=$!
  sleep 4.5
  if [ -n "${2:-}" ] && build/ci-screen wander 1; then
    # Once the pointer is there, moving it must not wake the app.
    sleep 1; first=$(switches); sleep 6; second=$(switches); build/ci-screen wander 6; third=$(switches)
    still=$(((second - first) / 6)) moving=$(((third - second) / 6))
    echo "times the app wakes per second with the pointer still over the notch: $still, and moving: $moving"
    [ "$((moving - still))" -lt 40 ] || echo "::warning title=Notch::The app wakes when the pointer moves over the notch: $still times per second still, $moving moving."
  fi
  build/ci-screen pull 90 1.5 & fingers=$!
  sleep 1.2; screencapture -x "$screens/pull-$1-held.png"
  wait "$fingers"; code=$?
  sleep 1.2; screencapture -x "$screens/pull-$1-open.png"
  kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
  held=$(build/ci-screen compare "$screens/backdrop.png" "$screens/pull-$1-held.png")
  open=$(build/ci-screen compare "$screens/backdrop.png" "$screens/pull-$1-open.png")
  echo "pixels that differ with the $1 pulled: $held, and once the fingers left: $open"
  if [ "$code" -ne 0 ] || [ "$held" -lt 20000 ] || [ "$open" -lt 300000 ]; then
    echo "::warning title=Two fingers down ($1)::The panel did not come down with the fingers ($held pixels) or did not open ($open). See pull-$1-*.png."
  fi
}
pull notch --fake-notch
pull pill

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
within_limits() { # within_limits <report> <how two fingers over the closed notch were noticed: scrolling or area>
  python3 - "$1" "$2" <<'PYTHON'
import json, statistics, sys

report = json.load(open(sys.argv[1]))
measured = [
    ("idle CPU, %", report["idleCPUPercent"], 1),
    ("idle memory, MB", report["idleMemoryMegabytes"], 150),
]
if report["openingMilliseconds"]:
    measured.insert(0, ("median opening, ms", statistics.median(report["openingMilliseconds"]), 150))
for name, value, limit in measured:
    print(f"{name}: {value:.2f} (limit {limit}){'' if value <= limit else '  TOO HIGH'}")
# At rest with the gesture off would prove nothing about it.
watched = report["pullWatch"] == [sys.argv[2]]
print(f"two fingers over the notch: {report['pullWatch']}{'' if watched else '  NOT ' + sys.argv[2]}")
sys.exit(not watched or any(not value <= limit for _, value, limit in measured))
PYTHON
}
within_limits artifacts/logs/perf.json scrolling || fail "the measurements are missing or far outside the limits"

# What it costs at rest with what is copied kept and with music playing. Only numbers for now: they fail nothing.
settings=~/Library/Application\ Support/Nocthly/settings.json
player_app=$PWD/build/MediaTestPlayer.app
rest() { # rest <name> <keeps what is copied: true or false> <plays music: true or false> [<argument of the app>]
  mkdir -p "$(dirname "$settings")"
  printf '{"general":{"didOnboard":true},"clipboard":{"isEnabled":%s}}' "$2" > "$settings"
  if $3; then
    [ -d "$player_app" ] || { echo "$1: no test player"; return; }
    open -n -g "$player_app" || return
  fi
  NOCTHLY_PERF=rest "$bin" ${4:+"$4"} > "artifacts/logs/perf-$1.json" 2> "artifacts/logs/rest-$1.log" & pid=$!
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
  # On a Mac with a notch a window over it takes the place of the look at what is scrolled.
  rest notch false false --fake-notch
  within_limits artifacts/logs/perf-notch.json area || fail "the closed notch costs too much with the area that notices two fingers"
  rm -f "$settings"
fi

cat "$log" artifacts/logs/hidden.log artifacts/logs/real.log artifacts/logs/rest-*.log | grep -v '^tour' | sort | uniq -c | sort -rn | head -40
ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -i nocthly && { cp ~/Library/Logs/DiagnosticReports/*octhly* artifacts/logs/; fail "crash report"; }
exit "$((failures > 0))"
