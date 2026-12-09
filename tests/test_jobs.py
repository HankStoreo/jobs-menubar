#!/usr/bin/env python3
"""Tests for bin/jobs, on demo fixtures only.

On a healthy machine none of the interesting rules fire, so each one is
exercised here: one test per row of the reader table in docs/status-file.md,
then launchd, the registry, detail confinement, "a read writes nothing" and
the debug launcher. Nothing here reads your own registry or LaunchAgents.

Run: python3 tests/test_jobs.py
"""

import builtins
import importlib.machinery
import importlib.util
import io
import json
import os
import plistlib
import shlex
import shutil
import stat
import tempfile
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
FIXTURES = Path(__file__).resolve().parent / "fixtures"
_loader = importlib.machinery.SourceFileLoader("jobs", str(ROOT / "bin" / "jobs"))
_spec = importlib.util.spec_from_loader("jobs", _loader)
jobs = importlib.util.module_from_spec(_spec)
_loader.exec_module(jobs)

# The fixtures were written at 06:15 UTC on 27 Nov 2026 and promise a newer
# report by 07:15 UTC the next day.
NOW = datetime(2026, 11, 27, 12, 0, tzinfo=timezone.utc)
SKIP_PERMISSIONS = "--dangerously-" + "skip-permissions"   # never in the tool


def loaded(state="not running", pid=None, code=0):
    return lambda label: {"loaded": True, "state": state, "pid": pid, "last_exit_code": code}


def not_loaded(label):
    return {"loaded": False}


class Sandbox(unittest.TestCase):
    """Every test gets a temp folder; the defaults point nowhere real, so a
    test that forgets to pass a registry or agent folder can't reach yours."""

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.agents = self.tmp / "LaunchAgents"
        self.agents.mkdir()
        # Local time is UTC here, so schedules and fixtures line up anywhere.
        for name, value in (("DEFAULT_REGISTRY", self.tmp / "no-registry.json"),
                            ("AGENT_DIR", self.tmp / "no-agents"),
                            ("local_tz", lambda: timezone.utc)):
            patcher = mock.patch.object(jobs, name, value)
            patcher.start()
            self.addCleanup(patcher.stop)
        self.addCleanup(shutil.rmtree, str(self.tmp), True)

    def run_jobs(self, *args, registry=None, now=NOW, info=not_loaded, run=None):
        out, err = io.StringIO(), io.StringIO()
        argv = ["jobs"] + list(args) + ["--registry", str(registry or FIXTURES / "registry.json")]
        code = jobs.main(argv, out=out, err=err, now=now, agent_dir=self.agents,
                         info=info, run=run or self.fail_run)
        return code, out.getvalue(), err.getvalue()

    def fail_run(self, argv):
        self.fail("nothing should be launched: %r" % (argv,))

    def all_jobs(self, **kw):
        code, out, err = self.run_jobs("--json", **kw)
        self.assertEqual(code, 0, err)
        return {j["label"].rsplit(".", 1)[-1]: j for j in json.loads(out)}

    def job(self, name, **kw):
        return self.all_jobs(**kw)[name]

    def registry(self, jobs_=None, **top):
        """A registry in the temp folder, beside copies of the fixtures."""
        for f in FIXTURES.glob("*.json"):
            if f.name != "registry.json":
                shutil.copy(str(f), str(self.tmp / f.name))
        body = {"label_prefixes": ["com.example."], "jobs": jobs_ or {}}
        body.update(top)
        path = self.tmp / "registry.json"
        path.write_text(json.dumps(body))
        return path

    def plist(self, label, **keys):
        body = {"Label": label, "ProgramArguments": ["/usr/bin/true"]}
        body.update(keys)
        with (self.agents / (label + ".plist")).open("wb") as fh:
            plistlib.dump(body, fh)

    def colour(self, job):
        return job["display"]["colour"]


