// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
import SightFlows

/// What a telling of a day knows of the day's sessions (`DayTelling.sessions`): who a session is that the session
/// engine has, and which are a browser's. Whoever keeps a day keeps this with it, and not the telling.
public struct DaySessions: Sendable {
    /// The day's sessions whose program is a browser by the list that names the actors, those that are over included.
    /// Where one of them connected is not kept.
    public let browsers: Set<SessionID>

    /// Whether the list of agents that the day is named by has a bot, or `nil` where nothing said by which it is.
    public let recognizesBots: Bool?

    /// Whether that list has nobody at all, as where it could not be read. No agent is then found, and a page says why
    /// (`AgentsNotice.registryRefused`).
    public let recognizesNone: Bool

    /// What the store has of them, or `nil` where they were not read.
    private let stored: Stored?

    private struct Stored {
        /// Each session by its root.
        let rows: [SessionRoot: FlowSessionRecord]
        /// Whether these are all that the store has of the day.
        let isWhole: Bool
        let names: DayNames
        /// What the store's times are told by.
        let clock: DayClock
        /// The Mac's clock less the session engine's, in seconds. The engine's times are those of the stream it reads,
        /// which the store moves by the offset of its run.
        let engineOffset: Double
        /// The day's apps, by where each one's bundle is (`DayTeller.apps`).
        let apps: [ActorKey: ActorID]
    }

    /// Those of a day of which nothing was read, and nothing said what it would be named by, as demo mode's.
    static let notRead = DaySessions()

    /// Those of a day whose sessions were not read: its store did not open, or could not be read yet, or its source
    /// says at the most which `browsers` there are. No session of the engine's then has a row, and none gets one while
    /// that is so. That `names` recognize nobody is known all the same: that no session goes on does not then say that
    /// no agent runs.
    init(browsers: Set<SessionID> = [], notReadBy names: DayNames? = nil) {
        self.browsers = browsers
        (recognizesBots, recognizesNone, stored) = (names?.recognizesBots, names?.recognizesNone ?? false, nil)
    }

    /// Those of a day by its runs: the session engine reads its stream since Sight started, so its clock is that of
    /// this start's latest run. Before there is one, it is the Mac's. The last start's run may still be there then,
    /// with no end, and its clock is not the engine's. `apps` are those that connected in the day.
    init(_ frame: FlowDayFrame, by clock: DayClock, names: DayNames, apps: [ActorKey: ActorID]) {
        let sessions = frame.sessions.sessions
        let latest = frame.runs.filter { frame.runsOfThisStart.contains($0.id) }
            .max { $0.run.started < $1.run.started }
        browsers = Set(sessions.filter { names.browsers.standing(of: $0.session.rootProgram).isBrowser }.map(\.id))
        recognizesBots = names.recognizesBots
        recognizesNone = names.recognizesNone
        stored = Stored(
            rows: Dictionary(sessions.map { ($0.session.root, $0) }, uniquingKeysWith: { first, _ in first }),
            // One whose rule is not known is not found by the root the engine has for it.
            isWhole: frame.sessions.unreadable == 0 && !frame.sessions.isCut
                && sessions.allSatisfy(\.session.rootProgram.recognizedBy.isKnown),
            names: names,
            clock: clock,
            engineOffset: latest.map { $0.run.streamOffset + clock.ahead } ?? 0,
            apps: apps
        )
    }

    /// Whether the day's sessions were read. Where they were not, one that goes on is never listed.
    public var wereRead: Bool {
        stored != nil
    }

    /// Whether every one that the store has of the day was read, so that one that goes on and is not here has no row
    /// yet. Not so where one could not be read, or not by what rule its agent was recognized, nor where there are more
    /// than are read of a day.
    public var wereAllRead: Bool {
        stored?.isWhole ?? false
    }

    /// A moment of the session engine's, by the Mac's clock.
    func shown(_ moment: Date) -> Date {
        moment + (stored?.engineOffset ?? 0)
    }

    /// A session of the engine's under the store's identifiers, or `nil` where the store has no row of it, or one that
    /// no page can say.
    func ongoing(_ session: AgentSession, label: ProjectLabel?, at observed: Date) -> OngoingSession? {
        guard let stored, let row = stored.rows[session.root], let subject = try? Subject.stored(
            StoredActor(id: row.actorID, actor: row.session.actor, session: row.id, rule: session.root.rule),
            strength: session.strength,
            rootRunning: .known(session.life == .running(heldOpenBy: .root)),
            names: stored.names
        ) else { return nil }
        let firstSeen = stored.clock.shown(row.session.firstSeen)
        return OngoingSession(
            subject: subject,
            project: AgentRun.Project(session.project.finding, label: label),
            host: AgentRun.Host(of: session, apps: stored.names.apps),
            hostApp: session.runningHostBundle.flatMap { stored.apps[ActorKey(of: .app(bundlePath: $0))] },
            start: row.session.firstSeenIsStart ? .began(firstSeen) : .seenSince(firstSeen),
            activity: session.activity.moved(by: stored.engineOffset),
            latestGapEnd: session.gaps.latest.map { $0.to + stored.engineOffset },
            unattended: session.unattended(at: observed),
            tellApart: SessionTellApart(root: session.root, project: label, host: session.host)
        )
    }

    /// Why no place is kept of a session, where none is, by the program that is stored of it and the list of browsers
    /// that the day is named by.
    func unkeptPlaces(of session: SessionID) -> UnkeptPlaces {
        guard let stored, let row = stored.rows.values.first(where: { $0.id == session }) else { return .noReasonNow }
        return UnkeptPlaces(stored.names.browsers.standing(of: row.session.rootProgram))
    }
}

extension DaySessions: PlaceholderPrinting {
    /// A fixed placeholder. The names are never printed.
    public static let placeholder = "<day sessions>"
}

private extension AgentRun.Project {
    /// What is known of a session's project, by the label it has among those shown with it. A name in which nothing can
    /// be read says no more than that where it works is not known.
    init(_ finding: ProjectFinding, label: ProjectLabel?) {
        self = switch finding {
        case .project: label?.name.map { .named(ObservedString($0), parent: label?.parent.map(AgentRun.Parent.init)) }
            ?? .notKnown
        case .noProject: .none
        case .notKnown: .notKnown
        }
    }
}

private extension AgentRun.Parent {
    init(_ parent: ProjectParent) {
        self = switch parent {
        case let .named(name): .named(ObservedString(name))
        case .homeFolder: .homeFolder
        }
    }
}

private extension SessionActivity {
    /// The same with every moment some seconds later.
    func moved(by seconds: Double) -> SessionActivity {
        var moved = SessionActivity(covering: Set(ActivityKind.allCases.filter { latest($0).isKnown }))
        for kind in ActivityKind.allCases {
            if case let .known(.some(moment)) = latest(kind) {
                moved.note(ActivityEvidence(kind: kind, moment: moment + seconds))
            }
        }
        return moved
    }
}
