// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// The day's connections added up by who made them, kept up to date from the inputs the timeline is grouped from
/// (`BurstGrouper.Input`): what the Agents list, Glance and a session's page have of a day (`ActorsToday`), as
/// `DestinationLedger` is what Network has.
///
/// **What asking for the day costs.** A connection that has ended is added to its actor's sum once and never again. So
/// a read costs what the day's actors, the places they reached and its open connections do, and not what every
/// connection of the day does. It grows with the day only where the day goes on bringing new actors or new places.
///
/// **The order inputs come in** changes nothing inside one call. Across calls they come as a day's source tells them
/// (`LedgerInputs`): each change once, a connection's records in the order of their moments and none after the one that
/// ends it, and a gap in the connections before what was seen after it.
///
/// **No connection is ever taken out of it.** Whoever keeps one starts a new one with each new book of the day. Only
/// the places of a session go that turns out to be a browser's: then it is what it would be had that been known from
/// the start.
///
/// **What it holds** of the day besides the sums: the open connections, when Sight could have missed something, and
/// the records of the connections of agents' and bots' sessions (`inputs(of:)`).
public struct ActorsLedger: Sendable, Equatable {
    /// When the day began (`AgentsReading.dayStart`).
    public let dayStart: Date

    /// Whether some of what is stored of the day is not among the inputs, because it could not be read
    /// (`DayTelling.unreadable`). No input says so, so whoever keeps the ledger does. Every total is then the least
    /// there may have been.
    public var hasUnreadable = false

    /// The gaps in either stream. One in the process stream can grow, and is here once, as long as it was ever told.
    public private(set) var gaps: [StreamGap] = []

    /// The last word on how far the streams were read, or `nil` when nothing said it.
    private(set) var watermark: Watermark?

    /// How far the connection stream was read by any word on it.
    private(set) var reading = LedgerReading()

    /// The word that had it read the furthest.
    private var furthest: Watermark?

    /// When a connection could have been missed, in the day or not.
    private(set) var unseen = UnseenTime()

    /// The latest gap in the connection stream.
    private(set) var latestGap: StreamGap?

    /// The sessions that Sight treats as a browser's, whether they go on or have ended.
    public private(set) var browsers: Set<SessionID> = []

    /// The connections still open, and what those of the day that have ended add up to.
    private var open: [ConnectionID: FollowedConnection] = [:]
    private var ended: [ShareKey: ActorShare] = [:]

    private var records: SessionRecords

    /// How many connections a read adds up again: those still open.
    var openConnections: Int {
        open.count
    }

    /// How many records it holds of the connections of agents' and bots' sessions, and of open ones.
    var heldRecords: Int {
        records.count
    }

    /// Makes one with nothing in it, for the day that began at `dayStart`.
    public init(dayStart: Date) {
        self.dayStart = dayStart
        records = SessionRecords(dayStart: dayStart)
    }

    /// Takes in what the day has gained.
    ///
    /// `treatedAsBrowsers` are the sessions of agents and bots whose program Sight treats as a browser
    /// (`UnkeptPlaces.treatedAsBrowser`, `DaySessions.browsers`): every such session with a connection in the
    /// day, also one that has ended. One that was given once stays one. **Of these it holds no place,** whatever is
    /// given or was given before: that none is kept is a promise (`../decisions.md` #98), and the source may still have
    /// some, until it has cleared the session. It has no default: a source that leaves it out would have the pages name
    /// places that Sight says it does not keep.
    ///
    /// They are named by the session alone. Whoever its connections say made them, no place of one is held.
    public mutating func apply(_ inputs: some Sequence<BurstGrouper.Input>, treatedAsBrowsers: Set<SessionID>) {
        for browser in treatedAsBrowsers where browsers.insert(browser).inserted {
            forgetPlaces(of: browser)
        }
        let inputs = inputs.map(withoutPlace)
        var arrivals: [BurstGrouper.Arrival] = []
        for (offset, input) in inputs.enumerated() {
            note(input)
            if let arrival = BurstGrouper.Arrival(input, at: offset) {
                arrivals.append(arrival)
            }
        }
        for arrival in arrivals.sorted(by: { $0.comesBefore($1) }) {
            switch inputs[arrival.offset] {
            case let .connection(record):
                receive(record, at: arrival)
            case let .gap(gap):
                // Only a gap of the connection stream has a moment (`Input.moment`), so only one comes here.
                let isEarlier = latestGap.map { gap.from < $0.from } ?? false
                latestGap = isEarlier ? latestGap : gap
            case .watermark, .lookedOnly:
                break
            }
        }
    }

    /// The same day with the process stream read through a moment, or not known to be, up to the moment the day itself
    /// was read at. A stored day does not say how far the processes were read (`DayTelling`). The session engine does,
    /// and it is asked anew at each read, so the ledger that is kept does not have it.
    func withProcesses(readThrough moment: Observed<Date>) -> ActorsLedger {
        guard let watermark else { return self }
        var ledger = self
        ledger.note(.watermark(Watermark(
            connections: watermark.connections, processes: moment.map { min($0, watermark.now) }, now: watermark.now
        )))
        return ledger
    }

    /// The same day with none of its connections, as a page has one that came without them (`AgentsReading.closed`):
    /// those that were told before then are not said either. How far the processes were read stays, and when Sight
    /// could not look.
    var withoutConnections: ActorsLedger {
        var ledger = ActorsLedger(dayStart: dayStart)
        ledger.browsers = browsers
        for gap in gaps {
            ledger.note(.gap(gap))
        }
        if let watermark {
            ledger.note(.watermark(Watermark(
                connections: .unknown(.notReported), processes: watermark.processes, now: watermark.now
            )))
        }
        return ledger
    }