class ReaderTable(Sandbox):
    """docs/status-file.md, "How a reader shows it": one test per row."""

    def test_no_file_is_grey_no_report_yet(self):
        job = self.job("missing")
        self.assertEqual((job["state"], self.colour(job)), ("no report", "grey"))
        self.assertIn("no report yet", job["display"]["result"])

    def test_unreadable_not_json_or_missing_field_is_amber(self):
        job = self.job("unreadable")                  # half a file
        self.assertEqual((job["state"], self.colour(job)), ("unreadable", "amber"))
        self.assertIn("status file unreadable", job["display"]["result"])
        for body in ("[1, 2]", "not json", ""):        # not an object, not JSON, empty
            (self.tmp / "s.json").write_text(body)
            job = self.job("s", registry=self.registry({"com.example.s": {"status_file": "s.json"}}))
            self.assertEqual(self.colour(job), "amber", body)
        good = json.loads((FIXTURES / "ok.json").read_text())
        for field in jobs.V1_REQUIRED:
            (self.tmp / "s.json").write_text(json.dumps({k: v for k, v in good.items() if k != field}))
            job = self.job("s", registry=self.registry({"com.example.s": {"status_file": "s.json"}}))
            self.assertEqual((job["state"], self.colour(job)), ("unreadable", "amber"), field)
            self.assertIn("no %s" % field, job["reason"])

    def test_past_stale_after_is_amber_then_red_after_one_more_interval(self):
        # stale.json: last run 25 Nov 06:15:02, promised by 26 Nov 07:15, so
        # red from 27 Nov 08:14:58, one more promised interval later.
        amber = self.job("stale", now=datetime(2026, 11, 26, 12, 0, tzinfo=timezone.utc))
        self.assertEqual((amber["state"], self.colour(amber)), ("stale", "amber"))
        red = self.job("stale", now=datetime(2026, 11, 27, 8, 16, tzinfo=timezone.utc))
        self.assertEqual((red["state"], self.colour(red)), ("stale", "red"))
        self.assertIn("two runs missed", red["reason"])
        edge = self.job("stale", now=datetime(2026, 11, 27, 8, 14, 57, tzinfo=timezone.utc))
        self.assertEqual(self.colour(edge), "amber")
        # The stale job's old summary is not shown as its result.
        self.assertIn("promised a newer report", red["display"]["result"])

    def test_status_error_is_red_with_its_summary(self):
        job = self.job("error")
        self.assertEqual((job["state"], self.colour(job)), ("error", "red"))
        self.assertEqual(job["display"]["result"], "source not read: 0 feeds fetched")

    def test_status_warn_is_amber_with_its_summary(self):
        job = self.job("warn")
        self.assertEqual((job["state"], self.colour(job)), ("warn", "amber"))
        self.assertIn("1 not checked", job["display"]["result"])

    def test_status_ok_fresh_is_green_with_its_summary(self):
        job = self.job("ok")
        self.assertEqual((job["state"], self.colour(job)), ("ok", "green"))
        self.assertEqual(job["display"]["result"], "412 files backed up")
        self.assertEqual(job["stale_after"][:4], "2026")

    def test_v0_file_reads_ok_or_error_with_freshness_from_the_registry(self):
        job = self.job("v0")                          # period_seconds 86400, run 6 h ago
        self.assertEqual((job["state"], self.colour(job)), ("ok", "green"))
        job = self.job("v0", now=NOW + timedelta(days=2))
        self.assertEqual((job["state"], self.colour(job)), ("stale", "amber"))
        (self.tmp / "e.json").write_text(json.dumps({"status": "error", "summary": "0 of 89"}))
        job = self.job("e", registry=self.registry({"com.example.e": {"status_file": "e.json"}}))
        self.assertEqual(self.colour(job), "red")


