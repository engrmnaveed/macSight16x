// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Checks a connection stream, one event at a time, against the contract every `ConnectionProvider` keeps.
///
/// Pure: it reads only the events it is given and the capabilities of the provider that sent them. Every
/// provider's tests run its streams through it. It keeps the identifier of every connection the stream has
/// reported, so it is meant for tests and measurements, not for a stream that runs for days.
public struct ConnectionStreamAudit: Sendable {
    /// One rule of the stream contract (`ConnectionProvider`, `docs/engineering/architecture.md` §16.2).
    public enum Rule: String, Sendable, Hashable, CaseIterable {
        /// An update or an end for a connection the stream has not reported as appeared.
        case notAppeared
        /// An event for a connection after the stream reported its end, or after falling behind left it out.
        case afterEnd
        /// A second `appeared` for an open connection, outside the run that follows a `fellBehind` gap.
        case appearedTwice
        /// An `ended` whose record has no end, or an `appeared` or `updated` whose record has one.
        case endMismatch
        /// A record first seen after it was last seen, or last seen after it ended.
        case timesOutOfOrder
        /// A record last seen earlier than the stream already reported for the same connection.
        case lastSeenWentBack
        /// A fact the connection keeps from its first report changed: `firstSeen`, `firstSeenIsStart`, `source`,
        /// `process` or `transport`.
        case firstSightChanged
        /// An `updated` that changes nothing but `lastSeen`.
        case heartbeat
        /// A record that names another provider, or claims more than the provider's capabilities allow.
        case contradictsCapabilities
        /// A gap that starts before an earlier gap ended.
        case gapsOverlap
        /// A gap that comes after the stream reported a moment later than the gap's start.
        case gapSentLate
        /// An event after a gap that reports a moment before the gap ended.
        case observedBeforeGapEnded
    }

    /// One event that breaks one rule.
    public struct Violation: Sendable, Hashable {
        /// The event's position in the stream, counted from zero.
        public let index: Int
        /// The rule it breaks.
        public let rule: Rule
        /// The connection the event reports, or `nil` for a gap.
        public let connection: ConnectionID?
    }

    /// Every violation found so far, in stream order.
    public private(set) var violations: [Violation] = []

    private let capabilities: ProviderCapabilities
    /// The latest record of each connection the stream holds open.
    private var open: [ConnectionID: ObservedConnection] = [:]
    /// Every connection the stream has ended, or left out after falling behind.
    private var finished: Set<ConnectionID> = []
    /// After a `fellBehind` gap, the connections open before it that have not been reported again yet.
    private var resync: Set<ConnectionID>?
    private var latestObserved: Date?
    private var latestGapEnd: Date?
    private var index = 0

    /// Makes an audit of a stream from the provider these capabilities describe.
    public init(capabilities: ProviderCapabilities) {
        self.capabilities = capabilities
    }

    /// Every violation in a recorded stream, in stream order.
    public static func violations(
        in events: some Sequence<ConnectionEvent>,
        capabilities: ProviderCapabilities
    ) -> [Violation] {
        var audit = ConnectionStreamAudit(capabilities: capabilities)
        for event in events {
            audit.check(event)
        }
        return audit.violations
    }

    /// Checks the stream's next event, and adds what it breaks to `violations`.
    public mutating func check(_ event: ConnectionEvent) {
        switch event {
        case let .appeared(connection):
            appeared(connection)
        case let .updated(connection):
            endResync()
            updated(connection)
        case let .ended(connection):
            endResync()
            ended(connection)
        case let .gap(gap):
            endResync()
            checkGap(gap)
        }
        index += 1
    }
}

private extension ConnectionStreamAudit {
    mutating func appeared(_ connection: ObservedConnection) {
        checkRecord(connection, isFinal: false)
        if finished.contains(connection.id) {
            report(.afterEnd, connection.id)
            return
        }
        if let previous = open[connection.id] {
            // Right after falling behind, an open connection is reported again and reads as an update.
            if resync?.remove(connection.id) == nil {
                report(.appearedTwice, connection.id)
            }
            checkSameConnection(previous, connection)
        }
        open[connection.id] = connection
    }

    mutating func updated(_ connection: ObservedConnection) {
        checkRecord(connection, isFinal: false)
        guard let previous = openRecord(connection.id) else { return }
        checkSameConnection(previous, connection)
        var unchanged = previous
        unchanged.lastSeen = connection.lastSeen
        if unchanged == connection {
            report(.heartbeat, connection.id)
        }
        open[connection.id] = connection
    }

    mutating func ended(_ connection: ObservedConnection) {
        checkRecord(connection, isFinal: true)
        if let previous = openRecord(connection.id) {
            checkSameConnection(previous, connection)
        }
        open[connection.id] = nil
        finished.insert(connection.id)
    }

    /// The open record of a connection, or `nil` after reporting why there is none.
    mutating func openRecord(_ id: ConnectionID) -> ObservedConnection? {
        if let record = open[id] {
            return record
        }
        report(finished.contains(id) ? .afterEnd : .notAppeared, id)
        return nil
    }

    /// The rules one record keeps on its own: its shape, its times and its provider's capabilities.
    mutating func checkRecord(_ connection: ObservedConnection, isFinal: Bool) {
        let id = connection.id
        observe(isFinal ? connection.end?.time ?? connection.lastSeen : connection.lastSeen, id)
        if (connection.end != nil) != isFinal {
            report(.endMismatch, id)
        }
        let lastAfterEnd = connection.end.map { connection.lastSeen > $0.time } ?? false
        if connection.firstSeen > connection.lastSeen || lastAfterEnd {
            report(.timesOutOfOrder, id)
        }
        if connection.source != capabilities.provider || !capabilities.contradictions(in: connection).isEmpty {
            report(.contradictsCapabilities, id)
        }
    }

    /// The rules a record keeps against the record reported before it for the same connection.
    mutating func checkSameConnection(_ previous: ObservedConnection, _ connection: ObservedConnection) {
        if connection.lastSeen < previous.lastSeen {
            report(.lastSeenWentBack, connection.id)
        }
        if connection.firstSeen != previous.firstSeen
            || connection.firstSeenIsStart != previous.firstSeenIsStart
            || connection.source != previous.source
            || connection.process != previous.process
            || connection.transport != previous.transport
        {
            report(.firstSightChanged, connection.id)
        }
    }

    /// Notes a moment the stream reports, which must not be before the end of a gap already sent.
    mutating func observe(_ time: Date, _ id: ConnectionID) {
        if let latestGapEnd, time < latestGapEnd {
            report(.observedBeforeGapEnded, id)
        }
        latestObserved = max(latestObserved ?? time, time)
    }

    mutating func checkGap(_ gap: ObservationGap) {
        if let latestObserved, latestObserved > gap.from {
            report(.gapSentLate, nil)
        }
        if let latestGapEnd, gap.from < latestGapEnd {
            report(.gapsOverlap, nil)
        }
        latestGapEnd = max(latestGapEnd ?? gap.to, gap.to)
        if gap.reason == .fellBehind {
            resync = Set(open.keys)
        }
    }

    /// Ends the run of `appeared` that follows a `fellBehind` gap. A connection it did not report again ended
    /// inside the gap.
    mutating func endResync() {
        guard let pending = resync else { return }
        for id in pending {
            open[id] = nil
            finished.insert(id)
        }
        resync = nil
    }

    mutating func report(_ rule: Rule, _ connection: ConnectionID?) {
        violations.append(Violation(index: index, rule: rule, connection: connection))
    }
}
