// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightSampling
import Testing

/// Observed text decoded from the bytes the system gives.
struct ObservedTextTests {
    @Test func `a path is UTF-8 or not known, never cut short to make it decode`() {
        #expect(ObservedText
            .path(Array("/opt/example/bin/tool".utf8)) == .known(ObservedString("/opt/example/bin/tool")))
        #expect(ObservedText.path(Array("/opt/exämple".utf8)) == .known(ObservedString("/opt/exämple")))
        #expect(ObservedText.path([0x2F, 0x61, 0xC3]) == .unknown(.notReported))
        #expect(ObservedText.path([0x2F, 0xFF]) == .unknown(.notReported))
        #expect(ObservedText.path([]) == .unknown(.notReported))
    }

    @Test func `a path longer than the limit is kept cut and marked`() {
        let long = "/" + String(repeating: "a", count: 5000)
        guard case let .known(text) = ObservedText.path(Array(long.utf8)) else {
            Issue.record("A long path did not decode")
            return
        }
        #expect(text.isTruncated)
        #expect(text.untrusted.utf8.count == ObservedString.byteLimit)
    }

    @Test func `a short name cut by the kernel in the middle of a character keeps what came before`() {
        // Fourteen letters, then the first two bytes of a three-byte character: 16 bytes, as the kernel cuts them.
        let cut = Array("example-tool-x".utf8) + [0xE2, 0x82]
        #expect(cut.count == ObservedText.shortNameLimit)
        #expect(ObservedText.name(cut) == .known(ObservedString("example-tool-x")))
    }

    @Test func `a short name shorter than the limit was not cut, so bytes that are not UTF-8 make it not known`() {
        #expect(ObservedText.name(Array("example".utf8) + [0xE2, 0x82]) == .unknown(.notReported))
        #expect(ObservedText.name([]) == .unknown(.notReported))
        #expect(ObservedText.name(Array("launchd".utf8)) == .known(ObservedString("launchd")))
    }
}
