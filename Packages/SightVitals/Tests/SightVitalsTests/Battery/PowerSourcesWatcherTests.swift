// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// The battery and power sources' watcher of the documented power source notifications, through a notify(3) seam
/// the test fires by hand. Nothing here registers with this Mac's notification center or posts to it.
@Suite(.timeLimit(.minutes(1)))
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

    @Test func `a storm of notifications is read once a second, and wakes the sampler at most once a second`(
    ) async {
        let fake = FakeNotifyCenter()
        let clock = ManualClock()
        let power = PowerSource(reads: ScriptedPowerSources(Self.snapshot).read, notifications: fake.center)
        // Nobody watches it: its own reads are a minute apart.
        var run = await SamplerRun.start([power], clock: clock)
        _ = await run.next(2)
        await clock.waitForSleepers(until: [60])
        let sleepsBefore = clock.sleeps
        let arrivalsBefore = await run.sampler.arrivalsServed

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
        #expect(await run.sampler.arrivalsServed - arrivalsBefore <= 2)
        #expect(clock.sleeps - sleepsBefore <= 12)
        await run.stop()
    }
}
