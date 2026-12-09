# Status file, v1

The interface between a job and anything that shows its health. `bin/jobs` reads it; your job writes it. Neither knows about the other: the job writes one small file when it finishes, and anything can read it.

The file has to make one thing impossible: **a green light that is no longer true.**

This is version 1 of the contract (27 Nov 2026).

## The file

```json
{
  "schema": 1,
  "status": "ok",
  "summary": "23 tasks ran on time",
  "last_run": "2026-11-27T06:15:02Z",
  "written_at": "2026-11-27T06:15:09Z",
  "stale_after": "2026-11-28T07:15:00Z",
  "detail": "detail.json"
}
```

| Field | Required | Meaning |
|---|---|---|
| `schema` | yes | `1`. A reader that sees a higher number it doesn't know shows amber "newer status format". |
| `status` | yes | `ok`, `warn` or `error`. Anything else reads as amber. |
| `summary` | yes | One line a person reads in a menu. No secrets, no names of people or customers. |
| `last_run` | yes | When the work being reported on ran (ISO 8601 with offset). |
| `written_at` | yes | When the file was written. |
| `stale_after` | yes | The writer's own promise: if no newer file exists by this time, don't trust this one. |
| `detail` | no | Path, relative to this file, of an itemised findings file: `{"findings": [{"kind", "level", "subject", "text"}]}`, `level` one of `red`, `amber`, `ok`, `info`. It explains the summary and never overrides it. The reader accepts only a plain relative path inside this file's own folder: no absolute path, no `..`, no symlink that leads out. |

## How a reader shows it

| What the reader finds | Shows | Why |
|---|---|---|
| No file | grey, "no report yet" | Nothing has run, or the path is wrong. Never green. |
| File unreadable, not JSON, or missing a required field | amber, "status file unreadable" | Never fall back to an exit code. |
| Now is past `stale_after` | amber "stale"; red once a second promised interval has also passed: now > `stale_after` + (`stale_after` − `last_run`), in practice two runs missed | A stale green is the failure this contract exists to stop. |
| `status: error` | red with the summary | |
| `status: warn` | amber with the summary | |
| `status: ok`, fresh | green with the summary | |
| A file with no `schema` (v0) | `ok` or `error`, freshness from the registry's `period_seconds` or the launchd schedule | Backwards compatible with jobs written before v1. |

`bin/jobs` adds launchd's view on top: a job that isn't loaded is amber, a non-zero last exit code is red, and a KeepAlive service is judged on being up. None of these can turn a job green.

## How a writer writes it

1. Write to a temporary file in the same folder, then rename it over the old one, so a reader never sees half a file.
2. Never write `ok` when the job couldn't read its source. "Couldn't read" is `error` (or `warn` if a retry is due before `stale_after`). An empty result usually means the source wasn't read, not that all is well.
3. Reporting never breaks the job it reports on. A failure to write warns and carries on.
4. Set `stale_after` from the job's own schedule plus a grace period. A job that runs at 06:15 on weekdays sets Monday's promise for Tuesday 07:15, and Friday's for Monday 07:15.

## Decisions

- **Stale turns red** after one more promised interval: now > `stale_after` + (`stale_after` − `last_run`). It scales with the job, so a weekly job isn't red after a day.
- **No registry override of `stale_after` in v1.** The writer declares its own freshness. An override may come in a later version if a real job needs one.
- **`warn`** is the middle status in the file. The file is read by programs; the colour is the reader's choice.
