// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy

/// Policies, knowledge bases, histories and flows that make a decision as long as admission, the readers and a flow's
/// own caps allow (policy-engine §8.6), for `EvaluatorCostTests`.
///
/// Every entry, rule and grant bears on the flow and none lets it through or stops it, since one that did could end the
/// walk early. The flow is then scored by each agent, which reads the history too.
enum LongestWalk {
    /// The port of every flow here, which no entry is for.
    static let port: UInt16 = 65000

    // MARK: Who

    /// Nine agents, each with as many model hosts as an entry of the registry may list. They have no default scope in
    /// the policies here, so each gets the registry's beside its own 128.
    static let agents = (0 ..< 9).map { AgentKey(rawValue: "agent-\($0)") }

    static let registry = try! RegistryLimitFile.registry(agents.map { agent in
        RegistryLimitFile.Entry(
            key: agent.rawValue,
            hosts: (0 ..< RegistryLimits.modelHosts).map { "m\($0).\(agent.rawValue).example" }
        )
    })

    /// A session with eight others around it, four in the flow's key and four in the table's record of it: the most a
    /// flow can have. Nobody knows their projects, so each is held to every scope of its agent.
    struct Around {
        let name: String
        /// The agents the sessions are of, in turn.
        let agents: [AgentKey]

        var roots: [SessionRoot] {
            (0 ..< 9).map { TableFixture.root(pid: Int32(700 + $0), agent: agents[$0 % agents.count]) }
        }

        var key: FlowSession {
            DecisionCase.session(roots[0], inside: Array(roots[1 ... 4]), project: nil)
        }

        /// The table's record of the flow's own session, and of each around it.
        var records: [FlowSession] {
            roots.enumerated().map { place, root in
                DecisionCase.session(root, inside: place == 0 ? Array(roots[5 ... 8]) : [], project: nil)
            }
        }
    }

    static let app = try! AppSignature(team: "EXAMPLETM1", signingIdentifier: "com.example.walk")

    static let nineAgents = Around(name: "nine agents", agents: agents)
    static let oneAgent = Around(name: "nine sessions of one agent", agents: [agents[0]])

    // MARK: Where

    /// The most names a flow keeps, and every domain above them that a list can hold.
    struct Names {
        /// How many the flow itself, DNS answers and the TLS handshake give.
        static let counts = sources.map(FlowDestination.mostNames(from:))
        private static let sources = [NameSource.flow, .dnsAnswer, .tlsClientHello]

        /// How long they are.
        let shape: String
        /// The names, by their source. The flow's own are bound, and the handshake's contradict them.
        let given: [String]
        /// For each of them, its domains of 2 labels to 16.
        let domains: [[String]]

        /// `label` is each label but the last two, which are one letter. With more labels than a list can hold, only
        /// the domains above the name are listed.
        init(labels: Int, of label: String) {
            shape = "names of \(labels) labels in \((labels - 2) * (label.utf8.count + 1) + 3) bytes"
            let ends = zip(["a", "b", "c"], Self.counts).flatMap { source, count in
                "abcdefghijklmnop".prefix(count).map { "\(source).\($0)" }
            }
            domains = ends.map { end in
                (2 ... min(labels, HostName.maximumListedLabels)).map {
                    String(repeating: label + ".", count: $0 - 2) + end
                }
            }
            given = ends.map { String(repeating: label + ".", count: labels - 2) + $0 }
        }

        /// The domains of the claimed names, those that contradict the bound ones last.
        var claimed: [String] {
            domains.dropFirst(Self.counts[0]).flatMap(\.self)
        }

        /// The flow's far end, by these names.
        func destination(_ address: InternetAddress? = twoAddresses) -> FlowDestination {
            let from = zip(Self.sources, Self.counts).flatMap { Array(repeating: $0, count: $1) }
            let names = zip(given, from).map { Fixture.name($0, $1) }
            return Fixture.destination(names, address: address, port: port)
        }
    }

    /// As many labels as a list can hold, and near the 253 bytes a name can have.
    static let longNames = Names(labels: HostName.maximumListedLabels, of: "abcdefghijklmnop")

    /// An address that carries another in NAT64, so that both are looked for among a list's blocks.
    static let twoAddresses = Address.any("64:ff9b::198.51.100.7")

    // MARK: What is known

    /// A knowledge base that lists every domain of the claimed names, each as a service of its own, so that the flow
    /// belongs to as many services as it can. The bound names are not in it: a name of no service is looked for in the
    /// history by every domain above it.
    static func classes(_ names: Names) throws -> DestinationClasses {
        try DestinationClasses(
            identity: TableFixture.identity,
            services: names.claimed.enumerated().map { place, domain in
                try DestinationClassesTests.service("s\(place)", domains: [domain])
            }
        )
    }

    /// Every actor has reached every service and thousands of hosts, and none the flow's own name, which is looked for
    /// by each domain above it before the flow is said to go somewhere new.
    static func history(_ names: Names, of actors: [ActorRef]) -> DestinationHistory {
        let hosts = (0 ..< 4000).map { "reached\($0).example" }
        let services = names.claimed.indices.map { KnownDestination.service(try! ServiceKey("s\($0)")) }
        let reached = Set(hosts.map { KnownDestination.name(TableFixture.observed($0)) } + services)
        return DestinationHistory(
            byActor: Dictionary(uniqueKeysWithValues: actors.map { ($0, reached) }),
            onThisMac: reached,
            usualUpload: [:]
        )
    }

