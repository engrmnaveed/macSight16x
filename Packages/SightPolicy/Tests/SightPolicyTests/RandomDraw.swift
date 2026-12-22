// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy

/// Draws one random policy, its sessions and its history, in a fixed order from one generator, so a seed always gives
/// the same inputs.
struct RandomDraw {
    var random: TableRandom
    let classes: DestinationClasses
    let services: [ServiceKey]
    let actors: [ActorRef]
    let projects = (0 ..< 3).map { ProjectID(rawValue: Fixture.id(0x900 + $0)) }
    private var next = 0

    init(seed: UInt64) {
        random = TableRandom(seed: seed)
        classes = RandomInputs.classes(&random)
        services = classes.services.map(\.key)
        let apps = (0 ..< 3).map { try! AppSignature(team: "EXAMPLETM\($0)", signingIdentifier: "com.example.a\($0)") }
        actors = RandomInputs.agents.map { try! ActorRef.agent(key: $0) } + apps.map(ActorRef.app) + [.system]
    }

    mutating func uuid() -> UUID {
        next += 1
        return Fixture.id(0x10000 + next)
    }

    mutating func entries(_ most: Int) -> [ScopeEntry] {
        (0 ..< random.below(most)).map { _ in RandomInputs.entry(&random, services: services) }
    }

    mutating func policy() -> Policy {
        var scopes: [Scope] = []
        for actor in actors where random.chance(2) {
            let slots: [ProjectID?] = actor.agent == nil ? [nil] : [nil] + projects
            for project in slots where random.chance(2) {
                var scope = random.pick(Preset.all).scope(
                    id: ScopeID(rawValue: uuid()),
                    owner: actor,
                    project: project
                )
                scope.never = entries(4)
                scope.alwaysAsk = entries(3)
                scope.mayReach += entries(5)
                scope.onNew = random.pick(OnNew.allCases)
                scopes.append(scope)
            }
        }
        let rules = (0 ..< random.below(8)).map { _ in rule() }
        let grants = (0 ..< random.below(5)).map { _ in grant() }
        let settings = try! PolicySettings(
            noteFrom: Int16(1 + random.below(5)),
            holdFrom: Int16(5 + random.below(5)),
            holdTimeoutSeconds: UInt16(1 + random.below(30)),
            holdCapSeconds: 31,
            agentTimeout: random.pick(PolicySettings.TimeoutVerdict.allCases),
            appTimeout: random.pick(PolicySettings.TimeoutVerdict.allCases)
        )
        return Policy(
            generation: random.next(),
            mode: random.pick(Mode.allCases),
            scopes: scopes,
            rules: rules,
            grants: grants,
            paused: Policy.Paused(actors: actors.filter { _ in random.chance(4) }, allAgents: random.chance(3)),
            settings: settings
        )
    }

    mutating func rule() -> Rule {
        let subject: RuleSubject = switch random.below(4) {
        case 0: try! .session(root: RandomInputs.root(&random))
        case 1: try! .agentInProject(agent: random.pick(RandomInputs.agents), project: random.pick(projects))
        case 2: .actor(random.pick(actors))
        default: .everyone
        }
        return Rule(
            id: RuleID(rawValue: uuid()),
            subject: subject,
            destination: RandomInputs.entry(&random, services: services),
            verdict: random.pick(Verdict.allCases)
        )
    }

    mutating func grant() -> Grant {
        let issued = PolicyTime(microseconds: Int64(random.below(1_000_000)) - 500_000)
        let destination: Grant.Destination = random.chance(2)
            ? .host(Fixture.domain(RandomInputs.name(&random))) : .address(RandomInputs.address(&random))
        let id = GrantID(rawValue: uuid())
        if random.chance(2) {
            return try! Grant.forSession(
                id: id,
                root: RandomInputs.root(&random),
                destination: destination,
                issued: issued
            )
        }
        return try! Grant(
            id: id,
            subject: .actor(random.pick(actors)),
            destination: destination,
            kind: .untilTime,
            issued: issued,
            expires: issued.adding(microseconds: 1 + Int64(random.below(86_400_000_000)))
        )
    }

    mutating func sessions() -> [FlowSession] {
        var roots: [SessionRoot] = []
        var sessions: [FlowSession] = []
        for _ in 0 ..< random.below(4) {
            let root = RandomInputs.root(&random)
            guard !roots.contains(where: { PolicyText.same($0, root) }) else { continue }
            roots.append(root)
            // A chain never lists its own session or one session twice; it may say sessions were left out with
            // fewer than four listed, as a chain cut short does.
            var outer: [SessionRoot] = []
            for _ in 0 ..< random.below(5) {
                let candidate = RandomInputs.root(&random)
                if !PolicyText.same(candidate, root), !outer.contains(where: { PolicyText.same($0, candidate) }) {
                    outer.append(candidate)
                }
            }
            let chain = SessionChain(sessions: outer, leftOut: random.below(3), isComplete: random.chance(2))
            sessions.append(try! FlowSession(
                root: root,
                kind: random.chance(3) ? .bot : .agent,
                chain: chain,
                project: random.chance(2) ? .known(random.pick(projects)) : .unknown(.notReported)
            ))
        }
        return sessions
    }

    mutating func known() -> KnownDestination {
        switch random.below(3) {
        case 0:
            return .service(services.isEmpty ? try! ServiceKey("unknown-service") : random.pick(services))
        case 1:
            let text = random.chance(3) ? "Host_\(random.below(9))" : RandomInputs.name(&random)
            return .name(HostName(ObservedString(text))!)
        default:
            return .address(RandomInputs.address(&random))
        }
    }

    mutating func history() -> DestinationHistory {
        var byActor: [ActorRef: Set<KnownDestination>] = [:]
        for actor in actors where random.chance(2) {
            byActor[actor] = Set((0 ..< random.below(5)).map { _ in known() })
        }
        var usualUpload: [ActorRef: UInt64] = [:]
        for actor in actors where random.chance(3) {
            usualUpload[actor] = random.next()
        }
        return DestinationHistory(
            byActor: byActor,
            onThisMac: Set((0 ..< random.below(5)).map { _ in known() }),
            usualUpload: usualUpload
        )
    }
}
