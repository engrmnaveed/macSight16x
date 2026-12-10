// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightDemo
import SightVitals
import Testing

/// The fixture tables hold the rule `DemoVitals` relies on: each source listed once, each metric under one source.
struct SampleVitalsTests {
    @Test func `each source is listed once and each metric is under one source`() {
        let sources = SampleVitals.sources(now: Day.now)
        let ids = sources.map(\.id)
        #expect(Set(ids).count == ids.count, "A source is listed twice: \(ids.map(\.text))")

        let metrics = sources.flatMap { source in source.series.map { (source: source.id, metric: $0.id) } }
        let owners = Dictionary(grouping: metrics, by: \.metric).filter { $0.value.count > 1 }
        #expect(owners.isEmpty, "A metric is under two sources, or twice in one: \(owners.keys.map(\.name.text))")

        // So `DemoVitals` has nothing to drop: it serves every series of every source.
        let served = DemoVitals(now: Day.now)
        #expect(served.sources.map(\.id) == ids)
        #expect(served.sources.map(\.series.count) == sources.map(\.series.count))
    }

    @Test func `a name listed twice is covered once`() {
        let table = SampleVitals.exact([CPUMetric.usage, CPUMetric.user, CPUMetric.usage])
        #expect(Set(table.keys) == [CPUMetric.usage, CPUMetric.user])
        #expect(table.values.allSatisfy { $0 == .exact })
    }
}
