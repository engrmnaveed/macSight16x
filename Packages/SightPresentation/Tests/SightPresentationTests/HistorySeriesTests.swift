// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// From the store's buckets and the sampler's tail to the series a chart takes (M1-13 plan §3), one kind of bucket and
/// one order of them at a time. Times are seconds from 10:00; now is 10:02:20 (140) unless a case says otherwise.
@Suite(.hangCeiling)
struct HistorySeriesTests {
    typealias Fix = History
    typealias Point = History.Point

    @Test(arguments: storeCases + tailCases + hourCases + missingCases)
    func `a chart's series from the store and the sampler`(test: Case) {
        let now = Fix.at(test.now)
        let history = HistorySeries(range: test.range, now: now, unit: .fraction, stored: test.stored, tail: test.tail)
        #expect(Fix.points(history) == test.points)
        if let lines = test.lines {
            #expect(Fix.lines(history, test.range, now: now) == lines)
        }
        #expect(Fix.breaks(history) == test.breaks)
        #expect(history.note.recordedSince.map(Fix.seconds) == test.recordedSince)
        #expect(history.note.missingHistory == test.missing)
        #expect(history.series.gaps == test.gaps)
        #expect(history.series.readInterval == (test.held ? test.tail.series.readInterval : nil))
    }

    /// The hour, when the sampler holds all of it, is exactly the sampler's readings and gaps.
    @Test func `a whole hour is the sampler's hour as it is`() {
        let points = Fix.readings(from: -3459, to: 139, 0.5).enumerated().map { index, point in
            index % 97 == 0 ? VitalPoint(time: point.time, reading: .unknown(.notReported)) : point
        }
        let gaps = [Fix.gap(-2000.5, -1990), Fix.gap(-100.5, -95)]
        let tail = Fix.tail(points, gaps: gaps)
        let history = HistorySeries(range: .lastHour, now: Fix.now, unit: .fraction, stored: .notRead, tail: tail)
        #expect(history.series == tail.series)
        #expect(history.note.recordedSince == nil)
        #expect(history.note.missingHistory == nil)
    }
}
