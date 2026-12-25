// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
import SightFlows

/// The sessions of agents and bots that go on now: as the session engine has them, under the identifiers that the
/// store gave them, which are those of their connections.
///
/// It is as new as the older of the two it is made of. So each time a page has read its day it takes the engine's
/// snapshot, after that and not before (`DayTelling.sessionsGoingOn(in:personUserID:)`).
public struct SessionsGoingOn: Sendable {
    /// The sessions, or why they are not known. Neither reason says that there is none:
    ///
    /// - `notCovered` where nothing looks for sessions, as when the service that does could not start;
    /// - `notReported` before it has looked for the first time, and while it has stopped observing: one that went on
    ///   then may be over.
    ///
    /// That there are none here is not yet that none runs: `isNone` says that.
    public let sessions: Observed<[OngoingSession]>

    /// How many more go on that the store gave no row of. A new one has none for some fifteen seconds after it was
    /// first seen, and comes with a later read. Of a day with more sessions than are read of one, those first seen the
    /// longest ago are left out at every read.
    public let notStored: Int

    /// How many go on in another person's login on this Mac. They are in neither of the above, and nothing more is told
    /// of them. While there is one, it is not true that no agent runs. Zero too where the sessions are not known.
    public let inOtherAccounts: Int

    /// Whether every program that ran before Sight's first look has been asked who signed it. An agent is known by
    /// that, so until then one may run that is in none of the above. It is `false` for some time after each start, and
    /// wherever the sessions are not known. It is `false` again from a new registry file, or an answer of the person's
    /// that changes what is known as an agent, until every running program was worked out by it: about a quarter of a
    /// second.
    ///
    /// When it turns `true` no session changes, so the engine sends no event: ask for its snapshot again
    /// (`SessionSnapshot.changeCount` rises).
    public let firstPassEnded: Bool

    /// Whether Sight has looked and found no session that goes on, in the person's account or in another's. Only then
    /// may a page say so.
    public var isNone: Bool {
        guard case let .known(sessions) = sessions else { return false }
        return firstPassEnded && sessions.isEmpty && notStored == 0 && inOtherAccounts == 0
    }
}

private extension SessionsGoingOn {
    /// Those of which nothing is known, and why.
    init(notKnown reason: UnknownReason) {
        self.init(sessions: .unknown(reason), notStored: 0, inOtherAccounts: 0, firstPassEnded: false)
    }
}

extension SessionsGoingOn: PlaceholderPrinting {
    /// A fixed placeholder. The names are never printed.
    public static let placeholder = "<sessions going on>"
}

public extension DayTelling {
    /// The sessions going on by the session engine's latest snapshot, or by none where the app has no session service.
    ///
    /// Take the snapshot after this telling came, anew for each one. An older one can lack a session that began since,
    /// and `isNone` would then be `true` while this day has a session that started in it.
    ///
    /// Who a session is, when it was first seen and what it is told by come from the store, as its connections do. That
    /// it goes on, where it works and what was noted of it come from the engine. All times are the Mac's clock's, as
    /// the day's are.
    ///
    /// `personUserID` is the user ID of the person whose day it is. Of a session in another person's login nothing is
    /// told but that there is one (`SessionsGoingOn.inOtherAccounts`): not even by how a project of the person's is
    /// named. One that runs as root or as a service account, or whose user is not known, is told as the person's.
    func sessionsGoingOn(in snapshot: SessionSnapshot?, personUserID: UInt32) -> SessionsGoingOn {
        guard let snapshot else { return SessionsGoingOn(notKnown: .notCovered) }
        guard let observed = snapshot.observedThrough, snapshot.notObservedSince == nil else {
            return SessionsGoingOn(notKnown: .notReported)
        }
        let running = snapshot.sessions.filter { session in
            !session.life.isEnded && session.accountKind(personUserID: personUserID) != .anotherLogin
        }
        let labels = ProjectNaming.labels(for: running.compactMap(\.project.finding.folder))
        let given = running.compactMap { session in
            stored?.ongoing(
                session, label: session.project.finding.folder.flatMap { labels[$0] }, at: observed
            )
        }
        return SessionsGoingOn(
            sessions: .known(given),
            notStored: running.count - given.count,
            inOtherAccounts: snapshot.goingOnInAnotherLogin(personUserID: personUserID),
            firstPassEnded: snapshot.firstPassEnded
        )
    }

    /// The day's sessions whose program is a browser by the list that names the actors, those that are over included.
    /// Where one of them connected is not kept.
    var browserSessions: Set<SessionID> {
        stored?.browsers ?? []
    }
}

/// What a telling of a stored day knows of the day's sessions.
struct StoredSessions: Sendable {
    /// Those whose program is a browser.
    let browsers: Set<SessionID>
    /// Each session by its root.
    private let rows: [SessionRoot: FlowSessionRecord]
    private let names: DayNames
    /// What the store's times are told by.
    private let clock: DayClock
    /// The Mac's clock less the session engine's, in seconds. The engine's times are those of the stream it reads,
    /// which the store moves by the offset of its run.
    private let engineOffset: Double

    /// Those of a day by its runs: the session engine reads its stream since Sight started, so its clock is that of
    /// this start's latest run. Before there is one, it is the Mac's. The last start's run may still be there then,
    /// with no end, and its clock is not the engine's.
    init(_ frame: FlowDayFrame, by clock: DayClock, names: DayNames) {
        let sessions = frame.sessions.sessions
        rows = Dictionary(sessions.map { ($0.session.root, $0) }, uniquingKeysWith: { first, _ in first })
        browsers = Set(sessions.filter { names.browsers.standing(of: $0.session.rootProgram).isBrowser }.map(\.id))
        self.names = names
        self.clock = clock
        let latest = frame.runs.filter { frame.runsOfThisStart.contains($0.id) }
            .max { $0.run.started < $1.run.started }
        engineOffset = latest.map { $0.run.streamOffset + clock.ahead } ?? 0
    }

    /// A session of the engine's under the store's identifiers, or `nil` where the store has no row of it, or one that
    /// no page can say.
    func ongoing(_ session: AgentSession, label: ProjectLabel?, at observed: Date) -> OngoingSession? {
        guard let row = rows[session.root], let subject = try? Subject.stored(
            StoredActor(id: row.actorID, actor: row.session.actor, session: row.id, rule: session.root.rule),
            strength: session.strength,
            rootRunning: .known(session.life == .running(heldOpenBy: .root)),
            names: names
        ) else { return nil }
        let firstSeen = clock.shown(row.session.firstSeen)
        return OngoingSession(
            subject: subject,
            project: AgentRun.Project(session.project.finding, label: label),
            start: row.session.firstSeenIsStart ? .began(firstSeen) : .seenSince(firstSeen),
            activity: session.activity.moved(by: engineOffset),
            latestGapEnd: session.gaps.latest.map { $0.to + engineOffset },
            unattended: session.unattended(at: observed),
            tellApart: SessionTellApart(root: session.root, project: label, host: session.host)
        )
    }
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
