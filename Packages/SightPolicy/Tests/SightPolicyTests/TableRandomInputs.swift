// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy

/// Random policies, knowledge bases, sessions and histories that the compiler accepts, from a seed, on reserved names
/// and documentation addresses.
struct RandomInputs {
    let policy: Policy
    let classes: DestinationClasses
    let sessions: [FlowSession]
    let history: DestinationHistory

    static let labels = ["a", "api", "b", "cdn", "code", "docs", "eu", "git", "x1", "x-2", "pkg", "upload"]
    static let agents = ["example-agent", "example-bot", "other-agent", "third-agent"].map { AgentKey(rawValue: $0) }
    static let categories = ["code-hosting", "package-registries", "documentation", "analytics", "file-drop"]

    static func name(_ random: inout TableRandom) -> String {
        let count = 1 + random.below(3)
        return (0 ..< count).map { _ in random.pick(labels) }.joined(separator: ".") + ".example"
    }

    static func address(_ random: inout TableRandom) -> InternetAddress {
        switch random.below(4) {
        case 0: .ipv4(192, 0, 2, UInt8(random.below(256)))
        case 1: .ipv4(198, 51, 100, UInt8(random.below(256)))
        case 2: .ipv6(high: 0x2001_0DB8_0000_0000 | UInt64(random.below(4)), low: UInt64(random.below(300)))
        default: .ipv6(high: 0, low: 0xFFFF_C000_0200 | UInt64(random.below(256)))
        }
    }

    static func block(_ random: inout TableRandom) -> AddressRange {
        let address = Self.address(&random)
        let width = address.family == .ipv4 || address.ipv4MappedAsIPv4.family == .ipv4 ? 32 : 128
        let length = UInt8(random.below(width + 1))
        let raw = PolicyAddress(address)
        let high = raw.high & AddressRange.highMask(raw.family, length)
        let low = raw.low & AddressRange.lowMask(raw.family, length)
        return try! AddressRange(
            prefix: PolicyAddress(family: raw.family, high: high, low: low).internetAddress,
            length: length
        )
    }

    static func ports(_ random: inout TableRandom) -> PortRange? {
        switch random.below(4) {
        case 0: PortRange(UInt16(random.below(65536)))
        case 1:
            try! PortRange(UInt16(random.below(1000)), UInt16(1000 + random.below(60000)))
        default: nil
        }
    }

    static func classes(_ random: inout TableRandom) -> DestinationClasses {
        var used: Set<String> = []
        var usedBlocks: Set<AddressRange> = []
        var services: [DestinationClasses.Service] = []
        for index in 0 ..< random.below(8) {
            var domains: [String] = []
            var shared: [String] = []
            for _ in 0 ..< 1 + random.below(4) {
                let candidate = name(&random)
                if used.insert(candidate).inserted {
                    if random.chance(5) {
                        shared.append(candidate)
                    } else {
                        domains.append(candidate)
                    }
                }
            }
            var blocks: [AddressRange] = []
            if random.chance(3) {
                let candidate = block(&random)
                if usedBlocks.insert(candidate).inserted {
                    blocks.append(candidate)
                }
            }
            guard !(domains.isEmpty && shared.isEmpty && blocks.isEmpty) else { continue }
            let ports = (0 ..< random.below(5)).compactMap { _ in Self.ports(&random) }
            let scoring = DestinationClasses.Scoring(rawValue: UInt8(random.below(4)))
            services.append(try! DestinationClasses.Service(
                key: ServiceKey("service-\(index)"),
                category: CategoryKey(random.pick(categories)),
                domains: domains.map(Fixture.domain),
                sharedDomains: shared.map(Fixture.domain),
                blocks: blocks,
                ports: Array(Set(ports).prefix(TableLimits.portRangesPerService)),
                scoring: scoring
            ))
        }
        let identity = DestinationClasses.Identity(sequence: random.next() >> 1, digest: (0 ..< 8).map { _ in
            UInt8(random.below(256))
        })!
        return try! DestinationClasses(identity: identity, services: services)
    }

    static func entry(_ random: inout TableRandom, services: [ServiceKey]) -> ScopeEntry {
        let target: ScopeEntry.Target = switch random.below(9) {
        case 0: .category(try! CategoryKey(random.pick(categories)))
        case 1: .service(random.chance(4) || services.isEmpty ? try! ServiceKey("unknown-service")
                : random.pick(services))
        case 2: .domain(Fixture.domain(name(&random)))
        case 3: .host(Fixture.domain(name(&random)))
        case 4: .address(address(&random))
        case 5: .range(block(&random))
        case 6: .anywhere
        case 7: .ownModelProvider
        default: .connectedServices
        }
        return ScopeEntry(target, ports: ports(&random), direction: random.chance(4) ? .inbound : .outbound)
    }

    static func root(_ random: inout TableRandom) -> SessionRoot {
        SessionRoot(
            process: ProcessKey(pid: Int32(random.below(400)) - 10, startMicroseconds: Int64(random.below(3)) - 1),
            agent: random.pick(agents),
            rule: random.chance(2) ? .codeSignature : .executablePath
        )
    }

    init(seed: UInt64) {
        var draw = RandomDraw(seed: seed)
        classes = draw.classes
        policy = draw.policy()
        sessions = draw.sessions()
        history = draw.history()
    }

    /// The same inputs with every collection in another order.
    func shuffled(seed: UInt64) -> RandomInputs {
        var random = TableRandom(seed: seed)
        var policy = policy
        policy.scopes = random.shuffled(policy.scopes).map { scope in
            var scope = scope
            scope.never = random.shuffled(scope.never)
            scope.alwaysAsk = random.shuffled(scope.alwaysAsk)
            scope.mayReach = random.shuffled(scope.mayReach)
            return scope
        }
        policy.rules = random.shuffled(policy.rules)
        policy.grants = random.shuffled(policy.grants)
        policy.paused.actors = random.shuffled(policy.paused.actors)
        let classes = try! DestinationClasses(identity: classes.identity, services: random.shuffled(
            classes.services.map { service in
                try! DestinationClasses.Service(
                    key: service.key,
                    category: service.category,
                    domains: random.shuffled(service.domains),
                    sharedDomains: random.shuffled(service.sharedDomains),
                    blocks: random.shuffled(service.blocks),
                    ports: random.shuffled(service.ports),
                    scoring: service.scoring
                )
            }
        ))
        return RandomInputs(policy: policy, classes: classes, sessions: random.shuffled(sessions), history: history)
    }

    init(policy: Policy, classes: DestinationClasses, sessions: [FlowSession], history: DestinationHistory) {
        self.policy = policy
        self.classes = classes
        self.sessions = sessions
        self.history = history
    }

    func compile(suffixes: PublicSuffixList = TableFixture.suffixes) throws(CompileRefusal) -> DecisionTable {
        try PolicyCompiler(registry: TableFixture.registry, classes: classes, suffixes: suffixes)
            .compile(policy, sessions: sessions, history: history)
    }
}
