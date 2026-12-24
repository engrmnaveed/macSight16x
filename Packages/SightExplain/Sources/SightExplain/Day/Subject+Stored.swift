// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightFlows

/// An actor as the store has it, with its identifier and, for an agent's or a bot's session, the session's.
struct StoredActor {
    let id: ActorID
    let actor: FlowActor
    let session: SessionID?
    /// The kind of rule that recognized the session's agent.
    let rule: MatchRule?
}

extension Subject {
    /// Who a stored connection is attributed to.
    ///
    /// The answer is weakened to "incomplete" where the join could not see all it goes by: it was made before the
    /// agents' answer was final, inside a gap of the process stream, after waiting for that stream in vain, or while a
    /// session may have been lost from memory. macOS is then not named, for one.
    ///
    /// Whose account the program runs as is always given as the person's, which means "or one Sight cannot tell from
    /// it": the store keeps only that a program is not the person's own, which is so of macOS's too, and nothing may
    /// be called another person's for that.
    static func stored(_ record: FlowRecord, names: DayNames) throws(InputRefusal) -> Subject {
        let attribution = record.attribution
        let isWeak = !attribution.joinFlags.isDisjoint(
            with: [.provisional, .insideProcessGap, .afterWait, .mayHaveLostSession]
        )
        return try stored(
            StoredActor(
                id: record.actorID,
                actor: attribution.actor,
                session: record.sessionID,
                rule: attribution.session?.rule
            ),
            strength: isWeak ? min(attribution.strength, .incomplete) : attribution.strength,
            rootRunning: attribution.rootRunning?.reading,
            names: names
        )
    }

    /// A stored actor by the name it has now: the registry's where the registry in use lists it, else the one stored
    /// with it. An agent of neither, which the store can hold only if its registry named none, reads by its key.
    static func stored(
        _ stored: StoredActor,
        strength: AttributionStrength,
        rootRunning: Observed<Bool>?,
        names: DayNames
    ) throws(InputRefusal) -> Subject {
        let actor = stored.actor
        let kind: Kind
        let name: Name
        var rule: MatchRule?
        if let entry = names.entry(of: actor.key), let recognized = stored.rule {
            (kind, name) = (entry.kind == .bot ? .bot : .agent, .registered(entry))
            rule = recognized
        } else if let text = actor.fallbackName?.text ?? actor.keyAsName {
            (kind, name) = (Kind(actor.kind), .observed(text))
        } else {
            (kind, name) = (actor.kind == .system ? .system : .notKnown, .unnamed)
        }
        return try Subject(
            id: stored.id,
            session: stored.session,
            kind: kind,
            name: name,
            basis: Basis(
                strength: kind == .notKnown ? .none : strength,
                rule: rule,
                sessionRootRunning: rootRunning
            )
        )
    }
}

private extension FlowActor {
    /// The last name an agent or a bot has: the key the registry gave it, or that Sight made of what the person said.
    var keyAsName: ObservedString? {
        key.kind == .registryAgent ? String(bytes: key.payload, encoding: .utf8).map { ObservedString($0) } : nil
    }
}

private extension Subject.Kind {
    init(_ kind: ActorKind) {
        self = switch kind {
        case .app: .app
        case .agent: .agent
        case .bot: .bot
        case .system: .system
        case .possibleAgent: .possibleAgent
        case .program: .program
        case .notKnown: .notKnown
        }
    }
}
