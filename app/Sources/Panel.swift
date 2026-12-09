// Panel.swift - the panel the menu bar dot opens.
//
// Search, then up to three cards: Needs attention, Scheduled and Services, each
// only when it has rows. Clicking a row opens its detail in place under it.
// The panel is a renderer: every colour and string comes from bin/jobs, and
// every action is the app's own (PanelActions, filled in by main.swift), so
// nothing here decides.

import AppKit
import SwiftUI

// MARK: - Window

/// A borderless panel under the menu bar dot. It closes when it loses focus or on Esc.
final class JobsPanel: NSPanel {
    private var top: CGFloat?
    var onHide: () -> Void = {}

    init<V: View>(root: V) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: T.panelWidth, height: T.listFallbackHeight),
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .popUpMenu
        hidesOnDeactivate = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false  // SwiftUI draws the shadow in the edge's colour
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        // Pinned to the top of the window: when the window changes height, the panel stays
        // put under the menu bar instead of being re-centred in the new frame.
        let host = NSHostingController(
            rootView: root.padding(T.panelMargin).frame(maxHeight: .infinity, alignment: .top))
        host.sizingOptions = .preferredContentSize
        contentViewController = host
    }

    override var canBecomeKey: Bool { true }

    func show(below icon: NSRect) {
        let size = contentViewController?.view.fittingSize ?? frame.size
        let screen = NSScreen.screens.first { $0.frame.contains(icon.origin) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? .zero
        let pinnedTop = icon.minY - T.tight + T.panelMargin
        top = pinnedTop
        let x = min(max(icon.midX - size.width / 2, visible.minX + T.gap),
                    visible.maxX - size.width - T.gap)
        setFrame(NSRect(x: x, y: pinnedTop - size.height, width: size.width, height: size.height),
                 display: true)
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
    }

    override func resignKey() {
        super.resignKey()
        orderOut(nil)
    }

    override func cancelOperation(_ sender: Any?) { orderOut(nil) }

    override func orderOut(_ sender: Any?) {
        super.orderOut(sender)
        onHide()
    }

    // Opening a job's detail changes the height; keep the top edge pinned under the menu bar.
    override func setFrame(_ r: NSRect, display: Bool) {
        var r = r
        if let top { r.origin.y = top - r.height }
        super.setFrame(r, display: display)
    }
}

// MARK: - Model and actions

/// What the panel can ask of the app. main.swift fills these in, and checks each
/// job again against the current load before it runs anything.
struct PanelActions {
    var runNow: (Job) -> Void = { _ in }
    var showLog: (Job) -> Void = { _ in }
    var debug: (Job) -> Void = { _ in }
    var refresh: () -> Void = {}
    var close: () -> Void = {}
    var quit: () -> Void = {}
}

final class PanelModel: ObservableObject {
    @Published var load: Load = .failed("Loading…")
    @Published var checked = Date()
    /// The label of the job whose detail is open under its row; one at a time.
    @Published var opened: String?
    /// False while the panel is being shown, so its cards can settle in (Entrance).
    @Published var entered = true
    /// The search; cleared each time the panel closes.
    @Published var query = ""
    var actions = PanelActions()
}

// MARK: - The panel

struct PanelView: View {
    @ObservedObject var model: PanelModel
    var scrolls = true
    @State private var listHeight: CGFloat = 0
    @State private var scrolled: CGFloat = 0
    @FocusState private var searching: Bool

    var maxHeight: CGFloat { T.listMaxHeight - T.searchChrome }

    var body: some View {
        VStack(spacing: 0) {
            search
            Rectangle().fill(T.hair).frame(height: T.hairline)
            if scrolls {
                // Sized to its content up to the screen's height in the same pass, so the
                // panel opens at its full height rather than growing once measured.
                ScrollView { list.background(measure) }
                    .coordinateSpace(name: "list")
                    .scrollIndicators(.never)
                    .frame(maxHeight: maxHeight)
                    .fixedSize(horizontal: false, vertical: true)
                    .overlay { fades }
            } else {
                list
            }
            Rectangle().fill(T.hair).frame(height: T.hairline)
            footer
        }
        .frame(width: T.panelWidth)
        .background(T.panel)
        .clipShape(RoundedRectangle(cornerRadius: T.radiusBox))
        .raised()
    }

