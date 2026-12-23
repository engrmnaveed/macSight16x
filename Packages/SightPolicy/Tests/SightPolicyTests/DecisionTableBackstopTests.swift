// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What the backstop leaves out to make room for the pauses, and which table the app starts it from (M3-22,
/// policy-engine §8.3).
@Suite("Decision table: what the backstop leaves out, and what it starts from")
struct DecisionTableBackstopTests {
    /// What the app observed, as much of it as the largest table holds in full while nobody is paused.
    enum Observed: CaseIterable {
        case sessions
        case knownDestinations
        case sessionsAndUsualUploads

        var sessions: [FlowSession] {
            guard self != .knownDestinations else { return [] }
            return (0 ..< TableSection.sessions.maximumCount).map { place in
                try! FlowSession(
                    root: TableFixture.root(pid: Int32(place + 1), agent: AgentKey(rawValue: "c0")),
                    kind: .agent,
                    chain: SessionChain(sessions: [], leftOut: 0, isComplete: true),
                    project: .unknown(.notReported)
                )
            }
        }

        /// The history of these actors, which the policy names already.
        func history(of actors: [ActorRef]) -> DestinationHistory {
            let addresses = (0 ..< 6000).map {
                KnownDestination.address(.ipv6(high: 0x2001_0DB8 << 32, low: UInt64($0)))
            }
            return DestinationHistory(
                byActor: self == .knownDestinations ? [actors[0]: Set(addresses)] : [:],
                onThisMac: [],
                usualUpload: self == .sessionsAndUsualUploads
                    ? Dictionary(uniqueKeysWithValues: actors.map { ($0, 5) })
                    : [:]
            )
        }
    }

    /// Each flag makes the evaluator stricter where something is missing. A backstop that left something out and did
    /// not say so would loosen verdicts: an upload far over the usual would score as one with no usual to compare with.
    @Test(arguments: Observed.allCases)
    func `what gives way to the pauses is said in the header, from a last table that left nothing out`(
        _ observed: Observed
    ) throws {
        let policy = PolicyCap.groups.policy()
        let owners = Array(Set(policy.scopes.map(\.owner)))
        let last = try TableBudgetTests.largestFiles.get().compile(
            AdmittedPolicy(policy),
            generation: 1,
            sessions: observed.sessions,
            history: observed.history(of: owners)
        )
        #expect(!last.header.sessionsShed && !last.header.knownShed && !last.header.usualUploadsShed)

        let paused = PolicyLimit.pauses(costing: TablePoolBudget.pausesBytes, most: true)
        let table = try last.replacingPauses(with: Policy.Paused(actors: paused, allAgents: false), generation: 2)
        #expect(PolicyLimit.paused(table) == Set(paused.map(ActorName.init)))

        let lostSessions = table.sessions.count < last.sessions.count
        let lostKnown = table.knownAddresses.count < last.knownAddresses.count
        let lostUploads = table.usualUpload.count < last.usualUpload.count
        #expect(lostSessions == (observed != .knownDestinations))
        #expect(lostKnown == (observed == .knownDestinations))
        #expect(lostUploads == (observed == .sessionsAndUsualUploads))
        #expect(table.header.sessionsShed == lostSessions)
        #expect(table.header.knownShed == lostKnown)
        #expect(table.header.usualUploadsShed == lostUploads)
        #expect(try TableDecoder.decode(TableEncoder.encode(table)).header == table.header)
    }

    /// A change is admitted, compiled, stored and only then sent. If it could not be sent, the last table sent lacks
    /// what the person saw saved. The app starts the backstop from the table it kept with the stored policy.
    @Test func `a Stop saved and not yet sent is in the backstop, from the table kept with the policy`() throws {
        let compiler = TableFixture.compiler
        let scope = CompileCase.scope(1, mayReach: [ScopeEntry(.anywhere)])
        let saved = try AdmittedPolicy(CompileCase.policy(scopes: [scope]))
        let sent = try TableEncoder.encode(compiler.compile(saved, generation: 1))

        // The person adds a Stop. It is admitted, compiled and stored with its table, and the filter cannot be reached.
        var changed = saved.policy
        changed.rules = [Rule(
            id: TableFixture.ruleID(1),
            subject: .everyone,
            destination: ScopeEntry(.domain(Fixture.domain("paste.example"))),
            verdict: .stop
        )]
        let stored = try compiler.admit(changed, changedFrom: saved)
        let kept = try TableEncoder.encode(compiler.compile(stored, generation: 2))

        // Then a pause has to reach the filter and the policy does not compile.
        let pauses = Policy.Paused(actors: [TableFixture.appActor], allAgents: false)
        func backstop(from bytes: [UInt8]) throws -> TableReference {
            try TableReference(TableDecoder.decode(bytes).replacingPauses(with: pauses, generation: 3))
        }
        let flow = TableReference.Flow(actor: Fixture.agentActor, destination: Fixture.named("paste.example"))
        let pausedFlow = TableReference.Flow(actor: TableFixture.appActor, destination: Fixture.named("code.example"))
        #expect(try backstop(from: kept).verdict(flow) == .stop)
        #expect(try backstop(from: kept).verdict(pausedFlow) == .stop)
        // The last table sent would let through what the person was told is stopped.
        #expect(try backstop(from: sent).verdict(flow) == .pass)

        // It is the table a compile of the stored policy with the pause would have given.
        changed.paused = pauses
        let wanted = try compiler.compile(compiler.admit(changed, changedFrom: stored), generation: 3)
        #expect(try TableDecoder.decode(kept).replacingPauses(with: pauses, generation: 3) == wanted)
    }
}
