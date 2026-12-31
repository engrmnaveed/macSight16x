// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// What the app or the person changes while the pipeline runs: the browsers, the agents, an erase, and quitting.
extension FlowCore {
    // MARK: - The browsers

    /// Takes a new list of browsers. Every connection decided from now on is decided by it. What was handed over by the
    /// list before is put right, in the store and then in memory, before anything more is written. The store is told at
    /// once, whatever failed before: from then on it gives none of these browsers' far ends either.
    mutating func use(_ browsers: BrowserList, again: Bool = false) {
        guard again || browsers != self.browsers else { return }
        joiner.browsers = browsers
        owesScrub = true
        scrubsFailed = 0
        retryAt = nil
    }

    /// The store has cleared what it had of these browsers, and refuses a first record that still has a far end of
    /// theirs: what waits to be written is held to the same list, before the next batch.
    ///
    /// It is done by the list the store was given, and only once it has cleared. Another may be in use by now, or the
    /// clearing may have failed and the list be changed back: what is remembered of a row as not kept must be not kept
    /// there, or its later records would be refused. The other way round does no harm. The store leaves out the far
    /// end of a later record whose row it has cleared, and so what it finds by its program under another actor, as
    /// macOS, need not be known here.
    ///
    /// The queue is walked in order, so that each change is held to what its row will say by then. Where only a
    /// revision that waits names the browser, the first record before it is cleared too.
    mutating func cleared(_ list: BrowserList) {
        var cleared: Set<ConnectionID> = []
        // A write that failed can leave the first record waiting ahead of the signature that rules it out.
        let listed = Set(queue.items.compactMap { item -> ConnectionID? in
            guard case let .signature(word) = item,
                  !list.keepsFarEnds(ofProgramAt: word.process.path, signing: word.process.signing) else { return nil }
            return word.connection
        })
        let isKept = { BrowserRule.decision(for: BrowserEvidence($0), in: list).isKept }
        queue.rewrite { item in
            guard case let .change(change, owner) = item, let connection = item.connection else { return item }
            let isBrowsers = switch change {
            case let .opened(opening):
                !isKept(opening.attribution) || (opening.attribution.session == nil && listed.contains(connection))
            case let .revised(revision): !isKept(revision.attribution)
            case .updated, .endedInsideGap: false
            }
            if isBrowsers || owner?.isBrowsers(by: list) == true {
                cleared.insert(connection)
            }
            return cleared.contains(connection) ? item.farEndNotKept() : item
        }
        _ = queue.takeBackFarEnds()
        open.forgetFarEnds { cleared.contains($0) || $1.owner.isBrowsers(by: list) }
        ended.remove { cleared.contains($0.connection) || $0.owner.isBrowsers(by: list) }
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
            // A subscription can replay a connection first seen at this very clock reading.
            let excluded = (lanes[source]?.erased ?? []).union(connections(of: source))
            lanes[source] = FlowLane(subscribed: moment.store)
            lanes[source]?.erased = excluded
        }
        sessions = SessionBook(source: sessions.source, personUserID: sessions.personUserID)
        sessions.floor = moment.store
        waiting = FlowWaiting()
        open = FlowOpenMap()
        ended = FlowEndedList(limit: limits.ended)
        asks.clear()
        queue.clear()
        tail.clear()
        effects = []
        nextEffect = 0
        exitChecks = [:]
        leftovers = FlowLeftovers.none
        // The store is told the browsers again: whatever the erase did with its files, it must know them.
        owesScrub = true
        scrubsFailed = 0
        retryAt = nil
        isBatchHeld = false
        isCommitDue = false
        isCommitAsked = false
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
