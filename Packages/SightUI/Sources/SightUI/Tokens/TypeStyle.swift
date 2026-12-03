// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// A type style from the design system: family, size, line height and weight.
///
/// The styles themselves are generated from `tokens.json` (see `TypeStyle+Tokens.swift`).
public struct TypeStyle: Sendable, Hashable, Identifiable {
    /// A font family in `tokens.json`.
    public enum Family: String, Sendable, Hashable {
        /// The system font, SF Pro.
        case sans
        /// The system's monospaced font, SF Mono.
        case mono

        /// The system font design that draws this family.
        public var design: Font.Design {
            switch self {
            case .sans: .default
            case .mono: .monospaced
            }
        }
    }

    /// A font weight, named as SwiftUI names it, with the numeric weight `tokens.json` uses as its raw value.
    public enum Weight: Int, Sendable, Hashable {
        case ultraLight = 100
        case thin = 200
        case light = 300
        case regular = 400
        case medium = 500
        case semibold = 600
        case bold = 700
        case heavy = 800
        case black = 900

        /// The SwiftUI weight.
        public var fontWeight: Font.Weight {
            switch self {
            case .ultraLight: .ultraLight
            case .thin: .thin
            case .light: .light
            case .regular: .regular
            case .medium: .medium
            case .semibold: .semibold
            case .bold: .bold
            case .heavy: .heavy
            case .black: .black
            }
        }
    }

    /// The style's name in `tokens.json`.
    public let name: String

    /// The font family.
    public let family: Family

    /// The font size in points.
    public let size: CGFloat

    /// The distance from one baseline to the next, in points.
    public let lineHeight: CGFloat

    /// The font weight.
    public let weight: Weight

    /// Creates a style. Only the generated token files create styles.
    init(name: String, family: Family, size: CGFloat, lineHeight: CGFloat, weight: Weight) {
        self.name = name
        self.family = family
        self.size = size
        self.lineHeight = lineHeight
        self.weight = weight
    }

    /// The style's name.
    public var id: String {
        name
    }

    /// The system font at this style's size, weight and design.
    public var font: Font {
        .system(size: size, weight: weight.fontWeight, design: family.design)
    }
}
