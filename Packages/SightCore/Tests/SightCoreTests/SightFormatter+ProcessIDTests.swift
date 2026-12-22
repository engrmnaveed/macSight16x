// SPDX-License-Identifier: Apache-2.0

import SightCore
import Testing

/// A process's identifier as the connection inspector shows it (B10, copy guide §2 at 16×): its digits, never grouped
/// as a count, and never a value that cannot be right.
struct SightFormatterProcessIDTests {
    @Test(arguments: [
        (0, "0"), (1, "1"), (611, "611"), (48213, "48213"), (99998, "99998"), (Int(Int32.max), "2147483647"),
    ] as [(Int, String)])
    func `a process identifier is its digits, ungrouped, whatever the locale`(value: Int, expected: String) {
        #expect(Fixture.usEnglish.processID(value) == expected)
        #expect(Fixture.formatter("de_DE").processID(value) == expected)
        #expect(Fixture.formatter("ar_EG").processID(value) == expected)
    }

    /// The system never gives a process a number below zero or past 32 bits.
    @Test(arguments: [-1, Int.min, Int(Int32.max) + 1, Int.max])
    func `a value that cannot be a process identifier shows the placeholder`(value: Int) {
        #expect(Fixture.usEnglish.processID(value) == SightFormatter.placeholder)
    }
}