    /// Typing goes straight here when the panel opens. Esc clears a query first, then closes.
    var search: some View {
        HStack(spacing: T.gap) {
            Image(systemName: "magnifyingglass").font(T.icon).foregroundStyle(T.iconInk)
            TextField("Search \(model.load.jobs.count) jobs", text: $model.query)
                .textFieldStyle(.plain).font(T.body).foregroundStyle(T.inkBody)
                .focused($searching)
                .onExitCommand { if model.query.isEmpty { model.actions.close() } else { model.query = "" } }
            if !model.query.isEmpty {
                Button { model.query = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(T.icon).foregroundStyle(T.iconInk)
                }
                .buttonStyle(.plain).help("Clear the search")
            }
        }
        .padding(.vertical, T.padFieldV).padding(.horizontal, T.gap)
        .background(RoundedRectangle(cornerRadius: T.radiusControl).fill(T.field))
        .overlay(RoundedRectangle(cornerRadius: T.radiusControl).strokeBorder(T.hair))
        .padding(T.padBox)
        .onChange(of: model.entered) { entered in if entered { searching = true } }
    }

    var list: some View {
        VStack(alignment: .leading, spacing: T.gap + 2) {
            if let problem = model.load.problem {
                VStack(alignment: .leading, spacing: T.tight) {
                    Heading(symbol: "exclamationmark.triangle", title: "Couldn't read jobs",
                            count: nil, tone: T.warn)
                    Text(problem).font(T.small).foregroundStyle(T.inkDim)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, T.padRowH).padding(.bottom, T.tight)
                }
                .tile()
            } else if model.load.jobs.isEmpty {
                Text("No jobs in the registry.").font(T.small).foregroundStyle(T.inkFaint)
                    .padding(.horizontal, T.padRowH).padding(.vertical, T.gap)
            } else {
                cards
            }
        }
        .padding(T.padBox)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(T.ground)
    }

    @ViewBuilder var cards: some View {
        let found = model.load.jobs.filter { matches($0, model.query) }
        let cards = Cards(found)
        if found.isEmpty {
            Text("No job matches “\(model.query)”.").font(T.small).foregroundStyle(T.inkFaint)
                .padding(.horizontal, T.padRowH).padding(.vertical, T.gap)
        }
        card("Needs attention", "exclamationmark.triangle", cards.attention, index: 0, tone: T.alert)
        card("Scheduled", "clock", cards.scheduled, index: 1)
        card("Services", "bolt.horizontal", cards.services, index: 2)
    }

    /// A debug column only when one of a card's rows has a debug button.
    func debugSlot(_ jobs: [Job]) -> Bool { jobs.contains(where: showsDebugButton) }

    @ViewBuilder func rows(_ jobs: [Job]) -> some View {
        let slot = debugSlot(jobs)
        ForEach(jobs, id: \.label) { JobRow(job: $0, model: model, debugSlot: slot) }
    }

    @ViewBuilder func card(_ title: String, _ symbol: String, _ jobs: [Job], index: Int,
                           tone: Color = T.iconInk) -> some View {
        if !jobs.isEmpty {
            VStack(alignment: .leading, spacing: T.tight) {
                Heading(symbol: symbol, title: title, count: jobs.count, tone: tone)
                rows(jobs)
            }
            .tile()
            .modifier(Entrance(index: index, entered: model.entered))
        }
    }

    var footer: some View {
        let bad = model.load.attention.count
        let time = DateFormatter()
        time.dateFormat = "HH:mm"
        let state = model.load.problem != nil ? "unavailable"
            : bad > 0 ? "\(bad) need\(bad == 1 ? "s" : "") attention"
            : overall(model.load) == .green ? "all green" : "nothing needs attention"
        return HStack(spacing: T.gap) {
            if bad > 0 || model.load.problem != nil {
                Image(systemName: "exclamationmark.triangle.fill").font(T.icon)
                    .foregroundStyle(T.status(overall(model.load)))
            }
            Text("Checked \(time.string(from: model.checked)) · \(model.load.jobs.count) jobs · \(state)")
                .font(T.small).foregroundStyle(T.inkFaint).lineLimit(1)
            Spacer()
            Button { model.actions.refresh() } label: {
                Text("Refresh").font(T.small).foregroundStyle(T.inkBody).control()
            }
            .buttonStyle(.plain).keyboardShortcut("r")
            Button { model.actions.quit() } label: {
                Text("Quit").font(T.small).foregroundStyle(T.inkBody).control()
            }
            .buttonStyle(.plain).keyboardShortcut("q")
        }
        .padding(.horizontal, T.padBox).padding(.vertical, T.gap)
    }

    var measure: some View {
        GeometryReader { g in
            Color.clear.onAppear { listHeight = g.size.height }
                .onChange(of: g.size.height) { h in listHeight = h }
                .onChange(of: g.frame(in: .named("list")).minY) { y in scrolled = -y }
        }
    }

    /// No scroll bar; an edge with more beyond it fades into the ground instead, and only
    /// when the list is taller than the screen allows.
    var fades: some View {
        let viewport = min(listHeight, maxHeight)
        let scrolls = listHeight > maxHeight + T.hairline
        return VStack(spacing: 0) {
            LinearGradient(colors: [T.ground, T.ground.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: T.scrollFade).opacity(scrolls && scrolled > T.hairline ? 1 : 0)
            Spacer()
            LinearGradient(colors: [T.ground.opacity(0), T.ground], startPoint: .top, endPoint: .bottom)
                .frame(height: T.scrollFade)
                .opacity(scrolls && scrolled + viewport < listHeight - T.hairline ? 1 : 0)
        }
        .animation(T.settle, value: scrolls)
        .allowsHitTesting(false)
    }
}

