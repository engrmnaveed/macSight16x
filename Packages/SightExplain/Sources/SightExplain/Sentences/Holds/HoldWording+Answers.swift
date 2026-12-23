// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet
import SightPolicy

/// What each answer does, why one is missing, and the step that adds to the scope.
extension HoldWording {
    // MARK: The answers at full width

    /// Every answer the prompt offers but Add to scope, which has a step of its own.
    var choices: [HoldText.Choice] {
        prompt.choices.compactMap { choice in
            switch choice {
            case .keepStopped:
                answer(choice, .keepStopped, keepStopped)
            case .allowOnce:
                answer(choice, .allowOnce, allowOnce)
            case .allowForSession:
                answer(
                    choice, .allowForSession, allowForSession,
                    // The line for what a session left running says it already.
                    detail: hasExited ? nil : HoldPromptKey.atMostADay.text()
                )
            case .addToScope:
                nil
            }
        }
    }

    private func answer(
        _ choice: HoldChoice,
        _ label: HoldAnswerKey,
        _ consequence: String,
        detail: String? = nil
    ) -> HoldText.Choice {
        HoldText.Choice(
            choice: choice,
            label: Sentence(body: label.text()),
            consequence: Sentence(body: consequence),
            detail: detail.map { Sentence(body: $0) }
        )
    }

    /// "Nothing leaves" is said only where nothing had left: not of a flow that closed, and not of the other holds this
    /// answer stops, of whose bytes the prompt says nothing.
    private var keepStopped: String {
        let nothingLeft = prompt.amounts.isBeforeAnyData && prompt.alsoWaiting.isEmpty
        return (nothingLeft ? HoldAnswerKey.nothingLeaves : .nothingMoreLeaves).text(whoKeepsWorking)
    }

    /// The actor, or what its session left running once the session's root is known to have exited.
    var whoKeepsWorking: String {
        hasExited ? HoldPhrase.whatIsLeftAtStart.text() : actor(atStart: true)
    }

    private var allowOnce: String {
        guard prompt.flowsWaiting == 1 else {
            return HoldAnswerKey.connectionsGoThrough.text(formatter.count(prompt.flowsWaiting))
        }
        let isUpload = (prompt.amounts.attempted ?? 0) > 0
        return (isUpload ? HoldAnswerKey.uploadGoesThrough : .connectionGoesThrough).text()
    }

    /// How long the grant lasts, by what is known of the session. It is for the one host the Where row names, so where
    /// the sentence names a whole service the answer says which host.
    var allowForSession: String {
        var host: String?
        if case .service = place {
            host = place.name(context)
        }
        guard !hasExited else {
            return host.map { HoldAnswerKey.hostForWhatIsLeft.text($0) } ?? HoldAnswerKey.forWhatIsLeft.text()
        }
        guard subject.acts, let project = projectName?.placed(.project, bracketed: false) else {
            return host.map { HoldAnswerKey.hostUntilSessionEnds.text($0, agent) }
                ?? HoldAnswerKey.untilSessionEnds.text(agent)
        }
        let working = actor(atStart: false)
        return host.map { HoldAnswerKey.hostUntilItStops.text($0, working, project) }
            ?? HoldAnswerKey.untilItStops.text(working, project)
    }

    /// Whether the session's root is known to have exited, before the first flow was held or since.
    private var hasExited: Bool {
        guard subject.session != nil else { return false }
        return facts.hasSinceExited || subject.basis.sessionRootRunning == .known(false)
    }

    /// The actor itself, whether or not its session's root still runs: whose session it is, and who a pause covers.
    private var agent: String {
        subject.sentenceName(context: context)?.actorPhrase(atStart: false, slot: .agent) ?? actor(atStart: false)
    }

    // MARK: Why an answer is missing

    /// The one line that says why an answer is not there. First that nothing lasting can be said of the place or the
    /// program; then what one of the two lasting answers cannot do.
    ///
    /// Nothing is said of Allow for this session where there is no session, nor that the person can only allow it once
    /// where the program gave up and they cannot.
    var limit: Sentence? {
        let key = lastingLimit.flatMap { prompt.choices.contains(.allowOnce) ? $0 : nil } ?? scopeLimit ?? sessionLimit
        return key.map { Sentence(body: $0.text()) }
    }

    private var isScopeMissing: Bool {
        !prompt.choices.contains(.addToScope)
    }

    private var isSessionMissing: Bool {
        subject.session != nil && !prompt.choices.contains(.allowForSession)
    }

