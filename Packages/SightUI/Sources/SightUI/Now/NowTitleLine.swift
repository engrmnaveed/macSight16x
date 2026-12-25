// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The first line of a row of the Now page (B1): the name, the project and how long it has run, one after the other on
/// one baseline.
///
/// The length has all the width it needs. The name has what it needs of the rest, but for the least that a project
/// keeps, and the project has what is left. A stack cannot be told so: it shares the rest between the two, or leaves
/// the project less than the mark that says it is cut, and a text with less room than that is drawn whole, over the
/// length.
struct NowTitleLine: Layout {
    /// What a subview is, from which its room follows.
    enum Part: Sendable {
        case name, project, length
    }

    /// How wide the name and the project are drawn.
    struct Widths: Equatable {
        var name: CGFloat
        var project: CGFloat
    }

    /// Which part a subview is (`titlePart(_:)`).
    fileprivate struct PartKey: LayoutValueKey {
        static let defaultValue = Part.name
    }

    /// The name's and the project's widths in a room, from how wide each part is with nothing beside it. One that is
    /// not there is `nil`.
    static func widths(name: CGFloat, project: CGFloat?, length: CGFloat?, in room: CGFloat) -> Widths {
        let gap = project == nil && length == nil ? 0 : NowLayout.nameGap
        let rest = max(0, room - gap - (length ?? 0))
        let kept = min(project ?? 0, NowLayout.leastProject)
        let drawn = min(name, max(0, rest - kept))
        return Widths(name: drawn, project: min(project ?? 0, rest - drawn))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let frames = frames(in: proposal.width ?? .infinity, subviews)
        return CGSize(width: frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        // The room is the one that was offered: what the line took of it can be less.
        for (subview, frame) in zip(subviews, frames(in: proposal.width ?? bounds.width, subviews)) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    /// Where each subview stands from the line's top left corner, in their order.
    private func frames(in room: CGFloat, _ subviews: Subviews) -> [CGRect] {
        let whole = { (part: Part) in
            subviews.first { $0[PartKey.self] == part }?.sizeThatFits(.unspecified).width
        }
        let widths = Self.widths(
            name: whole(.name) ?? 0, project: whole(.project), length: whole(.length), in: room
        )
        let drawn = subviews.map { subview in
            let width: CGFloat? = switch subview[PartKey.self] {
            case .name: widths.name
            case .project: widths.project
            case .length: nil
            }
            return subview.dimensions(in: ProposedViewSize(width: width, height: nil))
        }
        let baseline = drawn.map { $0[VerticalAlignment.firstTextBaseline] }.max() ?? 0
        var left: CGFloat = 0
        return zip(subviews, drawn).enumerated().map { place, part in
            left += place == 1 ? NowLayout.nameGap : 0
            defer { left += part.1.width }
            let top = baseline - part.1[VerticalAlignment.firstTextBaseline]
            return CGRect(x: left, y: top, width: part.1.width, height: part.1.height)
        }
    }
}

extension View {
    /// Says which part of the line a subview of `NowTitleLine` is. It goes last, on what the line itself holds.
    func titlePart(_ part: NowTitleLine.Part) -> some View {
        layoutValue(key: NowTitleLine.PartKey.self, value: part)
    }
}
