// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// F3's Loading state: the status line's block and the card with skeleton rows at their final size, `size-row-2` high,
/// a block where the tile is, two where the words are and, where the window can pause, one where Pause is. Never a
/// spinner. One element for VoiceOver, "Loading agents", which says the list is not read yet.
struct AgentsSkeletonView: View {
    /// Whether the rows have a Pause button to leave room for.
    let hasPause: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: AgentsLayout.pageGap) {
            AgentsSkeletonBlock(width: AgentsLayout.skeletonStatusWidth, height: AgentsLayout.skeletonStatusHeight)
                .frameProbe("skeleton.status")
                .frame(maxWidth: .infinity, minHeight: TypeStyle.heading.lineHeight, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                AgentsSkeletonBlock(width: AgentsLayout.skeletonLabelWidth)
                    .padding(.top, AgentsLayout.skeletonLabelTop)
                    .padding(.bottom, AgentsLayout.skeletonLabelBottom)
                    .padding(.horizontal, SightSpacing.space4)
                ForEach(0 ..< AgentsLayout.skeletonNameWidths.count, id: \.self) { place in
                    HairlineDivider()
                    row(place)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .systemCard()
            .clipShape(RoundedRectangle(cornerRadius: SightRadius.radiusLg, style: .continuous))
            .frameProbe("card")
        }
        .padding(WindowLayout.contentInsets)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AgentsText.loading)
    }

    private func row(_ place: Int) -> some View {
        HStack(spacing: AgentsLayout.columnGap) {
            AgentsSkeletonBlock(
                width: AgentsLayout.TileSize.row.rawValue,
                height: AgentsLayout.TileSize.row.rawValue,
                radius: SightRadius.radiusMd
            )
            lines(AgentsLayout.skeletonNameWidths[place], AgentsLayout.skeletonLineWidths[place])
            lines(AgentsLayout.skeletonSecondNameWidths[place], AgentsLayout.skeletonSecondLineWidths[place])
            if hasPause {
                AgentsSkeletonBlock(
                    width: AgentsLayout.sparklineWidth,
                    height: SightSize.sizeHit,
                    radius: SightRadius.radiusMd
                )
                .frameProbe("skeleton.\(place).pause")
            }
        }
        .padding(.horizontal, AgentsLayout.rowPadding)
        .frame(maxWidth: .infinity, minHeight: SightSize.sizeRow2)
        .frameProbe("skeleton.\(place)")
    }

    /// A name's block over a line's, a column of the row (F3: two `.skel`s, `gap: 8px`).
    private func lines(_ name: CGFloat, _ line: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: SightSpacing.space2) {
            AgentsSkeletonBlock(width: name)
            AgentsSkeletonBlock(width: line, height: AgentsLayout.skeletonLineHeight)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// F3's Empty state: "No agents found." in `heading` and `ink`, and under it its second sentence in `body` and `ink-2`,
/// centred in the room left (`.empty`). No action: Sight finds agents by itself. The Offline banner, when this Mac is
/// offline, stands above it.
struct AgentsEmptyView: View {
    let isOffline: Bool
    /// One line under the sentences that says part of the picture cannot be seen, or was not read yet, or `nil` (the
    /// lead's close-out, P1): "No agents found." must not read as a complete list where possible agents cannot be
    /// detected, or one may be missing.
    var notice: String?

    var body: some View {
        VStack(spacing: 0) {
            if isOffline {
                AgentsBanner(text: SystemText.offline)
                    .frameProbe("offline")
                    .padding(WindowLayout.contentInsets)
            }
            VStack(spacing: SightSpacing.space2) {
                Text(verbatim: AgentsText.emptyTitle)
                    .sightType(.heading)
                    .foregroundStyle(SightColor.ink)
                Text(verbatim: AgentsText.emptyDetail)
                    .sightType(.body)
                    .foregroundStyle(SightColor.ink2)
                    .multilineTextAlignment(.center)
                    .frameProbe("empty.detail")
                if let notice {
                    AgentsNoticeLine(text: notice, isCentered: true)
                        .padding(.top, SightSpacing.space4)
                }
            }
            .padding(SightSpacing.space8)
            .accessibilityElement(children: .combine)
            .frameProbe("empty")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// F3's Unavailable state: one card at the top of the content with a dashed circle, the page's sentence in `heading`,
/// under it its detail in `body` and `ink-2` where it has one, and "Turn on" where the window can turn something on;
/// then the page's note in `caption` and `ink-3` under the card. The words are the page's (the lead's ruling Q7); the
/// card is one element for VoiceOver, its title then its detail, and the button is its own.
struct AgentsUnavailableView: View {
    let words: AgentsUnavailable
    let actions: AgentsActions

    var body: some View {
        VStack(alignment: .leading, spacing: SightSpacing.space3) {
            VStack(alignment: .leading, spacing: SightSpacing.space2) {
                VStack(alignment: .leading, spacing: SightSpacing.space2) {
                    HStack(spacing: SightSpacing.space2) {
                        Image(systemName: "circle.dashed")
                            .font(.system(size: AgentsLayout.unavailableGlyph))
                            .foregroundStyle(SightColor.ink3)
                            .accessibilityHidden(true)
                        Text(verbatim: words.title)
                            .sightType(.heading)
                            .foregroundStyle(SightColor.ink)
                            .frameProbe("unavailable.title")
                    }
                    if let detail = words.detail {
                        Text(verbatim: detail)
                            .sightType(.body)
                            .foregroundStyle(SightColor.ink2)
                            .frame(maxWidth: AgentsLayout.unavailableDetailWidth, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frameProbe("unavailable.detail")
                    }
                }
                .accessibilityElement(children: .ignore)
                .spoken(AgentsSpoken.unavailable(words))
                if let turnOn = actions.turnOn {
                    Button {
                        turnOn()
                    } label: {
                        Text(verbatim: AgentsText.turnOn)
                    }
                    .buttonStyle(.sightProminent)
                    .frameProbe("unavailable.turnOn")
                    .padding(.top, SightSpacing.space1)
                }
            }
            .padding(AgentsLayout.unavailablePadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .systemCard()
            .clipShape(RoundedRectangle(cornerRadius: SightRadius.radiusLg, style: .continuous))
            .frameProbe("unavailable")
            if let note = words.note {
                Text(verbatim: note)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink3)
                    .padding(.horizontal, SightSpacing.space1)
                    .frameProbe("unavailable.note")
            }
        }
        .padding(WindowLayout.contentInsets)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}