/// Whether a row carries the debug button: the job offers Debug (can_debug and
/// a good label) and needs attention, so there is something to brief on. Every
/// job that offers Debug has it in its opened detail and its right-click menu.
func showsDebugButton(_ job: Job) -> Bool {
    job.dot.needsAttention && actions(for: job).contains(.debug)
}

// MARK: - Pieces

/// A card's way in when the panel opens: a fade, a step later than the card above (capped).
/// Hiding is instant (the panel is already closed), and Reduce Motion skips the fade.
struct Entrance: ViewModifier {
    let index: Int
    let entered: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.opacity(entered ? 1 : 0)
            .animation(entered && !reduceMotion
                       ? T.settle.delay(Double(min(index, T.settleSteps)) * T.settleStep) : nil,
                       value: entered)
    }
}

struct Heading: View {
    let symbol: String
    let title: String
    let count: Int?
    var tone: Color = T.iconInk

    var body: some View {
        HStack(spacing: T.tight) {
            Image(systemName: symbol).font(T.iconSmall).foregroundStyle(tone).frame(width: T.iconColumn)
            Text(title).font(T.smallStrong).foregroundStyle(T.inkDim)
            if let count { Text("\(count)").font(T.mono).foregroundStyle(T.inkFaint) }
            Spacer()
        }
        .padding(.vertical, T.padRowV).padding(.horizontal, T.padRowH)
        .contentShape(Rectangle())
    }
}

/// A status dot with a little lift; a running or red dot has a slow halo round it, so a
/// red light catches the eye.
struct StatusDot: View {
    let colour: Color
    var running = false
    /// What VoiceOver reads for the dot, e.g. "red". Nil hides it, where the row already says it.
    var label: String? = nil
    @State private var pulse = false

    var body: some View {
        ZStack {
            if running {
                // A soft halo, not a hard ring: blurred so it has no edge, breathing out and fading.
                Circle().fill(colour)
                    .frame(width: T.dot + T.dotRing * 2, height: T.dot + T.dotRing * 2)
                    .blur(radius: T.dotRing * 0.8)
                    .scaleEffect(pulse ? 1.15 : 0.9)
                    .opacity(pulse ? 0.15 : 0.55)
                    .onAppear { withAnimation(T.pulse) { pulse = true } }
            }
            Circle().fill(colour)
                .overlay(Circle().fill(LinearGradient(
                    colors: [.white.opacity(T.dotHighlight), .clear], startPoint: .top, endPoint: .center)))
                .frame(width: T.dot, height: T.dot)
                .shadow(color: colour.opacity(T.dotGlow), radius: T.dotGlowRadius, y: 0.5)
                .shadow(color: T.dotLift, radius: 0.5, y: 0.5)
        }
        .frame(width: T.iconColumn)
        .accessibilityElement()
        .accessibilityLabel(label ?? "")
        .accessibilityHidden(label == nil)
    }
}

/// A row's button: a bare symbol with a tooltip.
struct IconButton: View {
    let symbol: String
    let tip: String
    /// What VoiceOver reads; the tooltip when nil.
    var name: String? = nil
    /// A row's debug button takes the row's tone; the rest sit quiet until pointed at.
    var tint: Color? = nil
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(T.icon)
                .foregroundStyle(tint ?? (hovering ? T.inkBody : T.iconInk))
                .frame(width: T.buttonSlot, height: T.buttonSlotHeight)
                // A filled chip under the pointer, so the button reads as the target, not the row.
                // A tinted (debug) button fills in its own tone, so a failure's chip reads red.
                .background(RoundedRectangle(cornerRadius: T.radiusControl)
                    .fill(hovering ? (tint.map { $0.opacity(0.2) } ?? T.buttonHover) : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(tip)
        .accessibilityLabel(name ?? tip)
        .onHover { hovering = $0 }
    }
}

/// An empty button slot, so the buttons line up down a card whether a row has them or not.
struct ButtonSlot: View {
    var body: some View { Color.clear.frame(width: T.buttonSlot, height: T.buttonSlotHeight) }
}

/// A labelled button in an opened job's detail.
struct DetailButton: View {
    let symbol: String
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: T.tight) {
                Image(systemName: symbol).font(T.buttonIcon)
                Text(title).font(T.small)
            }
            .foregroundStyle(T.inkBody).fixedSize().control()
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Job row

struct JobRow: View {
    let job: Job
    @ObservedObject var model: PanelModel
    /// Whether any row in this card has a debug button: only then is a slot kept for it,
    /// so a healthy card spends no width on an empty column.
    var debugSlot = false
    @State private var hovering = false

