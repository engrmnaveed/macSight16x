// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The depth dial in the window's toolbar (artboard 00, S1; B-frames' `.seg` labelled "Depth"): 1×, 4× and 16×, each
/// with its glyph of 1, 4 or 16 cells, in `ink-3`, or `accent` when selected.
///
/// It depends on nothing about where it is hosted: the window's toolbar bridged from SwiftUI, or an `NSToolbar` item
/// holding it (views.md §7). VoiceOver gets a group named "Depth" holding one button for each segment, "Glance",
/// "Detail" and "Inspect"; each segment's help tag is artboard 00's line. A depth the section does not offer is drawn
/// disabled (`.seg>[disabled]`), dimmed for VoiceOver, with the section's reason as its help tag, so it never ignores
/// a click (Activity's 16× until it is built, views.md §13.10).
public struct DepthDial: View {
    @Binding private var depth: Depth
    private let offered: [Depth]
    private let notOffered: String?

    /// Makes the dial on a depth, offering every depth.
    public init(depth: Binding<Depth>) {
        self.init(depth: depth, offered: Depth.allCases, notOffered: nil)
    }

    /// Makes the dial on a depth, offering `offered`, and drawing every other depth disabled with `notOffered` as its
    /// help tag.
    init(depth: Binding<Depth>, offered: [Depth], notOffered: String?) {
        _depth = depth
        self.offered = offered
        self.notOffered = notOffered
    }

    /// Whether a segment can be chosen: only a depth the section offers.
    nonisolated static func isEnabled(_ depth: Depth, offered: [Depth]) -> Bool {
        offered.contains(depth)
    }

    /// A segment's help tag: artboard 00's line for a depth offered, the section's reason for one it does not offer.
    nonisolated static func help(_ depth: Depth, offered: [Depth], notOffered: String?) -> String {
        offered.contains(depth) ? depth.help : notOffered ?? depth.help
    }

    public var body: some View {
        let offered = offered
        let notOffered = notOffered
        SightSegmentedControl(
            label: WindowSpoken.depthDial,
            options: Depth.allCases,
            selection: $depth,
            name: \.name,
            help: { Self.help($0, offered: offered, notOffered: notOffered) },
            isEnabled: { Self.isEnabled($0, offered: offered) },
            probe: "dial",
            segment: { depth, isSelected in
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
        )
    }
}
