// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// A color token from the design system: its name and its value in each theme, with and without Increase Contrast.
///
/// The tokens themselves are generated from `tokens.json` (see `ColorToken+Tokens.swift`). Views use them through
/// ``SightColor``, which follows the theme and Increase Contrast on its own.
public struct ColorToken: Sendable, Hashable, Identifiable {
    /// The token's name in `tokens.json`, which is also its name in the asset catalog.
    public let name: String

    /// The value in the light theme.
    public let light: SRGBColor

    /// The value in the dark theme.
    public let dark: SRGBColor

    /// The value in the light theme with Increase Contrast on. The light value when `tokens.json` gives none.
    public let increaseContrastLight: SRGBColor

    /// The value in the dark theme with Increase Contrast on. The dark value when `tokens.json` gives none.
    public let increaseContrastDark: SRGBColor

    /// Creates a token. Only the generated token files create tokens.
    init(
        name: String,
        light: SRGBColor,
        dark: SRGBColor,
        increaseContrastLight: SRGBColor? = nil,
        increaseContrastDark: SRGBColor? = nil
    ) {
        self.name = name
        self.light = light
        self.dark = dark
        self.increaseContrastLight = increaseContrastLight ?? light
        self.increaseContrastDark = increaseContrastDark ?? dark
    }

    /// The token's name.
    public var id: String {
        name
    }

    /// The color from the package's asset catalog, which follows the theme and Increase Contrast.
    public var color: Color {
        Color(name, bundle: .module)
    }
}
