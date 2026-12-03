// SPDX-License-Identifier: Apache-2.0

import SightCore
import Testing

/// `ObservedString` lives in SightCore. Its tests sit here with the seam's other tests until SightCore's
/// rewrite (M0-07) has landed.
struct ObservedStringTests {
    let secret = "do-not-print.example.com"

    @Test func `the text is kept as observed and reached by one property`() {
        let text = ObservedString(secret)
        #expect(text.untrusted == secret)
        #expect(!text.isTruncated)
    }

    @Test func `printing it never shows the text`() {
        let text = ObservedString(secret)
        var dumped = ""
        dump(text, to: &dumped)
        let printed = [
            "\(text)",
            String(describing: text),
            String(reflecting: text),
            text.description,
            text.debugDescription,
            dumped,
        ]
        for output in printed {
            #expect(!output.contains(secret))
        }
        #expect(Mirror(reflecting: text).children.isEmpty)
    }

    @Test func `printing something that holds it never shows the text`() {
        let text = ObservedString(secret)
        let holders: [Any] = [
            [text],
            ["name": text],
            Optional(text) as Any,
            Observed.known(text),
        ]
        for holder in holders {
            var dumped = ""
            dump(holder, to: &dumped)
            #expect(!"\(holder)".contains(secret))
            #expect(!String(reflecting: holder).contains(secret))
            #expect(!dumped.contains(secret))
        }
    }

    @Test func `text at the limit is kept whole`() {
        let text = ObservedString(String(repeating: "a", count: ObservedString.byteLimit))
        #expect(text.untrusted.utf8.count == ObservedString.byteLimit)
        #expect(!text.isTruncated)
    }

    @Test(arguments: ["a", "é", "€", "🙂"])
    func `longer text is cut at the limit, between characters, and marked`(character: String) {
        let width = character.utf8.count
        let text = ObservedString(String(repeating: character, count: ObservedString.byteLimit + 1))
        let kept = text.untrusted.utf8.count
        #expect(text.isTruncated)
        #expect(kept <= ObservedString.byteLimit)
        #expect(kept > ObservedString.byteLimit - width)
        #expect(kept.isMultiple(of: width))
        #expect(text.untrusted.allSatisfy { String($0) == character })
    }

    @Test func `the same text is equal and hashes the same`() {
        #expect(ObservedString(secret) == ObservedString(secret))
        #expect(ObservedString(secret) != ObservedString("other.example.com"))
        #expect(Set([ObservedString(secret), ObservedString(secret)]).count == 1)
    }

    @Test func `it survives coding unchanged, cut or not`() throws {
        let short = ObservedString(secret)
        let cut = ObservedString(String(repeating: "b", count: ObservedString.byteLimit + 1))
        for text in [short, cut] {
            #expect(try Coding.throughJSON(text) == text)
            #expect(try Coding.throughPropertyList(text) == text)
        }
    }

    @Test func `decoding cuts text that is too long, whatever the sender said`() throws {
        let long = String(repeating: "c", count: ObservedString.byteLimit + 100)
        let decoded = try Coding.decode(ObservedString.self, from: ["text": long, "truncated": false])
        #expect(decoded.untrusted.utf8.count == ObservedString.byteLimit)
        #expect(decoded.isTruncated)
    }

    @Test func `empty text is a value, not a missing one`() {
        #expect(Observed.known(ObservedString("")) != Observed<ObservedString>.unknown(.notReported))
    }
}
