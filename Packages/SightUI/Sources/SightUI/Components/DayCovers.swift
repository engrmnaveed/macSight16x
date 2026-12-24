// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// Whose processes a day's connections were read of, "Covers" and "Your processes" on one line, in the words and the
/// type the System section's list has for it (decision #33): under the card in Network, and under the chips in
/// Activity. One element for VoiceOver.
struct DayCovers: View {
    let scope: ProcessList.Scope

    var body: some View {
        let line = DropdownSpoken.covers(scope)
        HStack(spacing: SightSpacing.space2) {
            Text(verbatim: line.label)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink2)
            Text(verbatim: line.value)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink)
                .frameProbe("covers.value")
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .spoken(line)
        .frameProbe("covers")
    }
}
