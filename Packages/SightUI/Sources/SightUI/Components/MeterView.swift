// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The 16-cell meter as drawn inside the app, in color: lit cells in `cell-on`, unlit in `cell-off` (A1, A3).
///
/// Its geometry is the menu bar glyph's (`size-bar-glyph`: four cells of 3 pt with 1 pt gaps and a 0.5 pt inset)
/// times a whole multiple, so the header's 32 pt meter is the 16 pt glyph at twice the size. Calm levels only;
/// the signals arrive with M3. Hidden from VoiceOver: the status sentence beside it says what it shows.
public struct MeterView: View {
    /// The bar glyph's parts, in points, from the usage of `size-bar-glyph` in `tokens.json`.
    enum BarGlyph {
        static let cell: CGFloat = 3
        static let gap: CGFloat = 1
        static let inset: CGFloat = 0.5
    }

    private let picture: MeterPicture
    private let multiple: CGFloat

    /// Makes a meter at a whole multiple of the menu bar glyph's size.
    public init(_ picture: MeterPicture, multiple: CGFloat) {
        self.picture = picture
        self.multiple = multiple
    }

    public var body: some View {
        let cell = BarGlyph.cell * multiple
        let gap = BarGlyph.gap * multiple
        VStack(spacing: gap) {
            ForEach(0 ..< MeterPicture.size, id: \.self) { row in
                HStack(spacing: gap) {
                    ForEach(0 ..< MeterPicture.size, id: \.self) { column in
                        Rectangle()
                            .fill(picture.isLit(row: row, column: column) ? SightColor.cellOn : SightColor.cellOff)
                            .frame(width: cell, height: cell)
                    }
                }
            }
        }
        .padding(BarGlyph.inset * multiple)
        .frame(width: SightSize.sizeBarGlyph * multiple, height: SightSize.sizeBarGlyph * multiple)
        .accessibilityHidden(true)
    }
}
