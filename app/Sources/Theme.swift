// Theme.swift - the panel's tokens: every colour, size, spacing and radius the
// panel uses is set here once, in a light and a dark value.

import AppKit
import SwiftUI

enum T {
    // Type: body 13 (macOS's menu text), secondary 11.5, headings set apart by weight.
    static let body = Font.system(size: 13)
    static let bodyStrong = Font.system(size: 13, weight: .semibold)
    static let small = Font.system(size: 11.5)
    static let smallStrong = Font.system(size: 11.5, weight: .semibold)
    static let smallDigits = Font.system(size: 11.5).monospacedDigit()
    static let mono = Font.system(size: 11).monospacedDigit()  // a card's count
    static let icon = Font.system(size: 11)
    static let iconSmall = Font.system(size: 9, weight: .semibold)  // a card heading's symbol
    static let buttonIcon = Font.system(size: 10)

    // Spacing: one gap between objects, half of it inside a row.
    static let gap: CGFloat = 8
    static let tight: CGFloat = 4
    static let padBox: CGFloat = 12
    static let padRowV: CGFloat = 3
    static let padRowH: CGFloat = 6
    static let padFieldV: CGFloat = 5
    static let panelWidth: CGFloat = 440
    static let panelMargin: CGFloat = 14  // room for the panel's own shadow
    static let iconColumn: CGFloat = 16
    static let timeColumn: CGFloat = 84  // "yesterday", "3h ago"
    static let buttonSlot: CGFloat = 20  // one row button, symbol and its hit area
    static let buttonSlotHeight: CGFloat = 16
    static let fieldKey: CGFloat = 64  // "last run", in a job's opened detail
    static let fieldIndent: CGFloat = iconColumn + gap + padRowH

    // The list grows with its content down to the foot of the screen, then scrolls.
    static let panelChrome: CGFloat = 84  // footer, shadow margins and a gap above the Dock
    static let listFallbackHeight: CGFloat = 520  // no screen known (snapshot)
    static let searchChrome: CGFloat = 52  // the shared panel's search field and its hairline
    static var listMaxHeight: CGFloat {
        guard let h = NSScreen.main?.visibleFrame.height else { return listFallbackHeight }
        return max(listFallbackHeight, h - panelChrome)
    }
    static let scrollFade: CGFloat = 20

    static let radiusControl: CGFloat = 3
    static let radiusBox: CGFloat = 8
    static let hairline: CGFloat = 1

    // The panel's shadow is its edge colour; a tile has a smaller lift than the panel.
    static let shadowRadius: CGFloat = 8
    static let shadowOpacity: Double = 0.45
    static let shadowY: CGFloat = 2
    static let tileShadowRadius: CGFloat = 2
    static let tileShadowOpacity: Double = 0.6
    static let tileShadowY: CGFloat = 1

    // A status dot has a little lift, so green holds its own in light mode: a lit top, a glow
    // in its own tone and a dark contact shadow under it.
    static let dot: CGFloat = 8
    static let dotGlow: Double = 0.55
    static let dotGlowRadius: CGFloat = 1.5
    static let dotHighlight: Double = 0.45
    static let dotRing: CGFloat = 3  // the halo round a running or red dot
    static let dotLift = Color(nsColor: NSColor(name: nil) { a in
        NSColor(white: 0, alpha: a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? 0.5 : 0.28)
    })

    // When the panel opens its cards settle in turn, each fading in over 180 ms,
    // 46 ms after the one above; the first five step, the rest arrive with the fifth, so a long
    // panel never waits. Opacity only.
    static let settle = Animation.timingCurve(0.22, 0.61, 0.36, 1, duration: 0.18)
    static let settleStep: Double = 0.046
    static let settleSteps = 5
    static let pulse = Animation.easeInOut(duration: 0.9).repeatForever(autoreverses: true)
    static let snapshotScale: CGFloat = 2

    // The menu bar dot's hop when its panel opens: up and down, a small squash as it lands,
    // then a smaller hop to settle.
    static let hopDuration: Double = 0.5
    static let hopFrame: Double = 1.0 / 60
    static let hopHeight: CGFloat = 3  // points; the dot's canvas has this much room above
    static let hopSquash: CGFloat = 0.12

