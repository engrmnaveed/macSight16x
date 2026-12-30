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

    /// What it runs inside now, or `notKnown` where the source does not say, as demo mode's does not.
    public let host: AgentRun.Host

    /// Which of the day's actors the app is that it runs inside, while that app's process runs: what gives the app its
    /// mark (`AgentsInside`). It is told by where the app's bundle is, and never by its name. `nil` where no app hosts
    /// it, where the app has exited or has made no connection in the day, and where the source does not say.
    public let hostApp: ActorID?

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
        host: AgentRun.Host = .notKnown,
        hostApp: ActorID? = nil,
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
        self.host = host
        self.hostApp = hostApp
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
    /// **Idle** is said only when Sight knows that nothing moved (the lead's ruling on the feed's review): the
    /// connection stream has been read, its source counts what every connection carries, and none of the session's
    /// connections is still going with no count (`ActorToday.movesUncounted`). The quiet is measured to the moment the
    /// streams have been read through (`Watermark.readThrough`), never past it, and never from before a gap in either
    /// or from before the connections were counted: what was not seen is not known to be quiet.
    ///
    /// **Working** is said only when something was seen in the last five minutes (the lead's ruling on the feed's
    /// check): the session beginning, a process of it starting or exiting, or a connection of it opening, closing or
    /// carrying more. What the look that ends a gap finds is not that. It needs the connection stream to be read; once
    /// it is, one sighting of either kind is enough, whatever else went unseen. With the stream not read neither is
    /// said (ruling Q23).
    ///
    /// Neither is said where the source counts nothing (the lead's rulings N1 and N2 on M2-14): a look sees that a
    /// program runs and that a connection is open, and no work. Nor while the connections are read less far than now
    /// (`ActorsToday.isBehind`): what was open or quiet when they were last read may have changed since.
    ///
    /// Otherwise the row says how long it has run and nothing of the two. A moment ahead of how far the streams were
    /// read is taken as at it. `countedSince` is the reading's (`AgentsReading.connectionsCountedSince`).
    public func run(
        today: ActorsToday,
        at watermark: Watermark,
        countedSince: Observed<Date>
    ) throws(AgentsInputRefusal) -> AgentRun {
        let actor = today.actor(subject)
        let isSeenLately = isSeen(in: today, within: IdleRule.quietLimit, of: watermark.readThrough)
        let isRead = watermark.connections.isKnown && !today.isBehind
        var activity = activity
        if isRead {
            activity.cover(.connection)
            if let actor {
                activity.note(ActivityEvidence(kind: .connection, moment: actor.latestActivity))
            }
        }
        var idleness = SessionIdleness.notCovered
        if isRead, case let .known(counted) = countedSince, actor?.movesUncounted != true {
            idleness = IdleRule.idleness(
                of: activity,
                firstSeen: start.firstSeen,
                latestGapEnd: [latestGapEnd, today.latestGapEnd, counted].compactMap(\.self).max(),
                now: watermark.readThrough
            )
        }
        let state: AgentRun.Activity = switch idleness {
        case let .idle(since): .idle(since: since, activeToday: activeToday)
        case .notIdle, .notCovered: isRead && countedSince.isKnown && isSeenLately ? .working : .notCovered
        }
        return try AgentRun(
            subject: subject,
            project: project,
            host: host,
            start: start,
            activity: state,
            // With its idleness not covered the latest moment noted is the last Sight saw, not the last it was active.
            lastActive: idleness == .notCovered ? .unknown(.notCovered) : activity.lastActive,
            unattended: unattended,
            exposure: exposure
        )
    }

    /// Whether something of the session was seen in the last so many seconds before a moment: what its source noted, a
    /// connection's latest moment seen, or its beginning, where Sight saw it begin.
    ///
    /// The session engine notes what the look that ends a gap in the process stream finds, a process, an exit or the
    /// whole session, at the gap's end. When that happened is not known, so a moment noted there is not one seen.
    private func isSeen(in today: ActorsToday, within limit: TimeInterval, of now: Date) -> Bool {
        var moments = [today.actor(subject)?.latestSeen].compactMap(\.self)
        if case let .known(noted) = activity.lastActive {
            let gapEnds = today.processGapEnds.union([latestGapEnd].compactMap(\.self))
            if !gapEnds.contains(where: { abs(noted.timeIntervalSince($0)) <= Self.sameMoment }) {
                moments.append(noted)
            }
        }
        if case let .began(date) = start {
            moments.append(date)
        }
        return moments.contains { now.timeIntervalSince($0) <= limit }
    }

    /// How many seconds apart one moment can read that came by two ways: from the session engine, and as a gap the
    /// store kept. Each way has its own difference between two clocks, which are read one after the other, and on a
    /// busy Mac some time goes by between the two. This is far more than that, and less than two looks are apart. What
    /// was seen so soon after a gap goes untold with it, which takes a "Working" away and never gives one.
    static let sameMoment: TimeInterval = 0.5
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
