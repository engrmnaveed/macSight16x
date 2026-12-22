// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

struct LatestCapabilitiesTests {
    static let older = SourceCapabilities(coverage: [BatteryMetric.charge: .exact], rule: PowerSourcesRead.rule)
    static let newer = SourceCapabilities(
        coverage: [BatteryMetric.charge: .exact, BatteryMetric.voltage: .exact],
        rule: PowerSourcesRead.rule
    )

    @Test func `answers in the order asked are each kept`() {
        var latest = LatestCapabilities()
        let first = latest.ask()
        let second = latest.ask()
        let keptFirst = latest.answer(first, with: Self.older)
        #expect(keptFirst)
        #expect(latest.reported == Self.older)
        let keptSecond = latest.answer(second, with: Self.newer)
        #expect(keptSecond)
        #expect(latest.reported == Self.newer)
        #expect(latest.table == Self.newer.coverage)
    }

    @Test func `an older answer that finishes last does not replace a newer one`() {
        var latest = LatestCapabilities()
        let first = latest.ask()
        let second = latest.ask()
        let keptSecond = latest.answer(second, with: Self.newer)
        let keptFirst = latest.answer(first, with: Self.older)
        #expect(keptSecond)
        #expect(!keptFirst)
        #expect(latest.reported == Self.newer)
    }

    @Test func `an unavailable answer is kept, and leaves no table`() {
        var latest = LatestCapabilities()
        #expect(latest.reported == nil)
        latest.answer(latest.ask(), with: Self.newer)
        latest.answer(latest.ask(), with: .unavailable(.hardwareAbsent))
        #expect(latest.reported == .unavailable(.hardwareAbsent))
        #expect(latest.table == nil)
    }
}