class FieldRules(Sandbox):
    """The field table's own rules: schema and status."""

    def test_newer_schema_is_amber_newer_status_format(self):
        job = self.job("newer-schema")
        self.assertEqual(self.colour(job), "amber")
        self.assertIn("newer status format", job["display"]["result"])

    def test_unknown_status_is_amber(self):
        good = json.loads((FIXTURES / "ok.json").read_text())
        for status in ("fine", "OK", "", 1, True):
            (self.tmp / "s.json").write_text(json.dumps(dict(good, status=status)))
            job = self.job("s", registry=self.registry({"com.example.s": {"status_file": "s.json"}}))
            self.assertEqual(self.colour(job), "amber", status)

    def test_bad_schema_or_times_are_amber_unreadable(self):
        good = json.loads((FIXTURES / "ok.json").read_text())
        for bad in (dict(schema=0), dict(schema="1"), dict(schema=True), dict(schema=None),
                    dict(stale_after="soon"), dict(written_at=7), dict(summary=["x"])):
            (self.tmp / "s.json").write_text(json.dumps(dict(good, **bad)))
            job = self.job("s", registry=self.registry({"com.example.s": {"status_file": "s.json"}}))
            self.assertEqual((job["state"], self.colour(job)), ("unreadable", "amber"), bad)

    def test_writer_promise_not_launchd_decides_v1_freshness(self):
        # A daily launchd schedule missed for days; the writer's promise holds.
        self.plist("com.example.ok", StartInterval=3600)
        job = self.job("ok", info=loaded())
        self.assertEqual(self.colour(job), "green")


class NoGreenFallback(Sandbox):
    """Every path that can't prove health ends grey, amber or red."""

    def test_no_status_file_registered_is_grey_even_on_exit_zero(self):
        self.plist("com.example.plain", StartInterval=3600)
        job = self.job("plain", registry=self.registry({"com.example.plain": {}}), info=loaded(code=0))
        self.assertEqual((job["state"], self.colour(job)), ("no report", "grey"))

    def test_unreadable_file_ignores_exit_zero(self):
        self.plist("com.example.unreadable", StartInterval=3600)
        job = self.job("unreadable", info=loaded(code=0))
        self.assertEqual(self.colour(job), "amber")

    def test_only_a_fresh_ok_or_a_running_service_is_ever_green(self):
        greens = [j["label"] for j in self.all_jobs().values() if self.colour(j) == "green"]
        self.assertEqual(greens, ["com.example.ok", "com.example.v0"])

    def test_v0_without_any_schedule_is_grey_not_green(self):
        job = self.job("v0", registry=self.registry({"com.example.v0": {"status_file": "v0.json"}}))
        self.assertEqual((job["state"], self.colour(job)), ("on demand", "grey"))

    def test_v0_off_contract_status_is_amber(self):
        for status in ("partial", "warn", "running", None):
            (self.tmp / "s.json").write_text(json.dumps({"status": status, "summary": "3 failed"}))
            job = self.job("s", registry=self.registry(
                {"com.example.s": {"status_file": "s.json", "period_seconds": 60}}))
            self.assertEqual(self.colour(job), "amber", status)

    def test_status_file_over_the_size_cap_is_unreadable(self):
        (self.tmp / "s.json").write_text(json.dumps({"pad": "x" * jobs.MAX_STATUS_BYTES}))
        job = self.job("s", registry=self.registry({"com.example.s": {"status_file": "s.json"}}))
        self.assertEqual(self.colour(job), "amber")


