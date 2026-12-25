// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightPolicy
@testable import SightPresentation
import Testing

/// The order an answer is carried out in, and that a refusal at each step leaves the policy and the hold as they were
/// (`HoldAnswering`, policy-engine §6, "The order").
@Suite(.hangCeiling)
struct HoldAnsweringTests {
    static let lasting: [HoldChoice] = [.allowForSession, .addToScope]

    // MARK: The order

    @Test(arguments: [HoldChoice.keepStopped, .allowOnce])
    func `an answer for this once changes no policy`(_ choice: HoldChoice) async throws {
        let desk = try AnswerDesk()
        let result = try await desk.carryOut(choice)
        #expect(await desk.steps == [.resolved])
        #expect(result.policy == desk.before)
        #expect(!result.mustSendAgain)
        guard case let .replied(reply) = result.outcome else {
            Issue.record("no reply to \(choice)")
            return
        }
        #expect(reply.result == .taken)
        #expect(reply.ends.map(\.ending) == [choice == .keepStopped ? .keptStopped : .allowedOnce])
    }

    /// Two flows were drawn. A third joined and another session's hold came, both after that.
    @Test func `the answer says what the prompt had drawn, and nothing that came since`() async throws {
        let once = try AnswerDesk(withMoreUnseen: true)
        #expect(once.prompt.flows.count == 2)
        guard case let .replied(reply) = try await once.carryOut(.allowOnce).outcome else {
            Issue.record("no reply to an Allow once")
            return
        }
        #expect(reply.ends.map(\.flows) == [once.prompt.flows])
        #expect(reply.left.count == 1)

        let kept = try AnswerDesk(withMoreUnseen: true)
        guard case let .replied(reply) = try await kept.carryOut(.keepStopped).outcome else {
            Issue.record("no reply to a Keep stopped")
            return
        }
        #expect(reply.ends.map(\.ending) == [.keptStopped, .keptStopped])
        #expect(reply.ends.map(\.flowsShown) == [2, 0])
        #expect(reply.ends.map(\.flowsNotShown) == [1, 1])
    }

    @Test(arguments: lasting)
    func `an answer that lasts is stored and sent before the hold is answered`(_ choice: HoldChoice) async throws {
        let desk = try AnswerDesk()
        let result = try await desk.carryOut(choice)
        #expect(await desk.steps == [.compiled, .stored, .sent, .resolved])
        guard case let .replied(reply) = result.outcome else {
            Issue.record("no reply to \(choice)")
            return
        }
        #expect(reply.result == .taken)
        #expect(!result.mustSendAgain)
        #expect(await desk.stored == result.policy)
        #expect(result.policy.policy.generation == desk.before.policy.generation + 1)

        // Exactly one thing more: a grant, or an entry in the scope of the actor and its project. The project has no
        // scope yet, so one is made from the preset the registry gives the agent.
        let before = desk.before.policy
        let after = result.policy.policy
        let made = after.scopes.filter { !before.scopes.contains($0) }
        #expect(after.scopes.filter { before.scopes.contains($0) } == before.scopes)
        switch choice {
        case .allowForSession:
            #expect(after.grants.count == before.grants.count + 1)
            #expect(made.isEmpty)
            #expect(reply.ends.map(\.ending) == after.grants.suffix(1).map { .allowedForSession($0.id) })
        default:
            #expect(after.grants == before.grants)
            #expect(try made.map(\.owner) == [.agent(key: Held.agent)])
            #expect(made.map(\.project) == [Held.project])
            #expect(made.map(\.preset) == [.codingAgent])
            let host = try DomainName(Held.host)
            #expect(made.flatMap(\.mayReach).filter { $0.target == .host(host) }.count == 1)
            #expect(reply.ends.map(\.ending) == [.addedToScope])
        }
    }

    // MARK: A refusal at each step

    /// The step that fails, and every step that was tried by the end.
    struct Failure: Sendable, CustomTestStringConvertible {
        let step: AnswerDesk.Step
        let tried: [AnswerDesk.Step]

        var testDescription: String {
            "\(step) fails"
        }
    }

    static let failures: [Failure] = [
        Failure(step: .compiled, tried: [.compiled]),
        Failure(step: .stored, tried: [.compiled, .stored]),
        // From here on the change was stored, so it is taken back: compiled, stored and sent, as it was made.
        Failure(step: .sent, tried: [.compiled, .stored, .sent, .compiled, .stored, .sent]),
        Failure(step: .resolved, tried: [.compiled, .stored, .sent, .resolved, .compiled, .stored, .sent]),
    ]

    @Test(arguments: failures, lasting)
    func `a step that fails leaves the policy and the hold as they were`(
        _ failure: Failure,
        _ choice: HoldChoice
    ) async throws {
        let desk = try AnswerDesk(failing: [failure.step: [0]])
        let result = try await desk.carryOut(choice)
        #expect(result.outcome == .refused)
        #expect(await desk.steps == failure.tried)
        #expect(!result.mustSendAgain)
        try await Self.checkAsBefore(desk, result)
        #expect(await desk.queue.prompt?.hold == desk.prompt.hold)
    }

