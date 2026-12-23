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

    /// Entries for this Mac as the far end of flows in `direction`, from `AddressRange.thisMac(_:)`, so that an
    /// entry for inbound flows never takes the unspecified addresses.
    public static func thisMac(_ direction: Direction) -> [ScopeEntry] {
        AddressRange.thisMac(direction).map { ScopeEntry(.range($0), direction: direction) }
    }

    /// Makes an entry, for outbound flows unless stated.
    public init(_ target: Target, ports: PortRange? = nil, direction: Direction = .outbound) {
        self.target = target
        self.ports = ports
        self.direction = direction
    }

    /// What the entry's port range and direction admit the destination on, or `nil` if they do not.
    ///
    /// An entry covers flows of its own direction only, and an entry with a port range covers remote ports inside it
    /// only. Where the direction or the port is not known, an entry that tightens admits the flow unconfirmed and an
    /// entry that loosens does not admit it.
    public func admission(_ destination: FlowDestination, effect: EntryEffect) -> MatchBasis? {
        let unknown: MatchBasis? = effect == .tightens ? .unconfirmed : nil
        var basis = MatchBasis.confirmed
        switch destination.direction {
        case let .known(flowDirection):
            guard flowDirection == direction else { return nil }
        case .unknown:
            guard let unknown else { return nil }
            basis = unknown
        }
        guard let ports else { return basis }
        guard let port = destination.port else { return unknown }
        return ports.contains(port) ? basis : nil
    }

    /// What a match of the entry with the destination rests on, or `nil` if they do not match for an entry of this
    /// effect: the weaker of what the port and direction admit it on and the strongest basis of any of its
    /// patterns. An entry that loosens matches only on what is confirmed. It expands the target first, which may
    /// allocate; each comparison after that does not. For a category or a service it takes every pattern alike, also
    /// where another service's lies beneath (`TargetExpansion`).
    public func match(
        _ destination: FlowDestination,
        effect: EntryEffect,
        agent: AgentKey?,
        expansion: some TargetExpansion
    ) -> MatchBasis? {
        guard let admitted = admission(destination, effect: effect) else { return nil }
        var best: MatchBasis?
        for pattern in target.patterns(agent: agent, expansion: expansion) {
            if let basis = pattern.match(destination, effect: effect), best.map({ basis > $0 }) ?? true {
                best = basis
            }
        }
        return best.map { min($0, admitted) }
    }

    /// How a match of the entry, in a list or rule that gives `verdict`, may be used for the destination, or `nil` if
    /// it does not match in a way that counts (`MatchUse`).
    public func use(
        for destination: FlowDestination,
        verdict: Verdict,
        agent: AgentKey?,
        expansion: some TargetExpansion
    ) -> MatchUse? {
        match(destination, effect: EntryEffect(verdict), agent: agent, expansion: expansion)
            .flatMap { MatchUse(verdict: verdict, basis: $0) }
    }
}