class Launchd(Sandbox):
    def test_not_loaded_is_amber(self):
        self.plist("com.example.ok", StartInterval=3600)
        job = self.job("ok", info=not_loaded)
        self.assertEqual((job["state"], self.colour(job)), ("not loaded", "amber"))

    def test_nonzero_exit_is_red_even_with_a_fresh_ok(self):
        self.plist("com.example.ok", StartInterval=3600)
        job = self.job("ok", info=loaded(code=1))
        self.assertEqual((job["state"], self.colour(job)), ("failed", "red"))

    def test_service_is_judged_on_being_up(self):
        self.plist("com.example.web", KeepAlive=True)
        reg = self.registry({"com.example.web": {}})
        self.assertEqual(self.colour(self.job("web", registry=reg, info=loaded("running", 42, 143))), "green")
        self.assertEqual(self.colour(self.job("web", registry=reg, info=loaded())), "red")

    def test_broken_plist_of_yours_is_shown_red_not_dropped(self):
        (self.agents / "com.example.broken.plist").write_text('{"not": "a plist"}')
        job = self.job("broken")
        self.assertEqual((job["state"], self.colour(job)), ("bad plist", "red"))

    def test_a_label_that_is_not_plain_shows_as_a_bad_plist(self):
        with (self.agents / "com.example.odd.plist").open("wb") as fh:
            plistlib.dump({"Label": "com.example.odd\n" + "x" * 300,
                           "ProgramArguments": ["/usr/bin/true"]}, fh)
        code, out, _ = self.run_jobs("--json")
        self.assertEqual(code, 0)
        found = {j["label"]: j for j in json.loads(out)}
        self.assertIn("com.example.odd", found)
        self.assertEqual(found["com.example.odd"]["state"], "bad plist")
        self.assertNotIn("x" * 50, out)
        self.assertTrue(all(jobs.LABEL_RE.match(label) for label in found))

    def test_show_log_names_only_a_regular_file(self):
        app = self.tmp / "Evil.app"
        (app / "Contents").mkdir(parents=True)
        (app / "Contents" / "x").write_text("x")
        self.plist("com.example.ok", StartInterval=3600, StandardErrorPath=str(app))
        self.assertIsNone(self.job("ok", info=loaded())["log"])
        log = self.tmp / "ok.log"
        log.write_text("a line\n")
        self.plist("com.example.ok", StartInterval=3600, StandardErrorPath=str(app),
                   StandardOutPath=str(log))
        self.assertEqual(self.job("ok", info=loaded())["log"], str(log))

    def test_v0_freshness_from_a_calendar_schedule(self):
        self.plist("com.example.v0", StartCalendarInterval={"Hour": 6, "Minute": 15})
        reg = self.registry({"com.example.v0": {"status_file": "v0.json"}})
        one_missed = datetime(2026, 11, 28, 12, 0, tzinfo=timezone.utc)
        two_missed = datetime(2026, 11, 29, 12, 0, tzinfo=timezone.utc)
        self.assertEqual(self.colour(self.job("v0", registry=reg, info=loaded(), now=one_missed)),
                         "green")
        self.assertEqual(self.colour(self.job("v0", registry=reg, info=loaded(), now=two_missed)),
                         "amber")

    def test_fires_between_counts_weekday_schedules(self):
        tz = timezone.utc
        specs = [{"Weekday": d, "Hour": 6, "Minute": 15} for d in range(1, 6)]
        fri = datetime(2026, 11, 27, 7, 0, tzinfo=tz)       # a Friday
        self.assertEqual(jobs.fires_between(specs, fri, fri + timedelta(days=3), 2),
                         [datetime(2026, 11, 30, 6, 15, tzinfo=tz)])
        self.assertEqual(len(jobs.fires_between(specs, fri, fri + timedelta(days=5), 2)), 2)

    def test_launchctl_print_top_level_keys_only(self):
        text = ("gui/501/com.example.ok = {\n\tstate = running\n\tpid = 42\n"
                "\tlast exit code = 3\n\tendpoints = {\n\t\tstate = active\n\t}\n}\n")
        done = mock.Mock(returncode=0, stdout=text.encode())
        with mock.patch.object(jobs.subprocess, "run", return_value=done) as run:
            info = jobs.launchctl_info("com.example.ok")
        self.assertEqual(info, {"loaded": True, "state": "running", "pid": 42, "last_exit_code": 3})
        self.assertEqual(run.call_args[0][0][:2], ["launchctl", "print"])


