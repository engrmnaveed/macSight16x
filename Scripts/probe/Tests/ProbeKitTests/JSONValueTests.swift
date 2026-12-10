// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import ProbeKit
import Testing

struct JSONValueTests {
    @Test func `scalars`() {
        #expect(JSONValue.null.rendered() == "null")
        #expect(JSONValue.bool(true).rendered() == "true")
        #expect(JSONValue.bool(false).rendered() == "false")
        #expect(JSONValue.integer(-67062).rendered() == "-67062")
        #expect(JSONValue.string("a\"b").rendered() == "\"a\\\"b\"")
    }

    @Test func `empty arrays and objects stay on one line`() {
        #expect(JSONValue.array([]).rendered() == "[]")
        #expect(JSONValue.object([]).rendered() == "{}")
    }

    @Test func `keys keep the order they were given, and nest by two spaces`() {
        let value = JSONValue.object([
            .init("zebra", .integer(1)),
            .init("apple", .array([.string("x"), .object([.init("k", .null)])])),
        ])
        let expected = """
        {
          "zebra": 1,
          "apple": [
            "x",
            {
              "k": null
            }
          ]
        }
        """
        #expect(value.rendered() == expected)
    }

    @Test func `a key is escaped like any other text`() throws {
        let value = JSONValue.object([.init("a\u{1B}\"b", .integer(1))])
        let text = value.rendered()
        #expect(!text.unicodeScalars.contains("\u{1B}"))
        let decoded = try #require(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Int])
        #expect(decoded == ["a\u{1B}\"b": 1])
    }
}
