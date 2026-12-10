// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The area right of the sidebar and under the toolbar, where a section's content goes: solid `surface-0`, with the
/// toolbar's hairline in `line` along its top (`.tbar`'s bottom border; `.main`).
///
/// The hairline is drawn over the content's first point rather than taking a row of its own, so the content starts
/// where the frame's `.view` does, 52 pt down the window. The content is laid out from the top left and fills the
/// area; a section applies `WindowLayout.contentInsets` itself, or runs to the edges.
struct WindowContentArea<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(SightColor.surface0)
            .overlay(alignment: .top) {
                HairlineDivider()
                    .frameProbe("detail.line")
            }
            .frameProbe("detail")
    }
}
