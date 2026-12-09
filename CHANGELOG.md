# Changelog

All notable changes to this project are recorded here, in the format of [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). The version is `CFBundleShortVersionString` in [app/build.sh](app/build.sh); `make check` fails if the two differ. The status file contract has its own version (see [docs/status-file.md](docs/status-file.md)); a change to it is noted here whatever the app version.

## Unreleased

## 0.1.0

First public release.

### Added

- `bin/jobs`: reads launchd, your registry and each job's status file, and prints a table, one job in detail, or JSON. Python 3.9 standard library.
- `Jobs.app`: a menu bar dot for the worst job and a panel with one row per job, built from source with `app/build.sh` and signed ad hoc. Run now, Show log and Debug from a job's row, by mouse, keyboard or VoiceOver.
- Debug: opens a terminal in the job's project with Claude Code briefed on the job (Terminal.app, or Ghostty by setting). Permission prompts stay on.
- The status file contract, version 1 ([docs/status-file.md](docs/status-file.md)), and `examples/write-status.sh`, a wrapper that writes it.
- `registry.sample.json`: three example jobs to start from.
