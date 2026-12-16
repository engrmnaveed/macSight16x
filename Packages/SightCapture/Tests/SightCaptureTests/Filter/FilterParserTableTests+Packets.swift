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

    @Test func `and written beside right-to-left text is the same filter as a space`() throws {
        #expect(try parsed("actor:\"\u{5D0}\" \"\u{5D1}\"") == parsed("actor:\"\u{5D0}\" and \"\u{5D1}\""))
        #expect(try parsed("not \u{5D0} \u{5D1}") == parsed("not \u{5D0} and \u{5D1}"))
    }
}
