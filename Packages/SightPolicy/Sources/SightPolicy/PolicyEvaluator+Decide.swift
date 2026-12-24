// SPDX-License-Identifier: Apache-2.0

import SightCore

public extension PolicyEvaluator {
    /// What was noticed about a flow and what becomes of it: `signals(for:facts:)` and `decide(_:_:at:)` in one, which
    /// looks the destination up once for both.
    func evaluate(_ flow: FlowKey, facts: SignalFacts, at moment: EvaluationMoment) -> Evaluation {
        let places = DestinationPlaces(flow.destination, in: table.pool)
        let reading = DestinationReading(flow.destination, places, table: table, index: index)
        let signals = signals(for: flow, facts: facts, reading)
        return Evaluation(signals: signals, decision: decide(flow, signals, at: moment, places, reading))
    }

    /// What becomes of a flow, and why (policy-engine §2).
    ///
    /// `signals` are the flow's own, from `signals(for:facts:)`. The answer depends on the table and the arguments
    /// alone, so asking twice gives the same answer; it never waits, whatever is not known of the flow.
    func decide(_ flow: FlowKey, _ signals: FlowSignals, at moment: EvaluationMoment) -> Decision {
        decide(flow, signals, at: moment, DestinationPlaces(flow.destination, in: table.pool), nil)
    }
}

extension PolicyEvaluator {
    /// Decides on a destination already looked up. What the table knows about it is worked out here if it is not given,
    /// and only for a flow in a session around which there are others.
    private func decide(
        _ flow: FlowKey,
        _ signals: FlowSignals,
        at moment: EvaluationMoment,
        _ places: DestinationPlaces,
        _ reading: DestinationReading?
    ) -> Decision {
        let mode = table.header.mode
        // Another person's flow is only shown (decision #62 a): this comes before every step, a pause included.
        guard !flow.isOtherAccount else {
            // It is not this person's to stop either.
            let shown = Decision(Finding(verdict: .pass, reason: .otherAccount), isPersonsWord: true)
            return mode == .watch ? shown.watched(inGuard: shown) : shown
        }
        let keys = DestinationKeys(flow.destination, places, table: table, index: index)
        let members = table.members(of: flow.actor)
        let project: ProjectID? = if case let .session(session) = flow.actor {
            session.scopeProject
        } else {
            nil
        }
        let question = Question(
            destination: flow.destination,
            project: project,
            keys: keys,
            reading: members.count > 1
                ? reading ?? DestinationReading(flow.destination, places, table: table, index: index) : nil,
            signals: signals,
            isBrowsers: flow.isBrowsers,
            moment: moment,
            members: members,
            forEveryone: matchesForEveryone(keys)
        )
        // They say the same in every mode, so Watch and what Guard would have done read them once.
        let rules = rules(for: question)
        let decision = strictest(question, rules, in: mode)
        return mode == .watch ? decision.watched(inGuard: strictest(question, rules, in: .guard)) : decision
    }

    /// Everything one evaluation reads besides the table.
    struct Question {
        let destination: FlowDestination

        /// The project whose scope takes an entry the person adds for this flow, or `nil` for the agent's default one
        /// (`ScopeAddition`).
        let project: ProjectID?
        let keys: DestinationKeys

        /// What the signals of a session around the flow's own are read from; `nil` where there is none.
        let reading: DestinationReading?
        let signals: FlowSignals

        /// Whether it is a browser's own flow, for which no destination is new (decision #98).
        let isBrowsers: Bool
        let moment: EvaluationMoment

        /// The flow's own actor first, then each session around its own.
        let members: [FlowMember]

        /// What the rules for every flow say of this one.
        let forEveryone: RuleMatches
    }

    /// What the steps give one member.
    struct Outcome {
        let finding: Finding

        /// Whether a rule that names this very session answered, or a grant that does is live beside the answer.
        var isSessionsOwn = false

        /// Whether another scope the member may be under gives the same verdict for a reason of its own.
        var isOneOfSeveral = false

        /// Whether a live grant answered a Hold rule that only may fit, on the way to this. Without the grant the flow
        /// would be held, so the person's word beneath is not what lets it through (`Decision.isByGrant`).
        var isHoldGranted = false

        /// The verdict that lets the flow through by the person's own word, surely given for it: a rule that decides,
        /// an entry in May reach under every scope the member may be held to, or Watch. A floor above it, which may
        /// give the finding, neither makes it so nor takes it away. `nil` where nothing of theirs surely does.
        var personsWord: Verdict?

