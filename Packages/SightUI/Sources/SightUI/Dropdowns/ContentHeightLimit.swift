// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// Lays its one view out at the height it asks for, up to a limit.
///
/// Around a `ScrollView` this makes a region as tall as its content until the limit, and one that scrolls past it. A
/// scroll view asks for its content's height when it is offered none, so one copy of the content is both measured and
/// shown. `ViewThatFits`, with the content beside a scroll view of the same content, builds everything in it twice at
/// each change once it no longer fits (docs/engineering/views.md §6.11). `ActivityHeightCap` offers its limit instead,
/// and a scroll view offered a height takes all of it, however little it holds.
struct ContentHeightLimit: Layout {
    /// The most height the view takes, whatever it is offered; or `nil` for no more than it is offered.
    let limit: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        guard let view = subviews.first else { return .zero }
        let own = view.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: own.width, height: min(own.height, limit ?? proposal.height ?? .infinity))
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// The most height a `ScrollsPastLimit` takes.
enum ScrollLimit: Equatable {
    /// All of its content's, with no scroll view: for images, which draw nothing of what is in one.
    case whole
    /// This many points.
    case points(CGFloat)
    /// What the views beside it leave of the room they are all offered.
    case room
}

/// A region of Glance that is as tall as what is in it until a limit, and scrolls past it: a dropdown's middle, and
/// what stands under the vitals strip.
struct ScrollsPastLimit<Content: View>: View {
    let limit: ScrollLimit
    @ViewBuilder let content: Content

    var body: some View {
        switch limit {
        case .whole:
            content
        case let .points(limit):
            scrolling(limit)
        case .room:
            scrolling(nil)
        }
    }

    /// One copy of the content, always in the scroll view, which is as tall as the content until the limit. While the
    /// content fits, nothing scrolls and nothing bounces.
    private func scrolling(_ limit: CGFloat?) -> some View {
        ContentHeightLimit(limit: limit) {
            ScrollView { content }
                .scrollBounceBehavior(.basedOnSize)
        }
    }
}
