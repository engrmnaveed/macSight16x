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

    /// The longest it took from an agent's start until Sight knew of its session. Until then nothing is said to be the
    /// agent's, and its short children are seen by chance.
    private(set) var longestUntilKnown = Duration.zero

    private let folder: LabFolder

    /// Starts everything, and comes back once every session is known and two more looks have passed: whoever is on the
    /// stage has been seen in its place by then.
    static func start(program: String, interval: Duration) async throws -> LabRun {
        let folder = try LabFolder(program: program)
        do {
            return try await LabRun(folder: folder, interval: interval)
        } catch {
            folder.remove()
            throw error
        }
    }

    private init(folder: LabFolder, interval: Duration) async throws {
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
        stage = LabStage(folder: folder, clock: clock, processes: chain.processes)
        ledger = LabLedger(sessions: [:], browser: nil, interval: interval)
        do {
            try await stage.start()
            try await waitUntilKnown()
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
        try await wait("a look") { await self.chain.provider.looksCompleted >= wanted }
    }

    /// Waits until something is so, asking every few milliseconds, or gives it up as a hang.
    func wait(
        _ what: String,
        atMost limit: Duration = LabRun.hangs,
        until isSo: () async -> Bool
    ) async throws {
        let end = clock.now + limit
        while await !isSo() {
            guard clock.now < end else { throw LabFailure.notInTime(what) }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    /// Waits until every session on the stage is known, and notes how long that took.
    private func waitUntilKnown() async throws {
        var left = stage.started
        try await wait("the sessions") {
            let known = await Set(chain.sessions.snapshot().sessions.map(\.root))
            for (session, started) in left where known.contains(session) {
                longestUntilKnown = max(longestUntilKnown, clock.now - started)
                left[session] = nil
            }
            return left.isEmpty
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
