#!/bin/sh
# The decode and colour check: bin/jobs --json over tests/fixtures (an empty
# agent folder, the clock fixed at the fixtures' noon, as tests/test_jobs.py
# does), decoded by app/Sources/Model.swift and checked by DecodeCheck.swift.
# Reads no registry but the fixtures' and no launchd state.
set -eu
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir "$WORK/agents"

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

swiftc -parse-as-library -module-cache-path "$ROOT/app/build/module-cache" -o "$WORK/decodecheck" "$ROOT/app/Sources/Model.swift" "$HERE/DecodeCheck.swift"
"$WORK/decodecheck" "$WORK/fixtures.json"
