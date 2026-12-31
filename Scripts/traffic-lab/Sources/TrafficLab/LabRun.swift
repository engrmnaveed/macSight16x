// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightActorsSessions
import SightSampling

/// One run of the lab: the server, Sight's chain and the stand-ins, started in the order in which a person would meet
/// them (Sight runs, then an agent starts), and ended whatever comes of it.
///
/// Every wait is for the thing itself. The one time limit says that something hangs, and never how fast it has to be.
final class LabRun {
    /// When a wait is given up.
    static let hangs = Duration.seconds(120)

    let clock = LabClock()
    let server: LabServer
    let chain: LabChain
    let stage: LabStage
    var ledger: LabLedger

    /// How long it took from each agent's start until Sight knew of its session, in the order they started. Until then
    /// nothing is said to be the agent's, and only a look sees its children. The first agent starts alone; the later
    /// ones have dozens of the lab's other processes beside them, whose signatures are checked in the same queue.
    private(set) var untilKnown: [Duration] = []

    private let folder: LabFolder

    /// Starts everything, and comes back once every session is known and two more looks have passed: whoever is on the
    /// stage has been seen in its place by then.
    static func start(
        program: String,
        interval: Duration,
        cast: LabStage.Cast = .everyone
    ) async throws -> LabRun {
        let folder = try LabFolder(program: program)
        do {
            return try await LabRun(folder: folder, interval: interval, cast: cast)
        } catch {
            folder.remove()
            throw error
        }
    }

    private init(folder: LabFolder, interval: Duration, cast: LabStage.Cast) async throws {
        self.folder = folder
        server = try LabServer(for: LabOwner.allCases, clock: clock)
        let owners = Dictionary(uniqueKeysWithValues: server.ports.map { ($0.value, $0.key) })
        do {
            chain = try await LabChain.start(
                clock: clock, folder: folder, owners: owners, isWatched: interval <= .seconds(1)
            )
        } catch {
            server.stop()
            throw error
        }
        do {
            stage = try LabStage(folder: folder, clock: clock, processes: chain.processes)
        } catch {
            await chain.stop()
            server.stop()
            throw error
        }
        ledger = LabLedger(sessions: [:], browser: nil, interval: interval)
        do {
            try await startStage(cast)
            try await waitForLooks(2)
        } catch {
            await end()
            throw error
        }
        ledger = LabLedger(sessions: stage.sessions, browser: stage.browser, interval: interval)
        // What was seen until now belongs to nobody's plan, and the first look is not late after nothing.
        _ = chain.reads.takeLooks()
        _ = await chain.sink.takeGaps()
    }

    /// Ends everything, the stand-ins first, so that nothing connects to a server that is gone.
    func end() async {
        stage.stop()
        await chain.stop()
        server.stop()
        folder.remove()
    }

    // MARK: - Waiting

    /// Waits until so many more looks have completed.
    func waitForLooks(_ count: Int) async throws {
        let wanted = await chain.provider.looksCompleted + count
        let hasCome = try await wait(atMost: Self.hangs) { await self.chain.provider.looksCompleted >= wanted }
        guard hasCome else { throw LabFailure.sightDidNot("look") }
    }

    /// Waits until something is so, asking every few milliseconds, and says whether it was before a limit.
    func wait(atMost limit: Duration, until isSo: () async -> Bool) async throws -> Bool {
        let end = clock.now + limit
        while await !isSo() {
            guard clock.now < end else { return false }
            try await Task.sleep(for: .milliseconds(20))
        }
        return true
    }

    /// When each session came to be known, once there are so many; those there are when it is given up as a hang.
    private static func watch(_ chain: LabChain, untilThereAre count: Int) async -> [SessionRoot: Duration] {
        let end = chain.clock.now + hangs
        var known: [SessionRoot: Duration] = [:]
        while known.count < count, chain.clock.now < end, !Task.isCancelled {
            for session in await chain.sessions.snapshot().sessions where known[session.root] == nil {
                known[session.root] = chain.clock.now
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return known
    }

    /// Starts the stand-ins, and comes back once the session of every agent among them is known.
    private func startStage(_ cast: LabStage.Cast) async throws {
        let watching = Task { [chain] in await Self.watch(chain, untilThereAre: cast.agents) }
        do {
            try await stage.start(cast)
        } catch {
            watching.cancel()
            throw error
        }
        let known = await watching.value
        untilKnown = try stage.started.sorted { $0.value < $1.value }.map { session, started in
            guard let moment = known[session] else {
                throw LabFailure.sightDidNot("come to know the session of every agent that was started")
            }
            return moment - started
        }
    }

    // MARK: - Work

    /// Has the stage make what is planned, each at its time counted from a moment of the clock.
    func order(_ orders: [PlannedOrder], from begin: Duration) {
        ledger.take(planned: orders.flatMap(\.connections))
        for order in orders {
            stage.order(order, in: begin + order.due - clock.now, from: server)
        }
    }

    /// Waits until all that was planned is over and Sight has had the time to tell of it. It is called once the last
    /// one is due. A late answer cannot undo a timeout while the last looks run.
    @discardableResult
    func waitForTheLast(of planned: Int) async throws -> [String] {
        var timeouts: [String] = []
        // One that was not made is counted and no reason to wait for ever.
        let answered = try await wait(atMost: .seconds(40)) { self.server.answered >= planned }
        if !answered {
            timeouts.append("Timed out waiting for the server to answer all \(planned) connections.")
        }
        try await waitForLooks(3)
        // The pipeline writes every fifteen seconds. What has no end by then is found by the ledger.
        let ended = try await wait(atMost: .seconds(40)) { await self.chain.sink.open == 0 }
        if !ended {
            timeouts.append("Timed out waiting for the last open records to end.")
        }
        return timeouts
    }

    /// Stops the pipeline, which hands over what it still holds, and compares everything.
    func settleAll() async {
        await chain.pipeline.stop(rebuilding: false)
        await settle(before: .seconds(1_000_000))
    }

    /// Hands the ledger all there is, and compares what ended before a time.
    func settle(before time: Duration) async {
        ledger.take(served: server.takeServed())
        ledger.take(looks: chain.reads.takeLooks())
        await ledger.take(gaps: chain.sink.takeGaps())
        await ledger.take(sightings: chain.sink.takeSightings(before: time))
        await ledger.take(refused: chain.sink.refused)
        ledger.settle(before: time)
    }
}
