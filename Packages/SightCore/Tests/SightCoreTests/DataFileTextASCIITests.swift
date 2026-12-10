// SPDX-License-Identifier: Apache-2.0

@testable import SightCore
import Testing

/// The rule for text shown to people answers an ASCII scalar without looking up its properties (M2-09, for the cost
/// of reading the knowledge base's names). The two answers must be the same for every ASCII scalar.
@Suite("Text shown to people, ASCII without properties")
struct DataFileTextASCIITests {
    @Test func `every ASCII scalar gets the answer its properties give`() throws {
        for value in UInt32(0) ..< 0x80 {
            let scalar = try #require(Unicode.Scalar(value))
            let printable = (0x20 ... 0x7E).contains(value)

            #expect(DataFileText.isShownByProperties(scalar) == printable, "U+\(String(value, radix: 16))")
            // Through the whole rule, with an ASCII letter on either side so no edge rule decides.
            #expect(DataFileText.isDisplayText("a\(Character(scalar))a", maximumBytes: 64) == printable)
        }
    }

    @Test func `scalars past ASCII are still judged by their properties`() {
        #expect(DataFileText.isDisplayText("a\u{80}a", maximumBytes: 64) == false)
        #expect(DataFileText.isDisplayText("a\u{A0}a", maximumBytes: 64))
        #expect(DataFileText.isDisplayText("a\u{AD}a", maximumBytes: 64) == false)
        #expect(DataFileText.isDisplayText("a\u{E9}a", maximumBytes: 64))
    }
}
