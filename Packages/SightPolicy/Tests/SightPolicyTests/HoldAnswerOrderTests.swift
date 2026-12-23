// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
@testable import SightPolicy
import Testing

/// An answer that lasts changes the policy first: the changed policy is admitted, compiled, stored and sent, and only
/// then is the hold answered (policy-engine §6, §8.3).
@Suite("Hold answers and the policy")
struct HoldAnswerOrderTests {
    static let lasting: [HoldChoice] = [.allowForSession, .addToScope]

    /// Answers the shown prompt as the app does.
    static func answer(
        _ choice: HoldChoice,
        _ bench: inout HoldBench,
        _ policy: inout Policy
    ) throws -> HoldReply {
        if let change = bench.change(choice) {
            try policy.store(policy.applying(change))
        }
        return try bench.choose(choice)
    }

    /// A policy in force at one of its shares of the table, a choice whose change goes past it, and the refusal.
    ///
    /// Each is refused when it is admitted. An admitted policy fits, whatever it is compiled with, and an answer adds
    /// a grant or an entry for one host, address or service, never one for a domain. So nothing an answer changes can
    /// make the compile refuse (policy-engine §8.3).
    struct Full: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let policy: Policy
        let choice: HoldChoice
        let refusal: CompileRefusal
    }

    static let fullPool = lasting.map { choice in
        Full(
            testDescription: "no room in the pool for one name more, \(choice)",
            policy: PolicyLimit.policy(.longestNames, costing: TablePoolBudget.policyBytes),
            choice: choice,
            refusal: .policyTooCostlyForTable(bytes: TablePoolBudget.policyBytes + "drop.example".utf8.count + 2)
        )
    }

    static let fullSections = [
        Full(
            testDescription: "no room for one grant more",
            policy: AdmittedPolicyCapTests.grants(4096),
            choice: .allowForSession,
            refusal: .tooManyInPolicy(.grants, count: 4097, limit: 4096)
        ),
        Full(
            testDescription: "no room for a scope of one agent more",
            policy: AdmittedPolicyCapTests.scopes(384, owners: 384),
            choice: .addToScope,
            refusal: .tooManyInPolicy(.actors, count: 385, limit: 384)
        ),
    ]

    /// The agent is at one of its own limits. An answer for a project with no scope of its own makes one, with a copy
    /// of every entry of the default scope.
    static let fullAgent = [
        Full(
            testDescription: "no scope more for the agent",
            policy: CompileCase.policy(scopes: AdmittedPolicyAgentCapTests.scopes(128)),
            choice: .addToScope,
            refusal: .tooManyScopesForOneAgent(count: 129, limit: 128)
        ),
        Full(
            testDescription: "no entry more for the agent",
            policy: CompileCase.policy(scopes: [CompileCase.scope(
                1,
                project: Fixture.project,
                never: AdmittedPolicyAgentCapTests.entries(4096)
            )]),
            choice: .addToScope,
            refusal: .tooManyEntriesForOneAgent(count: 4097, limit: 4096)
        ),
        Full(
            testDescription: "no room for a copy of the agent's default scope",
            policy: CompileCase.policy(scopes: [
                CompileCase.scope(1, never: AdmittedPolicyAgentCapTests.entries(2048)),
            ]),
            choice: .addToScope,
            refusal: .tooManyEntriesForOneAgent(count: 4097, limit: 4096)
        ),
    ]

    @Test(arguments: fullPool + fullSections + fullAgent)
    func `a refused change leaves the hold waiting and the policy as it was`(_ full: Full) throws {
        var bench = HoldBench()
        bench.hold(bench.flow())
        var policy = full.policy
        let before = bench.queue
        #expect(throws: full.refusal) { try Self.answer(full.choice, &bench, &policy) }
        #expect(policy == full.policy)
        #expect(bench.queue == before)
        #expect(bench.queue.prompt?.choices == HoldChoice.allCases)
        // A choice that changes no policy is not refused with it.
        let reply = try Self.answer(.allowOnce, &bench, &policy)
        #expect(reply.result == .taken)
        #expect(reply.ends.map(\.ending) == [.allowedOnce])
        #expect(policy == full.policy)
    }

    @Test(arguments: fullPool)
    func `a refused change gives the hold no more time`(_ full: Full) throws {
        var bench = HoldBench()
        bench.hold(bench.flow())
        var policy = full.policy
        bench.clock.advance(seconds: 20)
        #expect(throws: full.refusal) { try Self.answer(full.choice, &bench, &policy) }
        bench.clock.advance(seconds: 10)
        #expect(bench.look().map(\.ending) == [.timedOut(.stop)])
    }

    @Test(arguments: lasting)
    func `a change that is taken is in force when the hold is answered`(_ choice: HoldChoice) throws {
        var bench = HoldBench()
        bench.hold(bench.flow())
        var policy = CompileCase.policy(scopes: [CompileCase.scope(1)])
        let before = policy
        let change = try #require(bench.change(choice))
        let reply = try Self.answer(choice, &bench, &policy)
        #expect(reply.result == .taken)
        #expect(policy != before)
        #expect(policy == before.applying(change))
        // It is there: making it again changes nothing.
        #expect(policy.applying(change) == policy)
    }
}
