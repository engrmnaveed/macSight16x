// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy

/// Draws a small random world for the review queue from a seed: a policy, sessions inside one another, and items. All
/// is about a few places and a few actors, so that rules, grants, scopes and items meet often.
struct ReviewDraw {
    private static let hosts = [
        "packages.example", "packages-files.example", "code.example", "a.example", "b.a.example",
    ]
    private static let agents = [Fixture.agent, Fixture.otherAgent]
    private static let roots = (0 ..< 4).map { Holder.root($0, agent: agents[Int($0) % 2]) }
    private static let owners: [ActorRef] = [
        Fixture.agentActor, Fixture.otherAgentActor, .app(signature: Holder.app), .system,
    ]
    private static let projects = [Fixture.project, TableFixture.otherProject]

    private var random: TableRandom
    private var made = 0

    init(seed: UInt64) {
        random = TableRandom(seed: seed)
    }

    private mutating func uuid() -> UUID {
        made += 1
        return Fixture.id(0x10000 + made)
    }

    // MARK: The policy

    private mutating func entry() -> ScopeEntry {
        let host = random.pick(Self.hosts)
        let target: ScopeEntry.Target = switch random.below(10) {
        case 0: .category(.packageRegistries)
        case 1: .service(try! ServiceKey("example-packages"))
        case 2: .domain(Fixture.domain("a.example"))
        case 3: .address(Fixture.documentationAddress)
        case 4: .anywhere
        case 5: .ownModelProvider
        default: .host(Fixture.domain(host))
        }
        return ScopeEntry(target)
    }

    private mutating func entries(_ most: Int) -> [ScopeEntry] {
        (0 ..< random.below(most + 1)).map { _ in entry() }
    }

    private mutating func scopes() -> [Scope] {
        var scopes: [Scope] = []
        for owner in Self.owners {
            let slots: [ProjectID?] = owner.agent == nil ? [nil] : [nil] + Self.projects
            for project in slots where random.chance(3) {
                scopes.append(Scope(
                    id: ScopeID(rawValue: uuid()), owner: owner, project: project,
                    mayReach: entries(2), alwaysAsk: entries(1), never: entries(1),
                    onNew: random.pick(OnNew.allCases), preset: .custom
                ))
            }
        }
        return scopes
    }

    private mutating func rule() -> Rule {
        let subject: RuleSubject = switch random.below(4) {
        case 0: try! .session(root: random.pick(Self.roots))
        case 1: try! .agentInProject(agent: random.pick(Self.agents), project: random.pick(Self.projects))
        case 2: .actor(random.pick(Self.owners))
        default: .everyone
        }
        return Rule(
            id: RuleID(rawValue: uuid()), subject: subject, destination: entry(), verdict: random.pick(Verdict.allCases)
        )
    }

    private mutating func grant(_ now: PolicyTime) -> Grant {
        let subject: Grant.Subject = random.chance(2)
            ? try! .session(root: random.pick(Self.roots)) : .actor(random.pick(Self.owners))
        let destination: Grant.Destination = random.chance(4)
            ? .address(Fixture.documentationAddress) : .host(Fixture.domain(random.pick(Self.hosts)))
        // One in four has run out.
        let issued = now.adding(microseconds: random.chance(4) ? -7_200_000_000 : -60_000_000)
        return try! Grant(
            id: GrantID(rawValue: uuid()), subject: subject, destination: destination, kind: .untilTime,
            issued: issued, expires: issued.adding(microseconds: 3_600_000_000)
        )
    }

    // MARK: The bench

    /// A bench with a policy, its sessions, and the notes of a few flows.
    mutating func bench() throws -> ReviewBench {
        var bench = try ReviewBench.withServices(scopes: scopes())
        bench.policy.mode = random.pick(Mode.allCases)
        bench.policy.rules = (0 ..< random.below(3)).map { _ in rule() }
        let now = bench.flows.clock.now.wall
        bench.policy.grants = (0 ..< random.below(3)).map { _ in grant(now) }
        bench.live = Set(Self.roots.filter { _ in !random.chance(5) })
        for (index, root) in Self.roots.enumerated() {
            bench.projects[root] = random.chance(4) ? .unknown(.notReported) : .known(random.pick(Self.projects))
            // A session may be inside any that started before it.
            let around = Self.roots.prefix(index).reversed().filter { _ in random.chance(3) }
            bench.chains[root] = SessionChain(
                sessions: around, leftOut: random.chance(8) ? 1 : 0, isComplete: !random.chance(8)
            )
        }
        for _ in 0 ..< 5 {
            bench.flows.clock.advance(microseconds: 1)
            try bench.note(random.pick(Self.hosts), by: actor())
        }
        return bench
    }

    private mutating func actor() -> FlowActor {
        guard random.chance(5) else {
            let root = random.pick(Self.roots)
            // Its project may not have been known when the flow was seen.
            let project: Observed<ProjectID> = random.chance(3) ? .unknown(.notReported) : .known(Fixture.project)
            return Holder.session(root.process.pid, agent: root.agent, project: project)
        }
        return random.pick([Holder.signedApp, .system(strength: .observed), .program])
    }
}
