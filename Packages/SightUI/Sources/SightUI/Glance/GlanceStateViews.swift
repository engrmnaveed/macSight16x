// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The top of Glance while its sentence is not known yet (F1, Loading): a block in the place of each of its two lines.
/// Never a spinner. One element for VoiceOver, "Loading status".
struct GlanceStatusSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: SightSpacing.space2) {
            AgentsSkeletonBlock(
                width: GlanceActorsLayout.statusBlock.width,
                height: GlanceActorsLayout.statusBlock.height
            )
            .frameProbe("skeleton.status")
            AgentsSkeletonBlock(
                width: GlanceActorsLayout.statusDetailBlock.width,
                height: GlanceActorsLayout.statusDetailBlock.height
            )
            .frameProbe("skeleton.detail")
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(GlanceText.loadingStatus)
    }
}

/// The agents before anything has been read (F1, Loading): the heading, four rows at their final size with a block for
/// each tile, name and line, and one for the line under them. One element for VoiceOver, "Active now, loading".
struct GlanceActorsSkeleton: View {
    let heading: GlanceActorsHeading

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                GlanceHeadingLine(heading: heading)
                ForEach(GlanceActorsLayout.nameBlocks.indices, id: \.self) { place in
                    row(place)
                }
            }
            .padding(.horizontal, GlanceActorsLayout.sectionInset)
            .padding(.bottom, GlanceActorsLayout.sectionInset)
            HairlineDivider()
            AgentsSkeletonBlock(width: GlanceActorsLayout.onlineBlock)
                .padding(.horizontal, GlanceActorsLayout.edge)
                .frame(minHeight: SightSize.sizeRow)
                .frameProbe("skeleton.online")
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(heading.loading)
    }

    private func row(_ place: Int) -> some View {
        HStack(spacing: GlanceActorsLayout.rowGap) {
            AgentsSkeletonBlock(
                width: AgentsLayout.TileSize.row.rawValue,
                height: AgentsLayout.TileSize.row.rawValue,
                radius: SightRadius.radiusMd
            )
            VStack(alignment: .leading, spacing: SightSpacing.space2) {
                AgentsSkeletonBlock(width: GlanceActorsLayout.nameBlocks[place])
                AgentsSkeletonBlock(
                    width: GlanceActorsLayout.lineBlocks[place],
                    height: GlanceActorsLayout.lineBlockHeight
                )
            }
        }
        .padding(.horizontal, GlanceActorsLayout.rowPadding)
        .frame(maxWidth: .infinity, minHeight: SightSize.sizeRow2, alignment: .leading)
        .frameProbe("skeleton.\(place)")
    }
}

/// Nothing was ever online (F1, Empty): the caller's sentence, centered, in `body` and `ink-2`.
struct GlanceEmptyView: View {
    let sentence: String

    var body: some View {
        Text(verbatim: sentence)
            .sightType(.body)
            .foregroundStyle(SightColor.ink2)
            .multilineTextAlignment(.center)
            .agentsWrapped()
            .frameProbe("empty.words")
            .padding(GlanceActorsLayout.emptyPadding)
            .frame(maxWidth: .infinity)
    }
}

/// Connections cannot be seen (F1, Unavailable): a dashed circle and the caller's sentence in `body` and `ink`. No
/// button, since nothing here turns anything on. The glyph is hidden from VoiceOver.
struct GlanceUnavailableView: View {
    let sentence: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: SightSpacing.space2) {
            Image(systemName: "circle.dashed")
                .font(.system(size: GlanceActorsLayout.unavailableGlyph))
                .foregroundStyle(SightColor.ink3)
                .accessibilityHidden(true)
                .frameProbe("unavailable.glyph")
            Text(verbatim: sentence)
                .sightType(.body)
                .foregroundStyle(SightColor.ink)
                .agentsWrapped()
                .frameProbe("unavailable.words")
        }
        .padding(.vertical, SightSpacing.space4)
        .padding(.horizontal, GlanceActorsLayout.edge)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(sentence)
    }
}
