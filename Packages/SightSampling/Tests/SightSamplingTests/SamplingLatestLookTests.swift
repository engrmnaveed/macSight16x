// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightSampling
import Testing

/// The latest look in the connection capabilities (M2-00's seventh part): not known before the first look; the moment
/// of the latest look that completed without stopping at a cap, events or none; never moved by a round, a failed look
/// or a capped one; and never reported before that look's events are in every subscriber's buffer.
@Suite(.timeLimit(.minutes(1)))
struct SamplingLatestLookTests {
    static let tool = Fixture.key(40, started: 3)
    static let helper = Fixture.key(41, started: 4)

    /// A look's reads: these processes, in a list cut at its cap or not, each of the person's with no socket unless
    /// given.
    static func read(
        _ facts: [ProcessFacts],
        sockets: [ProcessKey: SocketsReading] = [:],
        listComplete: Bool = true
    ) -> LookRead {
        var all = sockets
        for process in facts where all[process.key] == nil {
            all[process.key] = .complete([])
        }
        return LookRead(
            processes: .success(ProcessScan(
                list: ProcessList(
                    processes: facts.map { ProcessReading(pid: $0.key.pid, facts: .success($0)) },
                    isComplete: listComplete
                ),
                baseline: ProcessBaseline(),
                readWhole: facts.count,
                unchanged: 0
            )),
            sockets: all,
            socketsRead: 0
        )
    }

    /// One look at `seconds` with these reads.
    static func look(_ driver: inout CoreDriver, at seconds: Double, _ read: LookRead) -> LookCompletion? {
        guard let plan = driver.core.beginLook(at: CoreDriver.elapsed(seconds)) else {
            Issue.record("The look at \(seconds) s was refused")
            return nil
        }
        let completion = driver.core.completeLook(plan, read: read, signatures: [:])
        driver.core.endLook(at: CoreDriver.elapsed(seconds) + .milliseconds(10))
        return completion
    }

    @Test func `the sampler's capabilities pair an interval with a latest look it can report, watched or not`() {
        var driver = CoreDriver()
        let watched = Attention(isWatched: true, focus: [])
        for step in 0 ..< 4 {
            let capabilities = driver.core.connectionCapabilities
            #expect(capabilities.interval != nil)
            #expect(capabilities.latestLook != .unknown(.notCovered))
            driver.core.setConnectionAttention(step.isMultiple(of: 2) ? watched : .background, at: .seconds(step * 5))
            driver.look(at: Double(step * 5), [Fixture.facts(Self.tool)])
        }
    }

    @Test func `before the first look the latest look is not known, and a quiet look still moves it`() {
        var driver = CoreDriver()
        #expect(driver.core.connectionCapabilities.latestLook == .unknown(.notReported))
        driver.look(at: 0, [Fixture.facts(Self.tool)])
        #expect(driver.core.connectionCapabilities.latestLook == .known(Fixture.at(0)))
        // A look that finds nothing new sends nothing: the latest look is how a reader knows it looked.
        let quiet = driver.look(at: 5, [Fixture.facts(Self.tool)])
        #expect(quiet?.outcome.connectionEvents.isEmpty == true)
        #expect(quiet?.outcome.processEvents.isEmpty == true)
        #expect(driver.core.connectionCapabilities.latestLook == .known(Fixture.at(5)))
    }

    @Test func `a look that stopped at a cap is the latest look, and one that failed is not`() {
        // A capped look turns not sighted every connection it could not read, and its gap starts at its own moment, so
        // a connection still sighted after it was seen then (the lead's ruling on the review, T3).
        var driver = CoreDriver()
        let tool = Fixture.facts(Self.tool)
        driver.look(at: 0, [tool])
        // The process list cut at its cap.
        _ = Self.look(&driver, at: 5, Self.read([tool], listComplete: false))
        #expect(driver.core.connectionCapabilities.latestLook == .known(Fixture.at(5)))
        // The sockets cut at theirs.
        _ = Self.look(&driver, at: 10, Self.read([tool], sockets: [Self.tool: .stoppedAtCap([])]))
        #expect(driver.core.connectionCapabilities.latestLook == .known(Fixture.at(10)))
        // The process list not read at all: no look completed.
        driver.failedLook(at: 15)
        #expect(driver.core.connectionCapabilities.latestLook == .known(Fixture.at(10)))
        driver.look(at: 20, [tool])
        #expect(driver.core.connectionCapabilities.latestLook == .known(Fixture.at(20)))
    }

