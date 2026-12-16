// SPDX-License-Identifier: Apache-2.0

import CoreGraphics

/// Sizes of the metric dropdowns that the frames A7a and A7b fix and no token holds, each with its source.
///
/// Everything else is a design-system token, and the header and footer are Glance's (`GlanceLayout`). A gap off the
/// spacing scale was snapped to the scale (decided in M1-12); each difference is listed in
/// `docs/engineering/views.md` §6.
enum DropdownLayout {
    /// The tallest a dropdown is drawn; past it the middle scrolls between the fixed header and footer (screen-spec
    /// A7: "each under 640 px"; A4: the popover's limit).
    static let maximumHeight: CGFloat = 640
    /// The chart's height (A7: the chart's `svg`, 72 px).
    static let chartHeight: CGFloat = 72
    /// The column of axis labels beside the chart (A7: 30 px).
    static let axisWidth: CGFloat = 30
    /// The gap between the chart and its axis labels (A7: 6 px, off the scale).
    static let axisGap = SightSpacing.space1
    /// The gap under the chart's title (A7: 6 px, off the scale).
    static let titleGap = SightSpacing.space2
    /// The chart's plot as Glance draws it, 290 pt: the content less the chart's padding on each side, the axis labels
    /// and the gap beside them (`DropdownGeometryTests` measures it). It sets the step of the chart's "now"
    /// (`ChartStep`).
    static var plotWidth: CGFloat {
        GlanceLayout.contentWidth - 2 * SightSpacing.space3 - axisWidth - axisGap
    }

    /// The height of the per-core bars (A7a: 32 px), above their 1 pt baseline.
    static let coreBarsHeight: CGFloat = 32
    /// The widest a core's bar is drawn (A7a: 16 px); with more cores they share the width.
    static let coreBarMaximumWidth: CGFloat = 16
    /// The gap between two cores' bars (A7a: 3 px, off the scale).
    static let coreBarGap = SightSpacing.space0_5
    /// A bar beside a figure (A7: `.hbar`, 6 px).
    static let barHeight: CGFloat = 6
    /// The bar of a whole, such as installed memory (A7b: `.hbar.tall`, 10 px).
    static let tallBarHeight: CGFloat = 10
    /// The width of the bar column in the top users (A7: 64 px).
    static let rowBarWidth: CGFloat = 64
    /// The least width of a figure in the top users (A7: 48 px); a wider figure widens its column, never cut.
    static let figureWidth: CGFloat = 48
    /// The icon column of the top users (A7: `.app.s20`, 20 px).
    static let iconSize: CGFloat = 20
    /// The column of the pressure label (A7b: 64 px).
    static let pressureLabelWidth: CGFloat = 64
    /// A legend key's line (A7: `.key > i`, 14 by 2 px).
    static let keyLine = CGSize(width: 14, height: 2)
    /// The third series' dots: on, then off (A7: `.chart .s3`, `stroke-dasharray: 1 3`, round caps).
    static let dots: [CGFloat] = [1, 3]
    /// The third part of a bar, in stripes across: on, then off (A7b: `.hbar > b.v3`, 2 px and 2 px).
    static let barStripes: (on: CGFloat, off: CGFloat) = (2, 2)
}
