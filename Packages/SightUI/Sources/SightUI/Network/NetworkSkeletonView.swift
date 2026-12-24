// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// F4's Loading state: a block where the day's sentence comes, and a card with a header and six rows of blocks. Never
/// a spinner. One element for VoiceOver, "Loading destinations".
///
/// The blocks stand in the columns of the card that comes, so that nothing moves aside when it does. Where it is not
/// known which card that is, there are no columns and no title in the header, since the wrong ones would shift.
struct NetworkSkeletonView: View {
    /// Which card the day will have, or `nil` where that is not known.
    let card: NetworkCardKind?

    var body: some View {
        VStack(alignment: .leading, spacing: NetworkLayout.pageGap) {
            AgentsSkeletonBlock(width: AgentsLayout.skeletonStatusWidth, height: AgentsLayout.skeletonStatusHeight)
                .frameProbe("skeleton.sentence")
                .frame(maxWidth: .infinity, minHeight: TypeStyle.heading.lineHeight, alignment: .leading)
            switch card {
            case .byPlace: NetworkPlaceSkeleton()
            case .byProgram: NetworkProgramSkeleton()
            case nil: NetworkPlainSkeleton()
            }
        }
        .padding(NetworkLayout.pageInsets)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(NetworkText.loading)
    }
}

/// The skeleton of a card by place, as F4 draws it: each block in its column, and each row at the height of the row it
/// stands for.
private struct NetworkPlaceSkeleton: View {
    var body: some View {
        NetworkCard { showsFirstSeen in
            NetworkColumns(minHeight: NetworkLayout.headerHeight, showsFirstSeen: showsFirstSeen) {
                NetworkSkeletonTitle(place: 0)
                NetworkSkeletonTitle(place: 1)
            }
            .background(SightColor.surface2)
            .frameProbe("header")
            ForEach(0 ..< NetworkLayout.skeletonRows, id: \.self) { place in
                row(place, showsFirstSeen: showsFirstSeen)
            }
        }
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

/// The skeleton of a card by program (views.md §15.9), with F4's blocks: the mark and the name, the address, and the
/// time, each row at the height of a program with one address.
private struct NetworkProgramSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NetworkProgramColumns {
                title(0)
                title(1)
            }
            .background(SightColor.surface2)
            .frameProbe("header")
            ForEach(0 ..< NetworkLayout.skeletonRows, id: \.self, content: row)
        }
        .networkCard()
    }

    private func title(_ place: Int) -> some View {
        NetworkSkeletonTitle(place: place)
            .frame(minHeight: NetworkLayout.headerHeight)
    }

    private func row(_ place: Int) -> some View {
        NetworkProgramColumns(
            paddingAbove: NetworkLayout.programPadding, paddingBelow: NetworkLayout.programPadding
        ) {
            HStack(spacing: NetworkLayout.programGap) {
                Color.clear.frame(width: AgentsLayout.chevron, height: NetworkLayout.programLine)
                AgentsSkeletonBlock(width: NetworkLayout.programLine, height: NetworkLayout.programLine)
                    .frameProbe("skeleton.\(place).mark")
                AgentsSkeletonBlock(width: NetworkLayout.skeletonCategoryWidths[place])
                    .frameProbe("skeleton.\(place).name")
            }
            block(NetworkLayout.skeletonServiceWidths[place], probe: "skeleton.\(place).address")
            block(NetworkLayout.skeletonAmountWidths[place], probe: "skeleton.\(place).lastSeen")
        }
        .overlay(alignment: .top) {
            if place > 0 {
                HairlineDivider()
            }
        }
        .frameProbe("skeleton.\(place)")
    }

    private func block(_ width: CGFloat, probe: String) -> some View {
        AgentsSkeletonBlock(width: width)
            .frameProbe(probe)
            .frame(maxWidth: .infinity, minHeight: NetworkLayout.programLine, alignment: .leading)
    }
}

/// The skeleton of a card that is not known yet: a header with no title, and one block in each row.
private struct NetworkPlainSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .frame(height: NetworkLayout.headerHeight)
                .background(SightColor.surface2)
                .frameProbe("header")
            ForEach(0 ..< NetworkLayout.skeletonRows, id: \.self) { place in
                AgentsSkeletonBlock(width: NetworkLayout.skeletonServiceWidths[place])
                    .frameProbe("skeleton.\(place).block")
                    .padding(.horizontal, NetworkLayout.rowLeading)
                    .frame(maxWidth: .infinity, minHeight: NetworkLayout.rowHeight(.service), alignment: .leading)
                    .overlay(alignment: .top) {
                        if place > 0 {
                            HairlineDivider()
                        }
                    }
                    .frameProbe("skeleton.\(place)")
            }
        }
        .networkCard()
    }
}

/// The block of a column's title, the first or the second: F4 draws no more.
private struct NetworkSkeletonTitle: View {
    let place: Int

    var body: some View {
        AgentsSkeletonBlock(width: NetworkLayout.skeletonHeaderWidths[place], height: AgentsLayout.skeletonLineHeight)
            .frameProbe("skeleton.title.\(place)")
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
