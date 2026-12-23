// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsSessions
import SightCore

/// One session going on, as its source gives it to the Agents list: everything of an `AgentRun` but whether it is
/// working, which waits on the session's connections.
///
/// The session engine is not told of connections, so a reader adds each session's latest one to its activity before it
/// asks whether the session is idle (the lead's rulings on M2-07; Q23 on M2-12). `run(today:at:countedSince:)` is that
/// step, the same for every source. A source gives only sessions going on: an ended one has no row (ruling Q17), and
/// while observing has stopped none is known to be going on (`SessionSnapshot.notObservedSince`).
///
/// Its times are on the stream's clock, the one `IdleRule` reads. It is not `Codable`: it is made again from the
/// session's records.
public struct OngoingSession: Sendable, Equatable {
    /// The agent or bot, with the session.
    public let subject: Subject

    /// Where it works.
    public let project: AgentRun.Project

    /// When it began, or since when Sight has seen it: the session's first sighting either way.
    public let start: AgentRun.Start

    /// Its activity as the session engine noted it, without its connections.
    public let activity: SessionActivity

    /// The end of the latest gap in observation it may have been going on during, or `nil` when there is none.
    public let latestGapEnd: Date?

    /// How long it was active today until it last went quiet, or why that is not known. Said only while it is idle.
    public let activeToday: Figure<Duration>

    /// What suggests that it runs unattended, or `nil` when the registry said nothing about its agent.
    public let unattended: UnattendedEvidence?

    /// How far the widest of what it listens on can be reached from, or why that is not known.
    public let exposure: Observed<AgentRun.Reach>

    /// What tells it from another session of its agent, which orders two rows that nothing else does (ruling Q17), or
    /// `nil` where the source has no such thing: demo mode's sessions have no root of the engine's.
    public let tellApart: SessionTellApart?

    /// Makes a session from what its source knows of it.
    public init(
        subject: Subject,
        project: AgentRun.Project,
        start: AgentRun.Start,
        activity: SessionActivity,
        latestGapEnd: Date? = nil,
        activeToday: Figure<Duration> = Figure(notKnown: .notReported),
        unattended: UnattendedEvidence? = nil,
        exposure: Observed<AgentRun.Reach> = .unknown(.notCovered),
        tellApart: SessionTellApart? = nil
    ) {
        self.subject = subject
        self.project = project
        self.start = start
        self.activity = activity
        self.latestGapEnd = latestGapEnd
        self.activeToday = activeToday
        self.unattended = unattended
        self.exposure = exposure
        self.tellApart = tellApart
    }

    /// The run, once the latest moment one of its connections opened, closed or carried more is counted as activity
    /// (`ActorToday.latestActivity`), or a refusal of parts that cannot be right (`AgentRun`).
    ///
    /// Whether it is idle is asked only when Sight would know that something moved (the lead's ruling on the feed's
    /// review): the connection stream has been read, its source counts what every connection carries, and none of the
    /// session's connections is still going with no count (`ActorToday.movesUncounted`). Otherwise its idleness is not
    /// covered, and the row says how long it has run and nothing about working or idle.
    ///
    /// The quiet is measured to the moment the streams have been read through (`Watermark.readThrough`), never past
    /// it, and never from before a gap in either or from before the connections were counted: what was not seen is not
    /// known to be quiet. A moment ahead of that is read as at it (`IdleRule`), which can only keep the session from
    /// reading as idle.
    ///
    /// `countedSince` is the reading's (`AgentsReading.connectionsCountedSince`).
    public func run(
        today: ActorsToday,
        at watermark: Watermark,
        countedSince: Observed<Date>
    ) throws(AgentsInputRefusal) -> AgentRun {
        var activity = activity
        let actor = today.actor(subject)
        if watermark.connections.isKnown {
            activity.cover(.connection)
            if let actor {
                activity.note(ActivityEvidence(kind: .connection, moment: actor.latestActivity))
            }
        }
        var idleness = SessionIdleness.notCovered
        if watermark.connections.isKnown, case let .known(counted) = countedSince, actor?.movesUncounted != true {
            idleness = IdleRule.idleness(
                of: activity,
                firstSeen: start.firstSeen,
                latestGapEnd: [latestGapEnd, today.latestGapEnd, counted].compactMap(\.self).max(),
                now: watermark.readThrough
            )
        }
        let isWorking: AgentRun.Activity = switch idleness {
        case .notCovered: .notCovered
        case .notIdle: .working
        case let .idle(since): .idle(since: since, activeToday: activeToday)
        }
        return try AgentRun(
            subject: subject,
            project: project,
            start: start,
            activity: isWorking,
            lastActive: activity.lastActive,
            unattended: unattended,
            exposure: exposure
        )
    }
}

extension OngoingSession: PlaceholderPrinting {
    /// A fixed placeholder. The names are never printed.
    public static let placeholder = "<ongoing session>"
}

extension AgentRun.Start {
    /// The session's first sighting, whether or not that is when it began.
    var firstSeen: Date {
        switch self {
        case let .began(date), let .seenSince(date): date
        }
    }
}

private extension SessionActivity {
    /// The latest moment noted of any kind: the moment the idle rule reads. Not covered when no kind is, and not
    /// reported when one is and nothing was noted.
    var lastActive: Observed<Date> {
        let kinds = ActivityKind.allCases.map(latest)
        let moments = kinds.compactMap { kind -> Date? in
            if case let .known(moment) = kind {
                moment
            } else {
                nil
            }
        }
        if let latest = moments.max() {
            return .known(latest)
        }
        return .unknown(kinds.contains(where: \.isKnown) ? .notReported : .notCovered)
    }
}
