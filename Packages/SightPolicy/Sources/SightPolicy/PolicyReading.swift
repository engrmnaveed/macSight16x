// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// A policy, read for one flow at a time in the evaluator's order (policy-engine §2), with two things left out.
///
/// The pauses: they say nothing of a destination, and end when the person lifts them. An action is judged as if there
/// were none. And the signals: no action on a review item changes them. Where only the score would decide, nothing says
/// that the flow passes, so it does not count as let through.
struct PolicyReading {
    /// The policy, which an action's change can be tried on. Its rules stay those it was made with.
    var policy: Policy
    let context: ReviewContext

    /// The rules that name each actor, or everyone, in the order they are applied in.
    private let rules: [ActorRef?: [Rule]]

    init(_ policy: Policy, _ context: ReviewContext) {
        self.policy = policy
        self.context = context
        rules = Dictionary(grouping: policy.rulesByPrecedence) { rule in
            switch rule.subject.kind {
            case let .actor(actor): actor
            case let .session(root): try? ActorRef.agent(key: root.agent)
            case let .agentInProject(agent, _): try? ActorRef.agent(key: agent)
            case .everyone: nil
            }
        }
    }

    // MARK: Steps 2 to 7

    /// What made an answer.
    enum Source: Equatable {
        case rule(RuleID)
        case grant(GrantSubject)
        case list(ScopeList)
        /// The mode is Watch, and nothing that acts in it stopped the flow.
        case watch
        /// Nothing names the destination: the mode, the score or the scope's setting for something new decides.
        case nothing
    }

    /// What the policy answers, and what made it.
    struct Answer: Equatable {
        let verdict: Verdict
        let source: Source

        /// Whether a rule that names this very session made it, or a grant that does is live beside it: such a grant
        /// stands whichever rule answers before it (§2).
        var isSessionsOwn = false

        /// Whether it comes from a scope of the agent's that is not the one an entry for the session goes in.
        var isOtherScopes = false

        /// The stricter of a floor met before and this.
        func atLeast(_ floor: Answer?) -> Answer {
            guard var floor, floor.verdict.isStricter(than: verdict) else { return self }
            floor.isSessionsOwn = isSessionsOwn
            return floor
        }
    }

    /// What the policy says of one member's flow to a destination, in a mode, with or without the live grants.
    func answer(
        for member: Member,
        _ destination: FlowDestination,
        in mode: Mode,
        withGrants: Bool
    ) -> Answer {
        let grant = withGrants ? grant(for: member, destination) : nil
        var floor: Answer?
        var ruled: Answer?
        for (rule, use) in matches(member, destination) {
            let answer = Answer(
                verdict: rule.verdict,
                source: .rule(rule.id),
                isSessionsOwn: rule.subject.isSession || grant?.isSessionsOwn == true
            )
            if rule.verdict == .hold, var grant {
                // The person's own, newer answer to that hold.
                guard use == .decides else { continue }
                grant.isSessionsOwn = answer.isSessionsOwn
                ruled = grant.atLeast(floor)
            } else if use == .decides {
                ruled = answer.atLeast(floor)
            } else {
                floor = answer.atLeast(floor)
            }
            if ruled != nil {
                break
            }
        }
        ruled = ruled ?? grant?.atLeast(floor)
        guard mode != .watch else {
            guard let ruled, ruled.verdict == .stop else { return Answer(verdict: .pass, source: .watch) }
            return ruled
        }
        return ruled ?? scoped(member, destination, in: mode).atLeast(floor)
    }

    /// Whether the first rule that decides among those naming a session, its agent or its agent in a project stops the
    /// flow. Nothing else of an enclosing session holds against a rule or a grant that names the inner one.
    func isStopped(byRuleNaming member: Member, _ destination: FlowDestination) -> Bool {
        matches(member, destination)
            .first { rule, use in use == .decides && rule.subject.kind.namesSomeone }?.rule.verdict == .stop
    }

    /// The rules that match a member's flow, in order, and how each counts.
    private func matches(_ member: Member, _ destination: FlowDestination) -> [(rule: Rule, use: MatchUse)] {
        let naming = member.actor.flatMap { rules[$0] } ?? []
        return (naming + (rules[nil] ?? [])).compactMap { rule in
            guard let covers = member.isCovered(by: rule.subject.kind),
                  let basis = match(rule.destination, destination, verdict: rule.verdict, agent: rule.subject.agent),
                  let use = MatchUse(verdict: rule.verdict, basis: min(covers, basis))
            else { return nil }
            return (rule, use)
        }
    }

    /// The live grant that covers a member's flow: one for the session before one for its actor. One for a session that
    /// has ended is over, whatever it says.
    func grant(for member: Member, _ destination: FlowDestination) -> Answer? {
        let covering = policy.grants.filter { $0.isLive(at: context.moment) && $0.matches(destination) }
        for grant in covering {
            if case let .session(root) = grant.subject.kind, root == member.root, context.session(root) != nil {
                return Answer(verdict: .pass, source: .grant(grant.subject), isSessionsOwn: true)
            }
        }
        for grant in covering {
            if case let .actor(actor) = grant.subject.kind, actor == member.actor {
                return Answer(verdict: .pass, source: .grant(grant.subject))
            }
        }
        return nil
    }

    // MARK: Scopes

    /// What a member's scope gives or, where it may be under any of several, the strictest they give. Of equals the
    /// session's own scope is named, and one that names the destination before one that does not.
    private func scoped(_ member: Member, _ destination: FlowDestination, in mode: Mode) -> Answer {
        var strictest: Answer?
        for (scope, isOther) in scopes(of: member) {
            var found = answer(of: scope, member, destination, in: mode)
            found.isOtherScopes = isOther
            guard let current = strictest else {
                strictest = found
                continue
            }
            let namesMore = found.verdict == current.verdict && current.source == .nothing && found.source != .nothing
            if namesMore || found.verdict.isStricter(than: current.verdict) {
                strictest = found
            }
        }
        return strictest ?? Answer(verdict: .pass, source: .nothing)
    }