    var open: Bool { model.opened == job.label }
    var offered: [Action] { actions(for: job) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: T.gap) {
                // The row's name side is a real button, so keyboard navigation and VoiceOver can
                // open the detail; its actions are offered to VoiceOver too, so none needs hover.
                Button(action: toggle) {
                    HStack(spacing: T.gap) {
                        StatusDot(colour: T.status(job.dot),
                                  running: job.running && job.kind != "service" || job.dot == .red)
                        Text(job.name).font(T.body).foregroundStyle(T.inkBody)
                            .lineLimit(1).truncationMode(.middle).layoutPriority(1)
                        if let note = rowNote(for: job) {
                            Text(note).font(T.small)
                                .foregroundStyle(job.dot.needsAttention ? T.status(job.dot) : T.inkFaint)
                                .lineLimit(1).truncationMode(.tail)
                        }
                        Spacer(minLength: T.gap)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(rowAccessibilityLabel(for: job))
                .accessibilityAddTraits(.isButton)
                .accessibilityHint(open ? "Closes the job's detail" : "Opens the job's detail")
                .accessibilityAction(.default, toggle)
                .accessibilityAction(named: "Run now") {
                    if offered.contains(.runNow) { model.actions.runNow(job) }
                }
                .accessibilityAction(named: "Show log") {
                    if offered.contains(.showLog) { model.actions.showLog(job) }
                }
                .accessibilityAction(named: "Debug") {
                    if offered.contains(.debug) { model.actions.debug(job) }
                }
                // Run waits for the pointer and takes the time's place, so it shifts nothing.
                Group {
                    if hovering && offered.contains(.runNow) {
                        IconButton(symbol: "play.fill", tip: "Run now", name: "Run now \(job.name)") {
                        model.actions.runNow(job)
                    }
                    } else {
                        Text(timeTail(for: job)).font(T.smallDigits).foregroundStyle(T.inkFaint).lineLimit(1)
                    }
                }
                .frame(minWidth: T.timeColumn, alignment: .trailing).fixedSize()
                if showsDebugButton(job) {
                    IconButton(symbol: "ladybug", tip: "Debug: a terminal in the job's project, Claude briefed on it",
                               name: "Debug \(job.name)", tint: T.status(job.dot)) {
                        model.actions.debug(job)
                    }
                } else if debugSlot {
                    ButtonSlot()
                }
            }
            .padding(.vertical, T.padRowV).padding(.horizontal, T.padRowH)
            .background(RoundedRectangle(cornerRadius: T.radiusControl)
                .fill(T.rowWash(job.dot, lifted: hovering || open)
                      ?? (hovering || open ? T.hover : Color.clear)))
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            // No layout animation: the window resizes in one step with the content, so nothing
            // slides; the detail fades in on its own.
            .onTapGesture(perform: toggle)
            .help(job.purpose ?? job.name)
            .contextMenu { menu }
            if open {
                JobDetail(job: job, model: model)
                    .transition(.asymmetric(insertion: .opacity.animation(T.settle), removal: .identity))
            }
        }
    }

    func toggle() { model.opened = open ? nil : job.label }

    /// The same actions as the opened detail, on a right click.
    @ViewBuilder var menu: some View {
        if offered.contains(.runNow) { Button("Run now") { model.actions.runNow(job) } }
        if offered.contains(.showLog) { Button("Show log") { model.actions.showLog(job) } }
        if offered.contains(.debug) { Button("Debug") { model.actions.debug(job) } }
    }
}

/// A job's detail, opened in place under its row.
struct JobDetail: View {
    let job: Job
    @ObservedObject var model: PanelModel

