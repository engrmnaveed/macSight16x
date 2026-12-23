// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Synchronization
import Testing

/// The battery and power sources' watcher of the documented power source notifications, through a notify(3) seam
/// the test fires by hand. Nothing here registers with this Mac's notification center or posts to it.
@Suite(.timeLimit(.minutes(10)))
struct PowerSourcesWatcherTests {
    static let snapshot = BatteryFixtures.snapshot([BatteryFixtures.charging])
    static let names = [PowerSourcesWatcher.attached, PowerSourcesWatcher.sourceChanged].sorted()

    /// Fires both names `calls` times each, from four threads at once.
    static func storm(_ fake: FakeNotifyCenter, calls: Int) async {
        await withTaskGroup(of: Void.self) { group in
            for _ in 0 ..< 4 {
                group.addTask {
                    for _ in 0 ..< calls / 4 {
                        fake.fire(PowerSourcesWatcher.sourceChanged)
                        fake.fire(PowerSourcesWatcher.attached)
                    }
                }
            }
        }
    }

    @Test func `the two names watched are the ones the header documents`() {
        #expect(PowerSourcesWatcher.sourceChanged == "com.apple.system.powersources.source")
        #expect(PowerSourcesWatcher.attached == "com.apple.system.powersources.attach")
    }

    @Test func `a source registers the two names the first time it is connected, and only then`() async {
        let fake = FakeNotifyCenter()
        let battery = BatterySource(reads: ScriptedPowerSources(Self.snapshot).read, notifications: fake.center)
        #expect(fake.activeNames.isEmpty)
        await battery.connect(SourceRequests(of: BatteryMetric.source, on: SourceRequestLine()))
        #expect(fake.activeNames == Self.names)
        // A later run hands the source new requests; it goes on watching through the same registrations.
        await battery.connect(SourceRequests(of: BatteryMetric.source, on: SourceRequestLine()))
        #expect(fake.registered == 2)
        #expect(fake.activeNames == Self.names)
    }

    @Test func `a change of power source asks for a read, an attach for the capabilities too, and nothing is read`(
    ) async {
        let fake = FakeNotifyCenter()
        let script = ScriptedPowerSources(Self.snapshot)
        let power = PowerSource(reads: script.read, notifications: fake.center)
        let line = SourceRequestLine()
        await power.connect(SourceRequests(of: PowerMetric.source, on: line))
        for _ in 0 ..< 1000 {
            fake.fire(PowerSourcesWatcher.sourceChanged)
        }
        #expect(line.take() == .init(readSoon: [PowerMetric.source]))
        fake.fire(PowerSourcesWatcher.attached)
        #expect(line.take() == .init(capabilitiesChanged: [PowerMetric.source], readSoon: [PowerMetric.source]))
        // A handler reads nothing: the read is the sampler's to make.
        #expect(script.reads == 0)
        // Once the run has ended, a notification asks nothing.
        line.close()
        fake.fire(PowerSourcesWatcher.attached)
        #expect(line.take().isEmpty)
    }

    @Test func `a refused registration leaves the source reading on its own slots`() async throws {
        let fake = FakeNotifyCenter(refusing: 1_000_000)
        let power = PowerSource(reads: ScriptedPowerSources(Self.snapshot).read, notifications: fake.center)
        await power.connect(SourceRequests(of: PowerMetric.source, on: SourceRequestLine()))
        #expect(fake.activeNames.isEmpty)
        #expect(try await power.sample(context: BatterySourceTests.context)[MetricID(PowerMetric.supply)] != nil)
    }

    @Test func `sources made and dropped many times leave no registration behind`() async {
        let fake = FakeNotifyCenter()
        let script = ScriptedPowerSources(Self.snapshot)
        for _ in 0 ..< 100 {
            let battery = BatterySource(reads: script.read, notifications: fake.center)
            let power = PowerSource(reads: script.read, notifications: fake.center)
            await battery.connect(SourceRequests(of: BatteryMetric.source, on: SourceRequestLine()))
            await power.connect(SourceRequests(of: PowerMetric.source, on: SourceRequestLine()))
        }
        // A source goes when the last task that used it lets go: a bounded number of turns, not a wait.
        for _ in 0 ..< 10000 where !fake.activeNames.isEmpty {
            await Task.yield()
        }
        #expect(fake.registered == 400)
        #expect(fake.activeNames.isEmpty)
        // A notification after the sources are gone reaches nothing.
        fake.fire(PowerSourcesWatcher.sourceChanged)
        #expect(script.reads == 0)
    }

