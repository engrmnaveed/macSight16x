// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The 16-cell meter as drawn inside the app, in color: lit cells in `cell-on`, unlit in `cell-off` (A1, A3).
///
/// It draws `MeterPicture.cells(multiple:scale:)`, as the menu bar does, so the header's 32 pt meter is the 16 pt menu
/// bar glyph at twice the size and Settings' preview is that glyph itself, on whole pixels at 1× and 2×. Calm levels
/// only; the signals arrive with M3. Increase Contrast draws unlit cells at 40 percent, through `cell-off`. Hidden from
/// VoiceOver: what stands beside it, or around it, says what it shows.
public struct MeterView: View {
    private let picture: MeterPicture
    private let multiple: CGFloat

    @Environment(\.displayScale) private var displayScale

    /// Makes a meter at a multiple of the menu bar glyph's size.
    public init(_ picture: MeterPicture, multiple: CGFloat) {
        self.picture = picture
        self.multiple = multiple
    }

    public var body: some View {
        // `radius-xs` is the cells' at sizes above 32 pt, twice the glyph's; up to there they are square.
        let radius = multiple > 2 ? SightRadius.radiusXs : 0
        Canvas { context, _ in
            for cell in picture.cells(multiple: multiple, scale: displayScale) {
                let shape = radius > 0 ? Path(roundedRect: cell.rect, cornerRadius: radius) : Path(cell.rect)
                context.fill(shape, with: .color(cell.isLit ? SightColor.cellOn : SightColor.cellOff))
            }
        }
        .frame(width: SightSize.sizeBarGlyph * multiple, height: SightSize.sizeBarGlyph * multiple)
        .accessibilityHidden(true)
    }
}
