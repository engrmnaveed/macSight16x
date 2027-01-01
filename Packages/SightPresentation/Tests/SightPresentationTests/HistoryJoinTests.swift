// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
@testable import SightUI
import SightVitals
import Testing

/// Only raw reads can establish continuity. A fresh run never joins an earlier stored bucket by the clock alone.
struct HistoryJoinTests {
    @Test func `a known minute at the left edge predates the first raw reading in it`() {
        let now = History.at(3341.5)
        let tail = History.tail(History.readings(from: -249, to: 3341, every: 5, 0.3))
        for known in [true, false] {
            let first = known ? History.summary(0.3) : History.unknown
            let buckets = History.buckets(from: -360, .minute, [History.summary(0.3), first])
            let stored = History.stored(.minute, buckets, through: 3300)
            let hour = HistorySeries(range: .lastHour, now: now, unit: .fraction, stored: stored, tail: tail)
            #expect(hour.note.recordedSince == (known ? nil : History.at(-249)))
        }
    }

    enum Edge: CaseIterable {
        case continuous, missed, gap, restart, released, rollback
    }

    @Test(arguments: [0.0, 0.125], Edge.allCases)
    func `the hour joins consecutive reads independently of the minute`(delay: Double, edge: Edge) async {
        let now = History.at(1799.75)
        let first = History.at(delay)
        let earlier = History.at(delay - (edge == .missed ? 10 : 5))
        let watched = SamplingRule(whileWatched: .seconds(5), otherwise: nil)
        let cpu = SourceCapabilities(coverage: SystemTable.cpu.coverage, rule: edge == .released ? watched : .standard)
        let table = [CPUFacts.source: cpu]
        let provider = ScriptedProvider(table: table)
        for time in [earlier, first] {
            await provider.record(MetricSample(
                source: CPUFacts.source, time: time, readings: [History.metric: .known(0.3)]
            ))
        }
        let lines = [SystemLine.cpuUsage]
        if [.restart, .released, .rollback].contains(edge) {
            await provider.keepPoints(from: first)
        }
        if edge == .gap {
            await provider.record(History.gap(-2, -1), of: CPUFacts.source)
        }
        await provider.record(History.readings(from: delay + 5, to: 1799.75, every: 5, 0.3).map {
            MetricSample(source: CPUFacts.source, time: $0.time, readings: [History.metric: $0.reading])
        })
        let tails = await SystemTails.hour(of: lines, from: provider, now: now)
        let readings = SystemReadings(
            provider: provider, now: now, range: .lastHour, sources: [CPUFacts.source],
            capabilities: table, watches: [CPUFacts.source: MeterWatch(isWatched: true, since: first)],
            lists: nil, showsPartPower: false
        )
        let tail = readings.line(.cpuUsage, tails: tails, from: nil).tail
        for tier in HistoryResolution.allCases {
            let buckets = History.buckets(from: -tier.interval, tier, [History.summary(0.3)])
            let gaps = edge == .gap ? [History.gap(-2, -1)] : []
            let stored = History.stored(tier, buckets, gaps: gaps, through: 0)
            let hour = HistorySeries(range: .lastHour, now: now, unit: .fraction, stored: stored, tail: tail)
            #expect(hour.note.hasBreaks == (edge != .continuous), "\(tier)")
            #expect(History.lines(hour, .lastHour, now: now).count == (edge == .continuous ? 1 : 2), "\(tier)")
        }
    }
}
