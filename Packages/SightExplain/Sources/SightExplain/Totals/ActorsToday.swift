// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// What every actor's connections add up to today, from the inputs the timeline groups (`BurstGrouper.Input`), so that
/// the Agents list and Activity say the same of the same connections (B6; the copy guide's "Actors today").
///
/// Each connection of the day counts once, as its latest record has it: its actor, its destination. Which are the
/// day's, and what each sent in it, go by the rules the day's ledger has (`ConnectionActivity.lastKnownOpen`,
/// `LedgerCount`). The records are read in the order the grouper reads them (`BurstGrouper.Arrival`), so they may come
/// in any order, and what is one place is what the timeline has as one (`BurstKey.Destination`).
///
/// **What a figure claims.** A figure is exact when every connection it counts was: that it happened, whose it was and,
/// for a sum, how much it carried (`ConnectionCoverage`). One connection only sampled, or one with no count, makes it a
/// lower bound, which the list's words say with "at least" (`Sentence.serviceTotals`). So does anything Sight may have
/// missed in the time the figure is over, or has not read yet, by the rule the day's ledger has too (`CoveredTime`;
/// the lead's ruling on the feed's review): the day, or for a session the time it has run (`totals(of:during:)`), each
/// until the moment the day is asked for. **Today** is the day the caller gives the start of: a connection that was
/// over before it, or only found gone in it, counts nowhere here.
///
/// The inputs are read whole each time, since a source gives the day whole each time: so a clock set back or a new day
/// needs nothing done here.
public struct ActorsToday: Sendable {
    /// How far the streams have been read, or `nil` when the inputs do not say.
    public let watermark: Watermark?

    /// Every actor that connected, in the order of each one's first record.
    public let actors: [ActorToday]

    /// The person's connections that Sight read as macOS's from the process table as it stands, all added up as one
    /// actor's, or `nil` when there were none.
    ///
    /// These and `looksLikeMacOS` go by each connection, not by its actor: a source can give every program of macOS one
    /// identifier, whatever each connection was read on.
    let readAsMacOS: ActorToday?

    /// The rest of macOS's: the person's connections of what only looks like part of macOS (`Subject.actorPhrase`), all
    /// added up as one actor's, or `nil` when there were none. So are all of macOS's on a day that was only looked at,
    /// since a source that looks never says that a process answers for itself.
    let looksLikeMacOS: ActorToday?

    /// The end of the latest gap in either stream, or `nil` when there was none: quiet is never counted from before it
    /// (`IdleRule`).
    public let latestGapEnd: Date?

    /// The end of every gap in the process stream: the moments of the looks that found which processes had started or
    /// exited unseen. A gap in the connection stream alone hides no process.
    let processGapEnds: Set<Date>

    /// Whether connections may have been made in the day that Sight did not see, or has not read yet.
    let mayHaveMissed: Bool

    /// How far the connection stream was read, as the day's ledger has it of the same inputs (`LedgerReading`): the
    /// latest moment a watermark gave, since what was read once stays read, or why none did.
    let readThrough: Observed<Date>

    /// Whether the connections were read less far than the moment the day is asked for (`CoveredTime.isBehind`), so
    /// that some made since may not be in any figure here.
    let isBehind: Bool

    /// When the day began.
    let dayStart: Date

    /// The moment the day is asked for, by the reader's own clock.
    private let moment: Date

    /// When a connection could have been missed, in the day or not.
    private let unseen: UnseenTime

    /// Where each actor is among `actors`.
    private let places: [BurstKey.Subject: Int]

    /// Adds up the inputs of the day that began at `dayStart` (`AgentsReading.dayStart`), which may come in any order.
    ///
    /// `connections` are what the day's sources can know (`AgentsReading.connections`): whether a port of this Mac is
    /// counted goes by it (`ConnectionSum.hasNames`), so that a row says what the page it opens does.
    ///
    /// `moment` is the one the reader asks at, by its own clock, as a ledger's day is asked for
    /// (`DestinationLedger.day(at:)`). It is never a watermark's now: that is the source's, and a source that has
    /// stopped says nothing more.
    public init(
        _ inputs: some Sequence<BurstGrouper.Input>,
        dayStart: Date,
        connections: AgentSessionReading.Connections,
        at moment: Date
    ) {
        self.init(inputs, dayStart: dayStart, connections: connections, at: moment, configuration: .standard)
    }