    var body: some View {
        let d = job.display
        let offered = actions(for: job)
        VStack(alignment: .leading, spacing: T.tight + 2) {
            if let purpose = job.purpose, !purpose.isEmpty {
                Text(purpose).font(T.small).foregroundStyle(T.inkDim)
                    .fixedSize(horizontal: false, vertical: true).padding(.bottom, 2)
            }
            field("state", d.state)
            field("last run", d.lastRun)
            if let result = d.result, !result.isEmpty, result != d.state {
                field("result", result, tone: job.dot.needsAttention ? T.status(job.dot) : T.inkBody)
            }
            if let reason = d.reason, !reason.isEmpty, reason != d.result { field("why", reason) }
            // A job's red and amber findings, as plain rows, each washed in its tone as a job's
            // row is; a red one's dot pulses.
            ForEach(Array(job.flagged.enumerated()), id: \.offset) { _, f in
                let dot = Dot(colour: f.level)
                HStack(alignment: .firstTextBaseline, spacing: T.gap) {
                    StatusDot(colour: T.status(dot), running: dot == .red, label: f.level)
                        .frame(width: T.fieldKey, alignment: .leading)
                    Text("\(f.subject): \(f.text)").font(T.small).foregroundStyle(T.inkBody)
                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, T.padRowV)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: T.radiusControl)
                    .fill(T.rowWash(dot, lifted: false) ?? Color.clear)
                    .padding(.horizontal, -T.padRowH))
            }
            if !offered.isEmpty {
                HStack(spacing: T.gap) {
                    if offered.contains(.runNow) {
                        DetailButton(symbol: "play.fill", title: "Run now") { model.actions.runNow(job) }
                    }
                    if offered.contains(.debug) {
                        DetailButton(symbol: "ladybug", title: "Debug") { model.actions.debug(job) }
                    }
                    if offered.contains(.showLog) {
                        DetailButton(symbol: "doc.text", title: "Log") { model.actions.showLog(job) }
                    }
                    Spacer()
                }
                .padding(.top, T.tight)
            }
        }
        .padding(.leading, T.fieldIndent).padding(.trailing, T.padRowH)
        .padding(.top, T.tight).padding(.bottom, T.gap)
    }

    func field(_ key: String, _ value: String, tone: Color = T.inkBody) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: T.gap) {
            Text(key).font(T.small).foregroundStyle(T.inkFaint).frame(width: T.fieldKey, alignment: .leading)
            Text(value).font(T.small).foregroundStyle(tone).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Snapshot

/// `jobs-menubar --snapshot <dir> [<bin/jobs --json output>]`: the panel as PNGs, light and
/// dark, closed and with a job opened, so a visual change can be reviewed without
/// clicking the dot. Reads the JSON file when given, else runs bin/jobs --json.
enum Snapshot {
    static func render(to dir: String, json: String?, tool: String?) -> Bool {
        let load: Load
        if let json {
            guard let data = FileManager.default.contents(atPath: json) else {
                FileHandle.standardError.write(Data("snapshot: can't read \(json)\n".utf8))
                return false
            }
            load = decodeJobs(stdout: data, exitCode: 0, stderr: "")
        } else if let tool {
            let result = run(tool, ["--json"])
            load = decodeJobs(stdout: result.out, exitCode: result.code, stderr: result.err)
        } else {
            load = .failed("no bin/jobs: rebuild with app/build.sh or set JOBS_TOOL")
        }
        if let problem = load.problem {
            FileHandle.standardError.write(Data("snapshot: \(problem)\n".utf8))
            return false
        }
        let out = URL(fileURLWithPath: dir, isDirectory: true)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        var ok = true
        let model = PanelModel()
        model.load = load
        let cards = Cards(load.jobs)
        // Opened: the first row with an action to show, else the first row.
        let rows = cards.attention + cards.scheduled + cards.services
        let first = (rows.first { !actions(for: $0).isEmpty } ?? rows.first)?.label
        for opened in [nil, first] {
            model.opened = opened
            for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                let file = out.appendingPathComponent("panel\(opened == nil ? "" : "-open")-\(name).png")
                ok = draw(PanelView(model: model, scrolls: false), to: file, appearance) && ok
            }
        }
        return ok
    }

    static func draw<V: View>(_ view: V, to file: URL, _ appearance: NSAppearance.Name) -> Bool {
        let host = NSHostingView(rootView: view.padding(T.panelMargin).background(T.ground))
        host.appearance = NSAppearance(named: appearance)
        let size = host.fittingSize
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.appearance = host.appearance
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        host.display()
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * T.snapshotScale),
            pixelsHigh: Int(size.height * T.snapshotScale), bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return false }
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]),
              (try? png.write(to: file)) != nil else { return false }
        print(file.path)
        return true
    }
}
