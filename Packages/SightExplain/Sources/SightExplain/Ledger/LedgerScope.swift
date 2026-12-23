// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Whose connections a ledger counts: the whole day's, one actor's, or one session's. The Network section reads the
/// first and an agent's session page the last, over one roll-up.
///
/// An actor or a session is one account's: another account's connections are never counted with the person's
/// (`../decisions.md` #62 a).
///
/// It also says which time the totals speak of, and so which gaps make them lower bounds (`LedgerCoverage`): the day,
/// from the ledger's start on, or for a session the part of it the session has run for.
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

        /// When the last program of it ended, or `nil` while any runs or when that is not known: a program that
        /// outlives its agent is still counted with the session.
        public let end: Date?

        /// Makes the life of a session.
        public init(start: AgentRun.Start, end: Date? = nil) {
            self.start = start
            self.end = end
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

    /// Whether a gap lies in the time a ledger that began at `start` speaks of, or in part of it.
    func holds(_ gap: ObservationGap, since start: Date) -> Bool {
        guard case let .session(_, _, _, life) = self else { return gap.to > start }
        let from = switch life.start {
        case let .began(date), let .seenSince(date): max(date, start)
        }
        return gap.to > from && life.end.map { gap.from < $0 } ?? true
    }

    /// Whether Sight saw from the start of that time on: not a session that was already running when Sight first saw
    /// it.
    var startWasSeen: Bool {
        guard case let .session(_, _, _, life) = self, case .seenSince = life.start else { return true }
        return false
    }
}
