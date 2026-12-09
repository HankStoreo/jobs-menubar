// DecodeCheck.swift - checks that the app reads bin/jobs the way bin/jobs
// means it. Compiled with app/Sources/Model.swift by run.sh, which passes the
// path of `bin/jobs --json` output over tests/fixtures at the fixtures' noon.
//
// Checks: every fixture decodes; each dot is the colour bin/jobs gave, per
// the contract's reader table; nothing unknown turns green; actions follow
// can_run, can_debug and the label rule; a failed load is a failed load; the
// menu bar dot is the worst job; the panel's cards, search, row notes and
// findings follow display.colour.

import Foundation

@main
struct DecodeCheck {
    static var failures = 0
    static var checks = 0

    static func check(_ ok: Bool, _ what: String) {
        checks += 1
        if !ok {
            failures += 1
            print("FAIL: \(what)")
        }
    }

    static func decode(_ json: String) -> Load {
        decodeJobs(stdout: Data(json.utf8), exitCode: 0, stderr: "")
    }

    /// One job as bin/jobs writes it, with the fields a test varies.
    static func jobJSON(label: String = "com.example.x", colour: String = "green",
                        canRun: Bool = false, canDebug: Bool = false, log: String? = nil) -> String {
        let logValue = log.map { "\"\($0)\"" } ?? "null"
        return """
        {"label": "\(label)", "name": "x", "purpose": null, "kind": "scheduled",
         "loaded": true, "running": false, "log": \(logValue), "project": null,
         "details": [], "can_run": \(canRun), "can_debug": \(canDebug),
         "display": {"colour": "\(colour)", "state": "ok", "result": null,
                     "reason": null, "last_run": "1h ago"}}
        """
    }

