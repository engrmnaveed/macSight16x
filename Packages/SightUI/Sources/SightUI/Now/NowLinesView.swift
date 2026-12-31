// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The newest lines of Activity (B1): the heading with "See all activity" at its trailing edge, and the lines under it
/// with a hairline above each and below the last, on the page itself, in no card.
struct NowLinesView: View {
    let lines: NowLines
    let openActivity: (@MainActor () -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: NowLayout.headingGap) {
            HStack(alignment: .firstTextBaseline, spacing: NowLayout.nameGap) {
                NowHeadingLine(words: lines.heading.words)
                    .frameProbe("lines.heading")
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let openActivity {
                    NowActivityLink(open: openActivity)
                }
            }
            VStack(spacing: 0) {
                if let unavailable = lines.unavailable {
                    HairlineDivider()
                    AgentsNoticeLine(text: unavailable)
                        .padding(.vertical, NowLayout.entryPadding)
                }
                ForEach(Array(lines.entries.enumerated()), id: \.element.id) { place, entry in
                    HairlineDivider()
                        .frameProbe("entry.\(place).line")
                    NowEntryView(entry: entry, now: lines.now, place: place)
                }
                HairlineDivider()
                    .frameProbe("lines.end")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(lines.heading.words)
        .frameProbe("lines")
    }
}

/// "See all activity" (B1: `t-caption link`): `caption` in `ink`, underlined. It is pressed over `size-hit` of height,
/// and takes only its line's in the layout, so that the lines start level with the card beside them.
struct NowActivityLink: View {
    let open: @MainActor () -> Void

    var body: some View {
        let spare = (SightSize.sizeHit - TypeStyle.caption.lineHeight) / 2
        Button(action: open) {
            Text(verbatim: NowText.seeAllActivity)
                .underline()
                .sightType(.caption)
                .foregroundStyle(SightColor.ink)
                .fixedSize()
                .frameProbe("lines.link")
                .padding(.vertical, spare)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -spare)
    }
}

/// One line, or a stretch that Sight could not see (B1): the actor's mark, the sentence in `body`, whole however many
/// lines it takes, and when it was in `caption` and `ink-3`. Its words, its colors and its time are Activity's. It
/// opens nothing, whatever a line of Activity does, and VoiceOver hears nothing of opening (`NowSpoken.line`).
struct NowEntryView: View {
    let entry: ActivityEntry
    let now: Date
    let place: Int

    @Environment(\.sightFormatter) private var formatter

    var body: some View {
        switch entry {
        case let .line(line):
            row(time: line.shownTime(now: now, formatter: formatter)) {
                AgentTile(kind: line.actor.tile, size: .small, under: SightColor.surface0)
            } sentence: {
                sentence(of: line)
            }
            .spoken(NowSpoken.line(line, now: now, formatter: formatter))
        case let .gap(gap):
            row(time: formatter.timestamp(gap.time, now: now)) {
                ActivityActorMark(actor: .other, symbol: ActivityActorMark.Symbol.gap)
            } sentence: {
                Text(verbatim: gap.text)
                    .sightType(ActivityStyle.sentence)
                    .foregroundStyle(SightColor.ink2)
                    .agentsWrapped()
                    .frameProbe("entry.\(place).sentence")
            }
            .spoken(ActivitySpoken.gap(gap, now: now, formatter: formatter))
        }
    }

    private func sentence(of line: ActivityLine) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: SightSpacing.space1) {
            if line.hasLead, let notice = line.notice {
                Image(systemName: ActivityLead.symbol(notice))
                    .font(ActivityLead.style.font)
                    .foregroundStyle(ActivityLead.color(notice))
                    .accessibilityHidden(true)
                    .frameProbe("entry.\(place).lead")
            }
            Text(line.text)
                .sightType(ActivityStyle.sentence)
                .foregroundStyle(SightColor.ink)
                .agentsWrapped()
                .frameProbe("entry.\(place).sentence")
        }
    }

    private func row(
        time: String,
        @ViewBuilder mark: () -> some View,
        @ViewBuilder sentence: () -> some View
    ) -> some View {
        HStack(alignment: .top, spacing: NowLayout.entryGap) {
            mark()
                .frameProbe("entry.\(place).mark")
            sentence()
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: time)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink3)
                .fixedSize()
                .padding(.top, NowLayout.timeTop)
                .frameProbe("entry.\(place).time")
        }
        .padding(.vertical, NowLayout.entryPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frameProbe("entry.\(place)")
        .accessibilityElement(children: .ignore)
    }
}

extension ActivityLine.Actor {
    /// The tile of the actor of a line, the same mark as Activity's.
    var tile: AgentTile.Kind {
        switch self {
        case .agent: .agent
        case .bot: .bot
        case .system: .system
        case .other: .neutral
        }
    }
}
