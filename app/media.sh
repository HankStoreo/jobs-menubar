#!/bin/sh
# The README's demo media: the panel drawn from the invented fixtures (tests/fixtures, the
# clock fixed at the fixtures' noon, an empty agent folder, as app/tests/run.sh does) with
# --snapshot, closed and opened, light then dark, as a gif at the snapshots' 2x pixels.
# Needs a built app/Jobs.app, gifski and ffmpeg. Reads no registry of yours and no launchd state.
# Usage: app/media.sh <out-folder>   (from the repo root)
set -eu
OUT="${1:?usage: app/media.sh <out-folder>}"
ROOT="$(pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/agents" "$OUT"
/usr/bin/python3 - "$ROOT/bin/jobs" "$ROOT/tests/fixtures/registry.json" "$WORK/agents" \
    > "$WORK/fixtures.json" <<'PY'
import importlib.machinery, importlib.util, sys
from datetime import datetime, timezone
from pathlib import Path
loader = importlib.machinery.SourceFileLoader("jobs", sys.argv[1])
spec = importlib.util.spec_from_loader("jobs", loader)
jobs = importlib.util.module_from_spec(spec)
loader.exec_module(jobs)
sys.exit(jobs.main(["jobs", "--json", "--registry", sys.argv[2]],
                   now=datetime(2026, 11, 27, 12, 0, tzinfo=timezone.utc),
                   agent_dir=Path(sys.argv[3])))
PY
"$ROOT/app/Jobs.app/Contents/MacOS/jobs-menubar" --snapshot "$WORK/shots" "$WORK/fixtures.json" >/dev/null
W=0; H=0
for f in "$WORK"/shots/*.png; do
  w=$(sips -g pixelWidth "$f" | awk '/pixelWidth/{print $2}'); h=$(sips -g pixelHeight "$f" | awk '/pixelHeight/{print $2}')
  [ "$w" -gt "$W" ] && W=$w; [ "$h" -gt "$H" ] && H=$h
done
i=0
for name in panel-light panel-open-light panel-dark panel-open-dark; do
  i=$((i + 1))
  ffmpeg -loglevel error -y -i "$WORK/shots/$name.png" -vf "pad=$W:$H:0:0:color=0x00000000" "$WORK/frame-$i.png"
done
gifski --quiet --fps 0.5 --width "$W" -o "$OUT/panel.gif" "$WORK"/frame-*.png
echo "media: $OUT/panel.gif (${W}x${H} px; show at $((W / 2)) pt)"
