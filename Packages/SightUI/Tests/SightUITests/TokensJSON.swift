// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation

/// The design system's `tokens.json`, read and resolved here without Scripts/gen-tokens, so that the token tests
/// fail whenever the generated code and the JSON disagree: a stale generation, or a hand edit to either side.
struct TokensJSON: Decodable {
    struct Group<Token: Decodable>: Decodable {
        let tokens: [Token]
    }

    struct ColorEntry: Decodable {
        let name: String
        let value: ColorValue
    }

    /// One string for every theme, or one per theme. Each string is `#RRGGBB`, `#RRGGBBAA` or `{alias}`.
    enum ColorValue: Decodable {
        case same(String)
        case perTheme([String: String])

        init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let string = try? container.decode(String.self) {
                self = .same(string)
            } else {
                self = try .perTheme(container.decode([String: String].self))
            }
        }

        func string(for theme: Theme) -> String? {
            switch self {
            case let .same(string): string
            case let .perTheme(values): values[theme.rawValue]
            }
        }
    }

    struct TypeSection: Decodable {
        let groups: [StyleGroup]
    }

    struct StyleGroup: Decodable {
        let family: String
        let styles: [Style]
    }

    struct Style: Decodable {
        let name: String
        let fontSize: String
        let lineHeight: String
        let fontWeight: Int
    }

    struct Dimension: Decodable {
        let name: String
        let value: String
    }

    enum Theme: String, CaseIterable {
        case light, dark
    }

    /// A color as `tokens.json` writes it: `0xRRGGBB` and an 8-bit opacity.
    struct HexColor: Equatable, CustomStringConvertible {
        let rgb: UInt32
        let alpha: UInt8

        var description: String {
            String(format: "#%06X%02X", rgb, alpha)
        }
    }

    let color: Group<ColorEntry>
    let type: TypeSection
    let spacing: Group<Dimension>
    let radius: Group<Dimension>
    let size: Group<Dimension>
    let stroke: Group<Dimension>
    let increaseContrast: Group<ColorEntry>?

    /// The root of this checkout.
    static let repositoryRoot = URL(filePath: #filePath)
        .deletingLastPathComponent() // SightUITests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // SightUI
        .deletingLastPathComponent() // Packages
        .deletingLastPathComponent()

    /// Where `tokens.json` is, from the repository root.
    static let path = "docs/design/design-system/tokens.json"

    /// Reads `docs/design/design-system/tokens.json` from this checkout.
    static func load() throws -> Self {
        let data = try Data(contentsOf: repositoryRoot.appending(path: path))
        return try JSONDecoder().decode(Self.self, from: data)
    }

    /// Whether `increaseContrast` has an entry for a color token.
    func hasIncreaseContrastEntry(_ name: String) -> Bool {
        increaseContrast?.tokens.contains { $0.name == name } ?? false
    }

    /// A color token's standard value in a theme, following aliases.
    func color(_ name: String, _ theme: Theme) -> HexColor? {
        resolveColor(color.tokens.first { $0.name == name }?.value.string(for: theme), theme, depth: 0)
    }

    /// A color token's value with Increase Contrast on: its own entry when there is one, else its standard value.
    /// An alias in an entry names the other token's standard value.
    func increaseContrastColor(_ name: String, _ theme: Theme) -> HexColor? {
        let entry = increaseContrast?.tokens.first { $0.name == name }
        guard let string = entry?.value.string(for: theme) else { return color(name, theme) }
        return resolveColor(string, theme, depth: 0)
    }

    /// A length in points, following aliases across spacing, radius, size and stroke.
    func length(_ string: String, depth: Int = 0) -> CGFloat? {
        if let target = Self.alias(string) {
            let dimension = (spacing.tokens + radius.tokens + size.tokens + stroke.tokens).first { $0.name == target }
            return depth < 16 ? dimension.flatMap { length($0.value, depth: depth + 1) } : nil
        }
        guard string.hasSuffix("px"), let value = Double(string.dropLast(2)) else { return nil }
        return CGFloat(value)
    }

    private func resolveColor(_ string: String?, _ theme: Theme, depth: Int) -> HexColor? {
        guard let string, depth < 16 else { return nil }
        if let target = Self.alias(string) {
            let next = color.tokens.first { $0.name == target }?.value.string(for: theme)
            return resolveColor(next, theme, depth: depth + 1)
        }
        let digits = string.dropFirst()
        guard string.hasPrefix("#"), [6, 8].contains(digits.count), let value = UInt32(digits, radix: 16) else {
            return nil
        }
        return digits.count == 6
            ? HexColor(rgb: value, alpha: 0xFF)
            : HexColor(rgb: value >> 8, alpha: UInt8(value & 0xFF))
    }

    private static func alias(_ string: String) -> String? {
        string.hasPrefix("{") && string.hasSuffix("}") ? String(string.dropFirst().dropLast()) : nil
    }
}
