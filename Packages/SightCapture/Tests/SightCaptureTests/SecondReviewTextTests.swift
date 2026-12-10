// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightCapture
import SightCore
import Synchronization
import Testing

/// The second review's text cases (ruling H5): the text shown and its flags agree.
struct SecondReviewTextTests {
    // MARK: H5, the text flags agree with what is shown

    /// A value, the text it shows, and its flags: cut, mended, bytes not shown.
    struct Shown: Sendable, CustomTestStringConvertible {
        let name: String
        let bytes: [UInt8]
        let text: String
        let isCut: Bool
        let isMended: Bool
        let hasBytesNotShown: Bool

        var testDescription: String {
            name
        }
    }

    static let shown: [Shown] = {
        let letter = UInt8(ascii: "a")
        func run(_ count: Int) -> [UInt8] {
            [UInt8](repeating: letter, count: count)
        }
        let replacement = "\u{FFFD}"
        return [
            Shown(name: "empty", bytes: [], text: "", isCut: false, isMended: false, hasBytesNotShown: false),
            Shown(
                name: "4,096 a",
                bytes: run(4096),
                text: String(repeating: "a", count: 4096),
                isCut: false,
                isMended: false,
                hasBytesNotShown: false
            ),
            Shown(
                name: "4,097 a",
                bytes: run(4097),
                text: String(repeating: "a", count: 4096),
                isCut: true,
                isMended: false,
                hasBytesNotShown: true
            ),
            Shown(
                name: "4,095 a, then é across the limit",
                bytes: run(4095) + Array("é".utf8),
                text: String(repeating: "a", count: 4095),
                isCut: true, isMended: false, hasBytesNotShown: true
            ),
            Shown(
                name: "4,094 a, then € across the limit",
                bytes: run(4094) + Array("€".utf8),
                text: String(repeating: "a", count: 4094),
                isCut: true, isMended: false, hasBytesNotShown: true
            ),
            Shown(
                name: "4,093 a, then a four-byte character across the limit",
                bytes: run(4093) + Array("\u{1F600}".utf8),
                text: String(repeating: "a", count: 4093),
                isCut: true, isMended: false, hasBytesNotShown: true
            ),
            Shown(
                name: "1,366 bytes of 0xFF",
                bytes: [UInt8](repeating: 0xFF, count: 1366),
                text: String(repeating: replacement, count: 1365),
                isCut: true, isMended: true, hasBytesNotShown: true
            ),
            Shown(
                name: "1,365 bytes of 0xFF",
                bytes: [UInt8](repeating: 0xFF, count: 1365),
                text: String(repeating: replacement, count: 1365),
                isCut: false, isMended: true, hasBytesNotShown: false
            ),
            Shown(
                name: "a 0xFF b",
                bytes: [letter, 0xFF, 0x62],
                text: "a\(replacement)b",
                isCut: false,
                isMended: true,
                hasBytesNotShown: false
            ),
            Shown(
                name: "abc, zero, def",
                bytes: Array("abc".utf8) + [0] + Array("def".utf8),
                text: "abc",
                isCut: false,
                isMended: false,
                hasBytesNotShown: true
            ),
            Shown(
                name: "abc, zeros",
                bytes: Array("abc".utf8) + [0, 0],
                text: "abc",
                isCut: false,
                isMended: false,
                hasBytesNotShown: false
            ),
        ]
    }()

    @Test(arguments: shown)
    func `the text shown and its flags agree`(_ case: Shown) {
        let value = PcapngText(bytes: PcapngBytes(`case`.bytes))
        #expect(value.text.untrusted == `case`.text)
        #expect(!value.text.isTruncated)
        #expect(value.isCut == `case`.isCut)
        #expect(value.isMended == `case`.isMended)
        #expect(value.hasBytesNotShown == `case`.hasBytesNotShown)
    }
}
