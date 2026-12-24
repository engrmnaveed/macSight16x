// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// Steps 1 to 3 of policy-engine §2: the pause, the rules and the grants. They are read once for a flow; each member's
/// answer is then put together from what was read, with floors of its own.
extension PolicyEvaluator {
    /// What the pauses, the rules and the grants say of each member. Of several sessions of one agent the first is
    /// read whole, and each other one only for what is its own.
    func rules(for question: Question) -> [MemberRules] {
        let members = question.members
        var all: [MemberRules] = []
        all.reserveCapacity(members.count)
        for (place, member) in members.enumerated() {
            let paused = pause(of: member)
            var rules = MemberRules(pause: paused)
            if paused == nil {
                // An earlier session of the same actor is at the same place in the table, and not paused either.
                if let twin = Self.sameActor(as: place, in: members) {
                    rules.ofActor = all[twin].ofActor
                    rules.actorGrant = all[twin].actorGrant
                } else {
                    rules.ofActor = matches(self.rules(ofActor: member), question.keys)
                    rules.actorGrant = actorGrant(for: member, question)
                }
                if let session = member.session {
                    rules.ofProject = Self.sameProject(as: place, in: members).map { all[$0].ofProject }
                        ?? matches(self.rules(ofProject: member), question.keys)
                    rules.ofSession = matches(self.rules(ofSession: member), question.keys)
                    rules.sessionGrant = sessionGrant(for: session, question)
                }
            }
            all.append(rules)
        }
        return all
    }

    /// The first member before one that has the same actor. What the actor's own rules and grants say is the same for
    /// both.
    static func sameActor(as place: Int, in members: [FlowMember]) -> Int? {
        members[..<place].firstIndex { $0.actor == members[place].actor }
    }

    /// The first member before one that is a session of the same agent in the same project, or in one that is not known
    /// either. What the agent's rules there say is the same for both.
    static func sameProject(as place: Int, in members: [FlowMember]) -> Int? {
        let member = members[place]
        return members[..<place].firstIndex {
            $0.actor == member.actor && $0.session?.project == member.session?.project
        }
    }

    // MARK: 1. The pause

    /// The pause of an actor, or of all agents, which covers agents and bots.
    private func pause(of member: FlowMember) -> Finding? {
        if let place = member.place, table.isPaused(place) {
            return Finding(verdict: .stop, reason: .pausedActor)
        }
        guard table.header.allAgentsPaused, member.session != nil else { return nil }
        return Finding(verdict: .stop, reason: .pausedAllAgents)
    }

    // MARK: 2. The rules

    /// Rules that cover a member in one way, in the order they are applied in.
    struct RuleGroup {
        var places: [UInt32] = []

        /// Whether it is not certain that they cover the member: then they only tighten.
        var isDoubtful = false
    }

    /// The rules that name the member's session.
    func rules(ofSession member: FlowMember) -> RuleGroup {
        guard let root = member.session?.inTable else { return RuleGroup() }
        return RuleGroup(places: index.rules.rules(for: .session(root)))
    }

    /// The rules for the member's agent in the project its session works in. Where nobody can say which that is, those
    /// for any of its projects may cover it.
    func rules(ofProject member: FlowMember) -> RuleGroup {
        guard let agent = member.place, let project = member.session?.project else { return RuleGroup() }
        switch project {
        case let .known(project):
            return RuleGroup(places: index.rules.rules(for: .agentInProject(agent: agent, project: project)))
        case .notKnown:
            return RuleGroup(places: index.rules.rules(inAnyProjectOf: agent), isDoubtful: true)
        }
    }

    /// The rules for the member's actor.
    func rules(ofActor member: FlowMember) -> RuleGroup {
        guard let place = member.place else { return RuleGroup() }
        return RuleGroup(places: index.rules.rules(for: .actor(place)), isDoubtful: member.isDoubtful)
    }

    /// The rules for every flow, which say the same to each of its members. One on a single host or domain matches only
    /// a flow known by its name, so most are never looked at. Each of these is in order, and not all of them together.
    func rulesForEveryone(_ keys: DestinationKeys) -> [RuleGroup] {
        [RuleGroup(places: index.rules.everyoneElse)] + keys.names.keys.compactMap { name in
            let places = index.rules.everyone(on: name.place)
            return places.isEmpty ? nil : RuleGroup(places: places)
        }
    }

    func matchesForEveryone(_ keys: DestinationKeys) -> RuleMatches {
        var matches = RuleMatches()
        for group in rulesForEveryone(keys) {
            take(group, keys, into: &matches)
        }
        return matches
    }

    private func matches(_ group: RuleGroup, _ keys: DestinationKeys) -> RuleMatches {
        var matches = RuleMatches()
        take(group, keys, into: &matches)
        return matches
    }