    /// The icon at `p` (0 to 1) through the hop: how far up, and its width and height scale.
    static func hop(at p: Double) -> (dy: CGFloat, sx: CGFloat, sy: CGFloat) {
        switch p {
        case ..<0.6:
            return (hopHeight * CGFloat(sin(.pi * p / 0.6)), 1, 1)
        case ..<0.8:
            let k = CGFloat(sin(.pi * (p - 0.6) / 0.2))
            return (0, 1 + hopSquash / 2 * k, 1 - hopSquash * k)
        case ..<1:
            return (hopHeight / 3 * CGFloat(sin(.pi * (p - 0.8) / 0.2)), 1, 1)
        default:
            return (0, 1, 1)
        }
    }

    static let panel = dyn(0xFFFFFF, 0x121419)
    static let ground = dyn(0xF6F5F2, 0x0D0F13)
    static let inkBody = dyn(0x222222, 0xC6C8CC)
    static let inkDim = dyn(0x55544F, 0xA7A9AF)
    static let inkFaint = dyn(0x66655F, 0x9A9CA3)
    static let iconInk = dyn(0x7F7E78, 0x80838B)
    static let hair = dyn(0xE5E4E0, 0x1D1F25)
    static let edge = dyn(0xC8C7C1, 0x363940)
    static let field = dyn(0xF5F5F5, 0x1A1C21)
    static let hover = dyn(0xF0EFEB, 0x1A1D23)
    // A row button under the pointer: a step past the row's own hover, so it reads on top of it.
    static let buttonHover = dyn(0xDFDED8, 0x2C2F37)
    static let warn = dyn(0x8A5D00, 0xD9A23F)
    static let alert = dyn(0xAE2E24, 0xEB6B64)
    static let ok = dyn(0x1E7A33, 0x4FB783)
    // A healthy dot is brighter than the ok ink: that green is tuned for text, and as an 8pt
    // dot it reads dark.
    static let okDot = dyn(0x2DB84F, 0x5FD394)

    /// A dot's colour. The dot comes from bin/jobs's display.colour (or a finding's level)
    /// through Dot, where anything unrecognised is already amber, never green.
    static func status(_ dot: Dot) -> Color {
        switch dot {
        case .green: return okDot
        case .red: return alert
        case .grey: return iconInk
        case .amber: return warn
        }
    }

    /// A row's wash: only on a row that needs the reader, red 8% and amber 7%, and 5% more
    /// under the pointer or when the row is open. Nil for a green or grey row, which takes the
    /// plain hover. Anything unrecognised is already amber through Dot, so it washes amber, as
    /// its dot does: unknown is never quiet.
    static func rowWash(_ dot: Dot, lifted: Bool) -> Color? {
        let lift = lifted ? 0.05 : 0
        switch dot {
        case .green, .grey: return nil
        case .red: return alert.opacity(0.08 + lift)
        case .amber: return warn.opacity(0.07 + lift)
        }
    }

    private static func dyn(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { a in
            let v = a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(
                srgbRed: CGFloat(v >> 16 & 0xFF) / 255, green: CGFloat(v >> 8 & 0xFF) / 255,
                blue: CGFloat(v & 0xFF) / 255, alpha: 1)
        })
    }
}

extension View {
    /// The panel: its background, an edge and a shadow in the edge's colour. The shadow sits on
    /// the background shape only; on the whole view it would fall on every row.
    func raised() -> some View {
        background(
            RoundedRectangle(cornerRadius: T.radiusBox).fill(T.panel)
                .shadow(color: T.edge.opacity(T.shadowOpacity), radius: T.shadowRadius, y: T.shadowY))
        .overlay(RoundedRectangle(cornerRadius: T.radiusBox).strokeBorder(T.edge, lineWidth: T.hairline))
    }

    /// A tile: one group of the list, lifted a little off the ground colour behind it.
    func tile() -> some View {
        padding(T.tight)
            .background(
                RoundedRectangle(cornerRadius: T.radiusBox).fill(T.panel)
                    .shadow(color: T.edge.opacity(T.tileShadowOpacity), radius: T.tileShadowRadius,
                            y: T.tileShadowY))
            .overlay(RoundedRectangle(cornerRadius: T.radiusBox).strokeBorder(T.hair, lineWidth: T.hairline))
    }

    /// A small bordered control: the footer's Refresh, an opened job's buttons.
    func control() -> some View {
        padding(.vertical, T.padRowV).padding(.horizontal, T.gap)
            .background(RoundedRectangle(cornerRadius: T.radiusControl).fill(T.field))
            .overlay(RoundedRectangle(cornerRadius: T.radiusControl).strokeBorder(T.hair))
    }
}
