// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy

/// Sessions of one agent inside each other, and flows with many names: what a decision works out once and reads for
/// all of them, or finds in another way.
extension RandomDraw {
    /// Two to five sessions of one agent, each inside the next, all with a record in the table: most in one project,
    /// the rest in another or in one that nobody knows.
    mutating func crowd() -> [FlowSession] {
        let agent = random.pick(RandomInputs.agents)
        let roots = (0 ..< 2 + random.below(4)).map { index in
            SessionRoot(
                process: ProcessKey(pid: Int32(1000 + index), startMicroseconds: 0),
                agent: agent,
                rule: .codeSignature
            )
        }
        let shared = random.pick(projects)
        return roots.enumerated().map { place, root in
            let project: ProjectID? = random.pick([shared, shared, shared, random.pick(projects), nil])
            return try! FlowSession(
                root: root,
                kind: .agent,
                chain: SessionChain(
                    sessions: Array(roots[(place + 1)...]),
                    leftOut: 0,
                    isComplete: !random.chance(5)
                ),
                project: project.map(Observed.known) ?? .unknown(.notReported)
            )
        }
    }

    /// Rules and grants for one of a crowd's sessions, for its agent in a project and for the agent.
    mutating func add(to policy: inout Policy, for crowd: [FlowSession]) {
        guard let agent = crowd.first?.root.agent else { return }
        for _ in 0 ..< 2 + random.below(7) {
            let subject: RuleSubject = switch random.below(4) {
            case 0, 1: try! .session(root: random.pick(crowd).root)
            case 2: try! .agentInProject(agent: agent, project: random.pick(projects))
            default: .actor(try! .agent(key: agent))
            }
            var rule = rule()
            rule.subject = subject
            if random.chance(3) {
                rule.destination = ScopeEntry(.anywhere, ports: random.pick([nil, PortRange(443), PortRange(22)]))
            }
            policy.rules.append(rule)
        }
        for index in 0 ..< random.below(5) {
            policy.grants.append(RandomDecision.grant(0x70000 + index, of: random.pick(crowd).root, &random))
        }
    }
}

extension RandomInputs {
    /// Every host and domain the policy and the knowledge base name.
    var allNames: [String] {
        let entries = policy.scopes.flatMap { $0.never + $0.alwaysAsk + $0.mayReach } + policy.rules.map(\.destination)
        let named = entries.compactMap { entry -> String? in
            switch entry.target {
            case let .host(name), let .domain(name): name.text
            default: nil
            }
        }
        return named + classes.services.flatMap { $0.domains + $0.sharedDomains }.map(\.text)
    }
}

extension PolicyEvaluator {
    /// What the table's entries can match a destination by, as a decision looks it up.
    func keys(of destination: FlowDestination) -> DestinationKeys {
        DestinationKeys(destination, DestinationPlaces(destination, in: table.pool), table: table, index: index)
    }
}

extension RandomInputs {
    /// Makes a list of some scopes long, by addresses in one of three, and in one table of four by names in one scope.
    static func lengthen(_ scopes: inout [Scope], _ random: inout TableRandom) {
        let lists: [WritableKeyPath<Scope, [ScopeEntry]>] = [\.never, \.alwaysAsk, \.mayReach]
        for place in scopes.indices where random.chance(3) {
            scopes[place][keyPath: random.pick(lists)] += manyAddresses(&random)
        }
        if !scopes.isEmpty, random.chance(4) {
            scopes[random.below(scopes.count)][keyPath: random.pick(lists)] += deepNames(&random)
        }
    }

    /// A name of the fewest bytes a name can have, so that one under it can have the most labels.
    static let shortest = "x.y"

    /// The name with more labels before it: a few, just past what a list can hold, any number, or nearly as many as a
    /// host name can have.
    static func lengthened(_ name: String, _ random: inout TableRandom) -> String {
        let labels = name.split(separator: ".").count
        let most = min(HostName.maximumLabels - labels, (HostName.maximumBytes - name.utf8.count) / 2)
        let count = switch random.below(4) {
        case 0: random.below(5)
        case 1: max(0, HostName.maximumListedLabels - labels) + random.below(3)
        case 2: random.below(most + 1)
        default: most - random.below(5)
        }
        return String(repeating: random.pick(["a.", "b."]), count: count) + name
    }

    /// Entries on four names of the most labels an entry can have and on the domains above them, at every depth: a
    /// flow known by several of them has more keys than are only searched.
    static func deepNames(_ random: inout TableRandom) -> [ScopeEntry] {
        (0 ..< 60 + random.below(60)).map { _ in
            let label = random.pick(["a.", "b."])
            let most = HostName.maximumListedLabels - 2
            let count = random.chance(3) ? most : random.below(most + 1)
            let name = Fixture.domain(String(repeating: label, count: count) + random.pick(["deep.example", shortest]))
            return ScopeEntry(
                random.chance(3) ? .host(name) : .domain(name),
                ports: random.pick([nil, PortRange(443), PortRange(22)]),
                direction: random.chance(4) ? .inbound : .outbound
            )
        }
    }
}

extension RandomDecision {
    /// As many names as a flow can have, all of them known to the table or under one that is, so that most lists are
    /// shorter than they are.
    mutating func manyNames(for other: FlowDestination) -> FlowDestination {
        let known = inputs.allNames
        guard !known.isEmpty else { return other }
        let sources: [NameSource] = random.pick([
            [.flow, .dnsAnswer, .tlsClientHello], [.dnsAnswer], [.flow, .dnsAnswer],
        ])
        return FlowDestination(
            names: sources.flatMap { source in
                (0 ..< FlowDestination.mostNames(from: source)).map { _ in
                    let name = random.pick(known)
                    return Fixture.name(random.chance(3) ? RandomInputs.lengthened(name, &random) : name, source)
                }
            },
            remote: other.remote,
            direction: other.direction
        )
    }
}