    /// Whether the power sources show a battery yet.
    final class Presence: Sendable {
        private let present = Mutex(false)

        var isPresent: Bool {
            present.withLock { $0 }
        }

        func arrive() {
            present.withLock { $0 = true }
        }
    }

    /// A battery source whose power sources show a battery once `presence` says so.
    static func lateBattery(_ fake: FakeNotifyCenter, _ presence: Presence) -> BatterySource {
        let present = BatteryFixtures.snapshot([BatteryFixtures.full])
        let none = BatteryFixtures.snapshot([])
        let reads = PowerSourcesRead(read: { presence.isPresent ? present : none }, pause: .zero)
        return BatterySource(reads: reads, notifications: fake.center)
    }

    @Test func `a battery attached late is asked about at once and read at the next whole second, not at its slot`(
    ) async {
        let fake = FakeNotifyCenter()
        let presence = Presence()
        let clock = ManualClock()
        var run = await SamplerRun.start([Self.lateBattery(fake, presence)], clock: clock)
        #expect(await run.next(1) == [.capabilitiesChanged(BatteryMetric.source, .unavailable(.hardwareAbsent))])
        await clock.waitForSleepers(until: [60])

        // The battery is found at 12.3 s, and the system says a power source was attached.
        clock.advance(to: 12.3)
        presence.arrive()
        fake.fire(PowerSourcesWatcher.attached)
        let found = BatterySamplerTests.capabilities(BatteryFixtures.full)
        #expect(await run.next(1) == [VitalsUpdate.capabilitiesChanged(BatteryMetric.source, found)])
        // Its own slot, nobody watching, is a minute away; it is read at the next whole second.
        await clock.waitForSleepers(until: [13])
        clock.advance(to: 13)
        guard case let .sampled(sample)? = await run.next(1).first else {
            Issue.record("The battery was not read at 13 s")
            await run.stop()
            return
        }
        #expect(sample.time == clock.date(13))
        await run.stop()
    }

    @Test func `an attach while the battery stays absent asks again, and nothing is read`() async {
        let fake = FakeNotifyCenter()
        let clock = ManualClock()
        var run = await SamplerRun.start([Self.lateBattery(fake, Presence())], clock: clock)
        #expect(await run.next(1) == [.capabilitiesChanged(BatteryMetric.source, .unavailable(.hardwareAbsent))])
        await clock.waitForSleepers(until: [60])
        clock.advance(to: 12.3)
        fake.fire(PowerSourcesWatcher.attached)
        // The sampler asks, hears the same answer, looks once more for notes at 13 s, and sleeps to the minute.
        await clock.waitForSleepers(until: [13])
        clock.advance(to: 13)
        await clock.waitForSleepers(until: [60])
        #expect(await run.sampler.latestSample(of: BatteryMetric.source) == nil)
        #expect(await run.sampler.capabilities(of: BatteryMetric.source) == .unavailable(.hardwareAbsent))
        await run.stop()
    }

    @Test func `a storm of notifications is read once a second, and wakes the sampler at most once a second`(
    ) async {
        let fake = FakeNotifyCenter()
        let clock = ManualClock()
        let power = PowerSource(reads: ScriptedPowerSources(Self.snapshot).read, notifications: fake.center)
        // Nobody watches it: its own reads are a minute apart.
        var run = await SamplerRun.start([power], clock: clock)
        _ = await run.next(2)
        await clock.waitForSleepers(until: [60])
        let before = await StormCounts.now(run)

        // Twenty thousand notifications in every second, half of them attaches that ask for the capabilities too.
        for second in 1 ... 10 {
            await Self.storm(fake, calls: 10000)
            await clock.waitForSleepers(until: [Double(second)])
            clock.advance(to: Double(second))
            guard case let .sampled(sample)? = await run.next(1).first else {
                Issue.record("No read at \(second) s")
                break
            }
            #expect(sample.source == PowerMetric.source)
            #expect(sample.time == clock.date(Double(second)))
        }
        // Read once a second, as the loop above checks. The attaches ask for the capabilities too, so the loop may
        // pass once more for each answer applied late (`StormCounts.passBound`).
        let counts = await StormCounts.now(run).since(before)
        #expect(counts.takes == StormCounts.takes(seconds: 10))
        #expect(counts.arrivals <= StormCounts.arrivalBound)
        #expect(counts.passes <= counts.passBound(seconds: 10))
        await run.stop()
    }
}
