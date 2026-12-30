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
/// missed in the time the figure is over, has not read yet, or could not read, by the rule the day's ledger has too
/// (`CoveredTime`; the lead's ruling on the feed's review): the day, or for a session the time it has run
/// (`totals(of:during:)`), each until the moment the day is asked for. **Today** is the day the caller gives the start
/// of: a connection that was over before it, or only found gone in it, counts nowhere here.
///
/// It is what an `ActorsLedger` holds as of a moment. A page over the store keeps one from read to read, and gives it
/// only what is new. Demo mode gives the day whole each time, and has one made for each read.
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
    /// (`IdleRule`). A time in which the looks went on (`StreamGap.looksWentOn`) is none, here or in what follows: each
    /// of them still saw every program that ran, though one that stopped at its cap did not see all that was open.
    public let latestGapEnd: Date?

    /// The end of every gap in the process stream: the moments of the looks that found which processes had started or
    /// exited unseen. A gap in the connection stream alone hides no process.
    let processGapEnds: Set<Date>

    /// Whether connections may have been made in the day that Sight did not see, has not read yet, or has stored and
    /// could not read.
    let mayHaveMissed: Bool

    /// Whether some of what is stored of the day could not be read (`ActorsLedger.hasUnreadable`). Nothing says whose
    /// it was or when, so every session's totals are then the least there may have been, as the day's are.
    let hasUnreadable: Bool

    /// How far the connection stream was read, as the day's ledger has it of the same inputs (`LedgerReading`): the
    /// latest moment a watermark gave, since what was read once stays read, or why none did.
    let readThrough: Observed<Date>

    /// Whether the connections were read less far than the moment the day is asked for (`CoveredTime.isBehind`), so
    /// that some made since may not be in any figure here.
    let isBehind: Bool

    /// When the day began.
    let dayStart: Date

    /// Which of the person's apps have an agent inside now, and so the mark (`markedApps`).
    let agentsInside: AgentsInside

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
        var ledger = ActorsLedger(dayStart: dayStart)
        ledger.apply(inputs, treatedAsBrowsers: [])
        self.init(ledger, connections: connections, at: moment, agentsInside: .none, configuration: configuration)
    }

    /// What a ledger's connections add up to, by the same `connections` and `moment`. `agentsInside` says which apps
    /// agents run inside then, which changes no figure.
    public init(
        _ ledger: ActorsLedger,
        connections: AgentSessionReading.Connections,
        at moment: Date,
        agentsInside: AgentsInside = .none
    ) {
        self.init(ledger, connections: connections, at: moment, agentsInside: agentsInside, configuration: .standard)
    }

    private init(
        _ ledger: ActorsLedger,
        connections: AgentSessionReading.Connections,
        at moment: Date,
        agentsInside: AgentsInside,
        configuration: BurstGrouper.Configuration
    ) {
        self.agentsInside = agentsInside
        let time = CoveredTime(dayStart: ledger.dayStart)
        let isBehind = time.isBehind(readThrough: ledger.reading.value, at: moment)
        let mayHaveMissed = time.mayHaveMissed(ledger.unseen) || isBehind || ledger.hasUnreadable
        hasUnreadable = ledger.hasUnreadable
        watermark = ledger.watermark
        dayStart = ledger.dayStart
        self.moment = moment
        readThrough = ledger.reading.value
        self.isBehind = isBehind
        unseen = ledger.unseen
        self.mayHaveMissed = mayHaveMissed
        let unlooked = ledger.gaps.filter { !$0.looksWentOn }
        processGapEnds = Set(unlooked.filter { $0.stream == .processes }.map(\.to))
        latestGapEnd = unlooked.map(\.to).max()
        let actors = ledger.actors(
            from: ConnectionSum(hasNames: connections.canName),
            missed: mayHaveMissed,
            allowance: configuration.talkingAllowance
        )
        self.actors = actors.all
        readAsMacOS = actors.readAsMacOS
        looksLikeMacOS = actors.looksLikeMacOS
        places = Dictionary(
            actors.all.enumerated().map { (BurstKey.Subject($0.element.subject), $0.offset) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    /// An actor's connections today, of the same session and account, or `nil` when it made none.
    public func actor(_ subject: Subject) -> ActorToday? {
        places[BurstKey.Subject(subject)].map { actors[$0] }
    }

    /// Where an actor's open connections go now (`ActorToday.open`), or `nil` when none is open, or none that is let
    /// through. It is `nil` too while the connections are read less far than now (`isBehind`): what was open when they
    /// were last read may have closed since, so nobody is then said to be talking to anyone, or connected to anything.
    func open(_ subject: Subject) -> OpenPlaces? {
        isBehind ? nil : actor(subject)?.open
    }

    /// Where an actor's open connections inside this Mac go, by the same rules: what it is connected to while the Mac
    /// has no network path.
    func openHere(_ subject: Subject) -> OpenPlaces? {
        isBehind ? nil : actor(subject)?.openHere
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

    /// Whether connections may have been made in the part of the day a session has run for that Sight did not see, has
    /// not read yet, or has stored and could not read.
    func mayHaveMissed(during life: LedgerScope.Life) -> Bool {
        let time = CoveredTime(dayStart: dayStart, life: life)
        return hasUnreadable || time.mayHaveMissed(unseen) || time.isBehind(readThrough: readThrough, at: moment)
    }
}

extension ActorsToday: PlaceholderPrinting {
    /// A fixed placeholder. The names are never printed.
    public static let placeholder = "<actors today>"
}
