// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The lines that say what a day's page leaves out or may have missed, one under another, in `caption` and `ink-2`:
/// under the day's sentence in Network, and under the chips in Activity. No frame draws them. Everything wraps and
/// nothing is cut; without a line it is nothing at all.
struct DayNotes: View {
    let notes: [String]
    /// Whether the lines are centred, as under a page's centred words, or at the leading edge, as over a card.
    var isCentered = false

    /// Between two lines.
    static let gap = SightSpacing.space0_5

    var body: some View {
        if !notes.isEmpty {
            VStack(alignment: isCentered ? .center : .leading, spacing: Self.gap) {
                ForEach(notes.indices, id: \.self) { place in
                    Text(verbatim: notes[place])
                        .sightType(.caption)
                        .foregroundStyle(SightColor.ink2)
                        .multilineTextAlignment(isCentered ? .center : .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frameProbe("note.\(place)")
                }
            }
        }
    }
}
