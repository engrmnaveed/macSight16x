// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import Testing

extension FilterParserTableTests {
    /// Text that parses for packets, and the text it prints as.
    static let packets: [(String, String)] = [
        ("host:registry.npmjs.org or protocol:dns", "host:registry.npmjs.org or protocol:dns"),
        ("length:64", "length:64"),
        ("length:>1500", "length:>1500"),
        ("length:<=1.5KB", "length:<=1500"),
        ("dir:in", "dir:in"),
        ("has:length", "has:length"),
        (everyPacketKey, everyPacketKey),
    ] + FilterProtocol.allCases.map { ("protocol:\($0.rawValue.uppercased())", "protocol:\($0.rawValue)") }

    /// The example of PRD INS-6, with the comparison after the colon as the ruling writes it.
    static let productExample = "actor:claude-code host:*.github.com dir:out bytes:>1MB"

    /// A term of every key that packets take.
    static let everyPacketKey =
        "actor:x process:y pid:1 session:z host:h address:::1 port:1 dir:out protocol:udp has:host length:1 free"

    /// Words are compared byte for byte with ASCII capitals folded, never with `String` equality, under which the
    /// Kelvin sign is the letter K and U+037E, the Greek question mark, is a semicolon.
    @Test func `a word is never read through canonical equivalence`() throws {
        #expect("\u{212A}B" == "KB")
        #expect("\u{037E}" == ";")
        #expect(parseError("sent:1\u{212A}B")?.reason == .badValue(.sent))
        #expect(parseError("sent:1\u{212A}b")?.reason == .badValue(.sent))
        #expect(try onlyTerm("sent:1KB") == .sent(FilterComparison(.equal, 1000)))
        #expect(FilterScalars.asciiFoldedBytes("\u{212A}".unicodeScalars) == nil)
        #expect(FilterScalars.asciiFoldedBytes("\u{037E}".unicodeScalars) == nil)
        #expect(FilterScalars.asciiFoldedBytes("KB;".unicodeScalars) == Array("kb;".utf8))
        let units = FilterAmount.sizeUnits
        #expect(FilterAmount.unit(named: "\u{212A}B".unicodeScalars, in: units) == nil)
        #expect(FilterAmount.unit(named: "kB".unicodeScalars, in: units)?.factor == 1000)
        #expect(FilterKey(named: "HOST".unicodeScalars) == .host)
        #expect(FilterKeyword(word: scalars("NoT")) == .not)
        #expect(try onlyTerm("actor:\"\u{037E}\"") != onlyTerm("actor:\";\""))
        #expect(try onlyTerm("rule:\u{037E}") != onlyTerm("rule:;"))
    }

    /// Characters that look like syntax but are not are plain text: full-width quotes, a ratio sign for a colon,
    /// full-width letters for a keyword.
    @Test func `look-alikes of the syntax parse as plain words`() throws {
        func word(_ text: String) -> FilterNode {
            .term(.text(.folded(scalars(text))))
        }
        #expect(try parsed("\u{FF02}a\u{FF02}").root == word("\u{FF02}a\u{FF02}"))
        #expect(try parsed("actor\u{2236}x").root == word("actor\u{2236}x"))
        #expect(try parsed("a \u{FF4F}\u{FF52} b").root == .all([word("a"), word("\u{FF4F}\u{FF52}"), word("b")]))
    }

    @Test func `each key belongs to the subjects it says`() {
        let packetsOnly: Set<FilterKey> = [.length]
        let connectionsOnly: Set<FilterKey> = [.tls, .verdict, .rule, .sent, .received, .bytes, .duration]
        for key in FilterKey.allCases {
            #expect(key.subjects.contains(.connections) == !packetsOnly.contains(key))
            #expect(key.subjects.contains(.packets) == !connectionsOnly.contains(key))
        }
        let ordered: Set<FilterKey> = [.port, .tls, .sent, .received, .bytes, .duration, .length]
        for key in FilterKey.allCases {
            #expect(key.isOrdered == ordered.contains(key))
        }
    }

    @Test func `and written beside right-to-left text is the same filter as a space`() throws {
        #expect(try parsed("actor:\"\u{5D0}\" \"\u{5D1}\"") == parsed("actor:\"\u{5D0}\" and \"\u{5D1}\""))
        #expect(try parsed("not \u{5D0} \u{5D1}") == parsed("not \u{5D0} and \u{5D1}"))
    }
}
