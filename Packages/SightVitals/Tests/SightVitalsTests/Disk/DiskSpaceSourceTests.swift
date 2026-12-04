// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

struct DiskSpaceSourceTests {
    typealias Fixtures = DiskFixtures

    static let snapshot = VolumeSnapshot(volumes: [
        Fixtures.volume("Startup", at: "/", uuid: Fixtures.startupUUID, isStartup: true),
    ])

    @Test func `names start with the source's identifier and are unique`() {
        #expect(DiskSpaceMetrics.source.text == "disk.space")
        #expect(Set(DiskSpaceMetrics.all).count == DiskSpaceMetrics.all.count)
        for name in DiskSpaceMetrics.all {
            #expect(name.text.hasPrefix(DiskSpaceMetrics.source.text + "."))
            #expect(name.text == name.text.lowercased())
        }
    }

    @Test func `capabilities cover every metric on a slower rule of the source's own`() {
        let capabilities = DiskSpaceSource().capabilities()
        #expect(capabilities.isAvailable)
        #expect(capabilities.rule == SamplingRule(whileWatched: .seconds(10), otherwise: .seconds(60)))
        for name in DiskSpaceMetrics.all {
            #expect(capabilities.coverage(of: name) == .exact)
        }
    }

    @Test func `a sample reads space, and a request for volumes reads only facts`() async throws {
        let script = Script([Result<VolumeSnapshot, SampleFailure>.success(Self.snapshot)])
        let source = DiskSpaceSource { includingSpace throws(SampleFailure) in try script.next(includingSpace) }

        let readings = try await source.sample(context: Fixtures.context(after: nil))
        let volumes = try await source.volumes()

        #expect(script.arguments == [true, false])
        #expect(readings.count == DiskSpaceMetrics.all.count)
        Fixtures.expectHonest(readings, DiskSpaceMetrics.coverage)
        #expect(volumes.map(\.instance) == [Fixtures.named(Fixtures.startupUUID)])
    }

    @Test func `a failed read is passed on`() async {
        let source = DiskSpaceSource { _ throws(SampleFailure) in throw .readFailed }
        await #expect(throws: SampleFailure.readFailed) {
            try await source.sample(context: Fixtures.context(after: nil))
        }
        await #expect(throws: SampleFailure.readFailed) {
            try await source.volumes()
        }
    }

    // MARK: - This Mac

    @Test func `this Mac's volumes read as whole, honest numbers, with the startup volume once`() async throws {
        let source = DiskSpaceSource()
        let readings = try await source.sample(context: Fixtures.context(after: nil))
        let volumes = try await source.volumes()

        #expect(source.capabilities().contradictions(in: readings).isEmpty)
        #expect(volumes.count(where: { $0.isStartup == .known(true) }) == 1)
        let read = Set(volumes.filter(\.isSpaceRead).map(\.instance))
        #expect(!read.isEmpty)
        #expect(Set(readings.keys.compactMap(\.instance)) == read)

        for instance in read {
            func figure(_ name: MetricName) -> Double? {
                guard case let .known(value) = readings[MetricID(name, instance: instance)] else { return nil }
                return value
            }
            for name in DiskSpaceMetrics.all {
                if let value = figure(name) {
                    #expect(value >= 0 && value.isFinite, "\(name.text)")
                }
            }
            if let total = figure(DiskSpaceMetrics.total), let free = figure(DiskSpaceMetrics.free),
               let used = figure(DiskSpaceMetrics.used)
            {
                #expect(free <= total)
                #expect(used + free == total)
            }
        }
    }
}
