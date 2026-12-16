// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import Testing

extension FilterErrorTests {
    @Test func `an error's position gives the range of the text to underline`() throws {
        let input = "\"🙂\" foo:x"
        let error = try #require(parseError(input))
        let range = try #require(error.range(in: input))
        #expect(input[range] == "foo")
        #expect(error.range(in: "short") == nil)
    }

    /// Reading from the left, the first problem met is the one reported. An unclosed parenthesis is met at the end of
    /// the text, though its position is the parenthesis.
    @Test func `the first problem met reading from the left is the one reported`() {
        #expect(parseError("foo:x port:99999")?.reason == .unknownKey(suggestion: nil))
        #expect(parseError("port:99999 foo:x")?.reason == .outOfRange(.port))
        #expect(parseError("port:x\"y\"")?.reason == .badValue(.port))
        #expect(parseError("a \u{200B} (")?.reason == .hiddenCharacter("\u{200B}"))
        #expect(parseError("( a \u{200B}")?.reason == .hiddenCharacter("\u{200B}"))
    }
}