    /// What the policy says is what it said before, wherever it is kept. Its generation never goes back.
    static func checkAsBefore(_ desk: AnswerDesk, _ result: HoldAnswering.Result) async throws {
        var restored = result.policy.policy
        #expect(restored.generation >= desk.before.policy.generation)
        restored.generation = desk.before.policy.generation
        #expect(restored == desk.before.policy)
        #expect(await desk.stored == result.policy)
        let sent = await desk.sent
        #expect(sent == sent.sorted())
        #expect(Set(sent).count == sent.count)
        if let table = await desk.table {
            let asBefore = try desk.compiler.compile(result.policy, generation: table.header.generation)
            #expect(table == asBefore)
        }
    }

    /// The policy is at its share of the table, so one grant more is refused before anything is compiled.
    @Test func `a change that is not admitted does nothing at all`() async throws {
        let desk = try AnswerDesk(isFullOfGrants: true)
        let result = try await desk.carryOut(.allowForSession)
        #expect(result.outcome == .refused)
        #expect(await desk.steps.isEmpty)
        #expect(result.policy == desk.before)
        #expect(await desk.queue.prompt?.hold == desk.prompt.hold)
    }

    // MARK: An answer that is not taken

    @Test(arguments: lasting)
    func `a change for a hold that had ended is taken back`(_ choice: HoldChoice) async throws {
        let desk = try AnswerDesk()
        await desk.letTimePass(seconds: 60)
        let result = try await desk.carryOut(choice)
        guard case let .replied(reply) = result.outcome else {
            Issue.record("no reply to \(choice)")
            return
        }
        #expect(reply.result == .notWaiting)
        #expect(reply.ends.map(\.ending) == [.timedOut(.stop)])
        #expect(await desk.steps == [.compiled, .stored, .sent, .resolved, .compiled, .stored, .sent])
        #expect(result.policy.policy.generation == desk.before.policy.generation + 2)
        try await Self.checkAsBefore(desk, result)
    }

    /// The Mac's clock was set back between the click and the answer, so the permission begins after the moment it is
    /// given at. The hold waits on, and nothing of the permission is left.
    @Test func `a grant that does not fit the hold is taken back, and the hold waits on`() async throws {
        let desk = try AnswerDesk()
        let result = try await desk.carryOut(.allowForSession, chosenLaterBy: 60)
        guard case let .replied(reply) = result.outcome else {
            Issue.record("no reply to an Allow for this session")
            return
        }
        #expect(reply.result == .grantDoesNotFit)
        #expect(reply.ends.isEmpty)
        #expect(await desk.steps == [.compiled, .stored, .sent, .resolved, .compiled, .stored, .sent])
        #expect(result.policy.policy.generation == desk.before.policy.generation + 2)
        #expect(!result.mustSendAgain)
        try await Self.checkAsBefore(desk, result)
        #expect(await desk.queue.prompt?.hold == desk.prompt.hold)
    }

    // MARK: Not taken back whole

    /// The change stands somewhere, so the caller is told to send what is in force again. The table is sent even if the
    /// policy could not be stored: the filter then decides as it did before the answer.
    @Test(arguments: [AnswerDesk.Step.compiled, .stored, .sent])
    func `a change that could not be taken back whole is told of`(_ step: AnswerDesk.Step) async throws {
        let desk = try AnswerDesk(failing: [.resolved: [0], step: [1]])
        let result = try await desk.carryOut(.allowForSession)
        #expect(result.outcome == .refused)
        #expect(result.mustSendAgain)
        #expect(result.policy.policy.grants == desk.before.policy.grants)
        let last: [AnswerDesk.Step] = step == .compiled ? [.compiled] : [.compiled, .stored, .sent]
        #expect(await desk.steps == [.compiled, .stored, .sent, .resolved] + last)
    }

    /// The same for an answer that came too late: the reply is given, and with it that its change may still stand.
    @Test(arguments: [AnswerDesk.Step.compiled, .stored, .sent], lasting)
    func `an answer that came too late says whether its change was taken back whole`(
        _ step: AnswerDesk.Step,
        _ choice: HoldChoice
    ) async throws {
        let desk = try AnswerDesk(failing: [step: [1]])
        await desk.letTimePass(seconds: 60)
        let result = try await desk.carryOut(choice)
        guard case let .replied(reply) = result.outcome else {
            Issue.record("no reply to \(choice)")
            return
        }
        #expect(reply.result == .notWaiting)
        #expect(result.mustSendAgain)
        // What the caller goes on sending says what the policy said before the answer.
        #expect(result.policy.policy.grants == desk.before.policy.grants)
        #expect(result.policy.policy.scopes == desk.before.policy.scopes)
    }

    @Test(arguments: [HoldChoice.keepStopped, .allowOnce])
    func `an answer nobody could be told of is refused, with nothing to take back`(_ choice: HoldChoice) async throws {
        let desk = try AnswerDesk(failing: [.resolved: [0]])
        let result = try await desk.carryOut(choice)
        #expect(result.outcome == .refused)
        #expect(await desk.steps == [.resolved])
        #expect(result.policy == desk.before)
    }

