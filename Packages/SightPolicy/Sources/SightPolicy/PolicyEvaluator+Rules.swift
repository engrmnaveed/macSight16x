// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// Steps 1 to 3 of policy-engine §2 for one member: the pause, the rules and the grants.
extension PolicyEvaluator {
    // MARK: 1. The pause

    /// The pause of an actor, or of all agents, which covers agents and bots.
    func pause(of member: FlowMember) -> Finding? {
        if let place = member.place, table.isPaused(place) {
            return Finding(verdict: .stop, reason: .pausedActor)
        }
        guard table.header.allAgentsPaused, member.session != nil else { return nil }
        return Finding(verdict: .stop, reason: .pausedAllAgents)
    }

    // MARK: 2. The rules, and 3. the grants

    /// The answer of the first rule that decides or, with none, of a live grant.
    ///
    /// A live grant answers every Hold on the way, whether it would decide or is only a floor: it is the person's own,
    /// newer answer to that hold. A Stop still stops, and a Note stands.
    func ruleOrGrant(for member: FlowMember, _ question: Question, floors: inout FloorRule) -> Outcome? {
        let grant = liveGrant(for: member, question)
        for group in rules(naming: member) {
            for place in group.places {
                if let match = match(rule: place, isDoubtful: group.isDoubtful, question.keys),
                   let answer = answer(match, namesSession: group.namesSession, grant: grant, floors: &floors)
                {
                    return answer
                }
            }
        }
        for match in question.forEveryone {
            if let answer = answer(match, namesSession: false, grant: grant, floors: &floors) {
                return answer
            }
        }
        return grant.map { Outcome(finding: floors.settle($0.finding), isSessionsOwn: $0.isSessionsOwn) }
    }

    /// The Stop of the first rule that decides among those that name a session, its agent or its agent in a project;
    /// or its pause. Nothing else of an outer session holds against a rule or a grant that names the inner one.
    func stop(namedFor member: FlowMember, _ question: Question) -> Finding? {
        if let paused = pause(of: member) {
            return paused
        }
        for group in rules(naming: member) {
            for place in group.places {
                if let match = match(rule: place, isDoubtful: group.isDoubtful, question.keys), match.use == .decides {
                    return match.finding.verdict == .stop ? match.finding : nil
                }
            }
        }
        return nil
    }

    /// The rules for every flow that match one, in order, up to the first that decides: none after it is ever reached.
    /// They say the same to each of its members, so they are matched once for all of them.
    func matchesForEveryone(_ keys: DestinationKeys) -> [RuleMatch] {
        var matches: [RuleMatch] = []
        for place in index.rules.everyone(knownBy: keys.names) {
            guard let match = match(rule: place, isDoubtful: false, keys) else { continue }
            matches.append(match)
            if match.use == .decides {
                break
            }
        }
        return matches
    }

    /// A rule that matches a flow: what it says, and how its match counts.
    struct RuleMatch {
        let finding: Finding
        let use: MatchUse
    }

    /// What a matching rule answers, or `nil` where the next rule is asked. A live grant that names the session stands
    /// whichever rule answers before it, so that a rule that lets the flow through never leaves it held to more.
    private func answer(
        _ match: RuleMatch,
        namesSession: Bool,
        grant: Outcome?,
        floors: inout FloorRule
    ) -> Outcome? {
        let isSessionsOwn = namesSession || grant?.isSessionsOwn == true
        if match.finding.verdict == .hold, let grant {
            guard match.use == .decides else { return nil }
            return Outcome(finding: floors.settle(grant.finding), isSessionsOwn: isSessionsOwn)
        }
        return floors.meet(match.finding, as: match.use).map { Outcome(finding: $0, isSessionsOwn: isSessionsOwn) }
    }

    /// Rules that name a member in one way, in the order they are applied in.
    struct RuleGroup {
        let places: [UInt32]

        /// Whether they name the member's own session.
        var namesSession = false

        /// Whether it is not certain that they cover the member: then they only tighten.
        var isDoubtful = false
    }

