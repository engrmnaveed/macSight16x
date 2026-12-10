// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightNet

/// One line of a scope's list, or the destination of a rule: a target, an optional port range and a direction.
public struct ScopeEntry: Sendable, Hashable, Codable {
    /// What an entry names.
    public enum Target: Sendable, Hashable, Codable {
        /// Every service the knowledge base places in a category.
        case category(CategoryKey)
        /// One service of the knowledge base.
        case service(ServiceKey)
        /// A domain and every name under it.
        case domain(DomainName)
        /// One host name.
        case host(DomainName)
        /// One address.
        case address(InternetAddress)
        /// A block of addresses.
        case range(AddressRange)
        /// Every destination.
        case anywhere
        /// The hosts of the agent's own model provider.
        case ownModelProvider
        /// The services the agent is connected to. Nothing says which they are yet, so it matches nothing.
        case connectedServices

        /// How narrow the target is, for ordering rules: 0 for a host or an address, 1 for a domain or a block, 2 for
        /// a category, a service or a group of the agent's, 3 for anywhere (policy-engine §2).
        public var specificity: Int {
            switch self {
            case .host, .address: 0
            case .domain, .range: 1
            case .category, .service, .ownModelProvider, .connectedServices: 2
            case .anywhere: 3
            }
        }

        /// The patterns the target stands for. `agent` is the agent whose model provider and connected services
        /// are meant; with none, those expand to nothing.
        public func patterns(agent: AgentKey?, expansion: some TargetExpansion) -> [DestinationPattern] {
            switch self {
            case let .category(key): expansion.patterns(forCategory: key)
            case let .service(key): expansion.patterns(forService: key)
            case let .domain(name): [.domain(name)]
            case let .host(name): [.host(name)]
            case let .address(address): [.range(AddressRange(exactly: address))]
            case let .range(range): [.range(range)]
            case .anywhere: [.anywhere]
            case .ownModelProvider: agent.map { expansion.modelProviderPatterns(forAgent: $0) } ?? []
            case .connectedServices: agent.map { expansion.connectedServicePatterns(forAgent: $0) } ?? []
            }
        }
    }

    /// What the entry names.
    public var target: Target

    /// The remote ports it covers, or `nil` for any port.
    public var ports: PortRange?

    /// The direction of the flows it covers.
    public var direction: Direction

    /// Makes an entry, for outbound flows unless stated.
    public init(_ target: Target, ports: PortRange? = nil, direction: Direction = .outbound) {
        self.target = target
        self.ports = ports
        self.direction = direction
    }

    /// Whether the entry's port range and direction admit the destination.
    ///
    /// An entry covers only flows of its own direction, and an unknown direction is covered by none. An entry with a
    /// port range covers only a known remote port inside it, and an unknown port is covered by no port range.
    public func admits(_ destination: FlowDestination) -> Bool {
        guard destination.direction == .known(direction) else { return false }
        guard let ports else { return true }
        guard let port = destination.port else { return false }
        return ports.contains(port)
    }

    /// What a match of the entry with the destination rests on, the strongest basis of any of its patterns, or `nil`
    /// if they do not match. It expands the target first, which may allocate; each comparison after that does not.
    public func match(
        _ destination: FlowDestination,
        agent: AgentKey?,
        expansion: some TargetExpansion
    ) -> MatchBasis? {
        guard admits(destination) else { return nil }
        var best: MatchBasis?
        for pattern in target.patterns(agent: agent, expansion: expansion) {
            if let basis = pattern.match(destination), best.map({ basis > $0 }) ?? true {
                best = basis
            }
        }
        return best
    }

    /// Whether the entry matches the destination on a basis its effect accepts: an entry that loosens only through a
    /// bound name or the address.
    public func matches(
        _ destination: FlowDestination,
        effect: EntryEffect,
        agent: AgentKey?,
        expansion: some TargetExpansion
    ) -> Bool {
        match(destination, agent: agent, expansion: expansion).map(effect.accepts) ?? false
    }
}
