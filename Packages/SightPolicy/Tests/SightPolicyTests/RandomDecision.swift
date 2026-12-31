// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy

/// A random table and what the evaluator is asked of it: flows of the table's own sessions as often as not, rules and
/// grants that name them, and moments near the grants' own times, so that every step of the evaluation is met.
struct RandomDecision {
    /// What one evaluation is asked.
    struct Asked {
        var flow: FlowKey
        let facts: SignalFacts
        var moment: EvaluationMoment
    }

    let seed: UInt64
    let inputs: RandomInputs
    let table: DecisionTable
    let evaluator: PolicyEvaluator
    var random: TableRandom

    /// Only the comparison with the plain rule needs a reader. All flows of this draw share its table.
    private(set) lazy var reference: TableReference = .init(table)

    /// Whether the public suffix list was read when the table was compiled.
    let suffixes: PublicSuffixList

    init(seed: UInt64, inputs given: RandomInputs? = nil) throws {
        self.seed = seed
        var draw = RandomDraw(seed: seed)
        inputs = given ?? RandomInputs(decisionsFrom: &draw)
        suffixes = draw.random.chance(4) ? .notRead : TableFixture.suffixes
        table = try inputs.compile(suffixes: suffixes)
        evaluator = PolicyEvaluator(table)
        random = draw.random
    }

    /// The evaluator of the same inputs with another policy.
    func evaluator(changing change: (inout Policy) -> Void) throws -> PolicyEvaluator {
        try PolicyEvaluator(table(changing: change))
    }

    /// The table of the same inputs with another policy.
    func table(changing change: (inout Policy) -> Void) throws -> DecisionTable {
        var policy = inputs.policy
        change(&policy)
        return try table(of: policy, inputs.history, with: suffixes)
    }

    /// The evaluator of the same policy with another history and public suffix list.
    func evaluator(of history: DestinationHistory, with list: PublicSuffixList) throws -> PolicyEvaluator {
        try PolicyEvaluator(table(of: inputs.policy, history, with: list))
    }

    private func table(
        of policy: Policy,
        _ history: DestinationHistory,
        with list: PublicSuffixList
    ) throws -> DecisionTable {
        let changed = RandomInputs(
            policy: policy,
            classes: inputs.classes,
            sessions: inputs.sessions,
            history: history
        )
        return try changed.compile(suffixes: list)
    }

    // MARK: Asking

    mutating func asked() -> Asked {
        var flow = RandomFlow.flow(&random)
        if !random.chance(4) {
            flow.actor = .session(session())
        }
        if random.chance(3) {
            flow.destination = destination(from: flow.destination)
        } else if random.chance(8) {
            flow.destination = manyNames(for: flow.destination)
        }
        return Asked(flow: flow, facts: RandomFlow.facts(&random), moment: moment())
    }

    /// One of the table's sessions, as its flows may name it: with its chain or without, and with its project, another
    /// or none that is known.
    private mutating func session() -> FlowSession {
        let session = random.pick(inputs.sessions)
        let known = session.chain.sessions
        let chains = [session.chain, .none, SessionChain(sessions: known, leftOut: 1, isComplete: true)]
        return try! FlowSession(
            root: session.root,
            kind: session.kind,
            chain: random.chance(4) ? random.pick(chains) : session.chain,
            project: random.pick([session.project, session.project, .unknown(.notReported), .known(Fixture.project)])
        )
    }

    /// A destination that a grant or a rule names, as the flow gives it.
    private mutating func destination(from other: FlowDestination) -> FlowDestination {
        let granted = inputs.policy.grants.map(\.destination)
        let ruled = inputs.policy.rules.compactMap { rule -> Grant.Destination? in
            switch rule.destination.target {
            case let .host(name), let .domain(name): .host(name)
            case let .range(range): .address(range.prefix.internetAddress)
            default: nil
            }
        }
        guard !(granted + ruled).isEmpty else { return other }
        switch random.pick(granted + ruled) {
        case let .host(name):
            let source: NameSource = random.pick([.flow, .flow, .dnsAnswer, .tlsClientHello])
            let text = random.chance(4) ? RandomInputs.lengthened(name.text, &random) : name.text
            return FlowDestination(
                names: [Fixture.name(text, source)],
                remote: other.remote,
                direction: other.direction
            )
        case let .address(address):
            return FlowDestination(
                names: other.names,
                remote: .known(Endpoint(address: address, port: random.pick([443, 443, 22]))),
                direction: other.direction
            )
        }
    }

    private mutating func moment() -> EvaluationMoment {
        let roots = inputs.sessionRoots
        // Random grants are issued within half a second of zero and last up to a day.
        let near = Int64(random.below(1_200_000)) - 600_000
        var waiting: [Grant] = []
        if random.chance(3) {
            let count = random.chance(20) ? 70 : 1 + random.below(3)
            waiting = (0 ..< count).map { index in
                Self.grant(0x90000 + index, of: random.pick(roots), &random)
            }
        }
        return EvaluationMoment(
            time: PolicyTime(microseconds: random.chance(4) ? near + Int64(random.below(86_400_000_000)) : near),
            waitingGrants: waiting,
            endedSessions: endedSessions(of: roots)
        )
    }