    /// The rules that name a member: its session's, its agent's in its project, then its actor's. That is the table's
    /// own order, since a rule's subject comes first in it, and those for everyone come after them all.
    func rules(naming member: FlowMember) -> [RuleGroup] {
        guard let place = member.place else { return [] }
        var groups: [RuleGroup] = []
        if let session = member.session {
            if let root = session.inTable {
                groups.append(RuleGroup(places: index.rules.rules(for: .session(root)), namesSession: true))
            }
            switch session.project {
            case .none: break
            case let .known(project):
                let subject = TableSubject.agentInProject(agent: place, project: project)
                groups.append(RuleGroup(places: index.rules.rules(for: subject)))
            case .notKnown:
                groups.append(RuleGroup(places: index.rules.rules(inAnyProjectOf: place), isDoubtful: true))
            }
        }
        groups.append(RuleGroup(places: index.rules.rules(for: .actor(place)), isDoubtful: member.isDoubtful))
        return groups
    }

    /// What a rule says of the flow, or `nil` if its match does not count.
    private func match(rule place: UInt32, isDoubtful: Bool, _ keys: DestinationKeys) -> RuleMatch? {
        let place = Int(place)
        guard var basis = match(index.lists.place(ofRule: place), keys) else { return nil }
        if isDoubtful {
            basis = .unconfirmed
        }
        let rule = table.rules[place]
        guard let use = MatchUse(verdict: rule.verdict, basis: basis) else { return nil }
        let finding = Finding(
            verdict: rule.verdict,
            reason: .rule,
            isConfirmed: basis == .confirmed,
            rule: RuleID(rawValue: rule.id)
        )
        return RuleMatch(finding: finding, use: use)
    }
}

// MARK: Grants

extension PolicyEvaluator {
    /// Where the table's grants for a subject stand. The others are never looked at.
    func grants(of subject: TableGrant.Subject) -> Range<Int> {
        let start = subject.order
        let first = TableSearch.first(in: 0 ..< table.grants.count) { table.grants[$0].order < start }
        let end = TableSearch.first(in: first ..< table.grants.count) { table.grants[$0].subject == subject }
        return first ..< end
    }
}

private extension PolicyEvaluator {
    /// The first live grant that covers the flow: one for the session before one for its actor, and the table's before
    /// one that waits to reach it. macOS on doubtful ground gets none, since a grant only loosens.
    func liveGrant(for member: FlowMember, _ question: Question) -> Outcome? {
        guard !member.isDoubtful else { return nil }
        let waiting = question.moment.waitingGrants.prefix(EvaluationMoment.waitingGrantsRead)
        if let session = member.session {
            let id = session.inTable.flatMap { grant(for: .session($0), question) } ?? waiting.first {
                guard case let .session(root) = $0.subject.kind, root == session.root else { return false }
                return $0.isLive(at: question.moment.time) && $0.matches(question.destination)
            }?.id
            if let id, !question.moment.hasEnded(session.root) {
                return Outcome(finding: Finding(verdict: .pass, reason: .grant, grant: id), isSessionsOwn: true)
            }
        }
        let id = member.place.flatMap { grant(for: .actor($0), question) } ?? waiting.first {
            guard case let .actor(actor) = $0.subject.kind, actor == member.actor else { return false }
            return $0.isLive(at: question.moment.time) && $0.matches(question.destination)
        }?.id
        return id.map { Outcome(finding: Finding(verdict: .pass, reason: .grant, grant: $0)) }
    }

    /// The first live grant of the table for a subject that covers the flow.
    func grant(for subject: TableGrant.Subject, _ question: Question) -> GrantID? {
        let now = question.moment.time
        for grant in table.grants[grants(of: subject)]
            where grant.issued <= now && now < grant.expires && covers(grant, question.keys)
        {
            return GrantID(rawValue: grant.id)
        }
        return nil
    }

    /// Whether a grant covers the flow: one that went out to exactly its host, by a name tied to the address, or to
    /// its address.
    func covers(_ grant: TableGrant, _ keys: DestinationKeys) -> Bool {
        guard keys.direction == .outbound else { return false }
        return switch grant.destination {
        case let .host(host): keys.names.contains { $0.place == host && $0.exact == .confirmed }
        case let .address(address): keys.address == address
        }
    }
}

extension TableGrant.Subject {
    /// Where the subject's grants start among all of them.
    var order: TableOrder {
        switch self {
        case let .session(root): root.order(prefix: 1 << 32)
        case let .actor(actor): TableOrder(first: 2 << 32 | UInt64(actor))
        }
    }
}
