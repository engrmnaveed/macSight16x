// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// A possible agent's chip (B6: `.chip.notice`): 20 high with `radius-sm` corners and `space-2` at the sides, a ring
/// with a dot and the word "Possible agent" in `caption`, in `notice` on `notice-soft`. Never the accent, which is for
/// agents and bots only. With Increase Contrast it gains a `line` outline (`.sight.ic .chip`). The glyph is hidden from
/// VoiceOver: the word says it, so the notice is never told by color or shape alone.
struct AgentsNoticeChip: View {
    let text: String

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.sightIncreasedContrast) private var contrastOverride

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SightRadius.radiusSm, style: .continuous)
        let stronger = contrastOverride ?? (contrast == .increased)
        HStack(spacing: SightSpacing.space1) {
            Image(systemName: ActivityLead.symbol(.new))
                .font(.system(size: AgentsLayout.smallGlyph, weight: .semibold))
                .accessibilityHidden(true)
            Text(verbatim: text)
                .sightType(.caption)
                .lineLimit(1)
        }
        .foregroundStyle(SightColor.notice)
        .padding(.horizontal, SightSpacing.space2)
        .frame(height: AgentsLayout.chipHeight)
        .background { shape.fill(SightColor.noticeSoft) }
        .overlay {
            if stronger {
                shape.strokeBorder(SightColor.line, lineWidth: HairlineDivider.width)
            }
        }
        .fixedSize()
    }
}

/// A line of recent activity (B6: `.spk.agent`, 64 × 16): the heights of an `AgentTrend` joined by a round-capped line
/// in `accent`, an agent's or a bot's own, 1.25 pt wide and 1.75 with Increase Contrast (the stroke tokens). Stretched
/// to its box, as the frame's `preserveAspectRatio="none"`. Decorative to VoiceOver: the row's words say what matters.
struct AgentsSparkline: View {
    let trend: AgentTrend

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.sightIncreasedContrast) private var contrastOverride

    var body: some View {
        let width = Sparkline.Stroke.width(increasedContrast: increasedContrast(contrastOverride, system: contrast))
        AgentsSparklineShape(heights: trend.heights)
            .stroke(SightColor.accent, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            .frame(height: AgentsLayout.sparklineHeight)
            .accessibilityHidden(true)
    }
}

/// The heights as one open line across a rectangle, the oldest at its left edge and 1 at its top.
struct AgentsSparklineShape: Shape {
    let heights: [Double]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard heights.count >= 2 else { return path }
        let step = rect.width / CGFloat(heights.count - 1)
        let points = heights.enumerated().map { place, height in
            CGPoint(x: rect.minX + CGFloat(place) * step, y: rect.maxY - CGFloat(height) * rect.height)
        }
        path.addLines(points)
        return path
    }
}

/// A sentence said once at the top (F3: `.banner` with a dashed circle): `body` in `ink` on `surface-2` with
/// `radius-md` corners, no button. The glyph is hidden from VoiceOver; the sentence is the element.
struct AgentsBanner: View {
    let text: String

    var body: some View {
        HStack(spacing: SightSpacing.space2) {
            Image(systemName: "circle.dashed")
                .font(.system(size: AgentsLayout.bannerGlyph))
                .foregroundStyle(SightColor.ink3)
                .accessibilityHidden(true)
            Text(verbatim: text)
                .sightType(.body)
                .foregroundStyle(SightColor.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(SystemLayout.noticePadding)
        .frame(maxWidth: .infinity, minHeight: SystemLayout.noticeHeight, alignment: .leading)
        .background(
            SightColor.surface2,
            in: RoundedRectangle(cornerRadius: SightRadius.radiusMd, style: .continuous)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

/// One line under what is listed that says why it may be less than there is (the lead's ruling G3): a dashed circle in
/// `ink-3` and the caller's words in `caption` and `ink-2`, wrapped where they do not fit. It is no card and no banner:
/// the Unavailable card stands in place of the rows only where there is nothing to list. One element for VoiceOver, the
/// words; the glyph is hidden.
struct AgentsNoticeLine: View {
    let text: String
    /// Whether the line is centred, as under Empty's centred sentences, or at the leading edge, as under the cards.
    var isCentered = false
    /// The room at its sides: a little in from the edge of the cards it stands under, or none under a sentence, whose
    /// edge it shares.
    var inset = SightSpacing.space1
    /// What the frame checks find it by: a session's page can have two of them.
    var probe = "notice"

    var body: some View {
        HStack(spacing: SightSpacing.space1) {
            Image(systemName: "circle.dashed")
                .font(.system(size: AgentsLayout.smallGlyph))
                .foregroundStyle(SightColor.ink3)
                .accessibilityHidden(true)
            Text(verbatim: text)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink2)
                .multilineTextAlignment(isCentered ? .center : .leading)
                .agentsWrapped()
        }
        .frame(maxWidth: .infinity, alignment: isCentered ? .center : .leading)
        .frameProbe(probe)
        .padding(.horizontal, inset)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

/// A block of the loading state in `surface-3`, at its final size and with its own corners. Never a spinner. Hidden
/// from VoiceOver.
struct AgentsSkeletonBlock: View {
    var width: CGFloat?
    var height: CGFloat = SystemLayout.skeletonLine
    var radius: CGFloat = SystemLayout.skeletonRadius

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(SightColor.surface3)
            .frame(width: width, height: height)
            .accessibilityHidden(true)
    }
}

/// A row's cells in their columns, left to right and centred on the row's height, the widths from
/// `AgentsLayout.columns(width:_:)`: the tile, the name, the middle cell and the scope, the sparkline and Pause of the
/// variant. One layout for every row of a card, so the columns line up.
struct AgentsColumnsLayout: Layout {
    let variant: AgentsLayout.Variant

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let width = proposal.width ?? AgentsLayout.minimumWidth(variant)
        let widths = AgentsLayout.columns(width: width, variant).widths
        let height = zip(subviews, widths)
            .map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }
            .max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        let widths = AgentsLayout.columns(width: bounds.width, variant).widths
        var edge = bounds.minX
        for (subview, width) in zip(subviews, widths) {
            subview.place(
                at: CGPoint(x: edge, y: bounds.midY),
                anchor: .leading,
                proposal: ProposedViewSize(width: width, height: nil)
            )
            edge += width + AgentsLayout.columnGap
        }
    }
}

/// A compact row's four cells in their columns (F3: `.crow`), the widths from `AgentsLayout.crowdColumns(width:)`.
struct AgentsCrowdLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let width = proposal.width ?? 0
        let widths = AgentsLayout.crowdColumns(width: width)
        let height = zip(subviews, widths)
            .map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }
            .max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        let widths = AgentsLayout.crowdColumns(width: bounds.width)
        var edge = bounds.minX
        for (subview, width) in zip(subviews, widths) {
            subview.place(
                at: CGPoint(x: edge, y: bounds.midY),
                anchor: .leading,
                proposal: ProposedViewSize(width: width, height: nil)
            )
            edge += width + AgentsLayout.crowdGap
        }
    }
}
