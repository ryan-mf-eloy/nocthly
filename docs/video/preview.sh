#!/bin/bash
# preview.sh <pt|en> <folder of render.mjs> <file.webp>: the best moments, without sound, for the README.
set -euo pipefail
cuts=(3.5:6.3 7.3:8.7 11.7:14.1 21.7:24 26.2:27.4 31:33.2 36.4:38 40.6:43.4 46.6:49.4 51.3:54.2 63:65 74.4:77)
f=""; n=0
for c in "${cuts[@]}"; do f+="[0:v]trim=${c%:*}:${c#*:},setpts=PTS-STARTPTS[v$n];"; n=$((n+1)); done
for i in $(seq 0 $((n-1))); do f+="[v$i]"; done
ffmpeg -y -loglevel error -threads 2 -i "$2/nocthly-$1-hq.mp4" -filter_complex "${f}concat=n=$n:v=1,fps=${FPS:-15},scale=${W:-860}:-2:flags=lanczos" -c:v libwebp_anim -quality "${Q:-86}" -compression_level 5 -loop 0 "$3"
