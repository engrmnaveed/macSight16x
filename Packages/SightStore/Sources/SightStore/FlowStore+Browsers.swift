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
    /// From then on a far end of theirs is refused, until the next call, which gives the whole list again: the store
    /// does not remember it when the app quits, and takes no run and no batch after a start until it is given. Safe to
    /// run again. An agent's session is that agent's activity, a browser it runs included, and is not touched.
    ///
    /// What is cleared cannot be brought back, so the list must be right.
    @discardableResult
    func scrubFarEnds(of browsers: BrowserList) async throws(FlowSinkError) -> FlowScrubResult {
        var cleared = try await clear("scrub the browsers", naming: browsers) { try $0.run($1) }
        if let programs = try await clearPrograms() {
            cleared.connections += programs.connections
            cleared.isAnything = cleared.isAnything || programs.isAnything
        }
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
}

extension FlowStore {
    /// What one transaction cleared.
    struct Cleared {
        var connections = 0

        /// Whether it changed anything: a connection, or a contact or a roll-up whose connections are gone.
        var isAnything = false
    }

    /// Looks for connections of a listed browser's programs that still have their far ends, whoever they are stored
    /// for, and clears them. The search is made while the writer is free, and where it finds nothing, nothing is
    /// written and `nil` is returned. Where it finds something, one transaction looks again and clears all there is.
    func clearPrograms() async throws(FlowSinkError) -> Cleared? {
        guard let browsers = memory.withLock({ $0.browsers }) else { return nil }
        let isThere = try await look("look for browsers' programs") { connection in
            try !FlowBrowserPrograms.processes(of: browsers, in: connection).isEmpty
        }
        guard isThere else { return nil }
        return try await clear("clear browsers' programs") { try $0.runPrograms($1) }
    }

    /// Does some clearing by the list in one transaction, after naming a new list if there is one.
    private func clear(
        _ job: StaticString,
        naming named: BrowserList? = nil,
        _ work: @escaping @Sendable (inout FlowScrub, BrowserList) throws -> Int
    ) async throws(FlowSinkError) -> Cleared {
        try await transaction(job) { [self] connection in
            // Before the work, so that the list holds even if the work then fails and must be asked for again.
            let browsers = memory.withLock { memory in
                memory.browsers = named ?? memory.browsers
                return memory.browsers
            }
            guard let browsers else { return Cleared() }
            var scrub = try FlowScrub(connection, classifier: classifier)
            let connections = try work(&scrub, browsers)
            if scrub.hasCleared {
                database.debt.withLock { $0.owe(.cleared) }
            }
            return Cleared(connections: connections, isAnything: scrub.hasCleared)
        }
    }
}
