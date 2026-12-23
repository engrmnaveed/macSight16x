// SPDX-License-Identifier: Apache-2.0

import Darwin
import SightCore
@testable import SightVitals
import Testing

/// What a change of the network path does: through the path watcher's handler, which the test calls as the path
/// monitor would. Nothing on the Mac's network changes. The system's path monitor runs only where a test makes a real
/// path watcher, to check how it is wired and that it is let go; its answers are not looked at. Interface names and
/// addresses are made up, the addresses from the blocks kept for documentation.
@Suite(.timeLimit(.minutes(10)))
struct NetworkPathWatcherTests {
    typealias Fixture = NetworkFixtures

    static let source = NetworkMetrics.source
    static let interfaces = [
        Fixture.interface("lo0", linkType: IFT_LOOP, received: 7000, sent: 7000),
        Fixture.interface("en0", received: 1000, sent: 400),
    ]
    static let adapter = Fixture.interface("en9", received: 300, sent: 200)
    static let en0 = ObservedString("en0")

    static func addresses(_ ipv4: String) -> StandInNetworkReaders.Addresses {
        [en0: NetworkAddressReader.Addresses(ipv4: [NetworkAddress(ipv4)])]
    }

    /// A network source on readers the test controls. System Configuration answers at once that it knows nothing, so
    /// no answer of its own says the facts changed: only the reads and the path do.
    static func source(_ stand: StandInNetworkReaders) -> NetworkSource {
        var readers = stand.readers
        readers.kinds = { .unknown(.notReported) }
        return NetworkSource(readers: readers)
    }

    /// A run on the test's clock with the network source not watched, so its own reads are five seconds apart, once
    /// its first read and facts read are done and the sampler sleeps until its next slot.
    static func started(_ stand: StandInNetworkReaders) async -> SamplerRun {
        let clock = ManualClock()
        var run = await SamplerRun.start([Self.source(stand)], clock: clock)
        _ = await run.next(2)
        await clock.waitForSleepers(until: [5])
        // The first facts read began with the first read, in a task of its own: wait for its answer too.
        await VitalsSamplerFactsTests.untilAnswered(run.sampler, of: Self.source)
        return run
    }

    @Test func `a change of path stores its state, asks for a read and for the facts, and nothing more`() {
        let latest = NetworkPathWatcher.Latest()
        let requests = WatcherRequests()
        let line = SourceRequestLine()
        requests.connect(SourceRequests(of: Self.source, on: line))
        let offline = NetworkPathState(connectivity: .notConnected, isExpensive: false, isConstrained: false)
        NetworkPathWatcher.handle(offline, latest: latest, requests: requests)
        #expect(latest.current == offline)
        #expect(line.take() == .init(readSoon: [Self.source], factsChanged: [Self.source]))
        // A status this code does not know is kept as no answer, and still asks.
        NetworkPathWatcher.handle(nil, latest: latest, requests: requests)
        #expect(latest.current == nil)
        #expect(line.take() == .init(readSoon: [Self.source], factsChanged: [Self.source]))
    }

    @Test func `before a run, and after one, a change of path asks nothing`() {
        let latest = NetworkPathWatcher.Latest()
        let requests = WatcherRequests()
        NetworkPathWatcher.handle(StandInNetworkReaders.connected, latest: latest, requests: requests)
        #expect(latest.current == StandInNetworkReaders.connected)
        let line = SourceRequestLine()
        requests.connect(SourceRequests(of: Self.source, on: line))
        line.close()
        NetworkPathWatcher.handle(nil, latest: latest, requests: requests)
        #expect(line.take().isEmpty)
    }

    @Test func `the source hands every run's requests to its path watcher`() async {
        let stand = StandInNetworkReaders(Self.interfaces)
        let network = Self.source(stand)
        let first = SourceRequestLine()
        await network.connect(SourceRequests(of: Self.source, on: first))
        stand.pathChanged()
        #expect(first.take() == .init(readSoon: [Self.source], factsChanged: [Self.source]))
        let second = SourceRequestLine()
        await network.connect(SourceRequests(of: Self.source, on: second))
        stand.pathChanged()
        #expect(first.take().isEmpty)
        #expect(second.take() == .init(readSoon: [Self.source], factsChanged: [Self.source]))
    }

    @Test func `the system's readers hand every run's requests to their path watcher`() {
        // The system's path monitor runs in the watcher: it observes the system's view of the path and changes
        // nothing. If it gives its first answer after the requests are handed over, it asks for the same.
        let watcher = NetworkPathWatcher()
        let readers = NetworkReaders.system(watching: watcher)
        let line = SourceRequestLine()
        readers.connectEvents(SourceRequests(of: Self.source, on: line))
        // A change of path, through the requests the monitor's handler asks through.
        NetworkPathWatcher.handle(nil, latest: NetworkPathWatcher.Latest(), requests: watcher.requests)
        #expect(line.take() == .init(readSoon: [Self.source], factsChanged: [Self.source]))
    }