    // MARK: What the policy says

    /// What the entries of the scopes and the rules are on.
    enum Kind: CaseIterable {
        /// The flow's names and the domains above them, on other ports.
        case names
        /// The claimed ones of those, on every port: a match is only a floor, so each is met and the walk goes on.
        case claimed
        /// The services it belongs to, on other ports.
        case services
        /// Addresses beside the flow's.
        case addresses
        /// Anywhere, on ranges of other ports.
        case ports
        /// Each of them in turn.
        case everything

        /// One of as many different entries as a policy may hold.
        func entry(_ index: Int, _ names: Names) -> ScopeEntry {
            switch self {
            case .names:
                let hosts = names.domains.count * names.domains[0].count
                // Not in order, so that each list has names from all over the pool.
                let host = index * 1009 % hosts
                let name = names.domains[host % names.domains.count][host / names.domains.count]
                return ScopeEntry(.host(Fixture.domain(name)), ports: PortRange(UInt16(1 + index / hosts)))
            case .claimed:
                let claimed = names.claimed
                return ScopeEntry(.host(Fixture.domain(claimed[index * 1009 % claimed.count])))
            case .services:
                let services = names.claimed.count
                let key = try! ServiceKey("s\(index * 1009 % services)")
                return ScopeEntry(.service(key), ports: PortRange(UInt16(1 + index / services)))
            case .addresses:
                return ScopeEntry(EvaluatorCostTests.address(index))
            case .ports:
                let ports = try! PortRange(UInt16(1 + index % 512), UInt16(512 + index / 512))
                return ScopeEntry(.anywhere, ports: ports)
            case .everything:
                return [Kind.names, .services, .addresses, .ports][index % 4].entry(index, names)
            }
        }
    }

    /// The most each agent may have: so many scopes, which share 4,096 entries out evenly over all their lists.
    static func scopes(_ count: Int, _ agents: [AgentKey], _ kind: Kind, _ names: Names) -> [Scope] {
        let size = TableBudget.entriesOfOneAgent / count
        let lists = (0 ..< count).map { number in
            (number * size ..< (number + 1) * size).map { place in
                // A Never stops a name the program only claimed, so none is on one.
                kind != .claimed ? kind.entry(place, names)
                    : place % 3 == 0 ? Kind.names.entry(place, names) : kind.entry(place / 3, names)
            }
        }
        return agents.enumerated().flatMap { place, agent in
            lists.enumerated().map { number, entries in
                func list(_ part: Int) -> [ScopeEntry] {
                    stride(from: (part + 3 - number * size % 3) % 3, to: size, by: 3).map { entries[$0] }
                }
                var scope = try! CompileCase.scope(
                    place * count + number,
                    owner: .agent(key: agent),
                    project: ProjectID(rawValue: Fixture.id(0x90000 + number)),
                    mayReach: list(1),
                    never: list(0)
                )
                scope.alwaysAsk = list(2)
                return scope
            }
        }
    }

    /// Every length a block may have, in a list of another actor's: an agent's list of up to eight entries for each is
    /// then gone through one by one.
    static let everyLength: Scope = {
        let blocks = [DecisionListTests.siteV6, SignalCase.elsewhere].flatMap { address in
            (0 ... UInt8(PolicyAddress(address).family == .ipv4 ? 32 : 128)).map { length in
                ScopeEntry(DecisionListTests.block(address, length), ports: PortRange(22))
            }
        }
        return CompileCase.scope(0x9999, owner: TableFixture.appActor, never: blocks)
    }()

    /// As many Hold rules as a policy may have, for these subjects in turn.
    static func rules(_ subjects: [RuleSubject], _ kind: Kind, _ names: Names) -> [Rule] {
        (0 ..< TableBudget.mostInPolicy(.rules)).map { place in
            Rule(
                id: TableFixture.ruleID(place),
                subject: subjects[place % subjects.count],
                destination: kind.entry(place, names),
                verdict: .hold
            )
        }
    }

    /// As many live grants as a policy may have, for these actors in turn, on names the program only claimed, which no
    /// grant covers.
    static func grants(_ actors: [ActorRef], _ names: Names) -> [Grant] {
        let claimed = names.claimed.map(Fixture.domain)
        return (0 ..< TableBudget.mostInPolicy(.grants)).map { place in
            grant(place, actors[place % actors.count], claimed[place % claimed.count])
        }
    }

    /// A live grant for an actor on a host.
    static func grant(_ id: Int, _ actor: ActorRef, _ host: DomainName) -> Grant {
        try! Grant(
            id: TableFixture.grantID(id),
            subject: .actor(actor),
            destination: .host(host),
            kind: .untilTime,
            issued: TableFixture.issued,
            expires: TableFixture.issued.adding(microseconds: 3600 * PolicyTime.microsecondsPerSecond)
        )
    }
}
