// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// A text of the hold prompt with each name in it cut to the room it has (`HoldNameFit`). Every text of the prompt that
/// can hold a name is drawn by this, so that no name can take more. It sets no type itself.
struct HoldWords: View {
    /// What room the names in a text have.
    enum Room {
        /// This much for each name.
        case name(CGFloat)
        /// What the words around the name leave of this much, so that the two stay on one line.
        case line(CGFloat)
    }

    private let text: AttributedString
    private let style: TypeStyle
    private let room: Room

    @Environment(\.fontResolutionContext) private var fonts

    /// A text made of several, set in `style`. Its names have what `HoldLayout` gives a name in that type.
    init(_ text: AttributedString, in style: TypeStyle) {
        self.text = text
        self.style = style
        room = .name(HoldLayout.nameWidth(style))
    }

    /// A text set in `style`, with room of its own for its names where it is given.
    init(_ text: ActivityCellText, in style: TypeStyle, room: Room? = nil) {
        self.text = text.text
        self.style = style
        self.room = room ?? .name(HoldLayout.nameWidth(style))
    }

    var body: some View {
        // Digits are drawn as wide as each other (`sightType`), so they are measured so.
        let font = { (font: Font) in font.monospacedDigit().resolve(in: fonts).ctFont }
        let width = switch room {
        case let .name(width): width
        case let .line(width): width - HoldNameFit.widthAroundNames(text, words: font(style.font))
        }
        Text(HoldNameFit(width: width, lineHeight: style.lineHeight).fitted(text, font: font))
    }
}
