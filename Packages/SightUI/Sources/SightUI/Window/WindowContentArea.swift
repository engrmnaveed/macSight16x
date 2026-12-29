// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The area right of the sidebar and under the toolbar, where a section's content goes: solid `surface-0`, with the
/// toolbar's hairline in `line` along its top (`.tbar`'s bottom border; `.main`).
///
/// The hairline is drawn over the content's first point rather than taking a row of its own, so the content starts
/// where the frame's `.view` does, 52 pt down the window. The content is laid out from the top left and fills the
/// area; a section applies `WindowLayout.contentInsets` itself, or runs to the edges.
///
/// Whatever stands in it, the area is as large as the room it is offered and asks for none. The split view asks for its
/// least size at no width, where a sentence that wraps and is never cut is more than a thousand points high, and it
/// would make the whole window's content that high: the sidebar's rows and the top of the page would then stand above
/// the window, and a list would have the room for all its lines and not scroll (`MainWindowRoomTests`).
///
/// What the content scrolls ends at the hairline. SwiftUI lets a scroll view that touches the top of the area run on
/// under the toolbar, which covers nothing, so the content is cut there. The background is not: it is what stands
/// under the title.
struct WindowContentArea<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
            .clipped()
            .background(SightColor.surface0)
            .overlay(alignment: .top) {
                HairlineDivider()
                    .frameProbe("detail.line")
            }
            .frameProbe("detail")
    }
}
