// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// F4's Unavailable state: the page's sentence in `heading` and `ink`, and under it its detail, where it has one, in
/// `body` and `ink-2`, centred in the content area (`.empty`). One element for VoiceOver.
///
/// It draws no "Turn on": there is nothing to turn on until network visibility can be, and a button that does nothing
/// would say that there is.
struct NetworkUnavailableView: View {
    let words: NetworkUnavailable

    var body: some View {
        NetworkCentered(title: words.title, detail: words.detail, notes: [], probe: "unavailable")
            .accessibilityElement(children: .ignore)
            .spoken(NetworkSpoken.unavailable(words))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// F4's Empty state: "Nothing yet." and its line, in the middle of the content area, or, where a connection may have
/// been missed, that Sight has seen nothing, with a line for each thing it may have missed. One element for VoiceOver.
/// While this Mac is offline the banner stands at the top, as over a list.
///
/// No action: destinations appear by themselves.
struct NetworkEmptyView: View {
    let words: NetworkEmpty

    var body: some View {
        VStack(spacing: 0) {
            if words.isOffline {
                NetworkOfflineBanner()
                    .padding(NetworkLayout.pageInsets)
            }
            NetworkCentered(
                title: words.title, detail: words.detail, notes: words.notes, covers: words.covers, probe: "empty"
            )
            .accessibilityElement(children: .ignore)
            .spoken(NetworkSpoken.empty(words))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// The words of a page with no card, centred (`.empty`): `space-8` around them, `space-2` between them, the detail and
/// the notes at most as wide as F4's detail.
private struct NetworkCentered: View {
    let title: String
    let detail: String?
    let notes: [String]
    var covers: ProcessList.Scope?
    let probe: String

    var body: some View {
        VStack(spacing: SightSpacing.space2) {
            Text(verbatim: title)
                .sightType(.heading)
                .foregroundStyle(SightColor.ink)
                .multilineTextAlignment(.center)
                .frameProbe("\(probe).title")
            if let detail {
                Text(verbatim: detail)
                    .sightType(.body)
                    .foregroundStyle(SightColor.ink2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: NetworkLayout.stateTextWidth)
                    .frameProbe("\(probe).detail")
            }
            NetworkNotes(notes: notes, isCentered: true)
                .frame(maxWidth: NetworkLayout.stateTextWidth)
            if let covers {
                NetworkCovers(scope: covers)
            }
        }
        .padding(SightSpacing.space8)
        .frameProbe(probe)
    }
}

/// F4's Loading state: a block where the day's sentence comes, and the card with its header and six rows of blocks,
/// each
/// in its column and at the height of the row it stands for, so that nothing moves aside when the rows come. Never a
/// spinner. One element for VoiceOver, "Loading destinations".
struct NetworkSkeletonView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: NetworkLayout.pageGap) {
            AgentsSkeletonBlock(width: AgentsLayout.skeletonStatusWidth, height: AgentsLayout.skeletonStatusHeight)
                .frameProbe("skeleton.sentence")
                .frame(maxWidth: .infinity, minHeight: TypeStyle.heading.lineHeight, alignment: .leading)
            NetworkCard { showsFirstSeen in
                NetworkColumns(minHeight: NetworkLayout.headerHeight, showsFirstSeen: showsFirstSeen) {
                    header(NetworkLayout.skeletonHeaderWidths[0])
                    header(NetworkLayout.skeletonHeaderWidths[1])
                }
                .background(SightColor.surface2)
                .frameProbe("header")
                ForEach(0 ..< NetworkLayout.skeletonRows, id: \.self) { place in
                    row(place, showsFirstSeen: showsFirstSeen)
                }
            }
        }
        .padding(NetworkLayout.pageInsets)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(NetworkText.loading)
    }

    private func header(_ width: CGFloat) -> some View {
        AgentsSkeletonBlock(width: width, height: AgentsLayout.skeletonLineHeight)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The category's symbol and name, the service, the amount at its column's trailing edge and the status. Used by
    /// and First seen have no block, as in F4.
    private func row(_ place: Int, showsFirstSeen: Bool) -> some View {
        NetworkColumns(minHeight: NetworkLayout.rowHeight(.service), showsFirstSeen: showsFirstSeen) {
            HStack(spacing: NetworkLayout.categoryGap) {
                AgentsSkeletonBlock(width: NetworkLayout.categorySymbol, height: NetworkLayout.categorySymbol)
                AgentsSkeletonBlock(width: NetworkLayout.skeletonCategoryWidths[place])
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            AgentsSkeletonBlock(width: NetworkLayout.skeletonServiceWidths[place])
                .frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(height: 0)
            AgentsSkeletonBlock(width: NetworkLayout.skeletonAmountWidths[place])
                .frame(maxWidth: .infinity, alignment: .trailing)
                .frameProbe("skeleton.\(place).data")
            if showsFirstSeen {
                Color.clear.frame(height: 0)
            }
            AgentsSkeletonBlock(width: NetworkLayout.skeletonStatusWidth)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .overlay(alignment: .top) {
            HairlineDivider()
        }
        .frameProbe("skeleton.\(place)")
    }
}
