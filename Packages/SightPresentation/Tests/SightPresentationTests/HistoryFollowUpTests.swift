// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// The second check of the M1-13 review and the lead's rulings on it, E1 to E4 and E6: each follow-up with the input
/// that found it, and a test for each change of the first round that no test caught. Times are seconds from 10:00 on
/// 2 December 2026, UTC; US English puts a narrow no-break space (U+202F) before "AM" and "PM".
struct HistoryFollowUpTests {
    typealias Fix = History
    typealias Point = History.Point

    // MARK: E3: no point before the first reading, nor inside a break

    /// Launched at 10:12, no store, seen at 7 d: the quarter hour's midpoint, 10:07:30, is before the first reading,
    /// and the caption says since 10:12. The point is drawn at the first reading.
    @Test func `a partly read bucket is drawn no earlier than its first reading (E3)`() {
        let tail = Fix.tail(Fix.readings(from: 720, to: 1199, 0.5))
        let history = Fix.history(.last7Days, now: 1200, stored: .unavailable, tail: tail)
        #expect(Fix.points(history).first == Point(720, 0.5))
        #expect(history.note.missingHistory == MissingHistory(reason: .notOpen, shown: .since(Fix.at(720))))
    }

    /// The same launch with the store recorded through 9:00: the words read "from 9:00 AM to 10:12 AM", and the
    /// first quarter hour of the sampler's is drawn where that break ends, not inside it.
    @Test func `a bucket that ends a break is drawn where the break ends (E3)`() {
        let tail = Fix.tail(Fix.readings(from: 720, to: 1199, 0.5))
        let stored = Fix.storeOver(.last7Days, now: 1200, tails: [tail], knownUntil: -3600, through: -3600)
        let history = Fix.history(.last7Days, now: 1200, stored: stored, tail: tail)
        #expect(Fix.breaks(history).last == [-3600, 720])
        let known = Fix.points(history).filter { $0.value != nil }
        #expect(Array(known.suffix(2)) == [Point(720, 0.5), Point(1199, 0.5)])
        #expect(Fix.words(history, now: 1200).spoken?.hasSuffix(
            "No readings from 9:00\u{202F}AM to 10:12\u{202F}AM."
        ) == true)
    }

    /// The store recorded the quarter hour from 10:00 whole, and the sampler's newest reading in it, at 10:05, gave
    /// nothing. The break goes on from 10:05, so the store's quarter hour is drawn there, not at its midpoint, 10:07:30,
    /// inside the break.
    @Test func `a store bucket is never drawn inside the break that follows it (E3)`() {
        let tail = Fix.tail(Fix.readings(from: 120, to: 299, 0.5) + [Fix.unknownPoint(300)])
        let stored = Fix.storeOver(.last7Days, now: 1000, tails: [tail], knownUntil: 900, through: 960)
        let history = Fix.history(.last7Days, now: 1000, stored: stored, tail: tail)
        #expect(Array(Fix.points(history).suffix(2)) == [Point(300, 0.3), Point(300, nil)])
        #expect(Fix.breaks(history) == [[300, 1000]])
        #expect(Fix.words(history, now: 1000).spoken == "No readings since 10:05\u{202F}AM.")
    }
}
