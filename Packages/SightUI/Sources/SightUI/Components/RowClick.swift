// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// A row that does, on a click anywhere in it, what its button does, and that has `surface-3` under it while the
/// pointer is over it (A3: `.row.can:hover`).
///
/// It is for the pointer alone. The button in the row stays the one control for the keyboard, VoiceOver, Voice Control
/// and Switch Control: a tap takes no focus, so Tab stops once in the row, and it gives the row's words no press
/// (`RowClickElementTests`). A click on the button is the button's, once. A row with nothing to do takes no click and
/// has no tint.
struct RowClick: ViewModifier {
    /// The row's name for the frame checks. Where a click counts is named after it, "row.0.click".
    let name: String
    let shape: RowShape
    /// What the row's button does, or `nil` for a row with no button.
    let press: (@MainActor () -> Void)?

    @State private var isHovered = false
    @Environment(\.rowUnderPointer) private var rowUnderPointer

    func body(content: Content) -> some View {
        if let press {
            let isTinted = isHovered || rowUnderPointer == name
            let shape = UnevenRoundedRectangle(cornerRadii: shape.corners, style: .continuous)
            content
                .environment(\.isOnTint, isTinted)
                .background(isTinted ? SightColor.surface3 : .clear, in: shape)
                .contentShape(shape)
                .onTapGesture(perform: press)
                .onHover { isHovered = $0 }
                .onDisappear { isHovered = false }
                .frameProbe("\(name).click")
        } else {
            content
        }
    }
}

/// The outline of a row's tint.
enum RowShape {
    /// A row with room around it (A3: `.row`, `border-radius: 8px`).
    case row
    /// A row between hairlines, from edge to edge (A7: `.tr`).
    case band
    /// The last row of a card, edge to edge, with the card's corners where it ends the card, or is all of it.
    case lastInCard(isOnly: Bool)

    var corners: RectangleCornerRadii {
        switch self {
        case .row:
            RectangleCornerRadii(
                topLeading: SightRadius.radiusMd, bottomLeading: SightRadius.radiusMd,
                bottomTrailing: SightRadius.radiusMd, topTrailing: SightRadius.radiusMd
            )
        case .band:
            RectangleCornerRadii()
        case let .lastInCard(isOnly):
            RectangleCornerRadii(
                topLeading: isOnly ? SightRadius.radiusLg : 0, bottomLeading: SightRadius.radiusLg,
                bottomTrailing: SightRadius.radiusLg, topTrailing: isOnly ? SightRadius.radiusLg : 0
            )
        }
    }
}

extension EnvironmentValues {
    /// The row to draw as it is under the pointer, by its name. An image has no pointer, so previews and frame checks
    /// name one.
    @Entry var rowUnderPointer: String?

    /// Whether a view stands on a row's tint, so that what is itself `surface-3` can be drawn to show there.
    @Entry var isOnTint = false
}

extension View {
    /// Has a click anywhere in the row do what its button does, and tints the row under the pointer.
    func rowClick(_ name: String, shape: RowShape = .row, press: (@MainActor () -> Void)?) -> some View {
        modifier(RowClick(name: name, shape: shape, press: press))
    }
}
