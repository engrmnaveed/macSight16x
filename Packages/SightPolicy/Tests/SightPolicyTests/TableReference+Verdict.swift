// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy

/// The plain evaluator over a table's records (policy-engine §2), with the score left out.
extension TableReference {
    /// A flow as the reference evaluates it.
    struct Flow {
        var actor: ActorRef
        var session: SessionRoot?
        var destination: FlowDestination
        var now = PolicyTime(microseconds: 1_796_000_000_000_000)
    }

    private static func stricter(_ one: Verdict, _ other: Verdict) -> Verdict {
        one.rank >= other.rank ? one : other
    }

    /// The verdict the table gives the flow, as policy-engine §2 reads it, with the score left out.
    func verdict(_ flow: Flow) -> Verdict {
        let session = flow.session.flatMap { wanted in
            table.sessions.first { Self.root(table, $0.root) == wanted }
        }
        let outer = session.map { $0.outer.map { Self.root(table, $0) } } ?? []
        if isPaused(flow, outer: outer) {
            return .stop
        }
        let grantLive = hasLiveGrant(flow)
        var floor = Verdict.pass
        if let decided = ruleStep(flow, project: session?.project, grantLive: grantLive, floor: &floor) {
            return decided
        }
        if table.header.mode == .watch {
            return .pass
        }
        if grantLive {
            return floor
        }
        var verdict = scopeStep(flow.actor, session?.project, flow.destination)
        for root in outer {
            let outerProject = table.sessions.first { Self.root(table, $0.root) == root }?.project
            verdict = Self.stricter(verdict, scopeStep(try! .agent(key: root.agent), outerProject, flow.destination))
        }
        return Self.stricter(floor, verdict)
    }

    /// Step 1: all agents paused, or the actor or an enclosing session's agent paused.
    private func isPaused(_ flow: Flow, outer: [SessionRoot]) -> Bool {
        let members = [flow.actor] + outer.map { try! ActorRef.agent(key: $0.agent) }
        let paused = Set(table.paused.map { Self.actor(table, $0) })
        return table.header.allAgentsPaused && flow.actor.agent != nil || members.contains(where: paused.contains)
    }

    /// Whether a grant for the flow's session or actor is live and covers its destination.
    private func hasLiveGrant(_ flow: Flow) -> Bool {
        table.grants.contains { grant in
            let subject = switch grant.subject {
            case let .session(root): flow.session == Self.root(table, root)
            case let .actor(place): flow.actor == Self.actor(table, place)
            }
            let destination: Grant.Destination = switch grant.destination {
            case let .host(place): .host(Self.domain(table, place))
            case let .address(address): .address(address.internetAddress)
            }
            // Only its times and destination are asked of the model, so its subject and kind here are any that go
            // together: one for the rest of a session needs a session.
            let model = try! Grant(
                id: GrantID(rawValue: grant.id),
                subject: .actor(.system),
                destination: destination,
                kind: .untilTime,
                issued: grant.issued,
                expires: grant.expires
            )
            return subject && model.isLive(at: flow.now) && model.matches(flow.destination)
        }
    }

    /// Step 2: the rules in table order. Returns the answer if a rule decides; a floor only raises `floor`. In Watch
    /// only a Stop rule takes effect (decision #51).
    private func ruleStep(_ flow: Flow, project: UUID?, grantLive: Bool, floor: inout Verdict) -> Verdict? {
        for (index, rule) in table.rules.enumerated() where applies(rule.subject, flow, project: project) {
            guard let use = use(ruleEntries[index], flow.destination) else { continue }
            if use == .floor {
                floor = Self.stricter(floor, rule.verdict)
                continue
            }
            if table.header.mode == .watch {
                if rule.verdict == .stop {
                    return .stop
                }
                continue
            }
            if rule.verdict == .hold, grantLive {
                return floor
            }
            return Self.stricter(floor, rule.verdict)
        }
        return nil
    }

    private func applies(_ subject: TableSubject, _ flow: Flow, project: UUID?) -> Bool {
        switch subject {
        case let .session(root): flow.session == Self.root(table, root)
        case let .agentInProject(agent, inProject): flow.actor == Self.actor(table, agent) && project == inProject
        case let .actor(place): flow.actor == Self.actor(table, place)
        case .everyone: true
        }
    }

    /// Steps 5 to 7 for one actor: its project's scope or its default, the lists strictest first with floors, then
    /// Lockdown and the setting for something new.
    private func scopeStep(_ actor: ActorRef, _ project: UUID?, _ destination: FlowDestination) -> Verdict {
        let owned = table.scopes.indices.filter { Self.actor(table, table.scopes[$0].owner) == actor }
        guard let index = owned.first(where: { project != nil && table.scopes[$0].project == project })
            ?? owned.first(where: { table.scopes[$0].project == nil })
        else {
            guard actor.agent != nil else { return .pass }
            return table.header.mode == .lockdown ? .stop : .note
        }
        var floor = Verdict.pass
        for (list, entries) in zip(ScopeList.allCases, scopeLists[index]) {
            switch use(entries, destination) {
            case .decides: return Self.stricter(floor, list.verdict)
            case .floor: floor = Self.stricter(floor, list.verdict)
            case nil: break
            }
        }
        if table.header.mode == .lockdown {
            return .stop
        }
        let onNew: Verdict = switch table.scopes[index].onNew {
        case .scored, .note: .note
        case .hold: .hold
        case .stop: .stop
        }
        return Self.stricter(floor, onNew)
    }
}
