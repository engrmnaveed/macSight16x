// SPDX-License-Identifier: Apache-2.0

import GRDB
import SightActorsSessions
import SightFlows
import Synchronization

/// The crash writer can name the compiled registry digest without importing the sessions package.
package typealias StoreDigests = CompiledDigests

/// Not keeping where the browsers connected (store.md §15.8).
public extension FlowStore {
    /// Names every browser whose far ends are not kept, and clears what was stored of where each connected: every
    /// connection of the apps and programs in the list's places is left with its times and its counts, and its ends,
    /// its host and its first contact not kept (the owner's ruling on browsers, M2-07). Their contacts go, their
    /// roll-ups keep only their counts, a destination nothing else names goes, and what is stored for others reads as
    /// if the browsers had never been there, as far as the rows still stored can tell. A program there that somebody
    /// else signed keeps its places: nobody hides one by putting it into a browser. The same is done to the connections
    /// of a listed browser's programs that are stored for another actor, as macOS, and to those of an agent's session
    /// that is a browser's or may be one's by the program it was recognized by. If anything was cleared, the files are
    /// then rebuilt, so that they keep none of it either; the result says whether they were.
    ///
    /// From the call on, a far end of theirs is refused, and so is every read that can say where something connected,
    /// until this has succeeded (`FlowReadError.clearing`). It is not begun where the disk has too little room for it.
    /// Whoever calls it tries again until it succeeds, and waits longer each time.
    ///
    /// The next call gives the whole list again: the store does not remember it when the app quits, and takes no run
    /// and no batch, and gives no far end, after a start until it is given. Safe to run again. Any other session of an
    /// agent is that agent's activity, a browser it runs included, and is not touched.
    ///
    /// What is cleared cannot be brought back, so the list must be right.
    @discardableResult
    func scrubFarEnds(of browsers: BrowserList) async throws(FlowSinkError) -> FlowScrubResult {
        // Before the work, so that both hold though the work may fail and must be asked for again.
        let turn = database.farEnds.withLock { gate in
            gate.memory.browsers = browsers.canRecord ? browsers : nil
            return gate.close(for: .list)
        }
        guard browsers.canRecord else { throw .browsersNotNamed }
        return try await clearByTheList(turn)
    }

    /// Why nothing that says where anything connected can be read now, or `nil` when it can.
    nonisolated var clearing: FlowClearing? {
        database.farEnds.withLock(\.clearing)
    }

    /// How many connections were stored without where they went, or had it cleared again, since the store was made,
    /// because the row that a later clearing would find them by does not have the program that their answer named. For
    /// those of agents' and bots' sessions that is the session's row: its first program is another copy, from before
    /// Sight was last off, or its place was let go of by its age, or this version cannot read the row. For any other it
    /// is the row of their process, which ran another program before. The connections themselves and their counts are
    /// stored. Neither the session nor the program need be a browser's, so a screen that says why a place is missing
    /// cannot tell it from those alone.
    nonisolated var farEndsLeftOut: Int {
        database.farEnds.withLock(\.memory.farEndsLeftOut)
    }
}

extension FlowStore {
    /// What some transactions cleared.
    struct Cleared {
        var connections = 0

        /// Whether they changed anything: a connection, or a contact or a roll-up whose connections are gone.
        var isAnything = false

        mutating func add(_ other: Cleared) {
            connections += other.connections
            isAnything = isAnything || other.isAnything
        }
    }

    /// What a list has cleared that is stored for others than the apps and programs it holds. Each is looked for while
    /// the writer is free, and cleared in a transaction of its own: no actor has some of both.
    private enum Sought: CaseIterable {
        /// Connections of a listed browser's programs, for macOS or an app.
        case programs
        /// What is stored of where agents' sessions connected that are a browser's or may be one's.
        case sessions

        var job: StaticString {
            switch self {
            case .programs: "clear browsers' programs"
            case .sessions: "clear browsers' sessions"
            }
        }

        func isAnyLeft(by browsers: BrowserList, in connection: Database) throws -> Bool {
            switch self {
            case .programs: try !FlowBrowserPrograms.processes(of: browsers, in: connection).isEmpty
            case .sessions: try FlowBrowserSessions.areAnyLeft(of: browsers, in: connection)
            }
        }

        func clear(_ scrub: inout FlowScrub, _ browsers: BrowserList) throws -> Int {
            switch self {
            case .programs: try scrub.runPrograms(browsers)
            case .sessions: try scrub.runSessions(browsers)
            }
        }
    }

