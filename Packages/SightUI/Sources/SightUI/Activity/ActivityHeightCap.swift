// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// Offers its one subview no more than `maximum` of height, and is the size the subview takes: no taller than it needs,
/// where `frame(maxHeight:)` would also grow to the room offered. With a `ViewThatFits` inside, a subview that fits the
/// maximum is drawn whole and one that does not scrolls inside it (the detail strip's height cap, views.md §13.12).
struct ActivityHeightCap: Layout {
    let maximum: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        guard let subview = subviews.first else { return .zero }
        return subview.sizeThatFits(offered(proposal))
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        subviews.first?.place(
            at: bounds.origin,
            anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
        )
    }

    /// The proposal with its height held to the maximum; an unspecified height is offered the maximum.
    private func offered(_ proposal: ProposedViewSize) -> ProposedViewSize {
        ProposedViewSize(width: proposal.width, height: proposal.height.map { min($0, maximum) } ?? maximum)
    }
}