    /// Why nothing that lasts can be said: neither lasting answer is there, whatever held the flows.
    private var lastingLimit: HoldLimitKey? {
        guard isScopeMissing, subject.session == nil || isSessionMissing else { return nil }
        let target = prompt.reach(of: .keepStopped, with: compiler)
        switch target {
        case .host(_, .some): return .everythingAtAddress
        case .notKnown, nil: return .placeNotSeen
        case .host, .address, .service, .thisMac: break
        }
        if case .unknown = direction {
            return .sideNotKnown
        }
        guard prompt.owner != nil else { return .programNotSure }
        // What is left is a host the policy cannot name, at an address that is not known; or it is what held it.
        guard case .host = target, scopeLimit == nil else { return nil }
        return .nameNotUsable
    }

    /// Why adding to the scope would change nothing: what held the flows is read before the scope, or stands whatever
    /// it says.
    private var scopeLimit: HoldLimitKey? {
        guard isScopeMissing, prompt.owner != nil else { return nil }
        return switch prompt.first.reason {
        case .rule: .ruleHolds
        case .alwaysAsk: facts.decision.isConfirmed ? .alwaysAskHolds : .alwaysAskMayHold
        case .outerSession: .outerSessionHolds
        case .inScopeNew, .scored, .onNewFloor, .destinationNotKnown: nil
        // None of these holds a flow.
        case .pausedActor, .pausedAllAgents, .grant, .watch, .inScope, .never, .lockdown, .noScope, .otherAccount: nil
        }
    }

    /// Why a session's grant could not cover it, where adding to the scope can: a grant names no port, and lets
    /// through only what this Mac opens.
    private var sessionLimit: HoldLimitKey? {
        guard isSessionMissing, !isScopeMissing else { return nil }
        guard direction == .known(.outbound) else { return .incomingForSession }
        if case .thisMac = place {
            return .portForSession
        }
        return nil
    }

    // MARK: Adding to the scope

    /// The step in which the person reads exactly what would be added before it is, or `nil` where it is not offered.
    func scopeStep() throws(HoldTextRefusal) -> HoldText.ScopeStep? {
        guard let target = prompt.reach(of: .addToScope, with: compiler) else { return nil }
        let named = try added(target)
        let place = direction == .known(.inbound) ? HoldPhrase.connectionsFrom.text(named) : named
        return HoldText.ScopeStep(
            target: target,
            opens: Sentence(body: HoldAnswerKey.addToScopeStep.text()),
            sentence: Sentence(body: adds(place)),
            confirm: Sentence(body: HoldAnswerKey.addToScope.text()),
            back: Sentence(body: HoldAnswerKey.back.text())
        )
    }

    /// What the entry is for.
    private func added(_ target: AnswerTarget) throws(HoldTextRefusal) -> String {
        switch target {
        case let .service(key):
            let bytes = Array(key.rawValue.utf8)
            guard let service = knowledgeBase.services.first(where: { Array($0.key.rawValue.utf8) == bytes }) else {
                throw .serviceNotListed
            }
            let name = SentenceName(service: ServiceName(service: service)).destinationPhrase()
            return HoldPhrase.wholeService.text(name)
        case let .thisMac(_, port):
            return port.map { HoldPhrase.portOnThisMac.text(formatter.port(Int($0))) } ?? HoldPhrase.thisMac.text()
        case let .host(host, _):
            return SentenceName(host: host, suffixes: context.suffixes).destinationPhrase()
        case let .address(address):
            return address.sentenceText
        case .notKnown:
            // The prompt offers no entry for a place it cannot name.
            return HoldPhrase.notSeen.text()
        }
    }

    /// Whose scope the entry joins, and for which of its projects. A browser's entry is kept though its places are not,
    /// so that is said (policy-engine §6).
    private func adds(_ place: String) -> String {
        let owner = subject.scopeOwner(context: context)
        let scope = owner.map { HoldPhrase.scopeOf.text($0) } ?? HoldPhrase.itsScope.text()
        guard prompt.first.keepsPlace else { return HoldAnswerKey.addsAndKeeps.text(place, scope) }
        guard case let .session(session) = prompt.first.key.actor else { return HoldAnswerKey.adds.text(place, scope) }
        guard case .known = session.project else { return HoldAnswerKey.addsForEveryProject.text(place, scope) }
        guard let project = projectName?.placed(.project, bracketed: false) else {
            return HoldAnswerKey.addsForThisProject.text(place, scope)
        }
        return HoldAnswerKey.addsForProject.text(place, scope, project)
    }

    // MARK: Pause

    /// "Pause Claude Code", where a pause can name the actor.
    var pause: Sentence? {
        guard prompt.owner != nil else { return nil }
        return Sentence(body: HoldAnswerKey.pause.text(agent))
    }
}
