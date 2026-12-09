// Model.swift - what the panel knows about jobs, with no AppKit in it.
//
// The app shows what `bin/jobs --json` says and decides nothing about health
// itself: every colour comes from the job's display.colour. This file decodes
// that output, rolls the jobs up into one colour for the menu bar, says which
// actions a job offers, and sorts the jobs into the panel's cards. The decode
// check (app/tests) compiles it alone.

import Foundation

/// A job's dot. Anything bin/jobs might add later reads as amber: an unknown
/// colour is never shown as green.
enum Dot: String {
    case green, amber, red, grey

    init(colour: String) {
        self = Dot(rawValue: colour) ?? .amber
    }

    /// Red and amber, and anything unknown (which reads amber): the jobs that
    /// go to the panel's Needs attention card. Grey (no report yet, or on
    /// demand) doesn't need attention, and isn't green either.
    var needsAttention: Bool { self == .red || self == .amber }

    /// For the menu bar roll-up: green only if every job is green.
    var rank: Int {
        switch self {
        case .green: return 0
        case .grey: return 1
        case .amber: return 2
        case .red: return 3
        }
    }
}

struct Finding: Decodable {
    let kind: String
    let level: String
    let subject: String
    let text: String
}

/// Render-ready strings from bin/jobs, so the app formats nothing itself.
struct Display: Decodable {
    let colour: String
    let state: String
    let result: String?
    let reason: String?
    let lastRun: String
}

struct Job: Decodable {
    let label: String
    let name: String
    let purpose: String?
    let kind: String
    let loaded: Bool
    let running: Bool
    let log: String?
    let project: String?
    /// The status file's one-line summary, when it has one.
    let summary: String?
    /// When the job last ran (ISO 8601). Not shown: every time the panel
    /// shows is bin/jobs's own string (display.last_run).
    let lastRun: String?
    let details: [Finding]
    let canRun: Bool
    let canDebug: Bool
    let display: Display

    var dot: Dot { Dot(colour: display.colour) }

    /// A job's red and amber findings, ten at most, for its opened detail.
    var flagged: [Finding] {
        Array(details.filter { $0.level == "red" || $0.level == "amber" }.prefix(10))
    }
}

enum Action: Equatable {
    case runNow, showLog, debug
}

/// The same shape bin/jobs accepts for a launchd label. A label that fails it
/// is never handed to launchctl or to `jobs debug`.
func isLabel(_ s: String) -> Bool {
    s.range(of: "^[A-Za-z0-9][A-Za-z0-9._-]*$", options: .regularExpression) != nil
}

/// What a job's submenu offers. bin/jobs decides can_run (loaded, not a
/// KeepAlive service) and can_debug (it has a project folder); the app only
/// adds the label check, and Show log needs a log file.
func actions(for job: Job) -> [Action] {
    var out: [Action] = []
    if job.canRun && isLabel(job.label) { out.append(.runNow) }
    if job.log != nil { out.append(.showLog) }
    if job.canDebug && isLabel(job.label) { out.append(.debug) }
    return out
}

enum Load {
    case jobs([Job])
    case failed(String)
}

/// One `bin/jobs --json` run, decoded. A non-zero exit or empty output is a
/// failed load (bin/jobs exits 2 with empty stdout when the registry can't be
/// read), never an empty menu.
func decodeJobs(stdout: Data, exitCode: Int32, stderr: String) -> Load {
    let firstLine = stderr.split(separator: "\n").first.map(String.init)
    guard exitCode == 0, !stdout.isEmpty else {
        return .failed(firstLine ?? "bin/jobs exited \(exitCode) with no output")
    }
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    do {
        return .jobs(try decoder.decode([Job].self, from: stdout))
    } catch {
        return .failed("bin/jobs output couldn't be read (\(error.localizedDescription))")
    }
}