        /// Whether this, an outer session's outcome, gives a flow's own verdict once more and would go on giving it
        /// after the person changed the one limit the flow's own rests on. The outer session is then the one to name.
        ///
        /// Not so for a pass, which nobody has to change; nor where the person's own command stops the flow, a pause
        /// or a Stop rule, which is the reason to give; nor where both rest on that one limit, a rule or a scope.
        /// `sharesScope` is asked only where a scope, or having none, gave both the same finding: whether changing it
        /// for the flow's own session changes it for this one (`PolicyEvaluator.sharesScope`).
        func stillHolds(besides own: Finding, sharesScope: @autoclosure () -> Bool) -> Bool {
            guard finding.verdict == own.verdict, own.verdict != .pass else { return false }
            switch own.reason {
            case .pausedActor, .pausedAllAgents: return false
            case .rule where own.verdict == .stop: return false
            default: break
            }
            // One rule is one limit, though it may be certain that it covers the one session and not the other. Where
            // it covers two actors, it is a rule for everyone.
            let isOneLimit = own.rule.map { $0 == finding.rule } ?? (finding == own && sharesScope())
            return !isOneLimit || isOneOfSeveral
        }
    }

    /// The strictest of what the flow's own actor and every session around it get: an agent held to a scope does not
    /// widen its reach by starting another agent (decision #50 e). Of equals the first session around it is named.
    ///
    /// Only a rule or a grant that names the inner session itself stands against the sessions around it, and even that
    /// not against their pause or a Stop rule that names them. `rules` are those of each member, in the same order.
    ///
    /// The person's word lets the flow through only where no session around it is held to more than that word gives.
    /// Both are weighed before a rule that only may fit has raised the flow's own verdict: a claimed name could else
    /// bring a flow the verdict that a session around it has, and hide that session's limits
    /// (`Decision.outweighsKeepStopped`).
    private func strictest(_ question: Question, _ rules: [MemberRules], in mode: Mode) -> Decision {
        guard let own = question.members.first, let first = rules.first else {
            return Decision(Finding(verdict: .pass, reason: .noScope))
        }
        let answer = outcome(for: own, first, question, in: mode)
        var strictest = answer.finding
        var outer: Decision.Outer?
        var personsWord = answer.personsWord
        for (member, rules) in zip(question.members, rules).dropFirst() {
            // Nothing is stricter than a Stop, and of equals the first session is named.
            if outer != nil, strictest.verdict == .stop {
                break
            }
            let found = answer.isSessionsOwn
                ? stop(named: rules).map { Outcome(finding: $0) }
                : outcome(for: member, rules, question, in: mode)
            guard let found, let session = member.session else { continue }
            if let word = personsWord, found.finding.verdict.isStricter(than: word) {
                personsWord = nil
            }
            let holdsToo = outer == nil && found.stillHolds(
                besides: answer.finding,
                sharesScope: sharesScope(member, question, answer.finding)
            )
            if holdsToo || found.finding.verdict.isStricter(than: strictest.verdict) {
                strictest = found.finding
                outer = Decision.Outer(root: session.root, reason: found.finding.reason)
            }
        }
        let isPersonsWord = outer == nil && personsWord != nil
        return Decision(
            strictest, outer: outer, isPersonsWord: isPersonsWord, isHoldGranted: answer.isHoldGranted
        )
    }

    /// Steps 1 to 7 for one member. A rule means the same in every mode; Watch then keeps only what stops (decision
    /// #51), so it is never stricter than Guard.
    private func outcome(
        for member: FlowMember,
        _ rules: MemberRules,
        _ question: Question,
        in mode: Mode
    ) -> Outcome {
        if let paused = rules.pause {
            return Outcome(finding: paused)
        }
        var floors = FloorRule()
        let ruled = ruleOrGrant(rules, question.forEveryone, floors: &floors)
        if mode == .watch {
            guard let ruled, ruled.finding.verdict == .stop else {
                let watched = Finding(verdict: .pass, reason: .watch)
                return Outcome(finding: watched, isSessionsOwn: ruled?.isSessionsOwn ?? false, personsWord: .pass)
            }
            return ruled
        }
        return ruled ?? scoped(member, question, floors: floors, in: mode)
    }
}
