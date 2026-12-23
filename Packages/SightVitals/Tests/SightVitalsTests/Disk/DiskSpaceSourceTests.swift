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

    /// A source whose first read holds the queue until the test lets it go.
    static func heldSource(_ stuck: StuckRead) -> DiskSpaceSource {
        let script = Script([Result<VolumeSnapshot, SampleFailure>.success(Self.snapshot)])
        return DiskSpaceSource(reader: { includingSpace throws(SampleFailure) in
            if stuck.begun == 0 {
                stuck.block()
            }
            return try script.next(includingSpace)
        }, patience: .seconds(3600))
    }

    @Test(.timeLimit(.minutes(10)), arguments: [true, false])
    func `a sample and a request for volumes that overlap both succeed`(sampleFirst: Bool) async throws {
        let stuck = StuckRead()
        let source = Self.heldSource(stuck)
        let readings: Task<MetricReadings, any Error>
        let volumes: Task<[DiskVolume], any Error>

        // The first read is held until the second caller is in line behind it, so the two calls overlap for certain.
        if sampleFirst {
            readings = Task { try await source.sample(context: Fixtures.context(after: nil)) }
            await stuck.untilStarted()
            volumes = Task { try await source.volumes() }
        } else {
            volumes = Task { try await source.volumes() }
            await stuck.untilStarted()
            readings = Task { try await source.sample(context: Fixtures.context(after: nil)) }
        }
        while !Task.isCancelled, source.waitingCallers == 0 {
            await Task.yield()
        }
        stuck.release()

        #expect(try await readings.value.count == DiskSpaceMetrics.all.count)
        #expect(try await volumes.value.map(\.instance) == [Fixtures.named(Fixtures.startupUUID)])
    }

    @Test(.timeLimit(.minutes(10)))
    func `with a read stuck, a cancelled sample returns at once and later reads fail once overdue`() async throws {
        let stuck = StuckRead()
        let script = Script([Result<VolumeSnapshot, SampleFailure>.success(Self.snapshot)])
        let source = DiskSpaceSource(reader: { includingSpace throws(SampleFailure) in
            if stuck.begun == 0 {
                stuck.block()
            }
            return try script.next(includingSpace)
        }, patience: .milliseconds(10))
        let sample = Task { try await source.sample(context: Fixtures.context(after: nil)) }
        await stuck.untilStarted()

        sample.cancel()
        await #expect(throws: SampleFailure.readFailed) { try await sample.value }
        await #expect(throws: SampleFailure.readFailed) { try await source.volumes() }
        await #expect(throws: SampleFailure.readFailed) {
            try await source.sample(context: Fixtures.context(after: nil))
        }

        stuck.release()
        await source.drained()
        #expect(try await source.volumes().map(\.instance) == [Fixtures.named(Fixtures.startupUUID)])
    }

    @Test(.timeLimit(.minutes(10)))
    func `the facts the sampler reads go through the source's reader, off the shared pool`() async throws {
        let stuck = StuckRead()
        let script = Script([Result<VolumeSnapshot, SampleFailure>.success(Self.snapshot)])
        // No patience: while the first read is stuck, every caller behind it on the reader is refused at once.
        let source: any MetricSource = DiskSpaceSource(reader: { includingSpace throws(SampleFailure) in
            if stuck.begun == 0 {
                stuck.block()
            }
            return try script.next(includingSpace)
        }, patience: .zero)
        let sample = Task { try await source.sample(context: Fixtures.context(after: nil)) }
        await stuck.untilStarted()

        // A facts read made beside the reader, on the shared pool, would list the volumes; through it, it fails.
        await #expect(throws: SampleFailure.readFailed) { try await source.readFacts() }
        stuck.release()
        #expect(try await sample.value.count == DiskSpaceMetrics.all.count)
        let facts = try #require(try await source.readFacts() as? DiskSpaceFacts)
        #expect(facts.volumes.map(\.instance) == [Fixtures.named(Fixtures.startupUUID)])
        #expect(script.arguments == [true, false])
    }

    @Test func `the source remembers which volume holds a UUID from one read to the next`() async throws {
        let original = Fixtures.volume("Copy", at: "/Volumes/Copy", uuid: Fixtures.backupUUID)
        let newcomer = Fixtures.volume("Copy", at: "/Volumes/Copy 1", uuid: Fixtures.backupUUID)
        let script = Script([
            Result<VolumeSnapshot, SampleFailure>.success(VolumeSnapshot(volumes: [original])),
            .success(VolumeSnapshot(volumes: [newcomer, original])),
        ])
        let source = DiskSpaceSource { includingSpace throws(SampleFailure) in try script.next(includingSpace) }

        _ = try await source.sample(context: Fixtures.context(after: nil))
        let volumes = try await source.volumes()
        #expect(volumes.map(\.instance) == [Fixtures.named("/Volumes/Copy 1"), Fixtures.named(Fixtures.backupUUID)])
    }

    // MARK: - This Mac

    @Test func `this Mac's volumes read as whole, honest numbers, with the startup volume once`() async throws {
        let source = DiskSpaceSource()
        let readings = try await source.sample(context: Fixtures.context(after: nil))
        let volumes = try await source.volumes()

        #expect(source.capabilities().contradictions(in: readings).isEmpty)
        #expect(volumes.count(where: { $0.isStartup == .known(true) }) == 1)
        #expect(volumes.contains { $0.isLocal })
        // The sample and the request for volumes are two reads, and a volume may mount between them, so each read is
        // checked on its own.
        let read = Set(readings.keys.compactMap(\.instance))
        #expect(!read.isEmpty)

        for instance in read {
            #expect(DiskSpaceMetrics.all.allSatisfy { readings[MetricID($0, instance: instance)] != nil })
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