    static func main() {
        guard CommandLine.arguments.count == 2,
              let data = FileManager.default.contents(atPath: CommandLine.arguments[1]) else {
            print("usage: decodecheck <bin/jobs --json output>")
            exit(2)
        }

        // 1. The fixtures, as bin/jobs judged them.
        guard case .jobs(let jobs) = decodeJobs(stdout: data, exitCode: 0, stderr: "") else {
            print("FAIL: fixture output did not decode")
            exit(1)
        }
        let expected: [String: Dot] = [
            "com.example.ok": .green,            // status ok, fresh
            "com.example.v0": .green,            // v0 ok, inside period_seconds
            "com.example.warn": .amber,          // status warn
            "com.example.unreadable": .amber,    // not a usable status file
            "com.example.newer-schema": .amber,  // schema 2
            "com.example.error": .red,           // status error
            "com.example.stale": .red,           // past stale_after by a second interval
            "com.example.missing": .grey,        // no report yet
        ]
        check(jobs.count == expected.count, "fixtures give \(expected.count) jobs, got \(jobs.count)")
        for job in jobs {
            check(Dot(rawValue: job.display.colour) != nil,
                  "\(job.label): display.colour \(job.display.colour) is one of the four")
            check(job.dot == expected[job.label], "\(job.label): dot \(job.dot), expected \(String(describing: expected[job.label]))")
        }
        let byLabel = Dictionary(uniqueKeysWithValues: jobs.map { ($0.label, $0) })
        if let ok = byLabel["com.example.ok"] {
            check(ok.details.count == 3, "ok: three findings from detail.json")
            check(ok.canDebug && !ok.canRun, "ok: can_debug (project set), not can_run (not loaded)")
            check(actions(for: ok) == [.debug], "ok: Debug only, got \(actions(for: ok))")
        }
        if let missing = byLabel["com.example.missing"] {
            check(actions(for: missing).isEmpty, "missing: no actions")
        }

        // 2. Colours: unknown is amber, never green; findings levels map the same way.
        check(Dot(colour: "blue") == .amber, "unknown colour reads amber")
        check(Dot(colour: "") == .amber, "empty colour reads amber")
        check(Dot(colour: "GREEN") == .amber, "colour match is exact")
        check(Dot(colour: "info") == .amber && Dot(colour: "ok") == .amber,
              "only the four colour names map to themselves")
        if case .jobs(let j) = decode("[\(jobJSON(colour: "purple"))]") {
            check(j.first?.dot == .amber, "a job with an unknown colour shows amber")
        } else {
            check(false, "a job with an unknown colour still decodes")
        }

        // 3. Actions.
        if case .jobs(let j) = decode("[\(jobJSON(canRun: true, canDebug: true, log: "/tmp/x.log"))]") {
            check(actions(for: j[0]) == [.runNow, .showLog, .debug], "all three when allowed")
        }
        if case .jobs(let j) = decode("[\(jobJSON(label: "../evil", canRun: true, canDebug: true))]") {
            check(actions(for: j[0]).isEmpty, "a label bin/jobs wouldn't accept gets no actions")
        }
        if case .jobs(let j) = decode("[\(jobJSON(label: "-x", canRun: true))]") {
            check(!actions(for: j[0]).contains(.runNow), "a label can't start with a dash")
        }
        check(isLabel("com.example.backup-notes") && !isLabel("a b") && !isLabel("a/b") && !isLabel(""),
              "label rule")

        // 4. Failed loads.
        if case .failed(let why) = decodeJobs(stdout: Data(), exitCode: 2,
                                              stderr: "jobs: no registry at /x\nmore\n") {
            check(why == "jobs: no registry at /x", "failed load shows bin/jobs's first stderr line")
        } else {
            check(false, "exit 2 with empty stdout is a failed load")
        }
        if case .failed = decodeJobs(stdout: Data("[]".utf8), exitCode: 1, stderr: "") {} else {
            check(false, "a non-zero exit is a failed load even with output")
        }
        if case .failed = decode("[{\"label\": \"x\"}]") {} else {
            check(false, "a job missing its display is a failed load, not a guess")
        }
        if case .failed = decode("not json") {} else { check(false, "garbage is a failed load") }

        // 5. The menu bar dot.
        func roll(_ colours: [String]) -> Dot {
            overall(decode("[" + colours.map { jobJSON(colour: $0) }.joined(separator: ",") + "]"))
        }
        check(roll(["green", "green"]) == .green, "all green is green")
        check(roll(["green", "grey"]) == .grey, "green only when every job is green")
        check(roll(["grey", "amber", "green"]) == .amber, "amber beats grey")
        check(roll(["amber", "red", "green"]) == .red, "red beats everything")
        check(roll([]) == .grey, "no jobs is grey")
        check(overall(.failed("x")) == .amber, "a failed load is amber")
        check(overall(.jobs(jobs)) == .red, "the fixtures roll up to red")

        // 6. Where the tool is.
        check(toolPath(environment: ["JOBS_TOOL": "/a/jobs"], info: ["JobsToolPath": "/b/jobs"]) == "/a/jobs",
              "JOBS_TOOL wins")
        check(toolPath(environment: [:], info: ["JobsToolPath": "/b/jobs"]) == "/b/jobs", "Info.plist path")
        check(toolPath(environment: [:], info: nil) == nil, "no tool is nil, not a guess")

        // 7. The panel's cards: red, amber and unknown need attention (red first);
        //    grey and green don't; Scheduled is A-Z by name, whatever its last run.
        func job(_ name: String, _ colour: String, kind: String = "scheduled", lastRun: String? = nil,
                 summary: String? = nil, result: String? = nil, running: Bool = false) -> String {
            let q = { (s: String?) in s.map { "\"\($0)\"" } ?? "null" }
            return """
            {"label": "com.example.\(name)", "name": "\(name)", "purpose": "does \(name)", "kind": "\(kind)",
             "loaded": true, "running": \(running), "log": null, "project": null, "summary": \(q(summary)),
             "last_run": \(q(lastRun)), "details": [], "can_run": false, "can_debug": false,
             "display": {"colour": "\(colour)", "state": "x", "result": \(q(result)),
                         "reason": null, "last_run": "shown"}}
            """
        }
        let panelJSON = "[" + [
            job("b-amber", "amber"), job("a-red", "red"), job("odd", "purple"),
            job("old", "green", lastRun: "2026-11-01T06:00:00+00:00"),
            job("new", "green", lastRun: "2026-11-27T06:00:00+00:00", summary: "12 done"),
            job("never", "grey"), job("svc", "green", kind: "service", running: true),
        ].joined(separator: ",") + "]"
        let panel = decode(panelJSON).jobs
        let cards = Cards(panel)
        check(cards.attention.map(\.name) == ["a-red", "b-amber", "odd"],
              "Needs attention: red first, unknown colour included, got \(cards.attention.map(\.name))")
        check(cards.scheduled.map(\.name) == ["never", "new", "old"],
              "Scheduled: A-Z by name, whatever its last run, grey not attention, got \(cards.scheduled.map(\.name))")
        check(cards.services.map(\.name) == ["svc"], "Services: the service")
        check(Cards(jobs).attention.allSatisfy { $0.dot != .green && $0.dot != .grey },
              "fixtures: no green or grey job in Needs attention")
        check(Cards(jobs).scheduled.allSatisfy { $0.dot == .green || $0.dot == .grey },
              "fixtures: every red or amber job is in Needs attention")
        check(decode(panelJSON).attention.count == 3, "footer counts what needs attention")
        check(!Dot.grey.needsAttention && !Dot.green.needsAttention && Dot(colour: "x").needsAttention,
              "grey and green don't need attention; unknown does")

        // 8. Search, row notes, the time column, findings.
        let byName = Dictionary(uniqueKeysWithValues: panel.map { ($0.name, $0) })
        if let new = byName["new"], let red = byName["a-red"], let svc = byName["svc"] {
            check(matches(new, "") && matches(new, "NEW") && matches(new, "does new") && matches(new, "example.new"),
                  "search: empty matches all; name, purpose and label, any case")
            check(!matches(new, "zzz"), "search: no match")
            check(rowNote(for: new) == "12 done", "a healthy row's note is its summary")
            check(rowAccessibilityLabel(for: new) == "\(new.name), \(new.display.state), 12 done",
                  "a row reads to VoiceOver as name, state, note")
            check(rowNote(for: red) == nil, "a row with no result has no note")
            check(timeTail(for: new) == "shown", "the time column is bin/jobs's own string")
            check(timeTail(for: svc) == "running", "a running service says so")
        } else {
            check(false, "panel jobs decode")
        }
        if let ok = byLabel["com.example.ok"] {
            check(ok.flagged.allSatisfy { $0.level == "red" || $0.level == "amber" } && ok.flagged.count == 2,
                  "opened detail lists only red and amber findings, got \(ok.flagged.count)")
        }

        print("\(checks - failures)/\(checks) checks pass")
        exit(failures == 0 ? 0 : 1)
    }
}
