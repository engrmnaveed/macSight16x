// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import SightNet
import Testing

/// Each limit at its bound, one under and one over, and inputs far past them, which are refused before work that
/// grows with them.
@Suite(.timeLimit(.minutes(2))) // limit: it only computes, so past this a long input was not refused early
struct FilterLimitTests {
    @Test func `the limits are the ones the documents state`() {
        #expect(FilterLimits.textBytes == 65536)
        #expect(FilterLimits.terms == 64)
        #expect(FilterLimits.depth == 16)
        #expect(FilterLimits.valueBytes == 4096)
        #expect(FilterLimits.valueBytes == ObservedString.byteLimit)
        #expect(FilterLimits.stars == 16)
    }

    // MARK: Text

    @Test(arguments: [65535, 65536])
    func `text up to the limit parses`(bytes: Int) throws {
        let input = "a" + String(repeating: " ", count: bytes - 1)
        #expect(try parsed(input).text == "a")
    }

    @Test func `text one byte over the limit is refused at the first scalar past it`() {
        let input = "a" + String(repeating: " ", count: 65536)
        let error = parseError(input)
        #expect(error?.reason == .tooLong)
        #expect(error?.offset == 65536)
        #expect(error?.length == 1)
    }

    @Test func `text far over the limit is refused at the same place`() {
        let input = String(repeating: "\u{E9}", count: 1_000_000)
        let error = parseError(input)
        #expect(error?.reason == .tooLong)
        #expect(error?.offset == 32768)
        #expect(error?.length == 1)
    }

    /// Text within the limit whose one written form is not: a few forms are written longer than they can be typed
    /// (an address's single zero group, an IPv4-mapped tail in hex). The parser refuses the text, so that every
    /// filter it makes prints within the limit and reads back.
    @Test func `text within the limit whose written form is over it is refused`() {
        let unit = "\"" + String(repeating: "\\u{200B}", count: 1365) + "\""
        var input = Array(repeating: unit, count: 5).joined(separator: " ")
        let address = " address:::ffff:a00:1"
        for _ in 0 ..< 58 {
            input += address
        }
        let spare = FilterLimits.textBytes - input.utf8.count - 1
        input += " \"" + String(repeating: "\\u{200B}", count: (spare - 2) / 8) + "\""
        #expect(input.utf8.count <= FilterLimits.textBytes)
        let error = parseError(input)
        #expect(error?.reason == .tooLong)
        #expect(error?.offset == 0)
        #expect(error?.length == input.unicodeScalars.count)
    }

    // MARK: Terms

    @Test(arguments: [63, 64])
    func `filters of up to 64 terms parse`(count: Int) throws {
        let input = (0 ..< count).map { "t\($0)" }.joined(separator: " or ")
        #expect(try parsed(input).text == input)
    }

    @Test func `the 65th term is refused where it is`() {
        let terms = (0 ..< 65).map { "port:\($0)" }
        let input = terms.joined(separator: " ")
        let error = parseError(input)
        #expect(error?.reason == .tooManyTerms)
        let offset = terms.prefix(64).joined(separator: " ").unicodeScalars.count + 1
        #expect(error?.offset == offset)
        #expect(error?.length == "port:64".count)
    }

    /// The 65th term is met at its start, before anything wrong inside it.
    @Test(arguments: ["a*", "\"\u{200B}\"", "foo:x", "port:99999", "\"never closed"])
    func `the 65th term is refused before what is wrong inside it`(last: String) {
        let first = String(repeating: "t ", count: 64)
        let error = parseError(first + last)
        #expect(error?.reason == .tooManyTerms)
        #expect(error?.offset == 128)
    }

    /// A key and its colon written apart are one term, counted at the key: the 64th is told about its colon, the 65th
    /// is one too many at its key.
    @Test func `a colon standing apart from its key is not counted as a term`() {
        let first = String(repeating: "t ", count: 63)
        for (rest, marked) in [
            ("sent :>1MB", 5 ..< 6), ("sent : 1MB", 0 ..< 10), ("sent :1MB x", 5 ..< 6), ("-sent :1MB", 6 ..< 7),
        ] {
            let error = parseError(first + rest)
            #expect(error?.reason == .looseComparison(.sent))
            #expect(error?.offset == 126 + marked.lowerBound)
            #expect(error?.length == marked.count)
        }
        let otherSubject = parseError(first + "sent :>1MB", for: .packets)
        #expect(otherSubject?.reason == .keyNotForSubject(.sent))
        #expect(otherSubject?.offset == 126)
        #expect(otherSubject?.length == 4)
        let past = parseError(first + "t sent :>1MB")
        #expect(past?.reason == .tooManyTerms)
        #expect(past?.offset == 128)
        #expect(past?.length == 4)
        // With no key before it, a colon starts text of its own, which would be the 65th term.
        let ownText = parseError(first + "t :x")
        #expect(ownText?.reason == .tooManyTerms)
        #expect(ownText?.offset == 128)
        #expect(ownText?.length == 2)
    }

