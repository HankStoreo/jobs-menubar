// main.swift - Jobs, a menu bar front end for bin/jobs.
//
// One dot in the menu bar, coloured by the worst job (green only when every
// job is green). Clicking it opens the panel (Panel.swift): one row per job,
// each with its own dot, sorted into Needs attention, Scheduled and Services.
// A job offers at most three actions:
//
//   Run now   `launchctl kickstart gui/<uid>/<label>`, only when bin/jobs says
//             can_run (the job is loaded and isn't a KeepAlive service)
//   Show log  opens the job's log file in its default app (Console)
//   Debug     `bin/jobs debug <label>`, only when bin/jobs says can_debug: a
//             terminal opens in the job's project with Claude briefed on it,
//             permission prompts on
//
// Everything runs with argv, never a shell. The app writes no files (bar the
// PNGs `--snapshot` is asked for) and opens no ports. Health is bin/jobs's
// call: the app shows display.colour as given.

import AppKit
import SwiftUI

let refreshSeconds: TimeInterval = 120

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let tool = toolPath(environment: ProcessInfo.processInfo.environment,
                                info: Bundle.main.infoDictionary)
    private let model = PanelModel()
    private var panel: JobsPanel!
    private var refreshing = false
    private var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.actions = panelActions()
        panel = JobsPanel(root: PanelView(model: model))
        panel.onHide = { [weak self] in
            self?.statusItem.button?.highlight(false)
            self?.model.query = ""  // each open starts with every job showing
        }
        statusItem.button?.target = self
        statusItem.button?.action = #selector(toggle(_:))
        statusItem.button?.toolTip = "Jobs"
        paint()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: refreshSeconds, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    // MARK: loading

    private func refresh() {
        guard !refreshing else { return }
        guard let tool = tool else {
            apply(.failed("No bin/jobs: rebuild with app/build.sh or set JOBS_TOOL"))
            return
        }
        refreshing = true
        DispatchQueue.global(qos: .utility).async {
            let result = run(tool, ["--json"])
            let decoded = decodeJobs(stdout: result.out, exitCode: result.code, stderr: result.err)
            DispatchQueue.main.async {
                self.refreshing = false
                self.apply(decoded)
            }
        }
    }

    private func apply(_ load: Load) {
        model.load = load
        model.checked = Date()
        if let opened = model.opened, !load.jobs.contains(where: { $0.label == opened }) {
            model.opened = nil
        }
        paint()
    }

    private func refreshSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.refresh() }
    }

    // MARK: the panel

    /// Opens or closes the panel. It opens at once on the last read (two minutes
    /// old at most) and reads bin/jobs afresh behind it.
    @objc private func toggle(_ sender: NSStatusBarButton) {
        if panel.isVisible {
            panel.orderOut(nil)
            return
        }
        guard let window = sender.window else { return }
        model.entered = false  // the cards start hidden and settle in once the panel is up
        panel.show(below: window.convertToScreen(sender.convert(sender.bounds, to: nil)))
        DispatchQueue.main.async {
            sender.highlight(self.panel.isVisible)
            self.model.entered = true
        }
        hop(sender)
        refresh()
    }

    private func close() {
        if panel.isVisible { panel.orderOut(nil) }
    }

    /// What the panel's buttons run. Each looks the job up again in the current
    /// load and re-checks what it offers, so an action never runs on a job the
    /// last refresh dropped or changed.
    private func panelActions() -> PanelActions {
        var a = PanelActions()
        a.runNow = { [weak self] job in
            guard let self, let job = self.current(job, .runNow) else { return }
            self.background("Run now: \(job.name)") {
                run("/bin/launchctl", ["kickstart", "gui/\(getuid())/\(job.label)"])
            }
        }
        a.showLog = { [weak self] job in
            guard let self, let job = self.current(job, .showLog), let log = job.log else { return }
            self.close()
            openAsText(log)
        }
        a.debug = { [weak self] job in
            guard let self, let job = self.current(job, .debug), let tool = self.tool else { return }
            self.close()
            self.background("Debug: \(job.name)") { run(tool, ["debug", job.label]) }
        }
        a.refresh = { [weak self] in self?.refresh() }
        a.close = { [weak self] in self?.close() }
        a.quit = { NSApp.terminate(nil) }
        return a
    }

    private func current(_ job: Job, _ action: Action) -> Job? {
        guard let now = model.load.jobs.first(where: { $0.label == job.label }),
              actions(for: now).contains(action) else { return nil }
        return now
    }

    /// Runs off the main thread; a failure is shown, then the panel refreshes.
    private func background(_ what: String, _ work: @escaping () -> (code: Int32, out: Data, err: String)) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = work()
            DispatchQueue.main.async {
                if result.code != 0 {
                    let why = result.err.trimmingCharacters(in: .whitespacesAndNewlines)
                    self.alert(what, why.isEmpty ? "exit \(result.code)" : why)
                }
                self.refreshSoon()
            }
        }
    }

    private func alert(_ title: String, _ text: String) {
        close()
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }

    // MARK: the menu bar dot

    private func paint() {
        statusItem.button?.image = dotImage(overall(model.load))
    }

    /// The dot hops when the panel opens: up and down, a small squash as it
    /// lands, a smaller hop to settle. Each frame is drawn from the dot as it is
    /// now, so a refresh landing mid-hop isn't undone at the end.
    private func hop(_ button: NSStatusBarButton) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let start = Date()
        Timer.scheduledTimer(withTimeInterval: T.hopFrame, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            let p = min(Date().timeIntervalSince(start) / T.hopDuration, 1)
            let f = T.hop(at: p)
            button.image = dotImage(overall(self.model.load), dy: f.dy, sx: f.sx, sy: f.sy)
            if p >= 1 { timer.invalidate() }
        }
    }
}

