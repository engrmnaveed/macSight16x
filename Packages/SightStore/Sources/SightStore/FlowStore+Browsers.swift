// SPDX-License-Identifier: Apache-2.0

import GRDB
import SightFlows
import Synchronization

/// Not keeping where the browsers connected (store.md §15.8).
public extension FlowStore {
    /// Names every browser whose far ends are not kept, and clears what was stored of where each connected: every
    /// connection of the apps and programs the list holds is left with its times and its counts, and its ends, its
    /// host and its first contact not kept (the owner's ruling on browsers, M2-07). Their contacts go, their roll-ups
    /// keep only their counts, a destination nothing else names goes, and what is stored for others reads as if the
    /// browsers had never been there, as far as the rows still stored can tell. The same is done to the connections of
    /// a listed browser's programs that are stored for another actor, as macOS. If anything was cleared, the files are
    /// then rebuilt, so that they keep none of it either; the result says whether they were.
    ///
    /// From the call on, a far end of theirs is refused, and so is every read that can say where something connected,
    /// until this has succeeded (`FlowReadError.clearing`). It is not begun where the disk has too little room for it.
    /// Whoever calls it tries again until it succeeds, and waits longer each time.
    ///
    /// The next call gives the whole list again: the store does not remember it when the app quits, and takes no run
    /// and no batch, and gives no far end, after a start until it is given. Safe to run again. An agent's session is
    /// that agent's activity, a browser it runs included, and is not touched.
    ///
    /// What is cleared cannot be brought back, so the list must be right.
    @discardableResult
    func scrubFarEnds(of browsers: BrowserList) async throws(FlowSinkError) -> FlowScrubResult {
        // Before the work, so that both hold though the work may fail and must be asked for again.
        let turn = farEnds.withLock { $0.close(for: .list) }
        memory.withLock { $0.browsers = browsers }
        var cleared = try await clear(turn, "scrub the browsers") { try $0.run($1) }
        if try await hasPrograms(turn) {
            let programs = try await clear(turn, "clear browsers' programs") { try $0.runPrograms($1) }
            cleared.connections += programs.connections
            cleared.isAnything = cleared.isAnything || programs.isAnything
        }
        // A read need not wait for the files: what it reads is in the tables.
        farEnds.withLock { $0.cleared(turn) }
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

    /// Why nothing that says where anything connected can be read now, or `nil` when it can.
    nonisolated var clearing: FlowClearing? {
        farEnds.withLock(\.clearing)
    }

    /// How many connections of agents' and bots' sessions were stored without where they went, or had it cleared again,
    /// since the store was made, because the session's row does not have the program that their answer named: the row's
    /// first program is another copy, from before Sight was last off, or its place was let go of by its age, or this
    /// version cannot read the row. The connections themselves and their counts are stored. Such a session need not be
    /// a browser's, so a screen that says why a place is missing cannot tell it from the session alone.
    nonisolated var farEndsLeftOut: Int {
        memory.withLock(\.farEndsLeftOut)
    }
}

extension FlowStore {
    /// What one transaction cleared.
    struct Cleared {
        var connections = 0

        /// Whether it changed anything: a connection, or a contact or a roll-up whose connections are gone.
        var isAnything = false
    }

    /// Looks for connections of a listed browser's programs that still have their far ends, whoever they are stored
    /// for, and clears them. Where it finds none, nothing is written and `nil` is returned. Where it finds some, no far
    /// end is read any more until one transaction has looked again and cleared all there is.
    ///
    /// While the list that was named last is still to be cleared by, it does nothing: that clears these too.
    func clearPrograms() async throws(FlowSinkError) -> Cleared? {
        guard farEnds.withLock({ !$0.isListOwed }) else { return nil }
        guard try await hasPrograms() else {
            farEnds.withLock { $0.foundNoPrograms() }
            return nil
        }
        let turn = farEnds.withLock { $0.close(for: .programs) }
        let cleared = try await clear(turn, "clear browsers' programs") { try $0.runPrograms($1) }
        farEnds.withLock { $0.cleared(turn) }
        return cleared
    }

    /// Whether there are such connections. The search is made while the writer is free. When it fails inside a clearing
    /// by the list, for a closing of the gate, the gate says so, and the log gives up what the first part cleared.
    private func hasPrograms(_ turn: FarEndGate.Turn? = nil) async throws(FlowSinkError) -> Bool {
        guard let browsers = memory.withLock({ $0.browsers }) else { return false }
        do {
            return try await look("look for browsers' programs") { connection in
                try !FlowBrowserPrograms.processes(of: browsers, in: connection).isEmpty
            }
        } catch {
            if let turn {
                farEnds.withLock { $0.failed(turn, .databaseFailed) }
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
            return try await transaction(job, failing: { [self] error in
                farEnds.withLock { $0.failed(turn, FlowClearingFailure(error)) }
            }, { [self] connection in
                guard let browsers = memory.withLock({ $0.browsers }) else { return Cleared() }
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