    /// Clears all that the list which was named last has cleared, for a closing of the gate, and rebuilds the files if
    /// that was anything.
    func clearByTheList(_ turn: FarEndGate.Turn) async throws(FlowSinkError) -> FlowScrubResult {
        var cleared = try await clear(turn, "scrub the browsers") { try $0.run($1) }
        for sought in Sought.allCases {
            guard try await isAnyLeft(sought, turn) else { continue }
            try await cleared.add(clear(turn, sought.job) { try sought.clear(&$0, $1) })
        }
        // A read need not wait for the files: what it reads is in the tables.
        database.farEnds.withLock { $0.cleared(turn) }
        if cleared.isAnything {
            let outcome = await compact()
            // One that a revision had asked for may have come first, and cleared what this scrub left too.
            return FlowScrubResult(
                connections: cleared.connections,
                compaction: outcome == .notOwed ? .done : outcome
            )
        }
        await database.emptyLog()
        return FlowScrubResult(connections: cleared.connections, compaction: compaction)
    }

    /// Looks for connections of a listed browser's programs that still have their far ends, whoever they are stored
    /// for, and for sessions that say where they connected and may not, and clears both. Where it finds none, nothing
    /// is written and `nil` is returned. Where it finds some, no far end is read any more until each kind that was
    /// found is looked for again and cleared, in one transaction of those the caller has left.
    ///
    /// While the list that was named last is still to be cleared by, it does nothing: that clears these too.
    func clearPrograms(within transactions: inout Int) async throws(FlowSinkError) -> Cleared? {
        guard database.farEnds.withLock({ !$0.isListOwed && $0.hold == nil }) else { return nil }
        // Beside the daily work, a record that is to be kept asks for this too.
        let before = database.farEnds.withLock { $0.turn(of: .programs) }
        var cleared = Cleared()
        var turn: FarEndGate.Turn?
        for sought in Sought.allCases {
            guard try await isAnyLeft(sought, turn) else { continue }
            let closed = turn ?? database.farEnds.withLock { $0.close(for: .programs) }
            turn = closed
            try await cleared.add(clear(closed, sought.job) { try sought.clear(&$0, $1) })
            transactions -= 1
        }
        guard let turn else {
            if let before {
                database.farEnds.withLock { $0.cleared(before) }
            }
            return nil
        }
        database.farEnds.withLock { $0.cleared(turn) }
        return cleared
    }

    /// Whether `clearPrograms(within:)` would find anything now. It writes nothing, and the writer is free meanwhile.
    func isAnythingFound() async throws(FlowSinkError) -> Bool {
        guard let browsers = database.farEnds.withLock(\.memory.browsers) else { return true }
        return try await look("look for what a browser left") { connection in
            try Sought.allCases.contains { try $0.isAnyLeft(by: browsers, in: connection) }
        }
    }

    /// Whether there is any of what is sought. The search is made while the writer is free. When it fails after the
    /// gate was closed, the gate says so, and the log gives up what was cleared before it.
    private func isAnyLeft(_ sought: Sought, _ turn: FarEndGate.Turn?) async throws(FlowSinkError) -> Bool {
        guard let browsers = database.farEnds.withLock(\.memory.browsers) else { return false }
        do {
            return try await look("look for what a browser left", recording: turn?.isList == true) { connection in
                try sought.isAnyLeft(by: browsers, in: connection)
            }
        } catch {
            if let turn {
                database.farEnds.withLock { $0.failed(turn, .databaseFailed) }
                await database.emptyLog()
            }
            throw error
        }
    }

    /// Does some clearing by the list in one transaction, for a closing of the gate. When it fails, the gate says why,
    /// and the log gives back the room it took.
    private func clear(
        _ turn: FarEndGate.Turn,
        _ job: StaticString,
        _ work: @escaping @Sendable (inout FlowScrub, BrowserList) throws -> Int
    ) async throws(FlowSinkError) -> Cleared {
        do {
            return try await transaction(job, recording: turn.isList, failing: { [self] error in
                database.farEnds.withLock { $0.failed(turn, FlowClearingFailure(error)) }
            }, { [self] connection in
                guard let browsers = database.farEnds.withLock(\.memory.browsers) else { return Cleared() }
                var scrub = try FlowScrub(connection, classifier: classifier, room: room)
                let connections = try work(&scrub, browsers)
                if scrub.hasCleared {
                    database.debt.withLock { $0.owe(.cleared) }
                }
                return Cleared(connections: connections, isAnything: scrub.hasCleared)
            })
        } catch {
            await database.emptyLog()
            throw error
        }
    }
}