/// The menu bar's one dot: the worst job. A failed load is amber; no jobs
/// at all is grey.
func overall(_ load: Load) -> Dot {
    switch load {
    case .failed:
        return .amber
    case .jobs(let jobs):
        return jobs.map(\.dot).max { $0.rank < $1.rank } ?? .grey
    }
}

extension Load {
    var jobs: [Job] {
        if case .jobs(let list) = self { return list }
        return []
    }

    var problem: String? {
        if case .failed(let why) = self { return why }
        return nil
    }

    /// The jobs the footer counts as needing attention.
    var attention: [Job] { jobs.filter { $0.dot.needsAttention } }
}

/// The panel's cards. Every job that needs attention goes to Needs attention,
/// red before amber; the rest go to Scheduled and Services. Every card is A-Z
/// by name and shown whole: a long list is found by name or by search.
struct Cards {
    var attention: [Job] = []
    var scheduled: [Job] = []
    var services: [Job] = []

    init(_ jobs: [Job]) {
        attention = jobs.filter { $0.dot.needsAttention }.sorted {
            $0.dot.rank != $1.dot.rank ? $0.dot.rank > $1.dot.rank : byName($0, $1)
        }
        let rest = jobs.filter { !$0.dot.needsAttention }
        scheduled = rest.filter { $0.kind != "service" }.sorted(by: byName)
        services = rest.filter { $0.kind == "service" }.sorted(by: byName)
    }
}

func byName(_ a: Job, _ b: Job) -> Bool {
    a.name.localizedStandardCompare(b.name) == .orderedAscending
}

/// The search box: a job matches on its name, label or purpose, any case.
/// An empty query matches everything.
func matches(_ job: Job, _ query: String) -> Bool {
    let q = query.trimmingCharacters(in: .whitespaces)
    if q.isEmpty { return true }
    return [job.name, job.label, job.purpose ?? ""].contains { $0.localizedCaseInsensitiveContains(q) }
}

/// The short note after a row's name: what is wrong when the job needs
/// attention, else its own one-line summary.
func rowNote(for job: Job) -> String? {
    let note = job.dot.needsAttention ? job.display.result : job.summary
    return note.flatMap { $0.isEmpty ? nil : $0 }
}

/// What VoiceOver reads for a row: "name, state, note".
func rowAccessibilityLabel(for job: Job) -> String {
    ([job.name, job.display.state] + [rowNote(for: job)].compactMap { $0 }).joined(separator: ", ")
}

/// The row's right-hand column: when it last ran, or what a service is doing.
func timeTail(for job: Job) -> String {
    if job.kind == "service" { return job.running ? "running" : job.display.state }
    if job.running { return "running…" }
    return job.display.lastRun
}

/// Where bin/jobs is: $JOBS_TOOL, else the path build.sh wrote into Info.plist.
func toolPath(environment: [String: String], info: [String: Any]?) -> String? {
    if let env = environment["JOBS_TOOL"], !env.isEmpty { return env }
    return info?["JobsToolPath"] as? String
}

/// Runs a program with argv (never a shell) and returns its exit code,
/// stdout and stderr.
func run(_ executable: String, _ arguments: [String]) -> (code: Int32, out: Data, err: String) {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: executable)
    task.arguments = arguments
    let out = Pipe(), err = Pipe()
    task.standardOutput = out
    task.standardError = err
    task.standardInput = FileHandle.nullDevice
    do {
        try task.run()
    } catch {
        return (127, Data(), "couldn't start \(executable): \(error.localizedDescription)")
    }
    // Drain stderr alongside stdout so neither pipe can fill and stall the child.
    var errData = Data()
    let group = DispatchGroup()
    group.enter()
    DispatchQueue.global().async {
        errData = err.fileHandleForReading.readDataToEndOfFile()
        group.leave()
    }
    let outData = out.fileHandleForReading.readDataToEndOfFile()
    group.wait()
    task.waitUntilExit()
    return (task.terminationStatus, outData, String(decoding: errData, as: UTF8.self))
}
