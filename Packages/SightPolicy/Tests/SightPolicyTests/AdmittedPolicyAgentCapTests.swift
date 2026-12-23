// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
@testable import SightPolicy
import Testing

/// What one agent may have in a policy (policy-engine §8.3, §8.5): at most 128 scopes, and 4,096 entries over all their
/// lists. A flow may have up to eight sessions around its own, and each may look through every scope of its agent.
@Suite("Admitted policy: what one agent may have")
struct AdmittedPolicyAgentCapTests {
    static let otherAgent = try! ActorRef.agent(key: AgentKey(rawValue: "other-agent"))

    /// That many scopes of one agent: its default scope, then one for each project.
    static func scopes(_ count: Int, of owner: ActorRef = Fixture.agentActor, from first: Int = 0) -> [Scope] {
        (0 ..< count).map { place in
            CompileCase.scope(
                first + place,
                owner: owner,
                project: place == 0 ? nil : ProjectID(rawValue: Fixture.id(0x90000 + place))
            )
        }
    }

    /// Entries that differ only in their port or their direction.
    static func entries(_ count: Int, _ target: ScopeEntry.Target = .anywhere) -> [ScopeEntry] {
        (0 ..< count).map { place in
            ScopeEntry(
                target,
                ports: PortRange(UInt16(place % 65536)),
                direction: place < 65536 ? .outbound : .inbound
            )
        }
    }

    static func refusal(_ policy: Policy) -> CompileRefusal? {
        AdmittedPolicyTests.refusal(policy)
    }

    /// From the first release they may be raised and never lowered.
    @Test func `the figures are 128 scopes and 4,096 entries`() {
        #expect(TableBudget.scopesOfOneAgent == 128)
        #expect(TableBudget.entriesOfOneAgent == 4096)
    }

    @Test func `an agent has at most 128 scopes, its default one included, whatever others have`() {
        var policy = CompileCase.policy(scopes: Self.scopes(128) + Self.scopes(128, of: Self.otherAgent, from: 1000))
        #expect(Self.refusal(policy) == nil)
        policy.scopes = Self.scopes(129) + Self.scopes(128, of: Self.otherAgent, from: 1000)
        #expect(Self.refusal(policy) == .tooManyScopesForOneAgent(count: 129, limit: 128))
    }

