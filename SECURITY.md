# Security

## Supported versions

Only the latest release gets fixes. This project is pre-1.0, so update to the newest tag.

## Reporting a vulnerability

Report it privately through this repository's **Security** tab ("Report a vulnerability"). Please don't open a public issue. You should get a reply within a week.

## What to look for

jobs-menubar reads your launchd jobs and their status files, and can start a job or a Claude Code session on one. It opens no network connections or ports and holds no credentials. The README's "What it can execute" section lists every command it runs. The likely issues are:

- **The registry is the trust boundary.** Whoever can write `registry.json` decides which jobs show and where Debug opens. A way for anything else (a status file, a detail file, a plist, a log) to choose a command, a folder or a label is a vulnerability.
- **Job-written text reaching Claude Code.** Debug briefs a Claude Code session with text from the job's own files, cleaned to one line each, capped and marked as data. A way to get text past that (unmarked, uncapped or multi-line), or to make Debug pass the skip-permissions flag, is a vulnerability. A model choosing to follow marked text is a known limit of any prompt, not a report.
- **The Debug launcher.** `bin/jobs debug` writes `$TMPDIR/jobs-menubar-debug/<name>.command` and opens it in a terminal. A way to make it write elsewhere, follow a symlink, reuse a file it didn't create, or run something other than `claude` in the job's project is a vulnerability.
- **Run now and Show log.** Run now reaches only plain launchd labels that `bin/jobs` marked runnable; Show log opens only a regular file, as text. A way to launch another label, an app or a script through either is a vulnerability.
- **Anything that makes the app write files** (other than `--snapshot` PNGs you ask for) **or reach the network.**
