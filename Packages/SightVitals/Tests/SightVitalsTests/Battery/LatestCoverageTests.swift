// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

struct LatestCoverageTests {
    static let older: [MetricName: Coverage] = [BatteryMetric.charge: .exact]
    static let newer: [MetricName: Coverage] = [BatteryMetric.charge: .exact, BatteryMetric.voltage: .exact]

    @Test func `answers in the order asked are each kept`() {
        var latest = LatestCoverage()
        let first = latest.ask()
        let second = latest.ask()
        let keptFirst = latest.answer(first, with: Self.older)
        #expect(keptFirst)
        #expect(latest.table == Self.older)
        let keptSecond = latest.answer(second, with: Self.newer)
        #expect(keptSecond)
        #expect(latest.table == Self.newer)
    }

    @Test func `an older answer that finishes last does not replace a newer one`() {
        var latest = LatestCoverage()
        let first = latest.ask()
        let second = latest.ask()
        let keptSecond = latest.answer(second, with: Self.newer)
        let keptFirst = latest.answer(first, with: Self.older)
        #expect(keptSecond)
        #expect(!keptFirst)
        #expect(latest.table == Self.newer)
    }

    @Test func `a newer answer of nothing to read clears the table`() {
        var latest = LatestCoverage()
        latest.answer(latest.ask(), with: Self.newer)
        latest.answer(latest.ask(), with: nil)
        #expect(latest.table == nil)
    }
}