/// The menu bar dot, on a canvas with room above and below it for the hop, so
/// at rest it sits centred; `dy`, `sx` and `sy` place one frame of the hop.
/// Show log: a regular file only, opened in Console (else TextEdit) as text, so a path
/// a plist names can't launch an app or a script.
func openAsText(_ path: String) {
    let file = URL(fileURLWithPath: path).resolvingSymlinksInPath()
    guard let type = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.type] as? FileAttributeType,
          type == .typeRegular else { return }
    let viewer = ["com.apple.Console", "com.apple.TextEdit"].lazy
        .compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }.first
    guard let viewer else { return }
    NSWorkspace.shared.open([file], withApplicationAt: viewer,
                            configuration: NSWorkspace.OpenConfiguration())
}

func dotImage(_ dot: Dot, diameter: CGFloat = 11, dy: CGFloat = 0, sx: CGFloat = 1, sy: CGFloat = 1) -> NSImage {
    let colour: NSColor
    switch dot {
    case .green: colour = .systemGreen
    case .amber: colour = .systemOrange
    case .red: colour = .systemRed
    case .grey: colour = .systemGray
    }
    let pad = T.hopHeight
    let size = NSSize(width: diameter + 2, height: diameter + 2 + 2 * pad)
    let image = NSImage(size: size, flipped: false) { _ in
        let w = diameter * sx, h = diameter * sy
        colour.setFill()
        NSBezierPath(ovalIn: NSRect(x: (size.width - w) / 2, y: pad + 1 + dy, width: w, height: h)).fill()
        return true
    }
    image.accessibilityDescription = "Jobs: \(dot.rawValue)"
    return image
}

// `--snapshot <dir> [<bin/jobs --json output>]`: draw the panel to PNGs and exit.
let args = CommandLine.arguments
if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
    _ = NSApplication.shared
    let tool = toolPath(environment: ProcessInfo.processInfo.environment, info: Bundle.main.infoDictionary)
    exit(Snapshot.render(to: args[i + 1], json: i + 2 < args.count ? args[i + 2] : nil, tool: tool) ? 0 : 1)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
