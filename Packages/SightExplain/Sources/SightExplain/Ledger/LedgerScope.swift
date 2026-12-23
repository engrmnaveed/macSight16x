// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Whose connections a ledger counts: the whole day's, one actor's, or one session's. The Network section reads the
/// first and an agent's session page the last, over one roll-up.
///
/// An actor or a session is one account's: another account's connections are never counted with the person's
/// (`../decisions.md` #62 a).
///
/// It also says which time the totals speak of, and so what makes them lower bounds (`CoveredTime`): the day, from the
/// ledger's start on, or for a session the part of it the session has run for.
public enum LedgerScope: Sendable, Hashable {
    /// Every connection.
    case wholeDay

    /// The connections of one actor, in every session it had and in none.
    case actor(ActorID, account: Subject.Account)

    /// The connections of one session of an agent's or a bot's, which ran for `life`.
    case session(SessionID, actor: ActorID, account: Subject.Account, life: Life)

    /// How long a session has run.
    public struct Life: Sendable, Hashable {
        /// When it began, or when Sight first saw it already running.
        public let start: AgentRun.Start

        /// When the last program of it was found gone, or `nil` while any runs or when that is not known: a program
        /// that outlives its agent is still counted with the session.
        ///
        /// Never when that program was last seen (`AgentSession.End.lastSeen`): it may have run, and connected, until
        /// it was found gone. A session that ended in a gap was last seen as the gap began, and totals that end there
        /// would read whole though all of the gap may be the session's.
        public let foundGone: Date?

        /// Makes the life of a session.
        public init(start: AgentRun.Start, foundGone: Date? = nil) {
            self.start = start
            self.foundGone = foundGone
        }
    }

    /// The scope of a subject: its session if it has one, which ran for `life`, and otherwise the actor.
    public init(_ subject: Subject, life: Life) {
        self = if let session = subject.session {
            .session(session, actor: subject.id, account: subject.account, life: life)
        } else {
            .actor(subject.id, account: subject.account)
        }
    }

    /// Whether a connection of this subject's counts.
    func holds(_ subject: BurstKey.Subject) -> Bool {
        switch self {
        case .wholeDay:
            true
        case let .actor(actor, account):
            subject.actor == actor && subject.account == account
        case let .session(session, actor, account, _):
            subject.session == session && subject.actor == actor && subject.account == account
        }
    }

    /// The session's life, or `nil` for the whole day's and for one actor's.
    var life: Life? {
        guard case let .session(_, _, _, life) = self else { return nil }
        return life
    }
}
