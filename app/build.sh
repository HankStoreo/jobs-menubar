#!/bin/sh
# Builds Jobs.app, the menu bar front end for bin/jobs, and ad-hoc signs it.
#
#   app/build.sh <bundle-id> [<path-to-bin/jobs>]
#   app/build.sh com.example.jobs-menubar
#
# The bundle id is yours to choose (reverse DNS, e.g. com.yourname.jobs-menubar).
# The tool path defaults to this repo's bin/jobs; it is stored, absolute, in
# Info.plist, so the app keeps working if you move it to /Applications.
#
# Out: app/Jobs.app, and app/build/<bundle-id>.plist, an optional login item
# filled from app/jobs-menubar.plist.template. Nothing is installed.
#
# No Xcode project: swiftc, a bundle assembled here, and plutil for every
# value that comes from outside, so no path can break the XML.
set -eu

usage() { echo "usage: app/build.sh <bundle-id> [<path-to-bin/jobs>]" >&2; exit 2; }
[ $# -ge 1 ] && [ $# -le 2 ] || usage

BUNDLE_ID="$1"
case "$BUNDLE_ID" in
  *[!A-Za-z0-9.-]* | .* | *. | *..* | "") echo "build: bad bundle id: $BUNDLE_ID" >&2; usage ;;
  *.*.*) ;;
  *) echo "build: bundle id needs reverse DNS, e.g. com.example.jobs-menubar" >&2; usage ;;
esac

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
TOOL="${2:-$ROOT/bin/jobs}"
case "$TOOL" in
  /*) ;;
  *) TOOL="$(pwd)/$TOOL" ;;
esac
if [ ! -f "$TOOL" ] || [ ! -x "$TOOL" ]; then
  echo "build: $TOOL is missing or not executable" >&2
  exit 1
fi

APP="$HERE/Jobs.app"
BUILD="$HERE/build"
INFO="$APP/Contents/Info.plist"

echo "==> compiling"
mkdir -p "$BUILD"
# -target holds the code to LSMinimumSystemVersion below: an API newer than
# macOS 13 fails the build instead of the app on an older Mac.
swiftc -O -whole-module-optimization -target "$(uname -m)-apple-macos13.0" \
  -module-cache-path "$BUILD/module-cache" \
  -o "$BUILD/jobs-menubar" \
  "$HERE/Sources/Model.swift" "$HERE/Sources/Theme.swift" "$HERE/Sources/Panel.swift" \
  "$HERE/Sources/main.swift" -framework AppKit -framework SwiftUI

echo "==> assembling bundle"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
mv "$BUILD/jobs-menubar" "$APP/Contents/MacOS/jobs-menubar"

plutil -create xml1 "$INFO"
for pair in \
    "CFBundleName=Jobs" \
    "CFBundleDisplayName=Jobs" \
    "CFBundleExecutable=jobs-menubar" \
    "CFBundlePackageType=APPL" \
    "CFBundleShortVersionString=0.1.0" \
    "CFBundleVersion=1" \
    "LSMinimumSystemVersion=13.0"; do
  plutil -insert "${pair%%=*}" -string "${pair#*=}" "$INFO"
done
plutil -insert LSUIElement -bool YES "$INFO"          # menu bar only: no Dock icon
plutil -insert NSHighResolutionCapable -bool YES "$INFO"
plutil -insert CFBundleIdentifier -string "$BUNDLE_ID" "$INFO"
plutil -insert JobsToolPath -string "$TOOL" "$INFO"   # $JOBS_TOOL overrides it at run time
plutil -lint "$INFO" >/dev/null

echo "==> signing (ad-hoc)"
codesign --force --sign - --identifier "$BUNDLE_ID" "$APP"
codesign --verify "$APP"

echo "==> login item"
AGENT="$BUILD/$BUNDLE_ID.plist"
cp "$HERE/jobs-menubar.plist.template" "$AGENT"
plutil -convert xml1 "$AGENT"
plutil -replace Label -string "$BUNDLE_ID" "$AGENT"
plutil -replace ProgramArguments -array "$AGENT"
plutil -insert ProgramArguments.0 -string "$APP/Contents/MacOS/jobs-menubar" "$AGENT"
plutil -replace StandardOutPath -string "$HOME/Library/Logs/jobs-menubar.log" "$AGENT"
plutil -replace StandardErrorPath -string "$HOME/Library/Logs/jobs-menubar.log" "$AGENT"
plutil -lint "$AGENT" >/dev/null

echo "==> built $APP"
echo "    run it:      open '$APP'"
echo "    snapshots:   '$APP/Contents/MacOS/jobs-menubar' --snapshot <folder>"
echo "    at login:    cp '$AGENT' ~/Library/LaunchAgents/"
echo "                 launchctl bootstrap gui/\$(id -u) ~/Library/LaunchAgents/$BUNDLE_ID.plist"
