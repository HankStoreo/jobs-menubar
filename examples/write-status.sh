#!/bin/sh
# write-status.sh - run a job's command, then write its status file (v1).
#
#   examples/write-status.sh <status-file> <fresh-for-seconds> -- <command> [args...]
#   examples/write-status.sh status/backup-notes.json 90000 -- \
#       /usr/bin/rsync -a "$HOME/Notes/" "/Volumes/Backup/Notes/"
#
# The command runs first; its output passes through to stdout (launchd's log).
# Then <status-file> is written as docs/status-file.md describes:
#
#   exit 0    status "ok",    summary = the command's last line of output
#   exit 75   status "warn",  summary = "will retry: <last line>"
#             (EX_TEMPFAIL: the source couldn't be read, a retry is due
#             before stale_after)
#   other     status "error", summary = "exit N: <last line>"
#
# stale_after is now + <fresh-for-seconds>: the job's own interval plus a
# grace period. A nightly job: 86400 + 3600 = 90000.
#
# Contract rules this follows:
#   - written to a temp file in the same folder, then renamed over the old
#     one, so a reader never sees half a file;
#   - "ok" only on exit 0, so make your command exit non-zero when it
#     couldn't read its source (an empty result is not success);
#   - reporting never breaks the job: a failure to write warns on stderr and
#     the script still exits with the command's own code.
#
# The summary is shown in a menu: keep secrets and names out of the
# command's last line. macOS date(1) (-r); POSIX sh otherwise.
set -u

usage() {
  echo "usage: write-status.sh <status-file> <fresh-for-seconds> -- <command> [args...]" >&2
  exit 64
}
[ $# -ge 4 ] && [ "$3" = "--" ] || usage
STATUS_FILE=$1
FRESH=$2
shift 3
case $FRESH in '' | *[!0-9]*) usage ;; esac

iso() { date -u -r "$1" +%Y-%m-%dT%H:%M:%SZ; }

# One JSON string body: control characters made spaces, \ and " escaped.
json() { printf '%s' "$1" | LC_ALL=C tr '\001-\037\177' ' ' | sed 's/\\/\\\\/g; s/"/\\"/g'; }

# 1. Run the job.
started=$(date -u +%s)
output=$(mktemp "${TMPDIR:-/tmp}/write-status.XXXXXX") || output=/dev/null
"$@" >"$output" 2>&1
code=$?
last=""
if [ "$output" != /dev/null ]; then
  cat "$output"
  last=$(grep -v '^[[:space:]]*$' "$output" | tail -n 1)
  rm -f "$output"
fi

# 2. Say what happened.
case $code in
  0) status=ok; summary=${last:-done} ;;
  75) status=warn; summary="will retry${last:+: $last}" ;;
  *) status=error; summary="exit $code${last:+: $last}" ;;
esac

# 3. Write it: temp file in the same folder, then rename.
now=$(date -u +%s)
dir=$(dirname "$STATUS_FILE")
tmp=""
if mkdir -p "$dir" && tmp=$(mktemp "$dir/.status.XXXXXX") &&
   printf '{\n  "schema": 1,\n  "status": "%s",\n  "summary": "%s",\n  "last_run": "%s",\n  "written_at": "%s",\n  "stale_after": "%s"\n}\n' \
     "$status" "$(json "$summary")" "$(iso "$started")" "$(iso "$now")" "$(iso $((now + FRESH)))" >"$tmp" &&
   mv -f "$tmp" "$STATUS_FILE"; then
  :
else
  echo "write-status: couldn't write $STATUS_FILE; the job's result stands" >&2
  [ -n "$tmp" ] && rm -f "$tmp"
fi

exit $code
