// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Keeps the day of who runs and who connected for every page that says so (`AgentsReader`). How the day is told, each
/// thing once, is `DayKeeping`'s.
///
/// **The order of a read** is written once, here: the day is told whole, then the session engine is asked who goes on
/// (`RunningSessions`), and the reading is made of the two with nothing in between that waits.
///
/// **One day for several pages.** They ask one after another (`DayTurns`), and each goes on from where the one before
/// it left the day. One that is dropped leaves what was told until then to the next.
///
/// **When the day begins again** while a read is out, nothing of the day before is given: the read begins again too.
actor ActorsKeeper: DayKeeping {
    let source: DaySource
    private let running: RunningSessions

    // The day, as `DayKeeping` has it told.
    var day: Int
    var standing: DayStanding?
    private(set) var ledger: ActorsLedger?
    private(set) var sessions = DaySessions.notRead
    private var coverage: DayCoverage

    private(set) var turns = DayTurns()
    private var edition: BrowserSessions.Edition

    init(source: DaySource, running: RunningSessions) {
        self.source = source.separateCursor
        edition = source.browsers.edition
        day = edition.day
        self.running = running
        coverage = source.coverage
    }

    /// Everything the pages that list who runs read at a moment, or `nil` when there is nothing to give: the read was
    /// told to stop, or its source gave what it was not asked for.
    func reading(at moment: Date) async -> AgentsReading? {
        guard let now = await now(at: moment) else { return nil }
        var answer = AgentsReading(
            ledger: now.ledger,
            connectionsCountedSince: now.countedSince,
            connections: now.connections,
            closed: now.closed,
            sessions: now.goingOn,
            // With no session read there is no bot to miss, and it is not known whether one would be recognized.
            recognizesBots: now.sessions.recognizesBots ?? true,
            notices: now.sessions.recognizesNone ? [.registryRefused] : [.listedOnly]
        )
        answer.edition = now.edition
        return answer
    }

    /// Everything the page of one session reads at a moment, or `nil` as well when that session does not go on then.
    func reading(of session: SessionID, at moment: Date) async -> AgentSessionReading? {
        guard let now = await now(at: moment), case let .known(listed) = now.goingOn.sessions,
              let ongoing = listed.first(where: { $0.subject.session == session })
        else { return nil }
        var answer = AgentSessionReading(
            inputs: now.ledger.inputs(of: ongoing.subject),
            dayStart: now.ledger.dayStart,
            hasUnreadable: now.ledger.hasUnreadable,
            connectionsCountedSince: now.countedSince,
            connections: now.connections,
            closed: now.closed,
            session: ongoing,
            // Nothing tells of either yet.
            commands: .notWatched,
            files: .notWatched,
            unkeptPlaces: now.sessions.unkeptPlaces(of: session)
        )
        answer.edition = now.edition
        return answer
    }

    /// The day begins again: all that was kept of the one before goes at once.
    func discardOldDay() {
        guard !edition.isCurrent else { return }
        edition = source.browsers.edition
        begin(edition.day)
        turns.forget()
    }

    // MARK: - The day

    func open(_ book: LedgerBook) {
        letGo()
        ledger = ActorsLedger(dayStart: book.start, treatedAsBrowsers: edition.ids)
    }

    func apply(_ told: DayTelling) {
        sessions = told.sessions
        coverage = told.coverage
        ledger?.hasUnreadable = told.unreadable > 0
        ledger?.apply(told.inputs.inputs)
    }

    func letGo() {
        ledger = nil
        sessions = .notRead
        coverage = source.coverage
    }

    // MARK: - A read

    /// The day and who goes on, of one moment.
    private struct Now {
        let edition: BrowserSessions.Edition
        let ledger: ActorsLedger
        let sessions: DaySessions
        let coverage: DayCoverage
        let closed: PastClosed?
        let goingOn: SessionsGoingOn

        /// What the day's sources can know of its connections.
        var connections: AgentSessionReading.Connections {
            coverage.best.map { .seen($0, areDecided: coverage.decides) } ?? .notWatched
        }

        /// Since when each connection was told of and counted. No source of a stored day says it yet, so nobody is
        /// said to be working or idle.
        var countedSince: Observed<Date> {
            .unknown(coverage.canKnow(.bytes) ? .notReported : .notCovered)
        }
    }

    private func now(at moment: Date) async -> Now? {
        discardOldDay()
        let start = edition
        let answer = await inTurn(at: moment)
        // A direct reader has no feed to ask again when its own telling starts a new day.
        guard !Task.isCancelled, !start.isCurrent else { return answer }
        discardOldDay()
        guard edition.day == start.day + 1, !edition.ids.isEmpty else { return nil }
        return await inTurn(at: moment)
    }

    private func inTurn(at moment: Date) async -> Now? {
        let ask = turns.ask()
        let day = day
        return await withTaskCancellationHandler {
            if !turns.take(ask) {
                await withCheckedContinuation { turns.wait(ask, until: $0) }
            }
            defer { turns.leave(ask) }
            guard day == self.day, !Task.isCancelled else { return nil }
            let now = await told(at: moment)
            return day == self.day && !Task.isCancelled ? now : nil
        } onCancel: {
            Task { await self.leave(ask) }
        }
    }

    private func leave(_ ask: Int) {
        turns.leave(ask)
    }

    /// Has the day told, and then asks who goes on.
    private func told(at moment: Date) async -> Now? {
        guard let standing = await catchUp(at: moment) else { return nil }
        let goingOn = await running.now(in: sessions)
        guard standing.edition.isCurrent, let ledger else { return nil }
        return Now(
            edition: standing.edition,
            ledger: ledger.withProcesses(readThrough: goingOn.observedThrough),
            sessions: sessions,
            coverage: coverage,
            closed: standing.closed,
            goingOn: goingOn
        )
    }
}