    @Test func `thirty thousand terms are refused at the 65th`() {
        let input = String(repeating: "a ", count: 30000)
        let error = parseError(input)
        #expect(error?.reason == .tooManyTerms)
        #expect(error?.offset == 128)
    }

    // MARK: Depth

    @Test(arguments: [15, 16])
    func `nesting up to 16 levels parses`(levels: Int) throws {
        let parentheses = String(repeating: "(a or ", count: levels) + "b" + String(repeating: ")", count: levels)
        #expect(try parsed(parentheses).root != nil)
        let nots = String(repeating: "not ", count: levels) + "a"
        #expect(try parsed(nots).text == nots)
        let mixed = String(repeating: "not (a or ", count: levels / 2) + "b" + String(repeating: ")", count: levels / 2)
        #expect(try parsed(mixed).text == mixed)
    }

    @Test func `the 17th level is refused at its parenthesis or not`() {
        let parentheses = String(repeating: "(", count: 17) + "a" + String(repeating: ")", count: 17)
        #expect(parseError(parentheses)?.reason == .tooDeep)
        #expect(parseError(parentheses)?.offset == 16)
        #expect(parseError(parentheses)?.length == 1)
        let nots = String(repeating: "not ", count: 17) + "a"
        #expect(parseError(nots)?.reason == .tooDeep)
        #expect(parseError(nots)?.offset == 64)
        #expect(parseError(nots)?.length == 3)
        let mixed = String(repeating: "not (", count: 9) + "a" + String(repeating: ")", count: 9)
        #expect(parseError(mixed)?.reason == .tooDeep)
        #expect(parseError(mixed)?.offset == 8 * 5)
    }

    @Test func `ten thousand parentheses or nots are refused at the 17th`() {
        let parentheses = String(repeating: "(", count: 10000)
        #expect(parseError(parentheses)?.reason == .tooDeep)
        #expect(parseError(parentheses)?.offset == 16)
        let nots = String(repeating: "not ", count: 10000)
        #expect(parseError(nots)?.reason == .tooDeep)
        #expect(parseError(nots)?.offset == 64)
        let closing = String(repeating: ")", count: 10000)
        #expect(parseError(closing)?.reason == .unmatchedParenthesis)
        #expect(parseError(closing)?.offset == 0)
    }

    // MARK: Values

    @Test func `a value of 4,096 bytes parses, bare, quoted or escaped`() throws {
        let bare = String(repeating: "a", count: 4096)
        #expect(try parsed("actor:" + bare).text == "actor:" + bare)
        #expect(try parsed(bare).text == bare)
        let quoted = "\"" + String(repeating: "\u{E9}", count: 2048) + "\""
        #expect(try parsed("process:" + quoted).text == "process:" + quoted)
        // Escapes count as the bytes they stand for: U+10FFFF is four.
        let escaped = "\"" + String(repeating: "\\u{10FFFF}", count: 1024) + "\""
        #expect(try parsed("rule:" + escaped).text == "rule:" + escaped)
        let hidden = "\"" + String(repeating: "\\u{200B}", count: 1365) + "a\""
        #expect(try parsed(hidden).text == hidden)
    }

    @Test func `a value of 4,097 bytes is refused, from its start to where it passes the limit`() {
        let bare = "actor:" + String(repeating: "a", count: 4097)
        #expect(parseError(bare)?.reason == .valueTooLong)
        #expect(parseError(bare)?.offset == 6)
        #expect(parseError(bare)?.length == 4097)
        let plain = "x " + String(repeating: "a", count: 4097)
        #expect(parseError(plain)?.reason == .valueTooLong)
        #expect(parseError(plain)?.offset == 2)
        let quoted = "\"" + String(repeating: "\u{E9}", count: 2048) + "a\""
        #expect(parseError(quoted)?.reason == .valueTooLong)
        #expect(parseError(quoted)?.offset == 0)
        #expect(parseError(quoted)?.length == 2050)
        let escaped = "host:\"" + String(repeating: "\\u{10FFFF}", count: 1024) + "a\""
        #expect(parseError(escaped)?.reason == .valueTooLong)
        #expect(parseError(escaped)?.offset == 5)
        #expect(parseError(escaped)?.length == 1 + 10240 + 1)
    }

    @Test func `a value that does not end is refused once it passes the limit, not at the end of the text`() {
        let input = "\"" + String(repeating: "a", count: 60000)
        #expect(parseError(input)?.reason == .valueTooLong)
        #expect(parseError(input)?.offset == 0)
        #expect(parseError(input)?.length == 4098)
    }

    // MARK: Stars

    @Test func `a value of 16 stars parses and the 17th is refused where it is`() throws {
        let sixteen = "actor:" + String(repeating: "a*", count: 16)
        #expect(try parsed(sixteen).text == sixteen)
        let seventeen = "actor:" + String(repeating: "a*", count: 17)
        #expect(parseError(seventeen)?.reason == .tooManyStars)
        #expect(parseError(seventeen)?.offset == 6 + 33)
        #expect(parseError(seventeen)?.length == 1)
        let quoted = "actor:\"" + String(repeating: "*", count: 100) + "\""
        #expect(try parsed(quoted).text == quoted)
    }
}
