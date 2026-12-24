// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// What the sources of a session's day can know of its connections, which decides the form of the session's page
/// (docs/engineering/views.md §14.11).
///
/// **"Not known of this connection" and "no source of this day can know it" are two answers.** Where one source can, a
/// place without the fact says so in its own row. Where none can, every row would say it and it would tell none of them
/// from another, so the page has no column for it and says it once. A day looked at until noon and told of exactly
/// since then can know.
///
/// It goes by the sources and never by what the rows happen to hold, so that a page does not turn from one kind into
/// the other as a row comes.
public struct DayKnowledge: Sendable, Hashable {
    /// Whether a source can name the far end of a connection.
    public let names: Bool

    /// Whether a source counts what a connection carries. Where none does, Sight sees that a connection was open and
    /// not that anything was said over it, so the words are "was connected to" and never "talked to".
    public let amounts: Bool

    /// Whether a source decides on connections, so that each has a status.
    public let decisions: Bool

    /// Whether all it can know of a connection is the address it went to, so that a row has nothing beside it.
    var isOfAddressesAlone: Bool {
        !names && !amounts && !decisions
    }

    /// The verb the day's connections are told with, as Activity's lines have it (`TimelineCoverage.verb`).
    var verb: ConnectionVerb {
        amounts ? .talking : .connected
    }

    /// Makes what a day can know.
    public init(names: Bool, amounts: Bool, decisions: Bool) {
        self.names = names
        self.amounts = amounts
        self.decisions = decisions
    }

    /// What a session's day can know, by how its sources learn each fact, the best any of them does (`nil` for no
    /// source), and by whether one of them decides.
    ///
    /// The connections the ledger counts say how each of them was learned. What one of them shows was known is known,
    /// whatever is said of the sources, so that no name, amount or stop the day has is ever left off its page.
    public init(_ day: LedgerDay, sources: ConnectionCoverage?, decide: Bool) {
        func canKnow(_ fact: ConnectionFact, _ seen: Set<Coverage>) -> Bool {
            sources.map { $0[fact] != .unavailable } ?? false || seen.contains { $0 != .unavailable }
        }
        names = canKnow(.hostName, day.coverage.names)
        amounts = canKnow(.bytes, day.coverage.bytes)
        decisions = decide || day.entries.contains(where: \.isDecided)
    }
}

private extension LedgerEntry {
    /// Whether anything was decided on one of its connections.
    var isDecided: Bool {
        let free = decisions.withoutHold
        return !decisions.holds.isEmpty || free.notDecided < free.connections
    }
}