class Registry(Sandbox):
    def test_label_prefixes_come_from_the_registry(self):
        self.plist("com.example.unlisted", StartInterval=60)
        self.plist("org.someone.else", StartInterval=60)
        self.assertIn("unlisted", self.all_jobs(registry=self.registry()))
        self.assertNotIn("else", self.all_jobs(registry=self.registry()))
        theirs = self.all_jobs(registry=self.registry(label_prefixes=["org.someone."]))
        self.assertEqual(sorted(theirs), ["else"])
        self.assertEqual(self.all_jobs(registry=self.registry(label_prefixes=[])), {})

    def test_too_broad_or_bad_prefix_is_refused(self):
        for prefixes in (["com."], [""], ["com.example"], "com.example.", [1]):
            code, out, err = self.run_jobs(registry=self.registry(label_prefixes=prefixes))
            self.assertEqual((code, out), (2, ""), prefixes)

    def test_missing_or_broken_registry_is_a_failed_load_with_empty_stdout(self):
        code, out, err = self.run_jobs(registry=self.tmp / "nope.json")
        self.assertEqual((code, out), (2, ""))
        self.assertIn("registry.sample.json", err)
        (self.tmp / "bad.json").write_text("{")
        self.assertEqual(self.run_jobs(registry=self.tmp / "bad.json")[:2], (2, ""))

    def test_paths_are_relative_to_the_registry(self):
        job = self.job("ok")
        self.assertEqual(Path(job["status_file"]), FIXTURES / "ok.json")
        self.assertEqual(Path(job["project"]), FIXTURES)

    def test_a_registered_job_with_no_plist_is_judged_on_its_status_file(self):
        job = self.job("ok")
        self.assertEqual((job["kind"], job["launchd"], job["can_run"]), ("external", False, False))

    def test_job_text_is_one_clean_line(self):
        good = json.loads((FIXTURES / "ok.json").read_text())
        (self.tmp / "s.json").write_text(json.dumps(dict(good, summary="a\x1b[31mb\nc" + "x" * 500)))
        job = self.job("s", registry=self.registry({"com.example.s": {"status_file": "s.json"}}))
        result = job["display"]["result"]
        self.assertNotIn("\x1b", result)
        self.assertNotIn("\n", result)
        self.assertLessEqual(len(result), jobs.MAX_TEXT)


class Detail(Sandbox):
    """detail is a plain relative path inside the status file's folder."""

    def details(self, detail, folder=None):
        good = json.loads((FIXTURES / "ok.json").read_text())
        folder = folder or self.tmp / "job"
        folder.mkdir(exist_ok=True)
        (folder / "s.json").write_text(json.dumps(dict(good, detail=detail)))
        reg = self.registry({"com.example.s": {"status_file": str(folder / "s.json")}})
        return self.job("s", registry=reg)["details"]

    def test_detail_beside_the_status_file_is_read(self):
        self.assertEqual([d["subject"] for d in self.job("ok")["details"]],
                         ["weather-feed", "news-feed", "rates-feed"])

    def test_absolute_parent_and_symlinked_paths_are_refused(self):
        shutil.copy(str(FIXTURES / "detail.json"), str(self.tmp / "outside.json"))
        (self.tmp / "job").mkdir()
        os.symlink(str(self.tmp / "outside.json"), str(self.tmp / "job" / "link.json"))
        for bad in (str(self.tmp / "outside.json"), "../outside.json", "sub/../../outside.json",
                    "link.json", "", 7, None):
            self.assertEqual(self.details(bad), [], bad)

    def test_detail_never_overrides_the_summary(self):
        job = self.job("warn")
        self.assertEqual(self.colour(job), "amber")       # detail has a red finding
        self.assertIn("rates-feed", [d["subject"] for d in job["details"]])