    /// Whether Sight treats the program of an agent's or a bot's session as a browser, so that no place of the session
    /// is kept.
    public func isTreatedAsBrowser(_ subject: Subject) -> Bool {
        subject.session.map(browsers.contains) ?? false
    }

    /// What the page of an agent's or a bot's session is made of, and the places of its open row in Glance: every
    /// connection that was the session's by any of its records, and every gap, look and watermark.
    public func inputs(of session: Subject) -> [BurstGrouper.Input] {
        let watermarks = furthest == watermark ? [watermark] : [furthest, watermark]
        return unseen.looks.map { .lookedOnly($0) } + gaps.map { .gap($0) }
            + records.all(of: session).map { .connection($0) }
            + watermarks.compactMap(\.self).map { .watermark($0) }
    }

    /// The input, of a session treated as a browser with nothing of where it went.
    private func withoutPlace(_ input: BurstGrouper.Input) -> BurstGrouper.Input {
        guard !browsers.isEmpty, case let .connection(record) = input, isTreatedAsBrowser(record.subject) else {
            return input
        }
        return input.placeNotKept
    }

    /// Lets go of every place a session was given with before it was known to be a browser's: in its records, in the
    /// sum of what has ended, and in what is still open.
    private mutating func forgetPlaces(of session: SessionID) {
        records.forgetPlaces(of: session)
        for key in ended.keys.filter({ $0.session == session }) {
            ended[key]?.forgetPlaces()
        }
        for id in open.filter({ $0.value.record.subject.session == session }).keys {
            open[id]?.forgetPlace()
        }
    }

    /// Takes in what an input says of what Sight saw and could have missed.
    private mutating func note(_ input: BurstGrouper.Input) {
        unseen.note(input)
        switch input {
        case let .gap(gap):
            note(gap)
        case let .watermark(mark):
            let before = reading.value
            reading.note(mark)
            if reading.value != before {
                furthest = mark
            }
            watermark = mark
        case .connection, .lookedOnly:
            break
        }
    }

    /// Takes in a gap. One in the processes is told again as it grows, and of two that differ in their end alone the
    /// later end stays: no quiet is counted from a moment at which Sight still could not look.
    private mutating func note(_ gap: StreamGap) {
        var gap = gap
        if gap.stream == .processes, let place = gaps.firstIndex(where: {
            $0.stream == .processes && $0.from == gap.from && $0.reason == gap.reason
        }) {
            let told = gaps.remove(at: place)
            gap = told.to > gap.to ? told : gap
        }
        gaps.append(gap)
    }

    /// Follows a connection while it is open, and adds it up for good once it has ended.
    private mutating func receive(_ record: ConnectionActivity, at arrival: BurstGrouper.Arrival) {
        records.note(record)
        var connection = open.removeValue(forKey: record.id)
        if connection == nil {
            connection = FollowedConnection(record, at: arrival, dayStart: dayStart, gaps: unseen.gaps)
        } else {
            connection?.follow(record, at: arrival, gaps: unseen.gaps)
        }
        guard let connection else { return }
        if record.end == nil {
            open[record.id] = connection
        } else if connection.isInDay(from: dayStart) {
            Self.add(connection, to: &ended)
        }
    }

    private static func add(_ connection: FollowedConnection, to shares: inout [ShareKey: ActorShare]) {
        for key in ShareKey.all(of: connection.record.subject) {
            if let place = shares.index(forKey: key) {
                shares.values[place].add(connection)
            } else {
                shares[key] = ActorShare(connection)
            }
        }
    }
}

// MARK: - The day

extension ActorsLedger {
    /// Every actor of the day, in the order of each one's first record, and what is macOS's of them.
    struct Actors {
        let all: [ActorToday]
        let readAsMacOS: ActorToday?
        let looksLikeMacOS: ActorToday?
    }

    /// What the actors' connections add up to. `none` is the sum of no connection, `missed` says whether others may
    /// have been made in the day that Sight did not see, and `allowance` is how much later than its next look a
    /// connection's provider may be before it counts as gone.
    func actors(from none: ConnectionSum, missed: Bool, allowance: Duration) -> Actors {
        var shares = ended
        var now: [ShareKey: ActorNow] = [:]
        for connection in open.values {
            Self.add(connection, to: &shares)
            guard let watermark,
                  connection.isOpenNow(at: watermark, latestGap: latestGap, allowance: allowance) else { continue }
            for key in ShareKey.all(of: connection.record.subject) {
                now[key, default: ActorNow(from: none)].add(connection)
            }
        }
        func actor(_ key: ShareKey) -> ActorToday? {
            shares[key]?.actor(now[key], missed: missed, from: none)
        }
        let own = shares.filter(\.key.isActor).sorted { $0.value.first.comesBefore($1.value.first) }
        return Actors(
            all: own.map(\.key).compactMap(actor),
            readAsMacOS: actor(.readAsMacOS),
            looksLikeMacOS: actor(.looksLikeMacOS)
        )
    }
}

private extension ShareKey {
    var isActor: Bool {
        guard case .actor = self else { return false }
        return true
    }

    /// The session of the actor, or `nil` where it is no session's.
    var session: SessionID? {
        guard case let .actor(subject) = self else { return nil }
        return subject.session
    }
}

extension ActorsLedger: PlaceholderPrinting {
    /// A fixed placeholder. The names and the addresses are never printed.
    public static let placeholder = "<actors ledger>"
}
