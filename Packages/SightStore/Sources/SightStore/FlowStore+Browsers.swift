// SPDX-License-Identifier: Apache-2.0

import SightFlows
import Synchronization

/// Not keeping where the browsers connected (store.md §15.8).
public extension FlowStore {
    /// Names every browser whose far ends are not kept, and clears what was stored of where each connected: every
    /// connection of the apps and programs the list holds is left with its times and its counts, and its ends, its
    /// host and its first contact not kept (the owner's ruling on browsers, M2-07). Their contacts go, their roll-ups
    /// keep only their counts, a destination nothing else names goes, and what is stored for others reads as if the
    /// browsers had never been there. If anything was cleared, the files are then rebuilt, so that they keep none of it
    /// either; the result says whether they were.
    ///
    /// From then on a far end of theirs is refused, until the next call, which gives the whole list again: the store
    /// does not remember it when the app quits, and takes no run and no batch after a start until it is given. Safe to
    /// run again. An agent's session is that agent's activity, a browser it runs included, and is not touched.
    @discardableResult
    func scrubFarEnds(of browsers: BrowserList) async throws(FlowSinkError) -> FlowScrubResult {
        let (connections, hasCleared) = try await transaction("scrub the browsers") { [self] connection in
            // Before the work, so that the list holds even if the scrub then fails and must be asked for again.
            memory.withLock { $0.browsers = browsers }
            var scrub = try FlowScrub(connection, classifier: classifier)
            let connections = try scrub.run(browsers)
            if scrub.hasCleared {
                database.debt.withLock { $0.owe(.cleared) }
            }
            return (connections, scrub.hasCleared)
        }
        if hasCleared {
            let outcome = await compact()
            // One that a revision had asked for may have come first, and cleared what this scrub left too.
            return FlowScrubResult(connections: connections, compaction: outcome == .notOwed ? .done : outcome)
        }
        await database.emptyLog()
        return FlowScrubResult(connections: connections, compaction: compaction)
    }
}
