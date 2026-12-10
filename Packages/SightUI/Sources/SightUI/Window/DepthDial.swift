// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The depth dial in the window's toolbar (artboard 00, S1; B-frames' `.seg` labelled "Depth"): 1×, 4× and 16×, each
/// with its glyph of 1, 4 or 16 cells, in `ink-3`, or `accent` when selected.
///
/// It depends on nothing about where it is hosted: the window's toolbar bridged from SwiftUI, or an `NSToolbar` item
/// holding it (views.md §7). VoiceOver reads it as a segmented control named "Depth" with the segments "Glance",
/// "Detail" and "Inspect"; each segment's help tag is artboard 00's line.
public struct DepthDial: View {
    @Binding private var depth: Depth

    /// Makes the dial on a depth.
    public init(depth: Binding<Depth>) {
        _depth = depth
    }

    public var body: some View {
        SightSegmentedControl(
            label: WindowSpoken.depthDial,
            options: Depth.allCases,
            selection: $depth,
            name: \.name,
            help: \.help,
            probe: "dial"
        ) { depth, isSelected in
            HStack(spacing: WindowLayout.segmentGlyphSpacing) {
                DepthGlyph(cells: depth.cells)
                    .fill(isSelected ? SightColor.accent : SightColor.ink3)
                    .frame(width: WindowLayout.depthGlyphSide, height: WindowLayout.depthGlyphSide)
                    .frameProbe("dial.glyph.\(depth.rawValue)")
                Text(verbatim: depth.shown)
                    .sightType(.control)
                    .foregroundStyle(isSelected ? SightColor.ink : SightColor.ink2)
                    .frameProbe("dial.label.\(depth.rawValue)")
            }
        }
    }
}