    /// None in most, else a few, and now and then more than are read.
    private mutating func endedSessions(of roots: [SessionRoot]) -> [SessionRoot] {
        guard random.chance(4) else { return [] }
        guard !random.chance(12) else {
            return Array(repeating: random.pick(roots), count: EvaluationMoment.endedSessionsRead + 1)
        }
        return (0 ... random.below(3)).map { _ in random.pick(roots) }
    }

    /// A grant for a session or its agent.
    static func grant(_ id: Int, of root: SessionRoot, _ random: inout TableRandom) -> Grant {
        let issued = PolicyTime(microseconds: Int64(random.below(1_000_000)) - 500_000)
        let destination: Grant.Destination = random.chance(2)
            ? .host(Fixture.domain(RandomInputs.name(&random))) : .address(RandomInputs.address(&random))
        guard random.chance(3) else {
            return try! .forSession(
                id: GrantID(rawValue: Fixture.id(id)),
                root: root,
                destination: destination,
                issued: issued
            )
        }
        return try! Grant(
            id: GrantID(rawValue: Fixture.id(id)),
            subject: .actor(.agent(key: root.agent)),
            destination: destination,
            kind: .untilTime,
            issued: issued,
            expires: issued.adding(microseconds: 1 + Int64(random.below(86_400_000_000)))
        )
    }
}

extension RandomInputs {
    /// The history as the app keeps it with this knowledge base: a name on a service's own domain is that service's
    /// (policy-engine §8.7), so none stands under its name.
    var historyKeyedByService: DestinationHistory {
        let owned = classes.services.flatMap(\.domains).map(\.text)
        func keyed(_ known: Set<KnownDestination>) -> Set<KnownDestination> {
            known.filter { destination in
                guard case let .name(name) = destination else { return true }
                return !owned.contains { name.untrusted == $0 || name.untrusted.hasSuffix("." + $0) }
            }
        }
        return DestinationHistory(
            byActor: history.byActor.mapValues(keyed),
            onThisMac: keyed(history.onThisMac),
            usualUpload: history.usualUpload
        )
    }

    /// Every session the inputs name: those they give and those these were started inside.
    var sessionRoots: [SessionRoot] {
        sessions.flatMap { [$0.root] + $0.chain.sessions }
    }

    /// Entries on narrow blocks near the addresses random flows go to: too few to be searched, or enough in a table
    /// with a few lengths of block.
    static func manyAddresses(_ random: inout TableRandom) -> [ScopeEntry] {
        (0 ... PolicyEvaluator.fewEntries + random.below(random.pick([40, 40, 140]))).map { _ in
            let address = address(&random).ipv4MappedAsIPv4
            let lengths: [UInt8] = address.family == .ipv4 ? [24, 28, 30, 31, 32] : [64, 120, 126, 127, 128]
            return ScopeEntry(
                DecisionListTests.block(address, random.pick(lengths)),
                ports: random.pick([nil, PortRange(443), PortRange(22)]),
                direction: random.chance(4) ? .inbound : .outbound
            )
        }
    }

    /// Inputs with at least one session, some of whose enclosing sessions the table knows too, with rules and grants
    /// that name them, and with nobody paused in most.
    init(decisionsFrom draw: inout RandomDraw) {
        var policy = draw.policy()
        var sessions = draw.sessions()
        while sessions.isEmpty {
            sessions = draw.sessions()
        }
        for session in sessions {
            for (place, root) in session.chain.sessions.enumerated()
                where !sessions.contains(where: { $0.root == root }) && !draw.random.chance(3)
            {
                try! sessions.append(FlowSession(
                    root: root,
                    kind: .agent,
                    chain: SessionChain(
                        sessions: Array(session.chain.sessions[..<place]),
                        leftOut: 0,
                        isComplete: !draw.random.chance(4)
                    ),
                    project: draw.random.chance(3) ? .unknown(.notReported) : .known(draw.random.pick(draw.projects))
                ))
            }
        }
        let roots = sessions.flatMap { [$0.root] + $0.chain.sessions }
        if !draw.random.chance(5) {
            policy.paused = Policy.Paused(actors: [], allAgents: false)
        }
        for _ in 0 ..< draw.random.below(6) {
            var rule = draw.rule()
            let root = draw.random.pick(roots)
            let subject: RuleSubject = draw.random.chance(2)
                ? try! .session(root: root)
                : try! .agentInProject(agent: root.agent, project: draw.random.pick(draw.projects))
            rule = Rule(id: rule.id, subject: subject, destination: rule.destination, verdict: rule.verdict)
            policy.rules.append(rule)
        }
        for index in 0 ..< draw.random.below(6) {
            policy.grants.append(RandomDecision.grant(0x80000 + index, of: draw.random.pick(roots), &draw.random))
        }
        if draw.random.chance(3) {
            let crowd = draw.crowd()
            draw.add(to: &policy, for: crowd)
            sessions += crowd
        }
        Self.lengthen(&policy.scopes, &draw.random)
        self.init(policy: policy, classes: draw.classes, sessions: sessions, history: draw.history())
    }
}
