// SPDX-License-Identifier: Apache-2.0

import SightUI
import Testing

/// The generated type styles against `tokens.json`. If one of these fails, run `Scripts/gen-tokens`.
struct TypeStyleTests {
    let json: TokensJSON

    init() throws {
        json = try TokensJSON.load()
    }

    @Test func `the generated type styles are the ones in tokens.json, in its order`() {
        let names = json.type.groups.flatMap { $0.styles.map(\.name) }
        #expect(TypeStyle.all.map(\.name) == names)
    }

    @Test func `each type style has the family, size, line height and weight tokens.json gives`() {
        let styles = json.type.groups.flatMap { group in group.styles.map { (group.family, $0) } }
        for (style, (family, expected)) in zip(TypeStyle.all, styles) {
            #expect(style.family.rawValue == family, "\(style.name)")
            #expect(style.size == json.length(expected.fontSize), "\(style.name)")
            #expect(style.lineHeight == json.length(expected.lineHeight), "\(style.name)")
            #expect(style.weight.rawValue == expected.fontWeight, "\(style.name)")
        }
    }
}
