// SPDX-License-Identifier: Apache-2.0

import CoreGraphics

/// The 16-cell meter as the menu bar draws it: one template image in one ink (A1, spike S5 §6).
///
/// A template image keeps only its opacity; the menu bar supplies the color, the highlight while the menu is open and
/// the dimming on an inactive display. So the glyph has no color of its own and nothing that depends on the bar's
/// appearance: lit cells are opaque, unlit cells take the opacity of `cell-off`, 22 percent, or 40 percent with
/// Increase Contrast. Core Graphics only, so it draws the same in an image's drawing handler, a test's bitmap or a
/// preview.
public enum MeterGlyph {
    /// The opacity of a lit cell.
    public static let litOpacity: CGFloat = 1

    /// The opacity of an unlit cell: the alpha of `cell-off`, with or without Increase Contrast.
    ///
    /// The token has one alpha in both themes (a test checks it), so a template image can carry it.
    public static func unlitOpacity(increasedContrast: Bool) -> CGFloat {
        let token = ColorToken.cellOff
        let alpha = increasedContrast ? token.increaseContrastLight.alpha : token.light.alpha
        return CGFloat(alpha) / 255
    }

    /// Draws a picture into the square of `size-bar-glyph` at the origin of a context's user space.
    ///
    /// The context's units are points, with the y axis up, as Core Graphics and an unflipped image's drawing handler
    /// give it; the glyph's top row is drawn at the top of the square. `scale` is the device pixels per point that
    /// the context draws at, so the cells can be put on the pixel grid (`MeterPicture.cells(multiple:scale:)`). The
    /// context's state is left as it was found.
    public static func draw(_ picture: MeterPicture, in context: CGContext, scale: CGFloat, increasedContrast: Bool) {
        let side = SightSize.sizeBarGlyph
        let unlit = unlitOpacity(increasedContrast: increasedContrast)
        context.saveGState()
        defer { context.restoreGState() }
        for cell in picture.cells(multiple: 1, scale: scale) {
            // The cells are laid out from the top left; Core Graphics counts y from the bottom.
            let rect = CGRect(
                x: cell.rect.minX,
                y: side - cell.rect.maxY,
                width: cell.rect.width,
                height: cell.rect.height
            )
            // Black is a template image's ink: the menu bar keeps only each pixel's coverage and gives it its own
            // color, so the gray level is never seen.
            context.setFillColor(gray: 0, alpha: cell.isLit ? litOpacity : unlit)
            context.fill(rect)
        }
    }
}
