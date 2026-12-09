# jobs-menubar

A macOS menu bar dot for your launchd jobs, and the small command-line reader behind it. It answers one question: is each of my scheduled jobs actually working?

The rule it is built around: **nothing shows green unless a fresh status file says ok.** A job that exited 0 but never reported, a report past its own expiry, a file that can't be read: none of these are green.

<img src="docs/media/panel.gif" width="468" alt="The Jobs panel: five jobs needing attention, red then amber, and three scheduled; one job opened to show its detail, findings and Debug button, in light then dark mode">

## What's in it

| Part | What it does |
|---|---|
| `bin/jobs` | Reads launchd, your registry and each job's status file; prints a table, one job in detail, or JSON. Python 3.9 standard library, so it runs on the `python3` macOS ships. |
| `app/` | `Jobs.app`, a menu bar app in Swift: one dot for the worst job; click it for a panel with one row per job, each with its own dot. No Dock icon. |
| `docs/status-file.md` | The status file contract (v1): what a job writes, how the reader judges it. |
| `examples/write-status.sh` | A wrapper that runs a job's command and writes its status file by the contract. |
| `registry.sample.json` | Three neutral example jobs to start from. |

## Requirements

- macOS 13 or later.
- Xcode Command Line Tools (`xcode-select --install`) for `swiftc` and `/usr/bin/python3`.
- [Claude Code](https://docs.claude.com/en/docs/claude-code) on your `PATH` (or `~/.local/bin/claude`) only if you use Debug.

## Install and build

```sh
git clone https://github.com/HankStoreo/jobs-menubar.git && cd jobs-menubar
cp registry.sample.json registry.json      # then edit it: see "The registry"
bin/jobs                                   # the table, in the terminal
app/build.sh com.yourname.jobs-menubar     # builds and ad-hoc signs app/Jobs.app
open app/Jobs.app
```

`app/build.sh <bundle-id> [<path-to-bin/jobs>]`

- `<bundle-id>` is yours to choose, in reverse DNS form. It names the app and its login item.
- The tool path defaults to this repo's `bin/jobs`. It is stored, absolute, in the app's `Info.plist` (written with `plutil`, so any path is safe), so the app keeps working if you move it to `/Applications`. Set `JOBS_TOOL` to override it at run time.
- The app is signed ad hoc, for your Mac only. Nothing is downloaded and there is no prebuilt binary: build it yourself so you know what runs.
- The compiler keeps its module cache in `app/build/module-cache`, inside this folder (about 250 MB, git-ignored, removed with the folder).

To start the app at login, `build.sh` also writes `app/build/<bundle-id>.plist` from `app/jobs-menubar.plist.template`. It isn't installed for you:

```sh
cp app/build/com.yourname.jobs-menubar.plist ~/Library/LaunchAgents/
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.yourname.jobs-menubar.plist
```

It restarts the app if it crashes; Quit Jobs stays quit until the next login.

### Install with an agent

Paste this into Claude Code or Codex:

> Clone https://github.com/HankStoreo/jobs-menubar, then install and verify it by following its AGENTS.md. Tell me if any step needs something from me.

[AGENTS.md](AGENTS.md) lists exactly what the install changes and how to undo it.

## The registry

`registry.json` says which launchd jobs are yours and where each one reports. `bin/jobs` finds it at `--registry PATH`, else `$JOBS_REGISTRY`, else `registry.json` next to `bin/`. Missing or unreadable is an error (the panel shows "Couldn't read jobs"), never an empty list.

```json
{
  "label_prefixes": ["com.example."],
  "terminal": "terminal",
  "jobs": {
    "com.example.backup-notes": {
      "name": "backup-notes",
      "purpose": "Copies the notes folder to the backup drive every night",
      "project": "examples",
      "status_file": "status/backup-notes.json"
    }
  }
}
```

| Key | Meaning |
|---|---|
| `label_prefixes` | Launch agent labels that count as yours, e.g. `com.yourname.`. At least two segments, so one entry can't sweep in every vendor's agents. Any agent in `~/Library/LaunchAgents` under a prefix is listed, registered or not. |
| `terminal` | `terminal` (Terminal.app, the default) or `ghostty`: where Debug opens. |
| `jobs` | Keyed by launchd label. Every key is optional; a job need not have a plist at all (then only its status file is read). |
| `jobs.*.name` | Short name for the panel and for `bin/jobs <name>`. Default: the label's last segment. |
| `jobs.*.purpose` | One line on what it does. |
| `jobs.*.project` | The job's folder. Debug opens here; without one (and without a `WorkingDirectory` in the plist) there is no Debug. |
| `jobs.*.status_file` | Where the job writes its status file. |
| `jobs.*.period_seconds` | Only for v0 status files (no `schema`): how often the job should run, for freshness. |

Relative paths are relative to the registry's folder; `~` is expanded. `registry.json` and the sample jobs' `status/` folder are in `.gitignore`.

The sample registry shows the three cases: `backup-notes` writes v1 status through the example wrapper, `feeds` is an older job writing v0 (`{"status": "ok", "last_run": ...}`), and `weekly-report` hasn't reported yet, so it is grey.

## Status files

A job tells the reader how it went by writing one small JSON file when it finishes. The full contract is [`docs/status-file.md`](docs/status-file.md); in short:

```json
{
  "schema": 1,
  "status": "ok",
  "summary": "412 files backed up",
  "last_run": "2026-11-27T06:15:02Z",
  "written_at": "2026-11-27T06:15:09Z",
  "stale_after": "2026-11-28T07:15:00Z"
}
```

| Reader finds | Dot |
|---|---|
| `ok`, before `stale_after` | green |
| `warn`, a newer schema, or a file it can't read | amber |
| past `stale_after` | amber; red once a second interval has passed too |
| `error` | red |
| no file | grey, "no report yet" |

On top of the file, launchd's view: a plist that isn't loaded is amber, a non-zero last exit is red, a broken plist is red, and a `KeepAlive` service is green only while it's up. None of these can make a job green.

### Writing one: `examples/write-status.sh`

The wrapper runs your command, passes its output through to the log, and writes the status file (temp file in the same folder, then rename):

```sh
examples/write-status.sh <status-file> <fresh-for-seconds> -- <command> [args...]
```

Exit 0 writes `ok` with the command's last line of output as the summary; exit 75 writes `warn` ("will retry"); anything else writes `error`. `stale_after` is now plus `<fresh-for-seconds>`: the job's interval plus some grace. A failure to write the file warns and never changes the job's exit code. Make your command exit non-zero when it couldn't read its source: an empty result is not success.

A launch agent that runs it nightly at 02:30. Save as `~/Library/LaunchAgents/com.example.backup-notes.plist`, replace the `/path/to/` parts with absolute paths (launchd doesn't expand `~`), then `launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.example.backup-notes.plist`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>com.example.backup-notes</string>
	<key>ProgramArguments</key>
	<array>
		<string>/path/to/jobs-menubar/examples/write-status.sh</string>
		<string>/path/to/jobs-menubar/status/backup-notes.json</string>
		<string>90000</string>
		<string>--</string>
		<string>/usr/bin/rsync</string>
		<string>-a</string>
		<string>/path/to/home/Notes/</string>
		<string>/Volumes/Backup/Notes/</string>
	</array>
	<key>StartCalendarInterval</key>
	<dict>
		<key>Hour</key>
		<integer>2</integer>
		<key>Minute</key>
		<integer>30</integer>
	</dict>
	<key>StandardOutPath</key>
	<string>/path/to/home/Library/Logs/backup-notes.log</string>
	<key>StandardErrorPath</key>
	<string>/path/to/home/Library/Logs/backup-notes.log</string>
</dict>
</plist>
```

`90000` is 25 hours: a nightly run plus an hour's grace. The log paths are what Show log opens.

## The panel

The menu bar dot is the worst job: green only when every job is green. Click it and a panel opens under it: a search box, then up to three cards, each only when it has rows.

- **Needs attention**: every red or amber job, red first. A colour the app doesn't know reads amber, never green.
- **Scheduled**: the rest, A–Z by name, all shown.
- **Services**: `KeepAlive` jobs.

Each row has the job's dot, a short note (what is wrong, or the job's own summary) and when it last ran. Click a row to open its detail in place: purpose, state, last run, result, any red or amber findings from its detail file (ten at most), and up to three actions. The same actions are on a right click:

- **Run now**, when the job is loaded and isn't a `KeepAlive` service: `launchctl kickstart gui/<uid>/<label>`.
- **Show log**, when its plist names a log file that exists, is a regular file and isn't empty: opens it as text in Console (or TextEdit if Console isn't there).
- **Debug**, when the job has a project folder: runs `bin/jobs debug <label>`, which opens Terminal.app (or Ghostty) in the project with Claude Code briefed on the job: its state, summary, status file, log and flagged findings. Permission prompts stay on; the briefing asks Claude to propose a fix and change nothing until you agree.

A job that needs attention and offers Debug has a Debug button on its row too, and a job that offers Run now shows it on its row under the pointer.

Each row is a button: with macOS keyboard navigation on, Tab reaches it and Space opens its detail, whose actions are buttons too. VoiceOver reads a row as its name, state and note, and offers Run now, Show log and Debug as actions on it.

Typing goes to the search box (name, label or purpose, any case). Esc clears the search, then closes the panel. Refresh re-reads now; otherwise the panel refreshes every two minutes. Quit is in the panel's footer.

To see the panel without clicking it (for a screenshot, or to check a change), draw it to PNGs, light and dark, closed and with a job opened:

```sh
app/Jobs.app/Contents/MacOS/jobs-menubar --snapshot <folder>              # from bin/jobs --json
app/Jobs.app/Contents/MacOS/jobs-menubar --snapshot <folder> <file.json>  # from saved bin/jobs --json output
```

From the terminal: `bin/jobs` (table), `bin/jobs <job>` (one job in detail), `bin/jobs --json`, `bin/jobs debug <job>` (`--print` shows the command, `--prompt` the briefing; neither writes anything).

## What it can execute

The registry is the trust boundary: whoever can write it decides which jobs show and where Debug opens. Everything runs with an argument list, never through a shell.

`Jobs.app` runs exactly:

- `bin/jobs --json` (the path from `Info.plist`, or `$JOBS_TOOL`), every two minutes and on Refresh;
- `/bin/launchctl kickstart gui/<uid>/<label>` (Run now), only for a label `bin/jobs` marked `can_run`;
- `bin/jobs debug <label>` (Debug), only for a job `bin/jobs` marked `can_debug`;
- `NSWorkspace` to open a job's log file as text in Console (or TextEdit), and only if it is a regular file.

It writes no files (except the PNGs `--snapshot` is asked for) and opens no network connections or ports. No action reaches a label that isn't a plain launchd label (`[A-Za-z0-9][A-Za-z0-9._-]*`).

`bin/jobs` runs `launchctl print gui/<uid>/<label>` to read state. A read (`bin/jobs`, `--json`, one job) writes nothing. `bin/jobs debug <job>` is the one command that writes and launches:

- it writes a launcher script to `$TMPDIR/jobs-menubar-debug/<name>.command` (it holds the briefing; Debug replaces it each time, and deleting the folder is safe): the folder is created owner-only and refused if it is a symlink, not yours, or writable by anyone else; the file is created fresh (`O_EXCL | O_NOFOLLOW`) at mode 0700;
- the script `cd`s into the project and runs `claude` with the briefing as one quoted argument (`$JOBS_CLAUDE`, else `claude` on `PATH`, else `~/.local/bin/claude`);
- it opens the script with `open -a Terminal`, or `open -na Ghostty.app` with the project as working directory.

No path passes Claude Code's skip-permissions flag. Text read from a job's own files (its summary, the reason drawn from them, its findings) reaches the briefing cleaned to one line each, capped, in one block marked as data, not instructions. A status file's `detail` path must stay inside the status file's own folder.

`examples/write-status.sh` runs whatever command you give it, as you, and writes one file.

## Limits

- macOS only, per user: `~/Library/LaunchAgents` and the `gui/<uid>` domain. System daemons aren't read.
- It reports and runs; it doesn't schedule. No turning jobs on or off, no editing plists, no history.
- Health is only as honest as the status file. A job that writes `ok` without checking its source will show green; the contract asks writers not to.
- v0 status files (no `schema`) know only `ok` and `error`; their freshness comes from `period_seconds` or the plist's schedule, and with neither they show grey "on demand".
- Debug needs Claude Code installed. The first Debug in a job's project folder may ask once, in the terminal, whether you trust the folder: that is Claude Code's own check, not macOS. Later Debugs there don't ask.
- The panel refreshes every two minutes, and each time it opens, not live.
- Reference code, not a supported product.
- An independent tool, not made by, affiliated with or endorsed by Anthropic.

## Tests

```sh
/usr/bin/python3 -m unittest discover -s tests     # bin/jobs: the contract's reader table, launchd, registry, Debug
app/tests/run.sh                                   # the app's decode, colour and card check
```

Both run on the fixtures in `tests/fixtures/` with the clock fixed and an empty agent folder: they read no registry of yours and no launchd state, and write nothing outside a temp folder.

## Layout

```
bin/jobs                         the reader and Debug launcher
app/Sources/main.swift           the menu bar dot and the actions
app/Sources/Panel.swift          the panel (SwiftUI) and --snapshot
app/Sources/Theme.swift          the panel's colours, sizes and motion
app/Sources/Model.swift          decoding, roll-up, actions, cards and search
app/build.sh                     build and ad-hoc sign Jobs.app
app/media.sh                     remake docs/media/panel.gif from the fixtures
app/jobs-menubar.plist.template  login item, filled by build.sh
app/tests/                       decode, colour and card check
docs/status-file.md              the status file contract
docs/media/panel.gif             the gif at the top of this page
examples/write-status.sh         a writer that follows it
registry.sample.json             three example jobs
tests/                           bin/jobs tests and fixtures
```

## Licence

MIT. See [LICENSE](LICENSE).
