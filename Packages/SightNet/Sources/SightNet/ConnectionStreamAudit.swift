// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Checks a connection stream, one event at a time, against the contract every `ConnectionProvider` keeps.
///
/// Pure: it reads only the events it is given and the capabilities of the provider that sent them. Every
/// provider's tests run its streams through it. It keeps the identifier of every connection the stream has
/// reported, so it is meant for tests and measurements, not for a stream that runs for days.
///
/// A stream starts inside its opening, which like a resync is a run that ends with the `resynchronized` marker. Inside
/// a run the time rule does not apply, and what follows the marker is held to the latest moment the run carried.
public struct ConnectionStreamAudit: Sendable {
    /// A run under way, the stream's opening or a resync: what it has reported so far, against what the subscriber
    /// held before it.
    private struct Resync: Sendable {
        /// The moment a resync describes, the end of the gap before it, which no record in it may report a moment
        /// after; `nil` for the opening, which has no such bound.
        let moment: Date?
        /// The latest moment the run has carried: what follows its marker is no earlier.
        var latest: Date?
        var reported: [ConnectionID: ObservedConnection] = [:]
        var ended: Set<ConnectionID> = []
        var count = 0
        /// The latest look the run restated, its last event before the marker.
        var looked: Date?
    }

    /// Every violation found so far, in stream order.
    public private(set) var violations: [Violation] = []

    private let capabilities: ProviderCapabilities
    /// The latest record of each connection the subscriber holds open.
    private var open: [ConnectionID: ObservedConnection] = [:]
    /// Every connection the stream has ended, or a resync left out.
    private var finished: Set<ConnectionID> = []
    /// The run under way. A stream starts inside its opening, a run from nothing, until the marker.
    private var resync: Resync? = Resync(moment: nil)
    /// The latest moment the stream reported outside a run, gap ends and the latest moment a run carried included, and
    /// whether it was a gap's end.
    private var latest: Date?
    private var latestIsGapEnd = false
    /// The moment of the latest `lookedAt` the stream sent or a finished run restated: nothing of that look follows.
    private var lookedAt: Date?
    private var index = 0

    /// Makes an audit of a stream from the provider these capabilities describe.
    public init(capabilities: ProviderCapabilities) {
        self.capabilities = capabilities
    }

    /// Every violation in a recorded stream, in stream order. With `finished`, the stream must have ended every run it
    /// began (`finish()`).
    public static func violations(
        in events: some Sequence<ConnectionEvent>,
        capabilities: ProviderCapabilities,
        finished: Bool = false
    ) -> [Violation] {
        var audit = ConnectionStreamAudit(capabilities: capabilities)
        for event in events {
            audit.check(event)
        }
        if finished {
            audit.finish()
        }
        return audit.violations
    }

    /// Whether a run, the opening or a resync, is under way: the stream has not yet sent the marker that ends it. A
    /// stream starts inside its opening.
    public var isInsideRun: Bool {
        resync != nil
    }

    /// Notes that the stream must have ended every run it began by now. A run still under way is a breach,
    /// `brokenResync(.runNotEnded)`, at the position of the next event: added to `violations` and returned. A stream
    /// cut by its subscriber in the middle of a run is not a breach by itself; the caller decides where a run must
    /// have ended.
    @discardableResult
    public mutating func finish() -> Violation? {
        guard isInsideRun else { return nil }
        let breach = Violation(index: index, rule: .brokenResync(.runNotEnded), connection: nil)
        violations.append(breach)
        return breach
    }

    /// Checks the stream's next event, and adds what it breaks to `violations`.
    public mutating func check(_ event: ConnectionEvent) {
        if resync == nil {
            checkInStream(event)
        } else {
            checkInResync(event)
        }
        index += 1
    }
}

private extension ConnectionStreamAudit {
    mutating func checkInStream(_ event: ConnectionEvent) {
        switch event {
        case let .appeared(connection): appeared(connection)
        case let .updated(connection): updated(connection)
        case let .ended(connection): ended(connection)
        case let .gap(gap): checkGap(gap)
        case .resynchronized: report(.brokenResync(.markerWithoutResync), nil)
        case let .lookedAt(moment): looked(moment)
        }
    }

