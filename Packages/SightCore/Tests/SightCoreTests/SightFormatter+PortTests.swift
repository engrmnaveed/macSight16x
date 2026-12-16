// SPDX-License-Identifier: Apache-2.0

import SightCore
import Testing

/// A port number as the 4× detail strip's Port field shows it (B4, copy guide §2): its digits, never grouped as a
/// count, and never a value that cannot be right.
struct SightFormatterPortTests {
    /// Ports as people write them: the digits alone, with no grouping, whatever the locale.
    @Test(arguments: [
        (1, "1"), (22, "22"), (443, "443"), (5432, "5432"), (8787, "8787"), (49152, "49152"), (65535, "65535"),
    ] as [(Int, String)])
    func `a port is its digits, ungrouped`(value: Int, expected: String) {
        #expect(Fixture.usEnglish.port(value) == expected)
        #expect(Fixture.formatter("de_DE").port(value) == expected)
        #expect(Fixture.formatter("ar_EG").port(value) == expected)
    }

    /// Zero is no port, and nothing past 16 bits or below zero is one: the placeholder, never "0".
    @Test(arguments: [0, -1, 65536, 70000, Int.max, Int.min])
    func `a value that cannot be a port shows the placeholder`(value: Int) {
        #expect(Fixture.usEnglish.port(value) == SightFormatter.placeholder)
    }

    /// Every port a 16-bit number can hold is shown as its own digits, and only 0 is refused.
    @Test func `every port from 1 to 65535 is its own digits`() {
        let formatter = Fixture.usEnglish
        for value in 1 ... 65535 where formatter.port(value) != String(value) {
            Issue.record("port \(value) reads \(formatter.port(value))")
            return
        }
    }
}