    // MARK: Whose scope

    /// An actor with no scope at all starts on the preset the registry gives it, or on Custom.
    @Test func `the first scope of an app starts on Custom`() async throws {
        let desk = try AnswerDesk(who: Held.app())
        let result = try await desk.carryOut(.addToScope)
        let made = result.policy.policy.scopes.filter { !desk.before.policy.scopes.contains($0) }
        #expect(made.map(\.preset) == [.custom])
        #expect(made.map(\.mayReach.count) == [1])
    }
}

/// Where answers are carried out: a store, a filter that holds a table and a queue, and a list of what was asked of
/// each, in order. Any call of a step can be made to fail.
actor AnswerDesk {
    enum Step: String, Sendable {
        case compiled, stored, sent, resolved
    }

    struct Failed: Error {}

    nonisolated let compiler: PolicyCompiler
    /// The policy in force before the answer.
    nonisolated let before: AdmittedPolicy
    /// The hold as it was drawn.
    nonisolated let prompt: HoldPrompt
    private let failing: [Step: Set<Int>]

    private(set) var steps: [Step] = []
    private(set) var stored: AdmittedPolicy
    /// The generation of each table that was sent, and the last one the filter took.
    private(set) var sent: [UInt64] = []
    private(set) var table: DecisionTable?
    private(set) var queue: HoldQueue
    private var now: HoldMoment
    private var generation: UInt64 = 10

    init(
        who: FlowActor? = nil,
        compiler: PolicyCompiler? = nil,
        failing: [Step: Set<Int>] = [:],
        isFullOfGrants: Bool = false,
        withMoreUnseen: Bool = false
    ) throws {
        self.compiler = try compiler ?? Held.compiler()
        self.failing = failing
        var bench = PanelBench()
        try bench.hold(who)
        if withMoreUnseen {
            try bench.hold(who)
        }
        prompt = try bench.prompt
        if withMoreUnseen {
            try bench.hold(who)
            try bench.hold(Held.session(5151))
        }
        queue = bench.queue
        now = bench.now
        var policy = try #require(Held.admitted, "the sample policy was refused").policy
        if isFullOfGrants {
            policy.grants = try (0 ..< TableBudget.mostInPolicy(.grants)).map { number in
                try Grant.forSession(
                    id: GrantID(rawValue: UUID()),
                    root: SessionRoot(
                        process: ProcessKey(pid: 9000, startMicroseconds: 1_796_000_000_000_000),
                        agent: Held.agent,
                        rule: .codeSignature
                    ),
                    destination: .address(.ipv4(203, 0, UInt8(number / 256), UInt8(number % 256))),
                    issued: bench.now.wall
                )
            }
        }
        before = try AdmittedPolicy(policy)
        stored = before
    }

    func letTimePass(seconds: Int64) {
        let passed = seconds * PolicyTime.microsecondsPerSecond
        now = HoldMoment(steady: now.steady + passed, wall: now.wall.adding(microseconds: passed))
    }

    /// Carries out an answer. An Add to scope is for what its step named: what this desk's compiler gives, unless
    /// another was drawn. The person chose `seconds` later by the Mac's clock than the hold is answered at.
    nonisolated func carryOut(
        _ choice: HoldChoice,
        adding named: AnswerTarget? = nil,
        chosenLaterBy seconds: Int64 = 0
    ) async throws -> HoldAnswering.Result {
        let answering = HoldAnswering(
            compiler: compiler,
            compile: { try await self.compile($0) },
            store: { policy, _ in try await self.store(policy) },
            send: { try await self.send($0) },
            resolve: { try await self.resolve($0) }
        )
        let moment = await now.wall.adding(microseconds: seconds * PolicyTime.microsecondsPerSecond)
        let target = choice == .addToScope ? named ?? prompt.reach(of: .addToScope, with: compiler) : nil
        return await answering.carryOut(
            PromptAnswer(prompt: prompt, choice: choice, adding: target), inForce: before, at: moment,
            newID: { UUID() }
        )
    }

    private func take(_ step: Step) throws {
        let call = steps.count { $0 == step }
        steps.append(step)
        if failing[step]?.contains(call) == true {
            throw Failed()
        }
    }

    private func compile(_ policy: AdmittedPolicy) throws -> DecisionTable {
        try take(.compiled)
        generation += 1
        return try compiler.compile(policy, generation: generation)
    }

    private func store(_ policy: AdmittedPolicy) throws {
        try take(.stored)
        stored = policy
    }

    private func send(_ table: DecisionTable) throws {
        try take(.sent)
        sent.append(table.header.generation)
        self.table = table
    }

    private func resolve(_ resolution: HoldResolution) throws -> HoldReply {
        try take(.resolved)
        return queue.resolve(resolution, at: now, newHold: HoldID(rawValue: UUID()))
    }
}
