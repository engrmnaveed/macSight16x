// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// Hangs Glance from the top edge of the panel that hosts it, at its own height, and reports that height when it
/// changes, so the panel can follow (docs/engineering/views.md §6.11).
///
/// The panel's height is set a moment after its content's: a top user's row opens inside the view, and only then does
/// the panel learn of it. Until it does, the content keeps its top edge under the menu bar and the panel cuts it at the
/// bottom, where a hosting view left to itself would center it and make it jump.
public struct GlanceHanger<Content: View>: View {
    private let onHeightChange: @MainActor (CGFloat) -> Void
    private let content: Content

    /// Hangs content, and says how tall it is as it first appears and whenever that changes.
    public init(onHeightChange: @escaping @MainActor (CGFloat) -> Void, @ViewBuilder content: () -> Content) {
        self.onHeightChange = onHeightChange
        self.content = content()
    }

    public var body: some View {
        HangingLayout {
            content
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { height in
                    onHeightChange(height)
                }
        }
    }
}

/// Places one view at the top of the height it is offered, at the view's own height. Offered no limit it is as tall as
/// the view, which is how the panel asks what height to take.
struct HangingLayout: Layout {
    /// More height than any display has: an offer of this much or more asks for the view's own size.
    static let unlimited: CGFloat = 100_000

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        guard let view = subviews.first else { return .zero }
        let own = view.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        guard let offered = proposal.height, offered < Self.unlimited else { return own }
        return CGSize(width: own.width, height: offered)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: proposal.width, height: nil))
    }
}
