// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore

/// The sessions of agents and bots that go on now: as the session engine has them, under the identifiers that the
/// store gave them, which are those of their connections.
///
/// It is as new as the older of the two it is made of. So each time a day has been told, the engine is asked for its
/// snapshot, after that and not before (`RunningSessions`).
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

    /// How far the processes were read, by the Mac's clock, or why that is not known: for the reasons the sessions are
    /// not. Nothing here says that a session goes on later than that.
    public let observedThrough: Observed<Date>

    /// Whether Sight has looked and found no session that goes on, in the person's account or in another's. Only then
    /// may a page say so.
    public var isNone: Bool {
        guard case let .known(sessions) = sessions else { return false }
        return firstPassEnded && sessions.isEmpty && notStored == 0 && inOtherAccounts == 0
    }
}

public extension SessionsGoingOn {
    /// Those of a source that knows of every one that went on at a moment, and has each of them here.
    init(all sessions: [OngoingSession], at moment: Date) {
        self.init(
            sessions: .known(sessions), notStored: 0, inOtherAccounts: 0, firstPassEnded: true,
            observedThrough: .known(moment)
        )
    }
}

private extension SessionsGoingOn {
    /// Those of which nothing is known, and why.
    init(notKnown reason: UnknownReason) {
        self.init(
            sessions: .unknown(reason), notStored: 0, inOtherAccounts: 0, firstPassEnded: false,
            observedThrough: .unknown(reason)
        )
    }
}

extension SessionsGoingOn: PlaceholderPrinting {
    /// A fixed placeholder. The names are never printed.
    public static let placeholder = "<sessions going on>"
}

extension DaySessions {
    /// The sessions going on by the session engine's latest snapshot, or by none where the app has no session service.
    ///
    /// The snapshot is one that was taken after the day was told (`RunningSessions`). An older one can lack a session
    /// that began since, and `isNone` would then be `true` while this day has a session that started in it.
    ///
    /// Who a session is, when it was first seen and what it is told by come from the store, as its connections do. That
    /// it goes on, where it works and what was noted of it come from the engine. All times are the Mac's clock's, as
    /// the day's are.
    ///
    /// `personUserID` is the user ID of the person whose day it is. Of a session in another person's login nothing is
    /// told but that there is one (`SessionsGoingOn.inOtherAccounts`): not even by how a project of the person's is
    /// named. One that runs as root or as a service account, or whose user is not known, is told as the person's.
    func goingOn(in snapshot: SessionSnapshot?, personUserID: UInt32) -> SessionsGoingOn {
        guard let snapshot else { return SessionsGoingOn(notKnown: .notCovered) }
        guard let observed = snapshot.observedThrough, snapshot.notObservedSince == nil else {
            return SessionsGoingOn(notKnown: .notReported)
        }
        let running = snapshot.sessions.filter { session in
            !session.life.isEnded && session.accountKind(personUserID: personUserID) != .anotherLogin
        }
        let labels = ProjectNaming.labels(for: running.compactMap(\.project.finding.folder))
        let given = running.compactMap { session in
            ongoing(session, label: session.project.finding.folder.flatMap { labels[$0] }, at: observed)
        }
        return SessionsGoingOn(
            sessions: .known(given),
            notStored: running.count - given.count,
            inOtherAccounts: snapshot.goingOnInAnotherLogin(personUserID: personUserID),
            firstPassEnded: snapshot.firstPassEnded,
            observedThrough: .known(shown(observed))
        )
    }
}
