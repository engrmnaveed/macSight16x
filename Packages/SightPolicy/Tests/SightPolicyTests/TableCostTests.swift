// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Measures the decision table of the stated large policy (the M3-01 plan, §3): its size against the 4 MiB limit, and
/// how long compiling, encoding and decoding it take. It is only meaningful in a release build, so it runs only when
/// asked for:
///
///     SIGHT_MEASURE=policy swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightPolicy --filter TableCostTests
///
/// The results are printed; the figures in docs/engineering/policy-engine.md §8.5 come from this test.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "policy"))
struct TableCostTests {
    /// The stated large policy: 64 agents with 5 scopes each (a default and four projects) of 300 entries, a knowledge
    /// base of 300 services with 6 domains each, 1,000 rules, 1,000 grants, and 30,000 known destinations.
    ///
    /// Names come from a vocabulary of 6,000 names shared by the agents, since agents reach many of the same sites;
    /// known destinations from 20,000 observed names, each under a registrable domain of its own, and addresses. Every
    /// list starts from the Coding agent preset.
    struct Large {
        let policy: Policy
        let classes: DestinationClasses
        let sessions: [FlowSession]
        let history: DestinationHistory

        static let categories = [
            "code-hosting",
            "package-registries",
            "documentation",
            "model-providers",
            "messaging",
            "analytics",
            "content-delivery",
            "file-drop",
            "other",
        ]

        init() {
            var draw = LargeDraw()
            classes = draw.classes
            policy = Policy(
                generation: 1,
                mode: .guard,
                scopes: draw.scopes(),
                rules: (0 ..< 1000).map { draw.rule($0) },
                grants: (0 ..< 1000).map(draw.grant),
                paused: Policy.Paused(actors: Array(draw.agents.prefix(4)), allAgents: false),
                settings: .standard
            )
            sessions = (0 ..< 64).map(draw.session)
            history = draw.history()
        }
    }

    /// Draws the stated large policy's parts from one seeded generator.
    struct LargeDraw {
        var random = TableRandom(seed: 64)
        let services = (0 ..< 300).map { index in
            try! DestinationClasses.Service(
                key: ServiceKey("service-\(index)"),
                category: CategoryKey(Large.categories[index % Large.categories.count]),
                domains: (0 ..< 6).map { Fixture.domain("d\($0).service-\(index).example") },
                ports: index.isMultiple(of: 5) ? [PortRange(22)] : [],
                scoring: index.isMultiple(of: 3) ? .lowersScore : []
            )
        }

        let vocabulary = (0 ..< 6000).map { "site-\($0 / 10).host-\($0 % 10).example" }
        let agents = (0 ..< 64).map { try! ActorRef.agent(key: AgentKey(rawValue: "agent-\($0)")) }
        let projects = (0 ..< 4).map { ProjectID(rawValue: Fixture.id(0x7000 + $0)) }
        let issued = PolicyTime(microseconds: 1_796_000_000_000_000)

        var classes: DestinationClasses {
            try! DestinationClasses(identity: .none, services: services)
        }

        mutating func entry() -> ScopeEntry {
            switch random.below(20) {
            case 0 ..< 8: ScopeEntry(.domain(Fixture.domain(random.pick(vocabulary))))
            case 8 ..< 14: ScopeEntry(.host(Fixture.domain(random.pick(vocabulary))))
            case 14 ..< 17: ScopeEntry(.address(.ipv6(high: 0x2001_0DB8 << 32, low: UInt64(random.below(50000)))))
            case 17 ..< 19:
                ScopeEntry(.range(try! AddressRange(prefix: .ipv4(198, 51, UInt8(random.below(256)), 0), length: 24)))
            default: ScopeEntry(.service(services[random.below(services.count)].key))
            }
        }

        mutating func scopes() -> [Scope] {
            var scopes: [Scope] = []
            for agent in agents {
                for project in [nil] + projects {
                    var scope = Preset.codingAgent.scope(
                        id: ScopeID(rawValue: Fixture.id(0x100000 + scopes.count)),
                        owner: agent,
                        project: project
                    )
                    scope.never = (0 ..< 20).map { _ in entry() }
                    scope.alwaysAsk = (0 ..< 10).map { _ in entry() }
                    scope.mayReach += (0 ..< 300 - 30 - scope.mayReach.count).map { _ in entry() }
                    scopes.append(scope)
                }
            }
            return scopes
        }

