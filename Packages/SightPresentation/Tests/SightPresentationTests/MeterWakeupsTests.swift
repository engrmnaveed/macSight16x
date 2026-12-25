// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightVitals
import Testing

/// The picture is worked out once per sampler wakeup, not once per source: the samples of one wakeup are dated
/// within microseconds of each other, and a wakeup is complete once every available meter source has answered.
@Suite(.hangCeiling)
struct MeterWakeupsTests {
    typealias Fix = Meter

    /// A time some microseconds after a whole second of the fixtures, as reads started in one pass are dated.
    static func at(_ second: Int, micro: Int = 0) -> Date {
        Fix.at(second).addingTimeInterval(TimeInterval(micro) / 1_000_000)
    }

    static func sample(_ source: MetricSourceID, _ time: Date) -> VitalsUpdate {
        .sampled(MetricSample(source: source, time: time, readings: [:]))
    }

    static let gap = ObservationGap(from: Fix.at(1), to: Fix.at(2), reason: .sourceFailed)!

    /// What `take` says for each update in turn.
    static func decisions(_ updates: [VitalsUpdate], available: Set<MetricSourceID> = MeterSources.all) -> [Bool] {
        var wakeups = MeterWakeups(available: available)
        return updates.map { wakeups.take($0) }
    }

    @Test func `one wakeup's three samples are one picture, after the last`() {
        let wakeup = [
            Self.sample(MeterSources.network, Self.at(1, micro: 40)),
            Self.sample(MeterSources.cpu, Self.at(1)),
            Self.sample(MeterSources.memory, Self.at(1, micro: 12)),
        ]
        #expect(Self.decisions(wakeup) == [false, false, true])
    }

    @Test func `an hour of wakeups is one picture each`() {
        let updates = (0 ..< 3600).flatMap { second in
            [MeterSources.cpu, MeterSources.memory, MeterSources.network].enumerated().map { index, source in
                Self.sample(source, Self.at(second, micro: index * 30))
            }
        }
        #expect(Self.decisions(updates).count(where: \.self) == 3600)
    }

    @Test func `a failed read completes its wakeup`() {
        let updates = [
            Self.sample(MeterSources.cpu, Self.at(1)),
            .missed(MeterSources.memory, Self.gap),
            Self.sample(MeterSources.network, Self.at(1, micro: 50)),
        ]
        #expect(Self.decisions(updates) == [false, false, true])
    }

    @Test func `a source that cannot read is not waited for`() {
        let updates = [Self.sample(MeterSources.cpu, Self.at(1)), Self.sample(MeterSources.memory, Self.at(1))]
        #expect(Self.decisions(updates, available: [MeterSources.cpu, MeterSources.memory]) == [false, true])
    }

    @Test func `a source that becomes unavailable is shown at once, and one that becomes available is waited for`() {
        let lost = SourceCapabilities.unavailable(.interfaceMissing)
        let back = SourceCapabilities(coverage: [:])
        let updates: [VitalsUpdate] = [
            Self.sample(MeterSources.cpu, Self.at(1)),
            .capabilitiesChanged(MeterSources.network, lost),
            Self.sample(MeterSources.cpu, Self.at(2)),
            Self.sample(MeterSources.memory, Self.at(2)),
            .capabilitiesChanged(MeterSources.network, back),
            Self.sample(MeterSources.cpu, Self.at(3)),
            Self.sample(MeterSources.memory, Self.at(3)),
            Self.sample(MeterSources.network, Self.at(3)),
        ]
        #expect(Self.decisions(updates) == [false, true, false, true, false, false, false, true])
    }

    @Test func `other sources and other updates work nothing out`() {
        let updates: [VitalsUpdate] = [
            Self.sample("disk.io", Self.at(1)),
            Self.sample("battery", Self.at(1)),
            .missed("power", Self.gap),
            .capabilitiesChanged("disk.space", .unavailable(.hardwareAbsent)),
            .factsChanged(MeterSources.cpu),
        ]
        #expect(Self.decisions(updates) == [false, false, false, false, false])
    }

    /// A read that hangs leaves its wakeup open: it is worked out when the next wakeup's first sample comes, so the
    /// meter is a second late but never stops, and still works out one picture per wakeup.
    @Test func `a wakeup that never completes is worked out when the next one starts`() {
        let updates = (1 ... 4).flatMap { second in
            [Self.sample(MeterSources.cpu, Self.at(second)), Self.sample(MeterSources.memory, Self.at(second))]
        }
        #expect(Self.decisions(updates) == [false, false, true, false, true, false, true, false])
    }

    /// A source read on its own, as when it asks for a read while nobody watches, is shown with the next wakeup.
    @Test func `a read of one source alone waits for the next wakeup`() {
        let updates = [
            Self.sample(MeterSources.memory, Self.at(2)),
            Self.sample(MeterSources.cpu, Self.at(5)),
            Self.sample(MeterSources.memory, Self.at(5)),
            Self.sample(MeterSources.network, Self.at(5)),
        ]
        #expect(Self.decisions(updates) == [false, true, false, true])
    }

    @Test func `a read that comes after its wakeup was worked out is shown at once`() {
        let updates = [
            Self.sample(MeterSources.cpu, Self.at(1)),
            Self.sample(MeterSources.memory, Self.at(1)),
            Self.sample(MeterSources.network, Self.at(1)),
            Self.sample(MeterSources.cpu, Self.at(1, micro: 300)),
        ]
        #expect(Self.decisions(updates) == [false, false, true, true])
    }

    @Test func `a failed read with no wakeup open is shown at once`() {
        #expect(Self.decisions([.missed(MeterSources.network, Self.gap)]) == [true])
    }

    @Test func `samples half a second apart are one wakeup, and more than that are two`() {
        let one = [Self.sample(MeterSources.cpu, Self.at(1)), Self.sample(MeterSources.memory, Fix.at(1) + 0.5)]
        #expect(Self.decisions(one, available: [MeterSources.cpu, MeterSources.memory]) == [false, true])
        let two = [Self.sample(MeterSources.cpu, Self.at(1)), Self.sample(MeterSources.memory, Fix.at(1) + 0.51)]
        #expect(Self.decisions(two, available: [MeterSources.cpu, MeterSources.memory]) == [false, true])
        // The second of those opened a wakeup of its own: CPU at the same moment completes it.
        var wakeups = MeterWakeups(available: [MeterSources.cpu, MeterSources.memory])
        _ = two.map { wakeups.take($0) }
        let completed = wakeups.take(Self.sample(MeterSources.cpu, Fix.at(1) + 0.51))
        #expect(completed)
    }
}
