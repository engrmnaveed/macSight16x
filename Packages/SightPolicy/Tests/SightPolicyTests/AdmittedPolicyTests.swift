// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightPolicy
import Testing

/// The door a policy goes through before it is saved (M3-22). This file imports the package as the app does, without
/// `@testable`, so what it uses is what the app has.
@Suite("Admitted policy")
struct AdmittedPolicyTests {
    /// Why a policy is not admitted, or `nil` if it is.
    static func refusal(_ policy: Policy) -> CompileRefusal? {
        do {
            let admitted = try AdmittedPolicy(policy)
            #expect(admitted.policy == policy)
            return nil
        } catch {
            return error
        }
    }

    @Test(arguments: PolicyLimit.Shape.allCases)
    func `a policy is admitted at its share and refused one byte past it, with what it would cost`(
        _ shape: PolicyLimit.Shape
    ) {
        #expect(TablePoolBudget.policyBytes == 416 * 1024)
        #expect(Self.refusal(PolicyLimit.policy(shape, costing: TablePoolBudget.policyBytes)) == nil)
        let over = TablePoolBudget.policyBytes + 1
        #expect(Self.refusal(PolicyLimit.policy(shape, costing: over)) == .policyTooCostlyForTable(bytes: over))
    }

    @Test func `pauses are admitted at their share and refused one byte past it, with what they would cost`() {
        #expect(TablePoolBudget.pausesBytes == 32 * 1024)
        let full = TablePoolBudget.pausesBytes
        for paused in [PolicyLimit.apps(costing: full), PolicyLimit.agents(costing: full)] {
            #expect(Self.refusal(CompileCase.policy(paused: paused)) == nil)
        }
        for paused in [PolicyLimit.apps(costing: full + 1), PolicyLimit.agents(costing: full + 1)] {
            #expect(Self.refusal(CompileCase.policy(paused: paused)) == .pausesTooCostlyForTable(bytes: full + 1))
        }
    }

    @Test func `the pauses' share holds every agent a registry can list and 59 apps, all at their longest`() {
        let agents = PolicyLimit.agents(costing: RegistryLimits.entries * PolicyLimit.mostPerAgent)
        #expect(agents.count == RegistryLimits.entries)
        func apps(_ count: Int) -> [ActorRef] {
            PolicyLimit.apps(costing: count * PolicyLimit.mostPerApp)
        }
        #expect(apps(59).count == 59)
        #expect(Self.refusal(CompileCase.policy(paused: agents + apps(59))) == nil)
        #expect(Self.refusal(CompileCase.policy(paused: agents + apps(60))) == .pausesTooCostlyForTable(bytes: 33036))
        // With no agent paused, 121 apps.
        #expect(Self.refusal(CompileCase.policy(paused: apps(121))) == nil)
        #expect(Self.refusal(CompileCase.policy(paused: apps(122))) == .pausesTooCostlyForTable(bytes: 32818))
    }

    @Test func `the policy never takes the pauses' room, nor the pauses the policy's`() {
        let full = PolicyLimit.policy(.longestNames, costing: TablePoolBudget.policyBytes)
        // A policy at its share takes a pause more, and as many as the pauses' own share holds.
        var pausing = full
        pausing.paused.actors = [TableFixture.appActor]
        #expect(Self.refusal(pausing) == nil)
        pausing.paused.actors = PolicyLimit.apps(costing: TablePoolBudget.pausesBytes)
        #expect(Self.refusal(pausing) == nil)
        // Beside full pauses, "all agents" and macOS cost nothing.
        pausing.paused.allAgents = true
        pausing.paused.actors.append(.system)
        #expect(Self.refusal(pausing) == nil)
        // One more is refused for the pauses, whatever else is in the policy.
        pausing.paused.actors.append(TableFixture.appActor)
        let cost = TablePoolBudget.pausesBytes + (10 + 2) + ("com.example.editor".utf8.count + 2)
        #expect(Self.refusal(pausing) == .pausesTooCostlyForTable(bytes: cost))
        var alone = CompileCase.policy()
        alone.paused = pausing.paused
        #expect(Self.refusal(alone) == .pausesTooCostlyForTable(bytes: cost))
        // With both past their shares, the pauses are named first.
        pausing.scopes = PolicyLimit.policy(.longestNames, costing: TablePoolBudget.policyBytes + 1).scopes
        #expect(Self.refusal(pausing) == .pausesTooCostlyForTable(bytes: cost))
    }

    @Test func `what the policy alone shows to be wrong is refused before it is saved`() throws {
        let agentScope = CompileCase.scope(1)
        #expect(Self.refusal(CompileCase.policy(scopes: [agentScope, CompileCase.scope(1, owner: .system)]))
            == .repeatedScopeID)
        let rule = Rule(
            id: TableFixture.ruleID(1),
            subject: .everyone,
            destination: ScopeEntry(.anywhere),
            verdict: .stop
        )
        #expect(Self.refusal(CompileCase.policy(rules: [rule, rule])) == .repeatedRuleID)
        let grant = try Grant.forSession(
            id: TableFixture.grantID(1),
            root: Fixture.root,
            destination: .address(Fixture.documentationAddress),
            issued: TableFixture.issued
        )
        #expect(Self.refusal(CompileCase.policy(grants: [grant, grant])) == .repeatedGrantID)
        #expect(Self.refusal(CompileCase.policy(scopes: [agentScope, CompileCase.scope(2)]))
            == .twoScopesForOneActorAndProject)
        let project = CompileCase.scope(1, owner: TableFixture.appActor, project: Fixture.project)
        #expect(Self.refusal(CompileCase.policy(scopes: [project])) == .projectScopeWithoutAgent)
    }

    @Test func `an admitted policy compiles to the table its policy compiles to, at the generation given`() throws {
        let table = try TableFixture.compiler.compile(
            AdmittedPolicy(TableFixture.policy),
            generation: TableFixture.generation,
            sessions: TableFixture.sessions,
            history: TableFixture.history
        )
        #expect(table == TableFixture.table)
    }

    /// Bytes would come in without admission, or a policy be changed after it.
    @Test func `an admitted policy cannot be decoded, and its policy cannot be set`() {
        #expect(!(AdmittedPolicy.self is any Decodable.Type))
        let policy: AnyKeyPath = \AdmittedPolicy.policy
        #expect(!(policy is WritableKeyPath<AdmittedPolicy, Policy>))
    }

    /// What a call of `compile` with a policy that was not admitted resolves to, from a file that sees only what the
    /// package makes public. A public overload for a bare `Policy` would be chosen before the stand-in below.
    @Test func `the package offers no compile of a policy that was not admitted`() throws {
        let admitted = try AdmittedPolicy(TableFixture.policy)
        let door: Any = try TableFixture.compiler.compile(admitted, generation: 1, sessions: [], history: .none)
        #expect(door is DecisionTable)
        let bare: Any = try TableFixture.compiler.compile(admitted.policy, generation: 1, sessions: [], history: .none)
        #expect(bare is NotOffered)
    }
}

/// Says that the package has no public `compile` for what was given.
private struct NotOffered {}

private extension PolicyCompiler {
    /// The least specific `compile` there can be, chosen only if the package offers no other for what is given.
    func compile(
        _: some Any,
        generation _: UInt64,
        sessions _: [FlowSession],
        history _: DestinationHistory
    ) throws -> NotOffered {
        NotOffered()
    }
}