    @Test(arguments: [true, false])
    func `an interface that comes or goes is read at the next whole second, not at the source's slot`(
        comes: Bool
    ) async {
        let withAdapter = Self.interfaces + [Self.adapter]
        let stand = StandInNetworkReaders(comes ? Self.interfaces : withAdapter)
        var run = await Self.started(stand)
        let clock = run.clock
        let adapterReceived = MetricID(NetworkMetrics.interfaceReceived, instance: .named(Self.adapter.name))

        // An adapter is plugged in, or unplugged, at 2.5 s, and the path changes. The source's own slot is at 5 s.
        clock.advance(to: 2.5)
        stand.set(comes ? withAdapter : Self.interfaces)
        stand.pathChanged()
        await clock.waitForSleepers(until: [3])
        clock.advance(to: 3)
        guard case let .sampled(sample)? = await run.next(1).first else {
            Issue.record("No read at 3 s")
            await run.stop()
            return
        }
        #expect(sample.time == clock.date(3))
        #expect(sample.readings[adapterReceived] == (comes ? .known(300) : nil))
        await run.stop()
    }

    @Test func `an address that changes on an interface that stays is in the facts within the second`() async {
        let stand = StandInNetworkReaders(Self.interfaces)
        stand.set(addresses: Self.addresses("192.0.2.10"))
        let run = await Self.started(stand)
        let clock = run.clock
        await Self.until(run.sampler, hasAddress: "192.0.2.10")
        let before = await run.sampler.factAskCount

        // No read sees an address: only the facts do, and the path's change asks for them.
        clock.advance(to: 2.5)
        stand.set(addresses: Self.addresses("192.0.2.20"))
        stand.pathChanged()
        await clock.waitForSleepers(until: [3])
        // The facts read began in the pass the change woke the sampler for, at 2.5 s.
        let asked = await run.sampler.factAskCount
        #expect(asked == before + 1)
        if asked == before + 1 {
            await Self.until(run.sampler, hasAddress: "192.0.2.20")
            #expect(clock.now.offset == .milliseconds(2500))
        }
        await run.stop()
    }

    /// Returns once the facts the sampler keeps give en0 this address, or when the test is cancelled.
    static func until(_ sampler: VitalsSampler<ManualClock>, hasAddress address: String) async {
        while !Task.isCancelled {
            if case let .known(facts) = await sampler.facts(NetworkFacts.self),
               facts.interfaces.first(where: { $0.name == en0 })?.ipv4Addresses == [NetworkAddress(address)]
            {
                return
            }
            await Task.yield()
        }
    }

    @Test func `a storm of path changes is read once a second, and wakes the sampler at most once a second`() async {
        let stand = StandInNetworkReaders(Self.interfaces)
        var run = await Self.started(stand)
        let clock = run.clock
        let before = await StormCounts.now(run)
        let factsBefore = await run.sampler.factAskCount

        // Ten thousand changes in every second, from four threads, as a flapping link might give.
        for second in 1 ... 10 {
            await withTaskGroup(of: Void.self) { group in
                for _ in 0 ..< 4 {
                    group.addTask {
                        for _ in 0 ..< 2500 {
                            stand.pathChanged()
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
            // The pass began a facts read in a task of its own. The second ends once it is answered, so that none is
            // late and the count is exact: what a late one costs is `VitalsSamplerLateAnswerTests`' to show.
            await VitalsSamplerFactsTests.untilAnswered(run.sampler, of: Self.source)
        }
        let counts = await StormCounts.now(run).since(before)
        #expect(counts.takes == StormCounts.takes(seconds: 10))
        #expect(counts.arrivals <= StormCounts.arrivalBound)
        #expect(counts.passes <= counts.passBound(seconds: 10, factsInTime: true))
        // The facts are read at most once a second too.
        #expect(await run.sampler.factAskCount - factsBefore <= 10)
        await run.stop()
    }

    @Test func `path watchers made and let go are gone, since their monitors' handlers do not hold them`() {
        // Each starts the system's path monitor, which a watcher cancels when it goes.
        var released: [() -> Bool] = []
        for _ in 0 ..< 20 {
            let watcher = NetworkPathWatcher()
            weak let gone = watcher
            released.append { gone == nil }
        }
        #expect(released.allSatisfy { $0() })
    }

    /// Stands for what a source's readers hold: in the app, the path watcher, whose monitor is cancelled when it goes.
    /// It says so when it goes.
    final class Held: Sendable {
        private let gone: AsyncStream<Void>.Continuation

        init(sayingGoneTo gone: AsyncStream<Void>.Continuation) {
            self.gone = gone
        }

        deinit {
            gone.yield()
        }
    }

    @Test func `network sources made and dropped many times let go of their readers, and so of their path watchers`(
    ) async {
        let (departures, gone) = AsyncStream<Void>.makeStream()
        for _ in 0 ..< 100 {
            let held = Held(sayingGoneTo: gone)
            var readers = StandInNetworkReaders(Self.interfaces).readers
            readers.connectEvents = { [held] _ in _ = held }
            let network = NetworkSource(readers: readers)
            await network.connect(SourceRequests(of: Self.source, on: SourceRequestLine()))
        }
        // A source goes when the last task that used it lets go, and what its readers held with it.
        var released = 0
        for await _ in departures {
            released += 1
            if released == 100 {
                break
            }
        }
        #expect(released == 100)
    }
}
