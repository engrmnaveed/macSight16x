// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightVitals
import Testing

/// What the app reads the live sampler through (docs/engineering/architecture.md §6.4) gives what the sampler gives,
/// call for call.
@Suite(.hangCeiling)
struct ReadingsOnlyTests {
    @Test func `every call is answered by what it reads from`() async throws {
        let source = ScriptedProvider(table: SystemTable.laptop)
        let start = Meter.start
        await source.set(facts: SystemTable.cores)
        await source.record([MeterSample.cpu(0.1, at: Meter.at(-1)), MeterSample.cpu(0.2, at: start)])
        let gap = try #require(ObservationGap(from: Meter.at(-20), to: Meter.at(-10), reason: .sourceFailed))
        await source.record(gap, of: MeterSources.cpu)
        let readings = ReadingsOnly(source: source)
        let usage = MetricID(CPUMetric.usage)

        #expect(await readings.capabilities() == SystemTable.laptop)
        #expect(await readings.metrics(of: MeterSources.cpu) == [usage])
        #expect(await readings.latest(of: usage)?.time == start)
        #expect(await readings.points(of: usage, since: start).map(\.time) == [start])
        #expect(await readings.points(of: usage, last: 2).map(\.time) == [Meter.at(-1), start])
        #expect(await readings.gaps(of: MeterSources.cpu, since: .distantPast) == [gap])
        #expect(await readings.chartPoints(of: usage, startingAt: start).map(\.time) == [Meter.at(-1), start])
        #expect(await readings.chartGaps(of: MeterSources.cpu, startingAt: start) == [gap])
        #expect(await readings.facts(CPUFacts.self) == .known(SystemTable.cores))

        var updates = await readings.updates().makeAsyncIterator()
        await source.publish(.historyErased)
        #expect(await updates.next() == .historyErased)
        let attention = VitalsAttention(watched: [MeterSources.cpu])
        await readings.setAttention(attention)
        #expect(await source.attentions.last == attention)
    }
}
