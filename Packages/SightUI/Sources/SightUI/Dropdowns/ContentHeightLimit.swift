// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// Lays its one view out at the height it asks for, up to a limit, whatever height it is offered.
///
/// Around a `ScrollView` this makes a region as tall as its content until the limit, and one that scrolls past it. A
/// scroll view asks for its content's height when it is offered none, so one copy of the content is both measured and
/// shown. `ViewThatFits`, with the content beside a scroll view of the same content, builds everything in it twice at
/// each change once it no longer fits (docs/engineering/views.md §6.11). `ActivityHeightCap` offers its limit instead,
/// and a scroll view offered a height takes all of it, however little it holds.
struct ContentHeightLimit: Layout {
    /// The most height the view takes.
    let limit: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        guard let view = subviews.first else { return .zero }
        let own = view.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: own.width, height: min(own.height, limit))
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}
