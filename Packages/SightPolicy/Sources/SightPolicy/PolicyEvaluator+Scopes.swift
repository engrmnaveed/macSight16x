// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Steps 5 to 7 of policy-engine §2 for one member: its scope's lists, then Lockdown, the score and the scope's setting
/// for something new.
extension PolicyEvaluator {
    /// What the member's scope gives or, where it may be under any of several, the strictest they give: of equals the
    /// first, and of Holds the first that the person asked for. `floors` are those its rules left.
    ///
    /// An entry in one of several scopes is the person's word only for a session under that one, so what lets the flow
    /// through is surely their word only where it is under each. Nor is it where the scope is macOS's and the flow may
    /// not be (`Outcome.personsWord`).
    func scoped(_ member: FlowMember, _ question: Question, floors: FloorRule, in mode: Mode) -> Outcome {
        let signals = signals(for: member, question)
        var strictest: Finding?
        var isOneOfSeveral = false
        var personsWord: Verdict? = member.isDoubtful ? nil : .pass
        for scope in scopes(for: member) {
            let given = if let scope {
                outcome(scope, question, signals, floors: floors, in: mode)
            } else if member.session != nil {
                Self.outcome(outside(nil, question, signals, in: mode), floors)
            } else {
                Self.outcome(Finding(verdict: .pass, reason: .noScope), floors)
            }
            if given.personsWord == nil {
                personsWord = nil
            }
            let found = given.finding
            guard let first = strictest, !found.outweighs(first) else {
                isOneOfSeveral = strictest?.verdict == found.verdict
                strictest = found
                continue
            }
            if !isOneOfSeveral, found.verdict == first.verdict, found != first {
                isOneOfSeveral = true
            }
            // Nothing is stricter than a Stop, and a second one is all there is to know of the rest.
            if isOneOfSeveral, first.verdict == .stop {
                break
            }
        }
        return Outcome(
            finding: strictest ?? Finding(verdict: .pass, reason: .noScope),
            isOneOfSeveral: isOneOfSeveral,
            personsWord: personsWord
        )
    }

    /// What a scope's answer becomes under the floors met before it. Whose word it is depends on the answer alone.
    private static func outcome(_ answer: Finding, _ floors: FloorRule) -> Outcome {
        Outcome(finding: floors.settle(answer), personsWord: answer.personsWord)
    }

    /// The scopes a member is held to, as places among the table's; `nil` stands for having none. There is always one:
    /// its project's or else its default, or every one the agent has where it is not known which it is under.
    func scopes(for member: FlowMember) -> [Int?] {
        guard let place = member.place else { return [nil] }
        let all = table.scopes(of: place)
        let standard = all.first.flatMap { table.scopes[$0].project == nil ? $0 : nil }
        if member.isUnderEveryScope {
            // With no default, it may work in a project that has no scope.
            return (standard == nil ? [nil] : []) + all.map(Optional.some)
        }
        if case let .known(project) = member.session?.project,
           let own = all.first(where: { table.scopes[$0].project == project })
        {
            return [own]
        }
        return [standard]
    }

    /// Whether what the person changes in a scope for the flow's own session is changed for this session around it too,
    /// where both got the same finding, `own`, from a scope or from having none.
    ///
    /// Never and Always ask are changed where they stand, in the scope that both are under. Where nothing in the scope
    /// lets the flow through, an entry is added, and it goes into the scope for the project of the flow's own session.
    func sharesScope(_ member: FlowMember, _ question: Question, _ own: Finding) -> Bool {
        guard member.actor == question.members.first?.actor else { return false }
        guard own.reason != .never, own.reason != .alwaysAsk else { return true }
        let project = question.project?.rawValue
        let scopes = member.place.map(table.scopes(of:)) ?? 0 ..< 0
        if let changed = scopes.first(where: { table.scopes[$0].project == project }) {
            return table.scopes[changed].shownID == own.scope
        }
        // There is none yet, so one is made: a default one, which every session with no scope is then under, or a copy
        // for the one project, which leaves a session that is not certainly in it as it was.
        guard let project else { return own.scope == nil }
        return !member.isUnderEveryScope && member.session?.project == .known(project)
    }

    /// What is noticed about the flow as the member's own. Another agent has a history and a usual upload of its own.
    private func signals(for member: FlowMember, _ question: Question) -> FlowSignals {
        guard let own = question.members.first, own.actor != member.actor, let reading = question.reading else {
            return question.signals
        }
        return signals(question.signals, asOf: member.actor, reading)
    }