    /// The scopes a member is held to, its own project's or default one first; `nil` stands for having none.
    private func scopes(of member: Member) -> [(scope: Scope?, isOther: Bool)] {
        guard let actor = member.actor else { return [(nil, false)] }
        let all = policy.scopes.filter { $0.owner == actor }
        let standard = all.first { $0.project == nil } ?? context.preset(of: actor).map { key in
            Preset.named(key).scope(id: Self.registrys, owner: actor, project: nil)
        }
        var own = standard
        if let project = member.project, let its = all.first(where: { $0.project == project }) {
            own = its
        }
        // An entry for a session whose project is not known goes in the default scope (§6), so that one is its own.
        guard member.isUnderEveryScope else { return [(own, false)] }
        // With no default, it may work in a project that has no scope.
        let every = [standard] + all.filter { $0.project != nil }
        return [(own, false)] + every.filter { $0 != own }.map { ($0, true) }
    }

    /// The identifier of a scope no policy holds: the registry's default for an agent.
    private static let registrys = ScopeID(rawValue: UUIDWords.zero)

    /// What one scope gives: Never, then Always ask, then May reach, then what holds outside it.
    private func answer(
        of scope: Scope?,
        _ member: Member,
        _ destination: FlowDestination,
        in mode: Mode
    ) -> Answer {
        guard let scope else {
            guard member.root != nil else { return Answer(verdict: .pass, source: .nothing) }
            return Answer(verdict: mode == .lockdown ? .stop : .note, source: .nothing)
        }
        var floor: Answer?
        for list in ScopeList.allCases {
            let bases = scope.entries(list).filter { list != .mayReach || $0.target != .anywhere }
                .compactMap { match($0, destination, verdict: list.verdict, agent: scope.owner.agent) }
            guard let use = bases.max().flatMap({ MatchUse(verdict: list.verdict, basis: $0) }) else { continue }
            let found = Answer(verdict: list.verdict, source: .list(list))
            guard use == .floor else { return found.atLeast(floor) }
            floor = found.atLeast(floor)
        }
        // A scope that reaches anywhere still says what becomes of something new, in Lockdown too.
        let isAnywhere = scope.mayReach.contains {
            $0.target == .anywhere && match($0, destination, verdict: .pass, agent: nil) != nil
        }
        let outside = mode == .lockdown && !isAnywhere ? Verdict.stop : scope.onNew.least
        return Answer(verdict: outside, source: .nothing).atLeast(floor)
    }

    /// What a match of an entry rests on, as the evaluator reads the compiled table. An entry on a category or a
    /// service covers what lies beneath another's domain or block only to tighten, and unconfirmed (§8.2).
    private func match(
        _ entry: ScopeEntry,
        _ destination: FlowDestination,
        verdict: Verdict,
        agent: AgentKey?
    ) -> MatchBasis? {
        let basis = listed(entry, destination, verdict: verdict, agent: agent)
        guard basis == .confirmed, !isOwn(entry.target, destination) else { return basis }
        return verdict == .pass ? nil : .unconfirmed
    }

    /// Whether a destination that a category or a service matches is its own. Any other target is what the person
    /// named, whatever lies beneath it.
    private func isOwn(_ target: ScopeEntry.Target, _ destination: FlowDestination) -> Bool {
        lazy var owners = context.compiler.classes.owners(of: destination, namesOnly: context.namesOnly != nil)
        return switch target {
        case let .category(key): owners.contains { $0.category == key }
        case let .service(key): owners.contains { $0.key == key }
        default: true
        }
    }

    /// What a match of an entry with any domain or block it stands for rests on. While the suffix list is not known, a
    /// name that is only under a domain matches an entry that tightens unconfirmed, and one that loosens not at all
    /// (§8.2). An entry that would let a whole public suffix through is in no table (§8.3).
    private func listed(
        _ entry: ScopeEntry,
        _ destination: FlowDestination,
        verdict: Verdict,
        agent: AgentKey?
    ) -> MatchBasis? {
        let effect = EntryEffect(verdict)
        guard let basis = entry.match(destination, effect: effect, agent: agent, expansion: context.expansion) else {
            return nil
        }
        guard let namesOnly = context.namesOnly else {
            return verdict == .pass && isOnPublicSuffix(entry) ? nil : basis
        }
        var exact = entry
        if case let .domain(name) = entry.target {
            exact.target = .host(name)
        }
        return exact.match(destination, effect: effect, agent: agent, expansion: namesOnly)
            ?? (verdict == .pass ? nil : .unconfirmed)
    }

    private func isOnPublicSuffix(_ entry: ScopeEntry) -> Bool {
        guard case let .domain(name) = entry.target else { return false }
        return context.compiler.suffixes.registrableDomain(of: name.host, in: .icannAndPrivate) == .none
    }
}

private extension RuleSubject {
    var isSession: Bool {
        if case .session = kind {
            true
        } else {
            false
        }
    }
}

private extension RuleSubject.Kind {
    /// Whether it is for somebody rather than for every flow.
    var namesSomeone: Bool {
        if case .everyone = self {
            false
        } else {
            true
        }
    }
}

private extension OnNew {
    /// The least the setting gives something new, whatever the score.
    var least: Verdict {
        switch self {
        case .scored, .note: .note
        case .hold: .hold
        case .stop: .stop
        }
    }
}
