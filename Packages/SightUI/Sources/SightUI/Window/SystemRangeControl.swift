// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// System's range control in the window's toolbar (B16, B17: `.seg` labelled "Range for every chart"): 1 h, 24 h,
/// 7 d and 30 d, one range for every chart in the section.
///
/// It fills the toolbar's slot for a section's range, which M2's sections fill with their "Today" menu. Like the
/// dial, it depends on nothing about where it is hosted. VoiceOver gets a group named "Range for every chart"
/// holding one button for each range, named in full: "1 hour", "24 hours", "7 days", "30 days".
public struct SystemRangeControl: View {
    @Binding private var range: SystemRange

    /// Makes the control on a range.
    public init(range: Binding<SystemRange>) {
        _range = range
    }

    public var body: some View {
        SightSegmentedControl(
            label: WindowSpoken.rangeControl,
            options: SystemRange.allCases,
            selection: $range,
            name: \.spoken,
            probe: "range"
        ) { range, isSelected in
            Text(verbatim: range.shown)
                .sightType(.control)
                .foregroundStyle(isSelected ? SightColor.ink : SightColor.ink2)
                .frameProbe("range.label.\(range.rawValue)")
        }
    }
}
