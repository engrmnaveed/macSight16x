// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy

/// Small policies for the compiler's tests, and the text of what a table holds.
enum CompileCase {
    static func refusal(
        _ policy: Policy,
        compiler: PolicyCompiler = TableFixture.compiler,
        sessions: [FlowSession] = [],
        history: DestinationHistory = .none
    ) -> CompileRefusal? {
        do {
            _ = try compiler.compile(policy, sessions: sessions, history: history)
            return nil
        } catch {
            return error
        }
    }

    static func policy(
        scopes: [Scope] = [],
        rules: [Rule] = [],
        grants: [Grant] = [],
        paused: [ActorRef] = []
    ) -> Policy {
        Policy(
            generation: 1,
            mode: .guard,
            scopes: scopes,
            rules: rules,
            grants: grants,
            paused: Policy.Paused(actors: paused, allAgents: false),
            settings: .standard
        )
    }

    static func scope(
        _ id: Int,
        owner: ActorRef = Fixture.agentActor,
        project: ProjectID? = nil,
        mayReach: [ScopeEntry] = [],
        never: [ScopeEntry] = []
    ) -> Scope {
        Scope(
            id: TableFixture.scopeID(id),
            owner: owner,
            project: project,
            mayReach: mayReach,
            alwaysAsk: [],
            never: never,
            onNew: .scored,
            preset: .custom
        )
    }

    static func text(_ table: DecisionTable, _ place: UInt32) -> String {
        let string = table.pool.bytes(Int(place))
        let bytes = table.pool.kind(Int(place)) == .name ? TableString.reversedLabels(string) : Array(string)
        return String(bytes: bytes, encoding: .ascii) ?? ""
    }

    static func names(_ table: DecisionTable) -> [String] {
        table.nameEntries.map { text(table, $0.name) }
    }
}
