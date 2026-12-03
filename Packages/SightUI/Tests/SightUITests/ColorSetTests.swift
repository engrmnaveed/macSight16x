// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightUI
import Testing

/// The generated color sets in `Tokens.xcassets` against `tokens.json`, Increase Contrast included.
///
/// These read the color sets as the generator writes them. The compiled catalog gives its high-contrast colors only
/// to an app running with Increase Contrast on, so a unit test cannot load them.
struct ColorSetTests {
    let json: TokensJSON

    init() throws {
        json = try TokensJSON.load()
    }

    @Test func `the catalog has a color set for each color token and nothing else`() throws {
        let folder = ColorSet.generatedFolder.appending(path: "Tokens.xcassets")
        let sets = try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
            .filter { $0.hasSuffix(".colorset") }
        #expect(Set(sets) == Set(ColorToken.all.map { "\($0.name).colorset" }))
    }

    @Test(arguments: ColorToken.all)
    func `each color set has the values tokens.json gives, with high contrast only where it has an entry`(
        token: ColorToken
    ) throws {
        let set = try ColorSet.load(token.name)
        var expected = ["any": json.color(token.name, .light), "dark": json.color(token.name, .dark)]
        if json.hasIncreaseContrastEntry(token.name) {
            // An entry gives both variants, the standard value standing in for a theme the entry leaves out.
            expected["high contrast"] = json.increaseContrastColor(token.name, .light)
            expected["dark, high contrast"] = json.increaseContrastColor(token.name, .dark)
        }
        // Without an entry there is no high-contrast variant, and macOS shows the standard one.
        let variants = set.colors.map { ($0.variant, $0.hexColor) }
        #expect(Dictionary(variants) { first, _ in first } == expected)
        #expect(variants.count == expected.count, "each appearance appears once")
        #expect(set.colors.allSatisfy { $0.color.colorSpace == "srgb" })
    }
}

/// A color set's `Contents.json`, the parts the tests read.
struct ColorSet: Decodable {
    struct Entry: Decodable {
        let appearances: [Appearance]?
        let color: ColorSetColor

        /// The appearances this entry is for, in words: `any`, `dark`, `high contrast` or `dark, high contrast`.
        var variant: String {
            let words = (appearances ?? []).map { appearance in
                switch (appearance.appearance, appearance.value) {
                case ("luminosity", "dark"): "dark"
                case ("contrast", "high"): "high contrast"
                default: "\(appearance.appearance) \(appearance.value)"
                }
            }
            return words.isEmpty ? "any" : words.sorted().joined(separator: ", ")
        }

        /// The color as `tokens.json` writes it, or nil when a component cannot be read.
        var hexColor: TokensJSON.HexColor? {
            let channels = ["red", "green", "blue"].map { color.components[$0] }
            let bytes = channels.compactMap { $0.flatMap { UInt32($0.dropFirst(2), radix: 16) } }
            let alpha = color.components["alpha"].flatMap(Double.init).flatMap { UInt8(exactly: ($0 * 255).rounded()) }
            guard bytes.count == 3, let alpha else { return nil }
            return TokensJSON.HexColor(rgb: bytes[0] << 16 | bytes[1] << 8 | bytes[2], alpha: alpha)
        }
    }

    struct Appearance: Decodable {
        let appearance: String
        let value: String
    }

    /// The folder of generated files in this checkout.
    static let generatedFolder = TokensJSON.repositoryRoot
        .appending(path: "Packages/SightUI/Sources/SightUI/Generated")

    let colors: [Entry]

    /// Reads the generated color set of a color token.
    static func load(_ name: String) throws -> Self {
        let url = generatedFolder.appending(path: "Tokens.xcassets/\(name).colorset/Contents.json")
        return try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
    }
}

/// The `color` of a color set entry: its color space and components as the catalog writes them.
struct ColorSetColor: Decodable {
    enum CodingKeys: String, CodingKey {
        case colorSpace = "color-space"
        case components
    }

    let colorSpace: String
    let components: [String: String]
}