    /// Goes through rules in the table's order, up to the first that decides.
    private func take(_ group: RuleGroup, _ keys: DestinationKeys, into matches: inout RuleMatches) {
        for rule in group.places {
            guard matches.isReached(rule) else { return }
            guard let found = match(index.lists.place(ofRule: Int(rule)), keys) else { continue }
            let basis = group.isDoubtful ? .unconfirmed : found
            let verdict = table.rules[Int(rule)].verdict
            guard let use = MatchUse(verdict: verdict, basis: basis) else { continue }
            matches.take(RuleMatches.Match(rule: rule, isConfirmed: basis == .confirmed), verdict, as: use)
        }
    }

    private func finding(_ match: RuleMatches.Match) -> Finding {
        let rule = table.rules[Int(match.rule)]
        return Finding(
            verdict: rule.verdict,
            reason: .rule,
            isConfirmed: match.isConfirmed,
            rule: RuleID(rawValue: rule.id)
        )
    }

    // MARK: The answer

    /// The answer of the first rule that decides or, with none, of a live grant. The rules that name a member's session
    /// come first, then its agent's in its project, its actor's and those for everyone, as in the table's own order.
    ///
    /// A live grant answers every Hold on the way, whether it would decide or is only a floor: it is the person's own,
    /// newer answer to that hold. A Stop still stops, and a Note stands.
    func ruleOrGrant(_ rules: MemberRules, _ forEveryone: RuleMatches, floors: inout FloorRule) -> Outcome? {
        let grant = rules.grant
        return answer(rules.ofSession, namesSession: true, grant, &floors)
            ?? answer(rules.ofProject, namesSession: false, grant, &floors)
            ?? answer(rules.ofActor, namesSession: false, grant, &floors)
            ?? answer(forEveryone, namesSession: false, grant, &floors)
            ?? grant.map { Outcome(finding: floors.settle($0.finding), isSessionsOwn: $0.isSessionsOwn) }
    }

    /// What rules of one kind of subject answer, or `nil` where the next kind is asked. A live grant that names the
    /// session stands whichever rule answers before it, so that a rule that lets the flow through never leaves it held
    /// to more.
    private func answer(
        _ matches: RuleMatches,
        namesSession: Bool,
        _ grant: Outcome?,
        _ floors: inout FloorRule
    ) -> Outcome? {
        if let note = matches.noteFloor {
            floors.keep(finding(note))
        }
        if let hold = matches.holdFloor {
            floors.keep(hold: finding(hold), isGranted: grant != nil)
        }
        guard let found = matches.deciding.map(finding) else { return nil }
        let answer = found.verdict == .hold ? grant?.finding ?? found : found
        return Outcome(
            finding: floors.settle(answer),
            isSessionsOwn: namesSession || grant?.isSessionsOwn == true,
            isHoldGranted: floors.isHoldGranted,
            personsWord: answer.personsWord
        )
    }

    /// The Stop of the first rule that decides among those that name a session, its agent or its agent in a project;
    /// or its pause. Nothing else of an outer session holds against a rule or a grant that names the inner one.
    func stop(named rules: MemberRules) -> Finding? {
        rules.pause ?? rules.naming.map(finding).flatMap { $0.verdict == .stop ? $0 : nil }
    }
}

// MARK: 3. The grants

extension PolicyEvaluator {
    /// Where the table's grants for a subject stand. The others are never looked at.
    func grants(of subject: TableGrant.Subject) -> Range<Int> {
        let start = subject.order
        let first = TableSearch.first(in: 0 ..< table.grants.count) { table.grants[$0].order < start }
        let end = TableSearch.first(in: first ..< table.grants.count) { table.grants[$0].subject == subject }
        return first ..< end
    }
}

/// The first live grant that covers the flow: the table's before one that waits to reach it.
private extension PolicyEvaluator {
    func sessionGrant(for session: FlowMember.Session, _ question: Question) -> GrantID? {
        let id = session.inTable.flatMap { grant(for: .session($0), question) } ?? waiting(question) {
            guard case let .session(root) = $0 else { return false }
            return root == session.root
        }
        guard let id, !question.moment.hasEnded(session.root) else { return nil }
        return id
    }

    /// macOS on doubtful ground gets none, since a grant only loosens.
    func actorGrant(for member: FlowMember, _ question: Question) -> GrantID? {
        guard !member.isDoubtful else { return nil }
        return member.place.flatMap { grant(for: .actor($0), question) } ?? waiting(question) {
            guard case let .actor(actor) = $0 else { return false }
            return actor == member.actor
        }
    }

    func waiting(_ question: Question, for isSubject: (Grant.Subject.Kind) -> Bool) -> GrantID? {
        question.moment.waitingGrants.prefix(EvaluationMoment.waitingGrantsRead).first {
            isSubject($0.subject.kind) && $0.isLive(at: question.moment.time) && $0.matches(question.destination)
        }?.id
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
        case let .host(host): keys.names.key(at: host)?.exact == .confirmed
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
