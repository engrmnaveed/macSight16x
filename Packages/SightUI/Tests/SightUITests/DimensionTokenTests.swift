// SPDX-License-Identifier: Apache-2.0

import SightUI
import Testing

/// The generated spacing, radius and size tokens against `tokens.json`. If one of these fails, run
/// `Scripts/gen-tokens`.
struct DimensionTokenTests {
    let json: TokensJSON

    init() throws {
        json = try TokensJSON.load()
    }

    @Test func `spacing, radius and size have the names and values tokens.json gives, in its order`() {
        let kinds = [
            ("spacing", SightSpacing.all, json.spacing.tokens),
            ("radius", SightRadius.all, json.radius.tokens),
            ("size", SightSize.all, json.size.tokens),
        ]
        for (kind, generated, expected) in kinds {
            #expect(generated.map(\.name) == expected.map(\.name), "\(kind)")
            #expect(generated.map(\.value) == expected.map { json.length($0.value) }, "\(kind)")
        }
    }
}
