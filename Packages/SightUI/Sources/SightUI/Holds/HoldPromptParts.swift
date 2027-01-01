// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The strip (C1b): the pause glyph, "Held" and, at the trailing edge, the one countdown, in `warn` on `warn-soft`.
///
/// For VoiceOver it is one element whose value is the countdown, marked as one that changes often, so that the time
/// left can be read at any moment and is not read again each second.
struct HoldStrip: View {
    let prompt: HoldPromptContent
    let countdown: ActivityCellText

    var body: some View {
        HStack(spacing: HoldLayout.stripGap) {
            Image(systemName: ActivityLead.symbol(.held))
                .font(.system(size: HoldLayout.stripGlyph))
                .frame(width: HoldLayout.stripGlyph, height: HoldLayout.stripGlyph)
                .frameProbe("strip.glyph")
            Text(prompt.held.text)
                .sightType(ActivityLead.style)
                .frameProbe("strip.held")
            Spacer(minLength: 0)
            Text(countdown.text)
                .sightType(.caption)
                .frameProbe("strip.countdown")
        }
        .lineLimit(1)
        .foregroundStyle(ActivityLead.color(.held))
        .padding(.horizontal, HoldLayout.side)
        .frame(height: SightSize.sizeRowCompact)
        .background(SightColor.warnSoft)
        .modifier(HoldElement())
        .spoken(HoldPromptSpoken.strip(prompt, countdown: countdown))
        .accessibilityAddTraits(.updatesFrequently)
        .frameProbe("strip")
    }
}

/// Who opened the connections (C1b): the tile, the name, the chip of an agent or a bot, then the project and the
/// program. The chip is always beside the name; the project and the program go on a further line where they do not fit.
/// Only the name has a name's weight: the words "A program named" before one that reads as another's are the product's
/// own.
struct HoldWho: View {
    let who: HoldPromptContent.Who

    var body: some View {
        HStack(spacing: HoldLayout.tileGap) {
            AgentTile(kind: Self.tile(who.actor))
                .frameProbe("who.tile")
            ConnectionFlowLayout(gap: HoldLayout.whoGap) {
                HoldWords(who.name, in: .body, room: .line(HoldLayout.whoName))
                    .sightType(.body)
                    .foregroundStyle(SightColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frameProbe("who.name")
                if let kind = HoldPromptSpoken.kind(who.actor) {
                    ConnectionChip(actor: who.actor, text: AttributedString(kind))
                        .frameProbe("who.chip")
                }
                if let rest = Self.rest(who) {
                    HoldWords(rest, in: .caption)
                        .sightType(.caption)
                        .foregroundStyle(SightColor.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                        .frameProbe("who.rest")
                }
            }
        }
        .modifier(HoldElement())
        .spoken(HoldPromptSpoken.who(who))
        .frameProbe("who")
    }

    /// The tile of an actor.
    static func tile(_ actor: ActivityLine.Actor) -> AgentTile.Kind {
        switch actor {
        case .agent: .agent
        case .bot: .bot
        case .system: .system
        case .other: .neutral
        }
    }

    /// The project and the program, with the frame's dot between them, or `nil` when there is neither.
    static func rest(_ who: HoldPromptContent.Who) -> AttributedString? {
        guard let project = who.project else { return who.tool?.text }
        guard let tool = who.tool else { return project.text }
        return project.text + AttributedString(HoldPromptText.separator) + tool.text
    }
}

/// A labelled fact (C1b: a grid of 96 and the rest): the label in `caption` at weight 600 and `ink-3` (`.lbl`), its
/// value's lines beside it.
struct HoldFact<Value: View>: View {
    let label: String
    let probe: String
    @ViewBuilder let value: Value

    var body: some View {
        HStack(alignment: .top, spacing: HoldLayout.labelGap) {
            Text(verbatim: label)
                .networkType(.caption, weight: .semibold)
                .foregroundStyle(SightColor.ink3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: HoldLayout.labelColumn, alignment: .leading)
                .frameProbe("\(probe).label")
            VStack(alignment: .leading, spacing: HoldLayout.lineGap) {
                value
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frameProbe("\(probe).value")
        }
        .modifier(HoldElement())
        .frameProbe(probe)
    }
}

/// Makes parts one element for VoiceOver: text, with the label and the value it is given.
///
/// It says that it is text. An element put together from parts has no kind of its own otherwise, and then SwiftUI gives
/// its value as a description of a value and not as one (`HoldPromptAccessibilityTests`).
struct HoldElement: ViewModifier {
    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isStaticText)
    }
}

/// What was tried (C1b: `t-title`), on as many lines as it needs.
struct HoldSentence: View {
    let text: ActivityCellText

    var body: some View {
        HoldWords(text, in: .title)
            .sightType(.title)
            .foregroundStyle(SightColor.ink)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A line in `caption` and `ink-2`, wrapped onto as many lines as it needs.
struct HoldLine: View {
    let text: ActivityCellText
    var ink = SightColor.ink2

    var body: some View {
        HoldWords(text, in: .caption)
            .sightType(.caption)
            .foregroundStyle(ink)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Keeps the most height its content has had, so that a part which grows shorter pulls nothing up under the pointer:
/// the lines under the answers when one goes, and what is above them when Sight learns more of a place and names it
/// otherwise. The height is forgotten with the view, which a new hold makes anew.
struct HoldKeptHeight: ViewModifier {
    @State private var kept: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { kept = max(kept, $0) }
            .frame(minHeight: kept, alignment: .top)
    }
}

/// Holds a part to a most height, past which it scrolls inside itself with a line at its foot, so that it never pushes
/// what is under it off a display.
struct HoldMostHeight<Content: View>: View {
    let maximum: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        ActivityHeightCap(maximum: maximum) {
            ViewThatFits(in: .vertical) {
                content
                ScrollView(.vertical) { content }
                    .overlay(alignment: .bottom) { HairlineDivider() }
            }
        }
    }
}

/// The panel around the prompt or a notice (C1b: `.panel`): `surface-1` with `radius-xl` corners and a 1 pt `line`, or
/// `line-strong` with Increase Contrast, just inside its edge. The shadow is the window's own.
struct HoldChrome: ViewModifier {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.sightIncreasedContrast) private var contrastOverride

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: SightRadius.radiusXl, style: .continuous)
        content
            .modifier(PanelSubtitle())
            .frame(width: HoldLayout.width, alignment: .leading)
            .background(SightColor.surface1)
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(ring, lineWidth: HairlineDivider.width)
                    .accessibilityHidden(true)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(HoldPromptText.panel)
            .frameProbe("panel")
    }

    private var ring: Color {
        contrastOverride ?? (contrast == .increased) ? SightColor.lineStrong : SightColor.line
    }
}
