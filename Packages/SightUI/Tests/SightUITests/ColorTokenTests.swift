// SPDX-License-Identifier: Apache-2.0

import SightUI
import SwiftUI
import Testing

/// The generated color tokens against `tokens.json`. If one of these fails, run `Scripts/gen-tokens`.
struct ColorTokenTests {
    let json: TokensJSON

    init() throws {
        json = try TokensJSON.load()
    }

    @Test func `the generated color tokens are the ones in tokens.json, in its order`() {
        #expect(ColorToken.all.map(\.name) == json.color.tokens.map(\.name))
    }

    @Test(arguments: ColorToken.all)
    func `each color token has the values tokens.json gives`(token: ColorToken) {
        let generated = [
            token.light, token.dark, token.increaseContrastLight, token.increaseContrastDark,
        ].map { TokensJSON.HexColor(rgb: $0.rgb, alpha: $0.alpha) }
        let expected = [
            json.color(token.name, .light), json.color(token.name, .dark),
            json.increaseContrastColor(token.name, .light), json.increaseContrastColor(token.name, .dark),
        ]
        #expect(generated == expected, "light, dark, then both with Increase Contrast")
    }

    @Test func `every Increase Contrast entry names a color token`() {
        let names = Set(ColorToken.all.map(\.name))
        for entry in json.increaseContrast?.tokens ?? [] {
            #expect(names.contains(entry.name), "\(entry.name)")
        }
    }

    @Test(arguments: ColorToken.all)
    func `each color loads from the package's asset catalog in both themes`(token: ColorToken) {
        for (scheme, value) in [(ColorScheme.light, token.light), (.dark, token.dark)] {
            var environment = EnvironmentValues()
            environment.colorScheme = scheme
            let resolved = token.color.resolve(in: environment)
            let components = [resolved.red, resolved.green, resolved.blue, resolved.opacity].map(Double.init)
            let expected = [value.red, value.green, value.blue, value.opacity]
            let worst = zip(components, expected).map { abs($0 - $1) }.max() ?? 1
            #expect(worst < 0.5 / 255, "\(scheme): \(components) is not \(expected)")
        }
    }
}

/// Names each test case by its token, so a failure says which token is stale.
extension ColorToken: CustomTestStringConvertible {
    public var testDescription: String {
        name
    }
}
