// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// A day as the Agents list, Glance and the Now view have it: its connections added up, its agents and bots as rows,
/// and the moment a length of time ends at, all of one reading and one moment.
///
/// It is the one step from what a source gives to what the three places say, so that none can call an agent idle that
/// another calls working.
///
/// **While the connections are read less far than now** (`ActorsToday.isBehind`) no agent is said to be working or
/// idle: what was open or quiet when they were last read may have changed since. A row then says how long its agent has
/// run and no more. That rests on the processes alone, so the length ends where those were read through.
///
/// **On a day of looks** (`isOfLooks`), which every day is with no system extension, nothing counts what a connection
/// carries. Sight then sees that a program runs and that a connection of it was open at the last look. It sees no
/// talk, no work and no idleness, so none of the three places says any of them (the lead's rulings N1 and N2 on M2-14).
public struct ListedDay: Sendable {
    /// What every actor's connections add up to today.
    public let today: ActorsToday

    /// The agents and bots going on, in the Agents list's order.
    public let runs: [ListedRun]

    /// How many sessions were left out because their parts cannot be right.
    public let refused: Int

    /// The moment a length of time ends at: nothing past it was read, so none that reaches further is said.
    public let now: Date

    /// Whether connections are only looked at now and then, and nothing counts what each carries.
    ///
    /// It is asked of what the source can know and never of the rows: a row with no amount may be of a connection that
    /// has only just opened. This is the one place that decides it.
    public let isOfLooks: Bool

    /// Whether both streams were read as far as the moment the day is asked for, but for the two minutes allowed
    /// (`CoveredTime.isBehind`), so that who runs or works now can be counted. That an agent runs is told by the
    /// processes, and that it works by the connections. On a day that came without its connections (`closed`) the
    /// processes alone are asked, since nobody is then said to work.
    public let isCurrent: Bool

    /// Whether how many run or work now can be said: both streams were read up to now, and every one that runs in the
    /// person's account has a row (`SessionsGoingOn.hasEvery`).
    public let canBeCounted: Bool

    /// Why the day came without its past connections, or `nil` when it has them (`AgentsReading.closed`).
    public let closed: PastClosed?

    /// Whether the connections were read less far than the moment the day is asked for (`ActorsToday.isBehind`), so
    /// that nothing is said of now. A day that came without them has none to be behind.
    public var isBehind: Bool {
        closed == nil && today.isBehind
    }

    /// The day of a reading, asked for at `moment` by the reader's own clock.
    public init(_ reading: AgentsReading, at moment: Date) {
        self.init(
            reading.sessions,
            today: ActorsToday(
                reading.ledger, connections: reading.connections, at: moment,
                agentsInside: AgentsInside(reading.sessions)
            ),
            countedSince: reading.connectionsCountedSince,
            closed: reading.closed,
            hasEvery: reading.goingOn.hasEvery,
            at: moment
        )
    }

    /// The day of one session's page, whose only row is that session, as the list has it.
    public init(_ reading: AgentSessionReading, at moment: Date) {
        var ledger = ActorsLedger(dayStart: reading.dayStart, treatedAsBrowsers: [])
        ledger.hasUnreadable = reading.hasUnreadable
        // Of a session treated as a browser the reading has no place to begin with.
        ledger.apply(reading.inputs)
        self.init(
            [reading.session],
            today: ActorsToday(ledger, connections: reading.connections, at: moment),
            countedSince: reading.connectionsCountedSince,
            closed: reading.closed,
            hasEvery: true,
            at: moment
        )
    }

    private init(
        _ sessions: [OngoingSession],
        today: ActorsToday,
        countedSince: Observed<Date>,
        closed: PastClosed?,
        hasEvery: Bool,
        at moment: Date
    ) {
        // With no watermark nothing says how far the streams were read, so no connection is taken as evidence.
        let watermark = today.watermark ?? Watermark(
            connections: .unknown(.notReported),
            processes: .unknown(.notReported),
            now: moment
        )
        (runs, refused) = ListedRun.listed(sessions, today: today, at: watermark, countedSince: countedSince)
        now = switch (today.isBehind, watermark.processes) {
        case let (true, .known(read)): min(read, moment)
        case (true, .unknown), (false, _): watermark.readThrough
        }
        isOfLooks = !countedSince.isKnown
        let isCurrent = (closed != nil || watermark.connections.isKnown && !today.isBehind)
            && watermark.processes.isKnown
            && !CoveredTime(dayStart: today.dayStart).isBehind(readThrough: watermark.processes, at: moment)
        self.isCurrent = isCurrent
        canBeCounted = isCurrent && hasEvery
        self.closed = closed
        self.today = today
    }
}

extension ListedDay: PlaceholderPrinting {
    /// A fixed placeholder. The names are never printed.
    public static let placeholder = "<listed day>"
}