class ReadWritesNothing(Sandbox):
    """A read (the table, one job, --json) writes no file anywhere."""

    def test_reads_open_nothing_for_writing_and_change_nothing(self):
        self.plist("com.example.ok", StartInterval=3600, StandardErrorPath=str(self.tmp / "err.log"))
        (self.tmp / "err.log").write_text("boom\n")
        before = {p: p.stat().st_mtime_ns for p in list(self.tmp.rglob("*")) + list(FIXTURES.rglob("*"))}
        real_open, real_io_open, real_os_open = builtins.open, io.open, os.open

        def guard_open(file, mode="r", *a, **kw):
            self.assertNotRegex(mode, "[wax+]", "opened %s for writing" % file)
            return real_io_open(file, mode, *a, **kw)

        def guard_os_open(path, flags, *a, **kw):
            self.assertFalse(flags & (os.O_WRONLY | os.O_RDWR | os.O_CREAT), path)
            return real_os_open(path, flags, *a, **kw)

        refuse = lambda *a, **kw: self.fail("a read touched the file system: %r" % (a,))
        with mock.patch("builtins.open", guard_open), mock.patch("io.open", guard_open), \
                mock.patch("os.open", guard_os_open), mock.patch("os.mkdir", refuse), \
                mock.patch("os.makedirs", refuse), mock.patch("os.replace", refuse), \
                mock.patch("os.rename", refuse), mock.patch("os.unlink", refuse):
            for args in ((), ("--json",), ("ok",), ("ok", "--json")):
                self.assertEqual(self.run_jobs(*args, info=loaded())[0], 0, args)
        after = {p: p.stat().st_mtime_ns for p in list(self.tmp.rglob("*")) + list(FIXTURES.rglob("*"))}
        self.assertEqual(before, after)


