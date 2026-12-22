// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The facts under one heading (B10: `section`): the heading in `heading`, a header for VoiceOver, then each fact.
struct InspectedFactsView: View {
    let section: InspectedFacts
    let openHelp: InspectedFact.Kind?
    let onAsk: (InspectedFact.Kind) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: section.title)
                .sightType(.heading)
                .foregroundStyle(SightColor.ink)
                .padding(.bottom, ConnectionsLayout.factPadding)
                .accessibilityAddTraits(.isHeader)
            ForEach(section.facts) { fact in
                InspectedFactView(fact: fact, isOpen: fact.id == openHelp) {
                    onAsk(fact.id)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// One fact (B10: `.kv`): its label in `caption` and `ink-3` with its "?" beside it, then its value, both from the
/// row's top; and, while its "?" is open, the answer in a box under the two, as the frame draws TLS's.
///
/// No value is cut: a path, a host, an address or a name wraps onto as many lines as it needs. What is not known is
/// drawn in `ink-2` and `body`, as the frame's Owner is. For VoiceOver a fact is one element, its label and its value
/// (`ConnectionsSpoken.fact`); one with a "?" is a group of that element, the button, and the answer while it is open.
struct InspectedFactView: View {
    let fact: InspectedFact
    let isOpen: Bool
    let onAsk: () -> Void

    var body: some View {
        if let help = fact.help {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: ConnectionsLayout.labelGap) {
                    HStack(spacing: ConnectionsLayout.questionGap) {
                        label
                            .accessibilityHidden(true)
                        ConnectionQuestion(help: help, isOpen: isOpen, probe: "fact.\(fact.id).question", onAsk: onAsk)
                            .accessibilitySortPriority(-1)
                    }
                    .frame(width: ConnectionsLayout.labelColumn, alignment: .leading)
                    value
                        .accessibilityElement(children: .ignore)
                        .spoken(ConnectionsSpoken.fact(fact))
                }
                .padding(.vertical, ConnectionsLayout.factPadding)
                if isOpen {
                    answer(help)
                        .accessibilitySortPriority(-2)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(fact.label)
            .frameProbe("fact.\(fact.id)")
        } else {
            HStack(alignment: .top, spacing: ConnectionsLayout.labelGap) {
                label
                    .frame(width: ConnectionsLayout.labelColumn, alignment: .leading)
                value
            }
            .padding(.vertical, ConnectionsLayout.factPadding)
            .accessibilityElement(children: .ignore)
            .spoken(ConnectionsSpoken.fact(fact))
            .frameProbe("fact.\(fact.id)")
        }
    }

    private var label: some View {
        Text(verbatim: fact.label)
            .sightType(.caption)
            .foregroundStyle(SightColor.ink3)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, ConnectionsLayout.captionPadding)
            .frameProbe("fact.\(fact.id).label")
    }

    /// The value's lines, each over its note, with the fact's mark beside the first: a chip after the words, on a line
    /// of its own where it does not fit beside them, so that it never makes a name wrap.
    private var value: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(fact.lines.enumerated()), id: \.offset) { place, line in
                switch place == 0 ? fact.mark : nil {
                case .unrecognized:
                    HStack(spacing: ConnectionsLayout.markGap) {
                        unrecognized
                        words(line, place: place)
                    }
                case let mark?:
                    ConnectionFlowLayout(gap: ConnectionsLayout.markGap) {
                        words(line, place: place)
                        if let chip = Self.chip(mark) {
                            ConnectionChip(actor: chip.actor, text: AttributedString(chip.word))
                                .frameProbe("fact.\(fact.id).chip")
                        }
                    }
                case nil:
                    words(line, place: place)
                }
                if let note = line.note {
                    Text(note.text)
                        .sightType(.caption)
                        .foregroundStyle(SightColor.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                        .frameProbe("fact.\(fact.id).note.\(place)")
                }
            }
        }
        // The parent chain's lines are 14 high, 2 below the label's top (B10: `padding-top: 2px`).
        .padding(.top, fact.lines.first?.style == .dataSmall ? ConnectionsLayout.factPadding : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frameProbe("fact.\(fact.id).value")
    }

    private func words(_ line: InspectedFact.Line, place: Int) -> some View {
        Text(line.text.text)
            .sightType(ActivityStyle.cell(line.style))
            .foregroundStyle(line.isKnown ? SightColor.ink : SightColor.ink2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, line.style == .caption ? ConnectionsLayout.captionPadding : 0)
            .frameProbe("fact.\(fact.id).line.\(place)")
    }

    /// The dashed circle before "Unrecognized" (B10: `.g.unk.ink2`), the group's symbol in B9.
    private var unrecognized: some View {
        Image(systemName: NetworkGroup.Kind.unrecognized.symbol)
            .font(.system(size: ConnectionsLayout.unrecognizedGlyph))
            .foregroundStyle(SightColor.ink2)
            .accessibilityHidden(true)
            .frameProbe("fact.\(fact.id).glyph")
    }

    private func answer(_ help: ActivityExplanation) -> some View {
        Text(verbatim: help.text)
            .sightType(.caption)
            .foregroundStyle(SightColor.ink)
            .fixedSize(horizontal: false, vertical: true)
            .padding(ConnectionsLayout.answerInsets)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                SightColor.surface2,
                in: RoundedRectangle(cornerRadius: SightRadius.radiusMd, style: .continuous)
            )
            .padding(.vertical, ConnectionsLayout.factPadding)
            .frameProbe("fact.\(fact.id).answer")
    }

    /// The chip a mark draws after the value, or `nil` for the mark that is a glyph.
    static func chip(_ mark: InspectedFact.Mark) -> (actor: ActivityLine.Actor, word: String)? {
        switch mark {
        case .agent: (.agent, ConnectionsText.agent)
        case .bot: (.bot, ConnectionsText.bot)
        case .unrecognized: nil
        }
    }
}

/// A "?" (B10: `.q`): a question mark in a circle 16 across that shows its fill only under the pointer (`surface-3`)
/// or while its answer is open (`accent-soft` with a 1 pt `accent` ring, the mark in `ink`), and whose target is
/// `size-hit` (28). The targets of two facts one under the other overlap at their edges, never over either circle.
///
/// A button named by its question ("What is a PID?"), selected while its answer is open.
struct ConnectionQuestion: View {
    let help: ActivityExplanation
    let isOpen: Bool
    let probe: String
    let onAsk: () -> Void

    @State private var isHovered = false

    private var fill: Color {
        if isOpen {
            return SightColor.accentSoft
        }
        return isHovered ? SightColor.surface3 : .clear
    }

    var body: some View {
        Button(action: onAsk) {
            Image(systemName: "questionmark")
                .font(.system(size: ConnectionsLayout.questionGlyph, weight: .semibold))
                .foregroundStyle(isOpen ? SightColor.ink : SightColor.ink3)
                .frame(width: ConnectionsLayout.question, height: ConnectionsLayout.question)
                .background { Circle().fill(fill) }
                .overlay {
                    if isOpen {
                        Circle().strokeBorder(SightColor.accent, lineWidth: HairlineDivider.width)
                    }
                }
                .frameProbe("\(probe).circle")
                .frame(width: SightSize.sizeHit, height: SightSize.sizeHit)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .frameProbe(probe)
        .padding((ConnectionsLayout.question - SightSize.sizeHit) / 2)
        .help(help.name)
        .accessibilityLabel(help.name)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }
}