    /// What one scope gives.
    private func outcome(
        _ scope: Int,
        _ question: Question,
        _ signals: FlowSignals,
        floors: FloorRule,
        in mode: Mode
    ) -> Outcome {
        let keys = question.keys
        var floors = floors
        let id = table.scopes[scope].shownID
        for (list, reason) in [(ScopeList.never, ReasonCode.never), (.alwaysAsk, .alwaysAsk)] {
            guard let basis = match(index.lists.place(list, ofScope: scope), keys),
                  let use = MatchUse(verdict: list.verdict, basis: basis)
            else { continue }
            let found = Finding(
                verdict: list.verdict,
                reason: reason,
                isConfirmed: basis == .confirmed,
                scope: id
            )
            if let answer = floors.meet(found, as: use) {
                return Outcome(finding: answer)
            }
        }
        // An entry that lets a flow through counts only on a confirmed match.
        let mayReach = index.lists.place(.mayReach, ofScope: scope)
        if matchNamed(mayReach, keys) == .confirmed {
            return Self.outcome(Finding(verdict: .pass, reason: .inScope, scope: id), floors)
        }
        if matchAnywhere(mayReach, keys) == .confirmed {
            return Self.outcome(anywhere(table.scopes[scope], question, signals), floors)
        }
        return Self.outcome(outside(table.scopes[scope], question, signals, in: mode), floors)
    }

    /// Whether the destination counts as new for the member: it is, or nobody can say that it is not. Never for a
    /// browser's own flow: nothing it reaches is remembered, so every site would be new at every visit.
    private func countsAsNew(_ question: Question, _ signals: FlowSignals) -> Bool {
        !question.isBrowsers && signals.newForActor != .notNew
    }

    /// A destination in scope only because the scope reaches anywhere: one that counts as new gets the scope's setting
    /// for something new.
    private func anywhere(_ scope: TableScope, _ question: Question, _ signals: FlowSignals) -> Finding {
        guard countsAsNew(question, signals) else {
            return Finding(verdict: .pass, reason: .inScope, scope: scope.shownID)
        }
        let isAddressKnown = question.keys.address != nil
        let scored = scope.onNew == .scored ? score(signals, isAddressKnown: isAddressKnown).verdict : .pass
        return Finding(
            verdict: Verdict.stricter(scope.onNew.floor(isNew: true), scored),
            reason: isAddressKnown ? .inScopeNew : .destinationNotKnown,
            scope: scope.shownID,
            onNew: scope.onNew
        )
    }

    /// A destination outside the member's scope, or with no scope: Lockdown stops it; Guard scores it, and the scope's
    /// setting raises what the score gives.
    private func outside(
        _ scope: TableScope?,
        _ question: Question,
        _ signals: FlowSignals,
        in mode: Mode
    ) -> Finding {
        guard mode != .lockdown else {
            return Finding(verdict: .stop, reason: .lockdown, scope: scope?.shownID)
        }
        let scored = score(signals, isAddressKnown: question.keys.address != nil)
        let floor = scope?.onNew.floor(isNew: countsAsNew(question, signals)) ?? .pass
        let isRaised = floor.isStricter(than: scored.verdict)
        return Finding(
            verdict: isRaised ? floor : scored.verdict,
            reason: isRaised ? .onNewFloor : scored.reason,
            scope: scope?.shownID,
            onNew: scope?.onNew
        )
    }

    /// What the score gives. Without the address half the signals say nothing, and a missing fact must not lower a
    /// verdict, so the flow is held.
    private func score(_ signals: FlowSignals, isAddressKnown: Bool) -> (verdict: Verdict, reason: ReasonCode) {
        isAddressKnown
            ? (table.header.settings.verdict(forScore: signals.score), .scored)
            : (.hold, .destinationNotKnown)
    }
}

private extension TableScope {
    /// The scope's identifier, or `nil` for the registry's default, which the person did not make.
    var shownID: ScopeID? {
        fromRegistry ? nil : ScopeID(rawValue: id)
    }
}

private extension OnNew {
    /// The least the setting gives a destination outside the scope or, in a scope that reaches anywhere, a new one.
    func floor(isNew: Bool) -> Verdict {
        switch self {
        case .scored: .note
        case .note: isNew ? .note : .pass
        case .hold: .hold
        case .stop: .stop
        }
    }
}
