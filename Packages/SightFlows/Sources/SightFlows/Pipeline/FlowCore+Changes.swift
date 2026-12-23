// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// What the app or the person changes while the pipeline runs: the browsers, the agents, an erase, and quitting.
extension FlowCore {
    // MARK: - The browsers

    /// Takes a new list of browsers. Every connection decided from now on is decided by it. What was handed over by the
    /// list before is put right, in the store and then in memory, before anything more is written.
    mutating func use(_ browsers: BrowserList) {
        guard browsers != self.browsers else { return }
        self.browsers = browsers
        owesScrub = true
    }

    /// The store has cleared what it had of these browsers, and refuses a later record that still carries it: what
    /// waits to be written is held to the same list, before the next batch.
    ///
    /// It is done by the list the store was given, and only once it has cleared. Another may be in use by now, or the
    /// clearing may have failed and the list be changed back: what is remembered of a row must be what the row says.
    ///
    /// The queue is walked in order, so that each change is held to what its row will say by then. A connection of a
    /// listed app is cleared by the store's own keys; one whose program is a listed browser's under another actor, as
    /// macOS, is cleared here while nothing of it is stored yet, and stays as it was once its first record is stored.
    mutating func cleared(_ list: BrowserList) {
        let keys = list.actorKeys
        var cleared: Set<ConnectionID> = []
        let isKept = { BrowserRule.decision(for: BrowserEvidence($0), in: list).isKept }
        queue.rewrite { item in
            guard case let .change(change, actor) = item, let connection = item.connection else { return item }
            if let actor, keys.contains(actor) {
                cleared.insert(connection)
            }
            switch change {
            case let .opened(opening) where !isKept(opening.attribution):
                cleared.insert(connection)
                return opening.farEndNotKept().map { .change(.opened($0), actor: actor) } ?? item
            case let .updated(facts) where cleared.contains(connection):
                return .change(.updated(facts.farEndNotKept()), actor: actor)
            case let .revised(revision) where cleared.contains(connection) || !isKept(revision.attribution):
                cleared.insert(connection)
                return revision.farEndNotKept().map { .change(.revised($0), actor: actor) } ?? item
            case .opened, .updated, .revised, .endedInsideGap:
                return item
            }
        }
        open.forgetFarEnds { cleared.contains($0) || keys.contains($1.actor) }
    }

    // MARK: - The agents

    /// Takes the agents of a new registry. Connections and sessions handed over from now on are named by it.
    mutating func use(_ agents: FlowAgents) {
        joiner.agents = agents
    }

    // MARK: - Erasing

    /// The person erased everything: all that was held goes, and nothing from before `moment` is taken in again. Every
    /// provider is to be subscribed to again, under a new run.
    mutating func erase(at moment: FlowMoment) {
        for source in lanes.keys {
            lanes[source] = FlowLane(subscribed: moment.store)
        }
        sessions = SessionBook(source: sessions.source)
        sessions.floor = moment.store
        waiting = FlowWaiting()
        open = FlowOpenMap()
        asks.clear()
        queue.clear()
        tail.clear()
        effects = []
        nextEffect = 0
        exitChecks = []
        leftovers = FlowLeftovers.none
        // The store is told the browsers again: whatever the erase did with its files, it must know them.
        owesScrub = true
        retryAt = nil
        isCommitDue = false
        isSeekingRefused = false
        committedMinute = nil
    }

    // MARK: - Quitting

    /// Sight is quitting: every connection that is held is handed over with what is known of it, and all that waits is
    /// written. The runs get no end: a quit reads like a crash, and the next start ends what this one leaves.
    mutating func quit(at moment: FlowMoment) {
        isQuitting = true
        tail.clear()
        while let oldest = waiting.oldest {
            write(oldest.facts.connection, unsettledFor: .quitting, at: moment)
        }
        applyEffects(at: moment)
        isCommitDue = true
        retryAt = nil
    }
}

private extension FlowOpening {
    /// The same opening with its far end not kept.
    func farEndNotKept() -> FlowOpening? {
        let facts = facts.farEndNotKept()
        return try? FlowOpening(run: run, facts: facts, attribution: attribution, destination: facts.destination)
    }
}

private extension FlowRevision {
    /// The same revision that does not keep the far end.
    func farEndNotKept() -> FlowRevision? {
        try? FlowRevision(connection: connection, attribution: attribution, keepsFarEnd: false)
    }
}
