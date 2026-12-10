// SPDX-License-Identifier: Apache-2.0

@testable import ProbeKit
import Testing

struct ShownTests {
    @Test func `text at the limit is kept whole`() {
        let shown = Shown(String(repeating: "a", count: 10), limit: 10)
        #expect(shown.text.count == 10)
        #expect(!shown.isCut)
        #expect(shown.limit == 10)
    }

    @Test func `text over the limit is cut and marked`() {
        let shown = Shown(String(repeating: "a", count: 11), limit: 10)
        #expect(shown.text == String(repeating: "a", count: 10))
        #expect(shown.isCut)
    }

    @Test func `the limit counts code points, so that a long run of combining marks is cut`() {
        let marks = "e" + String(repeating: "\u{0301}", count: 5000)
        let shown = Shown(marks, limit: 100)
        #expect(shown.text.unicodeScalars.count == 100)
        #expect(shown.isCut)
    }

    @Test func `empty text is kept and not cut`() {
        let shown = Shown("", limit: 10)
        #expect(shown.text.isEmpty)
        #expect(!shown.isCut)
    }

    @Test func `the limits are the stated ones`() {
        #expect(Limits.pathCharacters == 1024)
        #expect(Limits.identifierCharacters == 256)
    }
}
