// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// Who did something: an actor, the session it was in if it has one, what it is called and how far to trust that.
///
/// It holds no `SentenceName`, which is made only when a sentence is built, with the reserved names and the public
/// suffix list of that moment (`SentenceName`). Its name is a registry entry or observed text. Identity is `id`, and
/// `session` where there is one: never the name, which two different actors can share and one actor can show two ways.
///
/// The parts must fit together, and `init` refuses any that do not (`InputRefusal`):
///
/// - An agent, bot or app has a registry entry or an observed name. A possible agent or a program has an observed one
///   (it is named by its program). macOS and a subject nothing is known about have none.
/// - A subject has a registry rule exactly when its name is a registry entry's: that is the rule that recognized it.
/// - Only an agent or a bot has a session, and a subject with a session has a fact about its root (`Basis`).
///
/// It is not `Codable`: a subject is made again from each ticket's own records and is neither stored nor sent, and a
/// decoded one would skip the checks above.
public struct Subject: Sendable, Equatable {
    /// The actor, stable across sessions.
    public let id: ActorID

    /// The agent's or bot's session, or `nil` for a subject that has none.
    public let session: SessionID?

    /// What the actor is. It is this package's alone, so that nothing outside can draw a mark from it: a mark says no
    /// more than the name beside it, which is `shownKind`.
    let kind: Kind

    /// What the actor is called.
    public let name: Name

    /// What the attribution rests on.
    public let basis: Basis

    /// Whose account the actor's program runs as: the person's, or another account on this Mac (`../decisions.md`
    /// #62 a).
    public let account: Account

    /// Makes a subject, or refuses parts that contradict each other.
    public init(
        id: ActorID,
        session: SessionID?,
        kind: Kind,
        name: Name,
        basis: Basis,
        account: Account = .person
    ) throws(InputRefusal) {
        guard name.fits(kind) else { throw .nameDoesNotFitKind }
        guard name.isRegistered == (basis.rule != nil) else { throw .ruleDoesNotMatchName }
        guard session == nil || kind == .agent || kind == .bot else { throw .sessionNotForKind }
        guard (session != nil) == (basis.sessionRootRunning != nil) else { throw .sessionAndRootStateDisagree }
        self.id = id
        self.session = session
        self.kind = kind
        self.name = name
        self.basis = basis
        self.account = account
    }
}

public extension Subject {
    /// Whether the actor is a bot, whose row has no project where an agent's has one (B6). It picks no mark beside a
    /// name: that is `shownKind`.
    var isBot: Bool {
        kind == .bot
    }

    /// Whose account a subject's program runs as.
    enum Account: Sendable, Hashable {
        /// The person's own account, or one Sight cannot tell from it.
        case person
        /// Another account on this Mac. Its connections are recorded with their address and no site name, shown as
        /// another account's wherever they appear, and never alerted on or stopped for that (`../decisions.md` #62 a).
        case another
    }
}

extension Subject {
    /// The same subject with the strength and the root fact of its basis replaced, for a burst that carries the
    /// weakest its records gave (`BurstSubject`). Neither takes part in what `init` checks except that a root fact is
    /// there exactly when a session is, which this keeps: a subject with no session keeps none.
    func with(strength: AttributionStrength, sessionRootRunning: Observed<Bool>?) -> Subject {
        Subject(
            id: id,
            session: session,
            kind: kind,
            name: name,
            account: account,
            fitting: Basis(
                strength: strength,
                rule: basis.rule,
                sessionRootRunning: session == nil ? nil : sessionRootRunning ?? basis.sessionRootRunning
            )
        )
    }

    /// A subject made from the parts of one `init` accepted.
    private init(id: ActorID, session: SessionID?, kind: Kind, name: Name, account: Account, fitting basis: Basis) {
        self.id = id
        self.session = session
        self.kind = kind
        self.name = name
        self.basis = basis
        self.account = account
    }
}

extension Subject: PlaceholderPrinting {
    /// A fixed placeholder. The name is never printed.
    public static let placeholder = "<subject>"
}