        mutating func rule(_ index: Int) -> Rule {
            Rule(
                id: RuleID(rawValue: Fixture.id(0x200000 + index)),
                subject: index.isMultiple(of: 4) ? .everyone : .actor(agents[index % agents.count]),
                destination: entry(),
                verdict: Verdict.allCases[index % 4]
            )
        }

        func grant(_ index: Int) -> Grant {
            try! Grant(
                id: GrantID(rawValue: Fixture.id(0x300000 + index)),
                subject: .actor(agents[index % agents.count]),
                destination: .host(Fixture.domain(vocabulary[index])),
                kind: .untilTime,
                issued: issued,
                expires: issued.adding(microseconds: 3_600_000_000)
            )
        }

        func session(_ index: Int) -> FlowSession {
            try! FlowSession(
                root: SessionRoot(
                    process: ProcessKey(pid: Int32(1000 + index), startMicroseconds: 1),
                    agent: AgentKey(rawValue: "agent-\(index)"),
                    rule: .codeSignature
                ),
                kind: .agent,
                chain: .none,
                project: .known(projects[index % projects.count])
            )
        }

        func known(_ index: Int) -> KnownDestination {
            index.isMultiple(of: 4)
                ? .address(.ipv6(high: 0x2001_0DB8 << 32 | 1, low: UInt64(index)))
                : .name(HostName(ObservedString("cdn.site-\(index % 20000).example"))!)
        }

        func history() -> DestinationHistory {
            var byActor: [ActorRef: Set<KnownDestination>] = [:]
            for (place, agent) in agents.enumerated() {
                byActor[agent] = Set((0 ..< 400).map { known(place * 400 + $0) })
            }
            return DestinationHistory(
                byActor: byActor,
                onThisMac: Set((0 ..< 4400).map { known(30000 + $0) }),
                usualUpload: Dictionary(uniqueKeysWithValues: agents.map { ($0, UInt64(1_000_000)) })
            )
        }
    }

    static func milliseconds(_ body: () throws -> Void) throws -> Double {
        let clock = ContinuousClock()
        var thrown: (any Error)?
        let took = clock.measure {
            do {
                try body()
            } catch {
                thrown = error
            }
        }
        if let thrown {
            throw thrown
        }
        return took / .milliseconds(1)
    }

    @Test func `the stated large policy's table, its size and how long it takes`() throws {
        let large = Large()
        let compiler = PolicyCompiler(
            registry: TableFixture.registry,
            classes: large.classes,
            suffixes: TableFixture.suffixes
        )
        var table: DecisionTable?
        let compiling = try Self.milliseconds {
            table = try compiler.compile(large.policy, sessions: large.sessions, history: large.history)
        }
        let compiled = try #require(table)
        var bytes: [UInt8] = []
        let encoding = try Self.milliseconds { bytes = TableEncoder.encode(compiled) }
        var decodings: [Double] = []
        for _ in 0 ..< 11 {
            try decodings.append(Self.milliseconds { _ = try TableDecoder.decode(bytes) })
        }
        decodings.sort()
        #expect(bytes.count <= TableLimits.totalBytes)
        #expect(!compiled.header.knownShed && !compiled.header.usualUploadsShed)
        #expect(try TableDecoder.decode(bytes) == compiled)
        print("Stated large policy: \(bytes.count) bytes (\(bytes.count * 100 / TableLimits.totalBytes)% of 4 MiB)")
        for section in TableSection.allCases {
            let count = compiled.count(section)
            print("  \(section): \(count) records, \(count * section.recordBytes) bytes")
        }
        print(String(
            format: "Compile %.1f ms; encode %.1f ms; decode median %.1f ms, fastest %.1f, slowest %.1f",
            compiling,
            encoding,
            decodings[decodings.count / 2],
            decodings[0],
            decodings[decodings.count - 1]
        ))
    }
}