    /// Inside a run only reports, ends of what the subscriber held, the latest look as its last event, a new fall
    /// behind and the marker belong.
    mutating func checkInResync(_ event: ConnectionEvent) {
        if resync?.looked != nil, !event.endsOrVoidsRun {
            report(.looked(.notLastInRun), event.connectionID)
        }
        switch event {
        case let .appeared(connection): reportedAgain(connection)
        case let .ended(connection): endedInResync(connection)
        case let .gap(gap) where gap.reason.startsResync: checkGap(gap)
        case .resynchronized: finishResync()
        case let .updated(connection): report(.brokenResync(.changeInResync), connection.id)
        case .gap: report(.brokenResync(.otherGapInResync), nil)
        case let .lookedAt(moment): lookedInRun(moment)
        }
    }

    /// A look completed: outside a run, at or after every moment reported, and after every event of its look.
    mutating func looked(_ moment: Date) {
        if capabilities.interval == nil {
            report(.looked(.withoutLooks), nil)
        }
        if lookedAt == moment {
            report(.looked(.eventOfItsLookAfterIt), nil)
        }
        observe(moment, nil)
        lookedAt = moment
    }

    /// The latest look a run restates: its last event before the marker, no later than the moment a resync describes.
    mutating func lookedInRun(_ moment: Date) {
        if capabilities.interval == nil {
            report(.looked(.withoutLooks), nil)
        }
        guard var current = resync else { return }
        if let described = current.moment, moment > described {
            report(.brokenResync(.momentAfterResync), nil)
        }
        if current.latest.map({ moment > $0 }) ?? true {
            current.latest = moment
        }
        current.looked = moment
        resync = current
    }

    /// An event outside a run that reports the moment of the latest `lookedAt`: an event of that look after the event
    /// that ended it.
    mutating func checkAfterLook(_ time: Date, _ id: ConnectionID?) {
        if let lookedAt, time == lookedAt {
            report(.looked(.eventOfItsLookAfterIt), id)
        }
    }

    mutating func appeared(_ connection: ObservedConnection) {
        checkRecord(connection, isFinal: false)
        // Outside a run a connection is first reported by a look that sees it.
        if connection.sighted == false {
            report(.sighting(.appearedNotSighted), connection.id)
        }
        checkAfterLook(connection.lastSeen, connection.id)
        observe(connection.lastSeen, connection.id)
        if finished.contains(connection.id) {
            report(.afterEnd, connection.id)
            return
        }
        if let previous = open[connection.id] {
            report(.appearedTwice, connection.id)
            checkSameConnection(previous, connection)
        }
        open[connection.id] = connection
        if open.count > ProviderStream.openRecordLimit {
            report(.tooManyOpen, connection.id)
        }
    }

    mutating func updated(_ connection: ObservedConnection) {
        checkRecord(connection, isFinal: false)
        // A record no longer sighted carries its last real sighting, from before the look that could not tell: it
        // reports no moment, so the time rule does not apply to it, though its sighting raises the floor for what
        // follows. `lastSeen` still never goes back.
        if connection.sighted != false {
            checkAfterLook(connection.lastSeen, connection.id)
            observe(connection.lastSeen, connection.id)
        } else {
            advance(to: connection.lastSeen, isGapEnd: false)
        }
        guard let previous = openRecord(connection.id) else { return }
        checkSameConnection(previous, connection)
        if previous.sighted == false, connection.sighted == false, connection.lastSeen != previous.lastSeen {
            report(.sighting(.lastSeenMovedWhileNotSighted), connection.id)
        }
        var unchanged = previous
        unchanged.lastSeen = connection.lastSeen
        if unchanged == connection {
            report(.heartbeat, connection.id)
        }
        open[connection.id] = connection
    }

