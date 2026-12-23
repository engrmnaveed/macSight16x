// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightPolicy

/// Policies and pauses that cost the decision table's pool an exact number of bytes (M3-22). Names start with a label
/// of their own, and keys and signatures with a prefix of their own, so nothing here is also in the registries of
/// `RegistryLimitFile` or the knowledge bases of `KnowledgeBaseLimitFile`.
enum PolicyLimit {
    /// What a policy's bytes go to.
    enum Shape: CaseIterable {
        /// A Never list of the fewest names: domains and hosts of up to 253 bytes.
        case longestNames
        /// A Never list of many names of about 12 bytes. It is macOS's, since it has more than one agent may.
        case shortNames
        /// Grants, each on a host of its own of up to 253 bytes.
        case grants
        /// Scopes of as many apps as a policy may name, each with a team of its own and a signing identifier of up to
        /// 255 bytes, and a Never list of names for the rest.
        case apps
    }

    /// The most a paused or named app can cost: a team of its own and a signing identifier of 255 bytes.
    static let mostPerApp = (10 + 2) + (AppSignature.signingIdentifierBytes + 2)

    /// The most an agent can cost: a key of 64 bytes.
    static let mostPerAgent = RegistryLimits.keyBytes + 2

    /// `cost` divided into the fewest parts of at most `most`, as evenly as whole bytes allow.
    static func parts(of cost: Int, most: Int) -> [Int] {
        parts(of: cost, count: (cost + most - 1) / most)
    }

    /// `cost` divided into `count` parts, as evenly as whole bytes allow.
    static func parts(of cost: Int, count: Int) -> [Int] {
        (0 ..< count).map { cost / count + ($0 < cost % count ? 1 : 0) }
    }

    /// Names of at most `length` bytes, all different, that cost exactly `cost` bytes.
    static func names(costing cost: Int, length: Int) -> [DomainName] {
        parts(of: cost, most: length + 2).enumerated().map { place, part in
            Fixture.domain(KnowledgeBaseLimitFile.name("v\(place)", length: part - 2))
        }
    }

    /// Apps, all different, each with a team of its own and as long an identifier as may be, that cost exactly `cost`:
    /// the fewest, or `count` of them.
    static func apps(costing cost: Int, count: Int? = nil) -> [ActorRef] {
        let parts = count.map { parts(of: cost, count: $0) } ?? parts(of: cost, most: mostPerApp)
        return parts.enumerated().map { place, part in
            ActorRef.app(signature: try! AppSignature(
                team: "TP" + String(format: "%08d", place),
                signingIdentifier: RegistryLimitFile.key("com.example.p\(place).", length: part - (10 + 2) - 2)
            ))
        }
    }

    /// Agents, all different, with keys of at most `keyBytes` bytes, that cost exactly `cost`.
    static func agents(costing cost: Int, keyBytes: Int = RegistryLimits.keyBytes) -> [ActorRef] {
        parts(of: cost, most: keyBytes + 2).enumerated().map { place, part in
            try! ActorRef.agent(key: AgentKey(rawValue: RegistryLimitFile.key("p\(place)-", length: part - 2)))
        }
    }

    /// Pauses that cost exactly `cost`: as many agents as a registry can list, with the longest keys, and apps for the
    /// rest. With `most`, as many actors as may be paused one by one.
    static func pauses(costing cost: Int, most: Bool = false) -> [ActorRef] {
        let listed = agents(costing: RegistryLimits.entries * mostPerAgent)
        let left = cost - RegistryLimits.entries * mostPerAgent
        return listed + apps(costing: left, count: most ? TableBudget.pausedActors - listed.count : nil)
    }

    /// A policy whose scopes, rules and grants cost exactly `cost` bytes, with these actors paused.
    static func policy(_ shape: Shape, costing cost: Int, paused: [ActorRef] = []) -> Policy {
        // The key of the agent that owns the scope or the grants, `example-agent`.
        let owner = Fixture.agent.rawValue.utf8.count + 2
        switch shape {
        case .longestNames:
            let never = never(names(costing: cost - owner, length: HostName.maximumBytes))
            return CompileCase.policy(scopes: [CompileCase.scope(1, never: never)], paused: paused)
        case .shortNames:
            // macOS costs the pool nothing.
            let never = never(names(costing: cost, length: 12))
            return CompileCase.policy(scopes: [CompileCase.scope(1, owner: .system, never: never)], paused: paused)
        case .grants:
            let names = names(costing: cost - owner, length: HostName.maximumBytes)
            return CompileCase.policy(grants: names.enumerated().map(grant), paused: paused)
        case .apps:
            let owners = TableBudget.mostInPolicy(.actors)
            var scopes = apps(costing: owners * mostPerApp).enumerated().map { CompileCase.scope($0, owner: $1) }
            scopes[0].never = names(costing: cost - owners * mostPerApp, length: HostName.maximumBytes)
                .map { ScopeEntry(.host($0)) }
            return CompileCase.policy(scopes: scopes, paused: paused)
        }
    }

    /// A domain and a host by turns.
    private static func never(_ names: [DomainName]) -> [ScopeEntry] {
        names.enumerated().map { place, name in
            ScopeEntry(place.isMultiple(of: 2) ? .domain(name) : .host(name))
        }
    }

    private static func grant(_ place: Int, _ host: DomainName) -> Grant {
        try! Grant(
            id: TableFixture.grantID(place),
            subject: .actor(Fixture.agentActor),
            destination: .host(host),
            kind: .untilTime,
            issued: TableFixture.issued,
            expires: TableFixture.issued.adding(microseconds: 3_600_000_000)
        )
    }

    /// The actors a table says are paused one by one, by the bytes its pool holds for them.
    static func paused(_ table: DecisionTable) -> Set<ActorName> {
        func bytes(_ place: UInt32) -> [UInt8] {
            Array(table.pool.bytes(Int(place)))
        }
        return Set(table.paused.map { place in
            let actor = table.actors[Int(place)]
            return switch actor.kind {
            case .agent: .agent(bytes(actor.first))
            case .app: .app(team: bytes(actor.first), identifier: bytes(actor.second))
            case .system: .system
            }
        })
    }
}
