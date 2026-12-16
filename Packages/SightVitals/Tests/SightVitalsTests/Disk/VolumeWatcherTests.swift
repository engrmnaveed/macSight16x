// SPDX-License-Identifier: Apache-2.0

import Dispatch
import SightCore
@testable import SightVitals
import Synchronization
import Testing

/// What a disk or volume event does: through the volume watcher's handler, called by a stand-in for DiskArbitration
/// that the test fires by hand. No DiskArbitration session is opened here, and nothing is mounted or ejected. Volume
/// names and UUIDs are made up.
@Suite(.timeLimit(.minutes(1)))
struct VolumeWatcherTests {
    typealias Fixtures = DiskFixtures

    static let source = DiskSpaceMetrics.source
    static let startup = Fixtures.volume("Startup", at: "/", uuid: Fixtures.startupUUID, isStartup: true)
    static let archive = Fixtures.volume("Archive", at: "/Volumes/Archive", uuid: Fixtures.backupUUID)
    static let archiveTotal = MetricID(DiskSpaceMetrics.total, instance: Fixtures.named(Fixtures.backupUUID))

    /// The volumes a test sets, read as the source's reader would read them.
    final class Volumes: Sendable {
        private let volumes: Mutex<[VolumeSnapshot.Volume]>

        init(_ volumes: [VolumeSnapshot.Volume]) {
            self.volumes = Mutex(volumes)
        }

        func set(_ new: [VolumeSnapshot.Volume]) {
            volumes.withLock { $0 = new }
        }

        var reader: DiskSpaceSource.Reader {
            { _ throws(SampleFailure) in VolumeSnapshot(volumes: self.volumes.withLock { $0 }) }
        }
    }

    /// A run on the test's clock with a space source that watches `events` and is not watched itself, so its own
    /// reads are a minute apart, once its first read and facts read are done and the sampler sleeps until its next
    /// slot.
    static func started(_ volumes: Volumes, _ events: VolumeEvents) async -> SamplerRun {
        let clock = ManualClock()
        let space = DiskSpaceSource(reader: volumes.reader, events: events)
        var run = await SamplerRun.start([space], clock: clock)
        _ = await run.next(2)
        await clock.waitForSleepers(until: [60])
        // The first facts read began with the first read, in a task of its own: wait for its answer too.
        await VitalsSamplerFactsTests.untilAnswered(run.sampler, of: Self.source)
        return run
    }

    @Test func `an event asks for a read and for the facts, and nothing more`() {
        let requests = WatcherRequests()
        let line = SourceRequestLine()
        requests.connect(SourceRequests(of: Self.source, on: line))
        VolumeWatcher.handle(requests)
        #expect(line.take() == .init(readSoon: [Self.source], factsChanged: [Self.source]))
    }

    @Test func `before a run, and after one, an event asks nothing`() {
        let requests = WatcherRequests()
        VolumeWatcher.handle(requests)
        let line = SourceRequestLine()
        requests.connect(SourceRequests(of: Self.source, on: line))
        #expect(line.take().isEmpty)
        line.close()
        VolumeWatcher.handle(requests)
        #expect(line.take().isEmpty)
    }

    @Test func `a source made with no arguments watches DiskArbitration, and one made for tests nothing`() throws {
        // Neither source is connected, so neither starts a watch, and no session is opened.
        let system = try #require(VolumeEvents.system.sessionQueue)
        #expect(DiskSpaceSource().events.sessionQueue === system)
        #expect(DiskSpaceSource(reader: Volumes([Self.startup]).reader).events.sessionQueue == nil)
    }

    @Test func `a source starts watching the first time it is connected, and only then`() async {
        let fake = FakeVolumeEvents()
        let space = DiskSpaceSource(reader: Volumes([Self.startup]).reader, events: fake.events)
        #expect(fake.started == 0)
        let first = SourceRequestLine()
        await space.connect(SourceRequests(of: Self.source, on: first))
        #expect(fake.active == 1)
        fake.fire()
        #expect(first.take() == .init(readSoon: [Self.source], factsChanged: [Self.source]))
        // A later run hands the source new requests; it goes on watching through the same watch.
        let second = SourceRequestLine()
        await space.connect(SourceRequests(of: Self.source, on: second))
        fake.fire()
        #expect(fake.started == 1)
        #expect(first.take().isEmpty)
        #expect(second.take() == .init(readSoon: [Self.source], factsChanged: [Self.source]))
    }

    @Test(arguments: [true, false])
    func `a volume mounted or ejected is in the facts at once and read at the next whole second`(mounted: Bool) async {
        let fake = FakeVolumeEvents()
        let volumes = Volumes(mounted ? [Self.startup] : [Self.startup, Self.archive])
        var run = await Self.started(volumes, fake.events)
        let clock = run.clock
        let before = await run.sampler.factAskCount

        // The volume is mounted, or ejected, at 12.3 s. The source's own slot is at 60 s.
        clock.advance(to: 12.3)
        volumes.set(mounted ? [Self.startup, Self.archive] : [Self.startup])
        fake.fire()
        await clock.waitForSleepers(until: [13])
        // The facts read began in the pass the event woke the sampler for, at 12.3 s.
        let asked = await run.sampler.factAskCount
        #expect(asked == before + 1)
        if asked == before + 1 {
            await Self.until(run.sampler, listsArchive: mounted)
        }
        clock.advance(to: 13)
        guard case let .sampled(sample)? = await run.next(1).first else {
            Issue.record("No read at 13 s")
            await run.stop()
            return
        }
        #expect(sample.time == clock.date(13))
        #expect((sample.readings[Self.archiveTotal] != nil) == mounted)
        await run.stop()
    }

