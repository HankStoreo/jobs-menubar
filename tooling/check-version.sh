#!/bin/sh
# The app's version (CFBundleShortVersionString in app/build.sh) must equal CHANGELOG.md's latest release heading.
app=$(sed -n 's/.*"CFBundleShortVersionString=\([0-9][0-9.]*\)".*/\1/p' app/build.sh)
log=$(sed -n 's/^## \([0-9][0-9.]*\).*/\1/p' CHANGELOG.md | head -1)
if [ -z "$app" ] || [ "$app" != "$log" ]; then
  echo "version mismatch: app/build.sh '$app', CHANGELOG.md '$log'" >&2
  exit 1
fi
echo "version: $app"
