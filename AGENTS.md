# jobs-menubar: instructions for coding agents

Install and verify jobs-menubar for the user. Run only the commands below. If a step fails or needs something not listed here, stop and ask the user.

## Prerequisites

| Need | Version | Check |
| --- | --- | --- |
| macOS | 13 or later | `sw_vers -productVersion` |
| Xcode Command Line Tools (`swiftc`, `/usr/bin/python3`) | Swift 5.10 or later; Python 3.9 or later | `swiftc --version && /usr/bin/python3 --version` |
| Claude Code, only for the Debug button | any current release | `claude --version` |

If the Command Line Tools are missing, stop and ask the user to run `xcode-select --install` themselves: it opens a macOS dialog.

The user supplies: a bundle id in reverse DNS form, such as `com.yourname.jobs-menubar`. It names the app and its login item. If they have no preference, use `com.example.jobs-menubar`.

## Install

From the repo root, with the bundle id in place of `com.example.jobs-menubar`:

```bash
cp -n registry.sample.json registry.json
app/build.sh com.example.jobs-menubar
```

`registry.json` starts as the three example jobs; the user edits it to list their own (README, "The registry"). Don't edit it for them unless they ask.

## Verify

```bash
/usr/bin/python3 -m unittest discover -s tests && app/tests/run.sh
```

Expected: `Ran 56 tests` then `OK`, then `56/56 checks pass`. Then `bin/jobs` prints a table of the three example jobs, and `open app/Jobs.app` puts a second dot in the menu bar.

Opening the app needs the user's desktop session. If `open app/Jobs.app` fails in a sandbox (for example `kLSNoExecutableErr`), don't investigate: ask the user to run `open app/Jobs.app` and confirm the second dot. That is the one step the user may need to do.

## Scope

This install changes nothing outside this folder. It writes `registry.json`, `app/Jobs.app` and `app/build/<bundle-id>.plist` here. The build and `app/tests/run.sh` keep `swiftc`'s module cache in `app/build/module-cache`, inside this folder (git-ignored). Otherwise the tests write only in temp folders they delete.

Not part of the install; each only on the user's request:

- **Start at login:** `cp app/build/<bundle-id>.plist ~/Library/LaunchAgents/` and `launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/<bundle-id>.plist`. The app then logs to `~/Library/Logs/jobs-menubar.log`.
- **Debug** (a button in the app, or `bin/jobs debug <job>`) writes a launcher script to `$TMPDIR/jobs-menubar-debug/` and opens it in Terminal (or Ghostty). `bin/jobs debug --print` and `--prompt` only print; they write nothing.

No credentials are needed or stored. Nothing is downloaded, and the app opens no network connections.

## Uninstall

```bash
launchctl bootout gui/$(id -u)/com.example.jobs-menubar 2>/dev/null || true
rm -f ~/Library/LaunchAgents/com.example.jobs-menubar.plist ~/Library/Logs/jobs-menubar.log
rm -rf "$TMPDIR/jobs-menubar-debug"
```

Then quit the app from its panel (Quit) and delete this folder. Use the bundle id chosen at install. The first two lines matter only if the login item was set up.

## Working in this repo

- Verify a change with `make check`: both test suites, the build, the version and link checks. `make help` lists the rest. `make setup` turns on the git hooks.
- `bin/`, `app/`, `tests/`, `examples/`, `docs/status-file.md`, `docs/media/panel.gif`, `registry.sample.json`, `README.md` and `.gitignore` are exported from the maintainer's source on each release (marked in `.gitattributes`). A pull request is welcome; an accepted change is applied at the source and arrives here with the next export.
- Tests use the invented fixtures in `tests/fixtures/` with the clock fixed. Never point them at a real registry or `~/Library/LaunchAgents`.
- Debug never passes Claude Code's skip-permissions flag; a test checks the word isn't in `bin/jobs`.

| Working on | Read |
| --- | --- |
| What a job writes and how it's judged | `docs/status-file.md` |
| The reader, Debug and the registry | `bin/jobs`, `tests/test_jobs.py`, README "The registry" |
| The menu bar app and panel | `app/Sources/`, `app/tests/DecodeCheck.swift` |
| What the app may run | README "What it can execute", `SECURITY.md` |
