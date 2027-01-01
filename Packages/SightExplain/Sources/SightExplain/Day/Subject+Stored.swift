// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightFlows

/// An actor as the store has it, with its identifier and, for an agent's or a bot's session, the session's.
struct StoredActor {
    let id: ActorID
    let actor: FlowActor
    let session: SessionID?
    /// The kind of rule that recognized the session's agent, or `nil` where there is no session, or where nothing says
    /// which it was (`FlowRootProgram.recognizedBy`). Such an agent then has the name that is stored with it.
    let rule: MatchRule?
    /// Whose account it is, of an actor told by its connection. The row of a session says nothing of that, so a
    /// session's is the person's, or one that Sight cannot tell from it.
    var account = Subject.Account.person
    /// Only a connection can give the signature of an app.
    var process: FlowProcess?
}

extension FlowRecord {
    /// Whose account the program that connected belongs to, for a connection of a run.
    ///
    /// It is another's only where the row says so and the run's source reads every process. One that reads the
    /// person's alone has no connection of anybody else's: a process that has another owner by now, as `sudo` can give
    /// it, was the person's when its connection was read. Everything else is the person's, or one Sight cannot tell
    /// from it, macOS's too.
    func account(in run: FlowRun) -> Subject.Account {
        run.scope == .allProcesses && attribution.process?.account == .known(.another) ? .another : .person
    }
}

extension Subject {
    /// Who a stored connection is attributed to.
    ///
    /// The answer is weakened to "incomplete" where the join could not see all it goes by: it was made before the
    /// agents' answer was final, inside a gap of the process stream, after waiting for that stream in vain, or while a
    /// session may have been lost from memory. macOS is then not named, for one.
    ///
    /// Whose account it is comes with the connection (`FlowRecord.account(in:)`).
    static func stored(
        _ record: FlowRecord,
        account: Account,
        names: DayNames
    ) throws(InputRefusal) -> Subject {
        let attribution = record.attribution
        let isWeak = !attribution.joinFlags.isDisjoint(
            with: [.provisional, .insideProcessGap, .afterWait, .mayHaveLostSession]
        )
        return try stored(
            StoredActor(
                id: record.actorID,
                actor: attribution.actor,
                session: record.sessionID,
                rule: attribution.rootProgram?.recognizedBy.value,
                account: account,
                // A process keeps its first program after exec. The writer withholds the far end on disagreement
                // and the row cannot distinguish that from other reasons to withhold it (store §15.7).
                process: record.facts.isFarEndNotKept ? nil : attribution.process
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
        } else if let app = names.app(actor, process: stored.process) {
            (kind, name) = (.app, .registered(app))
            rule = .codeSignature
        } else if let text = actor.fallbackName?.text ?? actor.keyAsName {
            (kind, name) = (Kind(actor.kind), .observed(text))
        } else {
            (kind, name) = (actor.kind == .system ? .system : .notKnown, .unnamed)
        }
        var subject = try Subject(
            id: stored.id,
            session: stored.session,
            kind: kind,
            name: name,
            basis: Basis(
                strength: kind == .notKnown ? .none : strength,
                rule: rule,
                sessionRootRunning: rootRunning
            ),
            account: stored.account
        )
        if kind == .app, name.isRegistered {
            subject.storedAppName = actor.fallbackName?.text ?? ObservedString("")
        }
        return subject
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
