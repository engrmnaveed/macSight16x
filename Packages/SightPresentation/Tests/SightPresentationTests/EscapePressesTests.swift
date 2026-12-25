// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightPresentation
import Testing

/// One press of Escape does one thing (docs/engineering/views.md §6.11): the key held down repeats, and AppKit may
/// offer one press to the panel by more than one way, and neither may go back and then close Glance as well.
@Suite(.hangCeiling)
struct EscapePressesTests {
    /// Which of a run of offers count as a new press.
    private static func counted(_ offers: [(time: TimeInterval?, isRepeat: Bool)]) -> [Bool] {
        var presses = EscapePresses()
        return offers.map { presses.isNew(at: $0.time, isRepeat: $0.isRepeat) }
    }

    @Test func `each press counts once`() {
        #expect(Self.counted([(10, false), (10.3, false), (12, false)]) == [true, true, true])
    }

    @Test func `the same press offered twice counts once`() {
        #expect(Self.counted([(10, false), (10, false), (11, false), (11, false)]) == [true, false, true, false])
    }

    @Test func `a key held down counts once`() {
        let held = (1 ... 20).map { (time: TimeInterval?(10 + Double($0) / 30), isRepeat: true) }
        let counted = Self.counted([(10, false)] + held + [(12, false)])
        #expect(counted == [true] + Array(repeating: false, count: held.count) + [true])
    }

    /// Asked to cancel with no key behind it, as an assistive app may: each time counts.
    @Test func `with no key press behind it each time counts`() {
        #expect(Self.counted([(nil, false), (nil, false), (10, false), (nil, false)]) == [true, true, true, true])
    }
}
