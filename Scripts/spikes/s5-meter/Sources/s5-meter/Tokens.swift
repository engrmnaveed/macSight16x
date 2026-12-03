// SPDX-License-Identifier: Apache-2.0

import CoreGraphics

/// Values the meter needs, copied by hand from `docs/design/design-system/tokens.json`
/// because the generated tokens (M0-06) do not exist yet. Each names its token.
/// Geometry that is not a token comes from design-system README §3 or the A1 frame.
enum Tokens {
    /// An sRGB color with alpha, 0...1.
    struct RGBA: Sendable, Equatable {
        let red: Double
        let green: Double
        let blue: Double
        let alpha: Double

        init(hex: UInt32, alpha: Double = 1) {
            red = Double((hex >> 16) & 0xFF) / 255
            green = Double((hex >> 8) & 0xFF) / 255
            blue = Double(hex & 0xFF) / 255
            self.alpha = alpha
        }

        init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
            self.red = red
            self.green = green
            self.blue = blue
            self.alpha = alpha
        }

        func withAlpha(_ value: Double) -> RGBA {
            RGBA(red: red, green: green, blue: blue, alpha: value)
        }

        var cgColor: CGColor {
            CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
        }
    }

    /// The light and dark values of one color token.
    struct ThemeColor: Sendable {
        let light: RGBA
        let dark: RGBA
    }

    // MARK: Status colors, used only by the fused signal

    /// Token `notice`: the ring, review waiting.
    static let notice = ThemeColor(light: RGBA(hex: 0x1D5FD1), dark: RGBA(hex: 0x7FB0FF))
    /// Token `warn`: the pause, held.
    static let warn = ThemeColor(light: RGBA(hex: 0x8A5700), dark: RGBA(hex: 0xF5C04A))
    /// Token `danger`: the octagon, stopped.
    static let danger = ThemeColor(light: RGBA(hex: 0xB3261E), dark: RGBA(hex: 0xFF8A80))

    // MARK: Cells

    /// Token `cell-off`: an unlit cell is the lit color at alpha 0x38 (22%).
    static let cellOffAlpha = Double(0x38) / 255
    /// Token rule `increaseContrast`: unlit cells at 40% when Increase Contrast is on.
    static let cellOffAlphaIncreaseContrast = 0.40

    // MARK: Geometry, in points

    /// Token `size-bar-glyph`: the meter in the menu bar is 16 px.
    static let barGlyph: CGFloat = 16
    /// Token `size-bar-glyph` usage: "4 cells of 3px with 1px gaps, 0.5px inset".
    static let cell: CGFloat = 3
    static let gap: CGFloat = 1
    static let inset: CGFloat = 0.5

    /// A1 frame (`.m16>i.sig.ring` in the handoff CSS): ring stroke max(1.5, 0.45 × cell).
    static let ringStroke: CGFloat = max(1.5, 0.45 * cell)
    /// A1 frame (`.m16>i.hollow`): hollow cell border max(1, cell / 4).
    static let hollowStroke: CGFloat = max(1, cell / 4)
    /// A1 frame (`.m16>i.sig.stop`): octagon corners cut at 29% of the side.
    static let octagonCut: CGFloat = 0.29
    /// A1 frame (`.m16.off`): protection off dims unlit cells to 12% and lit cells to 42%.
    static let offUnlitAlpha = 0.12
    static let offLitAlpha = 0.42
    /// A1 frame (`.m16.off::after`): the slash is 132% of the mark long and
    /// max(1.5, 0.42 × cell) thick, at 45 degrees, rising to the right.
    static let slashLengthFactor: CGFloat = 1.32
    static let slashThickness: CGFloat = max(1.5, 0.42 * cell)
    /// A1 frame (`.mwrap.rec::after`): recording dot 1.34 × cell across, 2 × gap from the mark.
    static let recordingDot: CGFloat = (1.34 * cell).rounded()
    static let recordingGap: CGFloat = 2 * gap

    // MARK: Value text

    /// Token `stat-bar`: 12 px, weight 500, tabular figures.
    static let statBarSize: CGFloat = 12
    /// Token `space-1`: icon to label.
    static let space1: CGFloat = 4
}