    @Test func `a round of the fork watch never moves the latest look, though it sends events`() {
        var run = Run()
        let tool = Fixture.facts(Self.tool)
        run.look(0, Fixture.findings([tool]))
        let child = Fixture.facts(Self.helper, parent: Self.tool)
        let round = run.round(1, RoundFindings(
            children: [ProcessReading(pid: Self.helper.pid, facts: .success(child))],
            sockets: [Self.helper: .complete([Fixture.connected(1)])]
        ))
        #expect(round.processEvents.map(\.summary) == ["appeared 41"])
        #expect(round.connectionEvents.map(\.summary) == ["appeared 10"])
        #expect(run.state.latestMoment == Fixture.at(1))
        #expect(run.state.connectionCapabilities(interval: .seconds(5)).latestLook == .known(Fixture.at(0)))
        run.look(5, Fixture.findings([tool, child], sockets: [Self.helper: .complete([Fixture.connected(1)])]))
        #expect(run.state.connectionCapabilities(interval: .seconds(5)).latestLook == .known(Fixture.at(5)))
        #expect(run.violations.isEmpty)
    }

    @Test func `when the latest look is reported, its events are already in every subscriber's buffer`() {
        var driver = CoreDriver()
        driver.look(at: 0, [Fixture.facts(Self.tool)])
        var connections = ConnectionSubscriber(1, in: &driver)
        var processes = ProcessSubscriber(2, in: &driver)
        connections.take(from: &driver)
        processes.take(from: &driver)
        let completion = driver.look(
            at: 5,
            [Fixture.facts(Self.tool), Fixture.facts(Self.helper, parent: Self.tool)],
            sockets: [Self.helper: .complete([Fixture.connected(1)])]
        )
        #expect(driver.core.connectionCapabilities.latestLook == .known(Fixture.at(5)))
        // The look's connection events, then the event that says it completed.
        #expect(driver.core.pendingEvents(for: 1) == (completion?.outcome.connectionEvents.count ?? 0) + 1)
        #expect(driver.core.pendingEvents(for: 2) == completion?.outcome.processEvents.count)
        #expect(connections.take(from: &driver).map(\.summary) == ["appeared 10", "looked"])
        #expect(connections.latestLook == Fixture.at(5))
        #expect(processes.take(from: &driver).map(\.summary) == ["appeared 41"])
    }

    @Test func `while a look's reads are under way the provider reports the look before, then the look with its events`(
    ) async {
        let clock = SteppedClock(continuous: .seconds(100))
        let tree = TreeProcesses([Fixture.facts(Self.tool)])
        let reads = GatedReads()
        let provider = SamplingProvider(
            configuration: Fixture.configuration(),
            processes: tree,
            sockets: LimitedSockets([Self.helper: [Fixture.connected(1)]]),
            signing: NotedSigning(),
            queue: reads,
            clock: clock
        )
        #expect(await provider.latestLookAndPending([0, 1]).latestLook == .unknown(.notReported))
        let processStream: AsyncStream<ProcessEvent> = provider.events()
        var processEvents = processStream.makeAsyncIterator()
        await provider.switchOn()
        #expect(await processEvents.next() == .resynchronized)
        #expect(await processEvents.next()?.summary == "appeared 40")
        let connectionStream: AsyncStream<ConnectionEvent> = provider.events()
        var connectionEvents = connectionStream.makeAsyncIterator()
        #expect(await connectionEvents.next() == .lookedAt(Fixture.at(0)))
        #expect(await connectionEvents.next() == .resynchronized)
        #expect(await clock.waitForSleeper(at: .seconds(105)))
        // The next look's reads are held: the provider still reports the look before it.
        tree.set([Fixture.facts(Self.tool), Fixture.facts(Self.helper, parent: Self.tool)])
        reads.holdNext()
        clock.advance(to: .seconds(105))
        #expect(await eventually { reads.isHolding })
        let held = await provider.latestLookAndPending([0, 1])
        #expect(held.latestLook == .known(Fixture.at(0)))
        #expect(held.pending == [0, 0])
        reads.release()
        // Read in one turn of the provider: once the look's moment is reported, its events wait for both subscribers.
        // Polled as `eventually` polls, at most 500 times.
        var reported = held
        for _ in 0 ..< 500 where reported.latestLook != .known(Fixture.at(5)) {
            try? await Task.sleep(for: .milliseconds(10))
            reported = await provider.latestLookAndPending([0, 1])
        }
        #expect(reported.latestLook == .known(Fixture.at(5)))
        #expect(reported.pending == [1, 2])
        #expect(await processEvents.next()?.summary == "appeared 41")
        #expect(await connectionEvents.next()?.summary == "appeared 10")
        #expect(await connectionEvents.next() == .lookedAt(Fixture.at(5)))
        await provider.switchOff()
    }
}

extension SamplingProvider {
    /// The latest look the connection capabilities report, and how many events wait for each subscriber, read in one
    /// turn of the actor.
    func latestLookAndPending(_ subscribers: [UInt64]) -> (latestLook: Observed<Date>, pending: [Int]) {
        let capabilities: ProviderCapabilities = capabilities()
        return (capabilities.latestLook, subscribers.map { core.pendingEvents(for: $0) })
    }
}
