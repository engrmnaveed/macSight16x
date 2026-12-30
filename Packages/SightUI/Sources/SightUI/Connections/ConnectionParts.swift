// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// How a connection's verdict looks in the list and on the path diagram (B10: `.g.check.ink3`, `.g.note.c-notice`,
/// `.g.stop.c-danger`): a glyph and its color, and the line it stands on.
///
/// New, Held and Stopped take their status color, always with the glyph and, on the diagram, the word; a pass is a
/// check in `ink-3`, and a connection nothing decided on has no glyph. The diagram's line is broken only where the
/// verdict says that nothing goes through, a stop or a hold that waits; for a hold whose answer is not known it is
/// plain, since a broken line would say more than is known.
struct ConnectionVerdictLook: Equatable {
    let ink: Color
    let symbol: String?
    let lineInk: Color
    let isBroken: Bool

    init(_ verdict: ActivityTableRow.Verdict) {
        let notice: ActivityLine.Notice? = switch verdict {
        case .inScope, .allowed, .notDecided, .notAConnection: nil
        case .new, .noted: .new
        case .held, .heldAnswerNotKnown: .held
        case .stopped, .stoppedByYou: .stopped
        }
        ink = notice.map(ActivityLead.color) ?? SightColor.ink3
        symbol = switch verdict {
        case .inScope, .allowed: "checkmark"
        case .notDecided, .notAConnection: nil
        case .new, .noted, .held, .heldAnswerNotKnown, .stopped, .stoppedByYou: notice.map(ActivityLead.symbol)
        }
        isBroken = switch verdict {
        case .held, .stopped, .stoppedByYou: true
        case .inScope, .allowed, .new, .noted, .heldAnswerNotKnown, .notDecided, .notAConnection: false
        }
        lineInk = isBroken ? ink : SightColor.lineStrong
    }
}

/// A chip (B10: `.chip`, `.chip.agent`): 20 high with `radius-sm` corners and `space-2` at each side, its words in
/// `caption` at weight 500, on `surface-2` in `ink-2`; an agent's or a bot's on `accent-soft` in `ink`, with a spark or
/// a loop in `accent`. With Increase Contrast it gains a `line` outline (`.sight.ic .chip`). One line, cut at its end
/// where there is no room for it. Hidden glyph: the words say what the chip is.
struct ConnectionChip: View {
    let actor: ActivityLine.Actor?
    let text: AttributedString
    /// Whether the chip stays neutral though it has a glyph: what it stands beside is no agent (`AgentInsideChip`).
    var isNeutral = false

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.sightIncreasedContrast) private var contrastOverride

    /// Whether the chip takes the accent: an agent's or a bot's own.
    private var isAccented: Bool {
        symbol != nil && !isNeutral
    }

    /// The glyph in the chip: the badge's of the actor's mark.
    private var symbol: String? {
        switch actor {
        case .agent: ActivityActorMark.Symbol.agentBadge
        case .bot: ActivityActorMark.Symbol.botBadge
        case .system, .other, nil: nil
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SightRadius.radiusSm, style: .continuous)
        HStack(spacing: SightSpacing.space1) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: ConnectionsLayout.chipGlyph, weight: .semibold))
                    .foregroundStyle(isAccented ? SightColor.accent : SightColor.ink2)
                    .accessibilityHidden(true)
            }
            Text(text)
                .networkType(.caption, weight: .medium)
                .foregroundStyle(isAccented ? SightColor.ink : SightColor.ink2)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.horizontal, SightSpacing.space2)
        .frame(height: ConnectionsLayout.chipHeight)
        .background(isAccented ? SightColor.accentSoft : SightColor.surface2, in: shape)
        .overlay {
            if increasedContrast(contrastOverride, system: contrast) {
                shape.strokeBorder(SightColor.line, lineWidth: HairlineDivider.width)
            }
        }
    }
}

/// Parts in a line, `gap` apart, on a further line where they do not fit: the list's heading and its chips, and an
/// actor's name and its chip. Each has its own width, or the room's where that is less.
struct ConnectionFlowLayout: Layout {
    let gap: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let frames = frames(subviews, width: width)
        return CGSize(
            width: proposal.width ?? frames.map(\.maxX).max() ?? 0,
            height: frames.map(\.maxY).max() ?? 0
        )
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        for (subview, frame) in zip(subviews, frames(subviews, width: bounds.width)) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    /// Where each part goes in a room `width` wide, those of one line centred on the tallest.
    private func frames(_ subviews: Subviews, width: CGFloat) -> [CGRect] {
        var lines: [[CGRect]] = [[]]
        for subview in subviews {
            // Rounded up to a whole point, so that words that fit are never wrapped by a fraction of one.
            let own = min(subview.sizeThatFits(.unspecified).width.rounded(.up), width)
            let size = CGSize(
                width: own, height: subview.sizeThatFits(ProposedViewSize(width: own, height: nil)).height
            )
            let left = lines[lines.count - 1].last.map { $0.maxX + gap } ?? 0
            if left > 0, left + size.width > width {
                lines.append([CGRect(origin: .zero, size: size)])
            } else {
                lines[lines.count - 1].append(CGRect(origin: CGPoint(x: left, y: 0), size: size))
            }
        }
        var top: CGFloat = 0
        return lines.flatMap { line in
            let height = line.map(\.height).max() ?? 0
            let placed = line.map { $0.offsetBy(dx: 0, dy: top + (height - $0.height) / 2) }
            top += height + SightSpacing.space1
            return placed
        }
    }
}
