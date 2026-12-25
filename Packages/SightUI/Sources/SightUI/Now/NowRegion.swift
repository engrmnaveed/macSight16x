// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// What stands between the status and the vitals of the Now page (B1): the agents that run with the newest lines of
/// Activity beside them, or the state in their place. With nothing to show there is no region.
///
/// It is built again only when what it shows changes, or when a control comes or goes (`Equatable`). The callbacks
/// themselves are not compared: they are the window's, made once.
struct NowRegion: View, Equatable {
    private let content: NowPage.Content
    private let actions: NowActions

    @Environment(\.dropdownBuilds) private var builds

    /// Makes the region, or `nil` when there is nothing to show.
    init?(_ content: NowPage.Content, actions: NowActions) {
        if case let .listed(day) = content, day.isEmpty {
            return nil
        }
        self.content = content
        self.actions = actions
    }

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.content == rhs.content && lhs.actions.controls == rhs.actions.controls
    }

    var body: some View {
        builds?.count(.actors)
        return Group {
            switch content {
            case let .loading(heading):
                NowSkeleton(heading: heading)
            case let .empty(sentence):
                GlanceEmptyView(sentence: sentence)
                    .systemCard()
                    .frameProbe("card")
            case let .unavailable(sentence):
                GlanceUnavailableView(sentence: sentence)
                    .systemCard()
                    .frameProbe("card")
            case let .listed(day):
                NowDayView(day: day, actions: actions)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The two columns (B1), and under both of them why less may be shown than there is. A column with nothing to show is
/// left out, and the other has the whole width.
struct NowDayView: View {
    let day: NowDay
    let actions: NowActions

    var body: some View {
        VStack(alignment: .leading, spacing: SightSpacing.space3) {
            if !day.actors.isEmpty || day.lines != nil {
                HStack(alignment: .top, spacing: NowLayout.gap) {
                    if !day.actors.isEmpty {
                        NowActorsCard(list: day.actors, openAgents: actions.openAgents)
                            .frame(width: day.lines == nil ? nil : NowLayout.cardWidth)
                    }
                    if let lines = day.lines {
                        NowLinesView(lines: lines, openActivity: actions.openActivity)
                    }
                }
            }
            if let notice = day.notice {
                AgentsNoticeLine(text: notice)
            }
        }
    }
}

/// A column's heading (B1: `h3.lbl`): `caption` at weight 600 in `ink-3`.
struct NowHeadingLine: View {
    let words: String

    var body: some View {
        Text(verbatim: words)
            .networkType(.caption, weight: NetworkStyle.label)
            .foregroundStyle(SightColor.ink3)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The page before anything has been read: the agents' heading over a card of four rows, and five lines beside it, a
/// block for each tile, name, sentence and time at its final size. Never a spinner. One element for VoiceOver,
/// "Working now, loading".
struct NowSkeleton: View {
    let heading: NowActorsHeading

    var body: some View {
        HStack(alignment: .top, spacing: NowLayout.gap) {
            VStack(alignment: .leading, spacing: NowLayout.headingGap) {
                NowHeadingLine(words: heading.words)
                    .frameProbe("actors.heading")
                VStack(spacing: 0) {
                    ForEach(NowLayout.nameBlocks.indices, id: \.self) { place in
                        if place > 0 {
                            HairlineDivider()
                        }
                        row(place)
                    }
                }
                .systemCard()
                .frameProbe("card")
            }
            .frame(width: NowLayout.cardWidth)
            VStack(alignment: .leading, spacing: NowLayout.headingGap) {
                AgentsSkeletonBlock(width: NowLayout.headingBlock)
                    .frame(height: TypeStyle.caption.lineHeight)
                VStack(spacing: 0) {
                    ForEach(NowLayout.entryBlocks.indices, id: \.self) { place in
                        HairlineDivider()
                        entry(place)
                    }
                    HairlineDivider()
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(heading.loading)
    }

    private func row(_ place: Int) -> some View {
        HStack(spacing: NowLayout.rowGap) {
            AgentsSkeletonBlock(
                width: AgentsLayout.TileSize.sheet.rawValue,
                height: AgentsLayout.TileSize.sheet.rawValue,
                radius: SightRadius.radiusMd
            )
            VStack(alignment: .leading, spacing: NowLayout.lineGap) {
                AgentsSkeletonBlock(width: NowLayout.nameBlocks[place])
                    .frame(height: TypeStyle.body.lineHeight)
                AgentsSkeletonBlock(width: NowLayout.sentenceBlocks[place])
                    .frame(height: TypeStyle.body.lineHeight)
                AgentsSkeletonBlock(width: NowLayout.placesBlock)
                    .frame(height: TypeStyle.caption.lineHeight)
            }
        }
        .padding(NowLayout.rowPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frameProbe("skeleton.\(place)")
    }

    private func entry(_ place: Int) -> some View {
        HStack(spacing: NowLayout.entryGap) {
            AgentsSkeletonBlock(
                width: AgentsLayout.TileSize.small.rawValue,
                height: AgentsLayout.TileSize.small.rawValue
            )
            AgentsSkeletonBlock(width: NowLayout.entryBlocks[place])
                .frame(maxWidth: .infinity, alignment: .leading)
            AgentsSkeletonBlock(width: NowLayout.timeBlock)
        }
        .padding(.vertical, NowLayout.entryPadding)
        .frameProbe("skeleton.entry.\(place)")
    }
}