    mutating func ended(_ connection: ObservedConnection) {
        checkRecord(connection, isFinal: true)
        checkAfterLook(connection.end?.time ?? connection.lastSeen, connection.id)
        observe(connection.end?.time ?? connection.lastSeen, connection.id)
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
        // Present exactly when the provider looks at intervals.
        if (connection.sighted == nil) != (capabilities.interval == nil) {
            report(.sighting(connection.sighted == nil ? .missing : .withoutLooks), id)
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
            || connection.direction != previous.direction
        {
            report(.firstSightChanged, connection.id)
        }
    }

    /// Notes a moment an event reports outside a resync, which must not be before one the stream reported already.
    mutating func observe(_ time: Date, _ id: ConnectionID?) {
        if let latest, time < latest {
            report(.timeWentBack(latestIsGapEnd ? .eventBeforeGapEnd : .eventBeforeEarlierEvent), id)
        }
        advance(to: time, isGapEnd: false)
    }

    /// Keeps the latest moment reported, never moving it back.
    mutating func advance(to time: Date, isGapEnd: Bool) {
        if latest.map({ time > $0 }) ?? true {
            latest = time
            latestIsGapEnd = isGapEnd
        }
    }

    /// A gap reports its start and then its end. One that starts a resync starts at the last moment the
    /// subscriber was given, and voids a resync under way.
    mutating func checkGap(_ gap: ObservationGap) {
        // A provider's own gap is sent at the look that ends it, before that look's `lookedAt`; it may start at one.
        if resync == nil, !gap.reason.startsResync {
            checkAfterLook(gap.to, nil)
        }
        if let latest, gap.from < latest {
            report(.timeWentBack(.gapBeforeEarlierMoment), nil)
        } else if let latest, gap.from > latest, gap.reason.startsResync {
            report(.brokenResync(.gapNotAtLastMoment), nil)
        }
        advance(to: gap.to, isGapEnd: true)
        if gap.reason.startsResync {
            resync = Resync(moment: gap.to)
        }
    }

    /// A connection reported again in a resync, as it stands at the resync's moment, or one that opened in the
    /// lost span.
    mutating func reportedAgain(_ connection: ObservedConnection) {
        let id = connection.id
        checkRecord(connection, isFinal: false)
        checkResyncRecord(at: connection.lastSeen, id)
        if finished.contains(id) || resync?.ended.contains(id) == true {
            report(.afterEnd, id)
            return
        }
        if resync?.reported[id] != nil {
            report(.appearedTwice, id)
            return
        }
        if let previous = open[id] {
            checkSameConnection(previous, connection)
        }
        resync?.reported[id] = connection
    }

    /// The final record, in a resync, of a connection the subscriber held that closed in the lost span.
    mutating func endedInResync(_ connection: ObservedConnection) {
        let id = connection.id
        checkRecord(connection, isFinal: true)
        checkResyncRecord(at: connection.end?.time ?? connection.lastSeen, id)
        if finished.contains(id) || resync?.ended.contains(id) == true {
            report(.afterEnd, id)
            return
        }
        if resync?.reported[id] != nil {
            report(.brokenResync(.openAndEnded), id)
            return
        }
        guard let previous = open[id] else {
            report(.notAppeared, id)
            return
        }
        checkSameConnection(previous, connection)
        resync?.ended.insert(id)
    }

    /// A record in a run reports a moment no later than a resync's (the time rule does not apply otherwise inside a
    /// run), and the run stays within one buffer.
    mutating func checkResyncRecord(at time: Date, _ id: ConnectionID) {
        guard var current = resync else { return }
        current.count += 1
        if let moment = current.moment, time > moment {
            report(.brokenResync(.momentAfterResync), id)
        }
        if current.latest.map({ time > $0 }) ?? true {
            current.latest = time
        }
        if current.count == ProviderStream.openRecordLimit + 1 {
            report(.brokenResync(.tooLarge), id)
        }
        resync = current
    }

    /// The marker: what the run reported is open, what it ended is over, and what a resync left out ended inside its
    /// gap, its final counts not known. What follows reports no moment earlier than the latest the run carried.
    mutating func finishResync() {
        guard let finishing = resync else { return }
        if let carried = finishing.latest {
            advance(to: carried, isGapEnd: false)
        }
        if let restated = finishing.looked {
            lookedAt = restated
        }
        for id in open.keys where finishing.reported[id] == nil {
            open[id] = nil
            finished.insert(id)
        }
        open.merge(finishing.reported) { _, again in again }
        resync = nil
    }

    mutating func report(_ rule: Rule, _ connection: ConnectionID?) {
        violations.append(Violation(index: index, rule: rule, connection: connection))
    }
}