    /// Adds up a day's inputs as a grouper with this configuration reads them: only its allowance is used.
    init(
        _ inputs: some Sequence<BurstGrouper.Input>,
        dayStart: Date,
        connections: AgentSessionReading.Connections,
        at moment: Date,
        configuration: BurstGrouper.Configuration
    ) {
        let inputs = Array(inputs)
        let gaps = inputs.compactMap(\.gap)
        let watermarks = inputs.compactMap(\.watermark)
        let watermark = watermarks.last
        let readThrough = LedgerReading(watermarks).value
        let unseen = UnseenTime(inputs)
        let time = CoveredTime(dayStart: dayStart)
        let isBehind = time.isBehind(readThrough: readThrough, at: moment)
        let mayHaveMissed = time.mayHaveMissed(unseen) || isBehind
        self.watermark = watermark
        self.dayStart = dayStart
        self.moment = moment
        self.readThrough = readThrough
        self.isBehind = isBehind
        self.unseen = unseen
        self.mayHaveMissed = mayHaveMissed
        processGapEnds = Set(gaps.filter { $0.stream == .processes }.map(\.gap.to))
        latestGapEnd = gaps.map(\.gap.to).max()
        let (followed, latestGap) = Self.follow(inputs, dayStart: dayStart)
        let today = followed.filter { $0.isInDay(from: dayStart) }
        let none = ConnectionSum(hasNames: connections.canName)
        func added(_ connections: [FollowedConnection], by key: (Subject) -> some Hashable) -> [ActorToday] {
            Self.actors(of: connections, by: key, from: none, missed: mayHaveMissed) { connection in
                watermark.map {
                    connection.isOpenNow(at: $0, latestGap: latestGap, allowance: configuration.talkingAllowance)
                } ?? false
            }
        }
        actors = added(today) { BurstKey.Subject($0) }
        let system = today.filter { $0.record.subject.kind == .system && $0.record.subject.account == .person }
        readAsMacOS = added(system.filter { $0.record.subject.basis.strength == .observed }) { _ in true }.first
        looksLikeMacOS = added(system.filter { $0.record.subject.basis.strength != .observed }) { _ in true }.first
        places = Dictionary(
            actors.enumerated().map { (BurstKey.Subject($0.element.subject), $0.offset) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    /// Follows every connection through its records, in the order the grouper reads them, and finds the latest gap in
    /// the connection stream.
    private static func follow(
        _ inputs: [BurstGrouper.Input],
        dayStart: Date
    ) -> (connections: [FollowedConnection], latestGap: ObservationGap?) {
        let gaps = inputs.compactMap(\.gap).filter { $0.stream == .connections }.map(\.gap)
        var followed: [FollowedConnection] = []
        var places: [ConnectionID: Int] = [:]
        var latestGap: ObservationGap?
        let order = inputs.indices
            .compactMap { BurstGrouper.Arrival(inputs[$0], at: $0) }
            .sorted { $0.comesBefore($1) }
        for (number, arrival) in order.enumerated() {
            switch inputs[arrival.offset] {
            case let .connection(record):
                if let place = places[record.id] {
                    followed[place].follow(record, order: number)
                } else {
                    places[record.id] = followed.count
                    followed.append(FollowedConnection(record, order: number, dayStart: dayStart, gaps: gaps))
                }
            case let .gap(gap):
                // Only a gap of the connection stream has a moment (`Input.moment`), so only one comes here.
                if latestGap.map({ $0.from <= gap.gap.from }) ?? true {
                    latestGap = gap.gap
                }
            case .watermark, .lookedOnly:
                break
            }
        }
        return (followed, latestGap)
    }

    /// An actor's connections today, of the same session and account, or `nil` when it made none.
    public func actor(_ subject: Subject) -> ActorToday? {
        places[BurstKey.Subject(subject)].map { actors[$0] }
    }

    /// Where an actor's open connection goes now (`ActorToday.talkingTo`), or `nil` when none is open, or none that is
    /// let through. It is `nil` too while the connections are read less far than now (`isBehind`): what was open when
    /// they were last read may have closed since, so nobody is then said to be talking to anyone.
    public func talkingTo(_ subject: Subject) -> Destination? {
        isBehind ? nil : actor(subject)?.talkingTo
    }

    /// Where an actor's open connection inside this Mac goes, by the same rules: who it is talking to while the Mac has
    /// no network path.
    func talkingToThisMac(_ subject: Subject) -> Destination? {
        isBehind ? nil : actor(subject)?.talkingToThisMac
    }

    /// What a session's connections add up to over the part of the day it has run for, or `nil` when it made none. They
    /// are lower bounds where Sight may have missed something in that time (`CoveredTime`): a session that began after
    /// the day's gaps, or was found gone before them, was seen whole. Of a session that began before the day they are
    /// today's part, and say so (`ServiceTotals.isTodaysPart`), as its page does.
    public func totals(of subject: Subject, during life: LedgerScope.Life) -> ServiceTotals? {
        actor(subject).map { actor in
            ServiceTotals(
                actor.sum.missingSome(mayHaveMissed(during: life)),
                isSession: actor.subject.session != nil,
                isTodaysPart: life.start.isBefore(dayStart)
            )
        }
    }

    /// Whether connections may have been made in the part of the day a session has run for that Sight did not see, or
    /// has not read yet.
    func mayHaveMissed(during life: LedgerScope.Life) -> Bool {
        let time = CoveredTime(dayStart: dayStart, life: life)
        return time.mayHaveMissed(unseen) || time.isBehind(readThrough: readThrough, at: moment)
    }

    /// One actor's connections, as they are added up.
    private struct Share {
        /// The actor as the latest record names it, and where that record is among the records.
        var subject: Subject
        var order: Int
        var sum: ConnectionSum
        var isOnlineNow = false
        /// Of the connections open now that the policy lets through, the one that was active last.
        var talking: FollowedConnection?
        /// The same of those that stay on this Mac.
        var talkingHere: FollowedConnection?
        var latestActivity: Date
        var latestSeen: Date?
        var movesUncounted = false

        /// Takes in a connection that is open now.
        mutating func noteOpen(_ connection: FollowedConnection) {
            isOnlineNow = true
            guard connection.isLetThrough else { return }
            func last(_ one: FollowedConnection?) -> FollowedConnection {
                one.flatMap { connection.wasActive(after: $0) ? nil : $0 } ?? connection
            }
            talking = last(talking)
            if connection.record.destination.isThisMac {
                talkingHere = last(talkingHere)
            }
        }
    }

    /// Each actor's connections, added to `none`, the sum of no connection. Those of one key are one actor's.
    private static func actors<Key: Hashable>(
        of followed: [FollowedConnection],
        by key: (Subject) -> Key,
        from none: ConnectionSum,
        missed: Bool,
        isOpenNow: (FollowedConnection) -> Bool
    ) -> [ActorToday] {
        var shares: [Share] = []
        var places: [Key: Int] = [:]
        for connection in followed {
            let subject = connection.record.subject
            let place = places[key(subject)] ?? shares.count
            if place == shares.count {
                places[key(subject)] = place
                shares.append(Share(
                    subject: subject,
                    order: connection.order,
                    sum: none,
                    latestActivity: connection.latestActivity
                ))
            }
            shares[place].sum.add(connection)
            shares[place].latestActivity = max(shares[place].latestActivity, connection.latestActivity)
            shares[place].latestSeen = [shares[place].latestSeen, connection.latestSeen].compactMap(\.self).max()
            if connection.order > shares[place].order {
                shares[place].order = connection.order
                shares[place].subject = subject
            }
            if isOpenNow(connection) {
                shares[place].noteOpen(connection)
            }
            shares[place].movesUncounted = shares[place].movesUncounted || connection.movesUncounted
        }
        return shares.map {
            ActorToday(
                subject: $0.subject,
                sum: $0.sum,
                missed: missed,
                isOnlineNow: $0.isOnlineNow,
                talkingTo: $0.talking?.record.destination,
                talkingToThisMac: $0.talkingHere?.record.destination,
                latestActivity: $0.latestActivity,
                latestSeen: $0.latestSeen,
                movesUncounted: $0.movesUncounted
            )
        }
    }
}

private extension BurstGrouper.Input {
    var gap: StreamGap? {
        guard case let .gap(gap) = self else { return nil }
        return gap
    }

    var watermark: Watermark? {
        guard case let .watermark(mark) = self else { return nil }
        return mark
    }
}

extension ActorsToday: PlaceholderPrinting {
    /// A fixed placeholder. The names are never printed.
    public static let placeholder = "<actors today>"
}