    /// The count is that of the agent with the most, so what a person reads does not change from one try to the next.
    @Test func `with two agents past the limit, the larger count is given, whichever comes first`() {
        let first = Self.scopes(129)
        let second = Self.scopes(131, of: Self.otherAgent, from: 1000)
        for scopes in [first + second, second + first] {
            #expect(Self.refusal(CompileCase.policy(scopes: scopes))
                == .tooManyScopesForOneAgent(count: 131, limit: 128))
        }
    }

    @Test func `an agent has at most 4,096 entries over all the lists of all its scopes`() {
        var scopes = Self.scopes(3)
        scopes[0].never = Self.entries(1000)
        scopes[0].mayReach = Self.entries(1000)
        scopes[1].alwaysAsk = Self.entries(1096)
        scopes[2].never = Self.entries(1000)
        var other = Self.scopes(1, of: Self.otherAgent, from: 1000)
        other[0].never = Self.entries(4096)
        #expect(Self.refusal(CompileCase.policy(scopes: scopes + other)) == nil)

        // An entry already in its list is one entry; in another list or another scope it is one more.
        scopes[0].never += scopes[0].never
        #expect(Self.refusal(CompileCase.policy(scopes: scopes + other)) == nil)
        for place in 0 ..< 3 {
            for list in [\Scope.never, \.alwaysAsk, \.mayReach] {
                var more = scopes
                more[place][keyPath: list].append(ScopeEntry(.anywhere, ports: PortRange(60000)))
                #expect(Self.refusal(CompileCase.policy(scopes: more + other))
                    == .tooManyEntriesForOneAgent(count: 4097, limit: 4096))
            }
        }
    }

    /// Admission reads neither the knowledge base nor the registry: an entry counts as the most it can become in the
    /// table, and a category or a service, which the table holds once for every scope, as one.
    @Test(arguments: [
        (ScopeEntry.Target.ownModelProvider, 16),
        (.connectedServices, 0),
        (.category(.modelProviders), 1),
        (.domain(Fixture.domain("github.io")), 1),
        (.host(Fixture.domain("code.example")), 1),
        (.address(Fixture.documentationAddress), 1),
    ])
    func `an entry counts for what it can become in the table`(_ target: ScopeEntry.Target, count: Int) {
        var scope = CompileCase.scope(1, never: Self.entries(4096 - count))
        scope.mayReach = [ScopeEntry(target)]
        #expect(Self.refusal(CompileCase.policy(scopes: [scope])) == nil)
        scope.never.append(ScopeEntry(.anywhere, ports: PortRange(60000)))
        #expect(Self.refusal(CompileCase.policy(scopes: [scope]))
            == .tooManyEntriesForOneAgent(count: 4097, limit: 4096))
    }

    /// An app and macOS have one scope each, so no flow has more than one list of theirs of each kind to look through.
    @Test(arguments: [TableFixture.appActor, ActorRef.system])
    func `an app and macOS are bound by the policy's shares alone`(_ owner: ActorRef) {
        let scope = CompileCase.scope(1, owner: owner, never: Self.entries(100_000))
        #expect(Self.refusal(CompileCase.policy(scopes: [scope])) == nil)
    }

    @Test func `an agent at its limits may still be paused, and have as many rules and grants as a policy may`() {
        var scopes = Self.scopes(128)
        scopes[0].never = Self.entries(4096)
        var policy = CompileCase.policy(scopes: scopes, paused: [Fixture.agentActor, Self.otherAgent])
        policy.rules = (0 ..< 4096).map { place in
            Rule(
                id: TableFixture.ruleID(place),
                subject: .actor(Fixture.agentActor),
                destination: ScopeEntry(.anywhere, ports: PortRange(UInt16(place))),
                verdict: .hold
            )
        }
        policy.grants = AdmittedPolicyCapTests.grants(4096).grants
        #expect(Self.refusal(policy) == nil)
        policy.paused.allAgents = true
        #expect(Self.refusal(policy) == nil)
    }

    /// Only a version with a higher limit, or something other than the app, can have written such a policy. The pauses
    /// reach the filter all the same (the backstop, §8.3).
    @Test func `a pause beside a policy already past the limit goes into the last table`() throws {
        var policy = CompileCase.policy(scopes: Self.scopes(129))
        let last = try TableFixture.compiler.compile(policy)
        policy.paused.actors = [Fixture.agentActor]
        #expect(Self.refusal(policy) == .tooManyScopesForOneAgent(count: 129, limit: 128))
        let paused = try last.replacingPauses(with: policy.paused, generation: 2)
        #expect(PolicyLimit.paused(paused) == [ActorName(Fixture.agentActor)])
        #expect(paused.scopes == last.scopes)
    }

    @Test func `the pauses are named first, then one agent's scopes, its entries, and the shares of the whole`() {
        let costly = PolicyLimit.apps(costing: TablePoolBudget.pausesBytes + 1)
        var policy = CompileCase.policy(scopes: Self.scopes(3841), paused: costly)
        policy.scopes[0].never = Self.entries(130_305)
        #expect(Self.refusal(policy) == .pausesTooCostlyForTable(bytes: TablePoolBudget.pausesBytes + 1))
        policy.paused = .none
        #expect(Self.refusal(policy) == .tooManyScopesForOneAgent(count: 3841, limit: 128))
        policy.scopes.removeLast(3841 - 128)
        #expect(Self.refusal(policy) == .tooManyEntriesForOneAgent(count: 130_305, limit: 4096))
        policy.scopes = [CompileCase.scope(1, owner: .system, never: Self.entries(130_305))]
        #expect(Self.refusal(policy) == .tooManyInPolicy(.groupEntries, count: 130_305, limit: 130_304))
    }
}