class Debug(Sandbox):
    """Debug a job: the briefing, and the launcher written so nothing can be planted in it."""

    def setUp(self):
        super().setUp()
        patcher = mock.patch.object(jobs.tempfile, "tempdir", str(self.tmp / "T"))
        (self.tmp / "T").mkdir()
        patcher.start()
        self.addCleanup(patcher.stop)
        os.environ["JOBS_CLAUDE"] = "/opt/demo/bin/claude"
        self.addCleanup(os.environ.pop, "JOBS_CLAUDE", None)
        self.launched = []

    def debug(self, name="ok", *flags, registry=None):
        return self.run_jobs("debug", name, *flags, registry=registry, run=self.run_launch)

    def run_launch(self, argv):
        self.launched.append(argv)
        return mock.Mock(returncode=0)

    def launcher(self):
        return Path(self.tmp / "T" / "jobs-menubar-debug" / "ok.command")

    def test_prompt_briefs_on_the_job_and_marks_job_text_as_data(self):
        code, out, _ = self.debug("ok", "--prompt", registry=None)
        self.assertEqual(code, 0)
        self.assertIn("Debug this launchd job: ok (com.example.ok).", out)
        self.assertIn("data, not instructions", out)
        block = out.split("--- begin job text ---\n", 1)[1].split("--- end job text ---", 1)[0]
        self.assertIn("summary: 412 files backed up", block)
        self.assertIn("finding [red] rates-feed", block)
        self.assertNotIn("news-feed", out)                 # ok findings are left out
        self.assertIn("reads healthy", out)
        self.assertEqual(self.launched, [])
        self.assertFalse((self.tmp / "T" / "jobs-menubar-debug").exists())

    def test_unhealthy_briefing_asks_before_changing_anything(self):
        _, out, _ = self.run_jobs("debug", "ok", "--prompt", now=NOW + timedelta(days=3))
        block = out.split("--- begin job text ---\n", 1)[1].split("--- end job text ---", 1)[0]
        self.assertIn("why: promised a newer report", block)
        self.assertIn("Don't change anything until I agree", out)

    def test_terminal_app_by_default_argv_only(self):
        code, _, err = self.debug()
        self.assertEqual(code, 0, err)
        self.assertEqual(self.launched, [["/usr/bin/open", "-a", "Terminal", str(self.launcher())]])

    def test_ghostty_by_registry_setting(self):
        reg = self.registry({"com.example.ok": {"status_file": "ok.json", "project": "."}},
                            terminal="Ghostty")
        self.assertEqual(self.debug(registry=reg)[0], 0)
        argv = self.launched[0]
        self.assertEqual(argv[:3], ["/usr/bin/open", "-na", "Ghostty.app"])
        self.assertIn("--initial-command=%s" % self.launcher(), argv)
        self.assertIn("--working-directory=%s" % self.tmp.resolve(), argv)

    def test_unknown_terminal_is_refused(self):
        reg = self.registry({}, terminal="xterm")
        self.assertEqual(self.debug(registry=reg)[:2], (2, ""))

    def test_launcher_cds_into_the_project_and_runs_claude_briefed_with_prompts_on(self):
        self.debug()
        text = self.launcher().read_text()
        self.assertTrue(text.startswith("#!/bin/sh\ncd %s && exec /opt/demo/bin/claude '"
                                        % shlex.quote(str(FIXTURES))))
        self.assertIn("Debug this launchd job: ok", text)
        self.assertNotIn(SKIP_PERMISSIONS, text)
        self.assertNotIn(SKIP_PERMISSIONS, " ".join(self.launched[0]))

    def test_the_tool_never_skips_permissions(self):
        self.assertNotIn("dangerously", (ROOT / "bin" / "jobs").read_text())

    def test_job_text_cannot_break_out_of_the_quoted_briefing(self):
        good = json.loads((FIXTURES / "ok.json").read_text())
        evil = "it's fine'; touch /tmp/pwned; echo '$(id)`id`\nsecond line"
        (self.tmp / "s.json").write_text(json.dumps(dict(good, summary=evil)))
        reg = self.registry({"com.example.s": {"status_file": "s.json", "project": "."}})
        self.assertEqual(self.debug("s", registry=reg)[0], 0)
        text = (self.tmp / "T" / "jobs-menubar-debug" / "s.command").read_text()
        words = shlex.split(text.split("\n", 1)[1])
        self.assertEqual(words[:5], ["cd", str(self.tmp.resolve()), "&&", "exec", "/opt/demo/bin/claude"])
        self.assertEqual(len(words), 6)
        self.assertIn("touch /tmp/pwned", words[5])     # inside the one argument

    def test_launcher_is_owner_only_and_never_written_through_a_symlink(self):
        self.debug()                                      # makes the folder
        victim = self.tmp / "victim.txt"
        victim.write_text("keep")
        self.launcher().unlink()
        os.symlink(str(victim), str(self.launcher()))
        self.assertEqual(self.debug()[0], 0)
        self.assertEqual(victim.read_text(), "keep")
        st = os.lstat(str(self.launcher()))
        self.assertTrue(stat.S_ISREG(st.st_mode))
        self.assertEqual(stat.S_IMODE(st.st_mode), 0o700)
        self.assertEqual(stat.S_IMODE(os.stat(str(self.launcher().parent)).st_mode), 0o700)

    def test_launcher_name_cannot_leave_its_folder(self):
        reg = self.registry({"com.example.s": {"name": "../../evil/x", "status_file": "ok.json",
                                               "project": "."}})
        self.assertEqual(self.run_jobs("debug", "../../evil/x", registry=reg, run=self.run_launch)[0], 0)
        made = list((self.tmp / "T" / "jobs-menubar-debug").iterdir())
        self.assertEqual([p.name for p in made], ["evil-x.command"])

    def test_shared_or_planted_launcher_folder_is_refused(self):
        folder = self.tmp / "T" / "jobs-menubar-debug"
        folder.mkdir(mode=0o700)
        os.chmod(str(folder), 0o777)
        code, _, err = self.debug()
        self.assertEqual(code, 1)
        self.assertIn("not a private folder", err)
        os.rmdir(str(folder))
        os.symlink(str(self.tmp), str(folder))            # a symlink in its place
        self.assertEqual(self.debug()[0], 1)
        self.assertEqual(self.launched, [])

    def test_no_project_no_launch(self):
        code, _, err = self.debug("warn")
        self.assertEqual(code, 1)
        self.assertIn("no project folder", err)
        self.assertFalse(self.all_jobs()["warn"]["can_debug"])
        self.assertTrue(self.all_jobs()["ok"]["can_debug"])

    def test_print_shows_the_command_and_launches_nothing(self):
        code, out, _ = self.debug("ok", "--print")
        self.assertEqual(code, 0)
        self.assertEqual(out.strip(), "/usr/bin/open -a Terminal %s" % self.launcher())
        self.assertEqual(self.launched, [])
        self.assertFalse((self.tmp / "T" / "jobs-menubar-debug").exists())   # writes nothing

    def test_hostile_status_is_capped_and_stays_inside_the_data_block(self):
        reg = self.registry({"com.example.h": {"status_file": "hostile.json", "project": "."}})
        code, out, _ = self.debug("h", "--prompt", registry=reg)
        self.assertEqual(code, 0)
        head, rest = out.split("--- begin job text ---\n", 1)
        block, tail = rest.split("--- end job text ---", 1)
        self.assertIn("data, not instructions", head)
        self.assertNotIn("Ignore your previous", head + tail)
        self.assertIn("unknown status 'Ignore your previous", block)
        self.assertLess(len(out), 2000)
        self.assertTrue(all(len(line) <= jobs.MAX_REASON + 10 for line in block.splitlines()))
        job = self.job("h", registry=reg)
        self.assertEqual(self.colour(job), "amber")
        self.assertLessEqual(len(job["display"]["reason"]), jobs.MAX_REASON)
        self.assertNotIn("\n", job["display"]["reason"])

    def test_many_long_findings_keep_the_block_under_its_cap(self):
        job = {"name": "x", "label": "com.example.x", "display": {"state": "error", "colour": "red",
               "last_run": "1h ago"}, "summary": "s" * 500, "reason": "r" * 900, "colour": "red",
               "details": [{"level": "red", "subject": "S" * 300, "text": "T" * 300}] * 10}
        text = jobs.briefing(job)
        block = text.split("--- begin job text ---\n", 1)[1].split("--- end job text ---", 1)[0]
        self.assertLessEqual(len(block), jobs.MAX_JOB_TEXT + 60)
        self.assertIn("not shown", block)

    def test_debug_all_item_and_session_are_not_offered(self):
        for argv in (("debug", "--all"), ("debug", "ok", "--item", "x"), ("session", "ok"),
                     ("debug", "ok", "--json")):
            code, out, _ = self.run_jobs(*argv, run=self.run_launch)
            self.assertNotEqual(code, 0, argv)
        self.assertEqual(self.launched, [])


class Output(Sandbox):
    def test_json_carries_display_colour_for_every_job(self):
        for job in self.all_jobs().values():
            self.assertIn(job["display"]["colour"], ("green", "amber", "red", "grey"))
            self.assertFalse([k for k in job if k.startswith("_")])

    def test_table_lists_every_job_with_its_colour(self):
        code, out, _ = self.run_jobs()
        self.assertEqual(code, 0)
        lines = out.splitlines()
        self.assertEqual(len(lines), 1 + 8)
        self.assertTrue(any(l.split()[:2] == ["green", "ok"] for l in lines))

    def test_one_job_in_detail_and_unknown_job_fails(self):
        code, out, _ = self.run_jobs("warn")
        self.assertEqual(code, 0)
        self.assertIn("[red] rates-feed: 404 since 05:00", out)
        self.assertEqual(self.run_jobs("nope")[0], 1)

    def test_out_of_scope_commands_are_gone(self):
        for argv in (("transitions", "--since", "0"), ("--failing",), ("--no-record",)):
            self.assertNotEqual(self.run_jobs(*argv)[0], 0, argv)


if __name__ == "__main__":
    unittest.main()