    /// Returns once the facts the sampler keeps list the archive volume, or do not, or when the test is cancelled.
    static func until(_ sampler: VitalsSampler<ManualClock>, listsArchive: Bool) async {
        let archive = Fixtures.named(Fixtures.backupUUID)
        while !Task.isCancelled {
            if case let .known(facts) = await sampler.facts(DiskSpaceFacts.self),
               facts.volumes.contains(where: { $0.instance == archive }) == listsArchive
            {
                return
            }
            await Task.yield()
        }
    }

    /// A watch that never calls: DiskArbitration's stand-in left alone, or a session the system refuses.
    enum QuietWatch: String, CaseIterable, CustomTestStringConvertible {
        case quiet
        case refused

        var testDescription: String {
            rawValue
        }
    }

    @Test(arguments: QuietWatch.allCases)
    func `a watch that never calls, quiet or refused, adds no read and no wakeup`(watch: QuietWatch) async {
        let fake = FakeVolumeEvents()
        let queue = DispatchQueue(label: "test.volume-events")
        let counts = VolumeEventsSessionTests.Counts()
        let events = switch watch {
        case .quiet: fake.events
        case .refused: counts.refusedSessions(on: queue)
        }
        var run = await Self.started(Volumes([Self.startup]), events)
        let clock = run.clock
        // A refused session was opened, and refused, on its queue once the source was first connected.
        await VolumeEventsSessionTests.drain(queue)
        #expect(counts.all == (watch == .refused ? [0, 1, 1] : [0, 0, 0]))
        let before = await StormCounts.now(run)
        clock.advance(to: 60)
        guard case let .sampled(sample)? = await run.next(1).first else {
            Issue.record("No read at 60 s")
            await run.stop()
            return
        }
        #expect(sample.time == clock.date(60))
        await clock.waitForSleepers(until: [120])
        // One pass, at the source's own slot, from one minute to the next.
        #expect(await StormCounts.now(run).since(before).passes == 1)
        #expect(fake.active == (watch == .quiet ? 1 : 0))
        #expect(counts.all == (watch == .refused ? [0, 1, 1] : [0, 0, 0]))
        await run.stop()
    }

    @Test func `a storm of events is read once a second, and wakes the sampler at most once a second`() async {
        let fake = FakeVolumeEvents()
        var run = await Self.started(Volumes([Self.startup]), fake.events)
        let clock = run.clock
        let before = await StormCounts.now(run)
        let factsBefore = await run.sampler.factAskCount

        // Ten thousand events in every second, from four threads, as thirty disk images mounting at once might give.
        for second in 1 ... 10 {
            await withTaskGroup(of: Void.self) { group in
                for _ in 0 ..< 4 {
                    group.addTask {
                        for _ in 0 ..< 2500 {
                            fake.fire()
                        }
                    }
                }
            }
            await clock.waitForSleepers(until: [Double(second)])
            clock.advance(to: Double(second))
            guard case let .sampled(sample)? = await run.next(1).first else {
                Issue.record("No read at \(second) s")
                break
            }
            #expect(sample.time == clock.date(Double(second)))
            // The pass began a facts read in a task of its own. Answered after the next pass, it would wake the loop
            // once more for the facts asked meanwhile, which a busy machine makes likely and this count does not
            // allow: the second ends once it is answered, as the facts read before the storm did.
            await VitalsSamplerFactsTests.untilAnswered(run.sampler, of: Self.source)
        }
        let counts = await StormCounts.now(run).since(before)
        #expect(counts.takes == StormCounts.takes(seconds: 10))
        #expect(counts.arrivals <= StormCounts.arrivalBound)
        #expect(counts.passes <= counts.passBound(seconds: 10))
        // The facts are read at most once a second too.
        #expect(await run.sampler.factAskCount - factsBefore <= 10)
        await run.stop()
    }

    @Test func `space sources made and dropped many times leave no watch behind`() async {
        let fake = FakeVolumeEvents()
        let volumes = Volumes([Self.startup])
        for _ in 0 ..< 100 {
            let space = DiskSpaceSource(reader: volumes.reader, events: fake.events)
            await space.connect(SourceRequests(of: Self.source, on: SourceRequestLine()))
        }
        // A source goes when the last task that used it lets go: a bounded number of turns, not a wait.
        for _ in 0 ..< 10000 where fake.active > 0 {
            await Task.yield()
        }
        #expect(fake.started == 100)
        #expect(fake.active == 0)
    }

    @Test func `a callback that comes after the watch has stopped reaches nothing`() {
        let calls = Mutex(0)
        let context = VolumeEventsSession.Context { calls.withLock { $0 += 1 } }
        let pointer = Unmanaged.passUnretained(context).toOpaque()
        // Each callback hands back the pointer it was registered with, or none.
        VolumeEventsSession.Context.call(from: pointer)
        VolumeEventsSession.Context.call(from: nil)
        #expect(calls.withLock { $0 } == 1)
        context.empty()
        VolumeEventsSession.Context.call(from: pointer)
        #expect(calls.withLock { $0 } == 1)
    }
}
