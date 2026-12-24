// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// Where one connection recently went, when Sight does not store it: what Network and the inspector may show, marked as
/// recent and not kept (`../decisions.md` #98). Never encoded, never logged, and printed as a placeholder.
public struct RecentFarEnd: Sendable, Hashable {
    /// The other end.
    public let remote: FlowFact<Endpoint>

    /// The other end's name and its source.
    public let hostName: FlowFact<ObservedHostName>

    /// How much the connection carried so far.
    public let bytes: FlowFact<ByteCounts>

    /// When it was first seen, in store time.
    public let firstSeen: Date

    /// When it was last seen, as its latest record says, in store time.
    public let lastSeen: Date

    /// When it ended, or was found gone, in store time; `nil` while it is open.
    public let ended: Date?
}

extension RecentFarEnd: RedactedPrinting {
    /// A fixed placeholder. The address and the name are never printed.
    public static let placeholder = "<recent far end>"
}

/// The recent far ends of the connections whose far end is not stored, in memory only.
///
/// An open connection is held while it is open. An ended one goes ten minutes after its end, by store time or by the
/// pipeline's own clock, whichever comes first, so that a wall clock set back never holds one longer; and the oldest
/// ended ones go first once there are more than the limit. All go when the pipeline stops and when the person erases.
struct BrowserTail: Sendable {
    private struct Ended: Sendable {
        let farEnd: RecentFarEnd
        /// When it is dropped, on the pipeline's clock.
        let expires: Duration
    }

    /// How long an ended connection's far end is held.
    static let span = KeptRecord.browsersPlaces.time

    /// How long this one holds it: `span`, but in a test of what that time is used for.
    private let span: Duration

    /// The most ended connections held.
    let endedLimit: Int

    private var open: [ConnectionID: RecentFarEnd] = [:]
    private var ended: [ConnectionID: Ended] = [:]
    /// The ended ones, in the order they were noted. A connection ends once, so each is in it once.
    private var order: [ConnectionID] = []

    init(endedLimit: Int, span: Duration = Self.span) {
        self.endedLimit = endedLimit
        self.span = span
    }

    /// How many open connections it holds.
    var openCount: Int {
        open.count
    }

    /// How many ended ones it holds.
    var endedCount: Int {
        ended.count
    }

    /// The far end of a connection, while it is held.
    func farEnd(of id: ConnectionID) -> RecentFarEnd? {
        open[id] ?? ended[id]?.farEnd
    }

    /// Takes in a connection's latest facts, with its far end, in place of the ones before.
    mutating func note(_ facts: FlowFacts, at moment: FlowMoment) {
        let farEnd = RecentFarEnd(
            remote: facts.remote,
            hostName: facts.hostName,
            bytes: facts.bytes,
            firstSeen: facts.firstSeen,
            lastSeen: facts.lastSeen,
            ended: facts.end?.time
        )
        if facts.end == nil {
            open[facts.connection] = farEnd
        } else {
            close(facts.connection, farEnd, at: moment)
        }
    }

    /// Ends a connection it holds open that ended inside a gap.
    mutating func end(_ id: ConnectionID, at time: Date, now moment: FlowMoment) {
        guard let farEnd = open[id] else { return }
        let closed = RecentFarEnd(
            remote: farEnd.remote,
            hostName: farEnd.hostName,
            bytes: .unknown(.notReported),
            firstSeen: farEnd.firstSeen,
            lastSeen: farEnd.lastSeen,
            ended: time
        )
        close(id, closed, at: moment)
    }

    /// Forgets one connection, which the store does not have.
    mutating func forget(_ id: ConnectionID) {
        open[id] = nil
        if ended.removeValue(forKey: id) != nil {
            order.removeAll { $0 == id }
        }
    }

    /// Drops every ended connection whose ten minutes are over.
    mutating func expire(at elapsed: Duration) {
        guard let nextExpiry, nextExpiry <= elapsed else { return }
        ended = ended.filter { $0.value.expires > elapsed }
        order.removeAll { ended[$0] == nil }
        self.nextExpiry = ended.values.map(\.expires).min()
    }

    /// When the next one is dropped, or `nil` when none has ended. It may be early, when that one went already.
    private(set) var nextExpiry: Duration?

    /// Forgets everything.
    mutating func clear() {
        self = BrowserTail(endedLimit: endedLimit, span: span)
    }

    private mutating func close(_ id: ConnectionID, _ farEnd: RecentFarEnd, at moment: FlowMoment) {
        open[id] = nil
        guard ended[id] == nil else { return }
        // An end already in the past has used up some of its time. One that reads as in the future, after the clock was
        // set back, gets all of it from now and no more.
        let age = max(0, moment.store.timeIntervalSince(farEnd.ended ?? moment.store))
        guard age < Double(span.components.seconds) else { return }
        let expires = moment.elapsed + span - .seconds(age)
        ended[id] = Ended(farEnd: farEnd, expires: expires)
        nextExpiry = min(nextExpiry ?? expires, expires)
        order.append(id)
        if order.count > endedLimit {
            ended[order.removeFirst()] = nil
        }
    }
}
