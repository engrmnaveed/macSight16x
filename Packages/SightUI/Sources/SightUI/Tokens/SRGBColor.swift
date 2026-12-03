// SPDX-License-Identifier: Apache-2.0

/// A color in the sRGB color space, with 8-bit components as the design tokens write them.
public struct SRGBColor: Sendable, Hashable {
    /// Red, green and blue as one number, `0xRRGGBB`.
    public let rgb: UInt32

    /// Opacity, from 0 (clear) to 255 (opaque).
    public let alpha: UInt8

    /// Creates a color from `0xRRGGBB` and an opacity. Only the generated token files create colors.
    init(rgb: UInt32, alpha: UInt8 = 0xFF) {
        self.rgb = rgb & 0xFFFFFF
        self.alpha = alpha
    }

    /// The red component, from 0 to 1.
    public var red: Double {
        Double((rgb >> 16) & 0xFF) / 255
    }

    /// The green component, from 0 to 1.
    public var green: Double {
        Double((rgb >> 8) & 0xFF) / 255
    }

    /// The blue component, from 0 to 1.
    public var blue: Double {
        Double(rgb & 0xFF) / 255
    }

    /// The opacity, from 0 to 1.
    public var opacity: Double {
        Double(alpha) / 255
    }
}
