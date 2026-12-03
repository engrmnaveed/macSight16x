// SPDX-License-Identifier: Apache-2.0

/// The key for a text identifier in a keyed container, so a dictionary keyed by one codes as a JSON object.
struct IdentifierCodingKey: CodingKey {
    let stringValue: String

    var intValue: Int? {
        nil
    }

    init(stringValue: String) {
        self.stringValue = stringValue
    }

    init?(intValue _: Int) {
        nil
    }
}
