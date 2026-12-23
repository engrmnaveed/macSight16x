// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Whose connections a ledger counts: the whole day's, one actor's, or one session's. The Network section reads the
/// first and an agent's session page the last, over one roll-up.
///
/// An actor or a session is one account's: another account's connections are never counted with the person's
/// (`../decisions.md` #62 a).
public enum LedgerScope: Sendable, Hashable {
    /// Every connection.
    case wholeDay

    /// The connections of one actor, in every session it had and in none.
    case actor(ActorID, account: Subject.Account)

    /// The connections of one session of an agent's or a bot's.
    case session(SessionID, actor: ActorID, account: Subject.Account)

    /// The scope of a subject: its session if it has one, and otherwise the actor.
    public init(_ subject: Subject) {
        self = if let session = subject.session {
            .session(session, actor: subject.id, account: subject.account)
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
        case let .session(session, actor, account):
            subject.session == session && subject.actor == actor && subject.account == account
        }
    }
}
